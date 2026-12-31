-- Kicks and finishing moves of player 2, on their own, with a made-up game of two players, two cameras and some enemies. The
-- questions about a target, the panels and how they go away are the ones read in the game: an enemy that is open to a move has
-- the button over it when the player is close and has its hands free, and only a mark when it aims or is further away. Each
-- half has its own, made by the game, and nothing of a player comes up on the half of the other.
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
local function turned(q, x, y, z)
    local tx, ty, tz = 2 * (q.y * z - q.z * y), 2 * (q.z * x - q.x * z), 2 * (q.x * y - q.y * x)
    return x + q.w * tx + q.y * tz - q.z * ty, y + q.w * ty + q.z * tx - q.x * tz, z + q.w * tz + q.x * ty - q.y * tx
end
local function camera(x, y, z, fov)
    local c = { p = V.new(x, y, z), fov = fov }
    function c.look(p)                          -- its -Z axis goes there
        local a = math.atan(c.p.x - p.x, c.p.z - p.z) / 2
        c.q = { x = 0, y = math.sin(a), z = 0, w = math.cos(a) }
    end
    c.tr = obj("via.Transform", { get_Position = function() return c.p end, get_Rotation = function() return c.q end })
    c.go, c.cam = obj("via.GameObject", { get_Transform = c.tr }), obj("via.Camera", { get_FOV = function() return c.fov end })
    function c.sees(p)
        local x, y, z = turned({ x = c.q.x, y = c.q.y, z = c.q.z, w = -c.q.w }, p.x - c.p.x, p.y - c.p.y, p.z - c.p.z)
        local t = math.tan(math.rad(c.fov) / 2)
        return z < 0 and math.abs(x) < -z * t and math.abs(y) < -z * t * 1080 / 960
    end
    return c
end
local one, two = camera(0, 1.6, 2.5, 60), camera(20, 1.7, 2.5, 50)
one.look(V.new(0, 1, 0)) two.look(V.new(20, 1, 0))
---- the panels: the one of the kicks counts its own time and closes itself, asking for its kind in the table that is in place
local KICKS, KNIFE = 39, 87
local NAMES = { [KICKS] = "chainsaw.EnemyFatalIconGuiBehavior", [KNIFE] = "chainsaw.StealthKillIconGuiBehavior" }
local CAMERA = { [KICKS] = 0x1F0, [KNIFE] = 0x208 }
local eye1 = obj("chainsaw.MainCameraController")
local manager = obj("chainsaw.GuiManager", { get_IsHudOff = false })
local function controller(k)
    local gui = obj("via.gui.GUI", { get_Ready = true, get_Valid = true, get_View = false, get_RenderOutputID = function(o) return o.out or 1 end, set_RenderOutputID = function(o, v) o.out = v end })
    local tr = obj("via.Transform", { get_Position = function(o) return o.p end }) tr.p = V.new(0, 0, 0)
    local b = obj(NAMES[k] or "chainsaw.OtherGuiBehavior") b.k, b.gui, b.tr, b.m[0x8C], b.step = k, gui, tr, 6, 3
    if CAMERA[k] then b.m[CAMERA[k]] = one.go.a end
    local go = obj("via.GameObject", { get_Components = { get_elements = function() return { gui, b } end }, get_DrawSelf = true, get_Transform = tr }) go.parts = { ["via.gui.GUI"] = gui }
    b.does.get_GameObject = go
    local ref, e = obj("ref", { get_Target = go }), obj("entry") e.f["<PoolObjectRef>k__BackingField"] = ref
    local items, list = obj("array"), obj("list") items.m[0x20], list.m[0x10], list.m[0x18] = e.a, items.a, 1
    local c = obj("chainsaw." .. k .. "GuiControlBehavior", { get_GameObject = obj("via.GameObject", { get_Folder = false }), updateProcess = function(c)
        local p, q = c.asked, c.closing c.asked, c.closing = nil, nil
        if q then b.m[0x8C] = 6 end
        if not p then return end
        if b.m[0x8C] == 6 then b.opens = (b.opens or 0) + 1 end
        b.m[0x8C], b.step, b.left, b.enemy, b.what = 2, 0, 3, p.e, p.type
    end })
    c.m[0x88], c.m[0x50], c.b, c.f._Prefab = list.a, 1, b, obj("mould", { get_Path = "Gui.pfb" })
    b.does.lateUpdate = function(b)
        run(b.type .. ".lateUpdate", { 7, b.a }, function()
            if b.m[0x8C] ~= 2 then return 1 end
            tr.p = V.new(b.enemy.p.x, b.enemy.p.y + 1, b.enemy.p.z)
            b.faces = b.m[CAMERA[k]] == two.go.a and 2 or b.m[CAMERA[k]] == one.go.a and 1
            if k == KNIFE then b.shown = run("chainsaw.MainCameraController.isInside(via.vec3)", { 7, eye1.a, tr.p }, function() return one.sees(tr.p) and 1 or 0 end) == 1 else b.shown = true end
            b.left = b.left - 1
            if b.left <= 0 then b.step = b.step + 1 end
            if b.step == 2 and k == KICKS then mem[manager.m[0x70]].of[k].closing = true elseif b.step == 2 then b.m[0x8C] = 6 end       -- GuiManager.close, or its own phase
            return 1
        end)
    end
    return c
end
local table1 = obj("table") table1.of = {} manager.m[0x70] = table1.a
for _, k in ipairs { 93, 77, KICKS, KNIFE } do table1.of[k] = controller(k) end
table1.does = { get_Count = 4, ContainsKey = function(t, k) return t.of[k] ~= nil end, get_Item = function(t, k) return t.of[k] end, set_Item = function(t, k, c) t.of[k] = c end, Remove = function(t, k) t.of[k] = nil return true end,
    [".ctor"] = function(t, from) t.of = {} for k, c in pairs(from.of) do t.of[k] = c end end }
local function open(k, p) mem[manager.m[0x70]].of[k].asked = p end      -- GuiManager.open: where the table in place says
---- enemies, and what the game asks about each: PlayerTargetSelector.checkTargetType, isInsideTargetArea and openGui
local HOLD, STATE = 0x100, 0x270
local REACH = { [1] = 5, [32] = 1.5, [64] = 1.2, [256] = 2, [512] = 2, [1024] = 1.5 }
local enemies = {}
local function enemy(x, z, moves)
    local e = obj("chainsaw.EnemyBaseContext", { get_Valid = function(e) return not e.gone end, get_Position = function(e) return e.p end })
    e.p, e.moves = V.new(x, 0, z), moves
    e.does.get_HeadUpdater = obj("chainsaw.EnemyHeadUpdater", { isEnableFatal = function() return e.moves ~= 0 end, getAvailableFatalType = function() return e.moves end })
    enemies[#enemies + 1] = e
    return e
end
local function player(name, x, z, cam)
    local p = obj("player " .. name) p.p, p.name, p.cam = V.new(x, 0, z), name, cam
    p.head = obj("chainsaw.PlayerHeadUpdater", { hasStealthKillWeapon = function() return not p.bare end, get_IsBurning = false, get_IsOldBurning = false, get_InventoryController = obj("case " .. name), get_Equipment = false })
    p.does = { get_HeadUpdater = p.head, get_ID = false, get_Position = function() return p.p end, setTransform = function(_, _, q) p.q = q end }
    p.sel = obj("chainsaw.PlayerTargetSelector") p.sel.m[0x50], p.sel.of = p.head.a, p
    p.m[STATE] = 0
    p.sel.does = {
        checkFatal = function() return p.m[STATE] & (HOLD | 0xC0000000) == 0 end,
        checkTargetType = function(sel, e, stealth, again)
            assert(not e.gone, "asked about an enemy that is not there any more")
            local function inside(t) return run("chainsaw.PlayerTargetSelector.isInsideTargetArea", { 7, sel.a, e.a, t, 0, again and 1 or 0 }, function()
                local dx, dz = e.p.x - p.p.x, e.p.z - p.p.z
                local far = math.sqrt(dx * dx + dz * dz)
                local ahead = far < 0.1 and 1 or (dx * p.face.x + dz * p.face.z) / far
                return far <= REACH[t] and ahead > 0.7 and 1 or 0
            end) & 0xFF ~= 0 end
            local free, t = sel:call("checkFatal"), 0
            if e.moves ~= 0 and e.m[0x284] == 1 and e.m[0x285] == 1 then
                for _, x in ipairs { { 1, 512 }, { 2, 256 }, { 4, 32 } } do if free and e.moves & x[1] ~= 0 and (x[1] ~= 4 or not p.bare) and inside(x[2]) then t = t | x[2] end end
                if t == 0 and inside(1) then open(KICKS, { e = e, type = 1 }) end
            end
            sel.m[0x88] = free and e.asleep and inside(64) and e.a or 0
            return t
        end,
        openGui = function(sel)
            run("chainsaw.PlayerTargetSelector.openGui", { 7, sel.a }, function()
                if not sel:call("checkFatal") then return end
                local t, e = sel.m[0x74], mem[sel.m[0x40]]
                if t & 0x60 ~= 0 or p.bare and sel.m[0x88] ~= 0 then open(KNIFE, { e = e or mem[sel.m[0x88]], type = t }) end
                if t & 0x790 ~= 0 then open(t & 0x400 ~= 0 and KNIFE or KICKS, { e = e, type = t }) end
            end)
        end }
    return p
end
local p1, p2 = player("one", 0, 0.5, one), player("two", 20, 0.5, two)
p1.face, p2.face = V.new(0, 0, -1), V.new(0, 0, -1)
local function finds(p)                         -- findTarget: the ones camera 1 sees, with a clear line to player 1
    local sel = p.sel
    sel.m[0x40] = run("chainsaw.PlayerTargetSelector.findTarget", { 7, sel.a }, function()
        local best = 0
        sel.m[0x74], sel.m[0x88] = 0, 0
        for _, e in ipairs(enemies) do
            local v = one.sees(V.new(e.p.x, 1, e.p.z)) and 1 or 0
            e.m[0x284], e.m[0x285], e.m[0x286] = v, v, v
            local t = v == 1 and not e.gone and sel:call("checkTargetType", e, false, false) or 0
            if t > sel.m[0x74] then best, sel.m[0x74] = e.a, t end
        end
        return best
    end)
    sel:call("openGui")
end
---- the mod
local cam = { on = true, go = two.go, mgo = one.go, tr = two.tr, c = two.cam, mcam = one.cam, fov = two.fov }
local C = { n = 1000, set = {}, two = {}, bag = {}, p1 = p1, p2 = p2, armed = true, play = true, body = 0x55, head = p2.head.a, tr = function(s) return s end }
local function see() local x, y, z = turned(two.q, 0, 0, -1) C.eye, C.fwd = two.p, { x = x, y = y, z = z } end see()
local walls, drawn = nil, {}
local list = obj("list", { get_Count = function() return #enemies end, get_Item = function(_, i) return enemies[i + 1] end })
local cm, nothing = obj("chainsaw.CharacterManager", { get_EnemyContextList = list }), function() end
local env = setmetatable({ C = C, cam = cam, min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, sin = math.sin, cos = math.cos, pi = math.pi, PLAIN = {}, VIEW_SIZE = 0x1D8, Vector3f = V,
    Quaternion = { new = function(w, x, y, z) return { x = x, y = y, z = z, w = w } end }, PAD = { R2 = 512 }, manager = function() return cm end, wall = function() return walls end,
    imgui = { push_font_size = nothing, pop_font_size = nothing, calc_text_size = function() return { x = 10 } end },
    draw = { filled_rect = nothing, outline_rect = nothing, text = function(s) drawn[#drawn + 1] = s end },
    log = { info = function(s) logs[#logs + 1] = s end }, json = { load_file = function() return nil end, dump_file = nothing },
    addr = function(o) return o and o.a or 0 end, hold = function(o) return o end, node = function(o, i) return mem[o:read_qword(i)] end, comp = function(go, n) return go.parts[n] end,
    single = function(n) return n == "chainsaw.GuiManager" and manager or nil end, thread = { get_hook_storage = function() return storage end },
    try = function(n, f, ...) local r = table.pack(pcall(f, ...)) if not r[1] then errors[#errors + 1] = n .. ": " .. tostring(r[2]) return end return r[2], r[3] end,
    sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_int64 = function(p) return p or 0 end, to_ptr = function(p) return p end, to_managed_object = function(p) return mem[p] end, typeof = function(n) return n end,
        to_valuetype = function(p) return { read_float = function(_, i) return ({ [0] = p.x, [4] = p.y, [8] = p.z })[i] end } end,
        create_instance = function(n) if n:find("Dictionary") then return obj("table", table1.does) end return obj(n, { [".ctor"] = nothing, onSetup = nothing, onStart = nothing, onLateUpdate = nothing, onClear = nothing, onDestroy = nothing }) end,
        find_type_definition = function(t) return { get_method = function(_, m)
            if t == "via.GameObject" and m:find("^create") then return { call = function() return obj("via.GameObject", { get_Valid = true, createComponent = function(_, n) return controller(tonumber(n:match("chainsaw%.(%d+)"))) end }) end } end
            if t == "via.GameObject" then return { call = nothing } end
            if t == "chainsaw.PlayerCommonParameter" then return { call = function() error("no tables in this one") end } end
            return t .. "." .. m
        end } end, hook = function(m, a, b) hooks[m] = { a, b } end } }, { __index = _G })
env.loot = { case = function() return p2.head.does.get_InventoryController end, lent = {} }
env.project = assert(load(part("local function project(p", "local function door_icon()", " return project"), "project", "t", env))()
assert(load(part(";(function()\nlocal twin = { list = {}", "---- the line on the side that says what was picked up", " end)()"), "interface", "t", env))()
local melee = assert(load(part("local melee = { offers = 0", "---------------------------------------------------------------- the warning of an attack that can be stopped or dodged", " return melee"), "melee", "t", env))()
local twin = C.twin
twin.main = true
local function frame()
    C.n = C.n + 1
    finds(p1) finds(p2)
    for _, c in pairs(table1.of) do c:call("updateProcess") end
    for _, c in pairs(table1.of) do if c.b.does.lateUpdate and CAMERA[c.b.k] then c.b:call("lateUpdate") end end
    for _, t in pairs(twin.list) do if t.c and CAMERA[t.k] then t.c.b:call("lateUpdate") end end
    see() twin.step() twin.settle()
    drawn = {} env.try("melee prompt", melee.draw)
end
local function frames(n) for _ = 1, n do frame() end end
local function on(half, k)                      -- what a panel shows on a half: the type it was opened with, and over which enemy
    local c = half == 1 and table1.of[k] or half == 2 and twin.list[k] and twin.list[k].c
    if not c or c.b.m[0x8C] == 6 or not c.b.shown then return nil end
    assert(half == 1 or c.b.gui.out == 2, "it is not on the output of camera 2")
    assert(c.b.faces == half, "it is turned to the camera of the other")
    return c.b.what, c.b.enemy
end
---- before the interface of player 2 is there
local foe = enemy(20, -0.6, 2)
frames(5) check(drawn[1] == "Kick" and drawn[2] == "R2" and on(1, KICKS) == nil, "while its interface is not ready, what is drawn here says it")
frames(60) check(twin.state == "on" and twin.usable(KICKS) and twin.usable(KNIFE) and #errors == 0, "the interface is set up, with the two panels: " .. tostring(errors[1]))
---- the kick
local t, e = on(2, KICKS)
check(t == 256 and e == foe and #drawn == 0, "an enemy to kick: the button of the game over it, and nothing drawn here: " .. tostring(t) .. " " .. table.concat(drawn, ","))
check(on(1, KICKS) == nil and on(1, KNIFE) == nil and manager.m[0x70] == table1.a, "nothing on the half of player 1, and the table of the game is in its place")
local opened = twin.list[KICKS].c.b.opens frames(100) check(on(2, KICKS) == 256 and twin.list[KICKS].c.b.opens == opened, "it stays, without opening again and again")
---- aiming
p2.m[STATE] = HOLD frames(2) t, e = on(2, KICKS)
check(t == 1 and e == foe and #drawn == 0, "player 2 aims at it: the mark of the game, without the button: " .. tostring(t)) check(on(1, KICKS) == nil, "and not on the half of player 1")
check(p2.sel.m[0x74] == 0 and p2.sel.m[0x40] == 0, "there is no move to do meanwhile")
p2.m[STATE] = 0 frames(2) check(on(2, KICKS) == 256, "it stops aiming: the button is back")
---- how far
foe.p.z = -3.5 frames(8) check(on(2, KICKS) == 1, "too far to be kicked: the mark")
foe.p.z = -7 frames(8) check(on(2, KICKS) == nil, "further away: nothing")
foe.p.z = -3.5 walls = 1 frames(8) check(on(2, KICKS) == nil, "behind a wall: nothing") walls = nil
foe.p.z = 6 frames(8) check(on(2, KICKS) == nil, "behind its back: nothing")
foe.p.z, foe.moves = -0.6, 0 frames(8) check(on(2, KICKS) == nil and twin.list[KICKS].c.b.m[0x8C] == 6, "one that is not open to anything has none, and its panel is away")
foe.moves = 2 frames(3) check(on(2, KICKS) == 256, "open again")
---- both at once: each on its half
local other = enemy(0, -0.6, 1)
frames(3) local a, b = select(2, on(1, KICKS)), select(2, on(2, KICKS)) check(a == other and b == foe and on(1, KICKS) == 512, "player 1 has its own enemy, on its half")
p1.m[STATE] = HOLD frames(2) check(on(1, KICKS) == 1 and on(2, KICKS) == 256, "player 1 aims: its button is a mark, and the other half stays as it is")
foe.moves = 0 frames(8) check(on(2, KICKS) == nil and on(1, KICKS) == 1, "the one of player 2 goes away by itself, and takes nothing of player 1 with it")
foe.moves, other.moves, p1.m[STATE] = 2, 0, 0 frames(8) check(on(2, KICKS) == 256 and on(1, KICKS) == nil, "and the other way around")
---- with the knife: the camera of player 1 does not see that enemy
foe.moves = 4 frames(8) t, e = on(2, KNIFE)
check(t == 32 and e == foe and on(2, KICKS) == nil and on(1, KNIFE) == nil and #drawn == 0, "to be finished on the floor: the one of the knife, on the half of player 2: " .. tostring(t))
two.look(V.new(20, 1, 9)) frames(3) check(on(2, KNIFE) == nil, "its camera looks somewhere else: not seen") two.look(V.new(20, 1, 0)) frames(3)
foe.moves = 6 foe.p.z = 0 frames(3) check(on(2, KNIFE) == 32 | 256 and on(2, KICKS) == 32 | 256, "one that can be kicked and finished has both")
other.moves = 4 frames(3) check(on(1, KNIFE) == 32 and select(2, on(1, KNIFE)) == other, "player 1 has its own of those too")
---- something in the way
C.menu = true frames(8) check(on(2, KICKS) == nil and on(2, KNIFE) == nil, "with the game paused there is none") C.menu = nil
foe.gone = true frames(8) check(on(2, KICKS) == nil and on(2, KNIFE) == nil and on(1, KNIFE) == 32, "an enemy that is no longer there") foe.gone, foe.moves = nil, 2
p2.m[STATE] = HOLD local later = twin.later twin.later = function(o, m, ...) if type(m) == "function" then foe.gone = true end return later(o, m, ...) end frames(8)
check(on(2, KICKS) == nil and #errors == 0, "or that goes away in the middle: " .. tostring(errors[1])) twin.later, foe.gone, p2.m[STATE] = later, nil, 0
for _, e in ipairs(enemies) do e.moves = 0 end frames(8)
check(#errors == 0 and twin.depth == 0 and manager.m[0x70] == table1.a and twin.doing == nil, "and everything ends as it was: " .. tostring(errors[1]))
C.p2 = nil frames(3) other.moves, p1.m[STATE] = 1, 0 frames(3) check(on(1, KICKS) == 512 and twin.state == "off", "player 2 leaves: the one of player 1 is still its own")
print("RESULT: each player sees what it can do to an enemy")
