`timescale 1ns/1ps
// CPU与VGA对接验证，测试层次和读写预期尚待更新。

module tb_soc_vga_top;
    reg cpu_clk=0,pixel_clk=0,cpu_reset=1,pixel_reset=1;
    reg test_done=0;
    wire [3:0] r,g,b;
    wire hs,vs;
    // 模拟CPU与像素时钟。
    always #5 begin
        if(test_done) $finish;
        else cpu_clk=~cpu_clk;
    end
    always #19.841 pixel_clk=~pixel_clk;
    soc_vga_top #(.MEM_INIT_FILE("cpu_smoke.hex")) dut(
        .cpu_clk(cpu_clk),.pixel_clk(pixel_clk),
        .cpu_reset(cpu_reset),.pixel_reset(pixel_reset),
        .vga_r(r),.vga_g(g),.vga_b(b),.vga_hs(hs),.vga_vs(vs)
    );
    // 统计VGA读取次数。
    integer seen_load=0;
    always @(posedge cpu_clk) begin
        if(!cpu_reset && dut.fb_sel && dut.peripheral_wstrb==0)
            seen_load=seen_load+1;
    end
    initial begin
        repeat(5) @(posedge cpu_clk);
        @(negedge cpu_clk); cpu_reset=0;
        // 检查复位是否屏蔽待提交写入。
        wait(dut.fb_sel && dut.peripheral_addr==32'h20000052 &&
             dut.peripheral_wstrb==4'b0100);
        @(negedge cpu_clk); cpu_reset=1;
        @(posedge cpu_clk); #1;
        if(dut.u_vga.tile_mem[82] !== 8'd0)
            $fatal(1,"reset must suppress pending CPU store");
        // 重启CPU并检查程序结果。
        repeat(3) @(posedge cpu_clk);
        @(negedge cpu_clk); cpu_reset=0;
        repeat(500) @(posedge cpu_clk);
        #1;
        if(dut.u_vga.tile_mem[80] !== 1 || dut.u_vga.tile_mem[81] !== 2 ||
           dut.u_vga.tile_mem[82] !== 2 || dut.u_vga.tile_mem[83] !== 1 ||
           dut.u_vga.tile_mem[1199] !== 2)
            $fatal(1,"real CPU SB results");
        // 旧版SH/SW预期，待适配。
        if(dut.u_vga.tile_mem[84] !== 0 || dut.u_vga.tile_mem[88] !== 0)
            $fatal(1,"SH/SW should be ignored");
        // 检查读取；旧版读回预期待适配。
        if(seen_load != 1) $fatal(1,"CPU did not execute exactly one VGA load");
        if(dut.u_soc.u_core.u_id_stage.regs[3] !== 0)
            $fatal(1,"VGA readback contract");
        // 检查普通主存路由。
        if(dut.u_soc.u_main_memory.memory[64][7:0] !== 1)
            $fatal(1,"normal RAM SB routing");
        // 检查显示颜色。
        @(negedge pixel_clk); pixel_reset=0;
        wait(dut.u_vga.h_q==32 && dut.u_vga.v_q==32); #1;
        if({r,g,b} !== 12'hF00) $fatal(1,"CPU changed tile not visible");
        $display("PASS_SOC: real CPU program, reset write gate, SB lanes, boundary, readback, RAM routing, visible output");
        test_done=1;
        $finish;
    end
    // 超时保护。
    initial begin #30000000; if(!test_done) $fatal(1,"SoC timeout"); end
endmodule
