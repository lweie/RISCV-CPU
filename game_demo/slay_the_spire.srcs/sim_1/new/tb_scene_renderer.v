`timescale 1ns / 1ps
// 给定扫描坐标与战斗状态，检查像素的RGB输出值
module tb_scene_renderer;
  reg [9:0] x = 0, y = 0;
  reg [5:0] hp = 18, enemy_hp = 12, enemy_max_hp = 12;
  reg [1:0] boss_id = 0, energy = 2;
  reg [2:0] state = 1, next_move = 3;
  reg [5:0] hero_offset = 0;
  reg hit = 0, heal = 0, shield = 0;
  wire [11:0] rgb;
  reg  [11:0] normal_pixel;

  scene_renderer dut (
      .x(x),
      .y(y),
      .state(state),
      .hand0(3'd1),
      .hand1(3'd2),
      .hand2(3'd1),
      .selected_card(2'd0),
      .energy(energy),
      .hand_round(2'd0),
      .boss_id(boss_id),
      .player_hp(hp),
      .enemy_hp(enemy_hp),
      .player_block(5'd0),
      .enemy_max_hp(enemy_max_hp),
      .enemy_block(3'd0),
      .next_move(next_move),
      .boss_damage(next_move == 6 ? 6'd10 : {3'b0, next_move}),
      .atk_value(4'd3),
      .burst_value(4'd5),
      .def_value(4'd3),
      .enemy_shield_fx(1'b0),
      .hero_offset(hero_offset),
      .boss_offset(6'd0),
      .hero_hit(hit),
      .boss_hit(1'b0),
      .heal_fx(heal),
      .heal_rise(5'd20),
      .shield_fx(shield),
      .rgb(rgb)
  );
  // 检查给定坐标的像素颜色是否与预期值一致，若不一致则报错。
  task expect_pixel;
    input [9:0] px, py;
    input [11:0] color;
    begin
      x = px;
      y = py;
      #10;
      if (rgb !== color) $fatal(1, "Pixel (%0d,%0d): expected %h, got %h", x, y, color, rgb);
    end
  endtask

  initial begin
    // 标题、Boss 透明区域、玩家血条、能量格和卡框。
    expect_pixel(35, 22, 12'heee);
    expect_pixel(416, 106, 12'h012);
    expect_pixel(220, 254, 12'h6ba);
    hp = 9;
    expect_pixel(220, 254, 12'h234);
    expect_pixel(160, 303, 12'hec6);
    energy = 0;
    expect_pixel(160, 303, 12'h345);
    expect_pixel(40, 351, 12'hdb7);

    // 奶娃右移 32 像素后仍应画出同一局部像素，受击时该处变红。
    x = 158;
    y = 116;
    #10;
    normal_pixel = rgb;
    if (normal_pixel === 12'h012) $fatal(1, "Player pixel missing");
    hero_offset = 32;
    expect_pixel(190, 116, normal_pixel);
    hit = 1;
    #10;
    if (rgb[11:8] !== 4'hf || rgb === normal_pixel) $fatal(1, "Hit tint missing");

    // 各取一个像素检查上浮的绿色治疗十字和蓝色护盾。
    heal = 1;
    expect_pixel(76, 134, 12'h4f6);
    heal   = 0;
    shield = 1;
    expect_pixel(88, 170, 12'h6df);
    shield = 0;
    // 第三关 Boss 半血时，血条左半部分填充，紧接着的像素为空。
    boss_id = 2;
    enemy_hp = 14;
    enemy_max_hp = 28;
    expect_pixel(479, 254, 12'hc67);
    expect_pixel(480, 254, 12'h234);
    next_move = 6;
    expect_pixel(504, 302, 12'heaa);
    expect_pixel(514, 302, 12'heaa);
    state = 5;
    expect_pixel(424, 351, 12'h012);  // 强化页隐藏第三张卡
    $display("PASS: Render");
    $finish;
  end
endmodule
