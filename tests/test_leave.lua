-- Player 2 leaves, or changes its look, while its body is still asking for a reticle and for the camera of player 1; the
-- hits between players; and the light of controller 2, which tells its health. On their own, with a made-up game.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, hooks, logs, order = {}, 0x1000, {}, {}, {}
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) assert(not self.gone, "it is not there any more") return self.m[i] or 0 end
O.read_dword, O.read_float = O.read_qword, O.read_qword
function O:write_dword(i, v) self.m[i] = v end
function O:add_ref() self.held = true return self end
function O:get_type_definition() return { is_a = function(_, n) return self.kinds ~= nil and self.kinds[n] == true end } end
function O:call(n, ...)
    local f = self.does[n:match("^%.?[%w_]+")]
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
local storage = {}
local C = { n = 100, set = {}, two = {}, board = {}, bag = { close = function(why) order[#order + 1] = "case" end }, lens = { leave = function() order[#order + 1] = "scope" end }, grip = { leave = function() order[#order + 1] = "grip" end }, lamp = { leave = function() order[#order + 1] = "lights" end }, twin = { drop = function() order[#order + 1] = "interface" end } }
local errors = {}
local env = setmetatable({ C = C, min = math.min, max = math.max, abs = math.abs, log = { info = function(s) logs[#logs + 1] = s end }, addr = function(o) return o and o.a or 0 end, hold = function(o) return o and o:add_ref() end,
    managed = function(a) return a and a ~= 0 and mem[a] or nil end, thread = { get_hook_storage = function() return storage end },
    try = function(n, f, ...) local ok, a = pcall(f, ...) if not ok then errors[#errors + 1] = n .. ": " .. tostring(a) end return a end,
    ValueType = { new = function() return obj("via.Color") end },
    sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_int64 = function(p) return p end, to_ptr = function(p) return p end, to_managed_object = function(p) return mem[p] end,
        find_type_definition = function(t) return { get_method = function(_, m) return t .. "." .. m end } end, hook = function(m, a, b) hooks[m] = { a, b } end } }, { __index = _G })
---- leaving
env.S, env.cast, env.go_to, env.manager = { id = 1, stage = "ready" }, { done = function() end, fit = { stop = function() order[#order + 1] = "bones" end }, hip = { stop = function() order[#order + 1] = "hip" end } }, function() end, function() return nil end
C.remember = function() order[#order + 1] = "things" end C.feel = { loosen = function() order[#order + 1] = "triggers" end } C.free_one = function() end
local remove = assert(load(part("local function remove(why)", "local function describe(c)", " return remove"), "remove", "t", env))()
local twin = C.twin env.twin = twin
assert(load(part("twin.INPUT_HEAD, twin.STATE =", "-- What happens in the case of player 2 is told to its watcher"), "reticle", "t", env))()
local ASK, SHOW = hooks["chainsaw.PlayerActionUpdaterInputUnit.procReticleGui"][1], hooks["chainsaw.PlayerActionUpdaterInputUnit.applyGuiParam(chainsaw.ReticleGuiBehavior.OpenParam)"][1]
local function player() local c, h, u = obj("context", { get_HeadUpdater = function(o) return o.h end }), obj("head"), obj("input") c.h, h.m[0x50], u.m[0x18] = h, c.a, h.a c.m[0x270] = 0x100 return c, h, u end
local c1, h1, u1 = player()
check(ASK({ 7, u1.a }) == nil and SHOW({ 7, u1.a }) == nil, "alone, the reticle is the one of always")
local c2, h2, u2 = player()
C.p2, C.head, C.armed = c2, h2.a, true
check(ASK({ 7, u2.a }) == "skip" and twin.asks == 1 and ASK({ 7, u1.a }) == nil and twin.asks == 1, "the one of player 2 is noted and shown by its own interface")
remove("another character")
check(table.concat(order, " ") == "case things scope lights interface triggers bones hip grip", "it leaves in order: " .. table.concat(order, ", "))
check(C.p2 == nil and C.head == nil and C.past.head == h2.a and h2.held, "what is left of it is remembered")
check(ASK({ 7, u2.a }) == "skip" and twin.asks == 1, "its body goes on asking for a few frames: nobody is told")
check(ASK({ 7, u1.a }) == nil, "and player 1 is not bothered")
h2.m[0x50] = 0 check(SHOW({ 7, u2.a }) == "skip" and SHOW({ 7, u1.a }) == nil, "one that was asked for and has no owner any more is left empty")
u2.m[0x18] = 0 check(SHOW({ 7, u2.a }) == "skip" and ASK({ 7, u2.a }) == nil and twin.orphans == 2, "also without a head")
order = {} remove("it left") check(C.past == nil and #errors == 0, "once more with nobody there: " .. tostring(errors[1]))
---- the camera of player 1
C.stolen = 0
local eye, given = {}, {}
local main = obj("chainsaw.MainCameraController", { get_CameraTargetObject = function() return eye.at end })
env.single = function() return obj("system", { get_MainCameraController = main }) end
env.is_p2 = function(c) return c ~= nil and c == eye.second end
assert(load(part('sdk.hook(sdk.find_type_definition("chainsaw.CharacterHeadUpdater")', "---------------------------------------------------------------- the frame player 2 gets a controller"), "camera", "t", env))()
local TAKE = hooks["chainsaw.CharacterHeadUpdater.setCameraController"][1]
local function takes(h, c) local a = { 7, h.a, c or main.a } TAKE(a) return a[3] ~= 0 end
h1.does.get_Context, h2.does.get_Context = c1, c2
check(takes(h1), "player 1 has the camera") eye.second = c2 check(not takes(h2) and C.stolen == 1, "player 2 does not get it while it is being made")
eye.second, C.head = nil, h2.a check(not takes(h2) and takes(h1), "nor while it plays")
C.head, C.past = nil, { head = h2.a } h2.does.get_Context = false
check(not takes(h2) and takes(h1), "nor when it leaves and its body goes away, also with nobody known by its number") check(not takes(h2, 0) and C.stolen == 3, "giving it back is not asking for it")
local b1, b2 = obj("via.GameObject", { get_Valid = true }), obj("via.GameObject", { get_Valid = true })
c1.does.get_BodyGameObject = b1 h1.does.setCameraController = function(o, m) given[#given + 1] = m eye.at = b1 end C.p1 = c1
eye.at = b1 for _ = 1, 9 do C.follow_one() end check(#given == 0, "following player 1 nothing is done")
eye.at = nil C.follow_one() C.follow_one() check(#given == 0, "a moment without anybody is not a problem") C.follow_one() check(#given == 1 and given[1] == main and eye.at == b1, "a camera that follows nobody goes back to player 1")
local gone = obj("via.GameObject", { get_Valid = false }) eye.at = gone for _ = 1, 3 do C.follow_one() end check(#given == 2, "also one that follows somebody who is not there any more")
C.body, eye.at = b2.a, b2 for _ = 1, 3 do C.follow_one() end check(#given == 3, "or player 2") C.body = nil
b1.does.get_Valid = false eye.at = nil for _ = 1, 9 do C.follow_one() end check(#given == 3, "without a body there is nothing to follow") b1.does.get_Valid = true
for _ = 1, 200 do eye.at = nil C.follow_one() end check(#given == 20, "and it does not go on for ever") C.past = nil
---- hits between players
C.head1, C.head, C.body1, C.body, C.one = h1.a, h2.a, b1.a, b2.a, {}
local hurt = { hits = 0, falls = 0, blocked = 0, friendly = 0, inside = {} }
env.hurt, env.NO_DEATH = hurt, 0x1A
assert(load(part('sdk.hook(sdk.find_type_definition("chainsaw.PlayerHeadUpdater"):get_method("onHitDamage")', "-- Two players are twice the shots"), "hits", "t", env))()
assert(load(part('sdk.hook(sdk.find_type_definition("chainsaw.PlayerHeadUpdater"):get_method("requestDead")', "-- What a hit calls when it leaves no health at all."), "deaths", "t", env))()
local HIT, HIT_DONE, DEATH = hooks["chainsaw.PlayerHeadUpdater.onHitDamage"][1], hooks["chainsaw.PlayerHeadUpdater.onHitDamage"][2], hooks["chainsaw.PlayerHeadUpdater.requestDead"][1]
b1.does.get_Name, b2.does.get_Name = "body 1", "body 2"
local function hit(h, by) local r = HIT({ 7, h.a, obj("hit", { get_AttackOwnerObject = by or false, get_Damage = 120 }).a }) HIT_DONE(0) return r end
local foe = obj("via.GameObject", { get_Name = "ch1c0z0" })
C.set.friendly = false check(hit(h1, b2) == "skip" and hit(h2, b1) == "skip" and hurt.blocked == 2 and hurt.friendly == 0, "the players do not hurt each other") check(hit(h1, foe) == nil and hit(h2, foe) == nil and C.one.by == "ch1c0z0", "the others do")
check(hit(h1, b1) == nil and hit(h2, b2) == nil, "and each one can hurt itself, as always")
C.set.friendly = true check(hit(h1, b2) == nil and hit(h2, b1) == nil and hurt.friendly == 2 and C.one.by == "body 2" and C.two.by == "body 1", "unless they choose to") check(#errors == 0, tostring(errors[1]))
---- deadly hits: the one of player 1 is only held back while it is being hit, whatever is going on with player 2 on another thread
local mine, storage = {}, env.thread.get_hook_storage
local on
env.thread.get_hook_storage = function() mine[on] = mine[on] or {} return mine[on] end
local function strike(t, h) on = t HIT({ t, h.a, obj("hit", { get_AttackOwnerObject = foe, get_Damage = 9000 }).a }) end
local function struck(t) on = t HIT_DONE(0) end
local function dies(t, h) on = t return DEATH({ t, h.a, 45, 0 }) ~= "skip" end
local function life() local o = obj("hp") o.write_byte = function(x, i, v) x.m[i] = v end return o end
C.one, C.two = { mine = true, hp = life() }, { hp = life() }
check(dies(1, h1) and not dies(1, h2), "a fall kills player 1, and never player 2")
strike(1, h1) check(not dies(1, h1), "a deadly hit does not") struck(1) check(dies(1, h1), "and that ends with the hit")
strike(1, h1) strike(2, h2) check(not dies(1, h1) and not dies(2, h2), "nor with both hit at the same moment") struck(2) check(not dies(1, h1), "also if the hit of player 2 ends first") struck(1)
strike(1, h1) check(dies(2, h1), "a fall on another thread is not part of it") struck(1) check(next(hurt.inside) == nil and #errors == 0, "and nothing is left over")
env.thread.get_hook_storage = storage
C.p1, C.head, C.head1, C.body, C.body1, C.two = nil, nil, nil, nil, nil, {}
---- the light
local feel = {}
env.feel = feel
assert(load(part(";(function()\nlocal glow = {", "function feel.report()"), "light", "t", env))()
local LATE = hooks["chainsaw.LightbarController.lateUpdate"]
local function pad(ps) local p p = obj("pad", { set_LightBarColor = function(_, v) p.m[0x4E4], p.sets = v.m[0], (p.sets or 0) + 1 end, resetLightBarColor = function() p.resets = (p.resets or 0) + 1 end }) p.kinds = { ["via.hid.PSGamePadDevice"] = ps } return p end
local settings, rates = obj("settings"), {}
settings.m[0x20] = 0xFF402010
local ctl = obj("chainsaw.LightbarController", { determineCurrentColor_PlayerHP = function(_, r) rates[#rates + 1] = r local v = obj("via.Color") v.m[0] = 0xFF000000 | math.floor(r * 1000 + 0.5) return v end })
ctl.m[0x50], ctl.m[0x58], ctl.m[0x5C] = settings.a, -1, -1
local data = obj("data") data.m[0x48] = 400
local function living(life) local hp = obj("hp") hp.m[0x10], hp.m[0x14] = 1200, life
    return obj("context", { get_HitPoint = hp, get_HitPointVital = function(o) return o.state or 0 end, get_HeadUpdater = obj("head", { get_CharacterParameter = obj("parameter", { get_PlayerCommonParamUserData = data }) }) }), hp end
local function frames(n) for _ = 1, n or 1 do C.n = C.n + 1 LATE[1]({ 7, ctl.a }) LATE[2](nil) end end
C.pad1, C.pad, C.play = pad(true), pad(true), true
C.pad1.m[0x4E4] = 0xFF000384
frames(9) check(not C.pad.sets and not C.pad.resets and not errors[1], "without player 2 the light of controller 2 is the one of the console")
local p2, hp = living(1200) C.p2 = p2
frames(3) check(C.pad.sets == 1 and C.pad.m[0x4E4] == 0xFF000384 and not errors[1], string.format("unhurt: the end of the scale, %.2f %s", rates[#rates], tostring(errors[1])))
frames(30) check(C.pad.sets == 1 and #rates == 1, "and it is not asked again for nothing") frames(60) check(C.pad.sets == 2, "only told again once in a while")
hp.m[0x14] = 800 frames(3) check(math.abs(rates[#rates] - 0.75) < 1e-6 and C.pad.m[0x4E4] & 0xFFFF == 750, "hurt: the middle of what is not danger")
hp.m[0x14], p2.state = 200, 2 frames(3) check(math.abs(rates[#rates] - 0.15) < 1e-6, "in danger: the low part of the scale")
hp.m[0x14], p2.state = 300, 0 frames(3) check(math.abs(rates[#rates] - 0.225) < 1e-6, "also before the game has noticed")
C.two.down = 5 frames(3) check(rates[#rates] == 0, "down: the end") C.two.down = nil hp.m[0x14] = 1200 frames(3)
ctl.m[0x5C], C.pad1.m[0x4E4] = 0.4, 0xFF0000FF frames(3) check(C.pad.m[0x4E4] == 0xFF0000FF, "when it blinks because of the companion, both do") ctl.m[0x5C] = -1
C.pad1.m[0x4E4] = 0xFF402010 frames(3) check(C.pad.m[0x4E4] == 0xFF000384, "the colour of the menus means nothing while they are playing") C.play = false frames(3) check(C.pad.m[0x4E4] == 0xFF402010, "outside of that, both have it")
C.p2 = nil frames(3) check(C.pad.resets == 1, "when player 2 leaves, the console has it back") frames(9) check(C.pad.resets == 1, "once")
C.p2, C.pad, C.play = p2, pad(nil), true frames(9) check(not C.pad.sets and not errors[1], "a controller without a light is left alone") C.pad = nil frames(9) check(not errors[1], "and so is the lack of one")
print("RESULT: player 2 leaves in order, and its light tells its health")
