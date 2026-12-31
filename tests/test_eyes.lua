-- The enemies of player 2, on their own, with a made-up game of two players far from each other. What the game asks about an
-- enemy is what was read in it: only camera 1 says who is in the picture, only the first player of the list is "the player",
-- and an enemy that is neither seen by the one nor near the other has a single shape to be hit in, hardly moves and waits
-- for its turn. First it is run as the game is, which is what was seen on the console; then with the co-op in. The game moves
-- them all at the same time, a few in each thread: here too, one stops in the middle of a function and another goes on, and
-- at every such moment what they all read (the list of players, camera 1) has to be as the game left it.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, hooks, logs, errors, storage, saved, stored = {}, 0x10000, {}, {}, {}, {}, nil, nil
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x10000 local o = setmetatable({ a = at, m = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:get_address() return self.a end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_byte, O.read_float = O.read_qword, O.read_qword, O.read_qword
function O:write_qword(i, v) self.m[i] = v end
O.write_dword, O.write_byte, O.write_float = O.write_qword, O.write_qword, O.write_qword
function O:get_field(n) return self.m[n] end
function O:call(n, ...) local f = self.does[n:match("^[%w_]+")] if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end if type(f) == "function" then return f(self, ...) end return f end
local function pause() if coroutine.isyieldable() then coroutine.yield() end end
local function run(m, args, original)           -- a function of the game that has a hook. Between one part and the next, others may be running
    local h, mine = hooks[m], {}
    local function part(f, x) local was = storage storage = mine local r = f(x) storage = was return r end
    pause()
    local skip = h and h[1] and part(h[1], args) == "skip"
    pause()
    local r = not skip and original(args) or nil
    pause()
    if h and h[2] then r = part(h[2], r) end
    pause()
    return r
end
local threads, dice, untouched, switches = 4, 11, nil, 0
local function together(list)                   -- what the game moves in any order, a few at a time; each is told its thread
    local running = {}
    while #list > 0 or next(running) do
        for t = 1, threads do
            if not running[t] and #list > 0 then running[t] = coroutine.create(table.remove(list, 1)) end
        end
        dice = (dice * 1103515245 + 12345) % 2147483648
        local i = dice // 65536 % threads + 1
        if running[i] then
            local ok, what = coroutine.resume(running[i], 100 + i)
            if not ok then error(what .. "\n" .. debug.traceback(running[i]), 0) end
            switches = switches + 1
            untouched()
            if coroutine.status(running[i]) == "dead" then running[i] = nil end
        end
    end
end
local function xyz(o, i) return { x = o.m[i], y = o.m[i + 4], z = o.m[i + 8] } end
local function far(p, q) return math.sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2) end
---- two cameras and two players, far from each other
local function camera(x, y, z, fov)
    local c = obj("via.Camera") c.p, c.fov = { x = x, y = y, z = z }, fov
    function c.look(x, z) local dx, dz = x - c.p.x, z - c.p.z local d = math.sqrt(dx * dx + dz * dz) c.f = { x = dx / d, y = 0, z = dz / d } c.m.f = c.f end
    function c.sees(p, more)                    -- more: metres around it
        local x, z = p.x - c.p.x, p.z - c.p.z
        local along, side = x * c.f.x + z * c.f.z, x * c.f.z - z * c.f.x
        return along > 0.2 and math.abs(side) < along * math.tan(math.rad(c.fov) / 2) + (more or 0)
    end
    return c
end
local cam1, cam2 = camera(48, 1.7, -56, 60), camera(48, 1.7, -36.5, 50)
cam1.look(48, -80) cam2.look(48, -50)
local function status(c) local s = obj("chainsaw.CameraStatus") s.of = c return s end
local status1, status2 = status(cam1), status(cam2)
local main = obj("chainsaw.MainCameraController")
main.m[0xD0], main.m[0xD8], main.m[0xE0], main.m[0xF0], main.m[0xF4], main.m[0xF8] = 0, status1.a, cam1.a, cam1.p.x, cam1.p.y, cam1.p.z
local function player(name, x, z)
    local p = obj("player " .. name) p.name, p.m[0x60], p.m[0x64], p.m[0x68], p.m[0x270] = name, x, 0, z, 0
    p.go, p.head = obj("via.GameObject"), obj("chainsaw.PlayerHeadUpdater")
    p.sel = obj("chainsaw.PlayerTargetSelector") p.sel.m[0x50] = p.head.a
    p.body = obj("chainsaw.PlayerBodyUpdater") p.body.m[0x50], p.body.m[0x10], p.m[0x258], p.m[0x271] = p.a, p.go.a, p.body.a, 0
    function p.aims(on) p.m[0x270], p.m[0x271] = on and 0x100 or 0, on and 1 or 0 end
    return p
end
local function distances(...)                   -- a list of the game, with what it compares: they are squared
    local l, all = obj("list"), obj("array")
    l.m[0x10], l.m[0x18], l.steps = all.a, select("#", ...), { ... }
    for i, d in ipairs(l.steps) do l.steps[i] = d * d all.m[0x20 + (i - 1) * 4] = d * d end
    return l
end
local function steps(l, d2) local k = 0 for i, f in ipairs(l.steps) do if f < d2 then k = i end end return k end
local function drawn_by(body)                   -- what chooses the model of a character
    local d = obj("chainsaw.CharacterLODControlDriver")
    d.list = distances(6, 12, 18) d.m[0x18], d.m[0x50], d.m[0x58], d.m[0x38] = body.a, d.list.a, 0, 0
    return d
end
local p1, p2 = player("one", 48, -55), player("two", 48, -38)
p1.detail, p2.detail = drawn_by(p1.body), drawn_by(p2.body)
local items, list = obj("array"), obj("list")
items.m[0x20], items.m[0x28], list.m[0x10], list.m[0x18] = p1.a, p2.a, items.a, 2
---- walls: at which z they are, and how high
local walls = {}
local function wall(x, y, z, ex, ey, ez)
    for _, w in ipairs(walls) do
        local t = (w[1] - z) / (ez - z)
        if t > 0 and t < 1 and y + (ey - y) * t < w[2] then return t * far({ x = x, y = y, z = z }, { x = ex, y = ey, z = ez }) end
    end
end
---- enemies, and what the game asks about each
local KEEP, SAME = 10, 2                        -- metres from the player at which its head and legs are still apart; frames until a ray is answered
local enemies, hordes = {}, obj("chainsaw.EnemyManager") hordes.m[0x40] = 12
local numbers = obj("chainsaw.Ch1c0ParamUserData") numbers.m[0x480] = KEEP
local EVERY = { [0] = 1, 1, 2, 3, 4, 6 }        -- a level of the movements: how many frames until it moves again
local function enemy(x, z, after)
    local e = { ctx = obj("chainsaw.Ch1c0Context"), head = obj("chainsaw.Ch1c0HeadUpdater"), body = obj("chainsaw.Ch1c0BodyUpdater"), hate = obj("chainsaw.HateController"), target = obj("target") }
    e.ctx.m[0x60], e.ctx.m[0x64], e.ctx.m[0x68], e.ctx.m[0x284], e.ctx.m[0x285] = x, 0, z, 0, 0
    e.head.m[0x50], e.body.m[0x50], e.head.m[0x2E8], e.head.m[0x34C] = e.ctx.a, e.ctx.a, e.hate.a, 0
    e.hate.m[0x90], e.target.m[0x10] = e.target.a, after and after.go.a or 0
    e.go, e.cpu, e.detail, e.changes, e.body.m[0x358] = obj("via.GameObject"), obj("chainsaw.Ch1c0CpuLODControlDriver", { checkForceLOD_0 = function() return e.forced == true end }), drawn_by(e.body), 0, numbers.a
    e.cpu.list = distances(8, 11, 14) e.cpu.m[0x18], e.cpu.m[0x58], e.cpu.m[0x48], e.cpu.m[0x50], e.cpu.m[0x54] = e.body.a, e.body.a, e.cpu.list.a, 0, 0
    e.cpu.does.invokeOnChangedLOD = function(_, k) e.every, e.changes = EVERY[k], e.changes + 1 end
    e.every = 1
    function e.at() return xyz(e.ctx, 0x60) end
    enemies[#enemies + 1] = e
    return e
end
local n = 1000
local function first() return mem[items.m[0x20]] end
local function clear(p, h, e) return not wall(p.x, p.y + h, p.z, e.x, e.y + 1.2, e.z) end
local function look(e, t)                       -- updateCameraInside: the answer of the ray comes later, and until then it stays as it was; one that was in the picture leaves it later
    run("chainsaw.EnemyHeadUpdater.updateCameraInside", { t, e.head.a }, function()
        local c, was = mem[main.m[0xE0]], e.ctx.m[0x284]
        if not c.sees(e.at(), was ~= 0 and 1 or 0.3) then e.ctx.m[0x284] = 0 e.ray = nil return end
        e.ray = e.ray or n
        if n - e.ray >= SAME then e.ctx.m[0x284] = clear(c.p, 0, e.at()) and 1 or 0 e.ray = n end
    end)
end
local function whose(go) return p1.go.a == go and p1 or p2.go.a == go and p2 end
local function line(e, t)                       -- updateRayToPlayer: the answer to the ones of the last frame, and others to where the first player is now
    run("chainsaw.EnemyHeadUpdater.updateRayToPlayer", { t, e.head.a }, function()
        e.ctx.m[0x285] = 0
        local p = first()
        pause()
        local args = { t, 0x99, e.go.a, mem[p.m[0x258]].m[0x10] }
        run("chainsaw.EnemyCommonParamUserData.getCastRayPositions", args, function(a) assert(a[3] == e.go.a) p = whose(a[4]) return 1 end)
        e.ctx.m[0x285] = e.cast and clear(e.cast, 1.3, e.at()) and 1 or 0
        e.cast, e.to = xyz(p, 0x60), p.name
    end)
end
local function shapes(e, t) run("chainsaw.Ch1c0BodyUpdaterCommon.updateDamageCollision", { t, e.body.a }, function() local near = far(xyz(first(), 0x60), e.at()) <= KEEP pause() e.shapes = (near or e.ctx.m[0x284] ~= 0) and "apart" or "one" end) end
local capsule = {}                              -- of its body: from where to where, and how thick
local function aimed(e, t)
    local k, p = 0xCA0000 + e.ctx.a, e.at()
    capsule[k] = { [0] = p.x, [4] = p.y + 0.3, [8] = p.z, [16] = p.x, [20] = p.y + 1.6, [24] = p.z, [32] = 0.35 }
    e.aimed = run("chainsaw.Ch1c0BodyUpdaterCommon.isAimedByPlayer", { t, e.body.a, k }, function()
        local aims = first().m[0x270] & 0x100 ~= 0
        pause()
        local c = mem[main.m[0xD8]].of
        local along, side = (p.x - c.p.x) * c.f.x + (p.z - c.p.z) * c.f.z, (p.x - c.p.x) * c.f.z - (p.z - c.p.z) * c.f.x
        return aims and along > 0 and math.abs(side) <= 0.35 and 1 or 0
    end) == 1
end
local function moves(e, t)                      -- EnemyCpuLODControlDriver: how many frames until it moves again
    run("chainsaw.EnemyCpuLODControlDriver.updateLODControl", { t, e.cpu.a }, function()
        local k = 0
        if hordes.m[0x40] >= 10 and main.m[0xD0] == 0 and not e.forced then
            k = steps(e.cpu.list, far(xyz(main, 0xF0), e.at()) ^ 2)
            pause()
            if k > 0 and e.ctx.m[0x284] == 0 and not mem[main.m[0xE0]].sees(e.at(), 2) then k = 5 end
        end
        if k ~= e.cpu.m[0x50] then e.cpu:call("invokeOnChangedLOD(chainsaw.LODControlUserData.LOD_LEVEL)", k) end
        e.cpu.m[0x54], e.cpu.m[0x50] = e.cpu.m[0x50], k
    end)
end
local function detail(o, p, t)
    local d = o.detail
    local k = run("chainsaw.CharacterLODControlDriver.calcLODLevel", { t, d.a }, function()
        local c = xyz(main, 0xF0)
        pause()
        return math.max(0, math.min(#d.list.steps, steps(d.list, far(c, p) ^ 2) + d.m[0x38] - (cam1.fov < 20 and 2 or cam1.fov < 40 and 1 or 0)))
    end)
    if k ~= d.m[0x58] then d.changes = (d.changes or 0) + 1 end
    d.m[0x58], o.model = k, k
end
local function turn(e, target, t) local yes run("chainsaw.EnemyAttackPermitManager.requestAttackPermit", { t or 7, 0x77, e.ctx.a, target.a }, function() yes = e.ctx.m[0x284] ~= 0 end) return yes end
local function starts(e, t) return run("chainsaw.character.ActionCondition_EnemyAttackDefaultWorker.isInsideCameraMain", { t or 7, 0x78, 0x79, e.ctx.a }, function() return e.ctx.m[0x284] end) == 1 end
local function finds(p, t)                      -- PlayerTargetSelector: whom it could kick. Of those in the picture, the ones that have a clear way to it
    local l, seen = {}, {}
    for i, e in ipairs(enemies) do seen[i] = e.ctx.m[0x284] ~= 0 end
    for i, e in ipairs(enemies) do
        if seen[i] and run("chainsaw.PlayerTargetSelector.checkTargetType", { t, p.sel.a, e.ctx.a, 0, 0 }, function()
            return far(xyz(p, 0x60), e.at()) < 3 and run("chainsaw.Ch1c0HeadUpdaterCommon.checkRayToPlayerForFatal", { t, e.head.a, p.a }, function() return e.ctx.m[0x285] end) == 1 and 512 or 0
        end) ~= 0 then l[#l + 1] = i end
    end
    p.finds = table.concat(l, " ")
end
local function shot(p, e, where)                -- it only falls to its knees if where it was hit is told apart
    local i = obj("chainsaw.HitController.DamageInfo", { get_AttackOwnerObject = p.go, get_DamageUserData = obj("data") })
    i.does.get_DamageUserData.m.Parts = e.shapes == "apart" and where or 1
    return run("chainsaw.EnemyHeadUpdater.findDamageReaction", { 7, e.head.a, i.a }, function()
        local kneels = e.shapes == "apart" and (where == 0 or where >= 7)
        if kneels then e.head.m[0x34C] = 2 end
        return kneels and 21 or 3
    end)
end
local C = { n = n, p1 = p1, p2 = p2, play = true, body = p2.go.a, body1 = p1.go.a, head = p2.head.a, head1 = p1.head.a, eye = cam2.p }
local frames
local function frame()
    n = n + 1 C.n = n
    if C.eyes then C.eyes.settle() end
    local heads, bodies, later = {}, {}, {}
    for _, e in ipairs(enemies) do
        heads[#heads + 1] = function(t) look(e, t) line(e, t) end
        bodies[#bodies + 1] = function(t) shapes(e, t) aimed(e, t) e.turn1, e.turn2, e.starts = turn(e, p1, t), turn(e, p2, t), starts(e, t) end
        later[#later + 1] = function(t) moves(e, t) end
        later[#later + 1] = function(t) detail(e, e.at(), t) end
    end
    table.insert(heads, 1 + #heads // 2, function(t) finds(p1, t) end)
    for _, p in ipairs({ p1, p2 }) do later[#later + 1] = function(t) detail(p, xyz(p, 0x60), t) end end
    together(heads) together(bodies) together(later)
end
function untouched()
    assert(first() == p1 and items.m[0x28] == p2.a, "the list of players is not as it was")
    assert(main.m[0xD8] == status1.a and main.m[0xE0] == cam1.a and main.m[0xF0] == cam1.p.x and main.m[0xF8] == cam1.p.z, "the camera of the game is not as it was")
end
function frames(k) for _ = 1, k do frame() end end
local function all(e) return string.format("%s %s every %d model %d turns %s %s starts %s aimed %s line to %s", e.shapes, e.ctx.m[0x284] ~= 0 and "seen" or "unseen", e.every, e.model, tostring(e.turn1), tostring(e.turn2), tostring(e.starts), tostring(e.aimed), e.to) end

---- as the game is: what was seen on the console
local foe, near = enemy(48, -41, p2), enemy(49.2, -62, p1)       -- the second one, out of the line of camera 2
p2.aims(true)
frames(20)
check(foe.shapes == "one" and foe.every == 6 and foe.model >= 2 and p2.model >= 2 and foe.changes == 1, "the game alone, enemies near player 2 and 14 m from player 1: a single shape, moved one frame in six, the model of far away: " .. all(foe))
check(shot(p2, foe, 0) == 3 and shot(p2, foe, 8) == 3 and foe.head.m[0x34C] == 0, "shots of player 2 in the head and in the legs are like any other: it is never open to a kick")
check(foe.turn2 == false and foe.to == "one" and foe.aimed == false, "it waits for its turn, looks for a way to player 1 and does not notice who aims at it")
check(near.shapes == "apart" and near.every == 1 and near.turn1 == true, "the ones player 1 sees are fine: " .. all(near))
local alone = all(near)

---- with the co-op in
local cam = { on = true, c = cam2, fov = cam2.fov }
local function project(p)                       -- as the script does it: the middle of the half of player 2 is at 1440
    local x, z = p.x - cam2.p.x, p.z - cam2.p.z
    local along, side = x * cam2.f.x + z * cam2.f.z, x * cam2.f.z - z * cam2.f.x
    if along < 0.2 then return end
    local k = 480 / math.tan(math.rad(cam2.fov) / 2) / along
    return 1440 + side * k, 540 - (p.y - cam2.p.y) * k, along
end
cam2.p.y = 1.7
local cm = obj("chainsaw.CharacterManager", { get_PlayerContextList = list }) cm.m[0x48] = hordes.a
local function where() C.eye, C.fwd = cam2.p, cam2.f end where()
local system = obj("chainsaw.CameraSystem", { get_MainCameraController = main })
C.framing = { status = status2, ready = function() return true end }
local function load_block()
    hooks = {}
    local env = setmetatable({ C = C, cam = cam, min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, project = project, wall = wall, manager = function() return cm end,
        log = { info = function(s) logs[#logs + 1] = s end }, json = { load_file = function() return stored end, dump_file = function(_, t) saved = t end },
        addr = function(o) return o and o.a or 0 end, hold = function(o) return o end, node = function(o, i) return mem[o:read_qword(i)] end,
        single = function(n) return n == "chainsaw.CameraSystem" and system or nil end, thread = { get_hook_storage = function() return storage end },
        try = function(n, f, ...) local r = table.pack(pcall(f, ...)) if not r[1] then errors[#errors + 1] = n .. ": " .. tostring(r[2]) return end return r[2], r[3] end,
        sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_valuetype = function(p) return setmetatable({ m = capsule[p] }, O) end, to_int64 = function(p) return p or 0 end, to_ptr = function(p) return p end, to_managed_object = function(p) return mem[p] end,
            find_type_definition = function(t) return { get_method = function(_, m) return t .. "." .. m end } end, hook = function(m, a, b) hooks[m] = { a, b } end } }, { __index = _G })
    assert(load(part(";(function()\nlocal eyes = {", "---------------------------------------------------------------- every frame"), "eyes", "t", env))()
end
load_block()
frames(1000)
check(#errors == 0 and foe.shapes == "apart" and foe.ctx.m[0x284] == 1, "what camera 2 sees counts as seen: head and legs are told apart: " .. tostring(errors[1]))
check(foe.every == 1 and foe.model == 0 and p2.model == 0, "it moves in every frame, and it and player 2 wear the model of up close: " .. all(foe))
check(foe.turn2 == true and foe.starts == true and foe.to == "two" and foe.aimed == true, "it has its turn against player 2, looks for a way to player 2 and notices that it is aimed at")
check(foe.turn1 == false and turn(foe, p1) == false and foe.ctx.m[0x284] == 1, "but against player 1, who does not see it, it still waits")
foe.target.m[0x10] = p1.go.a frames(8) check(foe.starts == false and foe.to == "one" and foe.ctx.m[0x284] == 1, "and if it is after player 1 it begins nothing until player 1 sees it") foe.target.m[0x10] = p2.go.a
near.target.m[0x10] = p2.go.a cam2.look(48, -10) where() frames(8) check(near.starts == false and near.ctx.m[0x284] == 1, "nor does one that only player 1 sees against player 2") near.target.m[0x10] = p1.go.a cam2.look(48, -50) where() frames(8)
check(all(near) == alone, "nothing changed for the ones of player 1: " .. all(near))
check(p1.model == 0, "nor for player 1")
foe.head.m[0x34C] = 0
check(shot(p2, foe, 8) == 21 and foe.head.m[0x34C] == 2, "a shot of player 2 in a leg brings it to its knees") frames(2)
local text = table.concat(logs, "\n")
check(text:find("player 2 hits an enemy: shin, it does 21; 3.0 m from player 2 and 14.0 from player 1, camera 1 does not see it and camera 2 does", 1, true), "the report says where it hit and from how far: " .. text)
check(text:find("an enemy is open to a move (2), 3.0 m from player 2 and 14.0 from player 1, last hit by player 2", 1, true), "and that it is open to a move")
---- seen by both, by none, behind a wall
walls = { { -40, 9 } } frames(8)
check(foe.ctx.m[0x284] == 0 and foe.shapes == "apart", "behind a wall it is not seen, but it is close: head and legs are still apart: " .. all(foe))
foe.ctx.m[0x68] = -49 walls = { { -47, 9 } } frames(8) check(foe.shapes == "apart", "closer to player 1, it is measured from player 1")
foe.ctx.m[0x68] = -41 walls = {} frames(8) check(foe.ctx.m[0x284] == 1, "seen again")
cam2.look(48, -10) where() frames(8) check(foe.ctx.m[0x284] == 0 and foe.shapes == "apart" and foe.starts == false and foe.every == 6 and foe.aimed == false, "camera 2 looks somewhere else: not seen, not aimed at, it waits to begin an attack and moves as the game says: " .. all(foe)) cam2.look(48, -50) where()
frames(8)
---- player 1 is told what it would be told without player 2
cam1.look(48, -30) frames(8) check(foe.ctx.m[0x284] == 1 and foe.turn1 == true, "both cameras see it: its turn for either of them")
cam1.look(48, -80) frames(8) check(foe.turn1 == false, "camera 1 leaves it: the game's own answer is not taken for the one of camera 2")
local by = enemy(48, -53.5, p2) frames(8)       -- after player 2, beside player 1, behind camera 1
check(by.ctx.m[0x284] == 1 and p1.finds == "", "player 1 is not offered a kick to somebody it does not see: [" .. p1.finds .. "]")
cam1.p.z = -58 main.m[0xF8] = -58 cam1.look(48, -30) frames(8) check(p1.finds == "3", "when it does, it is: [" .. p1.finds .. "]")
walls = { { -54.2, 1.26 } } frames(8) check(p1.finds == "" and C.eyes.known[by.ctx.a].one, "with something low in between, over which camera 1 sees it, it is not, even if that enemy has a clear way to player 2: [" .. p1.finds .. "]")
check(by.ctx.m[0x285] == 1 and by.to == "two", "and the enemy keeps its own") walls = {} cam1.p.z = -56 main.m[0xF8] = -56 cam1.look(48, -80)
by.target.m[0x10] = 0 frames(8) check(by.to == "one", "after nobody: the closest one counts") by.ctx.m[0x68] = -45 frames(8) check(by.to == "two", "whoever that is")
---- who aims at whom
cam2.look(49, -41) where() frames(8) check(foe.ctx.m[0x284] == 1 and foe.aimed == false, "camera 2 a metre to its side: seen, but not aimed at")
cam2.look(48.05, -41) where() frames(8) check(foe.aimed == true, "right in the middle, it is") p2.aims(false) frames(2) check(foe.aimed == false, "with the gun down, it is not")
p1.aims(true) cam1.look(49.2, -62) frames(2) check(near.aimed == true and foe.aimed == false, "player 1 aims at its own, as always") p1.aims(false) cam1.look(48, -80) p2.aims(true) cam2.look(48, -50) where() frames(8)
---- the levels of the game: its distances, what brings things closer, and what it wants to move in every frame
foe.ctx.m[0x68] = -46 frames(8) check(foe.every == 1 and foe.cpu.m[0x50] == 1 and foe.model == 1, "9.5 m from camera 2: the second level of both: " .. all(foe))
foe.ctx.m[0x68] = -48.5 frames(8) check(foe.every == 2 and foe.cpu.m[0x50] == 2, "and 12 m the third, although player 1 has it closer and does not see it: " .. all(foe))
foe.forced = true frames(3) check(foe.every == 1 and foe.cpu.m[0x50] == 0, "one the game always wants moving is left to the game") foe.forced = nil
main.m[0xD0] = 1 frames(3) check(foe.every == 1, "so are all of them when player 1 looks through a scope") main.m[0xD0] = 0
hordes.m[0x40] = 9 frames(3) check(foe.every == 1, "and when they are few") hordes.m[0x40] = 12
foe.ctx.m[0x68] = -46 cam2.fov, cam.fov = 30, 30 frames(8) check(foe.model == 0 and foe.cpu.m[0x50] == 1, "with a camera that brings it closer it wears the better model") cam2.fov, cam.fov = 50, 50
foe.detail.m[0x38] = 1 frames(8) check(foe.model == 2, "the game asks for one level less for some: the same here: " .. foe.model) foe.detail.m[0x38] = 0
foe.ctx.m[0x60], foe.ctx.m[0x68] = 62, -46 frames(8) check(foe.shapes == "one" and foe.ctx.m[0x284] == 0, "far from both and seen by none, it has a single shape: " .. all(foe))
foe.ctx.m[0x60], foe.ctx.m[0x68], cam2.p.x, p2.m[0x60] = 60, -41, 60, 60 cam2.look(60, -50) where() frames(8) check(foe.every == 1 and foe.cpu.m[0x50] == 0 and foe.model == 0, "player 2 somewhere else, with one in front: " .. all(foe))
foe.ctx.m[0x60], cam2.p.x, p2.m[0x60] = 48, 48, 48 cam2.look(48, -50) where() frames(8)
---- a crowd, some after one and some after the other, and all moved at the same time
local crowd = { foe, near }
for i = 1, 5 do crowd[#crowd + 1] = enemy(46 + i * 0.7, -42 - i * 0.5, p2) crowd[#crowd + 1] = enemy(45 + i, -61 - i * 0.5, p1) end
frames(60)
local before, was, times = {}, switches, 0
for i, e in ipairs(crowd) do before[i], e.changes, e.detail.changes = all(e), 0, 0 end
for _ = 1, 400 do
    frame()
    for i, e in ipairs(crowd) do
        local two = i % 2 == 1
        if all(e) ~= before[i] or e.to ~= (two and "two" or "one") or e.shapes ~= "apart" or e.ctx.m[0x284] == 0 or e.every > 2 then check(false, "in the crowd, " .. i .. ": " .. all(e) .. "; before: " .. before[i]) end
        times = times + 1
    end
end
check(times == 4800 and switches - was > 50000, string.format("a crowd of %d moved at the same time, a few in each thread, for 400 frames and %d changes of thread: each is told of its own player, and the list and camera 1 are never touched", #crowd, switches - was))
local flips = 0 for _, e in ipairs(crowd) do flips = flips + e.changes + e.detail.changes end
check(flips == 0, "and their levels do not go up and down: " .. flips)
for i = 3, #crowd do crowd[i].ctx.m[0x68] = -500 end frames(8)
---- player 2 leaves
C.p2, cam.on = nil, false frames(8) check(foe.ctx.m[0x284] == 0 and foe.shapes == "one" and all(near) == alone, "without player 2 everything is as the game has it: " .. all(foe))
C.p2, cam.on = p2, true
---- the first time each thing starts on its own, and what closed the game is left out
check(saved and saved.trying == nil and saved.fine.seen and saved.fine.player and saved.fine.detail, "what was seen working is noted")
stored = { version = 1, trying = "player", fine = { seen = true } } logs = {} load_block() frames(700)
check(foe.shapes == "apart" and foe.to == "one" and foe.model == 0, "the one that closed the game is left out, and the rest is there: " .. all(foe)) check(logs[1]:find("^@The enemies"), "and the player is told")
stored = nil load_block() frames(1) check(foe.to == "one" and foe.ctx.m[0x284] == 1, "without notes only the first one starts")
C.n = n load_block() local order = {} for i = 1, 4 do frames(i == 1 and 1 or 302) order[i] = tostring(saved.trying) end
check(table.concat(order, " ") == "seen player detail nil" or table.concat(order, " ") == "seen detail player nil", "without notes they start one by one: " .. table.concat(order, " "))
check(#errors == 0, "without errors: " .. tostring(errors[1]))
print("RESULT: the enemies near player 2 are as alive as the ones near player 1")
