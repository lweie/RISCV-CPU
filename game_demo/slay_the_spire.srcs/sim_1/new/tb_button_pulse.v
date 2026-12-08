`timescale 1ns / 1ps
// 检查按键输入的消抖和脉冲输出
module tb_button_pulse;
  reg clk = 1'b0;
  reg reset = 1'b1;
  reg button_in = 1'b0;
  wire press_pulse;
  integer pulses = 0;

  always #5 clk = ~clk;
  always @(posedge clk) if (press_pulse) pulses = pulses + 1;

  button_pulse #(
      .DEBOUNCE_CYCLES(4)
  ) dut (
      .clk(clk),
      .reset(reset),
      .button_in(button_in),
      .press_pulse(press_pulse)
  );

  initial begin
    repeat (3) @(negedge clk);
    reset = 1'b0;

    // 两拍抖动短于四拍消抖阈值。
    button_in = 1'b1;
    repeat (2) @(negedge clk);
    button_in = 1'b0;
    repeat (12) @(negedge clk);
    if (pulses != 0) $fatal(1, "bounce produced a press");

    // 持续按下超过四拍消抖阈值，产生一次脉冲。
    button_in = 1'b1;
    repeat (25) @(negedge clk);
    if (pulses != 1) $fatal(1, "held button must produce one press");

    // 松开后再次按下，产生第二次脉冲。
    button_in = 1'b0;
    repeat (20) @(negedge clk);
    button_in = 1'b1;
    repeat (25) @(negedge clk);
    if (pulses != 2) $fatal(1, "second press was not detected");

    $display("PASS: Buttons");
    $finish;
  end
endmodule
