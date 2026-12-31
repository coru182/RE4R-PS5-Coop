-- What is for both players: what one picks up, the weapons player 1 finds, buys or improves, and how much enemies take. On its
-- own, with made-up cases that keep the rules of the ones of the game.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local checks = 0
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end checks = checks + 1 print("ok   " .. what) end
local mem, at = {}, 0x1000
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword = O.read_qword
function O:read_byte(i) return (self.m[i] or 0) & 0xFF end
function O:write_dword(i, v) self.m[i] = v end
O.write_qword = O.write_dword
function O:add_ref() self.refs = (self.refs or 0) + 1 return self end
function O:get_address() return self.a end
function O:get_type_definition()
    local o = self
    return { get_full_name = function() return o.type end, is_a = function(_, t) return t == "chainsaw.EnemyHeadUpdater" and o.type:find("^chainsaw%.Ch1") ~= nil end }
end
function O:call(n, ...)
    local f = self.does[n]
    if f == nil then f = self.does[n:match("^[%w_]+")] end
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
---- things: kind, cells, how many in a pile
local HANDGUN, HERB, POWDER, FLASH, RUBY, COIN, PISTOL, SHOTGUN, RIFLE, KNIFE = 101, 201, 401, 701, 901, 1001, 501, 502, 503, 601
local THINGS = { [HANDGUN] = { 1, 2, 50 }, [HERB] = { 2, 2, 1 }, [POWDER] = { 4, 1, 10 }, [FLASH] = { 7, 2, 1 }, [RUBY] = { 9, 1, 1 }, [COIN] = { 10, 1, 999 }, [PISTOL] = { 5, 6, 1 }, [SHOTGUN] = { 5, 16, 1 }, [RIFLE] = { 5, 18, 1 }, [KNIFE] = { 6, 3, 1 } }
local serial = 0
local function levels(...)                      -- the object with what was improved in a weapon: three lists of objects with numbers
    local l = obj("chainsaw.CustomLevelInWeapon")
    l.numbers = { ... }
    for i, k in ipairs({ 0x18, 0x20, 0x28 }) do
        local list, all = obj("list"), obj("array")
        l.m[k], list.m[0x10] = list.a, all.a
        list.m[0x18], all.m[0x1C] = 1, 4
        local x = obj("level") x.m[0x14], x.m[0x18] = i, l.numbers[i] or 0
        all.m[0x20] = x.a
    end
    return l
end
local function item(id, n, from)
    local d = assert(THINGS[id], id)
    local o = obj((d[1] == 5 or d[1] == 6) and "chainsaw.WeaponItem" or "chainsaw.Item")
    serial = serial + 1
    o.id, o.n, o.m[0x28] = id, n or 1, id
    o.m[0x18], o.m[0x20] = from and from.m[0x18] or serial, from and from.m[0x20] or serial * 7
    o.edge, o.parts = from and from.edge or d[1] == 6 and 1000 or 0, from and from.parts or false
    if o.type == "chainsaw.WeaponItem" then
        o.m[0x58] = levels(table.unpack(from and mem[from.m[0x58]].numbers or { 0, 0, 0 })).a
        o.m[0x60] = from and from.m[0x60] or 0
    end
    o.does = { get_ItemId = id, get_StackMax = d[3], setItemCount = function(s, k) assert(k > 0 and k <= d[3], "a pile of " .. k) s.n = k end, getCopy = function(s) return item(id, s.n, s) end,
        ["isPartsEquipped()"] = function(s) return s.parts end, get_CurrentDurability = function(s) return s.edge end, ["setDurability(System.Int32)"] = function(s, k) s.edge = k end,
        ["onCustomized()"] = function(s) s.told = (s.told or 0) + 1 end, generateItemData = function(s) return item(id, s.n) end }
    return o
end
local function improved(o, ...) o.m[0x58] = levels(...).a end
local function case(cells, ...)
    local body, list, all = obj("chainsaw.gui.inventory.CsInventory"), obj("list"), obj("array")
    local c = obj("chainsaw.CsInventoryController") c.slots = {} c.m[0xA0], body.m[0x38], list.m[0x10] = body.a, list.a, all.a
    local function used() local n = 0 for _, s in ipairs(c.slots) do n = n + THINGS[s.id][2] end return n end
    local function show() for i, s in ipairs(c.slots) do local x = obj("slot") x.m[0x10] = s.a all.m[0x20 + (i - 1) * 8] = x.a end list.m[0x18], all.m[0x1C] = #c.slots, #c.slots end
    function c.put(o) if used() + THINGS[o.id][2] > cells then return false end c.slots[#c.slots + 1] = o show() return true end
    function c.take(o) for i, s in ipairs(c.slots) do if s == o then table.remove(c.slots, i) show() return end end end
    function c.sum(id) local n = 0 for _, s in ipairs(c.slots) do if s.id == id then n = n + s.n end end return n end
    function c.with(id) local out = {} for _, s in ipairs(c.slots) do if s.id == id then out[#out + 1] = s end end return out[1], #out end
    c.size = 0
    c.does = { get_CurrInventorySize = function() return c.size end, ["changeSize(chainsaw.AttacheCaseSize, System.Boolean)"] = function(_, k, more) assert(more == true) if k <= c.size then return false end cells, c.size = cells + (k - c.size) * 20, k return true end,
        ["getItemCountSum(chainsaw.ItemID)"] = function(_, id) return c.sum(id) end, ["pickupItem(chainsaw.Item)"] = function(_, o) return c.put(o) end,
        ["add(chainsaw.Item, chainsaw.InventorySlotType)"] = function(_, o)
            for _, s in ipairs(c.slots) do if s.id == o.id then local k = math.min(o.n, THINGS[s.id][3] - s.n) s.n, o.n = s.n + k, o.n - k end end
            if o.n > 0 then c.put(item(o.id, o.n)) end
        end }
    for _, x in ipairs { ... } do assert(c.put(x)) end
    show()
    return c
end
---- the game
local logs, said, hooks, files, seen, notes, equipped = {}, {}, {}, {}, {}, {}, {}
local storage, one, two = {}, nil, nil
local function context(group, index, name) local id = obj("chainsaw.ContextID", { get_Group = group, get_Index = index }) return obj(name, { get_ID = id }), id end
local function dress(c, get, name)
    c.does.get_HeadUpdater = obj(name, { get_InventoryController = get, get_Equipment = obj("chainsaw.PlayerEquipment", { ["onItemCustomized(System.Guid)"] = function(_, g) equipped[#equipped + 1] = g[0] end }) })
    return c
end
local p1, id1 = context(2, 0, "chainsaw.PlayerBaseContext") dress(p1, function() return one end, "chainsaw.PlayerHeadUpdater")
local p2, id2 = context(2, 9, "chainsaw.PlayerBaseContext") dress(p2, function() return two end, "chainsaw.PlayerHeadUpdater")
local _, id3 = context(3, 1, "chainsaw.CharacterContext")
local logger = obj("chainsaw.ActivityLogManager", { ["requestLog(chainsaw.gui.LogRequestBase, System.Boolean)"] = function(_, r, last) assert(last == false) seen[#seen + 1] = "1: " .. r.id .. " x " .. r.n end })
local C = { n = 1000, set = {}, two = {}, one = {}, p1 = p1, p2 = p2, armed = true, play = true, head = 77, head1 = 78, bag = { gone = {} }, board = { say = function(t, _, p) said[#said + 1] = p .. ": " .. t.en assert(t.es) end },
    twin = { got = function(id, n) seen[#seen + 1] = "2: " .. id .. " x " .. n return true end, on = function() return true end }, remember = function() logs[#logs + 1] = "remembered" end }
local S = { stage = "ready" }
local env = setmetatable({ C = C, S = S, min = math.min, max = math.max, abs = math.abs, GROUP = 2, INDEX = 9, ITEMS = 0x38, addr = function(o) return o and o.a or 0 end, log = { info = function(s) logs[#logs + 1] = s end },
    node = function(o, k) local q = o:read_qword(k) return q ~= 0 and mem[q] or nil end, single = function(n) return n == "chainsaw.ActivityLogManager" and logger or nil end, thread = { get_hook_storage = function() return storage end },
    try = function(_, f, ...) return f(...) end, ValueType = { new = function() return { write_qword = function(g, k, v) g[k] = v end } end },
    json = { load_file = function(n) return files[n] end, dump_file = function(n, t) files[n] = t end },
    sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_ptr = function(p) return p end, to_int64 = function(p) return p end, to_managed_object = function(p) return type(p) == "table" and p or mem[p] end, hook = function(m, a, b) hooks[m] = { a, b or function() end } end,
        create_instance = function(t) assert(t == "chainsaw.gui.ItemGetLogRequest") return obj(t, { [".ctor(System.Int32, chainsaw.ItemID, chainsaw.gui.LogOwnerType, chainsaw.StatusEffectID)"] = function(o, n, id) o.n, o.id = n, id end }) end,
        find_type_definition = function(t) return { get_method = function(_, m)
            if m:find("getItemType", 1, true) then return { call = function(_, _, id) return (THINGS[id] or { 0 })[1] end } end
            if m:find("constructPurchaseItem", 1, true) then return { call = function(_, _, id, n) return item(id, n) end } end
            return t .. "." .. m:match("^[%w_]+")
        end } end } }, { __index = _G })
local function global(t) return (t:gsub("^local ", "")) end
assert(load(global(part("local CASE_BODY", "\n")) .. "\n" .. global(part("local function contents(ctl)", "-- getItemList() and getItems()")) .. part("function C.slots(body)", "\nend", "\nend\n"), "case", "t", env))()
env.loot = assert(load(part("local loot = {", "sdk.hook(sdk.find_type_definition(\"chainsaw.InventoryControllersInfo\")", " return loot"), "loot", "t", env))()
local loot = env.loot
loot.SHOP = env.sdk.find_type_definition("x"):get_method("constructPurchaseItem")
loot.note = function(s) notes[#notes + 1] = s end
assert(load(part("C.USUAL, C.set = ", "\n"), "usual", "t", env))()
assert(load(part("-- What is found, for both", "-- Healing: holding the button"), "both", "t", env))()
local both, PICKED = C.both, assert(hooks["chainsaw.InventoryControllersInfo.onPickupedItemBase"])[1]
local function start(a, b) one, two, C.bag.gone, C.menu, C.bag.on, C.two = a, b, {}, nil, nil, {} for k, v in pairs(C.USUAL) do C.set[k] = v end both.due, both.full, both.done, both.edge, both.look = {}, {}, {}, {}, nil logs, said, seen, notes, equipped = {}, {}, {}, {}, {} end
local function run(n) for _ = 1, n or 1 do C.n = C.n + 1 both.step() end end
local function text() return table.concat(logs, "\n") end
check(C.USUAL.share == false and C.USUAL.guns == true and C.USUAL.enemies == 100 and C.USUAL.alone == 30, "what each option starts with")
---- each their own
start(case(60, item(HANDGUN, 10)), case(60))
PICKED({ 7, 0, id1, HANDGUN, 10 }) run(3) check(two.sum(HANDGUN) == 0 and #seen == 0, "each their own: what player 1 picks up is only for player 1")
local drop = item(HANDGUN, 12) drop.left = 12 drop.does.getCount = function(d) return d.left end drop.does.addCount = function(d, n, now) assert(now == true) d.left = d.left + n end
check(loot.take(drop, HANDGUN) == true and two.sum(HANDGUN) == 12 and drop.left == 0, "player 2 takes what is on the ground") run(3) check(one.sum(HANDGUN) == 10, "and only for itself")
---- for both
start(case(60, item(HANDGUN, 10)), case(60)) C.set.share = true
PICKED({ 7, 0, id1, HANDGUN, 10 }) check(two.sum(HANDGUN) == 0, "not in the middle of what the game is doing") run()
check(two.sum(HANDGUN) == 10 and one.sum(HANDGUN) == 10 and seen[1] == "2: 101 x 10", "for both: as much for player 2, and it is announced on its half")
run(5) check(two.sum(HANDGUN) == 10 and #seen == 1, "once")
drop.left = 12 loot.take(drop, HANDGUN) run() check(two.sum(HANDGUN) == 22 and one.sum(HANDGUN) == 22 and seen[2] == "2: 101 x 12" and seen[3] == "1: 101 x 12", "what player 2 picks up is for player 1 too, with the line of the game")
for _, id in ipairs({ HERB, POWDER, FLASH }) do PICKED({ 7, 0, id1, id, 1 }) run() check(two.sum(id) == 1, "also " .. loot.name(id)) end
PICKED({ 7, 0, id1, POWDER, 25 }) run() check(two.sum(POWDER) == 26, "more than what goes in one pile")
for _, id in ipairs({ RUBY, COIN, PISTOL }) do PICKED({ 7, 0, id1, id, 1 }) end run(3) check(#both.due == 0 and two.sum(RUBY) + two.sum(COIN) + two.sum(PISTOL) == 0, "not treasure, money nor weapons")
PICKED({ 7, 0, id3, HANDGUN, 5 }) PICKED({ 7, 0, id2, HANDGUN, 5 }) check(#both.due == 0, "nor what somebody else picks up")
C.menu = true PICKED({ 7, 0, id1, HANDGUN, 5 }) run(9) check(two.sum(HANDGUN) == 22, "it waits while a menu is open") C.menu = nil run() check(two.sum(HANDGUN) == 27, "and comes after")
C.bag.on = true PICKED({ 7, 0, id1, HANDGUN, 5 }) run(9) check(two.sum(HANDGUN) == 27, "and while player 2 has its case open") C.bag.on = nil run() check(two.sum(HANDGUN) == 32, "then too")
start(case(60), case(1)) C.set.share = true PICKED({ 7, 0, id1, HANDGUN, 5 }) run() check(two.sum(HANDGUN) == 0 and notes[1] == "No room in the case" and #seen == 0, "without room player 2 is told")
start(case(1), case(60)) C.set.share = true both.owe(1, HANDGUN, 5) run() check(#notes == 0 and #seen == 0, "and nobody is told that something came for player 1 when it did not")
C.armed = nil PICKED({ 7, 0, id1, HANDGUN, 5 }) check(#both.due == 0, "nothing without the case of player 2") both.owe(2, HANDGUN, 1) run() check(#both.due == 0, "and what was owed is forgotten when it leaves") C.armed = true
---- weapons
local pistol, knife = item(PISTOL), item(KNIFE)
local function twins() return case(60, item(PISTOL, 1, pistol), item(KNIFE, 1, knife)) end
start(case(60, pistol, knife), twins()) run(300) check(#two.slots == 2 and both.guns == 0 and both.better == 0 and not files["re4coop_weapons.json"], "the same weapons: nothing to do")
local shotgun = item(SHOTGUN) one.put(shotgun) run(121)
check(files["re4coop_weapons.json"].trying == true, "the first time is written down")
local got, n = two.with(SHOTGUN) check(n == 1 and got ~= shotgun and got.m[0x18] == shotgun.m[0x18] and got.m[0x20] == shotgun.m[0x20] and seen[1] == "2: 502 x 1", "a new weapon of player 1: player 2 has a copy, and it is announced")
run(400) check(select(2, two.with(SHOTGUN)) == 1, "one")
check(files["re4coop_weapons.json"].trying == nil and files["re4coop_weapons.json"].good == true, "and that it went well, once it is known")
two.does["pickupItem(chainsaw.Item)"] = function(_, o) o.m[0x18] = 12345 return two.put(o) end one.put(item(RIFLE)) one.m.x = 1 run(700) check(select(2, two.with(RIFLE)) <= 1, "one too if the game gave it another identifier")
two.take(got) C.bag.gone[shotgun.m[0x18] .. " " .. shotgun.m[0x20]] = true run(300) check(select(2, two.with(SHOTGUN)) == 0, "thrown away, it does not come back")
start(case(60, pistol, knife, item(RIFLE)), case(25, item(PISTOL, 1, pistol), item(KNIFE, 1, knife), item(POWDER, 5))) run(300)
check(#two.slots == 3 and #said == 1 and said[1]:find("^2: No room"), "without room player 2 is told once: " .. said[1])
C.bag.on = true run() two.take((two.with(POWDER))) two.take((two.with(PISTOL))) C.bag.gone[pistol.m[0x18] .. " " .. pistol.m[0x20]] = true C.bag.on = nil run(29) check(#two.slots == 1, "with its case closed again") run(3) check(select(2, two.with(RIFLE)) == 1, "it is tried again")
C.set.guns = false start(case(60, pistol, knife, item(SHOTGUN)), twins()) C.set.guns = false run(300) check(#two.slots == 2, "only if they want to")
local scoped = item(RIFLE) scoped.parts = true start(case(60, pistol, knife, scoped), twins()) C.armt = nil run(200)
check(C.armt and #two.slots == 2 and text():find("remembered", 1, true) and text():find("copied again", 1, true), "a weapon with parts on it: its whole case is copied again, with what is its own") C.armt = nil both.whole = 5 run(300) check(C.armt == nil, "not for ever") both.whole = nil
---- a bigger case
start(case(60, pistol, knife, item(RIFLE)), case(25, item(PISTOL, 1, pistol), item(KNIFE, 1, knife), item(POWDER, 5))) one.size = 1 run(3)
check(two.size == 1 and select(2, two.with(RIFLE)) == 1 and #said == 1 and said[1]:find("as big as", 1, true) ~= nil, "a bigger case of player 1: the one of player 2 is as big, and then what is new fits: " .. said[1])
run(300) check(#said == 1, "it is said once") two.size = 2 run(300) check(two.size == 2 and #said == 1, "never smaller") one.size = 3 C.set.guns = false run(300) check(two.size == 2, "it goes with the option for new weapons") C.set.guns = true run(130) check(two.size == 3, "and comes with it")
---- improved
start(case(60, pistol, knife), twins()) run(130)
local his = two.with(PISTOL)
C.menu = true improved(pistol, 2, 1, 0) pistol.m[0x60] = 3 run(20) check(mem[his.m[0x58]].numbers[1] == 0, "improved at the merchant") C.menu = nil run(29) check(mem[his.m[0x58]].numbers[1] == 0 and #said == 0, "not yet") run(3)
local l = mem[his.m[0x58]]
check(l.numbers[1] == 2 and l.numbers[2] == 1 and his.m[0x60] == 3 and l ~= mem[pistol.m[0x58]] and l.refs == 1, "player 2 has the same levels, and they are its own")
check(his.told == 1 and equipped[1] == his.m[0x18] and #equipped == 1 and #said == 1, "the weapon in its hand is told, and so is player 2: " .. said[1])
check(two.with(PISTOL) == his and #two.slots == 2, "it is the same weapon") run(400) check(#said == 1 and both.better == 1, "once")
---- repaired
local dagger = two.with(KNIFE) knife.edge, dagger.edge = 400, 100 run(130) check(dagger.edge == 100, "each one wears its own knife") knife.edge = 1000 C.menu = true run() C.menu = nil run(40) check(dagger.edge == 1000, "repaired at the merchant, both are")
knife.edge = 300 run(130) dagger.edge = 200 run(200) check(dagger.edge == 200, "and they wear again")
C.two.down = true one.put(item(SHOTGUN)) run(300) check(select(2, two.with(SHOTGUN)) == 0, "not while player 2 is down") C.two.down = nil run(130) check(select(2, two.with(SHOTGUN)) == 1, "then yes")
C.arsenal = true one.put(item(RIFLE)) run(300) check(select(2, two.with(RIFLE)) == 0, "nor in the build with test weapons") C.arsenal = nil
---- the game closed while it was done
both.good, both.note, both.off = nil, nil, nil files["re4coop_weapons.json"] = { version = both.VERSION, good = true } start(case(60, pistol, knife, item(SHOTGUN)), twins()) run(300) check(#two.slots == 3 and files["re4coop_weapons.json"].good, "seen to work before: nothing to write down")
both.good, both.note, both.off = nil, nil, nil files["re4coop_weapons.json"] = { version = both.VERSION - 1, trying = true } start(case(60, pistol, knife, item(SHOTGUN)), twins()) run(300) check(#two.slots == 3, "what was noted by another version does not count") run(300)
both.good, both.note, both.off = nil, nil, nil files["re4coop_weapons.json"] = { version = both.VERSION, trying = true } start(case(60, pistol, knife, item(SHOTGUN)), twins()) run(300)
check(#two.slots == 2 and both.off and text():find("left out this time", 1, true), "if the game closed the first time, it is left out")
---- enemies
assert(load("local hurt = { } " .. part("-- Two players are twice the shots", "-- Deadly attacks ask for the death directly"), "enemies", "t", env))()
local BEFORE, AFTER = table.unpack(hooks["chainsaw.CharacterHeadUpdater.onHitDamage"])
local villager, ashley, leon = obj("chainsaw.Ch1c0z0HeadUpdater"), obj("chainsaw.PartnerHeadUpdater"), obj("chainsaw.PlayerHeadUpdater")
local function hit(who, d, kills) local i = obj("chainsaw.HitController.DamageInfo") i.m[0x88], i.m[0xCD] = d, kills and 1 or 0 storage = {} BEFORE({ 7, who, i }) local took = i.m[0x88] AFTER(0) return took, i.m[0x88] end
C.set.enemies = 100 check(hit(villager, 100) == 100, "enemies as they are")
C.set.enemies = 200 local a, b = hit(villager, 100) check(a == 50 and b == 100, "twice as tough: half of the health, and whoever looks at the hit later sees the one it was")
C.set.enemies = 150 check(hit(villager, 100) == 67, "tougher")
check(hit(villager, -100) == 67 and hit(villager, 0xFFFFFF9C) == 67, "whatever its sign is")
check(hit(villager, 100, true) == 100, "a hit that is the last one stays so")
check(hit(villager, 1) == 1 and hit(villager, 0) == 0 and hit(villager, 2) == 1, "a hit never becomes nothing")
check(hit(ashley, 100) == 100 and hit(leon, 100) == 100, "only enemies")
C.head = nil check(hit(villager, 100) == 100, "and only while player 2 is playing") C.head = 77
---- getting up alone
local stood, tried = nil, 0
env.hurt, env.LIFT, env.REACH, env.NO_DAMAGE, env.bring, env.crouch = {}, 2, 3, 0x19, function() tried = tried + 1 end, function() end
O.write_byte = O.write_dword
env.apart = function() return true end env.lifting = function() return false end env.name = function() return "player 2" end env.get_up = function(_, _, _, why) stood = why end
local wait = assert(load(part("local function wait_for_help(", "local function health()", " return wait_for_help"), "wait", "t", env))()
local function lie(s) stood = nil local me = { hp = obj("chainsaw.HitPoint"), t = 0, near = 0 } for i = 1, s * 10 do wait(me, p2, C.one, 0.1) if stood then return i / 10 end end end
C.set.alone = 30 local t = lie(100) check(t and math.abs(t - 30) < 0.3 and stood == "alone", "down and alone: up after 30 s")
C.set.alone = 60 t = lie(100) check(t and math.abs(t - 60) < 0.3, "or 60") C.set.alone = 0 check(lie(300) == nil, "or never")
print("RESULT: what is for both players, " .. checks .. " checks")
