-- The arms, the head and the camera of player 2, on their own: the camera that is lent to it while the game asks, and the
-- numbers of the game for where its camera goes. The memory of the game is made up here, four bytes at a time.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal framing = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local function check(ok, what) if not ok then print("FAIL " .. what) os.exit(1) end print("ok   " .. what) end
local pi, sin, cos = math.pi, math.sin, math.cos
local function near(a, b, e) return math.abs(a - b) < (e or 1e-4) end
local function same(a, b, e) return near(a.x, b.x, e) and near(a.y, b.y, e) and near(a.z, b.z, e) end
---- memory
local M, objects, at = {}, {}, 0x100000
local function r32(a) return M[a] or 0 end
local function w32(a, v) M[a] = v & 0xFFFFFFFF end
local function rf(a) return (string.unpack("<f", string.pack("<I4", r32(a)))) end
local function wf(a, v) w32(a, (string.unpack("<I4", string.pack("<f", v)))) end
local O = {}
O.__index = O
local TYPES = {}
local function obj(type, size, calls)
    at = at + 0x1000
    local o = setmetatable({ a = at, type = type, size = size or 0x400, calls = calls or {} }, O)
    objects[at] = o
    w32(at, 0x7000) w32(at + 8, 1)
    return o
end
function O:inside(i, n) assert(i >= 0 and i + n <= self.size, "outside of " .. self.type) return self.a + i end
function O:read_dword(i) return r32(self:inside(i, 4)) end
function O:write_dword(i, v) w32(self:inside(i, 4), v) end
function O:read_qword(i) local a = self:inside(i, 8) return r32(a) | r32(a + 4) << 32 end
function O:write_qword(i, v) local a = self:inside(i, 8) w32(a, v) w32(a + 4, v >> 32) end
function O:read_float(i) return rf(self:inside(i, 4)) end
function O:write_float(i, v) wf(self:inside(i, 4), v) end
function O:put(i, ...) for k, v in ipairs({ ... }) do self:write_float(i + k * 4 - 4, v) end return self end
function O:add_ref() return self end
function O:get_address() return self.a end
function O:get_type_definition() return { get_full_name = function() return self.type end, is_a = function(_, n) return self.type == n or n == self.kin end } end
function O:call(n, ...)
    local f = self.calls[n]
    if f == nil then f = (TYPES[self.type] or {})[n] end
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
---- turning
Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end }
Quaternion = { new = function(w, x, y, z) return { x = x, y = y, z = z, w = w } end }
local function mul(a, b) return Quaternion.new(a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z, a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x, a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w) end
local function turn(q, v)
    local x, y, z = v.x, v.y, v.z
    local tx, ty, tz = 2 * (q.y * z - q.z * y), 2 * (q.z * x - q.x * z), 2 * (q.x * y - q.y * x)
    return Vector3f.new(x + q.w * tx + q.y * tz - q.z * ty, y + q.w * ty + q.z * tx - q.x * tz, z + q.w * tz + q.x * ty - q.y * tx)
end
local function add(a, b, k) k = k or 1 return Vector3f.new(a.x + b.x * k, a.y + b.y * k, a.z + b.z * k) end
local function less(a, b) return add(a, b, -1) end
local function ry(a) return Quaternion.new(cos(a / 2), 0, sin(a / 2), 0) end
local function rx(a) return Quaternion.new(cos(a / 2), sin(a / 2), 0, 0) end
local function camera(yaw, pitch) return mul(ry(yaw + pi), rx(pitch)) end      -- looks along its -Z axis
local function look(q) return turn(q, Vector3f.new(0, 0, -1)) end
---- its cameras
local SITUATIONS = {                            -- by situation: bone, offset from it, distance, field of view, lowest and range of the height
    [0] = { "Hips", { 0.45, 0.5, 0 }, 2.0, 68, -80, 160 }, [2] = { "Hips", { 0.4, 0.5, 0 }, 2.4, 72, -80, 160 }, [6] = { "Neck_0", { 0.3, 0.05, 0 }, 0.9, 50, -75, 145 },
    [33] = { "Neck_0", { 0.3, 0.05, 0 }, 0.8, 45, -70, 140 }, [16] = { "Neck_0", { 0.35, 0.1, 0 }, 1.2, 60, -80, 150 }, [4] = { "Hips", { 0.45, 0.2, 0 }, 40, 68, -80, 160 },      -- the last one makes no sense
}
local bones, stood = { Hips = Vector3f.new(0, 1.0, 0), Neck_0 = Vector3f.new(0, 1.5, 0.1) }, Vector3f.new(10, 2, 30)
local asked = 0
local function fov(p) return p:read_float(0x18) end
TYPES["chainsaw.CameraPositionParam"] = {
    [".ctor(via.GameObject, chainsaw.PlayerCameraParam)"] = function(o, body, p) assert(body.type == "via.GameObject") o.p, o.s = p, p.s end,
    get_Joint = function(o) return obj("via.Joint", 0x80, { get_Position = function() return add(stood, bones[o.s[1]]) end }) end, get_Param = function(o) return o.p end,
    ["getTargetPosition(via.Quaternion)"] = function(o, q) local f = o.s[2] return add(add(stood, bones[o.s[1]]), turn(q, Vector3f.new(f[1], f[2], f[3]))) end,
    ["getCameraPosition(via.Quaternion)"] = function(o, q) return add(o:call("getTargetPosition(via.Quaternion)", q), turn(q, Vector3f.new(0, 0, 1)), o.s[3]) end,
}
TYPES["chainsaw.PlayerCameraStateParam"] = { [".ctor()"] = function() end }
local function param(state)
    local s = SITUATIONS[state]
    if not s then return nil end
    local p = obj("chainsaw.PlayerCameraParam", 0xD0, { get_JointName = s[1] })
    p.s = s
    return p:put(0x18, s[4]):put(0x24, s[5], s[6])
end
local follower = obj("chainsaw.PlayerCameraController", 0x600, { ["createTransitionParam(chainsaw.PlayerCameraStateParam)"] = function(_, q)
    asked = asked + 1
    local p = param(q:read_dword(0x10))
    return p and obj("chainsaw.PlayerCameraTransitionParam", 0x80, { get_Param = p })
end })
local list = obj("list", 0x80)
list:write_dword(0x1C, 5) list:write_qword(0x20, follower.a)
local status = obj("chainsaw.CameraStatus", 0x190)
status.calls.Clone = function() return obj("chainsaw.CameraStatus", 0x190) end
local real = obj("chainsaw.MainCameraController", 0x1B0, { get_FovRate = 1.0 })
real:write_qword(0x10, 0x5555) real:write_qword(0x88, follower.a) real:write_qword(0x98, list.a) real:write_qword(0xD8, status.a) real:write_qword(0xE0, 0x6666)
real:put(0xF0, 1, 2, 3)
---- its players
local body = obj("via.GameObject")
local gun = obj("chainsaw.Gun", 0x200)
gun.calls.get_Valid = true
local gear = obj("chainsaw.PlayerEquipment", 0x400, { get_EquipWeaponID = 4000, ["getWeapon(chainsaw.WeaponID)"] = function(_, id) return id == 4000 and gun or nil end })
local held = { grenade = false, varied = false }
local head = obj("chainsaw.PlayerHeadUpdater", 0x400, { get_IsEquipGrenade = function() return held.grenade end })
local p2 = obj("chainsaw.PlayerBaseContext", 0x500, { get_BodyGameObject = body, get_HeadUpdater = head, get_IsHoldVariation = function() return held.varied end })
local unit = obj("chainsaw.WeaponHoldStanceAdjusterUnit", 0x100)
unit:write_qword(0x60, head.a) unit:write_qword(0x68, gear.a) unit:write_dword(0x74, 4000)
---- the block
local out, files, hooks, STORE = {}, {}, {}, {}
local env = setmetatable({ max = math.max, min = math.min, abs = math.abs, sqrt = math.sqrt, pi = pi, sin = sin, cos = cos,
    log = { info = function(s) out[#out + 1] = s end },
    json = { load_file = function(n) return files[n] end, dump_file = function(n, v) files[n] = v end },
    thread = { get_hook_storage = function() return STORE end },
    single = function(n) assert(n == "chainsaw.CameraSystem") return obj("chainsaw.CameraSystem", 0x100, { get_MainCameraController = real }) end,
    addr = function(o) return o and o:get_address() or 0 end, hold = function(o) return o end,
    node = function(o, i) return objects[o:read_qword(i)] end,
    try = function(_, f, ...) return f(...) end,
    sdk = { find_type_definition = function(n) return { get_method = function(_, m) return n .. "." .. m end } end,
        hook = function(m, pre, post) hooks[m] = { pre, post } end, to_managed_object = function(a) return type(a) == "table" and a or objects[a] end, to_ptr = function(a) return a end,
        create_managed_string = function(s) return obj("System.String", 0x14 + #s * 2) end, create_instance = function(n) return obj(n, 0x80) end },
}, { __index = _G })
local function fresh()
    out, hooks = {}, {}
    env.C = { lens = { state = function() end, close = function() return false end }, n = 100, p2 = p2, head = head.a, head1 = 1, gear = gear.a, body = body.a, reach = { up = 1.4, down = 1.4 },
        kick = { angles = function(x, y, z) return math.atan(x, z), math.asin(math.max(-1, math.min(1, y))) end } }
    env.cam = { go = obj("via.GameObject"), c = obj("via.Camera"), fov = 26 }
    p2:write_qword(0x190, 0) p2:write_qword(0x270, 0) p2:write_dword(0x320, 0)
    assert(load(block, "block", "t", env))()
    return env.C, env.C.framing
end
local function told(what) for _, l in ipairs(out) do if l:find(what, 1, true) then return l end end end
-- the same as the camera step of the mod: where camera 2 goes, and then what is lent
local lens, eye1 = obj("via.Camera", 0x200, { get_FOV = 28.5 }), nil
lens:write_float(0x3C, 12)
local function frame(C, yaw, pitch, state)
    C.n = C.n + 1
    if state then p2:write_qword(0x270, state) end
    local q = camera(yaw, pitch)
    local w = C.framing.place(stood, q)
    local f = look(q)
    if w then
        local e = Vector3f.new(stood.x + w.ox, w.y + w.oy, stood.z + w.oz)
        C.eye, C.fwd, C.back = e, f, w.back
    end
    C.framing.stand(q, lens)
    C.framing.measure(eye1, lens)
    return w, q, f
end
---- where it goes
local HOLD, RUN = 0x100, 0x10
local C, F = fresh()
for _, at in ipairs({ { 0, 0 }, { 2.2, 0.6 }, { -1.3, -0.8 } }) do
    for state, bits in pairs({ [0] = 0, [2] = RUN, [6] = HOLD }) do
        local w, q
        for _ = 1, 120 do w, q = frame(C, at[1], at[2], bits) end
        local s = SITUATIONS[state]
        local target = add(add(stood, bones[s[1]]), turn(q, Vector3f.new(table.unpack(s[2]))))
        check(same(C.eye, add(target, turn(q, Vector3f.new(0, 0, 1)), s[3]), 1e-3) and near(w.fov, s[4], 1e-3), "situation " .. state .. ": the same place and field of view as the camera of the game")
        check(near(C.back, s[3], 1e-3) and same(add(C.eye, C.fwd, C.back), target, 1e-3), "and the point beside its shoulder is the one the game looks past")
    end
end
check(near(C.reach.down, math.rad(75)) and near(C.reach.up, math.rad(70)), "the range of the height is the one of the game for that weapon")
check(told("camera of player 2, situation 6, weapon 4000: Neck_0, 0.30 to the right, 0.05 up, 0.90 behind, 50.0 degrees"), "told once for the report")
---- on the way
local before, w = frame(C, 0, 0, 0), nil
for _ = 1, 100 do before = frame(C, 0, 0, 0) end
local b, f, step = before.back, before.fov, 0
for i = 1, 60 do
    w = frame(C, 0, 0, HOLD)
    step = math.max(step, math.abs(w.back - b), math.abs(w.fov - f) / 20)
    b, f = w.back, w.fov
    if i == 14 then check(w.back < 1.05, "it is nearly there in a quarter of a second") end
end
check(step < 0.22 and near(w.back, 0.9, 1e-3), "from walking to aiming it moves little by little")
C.aim = true
frame(C, 0, 0, 0)
check(F.v.state == 6 and near(frame(C, 0, 0, HOLD).back, 0.9, 1e-3), "one frame without the mark of aiming changes nothing")
for _ = 1, 20 do frame(C, 0, 0, 0) end
check(F.v.state == 0, "but it does if it lasts")
C.aim = nil
frame(C, 0, 0, HOLD) check(F.v.state == 6, "aiming") p2:write_dword(0x320, 3) frame(C, 0, 0, 0) check(F.v.state == 6, "a wound leaves the camera as it was") p2:write_dword(0x320, 0)
held.grenade = true frame(C, 0, 0, HOLD) check(F.v.state == 16, "a grenade has its own") held.grenade = false
held.varied = true frame(C, 0, 0, HOLD) check(F.v.state == 33, "and so has the other way of holding a weapon") held.varied = false
check(F.place(stood, camera(0, 0)) and asked <= 14, "the game is asked now and then, not every frame: " .. asked)
list:write_qword(0x20, 0)
local w2
for _ = 1, 400 do w2 = frame(C, 0, 0, HOLD) end
check(w2 and near(w2.back, 0.9, 1e-3), "while the game looks through another camera, what it said is still good")
list:write_qword(0x20, follower.a)
check(not frame(C, 0, 0, 1 << 59) and told("situation 4, weapon 4000: those numbers make no sense, ours are used"), "numbers that make no sense are left out")
---- lending
local pre, post = table.unpack(hooks["chainsaw.WeaponHoldStanceAdjusterUnit.preupdate"])
for _ = 1, 120 do frame(C, 0.7, -0.3, HOLD) end
C.n = C.n + 1
local args = { 0, 0, unit, 0 }
args[2] = unit                                  -- the real order: thread, object, seconds
check(pre(args) == nil and p2:read_qword(0x190) == F.me, "the arms ask: camera 2 is there")
-- what the game does then: from the point beside the shoulder, along the camera
local s = objects[F.room.a]
local function q64(a) return r32(a) | r32(a + 4) << 32 end
local me = F.me
check(me % 16 == 0 and me > s.a + 0x14 and me + 0x1B0 < s.a + s.size, "in memory of our own, in its place")
check(q64(me + 0x10) == env.cam.go.a and q64(me + 0xE0) == env.cam.c.a and q64(me + 0x88) == follower.a and r32(me + 8) == 0x10000, "with the object and the lens of camera 2, and the rest as it is")
local all = q64(me + 0x98)
check(all > me and all + 0x20 + 5 * 8 < s.a + s.size and r32(all + 0x1C) == 5 and q64(all + 0x20) == 0, "its list has nobody, so the point is taken from it")
local start = Vector3f.new(rf(me + 0xF0), rf(me + 0xF4), rf(me + 0xF8))
local st = q64(me + 0xD8)
local q = Quaternion.new(rf(st + 0x2C), rf(st + 0x20), rf(st + 0x24), rf(st + 0x28))
local up = Vector3f.new(rf(st + 0x60), rf(st + 0x64), rf(st + 0x68))
check(st ~= status.a and same(turn(q, Vector3f.new(0, 1, 0)), up), "its status is a copy with the axes of camera 2")
local ahead = turn(Quaternion.new(cos(pi / 2), up.x * sin(pi / 2), up.y * sin(pi / 2), up.z * sin(pi / 2)), turn(q, Vector3f.new(0, 0, 1)))
check(same(start, add(C.eye, C.fwd, C.back)) and same(ahead, C.fwd), "so what is measured is what is under its crosshair")
check(same(Vector3f.new(rf(st + 0x10), rf(st + 0x14), rf(st + 0x18)), C.eye) and near(rf(st + 0x40), 26), "place and field of view too")
STORE = {}
local lent = F.lend()                           -- the head asks from another thread meanwhile
local first = { lent = p2 }
STORE = first post(1)
check(p2:read_qword(0x190) == F.me, "it stays while somebody is still asking")
F.back(lent)
check(p2:read_qword(0x190) == 0, "and is taken away after the last one")
check(first.lent == nil and post(1) == 1 and p2:read_qword(0x190) == 0, "an answer without its question changes nothing")
check(real:read_qword(0x98) == list.a and list:read_qword(0x20) == follower.a and near(real:read_float(0xF0), 1), "the camera of player 1 is as it was")
STORE = {} pre(args)
frame(C, 0.7, -0.3, HOLD)
check(p2:read_qword(0x190) == 0 and F.left == 1, "if the end of a question is missed, it is taken away on the next step")
C.n = C.n + 5
STORE = {} pre(args)
check(p2:read_qword(0x190) == 0, "an old one is not lent")
frame(C, 0, 0, HOLD) C.n = C.n + 1
p2:write_qword(0x190, 0x9999) STORE = {} pre(args) post(1)
check(p2:read_qword(0x190) == 0x9999, "if player 2 has one, it is left alone")
p2:write_qword(0x190, 0)
unit:write_qword(0x60, 1) STORE = {} pre(args)
check(p2:read_qword(0x190) == 0 and F.units[1].a == unit.a, "the arms of player 1 are only looked at")
unit:write_qword(0x60, head.a)
---- does the gun point at the crosshair?
local muzzle = add(add(stood, bones.Neck_0), Vector3f.new(0.2, -0.1, 0.5))
gun.calls.getMuzzleJointPosition = muzzle
for _, k in ipairs({ { 0, 0, "0%.0 degrees to the %l+ and 0%.0" }, { -10, 3, "10%.0 degrees to the right and 3%.0 up" }, { 7, -4, "7%.0 degrees to the left and 4%.0 down" } }) do
    F.steady, F.told, out = {}, {}, {}
    local yaw, pitch = 0.4, -0.1                -- from the gun to what is under the crosshair, 6 m away; a camera turns right when its yaw goes down
    local t = add(muzzle, Vector3f.new(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)), 6)
    unit:put(0x80, t.x, t.y, t.z)
    gun.calls.getMuzzleJointRotation = mul(ry(yaw + math.rad(k[1])), rx(-(pitch + math.rad(k[2]))))
    for _ = 1, 80 do STORE = {} frame(C, 0.4, -0.1, HOLD) pre(args) post(1) end
    local l = told("aim of player 2, weapon 4000")
    check(l and l:find("points " .. k[3]) and l:find("6.0 m away", 1, true), "measured: " .. k[3]:gsub("%%", ""))
end
---- and the camera of player 1, against the numbers of the game
local now, going, info = obj("chainsaw.PlayerCameraStateParam"), obj("chainsaw.CameraInterpolationParam"), obj("chainsaw.CameraPositionParam")
now:write_dword(0x10, 6) now:write_dword(0x14, 4000)
follower:write_qword(0x180, now.a) follower:write_qword(0x188, going.a) going:write_qword(0x28, info.a)
info:call(".ctor(via.GameObject, chainsaw.PlayerCameraParam)", body, param(6))
local q1 = camera(1, 0.2)
eye1 = obj("via.Transform", 0x200, { get_Rotation = q1, get_Position = info:call("getCameraPosition(via.Quaternion)", q1) })
out = {}
for _ = 1, 80 do frame(C, 0, 0, HOLD) end
check(told("camera of player 1, situation 6, weapon 4000: Neck_0, 0.30 to the right, 0.05 up, 0.90 behind, 50.0 degrees, 26.2 in its half; really at 0.30, 0.05 and 0.90, 28.5 degrees"), "the camera of player 1 is compared with them")
check(near(env.cam.c:read_float(0x3C), 12), "the head of player 2 looks as far as the one of player 1")
---- the brake
for _ = 1, 700 do frame(C, 0, 0, HOLD) end
check(files["re4coop_camera.json"].trying == nil, "after ten seconds it is trusted")
files["re4coop_camera.json"] = { version = 1, trying = true }
C, F = fresh()
C.eye, C.fwd, C.back = Vector3f.new(0, 0, 0), Vector3f.new(0, 0, 1), 1
check(F.off and not F.place(stood, camera(0, 0)) and told("@The arms of player 2"), "if the game closed while trying, it is left out")
F.stand(camera(0, 0)) STORE = {} hooks["chainsaw.WeaponHoldStanceAdjusterUnit.preupdate"][1](args)
check(p2:read_qword(0x190) == 0 and files["re4coop_camera.json"].trying == nil, "nothing is lent then, and the next time it is tried again")
print("RESULT: the arms and the camera of player 2 follow the game")
