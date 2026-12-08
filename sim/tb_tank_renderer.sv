`timescale 1ns/1ps
module tb_tank_renderer;
    reg [9:0] x,y;
    reg [511:0] data;
    wire [11:0] rgb;
    reg [31:0] hash;
    reg [39:0] row;
    integer i,j;
    tank_renderer dut(.x(x), .y(y), .data(data), .rgb(rgb));
    task pixel(input integer px,py,input [11:0] expected);
        begin
            x=px; y=py; #1;
            if (rgb !== expected) $fatal(1,"tank pixel (%0d,%0d) expected %h got %h",px,py,expected,rgb);
        end
    endtask
    initial begin
        data=0;
        hash=0;
        for (i=0; i<14; i=i+1) begin
            row=dut.walls(i);
            hash={hash[26:0],hash[31:27]}^row[39:20];
            hash={hash[26:0],hash[31:27]}^row[19:0];
            for (j=0; j<20; j=j+1) begin
                if (i<13) pixel(16+32*j,64+32*i,row[20+j] ? 12'h334 : 12'heed);
                if (j<19) pixel(32+32*j,48+32*i,row[j] ? 12'h334 : 12'heed);
            end
        end
        if (hash!==32'h4f6583d8) $fatal(1,"map differs from C test");
        pixel(14,46,12'h334);
        pixel(625,465,12'h334);
        pixel(626,465,12'heed);
        data[31:0]=32'h18040;
        data[63:32]=32'h268240;
        data[287:256]=32'hc0140;
        pixel(64,96,12'hf82);
        pixel(576,416,12'h38e);
        pixel(59,75,12'h932);
        pixel(59,79,12'h932);
        pixel(60,79,12'heed);
        pixel(571,395,12'h147);
        pixel(320,256,12'he36);
        pixel(315,251,12'hfff);
        pixel(74,96,12'h223);
        data[21:19]=2;
        pixel(64,106,12'h223);
        for (i=0; i<8; i=i+1) begin
            data[21:19]=i;
            pixel(64,96,12'hf82);
        end
        data[23]=1;
        pixel(50,96,12'h0a9);
        data[95:64]=32'h98060;
        pixel(96,96,12'h112);
        pixel(94,94,12'heed);
        $display("PASS_TANK_RENDERER");
        $finish;
    end
endmodule
