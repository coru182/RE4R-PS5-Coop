-- High Frame Rate on a PS5 Pro, and ray tracing, with a made-up game: none of them goes with a picture cut in two.
-- The way of High Frame Rate is the one read in the game: with it the console makes the picture big (PSSR), which it prepared
-- once for the whole screen; the game decides about that only when somebody asks, and leaves it out while it draws with one
-- more camera (the case, the figures, the results) with a switch of its own. Half a picture handed to PSSR closes the game.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local OUT, ASKED, FAST, RAYS = 0x20, 0x12, 141, 55
local game, files, logs, said, C, M = {}, {}, {}, {}, nil, nil
local clock, noted = 0, nil                     -- a hundred and twenty frames per second; when the note was written
local function obj(at, does) return setmetatable({ m = {}, at = at }, { __index = {
    get_address = function(o) return o.at end, add_ref = function(o) return o end,
    read_byte = function(o, i) return o.m[i] or 0 end, read_qword = function(o, i) return o.m[i] or 0 end,
    write_byte = function(o, i, v) assert(math.type(v) == "integer", "that is not a number") o.m[i] = v end,
    call = function(o, n, ...) local f = does[n:match("^[%w_]+")] if not f then error("not in the made-up game: " .. n) end return f(o, ...) end } }) end
local function start(what)                      -- the console is turned on; what was saved stays
    for k in pairs(game) do game[k] = nil end
    for k, v in pairs(what or {}) do game[k] = v end
    logs, said = {}, {}
    game.options = { [FAST] = game.fast and 1 or 0, [RAYS] = game.rays or 0 }
    local hook
    local switch = obj(0x1000, { set_Restricted = function(o, v) assert(type(v) == "boolean") o.m[OUT], o.m[ASKED] = v and 1 or 0, 1 end })
    local decides = obj(0x2000, {}) decides.m[0x18] = 0x1000
    game.switch, game.algorithm = switch, 0
    local function set(_, id, v) if not (game.stuck and game.stuck[id]) then game.options[id] = v switch.m[ASKED] = 1 end game.sets = (game.sets or 0) + 1 end
    local managers = { ["chainsaw.RenderingUtilityManager"] = not game.old and obj(0x3000, { get_SettingPSSR = function() return switch end }) or nil,
        ["chainsaw.OptionManager"] = obj(0x4000, { getCurrentOptionValue = function(_, id) return game.options[id] end, requestSetCurrentOptionValue = set, setCurrentOptionValue = set }) }
    local types = { ["via.render.UpscalingInterface"] = { hasInstance = function() return true end, getUpscalingAlgorithm = function() return game.algorithm end }, ["chainsaw.GraphicsSettingAggregatorPSSR"] = { doAggregateAndApply = true } }
    C = { n = 1000, wait = 0, board = { say = function(t) said[#said + 1] = t end } }
    local st = {}
    local env = setmetatable({ C = C, RAYTRACE = RAYS, single = function(n) return managers[n] end, hold = function(o) return o end,
        cast = { at = function(o, i) assert(o.m[i] == 0x1000) return switch end },
        log = { info = function(t) logs[#logs + 1] = t end }, thread = { get_hook_storage = function() return st end },
        json = { load_file = function(f) return files[f] end, dump_file = function(f, t) files[f] = t if t.trying then noted = clock end end }, os = { clock = function() return clock end },
        sdk = { find_type_definition = function(t) return types[t] and { get_method = function(_, n) local f = types[t][n] return f and (f == true and n or { call = function() return f() end }) or nil end } end,
            hook = function(m, a, b) assert(m == "doAggregateAndApply") hook = { a, b } end, to_managed_object = function(a) assert(a == 0x2000) return decides end } }, { __index = _G })
    M = assert(load(part("-- Some options of the game do not go with two cameras.", "local function outputs()", "\nreturn { rays = rays, clear = clear_way, back = option_back }"), "fast", "t", env))()
    function game.frame(n)                      -- the game at the end of a frame
        for _ = 1, n or 1 do
            C.n, clock = C.n + 1, clock + 1 / 120
            if switch.m[ASKED] == 1 then
                switch.m[ASKED] = 0
                if not game.deaf then hook[1]({ 7, 0x2000 }) end
                local on = game.options[FAST] == 1 and switch:read_byte(OUT) == 0
                if not game.deaf then hook[2]() end
                game.algorithm = on and 9 or 0
            end
            if game.half and game.algorithm == 9 then game.fell = true end
            C.pssr.step()
        end
    end
    switch.m[ASKED] = 1
    game.frame()
end
local function all(t) return table.concat(logs, "\n"):find(t, 1, true) ~= nil end
local function joins(most)                      -- the script waits for the way to be clear, and then the picture is cut in two
    local from = C.n
    for _ = 1, most or 400 do if M.clear() then game.half = true C.pssr.added() return C.n - from end game.frame() end
end
local function leaves() game.half = false C.wait = C.n + 30 end
local function after(n) for _ = 1, n or 100 do if C.pssr.hold then C.pssr.back() end if M.rays.was then M.back(M.rays) end game.frame() end end
local function case(open) C.menu = open game.switch:call("set_Restricted", open) end

start({})
check(joins() == 0 and #logs <= 1 and not next(files), "without High Frame Rate nobody waits and nothing is said")
check(game.switch:read_byte(OUT) == 0 and not game.sets, "and nothing of the game is changed")
case(true) game.frame(5) case(false) game.frame(5) leaves() after()
check(not C.pssr.hold and game.algorithm == 0 and not game.sets and not next(files), "nor when player 2 leaves")
start({ old = true, fast = true })
check(joins() == 0, "a game without that part is left alone")

start({ fast = true })
check(game.algorithm == 9, "with High Frame Rate the console makes the picture big for one player")
local n = joins()
check(n and n >= 45 and n < 100 and game.algorithm == 0, "it is out before the picture is cut in two, and the pictures on their way have gone")
check(all("High Frame Rate is on: leaving PSSR out") and all("PSSR is out after"), "and the report says so")
check(files["re4coop_pssr.json"].trying and not files["re4coop_pssr.json"].fine, "it is written down before, in case the game closes")
check(clock - noted > 0.6, "and there is time for that note to get to the disk: " .. string.format("%.2f s", clock - noted))
check(game.options[FAST] == 1 and not game.sets, "High Frame Rate itself stays on")
check(game.switch:read_byte(OUT) == 0, "the switch of the game stays as the game has it")
game.frame(300)
case(true) game.frame(3)
check(game.switch:read_byte(OUT) == 1, "the game leaves PSSR out for its case, as always")
case(false) game.frame(3)
check(game.switch:read_byte(OUT) == 0 and game.algorithm == 0 and not game.fell, "closing the case does not bring PSSR back with two players")
game.options[FAST] = 0 game.switch.m[ASKED] = 1 game.frame(3) game.options[FAST] = 1 game.switch.m[ASKED] = 1 game.frame(3)
check(game.algorithm == 0 and not game.fell, "nor does turning High Frame Rate on in the middle")
check(M.clear(), "and after a menu the picture is cut again at once")
game.frame(700)
check(files["re4coop_pssr.json"].fine and not files["re4coop_pssr.json"].trying and all("nine hundred frames without trouble"), "after nine hundred frames it is known to work")
leaves() C.menu = true after(90)
check(C.pssr.hold and game.algorithm == 0, "player 2 leaves: nothing is given back while a menu is open")
C.menu = false after(90)
check(not C.pssr.hold and game.algorithm == 9 and all("PSSR is up to the game again, which wanted it 4 times meanwhile"), "then the picture is made big again")
check(joins() and not files["re4coop_pssr.json"].trying, "the second time nothing has to be written down")
game.switch:call("set_Restricted", true) game.frame(3) leaves() after(90)
check(not C.pssr.hold and game.algorithm == 0, "if player 2 leaves while the game draws with another camera, PSSR stays out")
game.switch:call("set_Restricted", false) game.frame(3)
check(game.algorithm == 9 and not game.fell, "until the game takes its switch back")

start({ fast = true })
n = joins()
check(n >= 45 and n < 60, "from then on it takes less")
leaves() C.wanted = true
check(M.clear() and joins() == 0 and not game.fell, "player 2 leaves and joins again at once: nothing to wait for")

files = {} start({ fast = true }) M.clear() game.frame(10) M.clear()
check(files["re4coop_pssr.json"].trying, "player 2 leaves before the picture is cut")
leaves() after(90)
check(not files["re4coop_pssr.json"].trying and not files["re4coop_pssr.json"].fine and joins() and files["re4coop_pssr.json"].trying, "then nothing is known yet, and it is noted again the next time")
files = {} start({ fast = true }) joins() game.frame(2)         -- and here the game closes
start({ fast = true })
check(all("@High Frame Rate is turned off while two play") and files["re4coop_pssr.json"].hard, "if the game closed just after the picture was cut, it is told at the next start")
n = joins()
check(n and n < 120 and game.options[FAST] == 0 and game.algorithm == 0, "and High Frame Rate is turned off as a whole while two play")
game.options[FAST] = 1 game.switch.m[ASKED] = 1 game.frame(70)
n = joins()
check(n and n >= 45 and game.options[FAST] == 0, "also if somebody turns it on again in the middle")
leaves() after(90)
check(game.options[FAST] == 1 and game.algorithm == 9, "player 1 gets it back when player 2 leaves")
start({ fast = true })
check(not all("@High Frame Rate") and all("High Frame Rate is turned off while two play") and joins() and game.options[FAST] == 0, "from then on it is done without a message")
start({}) joins()
check(not game.sets, "and who has it off notices nothing")

files = {} start({ fast = true, deaf = true })
n = joins()
check(n and game.algorithm == 0 and game.options[FAST] == 0 and all("PSSR does not go out by itself"), "if PSSR does not go out by itself, High Frame Rate is turned off instead")
leaves() after(90)
check(game.options[FAST] == 1 and not files["re4coop_pssr.json"], "and given back, and the next time it is tried again")
start({ fast = true, deaf = true, stuck = { [FAST] = true } })
check(not joins(900) and not game.fell and #said == 1 and said[1].en:find("High Frame Rate") and said[1].es:find("High Frame Rate"), "if that does not work either, the picture is not cut and the players are told what to do")

start({ rays = 3 })
n = joins()
check(n and n >= 45 and n < 60 and game.options[RAYS] == 0, "ray tracing is turned off before the picture is cut in two")
for i = 1, 7 do
    game.options[RAYS] = 3 game.frame(70)
    if not joins() then check(false, "time " .. i) end
end
check(game.options[RAYS] == 0 and #said == 0, "as often as somebody turns it on again in the middle")
leaves() after(5)
check(game.options[RAYS] == 3, "and player 1 gets it back")
start({ rays = 2, stuck = { [RAYS] = true } })
check(not joins(900) and #said == 1 and said[1].en:find("ray tracing"), "if it does not go off, the picture is not cut and the players are told what to do")
print("all right")
