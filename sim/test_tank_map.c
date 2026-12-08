// From the repo root: cc -std=c11 -O2 sim/test_tank_map.c -o maptest && ./maptest
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../software/arcade/tank_map.h"

enum { W = 19, H = 13, N = W*H, SAMPLES = 4096 };
typedef struct {
    unsigned walls, loops, dead_ends, min_walls, max_walls;
} Stats;

static void inspect(Stats *s, int tree)
{
    assert(map[0].top == 0x7ffff && map[H].top == 0x7ffff);
    assert(map[H].left == 0);
    for (int y = 0; y < H; ++y) {
        assert((map[y].left & 0x80001) == 0x80001);
        assert(map[y].left < (1u << (W+1)) && map[y].top < (1u << W));
    }
    if (!tree) {
        assert(!(map[1].left & (1u << 2)));
        assert(!(map[11].left & (1u << 17)));
    }

    unsigned char seen[N] = {0};
    int queue[N] = {0}, count = 1;
    seen[0] = 1;
    unsigned degree_sum = 0, dead = 0;
    for (int i=0; i<count; ++i) {
        int p = queue[i], x = p%W, y = p/W;
        unsigned b = 1u << x;
        unsigned edge[4] = {map[y].left & b, map[y].left & (b<<1),
                            map[y].top & b, map[y+1].top & b};
        int next[4] = {p-1,p+1,p-W,p+W};
        unsigned degree = 0;
        for (int k=0; k<4; ++k) {
            if (edge[k]) continue;
            ++degree;
            int q = next[k];
            assert(q >= 0 && q < N);
            if (!seen[q]) {
                seen[q] = 1;
                queue[count++] = q;
            }
        }
        dead += degree == 1;
        degree_sum += degree;
    }
    assert(count == N && degree_sum%2 == 0);
    unsigned open = degree_sum/2;
    unsigned walls = W*(H-1) + H*(W-1) - open;
    unsigned loops = open - (N-1);
    assert(tree ? open == N-1 : open > N-1);
    s->walls += walls;
    s->loops += loops;
    s->dead_ends += dead;
    if (walls < s->min_walls) s->min_walls = walls;
    if (walls > s->max_walls) s->max_walls = walls;
}

static void report(const char *kind, Stats s)
{
    printf("%s: mean interior walls %.2f [%u..%u], independent loops %.2f, dead ends %.2f\n",
           kind, (double)s.walls/SAMPLES, s.min_walls, s.max_walls,
           (double)s.loops/SAMPLES, (double)s.dead_ends/SAMPLES);
}

int main(void)
{
    Stats tree = {.min_walls = 2*N}, arena = {.min_walls = 2*N};
    MapRow initial[14], sample[14], last[14] = {{0}};
    for (uint32_t seed=0; seed<SAMPLES; ++seed) {
        uint32_t rng = seed ? seed : 0x9e3779b9u;
        maze_tree(&rng);
        inspect(&tree,1);
        memcpy(initial,map,sizeof map);
        generate_map(seed);
        inspect(&arena,0);
        for (int i=0; i<=H; ++i) {
            assert(!(map[i].left & ~initial[i].left));
            assert(!(map[i].top & ~initial[i].top));
        }
        assert(memcmp(last,map,sizeof map) != 0);
        memcpy(last,map,sizeof map);
        memcpy(sample,map,sizeof map);
        generate_map(~seed);
        generate_map(seed);
        assert(memcmp(sample,map,sizeof map) == 0);
    }
    report("DFS",tree);
    report("DFS + loops",arena);
    printf("PASS_TANK_MAP: %d seeds, %d reachable cells each, closed perimeter, repeatable\n",
           SAMPLES,N);
    return 0;
}
