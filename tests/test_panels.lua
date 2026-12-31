-- The panels of the game around the case of player 2, on their own: made, opened, told, brought to the middle of the half,
-- closed, and left out one by one if the game closes while they are being set up.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal twin = C.twin\nlocal pane = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local menus = src:sub(src:find("local MENUS = {", 1, true), select(2, src:find("return open ~= nil\nend", 1, true))) .. " return menu_open"
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local file, logs, writes, closed = nil, {}, 0, nil           -- what is on the disk stays between one start and the next
local function start(more)
    local W = { n = 0, made = {}, gone = 0, logs = logs, drawn = {} }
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
    function O:get_type_definition() local t = self.type return { get_full_name = function() return t end, is_a = function(_, n) return t == n or n == "chainsaw.GuiBehaviorBase" and t:find("GuiBehavior$") ~= nil or n == "via.gui.Control" and (t == "via.gui.Panel" or t == "via.gui.ScrollList") or n == "via.gui.TransformObject" and t:find("^via%.gui%.") ~= nil end } end
    function O:call(n, ...)
        local f = self.calls[n:match("^%.?[%w_]+")]
        if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
        if type(f) == "function" then return f(self, ...) end
        return f
    end
    W.obj = obj
    local function texture(x, y, w, h, more)
        local t = obj(more and more.type or "via.gui.Texture", { get_Scale = function(o) return o.scale or { x = 1, y = 1 } end, get_GlobalPosition = function(o) return { x = 960 + (o.x * (o.up or 1) + W.shift - 960) * 2 * W.k, y = 540 + (o.y * (o.up or 1) - 540) * W.k } end, get_Position = function(o) return { x = o.x, y = o.y, z = 0 } end, set_Position = function(o, v) o.x, o.y = v.x, v.y end,
            get_Size = function(o) return { get_field = function(_, k) return o[k] end } end, set_Size = function(o, v) o.w, o.h, o.sizes = v.f.w, v.f.h, (o.sizes or 0) + 1 end, get_MaskType = more and more.mask or 0, get_ControlPoint = 0, get_Next = function(o) return o.next end })
        t.x, t.y, t.w, t.h = x, y, w, h
        return t
    end
    W.shift, W.k, W.screen = 0, 1, 0
    local function panel(...) local all = { ... } for i, o in ipairs(all) do o.next = all[i + 1] end return obj("via.gui.Panel", { get_Child = all[1] or false, get_Next = function(o) return o.next end, get_Scale = function(o) return o.scale or { x = 1, y = 1 } end }) end
    ---- the game counts how many of each kind are open: when one opens, once it is closed, and when one goes away open
    local hooks, table_of, data, manager = {}, obj("array"), obj("count"), nil
    local function kind(k) local x = mem[table_of.m[0x20 + k * 8] or 0] if not x then x = obj("kind") x.m[0x10] = k table_of.m[0x20 + k * 8] = x.a end return x end
    function W.count(k, by) local x = kind(k) x.m[0x18] = (x.m[0x18] or 0) + (by or 0) return x.m[0x18] end
    manager = obj("chainsaw.GuiManager", { isOpenGui = function(_, k, out) assert(out == 2) return W.count(k) > 0 end })
    manager.m[0x18], data.m[0x20] = data.a, table_of.a
    W.feel, W.shakes, W.wrote, W.obeyed = {}, 0, 0, 0
    local function told(name, b) local h = hooks[name] return h and h({ 0x77, b.a }) == "skip" end
    W.told = told
    local function opened(b) if not told("<onInstantiated>b__204_0", b) then W.count(b.k, 1) end end
    local function shut(b) if not told("<onInstantiated>b__204_1", b) then W.count(b.k, -1) end end
    local function destroyed(go) for _, k in ipairs { 23, 51, 22, 99, 48 } do local x = W[k] if x and x.t.go == go then told("onDestroy", x.b) if x.b.m[0x8C] ~= 6 then W.count(k, -1) end end end end
    local KINDS = { [22] = "chainsaw.AcCommandMenuGuiBehavior", [23] = "chainsaw.AcHudGuiBehavior", [51] = "chainsaw.GeneralGuideGuiBehavior", [99] = "chainsaw.WeaponShortcutRegistGuiBehavior", [48] = "chainsaw.GeneralDialogGuiBehavior" }
    local function make(k)
        if W.crash == k then closed = closed or file error("CLOSED") end
        if k == W.none then return nil end
        local go = obj("via.GameObject", { get_Valid = function(o) return not o.dead end, get_Update = function(o) return not o.asleep end, get_UpdateSelf = function(o) return not o.asleep end, set_UpdateSelf = function(o, v) assert(v == true) o.asleep, o.woken = false, (o.woken or 0) + 1 end })
        local t = { k = k, go = go, at = W.n, c = obj("controller", { updateProcess = function() W.updates = (W.updates or 0) + 1 end }) }
        t.c.m[0x68] = (W.stops or not W.C.twin.AWAKE[k]) and 1 or 0           -- it is allowed to stop, unless it was told not to when it was made
        local control = obj("via.gui.Panel", { get_PlayState = "ENTER", get_PlayFrame = 0, get_Position = function() return { x = 960 + W.shift, y = 540, z = 0 } end, set_Position = function(_, v) W.shift = v.x - 960 end })
        local place = obj("via.Transform", { get_LocalScale = function(o) return o.s or { x = 0.1, y = 0.1, z = 0.1 } end, get_Position = { x = 0, y = 0, z = 0 }, get_Rotation = { x = 0, y = 0, z = 0, w = 1 } })
        local body = obj("via.GameObject", { get_Update = function() return not go.asleep end, get_DrawSelf = function(o) return not o.dark end, set_DrawSelf = function(o, v) assert(type(v) == "boolean") o.dark = not v o.turns = (o.turns or 0) + 1 end, get_Transform = place })
        local view = obj("via.gui.View", { get_ViewType = W.flat and 0 or 1, get_Child = function(o) return o.first or false end }) view.m[0x1D1] = 0x44045 | 0x400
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
        if k == 48 then                         -- the question: it shakes controller 1, writes the buttons of the half of player 1 and listens to it
            local open, close = b.calls.open, b.calls.close
            local function shake() if not W.feel.hush then W.shakes = W.shakes + 1 end end
            local function buttons(name) if not told(name, b) then W.wrote = W.wrote + 1 end end
            b.m[0x80] = 40
            b.calls.open = function(o) shake() return open(o) end
            b.calls.close = function(o, v) if o.m[0x8C] < 5 then buttons "onClosing" end return close(o, v) end
            b.calls.recieveGuiParam = function(o) shake() buttons "initGuide" end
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
        twin = { state = "on", NAMES = {}, AWAKE = {}, STOPS = 0x68, PHASE = 0x8C, game = obj("table", { ContainsKey = function(_, k) return k ~= W.none end }), make = make, counted = function() return false end, leaving = function() return false end, with = function(_, f, ...) return f(...) end,
            panels = function(t, f) local x = W[t.k] if W.n >= x.b.ready then x.b.m[0x70] = 1 f(x.go) end end } }
    local ring = { middle = function(t) local p, s = t:call("get_GlobalPosition"), t:call("get_Size") local w, h = s:get_field("w"), s:get_field("h") return p.x + w / 2, p.y + h / 2, w, h end }
    local env = setmetatable({ cam = { on = true }, single = function(n) assert(n == "chainsaw.GuiManager") return manager end, addr = function(o) return o and o.a or 0 end, vec = function(p) return p.x .. " " .. p.y .. " " .. p.z end, C = C, min = math.min, max = math.max, abs = math.abs, ring = ring, hud = { fit = function(g, k) W.k, g.k = k, k g.fits = (g.fits or 0) + 1 end }, feel = W.feel,
        node = function(o, i) return mem[o:read_qword(i)] end, hold = function(o) return o end, comp = function(go, n) for _, x in ipairs(go:call("get_Components"):get_elements()) do if x.type == n then return x end end end,
        draw = { filled_rect = function(...) W.drawn[#W.drawn + 1] = { ... } end },
        ValueType = { new = function(t) assert(t.size) return obj("via.Size") end }, try = function(_, f, ...) return f(...) end, Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end },
        json = { load_file = function() return file and load("return " .. file)() end, dump_file = function(_, t)
            writes = writes + 1
            local s, q = {}, {} for k, v in pairs(t.strikes) do s[#s + 1] = string.format("[%q] = %d", k, v) end for k in pairs(t.fine or {}) do q[#q + 1] = string.format("[%q] = true", k) end
            file = string.format("{ version = %d, trying = %s, list = %s, careful = %s, strikes = { %s }, fine = { %s } }", t.version, t.trying and string.format("%q", t.trying) or "nil", t.list and string.format("%q", t.list) or "nil", tostring(t.careful), table.concat(s, ", "), table.concat(q, ", "))
        end },
        log = { info = function(s) logs[#logs + 1] = s end },
        sdk = { hook = function(m, pre) hooks[m.name] = pre end, to_int64 = function(v) return v end, to_managed_object = function(v) return mem[v] end, PreHookResult = { SKIP_ORIGINAL = "skip" },
            find_type_definition = function(t) return { size = t == "via.Size", get_method = function(_, n)
                if t == "chainsaw.GeneralDialogGuiBehavior" then return { name = n } end
                if t == "chainsaw.GuiBehaviorBase" then return not (W.counted and n:find("^<")) and { name = n } or nil end
                return { call = function(_, _, go) go.dead = true W.gone = W.gone + 1 destroyed(go) end }
            end } end } }, { __index = _G })
    for k, v in pairs(more or {}) do W[k] = v end
    W.C = C
    assert(load(block, "panels", "t", env))()
    W.C, W.pane, W.panel, W.texture = C, C.pane, panel, texture
    W.menu_open = assert(load(menus, "menus", "t", env))()
    W.menu_open()
    function W.frame(n, f)                      -- some frames: the case asks for its panels, and then they are looked after
        for _ = 1, n or 1 do
            W.n, C.n = W.n + 1, C.n + 1
            for _, k in ipairs { 23, 51, 22, 99, 48 } do
                local x = W[k]
                local b = x and x.b
                if not b then -- not made yet
                elseif x.t.go.asleep or W.stuck == k and b.m[0x8C] == 0 then b.opened = b.opened + 1            -- what hangs from one that has stopped goes nowhere
                elseif b.m[0x8C] == 0 and W.n - b.opened > 12 then b.m[0x8C] = 2 elseif b.m[0x8C] == 5 and W.n - b.closed > 12 then b.m[0x8C] = 6 shut(b) end
                if b and k == 48 and b.m[0x8C] < 5 and b.opens and b.m[0x80] < 0x80000000 then W.obeyed = W.obeyed + 1 end
                if b and b.m[0x8C] == 6 and x.t.c.m[0x68] ~= 0 and b.opens then x.t.go.asleep = true end        -- the game stops them once they are closed
            end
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
w.frame(40, function() ask(23) ask(51) end) check(trying() == "23 51 22 99 48" and #w.made == 0 and not w.pane.up(23), "a note is left before anything else")
w.frame(30, function() ask(23) ask(51) end) check(table.concat(w.made, " ") == "23 51 22 99 48" and w[23].b.opens == 1 and w[51].b.opens == 1 and not w[99].b.opens, "they are made one after another, and opened when they are asked for")
check(table.concat(said, ", ") == "23 before, 23 first, 51 before, 51 first", "told before and after: " .. table.concat(said, ", "))
check(w.pane.up(23) and w.pane.up(51) and not w.pane.up(99) and w[23].g.out == 2 and w.k == 0.91 and w[23].g.fits > 5, "on the output of camera 2, with their size")
said = {} w.frame(1, function() ask(23, "b") ask(51) end) w.frame(5, function() ask(23, "b") ask(51) end) check(table.concat(said, ", ") == "23 again", "told again only when it changes")
w.frame(130, function() ask(23, "b") ask(51) end) check(w.pane.good[23] and w.pane.good[51] and not w.pane.good[99] and trying() == "23 51 22 99 48", "seen working; the note stays for the one that is missing")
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
check(not w.pane.good[22], "not proven yet") with(m, 120) check(w.pane.good[22] and trying() == "23 51 22 99 48", "seen working")
---- the lists that some of them open, on the same panel
local function list(k, r, c, n) local l = at(r, c, 1, n) l.k, l.sign = k, k .. " " .. l.sign return l end
check(w.pane.list[22].sizes[2][1] == 580 and w.pane.list[22].sizes[3][1] == 320, "as wide as each of them is; as the options if the game does not say")
p = with(list(2, 1, 3, 5), 5) check(w.pane.list[22].wide == 580 and w.pane.list[22].high == 90 and w.pane.list[22].side == 0 and listing() == "2" and trying() == "23 51 22 99 48", "what can be made has a note of its own")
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
check(not w[99].body.dark, "and seen") w.frame(20, function() ask(23, "b") ask(51) end) check(w[99].b.closes == 1 and w[99].b.m[0x8C] == 6 and w.pane.good[99] and trying() and w[23].b.closes == closes, "it closes when it is not asked for")
---- the question before something is thrown away: the same one that player 1 has, but it does not know which player it is for
local function throw(sign) return w.pane.show(48, sign or "2", function() end, function(b, first) if first then b:call("recieveGuiParam(x)") end end) end
w.frame(20, function() ask(23, "b") ask(51) throw() end) check(w.pane.up(48) and w[48].b.m[0x8C] == 2 and not w[48].body.dark, "the question is on the screen")
check(w[48].g.k == 1 and w[23].g.k == 0.91 and w[48].g.out == 2, "with its own size: what is behind it has to cover the half")
check(w.obeyed == 0, "it never listens to controller 1") check(w.shakes == 0 and w.feel.hush == nil, "nor shakes it") check(w.wrote == 0, "and the buttons of player 1 stay as they are")
w.feel.hush = true w.frame(1, function() ask(23, "b") ask(51) throw("1") end) check(w.feel.hush == true, "(somebody else had asked for silence)") w.feel.hush = nil
w.frame(20, function() ask(23, "b") ask(51) end) check(w[48].b.closes == 1 and w[48].b.m[0x8C] == 6 and w.wrote == 0 and w.count(48) == 0 and w.pane.good[48] and not trying(), "it closes, still without touching them, and now the note goes away")
check(not w.told("initGuide", w.obj("one of player 1")) and not w.told("onClosing", w.obj("one of player 1")), "the one of player 1 does as always")
with(m, 20) check(not w[22].body.dark, "(open once more)")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(2) check(w[22].body.dark, "they go at once with the case")
w.frame(30) check(w[22].b.m[0x8C] == 6 and w[23].b.m[0x8C] == 6 and w[51].b.closes >= 1 and not w.pane.up(23), "all of them close with the case")
local times before, times = writes, { w[23].b.opens, w[99].b.opens }
w.C.bag.on = true w.frame(30, function() ask(23) ask(51) end) check(w[23].b.opens == times[1] + 1 and writes == before and #w.made == 5, "the second time they are there at once, without notes")
w.frame(1, function() ask(23) ask(51) places() end) check(w[99].b.opens == times[2] + 1, "also the D-pad")
w.pane.hidden = true w.frame(20, function() ask(23) end) check(w[23].b.m[0x8C] == 6 and not w.pane.up(23), "R3 puts them away") w.pane.hidden = nil
local out = w.pane.kept_out
w.C.twin.state = "off" w.frame(1) check(w.gone == 5 and next(w.pane.list) == nil and next(w.pane.own) == nil, "and they go away with player 2")
for _, k in ipairs { 22, 23, 51, 99, 48 } do check(w.count(k) == 0, "the count of the game is as it was: " .. k) end
w.C.twin.state = "on" w.frame(40, function() ask(23) ask(51) end) check(#w.made == 10 and w.pane.up(23), "and come back")
check(w.pane.report():find("name and description on, opened 1 times", 1, true) ~= nil, "report: " .. w.pane.report())
---- the game would count them all the same
file = nil w = start { counted = true } w.C.bag.on = true
w.frame(120, function() ask(23) ask(51) menu(at(1, 2)) end) check(w.count(22) == 1 and w.pane.alone(22) and not w.menu_open() and w.pane.kept_out == 0, "if they are counted, the only one is not a menu of player 1")
w.count(22, 1) check(not w.pane.alone(22) and w.menu_open(), "two of them are") w.count(22, -1) check(not w.menu_open(), "(one again)")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(40) check(w.count(22) == 0 and not w.pane.alone(22), "none") w.count(22, 1) check(w.menu_open(), "and the one of player 1 is seen right away")
---- made before the case is opened
file = nil w = start() w.frame(200) check(#w.made == 0, "not until the case itself is ready")
w.settled = true w.frame(10) check(trying() == "23 51 22 99 48" and #w.made == 0, "with the note first") w.frame(60) check(#w.made == 5 and not w[23].b.opens, "then all of them are made, and none is opened")
w.frame(60) check(not trying(), "nothing happened: the note goes away") local ups = w.updates w.frame(100) check(w.updates - ups <= 50 and #w.made == 5, "while they wait there is little to do: " .. w.updates - ups)
w.C.bag.on = true w.frame(1, function() ask(23) ask(51) menu(at(1, 2)) places() end)
check(w[23].b.opens == 1 and w[51].b.opens == 1 and w[22].b.opens == 1 and w[99].b.opens == 1 and trying() == "23 51 22 99 48", "all of them open in the same frame as the case, with a note again")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100) check(not trying() and w[22].b.m[0x8C] == 6, "(closed)")
w = start { settled = true } w.frame(40) check(#w.made == 5, "where it all worked the last time there is nothing to wait for")
file = nil w = start { settled = true } w.frame(48) check(#w.made > 0 and trying(), "(half way)") w.C.menu = true w.frame(2) check(not trying(), "a menu in the middle: no note is left") w.C.menu = nil w.frame(120) check(#w.made == 5 and not trying(), "and then the rest")
file = nil w = start { settled = true, crash = 22 } w.frame(90) file, closed = closed, nil check(trying() == "23 51 22 99 48", "(it closed while they were being made)")
w = start { settled = true } w.frame(700) check(table.concat(w.made, " ") == "23 51 22 99 48" and not trying(), "the next time one by one, also before they are needed")
---- the D-pad of the game: where it is does not depend on what its places have
file = nil
local function dpad(w, far, cells)              -- its middle is at 1239 of the 1920 of the whole screen, and what is in its places reaches further to the right
    local each, all = {}, {}
    for i, p in ipairs { { -221, 0 }, { -108, 0 }, { 0, -147 }, { 0, -52 }, { 0, 135 }, { 0, 227 }, { 108, 0 }, { 221, 0 } } do
        local x = 1239 + p[1]
        all[i] = w.panel(w.texture(x - 25, 470 + p[2], i > 6 and far or 50, 60))
        each[i] = w.obj("place", {}) each[i].f._RootPanel = w.panel(w.texture(x - 50, 460 + p[2], 100, 80)) each[i].f._BgPanel = w.panel(w.panel(w.texture(x - 10, 480 + p[2], 20, 20), cells and w.texture(x - 50, 460 + p[2], 100, 80) or nil))
    end
    return function() return w.pane.show(99, "x", function() end, function(b, first, t) if first and not t.marks then w.pane.marks(t, all, each) end end) end
end
local function off(w) return 960 + (1239 + w.shift - 960) * 2 * w.k - 960 end
w = start() w.C.bag.on = true local ask99 = dpad(w, 330, true)
local function under(o, n) for _ = 1, n do o = w.panel(o) end return o end
local function many(n) local all = {} for i = 1, n do all[i] = w.texture(i, i, 40, 40) end return w.panel(table.unpack(all)) end
local function edges(o) local k = 2 * w.k local p, up = o:call("get_GlobalPosition"), o.up or 1 return p.x, p.x + o.w * k * up, p.y, p.y + o.h * w.k * up end
local function behind(o) local l, r, u, d = edges(o) return l <= 0 and r >= 1920 and u <= 0 and d >= 1080 and r < 2000 and u > -60 and d < 1140 end
w.frame(65) local cloth = w.texture(-293, 0, 1920, 1080, { type = "via.gui.Rect" }) w[99].view.first = w.panel(many(300), under(cloth, 7), w.texture(0, 0, 300, 300))
w.frame(2, ask99) check(w[99].body.dark, "not seen before it is in its place") w.frame(6, ask99) check(not w[99].body.dark and math.abs(off(w)) < 20, string.format("by its eight places: %.0f from the middle", off(w)))
check(cloth.sizes == 1 and behind(cloth) and math.abs(cloth.x + 293) < 0.01, string.format("what darkens the screen behind it is found among the rest, and reaches the edges: %.0f to %.0f, %.0f to %.0f", edges(cloth)))
w.frame(80, ask99) check(math.abs(off(w)) < 20 and cloth.sizes == 1, "and it stays there") cloth.w, cloth.h, cloth.x, cloth.y = 1920, 1080, -293, 0 w.frame(60, ask99) check(cloth.sizes == 2 and behind(cloth), "also if the game puts it as it was")
w.pane.curtain() check(#w.drawn == 0, "nothing is drawn for it")
w.frame(40) w.frame(4, ask99) check(not w[99].body.dark and w[99].b.opens == 2, "the second time it is there at once")
file = nil w = start() w.C.bag.on = true ask99 = dpad(w, 330, true) w.frame(65)
cloth = w.texture(-146.5, 0, 480, 540, { type = "via.gui.Rect" }) cloth.scale, cloth.up = { x = 2, y = 1 }, 2 local big = under(cloth, 1) big.scale = { x = 2, y = 2 } w[99].view.first = under(big, 2)
w.frame(12, ask99) local l, r, u, d = edges(cloth) r = l + cloth.w * 2 * 2 * w.k * 2 check(cloth.sizes == 1 and l <= 0 and r >= 1920 and r < 2000 and u <= 0 and d >= 1080 and d < 1140, string.format("also a small one that the game enlarges: %.0f to %.0f, %.0f to %.0f", l, r, u, d))
file = nil w = start() w.C.bag.on = true ask99 = dpad(w, 330, true) w.frame(65) w[99].view.first = many(40) w.pane.curtain() check(#w.drawn == 0, "nothing before it is open")
w.frame(12, ask99) w.pane.curtain() check(#w.drawn == 33, "without it, the edges it leaves are drawn: " .. #w.drawn)
file = nil w = start() w.C.bag.on = true ask99 = dpad(w, 330, false) w.frame(65) w.frame(40, ask99) check(#w.pane.list[99].cells == 0 and math.abs(off(w) + 960 - (960 + ((1239 + 221 - 25 + 330 + 1239 - 246) / 2 - 1239) * -2 * 0.91 + 146)) < 30, string.format("without them, by what it has: %.0f", off(w)))
---- a controller that stops when its panel is closed
file = nil
w = start { stops = true } w.C.bag.on = true w.frame(100, function() ask(23) ask(51) end) w.C.bag.on = false w.frame(40) check(w[23].t.go.asleep and w[51].t.go.asleep, "(the game has stopped them)")
w.C.bag.on = true w.frame(16, function() ask(23) ask(51) end) check(not w[23].t.go.asleep and w[23].t.go.woken == 1 and w[23].b.m[0x8C] == 2 and w.pane.up(23), "they are started again when they are opened")
w[23].t.go.asleep = true w.frame(2, function() ask(23) ask(51) end) check(not w[23].t.go.asleep and w[23].t.c.m[0x68] == 0 and w.pane.up(23), "and if it stops while it is open, too")
file = nil
w = start() w.C.bag.on = true w.frame(100, function() ask(23) ask(51) end) w.C.bag.on = false w.frame(40) check(not w[23].t.go.asleep and not w[51].t.go.asleep and not w[23].t.go.woken, "those made here are told not to stop")
---- one that does not come
file = nil
w = start { stuck = 99 } w.C.bag.on = true ask99 = dpad(w, 330, true) w.frame(65)
for i = 1, 3 do
    w.frame(44, ask99) check(w.pane.up(99), "there is time for it") w.frame(5, ask99) check(not w.pane.up(99) and w[99].body.dark, "then what is drawn here takes its place, and it is not seen any more")
    w.stuck = nil w.frame(30, ask99) check(not w.pane.up(99) and w[99].body.dark, "not even if it comes later: never both") w.stuck = 99
    w.frame(40) check(w[99].b.m[0x8C] == 6, "(closed)")
end
w.frame(60, ask99) check(w[99].b.opens == 3 and not w.pane.up(99) and w.pane.report():find("register shortcut failed", 1, true), "after three times it is not asked for again: " .. w.pane.report():match("register[^;]*"))
file = nil                                      -- one that was there and is put away by the game for a while is not late
w = start() w.C.bag.on = true ask99 = dpad(w, 330, true) w.frame(65) w.frame(60, ask99) w[99].b.m[0x8C] = 4 w.frame(9, ask99) check(not w.pane.up(99) and not w[99].body.dark, "(suspended: drawn here meanwhile)")
w[99].b.m[0x8C] = 2 w.frame(2, ask99) check(w.pane.up(99) and not w.pane.list[99].late, "and back")
---- the masks. The made-up game draws them as the real one does, read in its code and seen on a console: each one goes to the
---- picture of its kind (2 inside 3 inside 4); what is not a mask looks at the innermost kind there is around it, where it is; a
---- mask looks at the ones around it, but in a half of the screen at twice the distance from the left edge of the half
file = nil
w = start() w.C.bag.on = true w.frame(120, function() ask(23) ask(51) end)
local touched = 0                               -- how many times something of the panel is changed from here
local function under(o, x, scale, ...)          -- what hangs from something, and how much it makes it bigger
    o.gx, o.m[0xD0], o.first = x, scale, nil
    local all = { ... }
    for i, c in ipairs(all) do c.up, c.next = o, all[i + 1] end
    o.first = all[1]
    o.calls.get_Child, o.calls.get_Next, o.calls.get_Parent = all[1] or false, function(q) return q.next end, function(q) return q.up end
    return o
end
local function box(name, x, scale, mode, ...) return under(w.obj("via.gui.Panel", { get_Name = name, get_MaskMode = mode }), x, scale, ...) end
local function piece(name, x, y, wide, high, kind)
    local o = w.obj("via.gui.Scale9Grid", { get_Name = name, get_MaskType = kind or 0, get_ControlPoint = 0, get_Next = function(o) return o.next end, get_Visible = function(o) return not o.off end, set_Visible = function(o, v) touched = touched + 1 o.off = not v end,
        get_Size = function(o) return { get_field = function(_, k) return o[k] end } end, set_Size = function(o, v) touched = touched + 1 o.w, o.h, o.sizes = v.f.w, v.f.h, (o.sizes or 0) + 1 end,
        get_Position = function(o) return { x = o.x, y = o.y, z = 0 } end, set_Position = function(o, v) touched = touched + 1 o.x, o.y = v.x, v.y end, get_GlobalPosition = function(o) return { x = o.up.gx + o.x * o.up.m[0xD0], y = o.y, z = 0 } end })
    o.x, o.y, o.w, o.h, o.kind = x, y, wide, high, kind or 0
    return o
end
local X, U = 0, 1                               -- where the panel starts in the half, and what one of its points measures
local function rect(o) local s = o.up.m[0xD0] local a = X + (o.up.gx + o.x * s) * U return a, a + o.w * s * U, o.y * U, (o.y + o.h * s) * U end
local function masks(c, kinds)                  -- one that comes before, in the same place
    local a, b, c1, d = rect(c)
    local around, was = {}, kinds[c.kind]
    for k = c.kind + 1, 4 do around[#around + 1] = kinds[k] end
    kinds[c.kind] = function(x, y)
        if was and was(x, y) then return true end
        if x < a or x > b or y < c1 or y > d then return false end
        for _, f in ipairs(around) do if not f(2 * x, y) then return false end end
        return true
    end
end
local function seen(o, x, y)                    -- is that point of it seen? in pixels of the half
    local path, q, kinds = {}, o.up, {}
    while q do table.insert(path, 1, q) q = q.up end
    for i, p in ipairs(path) do
        local c = p.first
        while c and c ~= (path[i + 1] or o) do
            if c.kind and c.kind >= 2 and not c.off then masks(c, kinds)
            elseif not c.kind and c.calls.get_MaskMode == 4 then local d = c.first while d do if d.kind and d.kind >= 2 and not d.off then masks(d, kinds) end d = d.next end end
            c = c.next
        end
    end
    local f = kinds[2] or kinds[3] or kinds[4]
    return not f or f(x, y)
end
local function part(o)                          -- how much of it is seen, from left to right and from top to bottom
    local a, b, c, d = rect(o)
    local n, last = 0, nil
    for i = 0, 40 do for _, k in ipairs { 0.05, 0.5, 0.95 } do local x = a + 1 + (b - a - 2) * i / 40 if seen(o, x, c + (d - c) * k) then n, last = n + 1, x end end end
    return n / 123, last
end
local function whole(...) for _, o in ipairs { ... } do if part(o) ~= 1 then return false end end return true end
local P = {}                                    -- the panel, with the sizes it has in the game
local function rows(n, wide, gauge)             -- the lines of a list; the gauge of each one has its own mask
    local all, l = {}, {}
    for i = 1, n do
        local y = 60 + (i - 1) * 44
        l[i] = { bar = piece("bar", 0, y, wide, 40), text = piece("text", 40, y + 6, wide * 0.6, 28), fill = piece("fill", 0, y, wide, 40), mask = piece("s9g_mask", 0, y - 4, gauge, 48, 2) }
        all[i] = box("line", 6, 1, 0, l[i].bar, l[i].text, box("mat_gauge", 6, 1, 0, l[i].mask, l[i].fill))
    end
    return l, all
end
local function build(n)
    local options, o = rows(4, 260, 290) local craft, c = rows(n, 440, 474) local parts, q = rows(n, 260, 290)
    P = { options = options, craft = craft, parts = parts, outer = piece("mask", -17.4, -40, 312, 740, 4), title = piece("title", 10, 10, 200, 30), cloth = piece("cloth", -8, 0, 290, 290) }
    P.of_craft, P.of_parts = piece("mask", 2, 56, 488, 320, 3), piece("mask", -6, 56, 300, 320, 3)
    local function sl(name, m, all) local s = w.obj("via.gui.ScrollList", { get_Name = name, get_MaskMode = 0 }) return under(s, 0, 1, m, table.unpack(all)) end
    P.scroll = { [2] = sl("sl_craft_list", P.of_craft, c), [3] = sl("sl_parts_list", P.of_parts, q) }
    P.root = box("root", 0, 1, 0, box("c_mode", 0, 1, 0, P.outer, P.cloth, P.title, box("items", 0, 1, 0, table.unpack(o)), P.scroll[2], P.scroll[3]))
    w[22].view.first = P.root
end
local function side(by) local function go(o) if o.gx then o.gx = o.gx + by local c = o.first while c do go(c) c = c.next end end end go(P.root) end
local function all_of(l, from, to) local t = {} for i = from or 1, to or #l do t[#t + 1], t[#t + 2], t[#t + 3] = l[i].bar, l[i].text, l[i].fill end return table.unpack(t) end
-- what was seen on the console, before anything is corrected and with what one version did
build(2) X, U = 365, 0.917
check(whole(P.cloth, P.title, P.options[1].bar, P.options[4].text), "as it was seen: the options are whole as the game has them")
P.outer.w, P.outer.x = 624, P.outer.x + 349 / U check(part(P.cloth) == 0 and part(P.options[1].text) == 0 and part(P.options[4].bar) == 0, "as it was seen: with the mask of the panel at twice its distance nothing of them is")
build(2) side(-471) X, U = 537, 0.916 P.outer.w, P.cloth.w = 510, 440
local share, last = part(P.craft[1].bar)
check(whole(P.cloth, P.title) and share < 0.5 and math.abs(last - 278) < 6, string.format("as it was seen: the lines of the recipes are cut at %.0f of the half, where the pictures show 278, and nothing else is", last))
-- and with what is done here
local t22 = w.pane.list[22]
local function menus(l, k, n, wide) l.count = n return function()
    P.outer.w = P.outer.w < wide and math.min(wide, P.outer.w + 25) or math.max(wide, P.outer.w - 25)          -- the game opens it to what the list needs
    ask(23) ask(51) menu(l)
    if k then for i = #l + 1, n do l[i] = {} end t22.list, t22.scroll = k, P.scroll[k] else t22.list = nil end
    local x, _, u = w.pane.stand.place(t22, nil, t22.spot, t22.side == 1) X, U = x - 960, u
end end
local function show(n, f) w.frame(n, f) w.pane.mask.last() end
for _, place in ipairs { { 2, 0, "to the right of it" }, { 9, -471, "to its left" } } do
    build(2) side(place[2])
    local options = menus(at(1, place[1]), nil, 0, 312)
    touched = 0 show(100, options)
    check(touched == 0 and whole(P.cloth, P.title, all_of(P.options, 1, 0)) and whole(P.options[1].bar, P.options[2].text, P.options[4].bar), "the options " .. place[3] .. ": whole, and nothing of them is touched")
    local short = menus(list(2, 1, place[1], 2), 2, 2, 510)
    show(1, short) check(P.outer.off and P.of_craft.off and whole(all_of(P.craft)), "the recipes, from the first frame: every line whole, also what shows for how long the button is held")
    show(60, short) check(whole(P.cloth, P.title, all_of(P.craft)) and not P.craft[1].mask.off and not P.craft[1].mask.sizes and P.outer.w == 510 and not P.outer.sizes, "and once they are open; the bars and the size of the panel are as the game has them")
    P.outer.off = false w.pane.mask.last() check(P.outer.off, "also if the game brings the mask back just before it is drawn")
    touched = 0 show(30, short) check(touched == 0, "nothing else is done while they are on the screen")
    show(1, options) check(not P.outer.off and P.outer.x == -17.4 and P.outer.h == 740 and not P.outer.sizes, "back in the options, the mask of the panel is the one of the game")
    show(60, options) check(P.outer.w == 312 and whole(P.cloth, P.title, P.options[1].bar, P.options[3].text, P.options[4].bar), "and they are whole again")
    show(60, menus(list(3, 1, place[1], 2), 3, 2, 312)) check(whole(P.cloth, all_of(P.parts)) and P.of_parts.off, "the parts too") show(3, options) check(not P.outer.off and whole(P.options[1].bar), "(back)")
    show(30, short) show(10, function() ask(23) ask(51) menu(nil) end) check(P.outer.off, "while they go away nothing changes") show(30, function() ask(23) ask(51) menu(nil) end) check(not P.outer.off, "then it is given back")
    show(5, options) check(whole(P.options[1].bar, P.options[4].text), "and the options are whole the next time")
    build(9) side(place[2]) w[22].b.m[0] = 0
    local long = menus(list(2, 1, place[1], 7), 2, 9, 510)
    show(60, options) show(60, long)
    check(P.outer.off and not P.of_craft.off and whole(all_of(P.craft, 1, 7)) and part(P.craft[9].bar) == 0 and part(P.craft[8].bar) < 0.4, "with more recipes than what fits: the ones that fit are whole and the rest is cut above and below")
    local a, b = rect(P.of_craft) check(math.abs(a + 16) < 1 and math.abs(b - 1936) < 1 and P.of_craft.h == 320 and P.of_craft.sizes == 1, string.format("its mask reaches twice the half: %.0f to %.0f", a, b))
    P.of_craft.w, P.of_craft.x = 488, 2 show(1, long) a, b = rect(P.of_craft) check(P.of_craft.sizes == 2 and math.abs(a + 16) < 1 and math.abs(b - 1936) < 1, "again if the game puts it as it was")
    show(5, options) check(not P.outer.off and whole(P.options[1].bar, P.options[4].text), "(back in the options)")
end
local function told(s) for _, l in ipairs(logs) do if l:find(s, 1, true) then return l end end end
check(told("options: list 1 with 0 of 4 lines") and told("mask in c_mode, kind 4, 740 high, from "), "all of it is told: " .. tostring(told("mask in c_mode, kind 4")))
check(told("options: list 2 with 2 of 2 lines") and told("around the list, put away 1 times") and told("mask in sl_craft_list, kind 3, 320 high") and told("of the list"), "also with a list: " .. tostring(told("mask in sl_craft_list")))
-- one mask that cuts from a place of its own, and one that comes after the list
build(2) local first, after = piece("first", -10, 60, 488, 48, 3), piece("after", 0, 60, 300, 90, 3)
P.root = box("root", 0, 1, 0, box("c_mode", 0, 1, 0, P.outer, box("cut", 0, 1, 4, first), P.scroll[2], after)) w[22].view.first = P.root
show(5, menus(list(2, 1, 2, 2), 2, 2, 510)) check(P.outer.off and P.of_craft.off and first.off and not after.off and whole(all_of(P.craft)), "whatever else cuts the list is put away, and what comes after it is not")
w.pane.stand.step(t22, false) w.pane.mask.last() check(true, "(closed)")
---- too wide for the half
file = nil
w = start() w.C.bag.on = true
w.frame(70, function() w.pane.show(99, "x", function() end, function(b, first, t) if first then w.pane.marks(t, { w.panel(w.texture(200, 500, 200, 60)), w.panel(w.texture(1520, 500, 200, 60)) }) end end) end)
check(w.k < 0.66 and w.k > 0.5, string.format("what is too wide is made smaller: %.2f", w.k))
---- the game closes while they are being set up
file = nil
w = start { crash = 51 } w.C.bag.on = true w.frame(60) file, closed = closed, nil check(trying() == "23 51 22 99 48", "(it closed)")
w = start() check(not trying() and logs[#logs]:find("one by one") and not logs[#logs]:find("%d"), "the next time they are tried one by one: " .. logs[#logs])
w.C.bag.on = true w.frame(100, function() ask(23) ask(51) end) check(table.concat(w.made, " ") == "23" and trying() == "23", "first one")
w.crash = 51 w.frame(80, function() ask(23) ask(51) end) check(w.pane.good[23] and trying() == "51", "then the next")
w.frame(60, function() ask(23) ask(51) end) file, closed = closed, nil check(trying() == "51", "(it closed again)")
w = start() check(logs[#logs]:find("left out this time"), "and the one that did it is left out: " .. logs[#logs])
w.C.bag.on = true w.frame(520, function() ask(23) ask(51) menu(m) places() end) check(table.concat(w.made, " ") == "23 22 99 48" and w.pane.up(23) and not w.pane.up(51) and w.pane.report():find("buttons left out this time"), "the others are used: " .. w.pane.report())
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100) check(not trying(), "(closed by its player)")
w = start { crash = 51 } w.C.bag.on = true w.frame(400, function() ask(23) ask(51) places() end) file, closed = closed, nil check(trying() == "51", "(and once more)")
w = start() w.C.bag.on = true w.frame(520, function() ask(23) ask(51) menu(m) places() end) w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100)
w = start() w.C.bag.on = true w.frame(520, function() ask(23) ask(51) menu(m) places() end)
check(not w[51] and w.pane.up(23) and w.pane.up(99) and w.pane.report():find("buttons left out,"), "after two times, for good: " .. w.pane.report())
---- those that have already been seen working on this console are not suspected any more, whatever closes the game
file = nil w = start() w.C.bag.on = true
local function all() ask(23) ask(51) menu(m) end
w.frame(200, all) check(trying() == "23 51 22 99 48", "(two of them have not been used yet)")
w = start { settled = true } check(logs[#logs]:find("one by one"), "(it closed for another reason)")
w.frame(200) check(#w.made == 5 and not trying(), "all of them are made before the case is opened, as always")
w.C.bag.on = true w.frame(1, all) check(w[23].b.opens == 1 and w[51].b.opens == 1 and w[22].b.opens == 1 and w.pane.up(22) and trying() == "99", "and the ones that work are there at once")
w.frame(30, all) w.frame(5, function() all() throw() end) check(w[48].b.opens == 1 and trying() == "48", "only one that has never been seen is suspected, and only while it is on the screen: " .. tostring(trying()))
w.frame(130, function() all() throw() end) check(w.pane.good[48] and trying() ~= "48", "seen working")
w.frame(200, function() all() places() end) check(w.pane.good[99] and not trying(), "the last one")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100) local count = writes
w = start { settled = true } w.frame(200) w.C.bag.on = true w.frame(60, function() all() places() end) check(writes == count and #w.made == 5 and w.pane.up(99), "from then on there is nothing to note")
w = start { settled = true } check(logs[#logs] and not trying(), "(it closed again with everything open)") w.frame(60) w.C.bag.on = true w.frame(20, all) check(w.pane.up(23) and w.pane.up(51) and w.pane.up(22), "and it costs nothing")
---- it closes with one of the lists on the screen
file = nil
local function crash(k) w = start() w.C.bag.on = true w.frame(200, function() ask(23) ask(51) menu(m) end) w.frame(20, function() ask(23) ask(51) menu(at(1, 2)) end) check(w.pane.can(2) and w.pane.can(3), "(both lists can be used)") w.frame(10, function() ask(23) ask(51) menu(list(k, 1, 3, 5)) end) end
crash(3) check(listing() == "3" and trying() == "23 51 22 99 48", "(it closed with the parts)")
w = start() check(not listing() and not trying() and logs[#logs]:find("original lists") and not w.pane.can(3) and w.pane.can(2) and w.pane.can(1), "that list is left out this time, and nothing else: " .. logs[#logs])
w.C.bag.on = true w.frame(60, function() ask(23) ask(51) menu(m) end) check(table.concat(w.made, " ") == "23 51 22 99 48", "the panels are made as always")
w.C.bag.on, w.C.bag.closed = false, w.n w.frame(100)
crash(3) w.pane.clear() check(not listing(), "what is changed from a list has a note of its own") w = start() check(w.pane.can(3), "and then the list is not to blame")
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
