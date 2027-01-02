-- What the options menu offers here: every page and option as it is drawn, in both languages, and what goes to the report.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) end
local n = 0
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end n = n + 1 print("ok   " .. what) end
---- the screen: what is written, and how wide
local texts, sizes, size, now = {}, {}, 16, 100
local function wide(s) return utf8.len(s) * size * 0.52 end
local nothing = function() end
draw = { filled_rect = nothing, outline_rect = nothing, filled_circle = nothing, outline_circle = nothing, filled_quad = nothing, line = nothing,
    text = function(s, x, y) texts[#texts + 1] = { s = s, x = x, y = y, w = wide(s), h = size } end }
imgui = { push_font_size = function(k) sizes[#sizes + 1] = size size = k end, pop_font_size = function() size = table.remove(sizes) end, calc_text_size = function(s) return { x = wide(s), y = size } end }
---- the game
local logs, spanish, values, done, C = {}, false, {}, {}, nil
log = { info = function(s) logs[#logs + 1] = s end }
os.clock = function() return now end
local cam, S, cast = { on = false }, { stage = "ready" }, { list = { { name = "Ada" } }, look = nothing, pick = function(v) done.look = v or "none" end, changed = nil, settle = nothing }
C = { n = 1000, BUILD = 14, VERSION = "Co-op 0.1.0 alpha", p1 = {}, p2 = {}, pad = {}, play = true, armed = 1, wanted = true, two = {}, one = {}, hands = {}, pssr = { working = function() return true end }, bag = { sound = nothing, close = nothing }, feel = { loosen = nothing },
    save_set = function() done.saved = (done.saved or 0) + 1 end, toggle = function() done.toggle = true end, forget = function() done.forget = true end, supply = function() done.supply = true end, state = function() logs[#logs + 1] = "THE STATE" end }
local env = setmetatable({ C = C, S = S, cam = cam, cast = cast, min = math.min, max = math.max, RAYTRACE = 55, log = log, bring = function() done.bring = true end, SLOT = 1,
    try = function(name, f, ...) local ok, e = pcall(f, ...) if not ok then error(name .. ": " .. tostring(e), 0) end return e end,
    single = function() return { call = function(_, _, id) return values[id] or 0 end } end,
    sdk = { find_type_definition = nothing, call_native_func = function() return spanish and 5 or 1 end } }, { __index = _G })
env.coop_menu = assert(loadfile("ingame/menu.lua", "t", env))() or env.coop_menu
assert(load(part("C.USUAL, C.set = ", "\n"), "usual", "t", env))()
for k, v in pairs(C.USUAL) do C.set[k] = v end
assert(load(part(";(function()\nlocal GUI, SPANISH", "function C.board_step()") .. " end)()", "pages", "t", env))()
local menu = C.board
---- going through it
local UP, DOWN, LEFT, RIGHT, CROSS, CIRCLE, L1, R1, L3, R3 = 1, 2, 4, 8, 32, 128, 256, 1024, 4096, 8192
local function step(who, b, dt) now = now + (dt or 0.02) local p = { { buttons = 0, x = 0, y = 0 }, { buttons = 0, x = 0, y = 0 } } p[who].buttons = b menu.step(p, now) end
local function press(who, b) step(who, b) step(who, 0) end
local function open(who) step(who, L3 | R3) step(who, L3 | R3, 1.1) step(who, 0) check(menu.open == who, "player " .. who .. " opens it") end
local function seen() texts = {} menu.draw() local out = {} for _, t in ipairs(texts) do out[#out + 1] = t.s end return table.concat(out, "|") end
local function fits(left, right)                -- nothing goes out of the menu, nor over what is beside it
    for i, t in ipairs(texts) do
        if t.x < left or t.x + t.w > right or t.y < 60 or t.y + t.h > 1020 then return false, t.s end
        for j = 1, i - 1 do
            local u = texts[j]
            if t.s ~= "" and u.s ~= "" and t.x < u.x + u.w and u.x < t.x + t.w and t.y < u.y + u.h * 0.8 and u.y < t.y + t.h * 0.8 then return false, u.s .. " / " .. t.s end
        end
    end
    return true
end
for _, half in ipairs({ false, true }) do
    cam.on = half
    for _, es in ipairs({ false, true }) do
        spanish, C.n = es, C.n + 1000
        open(2)
        local pages, all = 0, {}
        local first
        check(("|" .. seen() .. "|"):find("|0.1.0 alpha, build 14|", 1, true), "at the top it says which one is running")
        repeat
            pages = pages + 1
            local t, last = seen(), nil
            first = first or texts[3].s
            for _ = 1, 14 do                    -- each option, with its help
                t = seen()
                local ok, what = fits(half and 960 + 20 or 430, half and 1900 or 1490)
                if not ok or t:find("nil", 1, true) or t:find("table:", 1, true) or t:find("function", 1, true) then check(false, string.format("%s, %s, page %d: %s", half and "half a screen" or "the whole screen", es and "Spanish" or "English", pages, tostring(what or t))) end
                all[#all + 1] = t
                press(2, DOWN)
                if seen() == last then break end
                last = t
            end
            press(2, R1)
            seen()
        until texts[3].s == first or pages > 9
        all = table.concat(all, "|")
        check(pages == 5, string.format("%s, %s: five pages, and everything has a text and its place", half and "half a screen" or "the whole screen", es and "Spanish" or "English"))
        if es then check(all:find("BOTONES DEL JUGADOR 2", 1, true) and all:find("Marcar este momento", 1, true) and all:find("Mantener X", 1, true) and not all:find("Hold Cross", 1, true), "in Spanish")
        else check(all:find("PLAYER 2'S BUTTONS", 1, true) and all:find("Mark this moment", 1, true) and all:find("0.1.0 alpha, build 14", 1, true) and all:find("/data/re4core/re4coop.txt", 1, true), "in English") end
        press(2, CIRCLE) check(menu.open == nil, "closed")
    end
end
spanish, C.n = false, C.n + 1000
---- what cannot be undone asks twice
local HELP = { ["Copy player 1's case"] = "loses what they had", ["Restore defaults"] = "Puts every option", ["Mark this moment"] = "Something looks wrong", ["Friendly fire"] = "also hurt the other", ["Debug messages"] = "notices of the mod" }
local function find(what)                       -- goes to an option: its help is on the screen only when it is the chosen one
    for _ = 1, 5 do
        for _ = 1, 14 do
            if seen():find(HELP[what], 1, true) then return true end
            press(2, DOWN)
        end
        press(2, R1)
    end
end
open(2)
check(find("Copy player 1's case"), "the option to copy the case")
press(2, CROSS) check(menu.open == 2 and not done.forget and seen():find("Press again", 1, true), "the first press asks")
press(2, CROSS) check(menu.open == nil and done.forget, "the second one does it")
open(2)
check(find("Friendly fire"), "friendly fire")
press(2, RIGHT) check(C.set.friendly == true and done.saved >= 1, "changed and saved")
check(find("Restore defaults"), "and back to how it was")
press(2, CROSS) check(C.set.friendly == true, "it asks first") press(2, CROSS) check(C.set.friendly == false, "and then does it")
---- a moment is marked
values[78], values[55] = 1, 0
logs, now = {}, now + 5
check(find("Mark this moment"), "the option to mark a moment")
press(2, CROSS)
local text = table.concat(logs, "\n")
check(menu.open == nil and text:find("MARK 1, at frame " .. C.n, 1, true) and text:find("THE STATE", 1, true), "the report says when, and what was going on")
check(text:find("options of the game: priority 1, speed mode 0", 1, true) and text:find("PSSR on", 1, true) and text:find("options of the co-op: aim 100, alone 30, assist -1, auto false, camera 100, damage 2, endless 0, enemies 100", 1, true), "and how everything is set")
check(seen() == "Moment 1 marked in the report", "and so does the screen: " .. seen())
now = now + 5 C.mark() check(seen() == "Moment 2 marked in the report", "each one has its number")
---- what the mod says about itself can be turned off
local NEWS, WHY = { news = true, en = "Player 2 left", es = "Salió el jugador 2" }, { en = "No room", es = "No hay lugar" }
local function told(t) now = now + 90 C.board.say(t, 3) return seen() end
check(C.set.messages == true and told(NEWS) == "Player 2 left" and told(WHY) == "No room", "to begin with, everything is said")
now = now + 90
open(2)
check(find("Mark this moment"), "in the page of the report,") press(2, DOWN) check(seen():find("notices of the mod", 1, true) and seen():find("Debug messages", 1, true), "below the option to mark a moment, there is one for that")
local saved = done.saved
press(2, RIGHT) check(C.set.messages == false and done.saved > saved, "off, and it is saved")
press(2, CIRCLE)
logs = {}
check(told(NEWS) == "" and logs[1] == "not shown: Player 2 left", "then what only tells how things are going is not on the screen, only in the report")
check(told(WHY) == "No room", "and what cannot be done is")
C.board.say(WHY, 60) C.board.say(nil) check(seen() == "", "one is taken away as always")
open(2) check(find("Debug messages"), "it is still there") press(2, LEFT) check(C.set.messages == true, "on again") press(2, CIRCLE)
check(told(NEWS) == "Player 2 left", "and it is said")
now = now + 90
C.p1 = nil logs = {} C.mark() check(#logs == 3 and logs[1]:find("MARK 3", 1, true), "also when there is nobody to tell about")
---- how fast it goes
C.p1, C.play, cam.on = {}, true, false
C.rate.report()
local function run(frames, dt) for _ = 1, frames do C.n, now = C.n + 1, now + dt C.rate.step() end end
run(600, 1 / 60) check(C.rate.report():find("^with one player 60%.0, in the worst second 60%.0 %(10 s%)$"), "sixty frames per second with one player")
check(C.rate.report() == "not measured", "it starts again after each time it is told")
cam.on = true run(300, 1 / 60) run(40, 1 / 30) run(300, 1 / 60)
local t = C.rate.report() check(t:find("with two players 5%d%.%d, in the worst second [34]%d%.%d") and not t:find("one player"), "with two, and a slow moment is told: " .. t)
run(120, 1 / 60) now = now + 8 run(1, 0) run(120, 1 / 60)
t = C.rate.report() check(t:find("with two players 60%.0, in the worst second [56]%d%.%d %(4 s%)"), "a load is not slowness: " .. t)
C.play = false run(300, 1 / 20) C.play = true run(200, 1 / 60)
t = C.rate.report() check(t:find("60%.0, in the worst second 60%.0 %(3 s%)"), "nor what happens in a scene or a menu: " .. t)
print("RESULT: the options menu of the co-op, " .. n .. " checks")
