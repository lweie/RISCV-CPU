# Vivado 2019.1. Optional argument: path to the existing RISCV-CPU repository.
set root [file normalize [file join [file dirname [info script]] ..]]
set repo $root
if {$argc > 0} {set repo [file normalize [lindex $argv 0]]}
if {![file exists [file join $repo src soc soc_top.v]]} {error "Specify the RISCV-CPU repository using -tclargs <path>"}
set out [file join $root fpga build basys3_vga]
if {[file exists [file join $out basys3_vga.xpr]]} {error "Project already exists: $out"}
create_project basys3_vga $out -part xc7a35tcpg236-1
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]
add_files -norecurse [list [file join $root src soc vga_tile_slave.v] [file join $root fpga basys3_vga_top.v]]
add_files -fileset constrs_1 -norecurse [file join $root fpga basys3_vga.xdc]
set_property top basys3_vga_top [get_filesets sources_1]
set cpu_files [list [file join $root src soc soc_vga_top.v]]
foreach name {core.v IF.v ID.v EX.v MEM.v WB.v multiplier.v divider.v branch_predictor.v soc/soc_top.v soc/mmio_interconnect.v soc/main_memory.v} {
    lappend cpu_files [file join $repo src $name]
}
add_files -fileset sim_1 -norecurse $cpu_files
set_property include_dirs [list [file join $repo src soc]] [get_filesets sim_1]
foreach name {tb_basys3_vga_top.sv tb_vga_tile_slave.sv tb_soc_vga_top.sv cpu_smoke.hex} {
    add_files -fileset sim_1 -norecurse [file join $root sim $name]
}
set_property file_type {Memory Initialization Files} [get_files *cpu_smoke.hex]
set_property top tb_basys3_vga_top [get_filesets sim_1]
set_property xsim.simulate.runtime all [get_filesets sim_1]
create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 -module_name clk_wiz_0
set_property -dict [list CONFIG.PRIM_IN_FREQ {100.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {25.200} CONFIG.USE_RESET {true} \
    CONFIG.RESET_TYPE {ACTIVE_HIGH} CONFIG.USE_LOCKED {true}] [get_ips clk_wiz_0]
generate_target all [get_ips clk_wiz_0]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
puts "PROJECT_CREATED: [file join $out basys3_vga.xpr]"
close_project

