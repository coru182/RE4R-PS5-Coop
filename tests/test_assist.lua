-- Aim assist for player 2, on its own: a made-up game with enemies, walls and a camera that comes close as it does when
-- the player aims.
local src = io.open("ingame/coop.lua"):read("a")
local from = src:find(";(function()\nlocal assist = {", 1, true)
local block = src:sub(from, src:find("\nend)()", from, true) + 6)
local checks = 0
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end checks = checks + 1 print("ok   " .. what) end
local pi, sin, cos = math.pi, math.sin, math.cos
---- a made-up game
local held = 0
local O = {}
O.__index = O
local function obj(calls) return setmetatable({ calls = calls }, O) end
function O:call(n, ...)
    local f = self.calls[n]
    if f == nil then error("not in the made-up game: " .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
local list, walls, asked, game, may = {}, {}, 0, 0, false
local function enemy(x, y, z, k)                -- its feet; the chest is 1.3 m above
    k = k or {}
    local e
    local bone = not k.boneless and obj({ get_Valid = function() return not e.bodiless end, get_Position = function() assert(not e.bodiless, "asked to a body that is gone") return { x = e.x, y = e.y + (k.tall or 1.3), z = e.z } end }) or nil
    local body = obj({ get_Transform = obj({ ["getJointByName(System.String)"] = function(_, n) assert(n == "Spine_2") return bone end }) })
    e = obj({ get_Valid = function() return not e.gone end, get_HitPoint = obj({ get_IsLive = function() return not e.dead end }), get_Position = function() return { x = e.x, y = e.y, z = e.z } end, get_BodyGameObject = body })
    e.x, e.y, e.z, e.tall = x, y, z, k.boneless and 1.1 or k.tall or 1.3
    list[#list + 1] = e
    return e
end
local p2 = obj({ get_Position = { x = 0, y = 0, z = 0 } })
local logs, fails = {}, 0
local C = { p2 = p2, play = true, yaw = 0, pitch = -0.1, low = -1, high = 0.9, n = 0, set = { assist = 1 }, two = {}, bag = {}, board = { holds = function() return false end } }
local env = setmetatable({ C = C, min = math.min, max = math.max, abs = math.abs, sin = sin, cos = cos, pi = pi, sqrt = math.sqrt, hold = function(o) held = held + 1 return o end,
    log = { info = function(s) logs[#logs + 1] = s end },
    manager = function() return obj({ get_EnemyContextList = obj({ get_Count = function() return #list end, get_Item = function(_, i) return list[i + 1] end }) }) end,
    single = function(n) assert(n == "chainsaw.OptionManager") return obj({ ["getCurrentOptionValue(chainsaw.option.OptionID)"] = function(_, id) assert(id == 68) asked = asked + 1 return game end }) end,
    sdk = { find_type_definition = function(t) assert(t == "chainsaw.option.OptionDefinition") return { get_method = function(_, m) assert(m == "isAimAssistSelectable") return { call = function() return may end } end } end },
    wall = function(x, y, z, ex, ey, ez)        -- walls stand across the way at a distance along Z, from one X to another
        local first
        for _, w in ipairs(walls) do
            local r = (w.z - z) / (ez - z)
            if r > 0 and r < 1 then
                local at = x + (ex - x) * r
                if at > w.from and at < w.to then local d = r * math.sqrt((ex - x) ^ 2 + (ey - y) ^ 2 + (ez - z) ^ 2) if not first or d < first then first = d end end
            end
        end
        return first
    end }, { __index = _G })
assert(load(block, "assist", "t", env))()
local assist = C.assist
---- the camera of player 2: over its shoulder, and closer when it aims
local dist = 2.1
local function look()
    dist = dist + ((C.aim and 1.05 or 2.1) - dist) * 0.18
    local x, y, z = sin(C.yaw) * cos(C.pitch), sin(C.pitch), cos(C.yaw) * cos(C.pitch)
    local side = 0.42
    C.fwd = { x = x, y = y, z = z }
    C.eye = { x = -cos(C.yaw) * side - x * dist, y = 1.5 - y * dist, z = sin(C.yaw) * side - z * dist }
end
local function off(e)                           -- degrees between the crosshair and its chest
    local x, y, z = e.x - C.eye.x, e.y + e.tall - C.eye.y, e.z - C.eye.z
    return math.deg(math.acos(math.min(1, (x * C.fwd.x + y * C.fwd.y + z * C.fwd.z) / math.sqrt(x * x + y * y + z * z))))
end
local DT = 1 / 60
local turned = 0                                -- the most it has turned in a frame, in degrees
local function run(n, stick)
    for _ = 1, n or 1 do
        C.n = C.n + 1
        if stick then C.yaw = (C.yaw - stick * DT) % (2 * pi) end
        local yaw, pitch = C.yaw, C.pitch
        local ok, e = pcall(assist.step, DT, stick ~= nil and stick ~= 0)
        if not ok then fails = fails + 1 print("     " .. e) end
        local d = math.abs((C.yaw - yaw + pi) % (2 * pi) - pi) + math.abs(C.pitch - pitch)
        turned = math.max(turned, math.deg(d))
        look()
    end
end
local function start(how, ...)                  -- not aiming, looking ahead
    list, walls, C.aim, C.yaw, C.pitch, C.set.assist = { ... }, {}, false, 0, -0.05, how
    C.close, C.menu, C.bag.on, C.two.down, C.two.held = nil, nil, nil, nil, nil
    run(40)
end
local function gap() return math.abs((C.yaw + pi) % (2 * pi) - pi) + math.abs(C.pitch + 0.05) end       -- how far it is from where it started
---- off
start(0) local a = enemy(1, 0, 6) C.aim = true run(60) check(gap() < 1e-9 and assist.n == 0, "off: nothing moves")
---- once
start(1) a = enemy(1.2, 0, 6) local far = off(a) turned = 0 C.aim = true run(1) check(gap() > 0.01 and off(a) < far, "it starts with the first frame")
run(6) check(off(a) < 1 and turned > 1, string.format("on the chest in a tenth of a second: %.1f degrees off, and it was %.1f", off(a), far))
run(20) check(off(a) < 0.1, string.format("and there once the camera has come close: %.2f", off(a)))
check(assist.n == 1 and logs[1]:find("an enemy", 1, true) and not logs[1]:find("without a chest", 1, true), "the report says so: " .. logs[1])
local yaw = C.yaw a.x = 3 run(60) check(C.yaw == yaw, "after that the player aims: it does not follow")
C.aim = false run(20) check(C.yaw == yaw, "nothing when it stops aiming") a.x = 0.5 C.aim = true run(30) check(off(a) < 0.1 and assist.n == 2, "and the next time, again")
start(1) a = enemy(1.2, 0, 6) local n = assist.n C.aim = true run(1, 0.5) run(40) check(off(a) > 5 and assist.n == n, "with the stick moving when it starts to aim, it stays out")
start(1) a = enemy(1.2, 0, 6) C.aim = true run(3) yaw = C.yaw run(1, -0.5) run(40) check(math.abs(C.yaw - yaw) < 0.02 and off(a) > 0.5, "and the stick stops it halfway")
---- which one
start(1) a = enemy(2, 0, 7) local b = enemy(-0.6, 0, 7) C.aim = true run(30) check(off(b) < 0.1, "the one closest to the crosshair")
start(1) a = enemy(1.6, 0, 7) b = enemy(-0.6, 0, 7) walls = { { z = 4, from = -3, to = 0.1 } } C.aim = true run(30) check(off(a) < 0.1, "not the one behind a wall, but the next")
start(1) a = enemy(-0.6, 0, 7) walls = { { z = 4, from = -9, to = 9 } } C.aim = true run(30) check(gap() < 1e-9, "nobody in sight: nothing moves")
start(1) a = enemy(1.6, 0, 7) b = enemy(-0.6, 0, 7) b.dead = true local c = enemy(-0.5, 0, 6) c.gone = true C.aim = true run(30) check(off(a) < 0.1, "nor one that is dead, or gone")
start(1) enemy(4, 0, 4) C.aim = true run(30) check(gap() < 1e-9, "one at the edge of the view is not for it")
start(1) enemy(0.2, 0, -1) enemy(0.1, 0, 0.1) C.aim = true run(30) check(gap() < 1e-9, "nor one between the camera and player 2, or behind")
start(1) enemy(0.3, 0, 26) C.aim = true run(30) check(gap() < 1e-9, "nor one too far")
start(1) a = enemy(3.4, 0, 20) C.aim = true run(30) check(gap() < 1e-9, "far away the crosshair has to be closer")
start(1) a = enemy(1.2, 0, 20) C.aim = true run(30) check(off(a) < 0.1, "and then it works too")
start(1) a = enemy(1, 0, 6, { boneless = true }) C.aim = true run(30) check(off(a) < 0.1 and logs[#logs]:find("without a chest", 1, true), "one without that bone: about there")
start(2) a = enemy(1, 0, 6) C.aim = true run(30) a.bodiless = true n = #logs run(30) check(#logs == n and C.assist.who, "its body is gone and it is not: about there too")
start(1) a = enemy(0.5, -7, 4) C.pitch = -0.95 run(1) C.aim = true run(30) check(C.pitch >= C.low, "not further down than the player can look")
---- and it follows
start(2) a = enemy(1.2, 0, 6) C.aim = true run(30) turned = 0
for _ = 1, 120 do a.x = a.x - 1.5 * DT run(1) end check(off(a) < 2.5 and turned < 1.5, string.format("it stays on one that walks: %.1f degrees behind", off(a)))
turned = 0 a.x = a.x + 2.5 run(1) check(turned <= math.deg(1.5 * DT) * 2 + 1e-6, "it never jumps after it") run(120) check(off(a) < 0.5, "but gets there")
run(6, 0.6) yaw = C.yaw run(12) check(C.yaw == yaw and off(a) > 2, "the stick lets go of it") run(60) check(off(a) < 0.5, "left alone and still close, it goes back to it")
run(12, 1) run(90) check(off(a) > 8, "not so close, it does not")
start(2) a = enemy(1.2, 0, 6) C.aim = true run(30) a.dead = true yaw = C.yaw a.x = 0 run(60) check(C.yaw == yaw, "a dead one is left")
start(2) a = enemy(1.2, 0, 6) C.aim = true run(30) walls = { { z = 3, from = -9, to = 9 } } run(12) yaw = C.yaw a.x = 0 run(60) check(C.yaw == yaw, "and so is one that goes behind a wall")
---- when it is not the moment
for _, k in ipairs({ { "menu", C }, { "on", C.bag }, { "down", C.two }, { "held", C.two }, { "close", C } }) do
    start(2) a = enemy(1.2, 0, 6) k[2][k[1]] = true C.aim = true run(60) check(gap() < 1e-9, "not with " .. k[1])
    k[2][k[1]] = nil run(30) check(off(a) < 0.5, "then yes")
end
C.board.holds = function(p) return p == 2 end start(1) enemy(1.2, 0, 6) C.aim = true run(30) check(gap() < 1e-9, "nor while the menu of the co-op has its buttons") C.board.holds = function() return false end
start(1) enemy(1.2, 0, 6) C.aim, C.p2 = true, nil run(30) check(gap() < 1e-9, "nor without player 2") C.p2 = p2
---- as player 1 has it
start(-1) a = enemy(1.2, 0, 6) game, asked = 1, 0 C.aim = true run(30) check(gap() < 1e-9 and asked == 0, "as player 1: the game only has it in its easiest mode")
may, C.n = true, C.n + 200 start(-1) a = enemy(1.2, 0, 6) C.aim = true run(30) check(off(a) < 0.1 and asked == 1, "with it, what player 1 chose") a.x = 3 run(60) check(off(a) > 5 and asked == 1, "that was once") run(100) check(asked == 2, "it is asked every two seconds, not in every frame")
game, C.n = 2, C.n + 200 start(-1) a = enemy(1.2, 0, 6) C.aim = true run(30) a.x = 0.6 run(60) check(off(a) < 1, "and this is following")
game, C.n = 0, C.n + 200 start(-1) a = enemy(1.2, 0, 6) C.aim = true run(30) check(gap() < 1e-9, "player 1 has it off")
check(fails == 0, "nothing failed") print("     " .. assist.report())
print("RESULT: aim assist, " .. checks .. " checks")
