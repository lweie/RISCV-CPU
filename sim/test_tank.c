// Native game rules. Test UI data exactly as sent to the Verilog renderer.
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../software/arcade/tanks.c"

static uint32_t video[64+2*BEAM_WORDS];
static void tick(unsigned k) { tanks_step(k,k); }
static void wait_ticks(unsigned n) { while (n--) tick(0); }
static void arena(void) {
    tanks_init(91);
    // A large open test room with the real perimeter.
    for (unsigned i=0;i<14;++i) {
        map[i].left=i<13 ? 0x80001 : 0;
        map[i].top=i==0 || i==13 ? 0x7ffff : 0;
    }
    players[0].pos=(Point){256*256,256*256};
    players[1].pos=(Point){448*256,256*256};
}
static void grant(unsigned item) {
    drops[item-1]=(Drop){pixels(players[0].pos),1};
    tick(0);
    assert(!drops[item-1].active);
    if (item==SHIELD) assert(players[0].shield);
    else assert(players[0].item==item);
}
static void test_motion(void) {
    tanks_init(11);
    tanks_draw(video);
    assert(video[0]==0x18040 && video[1]==(0x68240 | (32u<<19)));
    assert(tanks_hud()==(180u<<24));
    for (unsigned i=0;i<14;++i) {
        assert(video[32+2*i]==map[i].left);
        assert(video[33+2*i]==map[i].top);
    }
    for (unsigned i=12;i<=15;++i) assert(!video[i]);
    for (unsigned i=1;i<=64;++i) {
        tanks_step(K_RIGHT|K_LEFT2,0);
        assert(players[0].dir==(i&63) && players[1].dir==((32u-i)&63));
        Point v=heading(players[0].dir);
        int scale=v.x*v.x+v.y*v.y;
        assert(scale>65000 && scale<66000);
    }
    tick(K_UP|K_UP2|K_FIRE|K_FIRE2);
    assert(pixel(players[0].pos.x)==66 && pixel(players[1].pos.x)==574);
    assert(dots[0].life && dots[5].life);
    // Separate lanes let all ten shots travel their full 144 ticks.
    arena();
    players[0].pos=(Point){32*256,96*256};
    players[1].pos=(Point){608*256,416*256};
    for (unsigned i=0;i<100;++i) tanks_step(K_FIRE|K_FIRE2,0);
    assert(!tanks_loadout(0) && !tanks_loadout(1));
    tanks_draw(video);
    for (unsigned i=2;i<12;++i) assert(video[i]&(1u<<19));
    wait_ticks(43);
    assert(!tanks_loadout(0) && !tanks_loadout(1));
    tick(0);
    assert(tanks_loadout(0)==1 && tanks_loadout(1)==1);
    wait_ticks(4*18);
    assert(!result && tanks_loadout(0)==5 && tanks_loadout(1)==5);
    // Equal velocity in all directions, including small subpixel components.
    for (unsigned a=0;a<64;++a) {
        arena();
        players[0].dir=a;
        for (int t=0;t<20;++t) tanks_step(K_UP,0);
        Point q=pixels(players[0].pos);
        assert(inside(q,(Point){256,256},41) && !inside(q,(Point){256,256},39));
    }
}
static void test_bounces(void) {
    // Each tank faces a different wall 48 pixels away. Shots turn on tick
    // 11 and return to the edge of the owner's hit area on tick 18.
    for (unsigned mask=1;mask<=3;++mask) {
        arena();
        players[0].pos=(Point){64*256,256*256}; players[0].dir=32;
        players[1].pos=(Point){448*256,96*256}; players[1].dir=48;
        tick((mask&1 ? K_FIRE : 0) | (mask&2 ? K_FIRE2 : 0));
        wait_ticks(2);
        assert(!result && !eliminated); // Still within 12 px, before reflection.
        wait_ticks(8);
        if (mask&1) assert(dots[0].life && dots[0].dx>0);
        if (mask&2) assert(dots[5].life && dots[5].dy>0);
        wait_ticks(6);
        assert(!result);
        tick(0);
        assert(eliminated==mask && !dots[0].life && !dots[5].life);
        assert(result==(mask==3 ? 3u : 3u-mask));
        assert(players[0].wins==(mask==2) && players[1].wins==(mask==1));
        assert(tanks_draws()==(mask==3));
    }
    // Interior walls enable the same rule. Moving away lets the other
    // player behind the starting point catch the returning dot instead.
    for (unsigned move=0;move<=1;++move) {
        arena();
        map[6].left |= 1u<<9;
        players[1].pos.x=192*256;
        tick(K_FIRE); wait_ticks(10);
        assert(!result && dots[0].dx<0);
        players[0].dir=16;
        for (unsigned i=0;i<7;++i) tick(move ? K_UP : 0);
        if (move) {
            assert(!result && dots[0].life);
            wait_ticks(16);
        }
        assert(eliminated==(move ? 2u : 1u) && !dots[0].life);
        assert(players[move ? 0 : 1].wins==1);
    }
    // At the closest legal position, the first bounce is inside the tank.
    // It must count immediately, even though the shot never left the body.
    for (unsigned shield=0;shield<=1;++shield) {
        arena();
        players[0].pos.x=(16+BODY)*256;
        players[0].dir=32;
        if (shield) grant(SHIELD);
        tick(K_FIRE); tick(0);
        assert(!result && players[0].shield==shield && dots[0].life);
        tick(0);
        assert(!dots[0].life && !players[0].shield);
        if (!shield) {
            assert(result==2 && eliminated==1 && players[1].wins==1);
            continue;
        }
        assert(!result && !eliminated && tanks_loadout(0)==5);
        wait_ticks(15);
        players[0].dir=0;
        tick(K_FIRE); wait_ticks(2);
        // Reusing the reflected shot's slot must restore launch protection.
        assert(!result && dots[0].life && dots[0].dx>0 && tanks_loadout(0)==4);
    }
    // The unreflected shot must still hit the other player from either side.
    for (unsigned i=0;i<2;++i) {
        arena();
        tick(i ? K_FIRE2 : K_FIRE);
        wait_ticks(43);
        assert(!result);
        tick(0);
        assert(result==i+1 && eliminated==(2u>>i) && players[i].wins==1);
        assert(!dots[i*SLOTS].life);
    }
}
static void test_items(void) {
    arena();
    grant(SHIELD);
    grant(MINE);
    tanks_step(K_FIRE,0);
    assert(!traps[0].age && players[0].item==MINE);
    tick(K_FIRE);
    assert(traps[0].pos.x==236 && traps[0].pos.y==256);
    wait_ticks(HIDE-1); tanks_draw(video);
    assert(video[16]&(1u<<19));
    tick(0); tanks_draw(video);
    assert(!video[16] && traps[0].age && !result);
    players[1].pos=(Point){230*256,256*256};
    tick(0);
    assert(result==1 && eliminated==2 && !players[0].shield);
    assert(traps[0].flash==BLAST && !traps[0].age);
    arena();
    grant(MINE); tick(K_FIRE);
    players[0].pos=(Point){236*256,256*256};
    players[1].pos=(Point){272*256,256*256};
    wait_ticks(HIDE);
    assert(result==3 && eliminated==3);
    assert(tanks_draws()==1 && tanks_match_ticks()==HIDE+2);
    wait_ticks(NEXT);
    assert(!result && !ticks && tanks_draws()==1 && tanks_match_ticks()==HIDE+2);
    arena();
    grant(MINE); tick(K_FIRE);
    players[0].pos=(Point){236*256,256*256};
    wait_ticks(HIDE);
    assert(result==2 && eliminated==1);
    arena();
    grant(LASER);
    map[6].left |= 1u<<10;
    players[1].pos.y+=26*256;
    players[1].shield=1;
    tick(K_FIRE);
    assert(players[0].charge==CHARGE);
    wait_ticks(CHARGE-1);
    assert(players[1].shield && !players[0].beam_ticks);
    tick(0); tanks_draw(video);
    assert(players[0].beam_ticks==WIDE_TIME && !players[1].shield && video[64]>>30==3);
    wait_ticks(WIDE_TIME-1);
    assert(players[0].beam_ticks==1 && !result); // shield only spent once
    tick(0); tanks_draw(video);
    assert(!video[64] && !players[0].beam_ticks);
    // Both directions: stay 27 px away until the last active frame, then
    // enter the new 26 px hit boundary from opposite sides of the stripe.
    for (unsigned i=0;i<2;++i) {
        arena();
        int side=i ? -1 : 1;
        players[1-i].pos.y+=side*27*256;
        players[i].item=LASER;
        tick(i ? K_FIRE2 : K_FIRE);
        wait_ticks(CHARGE+WIDE_TIME-2);
        assert(!result && players[i].beam_ticks==2);
        players[1-i].pos.y-=side*256;
        tick(0);
        assert(result==i+1 && eliminated==(2u>>i) && players[i].wins==1);
    }
    arena();
    grant(RICOCHET);
    // This oblique path advances to the right on every span. The initial
    // segment passes through P1, but none of the reflections return.
    players[0].dir=15;
    players[1].pos.x=128*256;
    tick(K_FIRE); tanks_draw(video);
    assert(!result && !eliminated);
    assert(!players[0].charge && beams[0].count>=6 && beams[0].count<=8);
    assert(video[64+3*(beams[0].count-1)]>>31);
    tick(0); tanks_draw(video);
    for (int i=64;i<64+2*BEAM_WORDS;++i) assert(!video[i]);
}
static unsigned check_pickup_slots(void) {
    // Pre-fill with stale values so skipped writes cannot look like cleared slots.
    for (unsigned i=12;i<=15;++i) video[i]=0xffffffffu;
    tanks_draw(video);
    unsigned mask=0;
    for (unsigned i=0;i<DROPS;++i) {
        Drop d=drops[i];
        assert(video[12+i]==(d.active ? xy(d.pos)|((i+1)<<19) : 0));
        if (!d.active) continue;
        mask|=1u<<i;
        assert(!blocked(d.pos.x,d.pos.y,BODY));
        for (unsigned j=0;j<i;++j)
            if (drops[j].active) assert(!inside(d.pos,drops[j].pos,35));
    }
    return mask;
}
static void check_retained(const Drop before[DROPS]) {
    for (unsigned i=0;i<DROPS;++i) if (before[i].active) {
        assert(drops[i].active);
        assert(drops[i].pos.x==before[i].pos.x && drops[i].pos.y==before[i].pos.y);
    }
}
static unsigned check_fixed_tick(unsigned target) {
    // No redraw or replacement before the boundary. At the boundary exactly
    // one absent kind appears, unless every kind is already on the map.
    Drop before[DROPS];
    memcpy(before,drops,sizeof before);
    unsigned old=check_pickup_slots();
    uint32_t state=random_state;
    assert(ticks<target && target%900==0);
    wait_ticks(target-ticks-1);
    assert(ticks==target-1 && check_pickup_slots()==old && state==random_state);
    check_retained(before);
    tick(0);
    assert(ticks==target && !result);
    check_retained(before);
    unsigned added=check_pickup_slots()&~old;
    if (old==15) {
        assert(!added && random_state==state);
    } else {
        assert(added && !(added&(added-1)));
        for (unsigned i=0;i<DROPS;++i) if (added&(1u<<i))
            for (unsigned j=0;j<2;++j)
                assert(!inside(drops[i].pos,pixels(players[j].pos),56));
    }
    return added;
}
static void take_drop(unsigned player,unsigned i) {
    unsigned old=check_pickup_slots();
    assert(drops[i].active);
    Player *p=&players[player];
    p->item=p->shield=0;
    p->pos=(Point){drops[i].pos.x*256,drops[i].pos.y*256};
    tick(0);
    assert(i+1==SHIELD ? p->shield : p->item==i+1);
    assert(check_pickup_slots()==(old&~(1u<<i)));
}
static void test_pickups(void) {
    assert(DROPS==4 && DROP_TICKS==15*60 && ROUND_TICKS==180*60);
    unsigned first_kinds=0;
    for (unsigned seed=1;seed<=64;++seed) {
        tanks_init(seed);
        assert(!ticks && !check_pickup_slots());
        first_kinds|=check_fixed_tick(900);
        check_fixed_tick(1800);
        check_fixed_tick(2700);
        check_fixed_tick(3600);
        assert(check_pickup_slots()==15);
        check_fixed_tick(4500); // full map skips a draw

        // Take one at frame 4591. The only missing kind returns at frame
        // 5400, not 5491, regardless of the item the player still holds.
        wait_ticks(90);
        unsigned slot=seed%4;
        take_drop(0,slot);
        assert(ticks==4591);
        assert(check_fixed_tick(5400)==(1u<<slot));
        assert(check_pickup_slots()==15);

        // When two kinds are absent, replenish just one per fixed interval.
        take_drop(0,0);
        take_drop(1,1);
        unsigned first=check_fixed_tick(6300);
        assert(first==1 || first==2);
        assert(check_fixed_tick(7200)==(3u^first));
        assert(check_pickup_slots()==15);
    }
    assert(first_kinds==15); // Any of the four may be chosen first.
    // A restart clears live markers and restarts the 900-frame schedule.
    tanks_init(37);
    assert(!ticks && !check_pickup_slots());
    check_fixed_tick(900);
}
static void test_ray_hits(void) {
    // An unobstructed horizontal ray returns along its own row. Either
    // shooter loses when the other tank is out of that row.
    for (unsigned i=0;i<2;++i) {
        arena();
        players[1].pos.y=320*256;
        players[i].item=RICOCHET;
        tick(i ? K_FIRE2 : K_FIRE);
        assert(eliminated==(1u<<i) && result==2-i);
        assert(players[1-i].wins==1 && !players[i].wins && !tanks_draws());
    }
    // This diagonal reaches the bottom edge, the top-right corner, then
    // the bottom again. Only the fourth span returns through the shooter.
    arena();
    players[0].pos=(Point){102*256,352*256};
    players[1].pos.y=416*256;
    players[0].dir=8;
    players[0].item=RICOCHET;
    tick(K_FIRE);
    assert(beams[0].span[1].x1==621 && beams[0].span[1].y1==51);
    assert(eliminated==1 && result==2);

    // P2 lies on the initial segment in one case and only on the first
    // reflected segment in the other. Neither path returns through P1.
    for (unsigned reflected=0;reflected<2;++reflected) {
        arena();
        players[0].dir=15;
        players[0].item=RICOCHET;
        players[1].pos=reflected ? (Point){286*256,360*256} : (Point){269*256,384*256};
        tick(K_FIRE);
        assert(eliminated==2 && result==1 && players[0].wins==1);
    }

    // Repeated crossings by a single ray affect each player only once.
    // The four shield combinations cover a draw, either winner and no loss.
    for (unsigned shields=0;shields<4;++shields) {
        arena();
        players[0].shield=shields&1;
        players[1].shield=shields>>1;
        players[0].item=RICOCHET;
        tick(K_FIRE);
        assert(!players[0].shield && !players[1].shield);
        assert(eliminated==(3u^shields));
        assert(result==(shields==0 ? 3u : shields==3 ? 0u : shields));
        assert(players[0].wins==(shields==1) && players[1].wins==(shields==2));
        assert(tanks_draws()==(shields==0));
        tick(0);
        assert(!players[0].beam_ticks && tanks_draws()==(shields==0));
    }
    // Damage is limited per beam, not per frame. Two beams can break both
    // shields and then eliminate both players in the same frame.
    arena();
    players[0].shield=players[1].shield=1;
    players[0].item=players[1].item=RICOCHET;
    tick(K_FIRE|K_FIRE2);
    assert(!players[0].shield && !players[1].shield);
    assert(result==3 && eliminated==3 && tanks_draws()==1);
}
static void test_random_rays(void) {
    unsigned hist[2][3]={{0}}, pairs=0;
    arena();
    // Parallel paths each cross only their owner. Restore shields on every
    // shot to keep all 600 pairs in one uninterrupted RNG sequence.
    players[1].pos.y=320*256;
    // A full set out of reach keeps frame 900 from consuming a random draw.
    for (unsigned i=0;i<DROPS;++i) drops[i]=(Drop){{32+(int)i*64,64},1};
    for (int n=0;n<600;++n) {
        players[0].item=players[1].item=RICOCHET;
        players[0].shield=players[1].shield=1;
        uint32_t rng=random_state;
        unsigned p1=maze_random(&rng)%3, p2=maze_random(&rng)%3;
        tick(K_FIRE|K_FIRE2);
        assert(!result && !players[0].shield && !players[1].shield);
        assert(random_state==rng && beams[0].count==6+p1 && beams[1].count==6+p2);
        pairs|=1u<<(3*p1+p2);
        tanks_draw(video);
        for (unsigned i=0;i<2;++i) {
            assert(players[i].beam_ticks==1 && !players[i].item && !beams[i].wide);
            ++hist[i][beams[i].count-6];
            for (int j=0;j<BEAM_SPANS;++j) {
                uint32_t *s=video+64+i*BEAM_WORDS+j*3;
                if (j<beams[i].count) {
                    assert(s[0]>>30==2 && ((s[0]>>10)&1023)==256+64*i);
                } else assert(!(s[0]|s[1]|s[2]));
            }
        }
        assert(random_state==rng); // Drawing must not sample again.
        tick(0); tanks_draw(video);
        assert(!result && !players[0].beam_ticks && !players[1].beam_ticks);
        for (int i=64;i<64+2*BEAM_WORDS;++i) assert(!video[i]);
    }
    assert(pairs==0x1ff); // all nine independent combinations
    assert(check_pickup_slots()==15);
    printf("RAY 5/6/7 P1=%u/%u/%u P2=%u/%u/%u\n",
           hist[0][0],hist[0][1],hist[0][2],hist[1][0],hist[1][1],hist[1][2]);
}
static void check_summary(unsigned winner, unsigned played, unsigned draws) {
    assert(result==4+winner && elapsed<CG);
    assert(tanks_match_ticks()==played && tanks_draws()==draws);
    wait_ticks(CG-1-elapsed);
    assert(((tanks_hud()>>16)&255)==0);
    tick(K_OK); // An Enter edge on the last animation frame must not skip the summary.
    uint32_t hud=tanks_hud(), state=random_state;
    assert(((hud>>16)&255)==4+winner && ((hud>>(8*winner))&255)==2);
    uint32_t frozen[sizeof video/sizeof video[0]];
    tanks_draw(video);
    memcpy(frozen,video,sizeof frozen);
    wait_ticks(2*ROUND_TICKS);
    for (int i=0;i<2*NEXT;++i) tick(i%2 ? K_OK|K_RESET|K_UP|K_FIRE2 : 0);
    tanks_draw(video);
    assert(elapsed==CG && tanks_hud()==hud && random_state==state);
    assert(!memcmp(video,frozen,sizeof frozen));
    assert(tanks_match_ticks()==played && tanks_draws()==draws);
    tanks_init(37);
    assert(!result && !eliminated && !ticks && !elapsed);
    assert(!tanks_match_ticks() && !tanks_draws());
    assert(!check_pickup_slots() && tanks_hud()==(180u<<24));
}
static void test_round(void) {
    arena();
    grant(LASER); tick(K_FIRE); wait_ticks(CHARGE);
    assert(eliminated==2 && result==1 && players[0].wins==1);
    assert(((tanks_hud()>>16)&255)==0);
    tick(K_OK); wait_ticks(11); tanks_draw(video);
    assert((video[1]>>28)==4 && (video[1]&(1u<<26)));
    wait_ticks(CG-12);
    assert(((tanks_hud()>>16)&255)==1);
    wait_ticks(NEXT-CG);
    assert(!result && !eliminated && !ticks && players[0].wins==1);
    assert(tanks_match_ticks()==CHARGE+2 && !tanks_draws());
    assert(!check_pickup_slots());
    players[1].pos=(Point){96*256,96*256};
    tick(K_FIRE); wait_ticks(7);
    assert(result==4 && players[0].wins==2);
    check_summary(0,CHARGE+2+ticks,0);
    wait_ticks(180*60-2);
    assert(check_pickup_slots()==15);
    take_drop(1,0);
    assert(!result && ticks==10799 && (tanks_hud()>>24)==1);
    uint32_t state=random_state;
    tick(0);
    assert(result==3 && !eliminated && ticks==10800 && (tanks_hud()>>24)==0);
    assert(tanks_draws()==1 && tanks_match_ticks()==ROUND_TICKS);
    assert(check_pickup_slots()==14 && random_state==state); // Timeout wins over spawning.
    tick(K_OK); assert(!result);
    assert(!ticks && !check_pickup_slots());
    check_fixed_tick(900);
    assert(tanks_match_ticks()==ROUND_TICKS+900 && tanks_draws()==1);
    // A second timeout carries both draws into P2's match summary.
    wait_ticks(ROUND_TICKS-900);
    assert(tanks_draws()==2 && tanks_match_ticks()==2*ROUND_TICKS);
    wait_ticks(NEXT-elapsed);
    assert(!ticks && !result);
    unsigned played=2*ROUND_TICKS;
    for (unsigned win=1;win<=2;++win) {
        players[0].pos=(Point){544*256,416*256};
        tick(K_FIRE2); wait_ticks(7);
        assert(players[1].wins==win && eliminated==1);
        played+=ticks;
        if (win==1) {
            assert(result==2);
            wait_ticks(CG-elapsed);
            tick(K_OK);
            assert(!result && !ticks && tanks_match_ticks()==played);
        }
    }
    check_summary(1,played,2);
}
static void stress(void) {
    tanks_init(379);
    uint32_t rng=0x12345678, last=0;
    for (int i=0;i<60000;++i) {
        if (i%12==0) rng=1664525u*rng+1013904223u;
        unsigned k=(rng>>20)&1023;
        tanks_step(k,k&~last);
        if (result>=4 && elapsed==CG) tanks_init(rng);
        last=k;
        for (unsigned j=0;j<2;++j) {
            Point p=pixels(players[j].pos);
            assert(!blocked(p.x,p.y,BODY));
        }
        assert(!overlaps(pixels(players[0].pos),pixels(players[1].pos),22));
        for (unsigned j=0;j<2*SLOTS;++j) if (dots[j].life) {
            Point d=pixels(dots[j].pos);
            assert(!blocked(d.x,d.y,BEAD));
        }
    }
}
int main(void) {
    test_motion(); test_bounces(); test_items(); test_pickups(); test_ray_hits(); test_random_rays(); test_round(); stress();
    puts("PASS_TANK: 64 directions, 10 dots, dot and RAY self-hits, four pickups on fixed 15s ticks, 180s rounds, match summaries, draws, play time and 60k random frames");
    return 0;
}
