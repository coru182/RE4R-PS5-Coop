-- The panels of the game around the case of player 2, on their own: made, opened, told, brought to the middle of the half,
-- closed, and left out one by one if the game closes while they are being set up.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal twin = C.twin\nlocal pane = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local menus = src:sub(src:find("local MENUS = {", 1, true), select(2, src:find("return open ~= nil\nend", 1, true))) .. " return menu_open"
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
    ---- the game counts how many of each kind are open: when one opens, once it is closed, and when one goes away open
    local hooks, table_of, data, manager = {}, obj("array"), obj("count"), nil
    local function kind(k) local x = mem[table_of.m[0x20 + k * 8] or 0] if not x then x = obj("kind") x.m[0x10] = k table_of.m[0x20 + k * 8] = x.a end return x end
    function W.count(k, by) local x = kind(k) x.m[0x18] = (x.m[0x18] or 0) + (by or 0) return x.m[0x18] end
    manager = obj("chainsaw.GuiManager", { isOpenGui = function(_, k, out) assert(out == 2) return W.count(k) > 0 end })
    manager.m[0x18], data.m[0x20] = data.a, table_of.a
    local function told(name, b) local h = hooks[name] return h and h({ 0x77, b.a }) == "skip" end
    local function opened(b) if not told("<onInstantiated>b__204_0", b) then W.count(b.k, 1) end end
    local function shut(b) if not told("<onInstantiated>b__204_1", b) then W.count(b.k, -1) end end
    local function destroyed(go) for _, k in ipairs { 23, 51, 22, 99 } do local x = W[k] if x and x.t.go == go then told("onDestroy", x.b) if x.b.m[0x8C] ~= 6 then W.count(k, -1) end end end end
    local KINDS = { [22] = "chainsaw.AcCommandMenuGuiBehavior", [23] = "chainsaw.AcHudGuiBehavior", [51] = "chainsaw.GeneralGuideGuiBehavior", [99] = "chainsaw.WeaponShortcutRegistGuiBehavior" }
    local function make(k)
        if W.crash == k then closed = closed or file error("CLOSED") end
        if k == W.none then return nil end
        local go = obj("via.GameObject", { get_Valid = function(o) return not o.dead end })
        local t = { k = k, go = go, at = W.n, c = obj("controller", { updateProcess = function() W.updates = (W.updates or 0) + 1 end }) }
        local control = obj("via.gui.Panel", { get_Position = function() return { x = 960 + W.shift, y = 540, z = 0 } end, set_Position = function(_, v) W.shift = v.x - 960 end })
        local place = obj("via.Transform", { get_LocalScale = function(o) return o.s or { x = 0.1, y = 0.1, z = 0.1 } end, get_Position = { x = 0, y = 0, z = 0 }, get_Rotation = { x = 0, y = 0, z = 0, w = 1 } })
        local body = obj("via.GameObject", { get_DrawSelf = function(o) return not o.dark end, set_DrawSelf = function(o, v) assert(type(v) == "boolean") o.dark = not v o.turns = (o.turns or 0) + 1 end, get_Transform = place })
        local view = obj("via.gui.View", { get_ViewType = W.flat and 0 or 1 }) view.m[0x1D1] = 0x44045 | 0x400
        local g = obj("via.gui.GUI", { get_RenderOutputID = function(o) return o.out or 1 end, set_RenderOutputID = function(o, v) o.out = v end, get_Ready = true, get_GameObject = body, get_View = view })
        local b
        b = obj(KINDS[k], { open = function(o) if W.crash == -k then error("CLOSED") end o.m[0x8C], o.opened = 0, W.n o.opens = (o.opens or 0) + 1 opened(o) end, close = function(o, v) assert(v == false) if o.m[0x8C] < 5 then o.m[0x8C], o.closed = 5, W.n o.closes = (o.closes or 0) + 1 end end })
        b.m[0x8C], b.m[0xB0], b.m[0x7C], b.k = 6, control.a, 45, k
        local root = obj("via.gui.Panel", { get_Position = function(o) return o.p or { x = 0, y = 0, z = 0 } end, set_Position = function(o, v) o.p = v end, get_PlayState = "COMMAND" })
        if k == 22 then
            local far, bg, all, switch = obj("params", {}), obj("params", { getData = function(_, mode) if mode == 3 then return nil end local d = obj("params", {}) d.m[0x14], d.m[0x18], d.m[0x1C] = mode == 2 and 560 or 300, mode == 2 and 90 or 60, 20 return d end }), obj("params", {}), obj("panel", {})
            far.m[0x40], far.m[0x44], bg.m[0x14], switch.m[0x10] = 0.03, 0.02, 44, root.a
            all.m[0x10], all.m[0x18], b.m[0x200], b.m[0x210], b.m[0x208], b.m[0x218] = bg.a, far.a, all.a, switch.a, switch.a, not W.bare and switch.a or 0
        end
        b.ready = W.n + (W.slow or 6)
        W.made[#W.made + 1] = k
        W[k] = { t = t, b = b, g = g, body = body, view = view, root = root, place = place, go = obj("via.GameObject", { get_Components = { get_elements = function() return { g, b } end } }) }
        return t
    end
    local C = { n = 0, bag = { on = false, n = 0 }, armed = true, play = true, model = { usable = function() return true end, ready = function() return W.model ~= false end, settled = function() return W.settled == true end,
            beside = function(tr, turned, size, r, c, dx, dy)               -- the case: cells of 50 pixels, the first one at 1190, 250
                assert(size == 0.1 and (tr == nil or tr.type == "via.Transform"))
                if tr then W.stood = (W.stood or 0) + 1 tr.turned = turned end
                return 1190 + c * 50 + dx * 900, 250 + r * 50 - dy * 900, 900
            end }, VERSION = "x",
        twin = { state = "on", NAMES = {}, PHASE = 0x8C, game = obj("table", { ContainsKey = function(_, k) return k ~= W.none end }), make = make, with = function(_, f, ...) return f(...) end,
            panels = function(t, f) local x = W[t.k] if W.n >= x.b.ready then x.b.m[0x70] = 1 f(x.go) end end } }
    local ring = { middle = function(t) local p, s = t:call("get_GlobalPosition"), t:call("get_Size") local w, h = s:get_field("w"), s:get_field("h") return p.x + w / 2, p.y + h / 2, w, h end }
    local env = setmetatable({ cam = { on = true }, single = function(n) assert(n == "chainsaw.GuiManager") return manager end, addr = function(o) return o and o.a or 0 end, vec = function(p) return p.x .. " " .. p.y .. " " .. p.z end, C = C, min = math.min, max = math.max, abs = math.abs, ring = ring, hud = { fit = function(g, k) W.k = k g.fits = (g.fits or 0) + 1 end },
        node = function(o, i) return mem[o:read_qword(i)] end, hold = function(o) return o end, comp = function(go, n) for _, x in ipairs(go:call("get_Components"):get_elements()) do if x.type == n then return x end end end,
        try = function(_, f, ...) return f(...) end, Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end },
        json = { load_file = function() return file and load("return " .. file)() end, dump_file = function(_, t)
            writes = writes + 1
            local s = {} for k, v in pairs(t.strikes) do s[#s + 1] = string.format("[%q] = %d", k, v) end
            file = string.format("{ version = %d, trying = %s, list = %s, careful = %s, strikes = { %s } }", t.version, t.trying and string.format("%q", t.trying) or "nil", t.list and string.format("%q", t.list) or "nil", tostring(t.careful), table.concat(s, ", "))
        end },
        log = { info = function(s) logs[#logs + 1] = s end },
        sdk = { hook = function(m, pre) hooks[m.name] = pre end, to_int64 = function(v) return v end, to_managed_object = function(v) return mem[v] end, PreHookResult = { SKIP_ORIGINAL = "skip" },
            find_type_definition = function(t) return { get_method = function(_, n)
                if t == "chainsaw.GuiBehaviorBase" then return not (W.counted and n:find("^<")) and { name = n } or nil end
                return { call = function(_, _, go) go.dead = true W.gone = W.gone + 1 destroyed(go) end }
            end } end } }, { __index = _G })
    for k, v in pairs(more or {}) do W[k] = v end
    assert(load(block, "panels", "t", env))()
    W.C, W.pane, W.panel, W.texture = C, C.pane, panel, texture
    W.menu_open = assert(load(menus, "menus", "t", env))()
    W.menu_open()
    function W.frame(n, f)                      -- some frames: the case asks for its panels, and then they are looked after
        for _ = 1, n or 1 do
            W.n, C.n = W.n + 1, C.n + 1
            for _, k in ipairs { 23, 51, 22, 99 } do local x = W[k] if x and x.b.m[0x8C] == 0 and W.n - x.b.opened > 12 then x.b.m[0x8C] = 2 elseif x and x.b.m[0x8C] == 5 and W.n - x.b.closed > 12 then x.b.m[0x8C] = 6 shut(x.b) end end
            if f then f() end
            C.pane.step()
        end
    end
    return W
end
local function trying() return file and file:match('trying = "([^"]*)"') end
local function listing() return file and file:match('list = "([^"]*)"') end
---- the first time
local w = start()
local said = {}
local function ask(k, sign) return w.pane.show(k, sign or "a", function() said[#said + 1] = k .. " before" end, function(b, first) said[#said + 1] = k .. (first and " first" or " again") end) end
w.frame(200) check(#w.made == 0 and writes == 0, "nothing is made until the case is opened")
w.C.bag.on = true
w.frame(40, function() ask(23) ask(51) end) check(trying() == "23 51 22 99" and #w.made == 0 and not w.pane.up(23), "a note is left before anything else")
w.frame(30, function() ask(23) ask(51) end) check(table.concat(w.made, " ") == "23 51 22 99" and w[23].b.opens == 1 and w[51].b.opens == 1 and not w[99].b.opens, "they are made one after another, and opened when they are asked for")
check(table.concat(said, ", ") == "23 before, 23 first, 51 before, 51 first", "told before and after: " .. table.concat(said, ", "))
check(w.pane.up(23) and w.pane.up(51) and not w.pane.up(99) and w[23].g.out == 2 and w.k == 0.91 and w[23].g.fits > 5, "on the output of camera 2, with their size")
said = {} w.frame(1, function() ask(23, "b") ask(51) end) w.frame(5, function() ask(23, "b") ask(51) end) check(table.concat(said, ", ") == "23 again", "told again only when it changes")
w.frame(130, function() ask(23, "b") ask(51) end) check(w.pane.good[23] and w.pane.good[51] and not w.pane.good[99] and trying() == "23 51 22 99", "seen working; the note stays for the one that is missing")
---- the D-pad, which is not in the middle
local function places()
    return w.pane.show(99, "x", function() end, function(b, first, t)
        if first and not t.marks then w.pane.marks(t, { w.panel(w.panel(w.texture(1200, 500, 120, 60))), w.panel(w.texture(1600, 500, 120, 60)), w.panel(w.texture(1400, 350, 120, 60), w.texture(1400, 420, 120, 60)), w.panel(w.texture(1400, 650, 120, 60)) }) end
    end)
end
---- the options of a thing, which stand in the world
local function menu(m)                          -- told as the case does it
    return w.pane.show(22, m and m.sign or "", function() end, function(b, first, t)
        if first then t.menu, t.left = nil, nil end
        if not m then if t.menu then t.menu, t.left = nil, w.C.n end t.idle = true return end
        if m.k then w.pane.first(m.k) end
        if t.menu ~= m then w.pane.stand.use(t, m.k or 1, m.n, m.e) t.menu, t.idle, t.came = m, nil, w.C.n end
    end), m and m.k and w.pane.up(22) and w.pane.seen(m.k)
end
local function with(m, n) w.frame(n, function() ask(23, "b") ask(51) menu(m) end) return w[22].root.p or { x = 0, y = 0 } end
local function at(r, c, wide, n) return { sign = r .. " " .. c, n = n or 4, e = { r = r, c = c, w = wide or 1, h = 1 } } end
check(w[23].b.m[0x8C] == 2 and w.count(23) == 0 and w.count(51) == 0 and w.pane.kept_out == 2, "the game does not count them as open")
with(nil, 40) check(w.pane.up(22) and w[22].b.m[0x8C] == 2 and w[22].body.dark and not w.stood and (w.pane.list[22].shown or 0) == 0, "without a menu they wait out of sight")
check(w[22].view.m[0x1D1] == 0x44045, "without a camera of their own")
local m = at(1, 2, 2)
with(m, 1) check(w[22].body.dark, "not seen until they are full")
check(not w.menu_open() and w.count(22) == 0, "with the options of player 2 on the screen, nobody is in a menu")
w.count(22, 1) check(w.menu_open(), "with those of player 1, player 1 is") w.count(22, -1) check(not w.menu_open(), "until they are closed")
local before
local p = with(m, 4) check(not w[22].body.dark and w.stood >= 3 and w.pane.list[22].side == 0 and p.x == 0 and p.y == 0, "and then to the right of the thing")
with(at(1, 9, 2), 4) p = w[22].root.p or p check(w.pane.list[22].side == 1 and p.x == 0, "to its left where there is no room")
p = with(at(8, 2), 4) check(math.abs(250 + 400 - 18 + p.y * 0.9 + (60 + 4 * 44) * 0.9 - 776) < 1 and p.x == 0, string.format("and never over what is written under the case: moved %.0f", p.y))
w.pane.list[22].sizes[1][1] = 800 p = with(at(2, 8, 4), 4) check(w.pane.list[22].side == 0 and math.abs(1190 + 11 * 50 + 27 + (p.x + 800) * 0.9 - 1908) < 1, string.format("what fits on neither side is moved: %.0f", p.x)) w.pane.list[22].sizes[1][1] = 320
with(m, 1) with(nil, 10) check(not w[22].body.dark, "it has time to go away") with(nil, 15) check(w[22].body.dark, "and then it is not there")
check(not w.pane.good[22], "not proven yet") with(m, 120) check(w.pane.good[22] and trying() == "23 51 22 99", "seen working")
---- the lists that some of them open, on the same panel
local function list(k, r, c, n) local l = at(r, c, 1, n) l.k, l.sign = k, k .. " " .. l.sign return l end
check(w.pane.list[22].sizes[2][1] == 580 and w.pane.list[22].sizes[3][1] == 320, "as wide as each of them is; as the options if the game does not say")
p = with(list(2, 1, 3, 5), 5) check(w.pane.list[22].wide == 580 and w.pane.list[22].high == 90 and w.pane.list[22].side == 0 and listing() == "2" and trying() == "23 51 22 99", "what can be made has a note of its own")
p = with(list(2, 7, 9, 6), 5) check(w.pane.list[22].side == 1 and math.abs(250 + 350 - 18 + p.y * 0.9 + (90 + 6 * 44) * 0.9 - 776) < 1, string.format("it is placed with its own size: moved %.0f", p.y))
with(list(2, 7, 9, 6), 40) check(listing() == "2" and not w.pane.proven[2], "(not proven yet)") with(m, 100) check(not listing(), "the note goes away when it has been closed")
with(list(2, 7, 9, 6), 50) check(w.pane.proven[2] and not listing(), "and when it has been seen for a while") before = writes with(list(2, 1, 3, 5), 20) check(writes == before, "it is not written again")
with(list(3, 1, 3, 2), 20) check(listing() == "3" and w.pane.list[22].high == 60, "the parts have another one")
check(w.pane.report():find("list of recipes on", 1, true) and w.pane.report():find("list of parts seen", 1, true), "report: " .. w.pane.report():match("list of.*"))
with(m, 100)
w.model = false with(m, 2) check(w[22].body.dark, "never without the case") w.model = nil with(m, 5) check(not w[22].body.dark, "back with it")
w.frame(60, function() ask(23, "b") ask(51) places() end)
local t = w.pane.list[99]
check(#t.marks == 5 and w[99].b.m[0x8C] == 2, "the places of the D-pad are found: " .. #t.marks)
check(math.abs(960 + (1460 + w.shift - 960) * 2 * w.k - 960) < 25, string.format("and brought to the middle of the half: moved %.0f", w.shift))
local closes = w[23].b.closes
w.frame(20, function() ask(23, "b") ask(51) end) check(w[99].b.closes == 1 and w[99].b.m[0x8C] == 6 and w.pane.good[99] and not trying() and w[23].b.closes == closes, "it closes when it is not asked for, and then the note goes away")
with(m, 20) check(not w[22].body.dark, "(open once more)")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(2) check(w[22].body.dark, "they go at once with the case")
w.frame(30) check(w[22].b.m[0x8C] == 6 and w[23].b.m[0x8C] == 6 and w[51].b.closes >= 1 and not w.pane.up(23), "all of them close with the case")
local times before, times = writes, { w[23].b.opens, w[99].b.opens }
w.C.bag.on = true w.frame(30, function() ask(23) ask(51) end) check(w[23].b.opens == times[1] + 1 and writes == before and #w.made == 4, "the second time they are there at once, without notes")
w.frame(1, function() ask(23) ask(51) places() end) check(w[99].b.opens == times[2] + 1, "also the D-pad")
w.pane.hidden = true w.frame(20, function() ask(23) end) check(w[23].b.m[0x8C] == 6 and not w.pane.up(23), "R3 puts them away") w.pane.hidden = nil
local out = w.pane.kept_out
w.C.twin.state = "off" w.frame(1) check(w.gone == 4 and next(w.pane.list) == nil and next(w.pane.own) == nil, "and they go away with player 2")
for _, k in ipairs { 22, 23, 51, 99 } do check(w.count(k) == 0, "the count of the game is as it was: " .. k) end
w.C.twin.state = "on" w.frame(40, function() ask(23) ask(51) end) check(#w.made == 8 and w.pane.up(23), "and come back")
check(w.pane.report():find("name and description on, opened 1 times", 1, true) ~= nil, "report: " .. w.pane.report())
---- the game would count them all the same
file = nil w = start { counted = true } w.C.bag.on = true
w.frame(120, function() ask(23) ask(51) menu(at(1, 2)) end) check(w.count(22) == 1 and w.pane.alone(22) and not w.menu_open() and w.pane.kept_out == 0, "if they are counted, the only one is not a menu of player 1")
w.count(22, 1) check(not w.pane.alone(22) and w.menu_open(), "two of them are") w.count(22, -1) check(not w.menu_open(), "(one again)")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(40) check(w.count(22) == 0 and not w.pane.alone(22), "none") w.count(22, 1) check(w.menu_open(), "and the one of player 1 is seen right away")
---- made before the case is opened
file = nil w = start() w.frame(200) check(#w.made == 0, "not until the case itself is ready")
w.settled = true w.frame(10) check(trying() == "23 51 22 99" and #w.made == 0, "with the note first") w.frame(60) check(#w.made == 4 and not w[23].b.opens, "then all of them are made, and none is opened")
w.frame(60) check(not trying(), "nothing happened: the note goes away") local ups = w.updates w.frame(100) check(w.updates - ups <= 40 and #w.made == 4, "while they wait there is little to do: " .. w.updates - ups)
w.C.bag.on = true w.frame(1, function() ask(23) ask(51) menu(at(1, 2)) places() end)
check(w[23].b.opens == 1 and w[51].b.opens == 1 and w[22].b.opens == 1 and w[99].b.opens == 1 and trying() == "23 51 22 99", "all of them open in the same frame as the case, with a note again")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100) check(not trying() and w[22].b.m[0x8C] == 6, "(closed)")
w = start { settled = true } w.frame(40) check(#w.made == 4, "where it all worked the last time there is nothing to wait for")
file = nil w = start { settled = true } w.frame(48) check(#w.made > 0 and trying(), "(half way)") w.C.menu = true w.frame(2) check(not trying(), "a menu in the middle: no note is left") w.C.menu = nil w.frame(120) check(#w.made == 4 and not trying(), "and then the rest")
file = nil w = start { settled = true, crash = 22 } w.frame(90) file, closed = closed, nil check(trying() == "23 51 22 99", "(it closed while they were being made)")
w = start { settled = true } w.frame(700) check(table.concat(w.made, " ") == "23 51 22 99" and not trying(), "the next time one by one, also before they are needed")
---- too wide for the half
file = nil
w = start() w.C.bag.on = true
w.frame(70, function() w.pane.show(99, "x", function() end, function(b, first, t) if first then w.pane.marks(t, { w.panel(w.texture(200, 500, 200, 60)), w.panel(w.texture(1520, 500, 200, 60)) }) end end) end)
check(w.k < 0.66 and w.k > 0.5, string.format("what is too wide is made smaller: %.2f", w.k))
---- the game closes while they are being set up
file = nil
w = start { crash = 51 } w.C.bag.on = true w.frame(60) file, closed = closed, nil check(trying() == "23 51 22 99", "(it closed)")
w = start() check(not trying() and logs[#logs]:find("one by one") and not logs[#logs]:find("%d"), "the next time they are tried one by one: " .. logs[#logs])
w.C.bag.on = true w.frame(100, function() ask(23) ask(51) end) check(table.concat(w.made, " ") == "23" and trying() == "23", "first one")
w.crash = 51 w.frame(80, function() ask(23) ask(51) end) check(w.pane.good[23] and trying() == "51", "then the next")
w.frame(60, function() ask(23) ask(51) end) file, closed = closed, nil check(trying() == "51", "(it closed again)")
w = start() check(logs[#logs]:find("left out this time"), "and the one that did it is left out: " .. logs[#logs])
w.C.bag.on = true w.frame(520, function() ask(23) ask(51) menu(m) places() end) check(table.concat(w.made, " ") == "23 22 99" and w.pane.up(23) and not w.pane.up(51) and w.pane.report():find("buttons left out this time"), "the others are used: " .. w.pane.report())
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100) check(not trying(), "(closed by its player)")
w = start { crash = 51 } w.C.bag.on = true w.frame(400, function() ask(23) ask(51) places() end) file, closed = closed, nil check(trying() == "51", "(and once more)")
w = start() w.C.bag.on = true w.frame(520, function() ask(23) ask(51) menu(m) places() end) w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100)
w = start() w.C.bag.on = true w.frame(520, function() ask(23) ask(51) menu(m) places() end)
check(not w[51] and w.pane.up(23) and w.pane.up(99) and w.pane.report():find("buttons left out,"), "after two times, for good: " .. w.pane.report())
---- it closes with one of the lists on the screen
file = nil
local function crash(k) w = start() w.C.bag.on = true w.frame(200, function() ask(23) ask(51) menu(m) end) w.frame(20, function() ask(23) ask(51) menu(at(1, 2)) end) check(w.pane.can(2) and w.pane.can(3), "(both lists can be used)") w.frame(10, function() ask(23) ask(51) menu(list(k, 1, 3, 5)) end) end
crash(3) check(listing() == "3" and trying() == "23 51 22 99", "(it closed with the parts)")
w = start() check(not listing() and not trying() and logs[#logs]:find("original lists") and not w.pane.can(3) and w.pane.can(2) and w.pane.can(1), "that list is left out this time, and nothing else: " .. logs[#logs])
w.C.bag.on = true w.frame(60, function() ask(23) ask(51) menu(m) end) check(table.concat(w.made, " ") == "23 51 22 99", "the panels are made as always")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100)
crash(3) w = start() check(not w.pane.can(3), "(and again)") w = start() check(not w.pane.can(3) and w.pane.can(2), "after two times, for good")
w.pane.miss(2, "made up") w.pane.miss(2, "made up") check(w.pane.can(2), "an error in one of them: it is tried again") w.pane.miss(2, "made up") check(not w.pane.can(2) and w.pane.can(1), "three times, and it is drawn here; the options stay")
---- errors of the game do not close anything
file = nil
for _, k in ipairs { "flat", "bare" } do
    file = nil w = start { [k] = true } w.C.bag.on = true w.frame(300, function() ask(23) ask(51) menu(nil) end)
    check(w.pane.fails[22] == 3 and not w.pane.up(22) and w.pane.up(23) and w.pane.up(51), "options that are not as expected are left out: " .. k)
end
file = nil
w = start { none = 99, slow = 400 } w.C.bag.on = true w.frame(330, function() ask(23) ask(51) end) check(not w.pane.up(23) and w.pane.fails[23] == 1 and w.pane.fails[99] == 3, "one that does not wake up is made again")
w = start { crash = -23 } w.C.bag.on = true w.frame(300, function() ask(23) ask(51) end) check(w.pane.fails[23] == 3 and not w.pane.up(23) and w.pane.up(51) and w.gone == 3, "one that cannot be opened is left out after three tries")
if os.getenv("SHOW") then for _, l in ipairs(logs) do print(l) end end
print("RESULT: the panels of the case work")
