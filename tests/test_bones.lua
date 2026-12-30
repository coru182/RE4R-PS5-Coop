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
function O:read_float(i) assert(not self.gone, "it is not there any more") return self.m[i] or 0 end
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
local function stand(j)                         -- where it is in the world, with the turns it was drawn with and the places it has now
    local p = { j.m[0x20], j.m[0x24], j.m[0x28] }
    if not j.up then return p, j.turn end
    local a, q = stand(j.up)
    local v = spin(q, p)
    return { a[1] + v[1], a[2] + v[2], a[3] + v[3] }, mul(q, j.turn)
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
    hold = function(o) return o and o:add_ref() end, Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end } }, { __index = _G })
assert(load(part("cast.fit = {", "function cast.watch()"), "bones", "t", env))()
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
print("RESULT: each look has its own bones, and the game never sees them")
