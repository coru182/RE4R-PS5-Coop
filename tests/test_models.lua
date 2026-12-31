-- The original models of the case for player 2, on their own: a made-up scene with a case, its lights and its things.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal model = {", 1, true)
local block = src:sub(from, src:find("\nend)()\n\n", from, true) + 6)
local function check(ok, what) if not ok then print("FAIL " .. what) os.exit(1) end print("ok   " .. what) end
local mem, files, logs, alive, TYPES = {}, {}, {}, 0, {}
local at = 0x1000
local O = {}
O.__index = O
local function obj(type, calls) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, type = type, calls = calls or {}, set = {} }, O) mem[at] = o return o end
function O:read_qword(i) local v = self.m[i] or 0 return v end
O.read_dword, O.read_float, O.read_byte = O.read_qword, O.read_qword, O.read_qword
function O:write_qword(i, v) self.m[i] = v end
O.write_dword, O.write_float, O.write_byte = O.write_qword, O.write_qword, O.write_qword
function O:get_field(n) return self.set[n] end
function O:set_field(n, v) self.set[n] = v end
function O:add_ref() return self end
function O:get_elements() return self.list end
function O:get_type_definition() return { get_full_name = function() return self.type end } end
function O:call(n, ...)
    local k = n:match("^%.?[%w_]+")
    if self.dead or self.go and self.go.dead then error("already destroyed: " .. tostring(self.type) .. "." .. n) end
    local f = self.calls[k] or (TYPES[self.type] or {})[k]
    if f == nil and k == "get_GameObject" and self.go then return self.go end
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
TYPES["via.GameObject"] = { get_Transform = function(g) return g.t end, get_Name = function(g) return g.name end, get_Draw = function(g) return g.draw end, get_DrawSelf = function(g) return g.draw end, set_DrawSelf = function(g, v) g.draw = v end,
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
local function holder_of(p) return holder(p, "via.gui.GUIResourceHolder") end
-- The files of a model: the ones the game uses are loaded; the others take some frames from when they are asked for. As in the
-- engine (0x7c05830), a model only looks at whether they are there when it is given them, and giving it the same ones again does nothing.
local clock = 0
local LOADED, NEVER = {}, {}
local function brought(p) return LOADED[p] ~= nil and clock >= LOADED[p] end
local function used(m, mesh, mat) m.mesh, m.mat = mesh, mat if mesh then LOADED[mesh] = 0 end if mat then LOADED[mat] = 0 end end        -- by the game
TYPES["via.render.Mesh"] = { getMesh = function(m) return holder(m.mesh, "via.render.MeshResourceHolder") end, get_Material = function(m) return holder(m.mat, "via.render.MeshMaterialResourceHolder") end,
    setMesh = function(m, h) local p = h:call("get_ResourcePath") if p == m.mesh then return end m.mesh, m.full = p, brought(p) if m.full then joined(m.go.t, p) end end,
    set_Material = function(m, h) local p = h:call("get_ResourcePath") if p == m.mat then return end m.mat, m.dressed = p, brought(p) end,
    getPartsEnableCount = 256, getMaterialsEnableCount = 2, getMaterialsEnable = function(m, i) return m.mats[i + 1] end, setMaterialsEnable = function(m, i, on) m.mats[i + 1] = on end, getPartsEnable = function(m, i) return m.parts[i + 1] end, setPartsEnable = function(m, i, on) m.parts[i + 1] = on end, get_DrawDefault = true,
    get_MeshReady = function(m) return m.full == true end, get_MaterialReady = function(m) return m.dressed == true end, get_SharedSkeleton = false, set_RenderOutputID = function(m, i) m.out = i end, get_RenderOutputID = function(m) return m.out end, set_DrawShadowCast = function() end }
for _, n in ipairs({ "SpotLight", "PointLight" }) do TYPES["via.render." .. n] = { get_Enabled = true, set_RenderOutputID = function(m, i) m.out = i end } end
---- the interfaces that stand in the case, as strict as the game: they answer only once they have started and are set up
local hooks, registered, starting, calls = {}, {}, {}, {}
local KIND = { ["chainsaw.AcItemSlotControlBehavior"] = 6, ["chainsaw.AcItemSlotInfoController"] = 7, ["chainsaw.AcCursorController"] = 8 }
local function tell(what, b)                    -- the game writes down which ones it has
    if hooks[what] and hooks[what]({ 0, 0, b }) == 1 then return end
    if what == "register" then registered[KIND[b.type]] = b elseif registered[KIND[b.type]] == b then registered[KIND[b.type]] = nil end
end
TYPES["via.gui.GUI"] = { get_Asset = function(g) return holder_of(g.asset) end, set_Asset = function(g, h) g.asset, g.since = h:call("get_ResourcePath"), clock end, get_Ready = function(g) return g.asset ~= nil and clock - (g.since or -9) >= 3 end,
    get_View = function(g) g.view = g.view or obj("via.gui.View", { get_ViewType = 1 }) if not g.view.m[0x1D1] then g.view.m[0x1D1] = 0x24040C end return g.view end,
    set_RenderOutputID = function(g, i) g.out = i end, get_RenderOutputID = function(g) return g.out end, get_GUICameraTargetID = 0, get_Enabled = true }
local function ready(b, what) assert(b.m[0x58] == 1, what .. " before it was set up") calls[what] = (calls[what] or 0) + 1 end
local function of(b, g, what) local x = b.has[g.m[0] .. " " .. g.m[8]] assert(x, what .. " of something it does not have") return x end
local function center(h) assert(h.type == "chainsaw.AcTargetJointHolder" and h.joined) return V(h.m[0x20], h.m[0x24], h.m[0x28]) end
local function mark(n, v) return function(b, g, on) ready(b, n) local x = of(b, g, n) if v == nil then x[n] = on else x.look = v end end end
local function dirty(b) ready(b, "removeAll") b.has = {} end
local function setup(b, p) assert(p == nil) if b.started then b.m[0x58] = 1 end end
TYPES["chainsaw.AcItemSlotControlBehavior"] = { setup = setup, removeAll = dirty, focus = mark("focus", "focus"), unfocus = mark("unfocus", "plain"), move = mark("move", "move"), resetBg = mark("resetBg", "plain"),
    generate = function(b, s, h) ready(b, "plate") local i = mem[s.m[0x10]] local k = i.m[0x18] .. " " .. i.m[0x20] assert(not b.has[k], "twice the same plate") b.has[k] = { p = center(h), dir = s.m[0x28], look = "plain" } end,
    draw = function(b, s, h) ready(b, "plate again") local i = mem[s.m[0x10]] local x = b.has[i.m[0x18] .. " " .. i.m[0x20]] assert(x) x.p, x.dir = center(h), s.m[0x28] end }
local function number(b, d, new)
    local s = d.set.InventoryItem
    local i = mem[s.m[0x10]]
    local k = i.m[0x18] .. " " .. i.m[0x20]
    assert((b.has[k] == nil) == new, "a number twice, or never made")
    local x = b.has[k] or { dir = s.m[0x28] }
    b.has[k] = x
    x.p, x.held, x.equip, x.way, x.kind, x.cover, x.moving = center(d.set.Target), d.m[0x18], d.m[0x1C], d.m[0x20], d.m[0x24], d.m[0x30], d.m[0x34]
end
TYPES["chainsaw.AcItemSlotInfoController"] = { setup = setup, removeAll = dirty, setVisible = function(b, v) b.visible = v end, showGuide = mark("showGuide"), rotate = function(b, g, d) ready(b, "rotate") of(b, g, "rotate").dir = d end,
    generate = function(b, d) ready(b, "number") number(b, d, true) end, draw = function(b, d) ready(b, "number again") number(b, d, false) end }
TYPES["chainsaw.AcCursorController"] = { setup = setup, hideAll = function(b) ready(b, "hideAll") b.has = {} end, setEnabledCursor = function(b, v) ready(b, "enable") b.good = v end,
    focus = function(b, k) ready(b, "cursor") assert(b.has[k]).look = "focus" end, select = function(b, k) ready(b, "cursor") assert(b.has[k]).look = "select" end,
    updateCursor = function(b, k, s, h, now, flag) ready(b, "cursor") assert(flag == false) b.has[k] = { p = center(h), dir = s and s.m[0x28] or 0, item = s, now = now, look = "focus" } end }
TYPES["chainsaw.AcJoint"] = {}
TYPES["chainsaw.AcTargetJointHolder"] = { [".ctor"] = function(h, a, b, v) assert(a.type == "chainsaw.AcJoint" and b.type == a.type and v.x == 0) h.joined = true end }
TYPES["chainsaw.AcSlotInfoGui.DrawParam"] = { [".ctor"] = function() end }
local function engine()                         -- what happens once in each frame
    clock = clock + 1
    for i = #starting, 1, -1 do local b = starting[i] table.remove(starting, i) if not b.go.dead then b.started = true tell("register", b) b.m[0x58] = 0 end end
end
---- the case of player 1, in front of its camera
local eye = thing("camera", nil, V(120, 4, -33), axis(0.2, 1, 0.1, 70))
local ahead = select(2, world(eye.t))
local CASE_Q = qmul(ahead, axis(1, 0, 0, 25))
local root = thing("case", nil, eye.t.p + qv(ahead, V(0, -0.25, -1.1)), CASE_Q)
joined(root.t, "case.mesh", 2)                 -- the object that opens and closes; its model only follows it
root.t.joints[LID + 2].q = axis(1, 0, 0, -100)
local shell = thing("DispModel", root)
local cm = give(shell, "via.render.Mesh")
used(cm, "case.mesh", "case.mdf2")
cm.parts[2], cm.parts[200], cm.mats[2] = false, false, false
joined(shell.t, "case.mesh")
assert(shell.t.joints[LID].q == ONE and shell.t.joints[LID].follows == root.t.joints[LID + 2])
local grid = thing("grid", root, V(0, 0.01, 0)) local gm = give(grid, "via.render.Mesh") used(gm, "grid.mesh", "grid.mdf2")
local dark = thing("hidden", root) give(dark, "via.render.Mesh").mesh = "no.mesh" dark.draw = false
local theirs = {}
for i, x in ipairs({ { "chainsaw.AcItemSlotControlBehavior", "Gui_ui3003", -0.01 }, { "chainsaw.AcItemSlotInfoController", "Gui_ui3002", -0.0111 }, { "chainsaw.AcCursorController", "Gui_ui3001", -0.0112 } }) do
    local g = thing(x[2], root, V(0, x[3], 0), nil, V(0.1, 0.1, 0.1))
    local o, b = give(g, "via.gui.GUI"), give(g, x[1])
    o.asset, o.out, o.values = "cs_" .. x[2] .. ".gui", 1, { SoftParticleDist = 0.5, Segment = 7, RenderTarget = "no" }
    b.m[0x68] = i == 3 and 12345 or 0.2         -- the cursor has something else there
    theirs[5 + i], registered[5 + i] = b, b
end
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
    local slot = obj("slot") slot.m[0x10], slot.m[0x28], slot.m[0x30] = i.a, turned and 1 or 0, 0
    return { slot = slot, item = i, e = { id = id, key = serial .. " " .. serial * 3, r = r, c = c, w = w, h = h, turned = turned or false, item = i, s = slot, n = 1, most = 1, kind = id == 1 and 5 or 2, ammo = id == 1 and 7 or nil } }
end
local MESHES = { [1] = "gun.mesh", [2] = "herb.mesh", [3] = "ammo.mesh" }
local function model_of(x)                       -- as the game leaves it: put away, and not yet as it is in the case
    local own = thing("owner", nil)
    local ctl = thing("control", own)
    local post = thing("posture", ctl, nil, axis(0, 0, 1, 20))
    local g = thing("model", post, V(9, 9, 9), nil, V(3, 3, 3))
    local m = give(g, "via.render.Mesh") used(m, MESHES[x.e.id], "x" .. x.e.id .. ".mdf2") joined(g.t, m.mesh)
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
local ROOT = V(-0.3, 0.005, -0.2)               -- the places of the cells are told from a joint of the case
local behavior = obj("chainsaw.AttacheCaseController", { getRootAcJoint = function() return obj("root joint", { get_LocalPos = ROOT }) end, get_GameObject = root, getRotation = function() return (select(2, world(root.t))) end, get_CurrTargetSkinItemId = 5, getJointCenterPos = function(_, _, i) return world(root.t) + qv(CASE_Q, cell(i.m[0], i.m[4])) end })
behavior.set._JointHolder = obj("joints", { getJointLocalPos = function(_, _, i) return cell(i.m[0], i.m[4]) - ROOT end })
local lights = obj("list", { get_Count = 1, get_Item = function() return obj("light", { get_GameObject = lamps }) end })
local manager = obj("manager", { get_AcSetupController = obj("setup", { get_CurrPhase = function() return phase end }), findBehavior = function(_, k) return k == 1 and behavior or registered[k] end,
    getItemModelController = function(_, g) return controllers[g.m[0]] end, instantiateItemModel = function(_, g) for _, x in ipairs(items2) do if x.item.m[0x18] == g.m[0] then asked[#asked + 1] = x.e.id model_of(x) end end end })
manager.m[0x38] = lights.a
---- camera 2 and what the block takes from the rest of the script
local eye2 = thing("camera 2", nil, V(-20, 1.7, 8), axis(0.1, 1, 0, -130))
local FOV = 37.6929
local blur = obj("via.render.DepthOfField", { get_Enabled = function(o) return o.on end, set_Enabled = function(o, v) o.on = v end, get_Valid = true }) blur.on = true
local env = { min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, sin = math.sin, cos = math.cos, addr = function(o) return o and o.a or 0 end, hold = function(o) return o end,
    C = { tr = function(en) return en end, n = 0, BODY = 0xA0, slots = function(b) local t = {} for i, x in ipairs(b.of) do t[i] = x.slot end return t end, p1 = player(items1), p2 = player(items2), two = {}, armed = true, play = true, back = 2,
        settings = function(d)
            local out = {}
            if d:get_full_name() == "via.gui.GUI" then for _, k in ipairs({ "SoftParticleDist", "Segment" }) do
                out[#out + 1] = { { call = function(_, o) return o.values[k] end }, { call = function(_, o, v) o.values = o.values or {} o.values[k] = v end }, true, k }
            end end
            if d:get_full_name():find("Light") then for _, k in ipairs({ "Intensity", "ReferenceEffectiveRange", "Color", "ShadowEnable", "Cone", "VolumetricScatteringIntensity" }) do
                out[#out + 1] = { { call = function(_, o) return o.values[k] end }, { call = function(_, o, v) o.values = o.values or {} o.values[k] = v end }, k == "Color" and "vec" or true, k }
            end end
            return out
        end },
    cam = { on = true, blur = { blur }, fov = FOV, go = eye2, tr = eye2.t, tone = { { call = function() return 3.5 end }, { call = function() return 4.5 end } } },
    node = function(o, i) return mem[o:read_qword(i)] end, comp = function(g, t) return g:call("getComponent", t) end, single = function() return manager end,
    log = { info = function(s) logs[#logs + 1] = s if os.getenv("SHOW") then print("     " .. s) end end },
    json = { load_file = function(f) return files[f] end, dump_file = function(f, v) files[f] = v end, dump_string = function(v) return "{" .. ("0123456789"):rep(90) .. #v.case.pieces .. "}" end },
    ValueType = { new = function() return obj() end },
    sdk = { hook = function(m, pre) hooks[m.name:match("^%w+")] = pre end, to_int64 = function(v) return type(v) == "table" and v.a or v end, PreHookResult = { SKIP_ORIGINAL = 1 }, create_instance = function(t) return obj(t) end,
        typeof = function(n) return n end, get_primary_camera = function() return obj("camera", { get_GameObject = eye, get_FOV = 68.64, get_AspectRatio = 16 / 9 }) end,
        find_type_definition = function(t) return { get_method = function(_, m) return { name = m, call = function(_, _, a) if m == "destroy" then for _, c in ipairs(a.list) do if KIND[c.type] then tell("unregister", c) end end a.dead = true alive = alive - 1 return end alive = alive + 1 return thing(a) end } end } end,
        create_resource = function(type, p) if not NEVER[p] and not LOADED[p] then LOADED[p] = clock + 7 end return { create_holder = function(_, h) assert(h == type .. "Holder") return holder(p, h) end } end } }
TYPES["via.GameObject"].createComponent = function(g, t)
    local c = give(g, t)
    if KIND[t] then                             -- it looks for its panels at once, so the interface has to be there
        assert(g:call("getComponent", "via.gui.GUI"):call("get_Ready"), "too early for " .. t)
        c.has, c.set._GuiController, starting[#starting + 1] = {}, true, c
    end
    return c
end
setmetatable(env, { __index = _G })
local function start() assert(load(block, "models", "t", env))() return env.C.model end
local model = start()
local bag = { on = false, rows = ROWS, cols = COLS, list = {}, closed = 0, r = 0, c = 0, body = obj("body", { isEquippedParts = false }),
    case = obj("inventory", { getRegisteredEquipType = 0, getRegisteredShortcutDirection = function(_, g) return g.m[0] == items2[1].item.m[0x18] and 2 or -1 end, getRegisteredShortcutType = 1 }) }
function bag.under() for _, e in ipairs(bag.list) do if bag.r >= e.r and bag.r < e.r + e.h and bag.c >= e.c and bag.c < e.c + e.w then return e end end end
function bag.fits() return bag.good ~= false end
for i, x in ipairs(items2) do bag.list[i] = x.e end
function bag.read() bag.reads = (bag.reads or 0) + 1 if bag.next then bag.list, bag.next = bag.next, nil end return true end
local function frames(n) for _ = 1, n do env.C.n = env.C.n + 1 engine() model.step(bag) model.aim() end end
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
---- it is put together before its player opens it
local function deep() return model.rig.root.t.p.y < eye2.t.p.y - 50 end
if model.state ~= "ready" then for _, l in ipairs(logs) do print(l) end end
check(model.state == "ready" and not model.ready() and model.settled() and deep() and blur.on, "nobody has opened it, and it is ready, out of sight")
check(#model.rig.pieces == 2 and model.rig.things[bag.list[3].key] and model.faces.proven and not files["re4coop_models_try.json"].trying, "with its things and its interfaces, and without any note left")
local calls0, reads = model.rig.root.t.p, bag.reads frames(100) check(bag.reads == reads and model.settled(), "nothing else is done while it waits")
bag.on = true frames(1)
check(model.ready() and not deep() and model.faces.shown(), "it is there in the same frame in which it is opened") check(blur.on == false, "and in focus")
frames(80)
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
check(near(x, 1440, 0.5) and near(y, 432, 0.5) and near(d, 0.35, 0.001), string.format("the middle of the tray is at %.1f %.1f, %.3f away", x, y, d))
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
local usual, places = FOV, {}
for _, e in ipairs(bag.list) do places[e.key] = { screen((world(rig.things[e.key].list[1].t))) } end
for _, f in ipairs({ FOV * 0.6, FOV * 1.3, FOV }) do           -- its camera comes closer, sees more, and goes back
    FOV, env.cam.fov = f, f
    frames(1)
    p, q, s = world(rig.pieces[1].t)
    local x3, y3, d3 = screen(p + qv(q, V(0, 0.02 * s.x, 0)))
    check(near(x3, 1440, 0.5) and near(y3, 432, 0.5) and near(d3, 0.35, 0.001) and near(select(1, model.spot(ROWS / 2, COLS)) - select(1, model.spot(ROWS / 2, 0)), 620, 1),
        string.format("with a field of view of %.1f the case is as big and in the same place", f))
    for _, e in ipairs(bag.list) do
        local x4, y4 = screen((world(rig.things[e.key].list[1].t)))
        check(near(x4, places[e.key][1], 9) and near(y4, places[e.key][2], 9), "and item " .. e.id .. " as well")
    end
end
FOV, env.cam.fov = usual, usual
frames(1)
p, q, s = world(rig.pieces[1].t)
local c = rig.pieces[1]
local function opened(j, deg) return near(j.q.x, -math.sin(math.rad(deg / 2)), 1e-4) and near(j.q.w, math.cos(math.rad(deg / 2)), 1e-4) and near(j.p.z, HINGE.z, 1e-6) end
check(c.m.out == 2 and not c.m.parts[2] and not c.m.parts[200] and c.m.parts[3] and not c.m.mats[2], "only for camera 2, and with its parts")
check(#c.p.moved == 1 and c.p.moved[1].n == "_01" and opened(c.t.joints[LID], 100), "the lid is open, as the one of player 1")
for i, j in ipairs(c.t.joints) do assert(i == LID or j.q == ONE and j.p == j.p0) end
local l = rig.lights[1].go.list[2]
check(l.out == 2 and near(l.values.Intensity, 200 * s.x * s.x * 2, 1e-3) and near(l.values.ReferenceEffectiveRange, 3 * s.x, 1e-4) and l.values.ShadowEnable == false, "the lights shrink with it")
eye2.t.p, eye2.t.q = V(5, 2, 5), axis(0, 1, 0.1, 15) frames(1)
x, y = screen(world(c.t) + qv(select(2, world(c.t)), V(0, 0.02 * s.x, 0))) check(near(x, 1440, 0.5) and near(y, 432, 0.5), "it follows the camera")
bag.r, bag.c, bag.move = 3, 3, { key = bag.list[1].key, w = 3, h = 2, turned = false } local before = world(rig.things[bag.list[1].key].list[1].t) frames(1)
check(select(3, screen(world(rig.things[bag.list[1].key].list[1].t))) < 0.35 - 0.01, "what is moved is lifted") bag.move = nil
---- examining something: in front of everything, facing the camera, and as its player turns it
for _, e in ipairs(bag.list) do
    local t = rig.things[e.key].list[1].t
    local function mid() local a, b, z = world(t) local k = z.x / 0.5 return a - qv(b, V(0.01 * k, 0.02 * k, 0.03 * k)), b, z end      -- the middle of its cells, from where the model is
    frames(2)
    local _, was, small = mid()
    bag.look = { e = e, key = e.key, yaw = 0, pitch = 0, near = 1, at = env.C.n } frames(1)
    local first = small.x
    frames(20)
    local at, now, big = mid()
    local x3, y3, d3 = screen(at)
    local cw, ch = math.max(e.w, e.h), math.min(e.w, e.h)
    if not (e.kind >= 5 and e.kind <= 8 or e.w >= e.h) then cw, ch = ch, cw end
    local px = PITCH * big.x / 0.5 * 480 / math.tan(math.rad(FOV) / 2) / d3
    check(near(x3, 1440, 1) and near(y3, 432, 1) and d3 < 0.3, string.format("item %d is examined at %.0f %.0f, %.3f away", e.id, x3, y3, d3))
    check(near(math.max(px * cw / 560, px * ch / 330), 1, 0.02), string.format("as big as there is room for: %.0f x %.0f", px * cw, px * ch))
    bag.look.yaw = 1 frames(1) local _, turned = mid()
    local dot = math.abs(now.x * turned.x + now.y * turned.y + now.z * turned.z + now.w * turned.w)
    check(near(math.deg(2 * math.acos(math.min(1, dot))), math.deg(1), 0.5) and near(select(1, screen((mid()))), 1440, 1), "and it turns around itself")
    bag.look = nil frames(2) local _, back, same = mid()
    check(near(math.abs(back.x * was.x + back.y * was.y + back.z * was.z + back.w * was.w), 1, 1e-4) and near(same.x, first, 1e-6), "and goes back to its cells")
end
local gone = table.remove(bag.list) frames(1) check(not rig.things[gone.key], "what is used up goes away")
c.t.joints[LID].q = ONE frames(30) check(opened(c.t.joints[LID], 100), "the lid is kept open")
bag.on, bag.closed = false, env.C.n frames(2) check(model.ready(), "(still closing)") frames(8) check(model.state == "ready" and deep() and blur.on, "when it closes it goes back to wait, and the focus is back")
frames(100) check(model.settled() and not files["re4coop_models_try.json"].trying, "ready for the next time")
local extra = item(2, 6, 0, 1, 1) bag.next = { extra.e, table.unpack(bag.list) } bag.closed = bag.closed + 1
frames(60) check(model.rig.things[extra.e.key] and model.settled() and not model.ready(), "what has been picked up is in it before it is opened")
bag.next = { table.unpack(bag.list, 2) } bag.read() bag.on = true frames(1) check(model.ready() and not model.rig.things[extra.e.key], "and what is not there any more is not seen again") bag.on, bag.closed = false, env.C.n frames(10)
bag.cols = COLS - 1 bag.on = true frames(12) check(model.ready() and model.rig.cols == COLS - 1, "a case of another size is made again") bag.cols = COLS bag.on, bag.closed = false, env.C.n frames(10) check(not model.rig or model.rig.cols == COLS, "and that one is not kept")
frames(120) check(model.settled() and model.rig.cols == COLS, "the usual one is ready again") env.C.menu = true frames(2) check(alive == 0 and not model.rig, "a menu takes it away") env.C.menu = nil
frames(40) check(alive == 0, "after a menu it waits for a while") frames(100) check(model.settled(), "and then it is ready again")
env.C.play = false frames(1) check(alive == 0, "it does not get into a scene either") env.C.play = true
env.C.two.down = true frames(200) check(alive == 0, "not while its player is down") env.C.two.down = nil
---- another session, in which the game has not loaded any of them yet
files["re4coop_models.json"] = kept model = start() env.C.menu = nil
for k in pairs(LOADED) do LOADED[k] = nil end
local far = {}
bag.on = true
for i = 1, 120 do frames(1) if model.ready() then far[#far + 1] = math.deg(-2 * math.asin(model.rig.pieces[1].t.joints[LID].q.x)) end end
check(model.ready(), "the next session does not need to look at it again")
do
    local n, all = 0, true
    for _, e in ipairs(bag.list) do n = n + 1 all = all and model.has(e.key) end
    check(n > 0 and all, "and the models that the game has not loaded come up as well")
    local x = model.rig.things[bag.list[1].key].list[1] model.report()
    local t, right = model.rig.things[bag.list[1].key], x.go.t.p
    t.key = nil frames(1)
    check(x.m.full and x.m.dressed and x.go.t.up == model.rig.root.t and log("waited for their files") and near(x.go.t.p.x, right.x, 1e-9) and near(x.go.t.p.z, right.z, 1e-9) and right.z ~= 0, "with their files, in their place")
end
do                                              -- one whose files do not come when they are asked for by their name
    env.C.menu = true frames(2) check(alive == 0, "(put away)") env.C.menu, bag.on = nil, false
    for k in pairs(LOADED) do LOADED[k] = nil end
    local herb = bag.list[2]
    NEVER["herb.mesh"], controllers[herb.item.m[0x18]] = true, nil
    model = start()
    local before, came, flat = #asked, nil, 0
    bag.on = true
    for i = 1, 700 do
        frames(1)
        if model.ready() then came = came or i if not model.coming(herb.key) then flat = flat + 1 end end
        if model.has(herb.key) then break end
    end
    local x = model.rig.things[herb.key].list[1]
    check(came and came < 120 and #asked == before + 1 and asked[#asked] == 2 and model.has(herb.key) and x.m.full and x.m.mesh == "herb.mesh", "one that does not come is asked of the game, once, and then it is seen")
    check(flat > 0 and model.coming(herb.key), "its picture is only there when it takes too long")
    local made = alive frames(200) check(alive == made and #asked == before + 1, "and nothing is made again afterwards")
    env.C.menu = true frames(2) check(alive == 0, "nothing is left behind") env.C.menu = nil
    ---- not even the game has it: the rest of the case does not suffer
    for k in pairs(LOADED) do LOADED[k] = nil end
    controllers[herb.item.m[0x18]] = nil
    local make = manager.calls.instantiateItemModel
    manager.calls.instantiateItemModel = function(_, g) asked[#asked + 1] = 2 end
    model = start() before = #asked bag.on = false frames(1500)
    check(model.settled() and #asked == before + 1 and model.none[2], "one that nobody has does not keep the case from being ready")
    bag.on = true frames(1) check(model.ready() and not model.has(herb.key) and model.has(bag.list[1].key), "and only that one is missing")
    local most = alive frames(600) check(alive <= most, "without piling up")
    manager.calls.instantiateItemModel, NEVER["herb.mesh"] = make, nil
    env.C.menu = true frames(2) check(alive == 0, "(put away)") env.C.menu = nil
    files["re4coop_models_try.json"] = nil model = start() bag.on = true frames(120)
end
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
---- the interfaces that stand in it: plates, numbers and cursor
local function same(p, v) return p and near(p.x, v.x, 1e-6) and near(p.y, v.y, 1e-6) and near(p.z, v.z, 1e-6) end
local function middle(r, c, w, h) return (cell(r, c) + cell(r + h - 1, c + w - 1)) end
local function half(v) return V(v.x / 2, v.y / 2, v.z / 2) end
local function own() return registered[6] == theirs[6] and registered[7] == theirs[7] and registered[8] == theirs[8] end
bag.on = false frames(10) alive = 0
files["re4coop_models_try.json"] = nil
model = start()
local faces = model.faces
local list = model.data.case.faces
check(#list == 3 and list[1].asset == "cs_Gui_ui3003.gui" and list[3].type == "chainsaw.AcCursorController" and list[1].lerp == 0.2 and not list[3].lerp and near(list[2].s[1], 0.1, 1e-6), "the interfaces of the case are written down")
bag.list = {} for i, x in ipairs(items2) do bag.list[i] = x.e end
bag.on, bag.r, bag.c, bag.move = true, 0, 0, nil
local up, noted, came
for i = 1, 240 do
    frames(1)
    up = up or model.ready() and i
    noted = noted or files["re4coop_models_try.json"].trying == "interfaces" and i
    came = came or faces.shown() and i
    if came == i then break end
end
check(up and noted and came and noted - up >= 15 and came - noted >= 45 and came - noted < 70 and model.ready(), string.format("the first time they come after the case (%s) and with a note of their own (%s, %s)", tostring(up), tostring(noted), tostring(came)))
local r = model.rig
local f = r.faces
local plates, numbers, cursor = f.plates, f.numbers, f.cursor
check(own() and plates ~= theirs[6], "the game keeps those of player 1 as its own")
check(f.list[1].g.out == 2 and f.list[1].g.view.m[0x1D1] == 0x24000C and near(f.list[1].g.values.SoftParticleDist, 0.5 * model.fit.s, 1e-6) and f.list[1].g.values.Segment == 7 and near(plates.m[0x68], 0.2, 1e-6), "they are for camera 2 and as small as the case")
for _, e in ipairs(bag.list) do
    local p, n = plates.has[e.key], numbers.has[e.key]
    local want = half(middle(e.r, e.c, e.w, e.h))
    local wp, wq, ws = world(f.list[1].t)       -- where the interface puts it, and where the model of the thing is
    local t = r.things[e.key]
    local at, turned = wp + qv(wq, V(p.p.x * 10 * ws.x, 0.03 * r.root.t.s.x, p.p.z * 10 * ws.z)), e.turned and 1 or 0
    local cp, cq, cs = world(r.pieces[1].t)
    local on = cp + qv(cq, V(want.x * cs.x, want.y * cs.y, want.z * cs.z))
    check(same(p.p, want) and same(n.p, want) and p.dir == turned and n.dir == turned and near(at.x, on.x, 1e-5) and near(at.y, on.y, 1e-5) and near(at.z, on.z, 1e-5), "item " .. e.id .. " has its plate and its number under it")
end
local n = numbers.has[bag.list[1].key]
check(n.equip == 0 and n.way == 2 and n.kind == 1 and n.held == 0 and n.cover == 1 and numbers.has[bag.list[2].key].way == -1, "with the direction of the D-pad it is on")
check(cursor.has[0] and not cursor.has[0].item and same(cursor.has[0].p, cell(0, 0)) and cursor.has[0].look == "focus", "the cursor is on the empty cell")
local gun, herb = bag.list[1], bag.list[2]
bag.r, bag.c = gun.r + 1, gun.c + 1 frames(1)
check(cursor.has[0].item == gun.s and same(cursor.has[0].p, half(middle(gun.r, gun.c, 3, 2))) and not cursor.has[0].now and plates.has[gun.key].look == "focus" and same(cursor.has[1].p, cell(0, 0)), "it moves to a thing and its plate lights up")
bag.menu = {} frames(1) check(cursor.has[0].look == "select", "it changes while there is a menu") bag.menu = nil frames(1) check(cursor.has[0].look == "focus", "and back")
bag.r, bag.c = herb.r, herb.c frames(1) check(plates.has[gun.key].look == "plain" and plates.has[herb.key].look == "focus" and cursor.has[0].dir == 1, "and goes on to the next one")
---- moving
bag.r, bag.c = gun.r, gun.c frames(1)
bag.move = { e = gun, key = gun.key, w = 3, h = 2, turned = false } bag.r, bag.c = 1, 1 frames(1)
check(plates.has[gun.key].look == "move" and numbers.has[gun.key].showGuide == true and numbers.has[gun.key].moving == 1 and same(plates.has[gun.key].p, half(middle(1, 1, 3, 2))) and same(numbers.has[gun.key].p, half(middle(1, 1, 3, 2))), "plate and number travel with what is moved")
check(cursor.has[2] and same(cursor.has[2].p, half(middle(1, 1, 3, 2))) and not cursor.has[0] and cursor.good ~= false, "and the cursor for moving goes with it")
bag.good = false frames(1) check(cursor.good == false, "red where it does not fit") bag.good = nil
bag.move.w, bag.move.h, bag.move.turned = 2, 3, true frames(1)
check(plates.has[gun.key].dir == 1 and numbers.has[gun.key].dir == 1 and cursor.has[2].dir == 1 and gun.s.m[0x28] == 0 and same(plates.has[gun.key].p, half(middle(1, 1, 2, 3))), "they turn with it, and the thing itself stays as it was")
local put = {} for k, v in pairs(gun) do put[k] = v end put.r, put.c, put.w, put.h, put.turned = 1, 1, 2, 3, true gun.s.m[0x28] = 1
local wiped = calls.removeAll or 0
bag.list, bag.move = { put, herb, bag.list[3] }, nil frames(1)
check(plates.has[gun.key].look == "focus" and numbers.has[gun.key].showGuide == false and cursor.good == true and cursor.has[0] and not cursor.has[2] and (calls.removeAll or 0) == wiped, "it is put down")
---- things that go away or are not the same
bag.list = { put, bag.list[3] } frames(1)
local left = 0 for _ in pairs(plates.has) do left = left + 1 end
check(left == 2 and not numbers.has[herb.key] and plates.has[gun.key].look == "focus", "what is used up has no plate")
local busy = calls.plate + calls["plate again"] + calls.number + calls["number again"] frames(50) check(calls.plate + calls["plate again"] + calls.number + calls["number again"] == busy, "nothing is told twice")
put.ammo = 6 frames(1) check(calls["number again"] and calls.plate + calls["plate again"] + calls.number + calls["number again"] == busy + 2, "unless it changes")
---- while something is examined they are away: they are seen through it
local function all_drawn(v) return f.list[1].go.draw == v and f.list[2].go.draw == v and f.list[3].go.draw == v end
bag.look = { e = put, key = put.key, yaw = 0, pitch = 0, near = 1, at = env.C.n } frames(1) check(all_drawn(false) and faces.shown(), "nothing of the case is seen through what is being examined, and nothing is drawn in its place")
bag.look = nil frames(1) check(all_drawn(true), "and they come back")
bag.look = { e = put, key = put.key, yaw = 0, pitch = 0, near = 1, at = env.C.n } frames(5) bag.look, bag.on, bag.closed = nil, false, env.C.n frames(80) bag.on = true frames(1) check(model.ready() and all_drawn(true), "also if the case was closed meanwhile")
---- the drawn ones instead
check(faces.flip() == "Drawn by the mod" and not faces.shown() and f.list[1].go.draw == false and f.list[3].go.draw == false, "R3 goes back to the drawn ones")
bag.look = { e = put, key = put.key, yaw = 0, pitch = 0, near = 1, at = env.C.n } frames(3) bag.look = nil frames(3) check(all_drawn(false), "examining something does not bring them back")
frames(5) check(faces.flip() == "Original interface" and faces.shown() and f.list[2].go.draw == true, "and to these again")
frames(300) check(not files["re4coop_models_try.json"].trying and faces.proven, "after a while they are taken as good")
bag.on, bag.closed = false, env.C.n frames(10) check(model.state == "ready" and deep() and own(), "they wait with the case, and those of player 1 are still there")
bag.on = true frames(1) check(model.ready() and faces.shown() and not deep(), "from then on they come up with the case")
---- when something goes wrong
bag.on, bag.closed = false, env.C.n frames(10) env.C.menu = true frames(2) env.C.menu = nil check(alive == 0 and own(), "a menu takes them away as well")
local good = TYPES["chainsaw.AcItemSlotControlBehavior"].generate
TYPES["chainsaw.AcItemSlotControlBehavior"].generate = function() error("made-up failure") end
bag.on = true frames(400) check(model.ready() and not faces.usable() and not faces.shown() and own(), "if they do not work, the case stays with the drawn ones")
TYPES["chainsaw.AcItemSlotControlBehavior"].generate = good
files["re4coop_models_try.json"] = { build = model.BUILD, trying = "interfaces" } bag.on = false
model = start() check(model.faces.off and not model.off, "if the game closed with them, only they are left out")
bag.on = true frames(200) check(model.ready() and not model.faces.shown(), "and the case comes up without them") bag.on = false frames(10)
model = start() check(not model.faces.off and not model.off, "they are tried again later")
files["re4coop_models_try.json"] = { build = model.BUILD, trying = "interfaces", faces = 1 } model = start() model = start() check(model.faces.off and not model.off, "and twice is enough for them too")
---- the waits are for the first time ever: a console where all of it has worked before does not need them
bag.on, bag.closed, env.C.menu = false, env.C.n, true frames(2) env.C.menu, alive = nil, 0
files["re4coop_models_try.json"] = nil
local function wait_for_it() local n = 0 while not model.settled() and n < 900 do frames(1) n = n + 1 end return n end
model = start() local slow = wait_for_it() env.C.menu = true frames(2) env.C.menu = nil
model = start() local quick = wait_for_it() check(quick < 140 and quick < slow - 80, string.format("ready after %d frames of play, the first time ever %d", quick, slow))
env.C.menu = true frames(2) env.C.menu = nil
env.C.twin = { risk = 1 } frames(200) check(model.settled(), "then it does not wait for the interface either")
env.C.menu = true frames(2) env.C.menu = nil files["re4coop_models_try.json"] = nil model = start() frames(200) check(alive == 0, "the first time ever, one new thing after the other") env.C.twin.risk = nil frames(300) check(model.settled(), "(and now)")
---- what is known goes in the report, once, shorter than it is, and it can be read back
local JSON
do
    local s = io.open("core/prelude.lua"):read("a")
    s = s:sub(s:find("local esc = {", 1, true), s:find('strict("json", {', 1, true) - 1)
    JSON = load(s .. " return { load_string = safe_parse, dump_string = function(v) return dump(v, nil, 0, {}) end }")()
    env.json.dump_string, env.json.load_string = JSON.dump_string, JSON.load_string
end
local function told()
    local out, n, last = {}, 0, nil
    for _, l in ipairs(logs) do
        local i, s = l:match("^case as known (%d+): (.*)$")
        if i then n = n + 1 assert(tonumber(i) == n and #l < 480 and not s:find("[^\32-\126]")) out[n] = s end
        last = last or l:match("^case as known: that is all, (%d+ lines for %d+ letters)$")
    end
    return table.concat(out), n, last
end
local function number(s) local n = 0 for i = 1, #s do n = n * 93 + s:byte(i) - 33 end return n end
local function read_back(s)
    local out, i = {}, 1
    while i <= #s do
        if s:sub(i, i) == "~" then
            local far, n = number(s:sub(i + 1, i + 3)), number(s:sub(i + 4, i + 4)) + 8
            for _ = 1, n do out[#out + 1] = assert(out[#out + 1 - far]) end
            i = i + 5
        else out[#out + 1] = s:sub(i, i) i = i + 1 end
    end
    return table.concat(out)
end
local function same(a, b)
    if type(a) == "number" and type(b) == "number" then return math.abs(a - b) <= 1e-5 * math.max(1e-3, math.abs(a)) and math.type(a) == math.type(b) end
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
logs = {} env.C.n = 0 model = start() frames(1000) check(told() == "", "nothing of it at first") frames(900) local all, n, last = told()
local text = read_back(all)
check(same(env.json.load_string(env.json.dump_string(model.data)), env.json.load_string(text)), "then all of it, and it can be read back")
check(last == n .. " lines for " .. #text .. " letters", "it says where it ends: " .. tostring(last))
frames(900) check(select(2, told()) == n, "once")
do                                              -- as much as there is on a console: many pieces that are almost the same, and numbers that are not
    local real, seed = model.data.items, 7
    local function some() seed = seed * 48271 % 2147483647 return seed / 2147483647 * 3 - 1.5 end
    model.data.items = {}
    for id = 1, 40 do
        local list = {}
        for k = 1, 3 do
            local joints = {}
            for j = 1, 6 do joints[j] = { i = j, n = "joint_~" .. j, p = { some(), some(), some() }, q = { some(), some(), some(), 1.0 } } end
            list[k] = { name = "piece " .. k, mesh = string.format("_chainsaw/item/sm70/sm70_%03d_%02d.mesh", id, k), mat = string.format("_chainsaw/item/sm70/sm70_%03d_%02d.mdf2", id, k), joints = joints, set = {} }
            for v = 1, 40 do list[k].set["Property" .. v] = v % 3 == 0 and v % 2 == 0 or v * 1.5 end
        end
        model.data.items[tostring(270000000 + id * 1600)] = list
    end
    local big = env.json.dump_string(model.data)
    logs = {} env.C.n = 1300 model.sent = nil
    local spent, most = 0, 0
    for _ = 1, 2000 do local t = os.clock() env.C.n = env.C.n + 1 model.tell() t = os.clock() - t spent, most = spent + t, math.max(most, t) if select(3, told()) then break end end
    all, n, last = told()
    text = read_back(all)
    check(same(env.json.load_string(big), env.json.load_string(text)), "as much as on a console, with a ~ in it")
    check(last and #all < #big / 4, string.format("%d letters take %d, in %d lines; %.0f ms in all and %.1f ms at the most in a frame", #big, #all, n, spent * 1000, most * 1000))
    model.data.items = real
end
---- what comes with the mod
local FILE, TRIED = "re4coop_models.json", "re4coop_models_try.json"
local brought = env.json.dump_string(model.data)
local function fresh(with)                      -- a console where nobody has opened the case yet
    env.C.menu, bag.on, bag.closed, phase = true, false, env.C.n, 0 frames(2) env.C.menu = nil
    files[FILE], files[TRIED], logs, alive, env.__case, env.C.n = nil, nil, {}, 0, with, 0
    model = start()
end
fresh(nil) frames(300) check(not model.usable() and alive == 0, "without it, the first time there is nothing to build it with")
fresh(brought) check(env.__case == nil and model.usable() and model.data.given and log("known from the start: 2 pieces"), "with it, the case is there from the first time")
local first = wait_for_it() check(model.settled() and first < 900, "and it is put together before anybody asks for it, in " .. first .. " frames")
bag.on = true frames(60) check(model.ready() and model.rig.things[bag.list[1].key], "with its things") bag.on = false
frames(2400) check(select(2, told()) == 0, "nothing of it is told in the report: it is known")
model.data.items["999"] = model.data.items["1"] frames(900)
local new = env.json.load_string(read_back((told()))) check(new.items["999"] and not new.items["1"] and new.case == nil, "only what is new")
---- the one that comes with it is of one size
fresh(brought) bag.cols = COLS + 1 frames(400) check(not model.usable() and alive == 0 and log("the one that comes with the mod"), "for a bigger case there is the drawn one") bag.on = true frames(20) check(not model.ready(), "(also when it is opened)") bag.on, bag.closed = false, env.C.n
bag.cols, env.C.menu, phase = COLS, true, 7 frames(200) check(model.usable() and not model.data.given and files[FILE].case and not files[FILE].given, "until player 1 opens its own") env.C.menu, phase = nil, 0
local mine = files[FILE] mine.case.mark = true env.__case = brought model = start() check(model.data.case.mark and not model.data.given and model.data.items["1"], "which is the one that counts from then on, also with one that comes with the mod")
files[FILE] = { version = model.VERSION, given = true, case = { rows = 1, cols = 1, pieces = {}, lights = {} }, items = { ["1"] = mine.items["1"] } } env.__case = brought model = start()
check(model.data.case.rows == ROWS and model.data.items["1"] == mine.items["1"] and model.data.items["2"], "one that came with an older version gives way, and what was learned stays")
env.__case = brought:gsub('"version": *%d+', '"version":1', 1) files[FILE] = nil model = start() check(not model.usable(), "and one of another kind is not used")
files[FILE] = mine
logs = {} env.C.n = 0 model = start() env.json.dump_string = function() error("no") end frames(1500) check(select(2, told()) == 0 and log("telling: ") and model.settled(), "if that fails, the case goes on as always")
print("RESULT: the models of the case work")
