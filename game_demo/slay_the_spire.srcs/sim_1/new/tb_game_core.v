`timescale 1ns / 1ps
// 模拟按键和 VGA 帧脉冲，检查数值是否在对应动画帧结算。
module tb_game_core;
  reg clk = 0, reset = 1;
  reg left_press = 0, right_press = 0, confirm_press = 0, end_press = 0;
  reg frame_tick = 0;
  wire animation_busy;
  wire [4:0] animation_frame;
  wire [2:0] action;
  wire player_damaged, shield_absorbed;
  wire [2:0] state, hand0, hand1, hand2;
  wire [1:0] selected_card, hand_round, energy;
  wire [5:0] player_hp, enemy_hp;
  wire [4:0] player_block;
  always #5 clk = ~clk;
  wire [1:0] boss_id;
  wire [5:0] enemy_max_hp;
  wire [2:0] enemy_block, next_move;
  wire [3:0] atk_value, def_value, burst_value;
  wire [5:0] boss_damage;
  game_core #(
      .ADVANCE_WHILE_IDLE(0)
  ) dut (
      .clk(clk),
      .reset(reset),
      .frame_tick(frame_tick),
      .left_press(left_press),
      .right_press(right_press),
      .confirm_press(confirm_press),
      .end_press(end_press),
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
      .def_value(def_value),
      .burst_value(burst_value),
      .boss_damage(boss_damage)
  );
  // 模拟一次左键、右键、中键或上键事件。
  task press;
    input integer key;
    begin
      @(negedge clk);
      case (key)
        0: left_press = 1;
        1: right_press = 1;
        2: confirm_press = 1;
        3: end_press = 1;
      endcase
      @(negedge clk);
      left_press = 0;
      right_press = 0;
      confirm_press = 0;
      end_press = 0;
      repeat (3) @(negedge clk);
    end
  endtask

  // 快速推进指定次数的动画更新。
  task frames;
    input integer count;
    begin
      frame_tick = 1;
      repeat (count) @(negedge clk);
      frame_tick = 0;
    end
  endtask

  // 选中指定卡位，出牌并播完动画。
  task play;
    input integer slot;
    begin
      press(0);
      press(0);
      repeat (slot) press(1);
      press(2);
      if (!animation_busy) $fatal(1, "playthrough card was rejected");
      frames(25);
    end
  endtask

  // 结束回合，等待 Boss 行动和下一手牌。
  task end_turn;
    begin
      press(3);
      frames(25);
      repeat (4) @(negedge clk);
      if (state !== 1) $fatal(1, "playthrough failed to start next turn");
    end
  endtask

  // 按固定种子下的路线通关并验证两次强化。
  task playthrough;
    begin
      press(2);
      play(0);
      play(1);
      end_turn;
      play(0);
      end_turn;
      play(0);
      end_turn;
      play(2);
      if (state !== 5 || boss_id !== 0) $fatal(1, "playthrough stage one failed");
      press(2);
      if (state !== 1 || boss_id !== 1 || enemy_max_hp !== 18 ||
                atk_value !== 4 || burst_value !== 7)
        $fatal(1, "first attack upgrade failed");

      play(0);
      play(2);
      end_turn;
      play(0);
      play(1);
      end_turn;
      play(1);
      end_turn;
      play(2);
      if (state !== 5 || boss_id !== 1) $fatal(1, "playthrough stage two failed");
      press(2);
      if (state !== 1 || boss_id !== 2 || enemy_max_hp !== 28 ||
                atk_value !== 5 || burst_value !== 8 || def_value !== 2)
        $fatal(1, "second attack upgrade failed");

      play(0);
      play(1);
      end_turn;
      play(0);
      play(2);
      end_turn;
      play(0);
      play(1);
      end_turn;
      play(0);
      play(2);

      if (state !== 3 || boss_id !== 2 || enemy_hp !== 0)
        $fatal(1, "playthrough did not reach final victory");
    end
  endtask

  initial begin
    // 复位、开局和首手牌检查。
    repeat (3) @(negedge clk);
    reset = 0;
    if (state !== 0) $fatal(1, "reset must show title");
    press(2);
    if (state !== 1 || player_hp !== 18 || enemy_hp !== 12 || energy !== 2 || boss_damage !== 3 || burst_value !== 5)
      $fatal(1, "start battle failed");
    if (hand0 !== 1 || hand1 !== 2 || hand2 !== 1) $fatal(1, "P0 first hand wrong");
    press(0);
    if (selected_card !== 0) $fatal(1, "left boundary failed");

    // 防御结算、动画锁键和空卡位检查。
    press(1);
    press(2);
    if (energy !== 1 || player_block !== 0 || hand1 !== 0 ||
            action !== 2 || animation_frame !== 0 || !animation_busy)
      $fatal(1, "DEF acceptance failed");
    press(1);
    press(2);
    press(3);
    if (selected_card !== 1 || energy !== 1 || hand_round !== 0)
      $fatal(1, "inputs must be ignored during animation");
    frames(1);
    if (player_block !== 2 || animation_frame !== 18)
      $fatal(1, "DEF effect must start with its first frame");
    frames(18);
    press(2);
    if (animation_busy || energy !== 1 || player_block !== 2)
      $fatal(1, "empty slot must not animate");

    // 攻击命中时机、单次扣血和能量限制检查。
    press(1);
    press(1);
    if (selected_card !== 2) $fatal(1, "right boundary failed");
    press(2);
    if (enemy_hp !== 12 || energy !== 0 || hand2 !== 0 || action !== 1)
      $fatal(1, "ATK must spend energy before impact");
    frames(6);
    if (enemy_hp !== 12 || animation_frame !== 19) $fatal(1, "ATK damaged enemy before impact");
    frames(1);
    if (enemy_hp !== 9 || animation_frame !== 18) $fatal(1, "ATK impact failed");
    frames(17);
    if (enemy_hp !== 9 || !animation_busy) $fatal(1, "ATK must apply damage once");
    frames(1);
    press(0);
    press(0);
    press(2);
    if (animation_busy || enemy_hp !== 9 || hand0 !== 1)
      $fatal(1, "insufficient energy must not animate");

    // 第一关 Boss 攻击、护盾抵伤和下一回合发牌。
    press(3);
    if (state !== 2 || action !== 5 || energy !== 0 || hand0 !== 0)
      $fatal(1, "Boss action must start on end turn");
    frames(6);
    if (player_hp !== 18 || player_block !== 2) $fatal(1, "Boss settled damage before impact");
    frames(1);
    if (player_hp !== 17 || player_block !== 0 || !player_damaged || !shield_absorbed)
      $fatal(1, "partial block must absorb two of three damage");
    frames(17);
    if (energy !== 0 || hand0 !== 0 || !animation_busy)
      $fatal(1, "new hand must wait for Boss to return");
    frames(1);
    repeat (3) @(negedge clk);
    if (state !== 1 || energy !== 2 || hand0 !== 3 || hand_round !== 1)
      $fatal(1, "next turn did not start");

    // 治疗限制与回血数值检查。
    dut.player_hp = 6'd18;
    press(2);
    if (animation_busy || energy !== 2 || hand0 !== 3) $fatal(1, "full HP HEAL must not animate");
    dut.player_hp = 6'd13;
    press(2);
    frames(1);
    if (player_hp !== 17 || energy !== 0) $fatal(1, "HEAL must restore 4 HP");
    frames(24);

    // 失败、重开和动画中复位。
    dut.player_hp = 6'd2;
    press(3);
    frames(25);
    if (state !== 4 || player_hp !== 0) $fatal(1, "defeat failed");
    press(2);
    if (state !== 1 || boss_id !== 0 || player_hp !== 18 || energy !== 2)
      $fatal(1, "restart after defeat failed");
    press(3);
    reset = 1;
    repeat (2) @(negedge clk);
    if (state !== 0 || animation_busy) $fatal(1, "reset must cancel the animation");

    // 通过按键完整通关。
    reset = 0;
    playthrough;

    // 第二关加盾与禁止连续加盾。
    press(2);
    dut.boss_id = 2'd1;
    dut.next_move = 3'd5;
    dut.lfsr = 8'd2;
    end_turn;
    if (enemy_block !== 3 || player_hp !== 18 || next_move === 5)
      $fatal(1, "second Boss shield or repeat rule failed");

    // 第三关蓄力、重击与护盾抵伤。
    dut.boss_id   = 2'd2;
    dut.next_move = 3'd7;
    dut.player_hp = 6'd12;
    end_turn;
    if (next_move !== 6 || boss_damage !== 10 || player_hp !== 12)
      $fatal(1, "charge must announce attack 10");
    dut.player_block = 5'd3;
    press(3);
    frames(7);
    if (player_hp !== 5 || player_block !== 0 || !shield_absorbed)
      $fatal(1, "charged attack damage failed");

    $display("PASS: Game");
    $finish;
  end
  initial begin
    // 仿真超时说明检验不通过
    #100000;
    $fatal(1, "test timed out");
  end
endmodule
