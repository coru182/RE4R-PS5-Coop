#ifndef PLATFORM_H
#define PLATFORM_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#define DUMP_MAGIC "TDBDUMP1"
typedef struct { char magic[8]; uint64_t mapbase, tdb, size; uint32_t fw, pid; char title[16]; uint8_t pad[8]; } DumpHeader;
_Static_assert(sizeof(DumpHeader) == 64, "header");

/* What differs between the console and the PC tests. */
typedef struct { int pid; char title[16]; } Proc;
int plat_games(Proc *out, int max);                       /* running games */
typedef struct { uint64_t start, end; int prot; } Region;
uint64_t plat_mapbase(int pid);                           /* start of the executable, 0 on failure */
int plat_regions(int pid, Region *out, int max);          /* memory map, -1 on failure */
bool plat_read(int pid, uint64_t addr, void *buf, size_t n);
const char *plat_reader(void);                            /* which read method worked */
/* 0 = everything was written; otherwise an error code.
 * how: 1 = mdbg, 2 = mdbg after enabling writes, 3 = from the kernel, through physical memory. */
int plat_write(int how, int pid, uint64_t addr, const void *buf, size_t n);
uint64_t plat_sym(int pid, const char *name);             /* address of a system function in the game, 0 if absent */
int plat_exec(int pid, uint64_t addr, size_t n);          /* makes a region executable; 0 = ok */
bool plat_peek(int pid, uint64_t addr, void *buf, size_t n);  /* reads through physical memory */
int plat_protection(int pid, uint64_t addr);              /* protection of a page, -1 on failure */
uint32_t plat_firmware(void);
bool plat_version(const char *title, char *out, size_t n);  /* version of an installed game, as its own file says */
void plat_notify(const char *msg);
const char *plat_dir(void);
void say(const char *f, ...);                             /* report */
#endif
