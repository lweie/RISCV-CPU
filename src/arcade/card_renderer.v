`timescale 1ns / 1ps
// Six little-endian words, published together during vertical blank.
// The RV32 program owns all rules, animation timing and health bar scaling.
module card_renderer (
    input  wire [9:0] x, y,
    input  wire [511:0] data,
    output wire [11:0] rgb
);
  scene_renderer scene (
      .x(x), .y(y), .rgb(rgb),
      .state(data[2:0]), .selected_card(data[9:8]),
      .hand_round(data[17:16]), .energy(data[25:24]),
      .hand0(data[34:32]), .hand1(data[42:40]), .hand2(data[50:48]),
      .boss_id(data[57:56]),
      .player_hp(data[69:64]), .enemy_hp(data[77:72]),
      .player_block(data[84:80]), .enemy_block(data[90:88]),
      .next_move(data[98:96]), .atk_value(data[107:104]),
      .def_value(data[115:112]), .burst_value(data[123:120]),
      .player_width(data[135:128]), .enemy_width(data[143:136]),
      .enemy_max_hp(data[149:144]), .boss_damage(data[157:152]),
      .hero_offset(data[165:160]), .boss_offset(data[173:168]),
      .heal_rise(data[180:176]),
      .hero_hit(data[184]), .boss_hit(data[185]), .heal_fx(data[186]),
      .shield_fx(data[187]), .enemy_shield_fx(data[188]), .energy_error(data[189])
  );
endmodule
