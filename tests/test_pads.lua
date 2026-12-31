-- Which controller is the one of player 2, on its own, with a made-up console that gives and takes controllers as the game does:
-- each one goes to the first of its four users that has none, and player 1 plays with the first DualSense of those.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local SENSE, DUAL, PORTAL = 10, 8, 9
local TOUCH, OPTIONS, CROSS, L3, R3 = 65536, 32768, 32, 4096, 8192
local function make(calls) return setmetatable(calls, { __index = { call = function(o, n, ...) local f = o[n:match("^[%w_]+")] assert(f ~= nil, "not in the made-up game: " .. n) if type(f) == "function" then return f(o, ...) end return f end } }) end
local function list(t) return make { get_Count = #t, get_Item = function(_, i) return t[i + 1] end } end

local world
local function new()                            -- everything from the start: the console, the game and the script
    local w = { devs = {}, user = {}, links = {}, said = {}, logs = {}, news = {}, number = 28, joins = 0, reset = 0, still = 0 }
    world = w
    local function game1() for u = 0, 3 do local p = w.user[u] if p and p.kind == DUAL then return p end end return w.user[0] end
    w.game1 = game1                             -- the one the game takes for player 1
    function w.on(kind, who)                    -- one is turned on
        local p = make { get_DeviceKind = 1, get_Merged = false, get_AxisL = { x = 0, y = 0 }, get_AxisR = { x = 0, y = 0 } }
        p.kind, p.who, p.id, p.b, p.here = kind, who, w.number, 0, true
        p.get_DeviceKindDetails, p.get_UniqueId, p.get_UserIndex = kind, p.id, who
        p.get_Button = function(o) assert(o.here or w.still, "a controller that is off was asked") return o.b end
        p.setMotorPower = function(o, _, k) assert(o.here) o.power = k end
        w.number = w.number + 1
        w.devs[#w.devs + 1] = p
        for u = 0, 3 do if not w.user[u] then w.user[u] = p break end end
        return p
    end
    function w.off(p)                           -- and off
        p.here = false
        for i, q in ipairs(w.devs) do if q == p then table.remove(w.devs, i) break end end
        for u = 0, 3 do if w.user[u] == p then w.user[u] = nil end end
    end
    local device = {}
    for u = 0, 3 do device[u] = make { get_NativeDevice = function() return w.user[u] end, user = u } end
    local system = make {
        GetDeviceList = function(_, u) return list { device[u] } end,
        createDevice = function() error("they all exist from the start") end,
        linkDevice = function(_, u, p)
            for k = 0, 3 do assert(not p or k == u or w.user[k] ~= p, "one controller for two users at once") end
            w.user[u], w.links[#w.links + 1] = p, u .. "<-" .. (p and p.id or "none")
            if w.stubborn then w.user[u] = w.stubborn end
            return true
        end }
    local C = { n = 0, play = true, set = {}, build = 10 }
    w.C = C
    C.feel = { glow = { off = function() w.reset = w.reset + 1 end }, loosen = function() end, loud = { mouth = {} } }
    C.board = { say = function(t) if t then w.said[#w.said + 1] = t.en end end }
    C.one, C.two, C.twin = {}, {}, {}
    local text = "local C, sdk, single, hold, addr, log, try, abs, PAD, os, seen, go_to = ...\nlocal S = { stage = 'idle', tries = 0 }\nlocal function leave() C.wanted = false end\n"
        .. part("local pads = (function()", "\nend)()\n", "\nend)()\n")
        .. part("function C.toggle()", "\nlocal function spawn_step()")
        .. "\nlocal prev = 0\nlocal function dead(v) return abs(v) < 0.18 and 0 or v end\n"
        .. part("local function control()", "    local use = C.use_bit", "    seen(down)\nend\nreturn pads, control")
    local sdk = { find_type_definition = function(n) return n end, call_native_func = function(_, _, n) assert(n == "get_ConnectingDevices") return list(w.devs) end }
    local pads, control = assert(load(text))(C, sdk, function(n) return assert(n == "share.hid.DeviceSystem" and system) end, function(o) return o end, function(o) return o end,
        { info = function(s) w.logs[#w.logs + 1] = s end }, function(_, f, ...) return f(...) end, math.abs, { TOUCH = TOUCH, OPTIONS = OPTIONS }, { clock = function() return C.n / 60 end },
        function(down) if down ~= 0 then w.news[#w.news + 1] = down end end, function() end)
    function w.run(n)
        for _ = 1, n or 31 do
            C.n = C.n + 1
            if C.n % 30 == 0 then pads() end
            w.still = C.n % 30 ~= 0             -- between one look and the next, one that was turned off is still asked: as always
            if C.hands.spare[1] then C.hands.step() end
            control()
        end
    end
    function w.press(p, b, n) p.b = b w.run(n or 3) p.b = 0 w.run(2) end
    function w.combo(p) if C.n < 30 then w.run() end p.b = TOUCH w.run(3) p.b = TOUCH | OPTIONS w.run(3) p.b = 0 w.run(2) end
    function w.two() return C.pad end
    function w.told(s) for _, l in ipairs(w.logs) do if l:find(s, 1, true) then return true end end end
    function w.has(...) local t = { ... } for u = 0, 3 do if (w.user[u] or nil) ~= (t[u + 1] or nil) then return false end end return true end       -- what each user of the game has
    return w
end
local function right(w, a, b, what)             -- each one with its own, for the script and for the game
    w.run()
    check(w.C.pad1 == a and w.C.pad == b and w.game1() == a and (not w.C.wanted or w.user[1] == b and w.C.dev and w.C.dev.user == 1), what)
end

---- the usual: two controllers
local w = new()
local a, b = w.on(DUAL, 0), w.on(DUAL, 1)
right(w, a, b, "two controllers: the first and the second") check(#w.links == 0 and w.told("connected 28, 29; user 1 has 28 (1 devices), user 2 has 29 (1 devices)"), "and nothing is touched")
w.combo(a) check(not w.C.wanted, "the first one does not bring player 2") w.combo(b) check(w.C.wanted, "the second one does") right(w, a, b, "in, each one keeps its own") check(#w.links == 0, "and the game is left as it was")
w.press(b, CROSS) check(w.news[#w.news] == CROSS and w.C.hands.used == w.C.n - 2 - 0 or w.C.n - w.C.hands.used < 5, "its buttons are its own") w.run(120) w.combo(b) check(not w.C.wanted, "and with it, it leaves")
w = new() a, b = w.on(DUAL, 0), w.on(DUAL, 1) w.user[1] = nil right(w, a, b, "the game had given the second to nobody") check(#w.links == 0, "alone, that stays") w.combo(b) right(w, a, b, "player 2 comes in: now it is given") check(table.concat(w.links, " ") == "1<-29", "once and nothing else: " .. table.concat(w.links, " "))

---- the ones of the headset are turned on
w = new()
local s
a, s, b = w.on(DUAL, 0), w.on(SENSE, 0), w.on(DUAL, 1)
right(w, a, b, "with the ones of the headset in the middle, the second one is the other DualSense") check(#w.links == 0 and w.told("29 is a PS VR2 Sense of user 0, not for playing"), "and the report says what each one is")
w.combo(b) check(w.C.wanted, "it brings player 2") right(w, a, b, "and plays with it") check(w.has(a, b, s), "the game has each one in its place: " .. table.concat(w.links, " "))
w.off(s) w.run(90) right(w, a, b, "the headset is turned off: nothing changes") s = w.on(SENSE, 0) w.run(90) right(w, a, b, "and on again")
w = new() s, a, b = w.on(SENSE, 0), w.on(DUAL, 0), w.on(DUAL, 1)
right(w, a, b, "the headset first: player 1 has the first DualSense, as for the game") w.combo(b) right(w, a, b, "and player 2 the other") check(w.has(a, b, s), "each one in its place: " .. table.concat(w.links, " "))
w = new() a, b, s = w.on(DUAL, 0), w.on(DUAL, 1), w.on(SENSE, 0) w.combo(b) check(w.C.wanted, "in") right(w, a, b, "the headset last") check(#w.links == 0, "nothing to touch")
w = new() a, s = w.on(DUAL, 0), w.on(SENSE, 0) right(w, a, nil, "with only the ones of the headset there is no second controller") w.C.toggle() check(not w.C.wanted and w.said[#w.said]:find("PS VR2"), "and it says why: " .. tostring(w.said[#w.said]))
w = new() a = w.on(DUAL, 0) w.run() w.C.toggle() check(w.said[#w.said] == "There is no second controller", "without them, as always")

---- turned off and on in the middle of the game
w = new() a, b = w.on(DUAL, 0), w.on(DUAL, 1) w.combo(b) check(w.C.wanted, "in") right(w, a, b, "each one with its own")
w.off(b) w.run(90) check(not w.C.pad and w.C.wanted and w.C.pad1 == a, "player 2 turns its controller off: it waits") b = w.on(DUAL, 1) right(w, a, b, "on again, it is the same one with another number") check(#w.links == 0, "the game had already given it")
w.off(a) w.run(90) check(w.C.pad == b, "player 1 turns its own off: player 2 keeps its own") a = w.on(DUAL, 0) right(w, a, b, "and player 1 gets back the one it had")
w.off(a) w.off(b) w.run(90) b = w.on(DUAL, 1) w.run() check(w.C.pad == b and w.C.pad1 == nil and w.user[1] == b and not w.user[0], "both off, and the one of player 2 comes back first: it is still the one of player 2") a = w.on(DUAL, 0) right(w, a, b, "and then the one of player 1")
s = w.on(SENSE, 0) w.off(b) w.run(90) check(not w.C.pad, "the one of player 2 is off and the headset is on: that one does not take its place") b = w.on(DUAL, 1) right(w, a, b, "it comes back") check(w.user[1] == b and w.user[2] == s or w.has(a, b, s), "each one in its place")

w = new() a, b = w.on(DUAL, 0), w.on(DUAL, 1) w.combo(b) w.off(a) s = w.on(SENSE, 0) w.run() check(w.user[0] == s and w.C.pad1 == nil and w.C.pad == b, "the one of player 1 is off and the headset gets its place") a = w.on(DUAL, 0) right(w, a, b, "it comes back and gets its place back") check(w.has(a, b, s), "each one in its place")

---- three DualSense
w = new() a, b = w.on(DUAL, 0), w.on(DUAL, 1)
local c = w.on(DUAL, 2)
right(w, a, b, "with three, the second is the one the game says") check(#w.C.hands.spare == 1, "and there is one more") w.combo(c) check(w.C.wanted, "somebody asks to come in with the third: it does") right(w, a, c, "and it is the one of player 2") check(w.has(a, c, b), "each one in its place: " .. table.concat(w.links, " "))
w.press(c, CROSS) w.combo(b) check(w.C.wanted and w.C.pad == c, "the other one cannot take its place while it is played") w.run(2000) w.combo(b) check(w.C.wanted and w.C.pad == b, "after half a minute without being touched, it can, and player 2 does not leave") right(w, a, b, "and it is given")
w.run(120) w.combo(b) check(not w.C.wanted, "it leaves with that one") w.run(120) w.combo(c) check(w.C.wanted and w.C.pad == c, "and comes in with the other")
w = new() a, b, c = w.on(DUAL, 0), w.on(DUAL, 1), w.on(DUAL, 2) w.run() w.C.toggle() check(w.C.wanted and w.C.pad == b, "player 1 brings player 2 from the menu: the second one") w.run(60) w.news = {}
c.b = CROSS w.run(3) check(w.C.pad == c and #w.news == 0, "nobody has it in their hands: the first one that is touched is the one of player 2, and that press is not an order") c.b = 0 right(w, a, c, "and it is given") check(w.reset > 0, "the light of the other goes back to normal")
w.press(c, CROSS) check(w.news[#w.news] == CROSS, "the next press is") w.press(b, CROSS) check(w.C.pad == c, "and the other one does nothing now")
w = new() a, b, c = w.on(DUAL, 0), w.on(DUAL, 1), w.on(DUAL, 2) w.run() w.press(b, CROSS) w.C.toggle() w.run(3) w.press(c, CROSS) check(w.C.pad == c, "the second one had been touched before: it does not matter")
w = new() a, b, c = w.on(DUAL, 0), w.on(DUAL, 0), w.on(DUAL, 1) right(w, a, c, "one more of the same user of the console: the one of another user comes first")
w = new() a, b = w.on(DUAL, 0), w.on(DUAL, 0) w.combo(b) right(w, a, b, "two of the same user of the console") w.off(b) w.run(60) b = w.on(DUAL, 0) right(w, a, b, "and turned off and on")

---- from far away, and somebody else who gives them too
w = new() a, b = w.on(DUAL, 0), w.on(PORTAL, 1) w.combo(b) right(w, a, b, "one that plays from far away")
w = new() a, b = w.on(DUAL, 0), w.on(DUAL, 1) w.user[1] = nil w.combo(b) w.stubborn = a w.user[1] = nil w.links = {} w.C.links = 0 w.run(60 * 50) check(#w.links <= 6, "if the game undoes it, it is not all the time: " .. #w.links) w.stubborn = nil w.run(60 * 30) w.user[1] = nil w.run(60 * 61) w.user[0] = a right(w, a, b, "and later it is tried again")
print("RESULT: the controllers are right")
