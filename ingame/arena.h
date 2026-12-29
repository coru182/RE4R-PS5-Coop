/* Memory block shared by the game and the payload. */
#ifndef ARENA_H
#define ARENA_H
#include <stddef.h>
#include <stdint.h>
enum { A_STACK = 0x10000, A_STACK_END = 0x50000, A_FAR = 0x50000, FAR_STEP = 128, A_IMAGE = 0x60000, A_HOOKS = 0x170000, A_LOG = 0x180000, A_LOG_SIZE = 0x40000,
       A_SCRIPT = 0x1C0000, A_SCRIPT_SIZE = 0x300000, A_OUT = 0x4C0000, A_OUT_SIZE = 0x100000, A_HEAP = 0x5C0000 };
enum { MAX_SCRIPTS = 16 };
enum { MAX_HOOKS = 512, HOOK_IDS = 8, H_FREE = 0, H_ASKED, H_ACTIVE, H_REJECTED, H_NEW };
typedef struct {
    uint64_t entry, tramp;                      /* used by the common entry stub: do not move */
    uint64_t fn, calls;
    volatile uint32_t state;
    uint32_t shared, n, ids[HOOK_IDS], method[HOOK_IDS];   /* shared: how many functions use the same address */
    uint8_t pad[20];
} HookSlot;
_Static_assert(sizeof(HookSlot) == 128, "HookSlot");
#define A_MAGIC 0x41554c3245520001ull
/* Minimum heap to open the full TDB (RE4: 19 MB measured, plus margin). */
#define TDB_HEAP (26u << 20)
enum { S_NEW, S_LUA, S_LOAD, S_RUN, S_FAIL, S_PAUSE };
typedef struct {
    uint64_t magic, entry, stack_top;           /* used by the bridge: do not move */
    uint64_t size, tdb, tdb_avail, tsc_hz;
    uint32_t nscripts, dry;                     /* dry: dry run, nothing is modified */
    struct { uint32_t off, len; char name[56]; } script[MAX_SCRIPTS];
    /* Mod files: saved ones come in through file[]; changed ones go out one at a time through A_OUT. */
    struct { uint32_t off, len; char name[56]; } file[MAX_SCRIPTS];
    uint32_t nfiles; volatile uint32_t out_state, out_len; char out_name[64];   /* out_state: 0 free, 1 ready to be saved */
    volatile uint32_t state, frames, errors, log_len, busy, types, calls, exceptions, hooks, missed, unloaded, filtered, stop, stopped, entries, rescued;
    volatile uint32_t last_call, last_hook, last_event;    /* black box: what was running */
    volatile uint32_t fault, fault_ack; uint64_t fault_ctx[48], fault_stack[48], fault_calls[24], fault_addr;
    uint64_t base, f_sigaction, f_usleep;
    volatile uint64_t heap_used, heap_peak;
    volatile uint64_t cyc_sum[2], cyc_max[2], cyc_n[2];   /* [0] in the menu, [1] in game */
    volatile uint64_t load_cyc, frame_cyc;
} Arena;
#endif
