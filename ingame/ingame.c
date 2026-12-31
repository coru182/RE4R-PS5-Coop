/* Called once per frame from the game. Heavy work is spread across frames. */
#include <setjmp.h>
#include <stdio.h>
#include <string.h>
#include "arena.h"
#include "game.h"
#include "hook.h"
#include "recore.h"
#include "lauxlib.h"
#include "lualib.h"
void rt_init(Arena *a);
static Arena *A;
static void luaL_openlibs_core(lua_State *L) {
    static const luaL_Reg l[] = {{"_G", luaopen_base}, {"string", luaopen_string}, {"math", luaopen_math}, {"table", luaopen_table}};
    for (int i = 0; i < 4; i++) { luaL_requiref(L, l[i].name, l[i].func, 1); lua_pop(L, 1); }
}
static Tdb tdb;
static ReCore *core;
jmp_buf *rt_out;

/* Ring log: log_len only grows; the payload reads what is new every tenth of a second. */
static void put(const char *s) {
    size_t n = strlen(s); uint32_t at = A->log_len; char *l = (char *)A + A_LOG;
    if (n > 60000) n = 60000;
    for (size_t i = 0; i <= n; i++) l[(at + i) % A_LOG_SIZE] = i < n ? s[i] : '\n';
    __atomic_store_n(&A->log_len, at + (uint32_t)n + 1, __ATOMIC_RELEASE);
}
void rt_fatal(const char *m) { put("FATAL ERROR"); put(m); longjmp(*rt_out, 1); }
static void on_log(void *ctx, const char *lv, const char *m) {
    (void)ctx;
    char s[1024];
    if (!strcmp(lv, "report")) { put("---- report"); put(m ? m : "?"); put("---- end of report"); return; }
    snprintf(s, sizeof s, "[lua %s] %s", lv, m ? m : "(nil)");
    put(s);
}
/* Errors, strings, numbers and the collector: if any of this fails, stop here. */
static bool lua_selftest(lua_State *L) {
    static const char src[] =
        "local ok, e = pcall(error, 'x') assert(not ok and e == 'x')\n"
        "assert(string.format('%.3f %d %s', 2^0.5, 7, 'ab') == '1.414 7 ab' and tonumber('2.5e1') == 25.0)\n"
        "local t = {} for i = 1, 5000 do t[i] = {i, tostring(i)} end t = nil collectgarbage()\n"
        "assert(math.abs(math.sin(1) - 0.8414709848) < 1e-9) return 42";
    luaL_openlibs_core(L);
    if (luaL_loadstring(L, src) || lua_pcall(L, 0, 1, 0)) { put(lua_tostring(L, -1)); return false; }
    return lua_tointeger(L, -1) == 42;
}
static uint32_t next_script;
static int playing;
static int l_clock(lua_State *L) {                       /* wall-clock time, as on Windows */
    static uint64_t t0; uint64_t t = __builtin_ia32_rdtsc();
    if (!t0) t0 = t;
    lua_pushnumber(L, (double)(t - t0) / (double)A->tsc_hz); return 1;
}
static int l_report(lua_State *L) { (void)L; recore_report(core); return 0; }
static int l_ingame(lua_State *L) { (void)L; playing = 1; return 0; }
static bool tried;
static void frame_end(void) {                            /* at the end of each frame */
    uint64_t d = A->frame_cyc; int k = playing;
    A->frame_cyc = 0;
    A->cyc_sum[k] += d; A->cyc_n[k]++; if (d > A->cyc_max[k]) A->cyc_max[k] = d;
    static uint32_t told, times;
    if (A->rescued != told && times < 12) { char m[80]; told = A->rescued; times++; snprintf(m, sizeof m, "dead objects noticed in time: %u", told); put(m); }
    A->errors = (uint32_t)recore_errors(core); A->calls = game_calls; A->exceptions = game_exceptions;
    if (!A->out_state) {                                 /* one changed file per frame, for the payload to save */
        lua_State *L = recore_lua(core); int top = lua_gettop(L); size_t n = 0, m = 0;
        lua_getglobal(L, "__next_dirty");
        if (lua_isfunction(L, -1) && !lua_pcall(L, 0, 2, 0) && lua_type(L, -2) == LUA_TSTRING) {
            const char *name = lua_tolstring(L, -2, &m), *data = lua_tolstring(L, -1, &n);
            if (data && n <= A_OUT_SIZE && m < sizeof A->out_name) {
                memcpy((char *)A + A_OUT, data, n); memcpy(A->out_name, name, m + 1); A->out_len = (uint32_t)n;
                __atomic_store_n(&A->out_state, 1, __ATOMIC_RELEASE);
            } else put("a mod file is too large to be saved");
        }
        lua_settop(L, top);
    }
}
/* Black box: on a crash, record where it happened and give the payload time to copy it. */
typedef struct { void (*fn)(int, void *, void *); int flags; uint32_t mask[4]; } Act;      /* the console's struct sigaction */
_Static_assert(sizeof(Act) == 32, "Act");
static int (*sys_action)(int, const Act *, Act *);
static void (*sys_sleep)(unsigned);
static Act before[32];
extern char game_peek_at[], game_peek_end[];
static int rescue(uint64_t *uc) {                        /* a read that was allowed to fail: go on after it */
    for (int k = 11; k + 4 < 48; k++) if (uc[k + 1] == 0x43 && uc[k + 4] == 0x3b) {
        if (uc[k] != (uint64_t)(uintptr_t)game_peek_at) return 0;
        uc[k] = (uint64_t)(uintptr_t)game_peek_end; A->rescued++;
        return 1;
    }
    return 0;
}
static void on_fault(int sig, void *info, void *uc) {
    static int once;
    if (rescue(uc)) return;
    if (!__atomic_exchange_n(&once, 1, __ATOMIC_SEQ_CST)) {
        memcpy(A->fault_ctx, uc, sizeof A->fault_ctx);
        memcpy(&A->fault_addr, (uint8_t *)info + 24, 8);
        for (int k = 11; k + 4 < 48; k++) {              /* saved registers: rip, cs=0x43, rflags, rsp, ss=0x3b */
            const uint64_t *c = A->fault_ctx + k;
            if (c[1] != 0x43 || c[4] != 0x3b) continue;
            uint64_t sp = c[3];
            if (sp > 0x10000 && sp < 1ull << 47 && !(sp & 7)) memcpy(A->fault_stack, (void *)(uintptr_t)sp, sizeof A->fault_stack);
            uint64_t bp = c[-11], low = sp;                  /* who called whom: each frame points to the previous one */
            for (int i = 0; i < 24 && bp >= low && bp < sp + 0x20000 && !(bp & 7); i++) {
                const uint64_t *f = (const uint64_t *)(uintptr_t)bp;
                A->fault_calls[i] = f[1]; low = bp + 16; bp = f[0];
            }
            break;
        }
        __atomic_store_n(&A->fault, (uint32_t)sig, __ATOMIC_SEQ_CST);
    }
    for (int i = 0; i < 300 && !A->fault_ack; i++) sys_sleep(10000);
    sys_action(sig, &before[sig], NULL);                 /* let it take its normal course */
}
static void catch_faults(void) {
    static const int s[] = {4, 5, 8, 10, 11};            /* ILL TRAP FPE BUS SEGV */
    int ok = 0;
    sys_action = (int (*)(int, const Act *, Act *))(uintptr_t)A->f_sigaction; sys_sleep = (void (*)(unsigned))(uintptr_t)A->f_usleep;
    for (int i = 0; i < 5; i++) {
        Act a = {on_fault, 0x40, {0}};
        ok += !sys_action(s[i], &a, &before[s[i]]);
    }
    char m[64]; snprintf(m, sizeof m, "black box: %d of 5", ok); put(m);
}
/* Block monitor.lua uses to build a fake controller. */
static uint32_t pad_mem[256] __attribute__((aligned(64)));
static int l_pad(lua_State *L) {
    lua_Integer i = luaL_optinteger(L, 1, -1);
    if (i >= 0 && i < 256) pad_mem[i] = (uint32_t)luaL_checkinteger(L, 2);
    lua_pushinteger(L, (lua_Integer)(uintptr_t)pad_mem); return 1;
}
static int l_speaker(lua_State *L) {
    lua_pushboolean(L, game_sound_output((uint32_t)luaL_checkinteger(L, 1), (uint32_t)luaL_checkinteger(L, 2), (uint32_t)luaL_checkinteger(L, 3))); return 1;
}
static int l_state(lua_State *L) {
    static uint64_t sum, n; int k = playing; double ms = 1000.0 / (double)A->tsc_hz;
    uint64_t dn = A->cyc_n[k] - n; double avg = dn ? (double)(A->cyc_sum[k] - sum) / (double)dn * ms : 0;
    sum = A->cyc_sum[k]; n = A->cyc_n[k];
    lua_pushinteger(L, A->hooks); lua_pushinteger(L, A->missed); lua_pushinteger(L, A->heap_used >> 10); lua_pushnumber(L, avg); lua_pushnumber(L, (double)A->cyc_max[k] * ms);
    char most[320]; double all; hooks_spent(dn ? ms / (double)dn : 0, &all, most, sizeof most);
    lua_pushnumber(L, all); lua_pushstring(L, most);
    uint32_t threads, met; hooks_threads(&threads, &met);
    lua_pushinteger(L, threads); lua_pushinteger(L, met);
    A->cyc_max[k] = 0; return 9;
}
/* Applies the fixes from compat.lua. Each anchor must appear exactly once; otherwise it is left alone. */
static void step(void) {
    char s[256];
    if (A->state == S_NEW) {                             /* frame 1: Lua only */
        rt_init(A);
        lua_State *L = luaL_newstate();
        if (!L) rt_fatal("out of memory for Lua");
        bool ok = lua_selftest(L);
        lua_close(L);
        if (!ok) rt_fatal("Lua did not give the expected result");
        put("Lua is running inside the game");
        if (A->f_sigaction && A->f_usleep) catch_faults();
        A->state = S_LUA;
    } else if (A->state == S_LUA) {                      /* frame 2: game types and script */
        if (A->size - A_HEAP < TDB_HEAP) rt_fatal("the game granted too little memory for the type database");
        const char *e = tdb_open(&tdb, (const void *)(uintptr_t)A->tdb, A->tdb_avail);
        if (e) rt_fatal(e);
        tdb.fnbase = A->base + FN_BASE;
        A->types = tdb.ntypes;
        snprintf(s, sizeof s, "game types read: %u", tdb.ntypes);
        put(s);
        ReBackend b = {.log = on_log, .dry = A->dry};
        game_backend(&b, &tdb, A);
        if (!A->dry) hooks_init(A, &b, &tdb);
        if (!(core = recore_new(&tdb, &b, "."))) rt_fatal("could not create the core");
        hooks_core(core);
        lua_State *L = recore_lua(core);
        lua_getglobal(L, "os"); lua_pushcfunction(L, l_clock); lua_setfield(L, -2, "clock"); lua_pop(L, 1);
        lua_register(L, "__report", l_report); lua_register(L, "__in_game", l_ingame);
        lua_register(L, "__test_pad", l_pad); lua_register(L, "__stats", l_state); lua_register(L, "__speaker", l_speaker);
        next_script = 0;
        for (uint32_t i = 0; i < A->nfiles; i++) {
            lua_getglobal(L, "__restore"); lua_pushstring(L, A->file[i].name);
            lua_pushlstring(L, (const char *)A + A_SCRIPT + A->file[i].off, A->file[i].len);
            if (lua_pcall(L, 2, 0, 0)) { put(lua_tostring(L, -1)); lua_pop(L, 1); }
        }
        A->state = S_LOAD;
    } else if (A->state == S_LOAD) {                     /* one script per frame */
        uint64_t t0 = __builtin_ia32_rdtsc();
        uint32_t i = next_script++;
        lua_State *L = recore_lua(core); int top = lua_gettop(L);
        const char *src = (const char *)A + A_SCRIPT + A->script[i].off; size_t len = A->script[i].len;
        bool ok = recore_load(core, src, len, A->script[i].name);
        lua_settop(L, top); if (len > 100000) lua_gc(L, LUA_GCCOLLECT);
        snprintf(s, sizeof s, "script %s: %s, %u KB, total memory %u KB", A->script[i].name, ok ? "loaded" : "FAILED", A->script[i].len >> 10, (unsigned)(A->heap_used >> 10));
        put(s);
        A->unloaded += !ok;
        A->load_cyc += __builtin_ia32_rdtsc() - t0;
        if (next_script >= A->nscripts) A->state = S_RUN;
    } else {
        if (A->stop) { if (A->entries) entries_remove(); A->entries = 0; A->stopped = 1; A->state = S_PAUSE; return; }
        if (!A->entries && !tried) {
            tried = true;
            void *mine = game_thread_context(), *given = game_context(NULL);     /* they must match, or neither is trusted */
            game_context(given);
            if (mine != given) put("thread context: MISMATCH");
            A->entries = mine == given && entries_install(frame_end);
            put(A->entries ? "frame stages: attached" : "frame stages: NOT found, everything runs at once");
        }
        if (!A->entries) {
            static const char *const ev[] = {"UpdateBehavior", "UpdateMotion", "UpdateConstraintsBegin", "LateUpdateBehavior", "BeginRendering", "EndRendering"};
            uint64_t t0 = __builtin_ia32_rdtsc();
            for (int i = 0; i < 6; i++) {
                snprintf(s, sizeof s, "pre:%s", ev[i]); recore_fire(core, s);
                snprintf(s, sizeof s, "post:%s", ev[i]); recore_fire(core, s);
            }
            recore_fire(core, "frame");
            game_drain();
            A->frame_cyc += __builtin_ia32_rdtsc() - t0;
            frame_end();
        }
        hooks_commit();
        A->errors = (uint32_t)recore_errors(core);
        A->calls = game_calls; A->exceptions = game_exceptions;
    }
}
__attribute__((visibility("default"))) void core_frame(Arena *a, void *ctx) {
    if (a->state == S_FAIL || a->state == S_PAUSE) return;
    A = a;
    if (a->state == S_RUN && !lua_enter()) return;           /* another thread is using Lua: skip this frame */
    bool locked = a->state == S_RUN;
    void *old = game_context(ctx);
    jmp_buf here, *prev = rt_out;
    rt_out = &here;
    a->frames++;
    if (!setjmp(here)) step(); else a->state = S_FAIL;
    rt_out = prev;
    game_context(old);
    if (locked) lua_leave();
}
