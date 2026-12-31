/* Simulated game: the eboot.bin "loaded" at BASE, with made-up method addresses. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "image.h"
#include "tdb.h"
#include "platform.h"
#define BASE 0x20000000ull
static Image im;
static bool load(void) {
    static int st;
    const char *p = getenv("EBOOT");
    if (st) return st > 0;
    st = p && !image_load(&im, p) ? 1 : -1;
    if (st < 0) return false;
    size_t av; uint8_t *t = (uint8_t *)image_find_tdb(&im, &av);
    if (!t) return true;
    uint32_t nm; uint64_t off; memcpy(&nm, t + 0x10, 4); memcpy(&off, t + 0x70, 8);
    uint32_t tv; memcpy(&tv, t + 4, 4);
    if (tv < 71) for (uint32_t i = 1; i < nm; i++) { uint64_t f = BASE + 0x100 + i % 0x1000 * 16; memcpy(t + off + i * 16ull + 8, &f, 8); }
    if (getenv("ABSOLUTE")) {
        uint64_t va = 0, v;
        for (int i = 0; i < im.n; i++) if (t >= im.seg[i].data && t < im.seg[i].data + im.seg[i].size) va = im.seg[i].va + (uint64_t)(t - im.seg[i].data);
        for (unsigned o = 0x58; o <= 0xE0; o += 8) { memcpy(&v, t + o, 8); if (v) v += BASE + va; memcpy(t + o, &v, 8); }
    }
    return true;
}
int plat_games(Proc *o, int max) { (void)max; if (!load()) return 0; o->pid = 77; memset(o->title, 0, 16); memcpy(o->title, "PPSA00000", 9); return 1; }
uint64_t plat_mapbase(int pid) { (void)pid; return getenv("NOBASE") ? 0 : getenv("BADBASE") ? 0x1000 : BASE; }
int plat_regions(int pid, Region *o, int max) {
    (void)pid; int n = 0;
    if (max > 2) { o[n++] = (Region){0x1000, 0x9000, 1}; o[n++] = (Region){0x9000, 0xa000, 3}; }
    for (int i = 0; i < im.n && n < max; i++) o[n++] = (Region){BASE + im.seg[i].va, BASE + ((im.seg[i].va + im.seg[i].size + 0x3fff) & ~0x3fffull), i ? 3 : 4};
    return n;
}
int plat_write(int h, int pid, uint64_t a, const void *b, size_t n) { (void)h; (void)pid; (void)a; (void)b; (void)n; return -1; }
const char *plat_reader(void) { return "simulated"; }
bool plat_read(int pid, uint64_t a, void *b, size_t n) {
    (void)pid; a -= BASE;
    for (int i = 0; i < im.n; i++) { Seg *s = &im.seg[i];
        if (a >= s->va && a - s->va < s->size && n <= s->size - (a - s->va)) { memcpy(b, s->data + (a - s->va), n); return true; } }
    return false;
}
int plat_protection(int pid, uint64_t a) { (void)pid; (void)a; return 4; }
uint32_t plat_firmware(void) { return 0x14230000; }
bool plat_version(const char *t, char *o, size_t n) { (void)t; (void)o; (void)n; return false; }
void plat_notify(const char *m) { printf("[notify] %s\n", m); }
const char *plat_dir(void) { const char *d = getenv("OUT"); return d ? d : "."; }
