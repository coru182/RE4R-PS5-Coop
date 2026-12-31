-- The options menu, on its own: it is given buttons, and what it draws is kept.
local shapes, sizes, size = {}, {}, 16
local function wide(s) return utf8.len(s) * size * 0.52 end
local function put(k) return function(...) shapes[#shapes + 1] = { k, ... } end end
draw = { filled_rect = put("rect"), outline_rect = put("frame"), filled_circle = put("circle"), outline_circle = put("ring"), filled_quad = put("quad"), line = put("line"),
    text = function(s, x, y, c) shapes[#shapes + 1] = { "text", s, x, y, c, size } end }
imgui = { push_font_size = function(n) sizes[#sizes + 1] = size size = n end, pop_font_size = function() size = table.remove(sizes) end, calc_text_size = function(s) return { x = wide(s), y = size } end }
log = { info = function(s) print("FAIL " .. s) os.exit(1) end }
dofile("ingame/menu.lua")
local function check(ok, what) if not ok then print("FAIL " .. what) os.exit(1) end print("ok   " .. what) end

local UP, DOWN, LEFT, RIGHT, CROSS, CIRCLE, L1, R1, L3, R3 = 1, 2, 4, 8, 32, 128, 256, 1024, 4096, 8192
local v = { speed = 100, invert = false, who = "leon", joined = false }
local seen = { tap = 0, saved = 0, joined = 0, sounds = {}, opened = 0, closed = 0 }
local lang, may = "en", true
local menu = coop_menu({
    game = "RESIDENT EVIL 4", version = "0.1.0 alpha", lang = function() return lang end, ready = function() return may end,
    area = function(p) if v.joined and p > 0 then return (p - 1) * 960, 0, 960, 1080 end return 0, 0, 1920, 1080 end,
    tap = function(p) seen.tap = seen.tap + p end, changed = function() seen.saved = seen.saved + 1 end,
    opened = function() seen.opened = seen.opened + 1 end, closed = function() seen.closed = seen.closed + 1 end,
    sound = function(s) seen.sounds[#seen.sounds + 1] = s end,
    pages = {
        { title = { en = "PLAY", es = "JUGAR" },
            { label = { en = "Continue", es = "Continuar" }, help = { en = "Close this menu and carry on playing.", es = "Cierra este menú y sigue la partida." }, action = function() end, close = true },
            { label = function() return v.joined and { en = "Player 2 leaves", es = "Sale el jugador 2" } or { en = "Player 2 joins", es = "Entra el jugador 2" } end,
                help = { en = "The same as holding the touchpad and pressing Options on controller 2.", es = "Lo mismo que mantener el panel táctil y apretar Options en el control 2." },
                action = function() v.joined = not v.joined seen.joined = seen.joined + 1 end, close = true },
            { label = { en = "Bring player 2 to player 1", es = "Traer al jugador 2 con el 1" }, help = "x", enabled = function() return v.joined, { en = "Player 2 is not playing.", es = "El jugador 2 no está jugando." } end, action = function() seen.bring = true end } },
        { title = { en = "PLAYER 2", es = "JUGADOR 2" },
            { head = { en = "CHARACTER", es = "PERSONAJE" } },
            { label = { en = "Look", es = "Aspecto" }, help = "y", get = function() return v.who end, set = function(x) v.who = x end, values = function() return { { "leon", "Leon" }, { "ada", "Ada" }, { "luis", "Luis" } } end },
            { head = { en = "HELP", es = "AYUDA" } },
            { label = { en = "Endless ammunition", es = "Balas infinitas" }, help = "z", get = function() return v.ammo end, set = function(x) v.ammo = x end, values = "switch" } },
        { title = { en = "HELP", es = "AYUDA" },
            { label = { en = "Dodge", es = "Esquivar" }, value = "R1", help = "the same as player 1" },
            { label = { en = "Report", es = "Informe" }, value = function() return seen.long and ("/data/"):rep(10) or "a file" end, help = "w" },
            { label = { en = "Start over", es = "Empezar de nuevo" }, help = "it erases things", sure = { en = "Press again", es = "Apretá otra vez" }, action = function() seen.erased = (seen.erased or 0) + 1 end } },
    },
})
local now, pad = 0, { { buttons = 0 }, { buttons = 0 } }
local function frames(n) for _ = 1, n do now = now + 1 / 60 menu.step(pad, now) end end
local function press(p, b) pad[p].buttons = b frames(3) pad[p].buttons = 0 frames(3) end
local function texts() shapes = {} menu.draw() local s = {} for _, e in ipairs(shapes) do if e[1] == "text" then s[#s + 1] = e[2] end end return table.concat(s, "|") end

check(not menu.open and texts() == "", "closed: it draws nothing")
pad[2].buttons = L3 | R3 frames(20) pad[2].buttons = L3 frames(2) pad[2].buttons = 0 frames(2)
check(seen.tap == 2 and not menu.open, "a short press of both sticks is for something else")
may = false pad[1].buttons = L3 | R3 frames(70) check(not menu.open, "it does not open when the game cannot have it") pad[1].buttons = 0 frames(2) may = true
check(seen.tap == 2, "and that long press is not a short one")
pad[1].buttons = L3 | R3 frames(59) check(not menu.open, "not before a second") frames(4)
check(menu.open == 1 and seen.opened == 1 and menu.holds(1) and not menu.holds(2), "both sticks for a second: open for that player")
frames(100) check(menu.open == 1, "holding them longer does nothing else")
pad[1].buttons = 0 frames(2)
check(texts():find("Continue|") and texts():find("Close this menu") and texts():find("CO%-OP OPTIONS") and texts():find("0.1.0 alpha", 1, true), "it draws the title, the options and the help")
press(2, CIRCLE) press(2, DOWN) check(menu.open == 1 and texts():find("Close this menu"), "the other controller does not move it")
press(1, DOWN) check(texts():find("holding the touchpad"), "down chooses the next one")
press(1, DOWN) check(texts():find("Player 2 is not playing."), "one that cannot be used says why")
press(1, CROSS) check(not seen.bring and seen.sounds[#seen.sounds] == "no" and menu.open, "and does nothing")
press(1, DOWN) check(texts():find("Close this menu"), "after the last one, the first")
press(1, UP) press(1, UP) check(texts():find("holding the touchpad"), "up goes back")
press(1, CROSS)
check(seen.joined == 1 and not menu.open and seen.closed == 1, "Cross does it, and that one closes the menu")
check(not menu.holds(1), "once everything is let go, the buttons are for the game again")
pad[2].buttons = L3 | R3 frames(62) pad[2].buttons = 0 frames(1)
check(menu.open == 2, "player 2 can open it too")
local far = true
shapes = {} menu.draw()
for _, e in ipairs(shapes) do if e[1] == "rect" and (e[2] < 960 or e[2] + e[4] > 1921) then far = false end end
check(far and #shapes > 30, "and it stays in the half of player 2 (" .. #shapes .. " pieces)")
check(texts():find("Player 2 leaves"), "the option says what it would do now")
press(2, DOWN) press(2, DOWN) press(2, CROSS) check(seen.bring and menu.open == 2, "one that does not close it leaves it open")
press(2, R1) check(texts():find("CHARACTER") and texts():find("Leon"), "R1 changes the page, and a heading is not chosen")
press(2, RIGHT) check(v.who == "ada" and seen.saved == 1, "right takes the next value")
press(2, LEFT) press(2, LEFT) check(v.who == "luis", "left goes back, and round")
press(2, DOWN) press(2, CROSS) check(v.ammo == true and texts():find("|On"), "a switch goes on with Cross, over the heading")
lang = "es" check(texts():find("Balas infinitas") and texts():find("|Sí") and texts():find("OPCIONES DEL CO%-OP"), "in Spanish")
press(2, L1) check(texts():find("Traer al jugador 2 con el 1") and texts():find("|x|"), "L1 goes back a page, to the option it was on")
lang = "en" press(2, R1) press(2, R1)
check(texts():find("Dodge|R1|Report|a file|Start over|the same as player 1", 1, true), "a page of help: what is only read goes where the values go")
local function arrows() local n = 0 for _, e in ipairs(shapes) do if e[1] == "quad" and e[10] == 0xFFFFFFFF then n = n + 1 end end return n end
local before, saved, none = #seen.sounds, seen.saved, arrows()
press(2, CROSS) press(2, RIGHT)
check(#seen.sounds == before and seen.saved == saved and menu.open == 2, "pressing something there does nothing, without a sound")
press(2, L1) texts() check(none == 0 and arrows() == 4, "and it has no arrows, unlike an option with values")
press(2, R1)
seen.long = true texts()
for _, e in ipairs(shapes) do if e[1] == "text" and e[2]:find("^/data/") then size = e[6] check(size < 25 and e[3] > 960 + 20 + 38 + 60 and e[3] + wide(e[2]) <= 1900, "a long one goes smaller, and does not touch the label") end end
size, seen.long = 16, nil
press(2, DOWN) press(2, DOWN) press(2, CROSS) check(not seen.erased and texts():find("Start over|Press again", 1, true), "what cannot be undone asks again")
press(2, DOWN) press(2, UP) check(texts():find("Start over|it erases things", 1, true), "going to another one forgets the first press")
press(2, CROSS) press(2, CROSS) check(seen.erased == 1 and not texts():find("Press again", 1, true), "and the second press in a row does it, once")
press(2, CROSS) check(seen.erased == 1, "the next one asks again")
press(2, L1) press(2, L1) lang = "es"
pad[2].buttons = CIRCLE frames(3)
check(not menu.open and menu.holds(2), "Circle closes it, and the press does not reach the game")
pad[2].buttons = 0 frames(2) check(not menu.holds(2), "until it is let go")
menu.say({ en = "Player 2 left", es = "Salió el jugador 2" }, 100) check(texts() == "Salió el jugador 2", "a message over the game")
pad[2] = false frames(3) check(true, "a missing controller is fine")
pad[1].buttons = L3 | R3 frames(62) pad[1].buttons = 0 frames(1) check(menu.open == 1, "open again") pad[1] = false frames(1) check(not menu.open, "without its controller it closes")
print("menu: everything as expected")
