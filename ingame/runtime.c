/* The minimum C runtime the core needs inside the game: own heap, strings and
 * jumps. File functions do not exist here: they always fail. */
#include <stddef.h>
#include <stdint.h>
#include "arena.h"

static uint8_t *cur, *lim;
static struct Free { struct Free *next; } *bins[256];
static Arena *ar;
typedef struct { uint64_t cap, bin; } Head;             /* 16 bytes, keeps alignment */

void rt_init(Arena *a) { ar = a; cur = (uint8_t *)a + A_HEAP; lim = (uint8_t *)a + a->size; }

/* Up to 1 KB in steps of 16; above that, four sizes per power of two. */
static unsigned bin_of(size_t n, size_t *cap) {
    if (n <= 1024) { unsigned b = n ? (unsigned)((n + 15) >> 4) : 1; *cap = (size_t)b << 4; return b; }
    unsigned p = 63 - (unsigned)__builtin_clzll(n - 1);
    size_t step = (size_t)1 << (p - 2), q = (n - 1 - ((size_t)1 << p)) / step;
    *cap = ((size_t)1 << p) + (q + 1) * step;
    return 65 + (p - 10) * 4 + (unsigned)q;
}
void *malloc(size_t n) {
    size_t cap;
    if (n > (1u << 30)) return NULL;
    unsigned b = bin_of(n, &cap);
    void *r = bins[b];
    if (r) bins[b] = bins[b]->next;
    else {
        if (cap + sizeof(Head) > (size_t)(lim - cur)) return NULL;
        Head *h = (Head *)cur; h->cap = cap; h->bin = b;
        r = h + 1; cur += cap + sizeof(Head);
    }
    ar->heap_used += cap;
    if ((uint64_t)(cur - (uint8_t *)ar) > ar->heap_peak) ar->heap_peak = (uint64_t)(cur - (uint8_t *)ar);
    return r;
}
void free(void *p) {
    if (!p) return;
    Head *h = (Head *)p - 1; struct Free *f = p;
    ar->heap_used -= h->cap;
    f->next = bins[h->bin]; bins[h->bin] = f;
}
void *memcpy(void *restrict d, const void *restrict s, size_t n) { void *r = d; __asm__ volatile("rep movsb" : "+D"(d), "+S"(s), "+c"(n) : : "memory"); return r; }
void *memset(void *d, int c, size_t n) { void *r = d; __asm__ volatile("rep stosb" : "+D"(d), "+c"(n) : "a"(c) : "memory"); return r; }
void *memmove(void *d, const void *s, size_t n) {
    uint8_t *a = d; const uint8_t *b = s;
    if (a <= b || a >= b + n) return memcpy(d, s, n);
    while (n--) a[n] = b[n];
    return d;
}
void *calloc(size_t a, size_t b) { size_t n; if (__builtin_mul_overflow(a, b, &n)) return NULL; void *p = malloc(n); return p ? memset(p, 0, n) : NULL; }
void *realloc(void *p, size_t n) {
    if (!p) return malloc(n);
    Head *h = (Head *)p - 1;
    if (n <= h->cap && n * 4 >= h->cap) return p;
    void *q = malloc(n);
    if (q) { memcpy(q, p, h->cap < n ? h->cap : n); free(p); }
    else if (n <= h->cap) return p;                      /* shrinking cannot fail */
    return q;
}
int memcmp(const void *a, const void *b, size_t n) { const uint8_t *x = a, *y = b; for (; n--; x++, y++) if (*x != *y) return *x - *y; return 0; }
void *memchr(const void *a, int c, size_t n) { const uint8_t *x = a; for (; n--; x++) if (*x == (uint8_t)c) return (void *)x; return NULL; }
size_t strlen(const char *s) { const char *p = s; while (*p) p++; return (size_t)(p - s); }
int strcmp(const char *a, const char *b) { while (*a && *a == *b) a++, b++; return (uint8_t)*a - (uint8_t)*b; }
int strcoll(const char *a, const char *b) { return strcmp(a, b); }
int strncmp(const char *a, const char *b, size_t n) { for (; n--; a++, b++) { if (*a != *b) return (uint8_t)*a - (uint8_t)*b; if (!*a) break; } return 0; }
char *strcpy(char *restrict d, const char *restrict s) { char *r = d; while ((*d++ = *s++)) {} return r; }
char *strchr(const char *s, int c) { for (;; s++) { if (*s == (char)c) return (char *)s; if (!*s) return NULL; } }
size_t strspn(const char *s, const char *set) { size_t n = 0; while (s[n] && strchr(set, s[n])) n++; return n; }
char *strpbrk(const char *s, const char *set) { for (; *s; s++) if (strchr(set, *s)) return (char *)s; return NULL; }
char *strstr(const char *a, const char *b) { size_t n = strlen(b); for (; *a; a++) if (!strncmp(a, b, n)) return (char *)a; return n ? NULL : (char *)a; }
int isalpha(int c) { return (unsigned)(c | 32) - 'a' < 26; }
int isdigit(int c) { return (unsigned)c - '0' < 10; }
int isalnum(int c) { return isalpha(c) || isdigit(c); }
int iscntrl(int c) { return (unsigned)c < 32 || c == 127; }
int isgraph(int c) { return (unsigned)c - 33 < 94; }
int ispunct(int c) { return isgraph(c) && !isalnum(c); }
int isspace(int c) { return c == ' ' || (unsigned)c - 9 < 5; }
int islower(int c) { return (unsigned)c - 'a' < 26; }
int isupper(int c) { return (unsigned)c - 'A' < 26; }
int isxdigit(int c) { return isdigit(c) || (unsigned)(c | 32) - 'a' < 6; }
int tolower(int c) { return isupper(c) ? c | 32 : c; }
int toupper(int c) { return islower(c) ? c & ~32 : c; }

__attribute__((naked, returns_twice)) int setjmp(void *b) {
    __asm__("movq %rbx,(%rdi)\n movq %rbp,8(%rdi)\n movq %r12,16(%rdi)\n movq %r13,24(%rdi)\n movq %r14,32(%rdi)\n movq %r15,40(%rdi)\n"
            "leaq 8(%rsp),%rax\n movq %rax,48(%rdi)\n movq (%rsp),%rax\n movq %rax,56(%rdi)\n xorl %eax,%eax\n ret");
}
__attribute__((naked, noreturn)) void longjmp(void *b, int v) {
    __asm__("movl %esi,%eax\n testl %eax,%eax\n jnz 1f\n incl %eax\n1: movq (%rdi),%rbx\n movq 8(%rdi),%rbp\n movq 16(%rdi),%r12\n movq 24(%rdi),%r13\n"
            "movq 32(%rdi),%r14\n movq 40(%rdi),%r15\n movq 48(%rdi),%rsp\n jmpq *56(%rdi)");
}
void rt_fatal(const char *m);
_Noreturn void abort(void) { rt_fatal("abort"); __builtin_unreachable(); }
_Noreturn void exit(int c) { (void)c; rt_fatal("exit"); __builtin_unreachable(); }

/* Files, system and locale: unavailable inside the game. */
static int err;
int *__error(void) { return &err; }
int __isthreaded = 1;
void *__stdinp, *__stdoutp, *__stderrp;
#define NO(type, name, val) type name() { return val; }
#pragma clang diagnostic ignored "-Wdeprecated-non-prototype"
#pragma clang diagnostic ignored "-Wincompatible-library-redeclaration"
/* Lua only uses the first field: the decimal point. */
void *localeconv(void) { static const char *c[16]; c[0] = "."; return c; }
NO(void *, fopen, 0) NO(void *, freopen, 0) NO(void *, tmpfile, 0) NO(int, fclose, -1) NO(int, feof, 1) NO(int, ferror, 1)
NO(int, fflush, 0) NO(void *, fgets, 0) NO(int, fprintf, 0) NO(int, fputc, -1) NO(int, fputs, -1) NO(size_t, fread, 0) NO(size_t, fwrite, 0)
NO(int, fseek, -1) NO(long, ftell, -1) NO(int, getc, -1) NO(int, ungetc, -1) NO(int, __srget, -1) NO(int, setvbuf, -1)
NO(void *, getenv, 0) NO(int, remove, -1) NO(int, rename, -1) NO(int, system, -1) NO(void *, tmpnam, 0) NO(void *, setlocale, 0)
/* Own calendar (UTC). */
struct tm { int tm_sec, tm_min, tm_hour, tm_mday, tm_mon, tm_year, tm_wday, tm_yday, tm_isdst; long tm_gmtoff; char *tm_zone; };
static long days(long y, int m, int d) {                 /* days since 1970; m: 1..12 */
    y -= m <= 2;
    long era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400, doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    return era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468;
}
struct tm *gmtime(const long *t) {
    static struct tm r;
    long d = *t / 86400, s = *t % 86400;
    if (s < 0) s += 86400, d--;
    long z = d + 719468, era = (z >= 0 ? z : z - 146096) / 146097, doe = z - era * 146097, yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    long doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153, m = mp < 10 ? mp + 3 : mp - 9, y = yoe + era * 400 + (m <= 2);
    memset(&r, 0, sizeof r);
    r.tm_sec = (int)(s % 60); r.tm_min = (int)(s / 60 % 60); r.tm_hour = (int)(s / 3600);
    r.tm_mday = (int)(doy - (153 * mp + 2) / 5 + 1); r.tm_mon = (int)m - 1; r.tm_year = (int)(y - 1900);
    r.tm_wday = (int)(((d + 4) % 7 + 7) % 7); r.tm_yday = (int)(d - days(y, 1, 1));
    return &r;
}
struct tm *localtime(const long *t) { return gmtime(t); }
long mktime(struct tm *m) {
    long mon = m->tm_mon, y = m->tm_year + 1900L + mon / 12; mon %= 12; if (mon < 0) mon += 12, y--;
    long t = (days(y, (int)mon + 1, 1) + m->tm_mday - 1) * 86400 + m->tm_hour * 3600L + m->tm_min * 60L + m->tm_sec;
    *m = *gmtime(&t); return t;
}
size_t strftime(char *restrict o, size_t max, const char *restrict f, const struct tm *restrict t) {
    static const char *const wd[] = {"Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"};
    static const char *const mn[] = {"January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"};
    size_t n = 0;
    for (; *f; f++) {
        char b[64]; const char *s = b; int v = 0, w = 0, cut = 0;
        b[0] = *f; b[1] = 0;
        if (*f == '%' && f[1]) switch (*++f) {
        case 'Y': v = t->tm_year + 1900; w = 4; break; case 'y': v = t->tm_year % 100; w = 2; break;
        case 'm': v = t->tm_mon + 1; w = 2; break; case 'd': v = t->tm_mday; w = 2; break;
        case 'H': v = t->tm_hour; w = 2; break; case 'I': v = (t->tm_hour + 11) % 12 + 1; w = 2; break;
        case 'M': v = t->tm_min; w = 2; break; case 'S': v = t->tm_sec; w = 2; break; case 'j': v = t->tm_yday + 1; w = 3; break;
        case 'p': s = t->tm_hour < 12 ? "AM" : "PM"; break;
        case 'a': cut = 3; /* fall through */ case 'A': s = wd[t->tm_wday]; break;
        case 'b': cut = 3; /* fall through */ case 'B': s = mn[t->tm_mon]; break;
        case 'c': s = strftime(b, sizeof b, "%a %b %d %H:%M:%S %Y", t) ? b : ""; break;
        case 'x': case 'D': s = strftime(b, sizeof b, "%m/%d/%y", t) ? b : ""; break;
        case 'X': case 'T': s = strftime(b, sizeof b, "%H:%M:%S", t) ? b : ""; break;
        case 'F': s = strftime(b, sizeof b, "%Y-%m-%d", t) ? b : ""; break;
        default: b[0] = *f; break;
        }
        if (w) { b[w] = 0; for (int i = w; i--; v /= 10) b[i] = (char)('0' + v % 10); }
        for (int i = 0; s[i] && (!cut || i < cut); i++) { if (n + 1 >= max) return 0; o[n++] = s[i]; }
    }
    if (max) o[n] = 0;
    return n;
}
void clearerr() {}
long clock(void) { return 0; }                           /* os.clock is replaced in ingame.c */
double difftime(long a, long b) { return (double)(a - b); }
char *strerror(int e) { (void)e; return (char *)"unavailable"; }
