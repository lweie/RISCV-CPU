`timescale 1ns / 1ps
// 检查 VGA 的显示区、同步脉冲边界，以及每帧一次的动画更新脉冲。
module tb_vga_timing;
  reg clk = 1'b0;
  reg reset = 1'b1;
  wire [9:0] x, y;
  wire active_video, hsync, vsync, frame_tick;
  integer frame_ticks = 0;
  always @(posedge clk)
    if (frame_tick) begin
      if (x != 799 || y != 479) $fatal(1, "frame tick must enter vertical blanking");
      frame_ticks = frame_ticks + 1;
    end

  always #5 clk = ~clk;

  vga_timing dut (
      .clk_100mhz(clk),
      .reset(reset),
      .x(x),
      .y(y),
      .active_video(active_video),
      .hsync(hsync),
      .vsync(vsync),
      .frame_tick(frame_tick)
  );

  initial begin
    #35 reset = 1'b0;
    // 等待扫描坐标到达各个关键点，检查显示区、同步脉冲和每帧一次的动画更新脉冲。
    wait (x == 10'd639 && y == 10'd0);
    #1;
    if (!active_video) $fatal(1, "pixel 639 must be visible");
    wait (x == 10'd640 && y == 10'd0);
    #1;
    if (active_video) $fatal(1, "pixel 640 must be blanked");
    wait (x == 10'd656 && y == 10'd0);
    #1;
    if (hsync !== 1'b0) $fatal(1, "horizontal sync start wrong");
    wait (x == 10'd752 && y == 10'd0);
    #1;
    if (hsync !== 1'b1) $fatal(1, "horizontal sync end wrong");
    wait (x == 10'd0 && y == 10'd480);
    #1;
    if (active_video) $fatal(1, "line 480 must be blanked");
    wait (x == 10'd0 && y == 10'd490);
    #1;
    if (vsync !== 1'b0) $fatal(1, "vertical sync start wrong");
    wait (x == 10'd0 && y == 10'd492);
    #1;
    if (vsync !== 1'b1) $fatal(1, "vertical sync end wrong");

    // 等扫描坐标回到原点，核对完整一帧只产生一次更新脉冲。
    wait (x == 10'd0 && y == 10'd0);
    #1;
    if (frame_ticks != 1) $fatal(1, "expected exactly one animation tick per frame");
    $display("PASS: VGA");
    $finish;
  end

  initial begin
    #20000000;
    $fatal(1, "VGA timing test timed out");
  end
endmodule
