// RV32IM port of game_demo 929f7cd game_core.v. One tick per VGA frame.
#include "arcade.h"

enum { TITLE, PLAYER, ENEMY, WIN, LOSE, REWARD };
enum { EMPTY, ATK, DEF, HEAL, BURST, BOSS_ATK, BOSS_BLOCK, BOSS_CHARGE };
enum { BLOCK = 5, HEAVY = 6, CHARGE = 7 };
enum { HERO_HIT = 1, BOSS_HIT = 2, HEAL_FX = 4, SHIELD = 8, BOSS_SHIELD = 16, ERROR = 32 };

// The first 24 bytes are the little-endian MMIO layout in card_renderer.v.
static union {
    struct {
        uint8_t state, selected, round, energy;
        uint8_t hand[3], boss;
        uint8_t hp, enemy, block, guard;
        uint8_t move, attack, defense, burst;
        uint8_t hp_width, enemy_width, max_hp, damage;
        uint8_t hero_dx, boss_dx, rise, effects;
    };
    uint32_t words[6];
} s;

static uint8_t seed, deck, action, remaining, impact, error_frames;
static const uint8_t decks[6][3][3] = {
    {{ATK,DEF,ATK},   {HEAL,ATK,DEF},  {BURST,ATK,DEF}},
    {{ATK,HEAL,DEF},  {BURST,DEF,ATK}, {ATK,DEF,ATK}},
    {{DEF,ATK,BURST}, {ATK,DEF,HEAL},  {DEF,ATK,ATK}},
    {{BURST,DEF,HEAL},{ATK,ATK,DEF},   {ATK,ATK,DEF}},
    {{ATK,ATK,HEAL},  {DEF,BURST,DEF}, {ATK,ATK,DEF}},
    {{DEF,HEAL,ATK},  {ATK,DEF,ATK},   {DEF,BURST,ATK}}
};

// As in game_core, a nonzero 8-bit LFSR and rejection sampling avoid bias.
static unsigned draw(unsigned count) {
    unsigned sample;
    do {
        sample = seed - 1;
        seed = (seed << 1) | (((seed >> 7) ^ (seed >> 5) ^ (seed >> 4) ^ (seed >> 3)) & 1);
    } while (sample >= (255u / count) * count);
    return sample % count;
}

static void deal(void) {
    if (!s.round) deck = draw(6);
    for (unsigned i = 0; i < 3; ++i) s.hand[i] = decks[deck][s.round][i];
    unsigned prev = s.move;
    if (s.boss == 0) s.move = 3;
    else if (s.boss == 1) {
        // Stage two never repeats the 4-point attack or block.
        unsigned pick = draw(prev == 4 || prev == BLOCK ? 2 : 3);
        s.move = !pick ? 3 : (pick == 2 || prev == 4) ? BLOCK : 4;
    } else if (prev == CHARGE) s.move = HEAVY;
    else {
        unsigned pick = draw(prev == BLOCK ? 2 : 3);
        s.move = !pick ? 4 : pick == 1 ? CHARGE : BLOCK;
    }
    s.damage = s.move == HEAVY ? 10 : s.move;
    s.selected = 0;
    s.energy = 2;
    s.state = PLAYER;
}

void cards_init(void) {
    for (unsigned i = 0; i < 6; ++i) s.words[i] = 0;
    s.hp = 18;
    s.max_hp = s.enemy = 12;
    s.attack = 3;
    s.defense = 2;
    s.burst = 5;
    seed = 13;
    action = remaining = impact = error_frames = 0;
}

static unsigned heal(unsigned amount) {
    unsigned hp = s.hp + amount;
    return hp > 18 ? 18 : hp;
}

static unsigned subtract(unsigned hp, unsigned loss) {
    return hp > loss ? hp - loss : 0;
}

static void start(unsigned card) {
    action = card;
    impact = 0;
    remaining = (card == DEF || card >= BOSS_BLOCK) ? 18 : 24;
    if (card == HEAL) s.hp = heal(4);
    if (card == DEF) s.block += s.defense;
    if (card == BOSS_BLOCK) s.guard = s.boss == 1 ? 3 : 4;
    if (card >= BOSS_BLOCK) s.block = 0;
}

static void animate(void) {
    // Damage is applied once, after six frames. Inputs stay locked until idle.
    if (--remaining == 18) {
        if (action == ATK || action == BURST) {
            unsigned power = action == ATK ? s.attack : s.burst;
            impact = (s.guard ? BOSS_SHIELD : 0) | (power > s.guard ? BOSS_HIT : 0);
            s.enemy = subtract(s.enemy, subtract(power, s.guard));
            s.guard = subtract(s.guard, power);
        } else if (action == BOSS_ATK) {
            impact = (s.block ? SHIELD : 0) | (s.damage > s.block ? HERO_HIT : 0);
            s.hp = subtract(s.hp, subtract(s.damage, s.block));
            s.block = 0;
        }
    }
    if (remaining) return;
    action = EMPTY;
    if (!s.hp) s.state = LOSE;
    else if (!s.enemy) {
        s.selected = s.energy = 0;
        s.state = s.boss == 2 ? WIN : REWARD;
    } else if (s.state == ENEMY) {
        s.round = (s.round + 1) % 3;
        deal();
    }
}

void cards_step(uint32_t keys, uint32_t pressed) {
    (void)keys;
    if (action) { animate(); return; }
    unsigned confirm = pressed & (K_FIRE | K_OK);
    if (s.state == TITLE || s.state == WIN || s.state == LOSE) {
        if (!confirm) { (void)draw(1); return; }
        unsigned saved = seed;
        cards_init();
        seed = saved;
        deal();
        return;
    }
    if (pressed) error_frames = 0;
    else if (error_frames) --error_frames;
    if (s.state == PLAYER && (pressed & (K_DOWN | K_DOWN2))) {
        s.state = ENEMY;
        s.energy = s.guard = 0;
        s.hand[0] = s.hand[1] = s.hand[2] = EMPTY;
        start(s.move == BLOCK ? BOSS_BLOCK : s.move == CHARGE ? BOSS_CHARGE : BOSS_ATK);
    } else if (confirm && s.state == REWARD) {
        if (s.selected) ++s.defense;
        else { ++s.attack; s.burst = s.attack == 4 ? 7 : 8; }
        s.max_hp = s.enemy = ++s.boss == 1 ? 18 : 28;
        s.hp = heal(2);
        s.block = s.guard = s.round = s.move = 0;
        deal();
    } else if (confirm) {
        unsigned card = s.hand[s.selected];
        unsigned cost = card == HEAL || card == BURST ? 2 : 1;
        if (!card || (card == HEAL && s.hp == 18)) return;
        if (s.energy < cost) { error_frames = 30; return; }
        s.energy -= cost;
        s.hand[s.selected] = EMPTY;
        start(card);
    } else if ((pressed & (K_LEFT | K_LEFT2)) && s.selected) --s.selected;
    else if ((pressed & (K_RIGHT | K_RIGHT2)) && s.selected < (s.state == REWARD ? 1 : 2))
        ++s.selected;
}

void cards_draw(volatile uint32_t *v) {
    static const uint8_t dx[] = {0,0,0,0,0,8,8,16,16,24,24,32,32,32,32,32,32,32,32,24,24,16,16,8,8};
    s.hp_width = (s.hp * 176 + 17) / 18;
    s.enemy_width = (s.enemy * 176 + s.max_hp - 1) / s.max_hp;
    s.hero_dx = (action == ATK || action == BURST) ? dx[remaining] : 0;
    s.boss_dx = action == BOSS_ATK ? dx[remaining] : 0;
    s.rise = 20 - (remaining / 5) * 5;
    s.effects = error_frames ? ERROR : action == DEF ? SHIELD :
                action == HEAL ? HEAL_FX : action == BOSS_BLOCK ? BOSS_SHIELD :
                remaining >= 9 && remaining <= 18 ? impact : 0;
    for (unsigned i = 0; i < 6; ++i) v[i] = s.words[i];
}
