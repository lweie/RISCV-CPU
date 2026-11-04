// Verilog-2001. Single-byte tile writes; independent CPU and pixel clocks.
module vga_tile_slave #(
    parameter [31:0] FB_BASE = 32'h2000_0000
) (
    input wire cpu_clk,
    input wire pixel_clk,
    input wire pixel_reset,
    input wire fb_sel,
    input wire [31:0] bus_addr,
    input wire [31:0] bus_wdata,
    input wire [3:0] bus_wstrb,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b,
    output wire vga_hs,
    output wire vga_vs
);
    // A: VGA scan position.
    reg [9:0] h;
    reg [9:0] v;
    always @(posedge pixel_clk) begin
        if (pixel_reset) begin
            h <= 10'd0;
            v <= 10'd0;
        end else if (h == 10'd799) begin
            h <= 10'd0;
            v <= (v == 10'd524) ? 10'd0 : v + 10'd1;
        end else begin
            h <= h + 10'd1;
        end
    end

    // B: Pixel coordinates to a row-major 40 x 30 tile index.
    wire active_area = (h < 10'd640) && (v < 10'd480);
    wire visible = !pixel_reset && active_area;
    wire [5:0] tile_x = h[9:4];
    wire [4:0] tile_y = v[8:4];
    wire [10:0] tile_addr =
        active_area ? (tile_y * 11'd40 + tile_x) : 11'd0;

    // C: Match the repository MEM stage's SB lane format.
    wire [31:0] fb_offset = bus_addr - FB_BASE;
    wire byte_strobe =
        (bus_wstrb == (4'b0001 << bus_addr[1:0]));
    wire tile_write = fb_sel && (fb_offset < 32'd1200) && byte_strobe;
    wire [7:0] tile_wdata =
        bus_wdata >> {bus_addr[1:0], 3'b000};

    // D: Initialized simple dual-port RAM. Reset does not clear its contents.
    (* ram_style = "block" *) reg [7:0] tile_mem [0:1199];
    integer i;
    initial begin
        for (i = 0; i < 1200; i = i + 1)
            tile_mem[i] = 8'd0;
    end
    always @(posedge cpu_clk) begin
        if (tile_write)
            tile_mem[fb_offset[10:0]] <= tile_wdata;
    end

    // E: One-cycle synchronous video read, with matching timing information.
    reg [7:0] tile_id_q;
    reg [9:0] h_q;
    reg [9:0] v_q;
    reg visible_q;
    always @(posedge pixel_clk) begin
        tile_id_q <= tile_mem[tile_addr];
        h_q <= h;
        v_q <= v;
        visible_q <= visible;
    end

    // F: Active-low sync and RGB444 color output.
    assign vga_hs = pixel_reset ? 1'b1 :
        ~((h_q >= 10'd656) && (h_q < 10'd752));
    assign vga_vs = pixel_reset ? 1'b1 :
        ~((v_q >= 10'd490) && (v_q < 10'd492));
    wire [11:0] rgb =
        (!visible_q || pixel_reset) ? 12'h000 :
        (tile_id_q == 8'd1) ? 12'h0F0 :
        (tile_id_q == 8'd2) ? 12'hF00 : 12'h00F;
    assign {vga_r, vga_g, vga_b} = rgb;
endmodule



