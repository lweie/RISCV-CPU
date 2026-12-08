// Single clock domain, one frame interrupt-equivalent counter per vertical blank.
module arcade_soc #(
    parameter MEM_INIT_FILE = "arcade.hex",
    parameter integer CLK_HZ = 25200000
) (
    input wire clk, reset, uart_rx,
    output wire [3:0] vga_r, vga_g, vga_b,
    output wire vga_hs, vga_vs
);
    wire [31:0] pc, instr, addr, wdata, rdata;
    wire valid, ram_sel, uart_sel, perf_sel, video_sel, text_sel;
    wire [3:0] wstrb;
    wire [31:0] ram_data, uart_data, frame_no;
    wire [4:0] events;
    wire write_word = wstrb == 4'hf;
    wire control = perf_sel && write_word && addr[11:0] == 12'h004;
    reg running, static_branches;
    reg [31:0] counters [0:5];
    integer i;
    always @(posedge clk) begin
        if (reset || control) begin
            running <= !reset && wdata[0];
            static_branches <= !reset && wdata[1];
            if (reset || wdata[0])
                for (i=0; i<6; i=i+1) counters[i] <= 0;
        end else if (running) begin
            counters[0] <= counters[0] + 1'b1;
            for (i=1; i<6; i=i+1)
                if (events[i-1]) counters[i] <= counters[i] + 1'b1;
        end
    end
    wire [31:0] perf_data = addr[11:0]==0 ? frame_no :
                           addr[11:0]==4 ? {30'd0,static_branches,running} :
                           addr[11:0]<32 ? counters[addr[4:2]-2] : 0;
    core #(.ENABLE_PROFILING(1)) cpu (
        .clk(clk), .reset(reset), .imem_addr(pc), .imem_rdata(instr),
        .dmem_valid(valid), .dmem_addr(addr), .dmem_wdata(wdata),
        .dmem_wstrb(wstrb), .dmem_rdata(rdata),
        .static_branches(static_branches), .cold_predictor(control && wdata[0]),
        .perf_events(events)
    );
    mmio_interconnect #(.RAM_BYTES(32768)) bus (
        .cpu_valid(valid && !reset), .cpu_addr(addr), .cpu_wdata(wdata),
        .cpu_wstrb(wstrb), .cpu_rdata(rdata), .ram_sel(ram_sel),
        .uart_sel(uart_sel), .timer_sel(perf_sel), .keyboard_sel(),
        .vga_ctrl_sel(video_sel), .vga_fb_sel(text_sel),
        .device_addr(), .device_wdata(), .device_wstrb(),
        .ram_rdata(ram_data), .uart_rdata(uart_data), .timer_rdata(perf_data),
        .keyboard_rdata(32'd0), .vga_ctrl_rdata(32'd0), .vga_fb_rdata(32'd0)
    );
    arcade_memory #(.INIT_FILE(MEM_INIT_FILE)) ram (
        .clk(clk), .pc(pc), .instr(instr), .sel(ram_sel),
        .addr(addr), .wdata(wdata), .wstrb(wstrb), .rdata(ram_data)
    );
    uart_mmio #(.CLK_HZ(CLK_HZ), .BAUD(115200)) uart (
        .clk(clk), .reset(reset), .rx(uart_rx), .sel(uart_sel),
        .offset(addr[11:0]), .wdata(wdata), .wstrb(wstrb), .rdata(uart_data)
    );
    arcade_video video (
        .clk(clk), .reset(reset), .addr(addr), .wdata(wdata),
        .ctrl_write(video_sel && write_word), .text_write(text_sel && write_word),
        .frame_no(frame_no), .rgb({vga_r,vga_g,vga_b}), .hs(vga_hs), .vs(vga_vs)
    );
endmodule
