-- The lights of each player. The lamps go on in dark places, and the game keeps whom to tell by kind of character: with
-- two of the same kind that went wrong, and it is made up here the way the game does it. The soft light that goes with
-- each camera: where it is put, and that each one is only for its own half.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i + 1, true), b) return src:sub(i, j - 1) .. (tail or "") end
local n_ok = 0
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end n_ok = n_ok + 1 print("ok   " .. what) end
local function near(a, b) return math.abs(a - b) < 1e-4 end
---- memory, four bytes at a time
local M, objects, at = {}, {}, 0x100000
local O = {}
O.__index = O
local function obj(type, calls)
    at = at + 0x1000
    local o = setmetatable({ a = at, type = type, calls = calls or {}, said = {}, refs = 0 }, O)
    objects[at] = o
    return o
end
function O:read_byte(i) return (M[self.a + i & ~3] or 0) >> (self.a + i & 3) * 8 & 0xFF end
function O:write_byte(i, v) local a, k = self.a + i & ~3, (self.a + i & 3) * 8 M[a] = (M[a] or 0) & ~(0xFF << k) | v << k end
function O:read_dword(i) return M[self.a + i] or 0 end
function O:write_dword(i, v) M[self.a + i] = v & 0xFFFFFFFF end
function O:read_qword(i) return self:read_dword(i) | self:read_dword(i + 4) << 32 end
function O:write_qword(i, v) if type(v) == "table" then v = v.a end self:write_dword(i, v) self:write_dword(i + 4, v >> 32) end
function O:read_float(i) return (string.unpack("<f", string.pack("<I4", self:read_dword(i)))) end
function O:write_float(i, v) self:write_dword(i, (string.unpack("<I4", string.pack("<f", v)))) end
function O:add_ref() self.refs = self.refs + 1 return self end
function O:get_address() return self.a end
function O:get_type_definition() return { get_full_name = function() return self.type end, is_a = function(_, n) return self.type == n end } end
function O:call(n, ...)
    local f = self.calls[n]
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    self.said[n] = (self.said[n] or 0) + 1
    if type(f) == "function" then return f(self, ...) end
    return f
end
---- the script
local out, files, hooks = {}, {}, {}
local C, L, WHERE
local SKIP = "skip"
local sdk = {
    PreHookResult = { SKIP_ORIGINAL = SKIP },
    to_int64 = function(v) return type(v) == "table" and v.a or v end, to_ptr = function(v) return v end,
    to_managed_object = function(v) if type(v) == "table" then return v end return objects[v] end,
    find_type_definition = function(t) return { get_method = function(_, m) return t .. "::" .. m end } end,
    hook = function(m, pre, post) hooks[m] = { pre = pre, post = post } end,
}
local env = setmetatable({ sdk = sdk, log = { info = function(s) out[#out + 1] = s end },
    json = { load_file = function(n) return files[n] end, dump_file = function(n, v) files[n] = v end } }, { __index = _G })
local function said(what) for _, l in ipairs(out) do if l:find(what, 1, true) then return true end end return false end
local HANG = part("function framing.ready()", "-- The arms: every frame the game looks")
local BLOCK = part("---------------------------------------------------------------- the lights of each player\n", "---------------------------------------------------------------- turns that the camera makes by itself")
local HEAD = [[local C = ...
local max, min, abs, sqrt = math.max, math.min, math.abs, math.sqrt
local function addr(o) return o and o:get_address() or 0 end
local function hold(o) return o and o:add_ref() end
local function node(o, at) local q = o:read_qword(at) return q ~= 0 and sdk.to_managed_object(sdk.to_ptr(q)) or nil end
local function comp(go, t) return go and go:call("getComponent(System.Type)", t) end
local function is_p2(c) return c ~= nil and c.second == true end
local function try(name, f, ...) local ok, a, b = pcall(f, ...) if ok then return a, b end log.info("ERROR " .. name .. ": " .. tostring(a)) end
]]
local function fresh(keep)
    out, hooks = {}, {}
    if not keep then files = {} end
    C = { n = 100, back = 0.9 }
    C.framing = { room = obj("text"), fresh = nil }
    C.framing.me = C.framing.room.a + 0x40
    WHERE = 0xF0
    assert(load(HEAD .. "local framing, WHERE = C.framing, 0xF0\n" .. HANG, "hang", "t", env))(C)
    assert(load(HEAD .. BLOCK, "block", "t", env))(C)
    L = C.lamp
end
---- the game: whom it tells, by kind of character
local LEON = 100000
local tells = { [true] = {}, [false] = {} }
local function notify(ctx, kind, on)
    local h = hooks["chainsaw.LightSwitchZoneManager::notifyLightSwitch"]
    if h and h.pre({ ctx, 0x55, kind, on and 1 or 0 }) == SKIP then return end
    local f = tells[on][kind]
    if f then f() end
end
local function player(second)
    local p = { area = false }
    p.c = obj("chainsaw.PlayerBaseContext", { get_Valid = true, get_IsLightOn = function() return p.area end })
    p.c.second = second
    p.u = obj("chainsaw.PlayerBodyUpdater", { inLightZone = function() p.area = true end, outLightZone = function() p.area = false end })
    p.h = obj("chainsaw.PlayerHeadUpdater", { get_Context = function() return p.linked ~= false and p.c or nil end })
    p.c.calls.get_BodyUpdater = p.u
    p.head = obj("via.GameObject", { ["getComponent(System.Type)"] = function(_, t) return t == "chainsaw.PlayerHeadUpdater" and p.h or nil end })
    p.body = obj("via.GameObject")
    p.lamp = obj("chainsaw.Flashlight")
    p.lamp:write_qword(0xA0, p.head)
    function p.start() tells[true][LEON], tells[false][LEON] = function() p.u:call("inLightZone") end, function() p.u:call("outLightZone") end end
    function p.destroy() tells[true][LEON], tells[false][LEON] = nil, nil end
    function p.begins(ctx) local h = hooks["chainsaw.Flashlight::lateUpdate"] if h then h.pre({ ctx, p.lamp.a }) end end
    function p.goes_on(ctx, dark)               -- what Flashlight.lateUpdate does with the zones it is in
        local active = p.lamp:read_byte(0x98) ~= 0
        if dark ~= active then notify(ctx, LEON, dark) end
        p.lamp:write_byte(0x98, dark and 1 or 0)
    end
    function p.late(dark) p.begins(0x77) p.goes_on(0x77, dark) end
    ---- the soft light
    p.lights = {}
    for i = 1, 3 do
        p.lights[i] = obj("via.render.SpotLight", { get_Valid = true, get_RenderOutputID = function(o) return o.id end, set_RenderOutputID = function(o, v) o.id = v end, get_Intensity = 3,
            get_GameObject = obj("via.GameObject", { get_DrawSelf = true, get_Transform = obj("via.Transform", { get_Position = function() return p.lit or { x = 0, y = 0, z = 0 } end }) }) })
        p.lights[i].id = 31
    end
    p.more = obj("list", { get_Count = 2, ["get_Item(System.Int32)"] = function(_, i) return p.lights[i + 2] end })
    p.soft = obj("chainsaw.AssistLightController", { updateFromCameraInfo = function(o) return p.follows(true) end })
    p.soft:write_qword(0x10, p.body) p.soft:write_qword(0x58, p.lights[1]) p.soft:write_qword(0x78, p.more)
    function p.follows(ours)                    -- AssistLightController.updateFromCameraInfo: without a camera it is off
        local h = hooks["chainsaw.AssistLightController::updateFromCameraInfo"]
        if h and h.pre({ 0x77, p.soft.a }) == SKIP then p.skipped = (p.skipped or 0) + 1 return end
        local k = p.soft:read_qword(0xA0)
        p.on = k ~= 0
        if p.breaks then error("inside of the game") end
        if k == 0 then return end
        local o = k == C.framing.me and C.framing.room or objects[k]
        local d = k - o.a
        p.lit = { x = o:read_float(d + 0xF0), y = o:read_float(d + 0xF4), z = o:read_float(d + 0xF8) }
    end
    return p
end
local one, two, real
local function both()
    one, two = player(false), player(true)
    real = obj("chainsaw.MainCameraController")
    for i, v in ipairs({ 1, 2, 3 }) do real:write_float(0xEC + i * 4, v) end
    one.soft:write_qword(0xA0, real)
    tells = { [true] = {}, [false] = {} }
    one.start()
end
local function enters() C.p2, C.body, C.body1 = two.c, two.body.a, one.body.a two.start() end
local function leaves() L.leave() two.destroy() C.p2, C.body = nil, nil end
local function frames(n, a, b)                  -- with each of them in the dark or not; nil if that player is not there
    for _ = 1, n do C.n = C.n + 1 if a ~= nil then one.late(a) end if b ~= nil then two.late(b) end L.step() end
end

---- as the game does it, with two of the same kind
fresh() both() L.off.lamp = true
frames(3, true) check(one.area, "one player: its lamp goes on in a dark place")
frames(3, false) check(not one.area, "and off when it leaves")
enters() frames(3, false, false)
frames(3, true, false) check(two.area and not one.area, "the fault: player 1 goes into the dark and it is player 2 who is told")
frames(3, false, false) leaves() frames(3, true) check(not one.area, "the fault: once player 2 has left nobody is told")

---- with the script
fresh() both()
frames(3, true) check(one.area, "one player: as before")
frames(3, false) check(not one.area and L.told[1] == 2, "told once each time, not in every frame")
enters() frames(3, false, false)
frames(3, true, false) check(one.area and not two.area, "player 1 goes into the dark: only its lamp goes on")
frames(3, true, true) check(one.area and two.area, "player 2 follows")
frames(3, false, true) check(not one.area and two.area, "player 1 comes out: the one of player 2 stays on")
frames(3, false, false) check(not two.area, "and goes off when player 2 comes out")
frames(3, true, true) leaves() check(one.area, "player 2 leaves in the dark: the lamp of player 1 stays on")
frames(3, true) check(one.area, "and still does after that")
frames(3, false) check(not one.area, "player 1 comes out")
frames(3, true) check(one.area, "and it still works without player 2")
check(said("player 1 is in a dark place") and said("player 2 leaves a dark place"), "and it is written down")
frames(200, true) check(said("lamp of player 1, three seconds after it was in a dark place: on"), "and also whether it is on a little later")
check(#out <= 26, "but not for ever: " .. #out .. " lines")

---- player 2 comes in where it is dark, and at first it is not whole
fresh() both() frames(3, true) two.linked = false enters()
tells[true][LEON] = nil                         -- and the game has nobody either
frames(3, true, true) check(not two.area, "player 2 comes in where it is dark and is not ready to be told")
two.linked = nil frames(6, true, true) check(two.area and L.late == 1, "it is told as soon as it is")
two.area = false frames(100, true, true) check(not two.area, "and only once: what puts its lamp out for another reason is not undone")

---- the script arrives while player 1 is in the dark
fresh() both() one.lamp:write_byte(0x98, 1) one.area = true
frames(10, true) check(one.area and L.told[1] == 0, "loaded in a dark place: nothing changes")
frames(3, false) check(not one.area, "and it goes off outside")
C.n = C.n + 500 frames(3, false) check(L.told[1] == 1, "nothing is told after a pause")
frames(3, true) C.n = C.n + 50 one.lamp:write_byte(0x98, 0) frames(10, false) check(L.told[1] == 2, "nor to the owner of another lamp that has the place of an old one")

---- several of them at the same time
fresh() both() enters() frames(3, false, false)
C.n = C.n + 1
one.begins(0x10) two.begins(0x20) one.goes_on(0x10, true) two.goes_on(0x20, false)
check(one.area and not two.area, "the lamps of both at the same time, on two threads: each one tells its own")
one.begins(0x10) two.begins(0x20) two.goes_on(0x20, true) one.goes_on(0x10, false)
check(not one.area and two.area, "in the other order too")

---- left out after a crash
fresh() both() enters() frames(2, false, false) frames(1, true, false)
check(files["re4coop_lamps.json"].trying == "lamp", "the first time it is written down that it is being tried")
fresh(true) check(L.off.lamp and not L.off.soft and said("@The lamps are as the game has them this time"), "if the game closed then, the lamps are left alone")
frames(3, false, false) frames(3, true, false) check(L.told[1] == 0 and two.area, "as the game has them")
fresh(true) check(not L.off.lamp, "and the time after they are tried again")
both() enters() frames(3, false, false) frames(3, true, false) frames(700, true, false)
check(files["re4coop_lamps.json"].trying == nil and files["re4coop_lamps.json"].lamp == true, "ten seconds without trouble: it is not blamed again")
fresh(true) check(L.fine.lamp == true and not L.off.lamp, "and that is remembered")

---- the soft light
local function sees(x, y, z) C.eye, C.fwd = { x = x, y = y, z = z }, { x = 0, y = 0, z = 1 } end
local function stand()                          -- framing.stand: beside the shoulder of player 2
    C.framing.fresh = C.n
    local s, k = C.framing.room, C.framing.me - C.framing.room.a + 0xF0
    s:write_float(k, C.eye.x + C.fwd.x * C.back) s:write_float(k + 4, C.eye.y + C.fwd.y * C.back) s:write_float(k + 8, C.eye.z + C.fwd.z * C.back)
end
local function frame(camera)
    C.n = C.n + 1
    one.follows() two.follows()
    if camera ~= false then stand() end
    L.step()
end
fresh() both() L.off.soft = true enters() sees(5, 6, 7) frame() frame()
check(one.on and not two.on, "as the game has it: the one of player 2 is off")
fresh() both() enters() sees(5, 6, 7)
C.n = C.n + 1 one.follows() two.follows() check(two.on == false, "without camera 2 yet it is off")
stand() L.step() frame() frame()
check(two.on and near(two.lit.x, 5) and near(two.lit.y, 6) and near(two.lit.z, 7), "with it, it is at camera 2")
sees(8, 9, 10) frame() check(near(two.lit.x, 8) and near(two.lit.z, 10), "in the same frame in which camera 2 moves")
check(near(one.lit.x, 1) and near(one.lit.z, 3), "the one of player 1 is where the game puts it")
check(two.soft:read_qword(0xA0) == 0, "the camera that was lent is taken back")
check(near(C.framing.room:read_float(0x40 + 0xF8), 10.9), "and it is beside the shoulder again, for its arms")
check(one.lights[1].id == 21 and one.lights[2].id == 21 and one.lights[3].id == 21, "the lights of player 1 are not for half 2 nor for its glass")
check(two.lights[1].id == 26 and two.lights[2].id == 26 and two.lights[3].id == 26, "and the ones of player 2 not for half 1")
two.lights[1].id = 31 for _ = 1, 61 do frame() end
check(two.lights[1].id == 26, "if the game changes it, it is corrected")
check(said("soft light of player 1: output 31 to 21") and said("soft light of player 2: output 31 to 26") and said("soft light of player 2: 0.00 m from camera 2, on true"), "it is written down")
for _ = 1, 3 do frame(false) end
check(two.on == false, "without camera 2, in a menu, the game puts it out")
frame() frame() check(two.on, "and it is back afterwards")
leaves() check(one.lights[1].id == 31 and one.lights[3].id == 31, "player 2 leaves: the lights of player 1 are as they were")
C.n = C.n + 1 one.follows() check(one.lights[1].id == 31, "and stay so")
fresh() both() one.lights[1].id, one.lights[2].id, one.lights[3].id = 2, 0, 1 enters() sees(5, 6, 7) frame()
check(one.lights[1].id == 1 and one.lights[2].id == 0 and one.lights[3].id == 1, "one that was only for the other half is for its own; one for nobody stays so")
fresh() both() enters() sees(5, 6, 7) frame() two.breaks = true
local fine = pcall(frame) check(not fine and two.soft:read_qword(0xA0) == 0 and near(C.framing.room:read_float(0x40 + 0xF8), 7.9), "if it fails inside, everything is put back")
fresh() both() enters() sees(5, 6, 7) two.soft:write_qword(0xA0, real) frame() frame()
check(near(two.lit.x, 1) and not two.skipped, "if player 2 has a camera of the game, that one is used")
local other = player(false) fresh() both() enters() sees(5, 6, 7) other.follows() check(other.lights[1].id == 31 and not other.skipped, "the ones of anybody else are left alone")
fresh() both() enters() sees(5, 6, 7) frame() frame() check(files["re4coop_lamps.json"].trying == "soft", "it is also written down while it is tried")
fresh(true) check(L.off.soft and not L.off.lamp and said("@The soft light of player 2 is off this time"), "and left out after a crash, on its own")
check(L.report():find("no soft light for player 2 this time") ~= nil, "the report says so")
print("RESULT: " .. n_ok .. " passed")
