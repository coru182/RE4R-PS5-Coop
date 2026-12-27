/* Moves the start of a function somewhere nearby so a jump can be placed over it.
 * Only knows common instructions: when in doubt it refuses. */
#ifndef RELOCATE_H
#define RELOCATE_H
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
typedef struct { uint8_t len, disp, rel; bool ends, bad; } Ins;   /* disp: position of a rip-relative disp32; rel: of a branch */
static inline Ins ins_len(const uint8_t *p) {
    Ins r = {0};
    int i = 0, imm = 0; bool w = false, o16 = false, modrm = false;
    if (p[i] == 0x66) { o16 = true; i++; }
    if (p[i] == 0xF3 || p[i] == 0xF2) i++;
    if ((p[i] & 0xF0) == 0x40) { w = p[i] & 8; i++; }
    uint8_t op = p[i++];
    if (op == 0xC5 || op == 0xC4) {                       /* VEX */
        int map = 1;
        if (op == 0xC4) { map = p[i] & 31; i += 2; } else i++;
        op = p[i++]; modrm = op != 0x77;
        if (map == 3 || (map == 1 && (op == 0xC6 || op == 0xC2 || (op >= 0x70 && op <= 0x73)))) imm = 1;
        if (map < 1 || map > 3) r.bad = true;
    } else if (op == 0x0F) {
        op = p[i++];
        if ((op & 0xF0) == 0x80) { r.rel = (uint8_t)i; i += 4; }
        else if (op == 0x10 || op == 0x11 || op == 0x28 || op == 0x29 || op == 0x2E || op == 0x2F || op == 0x57 || op == 0x1F || op == 0x6F || op == 0x7F || op == 0x6E || op == 0x7E
                 || op == 0xAF || op == 0xB6 || op == 0xB7 || op == 0xBE || op == 0xBF || (op & 0xF0) == 0x40 || (op & 0xF0) == 0x90) modrm = true;
        else r.bad = true;
    } else if ((op & 0xF0) == 0x50 || op == 0x90) {}
    else if (op < 0x40 && (op & 7) < 4) modrm = true;     /* add or adc sbb and sub xor cmp */
    else if (op < 0x40 && (op & 7) == 4) imm = 1;
    else if (op < 0x40 && (op & 7) == 5) imm = o16 ? 2 : 4;
    else if (op == 0x63 || op == 0x84 || op == 0x85 || (op >= 0x88 && op <= 0x8B) || op == 0x8D) modrm = true;
    else if (op == 0x80 || op == 0x83 || op == 0xC0 || op == 0xC1 || op == 0xC6 || op == 0x6B) { modrm = true; imm = 1; }
    else if (op == 0x81 || op == 0xC7 || op == 0x69) { modrm = true; imm = o16 ? 2 : 4; }
    else if (op == 0xF6 || op == 0xF7) { modrm = true; if (!(p[i] & 0x30)) imm = op == 0xF6 ? 1 : o16 ? 2 : 4; }
    else if (op == 0xD1 || op == 0xD3) modrm = true;
    else if (op == 0xFF) { modrm = true; if (((p[i] >> 3) & 7) == 4) r.ends = true; }
    else if ((op & 0xF8) == 0xB0) imm = 1;
    else if ((op & 0xF8) == 0xB8) imm = w ? 8 : o16 ? 2 : 4;
    else if (op == 0xA8) imm = 1;
    else if (op == 0xC3) r.ends = true;
    else if (op == 0xE8) { r.rel = (uint8_t)i; i += 4; }
    else if (op == 0xE9) { r.rel = (uint8_t)i; i += 4; r.ends = true; }
    else if (op == 0xEB) { r.rel = (uint8_t)i; i += 1; r.ends = true; }
    else if ((op & 0xF0) == 0x70) { r.rel = (uint8_t)i; i += 1; }
    else r.bad = true;
    if (modrm) {
        uint8_t m = p[i++], mod = m >> 6, rm = m & 7;
        if (mod != 3) {
            if (rm == 4) { uint8_t s = p[i++]; if (!mod && (s & 7) == 5) i += 4; }
            else if (!mod && rm == 5) { r.disp = (uint8_t)i; i += 4; }
            if (mod == 1) i += 1; else if (mod == 2) i += 4;
        }
    }
    r.len = (uint8_t)(i + imm);
    return r;
}
static inline bool put32(uint8_t *at, uint64_t next, uint64_t to) {
    int64_t d = (int64_t)(to - next); int32_t v = (int32_t)d;
    memcpy(at, &v, 4); return v == d;
}
/* code: at least 24 bytes of the function at `fn`. Writes the copy for `to`. Returns its length, 0 if it refuses. */
static inline int steal(const uint8_t *code, uint64_t fn, uint64_t to, uint8_t *out, int room) {
    int i = 0, o = 0; bool ends = false;
    while (i < 5 && !ends) {
        Ins n = ins_len(code + i);
        if (n.bad || i + n.len > 20 || o + 16 > room) return 0;
        const uint8_t *s = code + i;
        if (n.rel) {
            bool sh = n.len - n.rel == 1; int32_t d;
            if (sh) d = (int8_t)s[n.rel]; else memcpy(&d, s + n.rel, 4);
            uint64_t target = fn + (uint64_t)(i + n.len) + (uint64_t)(int64_t)d;
            if (target >= fn && target < fn + 5) return 0;          /* lands inside the jump written over it: cannot be moved */
            if (!sh) { memcpy(out + o, s, n.len); o += n.len; }
            else if (s[n.rel - 1] == 0xEB) { out[o] = 0xE9; o += 5; }
            else { out[o] = 0x0F; out[o + 1] = (uint8_t)(s[n.rel - 1] + 0x10); o += 6; }
            if (!put32(out + o - 4, to + (uint64_t)o, target)) return 0;
        } else {
            memcpy(out + o, s, n.len);
            if (n.disp) {
                int32_t d; memcpy(&d, s + n.disp, 4);
                if (!put32(out + o + n.disp, to + (uint64_t)(o + n.len), fn + (uint64_t)(i + n.len) + (uint64_t)(int64_t)d)) return 0;
            }
            o += n.len;
        }
        i += n.len; ends = n.ends;
    }
    if (ends) { for (; i < 5; i++) if (code[i] != 0xCC && code[i] != 0x90) return 0; return o; }  /* very short function: followed by padding */
    if (o + 5 > room) return 0;
    out[o] = 0xE9;
    return put32(out + o + 1, to + (uint64_t)o + 5, fn + (uint64_t)i) ? o + 5 : 0;
}
/* Same, but the copy may be at any distance: everything relative becomes a full address.
 * Moves at least 6 bytes, the size of the jump through a pointer. code: at least 32 bytes. */
static inline int far_jump(uint8_t *o, uint64_t to) { o[0] = 0xFF; o[1] = 0x25; memset(o + 2, 0, 4); memcpy(o + 6, &to, 8); return 14; }
static inline int steal_far(const uint8_t *code, uint64_t fn, uint8_t *out, int room) {
    int i = 0, o = 0; bool ends = false;
    while (i < 6 && !ends) {
        Ins n = ins_len(code + i);
        const uint8_t *s = code + i;
        if (n.bad || i + n.len > 20 || o + 32 > room) return 0;
        uint64_t next = fn + (uint64_t)(i + n.len);
        if (n.rel) {
            bool sh = n.len - n.rel == 1; int32_t d;
            if (sh) d = (int8_t)s[n.rel]; else memcpy(&d, s + n.rel, 4);
            uint64_t target = next + (uint64_t)(int64_t)d;
            uint8_t op = s[n.rel - 1];
            if (target >= fn && target < fn + 6) return 0;
            if (op == 0xE9 || op == 0xEB) o += far_jump(out + o, target);
            else if (op == 0xE8) { static const uint8_t c[8] = {0xFF, 0x15, 2, 0, 0, 0, 0xEB, 8}; memcpy(out + o, c, 8); memcpy(out + o + 8, &target, 8); o += 16; }
            else { out[o] = (uint8_t)(0x70 | ((op & 15) ^ 1)); out[o + 1] = 14; o += 2 + far_jump(out + o + 2, target); }
        } else if (n.disp) {                              /* only 64-bit lea reg,[rip+x] and mov reg,[rip+x] */
            int32_t d; memcpy(&d, s + n.disp, 4);
            uint64_t target = next + (uint64_t)(int64_t)d;
            if ((s[0] & 0xFB) != 0x48 || (s[1] != 0x8D && s[1] != 0x8B) || n.len != 7) return 0;
            int reg = s[2] >> 3 & 7, hi = s[0] >> 2 & 1;
            if (reg == 4 || reg == 5) return 0;           /* rsp, rbp, r12, r13: encoded differently */
            out[o] = (uint8_t)(0x48 | hi); out[o + 1] = (uint8_t)(0xB8 | reg); memcpy(out + o + 2, &target, 8); o += 10;
            if (s[1] == 0x8B) { out[o] = (uint8_t)(0x48 | hi | hi << 2); out[o + 1] = 0x8B; out[o + 2] = (uint8_t)(reg << 3 | reg); o += 3; }
        } else { memcpy(out + o, s, n.len); o += n.len; }
        i += n.len; ends = n.ends;
    }
    if (ends) { for (; i < 6; i++) if (code[i] != 0xCC && code[i] != 0x90) return 0; return o; }
    if (o + 14 > room) return 0;
    return o + far_jump(out + o, fn + (uint64_t)i);
}
#endif
