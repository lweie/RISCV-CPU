`timescale 1ns/1ps
// 真实CPU执行测试程序，检查读写、复位保护和显示输出。
module tb_soc_vga_top;
    reg cpu_clk=0;
    reg pixel_clk=0;
    reg cpu_reset=1;
    reg pixel_reset=1;
    reg test_done=0;
    wire [3:0] r,g,b;
    wire hs,vs;
    integer seen_load=0;
    always #5 begin
        if(test_done) begin
            $finish;
        end else begin
            cpu_clk=~cpu_clk;
        end
    end
    always #19.841 begin
        pixel_clk=~pixel_clk;
    end
    soc_vga_top #(.MEM_INIT_FILE("cpu_smoke.hex"), .CLK_HZ(100_000_000)) dut(
        .uart_rx(1'b1),
        .cpu_clk(cpu_clk),
        .pixel_clk(pixel_clk),
        .cpu_reset(cpu_reset),
        .pixel_reset(pixel_reset),
        .vga_r(r),
        .vga_g(g),
        .vga_b(b),
        .vga_hs(hs),
        .vga_vs(vs)
    );
    always @(posedge cpu_clk)
        if(!cpu_reset && dut.fb_sel && dut.peripheral_wstrb==0)
            seen_load=seen_load+1;

    initial begin
        repeat(5) @(posedge cpu_clk);
        @(negedge cpu_clk);
        cpu_reset=0;
        //检查写入保护
        wait(dut.fb_sel && dut.peripheral_addr==32'h20000052 &&
             dut.peripheral_wstrb==4'b0100);
        @(negedge cpu_clk);
        cpu_reset=1;
        @(posedge cpu_clk);
        #1;
        if(dut.u_vga.tile_words[20][23:16] !== 0)
            $fatal(1,"reset must suppress pending CPU store");
        repeat(3) @(posedge cpu_clk);
        @(negedge cpu_clk);
        cpu_reset=0;
        repeat(500) @(posedge cpu_clk);
        #1;

        // 检查cpu写入后的存储内容
        if(dut.u_vga.tile_words[20] !== 32'h01020201) begin
            $fatal(1,"CPU SB results");
        end
        if(dut.u_vga.tile_words[21] !== 32'd1) begin
            $fatal(1,"CPU SW result");
        end
        if(dut.u_vga.tile_words[22] !== 32'h00020001) begin
            $fatal(1,"CPU low/high SH results");
        end
        if(dut.u_vga.tile_words[23] !== 32'h80FF8201) begin
            $fatal(1,"CPU pattern write");
        end
        if(dut.u_vga.tile_words[299] !== 32'h02000000) begin
            $fatal(1,"last tile or boundary");
        end

        //检查cpu读取是否正确
        if(seen_load != 9) begin
            $fatal(1,"expected nine VGA loads, got %0d",seen_load);
        end
        if(dut.u_core.u_id_stage.regs[3] !== 32'd2) begin
            $fatal(1,"LBU tile 82");
        end
        if(dut.u_core.u_id_stage.regs[6] !== 32'hFFFFFF82) begin
            $fatal(1,"LB sign extension");
        end
        if(dut.u_core.u_id_stage.regs[7] !== 32'h00000082) begin
            $fatal(1,"LBU zero extension");
        end
        if(dut.u_core.u_id_stage.regs[8] !== 32'hFFFF80FF) begin
            $fatal(1,"LH sign extension");
        end
        if(dut.u_core.u_id_stage.regs[9] !== 32'h000080FF) begin
            $fatal(1,"LHU zero extension");
        end
        if(dut.u_core.u_id_stage.regs[10] !== 32'h80FF8201) begin
            $fatal(1,"LW byte order");
        end
        if(dut.u_core.u_id_stage.regs[11] !== 32'd2) begin
            $fatal(1,"last byte read");
        end
        if(dut.u_core.u_id_stage.regs[12] !== 0) begin
            $fatal(1,"out-of-range read");
        end
        if(dut.u_core.u_id_stage.regs[13] !== 32'h00020001) begin
            $fatal(1,"SH readback");
        end
        if(dut.u_main_memory.memory[64][7:0] !== 1) begin
            $fatal(1,"ordinary RAM routing");
        end

        // 检查像素输出是否正确
        @(negedge pixel_clk);
        pixel_reset=0;
        wait(dut.u_vga.h_q==32 && dut.u_vga.v_q==32);
        #1;
        if({r,g,b} !== 12'hF00) begin
            $fatal(1,"CPU write not visible");
        end
        $display("PASS_SOC: real CPU SB/SH/SW, LB/LBU/LH/LHU/LW, bounds, reset gate, RAM routing and RGB");
        test_done=1;
        $finish;
    end

    // 超时保护
    initial begin
        #30000000;
        if(!test_done) begin
            $fatal(1,"SoC timeout");
        end
    end
endmodule
