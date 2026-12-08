#ifndef ARCADE_WORKLOADS_H
#define ARCADE_WORKLOADS_H

// Freestanding RV32IM. All mixing arithmetic wraps modulo 2^32.
// scratch[144] holds either 128 operands, or 512 matrix input bytes
// followed by a 16-word vector of cumulative output digests.
_Static_assert(sizeof(unsigned)==4, "benchmarks require 32-bit unsigned");

static __attribute__((noinline)) void bench_prepare(unsigned id, unsigned *scratch)
{
    unsigned seed=1;
    for (unsigned i=0; i<(id==4 ? 512u : 128u); ++i) {
        seed=1664525u*seed+1013904223u;
        if (id==4) ((unsigned char *)scratch)[i]=(unsigned char)(seed>>28);
        else scratch[i]=seed;
    }
}

static __attribute__((noinline)) unsigned bench_work(unsigned id, unsigned *scratch)
{
    unsigned x=1;
    // Keep operand reads after the caller's MMIO start marker.
    __asm__ volatile ("" ::: "memory");
    if (id==0) {
        for (unsigned i=0; i<1024; ++i)
            x=(x^(x<<7))+scratch[i&127]-(x>>3);
    } else if (id==1) {
        for (unsigned i=0; i<1024; ++i)
            x=x*(scratch[i&127]|1u)+i;
    } else if (id==2) {
        for (unsigned i=0; i<1024; ++i) {
            unsigned v=scratch[i&127];
            x=(x/((v&255)+1))^v;
        }
    } else if (id==3) {
        // In-place insertion sort. Return the lower median; verification
        // of every element takes place after stopping the counter.
        for (unsigned i=1; i<96; ++i) {
            unsigned key=scratch[i], j=i;
            while (j && scratch[j-1]>key) {
                scratch[j]=scratch[j-1];
                --j;
            }
            scratch[j]=key;
        }
        x=scratch[47];
    } else if (id==4) {
        // A and B are row-major. Stream all 256 entries of A*B into
        // the digest instead of allocating a third matrix on the board.
        const unsigned char *a=(const unsigned char *)scratch, *b=a+256;
        for (unsigned i=0; i<16; ++i) {
            for (unsigned j=0; j<16; ++j) {
                unsigned dot=0;
                for (unsigned k=0; k<16; ++k)
                    dot+=a[i*16+k]*b[k*16+j];
                x=(x*33u)^dot;
            }
            scratch[128+i]=x;
        }
    }
    return x;
}

static __attribute__((noinline)) int bench_verify(unsigned id, const unsigned *scratch,
                                                  unsigned result)
{
    static const unsigned expected[5]={
        0xac3ece09u,0x36a00c01u,0x05918bc0u,0x7753da00u,0x05772595u
    };
    if (id>=5 || result!=expected[id]) return 0;
    if (id==3) {
        unsigned digest=1;
        for (unsigned i=0; i<96; ++i) {
            if (i && scratch[i]<scratch[i-1]) return 0;
            digest=(digest*33u)^scratch[i];
        }
        return digest==0x248bf401u;
    }
    if (id==4) {
        static const unsigned rows[16]={
            0x59d3f52au,0x8b02f770u,0xbf5be740u,0xf01fd493u,
            0x80942cc7u,0x2b512bedu,0x3f58f1e6u,0xa71d86b3u,
            0x0c9af8d2u,0x95e75076u,0x8da432efu,0x109f967bu,
            0x45d40f97u,0x20953508u,0xa07ab2edu,0x05772595u
        };
        for (unsigned i=0; i<16; ++i)
            if (scratch[128+i]!=rows[i]) return 0;
    }
    return 1;
}

#endif
