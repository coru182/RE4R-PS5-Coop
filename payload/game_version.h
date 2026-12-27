/* The build of RE4 this runtime was written for (PPSA07411, 176506 types). */
#ifndef GAME_VERSION_H
#define GAME_VERSION_H
#include <string.h>
#include "platform.h"
#define TDB_AT   0xd52d500ull
#define N_TYPES  176506u
#define N_METH   1200830u
#define SLOT_AT  (TDB_AT + 0xE8)             /* 8 padding bytes between the header and the module table (+0xF0) */
#define TEXT_END 0xadce247ull
#define CAVE_AT  0xadce280ull                /* free up to 0xadd0000: the bridge goes here */
#define NEAR_AT  0xadce800ull                /* hooks next to the code, 48 bytes each */
#define NEAR_END 0xadd0000ull
#define EXE_END  0x111d8000ull               /* end of the executable in memory */
#define PTRS_AT  0x111d7000ull               /* pointers for all other hooks: zeroed tail of the last data page */
#define TDB_END  0x10dab180ull               /* end of the data stored in the file */
#define UPDATE_AT 0x249a4f0ull               /* GuiManager:onUpdate, once per frame (240 calls in 4 s on console) */
#define UPDATE_ID 361473u
static const uint8_t UPDATE_HEAD[8] = {0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56};
#define ENC_BASE 0x6a10250ull                /* functions are stored as a distance from this point */
#define MARK_AT  0xc0c5638ull                /* only present in the supported executable */
static const char MARK[] = "RE4RDLC000000001";
static const struct { const char *name; uint32_t method; uint64_t at; } target[] = {
    {"GuiManager:onUpdate", 361473, 0x249a4f0}, {"MessageManagerBehavior:update", 772538, 0x88cfe0},
    {"KeyAssignManagerBehavior:update", 764453, 0x82c580}, {"CharacterManager:onFrameHeadUpdate", 368346, 0x19d0320}};
static inline bool rd64(int pid, uint64_t a, uint64_t *v) { return plat_read(pid, a, v, 8); }
/* It must be exactly this executable. This is decided by reading data only: reading code pages of a
 * different build through physical memory can hang the whole console. */
static inline bool same_game(int pid, uint64_t base) {
    uint32_t h[5]; uint64_t tab; char m[sizeof MARK] = {0};
    if (!plat_read(pid, base + TDB_AT, h, sizeof h) || memcmp(h, "TDB", 4) || h[1] != 71 || h[3] != N_TYPES || h[4] != N_METH) return false;
    if (!plat_read(pid, base + MARK_AT, m, sizeof MARK - 1) || memcmp(m, MARK, sizeof MARK - 1)) { say("  this is RE4, but not the supported executable"); return false; }
    if (!rd64(pid, base + TDB_AT + 0x70, &tab)) return false;
    if (tab < base) tab += base + TDB_AT;
    for (size_t i = 0; i < sizeof target / sizeof *target; i++) {
        int32_t e;
        if (!plat_read(pid, tab + target[i].method * 12ull + 8, &e, 4) || base + ENC_BASE + (int64_t)e != base + target[i].at) { say("  %s is not where it was expected", target[i].name); return false; }
    }
    return true;
}
#endif
