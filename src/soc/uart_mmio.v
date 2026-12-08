`timescale 1ns/1ps
// Basys 3 串口键盘输入。默认 100 MHz、115200 波特率，帧格式为 8N1。
// 数据路径为 rx → 接收器 → FIFO → CPU。MMIO 由外部地址译码器选中。
// 模块一，把串口 RX 上先后出现的 8 个数据位还原成字节。
module uart_rx #(
    parameter integer CLK_HZ = 100_000_000,
    parameter integer BAUD = 115_200
) (
    input wire clk,
    input wire reset,
    input wire rx,  //串行接收引脚 空闲为高 起始位为低
    output reg [7:0] data,  //保存最近一次通过停止位检查的完整字节。
    output reg valid,  //接收成功的单拍通知 下游在valid为1的上升沿取走data
    output reg invalid  //停止位采成低电平时产生的单拍错误通知
);
    localparam integer BIT_CYCLES = (CLK_HZ + BAUD / 2) / BAUD;  //默认868拍一位
    localparam integer HALF_CYCLES = BIT_CYCLES / 2;

    // 根据最大计数值求位宽。常量调用在设计展开时求值。
    function integer counter_width;
        input integer cycles;
        integer remaining;
        begin
            counter_width = 1;  //先为最低位保留一位
            for (remaining = (cycles - 1) >> 1; remaining > 0; remaining = remaining >> 1)
                counter_width = counter_width + 1;
        end
    endfunction

    localparam integer COUNT_BITS = counter_width(BIT_CYCLES);
    localparam [COUNT_BITS-1:0] HALF_LAST = HALF_CYCLES - 1;
    localparam [COUNT_BITS-1:0] BIT_LAST = BIT_CYCLES - 1;
    localparam [2:0] IDLE = 0, START = 1, DATA = 2, STOP = 3, WAIT_HIGH = 4;

    (* ASYNC_REG = "TRUE" *) reg rx_meta;
    (* ASYNC_REG = "TRUE" *) reg rx_sync;
    reg [2:0] state;
    reg [COUNT_BITS-1:0] count;
    reg [2:0] bit_index;  //下次采样写入位置索引
    reg [7:0] shift_data;  //暂存本帧的8个数据位 停止位确认后再交付

    always @(posedge clk) begin
        if (reset) begin
            rx_meta <= 1'b0;
            rx_sync <= 1'b0;
        end
        else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            state <= WAIT_HIGH;
            count <= 0;
            bit_index <= 0;
            shift_data <= 0;
            data <= 0;
            valid <= 1'b0;
            invalid <= 1'b0;
        end
        else begin
            valid <= 1'b0;
            invalid <= 1'b0;
            case (state)
                //先等线路变高再开始等起始位 避免把复位前已存在的低电平当成新帧
                WAIT_HIGH: begin
                    if (rx_sync)
                        state <= IDLE;
                end
                //等待低电平起始位
                IDLE: begin
                    if (!rx_sync) begin
                        count <= 0;
                        state <= START;
                    end
                end
                //在起始位中心再次检查 避免把短低点评脉冲当作数据帧
                START: begin
                    if (count == HALF_LAST) begin
                        count <= 0;
                        bit_index <= 0;
                        state <= rx_sync ? IDLE : DATA;
                    end
                    else
                        count <= count + 1'b1;
                end

                DATA: begin
                    if (count == BIT_LAST) begin
                        count <= 0;
                        shift_data[bit_index] <= rx_sync;
                        if (bit_index == 3'd7)
                            state <= STOP;
                        else
                            bit_index <= bit_index + 1'b1;
                    end else
                        count <= count + 1'b1;
                end

                STOP: begin
                    // 整个位时间已到，可以读取这一位。
                    if (count == BIT_LAST) begin
                        if (rx_sync) begin
                            data <= shift_data;
                            valid <= 1'b1;
                            state <= IDLE;
                        end else begin
                            invalid <= 1'b1;
                            state <= WAIT_HIGH;
                        end
                    end else
                        count <= count + 1'b1;
                end
                default: state <= WAIT_HIGH;
            endcase
        end
    end
endmodule


module uart_mmio #(
    parameter integer CLK_HZ = 100_000_000,
    parameter integer BAUD = 115_200
) (
    input wire clk,
    input wire reset,
    input wire rx,
    input wire sel,
    input wire [11:0] offset,  //外设内部的字节偏移
    input wire [31:0] wdata,  //CPU写来的32位数据
    input wire [3:0] wstrb,  //每位对应一个字节 1表示写入
    output reg [31:0] rdata  //返回CPU的32位数据
);
    localparam [11:0] STATUS = 12'h000;  //返回字节数 空满状态和错误标志
    localparam [11:0] RX_DATA = 12'h004;  //低8位返回队首字节 读取后保留
    localparam [11:0] RX_POP = 12'h008;  //若队列非空 移除队首字节  
    localparam [11:0] ERROR_CLEAR = 12'h00c;  //第0位写1清除溢出标志 第1位写1清除帧错误标志
      
    wire [7:0] rx_data;  //接收器送来的完整字节
    wire rx_valid;
    wire rx_invalid;

    reg [7:0] fifo [0:15];
    reg [3:0] read_ptr, write_ptr;
    reg [4:0] count;  //包含空队列 需要5位
    reg overflow, invalid;


    wire empty = (count == 5'd0);
    wire full = (count == 5'd16);
    wire word_write = sel && (wstrb == 4'b1111);  //只接受整字写入
    wire pop = word_write && (offset == RX_POP) && !empty;  //整字写入时若队列非空 移除队首
    wire push = rx_valid && !full;  //收到有效字节且队列未满时把字节存入队列
    wire clear_errors = word_write && (offset == ERROR_CLEAR);  //按写入值的低两位清除错误

    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_rx (
        .clk(clk), .reset(reset), .rx(rx), .data(rx_data),
        .valid(rx_valid), .invalid(rx_invalid)
    );

    always @(*) begin
        rdata = 32'b0;
        if (sel && (wstrb == 4'b0000)) begin  //只读模式
            case (offset)
                RX_DATA: if (!empty) rdata[7:0] = fifo[read_ptr];  //非空时返回队首字节
                //字节数放在15至8位 最低四位依次是帧错误、溢出、已满、非空
                STATUS: rdata = {16'b0, 3'b0, count, 4'b0, invalid, overflow, full, !empty};
                default: rdata = 32'b0;
            endcase
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            read_ptr <= 0;
            write_ptr <= 0;
            count <= 0;
            overflow <= 1'b0;
            invalid <= 1'b0;
        end
        else begin
            if (push) begin
                fifo[write_ptr] <= rx_data;
                write_ptr <= write_ptr + 1'b1;
            end

            if (pop) read_ptr <= read_ptr + 1'b1;

            case ({push, pop})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: count <= count;
            endcase
        
            //收到新字节时若队列已满 则溢出置1
            if (rx_valid && full) overflow <= 1'b1;
            else if (clear_errors && wdata[0]) overflow <= 1'b0;

            // 收到帧错误通知时 将错误标志置1
            if (rx_invalid) invalid <= 1'b1;
            else if (clear_errors && wdata[1]) invalid <= 1'b0;
        end
    end
endmodule

