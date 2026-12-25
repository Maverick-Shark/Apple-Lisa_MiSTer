#include "Vboot.h"
#include <cstdio>

static Vboot core;
static unsigned ticks, frames, white, black, width, rows, good;
static bool vs, de, xl, wrong_width;

static void run(unsigned count) {
    for (unsigned i = 0; i < count; i++) {
        core.clk=0; core.eval();
        core.clk=1; core.eval();
        ticks++;
        if (!core.pixel) continue;
        if (core.de) {
            width++;
            if (core.green) white++; else black++;
        } else if (de) {
            rows++;
            if (width != (xl ? 608 : 720)) wrong_width=true;
            width=0;
        }
        if (!vs && core.vs) {
            frames++;
            if (core.powered && core.running && !wrong_width &&
                rows == (xl ? 431 : 364) && white > 500 && black > 500) good++;
            white=black=rows=0;
            wrong_width=false;
        }
        vs=core.vs; de=core.de;
    }
}

static void word(unsigned v) {
    core.word=v; core.strobe=0; run(3);
    core.strobe=1; run(1); // hps_io consumes one word per asserted clock
    core.strobe=0; run(2);
}

int main(int argc,char **argv) {
    Verilated::commandArgs(argc,argv);
    xl=argc>1;
    core.reset=1; run(64);
    core.uio=1; word(0x1e);
    word(xl?0x00e0:0x0060); // stale turbo setting, H or 3A, Sony A8
    word(xl?1:0);           // 4 MiB XL or stock 512 KiB
    for(int i=0;i<6;i++) word(0);
    core.uio=0; run(16);
    core.reset=0; run(100);
    if (core.selected!=xl || core.twiggy) {
        fprintf(stderr,"unexpected ROM choice, 3A=%d, Twiggy=%d\n",core.selected,core.twiggy);
        return 2;
    }
    for(int i=0;i<40;i++) {
        run(10000000);
        printf("%u power=%d run=%d addr=%06x cycles=%u reads=%u cpu=%u writes=%u frames=%u good=%u\n",
            ticks,core.powered,core.running,core.addr,core.fetches,core.reads,core.cpu_reads,
            core.writes,frames,good);
        fflush(stdout);
        if(core.powered && core.running && core.fetches>10000 && core.cpu_reads>500 &&
            core.writes>500 && good>=2) {
            printf("PASS %s boot ROM, CPU memory traffic and video\n",xl?"XL":"Lisa");
            return 0;
        }
    }
    return 1;
}
