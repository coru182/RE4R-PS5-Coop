-- The case of player 2 on its own, with a made-up inventory: what the buttons do and what is drawn.
-- With SHAPES=folder each screen is written there as a list of shapes.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal bag = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local OUT, clock, shapes = os.getenv("SHAPES"), 0, {}
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
---- a small game
local mem, logs, heard, made = {}, {}, {}, {}
local O = {}
O.__index = O
local at = 0x1000
local function obj(calls, t) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, f = {}, t = t, calls = calls or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_byte = O.read_qword, O.read_qword
function O:write_qword(i, v) self.m[i] = v end
O.write_dword, O.write_byte, O.write_float = O.write_qword, O.write_qword, O.write_qword
function O:set_field(k, v) self.f[k] = v end
function O:get_field(k) return self.f[k] end
function O:get_elements() return self.calls.get_elements(self) end
function O:add_ref() return self end
function O:call(n, ...)
    local f = self.calls[n:match("^%.?[%w_]+")]
    if f == nil then error("not in the made-up game: " .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
local function array(t) return obj { get_elements = function() return t end } end      -- the game has no get_Count for it
local function list(t, step)                    -- of objects, or of identifiers
    local l, a = obj { get_Count = #t, get_Item = function(_, i) return t[i + 1] end, get_elements = function() return t end }, obj()
    l.m[0x10], l.m[0x18], a.m[0x1C], l.all = a.a, #t, #t, t
    for i, x in ipairs(t) do if step then a.m[0x10 + i * 16], a.m[0x18 + i * 16] = x[1], x[2] else a.m[0x18 + i * 8] = x.a end end
    return l
end
local GUN, KNIFE, AMMO, HERB, POWDER, GRENADE, PART, MELEE = 5, 8, 1, 2, 4, 7, 3, 6
local KINDS = { [1] = GUN, [2] = MELEE, [3] = AMMO, [4] = HERB, [5] = POWDER, [6] = POWDER, [7] = GRENADE, [8] = GUN, [9] = PART, [10] = HERB, [11] = HERB, [12] = HERB }
local NAMES = { "SG-09 R", "Combat Knife", "Handgun Ammo", "Green Herb", "Gunpowder", "Resources (S)", "Hand Grenade", "W-870", "Red Dot Sight", "Red Herb", "Mixed Herb", "Yellow Herb" }
local EATS = { [1] = 3, [8] = 13 }              -- the ammunition of each gun; nobody has that of the second one
local ROWS, COLS = 7, 10
local slots, body, case = {}, nil, nil
local function cover(s, r, c, turned)
    local w, h = s.w, s.h
    if turned then w, h = h, w end
    return r, c, w, h
end
local function place(s, r, c)
    local _, _, w, h = cover(s, r, c, s.m[0x28] == 1)
    local cells, n = obj(), 0
    for i = 0, h - 1 do for k = 0, w - 1 do cells.m[0x20 + n * 8], cells.m[0x24 + n * 8] = r + i, c + k n = n + 1 end end
    cells.m[0x1C] = n                           -- an array, not a list
    s.m[0x20] = cells.a
    s.r, s.c = r, c
end
local serial = 100
local function item(id, n, w, h, r, c, more)
    serial = serial + 1
    local it = obj { get_ItemId = function(o) return o.id end, get_CurrentItemCount = function(o) return o.n end, get_StackMax = more and more.most or 1, setItemCount = function(o, k) o.n = k end,
        get_HasUseResult = id == 4, get_CurrentAmmoCount = function(o) return o.ammo end, get_CurrentAmmoMax = 9, get_CurrentAmmo = EATS[id] or 0, getReloadableCount = function(o) return 9 - o.ammo end,
        addAmmoCount = function(o, k, chamber) assert(chamber == false and KINDS[o.id] == GUN and k > 0 and o.ammo + k <= 9) o.ammo = o.ammo + k end, get_CurrentDurabilityProportion = 0.6 }
    it.ammo = more and more.ammo or 8
    it.id, it.n, it.m[0x18], it.m[0x20], it.m[0x28] = id, n, serial, serial * 7, id
    local s = obj()
    s.w, s.h, s.it, s.m[0x10], s.m[0x30] = w, h, it, it.a, 0
    place(s, r, c)
    slots[#slots + 1] = s
    return s
end
local function drop(s) for i, x in ipairs(slots) do if x == s then table.remove(slots, i) end end end
local function by(a, b) if type(a) == "table" then a, b = a.m[0], a.m[8] end for _, s in ipairs(slots) do if s.it.m[0x18] == a and s.it.m[0x20] == b then return s end end end
local function sum(id) local n = 0 for _, s in ipairs(slots) do if s.it.id == id then n = n + s.it.n end end return n end
local function less(id, n) for i = #slots, 1, -1 do local s = slots[i] if s.it.id == id and n > 0 then local k = math.min(n, s.it.n) s.it.n, n = s.it.n - k, n - k if s.it.n == 0 then drop(s) end end end end
local function whole()                          -- everything inside and nothing over anything else
    local seen = {}
    for _, s in ipairs(slots) do
        local cells = mem[s.m[0x20]]
        for i = 0, cells.m[0x1C] - 1 do
            local r, c = cells.m[0x20 + i * 8], cells.m[0x24 + i * 8]
            if r < 0 or c < 0 or r >= ROWS or c >= COLS or seen[r * 100 + c] then return false end
            seen[r * 100 + c] = true
        end
    end
    return true
end
local function guid_of(s) local g = obj() if s then g.m[0], g.m[8] = s.it.m[0x18], s.it.m[0x20] end return g end
local MIX = { ["4 10"] = 11, ["10 4"] = 11 }
local applied, active, pad, on_part, menus, broken = {}, nil, {}, {}, 0, {}
local function shortcut(way, k) return pad[way * 10 + k] end
local infos = {}
for way = 0, 3 do for k = 0, 2, 2 do local i = obj() i.m[0x20], i.m[0x24], i.m[0x28], i.m[0x2C] = 0, k, way, 0xFFFFFFFF infos[way * 10 + k] = i end end
local counted, told_load, woken = 0, {}, 0      -- what the game does when a gun is reloaded
body = obj { updateReloadInfos = function() counted = counted + 1 end, get_CurrRowSize = ROWS, get_CurrColumnSize = COLS, getItemList = function() error('copies') end,
    move = function(_, g, kind, i, dir) local s = by(g) s.m[0x28] = dir place(s, i.m[0], i.m[4]) return true end,
    remove = function(_, g) local s = by(g) if s.it.m[0x18] == body.hand.m[0x10] then body.hand.m[0x10], body.hand.m[0x18] = 0, 0 end drop(s) return true end,
    reduce = function(_, g, n) local s = by(g) s.it.n = s.it.n - n if s.it.n <= 0 then drop(s) end return true end,
    unequip = function(_, g, b) assert(b == false) if by(g).it.m[0x18] == body.hand.m[0x10] then body.hand.m[0x10], body.hand.m[0x18] = 0, 0 end return true end,
    getEquippablePartsIDList = function(_, g) local out = {} for _, s in ipairs(slots) do if s.it.id == 9 and by(g).it.id == 1 then out[#out + 1] = { s.it.m[0x18], s.it.m[0x20] } end end return list(out, 16) end,
    getPartsEquippableIDList = function(_, g) local out = {} for _, s in ipairs(slots) do if s.it.id == 1 then out[#out + 1] = { s.it.m[0x18], s.it.m[0x20] } end end return list(out, 16) end }
body.hand, body.next = obj(), obj()
local function step_of(o)                       -- one change, as the game does them
    local s, kind = by(o.m[0x10], o.m[0x18]), o.t:match("_(%a+)$")
    applied[#applied + 1] = kind
    if kind == "Move" then s.m[0x28] = o.m[0x2C] place(s, o.m[0x24], o.m[0x28])
    elseif kind == "ChangeCount" then s.it.n = o.m[0x20] if s.it.n <= 0 then drop(s) end
    elseif kind == "Combine" then
        local to = by(o.m[0x20], o.m[0x28])
        local id = MIX[s.it.id .. " " .. to.it.id]
        if not id then return false end
        drop(s) to.it.id = id
    elseif kind == "Craft" then
        for _, m in ipairs(o.recipe.need) do less(m[1], m[2]) end
        for r = 0, ROWS - 1 do for c = 0, COLS - 2 do
            local n = item(o.recipe.gives, o.recipe.n, 2, 1, r, c, { most = 50 })
            if whole() then return true end
            drop(n)
        end end
        return false
    end
    return true
end
local function picture() local t = {} for i, s in ipairs(slots) do t[i] = { s = s, r = s.r, c = s.c, d = s.m[0x28], n = s.it.n, id = s.it.id } end return t end
local function restore(t) for i = #slots, 1, -1 do slots[i] = nil end for i, x in ipairs(t) do slots[i] = x.s x.s.m[0x28] = x.d x.s.it.n, x.s.it.id = x.n, x.id place(x.s, x.r, x.c) end end
case = obj { onReloadWeapon = function(_, g, a) assert(KINDS[g.id] == GUN and a.t == "chainsaw.Item") told_load[#told_load + 1] = string.format("%d %d %d", g.id, a.ids[1], a.ids[2]) end, equip = function(_, g) body.hand.m[0x10], body.hand.m[0x18] = g.m[0], g.m[8] end, getItemCountSum = function(_, id) return sum(id) end, reduce = function(_, id, n) if type(id) == "table" then assert(n > 0 and n < by(id).it.n, "all of them are taken out, not reduced to nothing") return body:call("reduce", id, n) end less(id, n) end, sort = function() case.sorted = true end,
    getCraftResultCount = function(_, r) return r.out end, getOwnerContextID = function() return obj() end,
    applyOperations = function(_, l, really)
        assert(really == true)
        if broken.apply then error("the game raised an exception") end
        local was = picture()
        for _, o in ipairs(l.list) do if not step_of(o) then restore(was) return false end end
        if not whole() then restore(was) return false end
        return true
    end,
    getShortcutInfos = function() local t = {} for _, i in pairs(infos) do t[#t + 1] = i end return list(t) end,
    getShortcutInfo = function(_, e, k, way) assert(e == 0) return infos[way * 10 + k] end,
    getRegisteredShortcutDirection = function(_, g) for _, i in pairs(infos) do if i.m[0x10] == g.m[0] then return i.m[0x28] end end return -1 end,
    getRegisteredShortcutType = function(_, g) for _, i in pairs(infos) do if i.m[0x10] == g.m[0] then return i.m[0x24] end end return -1 end,
    regist = function(_, g, e, k, way)
        for _, i in pairs(infos) do if i.m[0x10] == g.m[0] then i.m[0x10], i.m[0x18], i.m[0x2C] = 0, 0, 0xFFFFFFFF end end
        local i = infos[way * 10 + k] i.m[0x10], i.m[0x18], i.m[0x2C], i.m[0x30] = g.m[0], g.m[8], by(g).it.id, 1
    end,
    unregist = function(_, e, k, way) local i = infos[way * 10 + k] i.m[0x10], i.m[0x18], i.m[0x2C] = 0, 0, 0xFFFFFFFF end,
    changeActiveShortcutDirection = function(_, e, k, way) active = { e, k, way } return true end,
    getPartsEquippedID = function(_, g) return guid_of(on_part[by(g)]) end,
    equipParts = function(_, part, gun)         -- as the game: a part first and the gun after it, or nothing is done
        if KINDS[by(part).it.id] ~= 3 or KINDS[by(gun).it.id] ~= 5 then return false end
        assert(not on_part[by(part)]) on_part[by(part)] = by(gun) return true
    end,
    unequipParts = function(_, part) on_part[by(part)] = nil end }
local function recipe(gives, n, time, need)
    local all = {}
    for i, m in ipairs(need) do all[i] = obj { get_ItemID = m[1], get_RequiredNum = m[2] } end
    local r = obj { get_RequiredItems = function() return array(all) end, get_CraftTime = time }
    r.gives, r.n, r.need, r.out = gives, n, need, obj()
    r.out.m[0x10], r.out.m[0x14] = gives, n
    return r
end
local known, secret = recipe(3, 10, 0.5, { { 5, 10 }, { 6, 1 } }), recipe(7, 1, 0.5, { { 5, 10 } })
local hp = obj { get_CurrentHitPoint = function(o) return o.v end, get_DefaultHitPoint = function(o) return o.full end, set_DefaultHitPoint = function(o, v) o.full = v end }
local hp1 = obj { get_DefaultHitPoint = function(o) return o.full end }
hp.v, hp.full, hp1.full = 700, 1200, 1200
local asked, guns, bare, hand = 0, 0, 0, 4001
local quick = true                              -- the first way is enough
local function slot_weapon() local s = by(body.hand.m[0x10], body.hand.m[0x18]) return s and 4000 + s.it.id or 5600 end
---- the options, by the same rules as the game
local uses = {}
local function menu_for(a)
    menus = menus + 1
    if broken.menu then error("the game raised an exception") end
    local s = a.f.InventoryController == case and a.f.UniqueInventoryController == "keys" and by(a.f.Item.m[0x18], a.f.Item.m[0x20])
    assert(s and s.r == a.m[0x24] and s.c == a.m[0x28], "the options are asked for the wrong cell")
    local k, out = KINDS[s.it.id], {}
    if k == GUN or k == MELEE then out[s.it.m[0x18] == body.hand.m[0x10] and 2 or 1] = true out[8], out[6], out[10] = true, true, true if s.it.id == 1 then out[3] = sum(9) > 0 end
    elseif k == HERB then out[0], out[8], out[10] = hp.v < hp.full or s.it.id == 12, true, true
    elseif k == POWDER then out[7], out[8], out[10] = true, true, true
    elseif k == AMMO then out[8], out[10] = true, true
    elseif k == PART then out[3], out[8], out[10] = true, true, true
    elseif k == GRENADE then out[1], out[8], out[10] = true, true, true end
    out[13] = true                              -- one that has no place here
    return obj { ContainsKey = function(_, i) return out[i] ~= nil end, get_Item = function(_, i) return out[i] end }
end
local RANK = { [0] = 1, [1] = 2, [2] = 3, [7] = 4, [3] = 5, [6] = 6, [8] = 7, [10] = 8 }
local hums = ""
local sounds = obj { trigger = function(_, id) heard[#heard + 1] = id if id == 0x7f2dbc18 then hums = hums .. "on " end end, stopTriggered = function(_, id, n) assert(id == 0x7f2dbc18 and n == 0) hums = hums .. "off " end }
local gui_sounds = obj() gui_sounds.m[0x18] = sounds.a
local SINGLES = { ["chainsaw.InventoryManager"] = obj { getItemCommandMenu = function(_, a) return menu_for(a) end, getCommandMenuPriority = function(_, k) return RANK[k] end },
    ["chainsaw.ItemManager"] = obj { get_ItemDefinitionManager = function() return obj { existsCombineDefinition = function(_, k) return MIX[k.ids[1] .. " " .. k.ids[2]] ~= nil end } end },
    ["chainsaw.CraftManager"] = obj { getCraftableRecipeList = function(_, id) return list { known, secret } end }, ["chainsaw.GuiSoundManager"] = gui_sounds }
local function instance(t)
    local o
    o = obj({ [".ctor"] = function(_, a, b, c, d, e)
        if t:find("CraftMenuDrawInfo") then
            if broken.recipes then error("the game raised an exception") end
            assert(d == case and e == "keys")
            o.m[0x30] = list((c == 5 or c == 6) and (broken.more and { known, secret } or { known }) or {}).a
        elseif t:find("_Craft$") then assert(b == case and mem[c.m[0x10]] and d == nil) o.recipe = a
        elseif t:find("ItemCombineKey") or t == "chainsaw.Item" then o.ids = { a, b } end
    end, Add = function(_, x, y)
        if y ~= nil then o.options = o.options or {} o.options[x] = y else o.list[#o.list + 1] = x end       -- a dictionary, or a list
    end, ContainsKey = function(_, x) return o.options ~= nil and o.options[x] ~= nil end }, t)
    o.list, made[#made + 1] = {}, t
    return o
end
---- what the block takes from the rest of the script
local watched = 0
local file = {}                                -- what is kept from one session to the next
local boards = {}                              -- what is written on the half of a player
local env = setmetatable({ json = { load_file = function(n) return file[n] end, dump_file = function(n, v) file[n] = v end }, min = math.min, max = math.max, abs = math.abs, floor = math.floor, IN_HAND = "hand", NEXT_EQUIP = "next", APPLY = 0x28, EQUIP = 0, feel = {},
    C = { tr = function(en) return en end, slots = function() return { table.unpack(slots) } end, n = 0, armed = true, play = true, two = { hp = hp }, pad = obj { get_Button = 0 },
        twin = { got = function() return true end, with = function(what, f) watched = watched + 1 f() end },
        pane = { list = {}, curtain = function() end, clear = function() end, can = function() return true end, up = function() return false end, show = function() return false end },
        model = { data = {}, ready = function() return false end, soon = function() return false end, faces = {} },
        board = { say = function(t, _, who) boards[#boards + 1] = t.en .. " " .. who end },
        p1 = obj { get_HitPoint = function() return hp1 end, get_HeadUpdater = function() return obj { get_UniqueInventoryController = "keys", addMaxHitPoint = function(_, n) hp1.full = hp1.full + n end } end },
        p2 = obj { get_HeadUpdater = function() return obj { requestEquipInventory = function() asked = asked + 1 if quick then hand = slot_weapon() end end, requestWeaponEquip = function() guns, hand = guns + 1, slot_weapon() end,
            get_Equipment = function() return obj { updateGunAmmo = function() woken = woken + 1 end, get_EquipWeaponID = function() return hand end, requestEquipBareHand = function(_, a, b) assert(a == false and b == false) bare, hand = bare + 1, 5600 end } end } end } },
    ring = { field = function(o, ...) for _, n in ipairs { ... } do o = o and o:get_field(n) end return o end },
    cam = { on = true }, contents = function() return body end, entry = function(b, l, i) return i == 0 and b[l] or nil end,
    node = function(o, i) return mem[o:read_qword(i)] end, single = function(n) return SINGLES[n] end,
    loot = { case = function() return case end, name = function() return "Item" end, note = function() end, KIND = { call = function(_, _, id) return KINDS[id] end },
        worth = function(it) return (it.id == 4 or it.id == 11 or it.id == 12) and 400 or 0, it.id == 12 and 200 or false end, eat = function(id, g, which) uses[#uses + 1] = which.m[0] by(which).it.n = 0 drop(by(which)) hp.v = hp.v + g end,
        give = function(_, id, n) for r = 0, ROWS - 1 do for c = 0, COLS - 2 do local s = item(id, n, 2, 1, r, c, { most = 50 }) if whole() then return 0 end drop(s) end end return n end },
    log = { info = function(s) logs[#logs + 1] = s if s:find("ERROR") then print(s) os.exit(1) end end }, try = function(w, f, ...) return f(...) end,
    os = { clock = function() return clock end }, ValueType = { new = function() return obj() end },
    sdk = { create_instance = instance, find_type_definition = function(t) return { get_method = function(_, m) return { call = function(_, _, a, b)
        if m:find("getWeaponID") then return 4000 + a end
        if m:find("generateItem") then local o = obj() o.id = a return o end
        if m:find("getMessage") then assert(t == "chainsaw.MessageManager" and b == false) return a.m[0] == 77 and a.m[8] == 78 and "Gone for good.\n\nSure?" or "" end
        if m:find("NameMsg") then return a elseif m:find("CaptionMsg") then return -a elseif m:find("getMsgId") then return 1000 + a end
        if t == "via.gui.message" then
            if a >= 1000 then return ({ [0] = "Use", "Equip", "Unequip", "Attach Parts", [6] = "Set <b>Shortcut</b>", [7] = "Craft", [8] = "Examine", [10] = "Discard" })[a - 1000] end
            return a > 0 and NAMES[a] or "A custom handgun made for Leon. While keeping the basic design of the MUP, its <COLOR>parts</COLOR> were carefully chosen and machined to improve performance."
        end
    end } end } end },
    __draw = { like = { g = {} } } }, { __index = _G })
local size, sizes = 16, {}
local WIDE = 0.55
env.imgui = { push_font_size = function(n) sizes[#sizes + 1] = size size = n end, pop_font_size = function() size = table.remove(sizes) end, calc_text_size = function(s) return { x = #s * size * WIDE } end }
local function shape(...) shapes[#shapes + 1] = table.concat({ ... }, "\t") end
env.draw = { filled_rect = function(x, y, w, h, c) shape("r", x, y, w, h, c) end, outline_rect = function(x, y, w, h, c) shape("o", x, y, w, h, c) end, filled_circle = function(x, y, r, c) shape("c", x, y, r, c) end,
    outline_circle = function(x, y, r, c) shape("O", x, y, r, c) end, text = function(s, x, y, c) shape("t", x, y, size, c, s) end, picture = function(k, x, y, w, h, c, id) shape("p", x, y, w, h, c, id) end }
env.draw.filled_quad = function(x1, y1, x2, y2, x3, y3, x4, y4, c) shape("q", x1, y1, x2, y2, x3, y3, x4, y4, c) end
env.plate = function(x, y) shape("O", x, y, 11.8, 0xFFD8D8D8) end
env.cross = function(x, y) shape("t", x - 5, y - 9, 18, 0xFFFFFFFF, "x") end
env.centered = function(s, x, y) shape("t", x - #s * size * WIDE / 2, y, size, 0xFFFFFFFF, s) end
do                                              -- raising the limit of both is done elsewhere in the script
    local i = src:find("function loot.raise(more)", 1, true)
    if i then assert(load(src:sub(i, src:find("\nend\n", i, true) + 4), "raise", "t", env))() end
end
assert(load(block, "case", "t", env))()
local bag = env.C.bag
local gun = item(1, 1, 3, 2, 0, 0)
item(2, 1, 4, 1, 2, 0) item(3, 6, 2, 1, 0, 4, { most = 50 }) item(3, 20, 2, 1, 1, 4, { most = 50 }) item(4, 1, 1, 2, 0, 7) item(5, 30, 1, 1, 4, 4, { most = 50 }) item(6, 2, 1, 1, 4, 5, { most = 10 })
local shotgun = item(8, 1, 3, 2, 5, 6)
body.hand.m[0x10], body.hand.m[0x18] = gun.it.m[0x18], gun.it.m[0x20]
local UP, DOWN, LEFT, RIGHT, X, SQ, O_, R1, L3 = 1, 2, 4, 8, 32, 64, 128, 1024, 4096
local function press(...) for _, k in ipairs { ... } do clock = clock + 1 env.C.n = env.C.n + 1 bag.input(k, k, 0, 0, 0, 0) bag.input(0, 0, 0, 0, 0, 0) bag.step() end end
local function keep(k, t) clock = clock + 1 bag.input(k, k, 0, 0, 0, 0) for _ = 1, 20 do clock = clock + t / 20 env.C.n = env.C.n + 1 bag.input(k, 0, 0, 0, 0, 0) bag.step() end bag.input(0, 0, 0, 0, 0, 0) end
local function wait(n) for _ = 1, n or 200 do env.C.n = env.C.n + 1 bag.step() end end
local function on(r, c) bag.r, bag.c = r, c end
local function names() local s = {} for i, o in ipairs(bag.menu or {}) do s[i] = (o[3] and "" or "-") .. o[1] end return table.concat(s, ", ") end
local function pick(what)                       -- opens the options of what is under the cursor and takes that one
    press(X)
    for i, o in ipairs(bag.menu) do if o[1] == what then bag.menu.i = i press(X) return end end
    check(false, "there is no " .. what .. " in " .. names())
end
local function show(name)
    shapes = {}
    bag.draw()
    assert(#sizes == 0, "a size of letter was left behind")
    if OUT then local f = io.open(OUT .. "/" .. name .. ".txt", "w") f:write(table.concat(shapes, "\n")) f:close() end
    return #shapes
end
local function written(s) for _, l in ipairs(shapes) do if l:sub(1, 2) == "t\t" and l:find(s, 1, true) then return true end end return false end
bag.open()
check(#boards == 1 and boards[1]:find("^As soon as player 1 opens their case") and boards[1]:find(" 2$"), "with a case that has no models yet, it says once on its half how to get them")
bag.close("again") bag.open()
check(#boards == 1, "and not again")
bag.close("again") bag.explained, env.C.model.data.case = nil, {} bag.open()
check(#boards == 1, "with its models there is nothing to say")
env.C.model.data.case = nil
check(bag.on and bag.mute and #bag.list == 8, "opens with everything in it, and keeps the buttons from the game")
check(show("01_open") > 40 and written("SG-09 R") and written("Auto-sort"), "something is drawn")
---- everything has its options, those of the game
press(X) check(names() == "Unequip, -Attach Parts, Set Shortcut, Examine, Discard", "the gun in hand has its options, in the order and with the words of the game: " .. names())
show("02_menu_gun") check(written("Set Shortcut") and written("Unequip"), "and they are drawn")
press(O_) check(not bag.menu and bag.on, "and closed again")
for _, e in ipairs(bag.list) do on(e.r, e.c) press(X) check(bag.menu and #bag.menu >= 2 and not (bag.hint or ""):find("Nothing"), "options of " .. NAMES[e.id] .. ": " .. names()) press(O_) end
broken.menu = true
on(0, 0) press(X) check(names():find("Unequip") and names():find("Discard"), "the same if the game does not answer: " .. names()) press(O_)
for _, e in ipairs(bag.list) do on(e.r, e.c) press(X) check(bag.menu and #bag.menu >= 2, "options by our rules of " .. NAMES[e.id] .. ": " .. names()) press(O_) end
broken.menu = nil
---- in and out of the hand
on(0, 0) pick "Unequip" check(body.hand.m[0x10] == 0 and active[3] == 4 and env.C.bare, "out of its slot, and the D-pad in the middle") wait() check(hand == 5600 and asked == 1 and bare == 0 and not bag.hand, "and out of the hand")
bag.read() press(X) check(names():find("^Equip"), "now it can be equipped") press(O_)
quick = false hand = 4001 pick "Equip" check(active[3] == 4, "it has no place in the D-pad") hand = 5600 wait() check(guns == 1 and hand == 4001 and not env.C.bare, "back in the hand, asking again if it has to")
pick "Unequip" wait() check(bare == 1 and hand == 5600, "bare hands, asked for in another way if it has to") quick = true
on(5, 6) pick "Equip" wait() check(hand == 4008 and body.hand.m[0x10] == shotgun.it.m[0x18], "the other gun")
hand = 5600 bag.read() press(X) check(names():find("Equip") == 1 and names():find("Unequip"), "its slot has it but the hand does not: both can be chosen") press(O_) pick "Equip" wait() check(hand == 4008, "and it comes")
---- the D-pad
on(0, 0) pick "Set Shortcut" check(bag.wheel and bag.wheel.way == 3 and bag.wheel.k == 0, "the places of the D-pad") show("03_wheel") check(written("Choose"), "drawn")
press(RIGHT) check(bag.wheel.way == 1 and bag.wheel.k == 0, "to the right") press(RIGHT) check(bag.wheel.k == 2, "again: the second one") press(X)
check(not bag.wheel and infos[12].m[0x10] == gun.it.m[0x18] and infos[12].m[0x2C] == 1, "it stays there")
pick "Equip" check(active[2] == 2 and active[3] == 1, "equipped from the case, the D-pad follows") wait()
pick "Set Shortcut" check(bag.wheel.way == 1 and bag.wheel.k == 2, "it starts where it is") show("04_wheel_set") press(SQ) check(infos[12].m[0x10] == 0, "cleared") press(O_) check(not bag.wheel and bag.menu and bag.menu[bag.menu.i][1] == "Set Shortcut", "back to its options") press(O_)
---- making things
press(DOWN) check(bag.r == 2, "down goes past the gun")
on(4, 4) pick "Craft" check(bag.recipes and #bag.recipes == 1 and bag.recipes[1].ok and bag.recipes[1].id == 3, "only what player 1 has learned") show("05_craft") check(written("Handgun Ammo") and written("30/10"), "with what it takes")
press(X) check(sum(3) == 26, "a short press does nothing: it has to be held") hums = "" keep(X, 0.6)
check(sum(3) == 36 and sum(5) == 20 and sum(6) == 1 and not bag.recipes and not bag.menu, "held: takes the materials and gives the result") bag.step() check(hums == "on off ", "with the sound of the game, which stops: " .. hums)
check(bag.under() and bag.under().id == 3 and bag.under().n == 10, "and the cursor is on what was made") show("06_crafted") check(written("Handgun Ammo +10"), "and says so")
on(4, 4) pick "Craft" hums = "" clock = clock + 1 bag.input(X, X, 0, 0, 0, 0) clock = clock + 0.2 bag.input(X, 0, 0, 0, 0, 0) check(hums == "on " and bag.recipes.since, "(half way)") bag.input(0, 0, 0, 0, 0, 0) check(hums == "on off " and sum(3) == 36, "let go too early: nothing is made, and it is quiet")
clock = clock + 1 bag.input(X, X, 0, 0, 0, 0) local was = hp.v hp.v = was - 1 bag.step() check(not bag.on, "(a wound while it is held)") bag.step() check(hums == "on off on off ", "quiet too if the case closes: " .. hums) hp.v = was bag.input(0, 0, 0, 0, 0, 0) env.C.n = env.C.n + 99 bag.step() bag.open()
on(4, 4) pick "Craft" keep(X, 0.6) check(sum(3) == 46 and sum(5) == 10 and sum(6) == 0, "again") on(4, 4) pick "Craft" check(not bag.recipes[1].ok, "until something is missing") hums = "" keep(X, 0.6) check(sum(3) == 46 and bag.hint == "Something is missing" and bag.recipes and hums == "", "and then it says so") press(O_) check(bag.menu ~= nil, "back") press(O_)
item(6, 3, 1, 1, 4, 5, { most = 10 }) broken.recipes = true bag.read() on(4, 4) pick "Craft" check(#bag.recipes == 2 and not bag.recipes.info, "all of them if the game does not list them") press(O_, O_) broken.recipes = nil
broken.apply = true pick "Craft" check(bag.recipes.info and bag.recipes[1].k == 0, "(those of the game again)") keep(X, 0.6) check(sum(3) == 56 and sum(5) == 0 and not bag.recipes, "by hand if the game does not do it") broken.apply = nil
---- moving, joining and changing places
restore({}) local a, b, c = item(3, 40, 2, 1, 0, 0, { most = 50 }), item(3, 20, 2, 1, 1, 0, { most = 50 }), item(1, 1, 3, 2, 3, 0)
local d, g, r, y = item(8, 1, 3, 2, 3, 5), item(4, 1, 1, 2, 0, 6), item(10, 1, 1, 2, 0, 8), item(12, 1, 1, 2, 5, 9)
bag.read() applied = {}
on(3, 0) press(SQ) check(bag.move, "picked up") press(RIGHT) show("07_move") press(O_) check(not bag.move and c.r == 3 and c.c == 0 and #applied == 0, "and left as it was")
on(3, 0) press(SQ, X) check(not bag.move and #applied == 0, "put back in the same place")
on(3, 0) press(SQ, R1) check(bag.move.w == 2 and bag.move.h == 3, "turned") press(RIGHT, RIGHT, X) check(not bag.move and c.m[0x28] == 1 and c.r == 3 and c.c == 2 and table.concat(applied, " ") == "Move", "and it goes where it fits")
applied = {} on(1, 0) press(SQ) press(UP) check(bag.fits(), "over the same thing") press(X) check(a.it.n == 40 and b.it.n == 20 and bag.move and bag.move.e.n == 10 and #applied == 0, "the pile is full: the rest is still in the hand, and nothing has been told to the game")
bag.read() check(bag.list[1].n == 50, "but it is seen") press(O_) bag.read() check(bag.list[1].n == 40 and bag.list[2].n == 20, "and it can be undone")
on(1, 0) press(SQ, UP, X, DOWN, DOWN, X) check(a.it.n == 50 and b.it.n == 10 and b.r == 2 and b.c == 0, "or left somewhere else: " .. table.concat(applied, " "))
applied = {} less(3, 45) bag.read() check(sum(3) == 15, "(less)") on(0, 0) local left = #slots item(3, 5, 2, 1, 6, 0, { most = 50 }) bag.read() on(6, 0) press(SQ) on(bag.at[0] and 0 or 2, 0) press(X) check(#slots == left and sum(3) == 20 and table.concat(applied, " ") == "ChangeCount ChangeCount", "the same things make one pile")
applied = {} on(0, 6) press(SQ, RIGHT, RIGHT) check(bag.r == 0 and bag.c == 8 and bag.fits(), "a herb over another") press(X) check(not bag.move and r.it.id == 11 and not by(g.it.m[0x18], g.it.m[0x20]) and table.concat(applied, " ") == "Combine", "makes the mixed one, in its place")
applied = {} on(3, 2) press(SQ, RIGHT, RIGHT, RIGHT) check(bag.fits(), "a gun over another") press(X) check(bag.move and bag.move.key == d.it.m[0x18] .. " " .. d.it.m[0x20] and #applied == 0, "they change places: the other one is in the hand")
show("08_change") check(bag.at[305].id == 1 and bag.at[305].turned and #bag.list == #slots, "and the first one is seen where it was left")
bag.step() env.C.n = env.C.n + 10 - env.C.n % 10 bag.step() check(bag.at[305].id == 1 and bag.move, "also when it is read again")
press(O_) check(not bag.move and bag.at[302].id == 1 and bag.at[305].id == 8, "undone, both are where they were")
on(3, 2) press(SQ, RIGHT, RIGHT, RIGHT, X, LEFT, LEFT, LEFT, LEFT, X) check(not bag.move and c.c == 5 and c.r == 3 and d.c == 1 and d.r == 3 and table.concat(applied, " ") == "Move Move", "and the other one goes where the first was: " .. c.c .. " " .. d.c)
applied = {} on(3, 1) press(SQ, RIGHT, RIGHT, X) check(bag.move and bag.move.e.id == 1, "again") hp.v = 100 bag.step() check(not bag.on and c.c == 5 and d.c == 1 and #applied == 0, "a wound closes it, and nothing is lost") env.C.n = env.C.n + 9 bag.step() bag.open()
on(3, 1) press(SQ) press(LEFT, UP, UP, UP) check(bag.r == 0 and bag.c == 0 and not bag.move.e.none, "to the corner") item(5, 1, 1, 1, 0, 1) bag.read() check(not bag.fits() or #slots > 0, "over two things") press(X) check(bag.move and bag.hint == "It does not fit" and #applied == 0, "it does not go over two") press(O_)
drop(slots[#slots]) bag.read()
---- ammunition over its gun, and parts over theirs
do
    local kept = {} for i, s in ipairs(slots) do kept[i] = s end
    local keep_hand, keep_slot = hand, { body.hand.m[0x10], body.hand.m[0x18] }
    restore({})
    local pistol, box, rifle, sight = item(1, 1, 3, 2, 0, 0, { ammo = 2 }), item(3, 4, 2, 1, 0, 4, { most = 50 }), item(8, 1, 6, 1, 3, 0, { ammo = 1 }), item(9, 1, 1, 1, 0, 7)
    hand, body.hand.m[0x10], body.hand.m[0x18] = 4001, pistol.it.m[0x18], pistol.it.m[0x20]
    bag.read() applied = {}
    on(0, 4) press(SQ, LEFT, LEFT, LEFT, LEFT) check(bag.r == 0 and bag.c == 0 and bag.fits(), "ammunition over its gun")
    press(X) check(pistol.it.ammo == 6 and not by(box.it.m[0x18], box.it.m[0x20]) and not bag.move and not bag.plan, "goes in, and nothing is left of the box")
    check(table.concat(applied, " ") == "ChangeCount" and counted == 1 and told_load[1] == "1 3 4" and woken == 1, "told to the game as when it is reloaded: " .. table.concat(told_load, ", "))
    check(bag.hint == "SG-09 R  6 / 9" and bag.list[1].ammo == 6, "and to its player: " .. bag.hint)
    box = item(3, 20, 2, 1, 0, 4, { most = 50 }) bag.read() on(0, 4) press(SQ, LEFT, LEFT, LEFT, LEFT, X)
    check(pistol.it.ammo == 9 and box.it.n == 17 and box.r == 0 and box.c == 4 and not bag.move, "only what fits: the rest is left where it was")
    applied = {} press(SQ) on(0, 4) press(O_) on(0, 4) press(SQ, LEFT, LEFT, LEFT, LEFT) check(not bag.fits(), "with the gun full it does not go") press(X)
    check(bag.move and bag.hint == "It is fully loaded" and pistol.it.ammo == 9 and #applied == 0, "and it says why") press(O_) check(not bag.move and box.it.n == 17 and #applied == 0, "(put back)")
    on(0, 4) press(SQ) on(3, 0) check(bag.fits(), "over a gun that takes another kind") press(X) check(rifle.it.ammo == 1 and bag.move and bag.move.e.id == 8 and #applied == 0, "they only change places") press(O_)
    ---- with something else in its place already: the rest stays in the hand
    pistol.it.ammo = 3 on(0, 7) press(SQ) on(0, 4) press(X) check(bag.move and bag.move.e.id == 3 and #applied == 0, "(the box is in the hand, and its place is taken)")
    on(0, 0) press(X) check(bag.move and bag.move.e.n == 11 and pistol.it.ammo == 3 and bag.list[1].ammo == 9 and #applied == 0, "nothing is done yet, but it is seen")
    check(not bag.fits(), "(full)") on(5, 5) press(X) check(not bag.move and pistol.it.ammo == 9 and box.it.n == 11 and box.r == 5 and box.c == 5 and sight.c == 4 and table.concat(applied, " ") == "Move ChangeCount Move", "all at once when the hand is empty: " .. table.concat(applied, " "))
    pistol.it.ammo = 3 bag.read() applied = {} on(0, 4) press(SQ) on(5, 5) press(X) on(0, 0) press(X, O_) check(pistol.it.ammo == 3 and box.it.n == 11 and #applied == 0 and not bag.move, "or not at all")
    broken.apply = true on(5, 5) press(SQ) on(0, 0) press(X) check(pistol.it.ammo == 3 and box.it.n == 11 and bag.hint == "That cannot be done", "nor if the game does not take it") broken.apply = nil
    ---- a part
    on(0, 4) press(SQ) on(0, 0) press(X) check(on_part[sight] == pistol and not bag.move and sight.r == 0 and sight.c == 4 and #applied == 0, "a part over the gun it goes with: it is put on, and is left where it was")
    on(0, 4) press(SQ) on(0, 0) press(X) check(on_part[sight] == pistol and bag.move and bag.move.e.id == 1, "once it has it, they change places") press(O_)
    on(0, 4) press(SQ) on(3, 0) press(X) check(on_part[sight] == pistol and bag.move and bag.move.e.id == 8, "over one it does not go with, too") press(O_)
    on_part[sight] = nil
    hand, body.hand.m[0x10], body.hand.m[0x18] = keep_hand, keep_slot[1], keep_slot[2]
    for i = #slots, 1, -1 do slots[i] = nil end for i, s in ipairs(kept) do slots[i] = s end
    applied = {} bag.read()
end
---- healing
on(0, 8) hp.v = 700 press(X) check(names():find("^Use"), "a herb can be used") press(X) check(hp.v == 1100 and uses[1] == r.it.m[0x18], "that one, and it heals")
on(5, 9) bag.read() pick "Use" check(hp1.full == 1400 and hp.full == 1400 and hp.v == 1400, "the ones that raise the limit do it for both players")
local h2 = item(4, 1, 1, 2, 5, 9) bag.read() press(X) check(names():find("^%-Use") and bag.menu[bag.menu.i][1] == "Examine", "with all its health it is not offered: " .. names())
press(UP) check(bag.menu[bag.menu.i][1] == "Discard", "and it is passed over, up") press(DOWN) check(bag.menu[bag.menu.i][1] == "Examine", "and down") bag.menu.i = 1 press(X) check(bag.menu and bag.hint == "Health is full", "if it changes while it is chosen, it says why") press(O_)
---- parts of a gun
local sight = item(9, 1, 1, 1, 6, 4) bag.read() on(3, 5) pick "Attach Parts" check(bag.parts and #bag.parts == 1 and not bag.parts[1].on, "what goes with the gun") show("09_parts") check(written("Red Dot Sight") and written("Attach"), "drawn")
press(X) check(on_part[sight] == c and bag.parts[1].on and bag.parts.done, "put on") show("10_parts_on") press(X, O_) check(on_part[sight] == c and bag.parts, "it is seen for a moment, and the buttons do nothing") wait(31) check(not bag.parts and not bag.menu and bag.on, "and it closes, as in the original")
pick "Attach Parts" check(bag.parts[1].on, "(it has it)") press(X) check(not on_part[sight] and not bag.parts[1].on, "taken off") wait(31) pick "Attach Parts" press(X) wait(31)
on(6, 4) pick "Attach Parts" check(#bag.parts == 1 and bag.parts[1].o.id == 1 and bag.parts[1].on, "and from the part, the guns it goes with") press(O_, O_)
---- looking at something
on(3, 5) pick "Examine" check(bag.look and bag.look.e.id == 1, "examined") show("11_look") check(written("Rotate"), "drawn")
for _ = 1, 30 do clock = clock + 1 / 60 bag.input(0, 0, 0, 1, 1, 0.5) end check(bag.look.yaw > 1 and bag.look.pitch < -0.4 and bag.look.near > 1.3, "the sticks turn it and bring it closer") press(O_) check(not bag.look and bag.menu, "back to its options") press(O_)
---- throwing away
on(6, 4) pick "Discard" check(bag.ask, "it asks before throwing something away") show("12_ask") check(written("Yes") and written("No") and written("Discard item?") and bag.ask.i == 2, "with a yes and a no, and it starts from no")
local n = #slots press(O_) check(#slots == n and not bag.ask and bag.menu, "back is no") press(O_) pick "Discard" press(X) check(#slots == n and not bag.ask and bag.menu, "and so is the one it starts from") press(O_)
pick "Discard" local quiet = #heard press(DOWN) check(bag.ask.i == 2 and #heard == quiet, "down there is nothing more") press(UP) check(bag.ask.i == 1 and #heard == quiet + 1 and heard[#heard] == 0x60e8967b, "up is yes, and it sounds as in the original")
press(DOWN, UP) check(bag.ask.i == 1 and #slots == n, "nothing happens until it is confirmed") press(X) check(#slots == n - 1 and not bag.ask and not bag.menu, "yes is yes")
on(3, 5) pick "Equip" wait() bag.read() check(hand == 4001 and bag.at[305].held, "in hand") pick "Discard" press(UP, X) check(hand == 4001 and bag.hand and bag.hand.bare, "also what is in hand") wait() check(hand == 5600 and env.C.bare and not bag.at[305], "and then the hands are empty")
press(L3) check(case.sorted, "sorted by the game")
---- with the models and the interfaces of the game in place, only what those do not have is drawn
item(3, 9, 2, 1, 0, 3, { most = 50 }) bag.read()
local drawn, none, away, soon = false, false, nil, false       -- none: no thing has its model; away: only that one has none; soon: they are on their way
env.draw.line = function(...) shape("l", ...) end
env.C.model = { data = { case = {} }, soon = function() return false end, ready = function() return true end, spot = function(r, c) return 1130 + c * 62, 212 + r * 63 end, has = function(k) return not none and k ~= away end, coming = function(k) return not none and k ~= away or soon end,
    faces = { shown = function() return not drawn end } }
local function count(...) local n = 0 for _, l in ipairs(shapes) do for _, k in ipairs { ... } do if l:sub(1, #k) == k then n = n + 1 end end end return n end
local function numbers() local n = 0 for _, l in ipairs(shapes) do if l:match("^t\t.*\t%d+$") then n = n + 1 end end return n end
on(0, 3) show("13_original")
check(bag.under() and count("l", "p", "q", "c") == 0 and numbers() == 0, "with the interfaces of the game there are no drawn plates, numbers or cursor")
none = true show("14_flat") check(count("p") == #bag.list and count("l", "c") == 0, "what has no model still has its picture")
soon = true show("14_soon") check(count("p") == 0, "but not while its model is on its way") soon = false
pick "Examine" show("15_look_flat") check(count("p") == #bag.list + 1, "and it is what is examined") none = false show("16_look") check(count("p") == 0 and not written("ITEMS") and numbers() == 0, "and with it, only the model")
for _, e in ipairs(bag.list) do if e.key ~= bag.look.key then away = e.key end end show("16_look_other") check(count("p") == 0, "the picture of another one without a model is not drawn over it") away = nil press(O_, O_) show("16_after") check(written("ITEMS"), "(and what is around it comes back)")
press(SQ) show("17_carry") check(bag.move and count("l", "q") == 0 and bag.fits(), "nor while something is moved") press(O_)
press(X) show("18_menu") press(O_)
bag.hint = nil press(8192) show("19_right_stick") check(bag.on and not bag.hint and bag.look == nil and count("l", "p", "q", "c") == 0 and numbers() == 0, "the right stick changes nothing: the interface is always the one of the game")
drawn = true show("19_drawn") check(count("l") > 0 and numbers() > 0, "without those of the game, the drawn ones are there")
pick "Examine" show("19_drawn_look") check(numbers() == 0 and count("l", "q") == 0, "but not over what is examined") press(O_, O_) drawn = false
---- and with the panels that go around it as well: they are told what is going on, and what they show is not drawn
none = false
local told = {}
local function note(k)                          -- what each call was given, in words
    return function(_, ...)
        local s = k
        for i = 1, select("#", ...) do local v = select(i, ...) s = s .. " " .. tostring(type(v) == "table" and (v.id or v.f.InventoryController and "case" or v.m[0x10]) or v) end
        told[#told + 1] = s
    end
end
local function said() local x = table.concat(told, ", ") told = {} return x end
local panel = {}
panel[23] = obj { setMode = note "mode", updateCaption = note "caption" }
local money, mode = obj { set_ForceInvisible = note "hidden" }, obj { set_Visible = note "seen" }
panel[23].f = { _MoneyPanel = money, _SpinelPanel = money, _Ticket00InfoGui = obj(), _Ticket01InfoGui = obj(), _ModePanel = mode }
panel[23].f._Ticket00InfoGui.f._RootPanel, panel[23].f._Ticket01InfoGui.f._RootPanel = money, money
panel[51] = obj { setup = note "guide", applyHoldValue = function(_, p) panel[51].held = p.m[0x28] end } panel[51].f._OpenParam = obj()
local over = false
local root = obj { focusSlot = note "slot", decideAnimPlay = note "chosen", isDecideAnimPlayEnd = function() return over end }
local four = {} for i = 1, 4 do four[i] = obj() four[i].f._RootPanel = obj() end
root.f._Slots = list(four)
panel[99] = obj { setup = note "ready", drawShortcut = note "places", focusDirection = note "way" } panel[99].f._RootGui = root
panel[22] = obj { setup = note "waits", updateMode = function(o, n) o.m[0x1F0] = n told[#told + 1] = "mode " .. n end, drawMenu = function(o, p)        -- it orders them, makes one line for each and chooses the first
    local g = o.f._ItemCommandMenuGui
    assert(p.m[0x10] == 1 and p.f.Item and g.m[0x14] == 0xFFFFFFFF and o.m[0x1F0] == 0)
    local l = {}
    for k, on in pairs(p.f.Menu.options) do l[#l + 1] = { k = k, on = on } end
    table.sort(l, function(a, b) return RANK[a.k] < RANK[b.k] end)
    for i, x in ipairs(l) do
        l[i] = obj { focus = function(q) q.lit = true end, unfocus = function(q) q.lit = nil end }
        l[i].m[0x10], l[i].on = x.k, x.on
    end
    l[1].lit, g.m[0x10], g.m[0x14], o.m[0x1F0], g.f._CommandGuis = true, 0xFFFFFFFF, 0, 1, list(l)
    told[#told + 1] = string.format("%d options of %d, side %d", #l, p.f.Item.id, p.m[0x14])
end }
local function rows(g) local s = obj() s.m[0x1D0], s.m[0x1D8], g.m[0x28], g.m[0x14] = 1, 7, s.a, 0xFFFFFFFF return g end        -- a list with its lines
local function line(g, i) assert(g.m[0x14] == 0xFFFFFFFF, "controller 1 would shake") g.m[0x14] = i told[#told + 1] = "line " .. i end
panel[22].f._CraftListGui = rows(obj { selectSlot = line })
panel[22].f._PartsListGui = rows(obj { selectSlot = line, setup = function(g, p)
    local s = ""
    for _, i in ipairs(p.f.Infos.list) do assert(by(i.m[0x10], i.m[0x18]).it.id == i.m[0x20]) s = s .. " " .. i.m[0x20] .. (i.m[0x24] == 1 and "+" or "-") end
    g.m[0x18], g.m[0x14] = math.min(5, #p.f.Infos.list), 0
    told[#told + 1] = "parts" .. s
end })
panel[22].f._ModeSwitchPanelGui = obj { setStatePattern = note "side" }
panel[22].calls.setupCraftList = function(o, p)
    local g, n = o.f._CraftListGui, #mem[p.f.DrawInfo.m[0x30]].all
    g.m[0x18], g.m[0x14] = broken.rows and 0 or math.min(6, n), 0
    told[#told + 1] = n .. " recipes"
end
panel[22].calls.setCraftGauge = function(o, v) o.gauge = v o.gauges = (o.gauges or 0) + 1 end
panel[22].m[0x1F0] = 0xFFFFFFFF
panel[22].f._ItemCommandMenuGui = obj() panel[22].f._ItemCommandMenuGui.m[0x14] = 0
local function lit()                            -- which ones are chosen there
    local s = ""
    for _, o in ipairs(panel[22].f._ItemCommandMenuGui.f._CommandGuis.all) do if o.lit then s = s .. o.m[0x10] .. " " end end
    return s
end
local texts, silent = {}, nil                    -- the question before something is thrown away: it knows what it is told, and nothing else
panel[48] = obj { recieveGuiParam = function(o, p)
    local l = o.f._ScrollList
    assert(p.t == "chainsaw.GeneralDialogGuiBehavior.OpenParam" and p.m[0x10] == 1 and #p.f.Messages.list == 1)
    if silent then return end
    o.m[0x1E8], l.m[0x1D8], l.m[0x1F8] = 2, 2, p.m[0x40] == 0 and 0 or 1
    told[#told + 1] = "asks " .. p.f.Messages.list[1]:gsub("\n", "/") .. ", " .. (l.m[0x1F8] == 0 and "yes" or "no")
end }
panel[48].f._ScrollList = obj { get_Loop = function(l) return l.round == true end, setSelectedIndex = function(l, i, jump) assert(jump == false and l.m[0x1F8] ~= i) l.m[0x1F8] = i told[#told + 1] = i == 0 and "yes" or "no" end }
env.C.fixed = function(o, at) assert(o == case) return texts[at] or 0 end
local signs, marked = {}, 0
local first, missed = {}, {}
local cleared = 0
env.C.pane = { list = {}, curtain = function() end, clear = function() cleared = cleared + 1 end, can = function(k) return true end, first = function(k) if k > 1 then first[k] = (first[k] or 0) + 1 end end, seen = function(k) assert(k > 1) end, miss = function(k, e) missed[#missed + 1] = e end, up = function(k) return signs[k] ~= nil and signs[k].n >= env.C.n - 2 end, marks = function(t, l) t.marks = l marked = #l end, stand = { use = function(t, k, n, e) t.spot, t.lines, t.side = e, n, e.c > 6 and 1 or 0 return t.side end },
    show = function(k, sign, before, after)
        local t = signs[k]
        if not t or t.n < env.C.n - 1 then t = { b = panel[k] } signs[k], env.C.pane.list[k] = t, t before(panel[k], t) end
        t.n = env.C.n
        if t.sign ~= sign then local first = t.sign == nil t.sign = sign after(panel[k], first, t) end
        return true
    end }
env.C.model.turned = function() return { 0, 0, 0, 1 }, { 0, 0, 0, 1 } end
on(3, 5) wait(1) said()
on(0, 3) wait(1) check(said() == "caption 3", "what is under the cursor is what the panel of the game tells about")
for r = 0, ROWS - 1 do for c = 0, COLS - 1 do if not bag.at[r * 100 + c] then on(r, c) end end end
wait(1) check(said() == "caption nil", "or nothing, over an empty place") wait(5) check(said() == "", "and only when it changes")
show("20_around") check(not written("Auto-sort") and count("t") <= 3, "nothing of that is drawn: " .. count("t"))
signs = {} wait(1) check(said() == "hidden true, hidden true, hidden true, hidden true, seen true, mode 0, caption nil, guide 18, guide 18, waits, mode 0", "opened with the money hidden and the buttons of the case")
bag.at = {} bag.read() local gun2 = item(1, 1, 3, 2, 5, 0) bag.read() on(5, 0) press(X) local t = signs[22]
check(said() == "caption 1, guide 20, 5 options of 1, side 0" and t.spot == bag.menu.e and t.lines == 5 and lit() == "1 ", "the options are the ones of the game: " .. lit())
show("20_options") check(count("o") <= 2 and not written("Discard") and not written("Equip"), "which are not drawn")
press(DOWN) check(lit() == "6 " and bag.menu[bag.menu.i][4] == 6 and said() == "" and panel[22].f._ItemCommandMenuGui.m[0x10] == 0, "down: the next one that can be chosen: " .. lit()) press(DOWN) check(lit() == "8 ", "and the next") press(UP, UP) check(lit() == "1 ", "and up")
press(O_) check(said() == "guide 18, mode 0" and t.menu == nil and t.left == env.C.n and t.idle, "they go away") press(X) check(said() == "guide 20, 5 options of 1, side 0" and t.idle == nil and lit() == "1 ", "and come back")
for i, o in ipairs(bag.menu) do if o[1] == "Set Shortcut" then bag.menu.i = i end end
press(X) check(said() == "guide 25, mode 0, ready nil, places case, way 3 true, slot 3 0 true" and marked == 4, "the panel of the D-pad: what each place has, and which one is chosen")
show("21_places") check(count("o") <= 2 and not written("Set Shortcut"), "which is not drawn")
press(RIGHT) check(said() == "way 1 false, slot 1 0 false", "to the right") press(RIGHT) check(said() == "way 1 false, slot 1 1 false", "the second place") check(panel[99].m[0x1F4] == 0 and panel[99].m[0x1F8] == 1, "as the game keeps it")
press(X) check(infos[12].m[0x10] == gun2.it.m[0x18] and bag.wheel and bag.wheel.done and said() == "places case, way 1 false, slot 1 1 false, chosen 1 1", "registered, and it is seen there before it closes")
press(LEFT, O_) check(bag.wheel and bag.wheel.way == 1 and not bag.menu, "meanwhile the buttons do nothing") over = true wait(6) check(not bag.wheel and bag.on, "and it closes by itself")
said() wait(1) check(said() == "" and signs[99].n < env.C.n, "back to the case")
on(5, 0) press(X) for i, o in ipairs(bag.menu) do if o[1] == "Set Shortcut" then bag.menu.i = i end end press(X) said() press(SQ) check(infos[12].m[0x10] == 0 and said() == "places case, way 1 false, slot 1 1 false", "cleared, and it is seen") press(O_, O_)
press(SQ) check(said():find("guide 24"), "moving has its own buttons") press(O_)
---- before something is thrown away
local function throw() press(X) for i, o in ipairs(bag.menu) do if o[1] == "Discard" then bag.menu.i = i end end said() press(X) end
texts[0x10F51E28], texts[0x10F51E30] = 77, 78
on(5, 0) throw() check(said() == "guide 3, mode 0, asks Gone for good.//Sure?, no", "the question of the game, with its own text, and no is lit")
show("21_question") check(count("o") <= 2 and not written("Yes") and not written("Gone for good."), "which is not drawn")
quiet = #heard press(UP) check(said() == "yes" and bag.ask.i == 1 and #heard == quiet, "up: yes, and it sounds by itself") press(UP) check(said() == "" and bag.ask.i == 1, "no further than that") press(DOWN) check(said() == "no" and bag.ask.i == 2, "down: no")
panel[48].f._ScrollList.round = true press(O_) check(said():find("guide 20") and bag.menu and by(gun2.it.m[0x18], gun2.it.m[0x20]), "back is no") press(O_)
throw() said() press(DOWN) check(said() == "yes" and bag.ask.i == 1, "if the one of the game goes round, this one does") press(DOWN) check(said() == "no", "both ways") press(X) check(by(gun2.it.m[0x18], gun2.it.m[0x20]) and bag.menu and not bag.ask, "no is no") press(O_)
silent = true panel[48].m[0x1E8] = 0 env.C.pane.show = (function(show) return function(k, sign, before, after) local ok, e = pcall(show, k, sign, before, after) if not ok then assert(k == 48, e) signs[k], missed.ask = nil, e end return ok end end)(env.C.pane.show)
throw() said() check(missed.ask and missed.ask:find("it does not ask"), "one that does not ask is known: " .. tostring(missed.ask)) show("21_question_drawn") check(written("Yes") and written("Gone for good.") and written("Sure?"), "and it is drawn, with the text of the game")
silent = nil press(O_, O_) texts = {} throw() check(said():find("asks Discarded items cannot be recovered.//Discard item?, no", 1, true), "without its text there is one of our own")
press(UP, X) check(not by(gun2.it.m[0x18], gun2.it.m[0x20]) and not bag.ask and not bag.menu, "yes is yes") missed.ask = nil wait(2) said()
---- the lists that some options open, on the same panel
for i = #slots, 1, -1 do slots[i] = nil end item(5, 30, 1, 1, 4, 4, { most = 50 }) item(6, 2, 1, 1, 4, 5, { most = 10 }) local rifle = item(1, 1, 3, 2, 0, 0) local dot, stock = item(9, 1, 1, 1, 6, 4), item(9, 1, 1, 1, 6, 9) bag.read()
broken.more = true on(4, 4) press(X) said() for i, o in ipairs(bag.menu) do if o[1] == "Craft" then bag.menu.i = i end end press(X) t = signs[22]
check(said() == "caption 3, guide 22, 2 recipes, side 0, mode 2" and t.menu == bag.recipes and t.lines == 2 and not t.idle and first[2] == 1, "what can be made is the list of the game, and the text is about what would be made")
show("22_recipes") check(count("o") <= 2 and not written("Handgun Ammo"), "which is not drawn")
press(DOWN) check(said() == "caption 7, line 1", "down, without shaking controller 1") press(DOWN) check(said() == "caption 3, line 0", "and round")
clock = clock + 1 bag.input(X, X, 0, 0, 0, 0) clock = clock + 0.25 env.C.n = env.C.n + 1 bag.input(X, 0, 0, 0, 0, 0) bag.step() check(math.abs(panel[22].gauge - 0.5) < 0.01 and math.abs(panel[51].held - 50) < 1, "the bar of the game fills while it is held: " .. panel[22].gauge)
bag.input(0, 0, 0, 0, 0, 0) env.C.n = env.C.n + 1 bag.step() local g = panel[22].gauges check(panel[22].gauge == 0 and panel[51].held == 0, "and empties when it is let go") wait(3) check(panel[22].gauges == g, "it is told only when it changes")
said() keep(X, 0.6) wait(1) check(sum(3) == 10 and not bag.recipes and bag.under().id == 3 and said() == "caption 3, guide 18, mode 0" and t.idle and t.menu == nil, "made: the list goes away and the text is about it")
on(4, 4) press(X) for i, o in ipairs(bag.menu) do if o[1] == "Craft" then bag.menu.i = i end end press(X) said() press(O_) check(said() == "caption 5, guide 20, mode 0, 3 options of 5, side 0" and bag.menu and t.menu == bag.menu, "back to the options") press(X)
check(said() == "caption 3, guide 22, 2 recipes, side 0, mode 2", "and to the list") press(O_, O_)
broken.rows = true press(X) for i, o in ipairs(bag.menu) do if o[1] == "Craft" then bag.menu.i = i end end press(X) said() check(#missed == 1 and t.idle and bag.recipes and bag.recipes.bad, "a list that is not as expected is left out: " .. tostring(missed[1])) wait(1) show("23_recipes_drawn") check(written("Handgun Ammo") and written("Hand Grenade"), "and drawn")
press(O_) check(said():find("3 options of 5") and lit() == "7 ", "the options are still those of the game") press(O_) broken.rows, broken.more = nil, nil
on(0, 0) press(X) for i, o in ipairs(bag.menu) do if o[1] == "Attach Parts" then bag.menu.i = i end end said() press(X) check(said() == "parts 9- 9-, side 0, mode 3" and t.lines == 2 and first[3] == 1, "the parts that go with a gun")
show("24_parts") check(count("o") <= 2 and not written("Red Dot Sight"), "not drawn either") press(DOWN) check(said() == "line 1", "down") local before = cleared press(X) check(said() == "parts 9- 9+, line 1" and on_part[stock] == rifle and cleared == before + 1, "put on, and it is seen there") wait(33) check(said() == "guide 18, mode 0" and not bag.parts, "before it closes")
---- the sticks: one of them when it is let go, and nothing with both, which is for the menu of the co-op
local function stick(...) for _, k in ipairs { ... } do clock = clock + 1 bag.input(k[1], k[2], 0, 0, 0, 0) end bag.input(0, 0, 0, 0, 0, 0) end
case.sorted, drawn = nil, false
stick({ 4096, 4096 }, { 4096 | 8192, 8192 }, { 8192, 0 }) check(not case.sorted and not drawn, "both sticks do nothing here")
stick({ 8192, 8192 }) check(not case.sorted and not drawn and bag.on, "nor does the right one") stick({ 4096, 4096 }) check(case.sorted and not drawn, "the left one sorts")
---- giving things to player 1: the same line as in its case (tests/test_gift.lua), with the block that has it
do
    local hooks, stack, room, got, lines = {}, {}, 99, {}, nil
    local other = obj { enableAddItem = function(_, _, how) assert(how == 0) return room > 0 end }
    local e, to = env, { "chainsaw.AcCommandMenuGuiBehavior.drawMenu", "chainsaw.InventoryManager.getCommandMenuPriority" }
    e.S, e.cast, e.loot.ID, e.addr = { stage = "ready" }, { now = { name = "Ada" }, all = {} }, 0x28, function(o) return o and o.a or 0 end
    e.thread = { get_hook_storage = function() return stack[#stack] end }
    e.C.p1.calls.get_KindID = 100000
    e.C.both = { player1s = function() return other end, put = function(c, id, n) assert(c == other) local k = math.min(n, room) if k > 0 then got[#got + 1] = id .. " x " .. k end return n - k end }
    local find = e.sdk.find_type_definition
    e.sdk.find_type_definition = function(t) local d = find(t) return { get_method = function(_, m) local o = d:get_method(m) o.name = t .. "." .. m return o end } end
    e.sdk.hook, e.sdk.to_ptr, e.sdk.to_int64, e.sdk.to_managed_object = function(m, a, b) hooks[m.name] = { a, b } end, function(v) return v end, function(v) return v end, function(v) return type(v) == "table" and v or mem[v] end
    e.hold, e.Vector3f = e.hold or function(o) return o end, e.Vector3f or { new = function(x, y, z) return { x = x, y = y, z = z } end }
    local a = src:find("-- Giving: one more option", 1, true)
    assert(load(src:sub(a, src:find("-- Healing: holding the button", a, true) - 1), "gift", "t", e))()
    e.sdk.find_type_definition = find
    local plain = panel[22].calls.drawMenu
    panel[22].calls.drawMenu = function(o, p)      -- with what the script has on it
        local st, place = {}, { 7, 0, 12 }
        p.m[0x40] = p.f.Menu.a
        stack[1] = st hooks[to[1]][1]({ 7, o, p }) stack[1] = nil
        hooks[to[2]][1](place) if place[3] ~= 12 then RANK[12] = RANK[place[3]] + 0.5 end     -- in the same place, the one that was there first goes first
        plain(o, p)
        lines, RANK[12] = o.f._ItemCommandMenuGui.f._CommandGuis.all, nil
        for _, l in ipairs(lines) do
            l.m[0x18], l.states, l.drawn = p.f.Item.n, "", 0
            l.calls.refreshNumPanel = function(q) q.drawn = q.drawn + 1 end
            local function at(x) local o = obj { get_Position = function(q) return { x = q.x, y = 0, z = 0 } end, set_Position = function(q, v) q.x = v.x end } o.x = x return o end        -- where it goes is in tests/test_gift.lua
            l.f._CommandText = at(50) l.f._CommandText.calls.set_Message = function(_, v) l.word = v end l.f._CommandText.calls.get_FontSize, l.f._CommandText.calls.get_DisplaySize = false, false l.f._IconTexture = obj { set_UVPatternNo = function(_, n) l.picture = n end }
            l.f._ItemCommandNumGui = obj { setState = function(_, n) l.states = l.states .. n .. " " end } l.f._ItemCommandNumGui.f = { _RootPanel = at(180), _CursorLeftTex = at(-24), _CursorRightTex = at(24) }
        end
        stack[1] = st hooks[to[1]][2]() stack[1] = nil
    end
    local function line() for _, l in ipairs(lines) do if l.m[0x10] == 12 then return l end end end
    local function give() for i, o in ipairs(bag.menu) do if o[4] == 12 then bag.menu.i = i end end wait(1) end
    local before = picture()
    restore({}) local ammo, one, gunpowder = item(3, 30, 2, 1, 0, 0, { most = 50 }), item(4, 1, 1, 2, 0, 3), item(5, 9, 1, 1, 0, 5, { most = 50 })
    local grenade, pistol = item(7, 1, 1, 2, 0, 7), item(1, 1, 3, 2, 3, 0)
    bag.read() on(0, 0) wait(1) said() press(X)
    check(names() == "Examine, Give to Leon, Discard" and said():find("3 options of 3") and line().word == "Give to Leon" and line().picture == 14, "ammunition can be given to player 1, with the line of the game: " .. names())
    check(lines[1].m[0x10] == 8 and lines[2].m[0x10] == 12 and lines[3].m[0x10] == 10 and lit() == "8 ", "right after Examine there too")
    press(DOWN) check(lit() == "12 " and line().m[0x18] == 30 and line().drawn == 0, "all of them, to begin with") local n = #heard
    press(LEFT, LEFT, LEFT) check(line().m[0x18] == 27 and line().states == "5 5 5 " and line().drawn == 3 and #heard == n + 3 and heard[#heard] == 0xf565d2b3, "left: one less each time, with the arrow and the sound of the game")
    press(RIGHT) check(line().m[0x18] == 28 and line().states == "5 5 5 6 ", "right: one more") press(RIGHT, RIGHT, RIGHT, RIGHT) check(line().m[0x18] == 30 and #heard == n + 6, "never more than there are")
    for _ = 1, 40 do press(LEFT) end check(line().m[0x18] == 1 and bag.menu[bag.menu.i].n == 1, "nor less than one") for _ = 1, 11 do press(RIGHT) end
    press(UP, LEFT) check(line().m[0x18] == 12 and lit() == "8 ", "over another option left and right do nothing") press(DOWN)
    press(X) check(ammo.it.n == 18 and got[1] == "3 x 12" and not bag.menu and bag.on and bag.hint == "Handgun Ammo -12", "12 of them: out of its case and into the other: " .. tostring(bag.hint))
    press(X) give() check(line().m[0x18] == 18, "what is left") room = 7 press(X) check(ammo.it.n == 11 and got[2] == "3 x 7", "what does not fit stays") room = 0 press(X) check(names() == "Examine, -Give to Leon, Discard", "without room it cannot be chosen: " .. names())
    press(DOWN) check(lit() == "10 ", "and it is passed over") bag.menu.i = 2 press(X) check(bag.menu and bag.hint == "No room in the other case" and ammo.it.n == 11, "or it says why") press(O_) room = 99
    press(X) give() env.C.found = nil press(X) check(not by(ammo.it.m[0x18], ammo.it.m[0x20]) and got[3] == "3 x 11" and env.C.found, "all of them: they are not there any more")
    on(0, 3) press(X) check(names() == "Use, Examine, Give to Leon, Discard" or names() == "-Use, Examine, Give to Leon, Discard", "a herb: " .. names()) press(O_) on(0, 5) press(X) check(names():find("Craft, Examine, Give to Leon, Discard", 1, true), "resources: " .. names()) press(O_)
    on(3, 0) press(X) check(not names():find("Give"), "not weapons: " .. names()) press(O_)
    body.hand.m[0x10], body.hand.m[0x18], hand = grenade.it.m[0x18], grenade.it.m[0x20], 4007 bag.read() on(0, 7) press(X) give() press(X) check(got[4] == "7 x 1" and env.C.bare and bag.hand and bag.hand.bare, "the grenade it has in hand: its hands have to be empty after that") wait() check(hand == 5600, "and they are")
    broken.menu = true on(0, 5) press(X) check(names():find("Give to Leon", 1, true), "the same if the game does not answer") press(O_) broken.menu = nil
    local up = env.C.pane.up env.C.pane.up = function() return false end on(0, 5) press(X) give() press(LEFT) show("25_give") check(written("Give to Leon  < 8 >"), "drawn, if the panel of the game is not there") press(O_) env.C.pane.up = up
    env.cast.now = nil press(X) check(names():find("Give to Player 1", 1, true), "if both look the same it says which player") press(O_) env.C.gift = nil press(X) check(not names():find("Give"), "(without it, as before)") press(O_)
    restore(before) panel[22].calls.drawMenu = plain bag.read() said()
end
---- closing
press(O_) check(not bag.on, "closes") env.C.n = env.C.n + 1 bag.step() check(not bag.mute, "and gives the buttons back")
hp.v = 1100 bag.open() check(bag.on, "opens again") hp.v = 900 bag.step() check(not bag.on, "a wound closes it")
env.C.two.down = 5 env.C.n = env.C.n + 99 bag.step() bag.open() check(not bag.on, "not while down")
check(env.feel.hush == nil and watched > 5 and #heard > 40, "the sounds of the game are asked for, and controller 1 is left alone: " .. #heard)
---- a part of a gun that is changed is noted just before, in case the game closes; and if it did, in this session they stay as they are
env.C.two.down, hp.v, broken = nil, hp.full, {}
local PARTS, was = "re4coop_parts.json", 0
local function fitted() local n = 0 for _ in pairs(on_part) do n = n + 1 end return n end
local function change()
    bag.open() bag.read() assert(bag.on)
    local g
    for _, s in ipairs(slots) do if s.it.id == 1 then g = s end end
    was = fitted() on(g.r, g.c) press(X) for i, o in ipairs(bag.menu) do if o[1] == "Attach Parts" then bag.menu.i = i end end press(X) check(bag.parts, "the parts of the gun") press(X)
end
wait(200) check(file[PARTS] and not file[PARTS].trying, "the ones that were changed gave no trouble") change() check(fitted() ~= was and file[PARTS].trying == true, "it is noted, and it changes") wait(200) check(not file[PARTS].trying, "and it is forgotten after a while") press(O_, O_, O_)
file[PARTS] = { version = 1, trying = true } assert(load(block, "case", "t", env))() bag = env.C.bag check(not file[PARTS].trying, "it closed: only this session goes without them")
change() check(fitted() == was and bag.hint and bag.hint:find("the game closed") and not file[PARTS].trying, "nothing changes, and it says why: " .. tostring(bag.hint))
for _, l in ipairs(logs) do if os.getenv("SHOW") then print(l) end end
print("RESULT: the case works")
