-- The bones of a look: player 2 is drawn with the length of arms and legs of the character it looks like, and the game
-- never gets to see it. On its own, with two made-up skeletons.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, logs, dirty = {}, 0x1000, {}, 0
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword = O.read_qword
function O:read_float(i) assert(not self.gone and not (self.blind and i >= 0x30), "it is not there any more") return self.m[i] or 0 end
function O:write_float(i, v) assert(type(v) == "number" and v == v) self.m[i] = string.unpack("f", string.pack("f", v)) self.writes = (self.writes or 0) + 1 end
function O:add_ref() self.held = true return self end
function O:get_field(n) return self.f[n] end
function O:call(n, ...)
    local f = self.does[n:match("^%.?[%w_]+")]
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f or nil
end
local function spin(q, v) local x, y, z = v[1], v[2], v[3] local a, b, c = 2 * (q[2] * z - q[3] * y), 2 * (q[3] * x - q[1] * z), 2 * (q[1] * y - q[2] * x)
    return { x + q[4] * a + q[2] * c - q[3] * b, y + q[4] * b + q[3] * a - q[1] * c, z + q[4] * c + q[1] * b - q[2] * a } end
local function mul(a, b) return { a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2], a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1], a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4], a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3] } end
local function turn(x, y, z, deg) local s = math.sin(math.rad(deg) / 2) return { x * s, y * s, z * s, math.cos(math.rad(deg) / 2) } end
local NONE = { 0, 0, 0, 1 }
local function hash(n) local h = 5381 for i = 1, #n do h = (h * 33 + n:byte(i)) & 0xFFFFFFFF end return h end
-- bones: { name, name of the one above, place, turn }
local function skeleton(bones, up)
    local array, joints = obj("array"), {}
    local tf = obj("via.Transform")
    tf.does = { getJointByHash = function(_, h) for _, j in ipairs(joints) do if hash(j.name) == h then return j end end end, get_SameJointsConstraint = up ~= nil }
    for i, b in ipairs(bones) do
        local j = obj("via.Joint")
        j.name, j.base, j.turn, j.tf = b[1], b[3], b[4] or NONE, tf
        for k = 1, 3 do j:write_float(0x1C + k * 4, b[3][k]) end
        for k = 1, 4 do j:write_float(0x2C + k * 4, j.turn[k]) end
        for _, o in ipairs(joints) do if o.name == b[2] then j.up = o end end
        j.does = { get_Name = b[1], get_NameHash = hash(b[1]), get_Parent = function() return j.up end, get_Owner = tf, get_BaseLocalPosition = { x = b[3][1], y = b[3][2], z = b[3][3] },
            get_BaseLocalRotation = { x = j.turn[1], y = j.turn[2], z = j.turn[3], w = j.turn[4] }, get_ConstraintJoint = function() return j.same end,
            set_LocalPosition = function(_, v) dirty = dirty + 1 j:write_float(0x20, v.x) j:write_float(0x24, v.y) j:write_float(0x28, v.z) end }
        j.m[0x50] = 0xFFFFFFFF
        for k, o in ipairs(up and up.joints or {}) do if o.name == b[1] then j.m[0x50], j.same = k - 1, o end end
        joints[i], array.m[0x20 + (i - 1) * 8] = j, j.a
    end
    array.m[0x1C], tf.m[0xD0], tf.joints = #bones, array.a, joints
    return tf
end
local function stand(j)                         -- where it is in the world, with the turns and the places it has now
    local p, r = { j.m[0x20], j.m[0x24], j.m[0x28] }, { j.m[0x30], j.m[0x34], j.m[0x38], j.m[0x3C] }
    if not j.up then return p, r end
    local a, q = stand(j.up)
    local v = spin(q, p)
    return { a[1] + v[1], a[2] + v[2], a[3] + v[3] }, mul(q, r)
end
local function drawn(j) local p = {} local t = j while t do p[#p + 1] = t t = t.up end          -- the same with the places it was drawn with
    local a, q = { 0, 0, 0 }, NONE for i = #p, 1, -1 do local v = spin(q, p[i].base) a = { a[1] + v[1], a[2] + v[2], a[3] + v[3] } q = mul(q, p[i].turn) end return a end
local function bone(tf, n) for _, j in ipairs(tf.joints) do if j.name == n then return j end end end
local function same(a, b, e) return math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) + math.abs(a[3] - b[3]) < (e or 1e-5) end
local DOWN = turn(1, 0, 0, 180)
local function person(k, extra)                 -- k: how long everything is
    local t = { { "root", nil, { 0, 0, 0 } }, { "COG", "root", { 0, 1.0 * k, 0.01 }, turn(0, 1, 0, 5) }, { "Hip", "COG", { 0, 0, 0 } }, { "Spine", "Hip", { 0, 0.3 * k, -0.02 }, turn(1, 0, 0, 8) },
        { "Neck", "Spine", { 0, 0.26 * k, 0 }, turn(1, 0, 0, -12) }, { "Head", "Neck", { 0, 0.12 * k, 0.01 } }, { "L_Thigh", "Hip", { 0.1 * k, -0.06 * k, 0 }, DOWN }, { "L_Shin", "L_Thigh", { 0, 0.45 * k * k, 0 }, turn(1, 0, 0, 6) },
        { "L_Foot", "L_Shin", { 0, 0.42 * k * k, 0 } }, { "L_Arm", "Spine", { 0.18 * k * k, 0.2 * k, 0 }, turn(0, 0, 1, -50) }, { "L_Hand", "L_Arm", { 0.5 * k * k, 0, 0.01 } } }
    for _, b in ipairs(extra or {}) do t[#t + 1] = b end
    return t
end
local C = { n = 100 }
local cast = { at = function(o, i) local p = o and o:read_qword(i) or 0 return p ~= 0 and mem[p] or nil end }
local env = setmetatable({ C = C, cast = cast, min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, log = { info = function(s) logs[#logs + 1] = s end }, addr = function(o) return o and o.a or 0 end,
    try = function(n, f, ...) local ok, a, b = pcall(f, ...) if ok then return a, b end logs[#logs + 1] = "ERROR " .. n .. ": " .. tostring(a) end,
    hold = function(o) return o and o:add_ref() end, Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end } }, { __index = _G })
assert(load(part("cast.fit = {", "-- Ada carries her hook gun"), "bones", "t", env))()
local fit = cast.fit
local function player(tf) return obj("context", { get_BodyGameObject = function(o) return o.go end }), tf end
local function piece(name, tf) return obj("via.render.Mesh", { get_GameObject = obj("via.GameObject", { get_Name = name, get_Transform = tf }) }) end
local function meshes(...)                      -- the dictionary of the game: holes and all
    local e, l = obj("entries"), { ... }
    e.m[0x1C] = #l + 2
    for i, m in ipairs(l) do e.m[0x20 + i * 24 + 16] = m.a end
    local d = obj("list") d.f = { _entries = e } return d
end
local function join(c, tf, list) c.does = { get_BodyGameObject = obj("via.GameObject", { get_Transform = tf }), get_CostumeMeshList = list or false } return c end
local WEAPON = { { "L_Wep", "L_Hand", { 0.05, 0.01, 0 } } }
local one = skeleton(person(1, WEAPON))
local body = skeleton(person(1, WEAPON))
local look = skeleton(person(0.88, { { "Skirt", "Hip", { 0, -0.1, 0 } } }), body)
local hair = skeleton({ { "Head", nil, { 0, 0, 0 } }, { "Lock", "Head", { 0, 0.1, 0 } } })       -- hangs from the head by itself, with bones of its own
C.p1, C.p2 = join(obj("context"), one, nil), join(obj("context"), body, meshes(piece("hair", hair), piece("body of Ashley", look)))
---- nothing to do
fit.step() fit.off() check(#logs == 0 and fit.tall == 1, "without a look nothing is touched")
---- her bones
fit.start("Ashley")
check(fit.now ~= nil and #fit.now == 9 and fit.now[1].j.held and fit.now.body.held, "the bones that change are known: " .. tostring(fit.now and #fit.now) .. "; " .. tostring(logs[1]))
check(logs[1]:find("hair 1 of 2 by name, body of Ashley 11 of 12", 1, true) and logs[1]:find("0 of their own", 1, true) and logs[1]:find("its hip at 0.88 of 1.00", 1, true), "and told in the report")
check(math.abs(fit.now.s - 0.88) < 1e-6 and math.abs(fit.tall - 0.88) < 0.01, string.format("she is shorter: %.3f, her head %.3f", fit.now.s, fit.tall))
check(logs[2]:find("L_Hand 50.0 to 38.7", 1, true) ~= nil, "the longest differences first: " .. logs[2])
fit.step()
for _, n in ipairs({ "COG", "Spine", "Neck", "Head", "L_Thigh", "L_Shin", "L_Foot", "L_Arm", "L_Hand" }) do
    local p = stand(bone(body, n))
    if not same(p, drawn(bone(look, n))) then check(false, n .. string.format(" is at %.3f %.3f %.3f", table.unpack(p))) end
end
check(true, "standing, each bone is where she was drawn with it")
check(same({ bone(body, "L_Wep").m[0x20], bone(body, "L_Wep").m[0x24], bone(body, "L_Wep").m[0x28] }, WEAPON[1][3]), "what is not hers stays in its hand as it was") check(dirty == 1, "the game is told that they moved")
local writes = bone(body, "COG").writes fit.step() check(bone(body, "COG").writes == writes, "never twice in a frame")
fit.off()
for i, b in ipairs(person(1, WEAPON)) do local j = body.joints[i] if not same({ j.m[0x20], j.m[0x24], j.m[0x28] }, b[3], 1e-6) then check(false, b[1] .. " did not go back") end end
check(true, "before the next frame everything is as the game left it") fit.off() check(fit.now.on == nil, "once")
---- with a motion: it crouches and moves an arm
local cog, arm = bone(body, "COG"), bone(body, "L_Arm")
for _ = 1, 95 do
    C.n = C.n + 1
    cog:write_float(0x20, 0.1) cog:write_float(0x24, 0.6) arm:write_float(0x20, 0.2)
    fit.step()
    if _ == 20 then
        check(math.abs(cog.m[0x24] - (0.88 - 0.4 * 0.88)) < 1e-5 and math.abs(cog.m[0x20] - 0.1 * 0.88) < 1e-5, "crouching: as much as her legs allow")
        check(math.abs(arm.m[0x20] - (0.18 * 0.88 * 0.88 + 0.02 * 0.88)) < 1e-5, "and what the motion adds to a bone is kept")
    end
    if _ > 60 then bone(body, "L_Shin"):write_float(0x24, 0.7) end       -- something else moves one later
    fit.off()
end
check(logs[3] and logs[3]:find("2 moved by the motions, 1 moved again after us L_Shin", 1, true) ~= nil, "told once: " .. tostring(logs[3])) check(#logs == 3, "and nothing else")
---- the body changes its bones
local other = skeleton(person(1)) body.m[0xD0] = other.m[0xD0] body.joints = other.joints for _, j in ipairs(other.joints) do j.does.get_Owner = body end
for i, j in ipairs(look.joints) do j.same = other.joints[i] end
fit.step() check(#logs >= 5 and logs[4]:find("they are others now", 1, true) and fit.now ~= nil and fit.now[1].j ~= cog, "with other bones it starts again: " .. logs[4])
fit.step() check(same(stand(bone(other, "Head") or body.joints[6]), drawn(bone(look, "Head"))), "and goes on") fit.off()
---- one is lost in the middle
local broken = fit.now[4].j broken.gone = true
check(not pcall(fit.step), "an error stops it") broken.gone = nil fit.step() check(fit.now ~= nil and fit.now.bad == nil and fit.times == 3, "and it starts again in the next frame")
fit.stop() check(fit.now == nil and fit.tall == 1 and fit.want == nil, "it leaves")
---- the body has her bones already, but the motions are of player 1
logs = {}
local hers = skeleton(person(0.88)) local dress = skeleton(person(0.88), hers) fit.times = 0
C.p2 = join(obj("context"), hers, meshes(piece("dress", dress)))
for i, b in ipairs(person(1)) do if b[1] ~= "L_Hand" then for k = 1, 3 do hers.joints[i]:write_float(0x1C + k * 4, b[3][k]) end end end
fit.start("Ashley") fit.step()
check(logs[1]:find("9 of their own", 1, true) and same(stand(bone(hers, "Head")), drawn(bone(dress, "Head"))) and same(stand(bone(hers, "L_Hand")), drawn(bone(dress, "L_Hand"))), "also when only the motions are of player 1")
fit.off()
---- the same bones: nothing to do
logs = {} C.p2 = join(obj("context"), body, meshes(piece("coat", skeleton(person(1), body)))) fit.times = 0 fit.start("Luis")
check(fit.now == nil and fit.want == nil and #logs == 1 and logs[1]:find(" 0 to move", 1, true), "with the same length nothing is moved")
---- they come later
logs = {} C.p2 = join(obj("context"), body, nil) fit.start("Ada") check(fit.now == nil and fit.want == "Ada", "while there is nothing to look at it waits") C.p2.does.get_CostumeMeshList = meshes(piece("body", look))
fit.step() check(#logs == 1, "without asking all the time") C.n = C.n + 121 fit.step() check(fit.now ~= nil and #logs == 3, "and finds them later")
fit.off() fit.stop()
---- with a weapon in the hands: the lengths in the report of a console
local WIDE = turn(0, 0, 1, 90)
local function armed(shoulder, arm, fore, hand, palm, neck)
    local t = { { "root", nil, { 0, 0, 0 } }, { "Hip", "root", { 0, 1.0, 0 } }, { "Spine_0", "Hip", { 0, 0.05, 0 } }, { "Spine_1", "Spine_0", { 0, 0.14, 0 } }, { "Spine_2", "Spine_1", { 0, 0.14, 0 } },
        { "Neck_0", "Spine_2", { 0, neck, 0 } }, { "Head", "Neck_0", { 0, 0.1, 0 } } }
    for _, k in ipairs({ { "L", 1 }, { "R", -1 } }) do                      -- arms along their own y, open to the sides
        local n, d = k[1], k[2]
        for _, b in ipairs({ { "_Shoulder", "Spine_2", { 0.02 * d, shoulder, 0.01 }, turn(0, 0, 1, -90 * d) }, { "_UpperArm", "_Shoulder", { 0, arm, 0 } }, { "_Forearm", "_UpperArm", { 0, fore, 0 }, turn(1, 0, 0, 6) },
            { "_Hand", "_Forearm", { 0, hand, 0 } }, { "_Wep", "_Hand", { 0, palm, 0 } }, { "_IndexF1", "_Hand", { 0.02, 0.09, 0 } } }) do
            t[#t + 1] = { n .. b[1], b[2] == "Spine_2" and b[2] or n .. b[2], b[3], b[4] }
        end
    end
    return t
end
local LEON, HERS = { 0.153, 0.150, 0.29, 0.264, 0, 0.2 }, { 0.139, 0.109, 0.28, 0.221, 0.085, 0.17 }
local gunner = skeleton(armed(table.unpack(LEON))) local ada = skeleton(armed(table.unpack(HERS)), gunner)
C.p1, C.p2 = join(obj("context"), skeleton(armed(table.unpack(LEON))), nil), join(obj("context"), gunner, meshes(piece("body of Ada", ada)))
local function tell(j, q) local l = math.sqrt(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2) for k = 1, 4 do j:write_float(0x2C + k * 4, q[k] / l) end end
local function arc(a, b)                        -- turning until one direction is the other
    local la, lb = math.sqrt(a[1] ^ 2 + a[2] ^ 2 + a[3] ^ 2), math.sqrt(b[1] ^ 2 + b[2] ^ 2 + b[3] ^ 2)
    local c = { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
    local l = math.sqrt(c[1] ^ 2 + c[2] ^ 2 + c[3] ^ 2)
    if l < 1e-9 then return NONE end
    return turn(c[1] / l, c[2] / l, c[3] / l, math.deg(math.atan(l, a[1] * b[1] + a[2] * b[2] + a[3] * b[3])))
end
local function reach(side, to)                  -- the motion: its hand goes there, from the chest
    local hand = bone(gunner, side .. "_Hand")
    tell(bone(gunner, side .. "_Forearm"), mul(turn(1, 0, 0, 40), turn(0, 0, 1, side == "L" and 30 or -30)))
    for _ = 1, 300 do
        for _, n in ipairs({ "_Forearm", "_UpperArm" }) do
            local j = bone(gunner, side .. n)
            local h, a, q = stand(hand), stand(j)
            local _, up = stand(j.up)
            local w = mul(arc({ h[1] - a[1], h[2] - a[2], h[3] - a[3] }, { to[1] - a[1], to[2] - a[2], to[3] - a[3] }), q)
            tell(j, mul({ -up[1], -up[2], -up[3], up[4] }, w))
        end
    end
    return stand(hand)
end
local function away(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) end
local function gap(tf) local l, q = stand(bone(tf, "L_Hand")) local r, p = stand(bone(tf, "R_Hand")) return { l[1] - r[1], l[2] - r[2], l[3] - r[3] }, mul({ -p[1], -p[2], -p[3], p[4] }, q) end
local function wrist(n, x, y, z, deg) local j = bone(gunner, n) tell(j, turn(x, y, z, deg)) end
local function grip(n) return bone(gunner, n .. "_Wep") end
local function palm(n, x, y, z) local j = grip(n) j:write_float(0x20, x) j:write_float(0x24, y) j:write_float(0x28, z) end
local function all() local t = {} for i, j in ipairs(gunner.joints) do for k = 0x20, 0x3C, 4 do t[#t + 1] = j.m[k] end end return t end
local function equal(a, b) for i = 1, #a do if math.abs(a[i] - b[i]) > 1e-6 then return false end end return true end
logs, fit.times = {}, 0
palm("R", 0.004, 0.085, 0.01) palm("L", 0.004, 0.085, -0.01)               -- where the motions of player 1 put a weapon
fit.start("Ada")
check(logs[2]:find("L_Hand 26.4 to 22.1", 1, true) and logs[2]:find("its left hand goes with the right one", 1, true), "her arms are known: " .. logs[2])
check(not logs[2]:find("_Wep", 1, true), "the bones that hold a weapon are nobody's own: the motion says where they go")
for _, p in ipairs({ { "a pistol", { -0.03, 1.55, 0.42 }, { 0.07, -0.03, 0.01 } }, { "a shotgun", { -0.1, 1.42, 0.2 }, { 0.1, 0, 0.3 }, true }, { "close to the chest", { -0.08, 1.45, 0.24 }, { 0.09, 0.05, 0.05 } }, { "a long rifle", { -0.1, 1.44, 0.24 }, { 0.1, 0, 0.285 }, true } }) do
    local to = p[2]
    local r = reach("R", to) local l = reach("L", { to[1] + p[3][1], to[2] + p[3][2], to[3] + p[3][3] })
    wrist("R_Hand", 0, 1, 0, 25) wrist("L_Hand", 1, 0, 0, -30)
    check(away(r, to) < 0.002 and away(l, { to[1] + p[3][1], to[2] + p[3][2], to[3] + p[3][3] }) < 0.002, string.format("%s: the hands of player 1 are there (%.3f)", p[1], away(r, to)))
    local want, turned = gap(gunner) local before = all()
    fit.step()
    local got, now = gap(gunner)
    check(away(got, want) < 0.0015, string.format("%s: the left hand holds it where the motion says, %.1f mm away", p[1], 1000 * away(got, want)))
    check(math.abs(math.abs(turned[1] * now[1] + turned[2] * now[2] + turned[3] * now[3] + turned[4] * now[4]) - 1) < 1e-5, p[1] .. ": and turned like that")
    local hand, wq = stand(bone(gunner, "R_Hand")) local wep = stand(grip("R"))
    local v = spin({ -wq[1], -wq[2], -wq[3], wq[4] }, { wep[1] - hand[1], wep[2] - hand[2], wep[3] - hand[3] })
    check(same(v, { 0.004, 0.085, 0.01 }), string.format("%s: the weapon is in the palm, %.1f cm from the wrist", p[1], 100 * away(wep, hand)))
    for _, x in ipairs({ { "L_UpperArm", "L_Forearm", 0.28 }, { "L_Forearm", "L_Hand", 0.221 }, { "R_Forearm", "R_Hand", 0.221 }, { "Spine_2", "L_Shoulder", away({ 0.02, 0.139, 0.01 }, { 0, 0, 0 }) } }) do
        if math.abs(away(stand(bone(gunner, x[1])), stand(bone(gunner, x[2]))) - x[3]) > 1e-5 then check(false, x[2] .. " has another length") end
    end
    check(true, p[1] .. ": each arm with its own length")
    local pulled = fit.now.pulled
    check(p[4] and pulled > 0.003 and pulled < 0.06 or not p[4] and pulled == 0, string.format("%s: %.1f cm closer to the body, so that her arm reaches", p[1], pulled * 100))
    fit.off() check(equal(all(), before), p[1] .. ": and all goes back as the game left it")
end
---- hands that have nothing to do with each other
wrist("L_Shoulder", 0, 0, 1, -90) wrist("R_Shoulder", 0, 0, 1, 90) for _, n in ipairs({ "L_UpperArm", "R_UpperArm", "L_Forearm", "R_Forearm" }) do wrist(n, 1, 0, 0, 5) end
local turns = {} for _, n in ipairs({ "L_UpperArm", "L_Forearm", "L_Hand" }) do turns[n] = bone(gunner, n).m[0x30] end
fit.step() for n, v in pairs(turns) do if bone(gunner, n).m[0x30] ~= v then check(false, n .. " was turned with the arms open") end end check(fit.now.moved == 0 and fit.now.apart > 0.85, "with the arms open each one goes its own way") fit.off()
---- between one thing and the other, never a jump
local last, most, first, before = nil, 0, nil, nil
for k = 0, 120 do
    local to = { -0.05 - k * 0.004, 1.4, 0.35 - k * 0.001 }
    reach("R", to) reach("L", { 0.1 + k * 0.002, 1.35, 0.35 })
    fit.step()
    local now = stand(bone(gunner, "L_Hand"))
    if last then most = math.max(most, away(now, last)) end
    last, first = now, first or fit.now.moved
    fit.off()
end
check(most < 0.006 and first > 0.012 and fit.now.moved < 0.001, string.format("opening the arms it lets go little by little: at most %.1f mm in a frame, from %.1f mm to %.1f", 1000 * most, 1000 * first, 1000 * fit.now.moved))
---- an arm that would not reach, a straight one, and an error
reach("R", { -0.5, 1.5, 0.3 }) reach("L", { -0.02, 1.5, 0.45 }) fit.step() check(fit.now ~= nil and fit.now.arms ~= nil, "a place too far away is only pointed at") fit.off()
reach("R", { -0.03, 1.55, 0.42 }) reach("L", { 0.04, 1.52, 0.43 }) before = all()
bone(gunner, "L_Hand").blind = true logs = {} fit.step() fit.off() bone(gunner, "L_Hand").blind = nil
check(#logs == 1 and logs[1]:find("ERROR arms of the look", 1, true) and fit.now ~= nil and fit.now.arms == nil and equal(all(), before), "an error with the arms takes only that away: " .. tostring(logs[1]))
fit.step() check(math.abs(away(stand(bone(gunner, "L_Forearm")), stand(bone(gunner, "L_Hand"))) - 0.221) < 1e-5 and #logs == 1, "and her bones go on") fit.off() check(equal(all(), before), "as before")
fit.stop()
print("RESULT: each look has its own bones, and the game never sees them")
