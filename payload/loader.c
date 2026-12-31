/* The loader: puts the Lua core into RE4, serves its hook and save requests, and stays with the
 * game until it closes. The game itself never touches files: messages are read from here. */
#include <dirent.h>
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include "arena.h"
#include "image_loader.h"
#include "game_version.h"
#include "relocate.h"
extern const uint8_t bridge[], bridge_end[], bridge_size[], bridge_back[], core_so[], core_so_end[], script[], script_end[], script0[], script0_end[], script2[], script2_end[], script3[], script3_end[], script1[], script1_end[];

#ifndef NAME
#define NAME "re4coop"                                   /* also names the report: NAME.txt */
#define VERSION "1"
#endif
#ifdef BUILD                                             /* which one is running is in front of everything that is shown */
#define WHO NAME " " BUILD
#define WHOLE NAME " " VERSION ", build " BUILD
#else
#define WHO NAME
#define WHOLE NAME " " VERSION
#endif
#ifndef WAIT_S
#define WAIT_S 0                                         /* 0: stay with the game until it closes */
#endif
#ifndef DETACH
#define DETACH 0
#endif
static FILE *flog;
#ifndef REPORT_MAX
#define REPORT_MAX (4u << 20)
#endif
static size_t written; static bool matters = true, full; /* what the game says stops when the report is that long; how it ended is always there */
void say(const char *f, ...) {
    va_list a; char s[600];
    va_start(a, f); vsnprintf(s, sizeof s, f, a); va_end(a);
    printf("%s\n", s); fflush(stdout);
    if (!flog || (full && !matters)) return;
    if (!matters && written > REPORT_MAX) { full = true; fprintf(flog, "  the report is full: from here on only errors, marks and the end are written\n"); }
    else { fprintf(flog, "%s\n", s); written += strlen(s) + 1; }
    fflush(flog); fsync(fileno(flog));
}
/* What the game says that is written even then: errors, and a mark with what it tells. Not without end either. */
static bool worth(const char *l) {
    static int more;
    if (written > 2 * REPORT_MAX) return false;
    if (strstr(l, "] MARK ") || strstr(l, "FATAL ERROR")) more = 60;
    return more-- > 0 || (more = 0, strstr(l, "] ERROR ") || !strncmp(l, "[lua error]", 11));
}
/* What only says how it is going is not shown with "Debug messages" off, an option of the menu of the co-op. It is looked at
 * each time: it may have changed while the game was open. Problems are always shown. */
static void tell(const char *m) {
    static char b[4096]; char p[256], *k;
    snprintf(p, sizeof p, "%s/data/coop_settings.json", plat_dir());
    FILE *f = fopen(p, "rb"); size_t n = f ? fread(b, 1, sizeof b - 1, f) : 0;
    if (f) fclose(f);
    b[n] = 0; k = strstr(b, "\"messages\"");
    if (k && !strncmp(k + 10 + strspn(k + 10, " \t\r\n:"), "false", 5)) say("not shown: %s", m); else plat_notify(m);
}
static int end(int r, const char *msg) {
    char s[400];
    snprintf(s, sizeof s, WHO ": %s", msg);
    say("RESULT: %s", msg);
    if (r) plat_notify(s); else tell(s);
    if (flog) fclose(flog);
    return r;
}
static int pid;
static uint64_t base, slot;
static bool put(uint64_t a, const void *d, size_t n) {
    for (size_t i = 0; i < n; ) {
        size_t k = 4096 - ((a + i) & 4095);
        if (k > n - i) k = n - i;
        if (plat_write(3, pid, a + i, (const uint8_t *)d + i, k)) return false;
        i += k;
    }
    return true;
}
static bool set(uint64_t v) { return !plat_write(3, pid, slot, &v, 8); }
/* Waits for the game to answer in the slot. */
static bool answer(uint64_t from, uint64_t *v) {
    for (int i = 0; i < 300; i++) {
        if (!rd64(pid, slot, v)) return false;
        if (*v != from) return true;
        usleep(10000);
    }
    return false;
}
/* ---- hooks: the game requests them in a table, they are written into its code here */
/* Normally a 6-byte jump through a pointer into the core's memory. When the start of the function
 * cannot be moved that far, one of the few 48-byte slots next to the code is used instead. */
enum { NNEAR = (NEAR_END - NEAR_AT) / 48, NPTR = (EXE_END - PTRS_AT) / 8 };
static struct { uint64_t fn; uint8_t old[8]; } done[MAX_HOOKS];
static uint32_t ndone, nseen, nrej, nnear, nfar;
static bool ptrs_free;                                   /* the pointer area was all zeros */
static bool check_ptrs(void) {
    static uint8_t b[NPTR * 8];
    if (!plat_read(pid, base + PTRS_AT, b, sizeof b)) return false;
    for (size_t i = 0; i < sizeof b; i++) if (b[i]) return false;
    int p = plat_protection(pid, base + PTRS_AT);
    return p >= 0 && (p & 1);
}
static bool install(uint64_t mem, uint32_t i, const HookSlot *h) {
    uint64_t at = mem + A_HOOKS + i * sizeof(HookSlot), tramp;
    uint8_t code[32], in[8], c[FAR_STEP];
    memset(c, 0xCC, sizeof c);
    if (h->fn < base || h->fn >= base + TEXT_END - 32 || (h->fn & 7) || h->fn == base + UPDATE_AT || ndone == MAX_HOOKS) return false;
    if (!plat_peek(pid, h->fn, code, sizeof code)) return false;
    c[0] = 0x49; c[1] = 0xBB; memcpy(c + 2, &at, 8);     /* movabs r11, slot; jmp [r11] */
    c[10] = 0x41; c[11] = 0xFF; c[12] = 0x23;
    memcpy(in, code, 8);
    bool far = ptrs_free && nfar < NPTR && steal_far(code, h->fn, c + 16, FAR_STEP - 16) > 0;
    if (far) {
        uint64_t stub = mem + A_FAR + (uint64_t)nfar * FAR_STEP, ptr = base + PTRS_AT + 8ull * nfar;
        in[0] = 0xFF; in[1] = 0x25; tramp = stub + 16;   /* jmp [pointer] */
        if (!put32(in + 2, h->fn + 6, ptr) || !put(stub, c, sizeof c) || !put(ptr, &stub, 8)) return false;
    } else {
        uint64_t cave = base + NEAR_AT + 48ull * nnear;
        tramp = cave + 16; memset(c + 16, 0xCC, sizeof c - 16);
        if (nnear == NNEAR || !steal(code, h->fn, tramp, c + 16, 32)) return false;
            in[0] = 0xE9;
        if (!put32(in + 1, h->fn + 5, cave) || !put(cave, c, 48)) return false;
    }
    if (!put(at + 8, &tramp, 8)) return false;
    done[ndone].fn = h->fn; memcpy(done[ndone].old, code, 8); ndone++;
    if (!plat_write(3, pid, h->fn, in, 8)) { if (far) nfar++; else nnear++; return true; }
    plat_write(3, pid, h->fn, code, 8); ndone--;
    return false;
}
static void serve_hooks(uint64_t mem, uint32_t count) {
    for (; nseen < count && nseen < MAX_HOOKS; nseen++) {
        HookSlot h; uint64_t at = mem + A_HOOKS + nseen * sizeof h;
        if (!plat_read(pid, at, &h, sizeof h) || h.state == H_NEW) return;
        if (h.state != H_ASKED) { nrej++; say("  hook %u at executable+0x%llx: skipped, shared by %u functions", nseen, (unsigned long long)(h.fn - base), h.shared); continue; }
        uint32_t st = install(mem, nseen, &h) ? H_ACTIVE : H_REJECTED;
        put(at + offsetof(HookSlot, state), &st, 4);
        if (st != H_ACTIVE || h.shared > 1) say("  hook %u at executable+0x%llx (used by %u): %s", nseen, (unsigned long long)(h.fn - base), h.shared, st == H_ACTIVE ? "installed" : "REJECTED");
        nrej += st != H_ACTIVE;
    }
}
/* Restores everything and leaves the bridge paused. */
static bool detach(uint64_t mem) {
    bool ok = true;
    for (uint32_t i = 0; i < ndone; i++) ok = !plat_write(3, pid, done[i].fn, done[i].old, 8) && ok;
    if (ndone) usleep(200000);
    ok = (!mem || set(mem | 8)) && ok;
    ok = !plat_write(3, pid, base + UPDATE_AT, UPDATE_HEAD, 8) && ok;
    usleep(300000);
    return ok;
}
/* What was running: TDB method numbers, to look them up later. */
static void black_box(const Arena *h) {
    say("  last: call %u, hook %u, stage %u, frames %u, hooks %u/%u, state %u", h->last_call, h->last_hook, h->last_event, h->frames, ndone, h->hooks, h->state);
}
static void where(uint64_t mem, uint64_t v, const char *n) {
    if (v >= base && v < base + EXE_END) say("  %s 0x%llx = executable+0x%llx", n, (unsigned long long)v, (unsigned long long)(v - base));
    else if (v >= mem + A_IMAGE && v < mem + A_HOOKS) say("  %s 0x%llx = core+0x%llx", n, (unsigned long long)v, (unsigned long long)(v - mem - A_IMAGE));
    else say("  %s 0x%llx", n, (unsigned long long)v);
}
static void crash_report(uint64_t mem, Arena *h) {
    static const char *const R[] = {"rdi", "rsi", "rdx", "rcx", "r8", "r9", "rax", "rbx", "rbp", "r10", "r11", "r12", "r13", "r14", "r15"};
    plat_read(pid, mem, h, sizeof *h);
    say("CRASH: signal %u, address 0x%llx", h->fault, (unsigned long long)h->fault_addr);
    black_box(h);
    int k = 2;
    while (k + 4 < 48 && (h->fault_ctx[k + 1] != 0x43 || h->fault_ctx[k + 4] != 0x3b)) k++;
    if (k + 4 < 48) {
        where(mem, h->fault_ctx[k], "rip"); where(mem, h->fault_ctx[k + 3], "rsp");
        for (int i = 0; i < 15 && k >= 19; i++) where(mem, h->fault_ctx[k - 19 + i], R[i]);
        for (int i = 0; i < 48; i++) {
            uint64_t v = h->fault_stack[i]; char n[16]; snprintf(n, sizeof n, "stack+%x", i * 8);
            if ((v >= base && v < base + TEXT_END) || (v >= mem + A_IMAGE && v < mem + A_HOOKS)) where(mem, v, n);
        }
        for (int i = 0; i < 24 && h->fault_calls[i]; i++) where(mem, h->fault_calls[i], "called from");
    } else for (int i = 0; i < 48; i += 4) say("  %016llx %016llx %016llx %016llx", (unsigned long long)h->fault_ctx[i], (unsigned long long)h->fault_ctx[i + 1], (unsigned long long)h->fault_ctx[i + 2], (unsigned long long)h->fault_ctx[i + 3]);
    uint32_t one = 1; put(mem + offsetof(Arena, fault_ack), &one, 4);
}
static bool finished, failed;
static char last_msg[300];
static uint8_t *text; static size_t text_len;
static __typeof__(((Arena *)0)->script) scr;
static uint32_t nscr;
static bool add_script(const char *name, const void *d, size_t n) {
    if (nscr == MAX_SCRIPTS || text_len + n + 1 > A_SCRIPT_SIZE) return false;
    scr[nscr].off = (uint32_t)text_len; scr[nscr].len = (uint32_t)n;
    snprintf(scr[nscr].name, sizeof scr[nscr].name, "%s", name);
    memcpy(text + text_len, d, n); text_len += n + 1; nscr++;
    say("  script %s, %zu bytes", name, n);
    return true;
}
/* The mod's .lua files in alphabetical order, then monitor.lua. 0 = ok */
static int load_scripts(void) {
    char dir[256], names[MAX_SCRIPTS][256], p[600]; int n = 0;
    if (!(text = calloc(1, A_SCRIPT_SIZE))) return 1;
    snprintf(dir, sizeof dir, "%s/mod", plat_dir());
    DIR *d = opendir(dir);
    for (struct dirent *e; d && (e = readdir(d)) && n < MAX_SCRIPTS - 5; ) {
        size_t l = strlen(e->d_name);
        if (l > 4 && !strcmp(e->d_name + l - 4, ".lua")) snprintf(names[n++], sizeof names[0], "%s", e->d_name);
    }
    if (d) closedir(d);
    qsort(names, (size_t)n, sizeof names[0], (int (*)(const void *, const void *))strcmp);
    if (!add_script("compat", script0, (size_t)(script0_end - script0)) || !add_script("drawing", script1, (size_t)(script1_end - script1))
        || !add_script("menu", script2, (size_t)(script2_end - script2)) || !add_script("case", script3, (size_t)(script3_end - script3))) return 1;
    for (int i = 0; i < n; i++) {
        snprintf(p, sizeof p, "%s/%s", dir, names[i]);
        FILE *f = fopen(p, "rb"); if (!f) return 1;
        fseek(f, 0, SEEK_END); long z = ftell(f); rewind(f);
        uint8_t *b = z > 0 ? malloc((size_t)z) : NULL;
        bool ok = b && fread(b, 1, (size_t)z, f) == (size_t)z && add_script(names[i], b, (size_t)z);
        free(b); fclose(f);
        if (!ok) return 1;
    }
    return !add_script("script", script, (size_t)(script_end - script));
}
/* ---- mod files: /data/re4core/data. Each is written separately and then replaces the previous one,
 * which is kept as .bak: a power cut never leaves a half-written file. */
static __typeof__(((Arena *)0)->file) fil; static uint32_t nfil, nsaved;
static uint8_t *slurp(const char *p, size_t *n) {
    FILE *f = fopen(p, "rb"); if (!f) return NULL;
    fseek(f, 0, SEEK_END); long z = ftell(f); rewind(f);
    uint8_t *b = z > 0 && z <= A_OUT_SIZE ? malloc((size_t)z) : NULL;
    if (b && fread(b, 1, (size_t)z, f) != (size_t)z) { free(b); b = NULL; }
    fclose(f); *n = (size_t)z;
    if (b) {                                             /* a complete json ends in } or ] */
        size_t e = *n; while (e && (b[e - 1] == ' ' || b[e - 1] == '\n' || b[e - 1] == '\r' || b[e - 1] == '\t')) e--;
        if (!e || (b[e - 1] != '}' && b[e - 1] != ']')) { free(b); b = NULL; }
    }
    return b;
}
static void load_files(void) {
    char dir[256], p[600]; snprintf(dir, sizeof dir, "%s/data", plat_dir()); mkdir(dir, 0777);
    DIR *d = opendir(dir);
    for (struct dirent *e; d && (e = readdir(d)) && nfil < MAX_SCRIPTS; ) {
        size_t l = strlen(e->d_name), n;
        if (l < 6 || l >= sizeof fil[0].name || strcmp(e->d_name + l - 5, ".json")) continue;
        snprintf(p, sizeof p, "%s/%s", dir, e->d_name);
        uint8_t *b = slurp(p, &n);
        if (!b) { say("  %s is damaged, using the previous copy", e->d_name); strcat(p, ".bak"); b = slurp(p, &n); }
        if (!b || text_len + n + 1 > A_SCRIPT_SIZE) { say("  %s: could not be read", e->d_name); free(b); continue; }
        fil[nfil].off = (uint32_t)text_len; fil[nfil].len = (uint32_t)n; memcpy(fil[nfil].name, e->d_name, l + 1); nfil++;
        memcpy(text + text_len, b, n); text_len += n + 1; free(b);
        say("  saved data: %s, %zu bytes", e->d_name, n);
    }
    if (d) closedir(d);
}
static void save_file(uint64_t mem, const Arena *h) {
    static uint8_t b[A_OUT_SIZE]; char name[sizeof h->out_name], p[600], t[620], k[620]; uint32_t n = h->out_len, zero = 0;
    memcpy(name, h->out_name, sizeof name); name[sizeof name - 1] = 0;
    bool ok = n <= sizeof b && !strchr(name, '/') && !strstr(name, "..") && plat_read(pid, mem + A_OUT, b, n);
    if (ok) {
        snprintf(p, sizeof p, "%s/data/%s", plat_dir(), name); snprintf(t, sizeof t, "%s.tmp", p); snprintf(k, sizeof k, "%s.bak", p);
        FILE *f = fopen(t, "wb");
        ok = f && fwrite(b, 1, n, f) == n && !fflush(f) && !fsync(fileno(f));
        if (f && fclose(f)) ok = false;
        if (ok) { rename(p, k); ok = !rename(t, p); }
    }
    if (ok) nsaved++; else { static int told; say("  could not save %s", name); if (!told++) plat_notify(WHO ": could not save player 2 data. See " NAME ".txt."); }
    put(mem + offsetof(Arena, out_state), &zero, 4);
}
static uint64_t tsc_rate(void) {
    struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a); uint64_t t = __builtin_ia32_rdtsc();
    usleep(400000);
    uint64_t u = __builtin_ia32_rdtsc(); clock_gettime(CLOCK_MONOTONIC, &b);
    return (uint64_t)((double)(u - t) / ((double)(b.tv_sec - a.tv_sec) + (double)(b.tv_nsec - a.tv_nsec) / 1e9));
}
/* How long it has been running, once a minute and only if there is something to write. */
static void minutes(void) {
    static long first, last; struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    if (!first) first = t.tv_sec;
    long m = (t.tv_sec - first) / 60;
    if (m == last) return;
    last = m; say("  -- %ld:%02ld h", m / 60, m % 60);
}
static uint32_t drain(uint64_t mem, uint32_t from, uint32_t to) {
    static char b[A_LOG_SIZE + 1];
    if (to == from) return from;
    if (to - from > A_LOG_SIZE) from = to - A_LOG_SIZE;       /* too late: the oldest part is lost */
    uint32_t n = to - from, o = from % A_LOG_SIZE, k = n < A_LOG_SIZE - o ? n : A_LOG_SIZE - o;
    if (!plat_read(pid, mem + A_LOG + o, b, k) || (n > k && !plat_read(pid, mem + A_LOG, b + k, n - k))) return from;
    b[n] = 0;
    minutes();
    for (char *l = strtok(b, "\n"); l; l = strtok(NULL, "\n")) {
        matters = worth(l); say("  | %s", l); matters = true;
        char *at = strstr(l, "] @");                     /* the script wants it shown on screen */
        if (!at) continue;
        char m[300];
        snprintf(m, sizeof m, WHO ": %s", at + 3);
        if (!strncmp(at + 3, "END ", 4)) { finished = true; snprintf(last_msg, sizeof last_msg, "%s", at + 7); }
        else if (!strncmp(at + 3, "FAILED", 6)) { finished = failed = true; snprintf(last_msg, sizeof last_msg, "%s", at + 3); }
        else plat_notify(m);
    }
    return to;
}

/* The report starts with another name. If a session is open, its own goes on as it was; if not, the one of the last session
   is kept as NAME_prev.txt, unless that one did not get to start. */
static char fresh[256];
/* If the last session ended in a crash, its report gets another name, which later ones do not take. */
static bool crashed(void) {
    char path[256], copy[256]; bool yes = false;
    snprintf(path, sizeof path, "%s/" NAME ".txt", plat_dir()); snprintf(copy, sizeof copy, "%s/" NAME "_crash.txt", plat_dir());
    FILE *f = fopen(path, "rb"); if (!f) return false;
    fseek(f, 0, SEEK_END); long z = ftell(f); rewind(f);
    char *b = z > 0 ? malloc((size_t)z + 1) : NULL;
    if (b && fread(b, 1, (size_t)z, f) == (size_t)z) { b[z] = 0; yes = strstr(b, "\nCRASH: ") != NULL; }
    fclose(f);
    if (yes && (f = fopen(copy, "wb"))) { fwrite(b, 1, (size_t)z, f); fclose(f); }
    free(b);
    return yes;
}
static void report_opens(void) {
    snprintf(fresh, sizeof fresh, "%s/" NAME "_new.txt", plat_dir());
    flog = fopen(fresh, "w");
}
static void report_stays(void) {
    char path[256], last[256]; struct stat st;
    snprintf(path, sizeof path, "%s/" NAME ".txt", plat_dir());
    snprintf(last, sizeof last, "%s/" NAME "_prev.txt", plat_dir());
    if (!stat(path, &st) && st.st_size > 8192) rename(path, last);
    if (rename(fresh, path)) { if (flog) fclose(flog); flog = fopen(path, "w"); }
}
/* Why what is open cannot be used, so that whoever sent this knows what to do. */
static int not_this(const Proc *ps, int n) {
    char msg[400]; const char *other = NULL;
    for (int i = 0; i < n; i++) {
        bool re4 = false; uint32_t h[5] = {0};
        for (size_t k = 0; k < sizeof RE4 / sizeof *RE4; k++) re4 |= !strcmp(ps[i].title, RE4[k]);
        if (!re4) { if (!strncmp(ps[i].title, "PPSA", 4) || !strncmp(ps[i].title, "CUSA", 4)) other = ps[i].title; continue; }
        uint64_t b = plat_mapbase(ps[i].pid), at = b ? find_tdb(ps[i].pid, b, h) : 0;
        if (!at) return end(1, "RE4 is open, but its memory could not be read. Nothing was modified.");
        say("  type database %u at executable+0x%llx: %u types, %u methods", h[1], (unsigned long long)(at - b), h[3], h[4]);
        if (h[3] == N_TYPES && h[4] == N_METH) return end(1, "this is the right version of RE4, but not the supported executable. Nothing was modified.");
        snprintf(msg, sizeof msg, "this version of RE4 is not supported yet (%u types, and it needs the one with %u). Nothing was modified. Attach " NAME ".txt to a report, so that it can be added.", h[3], N_TYPES);
        return end(1, msg);
    }
    if (!other) return end(1, "RE4 is not open. Open it, wait for its main menu and send this again.");
    snprintf(msg, sizeof msg, "the game that is open (%s) is not Resident Evil 4. Nothing was modified.", other);
    return end(1, msg);
}
int main(void) {
    char msg[400];
    tell(WHOLE ": starting. Stay in the menu until the next message.");
    mkdir(plat_dir(), 0777);
    report_opens();
    say(WHOLE ", firmware 0x%08x", plat_firmware());

    /* 1. checks: nothing is written before step 3 */
    Proc ps[16];
    int n = plat_games(ps, 16);
    for (int i = 0; i < n && !pid; i++) {
        uint64_t b = plat_mapbase(ps[i].pid);
        if (plat_version(ps[i].title, msg, 16)) say("  %s is version %s", ps[i].title, msg);
        if (b && same_game(ps[i].pid, b)) { pid = ps[i].pid; base = b; }
    }
    slot = base + SLOT_AT;
    uint64_t v = 0, fn = base + UPDATE_AT, cave = base + CAVE_AT;
    uint8_t head[8];
    if (pid && (!rd64(pid, slot, &v) || v)) { unlink(fresh); return end(1, "the core is already loaded. Close RE4, open it again and retry."); }
    if (crashed()) { say("the last session ended in a crash"); plat_notify(WHO ": the last session ended in a crash. Its report is " NAME "_crash.txt."); }
    report_stays();
    if (!pid) return not_this(ps, n);
    say("RE4 pid %d, base 0x%llx", pid, (unsigned long long)base);
    if (!plat_peek(pid, fn, head, 8) || memcmp(head, UPDATE_HEAD, 8)) return end(1, "the function is not as expected. Restart the console before retrying.");
    int pc = plat_protection(pid, cave);
    if (pc < 0 || !(pc & 4)) return end(1, "the free space is not executable. Nothing was modified.");

    ptrs_free = check_ptrs();
    say("  pointer area: %s", ptrs_free ? "free" : "IN USE, only a few hooks will fit");

    /* 2. prepare everything on this side */
    size_t so = (size_t)(core_so_end - core_so), bl = (size_t)(bridge_end - bridge);
    uint64_t f_mmap = plat_sym(pid, "mmap");
    if (!f_mmap) return end(1, "mmap not found in the game. Nothing was modified.");
    const char *bad = image_check(core_so, so, pid, A_HOOKS - A_IMAGE);
    if (bad) { snprintf(msg, sizeof msg, "missing '%s' in the game. Nothing was modified.", bad); return end(1, msg); }
    static const uint32_t sizes[] = {64u << 20, 40u << 20, 16u << 20};
    static uint8_t br[1024];
    if (bl > sizeof br || (cave & 4095) + bl > 4096) return end(1, "unexpected sizes.");
    memcpy(br, bridge, bl);
    int32_t back = (int32_t)(fn + 8 - (cave + bl)), jmp = (int32_t)(cave - (fn + 5));
    memcpy(br + (bridge_back - bridge), &back, 4);
    memcpy(br + (bridge_size - bridge), &sizes[0], 4);
    int marks = 0;
    for (size_t i = 0; i + 8 <= bl; i++) {
        uint64_t q; memcpy(&q, br + i, 8);
        if (q == 0x1111111111111111ull) { memcpy(br + i, &slot, 8); marks++; i += 7; }
        else if (q == 0x2222222222222222ull) { memcpy(br + i, &f_mmap, 8); marks += 10; i += 7; }
    }
    if (marks != 12) return end(1, "the bridge was not built correctly.");
    say("bridge %zu bytes, core %zu bytes, mmap 0x%llx", bl, so, (unsigned long long)f_mmap);

    if (load_scripts()) return end(1, "could not prepare the scripts. Nothing was modified.");
    load_files();
    uint64_t hz = tsc_rate();
    say("clock %.0f MHz, scripts %u, %.1f MB", hz / 1e6, nscr, text_len / 1048576.0);

    /* 3. attach the bridge; the game requests the memory */
    say("step 1: attaching the bridge");
    if (!put(cave, br, bl)) return end(2, "could not write the bridge. The game is unchanged.");
    uint8_t in[8] = {0xE9, 0, 0, 0, 0, 0x90, 0x90, 0x90};
    memcpy(in + 1, &jmp, 4);
    if (plat_write(3, pid, fn, in, 8)) { detach(0); return end(2, "could not attach the bridge."); }
    uint64_t mem = 0; uint32_t size = 0;
    for (int i = 0; i < 3 && !mem; i++) {
        if (i) {
            if (!put(cave + (uint64_t)(bridge_size - bridge), &sizes[i], 4) || !set(0)) break;
        }
        if (!answer(0, &v)) { detach(0); return end(3, "the game did not answer the memory request."); }
        say("  %u MB: %s", sizes[i] >> 20, v == 2 ? "no" : "yes");
        if (v != 2) { mem = v; size = sizes[i]; }
    }
    if (!mem) { detach(0); return end(3, "the game has no free memory for the core."); }
    say("  memory at 0x%llx", (unsigned long long)mem);
    say("step 2: preparing the memory");
    if (!set(mem | 4) || !answer(mem | 4, &v) || v != (mem | 8)) { detach(0); return end(3, "the game could not prepare the memory."); }

    /* 4. copy the core, already relocated to its address, and verify it */
    say("step 3: copying the core");
    uint8_t *m = calloc(1, A_HEAP), *chk = malloc(A_HEAP);
    if (!m || !chk) { detach(mem); return end(3, "the payload is out of memory."); }
    Arena *a = (Arena *)m;
    a->magic = A_MAGIC;
    a->entry = image_place(core_so, m + A_IMAGE, mem + A_IMAGE, pid);
    a->stack_top = mem + A_STACK_END - 64;
    a->size = size; a->tdb = base + TDB_AT; a->tdb_avail = TDB_END - TDB_AT; a->tsc_hz = hz; a->base = base;
    a->f_sigaction = plat_sym(pid, "sigaction"); a->f_usleep = plat_sym(pid, "usleep");
    if (!a->f_usleep) a->f_usleep = plat_sym(pid, "sceKernelUsleep");
#ifdef NO_BLACK_BOX
    a->f_sigaction = 0;
#endif
    say("  black box: %s", a->f_sigaction && a->f_usleep ? "yes" : "no");
    a->nscripts = nscr; memcpy(a->script, scr, sizeof scr);
    a->nfiles = nfil; memcpy(a->file, fil, sizeof fil);
    memcpy(m + A_SCRIPT, text, text_len);
    static const uint8_t blank[4096];
    bool ok = a->entry != 0;
    for (size_t o = 0; o < A_HEAP && ok; o += 4096)
        if (memcmp(m + o, blank, 4096)) ok = put(mem + o, m + o, 4096);
    for (size_t o = 0; o < A_HEAP && ok; o += 65536) ok = plat_read(pid, mem + o, chk + o, 65536);
    ok = ok && !memcmp(m, chk, A_HEAP);
    free(m); free(chk);
    if (!ok) { detach(mem); return end(3, "the copy does not match. It was never executed."); }
    say("  copied and verified");
    if (plat_exec(pid, mem, size)) { detach(mem); return end(3, "could not make it executable. It was never executed."); }

    /* 5. run and listen */
    say("step 4: starting Lua inside the game");
    if (!set(mem | 1)) { detach(mem); return end(3, "could not start."); }
    Arena h;
    memset(&h, 0, sizeof h);
    uint32_t seen = 0, still = 0, last = 0, told = 0;
    bool alive = true;
    for (long i = 0; (!WAIT_S || i < WAIT_S * 10L) && alive && !finished; i++) {
        usleep(100000);
        alive = plat_read(pid, mem, &h, sizeof h) && h.magic == A_MAGIC;
        if (!alive) break;
        serve_hooks(mem, h.hooks);
        seen = drain(mem, seen, h.log_len);
        if (h.out_state == 1) save_file(mem, &h);
        if (h.fault) { crash_report(mem, &h); return end(8, "the game crashed. Details are in " NAME ".txt."); }
        if (!told && h.state == S_RUN && h.hooks && nseen == h.hooks) { told = 1; say("  hooks: %u installed (%u through a pointer, %u nearby), %u skipped", ndone, nfar, nnear, nrej); }
        still = h.frames == last ? still + 1 : 0;
        last = h.frames;
        if (h.state == S_FAIL) break;
        if (still == 900) { black_box(&h); say("  no frames for 90 seconds"); }   /* suspended, or stuck */
    }
    if (!alive) { black_box(&h); say("  files saved: %u times", nsaved); return end(0, "RE4 closed. Player 2 data is saved."); }
    if (!finished && h.state == S_RUN && still <= 900 && !DETACH) { say("  hooks installed %u, calls skipped while waiting %u, game calls %u, game exceptions %u", ndone, h.missed, h.calls, h.exceptions); return end(0, "done listening. The mod keeps running until RE4 is closed."); }
    if (h.state == S_RUN && still <= 900) {              /* let the game release its stages at a quiet point */
        uint32_t one = 1;
        put(mem + offsetof(Arena, stop), &one, 4);
        for (int i = 0; i < 200 && !h.stopped; i++) { usleep(10000); if (!plat_read(pid, mem, &h, sizeof h)) break; }
        say("  frame stages: %s", h.stopped ? "restored" : "could NOT be restored");
    }

    /* 6. always detach */
    bool off = detach(mem);
    uint32_t f1 = 0, f2 = 0;
    alive = plat_read(pid, mem, &h, sizeof h);
    f1 = h.frames; drain(mem, seen, h.log_len);
    usleep(500000);
    alive = alive && plat_read(pid, mem, &h, sizeof h);
    f2 = h.frames;
    say("  state %u, frames %u, errors %u, types %u, memory used %.1f MB (peak %.1f)", h.state, f2, h.errors, h.types, h.heap_used / 1048576.0, h.heap_peak / 1048576.0);
    double ms = 1000.0 / (double)hz;
    say("  script loading: %.0f ms", (double)h.load_cyc * ms);
    for (int k = 0; k < 2; k++) if (h.cyc_n[k])
        say("  time per frame %s: average %.2f ms, max %.1f ms (%llu frames)", k ? "in game" : "in the menu", (double)h.cyc_sum[k] / (double)h.cyc_n[k] * ms, (double)h.cyc_max[k] * ms, (unsigned long long)h.cyc_n[k]);
    say("  game calls %u, game exceptions %u", h.calls, h.exceptions);
    say("  hooks installed %u (%u through a pointer, %u nearby), calls skipped while waiting %u", ndone, nfar, nnear, h.missed);
    say("  after detaching: %u more frames", f2 - f1);
    if (!alive) return end(4, "the game closed while detaching.");
    if (!off || f1 != f2) return end(4, "did not detach cleanly. Close RE4.");
    if (h.state == S_FAIL) return end(5, "Lua ran but stopped. The reason is in " NAME ".txt.");
    if (h.state != S_RUN && h.state != S_PAUSE) return end(5, "Lua ran but did not finish. See " NAME ".txt.");
    if (h.unloaded) return end(5, "the mod did not load completely. The reason is in " NAME ".txt. Already detached.");
    if (failed) { snprintf(msg, sizeof msg, "%s", last_msg); return end(7, msg); }
    if (!finished) return end(6, "ran without errors, but no player appeared in time. Already detached.");
    snprintf(msg, sizeof msg, "OK. %s Already detached.", last_msg);
    return end(0, msg);
}
