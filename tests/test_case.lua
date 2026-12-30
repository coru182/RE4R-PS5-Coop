-- The case of player 2 on its own, with a made-up inventory: what the buttons do and what is drawn.
-- With SHAPES=folder each screen is written there as a list of shapes.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal bag = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local OUT, clock, shapes = os.getenv("SHAPES"), 0, {}
local function check(ok, what) if not ok then print("FAIL " .. what) os.exit(1) end print("ok   " .. what) end
---- a small game
local mem, bodies, heads, logs = {}, {}, {}, {}
local O = {}
O.__index = O
local at = 0x1000
local function obj(calls) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, calls = calls or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_byte = O.read_qword, O.read_qword
function O:write_qword(i, v) self.m[i] = v end
O.write_dword = O.write_qword
function O:get_elements() return self.calls.get_elements(self) end
function O:add_ref() return self end
function O:call(n, ...)
    local f = self.calls[n:match("^[%w_]+")]
    if f == nil then error("not in the made-up game: " .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
local function list(t) return obj { get_Count = #t, get_Item = function(_, i) return t[i + 1] end, get_elements = function() return t end } end
local function array(t) return obj { get_elements = function() return t end } end      -- the game has no get_Count for it
local KINDS = { [1] = 5, [2] = 8, [3] = 1, [4] = 2, [5] = 4, [6] = 4, [7] = 7, [8] = 5 }
local NAMES = { "SG-09 R", "Combat Knife", "Handgun Ammo", "Green Herb", "Gunpowder", "Resources (S)", "Hand Grenade", "W-870" }
local ROWS, COLS = 7, 10
local slots, body, case = {}, nil, nil
local function place(s, r, c)
    local w, h = s.w, s.h
    if s.m[0x28] == 1 then w, h = h, w end
    local cells, n = obj(), 0
    for i = 0, h - 1 do for k = 0, w - 1 do cells.m[0x20 + n * 8], cells.m[0x24 + n * 8] = r + i, c + k n = n + 1 end end
    cells.m[0x1C] = n                           -- an array, not a list
    s.m[0x20] = cells.a
    s.r, s.c = r, c
end
local serial = 100
local function item(id, n, w, h, r, c, more)
    serial = serial + 1
    local it = obj { get_ItemId = id, get_CurrentItemCount = function(o) return o.n end, get_StackMax = more and more.most or 1, setItemCount = function(o, k) o.n = k end,
        get_HasUseResult = id == 4, get_UseResults = function() return list { obj { getIncreaseHitPoint = 0, isFullHeal = false, getHealHitPoint = 400 } } end,
        get_CurrentAmmoCount = 8, get_CurrentAmmoMax = 9, get_CurrentDurabilityProportion = 0.6 }
    it.n, it.m[0x18], it.m[0x20] = n, serial, serial * 7
    local s = obj()
    s.w, s.h, s.it, s.m[0x10], s.m[0x30] = w, h, it, it.a, 0
    place(s, r, c)
    slots[#slots + 1] = s
    return s
end
local function drop(s) for i, x in ipairs(slots) do if x == s then table.remove(slots, i) end end end
local function by(g) for _, s in ipairs(slots) do if s.it.m[0x18] == g.m[0] and s.it.m[0x20] == g.m[8] then return s end end end
local function sum(id) local n = 0 for _, s in ipairs(slots) do if s.it.calls.get_ItemId == id then n = n + s.it.n end end return n end
local function less(id, n) for i = #slots, 1, -1 do local s = slots[i] if s.it.calls.get_ItemId == id and n > 0 then local k = math.min(n, s.it.n) s.it.n, n = s.it.n - k, n - k if s.it.n == 0 then drop(s) end end end end
local moved
body = obj { get_CurrRowSize = ROWS, get_CurrColumnSize = COLS, getItemList = function() error('copies') end,
    move = function(_, g, kind, i, dir) local s = by(g) s.m[0x28] = dir place(s, i.m[0], i.m[4]) moved = true return true end,
    remove = function(_, g) drop(by(g)) return true end, reduce = function(_, g, n) local s = by(g) s.it.n = s.it.n - n if s.it.n <= 0 then drop(s) end return true end,
    applyEquipInfo = function() body.hand.m[0x10], body.hand.m[0x18] = body.next.m[0x10], body.next.m[0x18] end }
body.hand, body.next = obj(), obj()
case = obj { equip = function(_, g) body.hand.m[0x10], body.hand.m[0x18] = g.m[0], g.m[8] end, getItemCountSum = function(_, id) return sum(id) end, reduce = function(_, id, n) less(id, n) end, sort = function() case.sorted = true end,
    getCraftResultCount = function(_, r) return r.out end }
local recipe = obj { get_RequiredItems = function() return array { obj { get_ItemID = 5, get_RequiredNum = 10 }, obj { get_ItemID = 6, get_RequiredNum = 1 } } end }
recipe.out = obj() recipe.out.m[0x10], recipe.out.m[0x14] = 3, 10
local hp = obj { get_CurrentHitPoint = function(o) return o.v end, get_DefaultHitPoint = 1200 }
hp.v = 700
local guns, asked, hand = 0, 0, 4001
---- what the block takes from the rest of the script
local env = setmetatable({ min = math.min, max = math.max, abs = math.abs, floor = math.floor, IN_HAND = "hand", NEXT_EQUIP = "next", APPLY = 0x28, EQUIP = 0,
    C = { slots = function() return { table.unpack(slots) } end, n = 0, armed = true, play = true, two = { hp = hp }, twin = { got = function() return true end }, pad = obj { get_Button = 0 },
        model = { ready = function() return false end, soon = function() return false end },
        p2 = obj { get_HeadUpdater = function() return obj { requestEquipInventory = function() asked = asked + 1 end, requestWeaponEquip = function() guns, hand = guns + 1, 4000 + by({ m = { [0] = body.hand.m[0x10], [8] = body.hand.m[0x18] } }).it.calls.get_ItemId end,
            get_Equipment = function() return obj { get_EquipWeaponID = function() return hand end } end } end } },
    cam = { on = true }, contents = function() return body end, entry = function(b, l, i) return i == 0 and b[l] or nil end,
    node = function(o, i) return mem[o:read_qword(i)] end, single = function() return obj { getCraftableRecipeList = function() return list { recipe } end } end,
    loot = { case = function() return case end, name = function() return "Item" end, note = function() end, KIND = { call = function(_, _, id) return KINDS[id] end },
        worth = function(it) return it.calls.get_ItemId == 4 and 400 or 0, false end, eat = function(id, g) less(id, 1) hp.v = hp.v + g end,
        give = function(_, id, n) item(id, n, 2, 1, 6, 0, { most = 50 }) return 0 end },
    log = { info = function(s) logs[#logs + 1] = s if s:find("ERROR") then print(s) os.exit(1) end end }, try = function(w, f, ...) return f(...) end,
    os = { clock = function() return clock end }, ValueType = { new = function() return obj() end },
    sdk = { find_type_definition = function(t) return { get_method = function(_, m) return { call = function(_, _, a, b)
        if m:find("getWeaponID") then return 4000 + a end
        if m:find("NameMsg") then return a elseif m:find("CaptionMsg") then return -a end
        if t == "via.gui.message" then return a > 0 and NAMES[a] or "A custom handgun made for Leon. While keeping the basic design of the MUP, its <COLOR>parts</COLOR> were carefully chosen and machined to improve performance." end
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
assert(load(block, "case", "t", env))()
local bag = env.C.bag
item(1, 1, 3, 2, 0, 0) item(2, 1, 4, 1, 2, 0) item(3, 6, 2, 1, 0, 4, { most = 50 }) item(3, 20, 2, 1, 1, 4, { most = 50 }) item(4, 1, 1, 2, 0, 7, { most = 1 }) item(5, 30, 1, 1, 4, 4, { most = 50 }) item(6, 2, 1, 1, 4, 5, { most = 10 })
item(8, 1, 3, 2, 5, 6)
body.hand.m[0x10], body.hand.m[0x18] = slots[1].it.m[0x18], slots[1].it.m[0x20]
local UP, DOWN, LEFT, RIGHT, X, SQ, O_, R1, L3 = 1, 2, 4, 8, 32, 64, 128, 1024, 4096
local function press(...) for _, k in ipairs { ... } do clock = clock + 1 env.C.n = env.C.n + 1 bag.input(k, k, 0, 0) bag.input(0, 0, 0, 0) bag.step() end end
local function show(name)
    shapes = {}
    bag.draw()
    if OUT then local f = io.open(OUT .. "/" .. name .. ".txt", "w") f:write(table.concat(shapes, "\n")) f:close() end
    return #shapes
end
bag.open()
check(bag.on and bag.mute and #bag.list == 8, "opens with everything in it, and keeps the buttons from the game")
check(show("1_open") > 40, "something is drawn")
press(X) check(bag.menu == nil, "nothing to do with the gun in hand")
press(DOWN) check(bag.r == 2, "down goes past the gun")
press(UP, RIGHT, RIGHT) check(bag.c == 4 and bag.r == 1, "right goes to the ammunition")
press(X) check(bag.menu and bag.menu[1][1] == "Craft" and bag.menu[2][1] == "Discard", "what can be done with it") show("2_menu")
press(X) check(bag.recipes and #bag.recipes == 1 and bag.recipes[1].ok, "its recipes") show("3_craft")
press(X) check(sum(3) == 36 and sum(5) == 20 and sum(6) == 1 and not bag.recipes, "making one takes the materials and gives the result")
press(SQ) check(bag.move, "picked up") press(RIGHT) show("4_move")
press(R1) check(bag.move.w == 1 and bag.move.h == 2, "turned") press(RIGHT, RIGHT, X)
check(bag.move ~= nil, "it does not go over other things")
press(RIGHT, X) check(moved and not bag.move and slots[4].r == 1 and slots[4].c == 8 and slots[4].m[0x28] == 1, "and it goes where it fits")
bag.r, bag.c = 0, 4 press(SQ) bag.r, bag.c = 6, 0 press(X) check(#slots == 8 and sum(3) == 36, "the same things make one pile")
bag.r, bag.c = 0, 7 press(X) check(bag.menu[1][1] == "Use", "the herb can be used") press(X) check(hp.v == 1100 and sum(4) == 0, "and it heals")
bag.r, bag.c = 5, 7 press(X) check(bag.menu[1][1] == "Equip", "the other gun can be equipped") press(X)
bag.read() check(bag.at[507].slot and not bag.at[507].held and not bag.at[0].slot, "it takes the place of the other one")
for i = 1, 200 do env.C.n = env.C.n + 1 bag.step() end check(asked == 1 and guns == 1 and hand == 4008 and not bag.hand and bag.read() and bag.at[507].held, "and it is taken in hand, asking again if it has to")
hand = 4002 bag.read() bag.r, bag.c = 5, 7 press(X) check(bag.menu and #bag.menu == 1 and bag.menu[1][1] == "Equip", "the gun of the slot can be asked for when the hand has another one") press(X)
for i = 1, 200 do env.C.n = env.C.n + 1 bag.step() end check(hand == 4008, "and it comes")
bag.r, bag.c = 0, 0 press(X, DOWN, X) check(bag.ask, "it asks before throwing something away") show("5_ask")
local n = #slots press(O_) check(#slots == n and not bag.ask, "no is no") press(X, DOWN, X, X) check(#slots == n - 1, "yes is yes")
press(L3) check(case.sorted, "sorted by the game")
---- with the models and the interfaces of the game in place, only what those do not have is drawn
local drawn, none = false, false
env.draw.line = function(...) shape("l", ...) end
env.C.model = { soon = function() return false end, ready = function() return true end, spot = function(r, c) return 1130 + c * 62, 400 + r * 50 end, has = function(k) return not none end,
    faces = { shown = function() return not drawn end, flip = function() drawn = not drawn return drawn and "Drawn plates" or "Original plates" end } }
local function count(...) local n = 0 for _, l in ipairs(shapes) do for _, k in ipairs { ... } do if l:sub(1, #k) == k then n = n + 1 end end end return n end
local function numbers() local n = 0 for _, l in ipairs(shapes) do if l:match("^t\t.*\t%d+$") then n = n + 1 end end return n end
bag.read() local pile for _, e in ipairs(bag.list) do if e.most > 1 then pile = e end end bag.r, bag.c = pile.r, pile.c show("6_original")
check(pile and count("l", "p", "q", "c") == 0 and numbers() == 0, "with the interfaces of the game there are no drawn plates, numbers or cursor")
none = true show("7_flat") check(count("p") == #bag.list and count("l", "c") == 0, "what has no model still has its picture") none = false
press(SQ) show("8_carry") check(bag.move and count("l", "q") == 0 and bag.fits(), "nor while something is moved") press(O_)
press(8192) show("9_drawn") check(drawn and count("l") > 0 and numbers() > 2 and bag.hint == "Drawn plates", "R3 brings the drawn ones back") press(8192) check(not drawn and bag.on, "and takes them away")
press(O_) check(not bag.on, "closes") env.C.n = env.C.n + 1 bag.step() check(not bag.mute, "and gives the buttons back")
hp.v = 1100 bag.open() check(bag.on, "opens again") hp.v = 900 bag.step() check(not bag.on, "a wound closes it")
env.C.two.down = 5 env.C.n = env.C.n + 99 bag.step() bag.open() check(not bag.on, "not while down")
print("RESULT: the case works")
