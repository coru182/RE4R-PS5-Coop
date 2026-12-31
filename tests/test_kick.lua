-- The kick of the weapons of player 2, on its own: the steps of the game's camera are repeated here with plain quaternions.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal kick = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local function check(ok, what) if not ok then print("FAIL " .. what) os.exit(1) end print("ok   " .. what) end
local pi, sin, cos = math.pi, math.sin, math.cos
local function near(a, b, e) return math.abs(a - b) < (e or 1e-5) end
---- a made-up game
local at, mem, TYPES = 0x1000, {}, {}
local O = {}
O.__index = O
local function obj(type, calls, m) at = at + 0x1000 local o = setmetatable({ a = at, m = m or {}, type = type, calls = calls or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_float, O.read_byte = O.read_qword, O.read_qword, O.read_qword
function O:add_ref() return self end
function O:get_address() return self.a end
function O:call(n, ...)
    local f = self.calls[n] or (TYPES[self.type] or {})[n]
    if f == nil then error("not in the made-up game: " .. tostring(self.type) .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end }
Quaternion = { new = function(w, x, y, z) return { x = x, y = y, z = z, w = w } end }
local function mul(a, b) return Quaternion.new(a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z, a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x, a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w) end
local function turn(q, x, y, z)
    local tx, ty, tz = 2 * (q.y * z - q.z * y), 2 * (q.z * x - q.x * z), 2 * (q.x * y - q.y * x)
    return x + q.w * tx + q.y * tz - q.z * ty, y + q.w * ty + q.z * tx - q.x * tz, z + q.w * tz + q.x * ty - q.y * tx
end
local function ry(a) return Quaternion.new(cos(a / 2), 0, sin(a / 2), 0) end
local function rx(a) return Quaternion.new(cos(a / 2), sin(a / 2), 0, 0) end
local function camera(yaw, pitch) return mul(ry(yaw + pi), rx(pitch)) end      -- looks along its -Z axis
local function look(q) return turn(q, 0, 0, -1) end
---- its weapons
local function curve(points) return obj("via.AnimationCurve", { evaluate = function(_, r)
    for i = 2, #points do local a, b = points[i - 1], points[i] if r <= b[1] then return a[2] + (b[2] - a[2]) * (r - a[1]) / (b[1] - a[1]) end end
    return points[#points][2]
end }) end
local UP_AND_BACK = curve({ { 0, 0 }, { 0.2, 1 }, { 1, 0.25 } })
local function param(side, up, time, kept, c)
    return obj("chainsaw.CameraRecoilParam", { get_Curve = c or UP_AND_BACK }, { [0x18] = side[1], [0x1C] = side[2], [0x20] = up[1], [0x24] = up[2], [0x30] = time, [0x34] = kept })
end
local function shaking(far, loop) return obj("chainsaw.CameraShakeParam", nil, { [0x18] = obj("life", nil, { [0x11] = loop and 1 or 0 }).a, [0x20] = obj("move", nil, { [0x48] = far and 1 or 0 }).a }) end
local OWN, OWN_SHAKE, BOOK, BOOK_SHAKE = param({ 1, 2 }, { 3, 1 }, 0.5, 0.2), shaking(), param({ -2, 0 }, { 5, 0 }, 0.4, 0.1), shaking()
local whole = { [0xB8] = obj("levels").a, [0xC0] = obj("parts", nil, { [0x10] = obj("list").a }).a }
local gun = obj("chainsaw.Arms", nil, whole)
local where = obj("via.GameObject", { get_Transform = obj("via.Transform", { get_Position = function() return Vector3f.new(7, 8, 9) end }) })
local function gear() return obj("chainsaw.PlayerEquipment", { get_EquipWeaponID = 4000, ["getWeapon(chainsaw.WeaponID)"] = function(_, id) assert(id == 4000) return gun end, get_GameObject = where }) end
local gear1, gear2 = gear(), gear()
local singles = {
    ["chainsaw.WeaponCustomManager"] = obj("wcm", { ["getCameraRecoilParam(chainsaw.Arms)"] = function(_, w) assert(w == gun) return OWN end, ["getCameraShakeParam(chainsaw.Arms)"] = function() return OWN_SHAKE end }),
    ["chainsaw.EquipmentManager"] = obj("em", { ["getCameraRecoilParam(chainsaw.WeaponID, chainsaw.CharacterKindID)"] = function(_, id, kind) assert(id == 4000 and kind == 1) return BOOK end,
        ["getCameraShakeParam(chainsaw.WeaponID, chainsaw.CharacterKindID)"] = function() return BOOK_SHAKE end }),
}
---- its shaking camera
local asked, applied, wild = {}, 0, false
TYPES["chainsaw.CameraShakeController"] = {
    [".ctor()"] = function(o) o.list = {} end, get_WorkList = function(o) return o.list and obj("list", nil, { [0x18] = #o.list }) end,
    ["request(chainsaw.CameraShakeParam, via.vec3, System.Single)"] = function(o, s, p, r) assert(r == 0) asked[#asked + 1] = { s = s, p = p } o.list[#o.list + 1] = { n = 10 } end,
    ["apply(via.vec3, via.Quaternion, via.Camera, System.Single, System.Single)"] = function(o, p, q, c, dt, rate)
        assert(c == "camera 2" and near(dt, 1 / 60) and rate == 1) applied = applied + 1
        if wild then p.x = 0 / 0 end
        if o.list[1] then p.x, p.y = p.x + 0.01, p.y + 0.02 local k = mul(q, rx(0.05)) q.x, q.y, q.z, q.w = k.x, k.y, k.z, k.w o.list[1].n = o.list[1].n - 1 if o.list[1].n == 0 then table.remove(o.list, 1) end end
    end,
}
---- what the block takes from the rest of the script
local hooks, logs, stack = {}, {}, {}
local elapsed = 1 / 60
local STATIC = { get_ElapsedSecond = function() return elapsed end, get_DeltaTime = function() return 1 end, get_BaseFps = function() return 60 end }
local C = { gear = gear2.a, body = 77, play = true, n = 0, p2 = obj("context", { get_KindID = 1 }), yaw = 0.7, pitch = -0.1 }
C.p1 = obj("context", { get_HeadUpdater = obj("head", { get_EquipWeaponID = 4000 }) })
local env = setmetatable({ C = C, min = math.min, max = math.max, abs = math.abs, sin = sin, cos = cos, pi = pi, addr = function(o) return o and o.a or 0 end,
    node = function(o, i) return mem[o.m[i] or 0] end, single = function(n) return singles[n] end, try = function(name, f, ...) local ok, r = pcall(f, ...) if not ok then print("FAIL " .. name .. ": " .. r) os.exit(1) end return r end,
    log = { info = function(s) logs[#logs + 1] = s end }, thread = { get_hook_storage = function() return stack[#stack] end },
    sdk = { find_type_definition = function(t) return { get_method = function(_, m) return { call = function(_, o) assert(o == nil) return STATIC[m]() end, key = t .. "." .. m } end } end,
        hook = function(m, a, b) hooks[m.key] = { a, b } end, to_int64 = function(v) return type(v) == "table" and v.a or v end, to_managed_object = function(v) return type(v) == "table" and v or mem[v] end, to_ptr = function(v) return v end,
        create_instance = function(t) return obj(t) end } }, { __index = _G })
load(block, "kick", "t", env)()
local kick = C.kick
local on = 1                                    -- the thread of the game it happens on
local function hooked(name, inside, ...)         -- the game calls something: before, inside and after
    local h, args = hooks[name], { on, ... }
    stack[#stack + 1] = {}
    if h[1] then h[1](args) end
    if inside then inside() end
    if h[2] then assert(h[2](5) == 5) end
    stack[#stack] = nil
end
local function fire(who) hooked("chainsaw.PlayerEquipment.execFire", nil, who) end
local function frame() C.n = C.n + 1 local x, y, z, w = kick.view() return Quaternion.new(w, x, y, z) end
local function same(a, b, e) return math.abs(a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w) > 1 - (e or 1e-9) end

local ok = true
for _, v in ipairs({ { 0, 0 }, { 0.7, 0.3 }, { 2.5, -0.9 }, { 4, 0.8 }, { 6.1, -0.2 } }) do
    C.yaw, C.pitch = v[1], v[2]
    local q = frame()
    local x, y, z = look(q)
    local a, b, c = kick.ahead(q.x, q.y, q.z, q.w)
    local r, s, t = turn(q, 1, 0, 0)
    ok = ok and same(q, camera(v[1], v[2])) and near(x, sin(v[1]) * cos(v[2])) and near(y, sin(v[2])) and near(z, cos(v[1]) * cos(v[2])) and near(a, x) and near(b, y) and near(c, z)
        and near(r, -cos(v[1])) and near(s, 0) and near(t, sin(v[1])) and near(r, 1 - 2 * (q.y * q.y + q.z * q.z)) and near(s, 2 * (q.x * q.y + q.w * q.z)) and near(t, 2 * (q.x * q.z - q.w * q.y))
end
check(ok, "without a kick camera 2 looks where the stick says")

kick.ready()
C.yaw, C.pitch = 0.7, -0.1
C.n, C.fired2 = 10, 9
kick.ready()
check(not kick.now, "a bullet waits for what the game says")
C.n = 12
kick.ready() kick.ready()
check(kick.now and kick.n == 1, "and if it says nothing, it is enough")
kick.now, C.yaw, C.pitch, asked, C.fired2 = nil, 0.7, -0.1, {}, nil
fire(gear1)
check(not kick.now and next(kick.mine) == nil and #asked == 0, "a shot of player 1 does nothing to camera 2")
fire(gear2)
local k = kick.now
check(k and math.deg(k.side) >= 1 and math.deg(k.side) <= 3 and math.deg(k.up) >= 3 and math.deg(k.up) <= 4, "a shot takes the numbers of that weapon")
check(#asked == 1 and asked[1].s == OWN_SHAKE and asked[1].p.y == 8, "and its shake")
C.n, C.fired2 = 20, 12 kick.ready()
check(kick.now == k and kick.n == 2, "once")
local base, t, top, last = camera(0.7, -0.1), 0, -9, nil
ok = true
for i = 1, 30 do
    t = t + elapsed
    local c = UP_AND_BACK:call("evaluate", math.min(1, t / 0.5))
    local q = frame()
    if kick.now then
        ok = ok and same(q, mul(mul(base, ry(-k.side * c)), rx(k.up * c)))
        local _, y = look(q)
        top, last = math.max(top, math.asin(y)), q
    end
end
check(ok, "every frame is the one of the game's own camera")
check(near(top, -0.1 + k.up, 2e-3), "it goes up as many degrees as the weapon says")
local rx1, _, rz1 = turn(base, 1, 0, 0)
local x, _, z = look(last)
check(x * rx1 + z * rz1 > 0, "a positive number is to the right")
local q
for i = 1, 3 do q = frame() end
check(not kick.now and same(q, last, 1e-5) and near(C.pitch, -0.1 + k.up * 0.25, 2e-4), "what the curve does not undo stays in the aim, without a jump")

C.yaw, C.pitch = 1, 0
local jump, was = 0, nil
for i = 1, 24 do
    if i % 4 == 1 then fire(gear2) end
    local now = frame()
    local _, a = look(now)
    if was then jump = math.max(jump, math.abs(math.asin(a) - was)) end
    was = math.asin(a)
end
check(C.pitch > math.rad(9) and jump < math.rad(2), "one shot after another climbs, step by step")
for i = 1, 40 do frame() end
check(not kick.now, "and it ends")

C.yaw, C.pitch, C.turning = 1, 0, true
fire(gear2)
k = kick.now
for i = 1, 12 do frame() end
check(kick.now == k, "the stick does not end a kick that has just begun")
local seen = select(2, kick.angles(look(frame())))
frame()
check(kick.now == nil and near(seen, C.pitch, 2e-3) and C.pitch > k.up * 0.6, "later it does, and the aim stays where the view is")
C.turning = false

C.yaw, C.pitch = 1, 0.89
fire(gear2)
for i = 1, 60 do frame() end
check(C.pitch <= C.high and C.pitch > 0.85, "nor further up than player 2 can look")

C.menu = true fire(gear2) local t0 = kick.now.t frame() frame()
check(kick.now.t == t0, "it waits while the game is paused")
C.menu = nil
for i = 1, 60 do frame() end

gun.m = {}
C.yaw, C.pitch = 0, 0
fire(gear2)
check(near(math.deg(kick.now.side), -2) and near(math.deg(kick.now.up), 5) and asked[#asked].s == BOOK_SHAKE, "a weapon without its own numbers uses the ones of the catalogue")
for i = 1, 60 do frame() end
gun.m = whole

---- shakes
kick.shaker.list, kick.shaking, applied = {}, nil, 0
local p, r = Vector3f.new(1, 2, 3), camera(0, 0)
kick.shake(p, r, "camera 2")
check(applied == 0 and p.x == 1, "nothing shakes by itself")
fire(gear2)
kick.shake(p, r, "camera 2")
check(applied == 1 and near(p.x, 1.01) and near(p.y, 2.02) and same(r, rx(0.05), 2) and not same(r, camera(0, 0)), "a shot shakes the place and the turn of camera 2")
for i = 1, 30 do C.n = C.n + 1 kick.shake(p, r, "camera 2") end
check(applied >= 10 and applied < 16 and not kick.shaking, "until it is over")
fire(gear2) wild = true
check(kick.shake(Vector3f.new(1, 2, 3), camera(0, 0), "camera 2") == false and kick.wild == 1, "a place that makes no sense is not used")
wild = false for i = 1, 60 do C.n = C.n + 1 kick.shake(p, r, "camera 2") end
local other, world, near_one, endless = obj("chainsaw.CameraShakeController"), shaking(true), shaking(), shaking(true, true)
local point = obj("vec", nil, {})
local function request(o, s) local d = point.a - s.a s.m[d], s.m[d + 4], s.m[d + 8] = 4, 5, 6 hooked("chainsaw.CameraShakeController.request", nil, o, s.a, point.a, 0) end
local n = #asked
request(other, world)
check(#asked == n + 1 and asked[#asked].s == world and asked[#asked].p.x == 4 and asked[#asked].p.z == 6, "an explosion is felt by both")
request(other, near_one) request(other, endless) request(kick.shaker, world)
hooked("chainsaw.PlayerEquipment.execFire", function() request(other, world) end, gear1)
check(#asked == n + 1 and next(kick.mine) == nil, "what only concerns player 1 is not")
hooked("chainsaw.PlayerEquipment.execFire", function() on = 2 request(other, world) on = 1 request(other, world) end, gear1)
check(#asked == n + 2 and next(kick.mine) == nil, "and an explosion on another thread in the middle of a shot of player 1 is felt all the same")
local step = shaking()
local data = obj("shakes", { ["getCameraShakeParam(System.UInt32)"] = function(_, h) return h == 0xABC and step or nil end })
local mine, its = obj("chainsaw.PlayerBodyUpdater", { get_GameObject = where }, { [0x398] = obj("setting", nil, { [0x68] = data.a }).a }), obj("chainsaw.PlayerBodyUpdater", { get_GameObject = obj("via.GameObject") })
C.body = where.a
local track = obj("chainsaw.CameraShakeTrack", { get_Enabled = true, get_KeyName = obj("chainsaw.NameHash", nil, { [0x10] = 0xABC }) })
n = #asked
hooked("chainsaw.PlayerBodyUpdater.callbackTracks(chainsaw.CameraShakeTrack)", function() request(other, world) end, its, track)
check(#asked == n and next(kick.mine) == nil, "a kick of player 1 only shakes its own view")
hooked("chainsaw.PlayerBodyUpdater.callbackTracks(chainsaw.CameraShakeTrack)", nil, mine, track)
check(#asked == n + 1 and asked[#asked].s == step, "and one of player 2, the view of player 2")

---- the report
logs = {}
kick.told, kick.watch = {}, {}
hooked("chainsaw.PlayerCameraController.requestRecoil", nil, obj("chainsaw.PlayerCameraController", { get_RecoilParam = obj("chainsaw.CameraRecoilParam", nil, { [0x10] = 0.02, [0x14] = 0.05, [0x30] = 0.5, [0x34] = 0.2 }) }))
fire(gear2)
kick.measure(0, C.pitch)
for i = 1, 45 do local a = frame() kick.measure(0.01 * math.min(i, 4), select(2, kick.angles(look(a)))) end
local text = table.concat(logs, "\n")
if os.getenv("SHOW") then print(text) end
check(text:find("kick of player 1, weapon 4000: up 2.86", 1, true) and text:find("kick of player 2, weapon 4000", 1, true) and text:find("view of player 1 after a shot: up 2.29", 1, true) and text:find("view of player 2 after a shot: up", 1, true), "the report has both players side by side")
print("RESULT: the kick of player 2 is the one of the game")
