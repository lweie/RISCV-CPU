`timescale 1ns/1ps
// VGA独立验证：总线读写、边界、整帧输出和复位保留。
module tb_vga_tile_slave;
    reg cpu_clk=0;
    reg pixel_clk=0;
    reg pixel_reset=1;
    reg fb_sel=0;
    reg [31:0] bus_addr=0, bus_wdata=0;
    reg [3:0] bus_wstrb=0;
    reg test_done=0;
    wire [31:0] bus_rdata;
    wire [3:0] r,g,b;
    wire hs,vs;
    reg [7:0] expected [0:1199];
    integer i,n,x,y,index,lane,value;
    reg [11:0] want_rgb;
    always #5 begin
        if(test_done) begin
            $finish;
        end else begin
            cpu_clk=~cpu_clk;
        end
    end
    always #19.841 begin
        pixel_clk=~pixel_clk;
    end
    vga_tile_slave dut(
        .cpu_clk(cpu_clk),
        .pixel_clk(pixel_clk),
        .pixel_reset(pixel_reset),
        .fb_sel(fb_sel),
        .bus_addr(bus_addr),
        .bus_wdata(bus_wdata),
        .bus_wstrb(bus_wstrb),
        .bus_rdata(bus_rdata),
        .vga_r(r),
        .vga_g(g),
        .vga_b(b),
        .vga_hs(hs),
        .vga_vs(vs)
    );

    // 一次访问：先检查读取，再在时钟沿后检查写入。
    task access;
        input sel;
        input [31:0] addr,data;
        input [3:0] strb;
        integer first;
        reg valid_access;
        reg [31:0] want;
        begin
            @(negedge cpu_clk);
            fb_sel=sel;
            bus_addr=addr;
            bus_wdata=data;
            bus_wstrb=strb;
            valid_access=sel && addr>=32'h20000000 && addr<32'h200004B0;
            first=0;
            // 每四个字节组成一个字，first是这个字的第一个字节下标。
            if(valid_access) begin
                first=(addr-32'h20000000)/4;
                first=first*4;
            end
            if(valid_access) begin
                want={expected[first+3], expected[first+2],
                      expected[first+1], expected[first]};
            end else begin
                want=32'd0;
            end
            #1;
            if(bus_rdata !== want) begin
                $fatal(1,"combinational read mismatch addr=%h",addr);
            end
            @(posedge cpu_clk);
            #1;
            // 四位写使能分别控制四个字节，未选中的字节保持原值。
            if(valid_access) begin
                if(strb[0]) begin
                    expected[first]=data[7:0];
                end
                if(strb[1]) begin
                    expected[first+1]=data[15:8];
                end
                if(strb[2]) begin
                    expected[first+2]=data[23:16];
                end
                if(strb[3]) begin
                    expected[first+3]=data[31:24];
                end
            end
            if(valid_access) begin
                want={expected[first+3], expected[first+2],
                      expected[first+1], expected[first]};
            end else begin
                want=32'd0;
            end
            if(bus_rdata !== want)
                $fatal(1,"write/read mismatch addr=%h strb=%b got=%h want=%h",
                       addr,strb,bus_rdata,want);
            @(negedge cpu_clk);
            fb_sel=0;
            bus_wstrb=0;
            #1;
            if(bus_rdata !== 0) begin
                $fatal(1,"unselected read must return zero");
            end
        end
    endtask

    // 写入一个字节，使用四位写使能控制对应的字节通道。
    task store_byte;
        input integer offset;
        input [7:0] data;
        reg [31:0] write_data;
        reg [3:0] write_enable;
        begin
            write_data=32'd0;
            write_enable=4'b0000;
            // 用case直接列出四个字节通道，不使用动态移位。
            case(offset%4)
                0: begin
                    write_data[7:0]=data;
                    write_enable=4'b0001;
                end
                1: begin
                    write_data[15:8]=data;
                    write_enable=4'b0010;
                end
                2: begin
                    write_data[23:16]=data;
                    write_enable=4'b0100;
                end
                3: begin
                    write_data[31:24]=data;
                    write_enable=4'b1000;
                end
            endcase
            access(1,32'h20000000+offset,write_data,write_enable);
        end
    endtask

    // 逐字读回，检查全部1200字节。
    task check_all_words;
        integer offset;
        begin
            for(offset=0;offset<1200;offset=offset+4)
                access(1,32'h20000000+offset,0,0);
        end
    endtask

    initial begin
        for(i=0;i<1200;i=i+1) expected[i]=0;
        repeat(3) @(posedge pixel_clk);
        #1;
        if({r,g,b} !== 12'h000 || hs !== 1 || vs !== 1)
            $fatal(1,"reset outputs"); //检查复位
        check_all_words;

        // 四个字节通道各覆盖全部256种数据，检查其他字节保持
        for(lane=0;lane<4;lane=lane+1) begin
            for(value=0;value<256;value=value+1) begin
                store_byte(80+lane,value);
            end
        end

        // SW与低/高半字SH验证
        access(1,32'h20000050,32'h44332211,4'b1111);
        access(1,32'h20000050,32'h0000BBAA,4'b0011);
        access(1,32'h20000052,32'hDDCC0000,4'b1100);
        access(1,32'h20000051,0,0);
        access(1,32'h20000052,0,0);
        access(1,32'h20000053,0,0);

        // 合法末尾的SB/SH/SW检验
        store_byte(1199,2);
        access(1,32'h200004AE,32'h01020000,4'b1100);
        access(1,32'h200004AC,32'h01020102,4'b1111);

        // 未选中、读取、越界和低于起点的访问不能误写
        access(0,32'h20000050,32'hFFFFFFFF,4'b1111);
        access(1,32'h20000050,32'hFFFFFFFF,4'b0000);
        access(1,32'h200004B0,32'hFFFFFFFF,4'b1111);
        access(1,32'h20000852,32'hFFFFFFFF,4'b0100);
        access(1,32'h1FFFFFFF,32'hFFFFFFFF,4'b1000);
        check_all_words;

        // 整帧输出验证，检查每个像素的RGB值和HS/VS时序
        access(1,32'h20000050,32'h01020201,4'b1111);
        store_byte(84,8'hA5);
        @(negedge pixel_clk);
        pixel_reset=0;
        for(n=0;n<420000;n=n+1) begin
            @(posedge pixel_clk);
            #1;
            x=n%800;
            y=n/800;
            want_rgb=12'h000;
            if(x<640 && y<480) begin
                index=(y/16)*40+(x/16);
                case(expected[index])
                    1: want_rgb=12'h0F0;
                    2: want_rgb=12'hF00;
                    default: want_rgb=12'h00F;
                endcase
            end
            if({r,g,b} !== want_rgb)
                $fatal(1,"RGB mismatch x=%0d y=%0d got=%h want=%h",x,y,{r,g,b},want_rgb);
            if(hs !== !((x>=656)&&(x<752))) begin
                $fatal(1,"HS mismatch");
            end
            if(vs !== !((y>=490)&&(y<492))) begin
                $fatal(1,"VS mismatch");
            end
        end
        @(negedge pixel_clk);
        pixel_reset=1;
        repeat(3) @(posedge pixel_clk);
        #1;
        if({r,g,b} !== 0 || hs !== 1 || vs !== 1) begin
            $fatal(1,"second reset outputs");
        end
        check_all_words;
        $display("PASS_UNIT: 1024 SB values, SH/SW, zero-wait readback, bounds, full frame, reset retention");
        test_done=1;
        $finish;
    end

    // 超时保护
    initial begin
        #30000000;
        if(!test_done) begin
            $fatal(1,"unit timeout");
        end
    end
endmodule
