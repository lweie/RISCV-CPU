// Two players on a 19 x 13 board. One tick = one 60 Hz display frame.
// Coordinates are pixel centres. Map grid lines start at (16, 48), spacing 32.
#include "arcade.h"

typedef struct { int x, y; } Point;
typedef struct {
    Point pos;
    unsigned dir, repeat, wait, shield, wins;
} Player;
typedef struct {
    Point pos;
    int dx, dy;
    unsigned life;
} Dot;
enum { ROUND_TICKS = 90 * 60, BODY = 13, BEAD = 5, SLOTS = 3 };
static Player players[2];
static Dot dots[2 * SLOTS];
static unsigned ticks, result, pickup_wait;
static const signed char dx[8] = {1,1,0,-1,-1,-1,0,1};
static const signed char dy[8] = {0,1,1,1,0,-1,-1,-1};

// Bit i = left/top edge of cell i. The last pair closes the bottom border.
// Keep in sync with the walls() ROM in tank_renderer.v.
static const struct { uint32_t left, top; } map[14] = {
    { 0x82101, 0x7ffff },
    { 0xaa631, 0x00e13 },
    { 0xa8203, 0x0c1ec },
    { 0xaa247, 0x41004 },
    { 0x82d7b, 0x00e50 },
    { 0x880a9, 0x60002 },
    { 0x950a9, 0x083c0 },
    { 0x95011, 0x01e08 },
    { 0xdeb41, 0x20003 },
    { 0xe2455, 0x05380 },
    { 0xc0415, 0x10041 },
    { 0x8c655, 0x1bc18 },
    { 0x80841, 0x64380 },
    { 0x00000, 0x7ffff },
};

static int distance(int n) { return n < 0 ? -n : n; }

// r includes the two-pixel half-width of the wall. Near an intersection,
// both adjacent wall segments must be checked, including their end caps.
static int blocked(int x, int y, int r)
{
    if (x < 16+r || x > 624-r || y < 48+r || y > 464-r) return 1;
    unsigned col = x >> 5, row = (y-32) >> 5;
    if (distance((x & 31)-16) < r) {
        unsigned lo = (y-48-r+1) >> 5, hi = (y-48+r-1) >> 5;
        if (((map[lo].left | map[hi].left) >> col) & 1u) return 1;
    }
    if (distance((y & 31)-16) < r) {
        unsigned lo = (x-16-r+1) >> 5, hi = (x-16+r-1) >> 5;
        if ((map[row].top >> lo | map[row].top >> hi) & 1u) return 1;
    }
    return 0;
}

static int near_point(Point a, Point b, int limit)
{
    return distance(a.x-b.x)<limit && distance(a.y-b.y)<limit;
}

static void new_round(void)
{
    ticks = result = pickup_wait = 0;
    for (unsigned i=0; i<2; ++i) {
        Player *p = &players[i];
        p->pos.x = i ? 576 : 64;
        p->pos.y = i ? 416 : 96;
        p->dir = i ? 4 : 0;
        p->repeat = p->wait = p->shield = 0;
    }
    for (unsigned i=0; i<2*SLOTS; ++i) dots[i].life = 0;
}

void tanks_init(void)
{
    players[0].wins = players[1].wins = 0;
    new_round();
}

static Point drive(Player *p, unsigned keys, unsigned pressed)
{
    int turn = !!(keys & K_RIGHT) - !!(keys & K_LEFT);
    if (!turn) p->repeat = 0;
    else if (!p->repeat || (pressed & (K_LEFT|K_RIGHT))) {
        p->dir = (p->dir + turn) & 7;
        p->repeat = 8;
    } else --p->repeat;

    int speed = !!(keys & K_UP) - !!(keys & K_DOWN);
    speed *= (p->dir & ticks & 1) ? 1 : 2;
    int mx = dx[p->dir]*speed, my = dy[p->dir]*speed;
    Point q = p->pos;
    if (mx && !blocked(q.x+mx, q.y, BODY)) q.x += mx;
    if (my && !blocked(q.x, q.y+my, BODY)) q.y += my;
    return q;
}

static void add_dot(unsigned owner, unsigned keys)
{
    Player *p = &players[owner];
    if (p->wait) --p->wait;
    if (!(keys & K_FIRE) || p->wait) return;
    for (unsigned i=owner*SLOTS; i<(owner+1)*SLOTS; ++i) {
        Dot *dot = &dots[i];
        if (dot->life) continue;
        dot->pos = p->pos;
        int speed = p->dir & 1 ? 3 : 4;
        dot->dx = dx[p->dir]*speed;
        dot->dy = dy[p->dir]*speed;
        dot->life = 144;
        p->wait = 18;
        break;
    }
}

static unsigned move_dots(void)
{
    unsigned hits = 0;
    for (unsigned i=0; i<2*SLOTS; ++i) {
        Dot *d = &dots[i];
        if (!d->life) continue;
        --d->life;
        if (blocked(d->pos.x+d->dx, d->pos.y, BEAD)) d->dx = -d->dx;
        else d->pos.x += d->dx;
        if (blocked(d->pos.x, d->pos.y+d->dy, BEAD)) d->dy = -d->dy;
        else d->pos.y += d->dy;

        unsigned opponent = (i < SLOTS);
        Player *other = &players[opponent];
        if (near_point(d->pos, other->pos, 12)) {
            d->life = 0;
            if (other->shield) other->shield = 0;
            else hits |= 1u << opponent;
        }
    }
    return hits;
}

void tanks_step(uint32_t keys, uint32_t pressed)
{
    if (result) {
        if (pressed & K_OK) {
            if (result >= 4) tanks_init();
            else new_round();
        }
        return;
    }
    // The host sends both controllers in one snapshot, using five bits each.
    Point a = drive(&players[0], keys, pressed);
    Point b = drive(&players[1], keys >> 5, pressed >> 5);
    if (!near_point(a,b,22)) {
        players[0].pos = a;
        players[1].pos = b;
    }
    if (pickup_wait) --pickup_wait;
    for (unsigned i=0; i<2; ++i) {
        if (!pickup_wait && !players[i].shield &&
            near_point(players[i].pos,(Point){320,256},14)) {
            players[i].shield = 1;
            pickup_wait = 15*60;
        }
        add_dot(i, (keys|pressed) >> (i*5));
    }
    unsigned hits = move_dots();
    ++ticks;
    if (hits == 1 || hits == 2) {
        unsigned winner = 2-hits;
        result = winner+1;
        if (++players[winner].wins == 2) result += 3;
    } else if (hits == 3 || ticks == ROUND_TICKS) result = 3;
}

uint32_t tanks_hud(void)
{
    unsigned seconds = (ROUND_TICKS - ticks + 59) / 60;
    return players[0].wins | (players[1].wins<<8) | (result<<16) | (seconds<<24);
}

static uint32_t xy(Point pos)
{
    return (uint32_t)pos.x | ((uint32_t)pos.y << 10);
}

void tanks_draw(volatile uint32_t *v)
{
    for (unsigned i=0; i<2; ++i) {
        Player *p = &players[i];
        unsigned out = result == 2-i || result == 5-i;
        v[i] = xy(p->pos) | (p->dir<<19) | (out<<22) | (p->shield<<23);
    }
    for (unsigned i=0; i<2*SLOTS; ++i)
        v[2+i] = dots[i].life ? xy(dots[i].pos) | (1u<<19) : 0;
    v[8] = pickup_wait ? 0 : xy((Point){320,256}) | (1u<<19);
}
