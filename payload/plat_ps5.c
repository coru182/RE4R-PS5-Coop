#include "platform.h"
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/sysctl.h>
#include <sys/user.h>
#include <unistd.h>
#include <ps5/kernel.h>
#include <ps5/mdbg.h>

/* On 14.23 the title id starts at 0x10 (observed on console). */
typedef struct { uint32_t app_id, u1[2], app_type; char title_id[10]; char u2[0x40]; } AppInfo;
_Static_assert(offsetof(AppInfo, title_id) == 0x10, "AppInfo");
int sceKernelGetAppInfo(pid_t pid, AppInfo *info);
typedef struct { char head[45]; char message[3075]; } Note;
int sceKernelSendNotificationRequest(int dev, Note *n, size_t size, int block);
/* In the SDK, but not in its public header. */
extern unsigned long KERNEL_ADDRESS_DMAP_BASE;
int kernel_proc_getpaddr(int pid, unsigned long vaddr, unsigned long *paddr, unsigned long *plen);

static void *query(int what, int arg, size_t *n) {
    int mib[4] = {CTL_KERN, KERN_PROC, what, arg};
    for (int t = 0; t < 4; t++) {
        size_t sz = 0;
        if (sysctl(mib, 4, NULL, &sz, NULL, 0)) return NULL;
        sz += sz / 4 + 65536;                             /* the list may grow between the two queries */
        void *b = malloc(sz);
        if (!b) return NULL;
        if (!sysctl(mib, 4, b, &sz, NULL, 0)) { *n = sz; return b; }
        free(b);
    }
    return NULL;
}

int plat_games(Proc *out, int max) {
    static const int kinds[] = {KERN_PROC_PROC, KERN_PROC_ALL};
    int n = 0;
    for (size_t q = 0; q < 2 && !n; q++) {
        size_t sz = 0;
        int total = 0;
        char *b = query(kinds[q], 0, &sz);
        if (!b) { say("could not list processes (error %d)", errno); continue; }
        for (char *p = b; p + offsetof(struct kinfo_proc, ki_comm) + COMMLEN < b + sz; ) {
            struct kinfo_proc *k = (struct kinfo_proc *)p;
            if (k->ki_structsize <= 0) break;
            p += k->ki_structsize;
            total++;
            AppInfo a;
            memset(&a, 0, sizeof a);
            int e = sceKernelGetAppInfo(k->ki_pid, &a);
            if (e) memset(&a, 0, sizeof a);
            a.title_id[9] = 0;
            for (char *c = a.title_id; *c; c++) if (*c < 33 || *c > 126) { *c = 0; break; }
            /* System apps use NPXS. Everything else is checked; the TDB tells whether it is RE4. */
            bool app = a.title_id[0] && strncmp(a.title_id, "NPXS", 4), boot = strcasestr(k->ki_comm, "eboot") != NULL;
            bool dup = false;
            for (int i = 0; i < n; i++) dup |= out[i].pid == k->ki_pid;
            if ((!app && !boot) || dup || n == max) continue;
            say("  process %d '%.19s' id '%s' (%x)", k->ki_pid, k->ki_comm, a.title_id, e);
            out[n].pid = k->ki_pid;
            snprintf(out[n].title, sizeof out[n].title, "%s", a.title_id[0] ? a.title_id : "no id");
            n++;
        }
        say("processes checked: %d (%zu bytes)", total, sz);
        free(b);
    }
    return n;
}

uint64_t plat_mapbase(int pid) { return (uint64_t)kernel_dynlib_mapbase_addr(pid, 0); }

int plat_regions(int pid, Region *out, int max) {
    size_t sz = 0;
    int n = 0;
    char *b = query(KERN_PROC_VMMAP, pid, &sz);
    if (!b) return -1;
    for (char *p = b; p + offsetof(struct kinfo_vmentry, kve_path) <= b + sz && n < max; ) {
        struct kinfo_vmentry *v = (struct kinfo_vmentry *)p;
        if (v->kve_structsize <= 0) break;
        p += v->kve_structsize;
        out[n++] = (Region){v->kve_start, v->kve_end, v->kve_protection};
    }
    free(b);
    return n;
}

/* mdbg may report success without reading anything: mark the tail and check that it changed. */
static bool by_mdbg(int pid, uint64_t addr, uint8_t *b, size_t n) {
    size_t k = n < 16 ? n : 16;
    for (int t = 0; t < 2; t++) {
        uint8_t mark = t ? 0x5A : 0xA5;
        memset(b + n - k, mark, k);
        if (mdbg_copyout(pid, (intptr_t)addr, b, n)) return false;
        for (size_t i = n - k; i < n; i++) if (b[i] != mark) return true;
    }
    return false;
}
/* Second path: locate the page in physical memory and read it from the kernel. */
static bool by_kernel(int pid, uint64_t addr, uint8_t *b, size_t n) {
    for (size_t i = 0; i < n; ) {
        unsigned long pa, len;
        if (kernel_proc_getpaddr(pid, addr + i, &pa, &len)) return false;
        size_t k = 4096 - ((addr + i) & 4095);
        if (k > n - i) k = n - i;
        if (k > len) k = len;
        if (kernel_copyout((intptr_t)(KERNEL_ADDRESS_DMAP_BASE + pa), b + i, k)) return false;
        i += k;
    }
    return true;
}
static int way;                                           /* 0 undecided, 1 mdbg, 2 kernel */
bool plat_read(int pid, uint64_t addr, void *buf, size_t n) {
    if (way != 2 && by_mdbg(pid, addr, buf, n)) { way = 1; return true; }
    if (way == 1) return false;                           /* mdbg works: the address is not valid */
    if (!by_kernel(pid, addr, buf, n)) return false;
    way = 2;
    return true;
}
/* Like the SDK's mdbg_copyin, but checking how many bytes were actually written. */
#ifndef SYS_mdbg_call
#define SYS_mdbg_call 573
#endif
long __crt_syscall(long n, ...);
static int mdbg_put(int pid, uint64_t addr, const void *buf, size_t n) {
    struct { uint64_t type, cmd; } cmd = {1, 0x13};
    struct { int pid; uint64_t src, dst, len; } a = {pid, addr, (uint64_t)(uintptr_t)buf, n};
    struct { int status; uint64_t len; } r = {0, 0};
    uint8_t caps[16], all[16];
    int me = getpid(), err = 0;
    uint64_t auth = kernel_get_ucred_authid(me);
    memset(all, 0xff, sizeof all);
    if (!auth || kernel_get_ucred_caps(me, caps)) return -100;
    if (kernel_set_ucred_authid(me, 0x4800000000000006ul) || kernel_set_ucred_caps(me, all)) err = -101;
    while (!err && a.len) {
        r.status = 0; r.len = 0;
        errno = 0;
        long k = __crt_syscall(SYS_mdbg_call, &cmd, &a, &r);
        if (k == -1 || !r.len || r.len > a.len) {
            say("    mdbg: call %ld, errno %d, status %d, written %llu", k, errno, r.status, (unsigned long long)r.len);
            err = k == -1 ? -102 : r.status ? r.status : -103;
            break;
        }
        a.src += r.len; a.dst += r.len; a.len -= r.len;
    }
    if (kernel_set_ucred_authid(me, auth) || kernel_set_ucred_caps(me, caps)) say("  warning: could not restore the payload's credentials");
    return err;
}
/* Never crosses a page: callers only write short, aligned pieces. */
static int phys_put(int pid, uint64_t addr, const void *buf, size_t n) {
    unsigned long pa, len;
    if ((addr & 4095) + n > 4096) return -110;
    if (kernel_proc_getpaddr(pid, addr, &pa, &len) || len < n) return -111;
    return kernel_copyin(buf, (intptr_t)(KERNEL_ADDRESS_DMAP_BASE + pa), n) ? -112 : 0;
}
int plat_write(int how, int pid, uint64_t addr, const void *buf, size_t n) {
    if (how == 3) return phys_put(pid, addr, buf, n);
    if (how == 1) return mdbg_put(pid, addr, buf, n);
    int old = plat_protection(pid, addr);
    if (old < 0) return -120;
    if (kernel_set_vmem_protection(pid, (intptr_t)addr, n, old | 3)) return -121;
    int e = mdbg_put(pid, addr, buf, n);
    if (kernel_set_vmem_protection(pid, (intptr_t)addr, n, old)) say("  warning: could not restore the region's protection");
    return e;
}
uint64_t plat_sym(int pid, const char *name) {
    static const char *const lib[] = {"libkernel.sprx", "libkernel_sys.sprx", "libkernel_web.sprx", "libSceLibcInternal.sprx", "libc.prx", "libc.sprx"};
    static uint32_t handle[6];
    static int have[6], who;
    if (who != pid) {
        who = pid;
        for (int i = 0; i < 6; i++) {
            have[i] = !kernel_dynlib_handle(pid, lib[i], &handle[i]);
            if (have[i]) say("  library %s: 0x%x", lib[i], handle[i]);
        }
    }
    for (int i = 0; i < 6; i++) {
        uint64_t a = have[i] ? (uint64_t)kernel_dynlib_dlsym(pid, handle[i], name) : 0;
        if (a) return a;
    }
    return 0;
}
int plat_exec(int pid, uint64_t addr, size_t n) {
    if (kernel_set_vmem_protection(pid, (intptr_t)addr, n, 7)) return -1;
    int p = plat_protection(pid, addr), q = plat_protection(pid, addr + n - 1);
    say("  protection of the new memory: %d and %d", p, q);
    return p == 7 && q == 7 ? 0 : -2;
}
bool plat_peek(int pid, uint64_t addr, void *buf, size_t n) { return by_kernel(pid, addr, buf, n); }
const char *plat_reader(void) { return way == 1 ? "mdbg" : way == 2 ? "kernel" : "none"; }
int plat_protection(int pid, uint64_t addr) { return kernel_get_vmem_protection(pid, (intptr_t)addr, 1); }
uint32_t plat_firmware(void) { return kernel_get_fw_version(); }
bool plat_version(const char *title, char *out, size_t n) {
    static const char *const at[] = {"/system_data/priv/appmeta/%s/param.json", "/user/appmeta/%s/param.json", "/mnt/sandbox/%s_000/app0/sce_sys/param.json"};
    static char b[65536]; char p[160];
    for (size_t i = 0; i < sizeof at / sizeof *at; i++) {
        snprintf(p, sizeof p, at[i], title);
        FILE *f = fopen(p, "rb"); if (!f) continue;
        size_t k = fread(b, 1, sizeof b - 1, f); fclose(f); b[k] = 0;
        const char *v = strstr(b, "\"contentVersion\""); v = v ? strchr(v + 16, '"') : NULL;
        size_t l = v ? strspn(v + 1, "0123456789.") : 0;
        if (l && l < n && v[1 + l] == '"') { memcpy(out, v + 1, l); out[l] = 0; return true; }
    }
    return false;
}
void plat_notify(const char *m) {
    static Note n;
    memset(&n, 0, sizeof n);
    snprintf(n.message, sizeof n.message, "%s", m);
    sceKernelSendNotificationRequest(0, &n, sizeof n, 0);
}
#ifndef CONSOLE_DIR
#define CONSOLE_DIR "/data/re4core"
#endif
const char *plat_dir(void) { return CONSOLE_DIR; }
