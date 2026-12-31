-- Supplies for both players, on their own, with made-up cases that keep the rules of the ones of the game: things take cells,
-- some of them pile up, the short way of picking up only looks for an empty place, and the shop makes what it is asked for.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at = {}, 0x1000
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, f = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword = O.read_qword
function O:write_dword(i, v) self.m[i] = v end
function O:add_ref() return self end
function O:get_field(n) return self.f[n] end
function O:get_elements() return self.all end
function O:get_type_definition() local t = self.type return { get_full_name = function() return t end } end
function O:call(n, ...)
    local f = self.does[n] or self.does[n:match("^[%w_]+")]
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
---- the things there are: kind, cells, how many in a pile
local HANDGUN, SHELLS, GREEN, RED, MIXED, POWDER, SMALL, BIG, BROKEN, KNIFE, LASER, STOCK, GUN, SHOTGUN, BLADE, FLASH, KEY = 101, 102, 201, 202, 203, 401, 402, 403, 404, 801, 301, 302, 501, 502, 601, 701, 9
local THINGS = { [HANDGUN] = { 1, 2, 50 }, [SHELLS] = { 1, 2, 10 }, [GREEN] = { 2, 2, 1 }, [RED] = { 2, 2, 1 }, [MIXED] = { 2, 2, 1 }, [POWDER] = { 4, 1, 20 }, [SMALL] = { 4, 1, 10 }, [BIG] = { 4, 2, 5 }, [BROKEN] = { 4, 1, 5 }, [KNIFE] = { 8, 3, 1 },
    [LASER] = { 3, 2, 1 }, [STOCK] = { 3, 3, 1 }, [GUN] = { 5, 6, 1 }, [SHOTGUN] = { 5, 16, 1 }, [BLADE] = { 6, 3, 1 }, [FLASH] = { 7, 2, 1 }, [KEY] = { 0, 1, 1 } }
local asked = {}
local function item(id, n) local d = THINGS[id] return obj("chainsaw.Item", { get_ItemId = id, get_StackMax = d[3], setItemCount = function(o, k) assert(k > 0 and k <= d[3], "a pile of " .. k) o.n = k end, get_CurrentAmmo = id == GUN and HANDGUN or id == SHOTGUN and SHELLS or -1 }), n end
local function made(id, n) if not THINGS[id] then return nil end local o = item(id) o.id, o.n = id, n asked[#asked + 1] = id return o end
local function case(cells, ...)
    local body, list, all = obj("chainsaw.gui.inventory.CsInventory"), obj("list"), obj("array")
    local c = obj("chainsaw.CsInventoryController") c.slots, c.cells = {}, cells c.m[0xA0], body.m[0x38], list.m[0x10] = body.a, list.a, all.a
    local function used() local n = 0 for _, s in ipairs(c.slots) do n = n + THINGS[s.id][2] end return n end
    local function show() for i, s in ipairs(c.slots) do local x = obj("slot") x.m[0x10] = s.a all.m[0x20 + (i - 1) * 8] = x.a end list.m[0x18], all.m[0x1C] = #c.slots, #c.slots end
    local function place(it) if used() + THINGS[it.id][2] > cells then return false end local o = made(it.id, it.n) c.slots[#c.slots + 1] = o show() return true end
    function c.sum(id) local n = 0 for _, s in ipairs(c.slots) do if s.id == id then n = n + s.n end end return n end
    function c.piles(id) local n = 0 for _, s in ipairs(c.slots) do if s.id == id then n = n + 1 end end return n end
    c.does = { getItemCountSum = function(_, id) return c.sum(id) end,
        ["pickupItem(chainsaw.Item)"] = function(_, it) c.short = (c.short or 0) + 1 return place(it) end,
        ["add(chainsaw.Item, chainsaw.InventorySlotType)"] = function(_, it, kind)
            assert(kind == 0) if c.old then return nil end
            for _, s in ipairs(c.slots) do if s.id == it.id then local k = math.min(it.n, THINGS[s.id][3] - s.n) s.n, it.n = s.n + k, it.n - k end end
            if it.n > 0 then place(it) end
        end }
    body.does = { getEmptySlotIndexList = function(_, kind) assert(kind == 0) return obj("cells", { get_Count = cells - used() }) end }
    for _, x in ipairs { ... } do place(made(x[1], x[2])) end
    c.free = function() return cells - used() end
    return c
end
---- recipes, as the game has them: what they take, and what comes out for each difficulty
local function recipe(out, ...)
    local need, res = obj("array"), obj("array") need.all, res.all = {}, {}
    for _, x in ipairs { ... } do need.all[#need.all + 1] = obj("material", { get_ItemID = x[1], get_RequiredNum = x[2] }) end
    for i = 1, 2 do res.all[i] = obj("setting", { get_Result = obj("result", { get_ItemID = out }) }) end
    return obj("chainsaw.ItemCraftRecipe", { get_RequiredItems = need, get_ResultSettings = res })
end
local craft, entries = obj("chainsaw.CraftManager"), obj("entries")
local function book(list) local t = obj("dictionary") t.f._entries, craft.f._RecipeTable = entries, t entries.m = { [0x1C] = #list + 3 } for i, r in ipairs(list) do entries.m[0x20 + i * 24 + 16] = r.a end end
book { recipe(HANDGUN, { POWDER, 5 }, { SMALL, 2 }), recipe(SHELLS, { POWDER, 8 }, { BIG, 1 }), recipe(FLASH, { BROKEN, 2 }, { BIG, 1 }), recipe(MIXED, { GREEN, 1 }, { RED, 1 }), recipe(MIXED, { GREEN, 1 }, { GREEN, 1 }), recipe(MIXED, { MIXED, 1 }, { GREEN, 1 }), recipe(HANDGUN, { KEY, 1 }, { POWDER, 1 }), recipe(SHELLS, { KNIFE, 1 }) }
local fits = { [GUN] = { LASER, STOCK, FLASH }, [SHOTGUN] = {} }
local parts = obj("chainsaw.WeaponPartsCustomManager", { getEquippablePartsList = function(_, id) local l, a = obj("list"), obj("array") l.m[0x10], l.m[0x18], a.m[0x1C] = a.a, #fits[id], #fits[id] for i, p in ipairs(fits[id]) do a.m[0x20 + (i - 1) * 4] = p end return l end })
local ONE = { ["chainsaw.CraftManager"] = craft, ["chainsaw.ItemManager"] = obj("chainsaw.ItemManager", { get_WeaponPartsCustomManager = parts }) }
---- the mod
local logs, errors, told, closed = {}, {}, {}, 0
local C = { bag = { close = function() closed = closed + 1 end }, board = { say = function(t, s, p) told[#told + 1] = t.en assert(t.es and p == nil) end }, twin = { got = function() return true end, on = function() return true end }, armed = true }
local env = setmetatable({ C = C, min = math.min, max = math.max, EMPTY = 0xFFFFFFFF, addr = function(o) return o and o.a or 0 end, single = function(n) return ONE[n] end, log = { info = function(s) logs[#logs + 1] = s end },
    try = function(n, f, ...) local ok, a, b = pcall(f, ...) if not ok then errors[#errors + 1] = n .. ": " .. tostring(a) return end return a, b end,
    sdk = { to_ptr = function(p) return p end, to_int64 = function(p) return p end, to_managed_object = function(p) return mem[p] end, hook = function() end,
        find_type_definition = function(t) return { get_method = function(_, m) return { call = function(_, o, id, n) assert(o == nil) if m:find("getItemType", 1, true) then return (THINGS[id] or { 0 })[1] end assert(m:find("^constructPurchaseItem")) return made(id, n) end } end } end } }, { __index = _G })
local function global(t) return (t:gsub("^local ", "")) end env.ITEMS = 0x38
assert(load(global(part("local CASE_BODY", "\n")) .. "\n" .. global(part("local function contents(ctl)", "function C.slots(body)")) .. part("function C.slots(body)", "\nend", "\nend\n") .. global(part("local function node(o, at)", "\nend", "\nend\n")), "case", "t", env))()
env.cast = {} assert(load(part("function cast.at(o, i)", "function cast.file(path)"), "at", "t", env))()
env.loot = assert(load(part("local loot = {", "sdk.hook(sdk.find_type_definition(\"chainsaw.InventoryControllersInfo\")", " return loot"), "loot", "t", env))()
local loot = env.loot
assert(load(part("loot.SPARE, loot.SHOP =", "function C.restore(case, from)"), "supplies", "t", env))()
local one, two
local function player(get) return obj("context", { get_HeadUpdater = function() return obj("head", { get_InventoryController = get }) end }) end
C.p1, C.p2 = player(function() return one end), player(function() return two end)
local function start(a, b) one, two, logs, errors, told, asked = a, b, {}, {}, {}, {} loot.parts = nil end
local function usual() return { GUN, 1 }, { BLADE, 1 }, { HANDGUN, 2 }, { POWDER, 2 } end
---- what recipes take
start(case(70, usual()), case(70, usual())) local list, ids = loot.needs(), {}
for i, x in ipairs(list) do ids[i] = x.id .. "x" .. x.n end
check(table.concat(ids, " ") == "201x2 401x8 403x1 202x1 402x2 404x2 801x1", "what recipes take, the most used first, without what is made with another one or is only of player 1: " .. table.concat(ids, " "))
---- both of them, with room
C.supply() check(#errors == 0 and #told == 1 and told[1] == "Both cases have supplies now" and closed == 1, "both get things, and are told: " .. tostring(errors[1] or told[1]))
for i, c in ipairs { one, two } do
    check(c.sum(POWDER) == 24 and c.sum(SMALL) == 6 and c.sum(BIG) == 3 and c.sum(BROKEN) == 6 and c.sum(GREEN) == 3 and c.sum(RED) == 2 and c.sum(KNIFE) == 2, "player " .. i .. ": enough to make each thing three times")
    check(c.sum(HANDGUN) == 50 and c.piles(HANDGUN) == 1 and c.piles(POWDER) == 2 and not c.short, "player " .. i .. ": a pile of ammunition for its gun, and they join the ones it had")
    check(c.free() > 12 and c.sum(KEY) == 0 and c.sum(MIXED) == 0, "player " .. i .. ": with room left to make them, " .. c.free() .. " cells")
end
for i, c in ipairs { one, two } do check(c.sum(LASER) == 1 and c.sum(STOCK) == 1 and c.sum(FLASH) == 0, "player " .. i .. ": two parts that go with its gun") end
local n1, n2 = #one.slots, #two.slots C.supply() check(told[2] == "Both have enough already" and #one.slots == n1 and #two.slots == n2, "asking again does not give more")
for _, c in ipairs { one, two } do for i, s in ipairs(c.slots) do if s.id == LASER then table.remove(c.slots, i) break end end end C.supply() check(two.sum(LASER) == 0 and one.sum(LASER) == 0, "nor another part to whoever throws it away")
start(case(70, { GUN, 1 }, { LASER, 1 }), case(70, usual())) C.supply() check(#errors == 0 and one.sum(LASER) == 1 and two.sum(LASER) == 1, "one that already has it, from the last time, does not get another")
---- with little room
start(case(30, usual()), case(26, usual())) C.supply()
check(one.free() >= 11 and two.free() >= 11 and told[1] == "Both cases have supplies now", "with little room it stops while there is still some: " .. one.free() .. " and " .. two.free() .. " cells left")
check(one.sum(GREEN) == 2 and one.sum(POWDER) >= 8, "and what is needed once goes in before the rest")
start(case(20, usual()), case(20, usual())) C.supply() check(told[1] == "There is no room for more" and #one.slots == 4 and #errors == 0, "without room, nothing, and they are told")
---- a gun with nothing that goes with it, one without ammunition, an empty case
start(case(70, { SHOTGUN, 1 }), case(70, { SHOTGUN, 1 })) C.supply() check(#errors == 0 and two.sum(SHELLS) == 10 and two.sum(LASER) == 0, "another gun: its own ammunition")
start(case(70, { BLADE, 1 }), case(70, { BLADE, 1 })) C.supply() check(#errors == 0 and two.sum(HANDGUN) == 0 and two.sum(POWDER) == 24, "without a gun: only to make things")
start(case(70), case(70)) C.supply() check(#errors == 0 and one.sum(POWDER) == 24 and two.sum(POWDER) == 24, "with nothing at all: " .. tostring(errors[1]))
---- if the game does not tell its recipes, or the way of adding things is not there
local was = craft.f._RecipeTable craft.f._RecipeTable = nil start(case(70, usual()), case(70, usual())) C.supply() check(#errors == 1 and one.sum(HANDGUN) == 50 and two.sum(LASER) == 1 and one.sum(POWDER) == 2, "without recipes: ammunition and parts") craft.f._RecipeTable = was
start(case(70, usual()), case(70, usual())) two.old = true C.supply() check(#errors == 0 and two.sum(POWDER) >= 24 and two.short > 0, "without the long way, the short one: in more piles, but it is there")
C.armed = nil start(case(70), case(70)) C.supply() check(#one.slots == 0 and #told == 0, "not before player 2 has its case") C.armed = true
start(case(70), nil) two = one C.supply() check(#one.slots == 0, "nor if both had the same one")
---- what player 2 picks up joins the piles it has
start(case(70, usual()), case(70, usual())) local left = 10
local drop = obj("chainsaw.DropItemContext", { generateItemData = function() return made(HANDGUN, left) end, getCount = function() return left end, addCount = function(_, n) left = left + n end })
check(loot.take(drop, HANDGUN) and left == 0 and two.sum(HANDGUN) == 12 and two.piles(HANDGUN) == 1 and one.sum(HANDGUN) == 2, "what player 2 picks up joins what it had")
left = 5 two.old = true check(loot.take(drop, HANDGUN) and left == 0 and two.sum(HANDGUN) == 17 and two.piles(HANDGUN) == 2, "or takes a place of its own, as until now") two.old = nil
start(case(70), case(9, { GUN, 1 }, { HANDGUN, 48 })) left = 10 check(loot.take(drop, HANDGUN) and left == 8 and two.sum(HANDGUN) == 50, "only what fits: the rest stays there")
check(loot.take(drop, HANDGUN) and left == 8, "and with no room at all, everything")
for _, l in ipairs(logs) do if l:find("supplies", 1, true) then print("     " .. l) end end
print("RESULT: there are supplies for both")
