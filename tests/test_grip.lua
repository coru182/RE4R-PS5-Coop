-- The left hand of player 2 on every gun. The motions leave it near the gun, and a solver of the game puts it on it once a
-- part of the body has told it where. The made-up game does that for player 1; for player 2 that part never works, as on
-- the console, and its hand stays in the air.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local n_ok = 0
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end n_ok = n_ok + 1 print("ok   " .. what) end
local mem, at, logs, files = {}, 0x1000, {}, {}
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) assert(not self.gone, self.type .. " is not there any more") return self.m[i] or 0 end
O.read_dword = O.read_qword
function O:write_dword(i, v) assert(math.type(v) == "integer") self.m[i] = v self.wrote = (self.wrote or 0) + 1 end
O.read_byte = O.read_qword
function O:read_float(i) return self.m[i] or 0 end
function O:get_type_definition() return { get_full_name = function() return self.type end } end
function O:get_field(n) return self.f and self.f[n] end
function O:write_float(i, v) assert(type(v) == "number" and v == v) self.m[i] = string.unpack("f", string.pack("f", v)) self.wrote = (self.wrote or 0) + 1 end
function O:add_ref() self.held = true return self end
function O:get_address() return self.a end
function O:call(n, ...)
    local f = self.does[n:match("^%.?[%w_]+")]
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f or nil
end
---- turning and bones
local function spin(q, v) local x, y, z = v[1], v[2], v[3] local a, b, c = 2 * (q[2] * z - q[3] * y), 2 * (q[3] * x - q[1] * z), 2 * (q[1] * y - q[2] * x)
    return { x + q[4] * a + q[2] * c - q[3] * b, y + q[4] * b + q[3] * a - q[1] * c, z + q[4] * c + q[1] * b - q[2] * a } end
local function mul(a, b) return { a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2], a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1], a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4], a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3] } end
local function turn(x, y, z, deg) local s = math.sin(math.rad(deg) / 2) return { x * s, y * s, z * s, math.cos(math.rad(deg) / 2) } end
local function inv(q) return { -q[1], -q[2], -q[3], q[4] } end
local function away(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) end
local function alike(a, b) return math.abs(a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4]) > 1 - 1e-5 end
local NONE = { 0, 0, 0, 1 }
local function put(j, q) local l = math.sqrt(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2) for k = 1, 4 do j.m[0x2C + k * 4] = q[k] / l end end
local function stand(j)
    local p, r = { j.m[0x20], j.m[0x24], j.m[0x28] }, { j.m[0x30], j.m[0x34], j.m[0x38], j.m[0x3C] }
    if not j.up then return p, r end
    local a, q = stand(j.up)
    local v = spin(q, p)
    return { a[1] + v[1], a[2] + v[2], a[3] + v[3] }, mul(q, r)
end
local function joint(name, up, p, q)
    local j = obj("via.Joint")
    j.name, j.up, j.m[0x10] = name, up, 1
    for k = 1, 3 do j.m[0x1C + k * 4] = p[k] end
    put(j, q or NONE)
    j.does = { get_Name = name, get_Parent = function() return j.up end, get_Position = function() local a = stand(j) return { x = a[1], y = a[2], z = a[3] } end,
        get_Rotation = function() local _, r = stand(j) return { x = r[1], y = r[2], z = r[3], w = r[4] } end,
        set_LocalPosition = function(_, v) j.moved = (j.moved or 0) + 1 assert(math.abs(v.x - j.m[0x20]) + math.abs(v.y - j.m[0x24]) + math.abs(v.z - j.m[0x28]) < 1e-6) end }
    return j
end
local function body(east)                       -- on its feet somewhere in the world, looking somewhere
    local b = {}
    b.root = joint("root", nil, { east, 0.3, -4 }, turn(0, 1, 0, 130))
    b.Hip = joint("Hip", b.root, { 0, 1.0, 0 }) b.Spine_2 = joint("Spine_2", b.Hip, { 0, 0.33, 0 }, turn(1, 0, 0, 9))
    for _, k in ipairs({ { "L", 1 }, { "R", -1 } }) do
        local n, d = k[1], k[2]
        b[n .. "_Shoulder"] = joint(n .. "_Shoulder", b.Spine_2, { 0.02 * d, 0.153, 0.01 }, turn(0, 0, 1, -90 * d))
        b[n .. "_UpperArm"] = joint(n .. "_UpperArm", b[n .. "_Shoulder"], { 0, 0.150, 0 })
        b[n .. "_Forearm"] = joint(n .. "_Forearm", b[n .. "_UpperArm"], { 0, 0.29, 0 }, turn(1, 0, 0, 6))
        b[n .. "_Hand"] = joint(n .. "_Hand", b[n .. "_Forearm"], { 0, 0.264, 0 })
    end
    return b
end
local function arc(a, b)
    local la, lb = away(a, { 0, 0, 0 }), away(b, { 0, 0, 0 })
    local c = { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
    local l = away(c, { 0, 0, 0 })
    if l < 1e-9 then return NONE end
    return turn(c[1] / l, c[2] / l, c[3] / l, math.deg(math.atan(l, a[1] * b[1] + a[2] * b[2] + a[3] * b[3])))
end
local function reach(b, side, to, q)            -- its hand goes to a place of the world, turned like that; the elbow points down and out
    local arm, fore, hand = b[side .. "_UpperArm"], b[side .. "_Forearm"], b[side .. "_Hand"]
    local s, _ = stand(arm)
    local _, up = stand(arm.up)
    local A, B, d = 0.29, 0.264, away(to, s)
    local r = math.max(0.05, math.min(A + B - 1e-4, d))
    local t = { (to[1] - s[1]) / d, (to[2] - s[2]) / d, (to[3] - s[3]) / d }
    local k = -t[2] local pole = { -t[1] * k, -1 - t[2] * k, -t[3] * k }
    local l = away(pole, { 0, 0, 0 })
    local on = (A * A - B * B + r * r) / (2 * r)
    local h = math.sqrt(math.max(0, A * A - on * on)) / l
    local e = { t[1] * on + pole[1] * h, t[2] * on + pole[2] * h, t[3] * on + pole[3] * h }
    local one = arc({ 0, 1, 0 }, e)
    local low = arc({ 0, 1, 0 }, { t[1] * r - e[1], t[2] * r - e[2], t[3] * r - e[3] })
    put(arm, mul(inv(up), one)) put(fore, mul(inv(one), low)) put(hand, mul(inv(low), q))
end
---- weapons: how far along the gun the left hand goes, and how far from there each motion leaves it
local GUNS = { [4000] = { kind = 0, along = 0.07, rest = { 0.30, -0.36, 0.1 }, aim = { 0.02, 0.02, 0 } }, [4100] = { kind = 1, along = 0.38, rest = { 0.12, -0.27, 0.03 }, aim = { 0, -0.02, 0 } },
    [4200] = { kind = 2, along = 0.24, rest = { 0.28, -0.33, 0 }, near = { 0.12, -0.27, 0 }, aim = { 0, 0, 0.03 } }, [4400] = { kind = 4, along = 0.40, rest = { 0.14, -0.29, 0.05 }, aim = { 0.02, -0.03, -0.17 } },
    [4500] = { kind = 5, along = 0.08, rest = { 0.30, -0.36, 0 }, aim = { 0.02, 0, 0 } }, [4600] = { kind = 8, along = 0.33, rest = { 0.05, -0.12, 0 }, aim = { 0, -0.05, 0 } }, [4900] = { kind = 9, along = 0.30, rest = { 0.04, -0.2, 0 }, aim = { 0, 0, 0.02 } },
    [5000] = { kind = 10, along = 0.05, rest = { 0.3, -0.3, 0 }, aim = { 0.3, -0.3, 0 } }, [5400] = { kind = 6, rest = { 0.2, -0.3, 0 }, aim = { 0.2, -0.3, 0 } } }
local function hash(name)                       -- the one of the game: murmur3 of the text, two bytes a letter
    local h, d, M = 0xFFFFFFFF, {}, 0xFFFFFFFF
    for i = 1, #name do d[i] = name:byte(i) end
    local function mix(k) k = k * 0xCC9E2D51 & M k = (k << 15 | k >> 17) & M return k * 0x1B873593 & M end
    for i = 1, #d - 1, 2 do h = h ~ mix(d[i] | d[i + 1] << 16) h = (h << 13 | h >> 19) & M h = h * 5 + 0xE6546B64 & M end
    if #d % 2 == 1 then h = h ~ mix(d[#d]) end
    h = h ~ #d * 2 h = h ~ h >> 16 h = h * 0x85EBCA6B & M h = h ~ h >> 13 h = h * 0xC2B2AE35 & M
    return h ~ h >> 16
end
local HASH = hash("_100")                       -- what the code of the game calls it
local STATE = { idle = 1 << 0 | 1 << 60, walk = 1 << 2, run = 1 << 4, aim = 1 << 8, still = 1 << 24, shoot = 1 << 8 | 1 << 10, pump = 1 << 8 | 1 << 62, reload = 1 << 12 | 1 << 0, change = 1 << 13, climb = 1 << 14, hurt = 1 << 11, crouch = 1 << 59 | 1 << 0, lamp = 1 << 56 | 1 << 0, none = 0 }
local function person(who, east)
    local p = { who = who, b = body(east), id = 4000, state = "idle", strength = 0, guns = {} }
    for id, g in pairs(GUNS) do
        local point = g.along and joint("point", p.b.R_Hand, { 0.01, 0.05, g.along }, turn(0, 0, 1, 80)) or nil
        p.guns[id] = obj("chainsaw.Arms")
        local go = obj("via.GameObject", { get_Transform = obj("via.Transform", { getJointByHash = function(_, h) assert(h == HASH, "the point of the gun the game uses") return point end }) })
        p.guns[id].m[0x10], p.guns[id].point = go.a, point
    end
    p.gear = obj("chainsaw.PlayerEquipment", { get_EquipWeaponID = function() return p.id end, getWeapon = function(_, id) return p.guns[id] end })
    p.head = obj("chainsaw.PlayerHeadUpdater", { get_Equipment = p.gear })
    p.go = obj("via.GameObject", { get_Transform = obj("via.Transform", { getJointByName = function(_, n) return p.b[n] end }) })
    p.fade = obj("chainsaw.RangeLerpFloat") p.fade.m[0x10] = who == 1 and 5.0 or 1.0
    p.unit = obj("chainsaw.IkArmFitUnit") p.unit.m[0x38], p.unit.m[0x20], p.unit.m[0x40] = p.fade.a, p.go.a, 1
    p.driver = obj("chainsaw.PlayerBodyWeaponArmFitDriver")
    p.driver.m[0x18], p.driver.m[0x58], p.driver.m[0xE8] = 0, p.b.L_Hand.a, p.unit.a
    -- the controller of the solvers: a dictionary, and in it who is asked before each of them works
    local ask, info, entries, dict = obj("System.Action"), obj("ControlInfo"), obj("Entry[]"), obj("Dictionary")
    ask.m[0x10], info.m[0x20], info.m[0x30] = 1, p.unit.a, who == 1 and ask.a or 0
    entries.m[0x1C], entries.m[0x20 + 24 + 8], entries.m[0x20 + 24 + 16] = 3, 4, info.a
    dict.f = { _entries = entries }
    local controller, other = obj("chainsaw.AnimationController"), obj("chainsaw.PlayerBodyWheelDriver")
    controller.f = { _ControlDict = dict }
    local list = obj("List", { get_Count = 2, get_Item = function(_, i) return i == 0 and other or p.driver end })
    p.c = obj("chainsaw.PlayerBaseContext", { get_HeadUpdater = p.head, get_BodyGameObject = p.go, get_BodyUpdater = obj("chainsaw.PlayerBodyUpdater", { get_AnimationController = controller, get_ManagedDrivers = list }) })
    p.driver.m[0x18] = p.c.a
    return p
end
---- the mod
local C = { n = 100 }
local cast = { at = function(o, i) local p = o and o:read_qword(i) or 0 return p ~= 0 and mem[p] or nil end }
local hooks = {}
local TDB = { ["chainsaw.PlayerBodyWeaponArmFitDriver"] = { get_method = function(_, n) return n end }, ["chainsaw.IkArmFitUnit"] = { get_method = function(_, n) return n end },
    ["chainsaw.ItemIDDefine"] = { get_method = function(_, n) assert(n == "getWeaponCategory(chainsaw.WeaponID)") return { call = function(_, _, id) return GUNS[id].kind end } end } }
local env = setmetatable({ C = C, cast = cast, min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, log = { info = function(s) logs[#logs + 1] = s end }, addr = function(o) return o and o.a or 0 end,
    try = function(n, f, ...) local ok, a, b = pcall(f, ...) if ok then return a, b end logs[#logs + 1] = "ERROR " .. n .. ": " .. tostring(a) end,
    hold = function(o) return o and o:add_ref() end, Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end },
    json = { load_file = function(n) return files[n] end, dump_file = function(n, t) local k = {} for a, b in pairs(t) do k[a] = b end files[n] = k end },
    sdk = { find_type_definition = function(n) return assert(TDB[n], n) end, to_managed_object = function(p) return mem[p] end, hook = function(m, before) hooks[m] = before end } }, { __index = _G })
local function start() logs = {} hooks = {} C.grip = nil assert(load(part("cast.fit = {", "-- Ada carries her hook gun"), "bones", "t", env))() assert(load(part("C.grip = {", "function cast.watch()"), "grip", "t", env))() end
---- a frame of the game
local one, two = person(1, 3), person(2, -7)
local BUSY = 1 << 11 | 1 << 12 | 1 << 13 | 1 << 14
local function raised(p) return STATE[p.state] & (1 << 8 | 1 << 24) ~= 0 end
local function motion(p)                        -- the right hand holds the gun, the left one is near it
    local g, up = GUNS[p.id], raised(p)
    local o, q = stand(p.b.Spine_2)
    local function from_chest(v) local w = spin(q, v) return { o[1] + w[1], o[2] + w[2], o[3] + w[3] } end
    local hand = up and { -0.08, 0.12, 0.05 } or { -0.14, -0.05 + 0.02 * math.sin(C.n / 15), 0.2 }      -- lowered it points to the left, across the body
    reach(p.b, "R", from_chest(hand), mul(q, mul(turn(0, 1, 0, up and 5 or 55), turn(1, 0, 0, up and 0 or 12))))
    if p.state == "reload" or p.state == "climb" then return reach(p.b, "L", from_chest({ 0.25, -0.25, 0.1 }), q) end
    if p.state == "run" and p.swings then return reach(p.b, "L", from_chest({ 0.3, -0.35, -0.1 }), q) end
    local rp, rq = stand(p.b.R_Hand)
    local d = up and g.aim or p.stock and g.near or g.rest
    local v = spin(rq, { d[1] + 0.01, d[2] + 0.05, d[3] + (g.along or 0) })
    reach(p.b, "L", { rp[1] + v[1], rp[2] + v[2], rp[3] + v[3] }, mul(rq, turn(0, 0, 1, 40)))
end
local function marks(p)                         -- what the motions ask for in this frame: seen on the console with a pistol
    local one_hand = not raised(p) and (GUNS[p.id].kind == 0 or GUNS[p.id].kind == 5 or p.id == 4200 and not p.stock)
    local busy = STATE[p.state] & BUSY ~= 0 or STATE[p.state] == 0 or p.free
    return not one_hand and not busy and 2 or 0, (one_hand or p.free) and 8 or 0
end
local function solver(p, told)                  -- of the game: it takes the hand where it was told, if somebody told it
    local u = p.unit
    local want = u.m[0x18] == 0 and u.m[0x1C] ~= 0 and 1 or 0
    local d = p.fade.m[0x10] / 60
    p.strength = p.strength + math.max(-d, math.min(d, want - p.strength))
    u.m[0x44] = p.strength
    local g = p.guns[p.id].point
    if told and p.strength > 0 and g and GUNS[p.id].kind ~= 10 then
        local h, r = stand(p.b.L_Hand) local t, tq = stand(g)
        local k = p.strength
        local s = h and (r[1] * tq[1] + r[2] * tq[2] + r[3] * tq[3] + r[4] * tq[4] < 0 and -1 or 1)
        local q = {} for i = 1, 4 do q[i] = r[i] * (1 - k) * s + tq[i] * k end
        reach(p.b, "L", { h[1] + (t[1] - h[1]) * k, h[2] + (t[2] - h[2]) * k, h[3] + (t[3] - h[3]) * k }, mul(q, NONE))
    end
    u.m[0x18], u.m[0x1C] = u.m[0x18] & ~8, u.m[0x1C] & ~2
end
local function bones(p) local t = {} for _, n in ipairs({ "L_Shoulder", "L_UpperArm", "L_Forearm", "L_Hand", "R_Shoulder", "R_UpperArm", "R_Forearm", "R_Hand" }) do for k = 0x20, 0x3C, 4 do t[#t + 1] = p.b[n].m[k] end end return t end
local function equal(a, b) for i = 1, #a do if math.abs(a[i] - b[i]) > 1e-6 then return false end end return true end
local function gap(p) local g = p.guns[p.id].point return g and away(stand(p.b.L_Hand), stand(g)) or nil end
local function frame(mod)
    C.n = C.n + 1
    if mod then C.grip.off() end
    for _, p in ipairs({ one, two }) do
        if p.left and mod then assert(equal(p.left, bones(p)), "the game finds the bones of player " .. p.who .. " as it left them") end
        motion(p)
        p.c.m[0x270] = STATE[p.state]
        local mark, free = marks(p)
        p.unit.m[0x18], p.unit.m[0x1C] = (p.unit.m[0x18] or 0) & ~8 | free, (p.unit.m[0x1C] or 0) | mark
        local told = p.who == 1 or p.driven     -- the part of the body that says where: with player 2 it is there, but nobody calls it
        if told and mod then hooks.onBeforeUpdateArmFit({ 0, p.driver.a, p.unit.a }) end
        if mod and p.solves and hooks.updateAnimation then hooks.updateAnimation({ 0, p.unit.a, 0 }) end
        if p.who == 1 or p.solves or p.driven then solver(p, told) else p.unit.m[0x18], p.unit.m[0x1C] = 0, 0 end
        p.raw, p.left = gap(p), bones(p)
    end
    if mod then C.grip.step() if C.grip.last then C.grip.last() end end
end
local function frames(n, mod) for _ = 1, n do frame(mod ~= false) end return gap(two), gap(one) end
local function both(id, state) one.id, two.id, one.state, two.state = id, id, state, state end
start() C.p1, C.p2, C.body1, C.body = one.c, two.c, one.go.a, two.go.a
---- the game alone, as in the pictures of the console
both(4100, "idle") local b, a = frames(40, false)
check(a < 0.002 and b > 0.25 and b < 0.35, string.format("the game alone, shotgun lowered: the hand of player 1 is on it, the one of player 2 is %.0f cm away", b * 100))
both(4400, "aim") b, a = frames(40, false)
check(a < 0.002 and b > 0.15, string.format("the game alone, rifle raised: the one of player 2 is next to the trigger, %.0f cm away", b * 100))
both(4000, "idle") b, a = frames(60, false) check(b > 0.4 and a > 0.4, "the game alone: a lowered pistol is held in one hand by both players")
---- with the mod
local NAMES = { [1] = "a shotgun", [2] = "a submachine gun with its stock", [4] = "a rifle", [8] = "a bolt thrower", [9] = "a rocket launcher" }
for _, solves in ipairs({ false, true }) do     -- the solver of player 2 may work or not: what the motions ask for is seen in one case and not in the other
    two.solves = solves
    for _, id in ipairs({ 4100, 4400, 4200, 4600, 4900 }) do
        two.stock, one.stock = true, true
        for _, state in ipairs({ "idle", "walk", "run", "crouch", "aim", "still", "shoot" }) do
            if solves or id ~= 4200 or state == "aim" or state == "still" or state == "shoot" then
                both(id, state) local d, e = frames(40)
                local _, q = stand(two.b.L_Hand) local _, w = stand(two.guns[id].point)
                if not (d < 0.002 and e < 0.002) then check(false, string.format("%s, %s: %.1f cm away", NAMES[GUNS[id].kind], state, d * 100)) end
                if not alike(q, w) then check(false, NAMES[GUNS[id].kind] .. ", " .. state .. ": it is turned another way") end
                local a1, a2, f1, f2 = stand(two.b.L_UpperArm), stand(two.b.L_Forearm), stand(two.b.L_Forearm), stand(two.b.L_Hand)
                if math.abs(away(a1, a2) - 0.29) > 1e-5 or math.abs(away(f1, f2) - 0.264) > 1e-5 then check(false, "the arm has another length") end
                local elbow, line = stand(two.b.L_Forearm), nil
                line = { (a1[1] + f2[1]) / 2, (a1[2] + f2[2]) / 2, (a1[3] + f2[3]) / 2 }
                if elbow[2] > line[2] + 0.03 then check(false, string.format("%s, %s: its elbow points up", NAMES[GUNS[id].kind], state)) end
            end
        end
        check(true, NAMES[GUNS[id].kind] .. ": the left hand is on it, lowered, walking, running, crouching, raised and shooting" .. (solves and ", as the motions ask" or ""))
    end
end
check(files["re4coop_grip.json"].fine == true and files["re4coop_grip.json"].trying == nil, "once it has worked it is remembered")
---- a hand with something else to do
for _, solves in ipairs({ false, true }) do
    two.solves = solves
    for _, s in ipairs({ "reload", "change", "climb", "hurt", "none" }) do
        both(4400, "idle") frames(40) two.state = s one.state = s frames(20)
        if gap(two) ~= two.raw then check(false, s .. ": the hand is not free") end
    end
    check(true, "reloading, changing weapon, climbing, hurt: that hand is free")
    both(4100, "aim") frames(40) two.state, one.state = "pump", "pump" frames(20) check(gap(two) == two.raw, "and to work the pump of a shotgun")
    both(4400, "aim") frames(40) two.state = "pump" frames(20) check(two.raw > 0.1 and gap(two) < 0.002, "the bolt of a rifle is for the other hand: this one stays")
    two.state, two.swings = "run", true frames(40) check(gap(two) == two.raw or solves, "running, an arm that swings far from the gun is left alone") two.swings = nil
end
both(4100, "idle") frames(40) two.free = true b = frames(40) check(b > 0.25 and b == two.raw, "when the motion asks for that hand it is free too") two.free = nil frames(20)
---- small ones, a knife, something without that point, and player 1
for _, solves in ipairs({ false, true }) do
    two.solves = solves
    for _, id in ipairs({ 4000, 4500, 5000, 5400 }) do
        both(id, "idle") frames(30) local put0 = C.grip.put frames(30) two.state = "aim" frames(30)
        if C.grip.put ~= put0 then check(false, id .. " is held as before") end
    end
    check(true, "pistols, magnums, a knife and grenades: exactly as before")
    two.stock, one.stock = nil, nil both(4200, "idle") frames(30) local put0 = C.grip.put frames(30)
    check(C.grip.put == put0 and two.raw > 0.4, "a submachine gun without its stock is carried in one hand, as player 1 does") both(4200, "aim") b, a = frames(30) check(b < 0.002 and a < 0.002, "and raised with both")
end
check(one.b.L_Hand.moved == nil and one.unit.wrote == nil and one.fade.wrote == nil and two.unit.wrote == nil, "nothing of player 1 is ever touched, and nothing of the solvers of the game")
---- never a jump
two.solves = false
local most, last, where = 0, nil, nil
for _, s in ipairs({ "idle", "aim", "idle", "reload", "idle", "aim", "pump", "aim", "climb", "idle", "lamp", "idle" }) do
    two.id, two.state = 4400, s
    for k = 1, 40 do frame(true) local h = stand(two.b.L_Hand) if last and k > 1 and away(h, last) > most then most, where = away(h, last), s end last = h end
    if s == "lamp" then check(gap(two) > 0.15, "with the lamp in that hand it is left alone") end
end
check(most < 0.075, string.format("between one thing and another the hand travels: %.1f cm in a frame at most (%s)", most * 100, tostring(where)))
check(two.b.L_Hand.moved > 100, "the game is told that the arm moved")
---- if the game ever does it itself for player 2, there is nothing left to do
two.driven, two.solves = true, true both(4400, "idle") b = frames(60) check(b < 0.002 and two.raw < 0.002, "if the game does it itself both agree") two.driven, two.solves = nil, false frames(60)
---- another body: other bones
local old, body0 = two.b, C.body
local fresh = person(2, -7) two.b, two.guns, two.go = fresh.b, fresh.guns, fresh.go two.left, two.state = nil, "idle" two.c.does.get_BodyGameObject = fresh.go C.grip.off() for _, j in pairs(old) do j.gone = true j.m[0x10] = 0 end
for _, j in pairs(old) do j.gone = nil end C.body = fresh.go.a C.n = C.n + 60 b = frames(60) check(b < 0.002, "its body changes: the new arm is used")
---- the report
local text = table.concat(logs, "\n")
check(not text:find("ERROR", 1, true), "nothing went wrong: " .. (text:match("ERROR[^\n]*") or ""))
for _, s in ipairs({ "idle", "aim" }) do both(4100, s) frames(160) end text = table.concat(logs, "\n")
check(text:find("left hand of player 2, weapon 4100 lowered: the motion leaves it [23]%d%.%d cm from the gun, [23]%d%.%d at most, and it ends at %d+%.%d; its motions asked for it in %d+ of %d+ frames, left out by 0; put there by the mod in 1[45]%d") ~= nil
    and text:find("left hand of player 1, weapon 4100 lowered: .- asked for it in 150 of 150 frames") ~= nil, "the report compares both players: " .. tostring(text:match("left hand of player 2, weapon 4100 lowered[^\n]*")))
C.grip.known() C.grip.known() text = table.concat(logs, "\n")
local _, times = text:gsub("arms of player 2", "")
check(text:find("arms of player 1: driver there (its player right, its hand right, its solver right), 1 solvers, the one of the arms there, ready 1, skip 0, active 0, asked by 1", 1, true) ~= nil, "it says what the game has for the arms of player 1")
check(text:find("arms of player 2: driver there (its player right, its hand right, its solver right), 1 solvers, the one of the arms there, ready 1, skip 0, active 0, asked by 0", 1, true) ~= nil and times == 1, "and of player 2, once: " .. tostring(text:match("arms of player 2[^\n]*")))
check(C.grip.report():find("put on the gun by the mod in %d+ frames; the game did it itself in 60; now raised, weapon 4100, held") ~= nil, C.grip.report())
for i = 1, #logs do if #logs[i] > 480 then check(false, "a line of the report is too long: " .. logs[i]) end end
---- player 2 leaves, and the game closing in the middle
C.grip.leave() C.p2 = nil hooks.onBeforeUpdateArmFit({ 0, two.driver.a, two.unit.a }) hooks.updateAnimation({ 0, two.unit.a, 0 }) C.grip.step() C.grip.last() C.grip.off() check(true, "without player 2 nothing is done")
C.p2, two.left = two.c, nil files["re4coop_grip.json"] = { version = 2, trying = "hand" } start() both(4100, "idle") b = frames(60)
check(logs[1]:sub(1, 1) == "@" and b > 0.25 and files["re4coop_grip.json"].trying == nil, "if the game closed just after trying it, it is left out once and said") C.grip.off() start() b = frames(60) check(b < 0.002, "and it is back the next time")
print(string.format("RESULT: the left hand is on every gun it has to be on (%d checks)", n_ok))
