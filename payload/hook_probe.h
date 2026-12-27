/* Builds the jump and the counter. No dependencies, so it is tested as-is on PC. */
#ifndef HOOK_H
#define HOOK_H
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
enum { ENTRY = 8, CAVE = 21 };
/* push rbp; mov rbp,rsp; push r15; push r14 : position independent, can be moved as they are. */
static const uint8_t PROLOGUE[ENTRY] = {0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56};
static inline bool rel32(uint64_t next, uint64_t to, uint8_t *out) {
    int64_t d = (int64_t)(to - next); int32_t v = (int32_t)d;
    if (v != d) return false;
    memcpy(out, &v, 4); return true;
}
/* cave: lock inc qword [counter]; original instructions; jmp function+8 */
static inline bool hook_build(uint64_t fn, uint64_t cave, uint64_t counter, uint8_t entry[ENTRY], uint8_t code[CAVE]) {
    static const uint8_t inc[4] = {0xF0, 0x48, 0xFF, 0x05};
    memcpy(code, inc, 4);
    memcpy(code + 8, PROLOGUE, ENTRY);
    code[16] = 0xE9;
    entry[0] = 0xE9;
    memset(entry + 5, 0x90, 3);
    return !(fn & 7) && rel32(cave + 8, counter, code + 4) && rel32(cave + CAVE, fn + ENTRY, code + 17) && rel32(fn + 5, cave, entry + 1);
}
#endif
