`include "memory_map.vh"
// Integration wrapper. Clocks and synchronized resets are supplied externally.
module soc_vga_top #(
    parameter MEM_INIT_FILE = ""
) (
    input wire cpu_clk,
    input wire pixel_clk,
    input wire cpu_reset,
    input wire pixel_reset,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b,
    output wire vga_hs,
    output wire vga_vs
);
    wire fb_sel;
    wire [31:0] peripheral_addr;
    wire [31:0] peripheral_wdata;
    wire [3:0] peripheral_wstrb;

    soc_top #(.MEM_INIT_FILE(MEM_INIT_FILE)) u_soc (
        .clk(cpu_clk),
        .reset(cpu_reset),
        .ram_sel(),
        .uart_sel(),
        .timer_sel(),
        .keyboard_sel(),
        .vga_ctrl_sel(),
        .vga_fb_sel(fb_sel),
        .peripheral_addr(peripheral_addr),
        .peripheral_wdata(peripheral_wdata),
        .peripheral_wstrb(peripheral_wstrb)
    );

    vga_tile_slave #(.FB_BASE(`VGA_FB_BASE)) u_vga (
        .cpu_clk(cpu_clk),
        .pixel_clk(pixel_clk),
        .pixel_reset(pixel_reset),
        .fb_sel(fb_sel && !cpu_reset),
        .bus_addr(peripheral_addr),
        .bus_wdata(peripheral_wdata),
        .bus_wstrb(peripheral_wstrb),
        .vga_r(vga_r),
        .vga_g(vga_g),
        .vga_b(vga_b),
        .vga_hs(vga_hs),
        .vga_vs(vga_vs)
    );
endmodule

