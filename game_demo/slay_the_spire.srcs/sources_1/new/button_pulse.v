`timescale 1ns / 1ps
// 高有效按键经两级同步和 10 ms 消抖后，仅在确认按下时输出单拍脉冲。
module button_pulse #(
    parameter integer DEBOUNCE_CYCLES = 1000000
) (
    input  wire clk,
    input  wire reset,
    input  wire button_in,
    output reg  press_pulse  // 按键按下有效输出脉冲
);
  reg sync_1;
  reg sync_2;
  reg stable;
  reg [19:0] debounce_count;

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      sync_1 <= 1'b0;
      sync_2 <= 1'b0;
      stable <= 1'b0;
      debounce_count <= 20'd0;
      press_pulse <= 1'b0;
    end else begin
      sync_1 <= button_in;
      sync_2 <= sync_1;
      press_pulse <= 1'b0;

      //消抖模块
      if (sync_2 == stable) begin
        debounce_count <= 20'd0;
      end else if (debounce_count == DEBOUNCE_CYCLES - 1) begin
        stable <= sync_2;
        debounce_count <= 20'd0;
        if (sync_2) press_pulse <= 1'b1;
      end else begin
        debounce_count <= debounce_count + 20'd1;
      end
    end
  end
endmodule
