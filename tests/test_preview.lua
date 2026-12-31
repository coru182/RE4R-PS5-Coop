-- The preview of an item (its picture, its name and how many) beside its button, on its own, with a made-up game of two players
-- and two cameras: each half shows the thing that its player has at hand, over the place where its camera sees it, and nothing
-- of player 2 comes up on the half of player 1. The panels are placed with the formula of the game, which only knows camera 1.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, hooks, logs, errors, storage = {}, 0x10000, {}, {}, {}, {}
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x10000 local o = setmetatable({ a = at, m = {}, f = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_byte, O.read_float = O.read_qword, O.read_qword, O.read_qword
function O:write_qword(i, v) self.m[i] = v end
O.write_dword, O.write_byte, O.write_float = O.write_qword, O.write_qword, O.write_qword
function O:add_ref() return self end
function O:get_field(n) return self.f[n] end
function O:set_field(n, v) self.f[n] = v end
function O:get_type_definition() local t = self.type return { get_full_name = function() return t end, is_a = function(_, n) return n == "chainsaw.GuiBehaviorBase" and t:find("GuiBehavior$") ~= nil end } end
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
---- two cameras
local V = { new = function(x, y, z) return { x = x, y = y, z = z } end }
local function rotation(yaw, pitch)             -- to the side and down, in degrees
    local a, b = math.rad(yaw) / 2, math.rad(-pitch) / 2
    return { x = math.cos(a) * math.sin(b), y = math.sin(a) * math.cos(b), z = -math.sin(a) * math.sin(b), w = math.cos(a) * math.cos(b) }
end
local function turned(q, x, y, z)
    local tx, ty, tz = 2 * (q.y * z - q.z * y), 2 * (q.z * x - q.x * z), 2 * (q.x * y - q.y * x)
    return x + q.w * tx + q.y * tz - q.z * ty, y + q.w * ty + q.z * tx - q.x * tz, z + q.w * tz + q.x * ty - q.y * tx
end
local function camera(x, y, z, yaw, pitch, fov)
    local c = { p = V.new(x, y, z), q = rotation(yaw, pitch), fov = fov }
    c.tr = obj("via.Transform", { get_Position = function() return c.p end, get_Rotation = function() return c.q end })
    c.go, c.cam = obj("via.GameObject", { get_Transform = c.tr }), obj("via.Camera", { get_FOV = function() return c.fov end })
    function c.look(yaw, pitch) c.q = rotation(yaw, pitch) end
    function c.sees(p)                          -- from -1 to 1 to the right and up, inside its half; the depth
        local q = { x = c.q.x, y = c.q.y, z = c.q.z, w = -c.q.w }
        local a, b, d = turned(q, p.x - c.p.x, p.y - c.p.y, p.z - c.p.z)
        local t = math.tan(math.rad(c.fov) / 2)
        return a / -d / t, b / -d / t * 960 / 1080, -d
    end
    return c
end
local one, two = camera(0, 1.6, 4, 0, 5, 60), camera(3, 1.7, 9, 40, 12, 48)
---- the interface of the game: a table with a controller for each kind of panel
local ICON, PICTURE = 44, 63
local NAMES = { [ICON] = "chainsaw.FloatIconGuiBehavior", [PICTURE] = "chainsaw.ItemIconGuiBehavior" }
local manager = obj("chainsaw.GuiManager", { get_IsHudOff = false })
local broken = {}                               -- the kinds that cannot be made a second time
local function controller(k, second)
    local control = obj("via.gui.Control", { get_Position = function(o) return o.p end, get_GlobalPosition = function(o) return V.new(o.p.x + 30, o.p.y - 12, 0) end, set_Position = function(o, v) o.p = v end })
    control.p = V.new(0, 0, 0)
    local view = obj("via.gui.View", { get_Child = false }) view.m[0x1D8], view.m[0x1DC] = 1920, 1080
    local gui = obj("via.gui.GUI", { get_Ready = true, get_Valid = true, get_View = view, get_RenderOutputID = function(o) return o.out or 1 end, set_RenderOutputID = function(o, v) o.out = v end })
    local tr = obj("via.Transform", { get_Position = function(o) return o.p end, set_Position = function(o, v) o.p = V.new(v.x, v.y, v.z) end }) tr.p = V.new(0, 0, 0)
    local b = obj(NAMES[k] or "chainsaw.OtherGuiBehavior") b.k, b.gui, b.tr, b.control, b.m[0x8C], b.m[0xB0] = k, gui, tr, control, 6, control.a
    local go = obj("via.GameObject", { get_Components = { get_elements = function() return { gui, b } end }, get_DrawSelf = true, get_Transform = tr }) go.parts = { ["via.gui.GUI"] = gui }
    b.does.get_GameObject = go
    local ref, e = obj("ref", { get_Target = go }), obj("entry") e.f["<PoolObjectRef>k__BackingField"] = ref
    local items, list = obj("array"), obj("list") items.m[0x20], list.m[0x10], list.m[0x18] = e.a, items.a, 1
    local c = obj("chainsaw." .. k .. "GuiControlBehavior", { get_GameObject = obj("via.GameObject", { get_Folder = false }), updateProcess = function(c)
        local p = c.asked c.asked = nil
        if not p then return end
        b.m[0x8C], b.step, b.what = 2, 0, p.item
        if k == PICTURE then tr.p = V.new(p.x, p.y, p.z)
        else
            local o = b.param or obj("OpenParam") b.param, b.m[0x1E8] = o, o.a
            o.m[0x20], o.m[0x24], o.m[0x28] = p.x, p.y, p.z
        end
    end })
    c.m[0x88], c.m[0x50], c.b, c.f._Prefab = list.a, not (second and broken[k]) and 1 or 0, b, obj("mould", { get_Path = "Gui.pfb" })
    return c
end
local table1 = obj("table") table1.of = {} manager.m[0x70] = table1.a
for _, k in ipairs { 93, 77, ICON, PICTURE } do table1.of[k] = controller(k) end
table1.does = { get_Count = 4, ContainsKey = function(t, k) return t.of[k] ~= nil end, get_Item = function(t, k) return t.of[k] end, set_Item = function(t, k, c) t.of[k] = c end, Remove = function(t, k) local was = t.of[k] t.of[k] = nil return was ~= nil end,
    [".ctor"] = function(t, from) t.of = {} for k, c in pairs(from.of) do t.of[k] = c end end }
local function open(k, p) local c = mem[manager.m[0x70]].of[k] if c then c.asked = p end end               -- GuiManager.open: where the table in place says, and nothing if it is not there
local function placed(b)                        -- lateUpdate of both panels: where camera 1 sees it; two frames after nobody asked for it, it goes away
    if b.m[0x8C] == 6 then return end
    run(b.type .. ".lateUpdate", { 1, b.a }, function()
        local p = b.k == PICTURE and b.tr.p or V.new(b.param.m[0x20], b.param.m[0x24], b.param.m[0x28])
        local x, y = one.sees(p)
        b.control.p = V.new((1 + x) * 960 - 30, (1 - math.max(-1, y)) * 540 + 12, 1)
        b.step = b.step + 1
        if b.step > 3 then b.m[0x8C] = 6 end
        return 1
    end)
end
---- what a player has at hand: the game draws its button, and those with something to show open the preview from there
local works = {}
local function work(name) local w = obj("chainsaw.InteractTriggerKey.WorkKey") works[name], w.name = w, name
    w.does.requestDrawKeyIcon = function(o)
        local t = o.thing
        if not t then return end
        if t.item then open(PICTURE, t) end
        open(ICON, { x = t.x, y = t.y + 0.1, z = t.z, item = "button" })
    end
    return w
end
local w1, w2 = work("one"), work("two")
---- the mod
local case, cam = obj("case"), { on = true, go = two.go, mgo = one.go, tr = two.tr, c = two.cam, mcam = one.cam, fov = two.fov }
local head = obj("head", { get_InventoryController = case, get_Equipment = false })
local p2, p1 = obj("player 2", { get_HeadUpdater = head, get_ID = false }), obj("player 1")
local C = { n = 1000, set = {}, two = {}, bag = {}, p2 = p2, armed = true, play = true, body = 0x55, head = head.a, tr = function(s) return s end }
local function see() local x, y, z = turned(two.q, 0, 0, -1) C.eye, C.fwd = two.p, { x = x, y = y, z = z } end
local env = setmetatable({ C = C, cam = cam, min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, PLAIN = {}, VIEW_SIZE = 0x1D8, Vector3f = V, use = {}, WORK = { get_method = function(_, m) return "WorkKey." .. m end },
    log = { info = function(s) logs[#logs + 1] = s end }, json = { load_file = function() return nil end, dump_file = function() end },
    addr = function(o) return o and o.a or 0 end, hold = function(o) return o end, node = function(o, i) return mem[o:read_qword(i)] end, comp = function(go, n) return go.parts[n] end,
    single = function(n) return n == "chainsaw.GuiManager" and manager or nil end, thread = { get_hook_storage = function() return storage end },
    of_p2 = function(a) return a == w2.a and w2 or nil end, near = function() return true end,
    try = function(n, f, ...) local r = table.pack(pcall(f, ...)) if not r[1] then errors[#errors + 1] = n .. ": " .. tostring(r[2]) return end return r[2], r[3] end,
    sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_int64 = function(p) return p or 0 end, to_ptr = function(p) return p end, to_managed_object = function(p) return mem[p] end, typeof = function(n) return n end,
        create_instance = function(n) if n:find("Dictionary") then return obj("table", table1.does) end return obj(n, { [".ctor"] = function() end, onSetup = function() end, onStart = function() end, onLateUpdate = function() end, onClear = function() end, onDestroy = function() end }) end,
        find_type_definition = function(t) return { get_method = function(_, m)
            if t == "via.GameObject" and m:find("^create") then return { call = function() return obj("via.GameObject", { get_Valid = true, createComponent = function(_, n) return controller(tonumber(n:match("chainsaw%.(%d+)")), true) end }) end } end
            if t == "via.GameObject" then return { call = function() end } end
            return t .. "." .. m
        end } end, hook = function(m, a, b) hooks[m] = { a, b } end } }, { __index = _G })
env.loot = { case = function() return case end, lent = {} }
env.project = assert(load(part("local function project(p)", "local function door_icon()", " return project"), "project", "t", env))()
assert(load(part(";(function()\nlocal twin = { list = {}", "---- the line on the side that says what was picked up", " end)()"), "interface", "t", env))()
local hooked = part('for _, m in ipairs({ "requestDrawKeyIcon", "requestDrawNoticeIcon" }) do', 'sdk.hook(sdk.find_type_definition("chainsaw.GmDoorBase")')
assert(load(hooked, "buttons", "t", env))()
local twin = C.twin
twin.main = true
local function frame()
    C.n = C.n + 1
    for _, w in ipairs { w1, w2 } do run("WorkKey.requestDrawKeyIcon", { 1, w.a, 0 }, function() w.does.requestDrawKeyIcon(w) return 1 end) end    -- by the game, for each character
    for _, c in pairs(table1.of) do c:call("updateProcess") end
    for _, c in pairs(table1.of) do placed(c.b) end
    for _, t in pairs(twin.list) do if t.c then placed(t.c.b) end end
    twin.step() see() twin.settle()
end
local function frames(n) for _ = 1, n do frame() end end
---- what is seen
local function on(half, k)                      -- what a panel shows on a half, and where: in the numbers of the whole screen
    local c = half == 1 and table1.of[k] or half == 2 and twin.list[k] and twin.list[k].c
    if not c or c.b.m[0x8C] == 6 then return nil end
    assert(half == 1 or c.b.gui.out == 2, "it is not on the output of camera 2")
    local g = c.b.control:call("get_GlobalPosition")
    return c.b.what, (half - 1) * 960 + g.x / 2, g.y
end
local function over(half, k, c, p)              -- how far it is from the place where that camera sees it
    local what, x, y = on(half, k)
    local a, b = c.sees(p)
    return what and math.max(math.abs(x - ((half - 1) * 960 + (1 + a) * 480)), math.abs(y - (1 - b) * 540)) or 1e9
end
local herb, ammo, powder, door = { item = "Green Herb", x = 0.4, y = 0.9, z = 1 }, { item = "Handgun Ammo x10", x = 0.2, y = 0.8, z = 6.2 }, { item = "Gunpowder x5", x = 0.7, y = 0.6, z = 6.6 }, { x = 0.9, y = 1.2, z = 6.4 }
frames(60)
check(twin.state == "on" and #errors == 0 and manager.m[0x70] == table1.a, "it is set up, and the table of the game is where it was: " .. tostring(errors[1]))
check(not on(1, PICTURE) and not on(2, PICTURE) and not on(1, ICON) and not on(2, ICON), "nobody has anything at hand: nothing is shown")
w2.thing = ammo frames(4)
check(on(2, ICON) == "button" and not on(1, ICON), "player 2 gets to an item: its button is on its half")
check(not on(1, PICTURE), "the preview is not on the half of player 1: " .. tostring(on(1, PICTURE)))
check(on(2, PICTURE) == "Handgun Ammo x10", "it is on the half of player 2")
check(over(2, PICTURE, two, ammo) < 1, string.format("over the item, as its camera sees it: %.2f pixels away", over(2, PICTURE, two, ammo)))
w1.thing = herb frames(4)
check(on(1, PICTURE) == "Green Herb" and on(2, PICTURE) == "Handgun Ammo x10", "each player beside a different one: each half with its own")
check(over(1, PICTURE, one, herb) < 1 and over(2, PICTURE, two, ammo) < 1, "and each over its own")
local far = 0
for i = 1, 40 do two.look(40 + math.sin(i / 5) * 14, 12 + math.cos(i / 4) * 5) two.p.x = 3 + i * 0.01 frame() far = math.max(far, over(2, PICTURE, two, ammo)) end
check(far < 1, string.format("camera 2 moves and turns: it stays over the item, %.2f pixels at most", far))
local b = twin.list[PICTURE].c.b
check(b.tr.p.x == ammo.x and b.tr.p.y == ammo.y and b.tr.p.z == ammo.z and over(1, PICTURE, one, herb) < 1, "the panel stays where the game put it, and the one of player 1 is not touched")
two.look(40, 12) w2.thing = powder frames(2) check(on(2, PICTURE) == "Gunpowder x5" and over(2, PICTURE, two, powder) < 1, "from one item to another")
two.look(75, 12) frames(2) local _, x = on(2, PICTURE) check(x and x > 960 and x < 1920 and on(1, PICTURE) == "Green Herb", string.format("if its camera looks to another side it does not get out of its half: %.0f", x or 0)) two.look(40, 12)
w2.thing = door frames(8) check(on(2, ICON) == "button" and not on(2, PICTURE) and on(1, PICTURE) == "Green Herb", "a door has a button and no preview")
w2.thing = nil frames(8) check(not on(2, ICON) and not on(2, PICTURE) and on(1, PICTURE) == "Green Herb", "it goes away: only the one of player 1 is left")
w1.thing, w2.thing = nil, ammo frames(8) check(not on(1, PICTURE) and not on(1, ICON) and on(2, PICTURE) == "Handgun Ammo x10", "and the other way around")
local said = 0 for _ = 1, 60 do w2.thing = nil frames(6) w2.thing = ammo frames(4) end for _, l in ipairs(logs) do if l:find("item preview") then said = said + 1 end end
check(said > 0 and said <= 14 and #errors == 0, "it comes and goes many times and the report does not fill up: " .. said .. " lines " .. tostring(errors[1]))
---- when it cannot be made a second time
C.p2 = nil frames(3) check(twin.state == "off", "player 2 leaves")
broken[PICTURE], C.p2 = true, p2 frames(200)
check(twin.state == "on" and on(2, ICON) == "button" and #errors == 0, "without a panel for the preview the rest is there: " .. tostring(errors[1]))
check(not on(1, PICTURE) and not on(2, PICTURE), "and what is of player 2 does not come up on the half of player 1")
w1.thing = herb frames(4) check(on(1, PICTURE) == "Green Herb", "player 1 keeps its own")
print("RESULT: each half shows the item of its player")
