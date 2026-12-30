#include "tdb.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* v71 (RE4) uses 19-bit indices and stores functions as a 32-bit distance. */
#define WIDE(t) ((t)->version >= 71)
#define SZ_TYPE(v) ((v) >= 71 ? 0x48u : 0x50u)
#define SZ_METHOD(v) ((v) >= 71 ? 12u : 16u)
enum { SZ_TIMPL = 0x30, SZ_MIMPL = 12, SZ_FIELD = 8, SZ_FIMPL = 12, SZ_PARAM = 12 };
#define TYPE_MASK 0x3FFFFu
#define WIDE_MASK 0x7FFFFu
#define TMASK(t) (WIDE(t) ? WIDE_MASK : TYPE_MASK)

static uint16_t r16(const uint8_t *p) { uint16_t v; memcpy(&v, p, 2); return v; }
static uint32_t r32(const uint8_t *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint64_t r64(const uint8_t *p) { uint64_t v; memcpy(&v, p, 8); return v; }

static const char *str(const Tdb *t, uint32_t off) {
    off &= t->strmask;
    return off < t->strsize ? t->strings + off : "";
}
static const uint8_t *type_at(const Tdb *t, uint32_t ty) { return t->types + (size_t)(ty < t->ntypes ? ty : 0) * SZ_TYPE(t->version); }
static const uint8_t *timpl_at(const Tdb *t, uint32_t ty) {
    uint32_t i = (uint32_t)(r64(type_at(t, ty) + 8) >> (WIDE(t) ? 38 : 36)) & TYPE_MASK;
    return t->timpl + (size_t)(i < t->ntimpl ? i : 0) * SZ_TIMPL;
}

const char *tdb_type_name(const Tdb *t, uint32_t ty) { return str(t, r32(timpl_at(t, ty))); }
const char *tdb_type_ns(const Tdb *t, uint32_t ty) { return str(t, r32(timpl_at(t, ty) + 4)); }
static uint32_t valid_type(const Tdb *t, uint32_t ty) { return ty < t->ntypes ? ty : 0; }
uint32_t tdb_type_parent(const Tdb *t, uint32_t ty) { return valid_type(t, (uint32_t)(r64(type_at(t, ty)) >> (WIDE(t) ? 19 : 18)) & TMASK(t)); }
uint32_t tdb_type_declaring(const Tdb *t, uint32_t ty) { return valid_type(t, (uint32_t)(r64(type_at(t, ty)) >> (WIDE(t) ? 38 : 36)) & TMASK(t)); }
int tdb_type_objkind(const Tdb *t, uint32_t ty) { return WIDE(t) ? (int)(r32(type_at(t, ty) + 0x2C) >> 26 & 7) : (int)(r64(type_at(t, ty)) >> 61); }
uint32_t tdb_type_size(const Tdb *t, uint32_t ty) { return r32(type_at(t, ty) + 0x14); }
uint32_t tdb_type_fqn(const Tdb *t, uint32_t ty) { return r32(type_at(t, ty) + 0x18); }
const void *tdb_type_vt(const Tdb *t, uint32_t ty) { return (const void *)(uintptr_t)r64(type_at(t, ty) + (WIDE(t) ? 0x40 : 0x48)); }

bool tdb_is_a(const Tdb *t, uint32_t ty, uint32_t other) {
    for (int n = 0; ty && n < 256; n++, ty = tdb_type_parent(t, ty))
        if (ty == other) return true;
    return false;
}

static uint32_t span(uint32_t first, uint32_t n, uint32_t max, uint32_t *count) {
    if (!first || first >= max) n = 0;
    else if (n > max - first) n = max - first;
    *count = n;
    return first;
}
uint32_t tdb_type_methods(const Tdb *t, uint32_t ty, uint32_t *count) {
    if (WIDE(t)) return span((uint32_t)(r64(type_at(t, ty) + 0x20) >> 22) & 0x3FFFFF, r16(timpl_at(t, ty) + 0x18), t->nmethods, count);
    return span(r32(type_at(t, ty) + 0x28), r16(timpl_at(t, ty) + 0x12), t->nmethods, count);
}
uint32_t tdb_type_fields(const Tdb *t, uint32_t ty, uint32_t *count) {
    if (WIDE(t)) return span((uint32_t)(r64(type_at(t, ty) + 0x20) >> 44) & 0x7FFFF, (uint32_t)(r64(timpl_at(t, ty) + 0x10) >> 33) & 0xFFFFFF, t->nfields, count);
    return span(r32(type_at(t, ty) + 0x2C), r32(timpl_at(t, ty) + 0x14), t->nfields, count);
}

/* ---------------------------------------------------------------- methods */
static const uint8_t *method_at(const Tdb *t, uint32_t m) { return t->methods + (size_t)(m < t->nmethods ? m : 0) * SZ_METHOD(t->version); }
static const uint8_t *mimpl_at(const Tdb *t, uint32_t m) {
    uint32_t i = WIDE(t) ? r32(method_at(t, m) + 4) & WIDE_MASK : (uint32_t)(r64(method_at(t, m)) >> 18) & 0xFFFFF;
    return t->mimpl + (size_t)(i < t->nmimpl ? i : 0) * SZ_MIMPL;
}
/* {u16 count, u16 invoker, u32 return, u32 params[]} */
static const uint8_t *plist(const Tdb *t, uint32_t m, uint32_t *n) {
    const uint8_t *d = method_at(t, m);
    uint32_t off = WIDE(t) ? r32(d + 4) >> 19 << 13 | r32(d) >> 19 : (uint32_t)(r64(d) >> 38);
    *n = 0;
    if (off + 8ull > t->bytesize) return NULL;
    const uint8_t *p = t->bytes + off;
    if (off + 8ull + 4ull * r16(p) > t->bytesize) return NULL;
    *n = r16(p);
    return p;
}
static uint32_t param_type(const Tdb *t, uint32_t id) {
    return id < t->nparams ? valid_type(t, r32(t->params + (size_t)id * SZ_PARAM + 8) & TMASK(t)) : 0;
}
const char *tdb_method_name(const Tdb *t, uint32_t m) { return str(t, r32(mimpl_at(t, m) + 8)); }
uint32_t tdb_method_declaring(const Tdb *t, uint32_t m) { return valid_type(t, r32(method_at(t, m)) & TMASK(t)); }
uint32_t tdb_method_flags(const Tdb *t, uint32_t m) { return r16(mimpl_at(t, m) + 4); }
uint32_t tdb_method_invoke_id(const Tdb *t, uint32_t m) { uint32_t n; const uint8_t *p = plist(t, m, &n); return p ? r16(p + 2) : 0; }
uint32_t tdb_method_nparams(const Tdb *t, uint32_t m) { uint32_t n; plist(t, m, &n); return n; }
uint32_t tdb_method_param_type(const Tdb *t, uint32_t m, uint32_t i) {
    uint32_t n; const uint8_t *p = plist(t, m, &n);
    return i < n ? param_type(t, r32(p + 8 + 4 * i)) : 0;
}
bool tdb_method_param_byref(const Tdb *t, uint32_t m, uint32_t i) {
    uint32_t n; const uint8_t *p = plist(t, m, &n);
    if (i >= n || !WIDE(t)) return false;
    uint32_t id = r32(p + 8 + 4 * i);
    return id < t->nparams && r32(t->params + (size_t)id * SZ_PARAM + 4) >> 31;      /* bit 20 of the next word: only the ones that are out */
}
uint32_t tdb_method_return(const Tdb *t, uint32_t m) {
    uint32_t n; const uint8_t *p = plist(t, m, &n);
    return p ? param_type(t, r32(p + 4)) : 0;
}
int32_t tdb_method_encoded(const Tdb *t, uint32_t m) { return WIDE(t) ? (int32_t)r32(method_at(t, m) + 8) : 0; }
const void *tdb_method_function(const Tdb *t, uint32_t m) {
    if (WIDE(t)) { int32_t e = tdb_method_encoded(t, m); return e && t->fnbase ? (const void *)(uintptr_t)(t->fnbase + (int64_t)e) : NULL; }
    return (const void *)(uintptr_t)r64(method_at(t, m) + 8); }

/* Open generic method: its types are named "!0", "!!0"... */
static bool is_open_generic(const Tdb *t, uint32_t m) {
    if (strchr(tdb_type_name(t, tdb_method_return(t, m)), '!')) return true;
    for (uint32_t i = 0, n = tdb_method_nparams(t, m); i < n; i++)
        if (strchr(tdb_type_name(t, tdb_method_param_type(t, m, i)), '!')) return true;
    return false;
}
/* Compares "A, B)" with the real parameters, ignoring spaces. */
static bool same_params(const Tdb *t, uint32_t m, const char *want) {
    uint32_t n = tdb_method_nparams(t, m);
    for (uint32_t i = 0; i < n; i++) {
        const char *have = t->full[tdb_method_param_type(t, m, i)];
        if (i) { while (*want == ' ') want++; if (*want++ != ',') return false; }
        for (;; have++, want++) {
            while (*want == ' ') want++;
            while (*have == ' ') have++;
            if (!*have) break;
            if (*have != *want) return false;
        }
    }
    while (*want == ' ') want++;
    return *want == ')';
}
uint32_t tdb_find_method(const Tdb *t, uint32_t ty, const char *name) {
    const char *par = strchr(name, '(');
    size_t len = par ? (size_t)(par - name) : strlen(name);
    for (int d = 0; ty && d < 256; d++, ty = tdb_type_parent(t, ty)) {
        uint32_t n, m = tdb_type_methods(t, ty, &n);
        for (uint32_t end = m + n; m < end; m++) {
            const char *s = tdb_method_name(t, m);
            if (strncmp(s, name, len) || s[len]) continue;
            if (par ? same_params(t, m, par + 1) : !is_open_generic(t, m)) return m;
        }
    }
    return 0;
}

/* ----------------------------------------------------------------- fields */
static const uint8_t *field_at(const Tdb *t, uint32_t f) { return t->fields + (size_t)(f < t->nfields ? f : 0) * SZ_FIELD; }
static const uint8_t *fimpl_at(const Tdb *t, uint32_t f) {
    uint32_t i = WIDE(t) ? (uint32_t)(r64(field_at(t, f)) >> 19) & WIDE_MASK : (uint32_t)(r64(field_at(t, f)) >> 18) & 0xFFFFF;
    return t->fimpl + (size_t)(i < t->nfimpl ? i : 0) * SZ_FIMPL;
}
const char *tdb_field_name(const Tdb *t, uint32_t f) { return str(t, r32(fimpl_at(t, f) + 8) & (WIDE(t) ? 0xFFFFFFFu : 0x3FFFFFFFu)); }
uint32_t tdb_field_declaring(const Tdb *t, uint32_t f) { return valid_type(t, (uint32_t)r64(field_at(t, f)) & TMASK(t)); }
uint32_t tdb_field_type(const Tdb *t, uint32_t f) { return valid_type(t, WIDE(t) ? (uint32_t)(r64(field_at(t, f)) >> 38) & WIDE_MASK : r32(fimpl_at(t, f) + 4) & TYPE_MASK); }
uint32_t tdb_field_flags(const Tdb *t, uint32_t f) { return WIDE(t) ? r16(fimpl_at(t, f) + 2) >> 1 : r16(fimpl_at(t, f) + 2); }
uint32_t tdb_field_offset(const Tdb *t, uint32_t f) { return WIDE(t) ? r32(fimpl_at(t, f) + 4) & 0x3FFFFFF : (uint32_t)(r64(field_at(t, f)) >> 38); }
const void *tdb_field_literal(const Tdb *t, uint32_t f) {
    const uint8_t *p = fimpl_at(t, f);
    uint32_t i = r32(p + 4) >> 18 | (r32(p + 8) >> 30) << 14;
    if (WIDE(t)) i = r32(p + 4) >> 26 | (r32(p + 8) >> 28) << 6 | (uint32_t)(r64(field_at(t, f)) >> 57 & 0x3F) << 10;
    if (i >= t->ninit) return NULL;
    int32_t off = (int32_t)r32(t->init + 4ull * i);
    return off >= 0 && off + 16ull <= t->bytesize ? t->bytes + off : NULL;      /* string constants are stored elsewhere */
}
uint32_t tdb_find_field(const Tdb *t, uint32_t ty, const char *name) {
    for (int d = 0; ty && d < 256; d++, ty = tdb_type_parent(t, ty)) {
        uint32_t n, f = tdb_type_fields(t, ty, &n);
        for (uint32_t end = f + n; f < end; f++)
            if (!strcmp(tdb_field_name(t, f), name)) return f;
    }
    return 0;
}

/* ---------------------------------------------------------------- names */
typedef struct { char *s; size_t n, cap; bool oom; } Buf;
static void put(Buf *b, const char *s) {
    size_t l = strlen(s);
    if (b->oom) return;
    if (b->n + l + 1 > b->cap) {
        size_t cap = (b->n + l + 64) * 2;
        char *s2 = realloc(b->s, cap);
        if (!s2) { b->oom = true; return; }
        b->s = s2; b->cap = cap;
    }
    memcpy(b->s + b->n, s, l + 1);
    b->n += l;
}
static void build_name(const Tdb *t, uint32_t ty, Buf *b, int depth) {
    uint32_t chain[32]; int n = 0;
    for (uint32_t o = ty; n < 32; ) {
        chain[n++] = o;
        o = tdb_type_declaring(t, o);
        bool seen = !o;
        for (int i = 0; i < n; i++) seen |= chain[i] == o;
        if (seen) break;
    }
    const char *ns = tdb_type_ns(t, chain[n - 1]);
    if (*ns) { put(b, ns); put(b, "."); }
    while (n--) { put(b, tdb_type_name(t, chain[n])); if (n) put(b, "."); }

    int32_t g = WIDE(t) ? (int32_t)((int64_t)(r64(type_at(t, ty) + 0x30) << 12) >> 38) : (int32_t)r32(type_at(t, ty) + 0x3C);
    if (g <= 0 || g + 8ull > t->bytesize || depth > 8) return;
    uint32_t head = r32(t->bytes + g), cnt = head >> (WIDE(t) ? 19 : 18);
    if ((head & TMASK(t)) == ty || !cnt || g + 4ull + 4ull * cnt > t->bytesize) return;
    put(b, "<");
    for (uint32_t i = 0; i < cnt; i++) {
        uint32_t a = r32(t->bytes + g + 4 + 4 * i) & TMASK(t);
        if (i) put(b, ",");
        if (a && a < t->ntypes) build_name(t, a, b, depth + 1);
    }
    put(b, ">");
}
static uint32_t hash_str(const char *s) {
    uint32_t h = 2166136261u;
    while (*s) h = (h ^ (uint8_t)*s++) * 16777619u;
    return h;
}
uint32_t tdb_find_type(const Tdb *t, const char *name) {
    for (uint32_t h = hash_str(name) & t->hashmask; t->hash[h]; h = (h + 1) & t->hashmask)
        if (!strcmp(t->full[t->hash[h]], name)) return t->hash[h];
    return 0;
}

const char *tdb_open(Tdb *t, const void *base, size_t avail) { return tdb_open_at(t, base, avail, (uintptr_t)base); }

/* Tables are relative on disk; also accept the absolute form the game writes at startup. */
static uint64_t rel(uint64_t p, uint64_t live) { return p >= live && p - live < (1u << 30) ? p - live : p; }

uint64_t tdb_measure(const void *h, uint64_t live) {
    const uint8_t *b = h;
    uint32_t v = r32(b + 4), n = r32(b + 0x0C);
    if (memcmp(b, "TDB", 4) || v < 69 || v > 71 || n < 1000 || n > 2000000) return 0;
    unsigned s = v >= 70 ? 0xD0 : 0xC8;
    struct { unsigned off; uint64_t size; } tab[] = {
        {0x60, (uint64_t)n * SZ_TYPE(v)}, {0x68, (uint64_t)r32(b + 0x18) * SZ_TIMPL}, {0x70, (uint64_t)r32(b + 0x10) * SZ_METHOD(v)},
        {0x78, (uint64_t)r32(b + 0x20) * SZ_MIMPL}, {0x80, (uint64_t)r32(b + 0x14) * SZ_FIELD}, {0x88, (uint64_t)r32(b + 0x1C) * SZ_FIMPL},
        {0xA8, (uint64_t)r32(b + 0x30) * SZ_PARAM}, {s, r32(b + 0x50)}, {s + 8, r32(b + 0x54)}};
    uint64_t end = 0x100;
    for (size_t i = 0; i < sizeof tab / sizeof *tab; i++) {
        uint64_t p = rel(r64(b + tab[i].off), live);
        if (p > 1u << 28 || tab[i].size > 1u << 28) return 0;
        if (p + tab[i].size > end) end = p + tab[i].size;
    }
    return end;
}

const char *tdb_open_at(Tdb *t, const void *base, size_t avail, uint64_t live) {
    const uint8_t *b = base;
    memset(t, 0, sizeof *t);
    if (avail < 0x100 || memcmp(b, "TDB", 4)) return "no TDB at that address";
    t->base = b; t->avail = avail;
    t->version = r32(b + 4);
    if (t->version < 69 || t->version > 71) return "unsupported TDB version (expected 69, 70 or 71)";
    t->ntypes = r32(b + 0x0C); t->nmethods = r32(b + 0x10); t->nfields = r32(b + 0x14);
    t->ntimpl = r32(b + 0x18); t->nfimpl = r32(b + 0x1C); t->nmimpl = r32(b + 0x20);
    t->nparams = r32(b + 0x30); t->strsize = r32(b + 0x50); t->bytesize = r32(b + 0x54);
    const uint8_t *pool = NULL;
    unsigned s = t->version >= 70 ? 0xD0 : 0xC8;
    struct { const uint8_t **out; unsigned off; uint64_t size; } tab[] = {
        {&t->types, 0x60, (uint64_t)t->ntypes * SZ_TYPE(t->version)}, {&t->timpl, 0x68, (uint64_t)t->ntimpl * SZ_TIMPL},
        {&t->methods, 0x70, (uint64_t)t->nmethods * SZ_METHOD(t->version)}, {&t->mimpl, 0x78, (uint64_t)t->nmimpl * SZ_MIMPL},
        {&t->fields, 0x80, (uint64_t)t->nfields * SZ_FIELD}, {&t->fimpl, 0x88, (uint64_t)t->nfimpl * SZ_FIMPL},
        {&t->params, 0xA8, (uint64_t)t->nparams * SZ_PARAM},
        {&pool, s, t->strsize}, {&t->bytes, s + 8, t->bytesize}};
    for (size_t i = 0; i < sizeof tab / sizeof *tab; i++) {
        uint64_t p = rel(r64(b + tab[i].off), live);
        if (p > avail || tab[i].size > avail - p || !tab[i].size) return "a TDB table is out of range";
        *tab[i].out = b + p;
    }
    t->strings = (const char *)pool;
    uint64_t ip = rel(r64(b + 0xB8), live); t->ninit = r32(b + (WIDE(t) ? 0x38 : 0x40));
    if (ip && ip < avail && 4ull * t->ninit <= avail - ip) t->init = b + ip; else t->ninit = 0;
    if (t->strings[t->strsize - 1]) return "the string table is not zero terminated";
    t->strmask = 1;
    while (t->strmask < t->strsize) t->strmask <<= 1;
    t->strmask--;

    uint32_t cap = 1;
    while (cap < t->ntypes * 2) cap <<= 1;
    t->hashmask = cap - 1;
    t->hash = calloc(cap, sizeof *t->hash);
    t->full = calloc(t->ntypes, sizeof *t->full);
    if (!t->hash || !t->full) { tdb_close(t); return "out of memory"; }
    Buf nb = {0};
    for (uint32_t i = 0; i < t->ntypes; i++) {
        nb.n = 0;
        put(&nb, "");
        if (i && !nb.oom) build_name(t, i, &nb, 0);
        t->full[i] = nb.oom ? NULL : malloc(nb.n + 1);
        if (!t->full[i]) { free(nb.s); tdb_close(t); return "out of memory for names"; }
        memcpy(t->full[i], nb.s, nb.n + 1);
        if (!nb.n) continue;
        uint32_t h = hash_str(nb.s) & t->hashmask;
        while (t->hash[h] && strcmp(t->full[t->hash[h]], nb.s)) h = (h + 1) & t->hashmask;
        if (!t->hash[h]) t->hash[h] = i;
    }
    free(nb.s);
    if (!tdb_find_type(t, "System.Object")) { tdb_close(t); return "TDB names cannot be read"; }
    return NULL;
}
void tdb_close(Tdb *t) {
    if (t->full) for (uint32_t i = 0; i < t->ntypes; i++) free(t->full[i]);
    free(t->full); free(t->hash);
    t->full = NULL; t->hash = NULL;
}
