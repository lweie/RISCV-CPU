// From repo root: cc -std=c11 -O2 sim/test_tank.c -o test_tank && ./test_tank
#include <assert.h>
#include <stdio.h>
#include "../software/arcade/tanks.c"

static void tick(unsigned key) { tanks_step(key,key); }
static void verify_map(void)
{
    uint32_t hash = 0;
    for (int i=0; i<14; ++i) {
        hash = ((hash<<5) | (hash>>27)) ^ map[i].left;
        hash = ((hash<<5) | (hash>>27)) ^ map[i].top;
    }
    assert(hash == 0x4f6583d8); // Same checksum in tb_tank_renderer.sv
    // Flood-fill the centres using the actual collision test.
    int seen[13][19] = {{0}};
    Point queue[13*19] = {{1,1}};
    seen[1][1] = 1;
    int count = 1;
    for (int head=0; head<count; ++head) {
        int col = queue[head].x, row = queue[head].y;
        int x = 32+32*col, y = 64+32*row;
        assert(!blocked(x,y,BODY));
        for (int dir=0; dir<8; dir+=2) {
            if (blocked(x+16*dx[dir],y+16*dy[dir],BODY)) continue;
            int nx = col+dx[dir], ny = row+dy[dir];
            assert(nx>=0 && nx<19 && ny>=0 && ny<13);
            if (!seen[ny][nx]) {
                queue[count++] = (Point){nx,ny};
                seen[ny][nx] = 1;
            }
        }
    }
    assert(count == 13*19);
}

static void play(unsigned input)
{
    players[1].pos = (Point){128,96};
    tick(input);
    for (int i=0; i<20; ++i) tick(0);
}

int main(void)
{
    uint32_t regs[9];
    verify_map();
    tanks_init();
    tanks_draw(regs);
    assert(regs[0]==0x18040 && regs[1]==0x268240 && regs[8]==0xc0140);
    assert(tanks_hud()==0x5a000000);
    tick(K_UP | K_UP2 | K_FIRE | K_FIRE2);
    assert(players[0].pos.x==66 && players[1].pos.x==574);
    assert(dots[0].life && dots[3].life);
    for (int i=0; i<21; ++i) tanks_step(K_UP|K_UP2,0);
    assert(dots[0].dx<0 && dots[3].dx>0); // Reflected by the two opposite walls
    for (int i=0; i<50; ++i) tanks_step(K_UP|K_UP2,0);
    assert(players[0].pos.x==130 && players[1].pos.x==510);
    tick(K_RIGHT|K_LEFT2);
    assert(players[0].dir==1 && players[1].dir==3);
    tanks_init();
    play(K_FIRE|K_FIRE2);
    assert(result==3 && (tanks_hud()&0xffff)==0);
    tick(K_OK);
    play(K_FIRE);
    assert(result==1 && players[0].wins==1);
    tick(K_OK);
    play(K_FIRE);
    assert(result==4 && players[0].wins==2);
    tick(K_OK);
    assert(tanks_hud()==0x5a000000);
    play(K_FIRE2);
    assert(result==2 && players[1].wins==1);
    tick(K_OK);
    play(K_FIRE2);
    assert(result==5 && players[1].wins==2);
    tick(K_OK);
    players[0].pos = (Point){320,256};
    tick(0);
    tanks_draw(regs);
    assert(!regs[8] && (regs[0]&(1u<<23)));
    dots[3] = (Dot){{312,256},4,0,10};
    tick(0);
    assert(!result && !players[0].shield && !dots[3].life);
    for (int i=2; i<ROUND_TICKS; ++i) tick(0);
    assert(tanks_hud()==0x30000);
    tick(K_OK);

    // Concurrent held keys, turns and repeated inputs must never escape the arena.
    uint32_t rng=0x12345678, last=0;
    for (int i=0; i<60000; ++i) {
        if (i%12==0) rng = 1664525u*rng+1013904223u;
        unsigned k = (rng>>20)&1023;
        tanks_step(k,(k&~last)|K_OK);
        last = k;
        for (unsigned j=0; j<2; ++j)
            assert(!blocked(players[j].pos.x,players[j].pos.y,BODY));
        assert(!near_point(players[0].pos,players[1].pos,22));
        for (unsigned j=0; j<6; ++j)
            if (dots[j].life) assert(!blocked(dots[j].pos.x,dots[j].pos.y,BEAD));
    }
    puts("PASS_TANK");
}
