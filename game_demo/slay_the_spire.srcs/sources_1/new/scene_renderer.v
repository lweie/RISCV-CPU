`timescale 1ns / 1ps
// 根据当前扫描坐标输出单个 RGB444 像素，渲染游戏场景
module scene_renderer (
    input  wire [ 9:0] x,
    input  wire [ 9:0] y,
    input  wire [ 2:0] state,
    input  wire [ 2:0] hand0,
    input  wire [ 2:0] hand1,
    input  wire [ 2:0] hand2,
    input  wire [ 1:0] selected_card,
    input  wire [ 1:0] energy,
    input  wire        energy_error,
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
    input  wire        enemy_shield_fx,
    input  wire [ 4:0] player_block,
    input  wire [ 5:0] hero_offset,
    input  wire [ 5:0] boss_offset,
    input  wire [ 4:0] heal_rise,
    input  wire        hero_hit,
    input  wire        boss_hit,
    input  wire        heal_fx,
    input  wire        shield_fx,
    output reg  [11:0] rgb
);
  // 文字显示输出
  wire text_pixel;
  wire [11:0] text_color;
  ui_text labels (
      .x(x),
      .y(y),
      .state(state),
      .hand0(hand0),
      .hand1(hand1),
      .hand2(hand2),
      .energy(energy),
      .hand_round(hand_round),
      .boss_id(boss_id),
      .enemy_max_hp(enemy_max_hp),
      .enemy_block(enemy_block),
      .next_move(next_move),
      .atk_value(atk_value),
      .burst_value(burst_value),
      .boss_damage(boss_damage),
      .def_value(def_value),
      .player_hp(player_hp),
      .enemy_hp(enemy_hp),
      .player_block(player_block),
      .text_pixel(text_pixel),
      .text_color(text_color)
  );

  // 各部分坐标，并判定是否属于角色区域。
  wire [9:0] hero_x = 10'd96 + {4'b0, hero_offset};
  wire [9:0] boss_x = 10'd416 - {4'b0, boss_offset};
  wire hero_area = x >= hero_x && x < hero_x + 10'd128 && y >= 106 && y < 234;
  wire boss_area = x >= boss_x && x < boss_x + 10'd128 && y >= 106 && y < 234;
  wire [9:0] local_x = hero_area ? x - hero_x : x - boss_x;
  wire [9:0] local_y = y - 10'd106;
  wire [1:0] sprite_id = hero_area ? 2'd0 : boss_id + 2'd1;
  wire [11:0] sprite_color;
  wire opaque;

  // 调用存储的图像数据，覆盖在背景上显示输出。
  sprite_rom art (
      .sprite_id(sprite_id),
      .sx(local_x[6:1]),
      .sy(local_y[6:1]),
      .color(sprite_color),
      .opaque(opaque)
  );

  // 恢复特效实现：两个 18×18 绿色十字上浮。
  wire [9:0] heal_y = y + {5'b0, heal_rise};
  wire plus_left = (x>=76 && x<94 && heal_y>=153 && heal_y<157) ||
                     (x>=83 && x<87 && heal_y>=146 && heal_y<164);
  wire plus_right = (x>=226 && x<244 && heal_y>=135 && heal_y<139) ||
                      (x>=233 && x<237 && heal_y>=128 && heal_y<146);

  //防御特效实现：在奶娃外侧画出蓝色护盾轮廓。
  wire [9:0] shield_dx = x >= 160 ? x - 10'd160 : 10'd160 - x;
  wire [9:0] shield_dy = y >= 170 ? y - 10'd170 : 10'd170 - y;
  wire [10:0] shield_diagonal = {1'b0, shield_dx} + {1'b0, shield_dy};
  wire shield_outer = shield_dx <= 72 && shield_dy <= 68 && shield_diagonal <= 116;
  wire shield_inner = shield_dx < 69 && shield_dy < 65 && shield_diagonal < 113;

  // Boss 的护盾轮廓以原站位为中心，尺寸与奶娃的蓝色轮廓一致。
  wire [9:0] enemy_shield_dx = x >= 480 ? x - 10'd480 : 10'd480 - x;
  wire [10:0] enemy_shield_diagonal = {1'b0, enemy_shield_dx} + {1'b0, shield_dy};
  wire enemy_shield_outer = enemy_shield_dx <= 72 && shield_dy <= 68 && enemy_shield_diagonal <= 116;
  wire enemy_shield_inner = enemy_shield_dx < 69 && shield_dy < 65 && enemy_shield_diagonal < 113;

  //判定当前坐标像素点最终显示颜色
  integer i, left_edge;
  reg [2:0] card;
  always @* begin
    rgb = 12'h012;  //默认背景色
    if (x >= 32 && x < 608 && y == 56) rgb = 12'h234;
    if (y >= 234 && y < 238 && ((x >= 104 && x < 218) || (x >= 424 && x < 538))) rgb = 12'h123;
    if ((hero_area || boss_area) && opaque) begin
      rgb = sprite_color;
      if ((hero_area && hero_hit) || (boss_area && boss_hit))
        rgb = {
          4'hf, 1'b0, sprite_color[7:5], 1'b0, sprite_color[3:1]
        };  //受攻击变成深红色，同时蓝和绿颜色减半
    end

    // 特效在对应帧内使用固定颜色显示输出。
    if (heal_fx && (plus_left || plus_right)) rgb = 12'h4f6;  //恢复特效
    if (shield_fx && shield_outer && !shield_inner) rgb = 12'h6df;  //护盾特效
    if (shield_fx && x >= 67 && x < 150 && y >= 320 && y < 343)
      rgb=(x==67 || x==149 || y==320 || y==342) ? 12'h6df : 12'h134;  //护盾特效的矩形边框
    if (enemy_shield_fx && enemy_shield_outer && !enemy_shield_inner) rgb = 12'h6df;
    if (enemy_shield_fx && x >= 387 && x < 470 && y >= 320 && y < 343)
      rgb = (x == 387 || x == 469 || y == 320 || y == 342) ? 12'h6df : 12'h134;

    // 实时血条显示
    if (y >= 252 && y < 262) begin
      if (x >= 72 && x < 248) begin
        rgb = 12'h234;
        if ((x - 72) * 18 < player_hp * 176) rgb = 12'h6ba;
      end
      if (x >= 392 && x < 568) begin
        rgb = 12'h234;
        case (enemy_max_hp)
          6'd18:   if ((x - 392) * 18 < enemy_hp * 176) rgb = 12'hc67;
          6'd28:   if ((x - 392) * 28 < enemy_hp * 176) rgb = 12'hc67;
          default: if ((x - 392) * 12 < enemy_hp * 176) rgb = 12'hc67;
        endcase
      end
    end

    // 实时能量显示
    for (i = 0; i < 2; i = i + 1)
    if (x >= 158 + i * 24 && x < 174 + i * 24 && y >= 301 && y < 315)
      if (energy_error) rgb = 12'hf44;
      else rgb = i < energy ? 12'hec6 : 12'h345;

    // 手牌显示：黄色边框标出当前选中的位置。
    for (i = 0; i < 3; i = i + 1) begin
      left_edge = 40 + i * 192;
      case (i)
        0: card = hand0;
        1: card = hand1;
        default: card = hand2;
      endcase
      if (state == 3'd5 && i < 2) card = 3'd1;
      if ((state != 3'd5 || i < 2) && x >= left_edge && x < left_edge + 176 && y >= 350 && y < 455) begin
        rgb = card == 0 ? 12'h012 : 12'h123;
        if (x == left_edge || x == left_edge + 175 || y == 350 || y == 454)
          rgb = selected_card == i ? 12'hdb7 : 12'h345;
        if (y >= 350 && y < 353 && selected_card == i) rgb = 12'hdb7;
      end
    end
    // 文字显示输出
    if (text_pixel)
      rgb = y >= 324 && y < 338 &&
            ((shield_fx && x >= 72 && x < 144) ||
             (enemy_shield_fx && x >= 392 && x < 464)) ? 12'h6df : text_color;
  end
endmodule
