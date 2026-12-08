// Host-side independent oracles for the five on-board CPU workloads.
// cc -std=c11 -O2 sim/test_workloads.c -o test_workloads && ./test_workloads
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../software/arcade/workloads.h"

static int order(const void *a, const void *b)
{
    unsigned x=*(const unsigned *)a, y=*(const unsigned *)b;
    return (x>y)-(x<y);
}

static unsigned reference(unsigned id, const unsigned *data)
{
    uint32_t inputs[512], state=1;
    for (unsigned i=0; i<512; ++i) {
        state=(uint32_t)(1664525ull*state+1013904223ull);
        inputs[i]=state;
    }
    if (id==4) {
        // Build and retain the full result in i,k,j order, independently
        // from the firmware's streaming i,j,k implementation.
        unsigned result[16][16]={{0}}, h=1;
        for (unsigned i=0; i<512; ++i)
            assert(((const unsigned char *)data)[i]==(inputs[i]>>28));
        for (unsigned i=0; i<16; ++i)
            for (unsigned k=0; k<16; ++k)
                for (unsigned j=0; j<16; ++j)
                    result[i][j]+=(inputs[16*i+k]>>28)*(inputs[256+16*k+j]>>28);
        assert(result[0][0]==871 && result[15][15]==1557);
        for (unsigned i=0; i<16; ++i) {
            for (unsigned j=0; j<16; ++j)
                h=((h<<5)+h)^result[i][j];
            assert(h==data[128+i]);
        }
        return h;
    }
    if (id==3) qsort(inputs,96,sizeof(*inputs),order);
    for (unsigned i=0; i<128; ++i) assert(data[i]==inputs[i]);
    if (id==3) return inputs[47];
    uint32_t x=1;
    for (unsigned n=0; n<1024; ++n) {
        uint64_t t=x, input=inputs[n%128];
        if (id==0) x=(uint32_t)((t^(t*128))+input-t/8);
        if (id==1) x=(uint32_t)(t*(input|1u)+n);
        if (id==2) x=(uint32_t)((t/(1+input%256))^input);
    }
    return x;
}

int main(void)
{
    unsigned guard[146], *scratch=guard+1;
    for (unsigned id=0; id<5; ++id) {
        unsigned previous=0;
        for (unsigned run=0; run<2; ++run) {
            memset(guard,run ? 0 : 0xff,sizeof guard);
            guard[0]=guard[145]=0x6b15cafeu;
            bench_prepare(id,scratch);
            unsigned value=bench_work(id,scratch);
            assert(value==reference(id,scratch));
            assert(bench_verify(id,scratch,value));
            assert(!bench_verify(id,scratch,value^1));
            if (run) assert(value==previous);
            previous=value;
            if (id==3) {
                scratch[0]=scratch[1]; // Still sorted, but no longer a permutation.
                assert(!bench_verify(id,scratch,value));
            } else if (id==4) {
                for (unsigned row=128; row<144; ++row) {
                    scratch[row]^=1;
                    assert(!bench_verify(id,scratch,value));
                    scratch[row]^=1;
                }
            }
            assert(guard[0]==0x6b15cafeu && guard[145]==0x6b15cafeu);
        }
        printf("workload %u: %08x\n",id,previous);
    }
    assert(!bench_verify(5,scratch,0));
    puts("PASS_WORKLOADS: ALU, MUL, DIVU, 96-word sort and 16x16 matrix");
    return 0;
}
