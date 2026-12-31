-- The warnings of an attack that can be stopped with the knife or dodged, on their own, with a made-up game of two players.
-- The way of a warning is the one read in the game: the attack says when it is on, it reaches each player that is in reach,
-- the part of the player asks for the panel in every frame and forgets the right moment, and the right moment of some
-- attacks is measured with the first player only. The same attack is made against one and against the other, and what each
-- of them sees in its half has to be the same, frame by frame.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, hooks, logs, errors, storage, clock = {}, 0x10000, {}, {}, {}, {}, 0
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x10000 local o = setmetatable({ a = at, m = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:get_address() return self.a end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_byte, O.read_float = O.read_qword, O.read_qword, O.read_qword
function O:write_qword(i, v) assert(v ~= nil and v ~= true and v ~= false, "that is not a number") self.m[i] = v end
O.write_dword, O.write_byte, O.write_float = O.write_qword, O.write_qword, O.write_qword
function O:call(n, ...) local f = self.does[n:match("^[%w_]+")] if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end if type(f) == "function" then return f(self, ...) end return f end
local function run(m, args, original)           -- a function of the game that has a hook
    local h, was = hooks[m], storage
    storage = {}
    local skip = h and h[1] and h[1](args) == "skip"
    local mine = storage
    storage = was
    local r = not skip and original(args) or nil
    storage = mine
    if h and h[2] then r = h[2](r) end
    storage = was
    return r
end
local ON, OLD, ASKED, PRESSED, ACCEPTS, SMALL, BIG, RIGHT = 0x10, 0x11, 0x12, 0x13, 0x21, 0x48, 0x4A, 0x4C
---- the panels: each half has its own table, and the game uses the one that is in place
local tables, place = { {}, {} }, 1
local function open(k, p) tables[place][k] = p end
---- players
local PH, UNIT, USE = "chainsaw.PlayerHeadActionSign", "chainsaw.PlayerHeadActionSign.ActionSignGuiUnit", "chainsaw.EnemyActionSignUtility"
local function player(name, x)
    local p = obj("player " .. name) p.name, p.m[0x60], p.m[0x64], p.m[0x68] = name, x, 0, 0
    p.go, p.sign, p.parry, p.avoid, p.unit = obj("via.GameObject"), obj(PH), obj("Parry"), obj("Avoid"), obj(UNIT)
    p.sign.m[0x60], p.sign.m[0x68], p.sign.m[0x70], p.unit.m[0x10] = p.parry.a, p.avoid.a, p.unit.a, p.sign.a
    p.head = obj("chainsaw.PlayerHeadUpdater", { get_ActionSignDriver = p.sign, hasParryWeapon = true })
    p.does.get_HeadUpdater = p.head
    p.unit.does.closeLargeGui = function(u, how) run(UNIT .. ".closeLargeGui", { 7, u.a, how and 1 or 0 }, function()
        if u.m[0x22] ~= 1 then return end
        open(101, { closing = how and 2 or 1, pattern = u.m[0x24] }) u.m[0x22] = 0
    end) end
    p.unit.does.update = function(u) run(UNIT .. ".update", { 7, u.a }, function()
        local a, b = p.parry.m, p.avoid.m
        if u.m[0x23] == 1 then
            if u.m[0x22] ~= 1 and (a[BIG] == 1 or b[BIG] == 1) then u.m[0x22], u.m[0x24] = 1, a[BIG] == 1 and 3 or 4 end
            if a[SMALL] == 1 then u.m[0x21] = 1 end
            u.m[0x23] = 0
        end
        if u.m[0x21] == 1 then open(100, { accepts = a[ACCEPTS] or 0, right = a[RIGHT] or 0 }) end
        if u.m[0x22] == 1 then open(101, { pattern = u.m[0x24], right = math.max(a[RIGHT] or 0, b[RIGHT] or 0) }) end
    end) end
    return p
end
local p1, p2 = player("one", 0), player("two", 60)
local players = { p1, p2 }
local function gui(p)                           -- PlayerHeadActionSign.onUpdate, from where it asks for its panels
    local a, b, u = p.parry.m, p.avoid.m, p.unit
    for _, i in ipairs { a, b } do
        i[OLD], i[ON], i[ASKED] = i[ON], i[ASKED] or 0, 0
        if i[ON] == 0 then i[SMALL], i[BIG] = 0, 0 end
        if (i.accept or 0) > 0 then i.accept = i.accept - 1 end
        i[ACCEPTS] = (i.accept or 0) > 0 and 1 or 0
    end
    if a[ON] ~= (a[OLD] or 0) or b[ON] ~= (b[OLD] or 0) then
        if a[ON] == 1 or b[ON] == 1 then u.m[0x23] = 1 else u.does.closeLargeGui(u, true) u.m[0x21], u.m[0x20], u.m[0x22] = 0, 0, 0 end
    end
    u.does.update(u)
    a[RIGHT], b[RIGHT] = 0, 0
end
---- enemies
local ALL = 2.5                                 -- metres: who is in reach of the attack
local function enemy(x)
    local e = { go = obj("via.GameObject"), head = obj("chainsaw.Ch1c0HeadUpdater"), ctx = obj("chainsaw.Ch1c0Context"), use = obj(USE), now = obj("info"), hit = obj("hit") }
    e.ctx.m[0x60], e.ctx.m[0x64], e.ctx.m[0x68], e.head.m[0x50], e.now.m[0x39] = x, 0, 0, e.ctx.a, 0
    e.use.m[0x10], e.use.m[0x18], e.use.m[0x28], e.use.m[0x30], e.use.m[0x24] = e.now.a, e.hit.a, e.go.a, e.head.a, 0
    return e
end
local function track(e, t)                      -- onUpdateTrack: what the attack says, and the right moment if "the player" is near enough
    run(USE .. ".onUpdateTrack", { 7, e.use.a, t.a }, function()
        local i, w = e.now.m, mem[t.m[0x18]].m
        if t.m[0x14] == 0 then if e.use.m[0x24] == 1 then i[0x39], i[0x14], i[0x3C], e.use.m[0x24] = 0, -1, 0, 0 end return end
        e.use.m[0x24], i[0x39], i[0x14], i[0x3C] = 1, w[0x39], w[0x14], w[0x3C]
        if i[0x39] == 0 and i[0x3C] ~= 1 and i[0x14] > 0 and math.abs(p1.m[0x60] - e.ctx.m[0x60]) <= i[0x14] then i[0x39] = 1 end
    end)
end
local function send(e, p, kind)                 -- sendActionSignInfo, and what the player does with it
    run(USE .. ".sendActionSignInfo", { 7, e.use.a, e.go.a, p.go.a, e.now.a }, function()
        e.hit.m[0x20], e.hit.m[0x25] = e.now.m[0x3C], e.now.m[0x39]
        local i = (e.now.m[0x3C] == 1 and p.avoid or p.parry).m
        i[ASKED], i[kind], i.from = 1, 1, e
        if e.hit.m[0x25] == 1 then i[RIGHT] = 1 end
    end)
end
local function press(p)                         -- L1: for a while the next attack that arrives is stopped
    p.parry.m[PRESSED], p.parry.m.accept = 1, 12
end
local function stop(p, e) return run(PH .. ".onHitParry", { 7, p.sign.a, e.go.a }, function() e.best = e.now.m[0x39] return 1 end) end
---- the mod
local C, cam, now = { n = 1000 }, { on = true }, nil
local put_off = {}
C.twin = { usable = function() return not C.early end, on = function() return true end, later = function(o, m, ...) put_off[#put_off + 1] = { o, m, ... } end }
local function catch_up()
    local l = put_off put_off = {}
    place = 2
    for _, x in ipairs(l) do
        C.twin.doing = x[1].a
        local ok, why = pcall(type(x[2]) == "function" and x[2] or x[1].call, x[1], table.unpack(x, type(x[2]) == "function" and 3 or 2))
        if not ok then errors[#errors + 1] = why end
        C.twin.doing = nil
    end
    place = 1
end
local env = setmetatable({ C = C, cam = cam, log = { info = function(s) logs[#logs + 1] = s end }, os = { clock = function() return clock end }, addr = function(o) return o and o.a or 0 end, hold = function(o) return o end,
    node = function(o, i) return mem[o:read_qword(i)] end, thread = { get_hook_storage = function() return storage end },
    try = function(n, f, ...) local r = table.pack(pcall(f, ...)) if not r[1] then errors[#errors + 1] = n .. ": " .. tostring(r[2]) return end return r[2] end,
    sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_int64 = function(p) return p or 0 end, to_ptr = function(p) return p end, to_managed_object = function(p) return mem[p] end,
        find_type_definition = function(t) return { get_method = function(_, m) return t .. "." .. m:match("^[%w_]+") end } end, hook = function(m, a, b) hooks[m] = { a, b } end } }, { __index = _G })
local function attack(p, k)                     -- an attack against that player: it comes closer, and is there for 50 frames; k: what is particular of it
    local e = k.e or enemy(p.m[0x60] + 4)
    e.ctx.m[0x60] = p.m[0x60] + 4
    local t, w, seen = obj("track"), obj("written"), {}
    t.m[0x18], w.m[0x14], w.m[0x3C], w.m[0x39] = w.a, k.near or -1, k.dodge and 1 or 0, 0
    for i = 1, 90 do
        C.n, clock = C.n + 1, clock + 1 / 60
        e.ctx.m[0x60] = e.ctx.m[0x60] - 0.05
        t.m[0x14], w.m[0x39] = i > 20 and i <= 70 and 1 or 0, k.at and i >= k.at and i < k.at + 6 and 1 or 0
        for _, q in ipairs(players) do q.parry.m[PRESSED] = 0 end
        if k.press == i then press(p) end
        track(e, t)
        local says = e.now.m[0x39]
        if t.m[0x14] == 1 and not e.over and not (k.hole and i > k.hole and i <= k.hole + 5) then for _, q in ipairs(players) do if math.abs(q.m[0x60] - e.ctx.m[0x60]) < ALL then send(e, q, k.big and BIG or SMALL) end end end
        for _, q in ipairs(players) do if q.parry.m.accept == 1 and t.m[0x14] == 1 then stop(q, e) e.over = true end end
        for _, q in ipairs(players) do if q ~= p2 or C.p2 or k.alone then gui(q) end end
        assert(e.now.m[0x39] == says, "what the attack says is not as it was")
        if k.drop == i then p.unit.does.closeLargeGui(p.unit, false) end
        catch_up()
        local half = {}
        for h = 1, 2 do
            local s = {}
            for _, n in ipairs { 100, 101 } do local a = tables[h][n] if a then s[#s + 1] = n .. (a.closing and "x" .. a.closing or "") .. (a.pattern and "/" .. a.pattern or "") .. (a.right == 1 and "!" or "") .. (a.accepts == 1 and "+" or "") end end
            half[h] = table.concat(s, ",") tables[h] = {}
        end
        seen[i] = half
    end
    return seen, e
end
local function half(l, h) local t = {} for i, s in ipairs(l) do t[i] = s[h] end return table.concat(t, " ") end
local function count(s, what) return select(2, s:gsub(what, "")) end
local KINDS = { { "that says its right moment", { at = 50 } }, { "whose right moment is being near", { near = 1.7 } }, { "that is stopped in time", { near = 1.7, press = 48 } }, { "that is stopped too early", { at = 60, press = 44 } },
    { "with the big one", { big = true, at = 40 } }, { "to be dodged", { big = true, dodge = true, at = 45 } } }
local plain = {}
for i, k in ipairs(KINDS) do local s, e = attack(p1, k[2]) plain[i] = { half(s, 1), e.best } check(half(s, 2):match("^ *$") and count(plain[i][1], "10[01]") > 20, "the game alone, an attack " .. k[1] .. ": " .. count(plain[i][1], "10[01]") .. " frames, " .. count(plain[i][1], "!") .. " with the right moment") end
do                                              -- what was seen on the console
    local s = attack(p2, { near = 1.7, alone = true })
    check(count(half(s, 1), "!") == 0 and count(half(s, 1), "100") > 30, "against player 2 it asks for the panel of the whole screen, and the right moment never comes because player 1 is far")
end
C.p1, C.p2, C.head, C.body = p1, p2, p2.head.a, p2.go.a
assert(load(part("do\nlocal sign = { seen = 0", ";(function()\nlocal eyes = {"), "sign", "t", env))()
for i, k in ipairs(KINDS) do
    local s, e = attack(p1, k[2])
    check(half(s, 1) == plain[i][1] and half(s, 2):match("^ *$") and e.best == plain[i][2], "against player 1, " .. k[1] .. ": as always, and nothing in the other half")
    s, e = attack(p2, k[2])
    check(half(s, 2) == plain[i][1], "against player 2, " .. k[1] .. ": the same, frame by frame: " .. half(s, 2):gsub(" +", " "))
    check(half(s, 1):match("^ *$") and e.best == plain[i][2], "nothing in the half of player 1, and the enemy takes it the same way: " .. tostring(e.best))
end
check(#errors == 0, "without errors: " .. tostring(errors[1]))
---- both in reach, one nearer than the other
p1.m[0x60] = 61.2 local s, e = attack(p2, { near = 1.7 }) local a, b = half(s, 1), half(s, 2) check(count(a, "100") > 30 and count(b, "100") > 30, "both in reach: each has its own")
check(count(a, "!") > count(b, "!") and count(b, "!") == count(plain[2][1], "!"), "and the right moment is the one of each: " .. count(a, "!") .. " and " .. count(b, "!") .. " frames") p1.m[0x60] = 0
---- the big one put away from another place, as when the button is pressed: once, in its half
s = attack(p2, { big = true, at = 30, drop = 45 }) a, b = half(s, 1), half(s, 2)
check(a:match("^ *$") and count(b, "101x1/3") == 1 and count(b:match("x1/3(.*)"), "101") == 0, "the big one is put away in the middle: once, in the half of player 2, and it does not come back: " .. b:gsub(" +", " "))
---- the report
local text = table.concat(logs, "\n")
check(text:find("player 2 was warned to stop for 0.%d+ s, there in %d+ of %d+ frames; the right moment after 0.%d+ s, for %d+ frames; the button after 0.%d+ s, and it worked"), "the report says how long it was there, when the right moment came and what was done")
check(text:find("player 1 was warned to stop for 0.%d+ s") and text:find("player %d was warned to dodge") and text:find("the right moment did not come"), "for both of them")
local function lines(w) local l = {} for _, x in ipairs(logs) do local t = x:match("^player " .. w .. " (was warned.*)") if t then l[#l + 1] = t end end return l end
attack(p2, { at = 50, hole = 40 }) check(lines(2)[#lines(2)]:find("0.65 s, there in 35 of 40 frames", 1, true), "one that comes and goes is one, with holes: " .. lines(2)[#lines(2)])
for i = 1, #KINDS do check(lines(1)[i] == lines(2)[i], "the same times for both, " .. KINDS[i][1] .. ": " .. tostring(lines(2)[i])) end
---- its interface is not there yet, or it is leaving
C.early = true s = attack(p2, { at = 50 }) check(half(s, 1):match("^ *$") and half(s, 2):match("^ *$") and C.sign.n and C.n - C.sign.n < 60, "while its interface is not ready the panel is not asked for anywhere, and what is drawn here knows it") C.early = nil
C.head, C.p2, C.past = nil, nil, true s = attack(p2, { at = 50, alone = true }) check(half(s, 1):match("^ *$"), "player 2 is leaving: nothing comes up over the whole screen")
s = attack(p1, { at = 50 }) check(half(s, 1) == plain[1][1], "and player 1 keeps its own")
check(#errors == 0, "without errors: " .. tostring(errors[1]))
print("RESULT: both players are warned the same way")
