`timescale 1ns/1ps
// Restore one firmware snapshot and capture one cycle-accurate VGA frame.
// render_arcade.py normalizes the input and converts RGB888 bytes to PNG.
module tb_arcade_screen;
    reg clk = 0, reset = 1;
    wire [11:0] rgb;
    wire hs, vs;
    wire [31:0] frame_no;
    reg [3583:0] snapshot [0:1201];
    integer i, xx, yy, fd;
    reg [11:0] first_pixel;
    integer varied;
    always #5 clk = ~clk;
    arcade_video dut (
        .clk(clk), .reset(reset), .ctrl_write(1'b0), .text_write(1'b0),
        .addr(32'd0), .wdata(32'd0), .frame_no(frame_no),
        .rgb(rgb), .hs(hs), .vs(vs)
    );

    initial begin
        $readmemh("snapshot.mem", snapshot);
        fd = $fopen("screen.rgb","wb");
        if (!fd) $fatal(1,"cannot write raw RGB");
        repeat (3) @(negedge clk);
        dut.front_view = snapshot[0][31:0];
        dut.front = snapshot[1];
        for (i=0; i<1200; i=i+1)
            dut.display_text[i] = snapshot[2+i][11:0];
        reset = 0;
        // The first active edge reads glyph RAM and latches h/v. RGB/sync
        // for that pair appear together at the following active edge.
        @(negedge clk);
        varied = 0;
        for (yy=0; yy<525; yy=yy+1) begin
            for (xx=0; xx<800; xx=xx+1) begin
                @(negedge clk);
                if (hs !== !(xx>=656 && xx<752) || vs !== !(yy>=490 && yy<492))
                    $fatal(1,"VGA sync mismatch at %0d,%0d",xx,yy);
                if (xx<640 && yy<480) begin
                    if ((^rgb) === 1'bx) $fatal(1,"unknown RGB at %0d,%0d",xx,yy);
                    if (dut.front_view[2:0]==5) begin
                        // The loser label begins half a text cell early. Its R
                        // must use the same shifted coordinate for cell and ink.
                        if (yy==256 && xx==(dut.front_view[9] ? 90 : 410) && rgb!==12'h9ae)
                            $fatal(1,"Broken RUNNER UP glyph alignment");
                        if (yy==102 && xx==(dut.front_view[9] ? 478 : 158) && rgb!==12'hfd5)
                            $fatal(1,"Missing winner crown");
                        if (yy==180 && xx==(dut.front_view[9] ? 476 : 156) &&
                            rgb!==(dut.front_view[9] ? 12'h6cf : 12'hfb5))
                            $fatal(1,"Missing winning score");
                    end
                    if (xx==0 && yy==0) first_pixel = rgb;
                    if (rgb!=first_pixel) varied = 1;
                    $fwrite(fd,"%c%c%c",{2{rgb[11:8]}},{2{rgb[7:4]}},{2{rgb[3:0]}});
                end else if (rgb!==12'h000) $fatal(1,"non-black blanking at %0d,%0d",xx,yy);
            end
        end
        $fclose(fd);
        if (!varied || frame_no!==1) $fatal(1,"constant output or bad frame counter");
        $display("PASS_ARCADE_SCREEN mode=%0d pixels=307200 clocks=420000",dut.front_view[2:0]);
        $finish;
    end
endmodule
