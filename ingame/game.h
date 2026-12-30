#ifndef GAME_H
#define GAME_H
#include "recore.h"
/* Only valid while a frame is being served: the context belongs to the calling thread. */
void *game_context(void *ctx);                  /* returns the previous one */
void game_backend(ReBackend *b, const Tdb *t, void *arena);
void *game_thread_context(void);                /* context of the current thread */
void game_frame_enter(void *c);
void game_frame_leave(void *c);
void game_drain(void);                          /* releases what is pending; main thread only */
uint32_t game_type_of(uint64_t obj);
/* The function returns a struct through memory (adds a leading argument). */
bool game_returns_memory(uint32_t type);
/* The speaker of the controller of a user becomes the place where the sounds of a listener come out. */
bool game_sound_output(uint32_t listener, uint32_t user, uint32_t settings);
/* TDB 71: functions are stored as a distance from this point of the executable. */
#define FN_BASE 0x6a10250ull
extern uint32_t game_calls, game_exceptions;
#endif
