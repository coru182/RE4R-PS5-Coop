#ifndef RECORE_H
#define RECORE_H
#include "lua.h"
#include "tdb.h"

/* The only part that differs between PC and console. Any of these may be NULL. */
typedef struct {
    void *ctx;
    /* Call into the game. Leave one value on the Lua stack and return true; false = unavailable. */
    bool (*invoke)(void *ctx, lua_State *L, uint32_t method, uint64_t obj, int first_arg, int nargs);
    bool (*get_field)(void *ctx, lua_State *L, uint32_t field, uint64_t obj);
    bool (*set_field)(void *ctx, lua_State *L, uint32_t field, uint64_t obj, int value_idx);
    /* Same, on a detached value in our own memory. */
    bool (*get_raw)(void *ctx, lua_State *L, uint32_t type, const void *p);
    bool (*set_raw)(void *ctx, lua_State *L, uint32_t type, void *p, int value_idx);
    uint64_t (*singleton)(void *ctx, const char *type, bool native);
    bool (*hook)(void *ctx, uint32_t method, int hook_id);
    bool (*readable)(void *ctx, uint64_t addr, size_t n);
    uint32_t (*object_type)(void *ctx, uint64_t addr);       /* type of a live object, 0 if it is not one */
    uint64_t (*runtime_type)(void *ctx, uint32_t type);      /* System.Type object for a type */
    uint64_t (*new_string)(void *ctx, const char *s, size_t n);
    bool (*array)(void *ctx, lua_State *L, uint64_t arr, int64_t i);  /* i < 0: push the length; otherwise push the element */
    uint64_t (*new_instance)(void *ctx, uint32_t type);
    uint64_t (*resource)(void *ctx, const char *type, const char *path);
    uint64_t (*holder)(void *ctx, uint64_t res, uint32_t type);
    /* force: always; otherwise only if the object is already shared. Returns whether it took a reference. */
    bool (*retain)(void *ctx, uint64_t obj, bool force);
    void (*release)(void *ctx, uint64_t obj);
    bool dry;                                                /* dry run: do not write to the game */
    void (*log)(void *ctx, const char *level, const char *msg);
} ReBackend;

typedef struct ReCore ReCore;
ReCore *recore_new(const Tdb *t, const ReBackend *b, const char *data_dir);
void recore_free(ReCore *c);
lua_State *recore_lua(ReCore *c);
bool recore_load(ReCore *c, const char *chunk, size_t n, const char *name);
/* event: "frame", "draw_ui", "reset", "pre:Name", "post:Name". Returns the number of errors. */
int recore_fire(ReCore *c, const char *event);
void recore_report(ReCore *c);
int recore_errors(const ReCore *c);
void recore_fail(ReCore *c, const char *msg);                /* record an error raised by a hook */
int recore_missing(ReCore *c);
/* For the backend: move values between Lua and the game. n: 2, 3, 4; 5 = quaternion (x,y,z,w). */
void recore_push_vec(lua_State *L, int n, const float *v);
void recore_push_value(lua_State *L, uint32_t type, const void *data, size_t n);
void recore_count(lua_State *L, const char *group, const char *key);
void recore_push_object(lua_State *L, uint64_t addr, uint32_t type);
const void *recore_to_value(lua_State *L, int i, uint32_t type, size_t *n);   /* bytes of a value of that type, or NULL */
const float *recore_to_vec(lua_State *L, int i);
uint64_t recore_to_addr(lua_State *L, int i);
#endif
