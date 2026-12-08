// RV32IM resident arcade. No OS, interrupts, frame buffer copies or libc.
#include "arcade.h"

#define UART ((volatile uint32_t *)0x10000000)
#define PERF ((volatile uint32_t *)0x10001000)
#define VIDEO ((volatile uint32_t *)0x10003000)
#define TEXT ((volatile uint32_t *)0x20000000)
#define APP ((volatile uint8_t *)0x5000)
enum { MENU, TANKS, CARDS, BENCH, LOADER, RESULTS };
enum { WHITE, CYAN, GOLD, PINK, DIM, INK, GREEN, BLUE };
static unsigned mode, choice, paused, keys, pressed, last_packet;
static unsigned key_phase, key_lo, key_hi;
static unsigned bytes, length, crc, expected_crc, transfer_frame, status, result;
static unsigned prefix;
enum { READY, RECEIVING, BAD_SIZE, BAD_CRC, TIMEOUT, RETURNED, SERIAL_ERROR };

static __attribute__((noinline)) void put(unsigned row, unsigned col, unsigned color, const char *s) {
    volatile uint32_t *p = TEXT + 40*row + col;
    while (*s) *p++ = color*256 + (uint8_t)*s++;
}
static void clear(unsigned row, unsigned count) {
    volatile uint32_t *p = TEXT + 40*row;
    while (count--) *p++ = 0;
}
static __attribute__((noinline)) void decimal(unsigned row, unsigned col, unsigned color, unsigned value) {
    char buf[11], *p = buf + sizeof(buf);
    *--p = 0;
    do { *--p = '0' + value % 10; value /= 10; } while (value);
    put(row, col, color, p);
}
// Right-aligned unsigned fixed point. Always include the leading zero.
static __attribute__((noinline)) void figure(unsigned row, unsigned end, unsigned pen,
                                              unsigned value, unsigned places) {
    volatile uint32_t *p=TEXT+40*row+end;
    unsigned digits=0;
    do {
        *p--=pen*256+'0'+value%10;
        value/=10;
        if (++digits==places) *p--=pen*256+'.';
    } while (value || digits<=places);
}
static void title(const char *name, unsigned start) {
    put(2, 11, DIM, "RV32IM  /  BASYS 3");
    put(4, start, WHITE, name); // Row 4 is rendered at twice the normal size.
}
static void menu(void) {
    static const char *const items[] = {"TANK BATTLE", "SLAY THE SPIRE", "CPU TEST", "UART LOADER"};
    static const char *const tag[] = {"2P", "1P", "LAB", "SYS"};
    title("RV32 ARCADE", 5);
    put(7, 12, GOLD, "SELECT A PROGRAM");
    for (unsigned i=0; i<4; ++i) {
        put(10+3*i, 10, i==choice ? INK : WHITE, items[i]);
        put(10+3*i, 28, i==choice ? INK : DIM, tag[i]);
    }
    put(26, 6, WHITE, "W/S SELECT       ENTER START");
    put(28, 12, CYAN, "ESC BACK TO MENU");
}
static void banner(const char *message, const char *hint) {
    clear(13, 160);
    put(14, 12, GOLD, message);
    put(15, 12, WHITE, hint);
}
static unsigned tank_hud(unsigned h) {
    static const char *const names[] = {"", "P1 WINS ROUND", "P2 WINS ROUND", "ROUND DRAW"};
    static const char *const items[] = {"     ","     ","MINE ","LASER","RAY  ","POWER"};
    unsigned state = (h>>16)&255, seconds = h>>24;
    for (unsigned i=0;i<2;++i) {
        unsigned k=tanks_loadout(i), x=i ? 23 : 1, pen=i ? BLUE : GOLD;
        put(0,x,pen,i ? "P2" : "P1");
        decimal(0,x+3,pen,(h>>(i*8))&255);
        decimal(0,x+5,WHITE,k&15);
        put(0,x+6,DIM,"/5");
        put(0,x+9,GREEN,k&16 ? "+" : " ");
        put(0,x+11,CYAN,items[k>>8]);
    }
    put(0, 17, WHITE, " 00 S");
    decimal(0, 17+(seconds<100)+(seconds<10), WHITE, seconds);
    if (state) banner(names[state], "NEXT ROUND");
    return !!state;
}

#include "bench_ui.h"

// Keep the score and the text in the same VGA publication. The game stops
// advancing on this page, so a rematch always starts with a fresh key press.
static unsigned final_flags;
static void match_screen(unsigned h) {
    unsigned p1=h&255, p2=(h>>8)&255, second=p2>p1;
    unsigned draws=tanks_draws(), seconds=tanks_match_ticks()/60;
    mode=RESULTS;
    final_flags=(second<<9) | (p1<<16) | (p2<<18);
    clear(0,1200);
    put(2,14,DIM,"TANK BATTLE");
    put(4,6,WHITE,second ? "P2 WINS!" : "P1 WINS!");
    put(8,9,GOLD,"P1");
    put(8,29,BLUE,"P2");
    put(13,19,WHITE,"VS");
    put(16,second ? 27 : 7,second ? BLUE : GOLD,"WINNER");
    put(16,second ? 6 : 26,DIM,"RUNNER UP");
    put(20,4,DIM,"ROUNDS");
    put(20,17,DIM,"DRAWS");
    put(20,30,DIM,"TIME");
    figure(22,7,WHITE,p1+p2+draws,0);
    figure(22,19,WHITE,draws,0);
    put(22,29,WHITE,"00:00");
    figure(22,30,WHITE,seconds/60,0);
    figure(22,33,WHITE,seconds%60,0);
    put(26,13,CYAN,"ENTER REMATCH");
    put(28,16,DIM,"ESC MENU");
}

static void loader_screen(void) {
    static const char *const labels[] = {"READY", "RECEIVING", "INVALID SIZE",
        "CRC ERROR", "TIMEOUT", "RETURN ", "UART ERROR"};
    title("UART LOADER", 5);
    put(9, 6, CYAN, "115200 8N1   /   RVA1");
    put(11, 6, WHITE, "LOAD AT 0X5000");
    put(12, 6, WHITE, "MAX 8192 BYTES");
    clear(16, 40);
    put(16, 6, status==RETURNED ? GREEN : status<=RECEIVING ? GOLD : PINK, labels[status]);
    if (status==RETURNED) decimal(16,13,GREEN,result);
    if (status==RECEIVING) decimal(16,17,WHITE,bytes);
    put(20, 6, DIM, "F9 IN PC WINDOW TO SEND");
    put(22, 6, DIM, "TRUSTED RV32IM BIN ONLY");
    put(26, 13, CYAN, "ESC MAIN MENU");
}
static void decode_key(unsigned b, unsigned frame) {
    if (!key_phase) {
        if (b==0xa5) key_phase=1;
    } else if (key_phase==1) { key_lo=b; key_phase=2; }
    else if (key_phase==2) { key_hi=b; key_phase=3; }
    else {
        key_phase=0;
        if (key_hi<64 && b==(0xa5^key_lo^key_hi)) {
            unsigned now=key_lo|(key_hi<<8);
            pressed |= now & ~keys;
            keys=now;
            last_packet=frame;
        } else if (b==0xa5) key_phase=1;
    }
}
static void receive(unsigned b, unsigned frame) {
    if (mode!=LOADER) { decode_key(b,frame); return; }
    if (status!=RECEIVING) {
        prefix = (prefix<<8) | b;
        if (prefix != 0x52564131) { decode_key(b,frame); return; }
        status=RECEIVING;
        key_phase=keys=pressed=bytes=prefix=length=expected_crc=0;
        crc=~0u;
        transfer_frame=frame;
        return;
    }
    transfer_frame=frame;
    if (bytes<4) length |= b << (8*bytes);
    else if (bytes<8) expected_crc |= b << (8*(bytes-4));
    else {
        APP[bytes-8]=(uint8_t)b;
        crc ^= b;
        for (unsigned i=0; i<8; ++i) crc=(crc>>1)^((0u-(crc&1))&0xedb88320u);
    }
    ++bytes;
    if (bytes==8 && (length<4 || length>8192)) status=BAD_SIZE;
    else if (bytes>=8 && bytes-8==length) {
        if (~crc!=expected_crc) status=BAD_CRC;
        else {
            // Unified uncached memory. The entry is an ILP32 function returning a0.
            result=((uint32_t (*)(void))0x5000)();
            status=RETURNED;
        }
    }
}
static void enter(unsigned next) {
    mode=next; paused=0;
    if (mode!=BENCH) clear(0,1200);
    if (mode==TANKS) tanks_init(PERF[0]);
    if (mode==CARDS) cards_init();
    if (mode==LOADER) { status=READY; prefix=0; }
    if (mode==BENCH) bench_start();
}
static void update(unsigned frame) {
    unsigned p=pressed, overlay=0;
    pressed=0;
    if (frame-last_packet>12) keys=0;
    if (mode==LOADER && status==RECEIVING && frame-transfer_frame>90)
        status=TIMEOUT;
    if (mode!=MENU && (p&K_ESC)) enter(MENU);
    else if (mode==MENU) {
        if (p&(K_UP|K_UP2)) choice=(choice+3)&3;
        if (p&(K_DOWN|K_DOWN2)) choice=(choice+1)&3;
        if (p&(K_OK|K_FIRE)) enter(choice+1);
    } else if (mode==RESULTS) {
        if (p&(K_OK|K_RESET)) enter(TANKS);
    } else if (mode==TANKS || mode==CARDS) {
        if (p&K_RESET) enter(mode);
        else if (p&K_PAUSE) paused^=1;
        else if (!paused) {
            if (mode==TANKS) tanks_step(keys,p);
            else cards_step(keys,p);
        }
    } else if (mode==BENCH) bench_tick(p);

    if (mode==MENU) menu();
    if (mode==TANKS) {
        unsigned h=tanks_hud();
        if (((h>>16)&255)>=4) match_screen(h);
        else { tanks_draw(VIDEO+16); overlay=tank_hud(h); }
    }
    if (mode==CARDS) cards_draw(VIDEO+16);
    if (mode==LOADER) loader_screen();
    if (paused) { banner("PAUSED", "SPACE RESUME"); overlay=1; }
    VIDEO[0]=mode | (choice<<4) | (overlay<<8) | ((mode==BENCH && detail)<<9)
             | (mode==RESULTS ? final_flags : 0);
}
int main(void) {
    unsigned frame=PERF[0];
    enter(MENU);
    update(frame);
    for (;;) {
        unsigned flags=UART[0];
        if (flags&12) {
            UART[3]=3;
            if (status==RECEIVING) status=SERIAL_ERROR;
            key_phase=prefix=pressed=keys=0;
        }
        if (flags&1) {
            unsigned b=UART[1];
            UART[2]=1;
            receive(b,frame);
        }
        unsigned now=PERF[0];
        if (now!=frame) { frame=now; update(frame); }
    }
}
