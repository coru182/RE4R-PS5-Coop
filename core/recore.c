#include "recore.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "lauxlib.h"
#include "lualib.h"

struct ReCore { const Tdb *t; ReBackend b; lua_State *L; int errors, nhooks; char dir[512]; };
extern const char recore_prelude[];
extern const size_t recore_prelude_len;

#define CORE(L) (*(ReCore **)lua_getextraspace(L))
enum { VEC = 4 };
typedef struct { float v[VEC]; int n; } Vec;               /* n: 2,3,4; 5 = quaternion (x,y,z,w) */
typedef struct { uint32_t id; } Ref;                       /* type, method or field */
typedef struct { uint64_t addr; uint32_t type; bool owned; } Obj;
typedef struct { uint32_t type, size; uint64_t align; uint8_t data[]; } Val;
#define T_TYPE "RETypeDefinition"
#define T_METH "REMethodDefinition"
#define T_FIELD "REField"
#define T_OBJ "REManagedObject"
#define T_VAL "ValueType"
#define T_RES "REResource"
typedef struct { uint64_t addr; } Res;

static void corelog(ReCore *c, const char *lv, const char *m) { if (c->b.log) c->b.log(c->b.ctx, lv, m); }
static void count(lua_State *L, const char *group, const char *key) {
    lua_getfield(L, LUA_REGISTRYINDEX, "recore.stats");
    luaL_getsubtable(L, -1, group);
    lua_getfield(L, -1, key);
    lua_Integer n = lua_tointeger(L, -1);
    lua_pop(L, 1);
    lua_pushinteger(L, n + 1);
    lua_setfield(L, -2, key);
    lua_pop(L, 2);
}

/* ------------------------------------------------- types, methods, fields */
static int push_ref(lua_State *L, const char *mt, uint32_t id) {
    if (!id) { lua_pushnil(L); return 1; }
    luaL_getsubtable(L, LUA_REGISTRYINDEX, mt[2] == 'T' ? "recore.ty" : mt[2] == 'M' ? "recore.me" : "recore.fi");
    if (lua_rawgeti(L, -1, id) == LUA_TNIL) {
        lua_pop(L, 1);
        ((Ref *)lua_newuserdatauv(L, sizeof(Ref), 0))->id = id;
        luaL_setmetatable(L, mt);
        lua_pushvalue(L, -1);
        lua_rawseti(L, -3, id);
    }
    lua_remove(L, -2);
    return 1;
}
#define SELF(mt) const Tdb *t = CORE(L)->t; uint32_t id = ((Ref *)luaL_checkudata(L, 1, mt))->id; (void)t
static uint32_t arg_type(lua_State *L, int i) {
    if (lua_type(L, i) == LUA_TSTRING) return tdb_find_type(CORE(L)->t, lua_tostring(L, i));
    Ref *r = luaL_testudata(L, i, T_TYPE);
    return r ? r->id : 0;
}
static int ty_full(lua_State *L) { SELF(T_TYPE); lua_pushstring(L, t->full[id]); return 1; }
static int ty_name(lua_State *L) { SELF(T_TYPE); lua_pushstring(L, tdb_type_name(t, id)); return 1; }
static int ty_ns(lua_State *L) { SELF(T_TYPE); lua_pushstring(L, tdb_type_ns(t, id)); return 1; }
static int ty_parent(lua_State *L) { SELF(T_TYPE); return push_ref(L, T_TYPE, tdb_type_parent(t, id)); }
static int ty_decl(lua_State *L) { SELF(T_TYPE); return push_ref(L, T_TYPE, tdb_type_declaring(t, id)); }
static int ty_size(lua_State *L) { SELF(T_TYPE); lua_pushinteger(L, tdb_type_size(t, id)); return 1; }
static int ty_fqn(lua_State *L) { SELF(T_TYPE); lua_pushinteger(L, tdb_type_fqn(t, id)); return 1; }
static int ty_isval(lua_State *L) { SELF(T_TYPE); lua_pushboolean(L, tdb_type_objkind(t, id) == 5); return 1; }
static int ty_isa(lua_State *L) {
    SELF(T_TYPE); uint32_t o = arg_type(L, 2);
    lua_pushboolean(L, o && tdb_is_a(t, id, o)); return 1;
}
static int ty_method(lua_State *L) {
    SELF(T_TYPE); const char *n = luaL_checkstring(L, 2);
    uint32_t m = tdb_find_method(t, id, n);
    if (!m) { char k[512]; snprintf(k, sizeof k, "%s:%s", t->full[id], n); count(L, "methods not found", k); }
    return push_ref(L, T_METH, m);
}
static int ty_field(lua_State *L) {
    SELF(T_TYPE); const char *n = luaL_checkstring(L, 2);
    uint32_t f = tdb_find_field(t, id, n);
    if (!f) { char k[512]; snprintf(k, sizeof k, "%s:%s", t->full[id], n); count(L, "fields not found", k); }
    return push_ref(L, T_FIELD, f);
}
static int list(lua_State *L, const char *mt, uint32_t first, uint32_t n) {
    lua_createtable(L, (int)n, 0);
    for (uint32_t i = 0; i < n; i++) { push_ref(L, mt, first + i); lua_rawseti(L, -2, i + 1); }
    return 1;
}
static int ty_methods(lua_State *L) { SELF(T_TYPE); uint32_t n, f = tdb_type_methods(t, id, &n); return list(L, T_METH, f, n); }
static int ty_fields(lua_State *L) { SELF(T_TYPE); uint32_t n, f = tdb_type_fields(t, id, &n); return list(L, T_FIELD, f, n); }

static int me_name(lua_State *L) { SELF(T_METH); lua_pushstring(L, tdb_method_name(t, id)); return 1; }
static int me_decl(lua_State *L) { SELF(T_METH); return push_ref(L, T_TYPE, tdb_method_declaring(t, id)); }
static int me_ret(lua_State *L) { SELF(T_METH); return push_ref(L, T_TYPE, tdb_method_return(t, id)); }
static int me_np(lua_State *L) { SELF(T_METH); lua_pushinteger(L, tdb_method_nparams(t, id)); return 1; }
static int me_static(lua_State *L) { SELF(T_METH); lua_pushboolean(L, tdb_method_flags(t, id) & TDB_STATIC); return 1; }
static int me_params(lua_State *L) {
    SELF(T_METH); uint32_t n = tdb_method_nparams(t, id);
    lua_createtable(L, (int)n, 0);
    for (uint32_t i = 0; i < n; i++) { push_ref(L, T_TYPE, tdb_method_param_type(t, id, i)); lua_rawseti(L, -2, i + 1); }
    return 1;
}
static int me_func(lua_State *L) {
    SELF(T_METH); const void *f = tdb_method_function(t, id);
    if (f) lua_pushlightuserdata(L, (void *)f); else lua_pushnil(L);
    return 1;
}

/* Address from whatever the script passes. */
static uint64_t to_addr(lua_State *L, int i) {
    Obj *o; Val *v;
    switch (lua_type(L, i)) {
    case LUA_TNUMBER: return lua_isinteger(L, i) ? (uint64_t)lua_tointeger(L, i) : (uint64_t)(int64_t)lua_tonumber(L, i);
    case LUA_TBOOLEAN: return (uint64_t)lua_toboolean(L, i);
    case LUA_TLIGHTUSERDATA: return (uint64_t)(uintptr_t)lua_touserdata(L, i);
    case LUA_TUSERDATA:
        if ((o = luaL_testudata(L, i, T_OBJ))) return o->addr;
        if ((v = luaL_testudata(L, i, T_VAL))) return (uint64_t)(uintptr_t)v->data;
        { Res *re = luaL_testudata(L, i, T_RES); if (re) return re->addr; }
    }
    return 0;
}
static int do_invoke(lua_State *L, uint32_t m, uint64_t obj, int first) {
    ReCore *c = CORE(L);
    char k[512];
    if (c->b.invoke && c->b.invoke(c->b.ctx, L, m, obj, first, lua_gettop(L) - first + 1)) return 1;
    snprintf(k, sizeof k, "%s:%s", c->t->full[tdb_method_declaring(c->t, m)], tdb_method_name(c->t, m));
    count(L, "game calls", k);
    lua_pushnil(L);
    return 1;
}
static int me_call(lua_State *L) { SELF(T_METH); return do_invoke(L, id, to_addr(L, 2), lua_gettop(L) < 3 ? lua_gettop(L) + 1 : 3); }

static int fi_name(lua_State *L) { SELF(T_FIELD); lua_pushstring(L, tdb_field_name(t, id)); return 1; }
static int fi_type(lua_State *L) { SELF(T_FIELD); return push_ref(L, T_TYPE, tdb_field_type(t, id)); }
static int fi_decl(lua_State *L) { SELF(T_FIELD); return push_ref(L, T_TYPE, tdb_field_declaring(t, id)); }
static int fi_static(lua_State *L) { SELF(T_FIELD); lua_pushboolean(L, tdb_field_flags(t, id) & TDB_STATIC); return 1; }
static int fi_offp(lua_State *L) { SELF(T_FIELD); lua_pushinteger(L, tdb_field_offset(t, id)); return 1; }
static int fi_offb(lua_State *L) {
    /* The base offset sits right before the vtable, which the game creates at startup. */
    SELF(T_FIELD); ReCore *c = CORE(L); const char *vt = tdb_type_vt(t, tdb_field_declaring(t, id));
    int32_t base = 0;
    /* In a snapshot the address belongs to the console: only follow it if the backend says it is readable. */
    if (vt && c->b.readable && c->b.readable(c->b.ctx, (uintptr_t)vt - 8, 4)) memcpy(&base, vt - 8, 4); else count(L, "avisos", "get_offset_from_base without the game: base offset unavailable");
    lua_pushinteger(L, (lua_Integer)base + tdb_field_offset(t, id)); return 1;
}
static int read_field(lua_State *L, uint32_t f, uint64_t obj) {
    ReCore *c = CORE(L);
    if (!f || !c->b.get_field || !c->b.get_field(c->b.ctx, L, f, obj)) {
        if (f) count(L, "game field reads", tdb_field_name(c->t, f));
        lua_pushnil(L);
    }
    return 1;
}
static int fi_data(lua_State *L) { SELF(T_FIELD); return read_field(L, id, to_addr(L, 2)); }

/* --------------------------------------------------- managed objects */
static int push_obj(lua_State *L, uint64_t addr, uint32_t type) {
    Obj *o = lua_newuserdatauv(L, sizeof *o, 0);
    ReCore *c = CORE(L);
    o->addr = addr; o->type = type;
    o->owned = addr && c->b.retain && c->b.retain(c->b.ctx, addr, false);
    luaL_setmetatable(L, T_OBJ);
    return 1;
}
#define OBJ() Obj *o = luaL_checkudata(L, 1, T_OBJ)
static int ob_addr(lua_State *L) { OBJ(); lua_pushinteger(L, (lua_Integer)o->addr); return 1; }
static int ob_type(lua_State *L) { OBJ(); return push_ref(L, T_TYPE, o->type); }
static int ob_retain(lua_State *L) {
    OBJ(); ReCore *c = CORE(L);
    if (!o->owned && o->addr && c->b.retain) o->owned = c->b.retain(c->b.ctx, o->addr, true);
    lua_settop(L, 1); return 1;
}
static int ob_gc(lua_State *L) {
    OBJ(); ReCore *c = CORE(L);
    if (o->owned && c->b.release) c->b.release(c->b.ctx, o->addr);
    o->owned = false; return 0;
}
static int ob_eq(lua_State *L) {
    Obj *a = luaL_testudata(L, 1, T_OBJ), *b = luaL_testudata(L, 2, T_OBJ);
    lua_pushboolean(L, a && b && a->addr == b->addr && a->type == b->type); return 1;
}
static int call_named(lua_State *L, uint32_t type, uint64_t addr) {
    const char *n = luaL_checkstring(L, 2);
    uint32_t m = type ? tdb_find_method(CORE(L)->t, type, n) : 0;
    if (m) return do_invoke(L, m, addr, 3);
    char k[512]; snprintf(k, sizeof k, "%s:%s", type ? CORE(L)->t->full[type] : "?", n);
    count(L, "methods not found", k);
    lua_pushnil(L); return 1;
}
static int ob_call(lua_State *L) { OBJ(); return call_named(L, o->type, o->addr); }
static int ob_get(lua_State *L) { OBJ(); return read_field(L, o->type ? tdb_find_field(CORE(L)->t, o->type, luaL_checkstring(L, 2)) : 0, o->addr); }
static int arr_size(lua_State *L) {
    OBJ(); ReCore *c = CORE(L);
    if (!c->b.array || !c->b.array(c->b.ctx, L, o->addr, -1)) return luaL_error(L, "not an array");
    return 1;
}
static int arr_get(lua_State *L) {
    OBJ(); ReCore *c = CORE(L); lua_Integer i = luaL_checkinteger(L, 2);
    if (i < 0 || !c->b.array || !c->b.array(c->b.ctx, L, o->addr, i)) lua_pushnil(L);
    return 1;
}
static int arr_all(lua_State *L) {
    OBJ(); ReCore *c = CORE(L);
    arr_size(L);
    lua_Integer n = lua_tointeger(L, -1);
    lua_createtable(L, (int)(n < 4096 ? n : 4096), 0);
    for (lua_Integer i = 0, k = 1; i < n; i++) {
        if (!c->b.array(c->b.ctx, L, o->addr, i)) lua_pushnil(L);
        if (lua_isnil(L, -1)) lua_pop(L, 1); else lua_rawseti(L, -2, k++);
    }
    return 1;
}
/* Anything the mod uses on an object that does not exist is counted. */
static int ob_index(lua_State *L) {
    luaL_getmetatable(L, T_OBJ); lua_pushvalue(L, 2); lua_rawget(L, -2);
    if (lua_isnil(L, -1)) { char k[128]; snprintf(k, sizeof k, "objeto:%s", luaL_tolstring(L, 2, NULL)); count(L, "unimplemented API", k); lua_pushnil(L); }
    return 1;
}
static int ob_set(lua_State *L) {
    OBJ(); ReCore *c = CORE(L);
    uint32_t f = o->type ? tdb_find_field(c->t, o->type, luaL_checkstring(L, 2)) : 0;
    luaL_checkany(L, 3);
    if (f && c->b.dry) count(L, "writes skipped (dry run)", tdb_field_name(c->t, f));
    else if (!f || !c->b.set_field || !c->b.set_field(c->b.ctx, L, f, o->addr, 3))
        count(L, "game field writes", luaL_checkstring(L, 2));
    return 0;
}

/* Memory: own values (bounds checked) or game objects (if the backend allows it). */
static uint8_t *mem(lua_State *L, size_t n, bool wr) {
    lua_Integer off = luaL_checkinteger(L, 2);
    Val *v = luaL_testudata(L, 1, T_VAL);
    if (v) {
        luaL_argcheck(L, off >= 0 && (uint64_t)off + n <= v->size, 2, "outside the ValueType");
        return v->data + off;
    }
    OBJ(); ReCore *c = CORE(L);
    if (!o->addr || !c->b.readable || !c->b.readable(c->b.ctx, o->addr + off, n)) luaL_error(L, "game memory unavailable");
    if (wr && c->b.dry) { static uint64_t trash; count(L, "writes skipped (dry run)", "direct memory write"); return (uint8_t *)&trash; }
    return (uint8_t *)(uintptr_t)(o->addr + off);
}
#define RW(name, T, push, get) \
    static int rd_##name(lua_State *L) { T x; memcpy(&x, mem(L, sizeof x, false), sizeof x); push(L, x); return 1; } \
    static int wr_##name(lua_State *L) { T x = (T)get(L, 3); memcpy(mem(L, sizeof x, true), &x, sizeof x); return 0; }
RW(byte, uint8_t, lua_pushinteger, luaL_checkinteger)
RW(short, uint16_t, lua_pushinteger, luaL_checkinteger)
RW(dword, uint32_t, lua_pushinteger, luaL_checkinteger)
RW(qword, int64_t, lua_pushinteger, luaL_checkinteger)
RW(float, float, lua_pushnumber, luaL_checknumber)
RW(double, double, lua_pushnumber, luaL_checknumber)
#define RWREG {"read_byte", rd_byte}, {"write_byte", wr_byte}, {"read_short", rd_short}, {"write_short", wr_short}, \
    {"read_dword", rd_dword}, {"write_dword", wr_dword}, {"read_qword", rd_qword}, {"write_qword", wr_qword}, \
    {"read_float", rd_float}, {"write_float", wr_float}, {"read_double", rd_double}, {"write_double", wr_double}

static Val *push_val(lua_State *L, uint32_t type) {
    uint32_t n = tdb_type_size(CORE(L)->t, type);
    /* For value types the size includes a 0x10 object header. Over-allocate. */
    if (n < 16) n = 16;
    if (n > 1 << 20) luaL_error(L, "ValueType too large");
    Val *v = lua_newuserdatauv(L, sizeof *v + n, 0);
    memset(v, 0, sizeof *v + n);
    v->type = type; v->size = n;
    luaL_setmetatable(L, T_VAL);
    return v;
}
static int va_new(lua_State *L) {
    uint32_t ty = arg_type(L, 1);
    luaL_argcheck(L, ty, 1, "invalid type");
    push_val(L, ty); return 1;
}
#define VAL() Val *v = luaL_checkudata(L, 1, T_VAL)
static int va_addr(lua_State *L) { VAL(); lua_pushinteger(L, (lua_Integer)(uintptr_t)v->data); return 1; }
static int va_type(lua_State *L) { VAL(); return push_ref(L, T_TYPE, v->type); }
static int va_call(lua_State *L) { VAL(); return call_named(L, v->type, (uint64_t)(uintptr_t)v->data); }
/* Numeric fields of an own value can be read without the game. */
static int va_field(lua_State *L, bool set) {
    VAL(); const Tdb *t = CORE(L)->t;
    uint32_t f = tdb_find_field(t, v->type, luaL_checkstring(L, 2));
    if (!f) { if (!set) lua_pushnil(L); return !set; }
    const char *ty = t->full[tdb_field_type(t, f)];
    size_t off = tdb_field_offset(t, f);
    ReCore *c = CORE(L);
    if (off < v->size) {
        if (set && c->b.set_raw && c->b.set_raw(c->b.ctx, L, tdb_field_type(t, f), v->data + off, 3)) return 0;
        if (!set && c->b.get_raw && c->b.get_raw(c->b.ctx, L, tdb_field_type(t, f), v->data + off)) return 1;
    }
    bool fl = !strcmp(ty, "System.Single"), b1 = !strcmp(ty, "System.Boolean");
    bool i4 = !strcmp(ty, "System.Int32") || !strcmp(ty, "System.UInt32");
    if ((!fl && !b1 && !i4) || off + 4 > v->size) {
        count(L, "unsupported ValueType fields", ty);
        if (!set) lua_pushnil(L);
        return !set;
    }
    uint8_t *p = v->data + off;
    if (set) {
        if (fl) { float x = (float)luaL_checknumber(L, 3); memcpy(p, &x, 4); }
        else if (b1) *p = (uint8_t)lua_toboolean(L, 3);
        else { uint32_t x = (uint32_t)luaL_checkinteger(L, 3); memcpy(p, &x, 4); }
        return 0;
    }
    if (fl) { float x; memcpy(&x, p, 4); lua_pushnumber(L, x); }
    else if (b1) lua_pushboolean(L, *p);
    else { int32_t x; memcpy(&x, p, 4); lua_pushinteger(L, !strcmp(ty, "System.Int32") ? (lua_Integer)x : (lua_Integer)(uint32_t)x); }
    return 1;
}
static int va_get(lua_State *L) { return va_field(L, false); }
static int va_set(lua_State *L) { return va_field(L, true); }

/* --------------------------------------------------------------------- sdk */
static int s_find(lua_State *L) {
    const char *n = luaL_checkstring(L, 1); uint32_t ty = tdb_find_type(CORE(L)->t, n);
    if (!ty) count(L, "types not found", n);
    return push_ref(L, T_TYPE, ty);
}
static int s_typeof(lua_State *L) {
    const Tdb *t = CORE(L)->t; const char *n = luaL_checkstring(L, 1);
    uint32_t ty = tdb_find_type(t, n);
    if (!ty) { count(L, "types not found", n); lua_pushnil(L); return 1; }
    ReCore *c = CORE(L);
    uint64_t live = c->b.runtime_type ? c->b.runtime_type(c->b.ctx, ty) : 0;
    if (live) return push_obj(L, live, c->b.object_type ? c->b.object_type(c->b.ctx, live) : 0);
    /* Without the game: a placeholder object, distinct per type. */
    luaL_getsubtable(L, LUA_REGISTRYINDEX, "recore.typeof");
    if (lua_rawgeti(L, -1, ty) == LUA_TNIL) {
        lua_pop(L, 1);
        push_obj(L, 0, tdb_find_type(t, "System.RuntimeType"));
        lua_pushvalue(L, -1); lua_rawseti(L, -3, ty);
    }
    return 1;
}
static int singleton(lua_State *L, bool native) {
    ReCore *c = CORE(L); const char *n = luaL_checkstring(L, 1);
    uint32_t ty = tdb_find_type(c->t, n);
    if (!ty) count(L, "types not found", n);
    uint64_t a = c->b.singleton ? c->b.singleton(c->b.ctx, n, native) : 0;
    if (!a) lua_pushnil(L);
    else if (native) lua_pushlightuserdata(L, (void *)(uintptr_t)a);
    else push_obj(L, a, ty);
    return 1;
}
static int s_managed(lua_State *L) { return singleton(L, false); }
static int s_native(lua_State *L) { return singleton(L, true); }
static int s_callnat(lua_State *L) {
    uint64_t obj = to_addr(L, 1); uint32_t ty = arg_type(L, 2);
    const char *n = luaL_checkstring(L, 3);
    uint32_t m = ty ? tdb_find_method(CORE(L)->t, ty, n) : 0;
    if (m) return do_invoke(L, m, obj, 4);
    count(L, "methods not found", n);
    lua_pushnil(L); return 1;
}
static int s_hook(lua_State *L) {
    ReCore *c = CORE(L);
    Ref *r = luaL_testudata(L, 1, T_METH);
    if (!r) return luaL_error(L, "sdk.hook: method does not exist");
    char k[512];
    snprintf(k, sizeof k, "%s:%s", c->t->full[tdb_method_declaring(c->t, r->id)], tdb_method_name(c->t, r->id));
    luaL_getsubtable(L, LUA_REGISTRYINDEX, "recore.hooks");
    lua_createtable(L, 0, 3);
    lua_pushvalue(L, 1); lua_setfield(L, -2, "method");
    if (lua_isfunction(L, 2)) { lua_pushvalue(L, 2); lua_setfield(L, -2, "pre"); }
    if (lua_isfunction(L, 3)) { lua_pushvalue(L, 3); lua_setfield(L, -2, "post"); }
    lua_rawseti(L, -2, ++c->nhooks);
    bool on = c->b.hook && c->b.hook(c->b.ctx, r->id, c->nhooks);
    count(L, on ? "hooks installed" : tdb_method_function(c->t, r->id) ? "hooks requested, function located" : "hooks requested, no address", k);
    lua_pushinteger(L, c->nhooks); return 1;
}
static int s_toptr(lua_State *L) { lua_pushlightuserdata(L, (void *)(uintptr_t)to_addr(L, 1)); return 1; }
static int s_toint(lua_State *L) { lua_pushinteger(L, (lua_Integer)to_addr(L, 1)); return 1; }
static int s_tofloat(lua_State *L) { uint32_t u = (uint32_t)to_addr(L, 1); float f; memcpy(&f, &u, 4); lua_pushnumber(L, f); return 1; }
static int s_todouble(lua_State *L) { uint64_t u = to_addr(L, 1); double f; memcpy(&f, &u, 8); lua_pushnumber(L, f); return 1; }
static int s_floatptr(lua_State *L) {
    float f = (float)luaL_checknumber(L, 1); uint32_t u; memcpy(&u, &f, 4);
    lua_pushlightuserdata(L, (void *)(uintptr_t)u); return 1;
}
static int s_ismanaged(lua_State *L) {
    ReCore *c = CORE(L); Obj *o = luaL_testudata(L, 1, T_OBJ); uint64_t a = to_addr(L, 1);
    lua_pushboolean(L, a && (o || (c->b.object_type && c->b.object_type(c->b.ctx, a)))); return 1;
}
static int s_tomanaged(lua_State *L) {
    if (luaL_testudata(L, 1, T_OBJ)) { lua_settop(L, 1); return 1; }
    ReCore *c = CORE(L); uint64_t a = to_addr(L, 1);
    uint32_t ty = a && c->b.object_type ? c->b.object_type(c->b.ctx, a) : 0;
    if (ty) return push_obj(L, a, ty);
    if (to_addr(L, 1)) count(L, "avisos", "to_managed_object needs the live game");
    lua_pushnil(L); return 1;
}
static int s_toval(lua_State *L) {
    ReCore *c = CORE(L); uint64_t a = to_addr(L, 1); uint32_t ty = arg_type(L, 2);
    if (!a || !ty || !c->b.readable || !c->b.readable(c->b.ctx, a, tdb_type_size(c->t, ty))) { lua_pushnil(L); return 1; }
    Val *v = push_val(L, ty); memcpy(v->data, (void *)(uintptr_t)a, tdb_type_size(c->t, ty)); return 1;
}
static int s_needgame(lua_State *L) { count(L, "game calls", lua_tostring(L, lua_upvalueindex(1))); lua_pushnil(L); return 1; }
static int s_instance(lua_State *L) {
    ReCore *c = CORE(L); const char *n = luaL_checkstring(L, 1); uint32_t ty = tdb_find_type(c->t, n);
    if (!ty) count(L, "types not found", n);
    uint64_t a = 0;
    if (ty && c->b.dry) count(L, "writes skipped (dry run)", "sdk.create_instance");
    else if (ty && c->b.new_instance) a = c->b.new_instance(c->b.ctx, ty);
    if (a) return push_obj(L, a, c->b.object_type ? c->b.object_type(c->b.ctx, a) : ty);
    count(L, "could not create", n); lua_pushnil(L); return 1;
}
static int s_resource(lua_State *L) {
    ReCore *c = CORE(L); const char *n = luaL_checkstring(L, 1), *p = luaL_checkstring(L, 2);
    uint64_t a = !c->b.dry && c->b.resource ? c->b.resource(c->b.ctx, n, p) : 0;
    if (!a) { count(L, "could not create", p); lua_pushnil(L); return 1; }
    ((Res *)lua_newuserdatauv(L, sizeof(Res), 0))->addr = a; luaL_setmetatable(L, T_RES); return 1;
}
static int re_holder(lua_State *L) {
    ReCore *c = CORE(L); Res *r = luaL_checkudata(L, 1, T_RES); const char *n = luaL_checkstring(L, 2); uint32_t ty = tdb_find_type(c->t, n);
    uint64_t a = ty && c->b.holder ? c->b.holder(c->b.ctx, r->addr, ty) : 0;
    if (a) return push_obj(L, a, ty);
    count(L, "could not create", n); lua_pushnil(L); return 1;
}
static int re_self(lua_State *L) { lua_settop(L, 1); return 1; }     /* resources stay retained for as long as the game runs */
static int re_addr(lua_State *L) { lua_pushinteger(L, (lua_Integer)((Res *)luaL_checkudata(L, 1, T_RES))->addr); return 1; }
static int s_string(lua_State *L) {
    ReCore *c = CORE(L); size_t n; const char *p = luaL_checklstring(L, 1, &n);
    uint64_t a = c->b.new_string ? c->b.new_string(c->b.ctx, p, n) : 0;
    if (a) return push_obj(L, a, tdb_find_type(c->t, "System.String"));
    count(L, "game calls", "sdk.create_managed_string"); lua_pushnil(L); return 1;
}
static int s_version(lua_State *L) { lua_pushinteger(L, CORE(L)->t->version); return 1; }
static int s_gamens(lua_State *L) { lua_pushfstring(L, "chainsaw.%s", luaL_checkstring(L, 1)); return 1; }

/* ---------------------------------------------------------------- vectors */
static const char *vname(int n) { return n == 2 ? "Vector2f" : n == 3 ? "Vector3f" : n == 4 ? "Vector4f" : "Quaternion"; }
static Vec *vpush(lua_State *L, int n) {
    Vec *v = lua_newuserdatauv(L, sizeof *v, 0);
    memset(v, 0, sizeof *v); v->n = n;
    luaL_setmetatable(L, vname(n)); return v;
}
static Vec *vtest(lua_State *L, int i) {
    for (int n = 2; n <= 5; n++) { Vec *v = luaL_testudata(L, i, vname(n)); if (v) return v; }
    return NULL;
}
static Vec *vget(lua_State *L, int i) { Vec *v = vtest(L, i); if (!v) luaL_typeerror(L, i, "vector"); return v; }
static int dim(const Vec *v) { return v->n > 4 ? 4 : v->n; }
static int v_new(lua_State *L) {
    int n = (int)lua_tointeger(L, lua_upvalueindex(1)), d = n > 4 ? 4 : n;
    if (n == 5 && lua_isnone(L, 1)) { vpush(L, 5)->v[3] = 1; return 1; }
    float a[4];
    for (int i = 0; i < d; i++) a[i] = (float)luaL_checknumber(L, i + 1);
    Vec *v = vpush(L, n);
    if (n == 5) { v->v[3] = a[0]; memcpy(v->v, a + 1, 12); }  /* constructed as (w, x, y, z) */
    else memcpy(v->v, a, 4 * d);
    return 1;
}
static int comp(lua_State *L, const Vec *v, int i) {
    if (lua_type(L, i) == LUA_TNUMBER) { lua_Integer k = lua_tointeger(L, i); return k >= 0 && k < dim(v) ? (int)k : -1; }
    const char *k = lua_tostring(L, i), *p;
    if (!k || !*k || k[1] || !(p = strchr("xyzw", *k)) || p - "xyzw" < 0) return -1;
    int c = *k == 'x' ? 0 : *k == 'y' ? 1 : *k == 'z' ? 2 : 3;
    return c < dim(v) ? c : -1;
}
static int v_index(lua_State *L) {
    Vec *v = vget(L, 1); int c = comp(L, v, 2);
    if (c >= 0) { lua_pushnumber(L, v->v[c]); return 1; }
    lua_getmetatable(L, 1); lua_pushvalue(L, 2); lua_rawget(L, -2); return 1;
}
static int v_newindex(lua_State *L) {
    Vec *v = vget(L, 1); int c = comp(L, v, 2);
    if (c < 0) return luaL_error(L, "invalid vector component");
    v->v[c] = (float)luaL_checknumber(L, 3); return 0;
}
static void qmul(const float *a, const float *b, float *r) {
    r[3] = a[3]*b[3] - a[0]*b[0] - a[1]*b[1] - a[2]*b[2];
    r[0] = a[3]*b[0] + a[0]*b[3] + a[1]*b[2] - a[2]*b[1];
    r[1] = a[3]*b[1] + a[1]*b[3] + a[2]*b[0] - a[0]*b[2];
    r[2] = a[3]*b[2] + a[2]*b[3] + a[0]*b[1] - a[1]*b[0];
}
static void cross(const float *a, const float *b, float *r) {
    r[0] = a[1]*b[2] - a[2]*b[1]; r[1] = a[2]*b[0] - a[0]*b[2]; r[2] = a[0]*b[1] - a[1]*b[0];
}
static int v_addsub(lua_State *L) {
    float s = (float)lua_tonumber(L, lua_upvalueindex(1)); Vec *a = vget(L, 1), *b = vget(L, 2), *r;
    if (a->n != b->n) return luaL_error(L, "vectors of different size");
    r = vpush(L, a->n);
    for (int i = 0; i < 4; i++) r->v[i] = a->v[i] + s * b->v[i];
    return 1;
}
static int v_mul(lua_State *L) {
    Vec *a = vtest(L, 1), *b = vtest(L, 2), *r;
    if (!a || !b) {
        Vec *v = a ? a : b; float s = (float)luaL_checknumber(L, a ? 2 : 1);
        r = vpush(L, v->n); for (int i = 0; i < 4; i++) r->v[i] = v->v[i] * s;
    } else if (a->n == 5 && b->n == 5) { r = vpush(L, 5); qmul(a->v, b->v, r->v); }
    else if (a->n == 5) {                                   /* rotate a vector */
        float u[3], w[3]; r = vpush(L, b->n);
        cross(a->v, b->v, u); cross(a->v, u, w);
        for (int i = 0; i < 3; i++) r->v[i] = b->v[i] + 2 * (a->v[3] * u[i] + w[i]);
        r->v[3] = b->v[3];
    } else if (a->n == b->n) { r = vpush(L, a->n); for (int i = 0; i < 4; i++) r->v[i] = a->v[i] * b->v[i]; }
    else return luaL_error(L, "incompatible vector multiplication");
    return 1;
}
static int v_neg(lua_State *L) { Vec *a = vget(L, 1), *r = vpush(L, a->n); for (int i = 0; i < 4; i++) r->v[i] = -a->v[i]; return 1; }
static float dotv(const Vec *a, const Vec *b) { float s = 0; for (int i = 0; i < dim(a); i++) s += a->v[i] * b->v[i]; return s; }
static int v_dot(lua_State *L) { lua_pushnumber(L, dotv(vget(L, 1), vget(L, 2))); return 1; }
static int v_len(lua_State *L) { Vec *a = vget(L, 1); lua_pushnumber(L, sqrtf(dotv(a, a))); return 1; }
static int v_cross(lua_State *L) { Vec *a = vget(L, 1), *b = vget(L, 2), *r = vpush(L, 3); cross(a->v, b->v, r->v); return 1; }
static int v_normd(lua_State *L) {
    Vec *a = vget(L, 1), *r = vpush(L, a->n); float l = sqrtf(dotv(a, a));
    for (int i = 0; i < 4 && l > 0; i++) r->v[i] = a->v[i] / l;
    return 1;
}
static int v_norm(lua_State *L) { Vec *a = vget(L, 1); float l = sqrtf(dotv(a, a)); for (int i = 0; i < 4 && l > 0; i++) a->v[i] /= l; return 0; }
static int v_lerp(lua_State *L) {
    Vec *a = vget(L, 1), *b = vget(L, 2), *r = vpush(L, a->n); float k = (float)luaL_checknumber(L, 3);
    for (int i = 0; i < 4; i++) r->v[i] = a->v[i] + (b->v[i] - a->v[i]) * k;
    return 1;
}
static int q_inv(lua_State *L) {
    bool inv = lua_toboolean(L, lua_upvalueindex(1)); Vec *a = vget(L, 1), *r = vpush(L, 5);
    float d = inv ? dotv(a, a) : 1; if (d == 0) d = 1;
    for (int i = 0; i < 4; i++) r->v[i] = (i < 3 ? -a->v[i] : a->v[i]) / d;
    return 1;
}
static int q_slerp(lua_State *L) {
    Vec *a = vget(L, 1), *b = vget(L, 2), *r = vpush(L, 5); float k = (float)luaL_checknumber(L, 3);
    float d = dotv(a, b), s = d < 0 ? -1.f : 1.f, ka = 1 - k, kb = k; d *= s;
    if (d < 0.9995f) { float th = acosf(d), sn = sinf(th); ka = sinf((1 - k) * th) / sn; kb = sinf(k * th) / sn; }
    for (int i = 0; i < 4; i++) r->v[i] = ka * a->v[i] + kb * s * b->v[i];
    return 1;
}
static int v_str(lua_State *L) { Vec *a = vget(L, 1); lua_pushfstring(L, "%s(%f, %f, %f, %f)", vname(a->n), (double)a->v[0], (double)a->v[1], (double)a->v[2], (double)a->v[3]); return 1; }
static void reg_vec(lua_State *L, int n) {
    static const luaL_Reg f[] = {{"__index", v_index}, {"__newindex", v_newindex}, {"__mul", v_mul}, {"__unm", v_neg}, {"__tostring", v_str},
        {"dot", v_dot}, {"length", v_len}, {"cross", v_cross}, {"normalized", v_normd}, {"normalize", v_norm}, {"lerp", v_lerp}, {NULL, NULL}};
    luaL_newmetatable(L, vname(n)); luaL_setfuncs(L, f, 0);
    lua_pushnumber(L, 1); lua_pushcclosure(L, v_addsub, 1); lua_setfield(L, -2, "__add");
    lua_pushnumber(L, -1); lua_pushcclosure(L, v_addsub, 1); lua_setfield(L, -2, "__sub");
    if (n == 5) {
        lua_pushboolean(L, 0); lua_pushcclosure(L, q_inv, 1); lua_setfield(L, -2, "conjugate");
        lua_pushboolean(L, 1); lua_pushcclosure(L, q_inv, 1); lua_setfield(L, -2, "inverse");
        lua_pushcfunction(L, q_slerp); lua_setfield(L, -2, "slerp");
    }
    lua_pop(L, 1);
    lua_createtable(L, 0, 1);
    lua_pushinteger(L, n); lua_pushcclosure(L, v_new, 1); lua_setfield(L, -2, "new");
    if (n == 5) { vpush(L, 5)->v[3] = 1; lua_setfield(L, -2, "identity_value"); }
    lua_setglobal(L, vname(n));
}

/* ------------------------------------------------------- prelude support */
static int p_log(lua_State *L) { corelog(CORE(L), luaL_checkstring(L, 1), luaL_tolstring(L, 2, NULL)); return 0; }
static int p_storage(lua_State *L) { lua_getfield(L, LUA_REGISTRYINDEX, "recore.storage"); return 1; }
static int p_thread(lua_State *L) { uint64_t v; __asm__("movq %%fs:0, %0" : "=r"(v)); lua_pushinteger(L, (lua_Integer)v); return 1; }
static int p_count(lua_State *L) { count(L, luaL_checkstring(L, 1), luaL_checkstring(L, 2)); return 0; }
/* Paths always stay inside the data folder. */
static FILE *open_data(lua_State *L, const char *mode) {
    const char *n = luaL_checkstring(L, 1); char p[1024];
    if (*n == '/' || *n == '\\' || strchr(n, ':') || strstr(n, "..")) luaL_error(L, "path not allowed: %s", n);
    if (snprintf(p, sizeof p, "%s/%s", CORE(L)->dir, n) >= (int)sizeof p) luaL_error(L, "path too long");
    for (char *c = p; *c; c++) if (*c == '\\') *c = '/';
    return fopen(p, mode);
}
static int p_read(lua_State *L) {
    FILE *f = open_data(L, "rb"); if (!f) { lua_pushnil(L); return 1; }
    luaL_Buffer b; luaL_buffinit(L, &b); size_t n;
    do { char *d = luaL_prepbuffer(&b); n = fread(d, 1, LUAL_BUFFERSIZE, f); luaL_addsize(&b, n); } while (n);
    fclose(f); luaL_pushresult(&b); return 1;
}
static int p_write(lua_State *L) {
    size_t n; const char *d = luaL_checklstring(L, 2, &n); FILE *f = open_data(L, "wb");
    bool ok = f && fwrite(d, 1, n, f) == n; if (f && fclose(f)) ok = false;
    lua_pushboolean(L, ok); return 1;
}

void recore_push_vec(lua_State *L, int n, const float *v) { memcpy(vpush(L, n)->v, v, 4 * (n > 4 ? 4 : (size_t)n)); }
void recore_push_value(lua_State *L, uint32_t type, const void *d, size_t n) { Val *v = push_val(L, type); memcpy(v->data, d, n < v->size ? n : v->size); }
void recore_count(lua_State *L, const char *g, const char *k) { count(L, g, k); }
void recore_push_object(lua_State *L, uint64_t addr, uint32_t type) { push_obj(L, addr, type); }
const void *recore_to_value(lua_State *L, int i, uint32_t type, size_t *n) { Val *v = luaL_testudata(L, i, T_VAL); if (!v || v->type != type) return NULL; *n = v->size; return v->data; }
const float *recore_to_vec(lua_State *L, int i) { Vec *v = vtest(L, i); return v ? v->v : NULL; }
uint64_t recore_to_addr(lua_State *L, int i) { return to_addr(L, i); }

static void reg_class(lua_State *L, const char *mt, const luaL_Reg *f) {
    luaL_newmetatable(L, mt); luaL_setfuncs(L, f, 0);
    lua_pushvalue(L, -1); lua_setfield(L, -2, "__index");
    lua_pop(L, 1);
}

ReCore *recore_new(const Tdb *t, const ReBackend *b, const char *dir) {
    static const luaL_Reg ty[] = {{"get_full_name", ty_full}, {"get_name", ty_name}, {"get_namespace", ty_ns}, {"get_parent_type", ty_parent},
        {"get_declaring_type", ty_decl}, {"get_size", ty_size}, {"get_fqn_hash", ty_fqn}, {"is_value_type", ty_isval}, {"is_a", ty_isa},
        {"get_method", ty_method}, {"get_methods", ty_methods}, {"get_field", ty_field}, {"get_fields", ty_fields}, {"__tostring", ty_full}, {NULL, NULL}};
    static const luaL_Reg me[] = {{"get_name", me_name}, {"get_declaring_type", me_decl}, {"get_return_type", me_ret}, {"get_num_params", me_np},
        {"get_param_types", me_params}, {"is_static", me_static}, {"get_function", me_func}, {"call", me_call}, {"__call", me_call}, {"__tostring", me_name}, {NULL, NULL}};
    static const luaL_Reg fi[] = {{"get_name", fi_name}, {"get_type", fi_type}, {"get_declaring_type", fi_decl}, {"is_static", fi_static},
        {"get_offset_from_fieldptr", fi_offp}, {"get_offset_from_base", fi_offb}, {"get_data", fi_data}, {"__tostring", fi_name}, {NULL, NULL}};
    static const luaL_Reg ob[] = {{"get_address", ob_addr}, {"get_type_definition", ob_type}, {"add_ref", ob_retain}, {"add_ref_permanent", ob_retain},
        {"release", ob_gc}, {"__gc", ob_gc}, {"call", ob_call}, {"get_field", ob_get}, {"set_field", ob_set}, {"get_size", arr_size}, {"get_element", arr_get}, {"get_elements", arr_all}, {"__eq", ob_eq}, RWREG, {NULL, NULL}};
    static const luaL_Reg va[] = {{"get_address", va_addr}, {"address", va_addr}, {"type", va_type}, {"get_type_definition", va_type},
        {"call", va_call}, {"get_field", va_get}, {"set_field", va_set}, RWREG, {NULL, NULL}};
    static const luaL_Reg sdk[] = {{"find_type_definition", s_find}, {"typeof", s_typeof}, {"get_managed_singleton", s_managed},
        {"get_native_singleton", s_native}, {"call_native_func", s_callnat}, {"hook", s_hook}, {"to_ptr", s_toptr}, {"to_int64", s_toint},
        {"to_float", s_tofloat}, {"to_double", s_todouble}, {"float_to_ptr", s_floatptr}, {"is_managed_object", s_ismanaged},
        {"to_managed_object", s_tomanaged}, {"to_valuetype", s_toval}, {"get_tdb_version", s_version}, {"create_managed_string", s_string}, {"create_instance", s_instance}, {"create_resource", s_resource}, {"game_namespace", s_gamens}, {NULL, NULL}};
    static const luaL_Reg core[] = {{"log", p_log}, {"count", p_count}, {"storage", p_storage}, {"thread", p_thread}, {"read", p_read}, {"write", p_write}, {NULL, NULL}};
    ReCore *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    c->t = t; if (b) c->b = *b;
    snprintf(c->dir, sizeof c->dir, "%s", dir ? dir : ".");
    lua_State *L = c->L = luaL_newstate();
    if (!L) { free(c); return NULL; }
    CORE(L) = c;
    /* Same sandbox as a regular script: no os.execute, io or native libraries. */
    static const luaL_Reg libs[] = {{"_G", luaopen_base}, {"table", luaopen_table}, {"string", luaopen_string}, {"math", luaopen_math},
        {"utf8", luaopen_utf8}, {"os", luaopen_os}, {"debug", luaopen_debug}, {"coroutine", luaopen_coroutine}, {NULL, NULL}};
    for (const luaL_Reg *l = libs; l->func; l++) { luaL_requiref(L, l->name, l->func, 1); lua_pop(L, 1); }
    lua_getglobal(L, "os");
    static const char *drop[] = {"execute", "exit", "remove", "rename", "tmpname", "getenv", "setlocale"};
    for (size_t i = 0; i < sizeof drop / sizeof *drop; i++) { lua_pushnil(L); lua_setfield(L, -2, drop[i]); }
    lua_pop(L, 1);
    lua_pushnil(L); lua_setglobal(L, "dofile"); lua_pushnil(L); lua_setglobal(L, "loadfile");
    lua_newtable(L); lua_setfield(L, LUA_REGISTRYINDEX, "recore.stats");

    reg_class(L, T_TYPE, ty); reg_class(L, T_METH, me); reg_class(L, T_FIELD, fi); reg_class(L, T_OBJ, ob);
    static const luaL_Reg res[] = {{"create_holder", re_holder}, {"add_ref", re_self}, {"release", re_self}, {"get_address", re_addr}, {NULL, NULL}};
    reg_class(L, T_RES, res);
    luaL_getmetatable(L, T_OBJ); lua_pushcfunction(L, ob_index); lua_setfield(L, -2, "__index"); lua_pop(L, 1);
    reg_class(L, T_VAL, va);
    for (int n = 2; n <= 5; n++) reg_vec(L, n);
    lua_createtable(L, 0, 1); lua_pushcfunction(L, va_new); lua_setfield(L, -2, "new"); lua_setglobal(L, "ValueType");
    luaL_newlib(L, sdk);
    static const char *need[] = {"create_managed_array", "create_userdata"};
    for (size_t i = 0; i < sizeof need / sizeof *need; i++) {
        lua_pushfstring(L, "sdk.%s", need[i]); lua_pushcclosure(L, s_needgame, 1); lua_setfield(L, -2, need[i]);
    }
    lua_createtable(L, 0, 2);
    lua_pushinteger(L, 0); lua_setfield(L, -2, "CALL_ORIGINAL"); lua_pushinteger(L, 1); lua_setfield(L, -2, "SKIP_ORIGINAL");
    lua_setfield(L, -2, "PreHookResult");
    lua_setglobal(L, "sdk");
    if (luaL_loadbuffer(L, recore_prelude, recore_prelude_len, "=preludio") == LUA_OK) {
        luaL_newlib(L, core);
        if (lua_pcall(L, 1, 1, 0) == LUA_OK) { lua_setfield(L, LUA_REGISTRYINDEX, "recore.fire"); return c; }
    }
    corelog(c, "error", lua_tostring(L, -1));
    recore_free(c);
    return NULL;
}
void recore_free(ReCore *c) { if (c) { lua_close(c->L); free(c); } }
lua_State *recore_lua(ReCore *c) { return c->L; }
int recore_errors(const ReCore *c) { return c->errors; }
void recore_fail(ReCore *c, const char *m) { if (++c->errors <= 20) corelog(c, "error", m ? m : "?"); }

static int trace(lua_State *L) { luaL_traceback(L, L, luaL_tolstring(L, 1, NULL), 1); return 1; }
bool recore_load(ReCore *c, const char *s, size_t n, const char *name) {
    lua_State *L = c->L; int top = lua_gettop(L);
    lua_pushcfunction(L, trace);
    char nm[256]; snprintf(nm, sizeof nm, "@%s", name);
    bool ok = luaL_loadbufferx(L, s, n, nm, "t") == LUA_OK && lua_pcall(L, 0, 0, top + 1) == LUA_OK;
    if (!ok) { c->errors++; corelog(c, "error", lua_tostring(L, -1)); }
    lua_settop(L, top);
    return ok;
}
int recore_fire(ReCore *c, const char *ev) {
    lua_State *L = c->L; int n = 1;
    lua_getfield(L, LUA_REGISTRYINDEX, "recore.fire");
    lua_pushstring(L, ev);
    if (lua_pcall(L, 1, 1, 0) == LUA_OK) n = (int)lua_tointeger(L, -1); else corelog(c, "error", lua_tostring(L, -1));
    lua_pop(L, 1);
    c->errors += n;
    return n;
}
int recore_missing(ReCore *c) {
    lua_State *L = c->L; int n = 0;
    lua_getfield(L, LUA_REGISTRYINDEX, "recore.stats"); luaL_getsubtable(L, -1, "unimplemented API");
    for (lua_pushnil(L); lua_next(L, -2); lua_pop(L, 1)) n++;
    lua_pop(L, 2); return n;
}
void recore_report(ReCore *c) {
    static const char src[] =
        "local s=... local g={} for k in pairs(s) do g[#g+1]=k end table.sort(g) local o={}\n"
        "for _,k in ipairs(g) do local r,t={},0 for n,c in pairs(s[k]) do r[#r+1]={n,c} t=t+c end\n"
        "table.sort(r,function(a,b) if a[2]~=b[2] then return a[2]>b[2] end return a[1]<b[1] end)\n"
        "o[#o+1]=string.format('%s: %d distintos, %d veces',k,#r,t)\n"
        "for i=1,math.min(#r,k:find('not found') and 60 or k:find('hooks') and 400 or 25) do o[#o+1]=string.format('    %6d  %s',r[i][2],r[i][1]) end\n"
        "end return table.concat(o,'\\n')";
    lua_State *L = c->L;
    if (luaL_loadstring(L, src) == LUA_OK) {
        lua_getfield(L, LUA_REGISTRYINDEX, "recore.stats");
        lua_pcall(L, 1, 1, 0);
    }
    corelog(c, "report", lua_tostring(L, -1));
    lua_pop(L, 1);
}
