`include "memory_map.vh"
module soc_vga_top #(
    parameter MEM_INIT_FILE = "",
    parameter integer RAM_BYTES = `RAM_SIZE,
    parameter integer CLK_HZ = 25_200_000
) (
    input wire cpu_clk,
    input wire pixel_clk,
    input wire cpu_reset,
    input wire pixel_reset,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b,
    output wire vga_hs,
    output wire vga_vs,
    input wire uart_rx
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
  wire uart_sel;
  wire [31:0] uart_rdata;
  wire [31:0] vga_fb_rdata;

  core u_core (
      .static_branches(1'b0), .cold_predictor(1'b0), .perf_events(),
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

  mmio_interconnect #(
      .RAM_BYTES(RAM_BYTES)
  ) u_mmio_interconnect (
      .cpu_valid(dmem_valid && !cpu_reset),
      .cpu_addr(dmem_addr),
      .cpu_wdata(dmem_wdata),
      .cpu_wstrb(dmem_wstrb),
      .cpu_rdata(dmem_rdata),
      .ram_sel(ram_sel),
      .uart_sel(uart_sel),
      .timer_sel(),
      .keyboard_sel(),
      .vga_ctrl_sel(),
      .vga_fb_sel(fb_sel),
      .device_addr(peripheral_addr),
      .device_wdata(peripheral_wdata),
      .device_wstrb(peripheral_wstrb),
      .ram_rdata(ram_rdata),
      .uart_rdata(uart_rdata),
      .timer_rdata(32'd0),
      .keyboard_rdata(32'd0),
      .vga_ctrl_rdata(32'd0),
      .vga_fb_rdata(vga_fb_rdata)
  );

  main_memory #(
      .INIT_FILE(MEM_INIT_FILE),
      .RAM_BYTES(RAM_BYTES)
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

  uart_mmio #(
      .CLK_HZ(CLK_HZ),
      .BAUD(115_200)
  ) u_uart (
      .clk(cpu_clk),
      .reset(cpu_reset),
      .rx(uart_rx),
      .sel(uart_sel),
      .offset(peripheral_addr[11:0]),
      .wdata(peripheral_wdata),
      .wstrb(peripheral_wstrb),
      .rdata(uart_rdata)
  );

  vga_tile_slave #(
      .FB_BASE(`VGA_FB_BASE)
  ) u_vga (
      .cpu_clk(cpu_clk),
      .pixel_clk(pixel_clk),
      .pixel_reset(pixel_reset),
      .fb_sel(fb_sel),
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
