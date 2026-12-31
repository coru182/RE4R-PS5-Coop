/* Hooks driven from Lua, with REFramework semantics: pre receives the arguments and may change
 * them or skip the function; post receives the result and may change it.
 * The payload patches the game's code; this side only files the request. */
#include "hook.h"
#include <setjmp.h>
#include <stdlib.h>
#include <string.h>
#include "game.h"
#include "lauxlib.h"

static Arena *A;
static const Tdb *T;
static ReCore *core;
static HookSlot *slots;
static uint8_t *stack_top;
static volatile uint64_t owner;
static int depth;
extern jmp_buf *rt_out;

/* What the common entry stub saves, in this exact order. */
typedef struct {
    uint64_t in[6]; HookSlot *slot; uint64_t rax;
    __attribute__((aligned(16))) uint8_t xmm[8][16];     /* 0x40 */
    uint64_t *st, r_rax, r_rdx, pad;                     /* 0xC0 */
    __attribute__((aligned(16))) uint8_t r_xmm[2][16];   /* 0xE0 */
    int64_t ref; uint64_t skip, pad2[2];                 /* 0x100 */
} Frame;
_Static_assert(offsetof(Frame, xmm) == 0x40 && offsetof(Frame, st) == 0xC0 && offsetof(Frame, r_xmm) == 0xE0 && offsetof(Frame, ref) == 0x100 && sizeof(Frame) == 0x120, "Frame");

static uint64_t self(void) { uint64_t v; __asm__("movq %%fs:0, %0" : "=r"(v)); return v; }
static uint64_t known[32], last;                         /* threads of the game seen so far; only touched by whoever is using Lua */
static uint32_t nknown, crossed;
static bool enter(uint64_t patience) {
    uint64_t me = self(), t0 = __builtin_ia32_rdtsc(), z = 0;
    bool waited = false;
    if (__atomic_load_n(&owner, __ATOMIC_ACQUIRE) == me) { depth++; return true; }
    while (!__atomic_compare_exchange_n(&owner, &z, me, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED)) {
        z = 0; waited = true;
        __builtin_ia32_pause();
        if (__builtin_ia32_rdtsc() - t0 > patience) { __atomic_add_fetch(&A->missed, 1, __ATOMIC_RELAXED); return false; }
    }
    depth = 1; crossed += waited;
    if (me != last) {
        uint32_t i = 0;
        while (i < nknown && known[i] != me) i++;
        if (i == nknown && nknown < 32) known[nknown++] = me;
        last = me;
    }
    return true;
}
bool lua_enter(void) { return enter(30000000); }         /* ~20 ms */
/* How many threads of the game run hooks, and how often two of them wanted to at the same moment. */
void hooks_threads(uint32_t *threads, uint32_t *met) { *threads = nknown; *met = crossed; }
void lua_leave(void) { if (!--depth) __atomic_store_n(&owner, 0, __ATOMIC_RELEASE); }

static bool is_float(uint32_t ty) { const char *n = T->full[ty]; return !strcmp(n, "System.Single") || !strcmp(n, "System.Double"); }
/* Where each argument lives, in the order the script sees them: [result], context, object, params. */
static int layout(Frame *f, uint8_t **at, int max) {
    uint32_t m = f->slot->method[0], np = tdb_method_nparams(T, m), ni = 0, nf = 0, ns = 0;
    int n = 0;
    uint32_t lead = 1 + !(tdb_method_flags(T, m) & TDB_STATIC) + game_returns_memory(tdb_method_return(T, m));
    for (uint32_t i = 0; i < lead + np && n < max; i++) {
        bool fl = i >= lead && is_float(tdb_method_param_type(T, m, i - lead)) && !tdb_method_param_byref(T, m, i - lead);
        if (fl && nf < 8) at[n++] = f->xmm[nf++];
        else if (!fl && ni < 6) at[n++] = (uint8_t *)&f->in[ni++];
        else at[n++] = (uint8_t *)&f->st[ns++];
    }
    return n;
}
/* Address shared between classes: only relevant when the object is of the requested class. */
static bool wanted(const Frame *f, uint32_t k) {
    const HookSlot *s = f->slot; uint32_t m = s->method[k];
    if (s->shared < 2) return true;
    if (tdb_method_flags(T, m) & TDB_STATIC) return true;
    uint32_t ty = game_type_of(f->in[game_returns_memory(tdb_method_return(T, m)) ? 2 : 1]);
    return ty && tdb_is_a(T, ty, tdb_method_declaring(T, m));
}
static bool push_fn(lua_State *L, uint32_t id, const char *which) {      /* pushes the function, or nothing */
    lua_getfield(L, LUA_REGISTRYINDEX, "recore.hooks");
    lua_rawgeti(L, -1, id);
    if (lua_istable(L, -1)) lua_getfield(L, -1, which); else lua_pushnil(L);
    lua_replace(L, -3); lua_pop(L, 1);
    if (lua_isfunction(L, -1)) return true;
    lua_pop(L, 1); return false;
}
static void set_storage(lua_State *L, int64_t ref) { if (ref) lua_rawgeti(L, LUA_REGISTRYINDEX, (int)ref); else lua_pushnil(L); lua_setfield(L, LUA_REGISTRYINDEX, "recore.storage"); }

static void body(Frame *f, bool post) {
    lua_State *L = recore_lua(core);
    HookSlot *s = f->slot;
    int top = lua_gettop(L);
    if (!lua_checkstack(L, 40)) return;
    void *old_ctx = game_context(NULL); uint32_t old_hook = A->last_hook;
    A->last_hook = s->method[0];
    game_context((void *)(uintptr_t)f->in[game_returns_memory(tdb_method_return(T, s->method[0])) ? 1 : 0]);
    lua_getfield(L, LUA_REGISTRYINDEX, "recore.storage");               /* in case this is a hook inside another */
    int saved = lua_gettop(L);
    if (!post) {
        lua_newtable(L); f->ref = luaL_ref(L, LUA_REGISTRYINDEX);
        set_storage(L, f->ref);
        uint8_t *at[24]; int n = layout(f, at, 24);
        lua_createtable(L, n, 0);
        int args = lua_gettop(L);
        for (int i = 0; i < n; i++) { void *v; memcpy(&v, at[i], 8); lua_pushlightuserdata(L, v); lua_rawseti(L, args, i + 1); }
        for (uint32_t k = 0; k < s->n; k++) {
            if (!wanted(f, k) || !push_fn(L, s->ids[k], "pre")) continue;
            lua_pushvalue(L, args);
            if (lua_pcall(L, 1, 1, 0)) recore_fail(core, lua_tostring(L, -1));
            else if (lua_isinteger(L, -1) && lua_tointeger(L, -1) == 1) f->skip = 1;
            lua_pop(L, 1);
        }
        for (int i = 0; i < n; i++) {                                    /* whatever the script changed */
            lua_rawgeti(L, args, i + 1);
            if (!lua_isnil(L, -1)) { uint64_t v = recore_to_addr(L, -1); memcpy(at[i], &v, 8); }
            lua_pop(L, 1);
        }
        /* On PC, REFramework leaves an address in rax when a call is skipped, so a yes/no function ends up
         * answering "yes", and the mod relies on it (when picking up items, for instance). */
        if (f->skip && !strcmp(T->full[tdb_method_return(T, s->method[0])], "System.Boolean")) f->r_rax = 1;
    } else {
        set_storage(L, f->ref);
        uint8_t *r = is_float(tdb_method_return(T, s->method[0])) ? f->r_xmm[0] : (uint8_t *)&f->r_rax;
        for (uint32_t k = 0; k < s->n; k++) {
            if (!wanted(f, k) || !push_fn(L, s->ids[k], "post")) continue;
            void *v; memcpy(&v, r, 8);
            lua_pushlightuserdata(L, v);
            if (lua_pcall(L, 1, 1, 0)) recore_fail(core, lua_tostring(L, -1));
            else if (!lua_isnil(L, -1)) { uint64_t x = recore_to_addr(L, -1); memcpy(r, &x, 8); }
            lua_pop(L, 1);
        }
        luaL_unref(L, LUA_REGISTRYINDEX, (int)f->ref);
    }
    lua_pushvalue(L, saved); lua_setfield(L, LUA_REGISTRYINDEX, "recore.storage");
    lua_settop(L, top);
    game_context(old_ctx); A->last_hook = old_hook;
}
static void guarded(Frame *f, bool post) {
    jmp_buf here, *prev = rt_out;
    rt_out = &here;
    if (!setjmp(here)) body(f, post); else A->state = S_FAIL;
    rt_out = prev;
}
__attribute__((naked)) static void on_stack(Frame *f, uint64_t post, void *top, void (*fn)(Frame *, bool)) {
    __asm__("pushq %rbp\n movq %rsp,%rbp\n movq %rdx,%rsp\n callq *%rcx\n movq %rbp,%rsp\n popq %rbp\n ret");
}
static uint64_t spent[MAX_HOOKS];                        /* only touched by whoever is using Lua */
static bool run(Frame *f, bool post) {                   /* the second half may have to put something back: it waits much longer before giving up */
    if (A->state != S_RUN || !enter(post ? 600000000 : 30000000)) return false;
    uint64_t t0 = __builtin_ia32_rdtsc();
    if (depth > 1) guarded(f, post); else on_stack(f, post, stack_top, guarded);
    spent[f->slot - slots] += __builtin_ia32_rdtsc() - t0;
    lua_leave();
    return true;
}
void hooks_spent(double unit, double *all, char *most, size_t size) {
    uint64_t sum = 0; size_t at = 0; most[0] = 0;
    for (uint32_t i = 0; i < A->hooks; i++) sum += spent[i];
    *all = (double)sum * unit;
    for (int k = 0; k < 4; k++) {
        uint32_t b = 0;
        for (uint32_t i = 1; i < A->hooks; i++) if (spent[i] > spent[b]) b = i;
        if (!spent[b]) break;
        const char *type = T->full[tdb_method_declaring(T, slots[b].method[0])], *dot = strrchr(type, '.');
        int n = snprintf(most + at, size - at, "%s%s.%s %.2f", k ? ", " : "", dot ? dot + 1 : type, tdb_method_name(T, slots[b].method[0]), (double)spent[b] * unit);
        if (n < 0 || (size_t)n >= size - at) break;
        at += (size_t)n; spent[b] = 0;
    }
    memset(spent, 0, sizeof spent);
}
/* 0 = go straight to the original, 1 = call it and then post, 2 = skip it */
__attribute__((used)) static uint32_t hook_enter(Frame *f) {
    f->ref = 0; f->skip = 0; f->r_rax = f->r_rdx = 0; memset(f->r_xmm, 0, sizeof f->r_xmm);
    __atomic_add_fetch(&f->slot->calls, 1, __ATOMIC_RELAXED);
    if (f->slot->shared > 1) {
        bool any = false;
        for (uint32_t k = 0; k < f->slot->n; k++) any |= wanted(f, k);
        if (!any) return 0;
    }
    if (!run(f, false)) return 0;
    return f->skip ? 2 : 1;
}
__attribute__((used)) static void hook_leave(Frame *f) { run(f, true); }

/* r11 = hook slot. The original is called with a copy of the stack arguments. */
__attribute__((naked)) static void entry(void) {
    __asm__(
        "pushq %rbp\n movq %rsp,%rbp\n subq $0x120,%rsp\n"
        "movq %rdi,(%rsp)\n movq %rsi,8(%rsp)\n movq %rdx,16(%rsp)\n movq %rcx,24(%rsp)\n movq %r8,32(%rsp)\n movq %r9,40(%rsp)\n movq %r11,48(%rsp)\n movq %rax,56(%rsp)\n"
        "movaps %xmm0,0x40(%rsp)\n movaps %xmm1,0x50(%rsp)\n movaps %xmm2,0x60(%rsp)\n movaps %xmm3,0x70(%rsp)\n movaps %xmm4,0x80(%rsp)\n movaps %xmm5,0x90(%rsp)\n movaps %xmm6,0xA0(%rsp)\n movaps %xmm7,0xB0(%rsp)\n"
        "leaq 16(%rbp),%rax\n movq %rax,0xC0(%rsp)\n cld\n"
        "movq %rsp,%rdi\n callq hook_enter\n"
        "cmpl $2,%eax\n je 3f\n movl %eax,%r10d\n testl %eax,%eax\n jz 2f\n"
        "subq $128,%rsp\n xorl %ecx,%ecx\n"
        "1: movq 16(%rbp,%rcx,8),%rax\n movq %rax,(%rsp,%rcx,8)\n incl %ecx\n cmpl $16,%ecx\n jb 1b\n"
        "2: leaq -0x120(%rbp),%rax\n"
        "movaps 0x40(%rax),%xmm0\n movaps 0x50(%rax),%xmm1\n movaps 0x60(%rax),%xmm2\n movaps 0x70(%rax),%xmm3\n movaps 0x80(%rax),%xmm4\n movaps 0x90(%rax),%xmm5\n movaps 0xA0(%rax),%xmm6\n movaps 0xB0(%rax),%xmm7\n"
        "movq (%rax),%rdi\n movq 8(%rax),%rsi\n movq 16(%rax),%rdx\n movq 24(%rax),%rcx\n movq 32(%rax),%r8\n movq 40(%rax),%r9\n"
        "movq 48(%rax),%r11\n movq 8(%r11),%r11\n movq 56(%rax),%rax\n"
        "testl %r10d,%r10d\n jnz 4f\n movq %rbp,%rsp\n popq %rbp\n jmpq *%r11\n"
        "4: callq *%r11\n leaq -0x120(%rbp),%rdi\n movq %rax,0xC8(%rdi)\n movq %rdx,0xD0(%rdi)\n movaps %xmm0,0xE0(%rdi)\n movaps %xmm1,0xF0(%rdi)\n movq %rdi,%rsp\n"
        "3: movq %rsp,%rdi\n callq hook_leave\n"
        "movq 0xC8(%rsp),%rax\n movq 0xD0(%rsp),%rdx\n movaps 0xE0(%rsp),%xmm0\n movaps 0xF0(%rsp),%xmm1\n movq %rbp,%rsp\n popq %rbp\n ret");
}

static bool add(void *c, uint32_t m, int id) {
    (void)c;
    uint64_t fn = (uintptr_t)tdb_method_function(T, m);
    if (!fn || !stack_top) return false;
    uint32_t n = A->hooks;
    HookSlot *s = NULL;
    for (uint32_t i = 0; i < n; i++) if (slots[i].fn == fn) s = &slots[i];
    if (s) {
        if (s->state == H_REJECTED || s->n == HOOK_IDS) return false;
        s->ids[s->n] = (uint32_t)id; s->method[s->n] = m; __atomic_store_n(&s->n, s->n + 1, __ATOMIC_RELEASE);
        return true;
    }
    if (n == MAX_HOOKS) return false;
    s = &slots[n];
    s->entry = (uintptr_t)entry; s->fn = fn; s->method[0] = m; s->ids[0] = (uint32_t)id; s->n = 1;
    s->state = H_NEW;
    __atomic_store_n(&A->hooks, n + 1, __ATOMIC_RELEASE);
    return true;
}
/* The compiler folds identical functions into one address. Before touching one, find out how many
 * share it: a few are filtered by class; an empty one used by thousands is left alone. */
void hooks_commit(void) {
    enum { N = 2048, MANY = 2000 };
    static uint16_t h[N]; static uint32_t from;
    uint32_t n = A->hooks;
    if (from == n) return;
    memset(h, 0, sizeof h);
#define SPOT(fn) ((uint32_t)(((fn) >> 3) * 0x9E3779B97F4A7C15ull >> 53))
    for (uint32_t i = from; i < n; i++) { uint32_t k = SPOT(slots[i].fn); while (h[k]) k = (k + 1) % N; h[k] = (uint16_t)(i + 1); }
    for (uint32_t m = 1; m < T->nmethods; m++) {
        uint64_t fn = (uintptr_t)tdb_method_function(T, m);
        if (!fn) continue;
        for (uint32_t k = SPOT(fn); h[k]; k = (k + 1) % N) if (slots[h[k] - 1].fn == fn) { slots[h[k] - 1].shared++; break; }
    }
    for (; from < n; from++) __atomic_store_n(&slots[from].state, slots[from].shared > MANY ? H_REJECTED : H_ASKED, __ATOMIC_RELEASE);
}
void hooks_init(Arena *a, ReBackend *b, const Tdb *t) {
    A = a; T = t; slots = (HookSlot *)((uint8_t *)a + A_HOOKS);
    uint8_t *s = malloc(256 << 10);
    if (s) stack_top = (uint8_t *)((uintptr_t)(s + (256 << 10) - 64) & ~(uintptr_t)63);
    b->hook = add;
}
void hooks_core(ReCore *c) { core = c; }

/* ---- frame stages: the engine's table keeps a pointer to each */
enum { G_APP = 0x10f1e640, TABLE = 0x700, STEP = 0xD0, ENTRIES = 1024, NEV = 6 };
static const char *const EV[NEV] = {"UpdateBehavior", "UpdateMotion", "UpdateConstraintsBegin", "LateUpdateBehavior", "BeginRendering", "EndRendering"};
static uint64_t *slot_fn[NEV], raw[NEV];                 /* what the table held */
static void (*orig[NEV])(void *);
static void (*frame_end)(void);
typedef struct { int i; bool post; } Ev;
static void ev_body(Frame *f, bool post) {
    int i = (int)(uintptr_t)f; char s[64] = "";
    jmp_buf here, *prev = rt_out; rt_out = &here;
    void *mine = game_thread_context();
    if (!mine) { rt_out = prev; return; }
    void *old = game_context(mine);
    game_frame_enter(mine);
    A->last_event = (uint32_t)(i * 2 + post + 1);
    if (!setjmp(here)) {
        if (!post && i == NEV - 2) game_drain();
        strcpy(s, post ? "post:" : "pre:"); strcpy(s + strlen(s), EV[i]);
        recore_fire(core, s);
        if (post && i == NEV - 1) { recore_fire(core, "frame"); frame_end(); }
    } else A->state = S_FAIL;
    game_frame_leave(mine);
    A->last_event = 0; game_context(old); rt_out = prev;
}
static void ev(int i, bool post) {
    if (A->state != S_RUN || !lua_enter()) return;
    uint64_t t0 = __builtin_ia32_rdtsc();
    if (depth > 1) ev_body((Frame *)(uintptr_t)i, post); else on_stack((Frame *)(uintptr_t)i, post, stack_top, ev_body);
    A->frame_cyc += __builtin_ia32_rdtsc() - t0;
    lua_leave();
}
#define WRAP(n) static void w##n(void *e) { ev(n, false); orig[n](e); ev(n, true); }
WRAP(0) WRAP(1) WRAP(2) WRAP(3) WRAP(4) WRAP(5)
bool entries_install(void (*on_end)(void)) {
    static void (*const w[NEV])(void *) = {w0, w1, w2, w3, w4, w5};
    uint8_t *app = *(uint8_t **)(uintptr_t)(A->base + G_APP);
    int found = 0;
    frame_end = on_end;
    for (int k = 0; app && k < ENTRIES; k++) {
        uint8_t *e = app + TABLE + k * STEP; const char *name; uint64_t f;
        memcpy(&name, e + 0x18, 8); memcpy(&f, e + 8, 8);
        uint64_t off = (uint64_t)(uintptr_t)name - A->base, was = f;
        if (f & 1 && f < 0x10000) {                      /* C++ pointer to a virtual method: the address is in the object's table */
            uint64_t o, adj, vt;
            memcpy(&o, e, 8); memcpy(&adj, e + 0x10, 8); o += adj;
            if (o < 0x10000 || o & 7) continue;
            memcpy(&vt, (void *)(uintptr_t)o, 8);
            if (vt < 0x10000 || vt & 7) continue;
            memcpy(&f, (void *)(uintptr_t)(vt + f - 1), 8);
        }
        if (off < 0xadd0000 || off > 0xc0c8000 || f < A->base || f - A->base > 0xadd0000) continue;   /* name in read-only data, function in code */
        for (int i = 0; i < NEV; i++) if (!orig[i] && !strcmp(name, EV[i])) { slot_fn[i] = (uint64_t *)(void *)(e + 8); raw[i] = was; orig[i] = (void (*)(void *))(uintptr_t)f; found++; }
    }
    if (found != NEV) { memset(orig, 0, sizeof orig); return false; }
    for (int i = 0; i < NEV; i++) __atomic_store_n(slot_fn[i], (uint64_t)(uintptr_t)w[i], __ATOMIC_RELEASE);
    return true;
}
void entries_remove(void) { for (int i = 0; i < NEV; i++) if (orig[i]) __atomic_store_n(slot_fn[i], raw[i], __ATOMIC_RELEASE); }
