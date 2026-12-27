/* Relocates the core (shared ELF) to the address it will have inside the game. */
#ifndef IMAGEN_H
#define IMAGEN_H
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include "platform.h"
typedef struct { uint8_t id[16]; uint16_t type, mach; uint32_t ver; uint64_t entry, phoff, shoff; uint32_t flags; uint16_t eh, phsz, phn, shsz, shn, shs; } Eh;
typedef struct { uint32_t type, flags; uint64_t off, va, pa, fsz, msz, al; } Ph;
typedef struct { uint32_t name; uint8_t info, other; uint16_t shndx; uint64_t value, size; } Sy;
typedef struct { uint64_t off; uint32_t type, sym; int64_t add; } Re;
static struct { const char *name; uint64_t at; } imp[64];
static int nimp;
static uint64_t dyn(const uint8_t *so, uint64_t tag) {
    const Eh *e = (const Eh *)so; const Ph *p = (const Ph *)(so + e->phoff);
    for (int i = 0; i < e->phn; i++) if (p[i].type == 2)
        for (const uint64_t *d = (const uint64_t *)(so + p[i].off); d[0]; d += 2) if (d[0] == tag) return d[1];
    return 0;
}
static const uint8_t *at_va(const uint8_t *so, uint64_t va) {
    const Eh *e = (const Eh *)so; const Ph *p = (const Ph *)(so + e->phoff);
    for (int i = 0; i < e->phn; i++) if (p[i].type == 1 && va >= p[i].va && va < p[i].va + p[i].fsz) return so + p[i].off + (va - p[i].va);
    return NULL;
}
/* Resolves every external function. NULL = all good; otherwise, what is missing. */
static const char *image_check(const uint8_t *so, size_t n, int pid, size_t room) {
    const Eh *e = (const Eh *)so; const Ph *p = (const Ph *)(so + e->phoff);
    if (n < sizeof *e || memcmp(so, "\x7f" "ELF", 4)) return "valid core";
    for (int i = 0; i < e->phn; i++) if (p[i].type == 1 && (p[i].off + p[i].fsz > n || p[i].va + p[i].msz > room)) return "room for the core";
    const Re *r = (const Re *)at_va(so, dyn(so, 7)); size_t c = dyn(so, 8) / sizeof *r;
    const Sy *s = (const Sy *)at_va(so, dyn(so, 6)); const char *st = (const char *)at_va(so, dyn(so, 5));
    if (!r || !s || !st || dyn(so, 23)) return "core tables";
    for (size_t i = 0; i < c; i++) {
        if (r[i].type == 8) continue;
        if (r[i].type != 6 && r[i].type != 1) return "known relocation type";
        const Sy *y = s + r[i].sym;
        if (y->shndx) continue;
        const char *name = st + y->name;
        int k = 0;
        while (k < nimp && strcmp(imp[k].name, name)) k++;
        if (k < nimp) continue;
        if (nimp == 64) return "room for imports";
        imp[nimp].name = name;
        if (!(imp[nimp].at = plat_sym(pid, name))) return name;
        nimp++;
    }
    say("  %d system functions resolved", nimp);
    return NULL;
}
/* Copies to dst (which will be `to` inside the game) and returns the entry address. */
static uint64_t image_place(const uint8_t *so, uint8_t *dst, uint64_t to, int pid) {
    (void)pid;
    const Eh *e = (const Eh *)so; const Ph *p = (const Ph *)(so + e->phoff);
    for (int i = 0; i < e->phn; i++) if (p[i].type == 1) memcpy(dst + p[i].va, so + p[i].off, p[i].fsz);
    const Re *r = (const Re *)at_va(so, dyn(so, 7)); size_t c = dyn(so, 8) / sizeof *r;
    const Sy *s = (const Sy *)at_va(so, dyn(so, 6)); const char *st = (const char *)at_va(so, dyn(so, 5));
    for (size_t i = 0; i < c; i++) {
        uint64_t v = 0;
        if (r[i].type == 8) v = to + (uint64_t)r[i].add;
        else {
            const Sy *y = s + r[i].sym;
            if (y->shndx) v = to + y->value;
            else for (int k = 0; k < nimp; k++) if (!strcmp(imp[k].name, st + y->name)) v = imp[k].at;
            if (!v) return 0;
            v += (uint64_t)r[i].add;
        }
        memcpy(dst + r[i].off, &v, 8);
    }
    return to + e->entry;
}
#endif
