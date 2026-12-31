/* Calls functions and reads live game objects.
 * RE4 calling convention on PS5: (context, object, args...). Structs are returned
 * through memory: (result, context, object, args...). Static methods take no object. */
#include "game.h"
#include <stdio.h>
#include <string.h>
#include "arena.h"
#include "lauxlib.h"

static const Tdb *T;
static bool dry;
static Arena *A;
static void store_object(uint64_t owner, uint64_t *p, uint64_t v);
static uint8_t *ctx;
uint32_t game_calls, game_exceptions;
void *game_context(void *c) { void *o = ctx; ctx = c; return o; }

/* Engine functions in this build of RE4 (offsets from the start of the executable). */
enum { F_CONTEXT = 0x69d4100, F_ADDREF = 0x69d4280, F_RELEASE = 0x69d46b0, F_RESOURCE = 0x6a1e1d0, F_BEGIN = 0x69fe490, F_LOCALS = 0x69ff150, F_END = 0x69fe4d0, G_VM = 0x10f1e680, G_RESMGR = 0x10f1e630, G_TYPES = 0x10f79e18 };
/* TDB 71: size of each type and method entry */
enum { SZ_T = 0x48, SZ_M = 12 };
static uint64_t q(uint64_t a);
static uint32_t pad_m[3];
static void *at(uint64_t off) { return (void *)(uintptr_t)(A->base + off); }
void *game_thread_context(void) {
    uint64_t vm = q(A->base + G_VM);
    return vm ? ((void *(*)(uint64_t, int))at(F_CONTEXT))(vm, -1) : NULL;
}
static uint64_t q(uint64_t a) { uint64_t v; memcpy(&v, (void *)(uintptr_t)a, 8); return v; }
/* Reads a number that may not be there: the console's fault handler sees that it was this instruction and goes on after it. */
__attribute__((noinline)) static bool peek(uint64_t a, uint64_t *v) {
    uint64_t x; uint32_t ok;
    __asm__ volatile("xorl %k1, %k1\n\t.globl game_peek_at, game_peek_end\n\t.hidden game_peek_at, game_peek_end\ngame_peek_at:\n\tmovq (%2), %0\n\tmovl $1, %k1\ngame_peek_end:"
                     : "=&r"(x), "=&r"(ok) : "r"(a) : "memory", "cc");
    if (ok) *v = x;
    return ok;
}
static bool sane(uint64_t a) { return a >= 0x10000 && a < 0x800000000000ull && !(a & 7); }
/* Where the game records that a function ended with an exception. */
static uint64_t *pending(void) {
    uint64_t f = sane((uintptr_t)ctx) ? q((uintptr_t)ctx + 0x50) : 0;
    return sane(f) ? (uint64_t *)(uintptr_t)(f + 0x18) : NULL;
}

/* Actual type of an object: object -> vtable -> TDB entry. 0 if it does not look like an object. */
static uint32_t type_of(uint64_t o) {
    if (!sane(o)) return 0;
    uint64_t vt, d;                                          /* an object that died may have anything in it, or be gone */
    if (!peek(o, &vt) || !sane(vt) || !peek(vt, &d)) return 0;
    d -= (uint64_t)(uintptr_t)T->types;
    return d % SZ_T == 0 && d / SZ_T < T->ntypes ? (uint32_t)(d / SZ_T) : 0;
}
static bool is_type(uint32_t ty, const char *n) { return !strcmp(T->full[ty], n); }

enum Kind { K_NONE, K_VOID, K_BOOL, K_I8, K_U8, K_I16, K_U16, K_I32, K_U32, K_I64, K_F32, K_F64, K_STR, K_OBJ, K_PTR, K_VEC2, K_VEC3, K_VEC4, K_QUAT, K_STRUCT };
static enum Kind kind_of(uint32_t ty) {
    static const struct { const char *n; enum Kind k; } tab[] = {{"System.Void", K_VOID}, {"System.Boolean", K_BOOL}, {"System.SByte", K_I8},
        {"System.Byte", K_U8}, {"System.Int16", K_I16}, {"System.UInt16", K_U16}, {"System.Char", K_U16}, {"System.Int32", K_I32}, {"System.UInt32", K_U32},
        {"System.Int64", K_I64}, {"System.UInt64", K_I64}, {"System.IntPtr", K_PTR}, {"System.UIntPtr", K_PTR}, {"System.Single", K_F32}, {"System.Double", K_F64},
        {"via.vec2", K_VEC2}, {"via.vec3", K_VEC3}, {"via.vec4", K_VEC4}, {"via.Quaternion", K_QUAT}};
    static uint8_t memo[1 << 18];
    if (!ty || ty >= T->ntypes) return K_NONE;
    if (ty < sizeof memo && memo[ty]) return memo[ty];
    enum Kind k = K_NONE;
    const char *n = T->full[ty];
    for (size_t i = 0; i < sizeof tab / sizeof *tab; i++) if (!strcmp(n, tab[i].n)) k = tab[i].k;
    if (!k) {
        size_t l = strlen(n);
        int ok = tdb_type_objkind(T, ty);
        if (l && n[l - 1] == '*') k = K_PTR;
        else if (ok == 3) k = K_STR;
        else if (is_type(tdb_type_parent(T, ty), "System.Enum")) {          /* stored as its underlying integer */
            uint32_t f = tdb_find_field(T, ty, "value__");
            k = f ? kind_of(tdb_field_type(T, f)) : K_I32;
        } else if (ok == 5) k = K_STRUCT;
        else if (ok >= 1 && ok <= 4) k = K_OBJ;
    }
    if (ty < sizeof memo) memo[ty] = (uint8_t)k;
    return k;
}

uint32_t game_type_of(uint64_t o) { return type_of(o); }
/* Large structs are returned in memory. Those up to 16 bytes go in registers, except these,
 * which have a constructor on the C++ side. Derived from the game's own wrappers; only hooks use it. */
bool game_returns_memory(uint32_t ty) {
    static const char *const M[] = {"via.Point", "via.Range", "via.RangeI", "via.Size", "via.Rect", "via.Sphere", "via.Plane", "System.Guid",
        "via.GameObjectRef", "via.GameIntentData", "via.hid.hmd.FieldOfView", "via.physics.MaterialInfo", "via.RayY", "via.os.TargetVersionInfo", "System.DateTime", "System.TimeSpan",
        "System.Nullable`1<via.Range>", "System.Nullable`1<chainsaw.CharacterMotionJackLayer>", "System.Collections.Generic.KeyValuePair`2<System.UInt32,via.Point>",
        "System.Collections.Generic.KeyValuePair`2<via.DisplayType,via.Size>"};
    enum Kind k = kind_of(ty);
    if (k != K_STRUCT) return k >= K_VEC2;
    if (tdb_type_size(T, ty) > 32) return true;              /* includes a 16 byte header */
    for (size_t i = 0; i < sizeof M / sizeof *M; i++) if (is_type(ty, M[i])) return true;
    return false;
}

/* Game text (UTF-16) to Lua text (UTF-8). */
static void push_text(lua_State *L, uint64_t s) {
    int32_t n; memcpy(&n, (void *)(uintptr_t)(s + 0x10), 4);
    if (n < 0 || n > 65536) { lua_pushnil(L); return; }
    const uint16_t *w = (const uint16_t *)(uintptr_t)(s + 0x14);
    luaL_Buffer b; luaL_buffinit(L, &b);
    for (int32_t i = 0; i < n; i++) {
        uint32_t c = w[i];
        if (c >= 0xD800 && c < 0xDC00 && i + 1 < n && (w[i + 1] & 0xFC00) == 0xDC00) c = 0x10000 + ((c - 0xD800) << 10) + (w[++i] & 0x3FF);
        if (c < 0x80) luaL_addchar(&b, (char)c);
        else if (c < 0x800) { luaL_addchar(&b, (char)(0xC0 | c >> 6)); luaL_addchar(&b, (char)(0x80 | (c & 63))); }
        else if (c < 0x10000) { luaL_addchar(&b, (char)(0xE0 | c >> 12)); luaL_addchar(&b, (char)(0x80 | (c >> 6 & 63))); luaL_addchar(&b, (char)(0x80 | (c & 63))); }
        else { luaL_addchar(&b, (char)(0xF0 | c >> 18)); luaL_addchar(&b, (char)(0x80 | (c >> 12 & 63))); luaL_addchar(&b, (char)(0x80 | (c >> 6 & 63))); luaL_addchar(&b, (char)(0x80 | (c & 63))); }
    }
    luaL_pushresult(&b);
}
static bool push_value(lua_State *L, uint32_t ty, enum Kind k, const uint8_t *p) {
    union { uint64_t u; int64_t i; double d; float f[4]; int32_t i32; uint32_t u32; int16_t i16; uint16_t u16; int8_t i8; uint8_t u8; } v = {0};
    static const uint8_t len[] = {0, 0, 1, 1, 1, 2, 2, 4, 4, 8, 4, 8, 8, 8, 8, 8, 12, 16, 16};
    if (k == K_NONE) return false;
    if (k == K_STRUCT) {                                     /* travels as a copy of its bytes */
        uint32_t n = tdb_type_size(T, ty);
        if (n <= 0x10) return false;
        recore_push_value(L, ty, p, n - 0x10); return true;
    }
    memcpy(&v, p, len[k]);
    switch (k) {
    case K_VOID: lua_pushnil(L); break;
    case K_BOOL: lua_pushboolean(L, v.u8); break;
    case K_I8: lua_pushinteger(L, v.i8); break;
    case K_U8: lua_pushinteger(L, v.u8); break;
    case K_I16: lua_pushinteger(L, v.i16); break;
    case K_U16: lua_pushinteger(L, v.u16); break;
    case K_I32: lua_pushinteger(L, v.i32); break;
    case K_U32: lua_pushinteger(L, v.u32); break;
    case K_I64: lua_pushinteger(L, v.i); break;
    case K_F32: lua_pushnumber(L, v.f[0]); break;
    case K_F64: lua_pushnumber(L, v.d); break;
    case K_PTR: if (v.u) lua_pushlightuserdata(L, (void *)(uintptr_t)v.u); else lua_pushnil(L); break;
    case K_STR: case K_OBJ: {
        uint32_t real = type_of(v.u);
        if (!v.u || !sane(v.u)) lua_pushnil(L);
        else if (real && tdb_type_objkind(T, real) == 3) push_text(L, v.u);
        else recore_push_object(L, v.u, real ? real : ty);
        break;
    }
    case K_VEC2: recore_push_vec(L, 2, v.f); break;
    case K_VEC3: recore_push_vec(L, 3, v.f); break;
    case K_VEC4: recore_push_vec(L, 4, v.f); break;
    case K_QUAT: recore_push_vec(L, 5, v.f); break;
    default: return false;
    }
    return true;
}

/* call_raw(function, 6 integers, 8 xmm, stack, count, xmm0 out) */
__attribute__((naked)) static uint64_t call_raw(const void *fn, const uint64_t *in, const double *fl, const uint64_t *st, size_t n, double *out) {
    __asm__(
        "pushq %rbp\n movq %rsp,%rbp\n pushq %rbx\n pushq %r12\n pushq %r13\n pushq %r14\n"
        "movq %rdi,%r11\n movq %rsi,%r12\n movq %r9,%r13\n"
        "movq %r8,%rax\n incq %rax\n andq $-2,%rax\n shlq $3,%rax\n subq %rax,%rsp\n"
        "xorl %eax,%eax\n"
        "1: cmpq %r8,%rax\n jae 2f\n movq (%rcx,%rax,8),%r10\n movq %r10,(%rsp,%rax,8)\n incq %rax\n jmp 1b\n"
        "2: movsd (%rdx),%xmm0\n movsd 8(%rdx),%xmm1\n movsd 16(%rdx),%xmm2\n movsd 24(%rdx),%xmm3\n"
        "movsd 32(%rdx),%xmm4\n movsd 40(%rdx),%xmm5\n movsd 48(%rdx),%xmm6\n movsd 56(%rdx),%xmm7\n"
        "movq (%r12),%rdi\n movq 8(%r12),%rsi\n movq 16(%r12),%rdx\n movq 24(%r12),%rcx\n movq 32(%r12),%r8\n movq 40(%r12),%r9\n"
        "movl $8,%eax\n callq *%r11\n movsd %xmm0,(%r13)\n"
        "leaq -32(%rbp),%rsp\n popq %r14\n popq %r13\n popq %r12\n popq %rbx\n popq %rbp\n ret");
}

/* Simple integer call. 0 if it was not possible or the game raised an exception. */
static uint64_t simple(uint32_t m, uint64_t obj, uint64_t a) {
    const void *fn = m ? tdb_method_function(T, m) : NULL;
    uint64_t *ex = pending(), in[6] = {0}; double fl[8] = {0}, x; int n = 0;
    if (!fn || !ex || *ex) return 0;
    in[n++] = (uint64_t)(uintptr_t)ctx;
    if (!(tdb_method_flags(T, m) & TDB_STATIC)) in[n++] = obj;
    in[n] = a;
    game_calls++;
    uint64_t r = call_raw(fn, in, fl, NULL, 0, &x);
    if (*ex) { *ex = 0; game_exceptions++; return 0; }
    return r;
}
/* Object.GetType only looks at object -> vtable -> type: an object with just that is enough. */
static uint64_t runtime_type(void *c, uint32_t ty) {
    (void)c;
    uint64_t vt[1] = {(uint64_t)(uintptr_t)T->types + ty * (uint64_t)SZ_T}, fake[2] = {(uint64_t)(uintptr_t)vt, 0};
    uint64_t r = simple(tdb_find_method(T, tdb_find_type(T, "System.Object"), "GetType()"), (uint64_t)(uintptr_t)fake, 0);
    return type_of(r) ? r : 0;
}
/* The game creates a string of the requested length, then its contents are filled in. */
static uint64_t new_string(void *c, const char *s, size_t n) {
    (void)c;
    uint32_t st = tdb_find_type(T, "System.String");
    static uint16_t w[8192]; size_t k = 0;
    for (size_t i = 0; i < n && k < 8190; ) {                /* UTF-8 a UTF-16 */
        uint32_t ch = (uint8_t)s[i++]; int more = ch >= 0xF0 ? 3 : ch >= 0xE0 ? 2 : ch >= 0xC0 ? 1 : 0;
        ch &= more == 3 ? 7 : more == 2 ? 15 : more == 1 ? 31 : 127;
        while (more-- && i < n) ch = ch << 6 | ((uint8_t)s[i++] & 63);
        if (ch < 0x10000) w[k++] = (uint16_t)ch; else { ch -= 0x10000; w[k++] = (uint16_t)(0xD800 + (ch >> 10)); w[k++] = (uint16_t)(0xDC00 + (ch & 0x3FF)); }
    }
    uint64_t one = simple(tdb_find_method(T, tdb_find_type(T, "System.Char"), "ToString(System.Char)"), 0, ' '), r;
    if (type_of(one) != st) return 0;
    if (!k) r = simple(tdb_find_method(T, st, "Substring(System.Int32)"), one, 1);
    else r = simple(tdb_find_method(T, st, "PadLeft(System.Int32)"), one, k < 2 ? 2 : k);
    if (type_of(r) != st) return 0;
    int32_t len; memcpy(&len, (void *)(uintptr_t)(r + 0x10), 4);
    if (!k) return len ? 0 : r;
    if (len != (int32_t)(k < 2 ? 2 : k)) return 0;
    memcpy((void *)(uintptr_t)(r + 0x14), w, k * 2);
    if (k < 2) { memset((void *)(uintptr_t)(r + 0x14 + k * 2), 0, 2); len = (int32_t)k; memcpy((void *)(uintptr_t)(r + 0x10), &len, 4); }
    return r;
}
/* A dry run only calls functions whose name suggests a query. */
static bool looks_readonly(const char *n) {
    static const char *const ok[] = {"get", "Get", "is", "Is", "has", "Has", "find", "Find", "op_", "Contains", "contains", "ToString", "calc", "Calc", "Count", "Equals"};
    for (size_t i = 0; i < sizeof ok / sizeof *ok; i++) if (!strncmp(n, ok[i], strlen(ok[i]))) return true;
    return false;
}
static bool array(void *c, lua_State *L, uint64_t a, int64_t i) {
    (void)c;
    uint32_t ty = type_of(a); int32_t n;
    if (!ty || tdb_type_objkind(T, ty) != 2) return false;
    memcpy(&n, (void *)(uintptr_t)(a + 0x1C), 4);
    if (n < 0) return false;
    if (i < 0) { lua_pushinteger(L, n); return true; }
    if (i >= n) return false;
    uint64_t d = q(a + 0x10) - (uint64_t)(uintptr_t)T->types;            /* element type */
    uint32_t et = d % SZ_T == 0 && d / SZ_T < T->ntypes ? (uint32_t)(d / SZ_T) : 0;
    if (!et) return false;
    enum Kind k = kind_of(et);
    size_t w = tdb_type_objkind(T, et) == 5 && k != K_PTR ? tdb_type_size(T, et) - 0x10 : 8;
    if (!w || w > 4096) return false;
    return push_value(L, et, k, (const uint8_t *)(uintptr_t)(a + 0x20 + (uint64_t)i * w));
}

/* Calls go through the game's own wrapper, as the engine does with its scripts: it knows which
 * register each argument goes in and how the result comes back. Only this record is filled in here. */
typedef struct {
    uint64_t pad0[2]; uint64_t method; uint64_t pad1[3]; const uint64_t *in; uint64_t out, self, pad2[7];
} Call;
_Static_assert(offsetof(Call, method) == 0x10 && offsetof(Call, in) == 0x30 && offsetof(Call, out) == 0x38 && offsetof(Call, self) == 0x40, "Call");
enum { G_WRAPPERS = 0xc7d48f0, N_WRAPPERS = 10839 };
static bool invoke(void *c, lua_State *L, uint32_t m, uint64_t obj, int first, int nargs) {
    (void)c;
    uint64_t in[13] = {0}, *ex = pending();
    __attribute__((aligned(16))) uint8_t ret[256] = {0}, tmp[8][16];
    size_t nt = 0;
    if (!tdb_method_function(T, m) || !ex) return false;
    if (*ex) return false;                                   /* an unhandled game exception was already pending: stay out of it */
    bool stat = tdb_method_flags(T, m) & TDB_STATIC;
    uint32_t decl = tdb_method_declaring(T, m);
    if (!stat && (!sane(obj) || (tdb_type_objkind(T, decl) != 5 && !type_of(obj)))) return luaL_error(L, "%s: the object does not exist", tdb_method_name(T, m));
    if (dry && !looks_readonly(tdb_method_name(T, m))) {
        char k[300]; snprintf(k, sizeof k, "%s:%s", T->full[decl], tdb_method_name(T, m));
        recore_count(L, "writes skipped (dry run)", k);
        lua_pushnil(L); return true;
    }
    uint32_t np = tdb_method_nparams(T, m), rt = tdb_method_return(T, m), id = tdb_method_invoke_id(T, m);
    if ((uint32_t)(nargs < 0 ? 0 : nargs) < np) return luaL_error(L, "%s: missing arguments", tdb_method_name(T, m));
    enum Kind rk = kind_of(rt);
    if (rk == K_NONE || np > 12 || !id || id >= N_WRAPPERS) return false;
    bool mem = rk >= K_VEC2;
    if (mem && tdb_type_size(T, rt) > sizeof ret) return false;
    uint64_t wrap = q(A->base + G_WRAPPERS + 8ull * id);
    if (wrap < A->base || wrap - A->base > 0xadd0000) return false;
    for (uint32_t i = 0; i < np; i++) {
        int a = first + (int)i;
        double d; const float *v;
        switch (kind_of(tdb_method_param_type(T, m, i))) {
        case K_F32: case K_F64: d = luaL_checknumber(L, a); memcpy(&in[i], &d, 8); break;     /* the wrapper narrows it */
        case K_VEC2: case K_VEC3: case K_VEC4: case K_QUAT:
            if (!(v = recore_to_vec(L, a)) || nt == 8) return false;
            memcpy(tmp[nt], v, 16); in[i] = (uint64_t)(uintptr_t)tmp[nt++];
            break;
        case K_STR:
            if (lua_type(L, a) == LUA_TSTRING) {
                size_t n; const char *p = lua_tolstring(L, a, &n);
                if (!(in[i] = new_string(NULL, p, n))) return false;
                break;
            }
            in[i] = recore_to_addr(L, a); break;
        case K_STRUCT: if (!sane(in[i] = recore_to_addr(L, a))) return false; break;
        case K_BOOL: case K_I8: case K_U8: case K_I16: case K_U16: case K_I32: case K_U32: case K_I64: case K_OBJ: case K_PTR:
            in[i] = recore_to_addr(L, a); break;
        default: return false;
        }
    }
    Call f; memset(&f, 0, sizeof f);
    f.method = (uintptr_t)T->methods + (uint64_t)SZ_M * m; f.in = in; f.self = stat ? 0 : obj;
    f.out = mem ? (uint64_t)(uintptr_t)ret : 0;
    game_calls++; A->last_call = m;
    ((void (*)(Call *, void *))(uintptr_t)wrap)(&f, ctx);
    A->last_call = 0;
    if (*ex) {
        uint32_t t = type_of(*ex);
        *ex = 0; game_exceptions++;
        return luaL_error(L, "%s.%s: the game raised an exception (%s)", T->full[tdb_method_declaring(T, m)], tdb_method_name(T, m), t ? T->full[t] : "?");
    }
    for (uint32_t i = 0, k = 0; i < np; i++) {                /* a vector passed by reference comes back changed */
        enum Kind pk = kind_of(tdb_method_param_type(T, m, i));
        if (pk < K_VEC2 || pk > K_QUAT) continue;
        if (tdb_method_param_byref(T, m, i)) memcpy((void *)(uintptr_t)recore_to_vec(L, first + (int)i), tmp[k], pk == K_VEC2 ? 8 : pk == K_VEC3 ? 12 : 16);
        k++;
    }
    /* The Create button never reaches games: the touchpad acts as Back. */
    if (m == pad_m[0] || m == pad_m[1] || m == pad_m[2]) f.out |= (f.out & 0x10000) >> 2;
    if (rk == K_F32) { double d; float x; memcpy(&d, &f.out, 8); x = (float)d; memcpy(ret, &x, 4); }   /* comes back as a double */
    else if (!mem) memcpy(ret, &f.out, 8);
    return push_value(L, rt, rk, ret);
}

/* Address of a field: object + start of its class' fields + offset. */
static uint8_t *field_at(uint32_t f, uint64_t obj) {
    if (tdb_field_flags(T, f) & TDB_STATIC || !sane(obj)) return NULL;
    uint64_t vt = (uintptr_t)tdb_type_vt(T, tdb_field_declaring(T, f));
    if (!sane(vt)) return NULL;
    int32_t base; memcpy(&base, (void *)(uintptr_t)(vt - 8), 4);
    if (base < 0x10 || base > 0x1000000) return NULL;
    return (uint8_t *)(uintptr_t)obj + base + tdb_field_offset(T, f);
}
static bool get_field(void *c, lua_State *L, uint32_t f, uint64_t obj) {
    (void)c;
    uint32_t ty = tdb_field_type(T, f), fl = tdb_field_flags(T, f);
    if ((fl & TDB_STATIC) && (fl & 0x40)) {                  /* constant: its value is in the TDB */
        const void *d = tdb_field_literal(T, f);
        return d && push_value(L, ty, kind_of(ty), d);
    }
    if (fl & TDB_STATIC) {                                   /* static <X>k__BackingField: answered by its get_X */
        const char *n = tdb_field_name(T, f), *e = strstr(n, ">k__BackingField"); char g[128];
        if (*n != '<' || !e || e - n > 100) return false;
        strcpy(g, "get_"); memcpy(g + 4, n + 1, (size_t)(e - n - 1)); g[4 + (e - n - 1)] = 0;
        uint32_t m = tdb_find_method(T, tdb_field_declaring(T, f), g);
        return m && tdb_method_flags(T, m) & TDB_STATIC && !tdb_method_nparams(T, m) && invoke(c, L, m, 0, 1, 0);
    }
    uint8_t *p = field_at(f, obj);
    return p && push_value(L, ty, kind_of(ty), p);
}
/* owner: the object containing the field, or 0 for a detached value (no objects stored there). */
static bool store(lua_State *L, uint32_t ty, uint8_t *p, uint64_t owner, int i) {
    float fl; double d; uint64_t v; const float *w;
    enum Kind k = kind_of(ty);
    switch (k) {
    case K_BOOL: *p = (uint8_t)lua_toboolean(L, i); return true;
    case K_I8: case K_U8: v = (uint64_t)luaL_checkinteger(L, i); memcpy(p, &v, 1); return true;
    case K_I16: case K_U16: v = (uint64_t)luaL_checkinteger(L, i); memcpy(p, &v, 2); return true;
    case K_I32: case K_U32: v = (uint64_t)luaL_checkinteger(L, i); memcpy(p, &v, 4); return true;
    case K_I64: v = (uint64_t)luaL_checkinteger(L, i); memcpy(p, &v, 8); return true;
    case K_F32: fl = (float)luaL_checknumber(L, i); memcpy(p, &fl, 4); return true;
    case K_F64: d = luaL_checknumber(L, i); memcpy(p, &d, 8); return true;
    case K_VEC2: case K_VEC3: case K_VEC4: case K_QUAT:
        if (!(w = recore_to_vec(L, i))) return false;
        memcpy(p, w, k == K_VEC2 ? 8 : k == K_VEC3 ? 12 : 16); return true;
    case K_OBJ: case K_STR:
        v = lua_type(L, i) == LUA_TSTRING ? new_string(NULL, lua_tostring(L, i), lua_rawlen(L, i)) : recore_to_addr(L, i);
        if (!owner || (v && !type_of(v))) return false;
        store_object(owner, (uint64_t *)(void *)p, v); return true;
    case K_PTR: v = recore_to_addr(L, i); memcpy(p, &v, 8); return true;
    case K_STRUCT: {                                         /* only a copy of the same type */
        size_t n; const void *d = recore_to_value(L, i, ty, &n);
        uint32_t z = tdb_type_size(T, ty);
        if (!d || z <= 16 || n < z - 16) return false;
        memcpy(p, d, z - 16); return true;
    }
    default: return false;
    }
}
static bool set_field(void *c, lua_State *L, uint32_t f, uint64_t obj, int i) {
    (void)c; uint8_t *p = field_at(f, obj);
    return p && store(L, tdb_field_type(T, f), p, obj, i);
}
static bool get_raw(void *c, lua_State *L, uint32_t ty, const void *p) { (void)c; return push_value(L, ty, kind_of(ty), p); }
static bool set_raw(void *c, lua_State *L, uint32_t ty, void *p, int i) { (void)c; return store(L, ty, p, 0, i); }
static uint32_t object_type(void *c, uint64_t a) { (void)c; return type_of(a); }
static bool readable(void *c, uint64_t a, size_t n) {
    (void)c; uint64_t v;
    return a >= 0x10000 && a < 0x800000000000ull && peek(a & ~7ull, &v) && peek((a + (n ? n - 1 : 0)) & ~7ull, &v);
}
/* The engine wraps every script step this way: without it, whatever is created is never cleaned up. */
void game_frame_enter(void *c) {
    int32_t *refs = (int32_t *)(void *)((uint8_t *)c + 0x78);
    if (!refs[0]) ((void (*)(void *))at(F_BEGIN))(c);
    refs[0]++; refs[1]++;
}
void game_frame_leave(void *c) {
    int32_t *refs = (int32_t *)(void *)((uint8_t *)c + 0x78); uint16_t *heap; uint32_t locals;
    uint64_t *ex = pending();
    if (ex) *ex = 0;
    memcpy(&heap, (uint8_t *)c + 0x60, 8); memcpy(&locals, (uint8_t *)c + 0x98, 4);
    if (!--refs[1] && (locals > 1 || heap[9] > heap[8])) ((void (*)(void *))at(F_LOCALS))(c);
    if (!--refs[0]) { ((void (*)(void *))at(F_LOCALS))(c); ((void (*)(void *))at(F_END))(c); }
}
/* ---- object lifetime: counter at +8; negative or zero = local, still owned by a single function */
static uint64_t dead[8192]; static uint32_t ndead;
static int32_t refs(uint64_t o) { return __atomic_load_n((int32_t *)(uintptr_t)(o + 8), __ATOMIC_RELAXED); }
static bool retain(void *c, uint64_t o, bool force) {
    (void)c;
    if (!type_of(o) || (!force && refs(o) <= 0)) return false;
    ((void (*)(uint64_t))at(F_ADDREF))(o);
    return true;
}
/* Releasing may destroy the object: deferred to a quiet point of the main thread. */
static void release(void *c, uint64_t o) { (void)c; if (ndead < sizeof dead / sizeof *dead) dead[ndead++] = o; else A->filtered++; }
void game_drain(void) {
    uint32_t n = ndead; static uint64_t now[8192];
    memcpy(now, dead, n * 8); ndead = 0;
    for (uint32_t i = 0; i < n; i++) if (type_of(now[i]) && refs(now[i]) > 0) ((void (*)(uint64_t))at(F_RELEASE))(now[i]);
}
/* Store an object in a field, exactly as the game's setters do. */
static void store_object(uint64_t owner, uint64_t *p, uint64_t v) {
    if (refs(owner) < 0) { *p = v; return; }
    if (*p == v) return;
    if (v) ((void (*)(uint64_t))at(F_ADDREF))(v);
    uint64_t old = __atomic_exchange_n(p, v, __ATOMIC_SEQ_CST);
    if (old) ((void (*)(uint64_t))at(F_RELEASE))(old);
}
static uint64_t new_instance(void *c, uint32_t ty) {
    uint64_t t = runtime_type(c, ty);
    uint64_t o = t ? simple(tdb_find_method(T, tdb_find_type(T, "System.Activator"), "CreateInstance(System.Type)"), 0, t) : 0;
    return type_of(o) ? o : 0;
}
/* Resource types are not in the TDB: the engine keeps them in its own list {pointer, count}. */
static uint64_t engine_type(const char *name) {
    uint64_t list = q(A->base + G_TYPES); uint32_t n; memcpy(&n, (void *)(uintptr_t)(A->base + G_TYPES + 8), 4);
    if (!sane(list) || n > 200000) return 0;
    for (uint32_t i = 0; i < n; i++) {
        uint64_t t = q(list + i * 8ull), s = sane(t) ? q(t + 0x20) : 0;
        if (s >= A->base + 0xadd0000 && s < A->base + 0xc0c8000 && !strcmp((const char *)(uintptr_t)s, name)) return t;
    }
    return 0;
}
static uint64_t resource(void *c, const char *type, const char *path) {
    (void)c;
    uint16_t w[512]; size_t n = strlen(path);
    uint64_t info = engine_type(type), mgr = q(A->base + G_RESMGR);
    if (n > 510 || !sane(info) || !sane(mgr)) return 0;
    for (size_t i = 0; i <= n; i++) w[i] = (uint8_t)path[i];
    return ((uint64_t (*)(uint64_t, uint64_t, const uint16_t *))at(F_RESOURCE))(mgr, info, w);
}
static uint64_t holder(void *c, uint64_t res, uint32_t ty) {
    if (!tdb_is_a(T, ty, tdb_find_type(T, "via.ResourceHolder"))) return 0;
    uint64_t o = new_instance(c, ty);
    if (!o) return 0;
    __atomic_fetch_add((int32_t *)(uintptr_t)(res + 0x28), 1, __ATOMIC_SEQ_CST);     /* the game does this inline, there is no function for it */
    memcpy((void *)(uintptr_t)(o + 0x10), &res, 8);
    return o;
}
/* Where the sounds of a listener come out. The engine has eight listeners with a place for each one, which it fills in from
 * its configuration when it starts: user (4: nobody), kind (5: the speaker of the controller of that user) and settings. The ones
 * that the game does not use are there too, so one of them can be filled in the same way. Only the thread of the sounds knows
 * if the controller accepts it; from then on the engine takes care of it by itself when that user comes and goes. */
enum { F_OUTPUT = 0x7e45680, G_SOUND = 0x10f1e4d8, OUT_AT = 0xdc0, OUT_SIZE = 0x30, OUT_PAD = 5 };
bool game_sound_output(uint32_t n, uint32_t user, uint32_t set) {
    uint64_t d, mask, given, number;
    if (dry || n < 3 || n > 7 || user == 4 || user > 15 || !peek(A->base + G_SOUND, &d) || !sane(d)) return false;
    uint64_t r = d + OUT_AT + n * OUT_SIZE;
    if (!peek(r + 8, &mask) || !peek(r + 0x18, &given) || !peek(r + 0x20, &number)) return false;
    uint32_t kind, is = (uint32_t)given;
    memcpy(&kind, (const void *)(uintptr_t)(r + 0x14), 4);
    if (mask >> 32 != 1u << n || number || (is != 0xffffffff && (is || kind))) return false;       /* not what it should be, or taken */
    uint32_t v[3] = {user, OUT_PAD, set};
    memcpy((void *)(uintptr_t)(r + 0x10), v, sizeof v);
    ((void (*)(uint64_t, uint32_t))at(F_OUTPUT))(r, n);
    return true;
}
/* Game managers are requested through their own get_Instance. */
static uint64_t singleton(void *c, const char *type, bool native) {
    (void)c;
    uint64_t *ex = pending();
    uint32_t ty = tdb_find_type(T, type), m = ty && !native ? tdb_find_method(T, ty, "get_Instance") : 0;
    /* via.* ones are static: the mod only needs a non-nil value to hand back. */
    static uint64_t token[2];
    if (native) return ty ? (uint64_t)(uintptr_t)token : 0;
    const void *fn = m ? tdb_method_function(T, m) : NULL;
    if (!fn || !ex || *ex || !(tdb_method_flags(T, m) & TDB_STATIC) || tdb_method_nparams(T, m)) return 0;
    uint64_t in[6] = {(uint64_t)(uintptr_t)ctx};
    double fl[8] = {0}, x;
    game_calls++;
    uint64_t r = call_raw(fn, in, fl, NULL, 0, &x);
    if (*ex) { *ex = 0; game_exceptions++; return 0; }
    return type_of(r) ? r : 0;
}
void game_backend(ReBackend *b, const Tdb *t, void *arena) {
    T = t; A = arena;
    b->retain = retain; b->release = release;
    static const char *const pads[] = {"get_Button", "get_ButtonDown", "get_ButtonUp"};
    for (int i = 0; i < 3; i++) pad_m[i] = tdb_find_method(T, tdb_find_type(T, "via.hid.GamePadDevice"), pads[i]);
    b->new_instance = new_instance; b->resource = resource; b->holder = holder;
    dry = b->dry;
    b->runtime_type = runtime_type; b->new_string = new_string; b->array = array;
    b->invoke = invoke; b->get_field = get_field; b->singleton = singleton;
    b->set_field = set_field; b->get_raw = get_raw; b->set_raw = set_raw; b->object_type = object_type; b->readable = readable;
}
