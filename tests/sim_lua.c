/* Simulated game for re4lua. A thread calls the function with known arguments and checks that
 * nothing changes: registers, xmm, stack. With EBOOT it loads the real game data.
 * With LIVE (tdb_live.bin) it runs real game functions on objects built here.
 * MODE: ok | hit | exception | noplayer | nomem | lowmem | other | dirty | nofunc */
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <ucontext.h>
#include "image.h"
#include "game_version.h"
static uint8_t *g;
static const char *mode = "ok";
static int coming_and_going(void) { return !strcmp(mode, "join") || !strcmp(mode, "fast"); }
static int casting(void) { return !strcmp(mode, "cast") || !strcmp(mode, "fetch") || !strcmp(mode, "swap"); }
static volatile unsigned long calls, bad, blows;
static void *m_mmap(void *a, size_t n, int p, int f, int fd, long o) {
    if (f != 0x1002 || fd != -1 || p != 3 || a) bad++;
    if (!strcmp(mode, "nomem") || (!strcmp(mode, "lowmem") && n > (16u << 20))) return MAP_FAILED;
    char *r = mmap(NULL, n + 0x4000, p, MAP_PRIVATE | MAP_ANONYMOUS, fd, o);   /* 16 KB pages like the console */
    return (void *)(((uintptr_t)r + 0x3fff) & ~0x3fffull);
}
/* ---- fake objects shaped like the real ones */
static uint64_t ctx[64], frame[16], mapped;
static uint8_t *types_at;
static void w64(uint64_t a, uint64_t v) { memcpy((void *)(uintptr_t)a, &v, 8); }
static uint64_t A(const void *p) { return (uint64_t)(uintptr_t)p; }
static uint64_t obj(uint32_t type, size_t n) { uint64_t *vt = (uint64_t *)calloc(6, 8) + 2, *o = calloc(1, n); vt[1] = A(types_at) + type * 0x48ull; o[0] = A(vt + 1); o[1] = 1; return A(o); }
static uint32_t *hp;
static int *cm_count;
static uint64_t cond_slot, cond, hpc2, the_go, plist, cmgr;
#include "sim_types.h"
/* Engine parts: reference counter, thread context, resources and frame stages. */
static volatile long taken, given, res_made;
static uint8_t *entries;
static __thread void *my_ctx;
static void e_ref(uint64_t o) { int *r = (int *)(uintptr_t)(o + 8); if (__atomic_fetch_add(r, 0, 5) < 0) *r = 1; __atomic_fetch_add(r, 1, 5); __atomic_fetch_add(&taken, 1, 5); }
static void e_rel(uint64_t o) { int *r = (int *)(uintptr_t)(o + 8); if (__atomic_sub_fetch(r, 1, 5) < 0) { puts("OVER-RELEASED"); bad++; } __atomic_fetch_add(&given, 1, 5); }
static void *e_ctx(uint64_t vm, int k) { if (vm != 0x51D || k != -1) bad++; return my_ctx; }
static uint64_t e_res(uint64_t mgr, uint64_t info, const uint16_t *p) { if (mgr != 0x20000 || !info || !p[0]) bad++; res_made++; return A(calloc(1, 64)); }
static void jump(uint64_t off, void *to) { uint8_t c[12] = {0x48, 0xB8}; memcpy(c + 2, &to, 8); c[10] = 0xFF; c[11] = 0xE0; memcpy(g + off, c, 12); }
static volatile unsigned long moments;
static int inside;
static uint16_t heap0[16];
static void e_begin(void *c) { (void)c; if (inside++) bad++; }
static void e_end(void *c) { if (--inside || ((int *)c)[0x1e] || ((int *)c)[0x1f]) bad++; }
static void e_locals(void *c) { (void)c; if (inside != 1) bad++; }
static void e_moment(void *e) { (void)e; moments++; }
static void motor(uint64_t app) {
    /* the game's wrapper table: filled in by the loader, so it is supplied separately */
    char fn[300]; snprintf(fn, sizeof fn, "%s/wrappers.bin", getenv("OUT"));
    FILE *ft = fopen(fn, "rb"); static uint64_t tb[10839];
    if (!ft || fread(tb, 8, 10839, ft) != 10839) { puts("wrappers.bin is missing"); _exit(96); }
    fclose(ft);
    for (uint64_t i = 1; i < 10839; i++) w64(A(g) + 0xc7d48f0 + i * 8, tb[i] + A(g));
    jump(0x69d4280, e_ref); jump(0x69d46b0, e_rel); jump(0x69d4100, e_ctx); jump(0x6a1e1d0, e_res);
    jump(0x69fe490, e_begin); jump(0x69fe4d0, e_end); jump(0x69ff150, e_locals);
    w64(A(g) + 0x10f1e680, 0x51D); w64(A(g) + 0x10f1e630, 0x20000);
    for (uint8_t *p = g + 0xadd0000; p < g + 0xc0c0000; p++) if (!p[-1] && !strncmp((char *)p, "via.motion.MotionBankResource", 30)) { uint64_t *ti = calloc(12, 8), *l = calloc(4, 8); ti[4] = A(p); l[0] = l[1] = A(ti); w64(A(g) + 0x10f79e18, A(l)); w64(A(g) + 0x10f79e20, 2); break; }
    static const char *const n[] = {"UpdateBehavior", "UpdateMotion", "UpdateConstraintsBegin", "LateUpdateBehavior", "BeginRendering", "EndRendering"};
    jump(UPDATE_AT + 0x40, e_moment);
    entries = (uint8_t *)(uintptr_t)app + 0x700;
    for (int i = 0; i < 6; i++) {
        uint8_t *e = entries + (40 + i * 7) * 0xD0; char *s = NULL; size_t l = strlen(n[i]) + 1;
        for (uint8_t *p = g + 0xadd0000; p < g + 0xc0c0000 && !s; p++) if (p[-1] == 0 && !memcmp(p, n[i], l)) s = (char *)p;
        if (!s) { printf("name not found %s\n", n[i]); bad++; }
        w64(A(e) + 8, A(g) + UPDATE_AT + 0x40); w64(A(e) + 0x18, A(s));
        if (i == 3) {                                        /* one registered as a C++ virtual method */
            uint64_t *vt = calloc(8, 8), *o = calloc(4, 8); vt[5] = A(g) + UPDATE_AT + 0x40; o[1] = A(vt);
            w64(A(e), A(o)); w64(A(e) + 0x10, 8); w64(A(e) + 8, 5 * 8 + 1);
        }
    }
}
/* costumes the game knows: those of Ada as a playable character, and as a companion; only the second one in "fetch" */
static uint64_t f_costumes(void) {
    static uint64_t m; if (m) return m;
    m = obj(T_COSTUMES, 0x100); uint64_t d = obj(T_ARR, 0x40), t = obj(T_ARR, 0x40), l = obj(T_ARR, 0x40);
    w64(m + 0x10, d); w64(d + 0x10, t); w64(t + 0x10, l); w64(l + 0x18, 2ull << 32);
    static const int kinds[] = {200031, 380000}; uint64_t before = 0;
    for (int i = 0; i < (strcmp(mode, "fetch") ? 2 : 1); i++) {                                /* both in the same bucket */
        uint64_t n = obj(T_ARR, 0x40), p = obj(T_ARR, 0x40), set = obj(T_SET, 0x40), all = obj(T_SETS, 0x40), e = obj(T_ARR, 0x100);
        uint64_t ref = obj(T_REF, 0x40), files = obj(T_ARR, 0x40), list = obj(T_ARR, 0x40), one = obj(T_ARR, 0x40);
        *(int *)(uintptr_t)(n + 0x10) = kinds[i]; w64(n + 0x18, p); w64(n + 0x20, before); before = n; w64(l + 0x28, n);
        w64(p + 0x10, set); w64(set + 0x18, all); w64(all + 0x18, e); w64(e + 0x18, 1ull << 32);
        *(uint32_t *)(uintptr_t)(e + 0x28) = 160198385; w64(e + 0x30, ref); w64(ref + 0x10, files);
        w64(files + 0x18, list); w64(list + 0x18, 1ull << 32); w64(list + 0x20, one); w64(one + 0x10, obj(T_FILES, 0x40));
    }
    return m;
}
static uint64_t f_refitem(void *c, uint64_t x) { (void)c; return *(uint64_t *)(uintptr_t)(x + 0x10); }
static uint64_t f_path(void) { return obj(T_STR, 0x40); }
static int filled;                                            /* times that the case of player 2 was filled with a copy */
static uint64_t f_howmany(void) { return filled > 1 ? 10 : 40; }     /* player 2 had 40; the next copy brings 10 */
static uint64_t f_cures(void) { return !strcmp(mode, "melee"); }
static void objects(void) {
    types_at = g + TDB_AT + 0; uint64_t off; memcpy(&off, g + TDB_AT + 0x60, 8); types_at += off;
    static const uint32_t with[] = {T_HPC, T_CM, T_COSTUMES, T_SET, T_SETS};            /* fields start at 0x10 */
    for (int i = 0; i < 5; i++) { uint64_t *vt = calloc(4, 8); vt[0] = 0x10; vt[1] = A(types_at) + with[i] * 0x48ull; w64(A(types_at) + with[i] * 0x48ull + 0x40, A(vt + 1)); }
    uint64_t hpc = obj(T_HPC, 0x200); hp = (uint32_t *)(uintptr_t)(hpc + 0x10); hp[0] = 1200; hp[1] = 1200;
    hpc2 = obj(T_HPC, 0x200); *(int *)(uintptr_t)(hpc2 + 0x10) = 1000;
    uint64_t name = obj(T_STR, 64); uint32_t len = 6; memcpy((void *)(uintptr_t)(name + 0x10), &len, 4);
    static const uint16_t txt[] = {'p','l',0xF1,0xD83D,0xDE00,'0'}; memcpy((void *)(uintptr_t)(name + 0x14), txt, 12);
    static uint64_t guard = 0x1234567890ull;                 /* stack protector: set by the system on console */
    w64(A(g) + 0xc70ea38, A(&guard));
    /* "exception": get_DefaultHitPoint records an error in the context, as the game does */
    static const uint8_t thr[] = {0x48,0x8B,0x47,0x50, 0x48,0x89,0x70,0x18, 0x31,0xC0, 0xC3};
    if (!strcmp(mode, "exception")) memcpy(g + 0x430b60, thr, sizeof thr);
    uint64_t tr = obj(T_TR, 0x400), go = obj(T_GO, 0x100);
    float pos[4] = {1.25f, -2.5f, 33.75f, 0}; memcpy((void *)(uintptr_t)(tr + 0x30), pos, 16); (void)tr;
    the_go = go; w64(go + 0x20, 1); w64(go + 0x30, name);
    cond = obj(T_COND, 0x1000); memcpy((void *)(uintptr_t)(cond + 0x60), pos, 12); *(float *)(uintptr_t)(cond + 0x7C) = 1; w64(cond + 0x148, hpc);
    uint64_t up = A(calloc(1, 64)); w64(up + 0x10, go); w64(cond + 0x258, up);
    if (!strcmp(mode, "swap")) { *(uint32_t *)(uintptr_t)(cond + 0x38) = 100000; *(uint32_t *)(uintptr_t)(cond + 0x178) = 160198385; }      /* who player 1 is, and what it wears: otherwise nobody knows, and the clothes of somebody who is there cannot change */
    uint64_t cm = obj(T_CM, 0x400), list = obj(T_LIST, 0x40), arr = obj(T_ARR, 0x40), slots = obj(T_ARR, 0x40);
    w64(arr + 0x10, A(types_at) + T_COND * 0x48ull); w64(arr + 0x18, 2ull << 32); cond_slot = arr + 0x20;
    w64(slots + 0x10, A(types_at) + T_COND * 0x48ull); w64(slots + 0x18, 3ull << 32);
    w64(list + 0x10, arr); w64(cm + 0x20, slots); w64(cm + 0x90, list); w64(cm + 0x98, obj(T_LIST, 0x40)); w64(cm + 0x40, obj(T_PM, 0x100));
    cm_count = (int *)(uintptr_t)(list + 0x18); plist = list; cmgr = cm;
    w64(A(g) + 0x10f68b20, cm);                              /* CharacterManager.get_Instance */
    uint64_t app = A(calloc(1, 0x40000)), sm = A(calloc(1, 0x1000)), scene = obj(T_SCENE, 0x181000);
    w64(sm + 0x90, scene);
    motor(app);
    w64(A(g) + 0x10f239d8, obj(T_FILTER, 0x40));             /* the filter of the game's camera, and those of walls and floor */
    w64(A(g) + 0x10f239c0, obj(T_FILTER, 0x40)); w64(A(g) + 0x10f239c8, obj(T_FILTER, 0x40));
    w64(A(g) + 0x10f1e640, app); w64(A(g) + 0x10f1e648, sm);
}
/* Another character keeps getting hit from another thread while Lua works. */
static uint64_t ctx2[64], frame2[16];
static void *fight(void *x) {
    (void)x;
    ctx2[0x50 / 8] = A(frame2);
    void (*dmg)(void *, uint64_t, int) = (void *)(g + 0x8170a0);
    int *h = (int *)(uintptr_t)(hpc2 + 0x10);
    for (;; blows++) {
        h[1] = 1000;
        dmg(ctx2, hpc2, 7);
        if (h[1] != 993 || frame2[3]) bad++;                 /* hooks must not change other characters' hits */
        usleep(300);
    }
    return NULL;
}
/* Game functions that need the running engine: replaced here. */
static uint64_t str_new(size_t n) { uint64_t o = obj(T_STR, 0x18 + n * 2); uint32_t k = (uint32_t)n; memcpy((void *)(uintptr_t)(o + 0x10), &k, 4); uint16_t *w = (uint16_t *)(uintptr_t)(o + 0x14); for (size_t i = 0; i < n; i++) w[i] = ' '; return o; }
static uint64_t f_char(void *c, uint64_t ch) { (void)c; uint64_t o = str_new(1); *(uint16_t *)(uintptr_t)(o + 0x14) = (uint16_t)ch; return o; }
static uint64_t f_pad(void *c, uint64_t t, int64_t n) { (void)c; (void)t; return str_new((size_t)(int)n); }
static uint64_t f_sub(void *c, uint64_t t, int64_t n) { (void)c; (void)t; (void)n; return str_new(0); }
static uint64_t f_same(void *c, uint64_t t) { (void)c; return t; }
static uint64_t f_tname(void *c, uint64_t t) { (void)c; (void)t; static const char n[] = "via.GameObject"; uint64_t o = str_new(sizeof n - 1); for (size_t i = 0; i < sizeof n - 1; i++) ((uint16_t *)(uintptr_t)(o + 0x14))[i] = (uint16_t)n[i]; return o; }
static uint64_t f_nada(void) { return 0; }
static uint64_t f_new(void *c, uint64_t t) { (void)c; uint64_t o = obj((uint32_t)*(uint64_t *)(uintptr_t)(t + 0xF0), 0x200); *(int *)(uintptr_t)(o + 8) = -1; w64(o + 0x10, A(g) + 0xbfc70da); w64(o + 0x50, 0x42003); return o; }   /* +0x10: the fixed empty string the real constructor sets */
/* The real addChild rule (0x22ff3f0): neither the same child nor two siblings with the same name. */
static volatile long kids, refused;
static volatile long prios, badprio;
static uint64_t f_prio(void *c, uint64_t o, uint64_t p) { (void)c; prios++; if ((p & 0xFFFF) == 0 || (p & 0xFFFF) > 0x1FFF) badprio++; uint16_t v = (uint16_t)p; memcpy((void *)(uintptr_t)(o + 0x4a), &v, 2); return 0; }
static uint64_t f_addchild(void *c, uint64_t view, uint64_t o) {
    static uint64_t v[4096], k[4096]; (void)c;
    uint64_t a; memcpy(&a, (void *)(uintptr_t)(o + 0x10), 8); if (!a) a = A(g) + 0xbfc70da;
    for (long i = 0; i < kids; i++) if (v[i] == view) {
        uint64_t b; memcpy(&b, (void *)(uintptr_t)(k[i] + 0x10), 8); if (!b) b = A(g) + 0xbfc70da;
        const uint16_t *x = (void *)(uintptr_t)a, *y = (void *)(uintptr_t)b;
        while (*x && *x == *y) x++, y++;
        if (k[i] == o || *x == *y) { refused++; return 0; }
    }
    if (kids < 4096) { v[kids] = view; k[kids] = o; kids++; e_ref(o); }
    return 1;
}
/* ---- co-op: player 2 exists from the moment it is requested, and enters the list ahead of player 1 */
static uint64_t same[N_TYPES], comps[N_TYPES], act;
static int asked; static uint64_t equipped;
static uint64_t hpp2;
static uint64_t shared(uint32_t t) {                         /* always the same object for a type */
    if (!same[t]) { same[t] = obj(t, 0x1000); if (t == T_P2) memcpy((void *)(uintptr_t)(same[t] + 0x10), (void *)(uintptr_t)(cond + 0x10), 0xff0); if (t == T_P2) { hpp2 = obj(T_HPC, 0x200); *(int *)(uintptr_t)(hpp2 + 0x10) = 1000; *(int *)(uintptr_t)(hpp2 + 0x14) = 1000; w64(same[t] + 0x148, hpp2);
        if (!strcmp(mode, "swap") || !strcmp(mode, "aim")) { uint64_t own = obj(T_GO, 0x100), up = A(calloc(1, 64)); w64(own + 0x20, 1); w64(own + 0x30, *(uint64_t *)(uintptr_t)(the_go + 0x30)); w64(up + 0x10, own); w64(same[t] + 0x258, up); } } }
    return same[t];
}
static uint64_t given_to[4]; static unsigned long in_since; static bool two_given(void);
static uint64_t f_ask(void) {
    if (!two_given() || (coming_and_going() && in_since && calls - in_since > 510 && calls - in_since <= 900)) { puts("WRONG: NOBODY ASKED FOR PLAYER 2"); bad++; }
    asked = 1; if (casting()) ((void (*)(void *, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t))(void *)(g + 0x2e5e7e0))(ctx, f_costumes(), obj(T_GO, 0x100), *(uint32_t *)(uintptr_t)(cond + 0x38), *(uint32_t *)(uintptr_t)(cond + 0x178), 0);      /* the body asks for its costume */
    uint64_t arr = *(uint64_t *)(uintptr_t)(plist + 0x10);
    w64(arr + 0x20, shared(T_P2)); w64(arr + 0x28, cond); *cm_count = 2; return 0;
}
/* the game changes the clothes of somebody who is there: nothing if they are the ones it has; if not, its body asks for them, and they take some frames */
static unsigned long changing; static uint32_t change_to;
static uint64_t f_change(void *c, uint64_t m, uint64_t who, uint64_t costume, uint64_t tell) {
    uint32_t *has = (uint32_t *)(uintptr_t)(who + 0x178);
    if (!m || who != shared(T_P2) || tell || (uint32_t)costume != *(uint32_t *)(uintptr_t)(cond + 0x178)) { puts("WRONG CHANGE OF COSTUME"); bad++; return 0; }
    if (*has == (uint32_t)costume) { puts("WRONG CHANGE: IT IS THE ONE IT HAS"); bad++; return 0; }
    *(uint8_t *)(uintptr_t)(who + 0x17C) = 1; changing = calls; change_to = (uint32_t)costume;
    uint64_t body = *(uint64_t *)(uintptr_t)(*(uint64_t *)(uintptr_t)(who + 0x258) + 0x10);
    ((void (*)(void *, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t))(void *)(g + 0x2e5e7e0))(c, f_costumes(), body, *(uint32_t *)(uintptr_t)(who + 0x38), costume, 0); return 0;
}
static void clothes(void) {
    if (!changing || calls - changing < 20) return;
    changing = 0; *(uint32_t *)(uintptr_t)(shared(T_P2) + 0x178) = change_to; *(uint8_t *)(uintptr_t)(shared(T_P2) + 0x17C) = 0; puts("the clothes of player 2 have changed");
}
static uint64_t f_drop(void) {
    equipped = 0;
    asked = 0; if (!strcmp(mode, "first")) { if (hp[1] || ((uint8_t *)hp)[9] || ((uint8_t *)hp)[10]) { puts("WRONG END"); bad++; } puts("player 1 is left to die"); }
    uint64_t arr = *(uint64_t *)(uintptr_t)(plist + 0x10); w64(arr + 0x20, cond); *cm_count = 1; return 0; }
static uint64_t f_ctx(void) { return asked ? shared(T_P2) : 0; }
static uint64_t f_idof(void *c, uint64_t x) { (void)c; static uint64_t id; if (x != shared(T_P2)) return shared(T_ID); if (!id) { id = obj(T_ID, 0x100); *(int *)(uintptr_t)(id + 0x1C) = 2; *(int *)(uintptr_t)(id + 0x20) = 9; } return id; }   /* the group and the index that the mod asks for */
/* the second set of interface controllers: each one with one panel, and the table of the manager only changed for player 2 */
static uint64_t f_case(void *c, uint64_t head); static uint64_t guim, first_table, panel_icon; static int lent;
static uint64_t pooled(void) { uint64_t l = obj(T_POOL, 0x40), a = obj(T_ARR, 0x60), e = obj(T_POOLED, 0x40); *(uint32_t *)(uintptr_t)(a + 0x1C) = 1; w64(a + 0x20, e); w64(l + 0x10, a); *(uint32_t *)(uintptr_t)(l + 0x18) = 1; return l; }
static uint64_t f_control(void *c, uint64_t d, uint64_t k) { (void)c; (void)d; static uint64_t all[3]; uint32_t i = (uint32_t)k % 3; if (!all[i]) { all[i] = obj(i ? i == 1 ? T_CTL2 : T_CTL3 : T_CTL1, 0x200); w64(all[i] + 0x88, pooled()); } return all[i]; }
static void f_iconasked(void) { if (first_table && *(uint64_t *)(uintptr_t)(guim + 0x70) != first_table && !lent++) puts("the icon of player 2 is asked for with the second table"); }
static void f_iconlate(void *c, uint64_t b) { (void)c; uint64_t o = *(uint64_t *)(uintptr_t)(b + 0x1E8); float *p = (float *)(uintptr_t)(o + 0x20); static int n; if (p[0] != 2.15f && !n++) printf("icon seen by camera 1 at %.1f %.1f %.1f\n", p[0], p[1], p[2]); }
static uint64_t sighter; static int sights;      /* the reticle: asked from another thread, done on the main one with the second table */
static uint64_t f_sighted(void *c, uint64_t o) { if (c != ctx || o != sighter || *(uint64_t *)(uintptr_t)(guim + 0x70) == first_table || *(uint64_t *)(uintptr_t)(shared(T_P2) + 0x270) != 0x105) { puts("WRONG RETICLE"); bad++; } if (++sights == 5) puts("reticle asked for on the main thread"); return 0; }
static uint64_t f_iconset(void *c, uint64_t o, uint64_t id) { (void)c; if (!o || (uint32_t)id != 800) { puts("WRONG PICTURE"); bad++; } return 0; }
static uint64_t hat[2]; static uint64_t f_headof(void *c, uint64_t x);   /* the objects of the two heads */
static uint64_t f_comp(void *c, uint64_t go, uint64_t t) { (void)c; uint64_t i; memcpy(&i, (void *)(uintptr_t)(t + 0xF0), 8); if (i >= N_TYPES) return 0; if (i == T_HEAD && go && (go == hat[0] || go == hat[1])) return f_headof(c, go == hat[0] ? cond : 0); if (!comps[i]) { comps[i] = obj((uint32_t)i, 0x1000); if (i == T_CTL1 || i == T_CTL2 || i == T_CTL3) { w64(comps[i] + 0x88, pooled()); *(uint8_t *)(uintptr_t)(comps[i] + 0x50) = 1; } } return comps[i]; }
static bool menuing(void);
static uint64_t f_vec(float *o, void *c, uint64_t t) { (void)c; (void)t; o[0] = menuing() ? 0 : .3f; o[1] = menuing() ? 0 : .9f; return A(o); }
/* two controllers, 28 and 29; the game gives the first one to user 0 and nothing to user 1. With a headset there are three: its own one is
   29, of the same user of the console as the first, and the game has given each of them to one of its users */
static uint64_t pad[3], dlist[4], devs[4];
static bool headset(void) { return !strcmp(mode, "headset"); }
static bool two_given(void) { return given_to[1] && given_to[1] != pad[2]; }
static uint64_t f_padcount(void) { return headset() ? 3 : 2; }
static uint64_t f_padat(void *c, uint64_t l, uint64_t i) { (void)c; (void)l; return i >= f_padcount() ? 0 : headset() && i ? pad[3 - i] : pad[i]; }
static uint64_t f_padkind(void *c, uint64_t p) { (void)c; return p == pad[2] ? 10 : 8; }
static uint64_t f_uid(void *c, uint64_t p) { (void)c; return p == pad[0] ? 28 : p == pad[1] && headset() ? 30 : 29; }
static uint64_t f_userof(void *c, uint64_t p) { (void)c; return p == pad[1]; }
static uint64_t f_devs(void *c, uint64_t s, uint64_t u) { (void)c; (void)s; return (uint32_t)u < (headset() ? 4 : 2) ? dlist[(uint32_t)u] : 0; }
static uint64_t f_dev(void *c, uint64_t l) { (void)c; for (int i = 1; i < 4; i++) if (l == dlist[i]) return devs[i]; return devs[0]; }
static uint64_t f_native(void *c, uint64_t o) { (void)c; for (int i = 1; i < 4; i++) if (o == devs[i]) return given_to[i]; return given_to[0]; }
static uint64_t f_link(void *c, uint64_t s, uint64_t u, uint64_t p) {
    (void)c; (void)s; given_to[u & 3] = p;
    for (unsigned i = 0; p && i < 4; i++) if (i != (u & 3) && given_to[i] == p) { puts("WRONG: ONE CONTROLLER FOR TWO USERS"); bad++; }
    return 1;
}
static uint64_t hpp2;
/* what the second controller does with the menu and to join: by default, that as soon as it can */
static bool menuing(void) { return casting() && calls > 2410 && calls < 3000; }      /* after the pause of the game, which is until 2400 */
static unsigned long in_since;                                  /* it was seen: the controller is given to the second user */
static bool coming(void) {
    if (!two_given()) return calls % 100 < 5 && (!coming_and_going() || calls > 400);
    if (!in_since) in_since = calls;
    unsigned long n = calls - in_since;
    return coming_and_going() && ((n > 500 && n < 510) || (n > 900 && n < 910));       /* it leaves, and joins again */
}
static bool stopping(void) { return !strcmp(mode, "ride") && calls > 2190 && calls < 2404; }        /* the button of the pause, and then its menu: it is open until 2399, and the script looks every two frames */
static uint64_t f_button(void *c, uint64_t p) {
    (void)c;
    if (stopping() && calls < 2201) return p == pad[1] && calls < 2199 ? 32768 : 0;
    if (p == pad[2]) return 0;                                  /* nobody touches the one of the headset */
    if (p == pad[1] && coming()) return 65536 | 32768;
    if (menuing() && p != pad[1]) return 0;
    if (menuing()) return calls < 2750 ? 4096 | 8192 : calls > 2780 && calls < 2790 ? 1024 : calls > 2810 && calls < 2820 ? 8 : calls > 2840 && calls < 2850 ? 128 : 0;
    int down = hp[1] == 1 || (hpp2 && ((int *)(uintptr_t)hpp2)[5] == 1), k = down && strcmp(mode, "grab") ? 32 : 0; if (!strcmp(mode, "twin")) return calls % 300 > 285 ? 16 : 0; if (!strcmp(mode, "melee") && hpp2 && ((int *)(uintptr_t)hpp2)[5] == 500) return 16; return k ? k : down ? 0 : calls % 250 > 200 ? 8 | 32 : calls % 250 > 150 ? 512 | 2048 : calls % 250 > 100 ? 512 : 0; }
static uint64_t cmd[2], keys;
/* which camera is in use: in "ride" player 1 is in a boat for a while, with its case open in the middle */
static uint64_t f_busy(void) { return strcmp(mode, "ride") || calls < 3000 || calls > 3900 ? 0 : calls > 3300 && calls < 3400 ? 8 : 2; }
static uint64_t f_feed(void *c, uint64_t k, uint64_t d, uint64_t to, uint64_t last) { (void)c;
    if (stopping() && k == keys && d == devs[1] && to == cmd[0] && !(last & 1)) { static int n, m; if (calls > 2201 ? !n++ : !m++) puts(calls > 2201 ? "BOTH CONTROLLERS COUNT IN THE PAUSE" : "THE SECOND CONTROLLER ASKS FOR THE PAUSE"); return 0; }
    if ((f_busy() == 2 || (f_busy() && calls < 3320)) && k == keys && d == devs[1] && to == cmd[0] && !(last & 1)) { static int n; if (!n++) puts("THE SECOND CONTROLLER COUNTS FOR PLAYER 1"); return 0; } if (k != keys || d != devs[1] || given_to[1] != pad[1] || to != cmd[1] || (last & 1)) { puts("WRONG CONTROLLER"); bad++; } return 0; }
/* menus: interface 9 is always open, 53 (pause) from time to time */
static uint64_t f_open(void *c, uint64_t m, uint64_t k) { (void)c; (void)m; k = (uint32_t)k; return k == 9 || (k == 53 && calls % 1200 > 1000); }
/* inventories: player 1 carries two items, player 2 must receive copies of them */
static uint64_t cases[2], items[2], twins[2];
static int copies;
static uint64_t pending[2];                                   /* what each case of player 2 was about to equip */
static uint64_t head_one;                                    /* each player has its own */
static uint64_t shelf[2][2];                                  /* the things of each case: the list and its array */
static void fill(uint64_t list, uint64_t all);
static uint64_t f_case(void *c, uint64_t head) {
    (void)c;
    for (int i = 0; i < 2; i++) if (!cases[i]) {
        cases[i] = obj(T_CASE, 0x200);
        uint64_t in = obj(T_CONTENT, 0x200), a = obj(T_ARR, 0x40); w64(cases[i] + 0xA0, in); w64(in + 0x50, a); w64(a + 0x18, 2ull << 32);
        for (int k = 0; k < 2; k++) { uint64_t e = obj(T_NEXT, 0x40); w64(e + 0x10, 7 + k); w64(e + 0x18, 9); w64(a + 0x20 + k * 8, e); if (i) pending[k] = e; }
        shelf[i][0] = obj(T_ARR, 0x40); shelf[i][1] = obj(T_ARR, 0x60); w64(in + 0x38, shelf[i][0]); w64(shelf[i][0] + 0x10, shelf[i][1]);
        uint64_t h = obj(T_ARR, 0x40); w64(in + 0x48, h); w64(h + 0x18, 2ull << 32);
        for (int k = 0; k < 2; k++) { uint64_t e = obj(T_HELD, 0x40); w64(e + 0x10, i ? 0 : 70 + k); w64(h + 0x20 + k * 8, e); }
    }
    for (int i = 0; i < 2; i++) fill(shelf[i][0], shelf[i][1]);
    return cases[head != head_one];
}
static uint64_t f_save(void) {
    uint64_t s = obj(T_SAVE, 0x100), a = obj(T_ARR, 0x60); w64(s + 0x38, a);
    w64(a + 0x10, A(types_at) + T_SLOT * 0x48ull); w64(a + 0x18, 3ull << 32);          /* the third slot is empty */
    for (int i = 0; i < 2; i++) { uint64_t e = obj(T_SLOT, 0x40); items[i] = obj(T_WEAPON, 0x80); w64(e + 0x10, items[i]); w64(a + 0x20 + i * 8, e); }
    return s;
}
static uint64_t f_twin(void *c, uint64_t x) { (void)c; if (x != items[copies & 1]) { puts("WRONG ITEM"); bad++; } return twins[copies++ & 1] = obj(T_WEAPON, 0x80); }
static uint64_t f_apply(void *c, uint64_t to, uint64_t s) {
    filled++;
    uint64_t a = *(uint64_t *)(uintptr_t)(s + 0x38); (void)c;
    for (int i = 0; i < 2; i++) if (*(uint64_t *)(uintptr_t)(*(uint64_t *)(uintptr_t)(a + 0x20 + i * 8) + 0x10) != twins[i] || !twins[i]) { puts("ITEM NOT COPIED"); bad++; }
    for (int k = 0; k < 2; k++) if (*(uint64_t *)(uintptr_t)(pending[k] + 0x10) || *(uint64_t *)(uintptr_t)(pending[k] + 0x18)) { puts("WRONG: A PENDING WEAPON WAS LEFT"); bad++; }
    if (to != cases[1]) { puts("WRONG INVENTORY"); bad++; }
    return 0;
}
static uint64_t f_equip(void) { equipped++; return 0; }
static int applied;
static uint64_t f_hand(void *c, uint64_t in, uint64_t i) {   /* what comes next has to be what player 1 holds */
    (void)c; uint64_t e = pending[(uint32_t)i & 1];
    uint64_t *id = (uint64_t *)(uintptr_t)(e + 0x10);
    if (applied > 1 && !strcmp(mode, "arms") && !(uint32_t)i && id[0] >> 48 == 0x1111 && id[1] >> 48 == 0x2222) { printf("equips %u\n", (uint32_t)id[0]); return 0; }
    if (in != *(uint64_t *)(uintptr_t)(cases[1] + 0xA0) || *(uint64_t *)(uintptr_t)(e + 0x10) != 70 + (uint32_t)i || *(uint32_t *)(uintptr_t)(e + 0x28)) { puts("WRONG WEAPON HANDED OVER"); bad++; }
    applied++; return 0;
}
/* interfaces: one on the screen with a panel in the corner, and an icon that floats over the world */
static uint64_t ui, view, icon, icon_panel;
static void put(uint64_t o, int at, float v) { memcpy((void *)(uintptr_t)(o + at), &v, 4); }
static float at(uint64_t o, int k) { float v; memcpy(&v, (void *)(uintptr_t)(o + k), 4); return v; }
static void screens(void) {
    if (ui) return;
    ui = obj(T_GUI, 0x1000); view = obj(T_VIEW, 0x1000); icon = obj(T_ICON, 0x1000); icon_panel = obj(T_PANEL, 0x1000);
    uint64_t kid = obj(T_PANEL, 0x1000);
    put(view, 0x1d8, 1920); put(view, 0x1dc, 1080); w64(view + 0x118, kid); *(uint8_t *)(uintptr_t)(kid + 0x4c) = 8;
    put(ui, 0x50, 3840); put(ui, 0x54, 2160);
    for (int i = 0; i < 20; i++) { put(ui, 0x1e0 + i * 16, 1); put(ui, 0x1e4 + i * 16, 1); }
    w64(icon + 0xB0, icon_panel); put(icon_panel, 0x100, 1); put(icon_panel, 0x104, 1);
}
static uint64_t f_view(void) { screens(); return view; }
static uint64_t f_find(void *c, uint64_t s, uint64_t t) {
    (void)c; (void)s; screens(); uint64_t i = *(uint64_t *)(uintptr_t)(t + 0xF0), a = obj(T_ARR, 0x40), o = i == T_ICON ? icon : ui;
    w64(a + 0x10, A(types_at) + i * 0x48ull); w64(a + 0x18, (i == T_ICON || i == T_GUI ? 1ull : 0ull) << 32); w64(a + 0x20, o); return a;
}
static uint64_t f_scale(float *o, void *c, uint64_t x) { (void)c; for (int i = 0; i < 3; i++) o[i] = at(x, 0x100 + i * 4); return A(o); }
static uint64_t f_rescale(void *c, uint64_t x, float *v) { (void)c; for (int i = 0; i < 3; i++) put(x, 0x100 + i * 4, v[i]); return 0; }
/* the main camera: the shape of the picture follows the region one frame late, and the game works out the field of view from it */
static uint64_t eye; static float aspect[2] = {16 / 9.f, 16 / 9.f}, fov[2] = {72.8f, 50}, region_w = 1, measured;
static int calling; static uint64_t update_at; static int wrong_case, right_case;
static float f_gasp(void *c, uint64_t x) { (void)c; return aspect[x != eye]; }
static float f_gfov(void *c, uint64_t x) { (void)c; return fov[x != eye]; }
static void f_sasp(void *c, uint64_t x, float v) { (void)c; aspect[x != eye] = v; }
static void f_sfov(void *c, uint64_t x, float v) { (void)c; fov[x != eye] = v; }
static float f_last(void) { return measured; }
static uint64_t f_region(void *c, uint64_t x, const float *r) { (void)c; (void)x; if (r[0] == 0 && r[2] > 0.4f) region_w = r[2]; return 0; }
/* High Frame Rate on a PS5 Pro: the console makes the picture big (PSSR), prepared once for the whole screen. With half of it the
   graphics processor falls. The game decides about it only when it is asked to, and leaves it out while the case is open */
static uint64_t sharp_s, sharp_a; static int sharp, sharp_end = -99, sharp_wrong, sharp_wanted = 1;
static uint8_t *b8(uint64_t a) { return (uint8_t *)(uintptr_t)a; }
static uint64_t f_restrict(void *c, uint64_t s, uint64_t v) { (void)c; *b8(s + 0x20) = (uint8_t)v; *b8(s + 0x12) = 1; return 0; }
static uint64_t f_sharp(void) { return sharp ? 9 : 0; }
static uint64_t f_decide(void *c, uint64_t a) {
    (void)c; int was = sharp; sharp = !*b8(*(uint64_t *)(uintptr_t)(a + 0x18) + 0x20);
    if (was && !sharp) sharp_end = (int)calls;
    if (was != sharp) printf("PSSR %s, half a screen: %s\n", sharp ? "on" : "off", region_w < 0.6f ? "yes" : "no");
    return 0;
}
static void sharpen(void) {
    if (!sharp_s) return;
    if (!sharp_a) { sharp_a = obj(T_SHARPER, 0x40); w64(sharp_a + 0x18, sharp_s); *b8(sharp_s + 0x12) = 1; }
    if (calling == 1 || calling == 100) { *b8(sharp_s + 0x20) = calling == 1; *b8(sharp_s + 0x12) = 1; sharp_wanted = calling != 1; }
    if (*b8(sharp_s + 0x12)) { *b8(sharp_s + 0x12) = 0; ((uint64_t (*)(void *, uint64_t))(void *)(g + 0x214d900))(ctx, sharp_a); }
    if (*b8(sharp_s + 0x20) == sharp_wanted && !sharp_wrong++) puts("WRONG: the switch of the game was touched");
    if (region_w < 0.6f && (sharp || (int)calls - sharp_end < 3) && !sharp_wrong++) puts("WRONG: half a screen with PSSR on, the graphics processor falls");
}
static uint64_t f_measure(void) { if (calling == 3) { measured = fov[0]; if (measured < 70 || measured > 75) { printf("CASE MEASURED WRONG %.2f\n", measured); wrong_case++; } else right_case++; } return 0; }
static void camera(void) {                                   /* one frame of the game: the case is asked for, set up and measured */
    static float seen = 1; static uint64_t me, arg;
    if (!me) me = obj(T_SETUP, 0x200), arg = obj(T_CASE, 0x200);
    if (calls > 1600 && calls % 700 == 0 && !casting()) calling = 1; else if (calling && ++calling > 100) calling = 0;
    if (calling == 1) ((uint64_t (*)(void *, uint64_t, uint64_t))(void *)(g + 0x57e3fc0))(ctx, me, arg);
    if (calling == 2) ((uint64_t (*)(void *, uint64_t, uint64_t))(void *)(g + 0x3fbf060))(ctx, me, arg);
    if (calling) ((uint64_t (*)(void *, uint64_t))(void *)update_at)(ctx, me);
    fov[0] = 2 * atanf(0.7373f * aspect[0] * 0.5625f) * 57.29578f;
    aspect[0] = seen * 16 / 9; seen = region_w;
}
/* a door next to player 2: the area is reached, then the button is read, checked and drawn */
static uint64_t f_icon(float *o) { o[0] = 1.25f + 5 * sinf(calls * .01f); o[1] = -1.5f; o[2] = 33.75f + 5 * cosf(calls * .01f); return A(o); }
static uint64_t f_area(void *c, uint64_t x, uint64_t who, uint64_t area, uint64_t index) { (void)c; (void)x; (void)area; if (!(calls > 2410 && casting()) && index != (who == the_go ? 1 : 4)) { puts("WRONG PLAYER FOR THE DOOR"); bad++; } return 0; }
static void door(void) {
    static uint64_t work, other, key; static int opened, idle; if (!equipped || !asked) return;
    if (!work) { work = obj(T_WORK, 0x100); other = obj(T_WORK, 0x100); key = obj(T_TRIGGER, 0x400); w64(work + 0x30, the_go); w64(work + 0x70, key); w64(other + 0x30, key); w64(other + 0x70, key); }
    uint64_t (*area)(void *, uint64_t, uint64_t, uint64_t, uint64_t) = (void *)(g + 0x4ea58e0), (*bit)(void *, uint64_t) = (void *)(g + 0x289ec70), (*check)(void *, uint64_t) = (void *)(g + 0x289d9a0);
    area(ctx, work, the_go, 0, 4); area(ctx, work, key, 0, 4);
    int b = (int)bit(ctx, work); if (b != 32) { static int n; if (n++ > 400) { puts("WRONG BUTTON FOR THE DOOR"); bad++; } }
    if (bit(ctx, other) || check(ctx, other) & 255) { puts("WRONG: PLAYER 1 USED THE DOOR"); bad++; }
    if (check(ctx, work) & 255) { if (!opened++) puts("player 2 opened a door"); } else idle++;
    static uint64_t push, stick; static int pushed; if (!push) { push = obj(T_WORK, 0x100); stick = obj(T_TRIGGER, 0x400); w64(push + 0x30, the_go); w64(push + 0x70, stick); *(char *)(stick + 0x14C) = 1; *(int *)(stick + 0x150) = 8; }
    if (calls / 400 & 1) { if (check(ctx, push) & 255) { if (!pushed++) puts("player 2 pushed a door open"); if ((uint64_t)pushed > (uint64_t)calls / 30) { puts("DOOR PUSHED TOO OFTEN"); bad++; } } ((uint64_t (*)(void *, uint64_t, uint64_t))(void *)(g + 0x289ee90))(ctx, push, 0); }
    if (opened > 20 && opened > idle / 4) { puts("DOOR OPENED TOO OFTEN"); bad++; }
    ((uint64_t (*)(void *, uint64_t, uint64_t))(void *)(g + 0x289ee90))(ctx, work, 0);
}
/* the wall behind player 2, half a metre from the start of the ray; the floor, a metre below it; and a wall at the right of player 1 */
static uint64_t f_cast(void) { return obj(T_RAY, 0x80); }
static float ray_at[3]; static bool free_way;
static uint64_t f_ray(void *c, uint64_t q, float *a, float *b) { (void)c; (void)q; float d[3], l = 0; for (int i = 0; i < 3; i++) { d[i] = b[i] - a[i]; l += d[i] * d[i]; } l = __builtin_sqrtf(l);
    float up = a[1] - ((float *)(uintptr_t)(cond + 0x60))[1], flat = d[0] * d[0] + d[2] * d[2], at = flat < 1e-6f ? 1 : .5f;
    bool beside = flat > 1e-6f && (up * up - .2025f) * (up * up - .2025f) < 1e-5f; beside |= flat > 1e-6f && ((up - 1) * (up - 1) < 1e-6f || (up - 1.5f) * (up - 1.5f) < 1e-6f); free_way = beside && d[0] < .1f;
    for (int i = 0; i < 3; i++) ray_at[i] = a[i] + d[i] / l * at;
    if (!(l > .9f && l < 4)) { printf("WRONG RAY %g from %g %g %g to %g %g %g\n", (double)l, (double)a[0], (double)a[1], (double)a[2], (double)b[0], (double)b[1], (double)b[2]); bad++; }
    return 0;
}
static uint64_t f_contacts(void) { return !free_way; }
static int no_wall;
static uint64_t f_hit(float *o, void *c, uint64_t r, uint64_t i) { (void)c; (void)r; (void)i; memset(o, 0, 64); memcpy(o, ray_at, 12); if (no_wall) o[0] += 100; return A(o); }
static void shapes(void) {                                   /* both states must be exact, and both must be reached */
    static int split, whole, off; if (!ui || !asked) return;
    float x = at(ui, 0x1e0 + 48), y = at(ui, 0x1e4 + 48), c = at(ui, 0x280 + 96), s = at(ui, 0x1e0), k = at(icon_panel, 0x100) / at(icon_panel, 0x104);
    int one = x == 1 && y == 1 && c == 1, half = x / y > 1.99f && x / y < 2.01f && y > .49f && y < .8f && c == 2;
    if (s != 1 || !(one || half)) { puts("WRONG INTERFACE SCALE"); bad++; }
    if (half && k > 1.99f && !split++) puts("interface fitted to half a screen");
    if (one && k == 1 && split && !whole++) puts("interface given back");
    if (half != (k > 1.99f) && off++ > 200) { puts("WRONG ICON SCALE"); bad++; }
}
/* the game says every shot, of both players, and shakes the camera of player 1; the shaking one of player 2 raises its camera 5 cm */
static int shakes; static uint64_t shake1;
static float f_curve(void *c, uint64_t o, float r) { (void)c; (void)o; if (r < 0 || r > 1) { puts("WRONG MOMENT OF THE KICK"); bad++; } return 1 - r * r; }
static void f_shaken(void *c, uint64_t o, float *p, float *q, uint64_t cam, float dt, float rate) {
    (void)c; double l = q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3];
    if (o == shake1 || !cam || dt <= 0 || dt > 0.5f || rate != 1 || l < .98 || l > 1.02 || p[0] != p[0]) { printf("WRONG SHAKE: %f %f %f\n", dt, rate, l); bad++; }
    p[1] += 0.05f;
}
static uint64_t f_shakeasked(void *c, uint64_t o, uint64_t s, const float *p, float r) { (void)c; if (!s || p[0] != p[0] || r != 0) { puts("WRONG SHAKE ASKED"); bad++; } if (o != shake1) shakes++; return 0; }
static void fire(uint64_t gear) { ((void (*)(void *, uint64_t))(void *)(g + 0x64f53d0))(ctx, gear); }
static uint64_t f_fired(void *c, uint64_t gear) {
    static float at[4] = {1, 2, 3, 0};
    if (gear == shared(T_GEAR)) return 0;
    static uint64_t cam; if (!cam) cam = obj(T_PCAM, 0x400);
    ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x3c1b490))(c, cam, 0);
    ((void (*)(void *, uint64_t, uint64_t, const float *, float))(void *)(g + 0x4e9ebc0))(c, shake1, obj(T_JOLT, 0x80), at, 0);
    return 0;
}
static void boom(void) {                                     /* and an explosion, which both cameras feel */
    static float at[4] = {4, 5, 6, 0}; uint64_t s = obj(T_JOLT, 0x80), far = obj(T_ARG, 0x80); int was = shakes;
    w64(s + 0x18, obj(T_ARG, 0x80)); w64(s + 0x20, far); *(uint8_t *)(uintptr_t)(far + 0x48) = 1;
    ((void (*)(void *, uint64_t, uint64_t, const float *, float))(void *)(g + 0x4e9ebc0))(ctx, shake1, s, at, 0);
    if (shakes != was + 1) { puts("WRONG: THE EXPLOSION DID NOT REACH CAMERA 2"); bad++; }
}
static void shots(void) {
    static uint64_t other; static int n; if (!other) { other = obj(T_GEAR, 0x400); shake1 = obj(T_SHAKECTL, 0x100); }
    if (++n % 90 == 30) fire(other);
    if (n == 460 && !casting()) boom();
    if (n % 90 == 0) { int was = shakes; fire(shared(T_GEAR)); if (shakes == was && n > 400 && !casting()) { puts("WRONG: NO SHAKE FOR PLAYER 2"); bad++; } }
}
static void shoot(uint64_t head) {                           /* what aiming and firing would call */
    shots();
    static uint64_t shot, gun, bomb; static float out[8] __attribute__((aligned(16)));
    if (!shot) { shot = obj(T_SHOT, 0x200); w64(shot + 0x28, head); gun = obj(T_GUN, 0x200); w64(gun + 0x68, shared(T_GEAR)); bomb = obj(T_THROW, 0x200); }
    memset(out, 0, sizeof out);
    ((void (*)(void *, uint64_t, uint64_t, float *, float *))(void *)(g + 0x2a0c970))(ctx, shot, 0, out, out + 4);
    double l = out[4] * out[4] + out[5] * out[5] + out[6] * out[6] + out[7] * out[7];
    if (l != 0 && (l < .98 || l > 1.02 || out[0] != out[0])) { puts("SHOT DIRECTION IS WRONG"); bad++; }
    ((void (*)(void *, uint64_t))(void *)(g + 0x49154d0))(ctx, gun);
    ((void (*)(void *, uint64_t))(void *)(g + 0x3aae780))(ctx, head);
    ((void (*)(float *, void *, uint64_t))(void *)(g + 0x550a3d0))(out, ctx, bomb);
    if (!*(uint64_t *)(uintptr_t)(bomb + 0xF0)) { static int n; if (n++ > 400) { puts("THROWN WEAPON WITHOUT CAMERA"); bad++; } }
}
/* a part is put on the gun that player 2 has in its hands: the function of the game, which asks the camera of its owner without looking whether there is one */
static uint64_t part_slot, part_gun;
static uint64_t f_slotof(void) { return part_slot; }
static uint64_t f_gunof(void) { return part_gun; }
static uint64_t f_weaponof(void) { return 4000; }
static void parts(void) {
    static uint64_t gear, table[0x80], key[2] = {5, 7}; static int n; uint64_t cam = shared(T_P2) + 0x190;
    if (!gear) {
        uint64_t bag = obj(T_ARG, 0x200), item = obj(T_WITEM, 0x100);
        for (unsigned i = 0; i < 0x80; i++) table[i] = A(f_weaponof);
        gear = obj(T_GEAR, 0x400); w64(*(uint64_t *)(uintptr_t)gear - 0x10, A(table)); w64(gear + 0x140, shared(T_P2)); w64(gear + 0x158, bag);
        w64(bag + 0x10, 1); w64(bag + 0xA0, bag); part_slot = obj(T_ARG, 0x100); w64(part_slot + 0x10, item); part_gun = obj(T_ARG, 0x200); w64(part_gun + 0x10, 1);
        w64(A(g) + 0x10f1a440, A(types_at) + T_WITEM * 0x48ull); w64(A(g) + 0x10f1a458, A(types_at) + T_GUN * 0x48ull); w64(A(g) + 0x10f1a588, A(types_at) + T_PCAM * 0x48ull);
    }
    uint64_t was = *(uint64_t *)(uintptr_t)cam;
    ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x64f37e0))(ctx, gear, A(key));
    if (*(uint64_t *)(uintptr_t)cam != was) { puts("WRONG: THE CAMERA OF THE PART STAYED"); bad++; }
    if (!n++) puts("a part was put on the gun of player 2");
}
/* an enemy holds player 2 and both slide away, as seen on console; then player 2 falls while it is still held */
static uint64_t foe_ctx;
static uint64_t f_foectx(void) { return foe_ctx; }
static uint64_t f_place(void *c, uint64_t x, const float *p, const float *q) { (void)c; (void)q; for (int i = 0; i < 3; i++) put(x, 0x60 + i * 4, p[i]); return 0; }
static void grabbed(uint64_t head) {
    static uint64_t step_of, body; static int n; static float x0; uint64_t me = shared(T_P2);
    if (!step_of) { step_of = obj(T_ESCAPE, 0x200); body = obj(T_BODY, 0x1000); foe_ctx = obj(T_COND, 0x1000); w64(step_of + 0x38, head); w64(step_of + 0x58, body); *(int *)(uintptr_t)(step_of + 0x24) = 8; for (int i = 0x60; i < 0x80; i += 4) put(foe_ctx, i, at(me, i)); put(foe_ctx, 0x60, at(me, 0x60) + .7f); x0 = at(me, 0x60); }
    if (n < 500) {
        n++;
        ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x2708da0))(ctx, step_of, 0);
        ((void (*)(void *, uint64_t))(void *)(g + 0x2709df0))(ctx, step_of);
        put(me, 0x60, at(me, 0x60) + .1f); put(foe_ctx, 0x60, at(foe_ctx, 0x60) + .1f);
        if (n > 20 && (at(me, 0x60) - x0 > 1.2f || at(foe_ctx, 0x60) - at(me, 0x60) > .75f || at(foe_ctx, 0x60) - at(me, 0x60) < .65f)) { static int k; if (k++ == 3) { printf("WRONG: THE GRAB SLIDES AWAY %d: %.2f %.2f\n", n, at(me, 0x60) - x0, at(foe_ctx, 0x60) - x0); bad++; } }
        if (n == 300) ((int *)(uintptr_t)hpp2)[5] = 1;
        if (n == 320 && at(step_of, 0x48) < 100) { puts("WRONG: THE GRAB DOES NOT END"); bad++; }
        if (n == 320) { puts("held player let go"); n = 500; }
    }
}
/* player 2 next to four enemies it could kick, one on each side, and one far away; the search of the game itself runs too */
static uint64_t foes[5], chooser, chosen; static int checked;
static uint64_t f_foes(void) { return shared(T_FOES); }
static uint64_t f_foecount(void) { return 5; }
static uint64_t f_foeat(void *c, uint64_t l, uint64_t i) { (void)c; (void)l; return foes[(uint32_t)i % 5]; }
static uint64_t f_check(void *c, uint64_t s, uint64_t e) {
    (void)c; const uint8_t *m = (const uint8_t *)(uintptr_t)(e + 0x284);
    if (s != chooser || !m[0] || !m[1] || e == foes[4]) { puts("WRONG ENEMY ASKED"); bad++; }
    checked++; return e == foes[0] || e == foes[2] ? 512 : 32;
}
static uint64_t f_none(void) { return 0; }
static void kick(uint64_t head) {
    uint64_t me = shared(T_P2), list = 0; static uint64_t stat[2], methods[0x100]; static int n;
    if (!chooser) {
        for (int i = 0; i < 5; i++) { foes[i] = obj(T_FOE, 0x1000); for (int k = 0x60; k < 0x6c; k += 4) put(foes[i], k, at(me, k)); put(foes[i], i & 1 ? 0x60 : 0x68, at(me, i & 1 ? 0x60 : 0x68) + (i == 4 ? 20 : i & 2 ? 1.5f : -1.5f)); uint64_t h = obj(T_HPC, 0x200); *(int *)(uintptr_t)(h + 0x10) = *(int *)(uintptr_t)(h + 0x14) = 100; w64(foes[i] + 0x148, h); }
        chooser = obj(T_CHOOSER, 0x200); w64(chooser + 0x50, head);
        for (int i = 0; i < 0x100; i++) methods[i] = A(f_none);
        uint64_t *vt = calloc(4, 8); vt[0] = A(methods); vt[2] = A(types_at) + T_HEAD * 0x48ull; w64(head, A(vt + 2));       /* its virtual methods */
        stat[0] = obj(T_CM, 0x200); stat[1] = obj(T_CM, 0x200); w64(stat[0] + 0x48, stat[1]);
    }
    uint64_t old = *(uint64_t *)(void *)(g + 0x10f68b20); w64(A(g + 0x10f68b20), stat[0]);
    no_wall = calls % 200 < 150;
    chosen = ((uint64_t (*)(void *, uint64_t, uint64_t, uint64_t *))(void *)(g + 0x5b10f20))(ctx, chooser, chooser + 0x74, &list);
    no_wall = 0;
    w64(A(g + 0x10f68b20), old);
    ((void (*)(void *, uint64_t))(void *)(g + 0x5b114b0))(ctx, chooser);
    uint32_t type = *(uint32_t *)(uintptr_t)(chooser + 0x74);
    if ((chosen != 0) != (type != 0)) { puts("WRONG TARGET TYPE"); bad++; }
    for (int i = 0; i < 5; i++) if (*(uint16_t *)(uintptr_t)(foes[i] + 0x284)) { puts("WRONG: THE MARKS STAY"); bad++; }
    if (chosen && n++ == 0) printf("player 2 may attack: type %u after %d questions\n", type, checked);
}
/* player 2 picks things up: 30 bullets where only 20 fit, and a grenade without room */
static uint64_t drop_ctx, bullet; static int left = 30, stored, dropped_kind;
static uint64_t f_kindof(void *c, uint64_t id) { (void)c; if ((uint32_t)id > 270000000) return 5; return (uint32_t)id == 700 ? 7 : 1; }
static uint64_t f_making(void) { return bullet; }
static uint64_t f_left(void) { return (uint64_t)left; }
static uint64_t f_minus(void *c, uint64_t x, uint64_t n) { (void)c; if (x != drop_ctx) { puts("WRONG ITEM COUNTED"); bad++; } left += (int)n; return 0; }
/* the test build: what was put in the case is found there, under its own number; the shotgun only fits at the second try */
static uint64_t bag[4]; static int bagged, nospace, endless = -1;
static int arming(void) { return !strcmp(mode, "arms"); }
static uint64_t f_bagsize(void) { return arming() ? (uint64_t)bagged : 1; }
static uint64_t f_bagitem(void *c, uint64_t x, uint64_t i) { (void)c; (void)x; if (!arming()) return shared(T_ITEM); static uint64_t copy[4]; if (!copy[i & 3]) copy[i & 3] = obj(T_WEAPON, 0x80); memcpy((void *)(uintptr_t)(copy[i & 3] + 0x18), (void *)(uintptr_t)(bag[i & 3] + 0x18), 0x18); return copy[i & 3]; }     /* the game gives copies */
static uint64_t f_bagslot(void *c, uint64_t x, uint64_t i) { (void)c; (void)x; static uint64_t slot[4]; if (!slot[i & 3]) slot[i & 3] = obj(T_KEPT, 0x40); *(uint64_t *)(uintptr_t)(slot[i & 3] + 0x10) = arming() ? bag[i & 3] : 0;
    if (!strcmp(mode, "twin")) {                /* one thing, two squares wide */
        static uint64_t it, a; if (!it) { it = obj(T_ITEM, 0x80); a = obj(T_ARR, 0x60); w64(a + 0x18, 2ull << 32); w64(a + 0x20, 3 | 4ull << 32); w64(a + 0x28, 3 | 5ull << 32); w64(it + 0x18, 71); }
        w64(slot[i & 3] + 0x10, it); w64(slot[i & 3] + 0x20, a);
    }
    return slot[i & 3]; }
static void fill(uint64_t list, uint64_t all) { uint64_t n = f_bagsize(); w64(list + 0x18, n); w64(all + 0x18, n << 32); for (uint64_t i = 0; i < n; i++) w64(all + 0x20 + i * 8, f_bagslot(0, 0, i)); }
static uint64_t f_itemid(void *c, uint64_t x) { (void)c; return arming() ? *(uint32_t *)(uintptr_t)(x + 0x28) : 800; }
static uint64_t f_weapon(void *c, uint64_t x, uint64_t id, uint64_t n, uint64_t ammo) {
    (void)c; if (n != 1 || (uint32_t)ammo != 0xFFFFFFFF) { puts("WRONG WEAPON MADE"); bad++; }
    *(uint32_t *)(uintptr_t)(x + 0x28) = (uint32_t)id; *(uint64_t *)(uintptr_t)(x + 0x18) = 0x1111000000000000 | id; *(uint64_t *)(uintptr_t)(x + 0x20) = 0x2222000000000000 | id; return 0;
}
static int scoped;                              /* the scope of the rifle: the shop makes it, it goes in the case and then on the gun, in this order */
static uint64_t f_shopitem(void *c, uint64_t id, uint64_t n) { (void)c; if (n != 1) { puts("WRONG NUMBER ASKED FOR"); bad++; } uint64_t o = obj(T_WEAPON, 0x80); *(uint32_t *)(uintptr_t)(o + 0x28) = (uint32_t)id; w64(o + 0x18, 0x3333000000000000 | (uint32_t)id); w64(o + 0x20, 0x4444000000000000 | (uint32_t)id); return o; }
static uint64_t f_mount(void *c, uint64_t x, const uint64_t *part, const uint64_t *gun) { (void)c; (void)x; if (part[0] != (0x3333000000000000 | 116000000) || part[1] != (0x4444000000000000 | 116000000) || gun[0] != (0x1111000000000000 | 275475456)) { printf("WRONG PART: %llx on %llx\n", (unsigned long long)part[0], (unsigned long long)gun[0]); bad++; } return scoped = 1; }
static uint64_t f_mounted(void) { return (uint64_t)scoped; }
static void arms(void) {                        /* asked for a weapon of player 2 and for another one */
    static uint64_t other; if (!other) other = obj(T_WEAPON, 0x80);
    if (bagged < 4 || endless > 0) return;
    uint64_t (*full)(void *, uint64_t) = (uint64_t (*)(void *, uint64_t))(void *)(g + 0x3bc1070);
    endless = (int)(full(ctx, bag[0]) & full(ctx, bag[3]) & 0xFF);
    if (full(ctx, other) & 0xFF) { puts("WRONG: ENDLESS FOR ALL"); bad++; }
}
/* an animation for two ends after the other one is gone, the knife stops an attack on player 2, and an enemy at its side */
static void signs(void) {
    static uint64_t act, bones, unit, info, other; static int n; (void)other; if (n++ > 200) return;
    if (!act) { act = obj(T_BONEACT, 0x80); bones = obj(T_BONES, 0x100); unit = obj(T_SIGNUI, 0x40); info = obj(T_PARRY, 0xA0); other = obj(T_SIGN, 0x90); }
    if (n == 20) {
        *(uint64_t *)(uintptr_t)(act + 0x28) = bones; *(uint32_t *)(uintptr_t)(act + 0x40) = 7;
        ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x5af4f70))(ctx, act, 0);
        if (*(uint64_t *)(uintptr_t)(act + 0x28)) { puts("WRONG: BONES KEPT"); bad++; }
    }
    uint64_t sign = shared(T_SIGN);
    *(uint64_t *)(uintptr_t)(sign + 0x60) = info; *(uint64_t *)(uintptr_t)(sign + 0x68) = 0; *(uint8_t *)(uintptr_t)(info + 0x10) = 1; *(uint8_t *)(uintptr_t)(info + 0x4A) = 1;
    *(uint64_t *)(uintptr_t)(unit + 0x10) = sign;
    ((void (*)(void *, uint64_t))(void *)(g + 0x563c5f0))(ctx, unit);
}
/* the interface looks for its player, and the triggers and the vibration of player 2 go to its controller */
static int hidden, pulled; static uint64_t vibs, shaker;
static uint64_t f_observer(void *c, uint64_t o) { (void)c; hidden = *(uint32_t *)(uintptr_t)(shared(T_P2) + 0x38) == 0xFFFFFFFF; w64(o + 0x28, cond); return 0; }
static int shaken;
static uint64_t f_shake(void) { shaken++; return 0; }
static uint64_t f_sound(void *c, uint64_t b, uint64_t i) { (void)b; (void)i; ((void (*)(void *, uint64_t, uint64_t, uint64_t, uint64_t, float, float))(void *)(g + 0x60b8b80))(c, vibs, 5, 1, 0, -1, -1); return 0; }
static uint64_t f_nothing(void) { return 0; }
/* where the sounds of the eight listeners come out, as on a console: the first one is the sound of the television, the third one the
 * speaker of the first controller, and the others have no use; those are kept for users 1, 2 and 3 and for nobody */
static uint32_t *outputs; static int spoke;
static void f_output(uint32_t *r, uint32_t n) {
    if (r != outputs + n * 12 || n != 3 || r[4] != 1 || r[5] != 5 || r[6] != 0x4f89faa7) { printf("WRONG SPEAKER %u: user %u, kind %u, settings %x\n", n, r[4], r[5], r[6]); bad++; }
    r[7] = 0x1001; r[8] = 0x77; spoke++;
}
static void places(void) {
    uint64_t d = A(calloc(1, 0x4000)); outputs = (uint32_t *)(uintptr_t)(d + 0xDC0);
    for (uint32_t n = 0; n < 8; n++) { uint32_t *r = outputs + n * 12; r[3] = 1u << n; r[4] = n == 2 ? 0 : n > 2 && n < 6 ? n - 2 : 4; r[5] = n == 2 ? 5 : !n; r[6] = r[8] = n == 2 ? 0x4f89faa7 : n ? 0 : 0xe611314a; r[7] = r[9] = n == 2 ? 0x15ca4c1b : 0; }
    w64(A(g) + 0x10f1e4d8, d);
}
static int waves; static uint64_t f_wave(void) { waves++; return 0; }
static uint64_t f_option(void *c, uint64_t x, uint64_t id) { (void)c; (void)x; return (uint32_t)id == 0x45; }
static uint64_t f_pull(void *c, uint64_t d, uint64_t motor, uint64_t e, uint64_t f, uint64_t h, float power, float rate, float from, float to) {
    (void)c; (void)e; (void)f; (void)h; if (d != devs[1] || motor > 1 || power != 0.5f || rate != 0 || from != 0.25f || to != 0.75f) { printf("WRONG TRIGGER %d %f %f %f %f\n", d == devs[1], power, rate, from, to); bad++; }
    pulled++; return 1;
}
static uint64_t row(uint32_t n) { uint64_t a = obj(T_ARR, 0x20 + 8 * 16); *(uint32_t *)(uintptr_t)(a + 0x1C) = n; return a; }
static void feel(void) {
    static int n; static uint64_t info, call; n++;
    if (n == 20) {
        uint64_t o = obj(T_OBSERVER, 0x100), kind = *(uint32_t *)(uintptr_t)(shared(T_P2) + 0x38);
        *(uint32_t *)(uintptr_t)(o + 0x14) = 1; ((void (*)(void *, uint64_t, float))(void *)(g + 0x4f57df0))(ctx, o, 0.016f);
        if (!hidden || *(uint32_t *)(uintptr_t)(shared(T_P2) + 0x38) != kind) { puts("WRONG: PLAYER 2 SEEN BY THE INTERFACE"); bad++; }
        vibs = obj(T_VIBS, 0x100); shaker = obj(T_SHAKER, 0x100); info = obj(T_ASKED, 0x200);
        call = obj(T_CALL, 0x60); w64(call + 0x18, 77);
        uint64_t pm = shared(T_PM), t = row(2); w64(pm + 0x30, t);
        for (int i = 0; i < 2; i++) { uint64_t q = obj(T_FORCE, 0x40); w64(t + 0x20 + 8ull * (uint32_t)i, q); float *f = (float *)(uintptr_t)(q + 0x10); f[0] = 0.5f; f[1] = 0.1f; f[2] = 0.25f; f[3] = 0.75f; }
        ((void (*)(void *, uint64_t))(void *)(g + 0x43f2c30))(ctx, pm);
    }
    if (n == 40) {                              /* one of a shell on the ground, one of player 2 and one of a recording: only player 2 is firing */
        void (*sound)(void *, uint64_t, uint64_t) = (void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x3a837f0);
        uint64_t other = obj(T_GO, 0x100); w64(other + 0x20, 1); w64(other + 0x30, *(uint64_t *)(uintptr_t)(the_go + 0x30)); w64(info + 0xB0, other); sound(ctx, shaker, info);
        w64(info + 0xB0, the_go); sound(ctx, shaker, info);
        *(uint8_t *)(uintptr_t)(info + 0x8F) = 7; ((void (*)(void *, uint64_t))(void *)(g + 0x60aaf80))(ctx, info); w64(info + 0xB8, 77);   /* its number comes later */
        if (*(uint8_t *)(uintptr_t)(info + 0x8F) != (3 | 8)) { puts("WRONG LISTENERS"); bad++; }
        ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x60bc200))(ctx, vibs, call);
    }
    if (n == 60) { printf("vibrations: of the game %d, recordings %d, triggers %d\n", shaken, waves, pulled); fflush(stdout); }
}
static int for_one;                             /* what player 1 gets of what player 2 picks up */
static uint64_t f_into(void *c, uint64_t x, uint64_t i) { (void)c; if (!strcmp(mode, "melee") && *(uint32_t *)(uintptr_t)(i + 0x28) == 800) { *(x == cases[0] ? &for_one : &stored) += 20; return 1; } if (arming()) { if (!nospace++) return 0; if (bagged < 4) bag[bagged++] = i; return 1; } if (casting() || coming_and_going() || !strcmp(mode, "ride")) stored += 20; else if (i != bullet || !x) { puts("WRONG ITEM TAKEN"); bad++; } if (dropped_kind == 800) stored += 20; return 1; }
static uint64_t f_sum(void *c, uint64_t x) { (void)c; return 21 + (uint64_t)(x && x == cases[0] ? for_one : stored); }
static void pick(void) {
    static int step; static uint64_t info, who; if (step == 2) { ((int *)(uintptr_t)hpp2)[5] = 500; step++; } if (step > 1) return;
    if (!info) { info = obj(T_INFO, 0x100); drop_ctx = obj(T_DROP, 0x200); bullet = obj(T_WEAPON, 0x80); who = f_idof(0, shared(T_P2)); }
    dropped_kind = step ? 700 : 800;
    ((void (*)(void *, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t))(void *)(g + 0x43cd400))(ctx, info, who, drop_ctx, (uint64_t)dropped_kind, 0, 0);
    if (left != 10 || stored != 20) { printf("WRONG COUNT AFTER THE PICKUP: %d left, %d taken\n", left, stored); bad++; }
    step++;
}
/* with the options for that: what player 1 picks up is for player 2 too, and an enemy loses half of the health */
static int took;
static uint64_t f_takes(void *c, uint64_t x, uint64_t info) { (void)c; (void)x; took = *(int *)(uintptr_t)(info + 0x88); return 0; }
static void share(void) {
    static int n; if (n++ != 60) return;
    uint64_t enemy = obj(T_SAW, 0x1000), hit = obj(T_HIT, 0x200); int *d = (int *)(uintptr_t)(hit + 0x88);
    ((void (*)(void *, uint64_t, uint64_t, uint64_t, uint64_t))(void *)(g + 0x43ccff0))(ctx, obj(T_INFO, 0x100), f_idof(0, cond), 800, 20);
    void (*takes)(void *, uint64_t, uint64_t) = (void *)(g + 0x23369d0);
    *d = 120; takes(ctx, enemy, hit); printf("an enemy is hit for 120 and loses %d; the hit still says %d\n", took, *d);
    takes(ctx, head_one, hit); if (took != 120) { puts("WRONG: A PLAYER LOSES LESS TOO"); bad++; }
}
/* player 2 gets hurt: by its partner, by an enemy until it falls, by a deadly attack, and by the game's own death */
static uint64_t striker;
static uint64_t f_striker(void) { return striker; }
static uint64_t f_headof(void *c, uint64_t x) { (void)c; if (!head_one) head_one = obj(T_HEAD, 0x1000); return x == cond ? head_one : shared(T_HEAD); }
/* the chainsaw reaches player 2: its behaviour tree must not kill player 1; and the arms of player 2 follow its camera */
static void saw(uint64_t head, uint64_t foe, uint64_t info, void (*hit)(void *, uint64_t, uint64_t)) {
    uint64_t end = obj(T_GOVER, 0x100), arg = obj(T_ARG, 0x40), tree = obj(T_TREE, 0x100), unit = obj(T_STANCE, 0x100);
    w64(tree + 0x10, foe); w64(arg + 0x10, tree);
    ((uint32_t *)(uintptr_t)(end + 0x50))[0] = 1; ((uint32_t *)(uintptr_t)(end + 0x50))[1] = 45;
    hit(ctx, head, info);
    ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x613cd70))(ctx, end, arg);
    if (*(uint32_t *)(uintptr_t)(end + 0x50) != 1 || !*(uint8_t *)(uintptr_t)(end + 0x58)) { puts("WRONG: THE DEADLY ATTACK WENT ON"); bad++; }
    ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x19d64e0))(ctx, cmgr, 45);
    float *r = (float *)(uintptr_t)obj(T_STANCE, 0x40); r[0] = r[1] = 9; w64(unit + 0x60, head);
    ((void (*)(void *, uint64_t, uint64_t, uint64_t))(void *)(g + 0x1d177d0))(ctx, unit, A(&r[0]), A(&r[1]));
    if (r[0] < 0 || r[0] > 1 || r[1] < -1.1f || r[1] > 1 || (r[1] != 0) != (r[0] != 0)) { printf("WRONG STANCE %f %f\n", r[0], r[1]); bad++; }
}
static void f_shortcuts(void *c, uint64_t x, uint64_t p) {     /* the panel of the D-pad is asked for: with the second table, and for whom? */
    (void)c; (void)x; if (*(uint64_t *)(uintptr_t)(guim + 0x70) == first_table) { puts("WRONG TABLE FOR THE D-PAD"); bad++; }
    printf("the panel of the D-pad is asked for, case %s, direction %d, square %d, kind %d, to register %d\n", *(uint64_t *)(uintptr_t)(p + 0x10) ? "there" : "MISSING", *(int *)(uintptr_t)(p + 0x18), *(int *)(uintptr_t)(p + 0x1C), *(int *)(uintptr_t)(p + 0x20), *(int *)(uintptr_t)(p + 0x24));
}
/* the arms and the head of player 2 ask for a camera, which it does not have: the real code, with the one the script lends */
static uint64_t mainc; static float ray[2][3], beside[3], along[3]; static int rays, tips, heads;
static uint64_t f_aimray(void *c, uint64_t x, uint64_t i, const float *a, const float *b) { (void)c; (void)x; (void)i; memcpy(ray[0], a, 12); memcpy(ray[1], b, 12); rays++; return 0; }
static uint64_t f_tip(void *c, uint64_t unit) {
    uint64_t me = *(uint64_t *)(uintptr_t)(shared(T_P2) + 0x190);
    if (me) {
        float *q = (float *)(uintptr_t)(*(uint64_t *)(uintptr_t)(me + 0xD8) + 0x20); memcpy(beside, (void *)(uintptr_t)(me + 0xF0), 12);
        along[0] = -2 * (q[0] * q[2] + q[3] * q[1]); along[1] = -2 * (q[1] * q[2] - q[3] * q[0]); along[2] = 2 * (q[0] * q[0] + q[1] * q[1]) - 1; tips++;
    }
    ((void (*)(void *, uint64_t))(void *)(g + 0x212e1e0))(c, unit); return 0;
}
static uint64_t f_lookat(void *c, uint64_t x, uint64_t q) { (void)c; (void)x; if (*(uint32_t *)(uintptr_t)(q + 0x30) == 4) heads++; return 0; }
static uint64_t f_clone(void *c, uint64_t s) { (void)c; uint64_t o = obj(T_CSTAT, 0x190); memcpy((void *)(uintptr_t)(o + 0x10), (void *)(uintptr_t)(s + 0x10), 0x180); return o; }
static uint64_t f_less(void) { return 0xFFFFFFFF; }
static uint64_t f_holder(void *c, uint64_t go) { return go && go == hat[0] ? f_headof(c, cond) : shared(T_HEAD); }     /* who has the gun, or the lamp */
static void laser(void) {                                    /* and the laser of its gun: from the same place and in the same direction */
    static uint64_t gun; static int n; if (!gun) { gun = obj(T_GUN, 0x200); w64(gun + 0x60, the_go); w64(gun + 0x68, shared(T_GEAR)); w64(gun + 0x190, obj(T_ARG, 0x80)); *(float *)(uintptr_t)(gun + 0x198) = 40; }
    int was = rays; ((void (*)(void *, uint64_t))(void *)(g + 0x49154d0))(ctx, gun);
    if (*(uint64_t *)(uintptr_t)(shared(T_P2) + 0x190)) { puts("WRONG: A CAMERA WAS LEFT TO PLAYER 2 BY ITS LASER"); bad++; }
    if (rays == was) return;
    for (int i = 0; i < 3; i++) if (__builtin_fabsf(ray[0][i] - beside[i]) > 1e-3f || __builtin_fabsf(ray[1][i] - ray[0][i] - 40 * along[i]) > 2e-2f) {
        static int m; if (m++ < 3) printf("WRONG: THE LASER POINTS ELSEWHERE: from %f, wanted %f, towards %f, wanted %f\n", ray[0][i], beside[i], (ray[1][i] - ray[0][i]) / 40, along[i]); bad++; }
    if (++n == 100) puts("the laser of player 2 ends at what is under its crosshair");
}
/* The quick turn of player 2 while it runs, with the code of the game: the stick points at the camera, camera 2 goes round and the character goes on the same way until the stick moves. */
static float pushed[2];
static void f_stickof(float *to, void *c, uint64_t cmd, uint32_t what) { (void)c; (void)cmd; (void)what; to[0] = pushed[0]; to[1] = pushed[1]; }
static uint64_t f_options(void *c, uint64_t o, uint32_t id) { (void)c; (void)o; return id == 0x3A ? 2 : 0; }
static uint64_t f_common(void) { static uint64_t o; if (!o) { o = obj(T_ARG, 0x400); *(float *)(uintptr_t)(o + 0x3B0) = 30; } return o; }
static void quick(uint64_t head) {
    static uint64_t act; static int n; static float way[3], best = -1; uint64_t p2 = shared(T_P2), was = *(uint64_t *)(uintptr_t)(p2 + 0x270);
    float *walks = (float *)(uintptr_t)(p2 + 0xF0), *asks = (float *)(uintptr_t)(head + 0xE0); uint8_t *keeps = (uint8_t *)(uintptr_t)(head + 0x4EA);
    void (*move)(void *, uint64_t) = (void *)(g + 0x3ac35c0), (*start)(void *, uint64_t, uint64_t) = (void *)(g + 0x51d1630);
    if (!act) {
        w64(A(g) + 0x10f19028, A(types_at) + T_P2 * 0x48ull); w64(A(g) + 0xc70ee48, A(atan2f)); w64(head + 0xC0, obj(T_ARG, 0x40));
        act = obj(T_QUICK, 0x80); w64(act + 0x20, head); w64(act + 0x30, obj(T_ARG, 0x40)); *(float *)(uintptr_t)(act + 0x38) = 45; *(float *)(uintptr_t)(act + 0x3C) = 0.3f;
    }
    n++;
    if (n < 300 || n > 420) return;
    float flat = sqrtf(along[0] * along[0] + along[2] * along[2]), now = (way[0] * along[0] + way[2] * along[2]) / flat;
    for (int i = 0; i < 3; i++) asks[i] = i == 1 ? 0 : -along[i] / flat;       /* what the stick says against camera 2 as it is now */
    if (n == 300) {
        pushed[0] = 0; pushed[1] = -1;
        for (int i = 0; i < 3; i++) walks[i] = way[i] = asks[i];
        w64(p2 + 0x270, 0x10); start(ctx, act, obj(T_ARG, 0x40)); w64(p2 + 0x270, was);
        if (*keeps != 1) { puts("WRONG: THE QUICK TURN OF PLAYER 2 DOES NOT KEEP ITS WAY"); bad++; }
        return;
    }
    if (now > best) best = now;
    if (n == 420) { pushed[1] = 1; move(ctx, head); if (*keeps || walks[0] != asks[0] || walks[2] != asks[2]) { puts("WRONG: PLAYER 2 GOES ON THE SAME WAY FOR EVER"); bad++; } else if (best > .95f) puts("a quick turn of player 2 while it runs: camera 2 goes round to where it runs, and it goes on the same way until the stick moves"); else { printf("WRONG: CAMERA 2 DID NOT GO ROUND: %f\n", best); bad++; } return; }
    move(ctx, head);
    if (walks[0] != way[0] || walks[2] != way[2]) { static int m; if (!m++) puts("WRONG: PLAYER 2 CHANGED ITS WAY DURING A QUICK TURN"); bad++; }
}
/* In a dark place each lamp finds it out with the code of the game, which then asks for its owner to be told: it has to be the one that carries it. And the soft light that goes with a camera
   is placed by the code of the game: the one of player 2, with the camera that the script lends. */
static uint64_t carrier[2]; static int told[2][2], table_told, puts_soft; static float soft_at[3], soft_turned[4]; static uint32_t soft_on = 9;
static uint64_t f_bodyof(void *c, uint64_t x) {
    static uint64_t same_one; (void)c; if (strcmp(mode, "aim")) { if (!same_one) same_one = obj(T_CBODY, 0x1000); return same_one; }
    int i = x != cond; if (!carrier[i]) carrier[i] = obj(T_PBODY, 0x1000); return carrier[i];
}
static uint64_t f_ctxof(void *c, uint64_t x) { (void)c; return head_one && x == head_one && !strcmp(mode, "aim") ? cond : shared(T_P2); }
static uint64_t f_dark(void *c, uint64_t b) { (void)c; told[b == carrier[1]][1]++; return 0; }
static uint64_t f_bright(void *c, uint64_t b) { (void)c; told[b == carrier[1]][0]++; return 0; }
static uint64_t f_bykind(void) { table_told++; return 0; }
static uint64_t f_putsoft(void *t, const float *v) { (void)t; memcpy(soft_at, v, 12); puts_soft++; return 0; }
static uint64_t f_turnsoft(void *t, const float *q) { (void)t; memcpy(soft_turned, q, 16); return 0; }
static uint64_t f_state(void *c, uint64_t x, uint64_t o, uint32_t update, uint32_t draw) { (void)c; (void)x; (void)o; (void)update; soft_on = draw; return 0; }
static uint64_t f_outof(void *c, uint64_t x) { (void)c; return *(uint32_t *)(uintptr_t)(x + 0x13C); }
static void f_outto(void *c, uint64_t x, uint32_t v) { (void)c; *(uint32_t *)(uintptr_t)(x + 0x13C) = v; }
static uint64_t f_zero(void) { return 0; }
static void slots(uint64_t o, void *f) {                      /* an object whose virtual methods, of the engine and of the game, are all f */
    uint64_t *vt = (uint64_t *)calloc(0x60, 8) + 4, *own = calloc(0x60, 8), was = **(uint64_t **)(uintptr_t)o; for (int i = 0; i < 0x50; i++) own[i] = vt[i] = A(f);
    vt[0] = was; vt[-2] = A(own); w64(o, A(vt));
}
static void lights(void) {
    static uint64_t lamp[2], over[2], soft[2], shine[2]; static int n, turns[2][2], frames, left; if (!equipped || !carrier[1] || !*(uint64_t *)(uintptr_t)(mainc + 0x10)) return;
    if (!lamp[0]) {
        uint64_t zone = obj(T_ARG, 0x80), busy = obj(T_PCAM, 0x600), one = *(uint64_t *)(uintptr_t)(*(uint64_t *)(uintptr_t)(shared(T_P2) + 0x258) + 0x10);
        w64(zone + 0x10, 1); w64(zone + 0x58, obj(T_ARG, 0x40)); w64(A(g) + 0x10f336d8, obj(T_ARG, 0x40)); slots(busy, f_zero); w64(busy + 0x10, 1); w64(mainc + 0x88, busy);
        if (!*(uint64_t *)(void *)(g + 0x10f23a90)) w64(A(g) + 0x10f23a90, obj(T_ARG, 0x60));
        float *m = (float *)(uintptr_t)(mainc + 0xF0); m[0] = 7; m[1] = 8; m[2] = 9; m[4] = m[5] = m[6] = 0; m[7] = 1;
        for (int i = 0; i < 2; i++) {
            uint64_t all = obj(T_ARR, 0x60), hits = obj(T_ARG, 0x60), go = obj(T_GO, 0x100); hat[i] = obj(T_GO, 0x100); w64(hat[i] + 0x20, 1);
            lamp[i] = obj(T_FLASH, 0x200); slots(lamp[i], f_zero); over[i] = obj(T_LIST, 0x40); w64(over[i] + 0x10, all); w64(all + 0x18, 1ull << 32); w64(all + 0x20, zone); w64(hits + 0x10, 1); *(uint8_t *)(uintptr_t)(hits + 0x30) = 1;
            w64(lamp[i] + 0x10, hat[i]); w64(lamp[i] + 0x88, over[i]); w64(lamp[i] + 0xA0, hat[i]); *(uint32_t *)(uintptr_t)(lamp[i] + 0xA8) = 100000; w64(lamp[i] + 0xB8, hits); *(uint8_t *)(uintptr_t)(lamp[i] + 0xC0) = 1;
            soft[i] = obj(T_SOFT, 0x200); shine[i] = obj(T_LIGHT, 0x200); w64(go + 0x20, 1); w64(shine[i] + 0x10, go); *(uint32_t *)(uintptr_t)(shine[i] + 0x13C) = 31; w64(soft[i] + 0x10, i ? one : the_go); w64(soft[i] + 0x58, shine[i]);
            float *off = (float *)(uintptr_t)(soft[i] + 0x80); off[2] = -2; off[7] = 1;      /* two metres ahead of the camera, turned as it is */
        }
        w64(soft[0] + 0xA0, mainc);
        w64(f_headof(NULL, cond) + 0x10, the_go);
    }
    n++;
    for (int i = 0; i < 2; i++) {                             /* each of them goes in and out at its own time */
        int in = n / (i ? 70 : 110) & 1, was = *(uint8_t *)(uintptr_t)(lamp[i] + 0x98); if (in != was) turns[i][in]++;
        *(uint32_t *)(uintptr_t)(over[i] + 0x18) = (uint32_t)in; ((void (*)(void *, uint64_t))(void *)(g + 0x2416fe0))(ctx, lamp[i]);
        if (told[i][0] != turns[i][0] || told[i][1] != turns[i][1]) { static int m; if (m++ < 3) printf("WRONG: THE LAMP OF PLAYER %d WENT IN %d TIMES AND OUT %d, AND ITS OWNER WAS TOLD %d AND %d\n", i + 1, turns[i][1], turns[i][0], told[i][1], told[i][0]); bad++; }
    }
    if (table_told) { static int m; if (!m++) puts("WRONG: THE GAME LOOKED FOR SOMEBODY OF THAT KIND"); bad++; }
    if (n == 600) printf("the lamps of the two players: each owner was told in time, %d and %d times\n", told[0][0] + told[0][1], told[1][0] + told[1][1]);
    /* what the script did with the one of player 2 in the frame before */
    if (n > 1 && puts_soft) {
        for (int i = 0; i < 3; i++) if (__builtin_fabsf(soft_at[i] - beside[i] - 2 * along[i]) > .6f) left++;       /* the arms measure from beside the camera and not from it */
        if (soft_on == 1) frames++;
    }
    if (*(uint64_t *)(uintptr_t)(soft[1] + 0xA0)) { puts("WRONG: THE SOFT LIGHT OF PLAYER 2 KEPT THE CAMERA"); bad++; }
    puts_soft = 0; soft_on = 9; ((void (*)(void *, uint64_t))(void *)(g + 0x4637ca0))(ctx, soft[0]);
    if (soft_on != 1 || soft_at[0] != 7 || soft_at[1] != 8 || soft_at[2] != 7) { static int m; if (!m++) printf("WRONG: THE SOFT LIGHT OF PLAYER 1 IS AT %f %f %f, %u\n", soft_at[0], soft_at[1], soft_at[2], soft_on); bad++; }
    puts_soft = 0; soft_on = 9; ((void (*)(void *, uint64_t))(void *)(g + 0x4637ca0))(ctx, soft[1]);
    if (n == 800) {
        printf("the soft light of player 2 was on and with camera 2 in %s frames, away from it in %d; outputs %u and %u\n", frames > 500 ? "all" : "TOO FEW", left, *(uint32_t *)(uintptr_t)(shine[0] + 0x13C), *(uint32_t *)(uintptr_t)(shine[1] + 0x13C));
        if (frames <= 500) printf("only %d\n", frames);
    }
}
static void aims(uint64_t head) {
    static uint64_t unit, eyes; static int n; uint64_t one = 1ull << 32 | 1, p2 = shared(T_P2);
    if (!unit) {
        static uint64_t vt[0x100]; for (int i = 0; i < 0x100; i++) vt[i] = A(f_less);
        w64(*(uint64_t *)(uintptr_t)head - 0x10, A(vt)); w64(head + 0x10, the_go); w64(head + 0xA4, one); w64(head + 0x50, p2);
        w64(A(g) + 0x10f191f8, A(types_at) + T_P2 * 0x48ull); w64(A(g) + 0x10f19208, A(types_at) + T_HEAD * 0x48ull); w64(A(g) + 0x10f1a588, A(types_at) + T_PCAM * 0x48ull); w64(A(g) + 0x10f68da8, A(types_at));
        uint64_t all = obj(T_ARR, 0x60), far = obj(T_ARG, 0x40), book = obj(T_ARG, 0x100);
        w64(all + 0x18, 5ull << 32); w64(all + 0x20, obj(T_PCAM, 0x600)); w64(mainc + 0x10, the_go); w64(mainc + 0x98, all); w64(mainc + 0xD8, obj(T_CSTAT, 0x190)); w64(mainc + 0xE0, eye);
        unit = obj(T_STANCE, 0x200); *(uint32_t *)(uintptr_t)(unit + 0x1C) = 1; w64(unit + 0x60, head); w64(unit + 0x90, obj(T_ARG, 0x80)); w64(unit + 0xB8, far);
        ((float *)(uintptr_t)(far + 0x10))[0] = 4; ((float *)(uintptr_t)(far + 0x10))[1] = 26;
        eyes = obj(T_LOOK, 0x200); w64(eyes + 0x88, head); w64(eyes + 0x90, obj(T_ARG, 0x80)); w64(eyes + 0x68, book); w64(book + 0x80, obj(T_TABLE, 0x80));
    }
    int was = rays, had = tips, saw = heads;
    ((void (*)(void *, uint64_t, float))(void *)(g + 0x212aa20))(ctx, unit, 0.016f);
    ((void (*)(void *, uint64_t))(void *)(g + 0x40a48c0))(ctx, eyes);
    if (*(uint64_t *)(uintptr_t)(p2 + 0x190)) { puts("WRONG: A CAMERA WAS LEFT TO PLAYER 2"); bad++; }
    if (rays != was + 2) { puts("WRONG: THE ARMS DID NOT LOOK"); bad++; }
    if (tips == had) return;                    /* the first frame, before there is anything to lend */
    for (int i = 0; i < 3; i++) if (__builtin_fabsf(ray[0][i] - beside[i]) > 1e-3f || __builtin_fabsf(ray[1][i] - ray[0][i] - 30 * along[i]) > 1e-2f) {
        static int m; if (m++ < 3) printf("WRONG: THE ARMS LOOK ELSEWHERE: from %f, wanted %f, towards %f, wanted %f\n", ray[0][i], beside[i], (ray[1][i] - ray[0][i]) / 30, along[i]); bad++; }
    if (heads != saw + 1) { puts("WRONG: THE HEAD DID NOT LOOK"); bad++; }
    laser(); quick(head);
    if (++n == 100) printf("the arms of player 2 measure from %.2f %.2f %.2f towards %.3f %.3f %.3f, as its camera; its head looks there too\n", ray[0][0], ray[0][1], ray[0][2], along[0], along[1], along[2]);
}
static void enemies(uint64_t head) {
    static uint64_t info, foe, dead; static int step, wait; if (!step && !strcmp(mode, "fatal")) step = 5; if (!step && !strcmp(mode, "mortal")) step = 8; if (!step && !strcmp(mode, "sawn")) step = 12; if (casting()) { static int n; if (n++ == 100) { ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x874910))(ctx, cmgr, obj(T_SAVED, 0x40)); ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x2111ba0))(ctx, cmgr, obj(T_LOADED, 0x40)); } return; } if (!step && !strcmp(mode, "first")) step = 20;
    if (arming()) { arms(); return; }
    if (!strcmp(mode, "signs")) { signs(); return; }
    if (!strcmp(mode, "twin")) {
        static uint64_t o, icon; if (!o) { o = obj(T_OBSERVER, 0x100); sighter = obj(T_AIMUNIT, 0x100); }
        w64(sighter + 0x18, head); w64(shared(T_P2) + 0x270, 0x105); ((void (*)(void *, uint64_t))(void *)(g + 0x1d972c0))((void *)(uintptr_t)o, sighter); w64(shared(T_P2) + 0x270, 1);
        ((void (*)(void *, uint64_t, float))(void *)(g + 0x4f57df0))(ctx, o, 0.016f);
        static int flicked; if (++flicked == 900) ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x3aa91b0))(ctx, head, 1);
        if (*(uint64_t *)(uintptr_t)(guim + 0x70) != first_table) { puts("WRONG TABLE LEFT IN PLACE"); bad++; }
        if (!icon && panel_icon) { icon = panel_icon; uint64_t q = obj(T_ICONP, 0x60); float *p = (float *)(uintptr_t)(q + 0x20); p[0] = 2.15f; p[1] = -1.4f; p[2] = 23; w64(icon + 0x1E8, q); *(uint32_t *)(uintptr_t)(icon + 0x8C) = 2; w64(icon + 0xB0, obj(T_PLATE, 0x200)); }
        if (icon) { ((void (*)(void *, uint64_t))(void *)(g + 0x2a8ffc0))(ctx, icon); float *p = (float *)(uintptr_t)(*(uint64_t *)(uintptr_t)(icon + 0x1E8) + 0x20); if (p[0] != 2.15f || p[1] != -1.4f || p[2] != 23) { puts("WRONG PLACE LEFT IN THE ICON"); bad++; } }
        return;
    }
    if (!strcmp(mode, "feel")) { feel(); return; }
    if (!strcmp(mode, "aim")) { aims(head); return; }
    if (!strcmp(mode, "melee")) { kick(head); pick(); share(); return; }
    if (!strcmp(mode, "grab")) { if (calls > 2420) grabbed(head); return; }
    int *h = (int *)(uintptr_t)(hpp2 + 0x10); uint8_t *flags = (uint8_t *)(uintptr_t)(hpp2 + 0x18);
    if (!info) { info = obj(T_HIT, 0x200); foe = obj(T_GO, 0x100); w64(foe + 0x20, 1); w64(foe + 0x30, *(uint64_t *)(uintptr_t)(the_go + 0x30)); dead = obj(T_DEAD, 0x200); w64(dead + 0x20, head); }
    if (flags[0] || !flags[2]) { static int n; if (n++ > 400) { puts("WRONG PROTECTION OF PLAYER 2"); bad++; } }
    if (h[1] < 1) { puts("WRONG: PLAYER 2 WITHOUT HEALTH"); bad++; }
    void (*hit)(void *, uint64_t, uint64_t) = (void *)(g + 0x3ab5450);
    if (wait-- > 0) return;
    wait = 30;
    if (step == 0) { striker = the_go; hit(ctx, head, info); striker = foe; step = 1; }
    else if (step < 5) { if (flags[1]) return; hit(ctx, head, info); h[1] = h[1] > 300 ? h[1] - 300 : 1; step++; }      /* the real one stops at 1 */
    else if (step == 5) { if (flags[1] || h[1] < 400) return; ((void (*)(void *, uint64_t, uint64_t, uint64_t))(void *)(g + 0x3a8c0c0))(ctx, head, 4, 0); step++; wait = 100; }
    else if (step == 6) { if (flags[1] || h[1] < 400) return; ((int *)hp)[1] -= 200; step++; }
    else if (step == 7) { ((int *)hp)[1] += 200; step = 9; }
    else if (step == 8) { if (flags[1] || h[1] < 400) return; hit(ctx, head, info); ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x3a98bd0))(ctx, head, info); ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x19d64e0))(ctx, cmgr, 47); step = 10; wait = 100; }
    else if (step == 10 && !strcmp(mode, "mortal")) { if (flags[1] || h[1] < 400) return; saw(head, foe, info, hit); step = 11; wait = 100; }
    else if (step == 11) { if (h[1] < 400) return; for (int i = 0; i < 2; i++) ((void (*)(void *, uint64_t, uint64_t, uint64_t))(void *)(g + 0x19d5fd0))(ctx, cmgr, 1, 45); step = 13; }     /* its request comes when player 2 is up again */
    else if (step == 12) { if (flags[1] || h[1] < 400) return; for (int i = 0; i < 2; i++) ((void (*)(void *, uint64_t, uint64_t, uint64_t))(void *)(g + 0x3e663e0))(ctx, obj(T_SAW, 0x1000), the_go, i ? 0x9aa2cece : 0xd0c3ecbc); step = 10; wait = 100; }
    else if (step == 9) { if (flags[1] || h[1] < 400) return; ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x34f88c0))(ctx, dead, 0); ((void (*)(void *, uint64_t, uint64_t, uint64_t))(void *)(g + 0x19d5fd0))(ctx, cmgr, 0, 0); step++; }
    /* player 1 falls and is lifted, a trap asks for its death, and then both fall */
    int *one = (int *)hp; uint8_t *of = (uint8_t *)hp + 8;
    if (step >= 20 && step < 24 && one[1] > 0 && !of[2]) { puts("WRONG PROTECTION OF PLAYER 1"); bad++; }
    if (step == 20) { hit(ctx, head_one, info); one[1] = 1; step++; }
    else if (step == 21) { if (of[1] || one[1] < 400) return; ((void (*)(void *, uint64_t, uint64_t, uint64_t))(void *)(g + 0x3a8c0c0))(ctx, head_one, 6, 0); step++; }
    else if (step == 22) { if (of[1]) { puts("WRONG: THE TRAP WAS HELD BACK"); bad++; } one[1] = 1; wait = 10; step++; }
    else if (step == 23) { h[1] = 1; wait = 20; step++; }
}
static uint64_t look[2];                                    /* a component that has not started yet, and one that has */
static void coop(void) {                                     /* what the game would call by itself */
    static uint64_t head; if (!asked || !same[T_HEAD]) return;
    if (!act) { head = same[T_HEAD]; act = obj(T_ACT, 0x200); w64(act + 0x68, head); }
    uint32_t which = 4 + (calls & 1); memcpy((void *)(uintptr_t)(act + 0x70), &which, 4); w64(act + 0x20, 0);
    ((void (*)(void *, uint64_t))(void *)(g + 0x23e3620))(ctx, act);
    if (equipped) shoot(head);
    if (equipped && calls > 2200 && region_w < 1) enemies(head);
    shapes();
    static uint64_t box, id; if (!box && equipped) {                     /* the inventories of player 2 come and go */
        box = obj(T_CASE, 0x200); id = obj(T_ID, 0x100); w64(box + 0x58, shared(T_P2));
        ((void (*)(void *, uint64_t, uint64_t, uint64_t))(void *)(g + 0x27a49c0))(ctx, cmgr, id, box);
        ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x27a4b10))(ctx, cmgr, id);
    }
    if (!keys) { keys = obj(T_KEYS, 0x100); for (int i = 0; i < 2; i++) cmd[i] = obj(T_CMD, 0x100); }
    for (uint64_t u = 0; u < 2; u++) ((void (*)(void *, uint64_t, uint64_t, uint64_t))(void *)(g + 0x29de830))(ctx, cmd[u], keys, u);
    float *d = (float *)(uintptr_t)(act + 0x30); double l = d[0] * d[0] + d[1] * d[1] + d[2] * d[2];
    if (*(uint8_t *)(uintptr_t)(act + 0x20) && (l < .98 || l > 1.02)) { puts("DIRECTION IS NOT A UNIT VECTOR"); bad++; }
    ((void (*)(void *, uint64_t, uint64_t))(void *)(g + 0x2338190))(ctx, head, act);
    if (!look[0]) { look[0] = obj(T_LOOK, 0x200); look[1] = obj(T_LOOK, 0x200); w64(look[1] + 0x88, obj(T_HEAD, 0x1000)); }
    ((void (*)(void *, uint64_t))(void *)(g + 0x40a48c0))(ctx, look[calls % 50 != 0]);      /* the real one: crashes without its character */
    uint64_t arr = *(uint64_t *)(uintptr_t)(plist + 0x10); w64(arr + 0x20, shared(T_P2)); w64(arr + 0x28, cond);
    ((void (*)(void *, uint64_t))(void *)(g + 0x19d0320))(ctx, cmgr);
    if (*(uint64_t *)(uintptr_t)(arr + 0x20) != cond) { static int n; if (n++ > 400) { puts("PLAYER 2 IS FIRST IN THE LIST"); bad++; } }
}
static void spare(uint8_t *real, uint64_t at, int deep) {
    if (at >= TEXT_END || real[at] || !deep) return;
    real[at] = 1;
    for (uint64_t i = at; i < at + 0x180; i++) if ((g[i] & 0xFE) == 0xE8) { int32_t d; memcpy(&d, g + i + 1, 4); spare(real, i + 5 + (int64_t)d, deep - 1); }
}
/* Replacement functions live far away: they are reached through a jump placed right after the executable. */
static uint8_t *stub;
static void point(uint8_t *mt, uint32_t m, void *f) {
    jump((uint64_t)(stub - g), f);
    int32_t e = (int32_t)((int64_t)(stub - g) - (int64_t)ENC_BASE); stub += 16;
    memcpy(mt + m * 12ull + 8, &e, 4);
}
static void redirect(uint8_t *mt) {
    static const uint8_t nada[] = {0xB8,0,0,0,0,0x0F,0x1F,0x00,0xC3};
    uint8_t *real = calloc(1, 0xadd0000), *keep = calloc(1, 0xadd0000);      /* also what those functions call internally */
    stub = g + 0x111e0000; jump((uint64_t)(stub - g), f_nada);
    int32_t zero = (int32_t)((int64_t)(stub - g) - (int64_t)ENC_BASE); stub += 16;
    for (char *r = getenv("REAL"); r && *r; r = strchr(r, ',') ? strchr(r, ',') + 1 : "") { uint64_t a = strtoull(r, NULL, 16); keep[a] = 1; spare(real, a, 5); }
    keep[UPDATE_AT] = 1;
    static const uint32_t aim[] = {0x2416fe0, 0x4637ca0, 0x212aa20, 0x212e1e0, 0x27dea00, 0x6aea180, 0x64f37e0, 0x49154d0, 0x51d1630, 0x3ac3870, 0x3ac35c0};       /* the arms of a player, from the camera to the ray; a part of a gun; its laser; a quick turn */
    for (unsigned i = 0; i < sizeof aim / sizeof *aim; i++) keep[aim[i]] = 1;
    for (uint32_t i = 0; i < N_METH; i++) {
        int32_t e; memcpy(&e, mt + i * 12ull + 8, 4);
        if (!e) continue;
        uint64_t v = ENC_BASE + (int64_t)e;
        if (v >= TEXT_END || keep[v]) continue;
        /* the rest stay in place, empty: they can be hooked, and shared ones remain shared */
        if (real[v]) memcpy(mt + i * 12ull + 8, &zero, 4); else memcpy(g + v, nada, sizeof nada);
    }
    const struct { uint32_t m; void *f; } to[] = {{M_CHAR, f_char}, {M_PAD, f_pad}, {M_SUB, f_sub}, {M_STR, f_same}, {M_TNAME, f_tname}};
    for (size_t j = 0; j < 5; j++) if (to[j].m) point(mt, to[j].m, to[j].f);
    /* FIXED: "method:oTYPE" always the same object, "vN" a number, "nTYPE" a new object each time (local) */
    for (int i = 0; i < 4; i++) { if (i < 3) pad[i] = obj(T_PAD, 0x200); dlist[i] = obj(T_DEVS, 0x40); devs[i] = obj(T_DEV, 0x200); }
    places();
    given_to[0] = pad[0]; if (headset()) { given_to[1] = pad[2]; given_to[2] = pad[1]; }
    uint8_t *made = mmap(NULL, 65536, 7, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    for (char *f = getenv("FIXED"); f && *f; f = strchr(f, ',') ? strchr(f, ',') + 1 : NULL) {
        unsigned m, v; char k;
        if (sscanf(f, "%u:%c%u", &m, &k, &v) != 3) break;
        uint64_t x = k == 'o' ? v == T_GO ? the_go : obj(v, 0x1000) : v; void *at = made;
        if (k == 'a') { x = obj(T_ARR, 0x40); w64(x + 0x10, A(types_at) + v * 0x48ull); w64(x + 0x18, 1ull << 32); w64(x + 0x20, obj(v, 0x1000)); }   /* one-element list */
        if (k == 'a' && v == T_FICON) panel_icon = *(uint64_t *)(uintptr_t)(x + 0x20);
        if (k == 'o' && v == T_CAMERA) eye = x;
        if (k == 'o' && v == T_MAINC) mainc = x;
        if (k == 'o' && v == T_GUIM) { guim = x; if (!strcmp(mode, "twin")) w64(x + 0x70, first_table = obj(T_TABLE, 0x80)); }
        if (k == 'o' && v == T_RECOIL) { float *r = (float *)(uintptr_t)(x + 0x18); r[0] = -1; r[1] = 2; r[2] = 3; r[3] = 1; r[6] = 0.4f; r[7] = 0.1f; }
        if (k == 'o' && v == T_SHARP) sharp_s = x;
        if (k == 'o' && v == T_COLOR) w64(x + 0x18, obj(v, 0x100));
        if (k == 's') x = shared(v);
        if (k == 'd') x = obj(T_GO, 0x100);                  /* an object of its own */
        if (k == 'n') at = f_new;
        else if (k == 'r') at = f_ask;
        else if (k == 'z') at = f_drop;
        else if (k == 'q') at = f_ctx;
        else if (k == 'c') at = f_comp;
        else if (k == 'w') at = f_vec;
        else if (k == 'l') { static void *const L[] = {f_padat, f_uid, f_devs, f_dev, f_native, f_link, f_button, f_feed, f_open, f_case, f_save, f_twin, f_apply, f_equip, f_view, f_find, f_scale, f_rescale, f_cast, f_ray, f_hit, f_hand, f_gasp, f_gfov, f_sasp, f_sfov, f_last, f_region, f_measure, f_icon, f_striker, f_headof, f_place, f_foectx, f_foes, f_foecount, f_foeat, f_check, f_kindof, f_making, f_left, f_minus, f_into, f_sum, f_costumes, f_refitem, f_path, f_howmany, f_cures, f_bagsize, f_bagitem, f_itemid, f_weapon, f_bagslot, f_option, f_pull, f_control, f_iconset, f_curve, f_shaken, f_userof, f_idof, f_clone, f_change, f_contacts, f_padcount, f_padkind, f_shopitem, f_mount, f_mounted, f_bodyof, f_ctxof, f_outof, f_outto, f_restrict, f_sharp}; at = L[v]; }
        else if (k == 'h') at = f_addchild;
        else if (k == 'p') at = f_prio;
        else { made[0] = 0x48; made[1] = 0xB8; memcpy(made + 2, &x, 8); made[10] = 0xC3; made += 16; }
        if (at == f_measure) {                               /* in its place and with a normal start, because it is hooked */
            uint8_t code[] = {0x55,0x48,0x89,0xE5,0x41,0x57,0x41,0x56, 0x48,0xB8,0,0,0,0,0,0,0,0, 0xFF,0xD0, 0x41,0x5E,0x41,0x5F,0x5D,0xC3};
            memcpy(code + 10, &at, 8); memcpy(g + 0x3fbd310, code, sizeof code); update_at = A(g) + 0x3fbd310;
            at = f_area; memcpy(code + 10, &at, 8); memcpy(g + 0x4ea58e0, code, sizeof code); continue;
        }
        if (at == f_check) {                                 /* PlayerTargetSelector.checkTargetType: the same */
            uint8_t code[] = {0x55,0x48,0x89,0xE5,0x41,0x57,0x41,0x56, 0x48,0xB8,0,0,0,0,0,0,0,0, 0xFF,0xD0, 0x41,0x5E,0x41,0x5F,0x5D,0xC3};
            memcpy(code + 10, &at, 8); memcpy(g + 0x5b13be0, code, sizeof code); continue;
        }
        point(mt, m, at);
    }
    w64(A(g) + 0xc70f938, A(memcpy));                        /* the game's import, used by the wrappers that return a structure */
    if (the_go) {                                            /* the ones the script hooks and that need more of the game than there is here */
        static const struct { uint32_t at; void *to; } own[] = {{0x4f57df0, f_observer}, {0x87d100, f_busy}, {0x60b8b80, f_shake}, {0x3a837f0, f_sound}, {0x60aaf80, f_nothing}, {0x7e45680, f_output}, {0x60bc200, f_wave}, {0x43f2c30, f_nothing}, {0x289ee90, f_iconasked}, {0x2a8ffc0, f_iconlate}, {0x1d972c0, f_sighted}, {0x3aa91b0, f_nothing}, {0x1e1a510, f_shortcuts}, {0x64f53d0, f_fired}, {0x4e9ebc0, f_shakeasked}, {0x3c1b490, f_nothing}, {0x2d19b50, f_nothing}, {0x212b330, f_tip}, {0x27c1600, f_aimray}, {0x61745a0, f_lookat}, {0x29df150, f_stickof}, {0x4679a20, f_options}, {0x50c3620, f_common},
            {0x21b41c0, f_slotof}, {0x493e650, f_gunof}, {0x2afb490, f_weaponof}, {0x4609e40, f_nothing}, {0x4982f90, f_nothing}, {0x3c37250, f_holder},
            {0x2d1b8c0, f_dark}, {0x2d1bc50, f_bright}, {0x4e7cea0, f_bykind}, {0x6a67ce0, f_putsoft}, {0x6a68db0, f_turnsoft}, {0x48f7f40, f_state}, {0x69b5360, f_zero}, {0x43ccff0, f_nothing}, {0x214d900, f_decide}, {0x23369d0, f_takes}};
        for (unsigned i = 0; i < sizeof own / sizeof *own; i++) {
            if (own[i].at == 0x23369d0 && strcmp(mode, "melee")) continue;
            uint8_t code[] = {0x55,0x48,0x89,0xE5,0x41,0x57,0x41,0x56, 0x48,0xB8,0,0,0,0,0,0,0,0, 0xFF,0xD0, 0x41,0x5E,0x41,0x5F,0x5D,0xC3};
            memcpy(code + 10, &own[i].to, 8); memcpy(g + own[i].at, code, sizeof code);
        }
    }
    uint64_t *all = calloc(N_TYPES, 8);
    for (uint32_t i = 0; i < N_TYPES; i++) { all[i] = obj(T_RT, 0x100); w64(all[i] + 0xF0, i); }
    w64(A(g) + 0x10f68d00, A(all));
}
static void load_live(const char *p) {
    DumpHeader h; FILE *f = fopen(p, "rb");
    if (!f || fread(&h, sizeof h, 1, f) != 1) { puts("could not open LIVE"); _exit(97); }
    uint8_t *t = g + TDB_AT;
    if (fread(t, 1, h.size, f) != h.size) _exit(97);
    fclose(f); mapped = h.mapbase;
    for (unsigned o = 0x58; o <= 0xE0; o += 8) { uint64_t v; memcpy(&v, t + o, 8); if (v >= h.tdb) { v -= h.tdb; memcpy(t + o, &v, 8); } }
    uint64_t mo, to; memcpy(&mo, t + 0x70, 8); memcpy(&to, t + 0x60, 8);
    for (uint32_t i = 0; i < N_TYPES; i++) memset(t + to + i * 0x48ull + 0x40, 0, 8);
    static const uint32_t start[][2] = {{T_SAVE, 0x10}, {T_SLOT, 0x10}, {T_POOLED, 0x10}, {T_WINDOW, 0x10}, {T_CONTROL, 0x50}};
    for (unsigned i = 0; i < sizeof start / sizeof *start; i++) {                            /* where the fields of these start, as the running game knows it */
        int32_t *vt = calloc(8, 8); vt[6] = (int32_t)start[i][1]; uint64_t v = A(vt + 8); memcpy(t + to + start[i][0] * 0x48ull + 0x40, &v, 8);
    }
    objects();
    redirect(t + mo);
}
static void *loop(void *x) {
    (void)x;
    double (*f)(long, long, long, long, long, long, double, double) = (void *)(g + UPDATE_AT);
    my_ctx = ctx; ctx[0x60 / 8] = A(heap0);
    ctx[0x50 / 8] = A(frame);
    long c = (long)A(ctx);
    for (long i = 1;; i++) {
        double r = f(c, 2, 3, 4, 5, 6, 1.5, i);
        if (r != (double)(c + 20) + 1.5 + i) bad++;
        if (frame[3]) { bad++; frame[3] = 0; }          /* the core must clean up its own exceptions */
        if (cond_slot && i == 1500 && strcmp(mode, "noplayer")) { w64(cond_slot, cond); *cm_count = 1; }
        if (hp && i == 2400 && !strcmp(mode, "blow")) ((void (*)(void *, uint64_t, int))(void *)(g + 0x8170a0))(ctx, A(hp) - 0x10, 350);
        coop();
        if (update_at) camera();
        sharpen();
        if (update_at && (headset() || !strcmp(mode, "aim")) && asked && calls % 400 == 200) parts();
        if (keys && (f_busy() || stopping())) for (uint64_t u = 0; u < 2; u++) ((void (*)(void *, uint64_t, uint64_t, uint64_t))(void *)(g + 0x29de830))(ctx, cmd[u], keys, u);      /* player 2 is not there, and the game goes on asking */
        if (update_at && strcmp(mode, "swap") && strcmp(mode, "aim")) door();        /* the made-up door takes both players for the same body */
        for (int k = 0; entries && k < 6; k++) { if (k == 3 && !strcmp(mode, "aim")) lights(); uint8_t *e = entries + (40 + k * 7) * 0xD0; uint64_t f, o, adj; memcpy(&f, e + 8, 8); memcpy(&o, e, 8); memcpy(&adj, e + 0x10, 8); o += adj;
            if (f & 1) memcpy(&f, (void *)(uintptr_t)(*(uint64_t *)(uintptr_t)o + f - 1), 8);       /* the engine calls it this way */
            ((void (*)(void *))(uintptr_t)f)((void *)(uintptr_t)o); }
        calls++; clothes();
        usleep(4000);
    }
    return NULL;
}
static void crash(int s, siginfo_t *si, void *u) { ucontext_t *c = u; printf("CRASH signal %d addr %p rip game+0x%llx\n", s, si->si_addr, (unsigned long long)(c->uc_mcontext.gregs[REG_RIP] - (long long)g)); for (int i = 0; i < 40; i++) { uint64_t v = ((uint64_t *)c->uc_mcontext.gregs[REG_RSP])[i]; if (v > A(g) && v < A(g) + TEXT_END) printf(" stack %x game+0x%llx\n", i * 8, (unsigned long long)(v - A(g))); } fflush(stdout); _exit(98); }
static double body(long a, long b, long c, long d, long e, long f, double x, double y) { return (double)(a + b + c + d + e + f) + x + y; }
static void init(void) {
    if (g) return;
    if (getenv("MODE")) mode = getenv("MODE");
    struct sigaction sa = {0}; sa.sa_sigaction = crash; sa.sa_flags = SA_SIGINFO; sigaction(SIGSEGV, &sa, 0); sigaction(SIGILL, &sa, 0); sigaction(SIGBUS, &sa, 0); sigaction(SIGTRAP, &sa, 0);
    g = mmap(NULL, 0x11400000, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    Image im;
    if (getenv("EBOOT") && !image_load(&im, getenv("EBOOT"))) { for (int i = 0; i < im.n; i++) if (im.seg[i].va < 0x111d0000) memcpy(g + im.seg[i].va, im.seg[i].data, im.seg[i].size); image_free(&im); }
    if (getenv("LIVE")) load_live(getenv("LIVE"));
    uint8_t *t = g + TDB_AT;
    uint32_t h[5] = {0x424454, 71, 0, N_TYPES, N_METH};
    if (!strcmp(mode, "other")) h[3]++;
    if (!strcmp(mode, "another") || !strcmp(mode, "moved")) memset(h, 0, sizeof h);
    if (!strcmp(mode, "original")) memset(g + MARK_AT, 0, 16);
    memcpy(t, h, sizeof h);
    uint64_t tab; memcpy(&tab, t + 0x70, 8);
    if (!tab) { tab = 0x100; memcpy(t + 0x70, &tab, 8); }
    uint64_t go = (uint64_t)(uintptr_t)body;
    /* same prologue as the real function; then calls body with the arguments intact */
    uint8_t code[] = {0x55,0x48,0x89,0xE5,0x41,0x57,0x41,0x56, 0x48,0xB8,0,0,0,0,0,0,0,0, 0xFF,0xD0, 0x41,0x5E,0x41,0x5F,0x5D,0xC3};
    memcpy(code + 10, &go, 8); memcpy(g + UPDATE_AT, code, sizeof code);
    if (!strcmp(mode, "dirty")) g[SLOT_AT] = 9;
    pthread_t p; pthread_create(&p, NULL, loop, NULL);
    if (hpc2 && strcmp(mode, "exception")) pthread_create(&p, NULL, fight, NULL);
}
int plat_games(Proc *o, int max) { (void)max; init(); if (!strcmp(mode, "closed")) return 0; o->pid = 5; strcpy(o->title, !strcmp(mode, "another") ? "PPSA01234" : !strcmp(mode, "other") ? "PPSA07412" : "PPSA07411"); return 1; }
uint64_t plat_mapbase(int pid) { (void)pid; return (uint64_t)(uintptr_t)g; }
int plat_regions(int p, Region *o, int m) {                  /* "moved": another version has its types somewhere else, across two of the pieces that are read at a time */
    (void)p; (void)m; if (strcmp(mode, "moved")) return -1;
    uint32_t h[5] = {0x424454, 71, 0, 170000, 1150000}; memset(g + TDB_AT, 0, 20); memcpy(g + 0xc100000 + (1 << 20) - 8, h, sizeof h);
    o[0] = (Region){A(g), A(g) + TEXT_END, 4}; o[1] = (Region){A(g) + 0xc100000, A(g) + 0xc400000, 3}; return 2;
}
bool plat_version(const char *t, char *o, size_t n) { (void)n; if (strcmp(t, "PPSA07411")) return false; strcpy(o, "01.009.000"); return true; }
bool plat_read(int pid, uint64_t a, void *b, size_t n) { (void)pid; memcpy(b, (void *)(uintptr_t)a, n); return true; }
bool plat_peek(int pid, uint64_t a, void *b, size_t n) { return plat_read(pid, a, b, n); }
int plat_write(int how, int pid, uint64_t a, const void *b, size_t n) {
    (void)pid;
    if (how != 3) return 1;
    if ((a & 4095) + n > 4096) return -110;
    if (n == 8) __atomic_store_n((uint64_t *)(uintptr_t)a, *(const uint64_t *)b, __ATOMIC_SEQ_CST); else memcpy((void *)(uintptr_t)a, b, n);
    return 0;
}
uint64_t plat_sym(int pid, const char *n) {
    (void)pid;
    if (!strcmp(n, "mmap")) return (uint64_t)(uintptr_t)m_mmap;
    if (!strcmp(mode, "nofunc") && !strcmp(n, "strtod")) return 0;
    static void *lm;
    if (!lm) lm = dlopen("libm.so.6", RTLD_NOW | RTLD_GLOBAL);
    void *f = dlsym(RTLD_DEFAULT, n);
    return (uint64_t)(uintptr_t)(f ? f : dlsym(lm, n));
}
int plat_exec(int pid, uint64_t a, size_t n) { (void)pid; return mprotect((void *)(uintptr_t)a, n, 7); }
int plat_protection(int p, uint64_t a) { (void)p; (void)a; return 7; }
const char *plat_reader(void) { return "sim"; }
uint32_t plat_firmware(void) { return 0x14230000; }
void plat_notify(const char *m) { printf("[notify] %s\n", m); if (g) { printf("game calls %lu, other hits %lu, damaged %lu, stages %lu, retained %ld, released %ld, resources %ld\n", calls, blows, bad, moments, taken, given, res_made); printf("children %ld, rejected %ld, priorities %ld, invalid %ld\n", kids, refused, prios, badprio); if (bad) _exit(99); } }
const char *plat_dir(void) { return getenv("OUT"); }
