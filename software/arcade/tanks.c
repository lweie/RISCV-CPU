// 60 Hz, pixel-space rules for a two-player arcade arena.
#include "arcade.h"
#include "tank_map.h"

enum { ROUND_TICKS=180*60, DROP_TICKS=15*60, BODY=13, BEAD=5, SLOTS=5, DROPS=4, TRAPS=4,
       CHARGE=30, WIDE_TIME=24, HIDE=60, BLAST=15, CG=45, NEXT=105 };
enum { NORMAL, SHIELD, MINE, LASER, RICOCHET };
typedef struct { int x,y; } Point;
typedef struct {
    Point pos;                     // Q8 pixel coordinates
    unsigned dir, cooldown, shield, wins, item;
    unsigned charge, beam_ticks, tagged;
} Player;
typedef struct { Point pos; int dx,dy; unsigned life, reflected; } Dot;
typedef struct { Point pos; unsigned active; } Drop;
typedef struct { Point pos; unsigned age, flash; } Trap;
static Player players[2];
static Dot dots[2*SLOTS];
static Drop drops[DROPS];          // Each type owns one slot on the map.
static Trap traps[TRAPS];
static unsigned ticks, result, elapsed, eliminated;
static unsigned match_ticks, draw_count;
static uint32_t random_state;
static const int16_t sine[64] = {
    0,25,50,74,98,121,142,162,181,198,213,226,237,245,251,255,
    256,255,251,245,237,226,213,198,181,162,142,121,98,74,50,25,
    0,-25,-50,-74,-98,-121,-142,-162,-181,-198,-213,-226,-237,-245,-251,-255,
    -256,-255,-251,-245,-237,-226,-213,-198,-181,-162,-142,-121,-98,-74,-50,-25
};
static Point heading(unsigned d) { return (Point){sine[(d+16)&63],sine[d]}; }
static int pixel(int q) { return (q+128)>>8; }
static Point pixels(Point q) { return (Point){pixel(q.x),pixel(q.y)}; }
static int distance(int a) { return a<0 ? -a : a; }
static int overlaps(Point a, Point b, int r) {
    return distance(a.x-b.x)<r && distance(a.y-b.y)<r;
}
static int inside(Point a, Point b, int r) {
    int dx=a.x-b.x, dy=a.y-b.y;
    return dx*dx+dy*dy <= r*r;
}
// Test both wall segments near a grid intersection; r includes half the line.
static int blocked(int x,int y,int r) {
    if (x<16+r || x>624-r || y<48+r || y>464-r) return 1;
    unsigned col=x>>5, row=(y-32)>>5;
    if (distance((x&31)-16)<r) {
        unsigned lo=(y-48-r+1)>>5, hi=(y-48+r-1)>>5;
        if (((map[lo].left | map[hi].left)>>col)&1u) return 1;
    }
    if (distance((y&31)-16)<r) {
        unsigned lo=(x-16-r+1)>>5, hi=(x-16+r-1)>>5;
        if (((map[row].top>>lo) | (map[row].top>>hi))&1u) return 1;
    }
    return 0;
}
#include "tank_beams.h"
static Beam beams[2];

static void spawn(void) {
    // Draw only from absent types. A full map leaves the RNG untouched.
    unsigned missing[DROPS], count=0;
    for (unsigned i=0;i<DROPS;++i)
        if (!drops[i].active) missing[count++]=i;
    if (!count) return;
    unsigned slot=missing[maze_random(&random_state)%count];
    // Cell centres always leave 16 px to the nearest grid line. A linear
    // fallback after the random start bounds work even for unlucky seeds.
    unsigned cell=maze_random(&random_state) % 247;
    for (unsigned attempt=0; attempt<247; ++attempt) {
        Point q={32+32*(int)(cell%19),64+32*(int)(cell/19)};
        int busy=0;
        for (unsigned j=0;j<2;++j) busy |= inside(q,pixels(players[j].pos),56);
        for (unsigned j=0;j<DROPS;++j)
            if (drops[j].active) busy |= inside(q,drops[j].pos,35);
        for (unsigned j=0;j<TRAPS;++j)
            if (traps[j].age) busy |= inside(q,traps[j].pos,28);
        if (!busy) {
            drops[slot]=(Drop){q,1};
            return;
        }
        cell=(cell+1)%247;
    }
}
static void new_round(void) {
    ticks=result=elapsed=eliminated=0;
    generate_map(maze_random(&random_state));
    for (unsigned i=0;i<2;++i) {
        Player *p=&players[i];
        p->pos=(Point){(i?576:64)*256,(i?416:96)*256};
        p->dir=i?32:0;
        p->cooldown=p->shield=p->item=p->charge=p->beam_ticks=p->tagged=0;
    }
    for (unsigned i=0;i<2*SLOTS;++i) dots[i].life=0;
    for (unsigned i=0;i<TRAPS;++i) traps[i].age=traps[i].flash=0;
    for (unsigned i=0;i<DROPS;++i) drops[i].active=0;
}
void tanks_init(uint32_t seed) {
    random_state=seed ^ 0x91e10da5u;
    if (!random_state) random_state=1;
    players[0].wins=players[1].wins=0;
    match_ticks=draw_count=0;
    new_round();
}

static Point drive(Player *p,unsigned held,unsigned edge) {
    if (p->charge || p->beam_ticks) return p->pos;
    int turn=!!((held|edge)&K_RIGHT)-!!((held|edge)&K_LEFT);
    p->dir=(p->dir+turn)&63;
    int speed=2*(!!(held&K_UP)-!!(held&K_DOWN));
    Point q=p->pos, v=heading(p->dir);
    int x=q.x+speed*v.x, y=q.y+speed*v.y;
    if (x!=q.x && !blocked(pixel(x),pixel(q.y),BODY)) q.x=x;
    if (y!=q.y && !blocked(pixel(q.x),pixel(y),BODY)) q.y=y;
    return q;
}
static void collect(void) {
    for (unsigned i=0;i<DROPS;++i) {
        if (!drops[i].active) continue;
        for (unsigned j=0;j<2;++j) {
            Player *p=&players[j];
            if (!inside(pixels(p->pos),drops[i].pos,14)) continue;
            if (i+1==SHIELD) {
                if (p->shield) continue;
                p->shield=1;
            } else {
                if (p->item || p->charge || p->beam_ticks) continue;
                p->item=i+1;
            }
            drops[i].active=0;
            break;
        }
    }
}
static void place_trap(const Player *p) {
    unsigned slot=0;
    for (unsigned i=0;i<TRAPS;++i) {
        if (!traps[i].age && !traps[i].flash) { slot=i; break; }
        if (traps[i].age>traps[slot].age) slot=i;
    }
    Point v=heading(p->dir), q=pixels(p->pos);
    for (int k=1;k<=20;++k) {
        Point next={pixel(p->pos.x-k*v.x),pixel(p->pos.y-k*v.y)};
        if (blocked(next.x,next.y,6)) break;
        q=next;
    }
    traps[slot]=(Trap){q,1,0};
}
static void hit(unsigned i,unsigned *hits) {
    if (players[i].shield) players[i].shield=0;
    else *hits |= 1u<<i;
}
static void update_traps(unsigned *hits) {
    for (unsigned i=0;i<TRAPS;++i) {
        Trap *t=&traps[i];
        if (t->flash) --t->flash;
        if (!t->age) continue;
        if (++t->age<=HIDE) continue;
        if (t->age>30*60) { t->age=0; continue; }
        if (!inside(t->pos,pixels(players[0].pos),14) &&
            !inside(t->pos,pixels(players[1].pos),14)) continue;
        t->age=0; t->flash=BLAST;
        for (unsigned j=0;j<2;++j)
            if (inside(t->pos,pixels(players[j].pos),42)) hit(j,hits);
    }
}
static void normal_dot(unsigned i) {
    Player *p=&players[i];
    for (unsigned j=i*SLOTS;j<(i+1)*SLOTS;++j) {
        Dot *d=&dots[j];
        if (d->life) continue;
        Point v=heading(p->dir);
        d->pos=p->pos; d->dx=4*v.x; d->dy=4*v.y; d->life=144;
        d->reflected=0;
        p->cooldown=18;
        break;
    }
}
static void action(unsigned i,unsigned held,unsigned edge,unsigned *hits) {
    Player *p=&players[i];
    if (p->cooldown) --p->cooldown;
    if (p->beam_ticks) --p->beam_ticks;
    if (p->charge) {
        if (!--p->charge) p->beam_ticks=WIDE_TIME;
    } else if (!p->beam_ticks) {
        // A new press consumes a picked-up ability. Holding the key before
        // collecting it never spends it automatically.
        if (p->item && (edge&K_FIRE)) {
            if (p->item==MINE) place_trap(p);
            else {
                Point q=pixels(p->pos), v=heading(p->dir);
                // Draw once per RAY activation. Rendering and hits reuse this path.
                unsigned reflections=p->item==RICOCHET
                    ? RAY_MIN + maze_random(&random_state) % (RAY_MAX-RAY_MIN+1) : 0;
                beam_make(&beams[i],q.x,q.y,v.x,v.y,p->item==LASER,reflections);
                p->tagged=0;
                if (p->item==LASER) p->charge=CHARGE;
                else {
                    p->beam_ticks=1;
                    // Skip the outbound span at the owner's centre. A single
                    // RAY can hit each player once, even on overlapping spans.
                    if (beam_hits_from(&beams[i],1,q.x,q.y)) hit(i,hits);
                }
            }
            p->item=0;
            p->cooldown=18;
        } else if (!p->item && !p->cooldown && ((held|edge)&K_FIRE)) normal_dot(i);
    }
    if (p->beam_ticks && !p->tagged) {
        Point q=pixels(players[1-i].pos);
        if (beam_hits(&beams[i],q.x,q.y)) {
            p->tagged=1; hit(1-i,hits);
        }
    }
}
static void move_dots(unsigned *hits) {
    for (unsigned i=0;i<2*SLOTS;++i) {
        Dot *d=&dots[i];
        if (!d->life) continue;
        --d->life;
        int x=d->pos.x+d->dx, y=d->pos.y+d->dy;
        if (blocked(pixel(x),pixel(d->pos.y),BEAD)) {
            d->dx=-d->dx;
            d->reflected=1;
        }
        else d->pos.x=x;
        if (blocked(pixel(d->pos.x),pixel(y),BEAD)) {
            d->dy=-d->dy;
            d->reflected=1;
        }
        else d->pos.y=y;
        // Slots 0..4 belong to P1, 5..9 to P2. Ignore the owner at launch.
        // After a bounce either player can be hit, but consume each dot once.
        unsigned owner=i>=SLOTS, opponent=1-owner;
        Point q=pixels(d->pos);
        if (inside(q,pixels(players[opponent].pos),12)) {
            d->life=0; hit(opponent,hits);
        } else if (d->reflected && inside(q,pixels(players[owner].pos),12)) {
            d->life=0; hit(owner,hits);
        }
    }
}
void tanks_step(uint32_t keys,uint32_t pressed) {
    if (result) {
        // Main owns the match summary and restart once the animation ends.
        if (result>=4 && elapsed>=CG) return;
        ++elapsed;
        for (unsigned i=0;i<2;++i) players[i].beam_ticks=0;
        for (unsigned i=0;i<TRAPS;++i) if (traps[i].flash) --traps[i].flash;
        if (result<4 && (elapsed>=NEXT || (elapsed>=CG && (pressed&K_OK))))
            new_round();
        return;
    }
    Point a=drive(&players[0],keys,pressed), b=drive(&players[1],keys>>5,pressed>>5);
    if (!overlaps(pixels(a),pixels(b),22)) { players[0].pos=a; players[1].pos=b; }
    unsigned hits=0;
    update_traps(&hits);
    for (unsigned i=0;i<2;++i) action(i,keys>>(5*i),pressed>>(5*i),&hits);
    move_dots(&hits);
    collect();
    ++ticks;
    ++match_ticks;
    if (hits) {
        eliminated=hits;
        if (hits==3) result=3;
        else {
            unsigned winner=2-hits;
            result=winner+1;
            if (++players[winner].wins==2) result+=3;
        }
    } else if (ticks==ROUND_TICKS) { result=3; elapsed=CG; }
    else if (ticks % DROP_TICKS==0) spawn();
    if (result==3) ++draw_count;
}
unsigned tanks_match_ticks(void) { return match_ticks; }
unsigned tanks_draws(void) { return draw_count; }
uint32_t tanks_hud(void) {
    unsigned seconds=(ROUND_TICKS-ticks+59)/60;
    return players[0].wins | (players[1].wins<<8) |
           ((elapsed>=CG ? result : 0)<<16) | (seconds<<24);
}
uint32_t tanks_loadout(unsigned i) {
    unsigned free_slots=0;
    for (unsigned j=i*SLOTS;j<(i+1)*SLOTS;++j) free_slots+=!dots[j].life;
    Player *p=&players[i];
    return free_slots | (p->shield<<4) | ((p->charge ? 5u : p->item)<<8);
}
static uint32_t xy(Point pos) { return (uint32_t)pos.x | ((uint32_t)pos.y<<10); }
void tanks_draw(volatile uint32_t *v) {
    for (unsigned i=0;i<2;++i) {
        Player *p=&players[i];
        unsigned dead=(eliminated>>i)&1;
        unsigned stage=elapsed>=CG ? 15 : elapsed/3;
        v[i]=xy(pixels(p->pos)) | (p->dir<<19) | (p->shield<<25) | (dead<<26) |
             ((unsigned)!!p->charge<<27) | (stage<<28);
        beam_draw(p->beam_ticks ? &beams[i] : (const Beam *)0,v+64+BEAM_WORDS*i);
    }
    for (unsigned i=0;i<2*SLOTS;++i)
        v[2+i]=dots[i].life ? xy(pixels(dots[i].pos)) | (1u<<19) : 0;
    for (unsigned i=0;i<DROPS;++i)
        v[12+i]=drops[i].active ? xy(drops[i].pos) | ((i+1)<<19) : 0;
    for (unsigned i=0;i<TRAPS;++i) {
        Trap *t=&traps[i];
        v[16+i]=t->flash ? xy(t->pos) | (1u<<20) | ((BLAST-t->flash)<<21) :
                 t->age && t->age<=HIDE ? xy(t->pos) | (1u<<19) : 0;
    }
    for (unsigned i=0;i<14;++i) {
        v[32+2*i]=map[i].left;
        v[33+2*i]=map[i].top;
    }
}
