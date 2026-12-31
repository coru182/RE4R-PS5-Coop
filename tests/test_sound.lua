-- The sounds of player 2, on their own: what the game does with a shot is repeated here with made-up objects.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find("do\nlocal feel = {", 1, true)
local block = src:sub(from, src:find("\nend\n\n----------------------------------------------------------------", from, true) + 4)
local function check(ok, what) if not ok then print("FAIL " .. what) os.exit(1) end print("ok   " .. what) end
local function near(a, b, e) return math.abs(a - b) < (e or 1e-4) end
---- a made-up game
local at, mem = 0x10000, {}
local O = {}
O.__index = O
local function obj(type, calls, m) at = at + 0x1000 local o = setmetatable({ a = at, m = m or {}, type = type, calls = calls or {} }, O) mem[at] = o return o end
local wild = {}                                 -- memory outside of any object
function O:read_qword(i) return self.m[i] or wild[self.a + i] or 0 end
O.read_dword, O.read_float, O.read_byte = O.read_qword, O.read_qword, O.read_qword
function O:write_byte(i, v) self.m[i] = v end
O.write_float, O.write_dword = O.write_byte, O.write_byte
function O:add_ref() return self end
function O:get_address() return self.a end
function O:call(n, ...)
    local f = self.calls[n]
    if f == nil then error("not in the made-up game: " .. tostring(self.type) .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
local function v3(x, y, z) return { x = x, y = y, z = z } end
local function thing(name, place, parts, parent)
    local go = obj("via.GameObject")
    local t = obj("via.Transform", { get_Position = place, get_Parent = function() return parent and parent.tr end, get_GameObject = go })
    go.tr, go.parts, go.name = t, parts or {}, name
    go.calls = { get_Transform = t, get_Name = name, ["getComponent(System.Type)"] = function(_, x) return go.parts[x] end }
    return go
end
local body1, body2 = thing("ch0a0z0_body", v3(0, 0, 0)), thing("ch0a0z0_body", v3(12, 0, 0))
local gear1, gear2 = obj("gear"), obj("gear")
local function gun(name, place, gear) return thing(name, place, { ["chainsaw.Arms"] = obj("chainsaw.Arms", nil, { [0x68] = gear.a }), ["chainsaw.SoundGunContainer"] = obj("chainsaw.SoundGunContainer", nil, { [0x150] = 900, [0x154] = 901 }) }) end
local gun1, gun2, gun3 = gun("wp4000", v3(0, 1, 1), gear1), gun("wp4200", v3(12, 1, 1), gear2), gun("wp9000", v3(5, 1, 20), obj("gear"))
local ear = v3(0, 1.5, -1)
local ears = obj("chainsaw.SoundListenerApp", { get_CurrentLisPos = function() return ear end, get_Offset = v3(0, 0, 0), get_GameObject = thing("camera", v3(0, 0, 0)) }, { [0x66] = 0, [0x67] = 1 })
---- where sounds come out
local BASE, DRIVER = 0x40000000, 0x50000000
wild[BASE + 0x10F1E4D8] = DRIVER
local function outputs()                        -- the eight of them as a console has them: the television, nothing, the controller of player 1, and five without use
    for n, t in pairs { [0] = { 4, 1, 0xE611314A, 0, 0xE611314A }, { 4, 0, 0, 0, 0 }, { 0, 5, 0x4F89FAA7, 0x15CA4C1B, 0x15CA4C1B4F89FAA7 }, { 1, 0, 0, 0, 0 }, { 2, 0, 0, 0, 0 }, { 3, 0, 0, 0, 0 }, { 4, 0, 0, 0, 0 }, { 4, 0, 0, 0, 0 } } do
        local r = DRIVER + 0xDC0 + n * 0x30
        wild[r + 0xC], wild[r + 0x10], wild[r + 0x14], wild[r + 0x18], wild[r + 0x1C], wild[r + 0x20] = 1 << n, t[1], t[2], t[3], t[4], t[5]
    end
end
outputs()
local spoke, heard, files = {}, {}, {}          -- what is asked of the engine about the speaker, where that listener stands, and what is kept
local function speaker(n, user, set)
    local r = DRIVER + 0xDC0 + n * 0x30
    assert((wild[r + 0x18] == 0xFFFFFFFF or wild[r + 0x18] == 0 and wild[r + 0x14] == 0) and wild[r + 0x20] == 0 and files["re4coop_speaker.json"].trying)
    spoke[#spoke + 1] = { n, user, set }
    wild[r + 0x10], wild[r + 0x14], wild[r + 0x18], wild[r + 0x1C], wild[r + 0x20] = user, 5, set, 1000 + user, 0
    return true
end
---- what the block takes from the rest of the script
local hooks, logs, stack, errors = {}, {}, {}, 0
local STATIC = {
    ["chainsaw.SoundListenerApp.getMainListener()"] = function() return ears end, ["via.simplewwise.Driver.getActivateListener(System.UInt32)"] = function(n) return n == 0 or n == 2 end,
    ["via.simplewwise.Driver.get_PlayerPositionForDistanceDecay()"] = function() return v3(1, 2, 3) end, ["via.simplewwise.Driver.get_CalcDistanceDecayAtPlayerPos()"] = function() return false end,
    ["via.UserService.getNativeUserId(via.UserIndex)"] = function(n) return 1000 + n end,
    ["via.simplewwise.Driver.setListenerPosition(System.UInt32, via.Transform, System.Boolean, System.Boolean, via.vec3)"] = function(n, t, y, z, p) assert(t.type == "via.Transform" and y == false and z == true) heard[#heard + 1] = { n, p } end,
}
local C = { set = { speaker = true, vibration = true, triggers = true }, n = 100, play = true, two = {}, one = {}, shots = 0, p1 = obj("context", { get_HitPoint = obj("hp") }), p2 = obj("context"), pad = obj("pad", { get_UserIndex = 1 }), pad1 = obj("pad", { get_UserIndex = 0 }), body1 = body1.a, body = body2.a, gear = gear2.a, eye = v3(12, 1.5, -1), fwd = v3(0, 0, 1) }
local env = setmetatable({ C = C, min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, addr = function(o) return o and o.a or 0 end, hold = function(o) return o end, single = function() end,
    comp = function(go, t) return go and go.parts[t] end, vec = function(p) return string.format("%.2f %.2f %.2f", p.x, p.y, p.z) end,
    try = function(name, f, ...) local ok, r = pcall(f, ...) if not ok then errors = errors + 1 print("ERROR " .. name .. ": " .. r) end return ok and r or nil end,
    log = { info = function(s) logs[#logs + 1] = s if os.getenv("SHOW") then print("     " .. s) end end }, thread = { get_hook_storage = function() return stack[#stack] end },
    sdk = { find_type_definition = function(t) return { get_method = function(_, m)
        return { key = t .. "." .. m, call = function(_, o, ...) assert(o == nil) return STATIC[t .. "." .. m](...) end, get_function = function() assert(m:find("setOutputDeviceId", 1, true)) return BASE + 0x4EFF50 end } end } end,
        hook = function(m, a, b) hooks[m.key] = { a, b } end, to_int64 = function(v) return type(v) == "table" and v.a or v end, to_managed_object = function(v) return type(v) == "table" and v or mem[v] end, to_ptr = function(v) return v end,
        typeof = function(t) return t end, PreHookResult = { SKIP_ORIGINAL = "skip" } }, __speaker = speaker, json = { load_file = function(f) return files[f] end, dump_file = function(f, t) files[f] = t end } }, { __index = _G })
assert(load(block, "feel", "t", env))()
local feel = C.feel
local function hooked(name, inside, ...)         -- the game calls something: before, inside and after
    local h = hooks[name]
    assert(h, name)
    stack[#stack + 1] = {}
    local r = h[1] and h[1]({ ... })
    if r ~= "skip" then inside() end
    if h[2] then h[2](0) end
    stack[#stack] = nil
    return r ~= "skip"
end
---- what the game does with a sound of a gun
local BODY, LOUD = 0xC8, 0x120
local function sound(go, body, id)
    local box = go.parts["chainsaw.SoundGunContainer"]
    local i = obj("info", { ["set_TargetGameObj(via.GameObject)"] = function(o, b) o.m[BODY] = b.a end },
        { [0x10] = id or 900, [0xB0] = go.a, [BODY] = body.a, [0xD0] = box and box.a or 0, [0x8C] = 1, [0x8D] = 1, [0x8F] = 5, [0x94] = 30, [LOUD] = 1 })
    local function player() return i.m[BODY] == body1.a end
    local function post() hooked("soundlib.SoundManager.postRequestInfo", function() i.queued = i.m[BODY] end, 1, i) end
    if box then hooked("chainsaw.SoundGunContainer.trigger(soundlib.SoundManager.RequestInfo)", function() i.echo = player() post() i.after = i.m[BODY] end, 1, box, i) else post() end
    hooked("chainsaw.SoundContainerApp.<trigger>g__setPlayerListener|68_0(soundlib.SoundManager.RequestInfo)", function() i.wide = player() end, 1, box, i)
    return i
end
local function intact(i, body) return i.m[BODY] == body.a and i.m[LOUD] == 1 and i.m[0x8C] == 1 and i.m[0x8D] == 1 and i.m[0x8F] == 5 and i.queued == body.a end
local one, two, enemy = sound(gun1, body1), sound(gun2, body2), sound(gun3, obj("somebody"))
check(one.echo and one.wide and intact(one, body1), "a shot of player 1 is left as it is")
check(not enemy.echo and not enemy.wide and enemy.m[LOUD] == 1 and enemy.m[0x8F] == 5 and enemy.m[0x8C] == 1, "and one of anybody else")
check(two.echo and two.wide, "a shot of player 2 gets the echo and the width of one of player 1")
check(two.queued == body2.a and two.after == body2.a and two.m[BODY] == body2.a, "but it waits its turn, and is told to stop, as one of its own")
check(two.m[0x8F] == 1 and two.m[0x8C] == 0 and two.m[0x8D] == 0, "it does not use the speaker of controller 1, and no wall muffles it")
local far, own = math.sqrt(12 ^ 2 + 0.5 ^ 2 + 2 ^ 2), math.sqrt(0.5 ^ 2 + 2 ^ 2)
check(near(two.m[LOUD], far / own) and near(far / two.m[LOUD], math.sqrt(0.5 ^ 2 + 2 ^ 2)), string.format("and it fades like the gun of player 1: %.1f m away sound like %.1f", far, far / two.m[LOUD]))
C.n, ear = 101, v3(12, 1.4, 0.6)
check(sound(gun2, body2).m[LOUD] == 1, "with the ears next to it, it is not made any quieter")
C.n, ear = 102, v3(5000, 0, 0)
check(sound(gun2, body2).m[LOUD] == 60, "and there is a limit to it")
C.n, ear = 103, v3(0, 1.5, -1)
ears.calls.get_Offset = v3(0.5, 0.2, -1.5)       -- the ears a bit to the right, above and in front of the camera
C.eye, C.fwd = v3(12, 1.5, -1), v3(1, 0, 0)       -- which now looks along +X: its right is -Z
sound(gun2, body2)
local _, mine = feel.loud.ears()
check(near(mine.x, 13.5) and near(mine.y, 1.7) and near(mine.z, -0.5), "ears that stand off the camera do so for camera 2 as well")
ears.calls.get_Offset, C.fwd, C.n = v3(0, 0, 0), v3(0, 0, 1), 104
local step = sound(body2, body2)
check(step.wide and step.m[BODY] == body2.a and near(step.m[LOUD], math.sqrt(144 + 2.25 + 1) / math.sqrt(2.25 + 1)), "the same goes for its voice and its steps")
local twice = sound(gun2, body2)
local k = twice.m[LOUD]
hooked("soundlib.SoundManager.postRequestInfo", function() end, 1, twice)
check(twice.m[LOUD] == k, "a sound asked for twice is not scaled twice")
local ASKS = "soundlib.SoundVibrationBehavior.vibrationByTrigger"
local function shakes(thread) return hooked("soundlib.SoundVibrationManager.triggerVibration(System.UInt32, System.UInt32, soundlib.SoundVibrationManager.SideType, System.Single, System.Single)", function() end, thread) end
local seen = false
hooked(ASKS, function() seen = not shakes(1) end, 1, 0, two)
check(seen, "controller 1 still does not shake with it")
local first, second, third                      -- the game has several sounds going at once, each on its thread
hooked(ASKS, function() hooked(ASKS, function() first = shakes(1) second = shakes(2) end, 2, 0, two) end, 1, 0, one)
hooked(ASKS, function() hooked(ASKS, function() end, 2, 0, one) third = shakes(1) end, 1, 0, two)
check(first and not second and not third, "nor when both players fire at the same moment, and then it shakes with the shots of player 1")
check(next(feel.by) == nil, "nothing is left over")
mem[body1.a] = nil                               -- the body of player 1 is gone: a change of scene
check(not sound(gun2, body2).echo and errors == 0, "without a player 1 there is nothing to pass for")
mem[body1.a] = body1
for _ = 1, 10 do sound(gun1, body1) sound(gun2, body2) sound(gun2, body2, 555) end
local n1, n2 = 0, 0
for _, s in ipairs(logs) do n1, n2 = n1 + (s:find("shot of player 1 heard", 1, true) and 1 or 0), n2 + (s:find("shot of player 2 heard", 1, true) and 1 or 0) end
check(n1 == 6 and n2 == 6, "the report tells about the first six shots of each one")
feel.step() feel.step()
local places = 0
for _, s in ipairs(logs) do if s:find("sounds come out, listener", 1, true) then places = places + 1 end end
check(places == 8 and table.concat(logs, "\n"):find("listener 2: mask 4, user 0, kind 5, set 4f89faa7, device 15ca4c1b, number 15ca4c1b4f89faa7, active true", 1, true), "and once about where sounds come out")
check(feel.report():find("as loud as player 1: %d+ scaled, up to 60.0"), "and how many were made as loud")
---- the speaker of controller 2
local function frames(n) for _ = 1, n do C.n = C.n + 1 feel.step() end end
local PLACE = DRIVER + 0xDC0 + 3 * 0x30
C.play = false
frames(60)
check(#spoke == 0, "the speaker of controller 2 is not asked for before playing")
C.play = true
frames(60)
check(#spoke == 1 and spoke[1][1] == 3 and spoke[1][2] == 1 and spoke[1][3] == 0x4F89FAA7, "then it is, once: the listener that the game keeps for its user, with the settings of the other one")
check(sound(gun2, body2).m[0x8F] == 1 and #heard == 0, "until the engine has it, the sounds stay out of any controller")
wild[PLACE + 0x20] = 0x77
frames(30)
two, one = sound(gun2, body2), sound(gun1, body1)
check(two.m[0x8F] == 9 and one.m[0x8F] == 5, "then the shots of each one come out of its own controller")
ear = v3(3, 2, 1)
heard = {}
frames(5)
check(#heard == 5 and heard[5][1] == 3 and heard[5][2] == ear, "and it hears from the same place as the game, every frame")
check(files["re4coop_speaker.json"].trying == true, "the game could still close because of it")
frames(620)
check(files["re4coop_speaker.json"].trying == nil and files["re4coop_speaker.json"].version == 33, "ten seconds later it is known to be safe")
wild[PLACE + 0x20], heard = 0, {}
frames(30)
check(sound(gun2, body2).m[0x8F] == 1 and #spoke == 1, "without that controller it goes off, and nothing is asked for again")
wild[PLACE + 0x20] = 0x78
frames(30)
check(sound(gun2, body2).m[0x8F] == 9, "and it comes back with it, by the hand of the engine")
check(feel.report():find("in its own speaker 2;", 1, true), "the report counts them")
C.set.speaker = false
check(sound(gun2, body2).m[0x8F] == 1, "it can be turned off in the menu")
C.set.speaker = true
local function again(change)                     -- the same from the start, with something different
    outputs()
    spoke, files = {}, {}
    change()
    assert(load(block, "feel", "t", env))()
    feel = C.feel
    frames(90)
    return #spoke
end
check(again(function() files["re4coop_speaker.json"] = { version = 33, trying = true } end) == 0 and files["re4coop_speaker.json"].trying == nil, "if the game closed because of it, it is left out")
check(again(function() end) == 1, "but only once")
check(again(function() C.pad.calls.get_UserIndex = 2 end) == 1 and spoke[1][1] == 4 and spoke[1][2] == 2, "the controller of the third user of the console: the listener of that one")
check(again(function() C.pad.calls.get_UserIndex = 7 end) == 1 and spoke[1][1] == 3 and spoke[1][2] == 7, "the one of another user: the first without use")
check(again(function() C.pad.calls.get_UserIndex = 1 for n = 3, 7 do local r = DRIVER + 0xDC0 + n * 0x30 wild[r + 0x14], wild[r + 0x18] = 1, 0xFFFFFFFF end end) == 1 and spoke[1][1] == 3, "without use said in the other way that the engine has")
check(again(function() wild[PLACE + 0x18], wild[PLACE + 0x20] = 0x77, 0x77 end) == 1 and spoke[1][1] == 4 and spoke[1][2] == 1, "if the game has something there, another one")
check(again(function() for n = 3, 7 do wild[DRIVER + 0xDC0 + n * 0x30 + 0x18] = 0x77 end end) == 0, "and if it has something in all of them, none")
check(again(function() wild[PLACE + 0x14], wild[PLACE + 0x18], wild[PLACE + 0x20] = 5, 0x4F89FAA7, 0x77 end) == 0 and sound(gun2, body2).m[0x8F] == 9, "when the game itself has given that controller its speaker, it is the one")
check(again(function() C.pad.calls.get_UserIndex = 0 end) == 0, "two controllers of the same user have one speaker")
check(again(function() C.pad.calls.get_UserIndex = 1 wild[DRIVER + 0xDC0 + 2 * 0x30 + 0x20] = 0 end) == 0, "nothing is asked for until the one of controller 1 is there")
check(again(function() wild[DRIVER + 0xDC0 + 5 * 0x30 + 0xC] = 7 end) == 0, "nor if that memory is not what it should be")
wild[DRIVER + 0xDC0 + 5 * 0x30 + 0xC] = 32
C.p2 = nil
two = sound(gun2, body2)
check(not two.echo and intact(two, body2), "without player 2 nothing is touched")
check(errors == 0, "and nothing failed")
print("the sounds of player 2 work")
