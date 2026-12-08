`timescale 1ns / 1ps
// 640×480 VGA 扫描。100 MHz 时钟每四拍推进一个像素，刷新率约为 60 Hz。
module vga_timing (
    input  wire       clk_100mhz,
    input  wire       reset,
    output reg  [9:0] x,
    output reg  [9:0] y,
    output wire       active_video,  //像素有效显示
    output wire       frame_tick,    //游戏模块的每帧一次的更新脉冲
    output wire       hsync,         //水平同步信号
    output wire       vsync          //垂直同步信号
);
  reg [1:0] pixel_phase;
  always @(posedge clk_100mhz or posedge reset) begin
    if (reset) begin
      pixel_phase <= 2'd0;
      x <= 10'd0;
      y <= 10'd0;
    end else begin
      pixel_phase <= pixel_phase + 2'd1;
      if (pixel_phase == 2'd3) begin
        if (x == 10'd799) begin
          x <= 10'd0;
          if (y == 10'd524) y <= 10'd0;
          else y <= y + 10'd1;
        end else begin
          x <= x + 10'd1;
        end
      end
    end
  end
  // 水平每行共 800 列，包括 640 个有效区、16 个前肩、96 个同步和 48 个后肩。
  // 垂直每帧共 525 行，包括 480 行有效区、10 行前肩、2 行同步和 33 行后肩。
  assign frame_tick = !reset && pixel_phase == 2'd3 && x == 10'd799 && y == 10'd479;
  assign active_video = (x < 10'd640) && (y < 10'd480);
  assign hsync = ~((x >= 10'd656) && (x < 10'd752));
  assign vsync = ~((y >= 10'd490) && (y < 10'd492));
endmodule
