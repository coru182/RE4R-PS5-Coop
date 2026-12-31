-- Ammunition that never runs out, and the weapons of the test build, on their own, with made-up cases.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) end
local n = 0
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end n = n + 1 print("ok   " .. what) end
local RIFLE, SHOTGUN, TMP, PISTOL, KNIFE, SCOPE, ROUNDS = 275475456, 274995456, 275155456, 274835456, 276435456, 116000000, 112801600
local KINDS, CELLS = { [RIFLE] = 5, [SHOTGUN] = 5, [TMP] = 5, [PISTOL] = 5, [KNIFE] = 6, [SCOPE] = 3, [ROUNDS] = 1 }, { [RIFLE] = 18, [SHOTGUN] = 16, [TMP] = 9, [PISTOL] = 6, [KNIFE] = 3, [SCOPE] = 3, [ROUNDS] = 2 }
local mem, at, keys = {}, 0x1000, 100
local O = {} O.__index = O
local function obj(does) at = at + 0x100 local o = setmetatable({ a = at, m = {}, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
function O:write_qword(i, v) self.m[i] = v end
O.write_dword = O.write_qword
function O:add_ref() return self end
function O:call(m, ...) local f = self.does[m] or self.does[m:match("^%.?[%w_]+")] if f == nil then error("not in the made-up game: " .. m) end if type(f) == "function" then return f(self, ...) end return f end
local function thing(id, key, ammo, full)
    local o keys = keys + 1
    o = obj { get_ItemId = function() return o.id end, get_CurrentAmmoMax = function() return o.full end, get_CurrentAmmoCount = function() return o.ammo end, forceSetAmmoCount = function(_, k) o.ammo = k end,
        isPartsEquipped = function() return o.scope ~= nil end, [".ctor"] = function(_, i, count, kind, k) assert(count == 1 and kind == -1 and k == 1) o.id, o.full, o.ammo = i, 9, 1 end }
    o.id, o.ammo, o.full = id, ammo or 0, full or 0
    o.m[0x18], o.m[0x20] = key or keys, 7
    return o
end
local function case(cells, ...)
    local c, body = obj(), obj() c.items = { ... }
    local function used() local k = 0 for _, i in ipairs(c.items) do k = k + CELLS[i.id] end return k end
    local function get(k) for _, i in ipairs(c.items) do if i.m[0x18] == k.m[0] and i.m[0x20] == k.m[8] then return i end end end
    c.does = { getItems = function() return obj { get_Count = #c.items, get_Item = function(_, i) return c.items[i + 1] end } end,
        pickupItem = function(_, i) if used() + CELLS[i.id] <= cells then c.items[#c.items + 1] = i end end,
        reduce = function(_, id, k) for j = #c.items, 1, -1 do if c.items[j].id == id then table.remove(c.items, j) end end end,
        equipParts = function(_, p, g) c.mounted = (c.mounted or 0) + 1 local x, y = get(p), get(g) assert(x and y and x.id == SCOPE and y.id == RIFLE, "the part first and then the gun") y.scope = x end }
    c.body, body.case = body, c
    body.does = { applyEquipInfo = function(_, k) assert(k == 0) c.hand = nil for _, i in ipairs(c.items) do if i.m[0x18] == c.slot.m[0x10] and i.m[0x20] == c.slot.m[0x18] then c.hand = i.id end end end }
    c.slot = obj()
    return c
end
local function world(arsenal)
    local w = { logs = {}, hook = nil, asked = 0 }
    local C, S, cam = { n = 0, set = { endless = 0 }, armed = true, slots = function(b) local out = {} for _, i in ipairs(b.case.items) do local s = obj() s.m[0x10] = i.a out[#out + 1] = s end return out end }, { stage = "ready" }, { on = true }
    w.C, w.S = C, S
    local function who(k) return obj { get_HeadUpdater = function() return obj { get_InventoryController = function() return w[k] end, get_EquipWeaponID = function() return w.now end, requestEquipInventory = function() w.asked = w.asked + 1 end } end } end
    C.p1, C.p2 = who(1), who(2)
    local held = {}
    local env = setmetatable({ C = C, S = S, cam = cam, __arsenal = arsenal or nil, NEXT_EQUIP = 1, APPLY = 0x20, EQUIP = 3, contents = function(c) return c.body end, addr = function(o) return o and o.a or 0 end, entry = function(b, k, i) assert(k == 1 and i == 0) return b.case.slot end,
        log = { info = function(s) w.logs[#w.logs + 1] = s end }, try = function(what, f, ...) local ok, r = pcall(f, ...) if not ok then w.logs[#w.logs + 1] = "ERROR " .. what .. ": " .. tostring(r) return end return r end,
        thread = { get_hook_storage = function() return held end }, ValueType = { new = function() return obj() end },
        loot = { KIND = { call = function(_, _, id) return KINDS[id] end }, SHOP = { call = function(_, _, id, k) assert(k == 1) return thing(id) end }, case = function() return w[2] end, name = function(id) return id == ROUNDS and "Ammunition" or nil end,
            count = function(c) local t = {} for _, i in ipairs(c.items) do t[tostring(i.id)] = (t[tostring(i.id)] or 0) + 1 end return t end, into = function(c, _, i) c:call("pickupItem(chainsaw.Item)", i) end },
        sdk = { to_ptr = function(p) return p end, to_int64 = function(p) return p end, to_managed_object = function(p) return mem[p] end, create_instance = function(t) assert(t == "chainsaw.WeaponItem") return thing(0) end,
            find_type_definition = function(t) return { get_method = function(_, m) return t .. "." .. m end } end, hook = function(m, a, b) assert(m == "chainsaw.WeaponItem.get_IsBulletFull") w.hook = { a, b } end } }, { __index = _G })
    assert(load(part("do\nlocal ARMS = {", "function loot.draw()"), "endless", "t", env))()
    function w.full(i) w.hook[1]({ 0, i.a }) return w.hook[2](0) == 1 end
    function w.said(s) for _, l in ipairs(w.logs) do if l:find(s, 1, true) then return true end end return false end
    return w
end
---- the option of the menu. The case of player 2 is a copy of the one of player 1: things keep their identifier
local w = world()
local a, b, k = thing(PISTOL, 1, 4, 10), thing(SHOTGUN, 2, 3, 6), thing(KNIFE, 3)
local a2, b2, k2 = thing(PISTOL, 1, 4, 10), thing(SHOTGUN, 2, 3, 6), thing(KNIFE, 3)
w[1], w[2] = case(70, a, b, k), case(70, a2, b2, k2)
w.C.endless_step()
check(not w.full(a) and not w.full(b) and not w.full(a2) and not w.full(b2) and a2.ammo == 4, "without the option nobody has it")
w.C.set.endless = 1 w.C.endless_step()
check(w.full(a2) and w.full(b2) and a2.ammo == 10 and b2.ammo == 6, "for player 2: its weapons are full and never run out")
check(not w.full(a) and not w.full(b) and a.ammo == 4 and b.ammo == 3, "and those of player 1, which are the same ones, are as they were")
check(not w.full(k2), "a knife has nothing to do with it")
w.C.set.endless = 2 w.C.endless_step()
check(w.full(a) and w.full(b) and w.full(a2) and w.full(b2) and a.ammo == 10, "for both")
w.C.set.endless = 0 w.C.endless_step()
check(not w.full(a) and not w.full(b) and not w.full(a2) and not w.full(b2), "turned off, nobody has it any more")
w.C.set.endless = 1 w.C.endless_step() w.S.stage = "idle" w.C.endless_step()
check(not w.full(a2) and not w.full(b), "and nobody when player 2 has left")
check(w.C.arsenal == nil, "the test weapons are not in the one for everybody")
---- the test build
w = world(true) w.C.n = 1000
w[1], w[2] = case(70, thing(PISTOL, 1, 4, 10)), case(70, thing(PISTOL, 1, 4, 10))
w.C.arsenal(w[2])
check(#w[2].items == 5 and w[2].hand == RIFLE and w[2].mounted == 1, "test build: a rifle in hand with its scope on, a shotgun and a submachine gun")
check(w.said("rifle in the case, ammunition 9 of 9") and w.said("the scope is on the rifle: true") and not w.said("ERROR") and not w.said("room made"), "and the report says so")
local copy = thing(RIFLE, w[2].items[2].m[0x18])
check(w.full(w[2].items[2]) and w.full(copy) and w.full(w[2].items[1]) and not w.full(w[1].items[1]) and not w.full(thing(RIFLE)), "they never run out, not even the copies the game makes of them; those of player 1 do")
w.now = 4000 w.C.n = 1119 w.C.arsenal_watch() check(w.asked == 0, "it takes a moment to have it in hand") w.C.n = 1120 w.C.arsenal_watch() w.C.arsenal_watch()
check(w.asked == 1, "if it does not, it is asked for once more")
w.C.arsenal(w[2]) check(#w[2].items == 5 and w[2].mounted == 1 and w[2].hand == RIFLE, "it comes in again: nothing twice, and the scope stays on")
w.now = 4400 w.C.n = w.C.n + 200 w.C.arsenal_watch() check(w.asked == 1, "with the rifle in hand there is nothing to ask")
w = world(true) w[1], w[2] = case(70), case(40, thing(PISTOL, 1, 4, 10), thing(ROUNDS), thing(ROUNDS), thing(ROUNDS), thing(ROUNDS), thing(ROUNDS), thing(ROUNDS), thing(ROUNDS), thing(ROUNDS))
w.C.arsenal(w[2]) check(w.said("room made, kinds of item taken out: 1") and w[2].hand == RIFLE and w.said("the scope is on the rifle: true") and w.said("shotgun did NOT fit") and w.said("submachine gun in the case"), "with little room, spare rounds go out and what fits goes in")
w = world(true) w[1], w[2] = case(70), case(27, thing(PISTOL, 1, 4, 10), thing(KNIFE)) w.C.arsenal(w[2])
check(w.said("rifle in the case") and w.said("the scope did NOT fit") and w[2].hand == RIFLE and not w.said("ERROR"), "a scope without a place is said, and the rifle is there without it")
w = world(true) w[1], w[2] = case(70), case(23, thing(PISTOL, 1, 4, 10)) w.C.arsenal(w[2]) w.now = 4100 w.C.n = 500 w.C.arsenal_watch()
check(w.said("rifle did NOT fit") and not w.said("the scope") and w[2].hand == SHOTGUN and w.asked == 0, "without a place for the rifle, the shotgun is the one in hand")
print("RESULT: ammunition that never runs out is only of who it was given to (" .. n .. ")")
