`include "memory_map.vh"

// IF 和 Data Port 共享主存。板级可缩小容量，保持零等待组合读。
module main_memory #(
    parameter INIT_FILE = "",
    parameter integer RAM_BYTES = `RAM_SIZE
) (
    input  wire        clk,

    input  wire [31:0] imem_addr,
    output wire [31:0] imem_rdata,

    input  wire        dmem_sel,
    input  wire [31:0] dmem_addr,
    input  wire [31:0] dmem_wdata,
    input  wire [3:0]  dmem_wstrb,
    output wire [31:0] dmem_rdata
);

    localparam integer WORDS = RAM_BYTES / 4;
    localparam integer ADDR_BITS = $clog2(RAM_BYTES);
    reg [31:0] memory [0:WORDS-1];
    wire [ADDR_BITS-3:0] data_index = dmem_addr[ADDR_BITS-1:2];
    wire data_access = dmem_sel && (dmem_addr < RAM_BYTES);
    integer i;

    initial begin
        for (i = 0; i < WORDS; i = i + 1)
            memory[i] = 32'b0;

        if (INIT_FILE != "")
            $readmemh(INIT_FILE, memory);
    end

    // 当前Core要求固定时序组合读，写入在时钟上升沿完成
    assign imem_rdata = (imem_addr < RAM_BYTES) ?
                        memory[imem_addr[ADDR_BITS-1:2]] : 32'b0;
    assign dmem_rdata = data_access ? memory[data_index] : 32'b0;

    always @(posedge clk) begin
        if (data_access) begin
            if (dmem_wstrb[0])
                memory[data_index][7:0] <= dmem_wdata[7:0];
            if (dmem_wstrb[1])
                memory[data_index][15:8] <= dmem_wdata[15:8];
            if (dmem_wstrb[2])
                memory[data_index][23:16] <= dmem_wdata[23:16];
            if (dmem_wstrb[3])
                memory[data_index][31:24] <= dmem_wdata[31:24];
        end
    end

endmodule
