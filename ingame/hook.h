#ifndef HOOKENG_H
#define HOOKENG_H
#include "arena.h"
#include "recore.h"
void hooks_init(Arena *a, ReBackend *b, const Tdb *t);
void hooks_core(ReCore *c);
void hooks_spent(double unit, double *all, char *most, size_t size);     /* time in the script since the last call: all of it, and the hooks that take the most */
void hooks_threads(uint32_t *threads, uint32_t *met);
void hooks_commit(void);                         /* publishes hooks requested since the last call */
bool entries_install(void (*on_frame_end)(void));   /* attaches to the frame stages */
void entries_remove(void);
/* Only one game thread may use Lua at a time. Returns false if it was busy for too long. */
bool lua_enter(void);
void lua_leave(void);
#endif
