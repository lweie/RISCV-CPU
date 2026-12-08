# Vivado 2023.2, Basys 3. All arguments are optional, in this order:
#   -tclargs <repo> <program.hex|default|arcade> <project_dir> <project|bit>
# Example from the repo root, using a short Windows output path:
#   vivado -mode batch -source fpga/create_project.tcl -tclargs . default D:/b3 bit
set root [file normalize [file join [file dirname [info script]] ..]]
set repo $root
set demo [file join $root software keyboard_vga.hex]
set program $demo
set out [file join $root fpga build basys3_vga]
set mode project
set arcade 0
if {$argc > 0} {set repo [file normalize [lindex $argv 0]]}
if {$argc > 1 && [lindex $argv 1] eq "arcade"} {
    set arcade 1
    set program [file join $repo software arcade arcade.hex]
} elseif {$argc > 1 && [lindex $argv 1] ni {default ""}} {
    set program [file normalize [lindex $argv 1]]
}
if {$argc > 2} {set out [file normalize [lindex $argv 2]]}
if {$argc > 3} {set mode [lindex $argv 3]}
if {$argc > 4 || $mode ni {project bit}} {
    error "Usage: -tclargs <repo> <program.hex|default|arcade> <project_dir> <project|bit>"
}
if {[file exists [file join $out basys3_vga.xpr]]} {
    error "Project already exists. Use a fresh project directory: $out"
}
if {![file isfile $program] || ![file readable $program] || [file size $program] == 0} {
    error "Missing, unreadable or empty program: $program"
}
set channel [open $program r]
set image [read $channel]
close $channel
regsub -all {(?s)/\*.*?\*/} $image {} image
regsub -all {//[^\n]*} $image {} image
set words 0
set index 0
foreach token [regexp -all -inline {\S+} $image] {
    set token [string map {_ {}} $token]
    if {[regexp {^@([0-9a-fA-F]+)$} $token -> addr]} {
        scan $addr %x index
        continue
    }
    if {![regexp {^[0-9a-fA-F]{1,8}$} $token]} {
        error "Invalid 32-bit HEX word in $program: $token"
    }
    if {$index < 0 || $index >= ($arcade ? 5120 : 4096)} {error "Program exceeds the selected firmware region: $program"}
    incr index
    incr words
}
if {!$words} {error "Empty program: $program"}

create_project basys3_vga $out -part xc7a35tcpg236-1
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]
set rtl [get_filesets sources_1]
set sim [get_filesets sim_1]
set sources [list [file join $root fpga basys3_vga_top.v]]
foreach name {core.v IF.v ID.v EX.v MEM.v WB.v multiplier.v divider.v branch_predictor.v} {
    lappend sources [file join $repo src $name]
}
foreach name {soc_vga_top.v mmio_interconnect.v main_memory.v uart_mmio.v vga_tile_slave.v} {
    lappend sources [file join $root src soc $name]
}
if {$arcade} {
    lappend sources {*}[glob [file join $repo src arcade *.v]]
}
add_files -norecurse $sources
add_files -fileset constrs_1 -norecurse [list [file join $root fpga basys3_vga.xdc]]
set_property top basys3_vga_top $rtl
set_property include_dirs [list [file join $root src soc]] $rtl
set_property include_dirs [list [file join $root src soc]] $sim

# Register the HEX as a memory initializer so Vivado stages it for synthesis
# and xsim. The RTL uses the basename in the run directory.
proc add_image {fileset path} {
    add_files -fileset $fileset -norecurse [list $path]
    set_property file_type {Memory Initialization Files} [get_files -of_objects [get_filesets $fileset] [list $path]]
}
add_image sources_1 $program
if {$program ne $demo} {
    set_property generic [list "MEM_INIT_FILE=[file tail $program]" "ARCADE_MODE=$arcade"] $rtl
    if {[file tail $program] ne [file tail $demo]} {add_image sim_1 $demo}
}
if {[file tail $program] ne "cpu_smoke.hex"} {
    add_image sim_1 [file join $root sim cpu_smoke.hex]
}
foreach name {tb_vga_tile_slave.sv tb_soc_vga_top.sv tb_keyboard_vga.sv} {
    add_files -fileset sim_1 -norecurse [list [file join $root sim $name]]
}
if {$arcade} {
    add_files -fileset sim_1 -norecurse [list [file join $repo sim tb_arcade.sv]]
    set_property top tb_arcade $sim
} else {
    set_property top tb_keyboard_vga $sim
}
set_property xsim.simulate.runtime all $sim

create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 -module_name clk_wiz_0
set_property -dict [list CONFIG.PRIM_IN_FREQ {100.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {25.200} CONFIG.USE_RESET {true} \
    CONFIG.RESET_TYPE {ACTIVE_HIGH} CONFIG.USE_LOCKED {true}] [get_ips clk_wiz_0]
set_property generate_synth_checkpoint false [get_files -all *clk_wiz_0.xci]
generate_target all [get_ips clk_wiz_0]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
puts "PROJECT_CREATED: [file join $out basys3_vga.xpr]"
puts "PROGRAM: $program"

if {$mode eq "bit"} {
    launch_runs synth_1 -jobs 4
    wait_on_run synth_1
    set synth_status [get_property STATUS [get_runs synth_1]]
    if {![string match "synth_design Complete*" $synth_status]} {
        error "Synthesis failed: $synth_status. Check the synthesis log in $out."
    }
    launch_runs impl_1 -to_step write_bitstream -jobs 4
    wait_on_run impl_1
    set run [get_runs impl_1]
    set status [get_property STATUS $run]
    if {![string match "write_bitstream Complete*" $status]} {
        error "Bitstream build failed: $status. Check the synthesis and implementation logs in $out."
    }
    open_run impl_1
    report_utilization -file [file join $out utilization.rpt]
    report_timing_summary -delay_type min_max -report_unconstrained -file [file join $out timing_summary.rpt]
    # Check setup, hold and pulse width together in the routed design.
    set report [open [file join $out timing_summary.rpt] r]
    set timing [read $report]
    close $report
    if {[string first "All user specified timing constraints are met." $timing] < 0} {
        error "Timing check failed. See timing_summary.rpt in $out."
    }
    set bit [file join [get_property DIRECTORY $run] basys3_vga_top.bit]
    if {![file isfile $bit] || [file size $bit] == 0} {
        error "Missing or empty bitstream: $bit"
    }
    file copy -force $bit $out
    puts "BITSTREAM_READY: [file join $out [file tail $bit]]"
}
close_project
