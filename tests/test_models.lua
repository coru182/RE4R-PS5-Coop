-- The original models of the case for player 2, on their own: a made-up scene with a case, its lights and its things.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal model = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local function check(ok, what) if not ok then print("FAIL " .. what) os.exit(1) end print("ok   " .. what) end
local mem, files, logs, alive, TYPES = {}, {}, {}, 0, {}
local at = 0x1000
local O = {}
O.__index = O
local function obj(type, calls) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, type = type, calls = calls or {}, set = {} }, O) mem[at] = o return o end
function O:read_qword(i) local v = self.m[i] or 0 return v end
O.read_dword, O.read_float, O.read_byte = O.read_qword, O.read_qword, O.read_qword
function O:write_qword(i, v) self.m[i] = v end
O.write_dword = O.write_qword
function O:add_ref() return self end
function O:get_elements() return self.list end
function O:get_type_definition() return { get_full_name = function() return self.type end } end
function O:call(n, ...)
    local k = n:match("^[%w_]+")
    local f = self.calls[k] or (TYPES[self.type] or {})[k]
    if f == nil then error("not in the made-up game: " .. tostring(self.type) .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
---- places
local VM = { __add = function(a, b) return Vector3f.new(a.x + b.x, a.y + b.y, a.z + b.z) end, __sub = function(a, b) return Vector3f.new(a.x - b.x, a.y - b.y, a.z - b.z) end }
Vector2f = { new = function(x, y) return { x = x, y = y } end }
Vector3f = { new = function(x, y, z) return setmetatable({ x = x, y = y, z = z }, VM) end }
Vector4f = { new = function(x, y, z, w) return { x = x, y = y, z = z, w = w } end }
Quaternion = { new = function(w, x, y, z) return { x = x, y = y, z = z, w = w } end }
local function qmul(a, b) return Quaternion.new(a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z, a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x, a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w) end
local function qv(q, v, inv)
    local x, y, z, w = q.x, q.y, q.z, inv and -q.w or q.w
    local tx, ty, tz = 2 * (y * v.z - z * v.y), 2 * (z * v.x - x * v.z), 2 * (x * v.y - y * v.x)
    return Vector3f.new(v.x + w * tx + y * tz - z * ty, v.y + w * ty + z * tx - x * tz, v.z + w * tz + x * ty - y * tx)
end
local function axis(x, y, z, deg) local a = math.rad(deg) / 2 local l = math.sqrt(x * x + y * y + z * z) local s = math.sin(a) / l return Quaternion.new(math.cos(a), x * s, y * s, z * s) end
local V, ONE = Vector3f.new, Quaternion.new(1, 0, 0, 0)
local function world(t)
    if not t.up then return t.p, t.q, t.s end
    local p, q, s = world(t.up)
    return p + qv(q, V(t.p.x * s.x, t.p.y * s.y, t.p.z * s.z)), qmul(q, t.q), V(s.x * t.s.x, s.y * t.s.y, s.z * t.s.z)
end
TYPES["via.Transform"] = { get_LocalPosition = function(t) return t.p end, get_LocalRotation = function(t) return t.q end, get_LocalScale = function(t) return t.s end,
    set_LocalPosition = function(t, v) t.p = v end, set_LocalRotation = function(t, v) t.q = v end, set_LocalScale = function(t, v) t.s = v end,
    get_Position = function(t) return (world(t)) end, get_Rotation = function(t) return (select(2, world(t))) end,
    set_Position = function(t, v) assert(not t.up) t.p = v end, set_Rotation = function(t, v) assert(not t.up) t.q = v end,
    get_Parent = function(t) return t.up end, get_GameObject = function(t) return t.go end, get_Child = function(t) return t.down[1] end,
    get_Next = function(t) for i, x in ipairs(t.up and t.up.down or {}) do if x == t then return t.up.down[i + 1] end end end,
    set_Parent = function(t, u) t.up = u u.down[#u.down + 1] = t end, get_Joints = function(t) return t.joints and { get_elements = function() return t.joints end } or false end,
    getJointByName = function(t, n) for _, j in ipairs(t.joints or {}) do if j.name == n then return j end end return false end }
TYPES["via.GameObject"] = { get_Transform = function(g) return g.t end, get_Name = function(g) return g.name end, get_Draw = function(g) return g.draw end, get_DrawSelf = function(g) return g.draw end,
    get_Components = function(g) return { get_elements = function() return g.list end } end, get_Folder = "folder", get_Valid = function(g) return not g.dead end,
    getComponent = function(g, t) for _, c in ipairs(g.list) do if c.type == t then return c end end end }
local function seen(j)                           -- as the game does it: a joint that follows another one is wherever that one is
    while j.follows do j = j.follows end
    local up = j.up and seen(j.up) or select(2, world(j.own))
    return qmul(up, j.q)
end
TYPES["via.Joint"] = { get_LocalPosition = function(j) return j.p end, get_LocalRotation = function(j) return j.q end, get_LocalScale = function(j) return j.s end,
    set_LocalPosition = function(j, v) j.p = v end, set_LocalRotation = function(j, v) j.q = v end, set_LocalScale = function(j, v) j.s = v end,
    get_BaseLocalPosition = function(j) return j.p0 end, get_BaseLocalRotation = ONE, get_BaseLocalScale = V(1, 1, 1), get_Name = function(j) return j.name end,
    get_Parent = function(j) return j.up or false end, get_ConstraintJoint = function(j) return j.follows or false end, get_Rotation = seen }
local function give(go, type) local c = obj(type) c.go = go go.list[#go.list + 1] = c c.parts, c.mats = {}, { true, true } for i = 1, 256 do c.parts[i] = true end return c end
local function thing(name, up, p, q, s)
    local g, t = obj("via.GameObject"), obj("via.Transform")
    g.name, g.t, g.draw, g.list = name, t, true, { t }
    t.go, t.p, t.q, t.s, t.down = g, p or V(0, 0, 0), q or ONE, s or V(1, 1, 1), {}
    if up then t:call("set_Parent", up.t) end
    return g
end
local HINGE, LID = V(0, 0.03, -0.17), 190
local JOINTS = { ["case.mesh"] = 197, ["gun.mesh"] = 3 }
local function joined(t, path, more)
    local n = JOINTS[path]
    if not n or t.joints then return end
    t.joints = {}
    for i = 1, n + (more or 0) do
        local j = obj("via.Joint")
        j.name = i == 1 and "root" or path ~= "case.mesh" and "bone_" .. i or i == LID + (more or 0) and "_01" or i == LID + 1 + (more or 0) and "_00" or i > LID + (more or 0) and "Charm_" .. i or "Slot_" .. i
        j.p, j.q, j.s, j.own, j.up = j.name == "_01" and HINGE or V(0, 0, 0), ONE, V(1, 1, 1), t, t.joints[1]
        j.p0 = j.p
        t.joints[i] = j
        for _, k in ipairs(t.up and t.up.joints or {}) do if k.name == j.name then j.follows = k end end
    end
end
local function holder(p, type) return p and obj(type, { get_ResourcePath = p }) end
TYPES["via.render.Mesh"] = { getMesh = function(m) return holder(m.mesh, "via.render.MeshResourceHolder") end, get_Material = function(m) return holder(m.mat, "via.render.MeshMaterialResourceHolder") end,
    setMesh = function(m, h) m.mesh = h:call("get_ResourcePath") joined(m.go.t, m.mesh) end, set_Material = function(m, h) m.mat = h:call("get_ResourcePath") end,
    getPartsEnableCount = 256, getMaterialsEnableCount = 2, getMaterialsEnable = function(m, i) return m.mats[i + 1] end, setMaterialsEnable = function(m, i, on) m.mats[i + 1] = on end, getPartsEnable = function(m, i) return m.parts[i + 1] end, setPartsEnable = function(m, i, on) m.parts[i + 1] = on end, get_DrawDefault = true,
    get_MeshReady = function(m) return m.mesh ~= nil end, get_MaterialReady = true, get_SharedSkeleton = false, set_RenderOutputID = function(m, i) m.out = i end, get_RenderOutputID = function(m) return m.out end, set_DrawShadowCast = function() end }
for _, n in ipairs({ "SpotLight", "PointLight" }) do TYPES["via.render." .. n] = { get_Enabled = true, set_RenderOutputID = function(m, i) m.out = i end } end
---- the case of player 1, in front of its camera
local eye = thing("camera", nil, V(120, 4, -33), axis(0.2, 1, 0.1, 70))
local ahead = select(2, world(eye.t))
local CASE_Q = qmul(ahead, axis(1, 0, 0, 25))
local root = thing("case", nil, eye.t.p + qv(ahead, V(0, -0.25, -1.1)), CASE_Q)
joined(root.t, "case.mesh", 2)                 -- the object that opens and closes; its model only follows it
root.t.joints[LID + 2].q = axis(1, 0, 0, -100)
local shell = thing("DispModel", root)
local cm = give(shell, "via.render.Mesh")
cm.mesh, cm.mat = "case.mesh", "case.mdf2"
cm.parts[2], cm.parts[200], cm.mats[2] = false, false, false
joined(shell.t, "case.mesh")
assert(shell.t.joints[LID].q == ONE and shell.t.joints[LID].follows == root.t.joints[LID + 2])
local grid = thing("grid", root, V(0, 0.01, 0)) local gm = give(grid, "via.render.Mesh") gm.mesh, gm.mat = "grid.mesh", "grid.mdf2"
local dark = thing("hidden", root) give(dark, "via.render.Mesh").mesh = "no.mesh" dark.draw = false
local lamps = thing("lamp", nil, eye.t.p + qv(ahead, V(0.3, 1, -1)), ahead)
local lamp = give(lamps, "via.render.SpotLight")
lamp.values = { Intensity = 200.0, ReferenceEffectiveRange = 3.0, Color = V(1, 0.5, 0.2), ShadowEnable = true, Cone = 40 }
local ROWS, COLS, PITCH = 7, 10, 0.06
local function cell(r, c) return V((c - (COLS - 1) / 2) * PITCH, 0.02, (r - (ROWS - 1) / 2) * PITCH) end
local function array(t) local l = obj() l.m[0x1C] = #t for i, x in ipairs(t) do l.m[0x18 + i * 8] = x.a end return l end
local controllers, items1, items2, serial = {}, {}, {}, 10
local function item(id, r, c, w, h, turned)
    serial = serial + 1
    local i = obj("item", { get_ItemId = id }) i.m[0x18], i.m[0x20] = serial, serial * 3
    local slot = obj() slot.m[0x10], slot.m[0x30] = i.a, 0
    return { slot = slot, item = i, e = { id = id, key = serial .. " " .. serial * 3, r = r, c = c, w = w, h = h, turned = turned or false, item = i } }
end
local MESHES = { [1] = "gun.mesh", [2] = "herb.mesh", [3] = "ammo.mesh" }
local function model_of(x)                       -- as the game leaves it: put away, and not yet as it is in the case
    local own = thing("owner", nil)
    local ctl = thing("control", own)
    local post = thing("posture", ctl, nil, axis(0, 0, 1, 20))
    local g = thing("model", post, V(9, 9, 9), nil, V(3, 3, 3))
    local m = give(g, "via.render.Mesh") m.mesh, m.mat = MESHES[x.e.id], "x.mdf2" joined(g.t, m.mesh)
    own.draw = false
    local sm, sp = obj(), obj()
    sm.m[0x20], sm.m[0x24], sm.m[0x28], sm.m[0x30], sm.m[0x34], sm.m[0x38] = 0.5, 0.5, 0.5, 0.01, 0.02, 0.03
    sp.m[0x20], sp.m[0x24], sp.m[0x28], sp.m[0x2C] = 0, math.sin(math.pi / 4), 0, math.cos(math.pi / 4)
    local mc, pc = obj("mc"), obj("pc", { get_GameObject = post }) mc.m[0xE0], pc.m[0x50] = array({ sm }).a, array({ sp }).a
    local c = obj("chainsaw.AcItemModelController", { get_GameObject = own, get_MeshController = mc, get_PostureController = pc, get_IsSetupCompleted = true })
    c.m[0xB8] = ctl.a
    own.list[#own.list + 1] = c
    controllers[x.item.m[0x18]] = c
end
items1 = { item(1, 0, 0, 3, 2), item(2, 0, 4, 1, 2) }
for _, x in ipairs(items1) do
    model_of(x)
    local t = controllers[x.item.m[0x18]].calls.get_GameObject.t
    if x.e.id == 1 then t.p = cell(0.5, 1) t:call("set_Parent", root.t) t.go.draw = true end        -- the other one was left somewhere else
end
items2 = { item(1, 5, 6, 3, 2), item(2, 0, 7, 2, 1, true), item(3, 1, 4, 2, 1) }
local function player(list) local body = obj("body", { get_CurrRowSize = ROWS, get_CurrColumnSize = COLS }) body.of = list local case = obj("inventory") case.m[0xA0] = body.a return obj("player", { get_HeadUpdater = function() return obj("head", { get_InventoryController = case }) end }) end
local phase, asked = 0, {}
local behavior = obj("chainsaw.AttacheCaseController", { get_GameObject = root, getRotation = function() return (select(2, world(root.t))) end, get_CurrTargetSkinItemId = 5, getJointCenterPos = function(_, _, i) return world(root.t) + qv(CASE_Q, cell(i.m[0], i.m[4])) end })
local lights = obj("list", { get_Count = 1, get_Item = function() return obj("light", { get_GameObject = lamps }) end })
local manager = obj("manager", { get_AcSetupController = obj("setup", { get_CurrPhase = function() return phase end }), findBehavior = function(_, k) return k == 1 and behavior or nil end,
    getItemModelController = function(_, g) return controllers[g.m[0]] end, instantiateItemModel = function(_, g) for _, x in ipairs(items2) do if x.item.m[0x18] == g.m[0] then asked[#asked + 1] = x.e.id model_of(x) end end end })
manager.m[0x38] = lights.a
---- camera 2 and what the block takes from the rest of the script
local eye2 = thing("camera 2", nil, V(-20, 1.7, 8), axis(0.1, 1, 0, -130))
local FOV = 37.6929
local blur = obj("via.render.DepthOfField", { get_Enabled = function(o) return o.on end, set_Enabled = function(o, v) o.on = v end, get_Valid = true }) blur.on = true
local env = { min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, addr = function(o) return o and o.a or 0 end,
    C = { n = 0, BODY = 0xA0, slots = function(b) local t = {} for i, x in ipairs(b.of) do t[i] = x.slot end return t end, p1 = player(items1), p2 = player(items2), armed = true, play = true, back = 2,
        settings = function(d)
            local out = {}
            if d:get_full_name():find("Light") then for _, k in ipairs({ "Intensity", "ReferenceEffectiveRange", "Color", "ShadowEnable", "Cone", "VolumetricScatteringIntensity" }) do
                out[#out + 1] = { { call = function(_, o) return o.values[k] end }, { call = function(_, o, v) o.values = o.values or {} o.values[k] = v end }, k == "Color" and "vec" or true, k }
            end end
            return out
        end },
    cam = { on = true, blur = { blur }, fov = FOV, go = eye2, tr = eye2.t, tone = { { call = function() return 3.5 end }, { call = function() return 4.5 end } } },
    node = function(o, i) return mem[o:read_qword(i)] end, comp = function(g, t) return g:call("getComponent", t) end, single = function() return manager end,
    log = { info = function(s) logs[#logs + 1] = s if os.getenv("SHOW") then print("     " .. s) end end },
    json = { load_file = function(f) return files[f] end, dump_file = function(f, v) files[f] = v end },
    ValueType = { new = function() return obj() end },
    sdk = { typeof = function(n) return n end, get_primary_camera = function() return obj("camera", { get_GameObject = eye, get_FOV = 68.64, get_AspectRatio = 16 / 9 }) end,
        find_type_definition = function(t) return { get_method = function(_, m) return { call = function(_, _, a) if m == "destroy" then a.dead = true alive = alive - 1 return end alive = alive + 1 return thing(a) end } end } end,
        create_resource = function(type, p) return { create_holder = function(_, h) assert(h == type .. "Holder") return holder(p, h) end } end } }
TYPES["via.GameObject"].createComponent = function(g, t) return give(g, t) end
setmetatable(env, { __index = _G })
local function start() assert(load(block, "models", "t", env))() return env.C.model end
local model = start()
local bag = { on = false, rows = ROWS, cols = COLS, list = {}, closed = 0 }
for i, x in ipairs(items2) do bag.list[i] = x.e end
local function frames(n) for _ = 1, n do env.C.n = env.C.n + 1 model.step(bag) model.aim() end end
local function log(s) for _, l in ipairs(logs) do if l:find(s, 1, true) then return true end end end
frames(100) check(not model.usable() and alive == 0, "nothing is built before the case of player 1 has been seen")
bag.on = true frames(30) check(not model.ready() and alive == 0, "and the drawn one stays") bag.on = false
env.C.menu, phase = true, 7 frames(200)
if not model.data.case then for _, l in ipairs(logs) do print(l) end end
check(model.data.case and #model.data.case.pieces == 2 and #model.data.case.lights == 1, "the case of player 1 is written down, without what is hidden")
check(model.data.items["1"] and model.data.items["2"] and not model.data.items["3"], "and its things") check(not files["re4coop_models_try.json"].trying, "the note about the risk is taken back")
local kept = model.data
env.C.menu, phase = nil, 0 frames(400)
check(#asked == 1 and asked[1] == 3 and model.data.items["3"], "the game makes the model that was missing, once")
bag.on = true frames(80)
if not model.ready() then for _, l in ipairs(logs) do print(l) end end
check(model.ready(), "the case of player 2 is in place") check(blur.on == false, "and in focus")
---- does it look as it should?
local rig = model.rig
local function screen(p)
    local v = qv(eye2.t.q, p - eye2.t.p, true)
    local k = 480 / math.tan(math.rad(FOV) / 2) / -v.z
    return 1440 + v.x * k, 540 - v.y * k, -v.z
end
local function near(a, b, d) return math.abs(a - b) < d end
local p, q, s = world(rig.pieces[1].t)
local g = p + qv(q, V(0, 0.02 * s.x, 0))
local x, y, d = screen(g)
check(near(x, 1440, 0.5) and near(y, 620, 0.5) and near(d, 0.35, 0.001), string.format("the middle of the tray is at %.1f %.1f, %.3f away", x, y, d))
local xa, xb = model.spot(0, 0), model.spot(0, COLS)
check(near(select(1, model.spot(ROWS / 2, COLS)) - select(1, model.spot(ROWS / 2, 0)), 620, 1), "it is as wide as intended")
for _, e in ipairs(bag.list) do
    local t = rig.things[e.key]
    local mid = p + qv(q, V(((e.c + (e.w - 1) / 2) - (COLS - 1) / 2) * PITCH * s.x, 0.02 * s.x, ((e.r + (e.h - 1) / 2) - (ROWS - 1) / 2) * PITCH * s.x))
    local x1, y1 = screen(mid)
    local x2, y2 = model.spot(e.r + e.h / 2, e.c + e.w / 2)
    local wp, wq, ws = world(t.list[1].t)
    local dir = e.turned and Quaternion.new(math.sqrt(0.5), 0, -math.sqrt(0.5), 0) or ONE
    local want = mid + qv(qmul(qmul(q, dir), axis(0, 1, 0, 90)), V(0.01 * s.x, 0.02 * s.x, 0.03 * s.x))
    local wantq = qmul(qmul(q, dir), axis(0, 1, 0, 90))
    local off = want - wp
    check(near(x1, x2, 0.3) and near(y1, y2, 0.3), "the cells of item " .. e.id .. " are where they are drawn")
    check(math.abs(off.x) + math.abs(off.y) + math.abs(off.z) < 1e-4 and near(math.abs(wq.x * wantq.x + wq.y * wantq.y + wq.z * wantq.z + wq.w * wantq.w), 1, 1e-4) and near(ws.x, 0.5 * s.x, 1e-5), "and its model stands on them, turned as it should")
end
local c = rig.pieces[1]
local function opened(j, deg) return near(j.q.x, -math.sin(math.rad(deg / 2)), 1e-4) and near(j.q.w, math.cos(math.rad(deg / 2)), 1e-4) and near(j.p.z, HINGE.z, 1e-6) end
check(c.m.out == 2 and not c.m.parts[2] and not c.m.parts[200] and c.m.parts[3] and not c.m.mats[2], "only for camera 2, and with its parts")
check(#c.p.moved == 1 and c.p.moved[1].n == "_01" and opened(c.t.joints[LID], 100), "the lid is open, as the one of player 1")
for i, j in ipairs(c.t.joints) do assert(i == LID or j.q == ONE and j.p == j.p0) end
local l = rig.lights[1].go.list[2]
check(l.out == 2 and near(l.values.Intensity, 200 * s.x * s.x * 2, 1e-3) and near(l.values.ReferenceEffectiveRange, 3 * s.x, 1e-4) and l.values.ShadowEnable == false, "the lights shrink with it")
eye2.t.p, eye2.t.q = V(5, 2, 5), axis(0, 1, 0.1, 15) frames(1)
x, y = screen(world(c.t) + qv(select(2, world(c.t)), V(0, 0.02 * s.x, 0))) check(near(x, 1440, 0.5) and near(y, 620, 0.5), "it follows the camera")
bag.r, bag.c, bag.move = 3, 3, { key = bag.list[1].key, w = 3, h = 2, turned = false } local before = world(rig.things[bag.list[1].key].list[1].t) frames(1)
check(select(3, screen(world(rig.things[bag.list[1].key].list[1].t))) < 0.35 - 0.01, "what is moved is lifted") bag.move = nil
local gone = table.remove(bag.list) frames(1) check(not rig.things[gone.key], "what is used up goes away")
c.t.joints[LID].q = ONE frames(30) check(opened(c.t.joints[LID], 100), "the lid is kept open")
bag.on, bag.closed = false, env.C.n frames(10) check(alive == 0 and not model.rig and blur.on, "nothing is left when it closes, and the focus is back")
---- another session
files["re4coop_models.json"] = kept model = start() env.C.menu = nil
local far = {}
bag.on = true
for i = 1, 120 do frames(1) if model.ready() then far[#far + 1] = math.deg(-2 * math.asin(model.rig.pieces[1].t.joints[LID].q.x)) end end
check(model.ready(), "the next session does not need to look at it again")
local steady = #far > 40 and near(far[1], 0, 0.01) and near(far[#far], 100, 0.01)
for i = 2, #far do if far[i] < far[i - 1] - 1e-6 or far[i] - far[i - 1] > 15 then steady = false end end
check(steady, "the lid opens little by little when it comes up")
 env.C.menu = true frames(2) check(alive == 0, "a menu puts it away") env.C.menu = nil
bag.on = true frames(60) files["re4coop_models_try.json"] = { build = model.BUILD, trying = "build" } model = start() check(model.off, "if the game closed, it is left out")
model = start() check(not model.off, "it is tried again later") files["re4coop_models_try.json"] = { build = model.BUILD, trying = "build", strikes = 1 } model = start() model = start() check(model.off, "and twice is enough")
---- what an older version wrote down did not say how the lid was
files["re4coop_models_try.json"] = nil
for _, l in ipairs({ kept.case.pieces, kept.items["1"], kept.items["2"], kept.items["3"] }) do for _, p in ipairs(l) do p.joints = {} for i = 1, p.n do p.joints[i] = { { 0, 0, 0 }, { 0, 0, 0, 1 }, { 1, 1, 1 } } end p.n, p.moved, p.lid = nil, nil, nil end end
kept.version = 2
model = start() env.C.menu, bag.on = nil, true frames(120)
check(model.ready() and opened(model.rig.pieces[1].t.joints[LID], 110), "with an older copy it is opened as far as the game does")
env.C.menu, phase = true, 7 frames(200) env.C.menu, phase = nil, 0 frames(120)
check(model.data.version == model.VERSION and model.ready() and opened(model.rig.pieces[1].t.joints[LID], 100), "until the one of player 1 is seen again")
print("RESULT: the models of the case work")
