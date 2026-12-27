/* Runs a Lua mod against the TDB of an eboot.bin, without a console. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "image.h"
#include "recore.h"
#include "platform.h"
static FILE *out;
static void hlog(void *ctx, const char *lv, const char *m) {
    (void)ctx;
    if (!strcmp(lv, "report")) { printf("\n%s\n", m); if (out) fprintf(out, "\n%s\n", m); return; }
    printf("[%s] %s\n", lv, m); if (out) fprintf(out, "[%s] %s\n", lv, m);
}
#define SAY(...) do { printf(__VA_ARGS__); if (out) fprintf(out, __VA_ARGS__); } while (0)
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }

int main(int ac, char **av) {
    int frames = 120, i = 1; const char *data = "datos", *rep = "core_report.txt";
    for (; i < ac && av[i][0] == '-'; i += 2) {
        if (i + 1 >= ac) break;
        if (!strcmp(av[i], "-n")) frames = atoi(av[i + 1]);
        else if (!strcmp(av[i], "-d")) data = av[i + 1];
        else if (!strcmp(av[i], "-o")) rep = av[i + 1];
        else break;
    }
    if (ac - i < 2) { fprintf(stderr, "usage: re4host [-n frames] [-d data_dir] [-o report] eboot.bin mod.lua [more.lua ...]\n"); return 2; }
    out = fopen(rep, "w");
    Image im; Tdb t; size_t avail = 0; double t0 = now();
    DumpHeader vh = {0}; uint8_t *snap = NULL; const char *e;
    memset(&im, 0, sizeof im);
    FILE *vf = fopen(av[i], "rb");
    if (vf && fread(&vh, sizeof vh, 1, vf) == 1 && !memcmp(vh.magic, DUMP_MAGIC, 8)) {   /* snapshot taken on the console */
        if (vh.size < 0x100 || vh.size > 1u << 30 || !(snap = malloc(vh.size)) || fread(snap, 1, vh.size, vf) != vh.size) e = "the snapshot is incomplete";
        else e = tdb_open_at(&t, snap, vh.size, vh.tdb);
        if (!e) {
            uint32_t have = 0, in = 0;
            for (uint32_t m = 1; m < t.nmethods; m++) {
                uint64_t f = (uintptr_t)tdb_method_function(&t, m);
                have += f != 0; in += f >= vh.mapbase && f < vh.tdb;
            }
            SAY("Console snapshot: firmware %x, %u of %u methods with an address (%u inside the executable)\n", vh.fw, have, t.nmethods, in);
        }
    } else {
        e = image_load(&im, av[i]);
        if (!e) {
            const uint8_t *p = image_find_tdb(&im, &avail);
            e = p ? tdb_open(&t, p, avail) : "TDB not found";
        }
    }
    if (vf) fclose(vf);
    if (e) { SAY("ERROR: %s\n", e); return 2; }
    SAY("TDB v%u: %u types, %u methods, %u fields (%.2f s)\n", t.version, t.ntypes, t.nmethods, t.nfields, now() - t0);
    ReBackend b = {.log = hlog};
    ReCore *c = recore_new(&t, &b, data);
    if (!c) return 2;
    int loaded = 0, total = 0;
    for (i++; i < ac; i++) {
        FILE *f = fopen(av[i], "rb"); total++;
        if (!f) { SAY("ERROR: could not open %s\n", av[i]); continue; }
        fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
        char *s = malloc((size_t)n + 1); size_t got = fread(s, 1, (size_t)n, f); fclose(f);
        const char *nm = strrchr(av[i], '/'); double a = now();
        bool ok = recore_load(c, s, got, nm ? nm + 1 : av[i]); loaded += ok;
        SAY("%s %s (%.2f s)\n", ok ? "LOADED" : "FAILED", nm ? nm + 1 : av[i], now() - a);
        free(s);
    }
    static const char *order[] = {"UpdateBehavior", "UpdateMotion", "UpdateConstraintsBegin", "LateUpdateBehavior", "BeginRendering", "EndRendering"};
    double a = now();
    for (int k = 0; k < frames; k++) {
        char ev[64];
        for (size_t j = 0; j < sizeof order / sizeof *order; j++) {
            snprintf(ev, sizeof ev, "pre:%s", order[j]); recore_fire(c, ev);
            snprintf(ev, sizeof ev, "post:%s", order[j]); recore_fire(c, ev);
        }
        recore_fire(c, "frame"); recore_fire(c, "draw_ui");
    }
    double per = frames ? (now() - a) * 1000 / frames : 0;
    recore_fire(c, "reset");
    recore_report(c);
    int err = recore_errors(c), miss = recore_missing(c);
    SAY("\nRESULT: %d of %d scripts loaded, %d frames (%.3f ms each), %d errors, %d unimplemented API functions\n",
        loaded, total, frames, per, err, miss);
    recore_free(c); tdb_close(&t); image_free(&im); free(snap); if (out) fclose(out);
    return loaded == total && !err && !miss ? 0 : 1;
}
