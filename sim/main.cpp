// C++ harness for the Truxton parity bench (Verilator). See SIM.md.
// Drives CLK_50M at 70 MHz (2 evals per cycle) and CLK_AUDIO at a true
// 24.576 MHz via a DDS accumulator (at most one audio half-edge falls in
// any clk_sys cycle, so no audio edge is ever lost; only evals on edges
// are performed). RESET is held for the first 100 clk_sys cycles.
// Trace records are written by the DPI functions below and hashed
// (FNV-1a-64 over the raw bytes) so a run prints verifiable summaries.
#include "Vtb_parity.h"
#include "verilated.h"
#include "svdpi.h"

#include <cstdio>
#include <cstdint>
#include <cstdlib>

static FILE *f_bus, *f_vid, *f_frm, *f_aud;
static uint64_t n_bus = 0, n_vid = 0, n_frm = 0, n_aud = 0;
static uint64_t h_bus = 14695981039346656037ULL, h_vid = 14695981039346656037ULL,
                h_frm = 14695981039346656037ULL, h_aud = 14695981039346656037ULL;

static inline void fnv_bytes(uint64_t &h, const void *p, size_t n) {
    const unsigned char *c = (const unsigned char *)p;
    for (size_t i = 0; i < n; i++) { h ^= c[i]; h *= 1099511628211ULL; }
}

static int trace_on = -1;
static uint64_t stat_shared=0, stat_palette=0, stat_bcu=0, stat_sprite=0,
                stat_scrollofs=0, stat_rgb_nz=0, stat_aud_nz=0;
extern "C" void dpi_log_bus(unsigned long long word) {
    uint64_t w = (uint64_t)word;
    if (trace_on < 0) trace_on = getenv("TRACE") ? 1 : 0;
    uint32_t a = (uint32_t)((w >> 35) & 0xffffff);
    if (!((w >> 34) & 1)) {
        if (a >= 0x440000 && a < 0x441000) stat_shared++;
        else if (a >= 0x404000 && a < 0x408000) stat_palette++;
        else if (a >= 0x4c0000 && a < 0x4c0020) stat_bcu++;
        else if (a >= 0x0c0000 && a < 0x0c1000) stat_sprite++;
        else if (a >= 0x080000 && a < 0x080010) stat_scrollofs++;
    }
    if (trace_on) fwrite(&w, 8, 1, f_bus);
    fnv_bytes(h_bus, &w, 8);
    n_bus++;
}
extern "C" void dpi_log_vid(unsigned long long word) {
    uint64_t w = (uint64_t)word;
    if ((w >> 4) & 0xffffff) stat_rgb_nz++;
    if (trace_on) fwrite(&w, 8, 1, f_vid);
    fnv_bytes(h_vid, &w, 8);
    n_vid++;
}
extern "C" void dpi_log_frame(unsigned long long hash) {
    uint64_t w = (uint64_t)hash;
    fwrite(&w, 8, 1, f_frm);
    fnv_bytes(h_frm, &w, 8);
    n_frm++;
}
extern "C" void dpi_log_aud(short val) {
    uint16_t w = (uint16_t)val;
    if (val) stat_aud_nz++;
    if (trace_on) fwrite(&w, 2, 1, f_aud);
    fnv_bytes(h_aud, &w, 2);
    n_aud++;
}

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 5) {
        fprintf(stderr, "usage: %s bus.bin vid.bin frm.bin aud.bin [max_cycles]\n", argv[0]);
        return 1;
    }
    f_bus = fopen(argv[1], "wb");
    f_vid = fopen(argv[2], "wb");
    f_frm = fopen(argv[3], "wb");
    f_aud = fopen(argv[4], "wb");
    if (!f_bus || !f_vid || !f_frm || !f_aud) {
        fprintf(stderr, "cannot open trace files\n");
        return 1;
    }
    setvbuf(stdout, nullptr, _IOLBF, 0);
    setvbuf(f_bus, nullptr, _IOFBF, 1 << 23);
    setvbuf(f_vid, nullptr, _IOFBF, 1 << 23);
    setvbuf(f_frm, nullptr, _IOFBF, 1 << 16);
    setvbuf(f_aud, nullptr, _IOFBF, 1 << 20);

    uint64_t max_cycles = (argc > 5) ? strtoull(argv[5], nullptr, 0)
                                     : 600000000ULL;
    Vtb_parity *top = new Vtb_parity;
    top->RESET = 1;
    top->CLK_50M = 0;
    top->CLK_AUDIO = 0;
    top->eval();

    uint64_t cyc = 0;
    uint64_t phase = 0;  // CLK_AUDIO DDS: toggle when phase wraps 70 MHz
    bool stopped = false;
    while (cyc < max_cycles) {
        phase += 49152000ULL;  // 2 * 24.576 MHz in units of Hz vs 70 MHz clk
        if (phase >= 70000000ULL) {
            phase -= 70000000ULL;
            top->CLK_AUDIO = !top->CLK_AUDIO;
            top->eval();
        }
        top->CLK_50M = 0; top->eval();
        top->CLK_50M = 1; top->eval();
        cyc++;
        if (cyc == 100) top->RESET = 0;
        if ((cyc % 25000000ULL) == 0)
            fprintf(stderr, "[run] cyc=%llu bus=%llu vid=%llu frm=%llu aud=%llu\n",
                    (unsigned long long)cyc, (unsigned long long)n_bus,
                    (unsigned long long)n_vid, (unsigned long long)n_frm,
                    (unsigned long long)n_aud);
        if (top->STOP_REQ) { stopped = true; break; }
    }

    printf("RESULT cycles=%llu bus=%llu vid=%llu frames=%llu aud=%llu\n",
           (unsigned long long)cyc, (unsigned long long)n_bus,
           (unsigned long long)n_vid, (unsigned long long)n_frm,
           (unsigned long long)n_aud);
    printf("HASH bus=%016llx vid=%016llx frm=%016llx aud=%016llx\n",
           (unsigned long long)h_bus, (unsigned long long)h_vid,
           (unsigned long long)h_frm, (unsigned long long)h_aud);
    printf("STOPPED %s\n", stopped ? "COMPLETE" : "CAP");
    printf("STATS shared=%llu palette=%llu bcu=%llu sprite=%llu scrollofs=%llu rgb_nz=%llu aud_nz=%llu\n",
           (unsigned long long)stat_shared, (unsigned long long)stat_palette,
           (unsigned long long)stat_bcu, (unsigned long long)stat_sprite,
           (unsigned long long)stat_scrollofs, (unsigned long long)stat_rgb_nz,
           (unsigned long long)stat_aud_nz);
    fclose(f_bus); fclose(f_vid); fclose(f_frm); fclose(f_aud);
    delete top;
    return stopped ? 0 : 2;
}
