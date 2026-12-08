// CPU TEST shares one scratch area between the two independent experiments.
#include "workloads.h"

typedef unsigned (*loop_t)(unsigned *, volatile uint32_t *, unsigned);
extern unsigned sum_plain(unsigned *, volatile uint32_t *, unsigned);
extern unsigned sum_scheduled(unsigned *, volatile uint32_t *, unsigned);
extern unsigned check_m(volatile uint32_t *);

enum { REPS=40, TASKS=5, SAMPLES=TASKS*REPS };
static unsigned scratch[144], totals[TASKS], runs, failed, detail;
static struct { unsigned cycles, miss, wait, sum; } profile[4];
static unsigned m_ok, div_wait, branches;

static void bar(unsigned row, unsigned width, unsigned fill, unsigned pen) {
    for (unsigned i=0; i<width; ++i)
        TEXT[row*40+3+i]=i<fill ? pen*256+'#' : DIM*256+'=';
}
static void verdict(unsigned row, unsigned col, unsigned ok) {
    put(row,col,ok ? GREEN : PINK,ok ? "PASS" : "FAIL");
}
static void overview(void) {
    static const char *const names[TASKS]={"INTEGER ALU","MULTIPLY","DIVIDE",
                                          "ARRAY SORT","MATRIX 16X16"};
    title("BENCHMARK",6);
    put(7,3,GOLD,"25.2 MHZ   5 STAGE   40 RUNS/TASK");
    put(9,3,DIM,"TASK");
    put(9,17,DIM,"CYCLES");
    put(9,28,DIM,"MS");
    put(9,32,DIM,"CHECK");
    unsigned total=0;
    for (unsigned i=0; i<=TASKS; ++i) {
        unsigned row=11+2*i, all=i==TASKS;
        unsigned c=all ? total : totals[i];
        put(row,3,all ? GOLD : WHITE,all ? "TOTAL" : names[i]);
        if (all ? runs==SAMPLES : runs>=(i+1)*REPS) {
            total+=c;
            figure(row,22,CYAN,c,0);
            // 25,200 cycles/ms, rounded once to hundredths.
            figure(row,29,GOLD,(c+126)/252,2);
            verdict(row,32,all ? !failed : !(failed&(1u<<i)));
        } else if (!all && i==runs/REPS) put(row,32,GOLD,"RUN");
        else put(row,32,DIM,"--");
    }
    put(26,3,CYAN,"1/2   < > PIPELINE    ENTER RETEST");
}
static void pipeline(void) {
    static const char *const names[]={"NT","NT+OPT","BHT","BHT+OPT"};
    title("PIPELINE",6);
    put(7,5,GOLD,"SUM 1 TO 100   /   COLD START");
    put(9,3,DIM,"MODE     CYC    US MISS WAIT   SUM");
    unsigned base=profile[0].cycles, best=profile[3].cycles;
    unsigned valid=base && best && best<=base && branches && profile[3].miss<=branches;
    for (unsigned i=0;i<4;++i) {
        unsigned row=11+2*i, c=profile[i].cycles, sum=profile[i].sum;
        valid &= sum==5050 && c!=0;
        put(row,3,WHITE,names[i]);
        figure(row,14,CYAN,c,0);
        figure(row,20,GOLD,(c*1000+126)/252,2);
        figure(row,25,WHITE,profile[i].miss,0);
        figure(row,30,PINK,profile[i].wait,0);
        figure(row,36,sum==5050 ? GREEN : PINK,sum,0);
        bar(row+1,34,base ? (c*34+base/2)/base : 0,i==3 ? GREEN : CYAN);
    }
    put(20,3,WHITE,"MUL/DIV");
    verdict(20,12,m_ok);
    put(20,22,WHITE,"DIV WAIT");
    figure(20,35,GOLD,div_wait,0);
    if (valid) {
        put(22,5,CYAN,"SAVE     %       X   BHT     %");
        figure(22,13,CYAN,((base-best)*1000+base/2)/base,1);
        figure(22,21,GREEN,(base*100+best/2)/best,2);
        figure(22,33,GOLD,((branches-profile[3].miss)*1000+branches/2)/branches,1);
    } else put(22,11,PINK,"CHECK SUM / COUNTERS");
    put(26,3,CYAN,"2/2   < > BENCHMARK   ENTER RETEST");
}
static void bench_draw(unsigned redraw) {
    if (redraw) {
        clear(0,1200);
        if (detail) pipeline();
        else overview();
        put(28,16,DIM,"ESC MENU");
    }
    if (!detail) {
        bar(23,26,runs*26/SAMPLES,runs==SAMPLES ? GREEN : CYAN);
        figure(23,34,WHITE,runs*100/SAMPLES,0);
        put(23,35,WHITE,"%");
    }
}
static void bench_start(void) {
    for (unsigned i=0; i<100; ++i) scratch[i]=i+1;
    for (unsigned i=0; i<4; ++i) {
        loop_t run=(i&1) ? sum_scheduled : sum_plain;
        profile[i].sum=run(scratch+100,PERF+1,(i&2) ? 1 : 3);
        profile[i].cycles=PERF[2];
        branches=PERF[4];
        profile[i].miss=PERF[5];
        profile[i].wait=PERF[6];
    }
    m_ok=check_m(PERF+1)==43;
    div_wait=PERF[7];
    for (unsigned i=0;i<TASKS;++i) totals[i]=0;
    runs=failed=detail=0;
    bench_draw(1);
}
static void bench_tick(unsigned p) {
    if (p&K_OK) { bench_start(); return; }
    unsigned redraw=p&(K_LEFT|K_RIGHT|K_LEFT2|K_RIGHT2);
    if (redraw) detail^=1;
    if (runs<SAMPLES) {
        unsigned id=runs/REPS;
        bench_prepare(id,scratch);
        PERF[1]=1;
        __asm__ volatile ("nop" ::: "memory");
        unsigned value=bench_work(id,scratch);
        __asm__ volatile ("nop" ::: "memory");
        PERF[1]=0;
        unsigned c=PERF[2];
        totals[id]+=c;
        if (!c || !bench_verify(id,scratch,value)) failed|=1u<<id;
        ++runs;
        redraw |= !detail && runs%REPS==0;
    } else if (!redraw) return;
    bench_draw(redraw);
}
