`timescale 1ns/1ps
module tb_tank_beams;
    reg [9:0] x,y;
    reg [1535:0] data;
    wire [11:0] rgb;
    tank_beams dut(.x(x),.y(y),.data(data),.rgb(rgb));
    task pixel(input integer px,py,input [11:0] expected);
        begin
            x=px; y=py; #1;
            if (rgb!==expected)
                $fatal(1,"pixel %0d %0d expected %h got %h",px,py,expected,rgb);
        end
    endtask
    task span(input integer slot,ax,ay,bx,by,dx,dy,wide);
        begin
            data[slot*96+:32]=32'h80000000 | (wide<<30) | (ay<<10) | ax;
            data[slot*96+32+:32]=(by<<10) | bx;
            data[slot*96+64+:32]=((dy&1023)<<10) | (dx&1023);
        end
    endtask
    initial begin
        data=0;
        pixel(110,96,0);
        span(0,64,96,624,96,256,0,1);
        pixel(110,96,12'hff9);
        pixel(110,93,12'hf65);
        pixel(110,102,12'hb15);
        pixel(110,103,0);
        pixel(57,96,0);
        pixel(625,96,0);
        span(8,240,320,240,48,0,-256,1);
        pixel(240,96,12'h6ff);
        pixel(237,130,12'h38f);
        pixel(246,250,12'h326);
        pixel(247,250,0);
        data=0;
        pixel(110,96,0);
        pixel(240,96,0);
        span(7,144,64,48,160,-181,181,0);
        pixel(100,108,12'hff9);
        pixel(100,109,12'hb15);
        pixel(100,111,0);
        pixel(160,48,0);
        span(15,512,416,336,240,-181,-181,0);
        pixel(350,254,12'h6ff);
        pixel(350,255,12'h326);
        pixel(350,257,0);
        pixel(512,416,12'h6ff);
        data[767:0]=0;
        pixel(100,108,0);
        pixel(512,416,12'h6ff);
        data[1535:768]=0;
        pixel(512,416,0);
        $display("PASS_TANK_BEAMS_RTL");
        $finish;
    end
endmodule
