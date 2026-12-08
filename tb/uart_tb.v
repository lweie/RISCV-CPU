`timescale 1ns/1ps
module uart_tb;
    localparam integer BIT_NS = 8681;
    reg clk = 0, reset = 1, rx = 1, sel = 0;
    reg [11:0] offset = 0;
    reg [31:0] wdata = 0;
    reg [3:0] wstrb = 0;
    wire [31:0] rdata;
    always #5 clk = ~clk;
    uart_mmio dut (.clk(clk), .reset(reset), .rx(rx), .sel(sel),
                   .offset(offset), .wdata(wdata), .wstrb(wstrb), .rdata(rdata));

    integer i;
    //模拟发送一个8N1串口 stop_bit为1表示正常 为0用于制造帧错误
    task send_byte;
        input [7:0] value;
        input stop_bit;
        integer j;
        begin
            //形成起始位
            rx = 0; #(BIT_NS);
            for (j = 0; j < 8; j = j + 1) begin
                rx = value[j]; #(BIT_NS);
            end
            //停止位
            rx = stop_bit; #(BIT_NS);
            rx = 1;
        end
    endtask
    //模拟读一个寄存器并与预期值比较 addr传偏移 expected传预期的32位读回值
    task check_read;
        input [11:0] addr;
        input [31:0] expected;
        begin
            @(negedge clk);
            // 在下降沿设置读信号 避开模块更新FIFO的上升沿
            sel = 1; offset = addr; wstrb = 0;  #1;
            if (rdata !== expected) begin
                $display("FAIL offset=%h expected=%h actual=%h", addr, expected, rdata);
                $finish;
            end
            sel = 0;
        end
    endtask
    // 模拟写一个寄存器 mask用来区分单字节写和4字节写
    task do_write;
        input [11:0] addr;
        input [31:0] value;
        input [3:0] mask;
        begin
            @(negedge clk);
            //在下降沿设置写入信号 为上升沿提供地址和数据
            sel = 1; offset = addr; wstrb = mask; wdata = value;
            @(negedge clk);
            // 撤销本次访问。
            sel = 0; wstrb = 0;
        end
    endtask


    initial begin
        // 复位并检查队列为空、错误标志已清除。
        repeat (5) @(negedge clk);
        reset = 0;
        #107;
        check_read(12'h000, 32'h00000000);

        // 连续接收A和w 确认先收到的A在队首 重复读取不会被移除
        send_byte(8'h41, 1'b1);
        send_byte(8'h77, 1'b1);
        check_read(12'h000, 32'h00000201);
        check_read(12'h004, 32'h00000041);
        check_read(12'h004, 32'h00000041);

        //验证单字节写不会移除队首 4字节写每次移除一个字节 直到队列为空
        do_write(12'h008, 32'h0, 4'b0001);
        check_read(12'h000, 32'h00000201);
        do_write(12'h008, 32'h0, 4'b1111);
        check_read(12'h004, 32'h00000077);
        do_write(12'h008, 32'h1, 4'b1111);
        check_read(12'h000, 32'h00000000);

        //发送停止位为0的坏帧 确认字节未入队且帧错误已记录
        send_byte(8'h00, 1'b0);
        #(BIT_NS);
        check_read(12'h000, 32'h00000008);

        //连续发送17个字节 确认队列装满16个后记录溢出 队首仍是第一个字节
        for (i = 0; i < 17; i = i + 1)
            send_byte(i[7:0], 1'b1);
        check_read(12'h000, 32'h0000100f);
        check_read(12'h004, 32'h00000000);

        //分别清除溢出和帧错误标志 检查队列仍保持满状态
        do_write(12'h00c, 32'h1, 4'b1111);
        check_read(12'h000, 32'h0000100b);
        do_write(12'h00c, 32'h2, 4'b1111);
        check_read(12'h000, 32'h00001003);

        $display("PASS latest UART MMIO");
        $finish;
    end
endmodule
