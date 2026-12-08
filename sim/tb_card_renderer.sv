`timescale 1ns / 1ps
// MMIO fields are in the same byte order as the host replay in test_cards.c.
module tb_card_renderer;
    reg [9:0] x, y;
    reg [511:0] data;
    wire [11:0] rgb;
    reg [11:0] hero;
    card_renderer dut(.x(x), .y(y), .data(data), .rgb(rgb));
    task pixel(input integer px, py, input [11:0] expected);
        begin
            x = px; y = py; #1;
            if (rgb !== expected)
                $fatal(1,"card pixel %0d,%0d expected %h got %h",px,py,expected,rgb);
        end
    endtask
    task letter(input integer px, py, input [7:0] expected);
        begin
            x = px; y = py; #1;
            if (dut.scene.labels.ascii !== expected)
                $fatal(1,"card prompt at %0d,%0d expected %c",px,py,expected);
        end
    endtask
    initial begin
        data = {320'd0,32'h00140000,32'h030cb0b0,32'h05020303,
                32'h00000c12,32'h00010201,32'h02000001};
        pixel(35,22,12'heee);
        pixel(416,106,12'h012);
        pixel(220,254,12'h6ba);
        pixel(160,303,12'hec6);
        pixel(40,351,12'hdb7);
        letter(104,62,"A");
        letter(128,62,"D");
        letter(236,62,"F");
        letter(260,62,"E");
        letter(416,62,"S");
        x = 158; y = 116; #1;
        hero = rgb;
        if (hero === 12'h012 || ^hero === 1'bx) $fatal(1,"hero missing");
        data[165:160] = 32;
        pixel(190,116,hero);
        data[184] = 1; #1;
        if (rgb[11:8] !== 4'hf || rgb === hero) $fatal(1,"hit FX missing");
        data[186] = 1;
        pixel(76,134,12'h4f6);
        data[187] = 1;
        pixel(88,170,12'h6df);
        data[189] = 1;
        pixel(160,303,12'hf44);
        data[143:136] = 88;
        pixel(479,254,12'hc67);
        pixel(480,254,12'h234);
        data[2:0] = 5;
        pixel(424,351,12'h012);
        letter(60,405,"F");
        letter(260,462,"A");
        data[2:0] = 0;
        letter(224,62,"F");
        data[2:0] = 3;
        letter(230,462,"F");
        $display("PASS_CARD_RENDERER");
        $finish;
    end
endmodule
