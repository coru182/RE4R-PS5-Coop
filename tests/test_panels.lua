-- The panels of the game around the case of player 2, on their own: made, opened, told, brought to the middle of the half,
-- closed, and left out one by one if the game closes while they are being set up.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal twin = C.twin\nlocal pane = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local file, logs, writes, closed = nil, {}, 0, nil           -- what is on the disk stays between one start and the next
local function start(more)
    local W = { n = 0, made = {}, gone = 0, logs = logs }
    local O, at, mem = {}, 0x1000, {}
    O.__index = O
    local function obj(type, calls) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, f = {}, type = type, calls = calls or {} }, O) mem[at] = o return o end
    function O:read_qword(i) return self.m[i] or 0 end
    O.read_dword, O.read_byte, O.read_float = O.read_qword, O.read_qword, O.read_qword
    function O:write_qword(i, v) self.m[i] = v end
    O.write_dword, O.write_float, O.write_byte = O.write_qword, O.write_qword, O.write_qword
    function O:get_field(k) return self.f[k] end
    function O:set_field(k, v) self.f[k] = v end
    function O:add_ref() return self end
    function O:get_type_definition() local t = self.type return { get_full_name = function() return t end, is_a = function(_, n) return t == n or n == "chainsaw.GuiBehaviorBase" and t:find("GuiBehavior$") ~= nil or n == "via.gui.Control" and t == "via.gui.Panel" end } end
    function O:call(n, ...)
        local f = self.calls[n:match("^%.?[%w_]+")]
        if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
        if type(f) == "function" then return f(self, ...) end
        return f
    end
    W.obj = obj
    local function texture(x, y, w, h) return obj("via.gui.Texture", { get_GlobalPosition = function(o) return { x = 960 + (x + W.shift - 960) * 2 * W.k, y = 540 + (y - 540) * W.k } end, get_Size = { get_field = function(_, k) return k == "w" and w or h end }, get_ControlPoint = 0, get_Next = function(o) return o.next end }) end
    W.shift, W.k, W.screen = 0, 1, 0
    local function panel(...) local all = { ... } for i, o in ipairs(all) do o.next = all[i + 1] end return obj("via.gui.Panel", { get_Child = all[1] or false, get_Next = function(o) return o.next end }) end
    local KINDS = { [23] = "chainsaw.AcHudGuiBehavior", [51] = "chainsaw.GeneralGuideGuiBehavior", [99] = "chainsaw.WeaponShortcutRegistGuiBehavior" }
    local function make(k)
        if W.crash == k then closed = closed or file error("CLOSED") end
        if k == W.none then return nil end
        local go = obj("via.GameObject", { get_Valid = function(o) return not o.dead end })
        local t = { k = k, go = go, at = W.n, c = obj("controller", { updateProcess = function() W.updates = (W.updates or 0) + 1 end }) }
        local control = obj("via.gui.Panel", { get_Position = function() return { x = 960 + W.shift, y = 540, z = 0 } end, set_Position = function(_, v) W.shift = v.x - 960 end })
        local g = obj("via.gui.GUI", { get_RenderOutputID = function(o) return o.out or 1 end, set_RenderOutputID = function(o, v) o.out = v end, get_Ready = true, get_GameObject = obj("via.GameObject", { get_DrawSelf = true }) })
        local b
        b = obj(KINDS[k], { open = function(o) if W.crash == -k then error("CLOSED") end o.m[0x8C], o.opened = 0, W.n o.opens = (o.opens or 0) + 1 end, close = function(o, v) assert(v == false) if o.m[0x8C] < 5 then o.m[0x8C], o.closed = 5, W.n o.closes = (o.closes or 0) + 1 end end })
        b.m[0x8C], b.m[0xB0], b.m[0x7C] = 6, control.a, 45
        b.ready = W.n + (W.slow or 6)
        W.made[#W.made + 1] = k
        W[k] = { t = t, b = b, g = g, go = obj("via.GameObject", { get_Components = { get_elements = function() return { g, b } end } }) }
        return t
    end
    local C = { n = 0, bag = { on = false, n = 0 }, model = { usable = function() return true end, ready = function() return W.model ~= false end }, VERSION = "x",
        twin = { state = "on", NAMES = {}, PHASE = 0x8C, game = obj("table", { ContainsKey = function(_, k) return k ~= W.none end }), make = make, with = function(_, f, ...) return f(...) end,
            panels = function(t, f) local x = W[t.k] if W.n >= x.b.ready then x.b.m[0x70] = 1 f(x.go) end end } }
    local ring = { middle = function(t) local p, s = t:call("get_GlobalPosition"), t:call("get_Size") local w, h = s:get_field("w"), s:get_field("h") return p.x + w / 2, p.y + h / 2, w, h end }
    local env = setmetatable({ C = C, min = math.min, max = math.max, abs = math.abs, ring = ring, hud = { fit = function(g, k) W.k = k g.fits = (g.fits or 0) + 1 end },
        node = function(o, i) return mem[o:read_qword(i)] end, hold = function(o) return o end, comp = function(go, n) for _, x in ipairs(go:call("get_Components"):get_elements()) do if x.type == n then return x end end end,
        try = function(_, f, ...) return f(...) end, Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end },
        json = { load_file = function() return file and load("return " .. file)() end, dump_file = function(_, t)
            writes = writes + 1
            local s = {} for k, v in pairs(t.strikes) do s[#s + 1] = string.format("[%q] = %d", k, v) end
            file = string.format("{ version = %d, trying = %s, careful = %s, strikes = { %s } }", t.version, t.trying and string.format("%q", t.trying) or "nil", tostring(t.careful), table.concat(s, ", "))
        end },
        log = { info = function(s) logs[#logs + 1] = s end },
        sdk = { find_type_definition = function() return { get_method = function() return { call = function(_, _, go) go.dead = true W.gone = W.gone + 1 end } end } end } }, { __index = _G })
    for k, v in pairs(more or {}) do W[k] = v end
    assert(load(block, "panels", "t", env))()
    W.C, W.pane, W.panel, W.texture = C, C.pane, panel, texture
    function W.frame(n, f)                      -- some frames: the case asks for its panels, and then they are looked after
        for _ = 1, n or 1 do
            W.n, C.n = W.n + 1, C.n + 1
            for _, k in ipairs { 23, 51, 99 } do local x = W[k] if x and x.b.m[0x8C] == 0 and W.n - x.b.opened > 12 then x.b.m[0x8C] = 2 elseif x and x.b.m[0x8C] == 5 and W.n - x.b.closed > 12 then x.b.m[0x8C] = 6 end end
            if f then f() end
            C.pane.step()
        end
    end
    return W
end
local function trying() return file and file:match('trying = "([^"]*)"') end
---- the first time
local w = start()
local said = {}
local function ask(k, sign) return w.pane.show(k, sign or "a", function() said[#said + 1] = k .. " before" end, function(b, first) said[#said + 1] = k .. (first and " first" or " again") end) end
w.frame(200) check(#w.made == 0 and writes == 0, "nothing is made until the case is opened")
w.C.bag.on = true
w.frame(40, function() ask(23) ask(51) end) check(trying() == "23 51 99" and #w.made == 0 and not w.pane.up(23), "a note is left before anything else")
w.frame(30, function() ask(23) ask(51) end) check(table.concat(w.made, " ") == "23 51 99" and w[23].b.opens == 1 and w[51].b.opens == 1 and not w[99].b.opens, "they are made one after another, and opened when they are asked for")
check(table.concat(said, ", ") == "23 before, 23 first, 51 before, 51 first", "told before and after: " .. table.concat(said, ", "))
check(w.pane.up(23) and w.pane.up(51) and not w.pane.up(99) and w[23].g.out == 2 and w.k == 0.91 and w[23].g.fits > 5, "on the output of camera 2, with their size")
said = {} w.frame(1, function() ask(23, "b") ask(51) end) w.frame(5, function() ask(23, "b") ask(51) end) check(table.concat(said, ", ") == "23 again", "told again only when it changes")
w.frame(130, function() ask(23, "b") ask(51) end) check(w.pane.good[23] and w.pane.good[51] and not w.pane.good[99] and trying() == "23 51 99", "seen working; the note stays for the one that is missing")
---- the D-pad, which is not in the middle
local function places()
    return w.pane.show(99, "x", function() end, function(b, first, t)
        if first and not t.marks then w.pane.marks(t, { w.panel(w.panel(w.texture(1200, 500, 120, 60))), w.panel(w.texture(1600, 500, 120, 60)), w.panel(w.texture(1400, 350, 120, 60), w.texture(1400, 420, 120, 60)), w.panel(w.texture(1400, 650, 120, 60)) }) end
    end)
end
w.frame(60, function() ask(23, "b") ask(51) places() end)
local t = w.pane.list[99]
check(#t.marks == 5 and w[99].b.m[0x8C] == 2, "the places of the D-pad are found: " .. #t.marks)
check(math.abs(960 + (1460 + w.shift - 960) * 2 * w.k - 960) < 25, string.format("and brought to the middle of the half: moved %.0f", w.shift))
w.frame(20, function() ask(23, "b") ask(51) end) check(w[99].b.closes == 1 and w[99].b.m[0x8C] == 6 and w.pane.good[99] and not trying() and w[23].b.closes == nil, "it closes when it is not asked for, and then the note goes away")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(30) check(w[23].b.m[0x8C] == 6 and w[51].b.closes == 1 and not w.pane.up(23), "all of them close with the case")
local before = writes
w.C.bag.on = true w.frame(30, function() ask(23) ask(51) end) check(w[23].b.opens == 2 and writes == before and #w.made == 3, "the second time they are there at once, without notes")
w.frame(1, function() ask(23) ask(51) places() end) check(w[99].b.opens == 2, "also the D-pad")
w.pane.hidden = true w.frame(20, function() ask(23) end) check(w[23].b.m[0x8C] == 6 and not w.pane.up(23), "R3 puts them away") w.pane.hidden = nil
w.C.twin.state = "off" w.frame(1) check(w.gone == 3 and next(w.pane.list) == nil, "and they go away with player 2")
w.C.twin.state = "on" w.frame(40, function() ask(23) ask(51) end) check(#w.made == 6 and w.pane.up(23), "and come back")
check(w.pane.report():find("name and description on, opened 1 times", 1, true) ~= nil, "report: " .. w.pane.report())
---- too wide for the half
w = start() w.C.bag.on = true
w.frame(70, function() w.pane.show(99, "x", function() end, function(b, first, t) if first then w.pane.marks(t, { w.panel(w.texture(200, 500, 200, 60)), w.panel(w.texture(1520, 500, 200, 60)) }) end end) end)
check(w.k < 0.66 and w.k > 0.5, string.format("what is too wide is made smaller: %.2f", w.k))
---- the game closes while they are being set up
file = nil
w = start { crash = 51 } w.C.bag.on = true w.frame(60) file, closed = closed, nil check(trying() == "23 51 99", "(it closed)")
w = start() check(not trying() and logs[#logs]:find("one by one") and not logs[#logs]:find("%d"), "the next time they are tried one by one: " .. logs[#logs])
w.C.bag.on = true w.frame(100, function() ask(23) ask(51) end) check(table.concat(w.made, " ") == "23" and trying() == "23", "first one")
w.crash = 51 w.frame(80, function() ask(23) ask(51) end) check(w.pane.good[23] and trying() == "51", "then the next")
w.frame(60, function() ask(23) ask(51) end) file, closed = closed, nil check(trying() == "51", "(it closed again)")
w = start() check(logs[#logs]:find("left out this time"), "and the one that did it is left out: " .. logs[#logs])
w.C.bag.on = true w.frame(260, function() ask(23) ask(51) places() end) check(table.concat(w.made, " ") == "23 99" and w.pane.up(23) and not w.pane.up(51) and w.pane.report():find("buttons left out this time"), "the others are used: " .. w.pane.report())
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100) check(not trying(), "(closed by its player)")
w = start { crash = 51 } w.C.bag.on = true w.frame(400, function() ask(23) ask(51) places() end) file, closed = closed, nil check(trying() == "51", "(and once more)")
w = start() w.C.bag.on = true w.frame(260, function() ask(23) ask(51) places() end) w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100)
w = start() w.C.bag.on = true w.frame(260, function() ask(23) ask(51) places() end)
check(not w[51] and w.pane.up(23) and w.pane.up(99) and w.pane.report():find("buttons left out,"), "after two times, for good: " .. w.pane.report())
---- errors of the game do not close anything
file = nil
w = start { none = 99, slow = 400 } w.C.bag.on = true w.frame(330, function() ask(23) ask(51) end) check(not w.pane.up(23) and w.pane.fails[23] == 1 and w.pane.fails[99] == 3, "one that does not wake up is made again")
w = start { crash = -23 } w.C.bag.on = true w.frame(300, function() ask(23) ask(51) end) check(w.pane.fails[23] == 3 and not w.pane.up(23) and w.pane.up(51) and w.gone == 3, "one that cannot be opened is left out after three tries")
if os.getenv("SHOW") then for _, l in ipairs(logs) do print(l) end end
print("RESULT: the panels of the case work")
