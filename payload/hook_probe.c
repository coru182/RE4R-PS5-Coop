/* re4hook: tests ONE hook in RE4. Counts calls to a function for a few
 * seconds, then restores it. Supported build only. */
#include "platform.h"
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "hook_probe.h"

#include "game_version.h"
#define COUNT_AT SLOT_AT

enum { TARGETS = sizeof target / sizeof *target };

static FILE *flog;
void say(const char *f, ...) {
    va_list a; char s[512];
    va_start(a, f); vsnprintf(s, sizeof s, f, a); va_end(a);
    printf("%s\n", s); fflush(stdout);
    if (flog) { fprintf(flog, "%s\n", s); fflush(flog); fsync(fileno(flog)); }
}
static int end(int r, const char *msg) {
    char s[300];
    snprintf(s, sizeof s, "re4hook: %s", msg);
    say("RESULT: %s", msg);
    plat_notify(s);
    if (flog) fclose(flog);
    return r;
}
int main(void) {
    char path[256];
    plat_notify("re4hook 1: starting. Leave the console alone for 30 seconds.");
    mkdir(plat_dir(), 0777);
    snprintf(path, sizeof path, "%s/re4hook.txt", plat_dir());
    flog = fopen(path, "w");
    say("re4hook 1, firmware 0x%08x", plat_firmware());
    Proc ps[16];
    int n = plat_games(ps, 16), pid = 0;
    uint64_t base = 0;
    for (int i = 0; i < n && !pid; i++) {
        uint64_t b = plat_mapbase(ps[i].pid);
        if (b && same_game(ps[i].pid, b)) { pid = ps[i].pid; base = b; }
    }
    if (!pid) return end(1, "supported version of RE4 not found. Nothing was modified.");
    say("RE4 pid %d, base 0x%llx, supported version", pid, (unsigned long long)base);

    /* 1. try the write methods on data, using 8 bytes of padding the game does not use */
    uint64_t v, mark = 0x314b4f4f48344552ull, cnt = base + COUNT_AT, zero = 0;
    uint32_t works = 0;
    if (!rd64(pid, cnt, &v)) return end(2, "could not read the counter area. Nothing was modified.");
    if (v) return end(2, "the counter area is not free. Nothing was modified.");
    say("step 1: writing to data (protection %d)", plat_protection(pid, cnt));
    for (int how = 1; how <= 3; how++) {
        if (how == 2 && (works & 2)) { works |= 4; continue; }          /* if 1 is enough, 2 adds nothing here */
        if (how == 3 && works) break;                                   /* the most direct one, only if needed */
        int e = plat_write(how, pid, cnt, &mark, 8);
        bool ok = !e && rd64(pid, cnt, &v) && v == mark;
        say("  method %d: %s (%d)", how, ok ? "ok" : "no", e);
        if (!ok) continue;
        if (plat_write(how, pid, cnt, &zero, 8) || !rd64(pid, cnt, &v) || v) return end(2, "could not restore the data. Close RE4.");
        works |= 1u << how;
    }
    if (!works) return end(2, "no method could write to data. The code was not touched.");

    int how = 0;
    for (int i = 0; i < TARGETS; i++) {
        uint64_t fn = base + target[i].at, cave = base + CAVE_AT + 32ull * i, during = 0, s1 = 0, after = 0;
        uint8_t in[ENTRY], code[CAVE], old[ENTRY], room[CAVE];
        if (!hook_build(fn, cave, cnt, in, code)) return end(2, "could not build the jump.");
        int pf = plat_protection(pid, fn), pc = plat_protection(pid, cave), e = -1;
        say("%s: protection function %d, free space %d", target[i].name, pf, pc);
        if (pf < 0 || pc < 0 || !(pf & 4) || !(pc & 4)) return end(2, "the free space is not executable. The code was not touched.");
        /* 2. new code in free space: nothing runs it yet. Keep the first method that works. */
        say("step 2: writing to the free code space");
        for (int h = how ? how : 1; h <= 3 && e; h++) {
            if (h < 3 && !(works & (1u << h))) continue;
            if (h == 3) {                                               /* before writing directly, check it is what we expect */
                if (!plat_peek(pid, cave, room, CAVE) || !plat_peek(pid, fn, old, ENTRY)) { say("  method 3: could not locate the pages"); break; }
                bool clean = !memcmp(old, PROLOGUE, ENTRY);
                for (int k = 0; k < CAVE; k++) clean &= !room[k] || !memcmp(room, code, CAVE);
                if (!clean) return end(2, "the code in memory is not as expected. It was not modified.");
            }
            e = plat_write(h, pid, cave, code, CAVE);
            say("  method %d: %d", h, e);
            if (!e) how = h;
        }
        if (e) return end(3, "data is writable, but code is not. The game is unchanged.");
        /* 3. redirect the function: a single aligned 8 byte write */
        say("step 3: redirecting the function");
        e = plat_write(how, pid, fn, in, ENTRY);
        if (!e) usleep(4000000);
        bool ok = rd64(pid, cnt, &during);
        /* 4. always restored, even if something failed */
        int e2 = plat_write(how, pid, fn, PROLOGUE, ENTRY);
        say("  redirect %d, restore %d", e, e2);
        if (!ok) return end(4, "the game closed during the test.");
        if (e2) return end(4, "could not restore the function. Close RE4.");
        if (e) return end(3, "could not redirect the function. The game is unchanged.");
        usleep(300000);
        if (!rd64(pid, cnt, &s1)) return end(4, "the game closed after restoring.");
        usleep(1000000);
        if (!rd64(pid, cnt, &after)) return end(4, "the game closed after restoring.");
        say("  calls in 4 s: %llu; after restoring: %llu", (unsigned long long)during, (unsigned long long)(after - s1));
        if (during) {
            char m[200];
            snprintf(m, sizeof m, "WORKS (method %d). %s: %llu calls in 4 s. %s", how, target[i].name, (unsigned long long)during,
                     after == s1 ? "Everything was restored." : "WARNING: still counting, close RE4.");
            if (after == s1) plat_write(works & 2 ? 1 : how, pid, cnt, &zero, 8);
            return end(after == s1 ? 0 : 5, m);
        }
    }
    return end(6, "writing worked, but no function was counted. The game is unchanged.");
}
