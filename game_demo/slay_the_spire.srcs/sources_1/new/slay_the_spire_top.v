`timescale 1ns / 1ps
//顶层模块连接各部分
module slay_the_spire_top (
    input  wire       clk_100mhz,
    input  wire       sw0_reset,
    input  wire       btn_left,
    input  wire       btn_right,
    input  wire       btn_center,
    input  wire       btn_up,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b,
    output wire       vga_hs,
    output wire       vga_vs,
    output wire [3:0] led
);
  wire [9:0] x;
  wire [9:0] y;
  wire active_video;
  wire left_press;
  wire right_press;
  wire center_press;
  wire up_press;
  wire [1:0] selected_card, hand_round, energy;
  wire [2:0] state, hand0, hand1, hand2;
  wire [5:0] player_hp, enemy_hp;
  wire [ 4:0] player_block;
  wire [11:0] scene_rgb;
  wire frame_tick, animation_busy;
  wire [4:0] animation_frame;
  wire [2:0] action;
  wire player_damaged, shield_absorbed;
  wire [1:0] boss_id;
  wire [5:0] enemy_max_hp;
  wire [2:0] enemy_block, next_move;
  wire [3:0] atk_value, def_value, burst_value;
  wire [5:0] boss_damage;
  wire enemy_damaged, enemy_shield_absorbed;
  wire player_attack = action == 3'd1 || action == 3'd4;
  wire boss_attack = action == 3'd5;

  wire [2:0] selected_hand = selected_card == 0 ? hand0 :
                             selected_card == 1 ? hand1 : hand2;
  wire [1:0] selected_cost = selected_hand == 3'd3 || selected_hand == 3'd4 ? 2'd2 : 2'd1;
  reg [4:0] energy_error_frames;
  always @(posedge clk_100mhz or posedge sw0_reset) begin
    if (sw0_reset) energy_error_frames <= 0;
    else if (state != 3'd1 || animation_busy || up_press) energy_error_frames <= 0;
    else if (center_press && selected_hand != 0 && energy < selected_cost)
      energy_error_frames <= 5'd30;
    else if (left_press || right_press || center_press) energy_error_frames <= 0;
    else if (frame_tick && energy_error_frames != 0)
      energy_error_frames <= energy_error_frames - 1'b1;
  end

  //动画处理：
  // 24 帧约 0.4 秒。前冲与归位均分成几个位移档位，命中时保持 32 像素。
  reg [5:0] attack_offset;
  always @* begin
    case (animation_frame)
      24, 23, 6, 5: attack_offset = 6'd8;
      22, 21, 8, 7: attack_offset = 6'd16;
      20, 19, 10, 9: attack_offset = 6'd24;
      18, 17, 16, 15, 14, 13, 12, 11: attack_offset = 6'd32;
      default: attack_offset = 0;
    endcase
  end
  // 第 7 帧开始闪红，保持 10 帧约 0.17 秒，再直接恢复原色。
  wire impact_visible = animation_frame <= 5'd18 && animation_frame >= 5'd9;
  // 治疗符号从原位分四步上浮，每步 5 像素，颜色保持固定。
  reg [4:0] heal_rise;
  always @* begin
    case (animation_frame)
      31, 30, 29, 28, 27, 26, 25, 24, 23, 22, 21, 20: heal_rise = 5'd0;
      19, 18, 17, 16, 15: heal_rise = 5'd5;
      14, 13, 12, 11, 10: heal_rise = 5'd10;
      9, 8, 7, 6, 5: heal_rise = 5'd15;
      default: heal_rise = 5'd20;
    endcase
  end

  //时钟信号模块
  vga_timing timing (
      .clk_100mhz(clk_100mhz),
      .reset(sw0_reset),
      .x(x),
      .y(y),
      .active_video(active_video),
      .frame_tick(frame_tick),
      .hsync(vga_hs),
      .vsync(vga_vs)
  );

  //各个按键输入处理
  button_pulse left_button (
      .clk(clk_100mhz),
      .reset(sw0_reset),
      .button_in(btn_left),
      .press_pulse(left_press)
  );
  button_pulse right_button (
      .clk(clk_100mhz),
      .reset(sw0_reset),
      .button_in(btn_right),
      .press_pulse(right_press)
  );
  button_pulse center_button (
      .clk(clk_100mhz),
      .reset(sw0_reset),
      .button_in(btn_center),
      .press_pulse(center_press)
  );
  button_pulse up_button (
      .clk(clk_100mhz),
      .reset(sw0_reset),
      .button_in(btn_up),
      .press_pulse(up_press)
  );

  //游戏核心逻辑模块
  game_core game (
      .clk(clk_100mhz),
      .reset(sw0_reset),
      .frame_tick(frame_tick),
      .left_press(left_press),
      .right_press(right_press),
      .confirm_press(center_press),
      .end_press(up_press),
      .state(state),
      .selected_card(selected_card),
      .hand_round(hand_round),
      .player_hp(player_hp),
      .enemy_hp(enemy_hp),
      .player_block(player_block),
      .energy(energy),
      .hand0(hand0),
      .hand1(hand1),
      .hand2(hand2),
      .animation_busy(animation_busy),
      .animation_frame(animation_frame),
      .action(action),
      .player_damaged(player_damaged),
      .shield_absorbed(shield_absorbed),
      .boss_id(boss_id),
      .enemy_max_hp(enemy_max_hp),
      .enemy_block(enemy_block),
      .next_move(next_move),
      .atk_value(atk_value),
      .burst_value(burst_value),
      .boss_damage(boss_damage),
      .def_value(def_value),
      .enemy_damaged(enemy_damaged),
      .enemy_shield_absorbed(enemy_shield_absorbed)
  );

  // 场景渲染器模块，显示游戏状态与动画效果
  scene_renderer scene (
      .x(x),
      .y(y),
      .state(state),
      .hand0(hand0),
      .hand1(hand1),
      .hand2(hand2),
      .selected_card(selected_card),
      .energy(energy),
      .energy_error(energy_error_frames != 0),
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
      .hero_offset(player_attack ? attack_offset : 6'd0),
      .boss_offset(boss_attack ? attack_offset : 6'd0),
      .boss_hit(player_attack && impact_visible && enemy_damaged),
      .enemy_shield_fx((action == 3'd6 && animation_frame != 0) ||
                       (player_attack && impact_visible && enemy_shield_absorbed)),
      .hero_hit(boss_attack && impact_visible && player_damaged),
      .heal_fx(action == 3'd3 && animation_frame != 0),
      .heal_rise(heal_rise),
      .shield_fx((action == 3'd2 && animation_frame != 0) ||
                   (boss_attack && impact_visible && shield_absorbed)),
      .rgb(scene_rgb)
  );

  // vga与led输出显示
  assign {vga_r, vga_g, vga_b} = active_video ? scene_rgb : 12'h000;
  assign led = {
    (state == 3'd1 && !animation_busy) || state == 3'd5,
    selected_card == 2'd2,
    selected_card == 2'd1,
    selected_card == 2'd0
  };
endmodule
