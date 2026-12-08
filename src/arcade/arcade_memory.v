// A single dual-port 32 KiB block RAM. The CPU changes addresses on rising
// edges. RAM samples them half a cycle later; CPU captures results on the
// next rising edge. Both half-cycle paths are checked by the timing report.
module arcade_memory #(parameter INIT_FILE = "arcade.hex") (
    input wire clk, input wire [31:0] pc, output wire [31:0] instr,
    input wire sel, input wire [31:0] addr, wdata,
    input wire [3:0] wstrb, output reg [31:0] rdata
);
    (* ram_style = "block" *) reg [31:0] mem [0:8191];
    reg [31:0] fetched;
    integer i;
    initial begin
        for (i = 0; i < 8192; i = i + 1) mem[i] = 0;
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end
    assign instr = pc < 32768 ? fetched : 32'd0;
    always @(negedge clk) fetched <= mem[pc[14:2]];
    // Keep the resident menu and games immutable across uploads and resets.
    wire writable = sel && addr >= 32'h5000 && addr < 32'h8000;
    always @(negedge clk) begin
        rdata <= mem[addr[14:2]];
        if (writable) begin
            if (wstrb[0]) mem[addr[14:2]][7:0] <= wdata[7:0];
            if (wstrb[1]) mem[addr[14:2]][15:8] <= wdata[15:8];
            if (wstrb[2]) mem[addr[14:2]][23:16] <= wdata[23:16];
            if (wstrb[3]) mem[addr[14:2]][31:24] <= wdata[31:24];
        end
    end
endmodule
