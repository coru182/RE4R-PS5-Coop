-- Rifles in the hands of player 2: scopes and iron sights. The camera of the game for them, what is only left out of one
-- half, the glass that both players may share, and where the shots go. And the body of player 2 next to camera 1. The memory
-- of the game is made up here.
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
local FOCUS = { [NORMAL] = { moved = 0.4 }, [IRON] = { f = 2.8, moved = 3, near = 2 }, [SCOPE] = { moved = 5, leaves = 1 } }       -- what is in focus in each one, where it is not the usual
local function places()
    PLACES = { [NORMAL] = { "Hips", V(0.45, 0.5, 0), 2.0, 68 }, [HOLD] = { "Neck_0", V(0.3, 0.05, 0), 0.9, 50 }, [PUMP] = { "Neck_0", V(0.35, 0.1, 0), 0.8, 48 },
        [IRON] = { "sight", V(0, 0.03, 0), 0.2, 40 }, [SCOPE] = { "scope", V(0, 0, 0), 0.12, 38 }, [THERMAL] = { "scope", V(0, 0, 0), 0.12, 38 } }
end
places()
local BONES = { Hips = V(0, 1.0, 0), Neck_0 = V(0, 1.5, 0.1), sight = V(0.05, 1.56, 0.42), scope = V(0.05, 1.62, 0.3) }
local function gives(v) return function() return v end end
local weapons = {}
---- things of the world: each hangs from another one, and what is drawn of it is a piece with its outputs
local ROOT
local function thing(name, up)
    local go = obj("via.GameObject", { get_Valid = function(o) return not o.gone end, get_Name = name, get_DrawSelf = function(o) return o.drawn end, set_DrawSelf = function(o, v) o.drawn = v end, get_Folder = false })
    local t = obj("via.Transform", { get_GameObject = go, get_Child = function(o) return o.kids[1] end, get_Parent = function(o) return o.up end, set_LocalPosition = function(o, v) o.at = v end, set_LocalRotation = function(o, q) o.q = q end,
        get_Next = function(o) for i, k in ipairs(o.up and o.up.kids or {}) do if k == o then return o.up.kids[i + 1] end end end, set_Parent = function(o, k) o.up = k k.kids[#k.kids + 1] = o end })
    t.kids, go.drawn, go.has, go.t = {}, true, {}, t
    go.calls.get_Transform = t
    go.calls["createComponent(System.Type)"] = function(o, k) return o.make(k) end
    if up then t:call("set_Parent", up.t) end
    return go
end
local function piece(what, go, id)
    local x = obj(what, { get_Valid = function() return not go.gone end, get_GameObject = go, get_RenderOutputID = function(o) return o.id end, set_RenderOutputID = function(o, v) assert(v & 31 ~= 0, "drawn by nobody") o.id = v end })
    x.id, x.go = id or 31, go
    if what == "via.render.Mesh" then
        x.parts = { [0] = true }
        x.calls.getMesh, x.calls.get_Material, x.calls.get_MeshReady = function(o) return o.model end, function(o) return o.look end, true
        x.calls.setMesh, x.calls.set_Material = function(o, m) o.model = m for i = 0, m.count - 1 do o.parts[i] = true end end, function(o, m) o.look = m end
        x.calls.getPartsEnableCount = function(o) return o.model and o.model.count or 0 end
        x.calls["setPartsEnable(System.UInt64, System.Boolean)"] = function(o, i, v) o.parts[i] = v end
    end
    go.has[what] = x
    return x
end
local function player(name, stood)
    local p = { stood = stood, armed = 4400, body = thing("ch0_" .. name) }
    -- the game: _IsHide is true for a body that is there to be seen, and its list has what was put on first
    p.near = obj("chainsaw.HideCameraNear", { get_Valid = true, get_Enabled = function(o) return o.on end, set_Enabled = function(o, v) o.on = v end, get_IsHide = function(o) return not o.hidden end, get_Alpha = function(o) return o.hidden and 0 or 1 end })
    p.near.on = true
    p.near:put(0x68, 1.0, 2.5) p.near:write_qword(0x10, p.body)
    p.body.has["chainsaw.HideCameraNear"] = p.near
    p.own, p.hairs = {}, {}
    p.body.t.calls["getJointByHash(System.UInt32)"] = function(_, h) return h == 0xE0 and obj("via.Joint", { get_Position = function() return add(p.stood, V(0, 1.64, 0.05)) end }, 0x80) or nil end
    for i, n in ipairs({ "body", "head", "cloth", "holster" }) do p.own[i] = piece("via.render.Mesh", thing(n, p.body)) end
    local hair = thing("Hair", p.own[2].go)
    p.hairs[1] = piece("via.render.Mesh", hair)
    p.hairs[2] = piece("via.render.Strands", hair)
    hair.has["chainsaw.StrandsController"] = obj("chainsaw.StrandsController", { get_RefStrands = p.hairs[2] })
    p.hairs[3] = piece("via.render.Mesh", thing("ch0_acc", p.own[2].go))       -- its name does not tell
    local gone = { piece("via.render.Mesh", thing("body")), piece("via.render.Mesh", thing("head")) }        -- another look that it had before
    for _, m in ipairs(gone) do m.go.gone = true end
    p.near.calls.get_ChildrenMeshList = obj("list", { get_Count = 2, ["get_Item(System.Int32)"] = function(_, i) return gone[i + 1] end })
    p.near.calls.get_ChildrenStrandsList = obj("list", { get_Count = 0 })
    p.wears = obj("list") p.wears:write_dword(0x1C, 3)
    for i, m in ipairs({ gone[1], p.own[1], p.own[2] }) do p.wears:write_qword(0x20 + i * 24 - 8, m) end
    p.guns = {}
    p.gear = obj("chainsaw.PlayerEquipment", { get_EquipWeaponID = function() return p.armed end, ["getWeapon(chainsaw.WeaponID)"] = function(_, id) return p.guns[id] end,
        get_IsEnableIronSight = function() return p.sight == "iron" end, get_IsEnableOpticalScope = function() return p.sight == "optical" end, get_IsEnableSpecialOpticalScope = false,
        get_IsEnableThermalScope = function() return p.sight == "thermal" end, getScopeZoomRate = function() return p.zoom or 0 end })
    p.head = obj("chainsaw.PlayerHeadUpdater", { get_IsEquipGrenade = false })
    p.head:write_qword(0x328, p.gear)
    p.c = obj("chainsaw.PlayerBaseContext", { get_HeadUpdater = p.head, get_BodyGameObject = p.body, get_Position = function() return p.stood end, get_IsHoldVariation = false,
        get_CostumeMeshList = obj("costume", { }), get_BodyUpdater = obj("chainsaw.PlayerBodyUpdater", { get_HairMesh = p.hairs[3] }) })
    p.c.calls.get_CostumeMeshList.get_field = function(_, n) assert(n == "_entries") return p.wears end
    function p.gun(id, picture)                 -- a gun with a scope: its picture, its small camera and what draws it
        local w, o = obj("chainsaw.Gun", { get_Valid = true }), obj("chainsaw.ScopeController", { get_Valid = true })
        local t = obj("via.Transform", { get_Position = function() return add(p.stood, p.muzzle or add(BONES.scope, V(0, 0, 0.02))) end, get_AxisZ = function() return p.ahead or V(0, 0, -1) end, get_Parent = nil })
        local go = thing("wp" .. id, p.body)
        w.mesh = piece("via.render.Mesh", go)
        w.mesh:call("setMesh", { count = 5 }) w.mesh.look = "steel"
        w.calls.get_GameObject, w.calls.get_Mesh = go, w.mesh
        w.shown = true
        w.calls["setScopeWeaponDisp(System.Boolean)"] = function(o2, v) o2.shown, o2.mesh.parts[0] = v, v end          -- its first part is all of it but what is put on it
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
    local d = FOCUS[q:read_dword(0x10)] or {}
    p:put(0xB8, d.most or 1.5, d.near or 3, d.f or 4.8, d.sensor or 0.05, d.moved or 0):write_dword(0xCC, d.leaves or 0)
    return obj("chainsaw.PlayerCameraTransitionParam", { get_Param = p:put(0x18, s[4]):put(0x24, -60, 120) })
end })
local now1 = obj("chainsaw.PlayerCameraStateParam")
follower:write_qword(0x178, now1) follower:write_qword(0x180, now1)
local list = obj("list")
list:write_dword(0x1C, 5) list:write_qword(0x20, follower)
local status = obj("chainsaw.CameraStatus", { Clone = function() return obj("chainsaw.CameraStatus") end })
local real = obj("chainsaw.MainCameraController", { get_FovRate = 1.0, get_TargetHeadJoint = obj("via.Joint", { get_NameHash = 0xE0 }) })
-- what is blurred of a picture: by how many of its points, for something at that distance. Nothing, if it is off
local function defocus(on) 
    local d = obj("via.render.DepthOfField", { get_Valid = true, set_Enabled = function(o, v) o.on = v o.turned = (o.turned or 0) + 1 end, get_Enabled = function(o) return o.on end, getDepthOfFieldType = function(o) return o.kind end, setDepthOfFieldType = function(o, v) o.kind = v end })
    for _, n in ipairs({ "MaxCocSize", "NearBokehSmoothPower", "FNumber", "SensorSize", "FocusDistance", "BokehControl" }) do d.calls["get_" .. n], d.calls["set_" .. n] = function(o) return o[n] end, function(o, v) assert(v == v, n) o[n] = v end end
    d.on, d.kind, d.MaxCocSize, d.NearBokehSmoothPower, d.FNumber, d.SensorSize, d.FocusDistance, d.BokehControl = on, 0, 1.5, 3, 4.8, 0.05, 3, 0
    return d
end
local function blot(d, fov, z)
    if not d.on or z < d.FocusDistance and d.BokehControl == 1 or z > d.FocusDistance and d.BokehControl == 2 then return 0 end
    local f = d.SensorSize / (2 * math.tan(math.rad(fov) / 2))
    return f * f / (d.FNumber * (d.FocusDistance - f)) * abs(z - d.FocusDistance) / z / d.SensorSize * 960
end
real:write_qword(0x98, list) real:write_qword(0xD8, status)
local eye1, eye1_at, eye1_z = obj("via.Transform"), V(20, 3.6, 28), V(0, 0, -1)
eye1.calls = { get_Position = function() return eye1_at end, get_AxisZ = function() return eye1_z end, get_Rotation = camera(0, 0) }
local main_go, main_cam = obj("via.GameObject", { get_Transform = eye1 }), obj("via.Camera", { get_FOV = 28 })
local custom = obj("chainsaw.WeaponCustomManager", { ["getScopeParam(chainsaw.Arms)"] = function() return obj("chainsaw.ScopeParam"):put(0x30, 0.2, 0.6) end })
local STATIC = {                                -- what is not asked of an object
    ["create(System.String, via.Folder)"] = function(_, _, name) local go = thing(name) go.make = function(k) return piece(k, go) end return go end,
    destroy = function(_, _, go)
        assert(not go.gone, "destroyed twice")
        go.gone = true
        local l = go.t.up and go.t.up.kids or {}
        for i = #l, 1, -1 do if l[i] == go.t then table.remove(l, i) end end
    end,
}
---- the blocks
local out, files, hooks, STORE, walls = {}, { ["re4coop_scope.json"] = { version = 3, one = true, two = true, body = true, rifle = true } }, {}, {}, nil      -- nothing is new until the last part
local C, F, L, env, aim, half
local HIDDEN = V(0, 0, 0)
local function fresh()
    if L then L.leave() end
    out, hooks, files["re4coop_camera.json"] = {}, {}, nil
    local ro = obj("via.render.RenderOutput", { get_Valid = true, get_RenderOutputID = function(x) return x.id end, set_RenderOutputID = function(x, v) x.id = v x.set = (x.set or 0) + 1 end })
    ro.id = 2
    local cam = { on = true, whole = false, dof = { defocus(true), defocus(true) }, fov = 26, ro = ro, go = thing("re4coop_camera2"), c = obj("via.Camera", { set_FOV = function(o, v) o.fov = v end }) }
    cam.dof[1].kind = 2
    cam.tr = obj("via.Transform", { set_Position = function(o, v) o.at = v end, set_Rotation = function(o, q) o.q = q end })
    C = { n = 100, p1 = one.c, p2 = two.c, head = two.head.a, head1 = one.head.a, gear = two.gear.a, body = two.body.a, reach = { up = 1.4, down = 1.4 }, yaw = 0, pitch = 0, shots = 0, two = {}, bag = {}, armed = true }
    C.kick = { angles = function(x, y, z) return math.atan(x, z), math.asin(max(-1, min(1, y))) end, ready = function() end, measure = function() end, shake = function() return true end,
        view = function() local q = camera(C.yaw, C.pitch) return q.x, q.y, q.z, q.w end, ahead = function(x, y, z, w) local f = look(Quaternion.new(w, x, y, z)) return f.x, f.y, f.z end }
    C.twin = { on = function() return true end, usable = function() return true end }
    C.model = {}
    env = setmetatable({ C = C, cam = cam, max = max, min = min, abs = abs, sqrt = math.sqrt, pi = pi, sin = sin, cos = cos, cast = { fit = { tall = 1 }, at = function(o, i) return objects[o:read_qword(i)] end }, main_camera = function() return main_go, main_cam end,
        wall = function() return walls end, person = function() end, log = { info = function(s) out[#out + 1] = s end },
        json = { load_file = function(n) return files[n] end, dump_file = function(n, v) files[n] = v end }, thread = { get_hook_storage = function() return STORE end },
        try = function(_, f, ...) return f(...) end, single = function(n) return n == "chainsaw.WeaponCustomManager" and custom or obj("chainsaw.CameraSystem", { get_MainCameraController = real }) end,
        addr = function(o) return o and o:get_address() or 0 end, hold = function(o) return o end, node = function(o, i) return objects[o:read_qword(i)] end,
        comp = function(go, t) return go.has and go.has[t] end,
        sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, find_type_definition = function(n) return { get_method = function(_, m) return { name = n .. "." .. m, call = STATIC[m] } end } end, hook = function(m, a, b) hooks[m.name] = { a, b } end, typeof = function(n) return n end,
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
local function vanish(p)                         -- the body of whoever has camera 1 in it is not drawn, for nobody; but never the one of player 1, nor while player 1 looks through a glass
    local h = hooks["chainsaw.HideCameraNear.checkNear"]
    STORE = {}
    if h then h[1]({ 7, p.near }) end
    local e, near1 = eye1_at, 0
    if p ~= one and now1:read_dword(0x10) < 8 and (e.x - p.stood.x) ^ 2 + (e.z - p.stood.z) ^ 2 < p.near:read_float(0x68) ^ 2 and e.y > p.stood.y and e.y < p.stood.y + p.near:read_float(0x6C) then near1 = 1 end
    if h and h[2] then near1 = h[2](near1) end
    p.near.hidden = near1 & 0xFF ~= 0
end
two.gear.calls.deactivateScope = function() local a = two.aiming two.aiming = false glasses(two) two.aiming = a end
local PLAIN, PUMPING, CHANGES, FIXED = 0x100, 1 << 62 | 0x100, 0x2100, 0x1100
local function frame(bits, pressed)
    C.n, bits = C.n + 1, bits or 0
    two.c:write_qword(0x270, bits)
    two.aiming, C.aim = bits & 0x3100 == 0x100, bits ~= 0 or pressed == true
    glasses(one) glasses(two)
    vanish(one) vanish(two)
    aim()
end
local function frames(n, bits) for _ = 1, n do frame(bits) end end
local function place(state)                     -- where the camera of the game would be
    local s, q = PLACES[state], camera(C.yaw, C.pitch)
    return add(add(add(two.stood, BONES[s[1]]), turn(q, s[2])), turn(q, V(0, 0, 1)), s[3])
end
local function there(state) return far(C.eye, place(state)) < 2e-3 end
-- what is drawn of each one by a camera with those outputs
local function drawn(x, id) return x.go.drawn and not x.go.gone and x.id & id ~= 0 end
local function of(p, list, id)
    local n = 0
    for _, x in ipairs(list) do if drawn(x, id) and not p.near.hidden then n = n + 1 end end
    return n == #list and "all" or n == 0 and "none" or n .. " of " .. #list
end
local function copies() local n, c = 0, nil for _, o in pairs(objects) do if o.type == "via.GameObject" and o.calls.get_Name == "re4coop_gun" and not o.gone then n, c = n + 1, o end end return n, c end
local function gun(p, id)                       -- the parts of the gun in its hands that are drawn
    local w, t = p.guns[p.armed], {}
    if drawn(w.mesh, id) then for i = 0, 4 do t[i] = w.mesh.parts[i] and 1 or 0 end end
    for _, k in ipairs(w.mesh.go.t.kids) do
        local x = k.calls.get_GameObject.has["via.render.Mesh"]
        if x and drawn(x, id) then for i = 0, 4 do t[i] = (t[i] or 0) + (x.parts[i] and 1 or 0) end end
    end
    local l = {}
    for i = 0, 4 do if (t[i] or 0) > 1 then return "twice" elseif t[i] == 1 then l[#l + 1] = i end end
    return #l == 5 and "all" or #l == 0 and "none" or #l == 4 and l[1] == 1 and "only the scope" or table.concat(l, " ")
end
local function looks(p, id) return of(p, p.own, id) .. ", hair " .. of(p, p.hairs, id) .. ", gun " .. gun(p, id) end
local WHOLE = "all, hair all, gun all"
local function untouched(p) for _, l in ipairs({ p.own, p.hairs, { p.guns[p.armed].mesh } }) do for _, x in ipairs(l) do if x.id ~= 31 then return false end end end return p.near.on and not p.near.hidden end
fresh()
---- a pistol
one.gun(4000, 0x900) two.gun(4000, 0x900)
one.armed, two.armed = 4000, 4000
frames(120, PLAIN)
check(there(HOLD) and L.on == nil and untouched(two) and L.slow() == 1, "a pistol is aimed over the shoulder, as before")
check(looks(two, 1) == WHOLE and looks(two, env.cam.ro.id) == WHOLE, "both halves have all of player 2")
---- camera 1 next to it. The first time player 2 came in on the console it was 90 cm from camera 1, and only its gun was to be seen
local far1 = eye1_at
eye1_at = add(two.stood, V(-0.23, 1.5, 0.88))
frame(0)
check(looks(two, 2) == WHOLE and looks(two, 1) == "none, hair none, gun none", "with camera 1 in its body player 2 is only left out of half 1, gun and all: " .. looks(two, 2) .. "; " .. looks(two, 1))
check(told("camera 1 is inside player 2, who is left out of half 1 only: 8 pieces, 3 of hair, output 31 to 30") and L.hidden == 1, "the report says so: " .. tostring(told("camera 1 is inside")))
local seen2, seen1 = true, 0
for i = 1, 200 do
    eye1_at = add(two.stood, V(0, 1.5, 1.0 + 0.01 * sin(i)))                  -- right at the edge
    local was = looks(two, 1)
    frame(0)
    seen2 = seen2 and looks(two, 2) == WHOLE
    if looks(two, 1) ~= was then seen1 = seen1 + 1 end
end
check(seen2 and seen1 <= 1, "at the edge of it nothing flickers: " .. seen1)
eye1_at = far1 frames(30, 0)
check(untouched(two) and looks(two, 1) == WHOLE, "and it is back as soon as camera 1 is not there")
env.cam.whole = true eye1_at = add(two.stood, V(0, 1.5, 0.5)) frames(3, 0) check(looks(two, 1) == "none, hair none, gun all" and two.body.has["chainsaw.HideCameraNear"].hidden, "with one picture for both it is as the game has it") env.cam.whole = false
eye1_at = far1 frames(30, 0)
eye1_at = add(one.stood, V(0, 1.5, 0.3)) frames(30, 0) check(untouched(one) and looks(one, 1) == WHOLE, "the body of player 1 is never touched") eye1_at = far1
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
check(looks(two, env.cam.ro.id) == "all, hair none, gun all" and looks(two, 1) == WHOLE, "its hair is left out of its half only, as the game does it for player 1: " .. looks(two, env.cam.ro.id))
check(told("player 2 looks along its gun, and its hair is left out of its half: 9 pieces, 3 of hair"), "the report says so: " .. tostring(told("player 2 looks along its gun, and")))
check(rifle.shown and L.slow() == 1 and not L.through(), "the rifle is there, and the stick is as fast as always")
local back = 0
before = C.eye
for i = 1, 60 do frame(0) back = max(back, far(C.eye, before)) before = C.eye if i == 14 then check(untouched(two), "its hair is back soon after") end end
frames(60, 0)
check(there(NORMAL) and back < 0.3, "and the camera goes back without jumping")
---- the scope
two.sight = "optical"
frames(40, PLAIN)
check(there(SCOPE) and L.on == SCOPE, "with a scope it goes behind the glass")
check(not rifle.shown and rifle.scope:read_byte(0x180) == 1 and gun(two, env.cam.ro.id) == "only the scope" and gun(two, rifle.output.id) == "only the scope", "the body of the rifle is not in front of the glass, which is on")
check(looks(two, 1) == WHOLE and copies() == 1, "player 1 sees player 2 with all of its rifle: " .. looks(two, 1))
check(told("half 1 has a copy of its first part, of 5"), "the report says so: " .. tostring(told("half 1 has a copy")))
do local _, c = copies() check(c.t.up == rifle.mesh.go.t and c.t.at.x == 0 and c.t.q.w == 1 and c.has["via.render.Mesh"].look == "steel", "it goes with the gun, with its colours") end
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
check(there(PUMP) and rifle.shown and untouched(two) and looks(two, 1) == WHOLE and looks(two, 2) == WHOLE and L.on == nil, "getting the next round in is seen from over the shoulder, with the rifle and the hair back")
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
check(there(HOLD) and rifle.shown and untouched(two) and L.blind == C.n and L.waits == 1, "player 2 aims over its shoulder meanwhile, with a crosshair of ours")
check(rifle.scope:read_byte(0x180) == 0, "and its glass stays off")
check(rifle1.output.id == 2 and untouched(one), "player 1 stays as the game has it")
check(told("scope of player 1, weapon 4400"), "the report has what the glass of player 1 is like, to compare")
check(env.cam.ro.id == 10 and C.out2 == 8, "the interface of player 2 is not for the glass of player 1 either")
two.sight, L.waits = nil, 0
weapons.layer = nil frames(3, 0) check(weapons.layer == true, "a rifle in the hands of player 2 does not take the effect of the glass from player 1")
two.sight = "optical"
rifle.scope:read_qword(0x80) objects[rifle.scope:read_qword(0x80)]:write_qword(0x10, 0x701)
frames(60, PLAIN) check(there(SCOPE) and rifle1.scope:read_byte(0x180) == 1 and rifle.scope:read_byte(0x180) == 1, "with a picture for each both look at once")
check(rifle1.output.id == 6 and rifle.output.id == 18 and untouched(one) and looks(two, 1) == WHOLE and looks(two, 6) == WHOLE, "each glass has a number more then: " .. looks(two, 6))
objects[rifle.scope:read_qword(0x80)]:write_qword(0x10, 0x700)
frames(60, PLAIN) check(there(HOLD) and rifle1.output.id == 2, "one picture again")
one.aiming = false now1:write_dword(0x10, 6)
frames(3, PLAIN) check(L.on == SCOPE, "player 1 lowers its rifle and player 2 has the glass")
eye1_at = V(20, 3.6, 28)
frames(30, PLAIN) check(untouched(one) and there(SCOPE), "player 1 is as the game had it")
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
frames(100, 0) check(untouched(two), "on foot")
walls = 0.3 frames(20, 0) check(C.free < 0.2 and untouched(two), "a wall pushes the camera into its body, which is left as it is: the game does nothing about it for player 1 either")
walls = nil frames(60, 0) check(C.free > 0.9, "and it goes back when there is room")
two.armed, two.sight = 4400, "optical"
walls = 0.3 frames(60, PLAIN) check(there(SCOPE), "behind the glass walls do not matter") walls = nil
---- camera 1 next to player 2 while it looks through the glass
frames(40, PLAIN) eye1_at = add(two.stood, V(0.2, 1.6, 0.3)) frames(10, PLAIN)
check(looks(two, 1) == "none, hair none, gun none" and looks(two, env.cam.ro.id) == "all, hair none, gun only the scope", "with camera 1 in its body there is nothing of it in half 1, nor the copy of its rifle: " .. looks(two, 1))
eye1_at = V(20, 3.6, 28) frames(30, PLAIN) check(looks(two, 1) == WHOLE and copies() == 1, "and all of it is back")
---- another gun in its hands
local rifle3 = two.gun(4401, 0x702)
two.armed = 4401 frames(40, PLAIN)
check(rifle.shown and not rifle3.shown and copies() == 1 and select(2, copies()).t.up == rifle3.mesh.go.t and looks(two, 1) == WHOLE, "the copy is of the gun that it has in its hands")
two.armed = 4400 frames(40, PLAIN) check(rifle3.shown and not rifle.shown and copies() == 1, "one at a time")
---- leaving
one.aiming = true two.sight = "iron" now1:write_dword(0x10, 8) eye1_at = add(one.stood, V(0.05, 1.62, 0.18)) frames(40, PLAIN)
check(untouched(one) and looks(two, 2 | 8) == "all, hair none, gun all" and rifle1.output.id == 6, "both look along their guns, player 1 through a glass")
L.leave()
check(env.cam.ro.id == 2 and C.out2 == 2 and untouched(one) and untouched(two) and rifle1.output.id == 2 and L.on == nil and copies() == 0 and rifle.shown, "when the screen is not split any more everything is as it was")
one.aiming = false now1:write_dword(0x10, 6) eye1_at = V(20, 3.6, 28)
---- what each picture shows. In a photo of the console the glass of player 2 had the sky, a barrel and a chest, and nothing of
---- the ground, the walls and player 1: the game does not let those be drawn by any output but its two
local world = { ground = 3, wall = 3, barrel = 31, chest = 31, ["health of player 1"] = 1, ["health of player 2"] = 2 }
local function lacks(id)                        -- what is not in a picture
    world["player 1"], world["player 2"], world["its hair"] = one.own[1].id, two.own[1].id, two.hairs[1].id
    local _, c = copies()
    world["its rifle"] = rifle.shown and rifle.mesh.id or c and c.drawn and c.has["via.render.Mesh"].id or 0
    local l = {}
    for n, m in pairs(world) do if m & id == 0 then l[#l + 1] = n end end
    table.sort(l)
    return table.concat(l, ", ")
end
local function dressed(id) for _, p in ipairs({ one, two }) do for _, l in ipairs({ p.own, p.hairs, { p.guns[4400].mesh } }) do for _, m in ipairs(l) do m.id = id end end end end
local function played(n, bits) for _ = 1, n do world["health of player 2"] = C.out2 or 2 frame(bits) end end        -- its panels are looked at every frame, before the camera
local HALF1, PLAYER2, GLASS1 = "health of player 2", "health of player 1", "health of player 1, health of player 2"
dressed(3) fresh() two.sight, one.sight = "optical", "optical"
rifle.output.id, rifle1.output.id = 2, 2
played(60, 0)
check(lacks(1) == HALF1 and lacks(env.cam.ro.id) == PLAYER2 and env.cam.ro.id == 2, "on foot each half has the world, both players and its own interface")
local odd
local function health(i) if world["health of player 2"] & env.cam.ro.id == 0 or world["health of player 2"] & 1 ~= 0 then odd = odd or i end end
for i = 1, 90 do played(1, PLAIN) health(i) end
check(lacks(rifle.output.id) == GLASS1 .. ", its hair, its rifle", "through the glass player 2 sees the world and player 1, and not its interface: it lacks " .. lacks(rifle.output.id))
check(lacks(env.cam.ro.id) == PLAYER2 .. ", its hair, its rifle", "around the glass there is all of it but what would be in front: it lacks " .. lacks(env.cam.ro.id))
check(lacks(1) == HALF1, "half 1 is as always, with the hair and the rifle of player 2: it lacks " .. lacks(1))
for i = 1, 30 do played(1, 0) health(100 + i) end
check(not odd and env.cam.ro.id == 2 and world["health of player 2"] == 2 and lacks(2) == PLAYER2 and lacks(1) == HALF1, "then all of it goes back to its number, and the interface was not missing for a single frame: " .. tostring(odd))
one.aiming = true now1:write_dword(0x10, 8) eye1_at = add(one.stood, V(0.05, 1.62, 0.18)) two.sight = nil
played(60, 0)
check(lacks(rifle1.output.id) == GLASS1 and lacks(env.cam.ro.id) == PLAYER2, "the glass of player 1 has the world and all of player 2, and half 2 goes on as always: it lacks " .. lacks(rifle1.output.id))
two.sight = "iron" played(60, PLAIN)
check(lacks(rifle1.output.id) == GLASS1 and lacks(env.cam.ro.id) == PLAYER2 .. ", its hair", "also when the hair of player 2 is not for its own half: " .. lacks(env.cam.ro.id))
two.sight = "optical" objects[rifle.scope:read_qword(0x80)]:write_qword(0x10, 0x701) played(60, PLAIN)
check(lacks(rifle1.output.id) == GLASS1 and lacks(rifle.output.id) == GLASS1 .. ", its hair, its rifle", "with both at it each one sees all of the other: " .. lacks(rifle1.output.id) .. "; " .. lacks(rifle.output.id))
objects[rifle.scope:read_qword(0x80)]:write_qword(0x10, 0x700)
one.sight, two.sight = "iron", "optical" now1:write_dword(0x10, 7) played(60, PLAIN)
check(lacks(rifle.output.id) == GLASS1 .. ", its hair, its rifle" and lacks(1) == HALF1, "player 1 with the sights of its gun is seen through the glass of player 2")
one.aiming, one.sight = false, "optical" now1:write_dword(0x10, 6) eye1_at = V(20, 3.6, 28)
played(60, 0) check(lacks(1) == HALF1 and lacks(2) == PLAYER2 and one.own[1].id == 3 and two.hairs[1].id == 3 and env.cam.ro.id == 2 and rifle.output.id == 2 and rifle1.output.id == 2, "and everything is as it was")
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
---- what is in focus. In the photos the glass itself was a blot, its reticle too, and the gun around it
local AWAY = 0.44                               -- metres from camera 2 to the glass, measured on the console
two.sight, two.armed = "optical", 4400
files["re4coop_scope.json"] = { version = 3, one = true, two = true, body = true, rifle = true } files["re4coop_focus.json"] = { version = 1, fine = true } fresh()
local d1, d2 = env.cam.dof[1], env.cam.dof[2]
local function wide() return env.cam.c.fov end
local function head2() return far(C.eye, add(two.stood, V(0, 1.64, 0.05))) end
C.yaw = 0 frames(90, 0)
check(d2.kind == 2 and near(d2.FocusDistance, 0.6 * head2() + 0.4 + 1, 1e-2) and near(d2.SensorSize, 0.05, 1e-6) and d2.BokehControl == 0, string.format("on foot it has in focus what the game would, %.2f m away", d2.FocusDistance))
check(blot(d2, wide(), AWAY) > 20, string.format("and something as near as the glass would be a blot of %.0f points", blot(d2, wide(), AWAY)))
local sensor = {}
frames(5, PLAIN) check(d2.on, "raising the rifle it is still so") for i = 1, 60 do frame(PLAIN) sensor[i] = d2.SensorSize end
check(there(SCOPE) and not d2.on and blot(d2, wide(), AWAY) == 0, "with its eye at the glass nothing of camera 2 is blurred, so neither is the glass")
frame(0) frames(8, 0) check(d2.on, "and lowering it it is as before") frames(60, 0) check(near(d2.FocusDistance, 0.6 * head2() + 1.4, 1e-2), "with the same distance")
two.sight = "iron" frames(90, PLAIN) check(there(IRON) and d2.on and near(d2.FNumber, 2.8) and near(d2.NearBokehSmoothPower, 2) and near(d2.SensorSize, 0.0125) and near(d2.FocusDistance, 0.6 * head2() + 4, 1e-2), "with the sights of the gun it has the numbers of that")
check(told("focus of camera 2, situation 7, weapon 4400: ") ~= nil, "the report has them: " .. tostring(told("focus of camera 2, situation 7")))
two.sight = nil two.armed = 4000 frames(1, PLAIN) local last, jump = d2.FNumber, 0
for _ = 1, 60 do frame(PLAIN) jump, last = max(jump, abs(d2.FNumber - last)), d2.FNumber end
check(near(d2.FNumber, 4.8) and jump < 0.5 and d2.on, "from one to another it goes little by little: " .. string.format("%.2f", jump))
d1.on = false frames(2, PLAIN) check(not d2.on, "if the player has turned it off in the options, half 2 has none either")
two.sight, two.armed = "optical", 4400 frames(60, PLAIN) frames(60, 0) check(not d2.on, "nor does a scope bring it back") d1.on = true frames(2, 0) check(d2.on, "until it is on again")
C.model.clear = {} d2.on, d2.turned = false, 0 frames(30, PLAIN) check(d2.turned == 0, "with its case open it is not touched: the case has turned it off") C.model.clear = nil frames(60, 0) check(d2.on, "and then it is") 
FOCUS[NORMAL].sensor = -3 L.leave() fresh() d1, d2 = env.cam.dof[1], env.cam.dof[2] frames(60, 0) check(d2.on and d2.SensorSize == 0.05 and d2.FocusDistance == 3 and told("focus of camera 2, situation 0, weapon 4400: those numbers make no sense"), "numbers that make no sense are left out")
frames(60, PLAIN) check(not d2.on, "and the glass is as sharp") FOCUS[NORMAL].sensor = nil
L.leave() files["re4coop_focus.json"] = nil fresh() frames(30, 0) check(files["re4coop_focus.json"].trying, "the first time is noted") frames(620, 0) check(files["re4coop_focus.json"].fine and not files["re4coop_focus.json"].trying, "and trusted after ten seconds")
L.leave() files["re4coop_focus.json"] = { version = 1, trying = true } fresh() d2 = env.cam.dof[2] frames(60, PLAIN) check(d2.on and d2.FocusDistance == 3 and told("@What camera 2 has in focus is left as it was this time") and not files["re4coop_focus.json"].trying, "if the game closed while trying it is left out, once")
files["re4coop_focus.json"] = { version = 1, fine = true }
---- the brakes
local FILE = "re4coop_scope.json"
L.leave() files[FILE] = nil fresh() two.sight = "optical"
frames(60, 0) check(files[FILE] == nil, "nothing is noted while nobody uses it")
frames(60, PLAIN) check(files[FILE].trying == 2 and copies() == 0 and not rifle.shown, "the first time is noted, and one thing is tried at a time")
frames(620, PLAIN) check(files[FILE].two == true and files[FILE].trying == 4 and told("scope of player 2: ten seconds without trouble") and copies() == 1, "after ten seconds it is trusted for good, and the next one is tried")
frames(620, PLAIN) check(files[FILE].trying == nil and files[FILE].rifle == true, "which is trusted as well")
eye1_at = add(two.stood, V(0.2, 1.6, 0.3)) frames(20, 0) check(files[FILE].trying == 3 and looks(two, 1) == "none, hair none, gun none", "and so is what is done when camera 1 is in it") eye1_at = V(20, 3.6, 28) frames(620, 0) check(files[FILE].body == true and files[FILE].trying == nil, "for good too")
one.aiming = true now1:write_dword(0x10, 8) frames(20, 0) check(files[FILE].trying == 1 and files[FILE].two == true, "what is done for player 1 is noted apart")
L.leave() check(files[FILE].trying == nil, "leaving is not closing by itself")
one.aiming = false now1:write_dword(0x10, 6)
files[FILE] = { version = 2, two = true } fresh() frames(60, PLAIN) check(files[FILE].trying == 4 and files[FILE].two == true and files[FILE].version == 3 and copies() == 1, "what worked in the version before is not tried again")
L.leave() files[FILE] = { version = 3, trying = 4, two = true } fresh() frames(60, PLAIN)
check(told("@The rifle of player 2 for player 1 is left as the game has it this time") and copies() == 0 and there(SCOPE) and gun(two, 1) == "only the scope", "if the game closed while trying the copy of the rifle, there is none, once") L.leave()
files[FILE] = { version = 3, trying = 3 } fresh() eye1_at = add(two.stood, V(0.2, 1.6, 0.3)) frames(5, 0)
check(told("@The body of player 2 next to camera 1 is left as the game has it this time") and looks(two, 2) == "none, hair none, gun all" and files[FILE].trying == nil, "the same with its body") eye1_at = V(20, 3.6, 28) frames(5, 0) L.leave()
files[FILE] = { version = 3, trying = 2 } fresh()
check(told("@The scope of player 2 is left out this time") and files[FILE].trying == nil, "if the game closed while trying, it is said and left out, once")
rifle.shown = true frames(60, PLAIN) check(there(HOLD) and L.blind == C.n and rifle.shown and rifle.scope:read_byte(0x180) == 0, "then a rifle is aimed over the shoulder with a crosshair of ours, and its glass is not even turned on")
files[FILE] = { version = 3, trying = 1, two = true } fresh()
one.aiming = true two.sight = "iron" now1:write_dword(0x10, 8) eye1_at = add(one.stood, V(0.05, 1.62, 0.18)) rifle1.output.id = 2 frames(60, PLAIN)
check(there(IRON) and untouched(one) and rifle1.output.id == 2, "and if it was with player 1, only its half is left as the game has it")
print("RESULT: player 2 looks along its gun as in the game (" .. n_ok .. ")")
