#include "image.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static uint16_t r16(const uint8_t *p) { uint16_t v; memcpy(&v, p, 2); return v; }
static uint32_t r32(const uint8_t *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint64_t r64(const uint8_t *p) { uint64_t v; memcpy(&v, p, 8); return v; }

static const char *parse(Image *im, const uint8_t *d, size_t len) {
    size_t elf = 0, nblk = 0;
    if (len < 0x60) return "file too small";
    if (!memcmp(d, "\x54\x14\xf5\xee", 4) || !memcmp(d, "\x4f\x15\x3d\x1d", 4)) { nblk = r16(d + 0x18); elf = 0x20 + nblk * 0x20; }
    if (elf + 64 > len || memcmp(d + elf, "\x7f" "ELF", 4)) return "not a readable ELF (encrypted, or not an eboot.bin)";
    uint64_t ph = elf + r64(d + elf + 0x20); size_t psz = r16(d + elf + 0x36), pn = r16(d + elf + 0x38);
    if (psz < 56 || ph > len || pn * psz > len - ph) return "damaged ELF header";
    for (size_t i = 0; i < pn && im->n < 32; i++) {
        const uint8_t *p = d + ph + i * psz;
        uint32_t type = r32(p); uint64_t off = r64(p + 8), fsz = r64(p + 32);
        if ((type != 1 && type != 0x61000010) || !fsz) continue;
        if (nblk) {
            size_t k = 0;
            for (; k < nblk; k++) { uint64_t pr = r64(d + 0x20 + k * 0x20); if ((pr & 0x800) && ((pr >> 20) & 0xFFF) == i) break; }
            if (k == nblk) continue;
            const uint8_t *b = d + 0x20 + k * 0x20;
            if (r64(b) & 2) return "segments are encrypted";
            if (r64(b) & 8) return "compressed segments: not supported";
            off = r64(b + 8); if (r64(b + 16) < fsz) fsz = r64(b + 16);
        }
        if (off > len || fsz > len - off) return "segment outside the file";
        Seg *s = &im->seg[im->n];
        if (!(s->data = malloc(fsz))) return "out of memory";
        memcpy(s->data, d + off, fsz); s->size = fsz; s->va = r64(p + 16); im->n++;
    }
    return im->n ? NULL : "no readable segments";
}
const char *image_load(Image *im, const char *path) {
    memset(im, 0, sizeof *im);
    FILE *f = fopen(path, "rb"); if (!f) return "could not open the file";
    fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
    uint8_t *d = n > 0 ? malloc((size_t)n) : NULL;
    const char *e = !d ? "empty file or out of memory" : fread(d, 1, (size_t)n, f) != (size_t)n ? "read error" : parse(im, d, (size_t)n);
    free(d); fclose(f);
    if (e) image_free(im);
    return e;
}
void image_free(Image *im) { for (int i = 0; i < im->n; i++) free(im->seg[i].data); im->n = 0; }
const uint8_t *image_find_tdb(const Image *im, size_t *avail) {
    for (int i = 0; i < im->n; i++) {
        const Seg *s = &im->seg[i];
        for (size_t o = 0; o + 0x100 <= s->size; o += 4)
            if (!memcmp(s->data + o, "TDB", 4) && r32(s->data + o + 4) >= 69 && r32(s->data + o + 4) <= 71
                && r32(s->data + o + 12) > 1000 && r32(s->data + o + 12) < 2000000) { *avail = s->size - o; return s->data + o; }
    }
    return NULL;
}
