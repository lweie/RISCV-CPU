`timescale 1ns/1ps

// Exercise the real CPU program via the serial input and VGA output.
module tb_keyboard_vga;
    localparam realtime HALF_PERIOD_NS = 5.0e8 / 25_200_000;
    localparam realtime BIT_NS = 1.0e9 / 115_200;
    localparam [11:0] BLUE = 12'h00F, RED = 12'hF00;

    reg clk = 0;
    reg cpu_reset = 1;
    reg pixel_reset = 1;
    reg rx = 1;
    wire [3:0] r, g, b;
    wire hs, vs;
    integer row, col;

    always #(HALF_PERIOD_NS) clk = ~clk;
    soc_vga_top #(
        .MEM_INIT_FILE("keyboard_vga.hex"),
        .RAM_BYTES(16384)
    ) dut (
        .cpu_clk(clk), .pixel_clk(clk),
        .cpu_reset(cpu_reset), .pixel_reset(pixel_reset),
        .uart_rx(rx),
        .vga_r(r), .vga_g(g), .vga_b(b), .vga_hs(hs), .vga_vs(vs)
    );

    // Checking every tile catches stale red blocks and accidental wide stores.
    task automatic check_screen(input integer x, input integer y);
        integer i;
        reg [7:0] actual, expected;
        begin
            for (i = 0; i < 1200; i = i + 1) begin
                actual = dut.u_vga.tile_words[i/4][(i%4)*8 +: 8];
                expected = (i == y*40 + x) ? 8'd2 : 8'd0;
                if (actual !== expected)
                    $fatal(1, "tile (%0d,%0d) = %h, expected %h with cursor at (%0d,%0d)",
                           i%40, i/40, actual, expected, x, y);
            end
        end
    endtask

    task automatic boot;
        begin
            cpu_reset = 1;
            pixel_reset = 1;
            repeat (8) @(negedge clk);
            cpu_reset = 0;
            pixel_reset = 0;
            // Allow the program to repaint the screen after a warm reset.
            repeat (20000) @(negedge clk);
            check_screen(20, 15);
        end
    endtask

    task automatic press(input [7:0] key, input integer x, input integer y);
        integer bit_no;
        begin
            // UART 8N1, LSB first. The serial timing is independent of clk.
            rx = 0;
            #(BIT_NS);
            for (bit_no = 0; bit_no < 8; bit_no = bit_no + 1) begin
                rx = key[bit_no];
                #(BIT_NS);
            end
            rx = 1;
            #(BIT_NS);
            repeat (256) @(negedge clk);
            check_screen(x, y);
        end
    endtask

    task automatic check_pixel(input [11:0] expected);
        begin
            @(negedge clk);
            if ({r,g,b} !== expected)
                $fatal(1, "VGA RGB = %h, expected %h", {r,g,b}, expected);
        end
    endtask

    initial begin
        boot();
        press("w", 20, 14);
        press("A", 19, 14);
        press("x", 19, 14);
        press("s", 19, 15);
        press("D", 20, 15);
        press("a", 19, 15);
        press("W", 19, 14);
        press("S", 19, 15);
        press("d", 20, 15);
        press("d", 21, 15);
        press("r", 20, 15);

        for (row = 14; row >= 0; row = row - 1)
            press("w", 20, row);
        press("w", 20, 0);

        // Restart only the scanner. Its first registered pixel is (0,0).
        // Check the entire red run [320,335] and both blue neighbors.
        pixel_reset = 1;
        repeat (3) @(negedge clk);
        pixel_reset = 0;
        repeat (319) @(negedge clk);
        check_pixel(BLUE);
        repeat (16) check_pixel(RED);
        check_pixel(BLUE);

        for (col = 19; col >= 0; col = col - 1) press("A", col, 0);
        press("a", 0, 0);
        for (row = 1; row <= 29; row = row + 1) press("s", 0, row);
        press("S", 0, 29);
        for (col = 1; col <= 39; col = col + 1) press("D", col, 29);
        press("d", 39, 29);
        press("R", 20, 15);
        press("d", 21, 15);
        boot();
        $display("PASS_KEYBOARD_VGA: CPU, UART, WASD/wasd, ignored key, r/R, all four edges, RGB, warm reset");
        $finish;
    end

    initial begin
        #25000000;
        $fatal(1, "keyboard/VGA simulation timed out");
    end
endmodule
