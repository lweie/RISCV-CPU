`timescale 1ns/1ps
module tb_tank_beams;
    reg [9:0] x,y;
    reg [1535:0] data;
    wire [11:0] rgb;
    wire laser_pixel;
    reg testing_laser;
    tank_beams dut(.x(x),.y(y),.data(data),.rgb(rgb),.laser_pixel(laser_pixel));
    task pixel(input integer px,py,input [11:0] expected);
        begin
            x=px; y=py; #1;
            if (rgb!==expected)
                $fatal(1,"pixel %0d %0d expected %h got %h",px,py,expected,rgb);
            if (laser_pixel !== (testing_laser && expected!=0))
                $fatal(1,"wrong LASER overlay mask at %0d %0d",px,py);
        end
    endtask
    task span(input integer slot,ax,ay,bx,by,dx,dy,wide);
        begin
            data[slot*96+:32]=32'h80000000 | (wide<<30) | (ay<<10) | ax;
            data[slot*96+32+:32]=(by<<10) | bx;
            data[slot*96+64+:32]=((dy&1023)<<10) | (dx&1023);
        end
    endtask
    integer offset, distance_px;
    initial begin
        data=0;
        testing_laser=1;
        pixel(110,96,0);
        span(0,64,96,624,96,256,0,1);
        span(8,240,320,240,48,0,-256,1);
        // Check every pixel of each 33 px LASER cross section, including
        // both transparent neighbours. Each axial step changes d by 256.
        for (offset=-17;offset<=17;offset=offset+1) begin
            distance_px=offset<0 ? -offset : offset;
            pixel(110,96+offset,distance_px<=4 ? 12'hff9 :
                                distance_px<=11 ? 12'hf65 :
                                distance_px<=16 ? 12'hb15 : 12'h000);
            pixel(240+offset,250,distance_px<=4 ? 12'h6ff :
                                 distance_px<=11 ? 12'h38f :
                                 distance_px<=16 ? 12'h326 : 12'h000);
        end
        // The start cap extends 16 px. The opposite end clips to the arena.
        pixel(47,96,0);
        pixel(48,96,12'hff9);
        pixel(624,96,12'hff9);
        pixel(625,96,0);
        pixel(240,337,0);
        pixel(240,336,12'h6ff);
        pixel(240,48,12'h6ff);
        pixel(240,47,0);
        pixel(240,96,12'h6ff);
        data=0;
        testing_laser=0;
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
