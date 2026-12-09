#ifndef TANK_BEAMS_H
#define TANK_BEAMS_H

#include <stdint.h>

// Screen-space polylines. Directions are unit vectors scaled by 256.
// Include after the map's blocked(x, y, r) predicate in tanks.c.
// The initial segment precedes the first reflection.
enum { RAY_MIN=5, RAY_MAX=7, BEAM_SPANS=RAY_MAX+1, BEAM_WORDS=3*BEAM_SPANS };
// Pixel radii match the outer strokes in src/arcade/tank_beams.v.
enum { AVATAR_RADIUS=10, LASER_HALF_WIDTH=16, RAY_HALF_WIDTH=1 };
typedef struct { int16_t x0,y0,x1,y1,dx,dy; } BeamSpan;
typedef struct {
    BeamSpan span[BEAM_SPANS];
    uint8_t count, wide;
} Beam;

static int beam_mag(int a) { return a<0 ? -a : a; }

// Round symmetrically so reflected and original grid crossings agree.
static int beam_offset(int d, int t)
{
    int m = (beam_mag(d)*t+128) >> 8;
    return d<0 ? -m : m;
}

// With r=3, blocked() can first become true when entering a five-pixel
// strip centred on a grid line (16 mod 32). Test only those entry events,
// including the perpendicular strips at wall ends. A stationary axis never
// enters a strip. The other axis reaches the border well before t=2048.
static int beam_entry(int p, int d)
{
    int k = (d>0 ? 14-p : p-18) & 31;
    return (k ? k : d<0 ? 1 : 32)*256 - 128;
}

// The upper end of each wall segment in blocked() is half-open. Travelling
// left/up, a crossing can first touch a perpendicular end at residue 17,
// one pixel after entering the grid strip at 18. Test both, including when
// a reflected span starts exactly at 18.
static int beam_next(int p, int d)
{
    return d>0 ? 8192 : (p&31)==18 ? 256 : 7936;
}

static void beam_make(Beam *b, int x, int y, int dx, int dy, int wide, unsigned reflections)
{
    int ax=beam_mag(dx), ay=beam_mag(dy);
    b->count=0;
    b->wide=!!wide;
    if (!ax && !ay) return;
    for (unsigned n=0; n<=reflections && n<BEAM_SPANS; ++n) {
        BeamSpan *s=&b->span[n];
        s->x0=x; s->y0=y; s->dx=dx; s->dy=dy;
        if (wide) {
            // The wide stripe spans the canvas, independent of interior tiles.
            int tx=ax ? (dx>0 ? 624-x : x-16)*65536/ax : 0x3fffffff;
            int ty=ay ? (dy>0 ? 464-y : y-48)*65536/ay : 0x3fffffff;
            int t=tx<ty ? tx:ty;
            s->x1=x+((dx*t+32768)>>16);
            s->y1=y+((dy*t+32768)>>16);
            b->count=1;
            break;
        }
        int ex=beam_entry(x,dx), ey=beam_entry(y,dy);
        int tx=ax ? (ex+ax-1)/ax : 2048;
        int ty=ay ? (ey+ay-1)/ay : 2048;
        // At most two entry events on each of 19 + 13 grid lines.
        for (int j=0; j<64; ++j) {
            int t=tx<ty ? tx:ty;
            int nx=x+beam_offset(dx,t), ny=y+beam_offset(dy,t);
            if (blocked(nx,ny,3)) {
                x+=beam_offset(dx,t-1);
                y+=beam_offset(dy,t-1);
                s->x1=x; s->y1=y;
                int bx=blocked(nx,y,3), by=blocked(x,ny,3);
                // Simultaneous corner contact reverses both components.
                if (bx || !by) dx=-dx;
                if (by || !bx) dy=-dy;
                ++b->count;
                break;
            }
            if (t==tx && ax) { ex+=beam_next(nx,dx); tx=(ex+ax-1)/ax; }
            if (t==ty && ay) { ey+=beam_next(ny,dy); ty=(ey+ay-1)/ay; }
        }
        if (b->count==n) break;  // Guard malformed/open test maps.
    }
}

// Expand each stroke by the avatar radius, including the end caps.
static int beam_hits_from(const Beam *b, unsigned first, int x, int y)
{
    int radius=AVATAR_RADIUS + (b->wide ? LASER_HALF_WIDTH : RAY_HALF_WIDTH);
    for (unsigned n=first; n<b->count; ++n) {
        const BeamSpan *s=&b->span[n];
        int u=x-s->x0, v=y-s->y0;
        if (u*s->dx+v*s->dy>=0) {
            if ((x-s->x1)*s->dx+(y-s->y1)*s->dy<=0) {
                if (beam_mag(u*s->dy-v*s->dx)<=radius*256) return 1;
                continue;
            }
            u=x-s->x1; v=y-s->y1;
        }
        if (u*u+v*v<=radius*radius) return 1;
    }
    return 0;
}

static int beam_hits(const Beam *b, int x, int y)
{
    return beam_hits_from(b,0,x,y);
}

static void beam_draw(const Beam *b, volatile uint32_t *v)
{
    unsigned i=0;
    if (b) for (; i<b->count; ++i) {
        const BeamSpan *s=&b->span[i];
        *v++=0x80000000u | ((uint32_t)b->wide<<30) | (s->y0<<10) | s->x0;
        *v++=(s->y1<<10) | s->x1;
        *v++=((s->dy&1023)<<10) | (s->dx&1023);
    }
    for (; i<BEAM_SPANS; ++i) { *v++=0; *v++=0; *v++=0; }
}
#endif
