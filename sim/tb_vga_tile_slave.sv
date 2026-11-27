`timescale 1ns/1ps
// VGA独立验证，存储器引用和访问预期尚待适配当前接口。

module tb_vga_tile_slave;
    reg cpu_clk=0, pixel_clk=0, pixel_reset=1;
    reg fb_sel=0;
    reg [31:0] bus_addr=0, bus_wdata=0;
    reg [3:0] bus_wstrb=0;
    reg test_done=0;
    wire [3:0] r,g,b;
    wire hs,vs;
    // 参考图块表。
    reg [7:0] expected [0:1199];
    integer i,n,x,y,index,active_count,hs_count,vs_count;
    reg [11:0] want_rgb;
    // 模拟CPU与像素时钟。
    always #5 begin
        if(test_done) $finish;
        else cpu_clk=~cpu_clk;
    end
    always #19.841 pixel_clk=~pixel_clk;
    vga_tile_slave dut(
        .cpu_clk(cpu_clk),.pixel_clk(pixel_clk),.pixel_reset(pixel_reset),
        .fb_sel(fb_sel),.bus_addr(bus_addr),.bus_wdata(bus_wdata),
        .bus_wstrb(bus_wstrb),.vga_r(r),.vga_g(g),.vga_b(b),
        .vga_hs(hs),.vga_vs(vs)
    );
    // 模拟一次总线访问。
    task access;
        input sel;
        input [31:0] addr,data;
        input [3:0] strb;
        begin
            @(negedge cpu_clk);
            fb_sel=sel; bus_addr=addr; bus_wdata=data; bus_wstrb=strb;
            @(posedge cpu_clk); #1;
            @(negedge cpu_clk);
            fb_sel=0; bus_wstrb=0;
        end
    endtask
    // 模拟SB并检查结果。
    task store_byte;
        input integer offset;
        input [7:0] value;
        reg [31:0] shifted;
        reg [3:0] mask;
        begin
            shifted={24'd0,value} << (8*(offset%4));
            mask=4'b0001 << (offset%4);
            access(1,32'h20000000+offset,shifted,mask);
            expected[offset]=value;
            if(dut.tile_mem[offset] !== value)
                $fatal(1,"SB write mismatch offset=%0d",offset);
        end
    endtask
    initial begin
        for(i=0;i<1200;i=i+1) expected[i]=0;

        repeat(3) @(posedge pixel_clk);
        #1;
        if({r,g,b} !== 12'h000 || hs !== 1 || vs !== 1)
            $fatal(1,"reset outputs");
        for(i=0;i<1200;i=i+1)
            if(dut.tile_mem[i] !== 8'd0)
                $fatal(1,"initial tile must be blue, index=%0d",i);
        // 测试字节通道和末尾图块。
        store_byte(80,1);
        store_byte(81,2);
        store_byte(82,2);
        store_byte(83,1);
        store_byte(1199,2);
        store_byte(84,8'hA5);
        // 旧版访问过滤预期，待适配。
        access(0,32'h20000052,32'h00010000,4'b0100);
        access(1,32'h20000052,32'hFFFFFFFF,4'b0000);
        access(1,32'h20000052,32'hFFFFFFFF,4'b0010);
        access(1,32'h20000054,32'hFFFFFFFF,4'b1111);
        access(1,32'h20000058,32'h0000FFFF,4'b0011);
        access(1,32'h200004B0,32'h00000001,4'b0001);
        access(1,32'h20000852,32'h00010000,4'b0100);
        access(1,32'h1FFFFFFF,32'h01000000,4'b1000);
        for(i=0;i<1200;i=i+1)
            if(dut.tile_mem[i] !== expected[i])
                $fatal(1,"invalid access changed tile %0d",i);
        @(negedge pixel_clk); pixel_reset=0;
        active_count=0; hs_count=0; vs_count=0;
        // 检查整帧颜色和同步。
        for(n=0;n<420000;n=n+1) begin
            @(posedge pixel_clk); #1;
            x=n%800; y=n/800;
            want_rgb=12'h000;
            if(x<640 && y<480) begin
                active_count=active_count+1;
                index=(y/16)*40+(x/16);
                case(expected[index])
                    1: want_rgb=12'h0F0;
                    2: want_rgb=12'hF00;
                    default: want_rgb=12'h00F;
                endcase
            end
            if({r,g,b} !== want_rgb)
                $fatal(1,"RGB mismatch x=%0d y=%0d got=%h expected=%h",x,y,{r,g,b},want_rgb);
            if(hs !== !((x>=656)&&(x<752)))
                $fatal(1,"HS mismatch x=%0d y=%0d",x,y);
            if(vs !== !((y>=490)&&(y<492)))
                $fatal(1,"VS mismatch x=%0d y=%0d",x,y);
            if(!hs) hs_count=hs_count+1;
            if(!vs) vs_count=vs_count+1;
        end
        if(active_count!=307200 || hs_count!=50400 || vs_count!=1600)
            $fatal(1,"frame counts");
        // 检查复位后数据保留。
        @(negedge pixel_clk); pixel_reset=1;
        repeat(3) @(posedge pixel_clk);
        #1;
        if({r,g,b} !== 0 || hs !== 1 || vs !== 1)
            $fatal(1,"second reset outputs");
        for(i=0;i<1200;i=i+1)
            if(dut.tile_mem[i] !== expected[i])
                $fatal(1,"video reset changed tile RAM");
        $display("PASS_UNIT: all byte lanes, bounds, ignored accesses, 420000 pixels, HS/VS, reset retention");
        test_done=1;
        $finish;
    end
    // 超时保护。
    initial begin #30000000; if(!test_done) $fatal(1,"unit timeout"); end
endmodule
