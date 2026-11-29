`include "memory_map.vh"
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

  wire [31:0] imem_addr;
  wire [31:0] imem_rdata;
  wire dmem_valid;
  wire [31:0] dmem_addr;
  wire [31:0] dmem_wdata;
  wire [3:0] dmem_wstrb;
  wire [31:0] dmem_rdata;
  wire ram_sel;
  wire [31:0] ram_rdata;
  wire [31:0] vga_fb_rdata;

  core u_core (
      .clk(cpu_clk),
      .reset(cpu_reset),
      .imem_addr(imem_addr),
      .imem_rdata(imem_rdata),
      .dmem_valid(dmem_valid),
      .dmem_addr(dmem_addr),
      .dmem_wdata(dmem_wdata),
      .dmem_wstrb(dmem_wstrb),
      .dmem_rdata(dmem_rdata)
  );

  mmio_interconnect u_mmio_interconnect (
      .cpu_valid(dmem_valid),
      .cpu_addr(dmem_addr),
      .cpu_wdata(dmem_wdata),
      .cpu_wstrb(dmem_wstrb),
      .cpu_rdata(dmem_rdata),
      .ram_sel(ram_sel),
      .uart_sel(),
      .timer_sel(),
      .keyboard_sel(),
      .vga_ctrl_sel(),
      .vga_fb_sel(fb_sel),
      .device_addr(peripheral_addr),
      .device_wdata(peripheral_wdata),
      .device_wstrb(peripheral_wstrb),
      .ram_rdata(ram_rdata),
      .uart_rdata(32'd0),
      .timer_rdata(32'd0),
      .keyboard_rdata(32'd0),
      .vga_ctrl_rdata(32'd0),
      .vga_fb_rdata(vga_fb_rdata)
  );

  main_memory #(
      .INIT_FILE(MEM_INIT_FILE)
  ) u_main_memory (
      .clk(cpu_clk),
      .imem_addr(imem_addr),
      .imem_rdata(imem_rdata),
      .dmem_sel(ram_sel),
      .dmem_addr(peripheral_addr),
      .dmem_wdata(peripheral_wdata),
      .dmem_wstrb(peripheral_wstrb),
      .dmem_rdata(ram_rdata)
  );

  vga_tile_slave #(
      .FB_BASE(`VGA_FB_BASE)
  ) u_vga (
      .cpu_clk(cpu_clk),
      .pixel_clk(pixel_clk),
      .pixel_reset(pixel_reset),
      .fb_sel(fb_sel && !cpu_reset),
      .bus_addr(peripheral_addr),
      .bus_wdata(peripheral_wdata),
      .bus_wstrb(peripheral_wstrb),
      .bus_rdata(vga_fb_rdata),
      .vga_r(vga_r),
      .vga_g(vga_g),
      .vga_b(vga_b),
      .vga_hs(vga_hs),
      .vga_vs(vga_vs)
  );
endmodule
