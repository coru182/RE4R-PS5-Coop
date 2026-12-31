-- The interface of the game for player 2, on its own, with a made-up game: each player sees its own ammunition, and only
-- when it is the one who aims; what the game asks for player 2 from any thread is done at the end of the frame.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, hooks, logs, errors, storage = {}, 0x10000, {}, {}, {}, {}
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x10000 local o = setmetatable({ a = at, m = {}, f = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_byte, O.read_float = O.read_qword, O.read_qword, O.read_qword
function O:write_qword(i, v) if self.a + i >= 0x7F000000 then mem.out = v else self.m[i] = v end end
O.write_dword, O.write_byte, O.write_float = O.write_qword, O.write_qword, O.write_qword
function O:add_ref() return self end
function O:get_field(n) return self.f[n] end
function O:set_field(n, v) self.f[n] = v if n == "_InventoryController" then self.m[self.case_at] = v.a end end
function O:get_type_definition() local t = self.type return { get_full_name = function() return t end, is_a = function(_, n) return n == "chainsaw.GuiBehaviorBase" and t:find("GuiBehavior$") ~= nil end } end
local thread = 1                                -- the one of the frame; the game may use any other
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
function O:call(n, ...)
    local f = self.does[n:match("^%.?[%w_]+")]
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
---- the game: a count for each kind of panel, one table with a controller for each kind, and cases filed by the kind of character
local case1, case2 = obj("case of player 1"), obj("case of player 2")
local kinds, data, manager = obj("array"), obj("count"), obj("chainsaw.GuiManager")
for k = 0, 200 do local x = obj("kind") kinds.m[0x20 + k * 8] = x.a end
data.m[0x20], manager.m[0x18] = kinds.a, data.a
local function count(k, by) local x = mem[kinds.m[0x20 + k * 8]] x.m[0x18] = (x.m[0x18] or 0) + (by or 0) return x.m[0x18] end
local FIND = "chainsaw.InventoryManager.findInventoryController(chainsaw.InventoryManager.GetInventoryKey, chainsaw.InventoryControllerBase)"
local spoil                                     -- as if the hook had missed a call
local function find(t)                          -- any of the two is found by its kind, which is the same: the game gives the one of player 1
    mem.out = nil
    local h = hooks[FIND] if spoil then hooks[FIND] = nil end
    run(FIND, { t, 0x9, 0x8, 0x7F000000 }, function() mem.out = case1.a return 1 end)
    hooks[FIND] = h
    return mem.out
end
local function told(m, b) return hooks["chainsaw.GuiBehaviorBase." .. m][1]({ 7, b.a }) == "skip" end
local function opens(b) if b.m[0x8C] ~= 6 then return end b.m[0x8C] = 0 if not told("<onInstantiated>b__204_0", b) then count(b.k, 1) end end
local function closes(b) if b.m[0x8C] == 6 then return end b.m[0x8C] = 6 if not told("<onInstantiated>b__204_1", b) then count(b.k, -1) end end
local function destroyed(b) told("onDestroy", b) if b.m[0x8C] ~= 6 then count(b.k, -1) end end
local PANELS = { [93] = "chainsaw.VitalGuiBehavior", [77] = "chainsaw.RemainingBulletGuiBehavior", [103] = "chainsaw.KnifeHudGuiBehavior", [98] = "chainsaw.WeaponShortcut2GuiBehavior", [80] = "chainsaw.ReticleGuiBehavior",
    [35] = "chainsaw.DangerEffectGuiBehavior", [36] = "chainsaw.DangerContinuousGuiBehavior", [37] = "chainsaw.DamageHudGuiBehavior" }
local layer, effects = obj("chainsaw.posteffect.DamageLayer"), obj("chainsaw.posteffect.PostEffectController")      -- a flash of the picture of camera 1
layer.m[0x94], effects.m[0xB8] = 4, layer.a
local function controller(k)
    local gui = obj("via.gui.GUI", { get_Ready = true, get_Valid = true, get_RenderOutputID = function(o) return o.out or 1 end, set_RenderOutputID = function(o, v) o.out = v end, get_View = false })
    local b = obj(PANELS[k] or "chainsaw.OtherGuiBehavior") b.k, b.m[0x8C], b.m[0x220] = k, 6, effects.a
    local go = obj("via.GameObject", { get_Components = { get_elements = function() return { gui, b } end }, get_DrawSelf = true })
    go.parts = { ["via.gui.GUI"] = gui }
    local ref = obj("ref", { get_Target = go }) local e = obj("entry") e.f["<PoolObjectRef>k__BackingField"] = ref
    local items, list = obj("array"), obj("list") items.m[0x20], list.m[0x10], list.m[0x18] = e.a, items.a, 1
    local c = obj("chainsaw." .. k .. "GuiControlBehavior", { updateProcess = function() end, get_GameObject = obj("via.GameObject", { get_Folder = false }) })
    c.m[0x88], c.m[0x50], c.b = list.a, 1, b
    c.f._Prefab = obj("mould", { get_Path = "Gui.pfb" })
    return c
end
local table1 = obj("table") table1.of = {} manager.m[0x70] = table1.a
for _, k in ipairs { 93, 77, 103, 98, 80, 44, 21, 87, 100, 101, 35, 36, 37 } do table1.of[k] = controller(k) end
table1.does = { get_Count = 10, ContainsKey = function(t, k) return t.of[k] ~= nil end, get_Item = function(t, k) return t.of[k] end, set_Item = function(t, k, c) t.of[k] = c end, Remove = function(t, k) t.of[k] = nil return true end,
    [".ctor"] = function(t, from) t.of = {} for k, c in pairs(from.of) do t.of[k] = c end end }
local function panel(k) return mem[manager.m[0x70]].of[k].b end          -- where the game opens a panel: in the table that is in place
local function gun(case) return case == case2.a and "two" or "one" end
local function draws(b, who) opens(b) b.shows = who if b.k == 35 then run("chainsaw.DangerEffectGuiBehavior.draw", { 1, b.a }, function() layer.m[0x94] = 3 return 1 end) end end
local function health_works()                   -- they show the blood around the screen: with low health, when hit, and while held
    local t = { danger = obj("chainsaw.gui.DangerGuiWork", { onChangeHitPoint = function(w) draws(panel(35), w.of.name) end, onChangeHitPointVital = function(w, v) if v == 2 then draws(panel(35), w.of.name) end end }),
        damage = obj("chainsaw.gui.DamageHudWork", { onChangeHitPoint = function(w) draws(panel(37), w.of.name) end }),
        vital = obj("chainsaw.gui.VitalGuiWork", { onChangeHitPointVital = function(w, v) if v == 4 then draws(panel(93), w.of.name) end end }) }
    function t.watch(p) for _, k in ipairs { "danger", "damage", "vital" } do t[k].of, t[k].m[0x18] = p, p.a end end
    function t.late(p)                          -- once per frame
        for k, on in pairs({ [35] = p.vital == 2, [36] = p.held and p.vital ~= 2 }) do if on then if panel(k).m[0x8C] == 6 then draws(panel(k), p.name) end elseif panel(k).shows == p.name then closes(panel(k)) end end
    end
    return t
end
local function observer(who)                    -- what watches a player: its ammunition shows while there is a reticle, or for a while after a shot
    local work, knife, items, list = obj("chainsaw.gui.RemainingBulletGuiWork"), obj("chainsaw.gui.KnifeHudGuiWork"), obj("array"), obj("list")
    work.case_at, knife.case_at = 0x58, 0x48
    items.m[0x20], items.m[0x28], list.m[0x10], list.m[0x18] = work.a, knife.a, items.a, 2
    local blood = health_works() if who then blood.watch(who) end
    local o = obj("chainsaw.gui.HudGuiObserver", { [".ctor"] = function() end, onSetup = function(s, p) s.of = p blood.watch(p) end, onStart = function() end, onClear = function(s) s.cleared = true end, onDestroy = function(s) s.dead = true end,
        onLateUpdate = function(s)
            assert(not s.dead)
            if not s.started then s.started = true work.m[0x58], knife.m[0x48] = find(s.t or thread), find(s.t or thread) end
            local b = panel(77)
            s.left = math.max(0, (s.left or 0) - 1)
            if count(80) > 0 or s.left > 0 then opens(b) b.shows = gun(work.m[0x58]) else closes(b) end
            blood.late(s.of or who)
        end, onNotify = function(s, x) assert(x.type == "chainsaw.gui.GuiObserverNotify_OnReload") s.left = 60 end })
    o.m[0x38], o.work, o.knife, o.blood = list.a, work, knife, blood
    return o
end
---- the mod
local made = {}
local case, head = case2, obj("head", { get_InventoryController = function() return case end })
local STATE = 0x270
local p2, p1 = obj("player 2", { get_HeadUpdater = head, get_ID = false }), obj("player 1") p1.name, p2.name = "one", "two"
local cam = { on = true }
local C = { n = 1000, set = {}, two = {}, bag = {}, p2 = p2, armed = true, play = true, body = 0x55, head = head.a }
local env = setmetatable({ C = C, cam = cam, min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, PLAIN = {}, STORE = { get_method = function(_, m) return "chainsaw.InventoryManager." .. m end },
    log = { info = function(s) logs[#logs + 1] = s end }, json = { load_file = function() return nil end, dump_file = function() end },
    addr = function(o) return o and o.a or 0 end, hold = function(o) return o end, node = function(o, i) return mem[o:read_qword(i)] end, comp = function(go, n) return go.parts[n] end,
    single = function(n) return n == "chainsaw.GuiManager" and manager or nil end, thread = { get_hook_storage = function() return storage end },
    try = function(n, f, ...) local ok, a = pcall(f, ...) if not ok then errors[#errors + 1] = n .. ": " .. tostring(a) end return a end,
    sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_int64 = function(p) return p or 0 end, to_ptr = function(p) return p end, to_managed_object = function(p) return mem[p] end, typeof = function(n) return n end,
        create_instance = function(n) if n:find("Dictionary") then local d = obj("table", table1.does) return d end local o = n:find("Hud") and observer() or obj(n, { [".ctor"] = function() end, onSetup = function() end, onStart = function() end, onClear = function() end, onDestroy = function() end, onLateUpdate = function() end }) made[#made + 1] = o return o end,
        find_type_definition = function(t) return { get_method = function(_, m)
            if t == "via.GameObject" and m:find("^create") then return { call = function() return obj("via.GameObject", { get_Valid = true, createComponent = function(_, n) local c = controller(tonumber(n:match("chainsaw%.(%d+)"))) return c end }) end } end
            if t == "via.GameObject" then return { call = function(_, _, go) end } end
            return t .. "." .. m
        end } end, hook = function(m, a, b) hooks[m] = { a, b } end } }, { __index = _G })
local loot = { case = function() return case end, OWN = {}, ITEM = 0x190, ID = 0x28, WHO = 0x10, name = function() return "Ammunition" end }
env.loot = loot
assert(load(part("loot.lent = {}", "-- What player 2 carries is not in the saves of the game"), "case", "t", env))()
assert(load(part(";(function()\nlocal twin = { list = {}", "twin.INPUT_HEAD, twin.STATE =", " twin.lights = { step = function() end } twin.STATE = 0x270 twin.reticle, twin.tell, twin.open_shortcuts, twin.after_shortcuts = function() end, function() end, function() end, function() end end)()"), "twin", "t", env))()
local twin = C.twin
env.twin, env.pane, env.PHASE, env.say = twin, {}, 0x8C, function() end
assert(load(part("pane.own, pane.kept_out = {}, 0", "local function count(k)"), "count", "t", env))()
twin.main = true
local eyes1 = observer(p1) eyes1.t = 5          -- player 1 is watched from another thread
local function wants(k, on) if on then opens(k) else closes(k) end end
local aims1, aims2 = false, false
local function frames(n) for _ = 1, n do
    C.n = C.n + 1
    wants(table1.of[80].b, aims1) eyes1:call("onLateUpdate", 0.016)
    twin.step()
    if twin.state == "on" then twin.with("aim", function() wants(panel(80), aims2) end) end
end end
frames(60)
check(twin.state == "on" and #errors == 0 and manager.m[0x70] == table1.a, "it is set up, and the table of the game is where it was: " .. tostring(errors[1]))
local one, two = table1.of[77].b, twin.list[77].c.b
local notice = obj("chainsaw.gui.GuiObserverNotify_OnReload")
local function loads(what, m, who, t)           -- an action of the game: it tells the interface of player 1, the only one there is for it, from any thread
    local a = obj("chainsaw.PlayerBehaviorTreeAction_" .. what) a.m[0x20] = who
    run(a.type .. "." .. m, { t, a.a }, function() run("chainsaw.gui.HudGuiObserver.onNotify(chainsaw.gui.GuiObserverNotifyBase)", { t, eyes1.a, notice.a }, function() eyes1:call("onNotify", notice) return 1 end) return 1 end)
end
local eye = twin.eyes[1]
check(eye.work.m[0x58] == case2.a and eye.knife.m[0x48] == case2.a and eyes1.work.m[0x58] == case1.a, "each display has the case of its player, whichever thread it runs on")
---- who aims
check(one.m[0x8C] == 6 and two.m[0x8C] == 6, "nobody aims: nothing shows")
aims1 = true frames(2) check(one.m[0x8C] == 0 and one.shows == "one" and two.m[0x8C] == 6, "player 1 aims: its own ammunition, and nothing for player 2")
aims1, aims2 = false, true frames(3) check(one.m[0x8C] == 6 and two.m[0x8C] == 0 and two.shows == "two", "player 2 aims: the other way around")
check(count(80) == 0 and count(77) == 0, "the count of the game has only what is of player 1")
aims1 = true frames(3) check(one.shows == "one" and two.shows == "two" and count(80) == 1 and count(77) == 1, "both at once, each with its own")
aims2 = false frames(3) check(one.m[0x8C] == 0 and two.m[0x8C] == 6 and count(80) == 1, "one of them stops")
aims1 = false frames(3) check(count(80) == 0 and count(77) == 0 and twin.open[80] == 0 and twin.open[77] == 0, "and nothing is left counted")
---- who loads its gun
for i, x in ipairs { { "MFSM_Reload", "onUpdate" }, { "MFSM_ReloadImmediate", "onUpdate" }, { "MFSM_Wp6102Reload", "onUpdate" }, { "RequestReloadGui", "onStart" } } do
    loads(x[1], x[2], head.a, 20 + i) frames(3)
    check(two.m[0x8C] == 0 and two.shows == "two" and one.m[0x8C] == 6, "player 2 presses the button to load, " .. x[1] .. ": its own ammunition comes up, and not the one of player 1") frames(70)
    check(two.m[0x8C] == 6, "and goes away")
    loads(x[1], x[2], 0x4321, 30 + i) frames(3)
    check(one.m[0x8C] == 0 and one.shows == "one" and two.m[0x8C] == 6, "player 1 does: only the one of player 1") frames(70)
end
check(#errors == 0 and twin.loads == 4 and one.m[0x8C] == 6, "without a mistake: " .. tostring(errors[1]))
---- the blood around the screen
local function red(k, who)                      -- whose half has it, and with what is of that player
    local o, m = table1.of[k].b, twin.list[k] and twin.list[k].c.b
    local a, b = o.m[0x8C] ~= 6, m ~= nil and m.m[0x8C] ~= 6
    return who == (a and (b and "both" or "one") or b and "two" or "none") and (not a or o.shows == "one") and (not b or m.shows == "two")
end
check(red(35, "none") and red(36, "none") and red(37, "none"), "both are well: no blood")
p2.vital = 2 frames(3) check(red(35, "two") and layer.m[0x94] == 4, "player 2 has little health: the blood is on its half, and the picture of player 1 does not flash")
p1.vital = 2 frames(3) check(red(35, "both") and layer.m[0x94] == 3, "both: each half has its own, and the picture of player 1 flashes for player 1") layer.m[0x94] = 4
p2.vital = nil frames(3) check(red(35, "one"), "player 2 is cured: only the one of player 1 is left") p1.vital = nil frames(3) check(red(35, "none") and count(35) == 0, "and none, nor anything counted")
p2.held = true frames(3) check(red(36, "two"), "held by an enemy: on its half too") p2.held = nil frames(3)
local function told_of(o, k, m, x) run("chainsaw.gui." .. o.blood[k].type:match("%w+$") .. "." .. m, { 8, o.blood[k].a, x }, function() o.blood[k]:call(m, x) return 1 end) end      -- by the game, from the thread of the one that hits
local mine = twin.eyes[1]
told_of(mine, "damage", "onChangeHitPoint()") check(red(37, "none"), "a hit to player 2 is noted") frames(1) check(red(37, "two"), "and shown on its half")
told_of(eyes1, "damage", "onChangeHitPoint()") check(red(37, "both"), "a hit to player 1 shows at once, on the other half") closes(table1.of[37].b) closes(twin.list[37].c.b)
told_of(mine, "danger", "onChangeHitPointVital(chainsaw.character.Vital)", 2) check(red(35, "none"), "its health gets low in the middle of a frame") p2.vital = 2 frames(1) check(red(35, "two"), "its half gets red") p2.vital = nil frames(2)
told_of(mine, "danger", "onChangeHitPoint()") told_of(mine, "vital", "onChangeHitPointVital(chainsaw.character.Vital)", 4) check(red(35, "none") and red(93, "none"), "also the other two")
frames(1) check(table1.of[35].b.m[0x8C] == 6 and red(93, "two"), "never on the half of player 1") closes(twin.list[93].c.b) closes(twin.list[35].c.b)
twin.list[37].ready = false told_of(mine, "damage", "onChangeHitPoint()") frames(2) check(red(37, "none"), "without a panel of its own there is none") twin.list[37].ready = true
check(count(35) == 0 and count(36) == 0 and count(37) == 0 and #errors == 0, "nothing of player 2 is counted as of the game: " .. tostring(errors[1]))
---- a display that got the case of somebody else
eye.work.m[0x58] = case1.a frames(40)
check(eye.dead and eye.cleared and twin.eyes[1] ~= eye and twin.eyes[1].work.m[0x58] == case2.a, "one with the wrong case is made again")
eye, spoil = twin.eyes[1], true eye.work.m[0x58] = case1.a frames(130)
local ok = twin.eyes[1].work.m[0x58] == case2.a and twin.eyes[1].knife.m[0x48] == case2.a
check(ok and twin.mended == 4, "if it keeps finding the wrong one, it is given to it: " .. tostring(twin.mended)) spoil = nil
local m = twin.mended frames(200) check(twin.mended == m, "and then it is left alone")
case = nil frames(40) check(twin.case == case2.a, "without a case for a moment, nothing changes") case = case2
---- what the game asks for player 2 in the middle of its updates
local seen = {}
local unit = obj("unit", { update = function(o, x) seen[#seen + 1] = { table = manager.m[0x70], doing = twin.doing == o.a, state = p2.m[STATE], x = x, case = find(3) } end })
p2.m[STATE] = 0x100 twin.later(unit, "update(System.Int32)", 5) p2.m[STATE] = 0
check(#seen == 0, "it is noted") frames(1)
check(#seen == 1 and seen[1].table == twin.table and seen[1].doing and seen[1].state == 0x100 and seen[1].x == 5 and seen[1].case == case2.a, "and done with its own table, its case, and what player 2 was doing")
check(manager.m[0x70] == table1.a and twin.doing == nil and p2.m[STATE] == 0 and find(3) == case1.a, "and then everything is as it was") frames(3) check(#seen == 1, "once")
local bad = obj("unit", { update = function() error("something in the game") end }) twin.later(bad, "update()") twin.later(unit, "update()") frames(1)
check(#seen == 2 and #errors == 1 and manager.m[0x70] == table1.a and twin.depth == 0 and loot.asking == nil, "an error in one of them does not stop the others") errors = {}
---- whether there is room for a thing is asked by the game, on its own thread
local drop, act, item = obj("drop"), obj("act"), obj("item") drop.m[0x190], act.m[0x10], item.m[0x28] = item.a, 0x55, 7
run("chainsaw.DropItem.checkEnablePickup", { 4, drop.a, act.a }, function() check(find(4) == case2.a and find(6) == case1.a, "whether there is room is asked to its case, and only by the one who asks") return 1 end)
check(find(4) == case1.a, "and no longer after that")
---- it goes away while something is open
aims2 = true frames(3) check(two.m[0x8C] == 0, "its ammunition is open") local bodies = {} for a, b in pairs(twin.bodies) do bodies[#bodies + 1] = b.b end
C.p2 = nil twin.step() check(twin.state == "off" and next(twin.bodies) == nil, "player 2 leaves") for _, b in ipairs(bodies) do destroyed(b) end
check(count(80) == 0 and count(77) == 0 and next(twin.late) == nil, "the count of the game does not go below what it was")
C.p2, aims2 = p2, false frames(200) check(twin.state == "on" and twin.eyes[1].work.m[0x58] == case2.a and #errors == 0, "it comes back: " .. tostring(errors[1]))
aims2 = true frames(3) check(twin.list[77].c.b.shows == "two" and one.m[0x8C] == 6, "with its own ammunition")
print("RESULT: each player has its own interface")
