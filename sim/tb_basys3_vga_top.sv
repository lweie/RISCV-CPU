`timescale 1ns/1ps
// 板级时钟与复位验证，尚待适配当前模块层次。

module tb_basys3_vga_top;
    reg clk_100=0;
    reg rst=1;
    reg test_done=0;
    wire [3:0] r,g,b;
    wire hs,vs;
    realtime previous_edge, period_ns;
    // 模拟100 MHz输入。
    always #5 begin
        if(test_done) $finish;
        else clk_100=~clk_100;
    end
    basys3_vga_top dut(
        .clk_100(clk_100), .rst(rst),
        .vga_r(r),.vga_g(g),.vga_b(b),.vga_hs(hs),.vga_vs(vs)
    );
    initial begin
        #200; rst=0;
        wait(dut.locked===1'b1);
        wait(dut.pixel_reset===1'b0);
        // 检查像素时钟周期。
        @(posedge dut.pixel_clk); previous_edge=$realtime;
        @(posedge dut.pixel_clk); period_ns=$realtime-previous_edge;
        if(period_ns<39.675 || period_ns>39.690)
            $fatal(1,"wrong pixel clock period %f ns",period_ns);
        // 检查初始蓝屏。
        wait(dut.u_vga.h_q==32 && dut.u_vga.v_q==32); #1;
        if({r,g,b} !== 12'h00F) $fatal(1,"initial tile 82 color");
        wait(dut.u_vga.h_q==48 && dut.u_vga.v_q==32); #1;
        if({r,g,b} !== 12'h00F) $fatal(1,"initial tile 83 color");
        // 检查复位与重新启动。
        rst=1;
        #1;
        if({r,g,b} !== 12'h000 || hs !== 1 || vs !== 1)
            $fatal(1,"async reset must blank output");
        #200; rst=0;
        wait(dut.locked===1'b1);
        wait(dut.pixel_reset===1'b0);
        wait(dut.u_vga.h_q==32 && dut.u_vga.v_q==32); #1;
        if({r,g,b} !== 12'h00F) $fatal(1,"display did not restart");
        $display("PASS_BOARD_TOP: real clock IP, 25.2MHz, blue initialization, reset and restart");
        test_done=1;
        $finish;
    end
    // 超时保护。
    initial begin #5000000; if(!test_done) $fatal(1,"board-top timeout"); end
endmodule
