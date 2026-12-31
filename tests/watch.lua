-- Runs one of the tests and writes down everything the script does in it to the made-up game: what it calls, what it writes and
-- what it draws, between one check and the next. That way two versions of the script can be compared, see regression.py.
-- TEST=tests/test_panels.lua OUT=file ./run_lua tests/watch.lua
local list, now, busy = {}, {}, false
local function text(v, deep)
    local t = type(v)
    if math.type(v) == "float" then return string.format("%.4g", v + 0.0) end
    if t == "string" then return '"' .. v:gsub("%s+", " ") .. '"' end
    if t ~= "table" then return t == "function" and "function" or tostring(v) end
    local kind = rawget(v, "type") or rawget(v, "name")
    if type(kind) == "string" then return kind end
    if deep then return "{}" end
    local s = {}
    for _, k in ipairs { "x", "y", "z", "w", 1, 2, 3, 4 } do local x = rawget(v, k) if x ~= nil and type(x) ~= "table" then s[#s + 1] = text(x, true) end end
    return "{" .. table.concat(s, " ") .. "}"
end
local function note(what, ...)
    local s = {}
    for i = 1, select("#", ...) do s[i] = text((select(i, ...))) end
    what = what .. "(" .. table.concat(s, ", ") .. ")"
    now[what] = (now[what] or 0) + 1
end
local LOOK = { "^%.?get", "^%.?is[_%u]", "^%.?has", "^%.?find", "^%.?exist", "^%.?Contains", "^%.?ctor" }       -- what only looks changes nothing
local function looks(n) for _, p in ipairs(LOOK) do if n:find(p) then return true end end end
local function wrap(m, name, f)                 -- a method of the made-up objects
    return function(self, a, ...)
        if busy then return f(self, a, ...) end
        if name == "call" then if type(a) == "string" and not looks(a) then note(text(self) .. "." .. a:match("^%.?[%w_]+"), ...) end
        else note(text(self) .. "." .. name, a, ...) end
        return f(self, a, ...)
    end
end
local real, done = setmetatable, {}
function setmetatable(t, m)
    if type(m) == "table" and rawget(m, "__index") == m and (rawget(m, "call") or rawget(m, "write_qword")) then
        local d = done[m] or {}
        done[m] = d
        for _, name in ipairs { "call", "write_qword", "write_dword", "write_float", "write_byte", "write_word", "set_field" } do
            local f = rawget(m, name)
            if f and not d[f] then local g = wrap(m, name, f) d[f], d[g] = true, true m[name] = g end
        end
    end
    return real(t, m)
end
local bring = load
function load(code, name, mode, env)            -- what the script draws
    local d = type(env) == "table" and rawget(env, "draw")
    if type(d) == "table" and not done[d] then
        done[d] = true
        for k, f in pairs(d) do if type(f) == "function" then d[k] = function(...) note("draw." .. tostring(k), ...) return f(...) end end end
    end
    if env then return bring(code, name, mode, env) end
    return bring(code, name, mode)
end
local tell, leave = print, os.exit
local function save()
    local f = assert(io.open(os.getenv("OUT"), "w"))
    for _, x in ipairs(list) do
        f:write("== ", x[1], "\n")
        local s = {}
        for k, n in pairs(x[2]) do s[#s + 1] = n .. "\t" .. k end
        table.sort(s)
        for _, l in ipairs(s) do f:write(l, "\n") end
    end
    f:close()
end
function print(s, ...)
    if type(s) == "string" and s:sub(1, 5) == "ok   " then list[#list + 1] = { s:sub(6):gsub("\n", " "), now } now = {} end
    tell(s, ...)
end
os.exit = function(...) save() leave(...) end
local ok, e = pcall(dofile, os.getenv("TEST"))
save()
if not ok then tell("ERROR " .. tostring(e)) leave(1) end
