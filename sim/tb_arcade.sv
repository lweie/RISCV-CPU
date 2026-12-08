`timescale 1ns/1ps
// Boot the shipped RV32IM firmware. The only shortcuts are a faster baud
// ratio and stepping the VGA scanner to the next vertical blank. All input,
// including all uploads, goes through the actual UART pin.
module tb_arcade #(parameter BOARD_BAUD = 0);
    localparam [15:0] ENTER = 16'h0400, ESC = 16'h0800, PAUSE = 16'h1000,
                      DOWN = 16'h0002, BOTH = 16'h0231; // W + F + Up + RCtrl
    localparam integer BIT_CYCLES = BOARD_BAUD ? 219 : 20;
    reg clk = 0, reset = 1, rx = 1;
    wire [3:0] r,g,b;
    wire hs,vs;
    always #5 clk = ~clk;
    arcade_soc #(.MEM_INIT_FILE("arcade.hex"), .CLK_HZ(BOARD_BAUD ? 25200000 : 2304000)) dut (
        .clk(clk), .reset(reset), .uart_rx(rx),
        .vga_r(r), .vga_g(g), .vga_b(b), .vga_hs(hs), .vga_vs(vs)
    );

    integer cycles = 0, polls = 0, displays = 0, launches = 0;
    reg [3:0] perf_seen = 0;
    wire [31:0] screen = dut.video.view;
    wire [511:0] objects = dut.video.objects;
    reg [511:0] frozen;

    always @(posedge clk) if (!reset) begin
        cycles <= cycles + 1;
        if (cycles > 1200000)
            $fatal(1,"Timeout pc=%h view=%h frame=%0d",dut.pc,screen,dut.frame_no);
        if (dut.uart.overflow || dut.uart.invalid)
            $fatal(1,"UART overflow or framing error at cycle %0d",cycles);
        if (dut.perf_sel && dut.addr[11:0] == 0 && !dut.wstrb) polls <= polls + 1;
        if (dut.video.ctrl_write && dut.addr[11:0]==0 && dut.wdata[2:0]!=7)
            displays <= displays + 1;
        // A speculative fetch is not proof of execution. Count actual EX entries.
        if (dut.cpu.id_ex_valid && dut.cpu.id_ex_pc == 32'h5000)
            launches <= launches + 1;
        if (dut.control && dut.running && !dut.wdata[0] && dut.counters[5]!=0) begin
            $display("RV32M divider busy cycles=%0d",dut.counters[5]);
        end else if (dut.control && dut.running && !dut.wdata[0]) begin
            $display("PERF static=%b cycles=%0d retired=%0d branches=%0d misses=%0d stalls=%0d",
                     dut.static_branches, dut.counters[0], dut.counters[1],
                     dut.counters[2], dut.counters[3], dut.counters[4]);
            if (dut.counters[1] !== 402 || dut.counters[2] !== 100 ||
                dut.counters[3] !== (dut.static_branches ? 99 : 2) ||
                dut.counters[0] !== (402 + 2*dut.counters[3] + dut.counters[4]) ||
                (dut.counters[4] !== 100 && dut.counters[4] !== 0))
                $fatal(1,"Unexpected benchmark counters");
            perf_seen[{dut.static_branches, |dut.counters[4]}] <= 1;
        end
    end

    // All tasks drive stimuli on falling edges. Wait two consecutive polls
    // after the FIFO empties so the last byte has been parsed by the CPU.
    task automatic idle;
        integer mark;
        begin
            while (dut.uart.count != 0) @(negedge clk);
            mark = polls;
            while (polls < mark + 2) @(negedge clk);
        end
    endtask

    task automatic uart_byte(input [7:0] value);
        integer i;
        begin
            rx = 0;
            repeat (BIT_CYCLES) @(negedge clk);
            for (i=0; i<8; i=i+1) begin
                rx = value[i];
                repeat (BIT_CYCLES) @(negedge clk);
            end
            rx = 1;
            repeat (BIT_CYCLES) @(negedge clk);
        end
    endtask

    task automatic packet(input [15:0] keys);
        begin
            uart_byte(8'ha5);
            uart_byte(keys[7:0]);
            uart_byte(keys[15:8]);
            uart_byte(8'ha5 ^ keys[7:0] ^ keys[15:8]);
            idle();
        end
    endtask

    task automatic frame;
        integer mark;
        begin
            mark = displays;
            dut.video.h = 799;
            dut.video.v = 479;
            while (displays == mark) @(negedge clk);
            idle();
        end
    endtask

    task automatic press(input [15:0] keys, input [2:0] mode);
        begin
            packet(keys);
            frame();
            if (screen[2:0] !== mode)
                $fatal(1,"keys=%h expected mode %d got view=%h",keys,mode,screen);
            packet(0);
        end
    endtask

    task automatic snapshot(input string name);
        integer f,i;
        begin
            f = $fopen({name,".txt"},"w");
            if (!f) $fatal(1,"Cannot open %s.txt",name);
            $fdisplay(f,"%08h", screen);
            $fdisplay(f,"%0128h", objects);
            for (i=0; i<1200; i=i+1) begin
                if (^dut.video.text_ram[i] === 1'bx)
                    $fatal(1,"Uninitialized text cell %0d in %s",i,name);
                $fdisplay(f,"%03h",dut.video.text_ram[i]);
            end
            $fclose(f);
            $display("SCREEN %s cycle=%0d view=%h",name,cycles,screen);
        end
    endtask

    task automatic word_le(input [31:0] value);
        integer i;
        begin
            for (i=0; i<4; i=i+1) uart_byte(value[8*i+:8]);
        end
    endtask

    task automatic upload(input bit good_crc);
        begin
            uart_byte("R"); uart_byte("V"); uart_byte("A"); uart_byte("1");
            word_le(8);
            // IEEE CRC-32 over the eight little-endian bytes below.
            word_le(good_crc ? 32'he13650b2 : 32'he13650b3);
            word_le(32'h02a00513); // addi a0, zero, 42
            word_le(32'h00008067); // ret
            idle();
            frame();
        end
    endtask

    task automatic check_text(input integer row, col, input string value);
        integer i;
        begin
            for (i=0; i<value.len(); i=i+1)
                if (dut.video.text_ram[40*row+col+i][7:0] !== value[i])
                    $fatal(1,"Expected '%s' at row %0d col %0d, got %h at offset %0d",
                           value,row,col,dut.video.text_ram[40*row+col+i],i);
        end
    endtask

    initial begin
        repeat (8) @(negedge clk);
        reset = 0;
        while (screen[2:0] !== 0 && cycles < 20000) @(negedge clk);
        if (screen[5:0] !== 0) $fatal(1,"Boot failed pc=%h view=%h",dut.pc,screen);
        idle();
        snapshot("menu");
        // Corrupt an Enter packet. A bad checksum must not launch a game.
        uart_byte(8'ha5); uart_byte(0); uart_byte(4); uart_byte(8'ha0);
        idle();
        frame();
        if (screen[5:0] !== 0) $fatal(1,"Corrupt key packet accepted");
        press(ENTER,1);
        if (objects[9:0] !== 64 || objects[41:32] !== 576) $fatal(1,"Tank spawn");
        press(BOTH,1);
        if (objects[9:0] !== 66 || objects[41:32] !== 574 ||
            objects[2*32+19] !== 1 || objects[5*32+19] !== 1)
            $fatal(1,"Simultaneous controls failed %h",objects);
        // The released controls must leave both bodies at rest. The two
        // moving dots should now be visible clear of their sprites.
        repeat (5) frame();
        if (objects[9:0] !== 66 || objects[41:32] !== 574 ||
            objects[2*32+:10] !== 90 || objects[5*32+:10] !== 550)
            $fatal(1,"Release or dot movement failed %h",objects);
        snapshot("tanks");
        frozen = objects;
        press(PAUSE,1);
        if (screen[8] !== 1) $fatal(1,"No pause banner");
        press(BOTH,1);
        if (objects !== frozen) $fatal(1,"Game changed while paused");
        press(PAUSE,1);
        if (screen[8] !== 0) $fatal(1,"Failed to resume");

        press(ESC,0);
        press(DOWN,0);
        if (screen[5:4] !== 1) $fatal(1,"Cards not selected");
        press(ENTER,2);
        if (objects[7:0] !== 0) $fatal(1,"Card title");
        press(ENTER,2);
        if (objects[7:0] !== 1 || objects[31:24] !== 2 || objects[79:64] !== 16'h0c12)
            $fatal(1,"Card deal failed %h",objects);
        snapshot("cards");

        press(ESC,0);
        press(DOWN,0);
        if (screen[5:4] !== 2) $fatal(1,"Benchmark not selected");
        press(ENTER,3);
        if (perf_seen !== 4'hf) $fatal(1,"Missing benchmark cases %b",perf_seen);
        check_text(12,32,"5050");
        check_text(14,32,"5050");
        check_text(16,32,"5050");
        check_text(18,32,"5050");
        check_text(20,12,"PASS");
        if (dut.counters[5] !== 33) $fatal(1,"Unexpected divider stall count");
        snapshot("perf");

        press(ESC,0);
        press(DOWN,0);
        if (screen[5:4] !== 3) $fatal(1,"Loader not selected");
        press(ENTER,4);
        uart_byte("R"); uart_byte("V"); uart_byte("A"); uart_byte("1");
        word_le(8193); word_le(0);
        idle();
        frame();
        check_text(16,6,"INVALID SIZE");
        upload(0);
        if (launches !== 0) $fatal(1,"Invalid CRC executed");
        check_text(16,6,"CRC ERROR");
        upload(1);
        if (launches !== 1) $fatal(1,"Expected one program launch, got %0d",launches);
        check_text(16,6,"RETURN 42");
        // Upload software/arcade/sample.S, including its loop and return.
        uart_byte("R"); uart_byte("V"); uart_byte("A"); uart_byte("1");
        word_le(24); word_le(32'habf2f3d8);
        word_le(32'h00000513); word_le(32'h06400293);
        word_le(32'h00550533); word_le(32'hfff28293);
        word_le(32'hfe029ce3); word_le(32'h00008067);
        idle();
        frame();
        if (launches !== 2) $fatal(1,"Sample program did not run");
        check_text(16,6,"RETURN 5050");
        snapshot("loader");
        press(ESC,0);
        if (screen[5:4] !== 3) $fatal(1,"Loader did not preserve selection");
        reset = 1;
        repeat (8) @(negedge clk);
        reset = 0;
        while (screen[2:0] !== 0) @(negedge clk);
        idle();
        if (screen[5:0] !== 0) $fatal(1,"Warm reset failed to restore default selection");
        check_text(10,10,"TANK BATTLE");
        $display("PASS_ARCADE cycles=%0d",cycles);
        $finish;
    end
endmodule
