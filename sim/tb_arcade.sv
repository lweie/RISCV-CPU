`timescale 1ns/1ps
// Boot the shipped RV32IM firmware with accelerated frame boundaries and
// optional scene fixtures below. All keys and uploads go through the UART
// pin, with selectable accelerated or board timing.
module tb_arcade #(parameter BOARD_BAUD = 0);
    localparam [15:0] ENTER = 16'h0400, ESC = 16'h0800, PAUSE = 16'h1000,
                      DOWN = 16'h0002, BOTH = 16'h0231; // W + J + Up + (RCtrl or Num1)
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
    wire [3583:0] objects = dut.video.objects;
    reg [3583:0] frozen;

    always @(posedge clk) if (!reset) begin
        cycles <= cycles + 1;
        if (cycles > 3000000)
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
        integer mark,start;
        reg [31:0] previous_view;
        reg [3583:0] previous_objects;
        reg [11:0] previous_hud;
        begin
            mark = displays;
            start = cycles;
            previous_view = screen;
            previous_objects = objects;
            previous_hud = dut.video.text_ram[1];
            dut.video.h = 799;
            dut.video.v = 479;
            while (displays == mark) @(negedge clk);
            idle();
            if (cycles-start>=420000) $fatal(1,"Game tick exceeded one frame");
            if (dut.video.front_view!==previous_view || dut.video.front!==previous_objects ||
                dut.video.display_text[1]!==previous_hud) $fatal(1,"Frame publication mismatch");
            if (cycles-start>20000) $display("Scene tick %0d cycles",cycles-start);
        end
    endtask

    // Optional scene fixtures set positions, pickup type and timer boundaries
    // in simulated RAM. The resident program still executes each tested tick.
    integer player_word, drop_word, tick_word;
    task automatic give_item(input integer item);
        integer idx;
        begin
            idx=drop_word+3*(item-1);
            dut.ram.mem[idx] = objects[9:0];
            dut.ram.mem[idx+1] = objects[18:10];
            dut.ram.mem[idx+2] = 1;
            frame();
            if (objects[(11+item)*32+:32]!==0) $fatal(1,"Pickup not consumed");
        end
    endtask
    task automatic check_pickups(input integer expected);
        integer k, active;
        begin
            active=0;
            for (k=1;k<=4;k=k+1)
                if (objects[(11+k)*32+:32]!==0) begin
                    active=active+1;
                    if (objects[(11+k)*32+19+:3]!==k) $fatal(1,"Pickup type mismatch");
                end
            if (active!=expected) $fatal(1,"Expected %0d pickups, got %0d",expected,active);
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
            $fdisplay(f,"%0896h", objects);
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
        check_text(0,17,"180 S");
        if (objects[384+:128]!==0) $fatal(1,"Pickup present on entry");
        press(BOTH,1);
        if (objects[9:0] !== 66 || objects[41:32] !== 574 ||
            objects[2*32+19] !== 1 || objects[7*32+19] !== 1)
            $fatal(1,"Simultaneous controls failed %h",objects);
        // The released controls must leave both bodies at rest. The two
        // moving dots should now be visible clear of their sprites.
        repeat (5) frame();
        if (objects[9:0] !== 66 || objects[41:32] !== 574 ||
            objects[2*32+:10] !== 90 || objects[7*32+:10] !== 550)
            $fatal(1,"Release or dot movement failed %h",objects);
        snapshot("tanks");
        frozen = objects;
        press(PAUSE,1);
        if (screen[8] !== 1) $fatal(1,"No pause banner");
        press(BOTH,1);
        if (objects !== frozen) $fatal(1,"Game changed while paused");
        press(PAUSE,1);
        if (screen[8] !== 0) $fatal(1,"Failed to resume");
        press(16'h0008,1);
        if (objects[24:19]!==1) $fatal(1,"Expected one 5.625 degree turn");
        press(16'h2000,1);
        if (objects[1024+:896]===frozen[1024+:896]) $fatal(1,"Map did not change");
        if ($value$plusargs("PLAYERS=%d",player_word) &&
            $value$plusargs("DROPS=%d",drop_word) &&
            $value$plusargs("TICKS=%d",tick_word)) begin
            give_item(4);
            // Show a non-axial path so the individual reflected segments
            // can be distinguished in the VGA capture.
            packet(16'h8); repeat (5) frame(); packet(0);
            if (objects[24:19]!==5) $fatal(1,"Unexpected heading before ray");
            press(16'h10,1);
            // 5..7 reflections need 6..8 contiguous spans, all on P1's lane.
            begin : check_ray
                integer k, used;
                used=0;
                for (k=0;k<8;k=k+1) begin
                    if (objects[2048+k*96+31]) begin
                        if (k!=used || objects[2048+k*96+30]) $fatal(1,"Bad RAY span");
                        used=used+1;
                    end else if (objects[2048+k*96+:96]!==0) $fatal(1,"Stale RAY span");
                end
                if (used<6 || used>8 || objects[2816+:768]!==0) $fatal(1,"Invalid RAY length or lane");
                $display("RAY reflections=%0d",used-1);
            end
            snapshot("ray");
            frame();
            if (objects[2048+:1536]!==0) $fatal(1,"Ray lasted longer than one frame");
            packet(16'h4); repeat (5) frame(); packet(0);
            if (objects[24:19]!==0) $fatal(1,"Unexpected heading after ray");
            give_item(2);
            press(16'h10,1);
            if (!objects[512+19]) $fatal(1,"Missing marker");
            snapshot("mine");
            give_item(3);
            press(16'h10,1);
            if (!objects[27] || objects[2048+31]) $fatal(1,"Charge failed");
            snapshot("charge");
            repeat (30) frame();
            if (objects[27] || objects[2048+:32]>>30!=3) $fatal(1,"Missing wide stripe");
            snapshot("laser");
            // Put P2 at the centre of an open cell on the next tick.
            dut.ram.mem[player_word+10]=320*256;
            dut.ram.mem[player_word+11]=96*256;
            frame();
            if (!objects[32+26]) $fatal(1,"No defeat event");
            repeat (12) frame();
            if (objects[63:60]!==4 || screen[8]) $fatal(1,"Death stamp timing");
            snapshot("stamp");
            repeat (33) frame();
            if (screen[8]!==1) $fatal(1,"Missing result overlay");
            repeat (60) frame();
            if (screen[8] || objects[32+26] || objects[41:32]!==576)
                $fatal(1,"No automatic next round");
            check_text(0,4,"1");
            check_text(0,17,"180 S");
            if (objects[384+:128]!==0 || dut.ram.mem[tick_word]!==0)
                $fatal(1,"Pickup timer not reset at new round");
            // Jump to tick 898, then exercise the actual boundary and pause.
            dut.ram.mem[tick_word]=898;
            frame();
            if (objects[384+:128]!==0) $fatal(1,"Early pickup");
            press(PAUSE,1); frame(); press(PAUSE,1);
            if (dut.ram.mem[tick_word]!==899 || objects[384+:128]!==0)
                $fatal(1,"Pause advanced timer");
            frame();
            check_text(0,17,"165 S");
            check_pickups(1);
            snapshot("pickup");
            dut.ram.mem[tick_word]=1799; frame(); check_pickups(2);
            dut.ram.mem[tick_word]=2699; frame(); check_pickups(3);
            dut.ram.mem[tick_word]=3599; frame(); check_pickups(4);
            check_text(0,17,"120 S");
            snapshot("full");
            frozen=objects;
            dut.ram.mem[tick_word]=4499; frame(); check_pickups(4);
            if (objects[384+:128]!==frozen[384+:128]) $fatal(1,"Replaced unclaimed pickup");
            give_item(1); check_pickups(3);
            dut.ram.mem[tick_word]=4799; frame(); check_text(0,17,"100 S");
            dut.ram.mem[tick_word]=4859; frame(); check_text(0,17," 99 S");
            dut.ram.mem[tick_word]=5398; frame(); check_pickups(3);
            frame(); check_pickups(4); check_text(0,17," 90 S");
            if (objects[416+:96]!==frozen[416+:96]) $fatal(1,"Unclaimed items changed on refill");
            dut.ram.mem[tick_word]=10259; frame(); check_text(0,17," 09 S");
            dut.ram.mem[tick_word]=10799; frame(); check_text(0,17," 00 S");
            if (screen[8]!==1) $fatal(1,"No draw at 180 seconds");
            $display("PASS_PICKUP_TIMER 180s, 15s cadence, four distinct items, cap, refill, pause, timeout");
            $display("PASS_TANK_SCENES");
        end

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
