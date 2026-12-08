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
static void compare(int x, int y, int dx, int dy)
{
    Beam b;
    calls=0;
    beam_make(&b,x,y,dx,dy,0);
    assert(b.count==4 && calls<=4*(64+2));
    for (int i=0;i<4;i++) {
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
    uint32_t regs[12];
    walls=1;
    beam_make(&b,64,96,256,0,0);
    assert(b.count==4 && b.span[0].x1==141 && b.span[1].x1==19);
    assert(beam_hits(&b,80,107) && !beam_hits(&b,80,108));
    assert(!beam_hits(&b,200,96));
    beam_draw(&b,regs);
    assert((regs[0]>>30)==2 && (regs[9]>>30)==2 && regs[5]==768);
    beam_make(&b,64,96,256,0,1);
    assert(b.count==1 && b.span[0].x1==624 && b.span[0].y1==96);
    assert(beam_hits(&b,200,112) && !beam_hits(&b,200,113));
    assert(!beam_hits(&b,40,96));
    beam_draw(&b,regs);
    assert((regs[0]>>30)==3 && regs[2]==256);
    for (int i=3; i<12; ++i) assert(!regs[i]);
    beam_draw(0,regs);
    for (int i=0; i<12; ++i) assert(!regs[i]);
    beam_make(&b,64,96,0,0,0);
    assert(!b.count && !beam_hits(&b,64,96));
    // Negative-direction endpoint: residue 18 is clear, 17 is covered.
    compare(144,210,0,-256);
    compare(274,176,-256,0);
    static const int quarter[17]={0,25,50,74,98,121,142,162,181,198,213,226,237,245,251,255,256};
    unsigned count=0;
    for (unsigned mode=0; mode<=1; ++mode) {
        walls=mode;
        for (int row=0; row<13; ++row) for (int col=0; col<19; ++col) {
            int x=32+32*col, y=64+32*row;
            for (int i=0; i<64; ++i) {
                int dx=quarter[16-(i&15)],dy=quarter[i&15];
                for (int j=0; j<i/16; ++j) { int tmp=dx; dx=-dy; dy=tmp; }
                compare(x,y,dx,dy);
                beam_make(&b,x,y,dx,dy,1);
                int x1=b.span[0].x1, y1=b.span[0].y1;
                assert(x1>=16 && x1<=624 && y1>=48 && y1<=464);
                assert(x1==16 || x1==624 || y1==48 || y1==464);
                ++count;
            }
        }
    }
    printf("PASS_TANK_BEAMS: %u pixel paths, all headings and grid cells\n",count);
}
