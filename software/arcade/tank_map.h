#ifndef TANK_MAP_H
#define TANK_MAP_H

#include <stdint.h>

// Each bit marks the left or top edge of one cell. Column 19 and row 13
// close the perimeter. The same masks are published to the video controller.
typedef struct { uint32_t left, top; } MapRow;
static MapRow map[14];

static uint32_t maze_random(uint32_t *state)
{
    uint32_t x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    return *state = x;
}

// Iterative DFS. A one-hot column and two empty sentinel rows make all four
// neighbour probes safe, even at corners. One byte per tree edge suffices
// for backtracking; no recursive calls, heap or per-cell coordinate pairs.
static void maze_tree(uint32_t *rng)
{
    uint8_t history[19*13-1];
    uint32_t unseen[15];
    unseen[0] = unseen[14] = 0;
    for (unsigned i=0; i<13; ++i) {
        map[i].left = 0xfffff;
        map[i].top = unseen[i+1] = 0x7ffff;
    }
    map[13].left = 0;
    map[13].top = 0x7ffff;
    unsigned depth = 0, row = 1, heading = 0;
    uint32_t bit = 1;
    for (;;) {
        unseen[row] &= ~bit;
        uint32_t r = maze_random(rng);
        // One in four visits prefers straight corridors. Vary the order
        // of the remaining directions to avoid a clockwise spiral bias.
        unsigned dir = (r & 3) ? (r >> 30) : heading;
        unsigned step = (r & 4) ? 1 : 3;
        unsigned tries;
        for (tries=0; tries<4; ++tries, dir=(dir+step)&3) {
            if (dir == 0) {
                if (!(unseen[row] & (bit << 1))) continue;
                bit <<= 1;
                map[row-1].left &= ~bit;
            } else if (dir == 1) {
                if (!(unseen[row+1] & bit)) continue;
                map[row++].top &= ~bit;
            } else if (dir == 2) {
                if (!(unseen[row] & (bit >> 1))) continue;
                map[row-1].left &= ~bit;
                bit >>= 1;
            } else {
                if (!(unseen[row-1] & bit)) continue;
                map[--row].top &= ~bit;
            }
            history[depth++] = (uint8_t)dir;
            heading = dir;
            break;
        }
        if (tries != 4) continue;
        if (!depth) return;
        switch (history[--depth]) {
            case 0: bit >>= 1; break;
            case 1: --row; break;
            case 2: bit <<= 1; break;
            default: ++row; break;
        }
    }
}

// Remove 3/8 of remaining interior edges on average. Bitwise sampling
// opens a full row at a time and cannot disconnect any part of the tree.
static uint32_t maze_openings(uint32_t *rng)
{
    uint32_t mask = maze_random(rng);
    mask |= maze_random(rng);
    return mask & maze_random(rng);
}

static void generate_map(uint32_t seed)
{
    uint32_t rng = seed ? seed : 0x9e3779b9u;
    maze_tree(&rng);
    for (unsigned i=0; i<13; ++i) {
        map[i].left &= ~(maze_openings(&rng) & 0x7fffeu);
        if (i) map[i].top &= ~maze_openings(&rng);
    }
    // Both starting positions have at least one open cell in front.
    map[1].left &= ~(1u<<2);
    map[11].left &= ~(1u<<17);
}

#endif
