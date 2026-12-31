-- Player 1 rides something: the boat, the cart of the mine, the water scooter. There is one place and one camera, so player 2
-- waits until it ends, and meanwhile its controller counts for player 1. On its own, with a made-up game.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local logs, said, removed, hooks, fed = {}, {}, {}, {}, {}
local TOUCH, OPTIONS, TRIANGLE, L2 = 65536, 32768, 16, 512
local buttons, kind, held, open = 0, 0, false, {}
local C = { n = 100, one = {}, two = {}, bag = {}, wanted = true, fed = 0, dev = "device 2", board = { say = function(t) said[#said + 1] = t end, holds = function(i) return open[i] == true end } }
C.pad = { call = function(_, m) return m == "get_Button" and buttons or nil end }
local main = { call = function(_, m) assert(m == "get_BusyCameraType") return kind end }
local storage = {}
local env = setmetatable({ C = C, S = { stage = "ready" }, SLOT = 1, CROSS = 32, PAD = { TOUCH = TOUCH, OPTIONS = OPTIONS, TRIANGLE = TRIANGLE, L2 = L2 },
    log = { info = function(s) logs[#logs + 1] = s end }, single = function() return { call = function() return main end } end,
    remove = function(why) removed[#removed + 1] = why end, thread = { get_hook_storage = function() return storage end },
    try = function(_, f, ...) return f(...) end,
    sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_int64 = function(p) return p end, to_managed_object = function(p) return p end,
        find_type_definition = function(t) return { get_method = function(_, m) return t .. "." .. m end } end, hook = function(m, a, b) hooks[m] = { a, b } end } }, { __index = _G })
assert(load(part("C.RIDES = 2", "local function spawn_step()"), "ride", "t", env))()
local playing = assert(load(part("local function playing()", "local function stray()", " return playing"), "playing", "t", env))()
assert(load(part("local FEED = ", "---------------------------------------------------------------- directions of player 2"), "commands", "t", env))()
local BEFORE, AFTER = table.unpack(hooks["share.hid.Command.updateKeyAssign"])
local keys = { call = function(k, f, d, c, last) fed[#fed + 1] = c.name .. " from " .. d assert(f:find("^updateSub") and last == false) end }
local function ask(user) storage = {} fed = {} local r = BEFORE({ 7, { name = "commands of " .. user + 1 }, keys, user }) AFTER(0) return table.concat(fed, ", "), r end
---- walking
check(playing() == true and not C.riding, "on foot the screen is split")
local f, r = ask(0) check(f == "" and r == nil, "and each controller is for its own player")
f, r = ask(1) check(f == "commands of 2 from device 2" and r == "skip", "the second one too")
---- the ride
kind = 2 check(playing() == false and C.riding == true, "player 1 gets on the boat: one screen")
held = true C.p2 = { call = function(_, m) assert(m == "get_IsInGrappleDamage") return held end }
C.ride() check(#removed == 0 and C.two.grab.lost == true, "if an enemy has player 2, first it lets go")
held = false C.ride() check(#removed == 1 and removed[1] == "player 1 rides something" and #said == 1 and C.rides == 1, "and then player 2 waits, and they are told: " .. said[1].en)
held, C.two, C.rides = true, {}, 0 for _ = 1, 8 do C.ride() end check(#removed == 1, "it has two seconds for that")
C.ride() check(#removed == 2 and C.rides == 1, "and not more")
C.p2, env.S.stage = nil, "gone" C.ride() check(#removed == 2, "once is enough")
f = ask(0) check(f == "commands of 1 from device 2", "what the second controller does counts for player 1")
f = ask(1) check(f == "commands of 2 from device 2", "and for nobody else")
buttons = L2 check(ask(0) ~= "", "also with a button held")
for _, b in ipairs({ TOUCH, OPTIONS, TRIANGLE }) do buttons = b | L2 check(ask(0) == "", "but not to open the map, the pause or the case: " .. b) end
buttons = 0 C.menu = true check(ask(0) == "", "nor in a menu") C.menu = nil
open[2] = true check(ask(0) == "", "nor while it is in the menu of the co-op") open[2] = nil
open[1] = true f, r = ask(0) check(f == "" and r == "skip", "and when that is player 1 nobody steers") open[1] = nil
C.wanted = false check(ask(0) == "", "nor if player 2 is not in") C.wanted = true
C.pad = nil check(ask(0) == "", "nor without a controller") C.pad = { call = function() return buttons end }
---- a menu or a scene in the middle
kind = 8 check(playing() == false and C.riding == true and ask(0) == "", "with the case of player 1 open the ride is not over, and its controller is for the case")
kind = 10 check(playing() == false and C.riding == true, "nor in a scene")
kind = -1 check(playing() == false and C.riding == true, "nor when there is no camera for a moment")
kind = 2 playing() check(ask(0) ~= "", "back in the boat both count again")
---- it ends
kind = 0 check(playing() == true and C.riding == nil, "on foot again: the screen can be split")
check(ask(0) == "", "and each controller is for its own player")
kind = 14 playing() buttons = 0 ask(0) buttons = 32 check(ask(0) == "commands of 1 from device 2", "the window of a new item is closed by either of them, as before")
---- either of them stops the game
C.p2, kind = {}, 0 playing() buttons = OPTIONS C.halt = { n = C.n }
check(ask(0) == "commands of 1 from device 2", "the button of the pause of the second controller is added to what player 1 presses")
f, r = ask(1) check(f == "commands of 2 from device 2" and r == "skip", "and player 2 goes on as always")
buttons = OPTIONS | L2 check(ask(0) == "" and C.halt, "not with something else pressed: player 1 would do it too")
buttons = 0 check(ask(0) == "" and C.halt, "let go, nothing is added while the menu comes")
C.n, C.menu = C.n + 20, true check(ask(0) ~= "" and C.halt.menu, "the menu is open: both controllers count in it") buttons = L2 check(ask(0) ~= "", "with any button") buttons = TOUCH check(ask(0) ~= "", "all of them")
C.menu = nil check(ask(0) == "" and C.halt == nil, "closed: each one for its own player")
C.menu = true check(ask(0) == "", "a menu that player 1 opens is for player 1") C.menu = nil
buttons, C.halt = OPTIONS, { n = C.n } C.n = C.n + 61 check(ask(0) == "" and C.halt == nil, "if no menu comes in a second it is forgotten")
C.halt = { n = C.n } C.p2 = nil check(ask(0) == "" and C.halt == nil, "nor if player 2 is not there any more")
print("ride: all right")
