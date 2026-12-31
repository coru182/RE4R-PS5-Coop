-- What player 2 keeps when its case is filled again with a copy of the one of player 1: after a scene, a load, or when it
-- left and joined again. Two made-up cases; the code is the one of the script.
local src = io.open("ingame/coop.lua"):read("a")
local function piece(a, b) local i = assert(src:find(a, 1, true), a) return src:sub(i, assert(src:find(b, i, true), b) - 1) end
local kept = piece("-- What player 2 carries is not in the saves of the game", "-- Healing: holding the button")
local from = src:find(";(function()\nlocal bag = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
---- a small game
local mem, logs = {}, {}
local O = {}
O.__index = O
local at = 0x1000
local function obj(calls, t) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, f = {}, t = t, calls = calls or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_byte = O.read_qword, O.read_qword
function O:write_qword(i, v) self.m[i] = v end
O.write_dword, O.write_byte = O.write_qword, O.write_qword
function O:add_ref() return self end
function O:call(n, ...)
    local f = self.calls[n:match("^%.?[%w_]+")]
    if f == nil then error("not in the made-up game: " .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
local GUN, MELEE, AMMO, HERB, PART, GRENADE = 5, 6, 1, 2, 3, 7
local THROWN = 0x1083d600                       -- the D-pad knows these by what they are
--            kind, width, height, how many in a pile
local WHAT = { [1] = { GUN, 3, 2, 1 }, [2] = { GUN, 4, 2, 1 }, [3] = { MELEE, 1, 3, 1 }, [4] = { AMMO, 2, 1, 50 }, [5] = { HERB, 1, 2, 1 }, [6] = { PART, 1, 1, 1 }, [7] = { GUN, 5, 2, 1 }, [THROWN] = { GRENADE, 1, 2, 1 } }
local OWN = { [AMMO] = "Ammunition", [HERB] = "Herb", [GRENADE] = "Grenade" }
local serial = 100
local function put(s, r, c, turned)
    s.r, s.c, s.m[0x28] = r, c, turned and 1 or 0
    local w, h, cells, n = WHAT[s.it.id][2], WHAT[s.it.id][3], obj(), 0
    if turned then w, h = h, w end
    for i = 0, h - 1 do for k = 0, w - 1 do cells.m[0x20 + n * 8], cells.m[0x24 + n * 8] = r + i, c + k n = n + 1 end end
    cells.m[0x1C], s.m[0x20] = n, cells.a
end
local function new_case(rows, cols)
    local b = { slots = {}, infos = {}, on = {}, rows = rows, cols = cols, moves = 0 }
    local function by(g) for _, s in ipairs(b.slots) do if s.it.m[0x18] == g.m[g.t and 0x10 or 0] and s.it.m[0x20] == g.m[g.t and 0x18 or 8] then return s end end end
    b.by = by
    function b.whole()
        local seen = {}
        for _, s in ipairs(b.slots) do
            local cells = mem[s.m[0x20]]
            for i = 0, cells.m[0x1C] - 1 do
                local r, c = cells.m[0x20 + i * 8], cells.m[0x24 + i * 8]
                if r < 0 or c < 0 or r >= b.rows or c >= b.cols or seen[r * 100 + c] then return false end
                seen[r * 100 + c] = true
            end
        end
        return true
    end
    function b.add(id, n, r, c, more)
        serial = serial + 1
        local it = obj { get_ItemId = function(o) return o.id end, get_CurrentItemCount = function(o) return o.n end, get_StackMax = WHAT[id][4], get_CurrentAmmoCount = function(o) return o.ammo end, get_CurrentAmmoMax = 10,
            forceSetAmmoCount = function(o, k) o.ammo = k end, get_CurrentDurability = function(o) return o.edge end, setDurability = function(o, k) o.edge = k end, get_CurrentDurabilityProportion = 0.5 }
        it.id, it.n, it.ammo, it.edge = id, n, 10, WHAT[id][1] == MELEE and 900 or 0
        it.m[0x18], it.m[0x20] = more and more.q1 or serial, more and more.q2 or -serial * 7
        local s = obj()
        s.it, s.m[0x10], s.m[0x30] = it, it.a, 0
        put(s, r, c, more and more.turned)
        b.slots[#b.slots + 1] = s
        return s
    end
    function b.drop(s)
        for i, x in ipairs(b.slots) do if x == s then table.remove(b.slots, i) end end
        for i = 0, 1 do if b.hand[i].m[0x10] == s.it.m[0x18] then b.hand[i].m[0x10], b.hand[i].m[0x18] = 0, 0 end end
        for _, i in pairs(b.infos) do if i.m[0x10] == s.it.m[0x18] then i.m[0x10], i.m[0x18] = 0, 0 if WHAT[s.it.id][1] ~= GRENADE then i.m[0x2C] = 0xFFFFFFFF end end end
        b.on[s] = nil
    end
    function b.sum(id) local n = 0 for _, s in ipairs(b.slots) do if s.it.id == id then n = n + s.it.n end end return n end
    function b.pick(id, n)                       -- wherever there is room
        for r = 0, b.rows - 1 do for c = 0, b.cols - 1 do for turn = 0, 1 do
            local s = b.add(id, n, r, c, { q1 = serial + 5000, q2 = 1, turned = turn == 1 })
            if b.whole() then return s end
            b.drop(s)
        end end end
    end
    b.hand, b.next = { [0] = obj(), [1] = obj() }, { [0] = obj(), [1] = obj() }
    for way = 0, 3 do for k = 0, 2, 2 do local i = obj() i.m[0x20], i.m[0x24], i.m[0x28], i.m[0x2C], i.m[0x30] = 0, k, way, 0xFFFFFFFF, 0xFFFFFFFF b.infos[way * 10 + k] = i end end
    function b.pad(way, k, s) local i = b.infos[way * 10 + k] i.m[0x10], i.m[0x18], i.m[0x2C], i.m[0x30] = s.it.m[0x18], s.it.m[0x20], s.it.id, 1 end
    function b.hold(i, s) b.hand[i].m[0x10], b.hand[i].m[0x18] = s.it.m[0x18], s.it.m[0x20] end
    b.body = obj { get_CurrRowSize = function() return b.rows end, get_CurrColumnSize = function() return b.cols end, updateReloadInfos = function() b.told = true end,
        applyEquipInfo = function(_, i) assert(b.next[i].m[0x28] == 0 and by(b.next[i])) b.hand[i].m[0x10], b.hand[i].m[0x18] = b.next[i].m[0x10], b.next[i].m[0x18] end,
        remove = function(_, g) b.drop(by(g)) return true end,
        loadShortcutInfo = function(_, d) local i = b.infos[d.m[0x28] * 10 + d.m[0x24]] assert(d.m[0x20] == 0) i.m[0x10], i.m[0x18], i.m[0x2C], i.m[0x30] = d.m[0x10], d.m[0x18], d.m[0x2C], d.m[0x30] end }
    b.body.case = b
    for i = 0, 1 do b.next[i].t = "next" end
    b.control = obj { getItems = function() local l = {} for i, s in ipairs(b.slots) do l[i] = s.it end return obj { get_Count = #l, get_Item = function(_, i) return l[i + 1] end } end,
        getItemCountSum = function(_, id) return b.sum(id) end,
        reduce = function(_, id, n) for i = #b.slots, 1, -1 do local s = b.slots[i] if s.it.id == id and n > 0 then local k = math.min(n, s.it.n) s.it.n, n = s.it.n - k, n - k if s.it.n == 0 then b.drop(s) end end end end,
        pickupItem = function(_, it) b.pick(it.id, it.n) end,
        getShortcutInfo = function(_, e, k, way) assert(e == 0) return b.infos[way * 10 + k] end,
        getShortcutInfos = function() local t = {} for _, i in pairs(b.infos) do t[#t + 1] = i end local l, a = obj(), obj() l.m[0x10], l.m[0x18], a.m[0x1C] = a.a, #t, #t for i, x in ipairs(t) do a.m[0x18 + i * 8] = x.a end return l end,
        unregist = function(_, e, k, way) local i = b.infos[way * 10 + k] i.m[0x10], i.m[0x18], i.m[0x2C] = 0, 0, 0xFFFFFFFF end,
        changeActiveShortcutDirection = function(_, e, k, way) b.active = way .. " " .. k return true end,
        getPartsEquippedID = function(_, g) local s, o = b.on[by(g)], obj() if s then o.m[0], o.m[8] = s.it.m[0x18], s.it.m[0x20] end return o end,
        equipParts = function(_, part, gun) local p, g = by(part), by(gun) if WHAT[p.it.id][1] ~= PART or WHAT[g.it.id][1] ~= GUN then return false end assert(not b.on[p]) b.on[p] = g return true end,
        unequipParts = function(_, part) b.on[by(part)] = nil end,
        applyOperations = function(_, l)
            local was = {}
            for i, s in ipairs(b.slots) do was[i] = { s, s.r, s.c, s.m[0x28] == 1 } end
            for _, o in ipairs(l.list) do assert(o.t:find("_Move$") and o.m[0x20] == 0) put(by(o), o.m[0x24], o.m[0x28], o.m[0x2C] == 1) b.moves = b.moves + 1 end
            if b.whole() then return true end
            for _, x in ipairs(was) do put(table.unpack(x)) end
            return false
        end }
    b.control.case = b
    return b
end
local one, two = new_case(7, 10), new_case(7, 10)
local function fill()                           -- what the game does with the save data of the case of player 1
    while #two.slots > 0 do two.drop(two.slots[1]) end
    local twin = {}
    for _, s in ipairs(one.slots) do
        local t = two.add(s.it.id, s.it.n, s.r, s.c, { q1 = s.it.m[0x18], q2 = s.it.m[0x20], turned = s.m[0x28] == 1 })
        t.it.ammo, t.it.edge, twin[s] = s.it.ammo, s.it.edge, t
    end
    for p, g in pairs(one.on) do two.on[twin[p]] = twin[g] end
    for k, i in pairs(one.infos) do for _, x in ipairs { 0x10, 0x18, 0x2C, 0x30 } do two.infos[k].m[x] = i.m[x] end end
    for i = 0, 1 do two.hand[i].m[0x10], two.hand[i].m[0x18] = one.hand[i].m[0x10], one.hand[i].m[0x18] end
    two.rows, two.cols = one.rows, one.cols
end
---- what the script has around it
local hooks, file, S, valid = {}, nil, { kind = 100000 }, true
local function plain(v)                         -- through a file only this comes back
    if type(v) ~= "table" then assert(type(v) == "string" or type(v) == "number" or type(v) == "boolean", type(v)) return v end
    local out, n = {}, #v
    for k, x in pairs(v) do if n > 0 then assert(math.type(k) == "integer" and k <= n) else assert(type(k) == "string", "a key that is not a word: " .. tostring(k)) end out[k] = plain(x) end
    return out
end
local head = function(c) return obj { get_InventoryController = function() return c.control end, get_Equipment = function() return obj { get_EquipWeaponID = 0 } end } end
local C = { n = 0, armed = true, play = true, two = {}, slots = function(b) return { table.unpack(b.case.slots) } end, tr = function(en) return en end, pane = {}, model = { faces = {} },
    twin = { with = function(what, f) f() end }, p1 = obj { get_HeadUpdater = function() return head(one) end, get_KindID = function() return S.kind end },
    p2 = obj { get_HeadUpdater = function() return valid and head(two) or nil end, get_Valid = function() return valid end } }
local loot = { OWN = OWN, KIND = { call = function(_, _, id) return WHAT[id][1] end }, case = function() local h = C.p2 and C.p2:call("get_HeadUpdater") return h and h:call("get_InventoryController") end }
loot.name = function(id) return OWN[WHAT[id][1]] end
local PARTS, changing = "re4coop_parts.json", nil
local env = setmetatable({ C = C, S = S, loot = loot, cast = {}, min = math.min, max = math.max, abs = math.abs, floor = math.floor, IN_HAND = "hand", NEXT_EQUIP = "next", APPLY = 0x28, EQUIP = 0, feel = {}, cam = {},
    contents = function(c) return c.case.body end, entry = function(b, l, i) return b.case[l][i] end, node = function(o, i) return mem[o:read_qword(i)] end, single = function() end,
    json = { load_file = function(n) if n == loot.FILE then return file and plain(file) end return n == PARTS and changing or nil end, dump_file = function(n, v) if n == PARTS then changing = v.trying and { version = v.version, trying = true } or nil else file = plain(v) end end },
    log = { info = function(s) logs[#logs + 1] = s if s:find("ERR") then print(s) print(debug.traceback()) os.exit(1) end end },
    try = function(w, f, ...) local ok, e = pcall(f, ...) if ok then return e end print("ERROR " .. w .. ": " .. tostring(e)) os.exit(1) end,
    ValueType = { new = function() return obj() end },
    sdk = { to_managed_object = function(x) return x end, hook = function(m, f) hooks[m.name] = f end,
        find_type_definition = function(t) return { get_method = function(_, m) return { name = m, call = function(_, _, x) return m:find("getWeaponID") and 4000 + x or "" end } end } end,
        create_instance = function(t)
            local o = obj({ [".ctor"] = function(o, id, n) o.id, o.n = id, n end, Add = function(o, x) o.list[#o.list + 1] = x end, get_StackMax = function(o) return WHAT[o.id][4] end, setItemCount = function(o, n) o.n = n end }, t)
            o.list = {}
            return o
        end } }, { __index = _G })
assert(load(kept, "kept", "t", env))()
assert(load(block, "case", "t", env))()
local bag = C.bag
local function arm() fill() local l = C.restore(two.control, one.control) if l then bag.settle(l) end return l end      -- the order of the script
local function leave() C.remember() end
local function find(b, id, k) for _, s in ipairs(b.slots) do if s.it.id == id then k = (k or 1) - 1 if k == 0 then return s end end end end
local function where(s) return s and string.format("%d %d%s", s.r, s.c, s.m[0x28] == 1 and " turned" or "") or "nowhere" end
local function pads(b) local t = {} for way = 0, 3 do for k = 0, 2, 2 do local i = b.infos[way * 10 + k] if i.m[0x2C] ~= 0xFFFFFFFF then t[#t + 1] = way .. k .. "=" .. i.m[0x2C] .. (i.m[0x10] == 0 and "?" or "") end end end return table.concat(t, " ") end
local function last(what) for i = #logs, 1, -1 do if logs[i]:find(what, 1, true) then return logs[i] end end return "" end
---- player 1 has a gun with a sight, a rifle, a knife, ammunition and a herb
local a, b, k, sight = one.add(1, 1, 0, 0), one.add(2, 1, 2, 0), one.add(3, 1, 0, 9), one.add(6, 1, 6, 9)
one.add(4, 30, 0, 4) one.add(5, 1, 0, 7)
one.on[sight] = a one.pad(0, 0, a) one.pad(1, 0, b) one.hold(0, a) one.hold(1, k)
check(not arm() and #two.slots == 6 and pads(two) == "00=1 10=2", "the first time it gets what player 1 has, and nothing else is done: " .. pads(two))
---- its player makes it its own
local a2, b2, m2, h2 = find(two, 1), find(two, 2), find(two, 4), find(two, 5)
put(a2, 3, 6, true) put(b2, 5, 0) put(m2, 0, 0) m2.it.n = 12 two.drop(h2) a2.it.ammo, b2.it.ammo, find(two, 3).it.edge = 3, 0, 400
local bang = two.add(THROWN, 1, 0, 3) two.add(THROWN, 1, 0, 4)
two.on[find(two, 6)] = nil
for _, i in pairs(two.infos) do i.m[0x10], i.m[0x18], i.m[0x2C] = 0, 0, 0xFFFFFFFF end
two.pad(0, 2, b2) two.pad(3, 0, bang) two.pad(2, 0, a2) two.hold(0, b2)
check(two.whole(), "(it fits)")
leave()
check(file == nil and loot.now["100000"].items["4"] == 12 and #loot.now["100000"].layout.things == 7, "it is noted when it leaves, and only there")
---- meanwhile player 1 goes on: another gun, more ammunition, less wear
one.add(7, 1, 4, 0) find(one, 4).it.n = 50 one.add(4, 25, 1, 4) k.it.edge = 1000 put(a, 0, 1) one.pad(3, 0, find(one, 7)) a.it.ammo = 10
check(one.whole(), "(it fits)")
local function as_it_was(what)
    check(two.whole() and two.sum(4) == 12 and two.sum(5) == 0 and two.sum(THROWN) == 2, what .. ": what it carries")
    check(where(find(two, 1)) == "3 6 turned" and where(find(two, 2)) == "5 0" and where(find(two, 4)) == "0 0", what .. ": where it is: " .. where(find(two, 1)) .. ", " .. where(find(two, 2)) .. ", " .. where(find(two, 4)))
    check(where(find(two, THROWN)) == "0 3" and where(find(two, THROWN, 2)) == "0 4", what .. ": also what player 1 does not have: " .. where(find(two, THROWN)) .. ", " .. where(find(two, THROWN, 2)))
    check(pads(two) == "02=2 20=1 30=" .. THROWN and two.active == "0 2", what .. ": the D-pad: " .. pads(two) .. ", now " .. tostring(two.active))
    check(two.hand[0].m[0x10] == b.it.m[0x18] and two.hand[1].m[0x10] == k.it.m[0x18], what .. ": the gun in hand is its own")
    check(not two.on[find(two, 6)], what .. ": the sight is not on the gun")
    check(find(two, 1).it.ammo == 3 and find(two, 2).it.ammo == 0 and two.told, what .. ": what is loaded")
end
check(arm(), "it comes back") as_it_was "after a scene"
check(find(two, 7) and find(two, 3).it.edge == 1000, "the new gun of player 1 has its place, and the knife that was repaired is not worn again")
check(last("case of player 2 as it was"):find("63 taken out, 2 put in, 0 without room", 1, true) or last("case of player 2 as it was"):find("64 taken out, 2 put in, 0 without room", 1, true), "said in the report: " .. last("case of player 2 as it was"))
---- saved and loaded
local function event(name, slot) hooks[name]({ 0, 0, obj { get_SlotId = slot } }) end
event("onGameSaveCompleted", 3)
check(file and file.slots["3"]["100000"].layout.things[1], "written with the game: " .. last("saved in slot"))
two.drop(find(two, 2)) C.remember() check(loot.now["100000"].items["4"] == 12 and #loot.now["100000"].layout.things == #two.slots, "(it goes on)")
check(#file.slots["3"]["100000"].layout.things == #two.slots + 1, "and the file does not change until the next time")
event("onGameLoadCompleted", 3) find(two, 4).it.n = 1 C.remember()
check(loot.now["100000"].items["4"] == 12, "what was going on when it loaded does not count any more")
arm() as_it_was "after a load"
event("onGameLoadCompleted", 5) check(not arm() and two.sum(4) == 75 and #two.slots == 8, "a slot without anything of player 2: it gets what player 1 has")
---- it cannot be read when it goes
event("onGameLoadCompleted", 3) arm() C.remember() valid = false two.drop(find(two, 1)) C.remember() valid = true
arm() as_it_was "if it was already gone when it was looked at"
---- where things are cannot be told: at least it carries the same
event("onGameLoadCompleted", 3) arm() local read = bag.read bag.read = function() return false end leave() check(not loot.now["100000"].layout and loot.now["100000"].items["4"] == 12, "(only what it carries)")
bag.read = read check(not arm() and two.sum(4) == 12 and two.sum(THROWN) == 2 and two.whole() and where(find(two, 1)) == "0 1", "it carries the same, arranged like player 1")
event("onGameLoadCompleted", 3) arm()
---- thrown away
bag.on = true bag.read() local r = find(two, 7) bag.ask = { e = nil, i = 1 } for _, e in ipairs(bag.list) do if e.id == 7 then bag.ask.e = e end end
bag.input(32, 32, 0, 0, 0, 0) bag.on = false
check(not find(two, 7), "it throws a gun away") leave() check(#loot.now["100000"].layout.gone == 1, "that is noted")
arm() check(not find(two, 7), "and it does not come back with the next copy") as_it_was "without it"
event("onGameSaveCompleted", 4) event("onGameLoadCompleted", 4) arm() check(not find(two, 7), "nor after a load")
C.forget() check(not arm() and find(two, 7) and not next(bag.gone), "asking for a copy brings everything back")
---- another game, another character
event("onGameLoadCompleted", 3) arm() leave()
local mine = one
one = new_case(7, 10) one.hold(0, one.add(1, 1, 0, 0)) one.hold(1, one.add(3, 1, 0, 9)) one.add(4, 5, 0, 4)
check(not arm() and two.sum(4) == 5 and two.sum(THROWN) == 0 and last("another game") ~= "", "another game has nothing to do with it")
event("onGameLoadCompleted", 3) check(not arm() and two.sum(4) == 5, "nor if a slot was loaded and then another game started")
one = mine event("onGameLoadCompleted", 3) arm() leave() S.kind = 110000 local ashley = new_case(3, 4) one = ashley ashley.add(5, 1, 0, 0)
check(not arm() and two.sum(5) == 1, "another character has a case of its own") leave() S.kind, one = 100000, mine arm() as_it_was "and back"
event("onGameSaveCompleted", 6) check(file.slots["6"]["100000"] and file.slots["6"]["110000"], "both are saved")
---- player 1 saves alone
local was = C.p2 C.p2 = nil event("onGameSaveCompleted", 7) check(file.slots["7"]["100000"].items["4"] == 12, "it left, and it is still there for when it comes back")
one = new_case(7, 10) one.add(1, 1, 0, 0) event("onGameSaveCompleted", 7) check(not file.slots["7"] and last("saved in slot"):find("any more"), "but not over another game")
C.p2, one = was, mine
---- no room for it
event("onGameLoadCompleted", 3) local before = #one.slots while one.pick(7, 1) or one.pick(1, 1) or one.pick(6, 1) do end check(one.whole() and #one.slots > before + 3, "(player 1 fills its case)")
arm() check(two.whole() and last("no room for item") ~= "", "if not everything fits, nothing is moved: " .. last("no room for item"))
for _, x in ipairs(one.slots) do if WHAT[x.it.id][1] == GUN or WHAT[x.it.id][1] == PART then check(two.by({ m = { [0] = x.it.m[0x18], [8] = x.it.m[0x20] } }), "and no weapon is lost: " .. x.it.id) end end
check(two.hand[0].m[0x10] == b.it.m[0x18] and pads(two):find("02=2 20=1", 1, true), "the rest is still its own: " .. pads(two) .. "; " .. last("without room"))
for i = #one.slots, before + 1, -1 do one.drop(one.slots[i]) end
---- without a weapon, its case is filled up and nothing is taken out
one = mine C.forget() arm() two.drop(find(two, 1)) find(two, 4).it.n = 1 leave() local n1 = one.sum(4) C.topped = true arm() check(two.sum(4) == n1 and find(two, 1) and not C.topped, "filled up, not down: " .. two.sum(4))
print("all right")
