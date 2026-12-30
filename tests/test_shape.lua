-- The interfaces of the game on half a screen, on their own: they are corrected right after a split without taking a frame
-- away, given back exactly as they were, and never corrected twice. The engine fills its tables again in the first frames.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find("local FIT, SAFE, ANCHORS = 0x1E0", 1, true)
local block = src:sub(from, src:find("---------------------------------------------------------------- menus", from, true) - 1) .. "\nreturn hud, interfaces, interfaces_back"
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, calls, now = {}, 0x1000, 0, 0
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword, O.read_byte, O.read_float = O.read_qword, O.read_qword, O.read_qword
function O:write_qword(i, v) self.m[i] = v end
O.write_dword, O.write_byte, O.write_float = O.write_qword, O.write_qword, O.write_qword
function O:add_ref() return self end
function O:get_address() return self.a end
function O:get_type_definition() return { get_full_name = function() return self.type end, is_a = function(_, n) return n == self.type or n == "via.gui.TransformObject" or n == "via.gui.Control" and self.type == "via.gui.Panel" end } end
function O:call(n, ...)
    calls, now = calls + 1, now + 0.000008      -- what a call takes on the console, more or less
    local f = self.does[n:match("^%.?[%w_]+")]
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
---- interfaces: the engine fills the tables with 1, or with something else for another size of the picture
local all, floats, reticles, whole = {}, {}, {}, true
local function fill(g) for t = 0, 1 do for i = 0, 9 do g.m[(t == 0 and 0x1E0 or 0x280) + i * 16], g.m[(t == 0 and 0x1E0 or 0x280) + i * 16 + 4] = whole and 1 or 0.5, 1 end end g.fills = (g.fills or 0) + 1 end
local function interface(name, on, out)
    local g
    local go = obj("via.GameObject", { get_Name = name, get_DrawSelf = function() return g.on end, get_Valid = function() return not g.dead end })
    local panel = obj("via.gui.Panel", { get_ResolutionAdjust = true, get_ResAdjustAnchor = 4, get_ResAdjustCondition = 0, get_ResAdjustScale = 0, get_Name = "main", get_Position = { x = 10, y = 10, z = 0 }, get_GlobalPosition = { x = 960, y = 540, z = 0 } })
    local view = obj("via.gui.View", {}) view.m[0x1D8], view.m[0x1DC], view.m[0x118] = 1920, 1080, panel.a
    g = obj("via.gui.GUI", { get_Valid = function(o) return not o.dead end, get_Ready = function(o) return not o.shut end, get_View = view, get_GameObject = go, get_RenderOutputID = out or 1, get_RenderTarget = function() return nil end })
    g.m[0x50], g.m[0x320 + 4 * 16], g.on, g.name = 1920, 960, on, name
    fill(g)
    all[#all + 1] = g
    return g
end
local function icon(kind, list)                 -- one over something in the world
    local g = interface("Gui_float", true)
    local o = obj("via.gui.Panel", { get_Scale = function(p) return p.s end, set_Scale = function(p, v) p.s = v p.sets = (p.sets or 0) + 1 end, get_Component = g, get_Position = { x = 0, y = 0, z = 0 }, get_GlobalPosition = { x = 960, y = 540, z = 0 },
        get_ResolutionAdjust = false, get_Parent = function() return nil end, get_Name = "root" })
    o.s = { x = 1, y = 1, z = 1 }
    local b = obj(kind) b.m[0xB0] = o.a
    list[#list + 1] = b
    return o, g
end
for i = 1, 200 do interface("Gui_ui" .. i, i % 8 == 0) end
for i = 1, 6 do interface("Gui_Icon" .. i, false) end
local a1 = icon("chainsaw.FloatIconGuiBehavior", floats)
local r1 = icon("chainsaw.ReticleGuiBehavior", reticles)
local C, errors = { n = 0, twin = { bodies = {} } }, {}
local scene = { call = function(_, _, t) now = now + 0.001 local l = t == "via.gui.GUI" and all or t:find("Float") and floats or reticles local c = {} for i, g in ipairs(l) do c[i] = g end return { add_ref = function(s) return s end, get_elements = function() return c end } end }
local env = setmetatable({ C = C, min = math.min, max = math.max, abs = math.abs, addr = function(o) return o and o.a or 0 end, hold = function(o) return o end, native = function() return scene end,
    sdk = { typeof = function(n) return n end, to_managed_object = function(p) return mem[p] end, to_ptr = function(p) return p end }, Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end }, log = { info = function() end },
    os = { clock = function() return now end }, try = function(n, f, ...) local ok, a = pcall(f, ...) if not ok then errors[#errors + 1] = n .. ": " .. tostring(a) end return a end }, { __index = _G })
local hud, step, back = assert(load(block, "shape", "t", env))()
local longest = 0
local function frames(n, f) for _ = 1, n do C.n = C.n + 1 local t = now step() longest = math.max(longest, now - t) if f then f() end end end
local function right(g) for _, t in ipairs({ 0x1E0, 0x280 }) do for i = 3, 8 do local kx = i < 6 and 2 * 0.72 or 2 if math.abs(g.m[t + i * 16] - (whole and 1 or 0.5) * kx) > 1e-9 then return false end end end return true end
local function clean(g) for _, t in ipairs({ 0x1E0, 0x280 }) do for i = 0, 9 do if g.m[t + i * 16] ~= (whole and 1 or 0.5) or g.m[t + i * 16 + 4] ~= 1 then return false end end end return true end
local function every(f, l) for _, g in ipairs(l or all) do if not g.dead and not f(g) then return false, g.name end end return true end
---- the first split
frames(1) check(#hud.order == 208 and errors[1] == nil, "all of them are found at once the first time: " .. #hud.order .. " " .. tostring(errors[1]))
frames(4) check(every(clean), "nothing is measured until the engine has put them in their places")
frames(6) local seen = {} for _, g in ipairs(all) do if g.on then seen[#seen + 1] = g end end
check(#seen > 25 and every(right, seen), "those that are being seen go first")
frames(60) check(every(right) and a1.s.x == 1.44 and a1.s.y == 0.72 and r1.s.x == 1.44, "and then all of them, icons included")
longest = 0 frames(600) check(every(right) and a1.sets == 1 and longest < 0.0035, string.format("nothing is corrected twice; the longest frame takes %.1f ms", longest * 1000))
---- a menu, and back
C.n = C.n + 1 back() check(every(clean) and a1.s.x == 1 and r1.s.x == 1 and not hud.on, "for a menu everything is as the game had it")
C.n = C.n + 200
longest = 0 frames(1) check(every(right, seen) and a1.s.x == 1.44 and r1.s.x == 1.44, "after it, what was being seen is right in the first frame")
for _, g in ipairs(all) do fill(g) end frames(1) check(every(right, seen), "also when the engine fills the tables again")
local n = 1 while not every(right) and n < 40 do frames(1) n = n + 1 end check(n <= 14, "the rest is right after " .. n .. " frames")
frames(120) check(every(right) and longest < 0.006, string.format("and the longest frame takes %.1f ms", longest * 1000))
---- things come and go
local new = interface("Gui_new", true) frames(100) check(right(new), "a new one is found and corrected")
local own = interface("re4coop_interface_23", true, 2) local gone = all[3] gone.dead = true
frames(200, function() hud.fit(own, 0.91) end) check(math.abs(own.m[0x1E0 + 48] - 1.82) < 1e-9, "one made here keeps the size it was given") check(not hud.list[gone.a], "and one that is gone is forgotten")
for i = 1, 40 do                                -- made while they are being sorted out
    local o = interface("re4coop_made_" .. i, true, 2)
    frames(7, function() hud.fit(o, 0.91) end) frames(7, function() hud.fit(o, 0.91) end)
    if math.abs(o.m[0x1E0 + 48] - 1.82) > 1e-9 then check(false, "made at frame " .. C.n .. ": " .. o.m[0x1E0 + 48]) end
end
check(math.abs(own.m[0x1E0 + 48] - 1.82) < 1e-9, "whenever they are made, they are corrected once")
back() check(every(clean), "and given back as they were")
---- the split ends and starts again, as with every menu of player 1: some are closed by then, others open in the meantime
frames(60) check(every(right, { new, seen[1] }) and math.abs(own.m[0x1E0 + 48] - 1.82) < 1e-9, "split again")
frames(1, function() hud.fit(own, 0.91) end) local shut = { new, own, seen[1], seen[2] }
for _, g in ipairs(shut) do g.shut = true end back() check(every(clean), "one that is closed is given back what it had, too") hud.forget()
check(#hud.order > 200 and hud.list[own.a] and hud.list[own.a].k == 0.91, "and all of them are remembered: " .. #hud.order)
for _, g in ipairs(shut) do g.shut = nil end frames(1) check(every(right, { seen[1], seen[2], seen[3] }), "after it, right in the first frame")
frames(120, function() hud.fit(own, 0.91) end) check(math.abs(own.m[0x1E0 + 48] - 1.82) < 1e-9 and math.abs(own.m[0x1E0 + 52] - 0.91) < 1e-9 and own.m[0x1E0 + 6 * 16] == 2, "the ones made here, with their size")
hud.list, hud.order, hud.search = {}, {}, nil frames(130, function() hud.fit(own, 0.91) end)
local flat = every(function(g) return g == own or g.name:find("^re4coop") or right(g) end)
check(flat and math.abs(own.m[0x1E0 + 48] - 1.82) < 1e-9 and math.abs(own.m[0x1E0 + 52] - 0.91) < 1e-9, "even if all is forgotten without giving it back, nothing is corrected twice")
back() check(every(clean), "and it is given back all the same")
hud.list, hud.order, hud.search = {}, {}, nil frames(1) for i = 1, 12 do hud.search = nil hud.at = -99 frames(1) local o = interface("re4coop_late_" .. i, true, 2) hud.at = -99 frames(3) hud.fit(o, 0.91) frames(20, function() hud.fit(o, 0.91) end) if math.abs(o.m[0x1E0 + 48] - 1.82) > 1e-9 or not hud.list[o.a].own then check(false, "asked for while it was being found: " .. o.m[0x1E0 + 48]) end end
check(true, "also those that are found just before they are asked for") back() hud.forget()
---- another scene
for _, g in ipairs(all) do g.dead = true end mem[a1.a].does.get_Scale = function() error("it was destroyed") end
all, floats, reticles = {}, {}, {} for i = 1, 30 do interface("Gui_other" .. i, true) end local a2 = icon("chainsaw.FloatIconGuiBehavior", floats)
hud.forget() frames(40) check(#hud.order == 31 and every(right) and a2.s.x == 1.44 and errors[1] == nil, "a new scene starts again: " .. tostring(errors[1]))
back() for _, g in ipairs(all) do g.dead = true end all = {} a2.does.get_Scale = function() error("it was destroyed") end floats = {}
for i = 1, 10 do interface("Gui_third" .. i, true) end frames(90) check(every(right) and errors[1] == nil, "also if nobody says so: " .. tostring(errors[1]))
back() hud.forget()
---- the ones of player 2: the same as those of player 1, on the other output
for i = 1, 40 do interface("Gui_more" .. i, true) end local first = interface("Gui_ammunition", true) frames(60)
check(right(first) and hud.known.Gui_ammunition == 0.72, "the one of player 1 is measured")
local second = interface("Gui_ammunition", true, 2) local b = { g = second, phase = 0 } C.twin.bodies[1] = b local before = calls
frames(1) check(right(second), "the one of player 2 is right in the first frame it is seen") local first_time = calls - before
before = calls frames(1) check(right(second) and calls - before <= first_time, "and it is not measured")
fill(second) frames(1) check(right(second), "also when the engine fills its tables again") b.phase = 6 frames(200) check(right(second) and errors[1] == nil, "and never twice: " .. tostring(errors[1]))
back() check(clean(second) and clean(first), "both are given back as they were")
print("RESULT: the interfaces are given their shape")
