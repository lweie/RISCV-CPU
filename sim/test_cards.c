// From repository root: cc -std=c11 -O2 sim/test_cards.c -o test_cards && ./test_cards
// Include the game once so tests can also seed isolated actions and inspect timing.
#include <stdio.h>
#include <assert.h>
#include "../software/arcade/cards.c"

static uint32_t video[6];
static void tick(unsigned key) {
    cards_step(key, key);
    cards_draw(video);
}
static void wait_idle(void) {
    for (int i = 0; i < 25 && action; ++i) tick(0);
    assert(!action);
}
static void play(int slot) {
    tick(K_LEFT);
    tick(K_LEFT);
    for (int i = 0; i < slot; ++i) tick(K_RIGHT);
    tick(K_FIRE);
    assert(action);
    wait_idle();
}
static void end_turn(void) {
    tick(K_DOWN);
    assert(s.state == ENEMY);
    wait_idle();
}

int main(void) {
    cards_init();
    tick(K_OK);
    assert(video[0] == 0x02000001 && video[1] == 0x00010201);
    assert(video[2] == 0x00000c12 && video[3] == 0x05020303);
    assert(video[4] == 0x030cb0b0);
    tick(K_RIGHT2);
    tick(K_FIRE);
    assert(s.energy == 1 && s.block == 2 && s.effects == SHIELD);
    tick(K_DOWN2);
    assert(s.state == PLAYER && remaining == 17);
    wait_idle();
    tick(K_FIRE);
    assert(!action && s.energy == 1);
    tick(K_LEFT2);
    tick(K_FIRE);
    for (int i = 0; i < 5; ++i) tick(0);
    assert(s.enemy == 12);
    tick(0);
    assert(s.enemy == 9 && s.effects == BOSS_HIT && s.hero_dx == 32);
    wait_idle();
    tick(K_RIGHT);
    tick(K_RIGHT);
    tick(K_FIRE);
    assert(!action && s.effects == ERROR && s.hand[2] == ATK);
    end_turn();
    assert(s.hp == 17 && s.block == 0 && s.hand[0] == HEAL);
    s.hp = 18;
    tick(K_FIRE);
    assert(!action && s.energy == 2);
    s.hp = 13;
    play(0);
    assert(s.hp == 17);
    s.hp = 1;
    end_turn();
    assert(!s.hp && s.state == LOSE);
    tick(K_OK);
    assert(s.hp == 18 && s.energy == 2 && !s.boss && s.state == PLAYER);

    // Same fixed-seed key sequence as game_demo's tb_game_core.v.
    cards_init();
    tick(K_OK);
    play(0); play(1); end_turn();
    play(0); end_turn();
    play(0); end_turn();
    play(2);
    assert(s.state == REWARD && !s.boss);
    tick(K_OK);
    assert(s.boss == 1 && s.max_hp == 18 && s.attack == 4 && s.burst == 7);
    play(0); play(2); end_turn();
    play(0); play(1); end_turn();
    play(1); end_turn();
    play(2);
    assert(s.state == REWARD && s.boss == 1);
    tick(K_OK);
    assert(s.boss == 2 && s.max_hp == 28 && s.attack == 5 && s.burst == 8);
    play(0); play(1); end_turn();
    play(0); play(2); end_turn();
    play(0); play(1); end_turn();
    play(0); play(2);
    assert(s.state == WIN && !s.enemy && s.boss == 2);

    // Isolate uncommon moves, the other reward, and restart during animation.
    cards_init();
    s.state = REWARD;
    tick(K_RIGHT); tick(K_OK);
    assert(s.defense == 3 && s.attack == 3);
    s.move = BLOCK;
    end_turn();
    assert(s.guard == 3 && s.move != BLOCK);
    s.boss = 2;
    s.move = CHARGE;
    end_turn();
    assert(s.move == HEAVY && s.damage == 10);
    s.block = 3;
    tick(K_DOWN);
    for (int i = 0; i < 6; ++i) tick(0);
    assert(s.hp == 11 && s.effects == (HERO_HIT | SHIELD));
    cards_init();
    assert(s.state == TITLE && !remaining && !action);
    puts("PASS_CARDS: 3 stages, rewards, animation, loss/restart, MMIO");
    return 0;
}
