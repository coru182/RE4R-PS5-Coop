-- Rifles in the hands of player 2: scopes and iron sights. The camera of the game for them, the bodies that are only left
-- out of one half, the glass that both players may share, and where the shots go. The memory of the game is made up here.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i + 1, true), b) return src:sub(i, j - 1) .. (tail or "") end
local n_ok = 0
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end n_ok = n_ok + 1 print("ok   " .. what) end
local pi, sin, cos, max, min, abs = math.pi, math.sin, math.cos, math.max, math.min, math.abs
local function near(a, b, e) return abs(a - b) < (e or 1e-4) end
---- memory, four bytes at a time
local M, objects, at = {}, {}, 0x100000
local function r32(a) return M[a] or 0 end
local function w32(a, v) M[a] = v & 0xFFFFFFFF end
local O, TYPES = {}, {}
O.__index = O
local function obj(type, calls, size)
    at = at + 0x1000
    local o = setmetatable({ a = at, type = type, size = size or 0x500, calls = calls or {}, said = {} }, O)
    objects[at] = o
    w32(at, 0x7000) w32(at + 8, 1)
    return o
end
function O:inside(i, n) assert(i >= 0 and i + n <= self.size, "outside of " .. self.type) return self.a + i end
function O:read_byte(i) local a = self:inside(i, 1) return r32(a & ~3) >> (a & 3) * 8 & 0xFF end
function O:write_byte(i, v) local a = self:inside(i, 1) local k = (a & 3) * 8 w32(a & ~3, r32(a & ~3) & ~(0xFF << k) | v << k) end
function O:read_dword(i) return r32(self:inside(i, 4)) end
function O:write_dword(i, v) w32(self:inside(i, 4), v) end
function O:read_qword(i) local a = self:inside(i, 8) return r32(a) | r32(a + 4) << 32 end
function O:write_qword(i, v) if type(v) == "table" then v = v.a end local a = self:inside(i, 8) w32(a, v) w32(a + 4, v >> 32) end
function O:read_float(i) return (string.unpack("<f", string.pack("<I4", self:read_dword(i)))) end
function O:write_float(i, v) self:write_dword(i, (string.unpack("<I4", string.pack("<f", v)))) end
function O:put(i, ...) for k, v in ipairs({ ... }) do self:write_float(i + k * 4 - 4, v) end return self end
function O:add_ref() return self end
function O:get_address() return self.a end
function O:get_type_definition() return { get_full_name = function() return self.type end, is_a = function(_, n) return self.type == n end } end
function O:call(n, ...)
    local f = self.calls[n]
    if f == nil then f = (TYPES[self.type] or {})[n] end
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    self.said[n] = (self.said[n] or 0) + 1
    if type(f) == "function" then return f(self, ...) end
    return f
end
---- turning
Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end }
Quaternion = { new = function(w, x, y, z) return { x = x, y = y, z = z, w = w } end }
local V = Vector3f.new
local function mul(a, b) return Quaternion.new(a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z, a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x, a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w) end
local function turn(q, v)
    local x, y, z = v.x, v.y, v.z
    local tx, ty, tz = 2 * (q.y * z - q.z * y), 2 * (q.z * x - q.x * z), 2 * (q.x * y - q.y * x)
    return V(x + q.w * tx + q.y * tz - q.z * ty, y + q.w * ty + q.z * tx - q.x * tz, z + q.w * tz + q.x * ty - q.y * tx)
end
local function add(a, b, k) k = k or 1 return V(a.x + b.x * k, a.y + b.y * k, a.z + b.z * k) end
local function far(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
local function camera(yaw, pitch) return mul(Quaternion.new(cos((yaw + pi) / 2), 0, sin((yaw + pi) / 2), 0), Quaternion.new(cos(pitch / 2), sin(pitch / 2), 0, 0)) end        -- looks along its -Z axis
local function look(q) return turn(q, V(0, 0, -1)) end
---- the players: where the bone of the camera is, the offset from it, the distance, the field of view
local NORMAL, HOLD, IRON, SCOPE, THERMAL, PUMP = 0, 6, 7, 8, 10, 21
local PLACES
local function places()
    PLACES = { [NORMAL] = { "Hips", V(0.45, 0.5, 0), 2.0, 68 }, [HOLD] = { "Neck_0", V(0.3, 0.05, 0), 0.9, 50 }, [PUMP] = { "Neck_0", V(0.35, 0.1, 0), 0.8, 48 },
        [IRON] = { "sight", V(0, 0.03, 0), 0.2, 40 }, [SCOPE] = { "scope", V(0, 0, 0), 0.12, 38 }, [THERMAL] = { "scope", V(0, 0, 0), 0.12, 38 } }
end
places()
local BONES = { Hips = V(0, 1.0, 0), Neck_0 = V(0, 1.5, 0.1), sight = V(0.05, 1.56, 0.42), scope = V(0.05, 1.62, 0.3) }
local function gives(v) return function() return v end end
local weapons = {}
local function player(name, stood)
    local p = { stood = stood, armed = 4400, body = obj("via.GameObject") }
    p.near = obj("chainsaw.HideCameraNear", { get_Valid = true, get_Enabled = function(o) return o.on end, set_Enabled = function(o, v) o.on = v end, get_IsHide = function(o) return o.hidden == true end, get_Alpha = 1.0 })
    p.near.on = true
    p.near:put(0x68, 0.45, 1.8)
    p.meshes, p.strands = {}, {}
    local function piece(what, parent)
        local x = obj(what, { get_Valid = true, get_RenderOutputID = function(o) return o.id end, set_RenderOutputID = function(o, v) o.id = v end })
        x.id = 31
        local t = obj("via.Transform", { get_Parent = function() return parent end })
        x.calls.get_GameObject = obj("via.GameObject", { get_Transform = t })
        return x
    end
    for i = 1, 5 do p.meshes[i] = piece("via.render.Mesh") end
    p.strands[1] = obj("chainsaw.StrandsController", { get_RefStrands = piece("via.render.Strands") })
    p.near.calls.get_ChildrenMeshList = obj("list", { get_Count = function() return #p.meshes end, ["get_Item(System.Int32)"] = function(_, i) return p.meshes[i + 1] end })
    p.near.calls.get_ChildrenStrandsList = obj("list", { get_Count = function() return #p.strands end, ["get_Item(System.Int32)"] = function(_, i) return p.strands[i + 1] end })
    p.guns = {}
    p.gear = obj("chainsaw.PlayerEquipment", { get_EquipWeaponID = function() return p.armed end, ["getWeapon(chainsaw.WeaponID)"] = function(_, id) return p.guns[id] end,
        get_IsEnableIronSight = function() return p.sight == "iron" end, get_IsEnableOpticalScope = function() return p.sight == "optical" end, get_IsEnableSpecialOpticalScope = false,
        get_IsEnableThermalScope = function() return p.sight == "thermal" end, getScopeZoomRate = function() return p.zoom or 0 end })
    p.head = obj("chainsaw.PlayerHeadUpdater", { get_IsEquipGrenade = false })
    p.head:write_qword(0x328, p.gear)
    p.c = obj("chainsaw.PlayerBaseContext", { get_HeadUpdater = p.head, get_BodyGameObject = p.body, get_Position = function() return p.stood end, get_IsHoldVariation = false })
    function p.gun(id, picture)                 -- a gun with a scope: its picture, its small camera and what draws it
        local w, o = obj("chainsaw.Gun", { get_Valid = true }), obj("chainsaw.ScopeController", { get_Valid = true })
        local t = obj("via.Transform", { get_Position = function() return add(p.stood, p.muzzle or add(BONES.scope, V(0, 0, 0.02))) end, get_AxisZ = function() return p.ahead or V(0, 0, -1) end, get_Parent = nil })
        w.calls.get_GameObject = obj("via.GameObject", { get_Transform = obj("via.Transform", { get_Parent = function() end }) })
        w.shown = true
        w.calls["setScopeWeaponDisp(System.Boolean)"] = function(o2, v) o2.shown = v end
        w:write_qword(0x118, o)
        local mount = obj("list") mount:write_qword(0x10, 0x4444) w:write_qword(0xC0, mount)
        local holder = obj("via.render.RenderTargetTextureResourceHolder") holder:write_qword(0x10, picture) o:write_qword(0x80, holder)
        o:write_qword(0x110, obj("via.Camera", { get_GameObject = obj("via.GameObject", { get_Transform = t }), get_FOV = 9.5 }))
        local r = obj("via.render.RenderOutput", { get_Valid = true, get_RenderOutputID = function(x) return x.id end, set_RenderOutputID = function(x, v) x.id = v end })
        r.id = 2
        o:write_qword(0x118, r)
        w.lens = obj("via.render.DepthOfField", { get_Valid = true, get_Enabled = function(x) return x.on end, set_Enabled = function(x, v) x.on = v x.turned = (x.turned or 0) + 1 end, getDepthOfFieldType = 2, get_FocusDistance = 0.5,
            get_FNumber = 2.8, get_SensorSize = 0.036, get_SnappedCenterDepth = 12, })
        w.lens.on = true
        r.calls.get_ImageQuality = 0.9
        o:write_qword(0x148, w.lens)
        o.calls["requestScopeLayerEnable(System.Boolean)"] = function(_, v) weapons.layer = v end
        w.scope, w.output = o, r
        p.guns[id] = w
        return w
    end
    return p
end
---- the game around them
TYPES["chainsaw.CameraPositionParam"] = {
    [".ctor(via.GameObject, chainsaw.PlayerCameraParam)"] = function(o, body, p) o.p, o.s, o.who = p, p.s, body.who end, ["updateJoint()"] = function() end,
    get_Joint = function(o) return obj("via.Joint", { get_Position = function() return add(o.who.stood, BONES[o.s[1]]) end }, 0x80) end, get_Param = function(o) return o.p end,
    ["getTargetPosition(via.Quaternion)"] = function(o, q) return add(add(o.who.stood, BONES[o.s[1]]), turn(q, o.s[2])) end,
    ["getCameraPosition(via.Quaternion)"] = function(o, q) return add(o:call("getTargetPosition(via.Quaternion)", q), turn(q, V(0, 0, 1)), o.s[3]) end,
}
TYPES["chainsaw.PlayerCameraStateParam"] = { [".ctor()"] = function() end }
local one, two = player("one", V(20, 2, 30)), player("two", V(10, 2, 30))
one.body.who, two.body.who = one, two
local follower = obj("chainsaw.PlayerCameraController", { ["createTransitionParam(chainsaw.PlayerCameraStateParam)"] = function(_, q)
    local s = PLACES[q:read_dword(0x10)]
    if not s then return nil end
    local p = obj("chainsaw.PlayerCameraParam", { get_JointName = s[1] })
    p.s = s
    return obj("chainsaw.PlayerCameraTransitionParam", { get_Param = p:put(0x18, s[4]):put(0x24, -60, 120) })
end })
local now1 = obj("chainsaw.PlayerCameraStateParam")
follower:write_qword(0x178, now1) follower:write_qword(0x180, now1)
local list = obj("list")
list:write_dword(0x1C, 5) list:write_qword(0x20, follower)
local status = obj("chainsaw.CameraStatus", { Clone = function() return obj("chainsaw.CameraStatus") end })
local real = obj("chainsaw.MainCameraController", { get_FovRate = 1.0 })
real:write_qword(0x98, list) real:write_qword(0xD8, status)
local eye1, eye1_at, eye1_z = obj("via.Transform"), V(20, 3.6, 28), V(0, 0, -1)
eye1.calls = { get_Position = function() return eye1_at end, get_AxisZ = function() return eye1_z end, get_Rotation = camera(0, 0) }
local main_go, main_cam = obj("via.GameObject", { get_Transform = eye1 }), obj("via.Camera", { get_FOV = 28 })
local custom = obj("chainsaw.WeaponCustomManager", { ["getScopeParam(chainsaw.Arms)"] = function() return obj("chainsaw.ScopeParam"):put(0x30, 0.2, 0.6) end })
---- the blocks
local out, files, hooks, STORE, walls = {}, {}, {}, {}, nil
local C, F, L, env, aim, half
local HIDDEN = V(0, 0, 0)
local function fresh()
    if L then L.leave() end
    out, hooks, files["re4coop_camera.json"] = {}, {}, nil
    local ro = obj("via.render.RenderOutput", { get_Valid = true, get_RenderOutputID = function(x) return x.id end, set_RenderOutputID = function(x, v) x.id = v x.set = (x.set or 0) + 1 end })
    ro.id = 2
    local cam = { on = true, fov = 26, ro = ro, go = obj("via.GameObject"), c = obj("via.Camera", { set_FOV = function(o, v) o.fov = v end }) }
    cam.tr = obj("via.Transform", { set_Position = function(o, v) o.at = v end, set_Rotation = function(o, q) o.q = q end })
    C = { n = 100, p1 = one.c, p2 = two.c, head = two.head.a, head1 = one.head.a, gear = two.gear.a, body = two.body.a, reach = { up = 1.4, down = 1.4 }, yaw = 0, pitch = 0, shots = 0, two = {}, bag = {}, armed = true }
    C.kick = { angles = function(x, y, z) return math.atan(x, z), math.asin(max(-1, min(1, y))) end, ready = function() end, measure = function() end, shake = function() return true end,
        view = function() local q = camera(C.yaw, C.pitch) return q.x, q.y, q.z, q.w end, ahead = function(x, y, z, w) local f = look(Quaternion.new(w, x, y, z)) return f.x, f.y, f.z end }
    C.twin = { on = function() return true end, usable = function() return true end }
    env = setmetatable({ C = C, cam = cam, max = max, min = min, abs = abs, sqrt = math.sqrt, pi = pi, sin = sin, cos = cos, cast = { fit = { tall = 1 } }, main_camera = function() return main_go, main_cam end,
        wall = function() return walls end, person = function() end, log = { info = function(s) out[#out + 1] = s end },
        json = { load_file = function(n) return files[n] end, dump_file = function(n, v) files[n] = v end }, thread = { get_hook_storage = function() return STORE end },
        try = function(_, f, ...) return f(...) end, single = function(n) return n == "chainsaw.WeaponCustomManager" and custom or obj("chainsaw.CameraSystem", { get_MainCameraController = real }) end,
        addr = function(o) return o and o:get_address() or 0 end, hold = function(o) return o end, node = function(o, i) return objects[o:read_qword(i)] end,
        comp = function(go, t) return go.who and t == "chainsaw.HideCameraNear" and go.who.near or nil end,
        sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, find_type_definition = function(n) return { get_method = function(_, m) return n .. "." .. m end } end, hook = function(m, a, b) hooks[m] = { a, b } end,
            to_managed_object = function(a) return type(a) == "table" and a or objects[a] end, to_ptr = function(a) return a end, to_int64 = function(a) return type(a) == "table" and a.a or a end,
            create_managed_string = function(s) return obj("System.String", nil, 0x14 + #s * 2) end, create_instance = function(n) return obj(n) end },
    }, { __index = _G })
    assert(load(part(";(function()\nlocal framing = {", "---------------------------------------------------------------- turns that the camera makes by itself"), "blocks", "t", env))()
    assert(load(part("local function sight(d)", "-- The laser of a gun ends"), "shots", "t", env))()
    aim = assert(load(part("local function aim_camera()", "---------------------------------------------------------------- doors for player 2", " return aim_camera"), "camera", "t", env))()
    F, L = C.framing, C.lens
end
local function told(what) for _, l in ipairs(out) do if l:find(what, 1, true) then return l end end end
-- what the game does by itself with the glass of each one, every frame, and then the camera step of the mod
local GLASS = { [one] = false, [two] = false }
local function glasses(p)
    local w = p.guns[p.armed]
    local want = p.aiming and (p.sight == "optical" or p.sight == "thermal")
    local h = hooks["chainsaw.PlayerEquipment." .. (want and "activateScope" or "deactivateScope")]
    STORE = {}
    if h[1]({ 7, p.gear }) ~= "skip" and w then
        weapons.layer = want or false
        w.scope:write_byte(0x180, want and 1 or 0)
    end
    if h[2] then h[2](0) end
end
two.gear.calls.deactivateScope = function() local a = two.aiming two.aiming = false glasses(two) two.aiming = a end
local PLAIN, PUMPING, CHANGES, FIXED = 0x100, 1 << 62 | 0x100, 0x2100, 0x1100
local function frame(bits, pressed)
    C.n, bits = C.n + 1, bits or 0
    two.c:write_qword(0x270, bits)
    two.aiming, C.aim = bits & 0x3100 == 0x100, bits ~= 0 or pressed == true
    glasses(one) glasses(two)
    aim()
end
local function frames(n, bits) for _ = 1, n do frame(bits) end end
local function place(state)                     -- where the camera of the game would be
    local s, q = PLACES[state], camera(C.yaw, C.pitch)
    return add(add(add(two.stood, BONES[s[1]]), turn(q, s[2])), turn(q, V(0, 0, 1)), s[3])
end
local function there(state) return far(C.eye, place(state)) < 2e-3 end
local function masks(p) local t = {} for _, m in ipairs(p.meshes) do t[#t + 1] = m.id end t[#t + 1] = p.strands[1].calls.get_RefStrands.id return table.concat(t, " ") end
local function six(n) return string.rep(n .. " ", 5) .. n end
local ALL, NOT1, NOT2 = six(31), six(2), six(1)         -- what is left to a body that is only for the other half
fresh()
---- a pistol
one.gun(4000, 0x900) two.gun(4000, 0x900)
one.armed, two.armed = 4000, 4000
frames(120, PLAIN)
check(there(HOLD) and L.on == nil and masks(two) == ALL and L.slow() == 1, "a pistol is aimed over the shoulder, as before")
---- iron sights
local rifle = two.gun(4400, 0x700)
two.armed, two.sight = 4400, "iron"
frames(60) frames(120, 0)
check(there(NORMAL), "walking with a rifle")
local before, step = C.eye, 0
C.yaw = 0.4
frames(80, 0) before = C.eye
for i = 1, 40 do frame(PLAIN) step = max(step, far(C.eye, before)) before = C.eye if i == 16 then check(far(C.eye, place(IRON)) < 0.05, "in a quarter of a second it is behind the rifle") end end
check(there(IRON) and step < 0.3, "with the sights of the gun it goes where the game would put it, without jumping: " .. string.format("%.2f m in a frame at most", step))
check(near(env.cam.c.fov, F.half(40), 1e-3), "and sees as much as the game would")
check(masks(two) == NOT2 and told("the camera is inside player 2: 6 pieces of its body are left out of its half, output 31 to 1"), "its own body, with its hair, is left out of its half only")
check(rifle.shown and L.slow() == 1 and not L.through(), "the rifle is there, and the stick is as fast as always")
local back = 0
before = C.eye
for i = 1, 60 do frame(0) back = max(back, far(C.eye, before)) before = C.eye if i == 14 then check(masks(two) == ALL, "its body is back soon after") end end
frames(60, 0)
check(there(NORMAL) and back < 0.3, "and the camera goes back without jumping")
---- the scope
two.sight = "optical"
frames(40, PLAIN)
check(there(SCOPE) and L.on == SCOPE, "with a scope it goes behind the glass")
check(not rifle.shown and rifle.scope:read_byte(0x180) == 1, "the body of the rifle is not in front of the glass, which is on")
check(rifle.output.id == 2 and told("the glass of player 2 is drawn by output 2"), "the glass is drawn as in the game")
check(env.cam.ro.id == 10 and C.out2 == 8 and told("half 2 is drawn by outputs 2 and 8"), "and what is only for half 2 has another number meanwhile")
check(told("scope of player 2, situation 8, weapon 4400: its small camera is 0.14 m ahead"), "the report says where the small camera of the gun is: " .. tostring(told("scope of player 2, situation 8")))
frames(8, PLAIN) check(near(L.slow(), 0.6), "without zoom the stick is as fast as the game has it for that scope")
two.zoom = 1 frames(8, PLAIN) check(near(L.slow(), 0.2), "and slower with all of it") two.zoom = 0
local shell = obj("chainsaw.BehaviorTreeAction_MFSM_GenerateShell")
shell:write_qword(0x28, two.head)
local shoot = hooks["chainsaw.BehaviorTreeAction_MFSM_GenerateShell.trySetupTransform(chainsaw.BehaviorTreeAction_MFSM_GenerateShell.GenerateFollowTarget, via.vec3, via.Quaternion)"][1]
local function shot(by) shell:put(0x100, 0, 0, 0) return shoot({ 7, shell, by, shell.a + 0x100, shell.a + 0x110 }), V(shell:read_float(0x100), shell:read_float(0x104), shell:read_float(0x108)) end
local r, from = shot(3)
check(r == nil and L.shots == 1 and C.shots == 1, "a shot goes to what is in the middle of the glass: the game does it")
r, from = shot(0)
check(r == "skip" and far(from, add(C.eye, C.fwd, C.back + 0.3)) < 1e-3 and near(C.back, 0.12, 1e-3), "one that starts from the view starts in front of the glass")
frame(PUMPING) frames(40, PUMPING)
check(there(PUMP) and rifle.shown and masks(two) == ALL and L.on == nil, "getting the next round in is seen from over the shoulder, with the rifle and the body back")
r, from = shot(3) check(r == "skip" and far(from, add(C.eye, C.fwd, C.back + 0.3)) < 1e-3, "and from there shots go where the crosshair is")
frames(40, PLAIN) check(there(SCOPE) and not rifle.shown, "and then to the glass again")
frame(0, true) frame(PLAIN) check(there(SCOPE) and L.on == SCOPE, "one frame without the mark of aiming changes nothing")
---- when the game does not look through it either
two.c:write_byte(0x2CD, 1) frames(60, PLAIN) check(there(HOLD) and L.blind == nil, "with the rifle against a wall it is over the shoulder, and without a crosshair, as for player 1") two.c:write_byte(0x2CD, 0)
two.head:write_byte(0x370, 1) frames(60, PLAIN) check(there(HOLD), "the same with somebody of ours in front")
two.head:write_byte(0x372, 1) frames(60, PLAIN) check(there(SCOPE), "but not if it is in armour") two.head:write_byte(0x370, 0) two.head:write_byte(0x372, 0)
for _, b in ipairs({ CHANGES, FIXED }) do frames(60, b) check(there(HOLD), string.format("nor while it does something else with the gun, %x", b)) end
---- player 1 looks through another one with the same picture
local rifle1 = one.gun(4400, 0x700)
one.armed, one.sight = 4400, "optical"
frames(40, PLAIN) check(there(SCOPE), "player 1 has a rifle too, and is not using it")
one.aiming = true now1:write_dword(0x10, 8)
eye1_at = add(one.stood, V(0.05, 1.62, 0.18))
frame(PLAIN) frame(PLAIN)
check(rifle.scope:read_byte(0x180) == 0 and rifle1.scope:read_byte(0x180) == 1 and weapons.layer == true, "there is one picture for both: player 1 keeps it, with its effect")
frames(60, PLAIN)
check(there(HOLD) and rifle.shown and masks(two) == ALL and L.blind == C.n and L.waits == 1, "player 2 aims over its shoulder meanwhile, with a crosshair of ours")
check(rifle.scope:read_byte(0x180) == 0, "and its glass stays off")
check(rifle1.output.id == 2 and masks(one) == six(8) and one.near.on == false, "the body of player 1 is only left out of its own half: player 2 sees all of it")
check(told("scope of player 1, weapon 4400"), "the report has what the glass of player 1 is like, to compare")
check(env.cam.ro.id == 10 and C.out2 == 8, "the interface of player 2 is not for the glass of player 1 either")
two.sight, L.waits = nil, 0
weapons.layer = nil frames(3, 0) check(weapons.layer == true, "a rifle in the hands of player 2 does not take the effect of the glass from player 1")
two.sight = "optical"
rifle.scope:read_qword(0x80) objects[rifle.scope:read_qword(0x80)]:write_qword(0x10, 0x701)
frames(60, PLAIN) check(there(SCOPE) and rifle1.scope:read_byte(0x180) == 1 and rifle.scope:read_byte(0x180) == 1, "with a picture for each both look at once")
check(rifle1.output.id == 6 and rifle.output.id == 18 and masks(one) == six(24) and masks(two) == six(5), "each glass has a number more then, and each body the one of the other glass")
objects[rifle.scope:read_qword(0x80)]:write_qword(0x10, 0x700)
frames(60, PLAIN) check(there(HOLD) and rifle1.output.id == 2 and masks(one) == six(8), "one picture again")
one.aiming = false now1:write_dword(0x10, 6)
frames(3, PLAIN) check(L.on == SCOPE, "player 1 lowers its rifle and player 2 has the glass")
eye1_at = V(20, 3.6, 28)
frames(30, PLAIN) check(masks(one) == ALL and one.near.on == true and there(SCOPE), "player 1 is as the game had it")
---- it is not taken over if the body has begun to vanish already
one.near.hidden = true one.aiming = true two.sight = "iron" now1:write_dword(0x10, 8) eye1_at = add(one.stood, V(0.05, 1.62, 0.18))
frames(30, PLAIN) check(masks(one) == ALL and one.near.on, "a body that the game is hiding is left to the game")
one.near.hidden, one.aiming = nil, false now1:write_dword(0x10, 6) eye1_at = V(20, 3.6, 28) two.sight = "optical"
---- numbers that are missing or make no sense
frames(60, 0) fresh() rifle.shown = true
local kept = PLACES[SCOPE]
PLACES[SCOPE] = nil frames(60, PLAIN) check(there(HOLD) and L.blind == C.n and L.bad[SCOPE << 32 | 4400], "without numbers for it, over the shoulder with a crosshair of ours")
fresh() PLACES[SCOPE] = { "scope", V(0, 0, 0), 3, 38 } frames(60, PLAIN) check(there(HOLD) and told("situation 8, weapon 4400: those numbers make no sense"), "the same if they make no sense")
fresh() PLACES[SCOPE] = kept two.muzzle = V(0.6, 1.2, 0.3) frames(100, PLAIN) check(there(HOLD) and rifle.shown and told("that is not in front of camera 2"), "and if the glass is not in front of the camera") two.muzzle = nil
places() fresh() PLACES[PUMP] = nil frames(40, PLAIN) frames(60, PUMPING) check(there(HOLD), "nor does it need the ones for the next round") frames(40, PLAIN) check(there(SCOPE), "the scope goes on working")
places()
---- a wall behind it
fresh() two.sight, two.armed = nil, 4000
frames(100, 0) check(masks(two) == ALL, "on foot")
walls = 0.3 frames(20, 0) check(C.free < 0.2 and masks(two) == NOT2, "a wall pushes the camera into its body, which does not cover the picture: as for player 1")
walls = nil frames(60, 0) check(C.free > 0.9 and masks(two) == ALL, "and it is back when there is room")
two.armed, two.sight = 4400, "optical"
walls = 0.3 frames(60, PLAIN) check(there(SCOPE), "behind the glass walls do not matter") walls = nil
---- leaving
one.aiming = true two.sight = "iron" now1:write_dword(0x10, 8) eye1_at = add(one.stood, V(0.05, 1.62, 0.18)) frames(40, PLAIN)
check(masks(one) == six(24) and masks(two) == six(5) and rifle1.output.id == 6, "both look along their guns, player 1 through a glass")
L.leave()
check(env.cam.ro.id == 2 and C.out2 == 2 and masks(one) == ALL and masks(two) == ALL and one.near.on and rifle1.output.id == 2 and L.on == nil, "when the screen is not split any more everything is as it was")
one.aiming = false now1:write_dword(0x10, 6) eye1_at = V(20, 3.6, 28)
---- what each picture shows. In a photo of the console the glass of player 2 had the sky, a barrel and a chest, and nothing of
---- the ground, the walls and player 1: the game does not let those be drawn by any output but its two
local world = { ground = 3, wall = 3, barrel = 31, chest = 31, ["health of player 1"] = 1, ["health of player 2"] = 2 }
local function sees(id)
    world["player 1"], world["player 2"] = one.meshes[1].id, two.meshes[1].id
    local l = {}
    for n, m in pairs(world) do if m & id ~= 0 then l[#l + 1] = n end end
    table.sort(l)
    return table.concat(l, ", ")
end
local function dressed(id) for _, p in ipairs({ one, two }) do for _, m in ipairs(p.meshes) do m.id = id end p.strands[1].calls.get_RefStrands.id = id end end
local function played(n, bits) for _ = 1, n do world["health of player 2"] = C.out2 or 2 frame(bits) end end        -- its panels are looked at every frame, before the camera
local BOTH = "barrel, chest, ground, "
dressed(3) fresh() two.sight, one.sight = "optical", "optical"
rifle.output.id, rifle1.output.id = 2, 2
played(60, 0)
check(sees(1) == BOTH .. "health of player 1, player 1, player 2, wall" and sees(env.cam.ro.id) == BOTH .. "health of player 2, player 1, player 2, wall" and env.cam.ro.id == 2, "on foot each half has the world, both players and its own interface")
local odd
for i = 1, 90 do played(1, PLAIN) if not sees(env.cam.ro.id):find("health of player 2", 1, true) or sees(1):find("health of player 2", 1, true) then odd = odd or i end end
check(sees(rifle.output.id) == BOTH .. "player 1, wall", "through the glass player 2 sees the world and player 1, and nothing of its interface nor of itself: " .. sees(rifle.output.id))
check(sees(env.cam.ro.id) == BOTH .. "health of player 2, player 1, wall", "around the glass there is all of it but its own body: " .. sees(env.cam.ro.id))
check(sees(1) == BOTH .. "health of player 1, player 1, player 2, wall", "half 1 is as always")
for i = 1, 30 do played(1, 0) if not sees(env.cam.ro.id):find("health of player 2", 1, true) or sees(1):find("health of player 2", 1, true) then odd = odd or 100 + i end end
check(not odd and env.cam.ro.id == 2 and world["health of player 2"] == 2 and masks(two) == six(3), "then all of it goes back to its number, and the interface was not missing for a single frame: " .. tostring(odd))
one.aiming = true now1:write_dword(0x10, 8) eye1_at = add(one.stood, V(0.05, 1.62, 0.18)) two.sight = nil
played(60, 0)
check(sees(rifle1.output.id) == BOTH .. "player 2, wall" and sees(env.cam.ro.id) == BOTH .. "health of player 2, player 1, player 2, wall", "the glass of player 1 has the world and player 2, and half 2 goes on as always: " .. sees(rifle1.output.id))
two.sight = "iron" played(60, PLAIN)
check(sees(rifle1.output.id) == BOTH .. "player 2, wall" and not sees(env.cam.ro.id):find("player 2$") and sees(env.cam.ro.id) == BOTH .. "health of player 2, player 1, wall", "also when the body of player 2 is not for its own half: " .. sees(env.cam.ro.id))
two.sight = "optical" objects[rifle.scope:read_qword(0x80)]:write_qword(0x10, 0x701) played(60, PLAIN)
check(sees(rifle1.output.id) == BOTH .. "player 2, wall" and sees(rifle.output.id) == BOTH .. "player 1, wall", "with both at it each one sees the other: " .. sees(rifle1.output.id) .. "; " .. sees(rifle.output.id))
objects[rifle.scope:read_qword(0x80)]:write_qword(0x10, 0x700)
one.sight, two.sight = "iron", "optical" now1:write_dword(0x10, 7) played(60, PLAIN)
check(sees(rifle.output.id) == BOTH .. "player 1, wall" and sees(1) == BOTH .. "health of player 1, player 2, wall", "player 1 with the sights of its gun is seen through the glass of player 2: " .. sees(rifle.output.id))
one.aiming, one.sight = false, "optical" now1:write_dword(0x10, 6) eye1_at = V(20, 3.6, 28)
played(60, 0) check(masks(one) == six(3) and masks(two) == six(3) and env.cam.ro.id == 2 and rifle.output.id == 2 and rifle1.output.id == 2, "and everything is as it was")
dressed(31)
---- the picture on the glass, in focus. In the photos it was all as blurred, near and far
rifle.scope:write_float(0x70, 0.5) rifle.scope:write_float(0x6C, 0.5) rifle.lens.on = true
frames(30, PLAIN) check(rifle.lens.on and rifle1.lens.on, "it comes into focus as the game does it")
frames(40, PLAIN) check(not rifle.lens.on and rifle1.lens.on and told("focus of the glass of player 2: 0.00 of the way, at 0.50 m, zoom 0.00 of 0.00, blurs true, kind 2"), "and then it is sharp: " .. tostring(told("focus of the glass")))
rifle.scope:write_float(0x6C, 1) frames(3, PLAIN) check(rifle.lens.on, "with another zoom it does it again") rifle.scope:write_float(0x70, 1)
frames(45, PLAIN) check(not rifle.lens.on, "and is sharp again")
rifle.lens.on = true frames(2, PLAIN) check(not rifle.lens.on, "also if somebody turns the blur on")
frames(20, 0) check(rifle.lens.on, "the gun gets it back as it was")
frames(60, PLAIN) L.leave() check(rifle.lens.on, "also when player 2 leaves")
---- the brakes
L.leave() files["re4coop_scope.json"] = nil fresh() two.sight = "optical"
frames(60, 0) check(files["re4coop_scope.json"] == nil, "nothing is noted while nobody uses it")
frames(20, PLAIN) check(files["re4coop_scope.json"].trying == 2, "the first time is noted")
frames(620, PLAIN) check(files["re4coop_scope.json"].trying == nil and files["re4coop_scope.json"].two == true and told("scope of player 2: ten seconds without trouble"), "after ten seconds it is trusted for good")
one.aiming = true now1:write_dword(0x10, 8) frames(20, 0) check(files["re4coop_scope.json"].trying == 1 and files["re4coop_scope.json"].two == true, "what is done for player 1 is noted apart")
L.leave() check(files["re4coop_scope.json"].trying == nil, "leaving is not closing by itself")
one.aiming = false now1:write_dword(0x10, 6)
files["re4coop_scope.json"] = { version = 2, trying = 2 } fresh()
check(told("@The scope of player 2 is left out this time") and files["re4coop_scope.json"].trying == nil, "if the game closed while trying, it is said and left out, once")
rifle.shown = true frames(60, PLAIN) check(there(HOLD) and L.blind == C.n and rifle.shown and rifle.scope:read_byte(0x180) == 0, "then a rifle is aimed over the shoulder with a crosshair of ours, and its glass is not even turned on")
files["re4coop_scope.json"] = { version = 2, trying = 1, two = true } fresh()
one.aiming = true two.sight = "iron" now1:write_dword(0x10, 8) eye1_at = add(one.stood, V(0.05, 1.62, 0.18)) rifle1.output.id = 2 frames(60, PLAIN)
check(there(IRON) and masks(one) == ALL and one.near.on and rifle1.output.id == 2, "and if it was with player 1, only its half is left as the game has it")
print("RESULT: player 2 looks along its gun as in the game (" .. n_ok .. ")")
