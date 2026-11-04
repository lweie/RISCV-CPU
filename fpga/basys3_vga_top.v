// Basys 3 standalone VGA bring-up top. No CPU is instantiated here.
module basys3_vga_top (
    input wire clk_100,
    input wire rst,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b,
    output wire vga_hs,
    output wire vga_vs
);
    wire pixel_clk;
    wire locked;
    clk_wiz_0 u_clk_wiz (
        .clk_in1(clk_100), .reset(rst),
        .clk_out1(pixel_clk), .locked(locked)
    );
    wire reset_request = rst | ~locked;
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync;
    always @(posedge pixel_clk or posedge reset_request) begin
        if (reset_request) reset_sync <= 2'b11;
        else reset_sync <= {reset_sync[0], 1'b0};
    end
    wire pixel_reset = reset_sync[1];

    // CPU writes disabled in this physical VGA-only bring-up target.
    vga_tile_slave u_vga (
        .cpu_clk(pixel_clk),
        .pixel_clk(pixel_clk),
        .pixel_reset(pixel_reset),
        .fb_sel(1'b0),
        .bus_addr(32'd0),
        .bus_wdata(32'd0),
        .bus_wstrb(4'd0),
        .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b),
        .vga_hs(vga_hs), .vga_vs(vga_vs)
    );
endmodule

