#ifndef ARCADE_H
#define ARCADE_H
#include <stdint.h>

enum {
    K_UP = 1u<<0, K_DOWN = 1u<<1, K_LEFT = 1u<<2, K_RIGHT = 1u<<3,
    K_FIRE = 1u<<4, K_UP2 = 1u<<5, K_DOWN2 = 1u<<6, K_LEFT2 = 1u<<7,
    K_RIGHT2 = 1u<<8, K_FIRE2 = 1u<<9, K_OK = 1u<<10, K_ESC = 1u<<11,
    K_PAUSE = 1u<<12, K_RESET = 1u<<13
};
void tanks_init(uint32_t seed);
void tanks_step(uint32_t keys, uint32_t pressed);
void tanks_draw(volatile uint32_t *v);
uint32_t tanks_hud(void);
unsigned tanks_match_ticks(void);
unsigned tanks_draws(void);
uint32_t tanks_loadout(unsigned index);
void cards_init(void);
void cards_step(uint32_t keys, uint32_t pressed);
void cards_draw(volatile uint32_t *v);
#endif
