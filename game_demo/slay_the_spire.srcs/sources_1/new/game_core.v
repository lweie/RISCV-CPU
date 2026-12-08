`timescale 1ns / 1ps
// 游戏核心逻辑
module game_core #(
    parameter integer ADVANCE_WHILE_IDLE = 1
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       frame_tick,
    input  wire       left_press,
    input  wire       right_press,
    input  wire       confirm_press,
    input  wire       end_press,
    output reg  [2:0] state,
    output reg  [1:0] selected_card,
    output reg  [1:0] hand_round,
    output reg  [5:0] player_hp,
    output reg  [5:0] enemy_hp,
    output reg  [4:0] player_block,
    output reg  [1:0] energy,
    output reg  [2:0] hand0,
    output reg  [2:0] hand1,
    output reg  [2:0] hand2,
    output wire       animation_busy,
    output wire [4:0] animation_frame,
    output reg  [2:0] action,
    output reg        player_damaged,
    output reg        shield_absorbed,
    output reg  [1:0] boss_id,
    output wire [5:0] enemy_max_hp,
    output reg  [2:0] enemy_block,
    output reg  [2:0] next_move,
    output wire [3:0] atk_value,
    output wire [3:0] burst_value,
    output wire [5:0] boss_damage,
    output wire [3:0] def_value,
    output reg        enemy_damaged,
    output reg        enemy_shield_absorbed
);
  //状态编号如下：
  localparam TITLE = 3'd0, PLAYER = 3'd1, ENEMY = 3'd2, WIN = 3'd3, LOSE = 3'd4;
  localparam REWARD = 3'd5, PICK_DECK = 3'd6, PICK_MOVE = 3'd7;
  localparam EMPTY = 3'd0, ATK = 3'd1, DEF = 3'd2, HEAL = 3'd3, BURST = 3'd4, BOSS_ATK = 3'd5, BOSS_BLOCK = 3'd6, BOSS_CHARGE = 3'd7;

  // Boss 行动状态编号
  localparam MOVE_BLOCK = 3'd5;
  localparam MOVE_HEAVY = 3'd6;
  localparam MOVE_CHARGE = 3'd7;

  localparam [4:0] ACTION_FRAMES = 5'd24, SHIELD_FRAMES = 5'd18;

  // 选牌与费用
  reg [2:0] card;
  always @* begin
    case (selected_card)
      2'd0:    card = hand0;
      2'd1:    card = hand1;
      default: card = hand2;
    endcase
  end
  wire [1:0] cost = (card == HEAL || card == BURST) ? 2'd2 : 2'd1;

  // 卡牌强化与关卡参数
  reg [1:0] atk_bonus, def_bonus;
  assign atk_value = 4'd3 + {2'b0, atk_bonus};
  assign burst_value = atk_bonus == 0 ? 4'd5 : atk_bonus == 1 ? 4'd7 : 4'd8;
  assign def_value = 4'd2 + {2'b0, def_bonus};
  assign enemy_max_hp = boss_id == 0 ? 6'd12 : boss_id == 1 ? 6'd18 : 6'd28;

  // 伤害与护盾结算
  wire [5:0] attack_damage = action == BURST ? {2'b0, burst_value} : {2'b0, atk_value};
  wire [5:0] enemy_block_hp = {3'b0, enemy_block};
  wire [5:0] enemy_hp_loss = attack_damage > enemy_block_hp ? attack_damage - enemy_block_hp : 6'd0;
  assign boss_damage = next_move == MOVE_HEAVY ? 6'd10 : {3'b0, next_move};
  wire [5:0] incoming_damage = {1'b0, player_block} >= boss_damage
                               ? 6'd0 : boss_damage - {1'b0, player_block};

  // 伪随机数的生成：8 位最大长度 LFSR，非零种子遍历 255 个状态。
  reg [7:0] lfsr;
  wire [7:0] lfsr_next = {lfsr[6:0], lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]};
  wire [7:0] sample = lfsr - 8'd1;
  reg [2:0] deck_id;
  reg [2:0] last_move;

  // 玩家手牌：六套牌序各分三手。每个周期发完 9 张牌后才重新抽牌序。
  reg [8:0] dealt_hand;
  always @* begin
    case ({
      deck_id, hand_round
    })
      5'd0, 5'd6, 5'd21:   dealt_hand = {ATK, DEF, ATK};
      5'd1:                dealt_hand = {HEAL, ATK, DEF};
      5'd2:                dealt_hand = {BURST, ATK, DEF};
      5'd4:                dealt_hand = {ATK, HEAL, DEF};
      5'd5:                dealt_hand = {BURST, DEF, ATK};
      5'd8:                dealt_hand = {DEF, ATK, BURST};
      5'd9:                dealt_hand = {ATK, DEF, HEAL};
      5'd10:               dealt_hand = {DEF, ATK, ATK};
      5'd12:               dealt_hand = {BURST, DEF, HEAL};
      5'd13, 5'd14, 5'd18: dealt_hand = {ATK, ATK, DEF};
      5'd16:               dealt_hand = {ATK, ATK, HEAL};
      5'd17:               dealt_hand = {DEF, BURST, DEF};
      5'd20:               dealt_hand = {DEF, HEAL, ATK};
      5'd22:               dealt_hand = {DEF, BURST, ATK};
      default:             dealt_hand = {EMPTY, EMPTY, EMPTY};
    endcase
  end

  //boss的出招策略：第一关固定攻击 3，第二关排除连续强攻或加盾，第三关蓄力后只允许重击。
  reg [2:0] move0, move1, move2;
  reg [1:0] move_count;
  always @* begin
    move0 = 3'd3;
    move1 = 3'd4;
    move2 = MOVE_BLOCK;
    move_count = 2'd2;
    case (boss_id)
      //第二关
      2'd1: begin
        move1 = last_move == 3'd4 ? MOVE_BLOCK : 3'd4;
        if (last_move != 3'd4 && last_move != MOVE_BLOCK) move_count = 2'd3;
      end
      //第三关
      2'd2: begin
        move0 = 3'd4;
        move1 = MOVE_CHARGE;
        if (last_move == MOVE_CHARGE) begin
          move0 = MOVE_HEAVY;
          move_count = 2'd1;
        end else if (last_move != MOVE_BLOCK) move_count = 2'd3;
      end
      //第一关
      default: begin
        move_count = 2'd1;
      end
    endcase
  end
  //随机boss出招
  wire [1:0] move_index = move_count == 2 ? {1'b0, sample[0]} : sample % 8'd3;
  wire [2:0] chosen_move = move_count == 1 || move_index == 0 ? move0 :
                           move_index == 1 ? move1 : move2;
  //动画显示相关参数
  reg [4:0] frames_left;
  reg waiting_for_frame;
  assign animation_busy  = (action != EMPTY);
  assign animation_frame = waiting_for_frame ? 5'd0 : frames_left;

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      state <= TITLE;
      selected_card <= 0;
      hand_round <= 0;
      player_hp <= 18;
      enemy_hp <= 12;
      player_block <= 0;
      energy <= 0;
      hand0 <= EMPTY;
      hand1 <= EMPTY;
      hand2 <= EMPTY;
      action <= EMPTY;
      frames_left <= 0;
      waiting_for_frame <= 0;
      player_damaged <= 0;
      shield_absorbed <= 0;
      boss_id <= 0;
      enemy_block <= 0;
      next_move <= 0;
      last_move <= 0;
      deck_id <= 0;
      atk_bonus <= 0;
      def_bonus <= 0;
      lfsr <= 8'd13;
      enemy_damaged <= 0;
      enemy_shield_absorbed <= 0;
    end else if (animation_busy) begin
      // 保证同一时间只有一个动作，角色位置在一帧内保持稳定。
      if (frame_tick) begin
        if (waiting_for_frame) begin
          waiting_for_frame <= 0;
          // 治疗和防御直接响应按键
          if (action == HEAL) player_hp <= player_hp >= 14 ? 6'd18 : player_hp + 6'd4;
          else if (action == DEF) player_block <= player_block + {1'b0, def_value};
          // 加盾与蓄力都在动画起始帧完成，玩家的护盾随敌方行动耗尽。
          else if (action == BOSS_BLOCK || action == BOSS_CHARGE) begin
            if (action == BOSS_BLOCK) enemy_block <= boss_id == 1 ? 3'd3 : 3'd4;
            player_block <= 0;
          end
        end else if (frames_left == 5'd1) begin
          frames_left <= 0;
          action <= EMPTY;
          player_damaged <= 0;
          shield_absorbed <= 0;
          enemy_damaged <= 0;
          enemy_shield_absorbed <= 0;
          if (state == ENEMY) begin
            if (player_hp == 0) begin
              state <= LOSE;
            end else begin
              last_move <= next_move;
              // 更新手牌，若已发完三轮则重新抽牌序
              if (hand_round == 2) begin
                hand_round <= 0;
                state <= PICK_DECK;
              end else begin
                hand_round <= hand_round + 1'b1;
                state <= PICK_MOVE;
              end
            end
          end else if (enemy_hp == 0) begin
            energy <= 0;
            // 最后一击播完才切换画面。前两关选择强化，第三关直接胜利。
            selected_card <= 0;
            state <= boss_id == 2 ? WIN : REWARD;
          end
        end else begin
          frames_left <= frames_left - 1'b1;
          //处理攻击的延迟特效显示
          if (frames_left == 5'd19) begin
            if (action == ATK || action == BURST) begin
              // 命中帧先扣 Boss 护盾，再扣余量。仅实际扣血时显示闪红。
              enemy_block <= attack_damage >= enemy_block_hp ? 3'd0 : enemy_block - attack_damage[2:0];
              enemy_hp <= enemy_hp <= enemy_hp_loss ? 6'd0 : enemy_hp - enemy_hp_loss;
              enemy_damaged <= enemy_hp_loss != 0;
              enemy_shield_absorbed <= enemy_block != 0;
            end else if (action == BOSS_ATK) begin
              player_hp <= player_hp <= incoming_damage ? 6'd0 : player_hp - incoming_damage;
              player_damaged <= incoming_damage != 0;
              shield_absorbed <= player_block != 0;
              player_block <= 0;
            end
          end
        end
      end
    end else begin
      case (state)  //处理模式状态转化
        TITLE, WIN, LOSE: begin
          if (confirm_press) begin
            state <= PICK_DECK;
            selected_card <= 0;
            hand_round <= 0;
            player_hp <= 18;
            enemy_hp <= 12;
            player_block <= 0;
            energy <= 0;
            boss_id <= 0;
            enemy_block <= 0;
            last_move <= 0;
            next_move <= 0;
            atk_bonus <= 0;
            def_bonus <= 0;
          end else if (ADVANCE_WHILE_IDLE != 0) lfsr <= lfsr_next;
        end

        PLAYER: begin
          if (end_press) begin
            state <= ENEMY;
            energy <= 0;
            hand0 <= EMPTY;
            hand1 <= EMPTY;
            hand2 <= EMPTY;
            enemy_block <= 0;
            action <= next_move == MOVE_BLOCK ? BOSS_BLOCK :
                      next_move == MOVE_CHARGE ? BOSS_CHARGE : BOSS_ATK;
            frames_left <= next_move == MOVE_BLOCK || next_move == MOVE_CHARGE
                           ? SHIELD_FRAMES : ACTION_FRAMES;
            waiting_for_frame <= 1;
          end else if (confirm_press) begin
            // 处理能否正确出牌，并初始化动画帧数
            if (card != EMPTY && energy >= cost && !(card == HEAL && player_hp == 18)) begin
              energy <= energy - cost;
              case (selected_card)
                0: hand0 <= EMPTY;
                1: hand1 <= EMPTY;
                2: hand2 <= EMPTY;
              endcase
              action <= card;
              frames_left <= card == DEF ? SHIELD_FRAMES : ACTION_FRAMES;
              waiting_for_frame <= 1;
            end
          end else if (left_press && selected_card != 0)  //处理左移右移
            selected_card <= selected_card - 1'b1;
          else if (right_press && selected_card != 2) selected_card <= selected_card + 1'b1;
        end

        REWARD: begin
          // 沿用战斗的选中框，左槽强化攻击，右槽强化防御。
          if (confirm_press) begin
            if (selected_card == 0) atk_bonus <= atk_bonus + 1'b1;
            else def_bonus <= def_bonus + 1'b1;
            boss_id <= boss_id + 1'b1;
            enemy_hp <= boss_id == 0 ? 6'd18 : 6'd28;
            // 每次确认强化回复 2 点生命，最高回到 18
            player_hp <= player_hp >= 16 ? 6'd18 : player_hp + 6'd2;
            player_block <= 0;
            enemy_block <= 0;
            selected_card <= 0;
            hand_round <= 0;
            last_move <= 0;
            next_move <= 0;
            state <= PICK_DECK;
          end else if (left_press) selected_card <= 0;
          else if (right_press) selected_card <= 1;
        end

        //生成随机种子
        PICK_DECK: begin
          // 252 个有效输入分给六套牌序，每套对应 42 个输入。
          lfsr <= lfsr_next;
          if (sample < 8'd252) begin
            deck_id <= sample % 8'd6;
            state   <= PICK_MOVE;
          end
        end

        PICK_MOVE: begin
          // 决定boss的随机出招与下一回合玩家手牌
          if (move_count != 1) lfsr <= lfsr_next;
          if (move_count != 2 || sample < 8'd254) begin
            next_move <= chosen_move;
            {hand0, hand1, hand2} <= dealt_hand;
            energy <= 2;
            selected_card <= 0;
            state <= PLAYER;
          end
        end
        default: state <= TITLE;
      endcase
    end
  end
endmodule
