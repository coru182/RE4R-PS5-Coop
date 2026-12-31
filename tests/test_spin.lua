-- The turns that the camera of player 2 makes by itself, on their own. The camera of player 1 is imitated here with the
-- formula of the game, and what comes out for both is compared frame by frame.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal spin = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local function check(ok, what) if not ok then print("FAIL " .. what) os.exit(1) end print("ok   " .. what) end
local pi, sin, cos = math.pi, math.sin, math.cos
local function around(a) return (a + pi) % (2 * pi) - pi end
local function near(a, b, e) return math.abs(around(a - b)) < (e or 1e-4) end
---- a made-up game
local at, mem = 0x1000, {}
local O = {}
O.__index = O
local function obj(type, calls, m) at = at + 0x1000 local o = setmetatable({ a = at, m = m or {}, type = type, calls = calls or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_float, O.read_byte = O.read_qword, O.read_qword, O.read_qword
function O:get_address() return self.a end
function O:call(n, ...)
    local f = self.calls[n]
    if f == nil then error("not in the made-up game: " .. tostring(self.type) .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
local function setting(k)                       -- one turn of the settings of the game
    local w = obj("TriggerSetting", nil, { [0x10] = k.state, [0x14] = k.at or 0, [0x18] = k.wait or 0 })
    local h = obj("TwirlerSetting", nil, { [0x10] = k.to, [0x20] = k.pitch or 0, [0x24] = k.yaw or 0, [0x30] = k.time, [0x34] = k.still and 0 or 1, [0x35] = k.pitch and 1 or 0, [0x36] = k.loose and 1 or 0,
        [0x38] = k.live and 1 or 0, [0x39] = k.lasts and 1 or 0, [0x3C] = k.ease or 0 })
    return obj("SettingInfo", nil, { [0x10] = w.a, [0x18] = h.a })
end
local BODY = 0
local function body(list)                       -- a character with those settings for its camera
    local a = obj("SettingInfo[]", nil, { [0x1C] = #list + 2 })
    for i, k in ipairs(list) do a.m[0x18 + i * 8] = setting(k).a end
    local d = obj("PlayerCameraForceTwirlerUserData", nil, { [0x20] = obj("List", nil, { [0x10] = a.a, [0x18] = #list }).a })
    BODY = BODY + 1
    return obj("PlayerBodyUpdater", nil, { [0x398] = obj("PlayerCameraPositionSetting", nil, { [0x60] = d.a }).a }), BODY
end
local face = 0                                  -- where the character looks
local where = obj("via.GameObject", { get_Transform = obj("via.Transform", { get_Rotation = function() return { x = 0, y = sin(face / 2), z = 0, w = cos(face / 2) } end }) })
local updater
local p2 = obj("PlayerBaseContext", { get_BodyGameObject = where, get_BodyUpdater = function() return updater end })
local head2, head1 = obj("PlayerHeadUpdater"), obj("PlayerHeadUpdater")
local WALK, RUN, QUICK, DOWN = 1 << 2, 1 << 4, 1 << 23, 1 << 59
local function push(yaw) p2.m[0xF0], p2.m[0xF8] = yaw and sin(yaw) or 0, yaw and cos(yaw) or 0 end
local function doing(s) p2.m[0x270] = s end
---- what the block takes from the rest of the script
local hooks, logs, stack, fails = {}, {}, {}, 0
local C = { p2 = p2, head = head2.a, body = 1, play = true, yaw = 0, pitch = -0.1, low = -1, high = 0.9 }
local env = setmetatable({ C = C, min = math.min, max = math.max, abs = math.abs, sin = sin, cos = cos, pi = pi,
    node = function(o, i) return mem[o.m[i] or 0] end, try = function(name, f, ...) local ok, r = pcall(f, ...) if not ok then fails = fails + 1 print("     " .. name .. ": " .. tostring(r)) return end return r end,
    log = { info = function(s) logs[#logs + 1] = s end }, thread = { get_hook_storage = function() return stack[#stack] end },
    sdk = { find_type_definition = function(t) return { get_method = function(_, m) return { key = t .. "." .. m } end } end, hook = function(m, a, b) hooks[m.key] = { a, b } end,
        to_managed_object = function(v) return type(v) == "table" and v or mem[v] end, to_ptr = function(v) return v end, PreHookResult = { SKIP_ORIGINAL = 1 } } }, { __index = _G })
assert(load(block, "spin", "t", env))()
local spin = C.spin
local DT = 1 / 60
local function said(s) for _, l in ipairs(logs) do if l:find(s, 1, true) then return true end end return false end
local function asks(name, head, least, seconds, inside)  -- the game asks the camera of a character for a turn; what it gets back, and whether it did it itself
    local quick = name == "RequestQuickTurn"
    local a = obj(name, nil, { [0x20] = head.a, [quick and 0x38 or 0x30] = least, [quick and 0x3C or 0x34] = seconds })
    local h, own = hooks["chainsaw.PlayerBehaviorTreeAction_BT_" .. name .. ".resetCameraMoveTarget"], true
    stack[#stack + 1] = {}
    if h[1]({ 0, a, least, seconds }) == 1 then own = false end
    local r = h[2](own and 77 or 0)
    stack[#stack] = nil
    return r, own
end
---- the camera of player 1, as ForceTwirlerParam.updateYawPitch does it
local CURVES = { [0] = function(r) return r end, function(r) return r * r end, function(r) return r * (2 - r) end, function(r) return r * r * (3 - 2 * r) end }
local function game(yaw, k)
    local g = { yaw = yaw, t = 0 }
    function g.step()
        g.t = g.t + DT
        if k.live or not g.to then g.to = k.goal() end
        g.yaw = yaw + around(g.to - yaw) * CURVES[k.ease or 0](math.min(1, g.t / k.time))
    end
    return g
end
local function quiet(n) doing(1) for _ = 1, n or 2 do spin.step(DT, false) end end

---- on foot
updater, C.body = body({ { state = 24, to = 2, time = 0.3, ease = 2 }, { state = 25, to = 2, time = 0.6, ease = 3 }, { state = 26, to = 0, time = 0.2, live = true } })
quiet()
check(said("turns that the camera of the game makes by itself, 3: 24/0 to 2+0 0.30s e2; 25/0 to 2+0 0.60s e3; 26/0 to 0+0 0.20s e0 live"), "the report tells the turns that the game has for its camera")
C.yaw = 0.4
push(0.4 + pi - 0.01) doing(QUICK)
local g = game(C.yaw, { time = 0.3, ease = 2, goal = function() return 0.4 + pi - 0.01 end })
local same, waits, n = true, true, 0
for _ = 1, 40 do
    local own = spin.step(DT, true)
    if not own then break end
    n = n + 1
    g.step()
    same, waits = same and near(C.yaw, g.yaw), waits and own
end
check(same and n >= 18 and n <= 19 and near(C.yaw, 0.4 + pi - 0.01), "a quick turn: camera 2 goes round to where the stick points, frame by frame as the one of player 1 would (" .. n .. " frames)")
check(C.pitch == -0.1 and spin.n == 1, "it does not look up or down for that")
for _ = 1, 30 do spin.step(DT, false) end
check(spin.n == 1 and near(C.yaw, 0.4 + pi - 0.01), "once for each quick turn, however long the character takes")
quiet(3)
push(C.yaw + pi - 0.01) doing(QUICK | DOWN)
n = 0
while spin.step(DT, false) do n = n + 1 end
check(n >= 36 and n <= 37 and near(C.yaw, 0.4 + 2 * pi - 0.02), "another one, crouching, with the time that the game has for it")

---- the ones that follow the body
updater, C.body = body({ { state = 24, to = 1, time = 0.5, live = true } })
local function along(yaw, way)                  -- the body goes round in 0.4 seconds; how far camera 2 is from the one of the game, and its biggest step
    quiet()
    C.yaw, face = yaw, yaw
    doing(QUICK)
    local g, off, jump, was, n = game(yaw, { time = 0.5, live = true, goal = function() return face end }), 0, 0, yaw, 0
    for i = 1, 60 do
        face = yaw + way * math.min(1, i / 24)
        if not spin.step(DT, false) then break end
        n = n + 1
        g.step()
        off = i < 24 and math.max(off, math.abs(around(C.yaw - g.yaw))) or off
        jump, was = math.max(jump, math.abs(around(C.yaw - was))), C.yaw
    end
    return off, jump, n
end
local off, jump
off, jump, n = along(1, pi)
check(off < 1e-6 and near(C.yaw, 1 + pi) and n >= 30 and n <= 31, "with the body as the goal it goes round together with it")
check(jump < 0.25, string.format("and never jumps: at most %.0f degrees in a frame", math.deg(jump)))
off, jump = along(2, -pi)
check(off < 1e-6 and near(C.yaw, 2 - pi) and jump < 0.25, "also when the body goes round the other side")
off, jump = along(3, pi + 0.3)
check(near(C.yaw, 3 + pi + 0.3) and jump < 0.3, "and when the body goes a bit further than half a turn")
updater, C.body = body({ { state = 24, to = 1, yaw = pi, pitch = 0.2, time = 0.4, ease = 3 } })
quiet()
C.yaw, face, C.pitch = -0.5, -0.4, -0.3
doing(QUICK)
for i = 0, 60 do face = -0.4 + math.min(pi, i * 0.1) if not spin.step(DT, false) then break end end
check(near(C.yaw, -0.4 + pi) and math.abs(C.pitch - 0.2) < 1e-6, "with an angle of its own: from where the body was, and the height that the game gives")
C.pitch = -0.1

---- when the stick and the character end it
updater, C.body = body({ { state = 24, to = 2, time = 0.5, loose = true }, { state = 25, to = 2, time = 0.5, lasts = true } })
quiet()
C.yaw = 0 push(2) doing(QUICK)
for _ = 1, 10 do spin.step(DT, false) end
local half = C.yaw
check(half > 0.5 and half < 1 and not spin.step(DT, true) and C.yaw == half and not spin.step(DT, false), "a turn that the stick may end is ended by it, where it is")
quiet()
C.yaw = 0 doing(QUICK | DOWN)
for _ = 1, 10 do spin.step(DT, true) end
half = C.yaw
doing(1)
check(half > 0.5 and not spin.step(DT, false) and C.yaw == half, "one that lasts as long as the character does it ends with it")

---- the game has nothing for it, or something strange
updater, C.body = body({ { state = 26, to = 0, time = 0.2 }, { state = 24, to = 0, time = 0.2 }, { state = 24, to = 1, time = 90 }, { state = 24, to = 1, time = 0.3, still = true } })
quiet()
C.yaw = 0.3 push(0.3 + pi - 0.1) doing(QUICK)
n = 0
while spin.step(DT, false) do n = n + 1 end
check(near(C.yaw, 0.2 + pi) and n >= 27 and n <= 28 and said("a quick turn, with our numbers"), "without numbers of the game that make sense it turns with ours")
updater, C.body = body({ { state = 24, to = 0, time = 0.1 }, { state = 24, at = 1, to = 1, time = 0.1, yaw = pi }, { state = 24, to = 1, time = 0.2, yaw = pi } }), 98
quiet()
C.yaw, face = 0.3, 0.5 push(nil) doing(QUICK)
n = 0
while spin.step(DT, false) do n = n + 1 end
check(near(C.yaw, 0.5 + pi) and n >= 12 and n <= 13, "one that looks at who grabs, or that comes when it is over, is passed over for the next one (" .. n .. " frames)")
updater, C.body = body({ { state = 26, to = 0, time = 0.2 } }), 97
quiet()
C.yaw, face = 0.3, 0.5 push(nil) doing(QUICK)
while spin.step(DT, false) do end
check(near(C.yaw, 0.5 + pi), "and with the stick already let go, half a turn from where the character looks")
updater, C.body = obj("PlayerBodyUpdater"), 99
quiet()
C.yaw = 0 push(3) doing(QUICK)
while spin.step(DT, false) do end
check(near(C.yaw, 3) and fails == 0, "a character without any of those settings does not break it")

---- running, and the button that puts the camera behind the character
quiet()
C.yaw, C.pitch = 0, 0 push(3) doing(RUN)
local r, own = asks("RequestQuickTurn", head2, 90, 0.25)
check(r == 1 and not own, "a quick turn while running: the game gets a yes, so the character goes on the same way")
g, same, n = game(0, { time = 0.25, goal = function() return 3 end }), true, 0
while spin.step(DT, true) do g.step() n = n + 1 same = same and near(C.yaw, g.yaw) end
check(same and near(C.yaw, 3) and n >= 15 and n <= 16, "and camera 2 goes to where it runs in the time of the game (" .. n .. " frames)")
local before = spin.n
push(3.5)
r, own = asks("RequestQuickTurn", head2, 90, 0.25)
check(r == 0 and not own and not spin.step(DT, false) and spin.n == before, "under the angle of the game nothing is turned, and the game gets a no")
r, own = asks("RequestQuickTurn", head1, 90, 0.25)
check(r == 77 and own and spin.n == before, "the one of player 1 is left to the game")
face, C.yaw = 2, 0 doing(1)
asks("ResetCamera", head2, 5, 0.2)
while spin.step(DT, false) do end
check(near(C.yaw, 2), "the button that centers it puts it behind player 2")
asks("ResetCamera", head2, 5, 0.2)
check(not spin.step(DT, false), "it is not moved if it is already there")
r, own = asks("ResetCamera", head1, 5, 0.2)
check(own and r == 77, "the one of player 1 is left to the game too")

---- pauses, leaving, and the rest
C.yaw = 0 push(3) doing(RUN)
asks("RequestQuickTurn", head2, 90, 0.25)
for _ = 1, 5 do spin.step(DT, false) end
half = C.yaw
C.menu = true
for _ = 1, 50 do assert(spin.step(DT, false)) end
check(C.yaw == half, "it waits while the game is paused")
C.menu = false
while spin.step(DT, false) do end
check(near(C.yaw, 3), "and goes on afterwards")
C.yaw = 0
asks("RequestQuickTurn", head2, 90, 0.25)
spin.step(DT, false)
C.p2 = nil
check(not spin.step(DT, false) and not spin.now, "it is forgotten when player 2 leaves")
C.p2, C.yaw = p2, nil
check(not spin.step(DT, false) and select(2, asks("RequestQuickTurn", head2, 90, 0.25)), "nothing is done before camera 2 has a direction")
C.yaw, C.play = 0, false
check(not spin.step(DT, false), "nor in a scene")
check(fails == 0 and #logs <= 16, "no errors, and few lines in the report (" .. #logs .. ")")
print(string.format("%s", spin.report()))
