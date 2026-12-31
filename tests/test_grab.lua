-- What a player that is held by an enemy is shown, on its own, with a made-up game of two players. Each kind of enemy asks
-- for it in its own way, in every frame of the grab, and there is one panel for all. The same grab is made to one and to the
-- other: what each of them sees in its half has to be the same, frame by frame, and the other must see nothing.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, hooks, logs, errors = {}, 0x10000, {}, {}, {}
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x10000 local o = setmetatable({ a = at, m = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:get_address() return self.a end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_byte, O.read_float = O.read_qword, O.read_qword, O.read_qword
function O:write_qword(i, v) assert(type(v) == "number", "that is not a number") self.m[i] = v end
O.write_dword, O.write_byte, O.write_float = O.write_qword, O.write_qword, O.write_qword
function O:call(n, ...) local f = self.does[n:match("^[%w_]+")] if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end if type(f) == "function" then return f(self, ...) end return f end
---- the panels: each half has its own table, and the game uses the one that is in place
local GRAB, GUIDE = 102, 20
local tables, place = { {}, {} }, 1
local function open(k, p) tables[place][k] = p end
---- players and enemies
local one, two, gone = obj("head of player 1"), obj("head of player 2"), obj("head of a player that left")
local KINDS = {                                 -- class, what it asks with, where who is held is kept, panel
    { "Ch1c0z0BehaviorTreeAction_CheckEscapeGrapple", "updateGUI", 0x38, GRAB },
    { "EnemyBehaviorTreeAction_MFSM_CheckEscapeGrapple", "openGUI", 0x48, GRAB },
    { "Ch4f9z0BehaviorTreeAction_CheckEscapeGrapple", "openGUI", 0x48, GUIDE },
    { "Ch1d4z0BehaviorTreeAction_CheckEscapeGrapple", "openGUI", 0x80, GRAB } }
local function enemy(k, head)
    local a = obj(k[1])
    a.m[k[3]], a.m[0x24], a.m[0x48] = head.a, 8, k[3] ~= 0x48 and 0 or head.a
    a.pressed = 0
    a.does.getProgress = function() return math.min(1, a.pressed / 8) end
    a.does[k[2]] = function(_, pattern, far)
        local h = hooks[k[1] .. "." .. k[2]]
        if h and h({ 7, a.a, pattern, "a number with decimals" }) == "skip" then return end
        if k[1]:find("^Ch1c0") then pattern, far = 4, a.m[0x48] / a.m[0x24] elseif k[1]:find("^Ch1d4") then pattern, far = 5, a.pressed / 8 end
        assert(type(pattern) == "number" and type(far) == "number", "the numbers did not get there")
        open(k[4], { pattern = pattern, far = far })
    end
    function a.press() a.pressed = a.pressed + 1 if k[3] == 0x38 then a.m[0x48] = a.pressed end end
    function a.frame() if k[3] == 0x48 then a.does.openGUI(a, 3, a.does.getProgress()) else a.does[k[2]](a) end end
    return a
end
---- the mod
local ready, seen = { [GRAB] = true, [GUIDE] = true }, {}
local put, drawn = {}, {}
local twin = { usable = function(k) return ready[k] == true end, on = function(k) return seen[k] == true end }
function twin.later(o, m, ...) assert(not twin.doing, "asked for again while it is done") put[#put + 1] = { o, m, ... } end
C = { n = 1, twin = twin, one = {}, two = {}, tr = function(a) return a end, head = two.a, head1 = one.a }
cam = { on = true }
hurt = { part = 1, drawn = true }
max, min, sqrt = math.max, math.min, math.sqrt
log = { info = function(s) logs[#logs + 1] = s end, error = function(s) errors[#errors + 1] = s end }
function hold(o) return o end
function try(name, f, ...) local r = table.pack(pcall(f, ...)) if r[1] then return r[2], r[3] end errors[#errors + 1] = name .. ": " .. tostring(r[2]) end
sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_int64 = function(v) return type(v) == "table" and v.a or v end, to_ptr = function(v) return v end, to_managed_object = function(v) return type(v) == "table" and v or mem[v] end,
    hook = function(m, f) hooks[m] = f end,
    find_type_definition = function(n) return { get_method = function(_, m) return n:gsub("^chainsaw%.", "") .. "." .. m end } end }
assert(load(part("do                                              -- a block of its own: Lua allows 200 names at a time\nlocal ACTION = { TRIES", "-- Seen on console: held by an enemy, player 2 and the enemy slid", "end"), "=grab"))()
ring = { draw = function() end }
function plate() drawn[#drawn + 1] = "plate" end
function cross() end
function bar(_, _, _, _, k) drawn[#drawn + 1] = k end
imgui, draw = { push_font_size = function() end, pop_font_size = function() end }, { text = function(t) drawn[#drawn + 1] = t end }
local health_bar = assert(load(part("local function health_bar()", "    local me = C.one.down and C.one or C.two\n    if not me.down then return end", "end return health_bar"), "=bar"))()
C.two.hp = true
local function frame(...)
    C.n = C.n + 1
    tables, put, drawn, place = { {}, {} }, {}, {}, 1
    for _, a in ipairs { ... } do a.frame() end
    local list = put
    put, place = {}, 2
    for _, x in ipairs(list) do twin.doing = x[1].a x[1]:call(x[2], table.unpack(x, 3)) twin.doing = nil end
    place = 1
    health_bar()
    return tables[1], tables[2]
end
local function told(p) return p and string.format("%d %.3f", p.pattern, p.far) or "nothing" end
for _, k in ipairs(KINDS) do
    local what = k[1]:match("^(.-)Behavior") .. ": "
    local a, b = enemy(k, one), enemy(k, two)
    local same, clean = true, true
    for i = 1, 40 do
        if i % 5 == 0 and i <= 40 then a.press() b.press() end
        local p, q = frame(a)
        local r, s = frame(b)
        same = same and told(p[k[4]]) == told(s[k[4]]) and told(p[k[4]]) ~= "nothing"
        clean = clean and next(q) == nil and next(r) == nil
    end
    check(same, what .. "who is held sees the same in its half, player 1 or player 2, in every frame and with every press")
    check(clean, what .. "and nothing shows in the half of the other")
    local p, q = frame(a, b)
    check(told(p[k[4]]) ~= "nothing" and told(q[k[4]]) ~= "nothing", what .. "with both held at the same time, each has its own")
    check(#drawn > 0, what .. "until the one of the game has been seen working, the drawn one is there")
    seen[k[4]] = true
    frame(b)
    check(#drawn == 0, what .. "and then it is not")
    seen[k[4]] = nil
    ready[k[4]] = false
    p, q = frame(b)
    check(next(p) == nil and next(q) == nil and drawn[1] == "plate", what .. "without the second interface: nothing on player 1, and the drawn one for player 2")
    if k[3] ~= 0x80 then check(drawn[3] == 1, what .. "with how far it is") end
    ready[k[4]] = true
    C.menu = true
    p, q = frame(b)
    check(next(p) == nil and next(q) == nil, what .. "with a menu open it is not asked for")
    C.menu = nil
    local c = enemy(k, gone)
    C.past = { head = gone.a }
    p, q = frame(c)
    check(next(p) == nil and next(q) == nil, what .. "held while it leaves: player 1 does not see it")
    C.past = nil
    C.head = nil
    p, q = frame(a)
    check(told(p[k[4]]) ~= "nothing", what .. "alone, everything is as in the game")
    C.head = two.a
    for i = 1, 5 do frame() end
    check(#drawn == 0, what .. "let go: nothing is left")
end
check(#errors == 0, "nothing failed" .. (errors[1] and ": " .. errors[1] or ""))
print("test_grab: done")
