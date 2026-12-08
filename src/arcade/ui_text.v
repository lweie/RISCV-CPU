`timescale 1ns / 1ps
// 文本层将屏幕坐标映射到字符和字形像素
module ui_text (
    input  wire [ 9:0] x,
    input  wire [ 9:0] y,
    input  wire [ 2:0] state,
    input  wire [ 2:0] hand0,
    input  wire [ 2:0] hand1,
    input  wire [ 2:0] hand2,
    input  wire [ 1:0] energy,
    input  wire [ 1:0] hand_round,
    input  wire [ 1:0] boss_id,
    input  wire [ 5:0] player_hp,
    input  wire [ 5:0] enemy_hp,
    input  wire [ 5:0] enemy_max_hp,
    input  wire [ 2:0] enemy_block,
    input  wire [ 2:0] next_move,
    input  wire [ 3:0] atk_value,
    input  wire [ 3:0] burst_value,
    input  wire [ 5:0] boss_damage,
    input  wire [ 3:0] def_value,
    input  wire [ 4:0] player_block,
    output wire        text_pixel,
    output reg  [11:0] text_color
);
  reg [159:0] text;  // 最多存储 20 个字符
  reg [9:0] dx, dy;  // 相对于标签原点的偏移
  reg large_font;  //放大倍数
  reg [2:0] card;  // 当前手牌编号
  integer i, anchor;
  wire [4:0] char_col = large_font ? dx / 18 : dx / 12;
  wire [2:0] glyph_col = large_font ? (dx / 3) % 6 : (dx / 2) % 6;
  wire [2:0] glyph_row = large_font ? dy / 3 : dy / 2;
  wire [7:0] ascii = char_col < 20 ? text[159-char_col*8-:8] : 8'h20;

  // function:十进制数字转为 ASCII 码，便于后续显示
  function [7:0] tens;
    input [5:0] v;
    begin
      tens = 8'd48 + v / 10;
    end
  endfunction
  function [7:0] ones;
    input [5:0] v;
    begin
      ones = 8'd48 + v % 10;
    end
  endfunction

  // task:坐标落在标签范围内时，记录相对于标签原点的偏移、文字内容、字号和颜色。
  task label_at;
    input [9:0] px, py;
    input integer ox, oy, count;
    input [159:0] content;
    input [11:0] ink;
    input big;
    begin
      if (px>=ox && px<ox+count*(big?18:12) && py>=oy && py<oy+(big?21:14)) begin
        dx = px - ox;
        dy = py - oy;
        text = content;
        large_font = big;
        text_color = ink;
      end
    end
  endtask

  //固定位置的标题、状态提示和数值
  always @* begin
    text = "                    ";
    dx = 0;
    dy = 0;
    large_font = 0;
    text_color = 12'hdef;
    label_at(x, y, 32, 22, 14, "SLAY THE SPIRE      ", 12'heee, 1);
    label_at(x, y, 506, 28, 7, {"STAGE ", ones({4'b0, boss_id} + 6'd1), "             "}, 12'h789,
             0);
    if (state == 0) label_at(x, y, 224, 62, 16, "F/ENTER TO START    ", 12'hfd8, 0);
    if (state == 1) begin
      label_at(x, y, 104, 62, 19, "A/D PICK   F/ENTER  ", 12'hfd8, 0);
      label_at(x, y, 332, 62, 17, "PLAY   S END TURN   ", 12'hfd8, 0);
    end
    if (state == 3) label_at(x, y, 248, 62, 7, "YOU WIN             ", 12'h8db, 1);
    if (state == 4) label_at(x, y, 230, 62, 9, "GAME OVER           ", 12'he88, 1);
    if (state == 5) label_at(x, y, 182, 62, 14, "CHOOSE UPGRADE      ", 12'hfd8, 1);
    if (state == 5) label_at(x, y, 260, 462, 10, "A/D SELECT          ", 12'hfd8, 0);
    if (state == 3 || state == 4)
      label_at(x, y, 230, 462, 15, "F/ENTER RESTART     ", 12'hfd8, 0);
    label_at(x, y, 130, 84, 5, "NAIWA               ", 12'hfd8, 0);
    label_at(x, y, 446, 84, 6, {"BOSS ", ones({4'b0, boss_id} + 6'd1), "              "}, 12'hbce,
             0);
    label_at(x, y, 72, 272, 10, {"HP ", tens(player_hp), ones(player_hp), " / 18          "},
             12'h9db, 0);
    label_at(x, y, 392, 272, 10, {
             "HP ",
             tens(enemy_hp),
             ones(enemy_hp),
             " / ",
             tens(enemy_max_hp),
             ones(enemy_max_hp),
             "          "
             }, 12'he99, 0);
    label_at(x, y, 72, 302, 6, "ENERGY              ", 12'hfc7, 0);
    label_at(x, y, 72, 324, 6, {
             "BLK ", tens({1'b0, player_block}), ones({1'b0, player_block}), "              "},
             12'h8bd, 0);
    if (state == 1 || state == 2) begin
      case (next_move)
        3'd5:
        label_at(x, y, 392, 302, 12, {"NEXT BLOCK ", boss_id == 1 ? "3" : "4", "        "}, 12'h8bd,
                 0);
        3'd7:
        label_at(x, y, 392, 302, 11, state == 2 ? "CHARGING            " : "NEXT CHARGE         ",
                 12'hfd8, 0);
        default: begin
          if (boss_damage >= 10)
            label_at(x, y, 392, 302, 11, {
                     "NEXT ATK ", tens(boss_damage), ones(boss_damage), "         "}, 12'heaa, 0);
          else
            label_at(x, y, 392, 302, 10, {"NEXT ATK ", ones(boss_damage), "          "}, 12'heaa,
                     0);
        end
      endcase
    end
    if (boss_id != 0 && (state == 1 || state == 2))
      label_at(x, y, 392, 324, 6, {"BLK ", "0", ones({3'b0, enemy_block}), "              "},
               12'h8bd, 0);

    //按三张手牌生成文字
    for (i = 0; i < 3; i = i + 1) begin
      anchor = 60 + i * 192;
      case (i)
        0: card = hand0;
        1: card = hand1;
        default: card = hand2;
      endcase
      if (state == 5) begin
        if (i == 0) label_at(x, y, anchor, 368, 6, "ATK +1              ", 12'heaa, 1);
        if (i == 1) label_at(x, y, anchor, 368, 6, "DEF +1              ", 12'h9cd, 1);
        if (i < 2) label_at(x, y, anchor, 405, 10, "F/ENTER OK          ", 12'hfd8, 0);
      end else begin
        case (card)
          1: label_at(x, y, anchor, 368, 3, "ATK                 ", 12'heaa, 1);
          2: label_at(x, y, anchor, 368, 3, "DEF                 ", 12'h9cd, 1);
          3: label_at(x, y, anchor, 368, 4, "HEAL                ", 12'h9db, 1);
          4: label_at(x, y, anchor, 368, 5, "BURST               ", 12'hfc8, 1);
          default: label_at(x, y, anchor, 368, 5, "EMPTY               ", 12'h567, 1);
        endcase
        if (card != 0) begin
          label_at(x, y, anchor, 405, 8,
                   (card == 3 || card == 4) ? "2 ENERGY            " : "1 ENERGY            ",
                   12'haab, 0);
          case (card)
            1:
            label_at(x, y, anchor, 428, 8, {"DAMAGE ", ones({2'b0, atk_value}), "            "},
                     12'hc99, 0);
            2:
            label_at(x, y, anchor, 428, 7, {"BLOCK ", ones({2'b0, def_value}), "             "},
                     12'h9bc, 0);
            3: label_at(x, y, anchor, 428, 6, "HEAL 4              ", 12'h9cb, 0);
            4:
            label_at(x, y, anchor, 428, 8, {"DAMAGE ", ones({2'b0, burst_value}), "            "},
                     12'hdc9, 0);
          endcase
        end
      end
    end
  end

  //实例化具体字符内部像素显示
  font5x7 font (
      .ascii(ascii),
      .col(glyph_col),
      .row(glyph_row),
      .pixel_on(text_pixel)
  );
endmodule
