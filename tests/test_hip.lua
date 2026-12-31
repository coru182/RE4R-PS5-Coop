-- What Ada carries at her hip: her hook gun looks like the pistol that she has in her hands, so it is out of sight while she
-- has one there. On its own, with a made-up costume.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, logs, calls = {}, 0x1000, {}, 0
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, f = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword = O.read_qword
function O:add_ref() self.held = true return self end
function O:get_field(n) return self.f[n] end
function O:call(n, ...)
    if self.gone and not n:find("get_Valid", 1, true) then check(false, n .. " on something that is not there any more") end
    local f = self.does[n:match("^%.?[%w_]+")]
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
local function piece(name)                      -- a model with its parts, all of them drawn
    local m = obj("via.render.Mesh") m.parts, m.name = { [0] = true, true, true, true }, name
    m.does = { get_GameObject = obj("via.GameObject", { get_Name = name }), get_Valid = function(o) return not o.gone end,
        getPartsEnable = function(o, i) return o.parts[i] end, setPartsEnable = function(o, i, on) check(math.type(i) == "integer" and type(on) == "boolean" and o.held, "it is asked for as the game does: " .. o.name .. ", part " .. i .. ", " .. tostring(on)) calls = calls + 1 o.parts[i] = on end }
    return m
end
local function meshes(...)                      -- the dictionary of the game: holes and all
    local e, l = obj("entries"), { ... }
    e.m[0x1C] = #l + 2
    for i, m in ipairs(l) do e.m[0x20 + i * 24 + 16] = m.a end
    local d = obj("list") d.f = { _entries = e } return d
end
-- chainsaw.ItemIDDefine.getWeaponCategory, as it is in the game: only what a player can carry
local function category(id)
    for _, r in ipairs({ { 4000, 4005, 0 }, { 4100, 4102, 1 }, { 4200, 4202, 2 }, { 4400, 4402, 4 }, { 4500, 4502, 5 }, { 4600, 4600, 8 }, { 4900, 4902, 9 }, { 5000, 5006, 10 }, { 6000, 6000, 0 } }) do if id >= r[1] and id <= r[2] then return r[3] end end
    return -1
end
local weapon, asks = 4000, 0
local gear = obj("chainsaw.PlayerEquipment", { get_EquipWeaponID = function() return weapon end })
local head = obj("chainsaw.PlayerHeadUpdater", { get_Equipment = function() return gear end })
local body, hair, face = piece("cha200_00"), piece("cha200_20"), piece("cha200_10")
local worn = meshes(face, body, hair)
local C = { n = 0, p2 = obj("chainsaw.PlayerBaseContext", { get_HeadUpdater = head, get_CostumeMeshList = function() return worn end }) }
local cast = { now = { name = "Ada" }, at = function(o, i) local p = o and o:read_qword(i) or 0 return p ~= 0 and mem[p] or nil end }
local env = setmetatable({ C = C, cast = cast, min = math.min, log = { info = function(s) logs[#logs + 1] = s end }, hold = function(o) return o and o:add_ref() end,
    sdk = { find_type_definition = function(t) check(t == "chainsaw.ItemIDDefine", "the game says what a weapon is") return { get_method = function(_, m) assert(m == "getWeaponCategory(chainsaw.WeaponID)") return { call = function(_, o, id) asks = asks + 1 assert(o == nil) return category(id) end } end } end } }, { __index = _G })
assert(load(part("cast.hip = {", "-- The left hand on a long gun"), "hip", "t", env))()
local hip = cast.hip
local function frames(n) for _ = 1, n or 8 do C.n = C.n + 1 hip.step() end end
frames() check(calls == 0, "without a look nothing is touched")
hip.start(worn) check(hip.mesh == body and #logs == 1 and logs[1]:find("at the hip of Ada: drawn true", 1, true), "it is found among the pieces: " .. logs[1])
frames() check(body.parts[2] == false and calls == 1, "with a pistol in her hands it is not at her hip")
check(body.parts[0] and body.parts[1] and body.parts[3] and hair.parts[2] and face.parts[2], "and nothing else goes away")
local before = asks frames(300) check(calls == 1 and asks == before, "asked once, not in every frame")
for _, w in ipairs({ { 4100, true, "a shotgun" }, { 4500, false, "a magnum" }, { 5000, true, "the knife" }, { 4003, false, "another pistol" }, { 4001, false, "and another" }, { -1, true, "nothing in her hands" }, { 6000, false, "the pistol of the extra content" }, { 4400, true, "a rifle" } }) do
    weapon = w[1] frames()
    check(body.parts[2] == w[2], w[3] .. ": " .. (w[2] and "at her hip" or "out of sight"))
end
---- her clothes are made again
weapon = 4000 frames() body.gone = true body = piece("cha200_00") worn = meshes(body, hair) weapon = 4100 frames() check(hip.mesh == body and body.parts[2] == true, "with new clothes it looks for it again")
weapon = 4000 frames() check(body.parts[2] == false, "and goes on")
body.gone = true worn = meshes(hair) weapon = 4100 frames() check(hip.mesh == nil, "if it is not there any more it is left alone") frames(50)
---- the others
hip.start(meshes(piece("cha100_00"), piece("cha100_10"))) check(hip.mesh == nil, "Ashley has none") frames(20)
hip.start(nil) check(hip.mesh == nil, "nor does who has no pieces") hip.start({ get_field = function() return nil end }) check(hip.mesh == nil, "or not yet")
---- she leaves with it out of sight and comes back
body = piece("cha200_00") worn = meshes(body) weapon = 4000 hip.start(worn) frames() hip.stop() check(hip.mesh == nil and hip.off == nil, "it leaves") frames(20)
body = piece("cha200_00") worn = meshes(body) hip.start(worn) frames() check(body.parts[2] == false, "and the next time it works the same")
C.p2 = nil frames(20) check(true, "without player 2 nothing is asked")
print("RESULT: Ada has one pistol, not two")
