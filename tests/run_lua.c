/* Runs a Lua file with the Lua of the project. */
#include <stdio.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
int main(int c, char **v) {
    lua_State *L = luaL_newstate();
    luaL_openlibs(L);
    if (c < 2 || luaL_dofile(L, v[1])) { puts(c < 2 ? "run_lua file" : lua_tostring(L, -1)); return 1; }
    return 0;
}
