-- Giving things to the other player: one more line in the list of options of the game, in the case of player 1. (The one of
-- player 2 is in tests/test_case.lua.) On its own, with a made-up window that does what the one of the game does.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local checks = 0
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end checks = checks + 1 print("ok   " .. what) end
local mem, at = {}, 0x1000
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, f = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword = O.read_qword
function O:read_byte(i) return (self.m[i] or 0) & 0xFF end
function O:write_dword(i, v) self.m[i] = v end
O.write_qword = O.write_dword
function O:add_ref() return self end
function O:get_address() return self.a end
function O:get_field(n) return self.f[n] end
function O:get_type_definition() local o = self return { get_full_name = function() return o.type end } end
function O:call(n, ...)
    local f = self.does[n]
    if f == nil then f = self.does[n:match("^[%w_]+")] end
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
local function list(all, at0) local l, a = obj("list"), obj("array") l.m[0x10], l.m[0x18], a.m[0x1C] = a.a, #all, #all + 3 for i, o in ipairs(all) do a.m[0x20 + (i - 1) * 8] = o.a end return l end
---- things: kind, cells, how many in a pile
local HANDGUN, HERB, POWDER, FLASH, KEY, PISTOL = 101, 201, 401, 701, 801, 501
local THINGS = { [HANDGUN] = { 1, 2, 50 }, [HERB] = { 2, 2, 1 }, [POWDER] = { 4, 1, 10 }, [FLASH] = { 7, 2, 5 }, [KEY] = { 0, 1, 1 }, [PISTOL] = { 5, 6, 1 } }
local serial = 0
local function item(id, n)
    local o, d = obj("chainsaw.Item"), assert(THINGS[id], id)
    serial = serial + 1
    o.id, o.n, o.m[0x28], o.m[0x18], o.m[0x20] = id, n or 1, id, serial, serial * 7
    o.does = { get_ItemId = id, get_StackMax = d[3], get_CurrentItemCount = function(s) return s.n end, setItemCount = function(s, k) assert(k > 0 and k <= d[3], "a pile of " .. k) s.n = k end }
    return o
end
local function case(cells, ...)
    local body, c = obj("chainsaw.gui.inventory.CsInventory"), obj("chainsaw.CsInventoryController")
    c.slots, c.m[0xA0] = {}, body.a
    local function used() local n = 0 for _, s in ipairs(c.slots) do n = n + THINGS[s.id][2] end return n end
    local function which(g) for i, s in ipairs(c.slots) do if s.m[0x18] == g[0] and s.m[0x20] == g[8] then return s, i end end error("it is not in the case") end
    function c.put(o) if used() + THINGS[o.id][2] > cells then return false end c.slots[#c.slots + 1] = o return true end
    function c.sum(id) local n = 0 for _, s in ipairs(c.slots) do if s.id == id then n = n + s.n end end return n end
    body.does["remove(System.Guid)"] = function(_, g) local _, i = which(g) table.remove(c.slots, i) return true end
    c.does = { ["getItemCountSum(chainsaw.ItemID)"] = function(_, id) return c.sum(id) end, ["pickupItem(chainsaw.Item)"] = function(_, o) return c.put(o) end, ["getItem(System.Guid)"] = function(_, g) return (which(g)) end,
        ["reduce(System.Guid, System.Int32)"] = function(_, g, n) local s = which(g) assert(n > 0 and n < s.n, "all of them are taken out, not reduced to nothing") s.n = s.n - n return true end,
        ["enableAddItem(chainsaw.Item, chainsaw.AddItemType)"] = function(_, o, how) assert(how == 0) for _, s in ipairs(c.slots) do if s.id == o.id and s.n < THINGS[s.id][3] then return true end end return used() + THINGS[o.id][2] <= cells end,
        ["add(chainsaw.Item, chainsaw.InventorySlotType)"] = function(_, o)
            for _, s in ipairs(c.slots) do if s.id == o.id then local k = math.min(o.n, THINGS[s.id][3] - s.n) s.n, o.n = s.n + k, o.n - k end end
            if o.n > 0 then c.put(item(o.id, o.n)) end
        end }
    for _, x in ipairs { ... } do assert(c.put(x)) end
    return c
end
---- the game
local one, two, logs, files, hooks, sounds, seen, stack = nil, nil, {}, {}, {}, {}, {}, {}
local copy = obj("chainsaw.AttacheCaseGuiDataHolder", { ["removeInventoryItem(System.Guid)"] = function(o, g) assert(o.has[g[0]]) o.has[g[0]] = nil end, ["changeCount(System.Guid, System.Int32)"] = function(o, g, n) assert(o.has[g[0]] and n > 0) o.has[g[0]] = n end })
local trigger = obj("sound", { ["trigger(System.UInt32)"] = function(_, k) sounds[#sounds + 1] = k end })
local speaker = obj("chainsaw.GuiSoundManager", { ["triggerVibration(chainsaw.gui.GuiSoundType)"] = function(_, k) sounds.shook = k end }) speaker.m[0x18] = trigger.a
local SINGLES = { ["chainsaw.AttacheCaseManager"] = obj("m", { get_AttacheCaseGuiDataHolder = copy }), ["chainsaw.GuiSoundManager"] = speaker,
    ["chainsaw.ActivityLogManager"] = obj("chainsaw.ActivityLogManager", { ["requestLog(chainsaw.gui.LogRequestBase, System.Boolean)"] = function(_, r) seen[#seen + 1] = "1: " .. r.id .. " x " .. r.n end }) }
local kind = 100000
local p1 = obj("chainsaw.PlayerBaseContext", { get_KindID = function() return kind end, get_HeadUpdater = obj("chainsaw.PlayerHeadUpdater", { get_InventoryController = function() return one end }) })
local p2 = obj("chainsaw.PlayerBaseContext", { get_HeadUpdater = obj("chainsaw.PlayerHeadUpdater", { get_InventoryController = function() return two end }) })
local C = { n = 1000, set = {}, two = {}, one = {}, p1 = p1, p2 = p2, armed = true, play = true, bag = { gone = {} }, tr = function(en, es) assert(es) return en end, board = { say = function() end },
    twin = { got = function(id, n) seen[#seen + 1] = "2: " .. id .. " x " .. n return true end, on = function() return true end } }
local S, cast = { stage = "ready" }, { now = { name = "Ada" }, all = { { "Ada", 380000, 200031 }, { "Ashley", 110000, 200030 }, { "Luis", 200032, 200033 } } }
local env = setmetatable({ C = C, S = S, cast = cast, min = math.min, max = math.max, abs = math.abs, GROUP = 2, INDEX = 9, ITEMS = 0x38, addr = function(o) return o and o.a or 0 end, log = { info = function(s) logs[#logs + 1] = s if s:find("ERROR") then print(s) os.exit(1) end end },
    node = function(o, k) local q = o:read_qword(k) return q ~= 0 and mem[q] or nil end, single = function(n) return SINGLES[n] end, thread = { get_hook_storage = function() return stack[#stack] end },
    try = function(_, f, ...) return f(...) end, ValueType = { new = function() return { write_qword = function(g, k, v) g[k] = v end } end },
    json = { load_file = function(n) return files[n] end, dump_file = function(n, t) files[n] = t end },
    sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_ptr = function(p) return p end, to_int64 = function(p) return type(p) == "table" and p.a or p end, to_managed_object = function(p) return type(p) == "table" and p or mem[p] end, hook = function(m, a, b) hooks[m] = { a, b } end,
        create_instance = function(t) assert(t == "chainsaw.gui.ItemGetLogRequest") return obj(t, { [".ctor(System.Int32, chainsaw.ItemID, chainsaw.gui.LogOwnerType, chainsaw.StatusEffectID)"] = function(o, n, id) o.n, o.id = n, id end }) end,
        find_type_definition = function(t) return { get_method = function(_, m)
            if m:find("getItemType", 1, true) then return { call = function(_, _, id) return THINGS[id][1] end } end
            if m:find("constructPurchaseItem", 1, true) then return { call = function(_, _, id, n) return item(id, n) end } end
            return t .. "." .. m:match("^[%w_]+")
        end } end } }, { __index = _G })
local function global(t) return (t:gsub("^local ", "")) end
assert(load(global(part("local CASE_BODY", "\n")) .. "\n" .. global(part("local function contents(ctl)", "-- getItemList() and getItems()")), "case", "t", env))()
env.loot = assert(load(part("local loot = {", "sdk.hook(sdk.find_type_definition(\"chainsaw.InventoryControllersInfo\")", " return loot"), "loot", "t", env))()
env.loot.SHOP = env.sdk.find_type_definition("x"):get_method("constructPurchaseItem")
assert(load(part("-- What is found, for both", "-- Giving: one more option"), "both", "t", env))()
local GIVING, FILE, gift = part("-- Giving: one more option", "-- Healing: holding the button"), "re4coop_gift.json", nil
local function fresh() hooks = {} assert(load(GIVING, "gift", "t", env))() gift = C.gift end
fresh()
local THREAD = 7
local function through(name, args, f)          -- a function of the game with what the script has on it. Each call has its own storage
    local h, st, r = hooks[name] or {}, {}, nil
    args[1] = args[1] or THREAD
    stack[#stack + 1] = st
    local skip = h[1] and h[1](args)
    stack[#stack] = nil
    if skip ~= "skip" then r = f(args) end
    if h[2] then stack[#stack + 1] = st r = h[2](r) stack[#stack] = nil end
    return r
end
---- its window: the list is made for a thing, put in order, and has one line for each option
local RANK, WORDS, PICTURES = { [0] = 1, [1] = 2, [2] = 3, [3] = 4, [7] = 8, [8] = 10, [10] = 11, [6] = 13, [12] = 5 }, { [0] = "Use", "Equip", "Unequip", "Attach Parts", [6] = "Register Shortcut", [7] = "Craft", [8] = "Examine", [10] = "Discard", [12] = "Sell" }, { [12] = 13 }
local manager = obj("chainsaw.InventoryManager")
local function dictionary(pairs_) local d = obj("dictionary") d.keys, d.on = {}, {} d.does = { ["ContainsKey(chainsaw.ItemCommandType)"] = function(_, k) return d.on[k] ~= nil end, ["get_Item(chainsaw.ItemCommandType)"] = function(_, k) return d.on[k] end,
    ["Add(chainsaw.ItemCommandType, System.Boolean)"] = function(_, k, v) assert(d.on[k] == nil and type(v) == "boolean") d.keys[#d.keys + 1], d.on[k] = k, v end } for _, x in ipairs(pairs_) do d:call("Add(chainsaw.ItemCommandType, System.Boolean)", x[1], x[2]) end return d end
local gui, panel = obj("chainsaw.gui.commandmenu.ItemCommandMenuGui"), obj("chainsaw.AcCommandMenuGuiBehavior")
panel.f._ItemCommandMenuGui = gui
local where, shown = { x = 10, y = 20, z = 0 }, nil
local function spot(t) return obj(t, { get_Position = where, get_DisplaySize = { w = 150, h = 20 } }) end
local function line(k, on, o)
    local l = obj("chainsaw.gui.commandmenu.ItemCommandGui")
    l.m[0x10], l.m[0x14], l.m[0x15], l.m[0x18], l.m[0x1C] = k, on and 1 or 0, (k == 12 or k == 14) and o.n >= 2 and 1 or 0, o.n, o.n
    l.word, l.picture = WORDS[k], PICTURES[k] or k
    l.f._CommandText, l.f._IconTexture, l.f._ItemCommandNumGui = spot("via.gui.Text"), obj("via.gui.Texture", { set_UVPatternNo = function(_, n) l.picture = n end }), obj("num")
    l.f._CommandText.does["set_Message(System.String)"] = function(_, s) l.word = s end
    for _, n in ipairs { "_NumText", "_CursorLeftTex", "_CursorRightTex" } do l.f._ItemCommandNumGui.f[n] = spot("via.gui.Texture") end
    return l
end
local function chosen() return shown[gui.m[0x14] + 1] end
gui.does = { ["get__CurrSelectedCommandGui()"] = chosen, ["addCount(System.Int32)"] = function(_, n) local l = chosen() if l.m[0x15] == 1 and l.m[0x18] + n <= l.m[0x1C] then l.m[0x18] = l.m[0x18] + n sounds[#sounds + 1] = "click" end end,
    ["reduceCount(System.Int32)"] = function(_, n) local l = chosen() if l.m[0x15] == 1 and l.m[0x18] - n > 0 then l.m[0x18] = l.m[0x18] - n sounds[#sounds + 1] = "click" end end }
local function draw(d, o)
    local p = obj("chainsaw.AcCommandMenuGuiBehavior.DrawMenuParam") p.m[0x40], p.m[0x18] = d.a, o.a
    through("chainsaw.AcCommandMenuGuiBehavior.drawMenu", { THREAD, panel, p }, function()
        local all, l = {}, {}
        for i, k in ipairs(d.keys) do all[i] = { k = k, i = i, r = through("chainsaw.InventoryManager.getCommandMenuPriority", { THREAD, manager, k }, function(a) return RANK[a[3]] end) } end
        table.sort(all, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.i < b.i end)
        for i, x in ipairs(all) do l[i] = line(x.k, d.on[x.k], o) end
        shown, gui.f._CommandGuis, gui.m[0x14] = l, list(l), 0
        while l[gui.m[0x14] + 1].m[0x14] == 0 do gui.m[0x14] = gui.m[0x14] + 1 end
    end)
end
local state = obj("chainsaw.ItemWindowGuiState_AttacheCaseSelectCommand", { ["get__CommandMenuGuiBehavior()"] = panel })
local OPTIONS = { [HANDGUN] = { { 8, true }, { 10, true } }, [HERB] = { { 0, true }, { 7, true }, { 8, true }, { 10, true } }, [POWDER] = { { 7, true }, { 8, true }, { 10, true } }, [FLASH] = { { 1, true }, { 6, true }, { 8, true }, { 10, true } }, [KEY] = { { 8, true } }, [PISTOL] = { { 1, true }, { 6, true }, { 8, true } } }
local function open(o)                         -- something is chosen in the case of player 1
    copy.has = {} for _, s in ipairs(one.slots) do copy.has[s.m[0x18]] = s.n end
    local to = obj("enter") to.m[0x18], to.m[0x20] = o.m[0x18], o.m[0x20]
    state.m[0x20] = to.a
    C.menu, sounds = true, {}
    through("chainsaw.ItemWindowGuiState_AttacheCaseSelectCommand.onEnter", { THREAD, state, to }, function()
        local a = obj("args") a.m[0x10], a.m[0x30] = one.a, o.a
        draw(through("chainsaw.InventoryManager.getItemCommandMenu", { THREAD, manager, a }, function() return dictionary(OPTIONS[o.id]) end), o)
    end)
end
local function words() local s = {} for i, l in ipairs(shown) do s[i] = (l.m[0x14] == 0 and "-" or "") .. l.word end return table.concat(s, ", ") end
local function go(what) for i, l in ipairs(shown) do if l.word == what then gui.m[0x14] = i - 1 return end end error("there is no " .. what .. " in " .. words()) end
local function move(way, n) for _ = 1, n or 1 do through("chainsaw.ItemWindowGuiState_AttacheCaseSelectCommand.onMove", { THREAD, state, way }, function() end) end end
local back
local function decide()
    back = nil
    through("chainsaw.ItemWindowGuiState_AttacheCaseSelectCommand.decide", { THREAD, state }, function()
        local l = chosen()
        if l.m[0x14] == 0 then sounds[#sounds + 1] = "no" return end
        if l.m[0x10] == 12 then back = true end                -- what the game does with it in a case: back to it, without a sound
    end)
end
local function run(n) for _ = 1, n or 1 do C.n = C.n + 1 gift.step() end end
local LEFT, RIGHT = 2, 3
local function same(o) return copy.has[o.m[0x18]] == o.n end
---- what is offered
local bullets, herb, gun, key, powder = item(HANDGUN, 30), item(HERB), item(PISTOL), item(KEY), item(POWDER, 1)
one, two = case(60, bullets, herb, gun, key, powder), case(60, item(HANDGUN, 10))
open(bullets) check(words() == "Examine, Give to Ada, Discard", "ammunition: one more option, after Examine: " .. words())
check(shown[2].picture == 14 and shown[1].picture == 8 and shown[3].picture == 10, "with its own picture")
check(shown[2].m[0x18] == 30 and shown[2].m[0x15] == 1, "it starts from all of them, as the game does when something is sold")
check(table.concat(logs, "\n"):find("giving: Give to Ada, its text at 10 20, 150 wide", 1, true) ~= nil, "where its text and its amount are goes to the report, once") local told = #logs open(bullets) check(#logs == told, "and only once")
open(herb) check(words() == "Use, Craft, Examine, Give to Ada, Discard" and gui.m[0x14] == 0, "herbs: " .. words()) open(powder) check(words() == "Craft, Examine, Give to Ada, Discard", "resources: " .. words())
open(gun) check(words() == "Equip, Examine, Register Shortcut", "not weapons: " .. words()) open(key) check(words() == "Examine", "nor what cannot be thrown away")
for _, x in ipairs { { "Ashley", "Give to Ashley" }, { "Luis", "Give to Luis" }, { "Leon", "Give to Player 2" } } do cast.now = { name = x[1] } open(bullets) check(shown[2].word == x[2], "with the name of who player 2 is now: " .. shown[2].word) end
cast.now = nil open(bullets) check(shown[2].word == "Give to Player 2", "with the look of player 1 there is no name that tells them apart") check(gift.called(1) == "Give to Player 1", "nor the other way round")
cast.now = { name = "Ada" } check(gift.called(1) == "Give to Leon", "and in the case of player 2, the one of player 1: " .. gift.called(1)) kind = 380000 cast.now = { name = "Luis" } check(gift.called(1) == "Give to Ada", "whoever it is") kind = 5 check(gift.called(1) == "Give to Player 1", "or the player, if it is not known") kind, cast.now = 100000, { name = "Ada" }
C.p2 = nil open(bullets) check(words() == "Examine, Discard", "without player 2 nothing is there") C.p2, C.armed = p2, nil open(bullets) check(words() == "Examine, Discard", "nor until it has a case of its own") C.armed, S.stage = true, "waiting" open(bullets) check(words() == "Examine, Discard", "nor while it is on its way") S.stage = "ready"
local mine = two two = one open(bullets) check(words() == "Examine, Discard", "nor if both had the same case") two = mine
---- how many, and doing it
open(bullets) go "Give to Ada" move(LEFT, 3) check(chosen().m[0x18] == 27, "left: one less each time") move(RIGHT) check(chosen().m[0x18] == 28, "right: one more") move(RIGHT, 9) check(chosen().m[0x18] == 30, "never more than there are") move(LEFT, 99) check(chosen().m[0x18] == 1, "nor less than one")
move(RIGHT, 9) go "Examine" move(LEFT, 2) check(shown[2].m[0x18] == 10, "over another option left and right do nothing") move(0) move(1) check(shown[2].m[0x18] == 10, "and up and down are left to the game")
go "Give to Ada" sounds = {} decide()
check(bullets.n == 20 and two.sum(HANDGUN) == 20 and #two.slots == 1 and same(bullets), "10 of them: out of one case and into the other, joined with the ones it had; the window knows how many are left")
check(back and #sounds == 1 and sounds[1] == 0x536a8a26 and sounds.shook == 0x536a8a26, "with the sound of the game, and back to the case")
run(3) check(#seen == 0, "player 2 cannot see it while the menu is open") C.menu = nil run() check(seen[1] == "2: 101 x 10" and #seen == 1, "and then it is told, once: " .. seen[1]) run(5) check(#seen == 1, "that is all")
check(C.found == true, "the case of player 2 is kept as it is now")
open(bullets) go "Give to Ada" decide() check(one.sum(HANDGUN) == 0 and two.sum(HANDGUN) == 40 and not copy.has[bullets.m[0x18]], "all of them: they are not in the case nor in the window any more")
open(powder) go "Give to Ada" move(LEFT, 2) check(chosen().m[0x18] == 1 and chosen().m[0x15] == 0, "of one there is nothing to choose") decide() check(one.sum(POWDER) == 0 and two.sum(POWDER) == 1, "and it is given")
open(herb) go "Give to Ada" decide() check(one.sum(HERB) == 0 and two.sum(HERB) == 1, "a herb") C.menu = nil seen = {} run(3) check(#seen == 3, "each thing is told")
local flash = item(FLASH, 3) one.put(flash) open(flash) check(words() == "Equip, Examine, Give to Ada, Discard, Register Shortcut", "grenades: " .. words()) go "Give to Ada" move(LEFT) decide() check(flash.n == 1 and two.sum(FLASH) == 2 and same(flash), "two of three")
open(flash) go "Discard" decide() go "Examine" decide() check(flash.n == 1 and two.sum(FLASH) == 2 and not back, "the other options do what they did")
---- without room
local more = item(HANDGUN, 40)
one, two = case(60, more), case(6, gun) open(more) check(words() == "Examine, -Give to Ada, Discard", "without room it is there, but it cannot be chosen: " .. words()) go "Give to Ada" decide() check(more.n == 40 and sounds[1] == "no" and not back, "and nothing happens")
one, two = case(60, more), case(2, item(HANDGUN, 35)) open(more) check(words() == "Examine, Give to Ada, Discard", "with room in a pile it can") go "Give to Ada" decide() check(more.n == 25 and two.sum(HANDGUN) == 50 and same(more), "what does not fit stays where it was")
two = case(60) open(more) go "Give to Ada" two = case(1, item(POWDER)) decide() check(more.n == 25 and sounds[1] == 0xd35bf328, "if the room is gone in the meantime, nothing is lost")
one, two = case(60, more), case(60) more.n = 50 open(more) go "Give to Ada" decide() check(two.sum(HANDGUN) == 50 and #two.slots == 1, "a whole pile")
---- the merchant uses the same list, and there that option is its own
local d, sold = dictionary({ { 8, true }, { 12, true } }), item(HANDGUN, 5)
draw(d, sold) check(words() == "Sell, Examine" and shown[1].picture == 13, "at the merchant Sell is Sell, in its place: " .. words())
THREAD = 8 through("chainsaw.ItemWindowGuiState_AttacheCaseSelectCommand.onEnter", { 9, state, 0 }, function() draw(d, sold) check(words() == "Sell, Examine", "also if another list is being made at the same time") end) THREAD = 7
---- if the game closes the first time
files[FILE] = nil fresh() one, two = case(60, item(HANDGUN, 9)), case(60)
open(one.slots[1]) check(files[FILE].trying == "list 2", "the first time it is noted") run(299) check(files[FILE].trying == "list 2", "for a while") run(2) check(files[FILE].trying == nil and files[FILE].fine["list 2"] == true, "and then that it went well")
go "Give to Ada" move(LEFT, 2) decide() check(files[FILE].trying == "give 2", "and the same with giving") run(302) check(files[FILE].fine["give 2"] == true and files[FILE].trying == nil, "too") local kept = files[FILE] open(one.slots[1]) go "Give to Ada" decide() check(files[FILE] == kept, "then no more")
files[FILE] = { version = 1, trying = "give 2", fine = { ["list 2"] = true } } logs = {} fresh() one = case(60, item(HANDGUN, 9))
check(logs[1]:find("^@Giving things to the other player is left out this time") ~= nil and files[FILE].trying == nil, "if it closed, it says so and it is left out this time") open(one.slots[1]) check(words() == "Examine, Discard", "the list is as the game has it")
fresh() open(one.slots[1]) check(words() == "Examine, Give to Ada, Discard", "and the next time it is tried again")
files[FILE] = nil fresh()
do local d = dictionary { { 8, true }, { 12, true }, { 10, true } } gift.list = d.a draw(d, one.slots[1]) gift.list = nil end
check(shown[2].word == "Give to Leon" and files[FILE].trying == "list 1", "the list of player 2 is noted as well, the first time") run(302) check(files[FILE].trying == nil and files[FILE].fine["list 1"] == true, "and when it went well")
files[FILE] = { version = 0, trying = "give 2" } fresh() open(one.slots[1]) check(words() == "Examine, Give to Ada, Discard", "what was noted by another version does not count")
print("RESULT: giving works, " .. checks .. " checks")
