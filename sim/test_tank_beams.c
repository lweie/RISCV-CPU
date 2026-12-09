// Compile as a standalone C11 test. No firmware globals are required.
#include <assert.h>
#include <stdint.h>
#include <stdio.h>

static unsigned walls, calls;
static int blocked(int x, int y, int r)
{
    assert(r==3);
    calls++;
    if (x<16+r || x>624-r || y<48+r || y>464-r) return 1;
    if (walls && x>144-r && x<144+r && y>80-r && y<176+r-1) return 1;
    if (walls && y>176-r && y<176+r && x>144-r && x<272+r-1) return 1;
    return 0;
}
#include "../software/arcade/tank_beams.h"

static int offset(int d, int n)
{
    return d<0 ? -((-d*n+128)/256) : (d*n+128)/256;
}

// Compare the sparse grid traversal to an independent 1-pixel reference.
static void compare(int x, int y, int dx, int dy, unsigned reflections)
{
    Beam b;
    calls=0;
    beam_make(&b,x,y,dx,dy,0,reflections);
    assert(b.count==reflections+1 && calls<=b.count*(64u+2));
    for (unsigned i=0;i<=reflections;i++) {
        const BeamSpan *s=&b.span[i];
        assert(s->x0==x && s->y0==y && s->dx==dx && s->dy==dy);
        int t;
        for (t=1;t<=1024;t++) {
            int nx=x+offset(dx,t), ny=y+offset(dy,t);
            if (!blocked(nx,ny,3)) continue;
            x+=offset(dx,t-1); y+=offset(dy,t-1);
            assert(s->x1==x && s->y1==y && !blocked(x,y,3));
            int bx=blocked(nx,y,3), by=blocked(x,ny,3);
            if (bx || !by) dx=-dx;
            if (by || !bx) dy=-dy;
            break;
        }
        assert(t<=1024);
    }
}

int main(void)
{
    Beam b;
    uint32_t regs[BEAM_WORDS+1];
    assert(RAY_MIN==5 && RAY_MAX==7 && BEAM_SPANS==8 && BEAM_WORDS==24);
    regs[BEAM_WORDS]=0xabcdef01;
    walls=1;
    for (unsigned n=RAY_MIN; n<=RAY_MAX; ++n) {
        for (unsigned i=0; i<BEAM_WORDS; ++i) regs[i]=0xffffffff;
        beam_make(&b,64,96,256,0,0,n);
        assert(b.count==n+1 && b.span[0].x1==141 && b.span[1].x1==19);
        assert(beam_hits(&b,80,107) && !beam_hits(&b,80,108));
        assert(!beam_hits(&b,200,96));
        beam_draw(&b,regs);
        for (unsigned i=0; i<=n; ++i) {
            unsigned x0=i ? ((i&1) ? 141 : 19) : 64;
            unsigned x1=(i&1) ? 19 : 141;
            assert(regs[3*i]==(0x80000000u | (96u<<10) | x0));
            assert(regs[3*i+1]==((96u<<10) | x1));
            assert(regs[3*i+2]==((i&1) ? 768u : 256u));
        }
        for (unsigned i=3*b.count; i<BEAM_WORDS; ++i) assert(!regs[i]);
        assert(regs[BEAM_WORDS]==0xabcdef01);
    }
    // The eighth span is live. Replacing it with one wide stripe must
    // clear everything after the first three words, including the last word.
    assert((regs[21]>>30)==2 && regs[23]==768);
    beam_make(&b,64,96,256,0,1,0);
    assert(b.count==1 && b.span[0].x1==624 && b.span[0].y1==96);
    // 33 pixels across: 16 on either side plus the tank's 10-pixel radius.
    assert(beam_hits(&b,200,96+26) && !beam_hits(&b,200,96+27));
    assert(beam_hits(&b,200,96-26) && !beam_hits(&b,200,96-27));
    // The round start cap includes the 24-10-26 triangle.
    assert(beam_hits(&b,40,106) && !beam_hits(&b,40,107));
    beam_draw(&b,regs);
    assert((regs[0]>>30)==3 && regs[2]==256);
    for (int i=3; i<BEAM_WORDS; ++i) assert(!regs[i]);
    beam_make(&b,64,96,256,0,0,RAY_MAX);
    beam_draw(&b,regs);
    beam_draw(0,regs);
    for (int i=0; i<BEAM_WORDS; ++i) assert(!regs[i]);
    assert(regs[BEAM_WORDS]==0xabcdef01);
    beam_make(&b,64,96,0,0,0,RAY_MAX);
    assert(!b.count && !beam_hits(&b,64,96));
    // Negative-direction endpoint: residue 18 is clear, 17 is covered.
    for (unsigned n=RAY_MIN; n<=RAY_MAX; ++n) {
        compare(144,210,0,-256,n);
        compare(274,176,-256,0,n);
    }
    static const int quarter[17]={0,25,50,74,98,121,142,162,181,198,213,226,237,245,251,255,256};
    unsigned count=0;
    for (unsigned mode=0; mode<=1; ++mode) {
        walls=mode;
        for (int row=0; row<13; ++row) for (int col=0; col<19; ++col) {
            int x=32+32*col, y=64+32*row;
            for (int i=0; i<64; ++i) {
                int dx=quarter[16-(i&15)],dy=quarter[i&15];
                for (int j=0; j<i/16; ++j) { int tmp=dx; dx=-dy; dy=tmp; }
                for (unsigned n=RAY_MIN; n<=RAY_MAX; ++n) {
                    compare(x,y,dx,dy,n);
                    ++count;
                }
                beam_make(&b,x,y,dx,dy,1,0);
                assert(b.count==1);
                int x1=b.span[0].x1, y1=b.span[0].y1;
                assert(x1>=16 && x1<=624 && y1>=48 && y1<=464);
                assert(x1==16 || x1==624 || y1==48 || y1==464);
                ++count;
            }
        }
    }
    printf("PASS_TANK_BEAMS: %u pixel paths, 5/6/7 reflections and wide, all headings and grid cells\n",count);
}
