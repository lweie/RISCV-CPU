`timescale 1ns/1ps
// Boot the shipped RV32IM firmware with accelerated frame boundaries and
// optional scene fixtures below. All keys and uploads go through the UART
// pin, with selectable accelerated or board timing.
module tb_arcade #(parameter BOARD_BAUD = 0);
    localparam [15:0] ENTER = 16'h0400, ESC = 16'h0800, PAUSE = 16'h1000,
                      DOWN = 16'h0002, LEFT = 16'h0080, RIGHT = 16'h0100,
                      BOTH = 16'h0231; // W + J + Up + (Num1 or comma)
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
    integer samples = 0, total_cycles = 0, pipe_runs = 0, div_runs = 0;
    integer task_cycles [0:4], task_samples [0:4];
    reg [3:0] perf_seen = 0;
    wire [31:0] screen = dut.video.view;
    wire [3583:0] objects = dut.video.objects;
    reg [3583:0] frozen;

    always @(posedge clk) if (!reset) begin
        cycles <= cycles + 1;
        if (cycles > 30000000)
            $fatal(1,"Timeout pc=%h view=%h frame=%0d",dut.pc,screen,dut.frame_no);
        if (dut.uart.overflow || dut.uart.invalid)
            $fatal(1,"UART overflow or framing error at cycle %0d",cycles);
        if (dut.perf_sel && dut.addr[11:0] == 0 && !dut.wstrb) polls <= polls + 1;
        if (dut.video.ctrl_write && dut.addr[11:0]==0 && dut.wdata[2:0]!=7)
            displays <= displays + 1;
        // A speculative fetch is not proof of execution. Count actual EX entries.
        if (dut.cpu.id_ex_valid && dut.cpu.id_ex_pc == 32'h5000)
            launches <= launches + 1;
        // Use hardware stop events, independently of the UI's stored totals.
        // The DIVU workload also stalls the divider; classify by length first.
        if (dut.control && dut.running && !dut.wdata[0] && dut.counters[0]>1000) begin
            if (samples<200) begin
                if (dut.counters[0]>=350000 || !dut.counters[1])
                    $fatal(1,"Invalid workload window at sample %0d",samples);
                if (samples/40==2 && !dut.counters[5])
                    $fatal(1,"Division workload did not exercise the divider");
                task_cycles[samples/40] <= task_cycles[samples/40] + dut.counters[0];
                task_samples[samples/40] <= task_samples[samples/40] + 1;
                total_cycles <= total_cycles + dut.counters[0];
            end
            samples <= samples+1;
        end else if (dut.control && dut.running && !dut.wdata[0] && dut.counters[5]!=0) begin
            if (dut.counters[5]!==33) $fatal(1,"Unexpected divider stall count");
            div_runs <= div_runs+1;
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
            pipe_runs <= pipe_runs+1;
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
            if (cycles-start>20000 && screen[2:0]!=3) $display("Scene tick %0d cycles",cycles-start);
        end
    endtask

    // Optional scene fixtures set positions, pickup type and timer boundaries
    // in simulated RAM. The resident program still executes each tested tick.
    integer player_word, drop_word, tick_word, match_tick_word;
    reg effects = 0;
    task automatic seek_tick(input integer target_tick);
        integer skipped;
        begin
            skipped=target_tick-dut.ram.mem[tick_word];
            if (skipped<0) $fatal(1,"Fixture cannot rewind a round");
            dut.ram.mem[match_tick_word]=dut.ram.mem[match_tick_word]+skipped;
            dut.ram.mem[tick_word]=target_tick;
        end
    endtask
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

    task automatic check_number(input integer row, last, value);
        string digits;
        begin
            digits=$sformatf("%0d",value);
            check_text(row,last+1-digits.len(),digits);
        end
    endtask

    // The earlier fixtures establish a P1 round win and a timeout draw.
    // Give P1 the second win through the actual game loop, then verify that
    // only an explicit rematch clears the final score and starts a new game.
    task automatic check_match_results;
        integer i;
        reg [31:0] final_view;
        begin
            press(ENTER,1);
            check_text(0,4,"1");
            check_text(0,26,"0");
            // Cell (2,1) is open on every generated map, next to P1's spawn.
            dut.ram.mem[player_word+10]=96*256;
            dut.ram.mem[player_word+11]=96*256;
            give_item(3);
            if (objects[41:32]!==96 || objects[50:42]!==96 || objects[24:19]!==0)
                $fatal(1,"Unexpected final-round fixture");
            press(16'h10,1);
            repeat (30) frame();
            if (objects[32+26]!==1 || screen[2:0]!==1)
                $fatal(1,"Missing final defeat animation");
            repeat (44) frame();
            if (screen[2:0]!==1 || screen[8] || objects[63:60]!==14)
                $fatal(1,"Summary interrupted the defeat animation");
            frame();
            if (screen[2:0]!==5 || screen[9]!==0 || screen[17:16]!==2 ||
                screen[19:18]!==0 || screen[8]!==0)
                $fatal(1,"Expected P1 match victory 2-0, got %h",screen);
            check_text(2,14,"TANK BATTLE");
            check_text(4,6,"P1 WINS!");
            check_text(16,7,"WINNER");
            check_text(16,26,"RUNNER UP");
            check_number(22,7,3);
            check_number(22,19,1);
            // Three minutes for the timeout plus two short rounds. Summary
            // and animation frames are not included in the match clock.
            check_text(22,30,"3:0");
            if (dut.ram.mem[match_tick_word]<10800 || dut.ram.mem[match_tick_word]>=11400)
                $fatal(1,"Inconsistent match clock");
            check_text(26,13,"ENTER REMATCH");
            check_text(28,16,"ESC MENU");
            snapshot("results");
            final_view=screen;
            for (i=0;i<61;i=i+1) begin
                frame();
                if (screen!==final_view) $fatal(1,"Summary timed out at tick %0d",i);
            end
            press(PAUSE,5);
            if (screen!==final_view) $fatal(1,"Pause altered the match summary");
            check_text(4,6,"P1 WINS!");
            press(ENTER,1);
            check_text(0,4,"0");
            check_text(0,26,"0");
            check_text(0,17,"180 S");
            if (screen[8] || objects[32+26] || objects[26] || objects[384+:128]!==0 ||
                dut.ram.mem[match_tick_word]!==0)
                $fatal(1,"Rematch retained old match state");
            // Reverse the outcome in the rematch. Skip idle play, then use
            // the open neighbouring spawn cell and real keyboard packets.
            for (i=0;i<3;i=i+1) begin
                seek_tick(i==0 ? 48*60 : i==1 ? 56*60 : 37*60);
                if (i==0) begin
                    dut.ram.mem[player_word+10]=96*256;
                    dut.ram.mem[player_word+11]=96*256;
                    press(16'h0010,1);
                end else begin
                    dut.ram.mem[player_word]=544*256;
                    dut.ram.mem[player_word+1]=416*256;
                    press(16'h0200,1);
                end
                repeat (52) frame();
                if (i<2) begin
                    if (!screen[8] || screen[2:0]!==1) $fatal(1,"Expected round result");
                    press(ENTER,1);
                end
            end
            if (screen[2:0]!==5 || !screen[9] || screen[17:16]!==1 || screen[19:18]!==2)
                $fatal(1,"Expected P2 match victory 1-2, got %h",screen);
            check_text(4,6,"P2 WINS!");
            check_text(16,6,"RUNNER UP");
            check_text(16,27,"WINNER");
            check_number(22,7,3);
            check_number(22,19,0);
            check_text(22,29,"02:21");
            snapshot("results_p2");
            // The caller sends Esc next, from this page in the effects run.
            $display("PASS_TANK_RESULTS P1 2-0 draw=1 hold=61 rematch=0-0 P2 1-2 draw=0");
        end
    endtask

    // Exercise ordinary shots after all captures, so these extra frames
    // cannot change the seeds or contents of any reference screen.
    task automatic check_normal_dots;
        integer i;
        begin
            press(ENTER,1);
            // The right perimeter is present on every map. At x=619 the
            // dot is exactly 12 pixels from P1, still safe until it bounces.
            dut.ram.mem[player_word]=607*256;
            press(16'h0010,1);
            for (i=1;i<=3;i=i+1) begin
                if (i>1) frame();
                if (objects[9:0]!==607 || objects[26] || objects[58] ||
                    !objects[64+19] || objects[64+:10]!==607+4*i)
                    $fatal(1,"Outbound shot should be safe at tick %0d",i);
                check_text(0,6,"4/5");
            end
            frame();
            if (objects[26]!==1 || objects[58]!==0 || objects[64+:320]!==0)
                $fatal(1,"Expected self-hit on the first bounce at radius 12");
            check_text(0,4,"0");
            check_text(0,26,"1");
            check_text(0,6,"5/5");

            // A fresh shot from spawn can still hit P2 before any bounce.
            press(16'h2000,1);
            dut.ram.mem[player_word+10]=96*256;
            dut.ram.mem[player_word+11]=96*256;
            press(16'h0010,1);
            repeat (3) frame();
            if (objects[26] || objects[58] || objects[64+:10]!==80)
                $fatal(1,"Direct shot did not cross the open spawn corridor");
            frame();
            if (objects[26]!==0 || objects[58]!==1 || objects[64+:320]!==0)
                $fatal(1,"Direct shot missed P2 at radius 12");
            check_text(0,4,"1");
            check_text(0,26,"0");
            check_text(0,6,"5/5");

            press(16'h2000,1);
            if (screen[8] || objects[26] || objects[58] || objects[64+:320]!==0 ||
                objects[9:0]!==64 || objects[41:32]!==576 ||
                dut.ram.mem[tick_word]!==0 || dut.ram.mem[match_tick_word]!==0)
                $fatal(1,"Reset retained previous round state");
            check_text(0,4,"0");
            check_text(0,26,"0");
            check_text(0,6,"5/5");
            check_text(0,28,"5/5");
            check_text(0,17,"180 S");
            press(ESC,0);
            $display("PASS_NORMAL_DOTS outbound safe, bounce self-hit, direct hit, slots, reset");
        end
    endtask

    // An axial RAY traverses its owner's spawn on every return trip,
    // regardless of where the generated corridor ends. P2 is on another row.
    task automatic check_ray_self_hit;
        integer shielded;
        begin
            press(ENTER,1);
            for (shielded=0;shielded<=1;shielded=shielded+1) begin
                if (shielded[0]) give_item(1);
                give_item(4);
                if (objects[9:0]!==64 || objects[18:10]!==96 || objects[24:19]!==0 ||
                    objects[50:42]!==416 || objects[25]!==shielded[0])
                    $fatal(1,"Unexpected RAY spawn or shield state");
                press(16'h0010,1);
                // The first two reflected spans both cross x=64. A shield
                // must absorb the entire event, not just the first crossing.
                if (!objects[2048+31] || !objects[2048+96+31] || !objects[2048+192+31] ||
                    objects[2048+32+:10]<=64 || objects[2048+96+32+:10]>=64 ||
                    objects[2048+192+32+:10]<=64)
                    $fatal(1,"RAY did not cross P1 on successive reflections");
                if (objects[25]!==0 || objects[26]!== !shielded[0] || objects[58]!==0)
                    $fatal(1,"Incorrect reflected RAY result, shield=%0d",shielded);
                check_text(0,4,"0");
                check_text(0,26,shielded[0] ? "0" : "1");
                frame();
                if (objects[2048+:1536]!==0 || objects[25]!==0 ||
                    objects[26]!== !shielded[0] || objects[58]!==0)
                    $fatal(1,"RAY persisted or repeated a hit on the next frame");
                press(16'h2000,1);
                if (objects[25] || objects[26] || objects[58] || objects[2048+:1536]!==0 ||
                    dut.ram.mem[match_tick_word]!==0)
                    $fatal(1,"Reset retained RAY state");
                check_text(0,4,"0");
                check_text(0,26,"0");
            end
            press(ESC,0);
            $display("PASS_RAY_SELF_HIT P2 scores, one frame, one shield per activation, reset");
        end
    endtask

    task automatic check_fixed(input integer row, last, hundredths);
        begin
            check_number(row,last-3,hundredths/100);
            check_text(row,last-2,".");
            check_number(row,last-1,(hundredths/10)%10);
            check_number(row,last,hundredths%10);
        end
    endtask

    task automatic check_overview(input integer done);
        integer i, row, c;
        begin
            if (screen[9]!==0) $fatal(1,"Expected benchmark page");
            check_text(4,6,"BENCHMARK");
            check_number(23,34,done/2);
            check_text(23,35,"%");
            for (i=0;i<26;i=i+1)
                if (i<done*26/200) check_text(23,3+i,"#");
                else check_text(23,3+i,"=");
            for (i=0;i<=5;i=i+1) begin
                row=11+2*i;
                if (i<done/40 || done==200) begin
                    if (i==5) c=total_cycles;
                    else begin
                        if (task_samples[i]!==40) $fatal(1,"Task %0d missing samples",i);
                        c=task_cycles[i];
                    end
                    check_number(row,22,c);
                    check_fixed(row,29,(c+126)/252);
                    check_text(row,32,"PASS");
                end else if (i==done/40) check_text(row,32,"RUN");
                else check_text(row,32,"--");
            end
        end
    endtask

    task automatic check_benchmark;
        integer i, row, c, miss, stalls;
        begin
            press(ENTER,3);
            if (perf_seen!==4'hf || pipe_runs!=4 || div_runs!=1 || samples!=0)
                $fatal(1,"Missing benchmark cases %b or unexpected samples",perf_seen);
            check_overview(0);
            for (i=1;i<=200;i=i+1) begin
                // Browse with D and A while the division task is running.
                if (i==85) begin
                    press(16'h0008,3);
                    if (screen[9]!==1) $fatal(1,"D did not select pipeline");
                end else if (i==90) begin
                    press(16'h0004,3);
                    check_overview(i);
                end else frame();
                if (samples!==i) $fatal(1,"Expected %0d samples, got %0d",i,samples);
                if (i%40==0) begin
                    check_overview(i);
                    $display("BENCH task=%0d samples=40 cycles=%0d",i/40-1,task_cycles[i/40-1]);
                end
                if (i==80) snapshot("progress");
            end
            snapshot("perf");
            press(RIGHT,3);
            if (screen[9]!==1) $fatal(1,"Pipeline page not selected");
            check_text(4,6,"PIPELINE");
            for (i=0;i<4;i=i+1) begin
                row=11+2*i;
                miss=i<2 ? 99 : 2;
                stalls=i%2 ? 0 : 100;
                c=402+2*miss+stalls;
                check_number(row,14,c);
                check_fixed(row,20,(c*1000+126)/252);
                check_number(row,25,miss);
                check_number(row,30,stalls);
                check_number(row,36,5050);
            end
            check_text(20,3,"MUL/DIV");
            check_text(20,12,"PASS");
            check_text(20,22,"DIV WAIT");
            check_number(20,35,33);
            check_text(22,5,"SAVE 42.0%   1.72X   BHT 98.0%");
            snapshot("pipeline");
            press(LEFT,3);
            check_overview(200);
            if (samples!=200 || pipe_runs!=4 || div_runs!=1)
                $fatal(1,"Switching benchmark pages reran timed code");
            press(ENTER,3);
            check_overview(0);
            if (samples!=200 || pipe_runs!=8 || div_runs!=2)
                $fatal(1,"Enter did not restart benchmark");
            frame();
            if (samples!=201) $fatal(1,"Retest did not resume sampling");
        end
    endtask

    integer init_i;
    initial begin
        for (init_i=0;init_i<5;init_i=init_i+1) begin
            task_cycles[init_i]=0;
            task_samples[init_i]=0;
        end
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
            if (!$value$plusargs("MATCH_TICKS=%d",match_tick_word))
                $fatal(1,"Effects fixtures need +MATCH_TICKS=<linker word address>");
            effects=1;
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
            seek_tick(898);
            frame();
            if (objects[384+:128]!==0) $fatal(1,"Early pickup");
            press(PAUSE,1); frame(); press(PAUSE,1);
            if (dut.ram.mem[tick_word]!==899 || objects[384+:128]!==0)
                $fatal(1,"Pause advanced timer");
            frame();
            check_text(0,17,"165 S");
            check_pickups(1);
            snapshot("pickup");
            seek_tick(1799); frame(); check_pickups(2);
            seek_tick(2699); frame(); check_pickups(3);
            seek_tick(3599); frame(); check_pickups(4);
            check_text(0,17,"120 S");
            snapshot("full");
            frozen=objects;
            seek_tick(4499); frame(); check_pickups(4);
            if (objects[384+:128]!==frozen[384+:128]) $fatal(1,"Replaced unclaimed pickup");
            give_item(1); check_pickups(3);
            seek_tick(4799); frame(); check_text(0,17,"100 S");
            seek_tick(4859); frame(); check_text(0,17," 99 S");
            seek_tick(5398); frame(); check_pickups(3);
            frame(); check_pickups(4); check_text(0,17," 90 S");
            if (objects[416+:96]!==frozen[416+:96]) $fatal(1,"Unclaimed items changed on refill");
            seek_tick(10259); frame(); check_text(0,17," 09 S");
            seek_tick(10799); frame(); check_text(0,17," 00 S");
            if (screen[8]!==1) $fatal(1,"No draw at 180 seconds");
            $display("PASS_PICKUP_TIMER 180s, 15s cadence, four distinct items, cap, refill, pause, timeout");
            check_match_results();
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
        check_benchmark();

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
        if (effects) begin
            check_normal_dots();
            check_ray_self_hit();
        end
        $display("PASS_ARCADE cycles=%0d",cycles);
        $finish;
    end
endmodule
