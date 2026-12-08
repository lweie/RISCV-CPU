`timescale 1ns/1ps
module tb_tank_renderer;
    reg [9:0] x,y;
    reg [2047:0] data;
    wire [11:0] rgb;
    reg [31:0] fingerprint [0:63];
    reg [31:0] hash;
    reg [19:0] left_mask, top_mask;
    reg [11:0] colors [0:3];
    integer i,j,k,painted;
    tank_renderer dut(.x(x), .y(y), .data(data), .rgb(rgb));

    task pixel(input integer px,py,input [11:0] expected);
        begin
            x=px; y=py; #1;
            if (rgb !== expected)
                $fatal(1,"tank pixel (%0d,%0d) expected %h got %h",px,py,expected,rgb);
        end
    endtask

    initial begin
        data=0;
        // Two different maps at identical scan positions, including end caps.
        for (k=0; k<2; k=k+1) begin
            for (i=0; i<14; i=i+1) begin
                left_mask = i==13 ? 0 : ((20'ha2651 >> (i%6)) ^ {20{k[0]}}) | 20'h80001;
                top_mask = (i==0 || i==13) ? 20'h7ffff :
                           ((20'h41023 >> (i%5)) ^ {20{k[0]}}) & 20'h7ffff;
                data[1024+64*i+:20]=left_mask;
                data[1056+64*i+:20]=top_mask;
                for (j=0; j<20; j=j+1) begin
                    if (i<13) pixel(16+32*j,64+32*i,left_mask[j] ? 12'h334 : 12'heed);
                    if (j<19) pixel(32+32*j,48+32*i,top_mask[j] ? 12'h334 : 12'heed);
                end
            end
        end
        pixel(14,46,12'h334);
        pixel(625,465,12'h334);
        pixel(626,465,12'heed);
        data=0;
        data[1025]=1;
        pixel(48,80,12'h334);
        pixel(48,82,12'heed);
        data=0;
        data[1056]=1;
        pixel(48,48,12'h334);
        pixel(50,48,12'heed);
        data=0;
        data[31:0]=64+(96<<10);
        data[63:32]=576+(416<<10)+(32<<19);
        pixel(64,96,12'hf82);
        pixel(576,416,12'h38e);
        pixel(59,72,12'h932);
        pixel(571,392,12'h147);
        pixel(74,96,12'h223);
        data[24:19]=16;
        pixel(64,106,12'h223);
        data[24:19]=32;
        pixel(53,96,12'h223);
        data[24:19]=48;
        pixel(64,85,12'h223);

        // Check that every orientation yields a different full-colour sprite.
        for (i=0; i<64; i=i+1) begin
            data[24:19]=i;
            hash=0;
            painted=0;
            for (j=0; j<32*32; j=j+1) begin
                x=48+j%32;
                y=80+j/32;
                #1;
                if (^rgb === 1'bx) $fatal(1,"bad heading %0d",i);
                hash = (hash * 32'd16777619) ^ rgb;
                if (rgb!=12'heed) painted=painted+1;
            end
            if (painted<200 || painted>380) $fatal(1,"heading %0d size %0d",i,painted);
            for (k=0; k<i; k=k+1)
                if (hash===fingerprint[k]) $fatal(1,"repeated heading %0d at %0d",k,i);
            fingerprint[i]=hash;
        end
        data[25]=1;
        pixel(50,96,12'h0a9);
        data[27]=1;
        pixel(64,96,12'hff5);

        // Four differently coloured icons and all ten simultaneous dots.
        colors[0]=12'h098; colors[1]=12'he36; colors[2]=12'hf70; colors[3]=12'h85e;
        for (i=0; i<4; i=i+1) begin
            data[384+32*i+:32]=(200+i*40)+(224<<10)+((i+1)<<19);
            pixel(200+i*40,224,colors[i]);
            pixel(192+i*40,224,colors[i]);
            pixel(192+i*40,216,12'heed);
        end
        for (i=0; i<10; i=i+1) begin
            data[64+32*i+:32]=(128+i*16)+(288<<10)+(1<<19);
            pixel(128+i*16,288,12'h112);
            pixel(130+i*16,290,12'heed);
        end
        // Same marker position before and after the visibility flag clears.
        for (i=0; i<4; i=i+1) begin
            data[512+32*i+:32]=(128+i*64)+(352<<10)+(1<<19);
            pixel(128+i*64,352,12'hf35);
            data[512+32*i+19]=0;
            pixel(128+i*64,352,12'heed);
            data[512+32*i+20]=1;
            pixel(128+i*64,352,12'hfff);
            data[512+32*i+21+:4]=13;
            pixel(170+i*64,352,12'hba9);
            pixel(171+i*64,352,12'heed);
            data[512+32*i+:32]=0;
        end
        // A tilted grey stamp replaces the actor and nameplate, then stays.
        data[26]=1;
        pixel(64,96,12'hddd);
        pixel(59,72,12'heed);
        data[31:28]=1; pixel(64,96,12'hccc);
        data[31:28]=2; pixel(64,96,12'hbbb);
        data[31:28]=3; pixel(64,96,12'haaa);
        for (i=4;i<=15;i=i+1) begin
            data[31:28]=i;
            pixel(64,96,12'h999);
            pixel(65,92,12'h999);
            pixel(62,100,12'h999);
            pixel(60,95,12'h999);
            pixel(67,97,12'h999);
            pixel(60,97,12'hccc);
            pixel(67,95,12'hccc);
            pixel(59,84,12'hccc);
            pixel(59,108,12'heed);
            pixel(68,84,12'heed);
            pixel(68,108,12'hccc);
        end
        pixel(86,96,12'heed);
        data[9:0]=48;
        data[1089]=1;
        pixel(48,96,12'h334);
        pixel(51,97,12'h999);
        $display("PASS_TANK_RENDERER 64 headings, 2 maps, 10 dots, 4 icons, 4 markers, death stamp");
        $finish;
    end
endmodule
