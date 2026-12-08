module basys3_vga_top #(
    parameter MEM_INIT_FILE = "keyboard_vga.hex",
    parameter ARCADE_MODE = 0
) (
    input wire clk_100,
    input wire rst,
    input wire uart_rx,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b,
    output wire vga_hs,
    output wire vga_vs
);
  wire pixel_clk;
  wire locked;
  clk_wiz_0 u_clk_wiz (
      .clk_in1(clk_100),
      .reset(rst),
      .clk_out1(pixel_clk),
      .locked(locked)
  );

  // Assert immediately on loss of lock, release on two stable clock edges.
  wire reset_request = rst | ~locked;
  (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync;
  always @(posedge pixel_clk or posedge reset_request) begin
    if (reset_request) reset_sync <= 2'b11;
    else reset_sync <= {reset_sync[0], 1'b0};
  end
  wire pixel_reset = reset_sync[1];

  // CPU, UART and VGA share the 25.2 MHz pixel clock.
  generate if (ARCADE_MODE) begin : arcade
    // Do not feed the asynchronously asserted reset synchronizer directly
    // into a BRAM write-enable path. Both BRAMs see a clocked reset request.
    reg arcade_reset = 1'b1;
    always @(posedge pixel_clk) arcade_reset <= pixel_reset;
    arcade_soc #(.MEM_INIT_FILE(MEM_INIT_FILE)) u_system (
        .clk(pixel_clk), .reset(arcade_reset), .uart_rx(uart_rx),
        .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b),
        .vga_hs(vga_hs), .vga_vs(vga_vs)
    );
  end else begin : tiles
  soc_vga_top #(
      .MEM_INIT_FILE(MEM_INIT_FILE),
      .RAM_BYTES(16384)
  ) u_system (
      .cpu_clk(pixel_clk),
      .pixel_clk(pixel_clk),
      .cpu_reset(pixel_reset),
      .pixel_reset(pixel_reset),
      .uart_rx(uart_rx),
      .vga_r(vga_r),
      .vga_g(vga_g),
      .vga_b(vga_b),
      .vga_hs(vga_hs),
      .vga_vs(vga_vs)
  );
  end endgenerate
endmodule
