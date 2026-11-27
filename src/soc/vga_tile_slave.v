module vga_tile_slave #(
    parameter [31:0] FB_BASE = 32'h2000_0000  // 图块区的 CPU 字节地址起点
) (
    input wire cpu_clk,
    input wire pixel_clk,
    input wire pixel_reset,
    input wire fb_sel,
    input wire [31:0] bus_addr,
    input wire [31:0] bus_wdata,
    input wire [3:0] bus_wstrb,
    output wire [31:0] bus_rdata,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b,
    output wire vga_hs,
    output wire vga_vs
);
  // vga扫描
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

  wire active_area = (h < 10'd640) && (v < 10'd480);
  wire visible = !pixel_reset && active_area;
  // 像素坐标换成图块下标
  wire [5:0] tile_x = h[9:4];
  wire [4:0] tile_y = v[8:4];
  wire [10:0] tile_addr = active_area ? (tile_y * 11'd40 + tile_x) : 11'd0;

  // CPU 访问图块区的地址
  wire [31:0] fb_offset = bus_addr - FB_BASE;
  wire access_ok = fb_sel && (fb_offset < 32'd1200);
  wire [8:0] cpu_word_addr = fb_offset[10:2];

  // 图块区存储器初始化
  (* ram_style = "distributed" *) reg [31:0] tile_words[0:299];
  integer i;
  initial begin
    for (i = 0; i < 300; i = i + 1) tile_words[i] = 32'd0;
  end

  // CPU 写入图块区
  always @(posedge cpu_clk) begin
    if (access_ok) begin
      if (bus_wstrb[0]) tile_words[cpu_word_addr][7:0] <= bus_wdata[7:0];
      if (bus_wstrb[1]) tile_words[cpu_word_addr][15:8] <= bus_wdata[15:8];
      if (bus_wstrb[2]) tile_words[cpu_word_addr][23:16] <= bus_wdata[23:16];
      if (bus_wstrb[3]) tile_words[cpu_word_addr][31:24] <= bus_wdata[31:24];
    end
  end

  // CPU 读取图块区
  assign bus_rdata = access_ok ? tile_words[cpu_word_addr] : 32'd0;

  // 同步扫描坐标
  reg [7:0] tile_id_q;
  reg [9:0] h_q;
  reg [9:0] v_q;
  reg visible_q;
  always @(posedge pixel_clk) begin
    tile_id_q <= tile_words[tile_addr[10:2]] >> {tile_addr[1:0], 3'b000};
    h_q <= h;
    v_q <= v;
    visible_q <= visible;
  end

  // vga输出：行同步和场同步低有效脉冲，像素时钟连续输出RGB。
  assign vga_hs = pixel_reset ? 1'b1 : ~((h_q >= 10'd656) && (h_q < 10'd752));
  assign vga_vs = pixel_reset ? 1'b1 : ~((v_q >= 10'd490) && (v_q < 10'd492));
  wire [11:0] rgb =
        (!visible_q || pixel_reset) ? 12'h000 :
        (tile_id_q == 8'd1) ? 12'h0F0 :
        (tile_id_q == 8'd2) ? 12'hF00 : 12'h00F;
  assign {vga_r, vga_g, vga_b} = rgb;
endmodule
