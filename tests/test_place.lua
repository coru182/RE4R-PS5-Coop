-- Where player 2 comes in, on its own, with made-up walls and floors: always where there is floor and nothing between it and
-- player 1; and what happens if it falls anyway.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local V = {}
V.__index = V
local function vec(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
local function turn(deg)                        -- a rotation around the vertical axis: only what is asked of it here
    local a = math.rad(deg)
    return setmetatable({}, { __mul = function(_, v) return vec(v.x * math.cos(a) + v.z * math.sin(a), v.y, v.z * math.cos(a) - v.x * math.sin(a)) end })
end
---- the world: boxes, and rays that stop at the first one; "ground" is a height for each place, or nothing
local boxes, ground, rays = {}, nil, 0
local function box(x1, y1, z1, x2, y2, z2) boxes[#boxes + 1] = { x1, y1, z1, x2, y2, z2 } end
local function wall(x, y, z, ex, ey, ez, what)
    rays = rays + 1
    local o, d, near = { x, y, z }, { ex - x, ey - y, ez - z }, nil
    local l = math.sqrt(d[1] ^ 2 + d[2] ^ 2 + d[3] ^ 2)
    for _, b in ipairs(boxes) do
        local t0, t1 = 0, 1
        for i = 1, 3 do
            if math.abs(d[i]) < 1e-9 then if o[i] < b[i] or o[i] > b[i + 3] then t1 = -1 end
            else
                local a, c = (b[i] - o[i]) / d[i], (b[i + 3] - o[i]) / d[i]
                if a > c then a, c = c, a end
                t0, t1 = math.max(t0, a), math.min(t1, c)
            end
        end
        if t0 <= t1 and t0 > 0 and (not near or t0 < near) then near = t0 end
    end
    for i = 1, 200 do                           -- the ground is not a box
        local t = i / 200
        local h = ground(x + d[1] * t, z + d[3] * t)
        if h and y + d[2] * t < h and y >= h and (not near or t < near) then near = t break end
    end
    return near and near * l
end
---- the two players
local logs, errors, warps = {}, {}, {}
local function player(x, y, z)
    local p = { x = x, y = y, z = z, q = turn(0), floor = true, stage = 7 }
    function p:call(n, a, b)
        n = n:match("^[%w_]+")
        if n == "get_Position" then return vec(self.x, self.y, self.z) elseif n == "get_Rotation" then return self.q
        elseif n == "setTransform" then self.x, self.y, self.z, self.q = a.x, a.y, a.z, b warps[#warps + 1] = a
        elseif n == "get_CurrentStageID" then return self.stage elseif n == "set_CurrentStageID" then self.stage = a
        elseif n == "get_IsGround" then return self.floor
        elseif n == "get_BodyUpdater" then return { call = function() return { call = function(_, m) assert(m == "resetVelocity()") p.speed = 0 end } end }
        elseif n == "get_BodyGameObject" then return { call = function() return true end } elseif n == "get_CostumeMeshList" then return nil
        else error("not in the made-up game: " .. n) end
    end
    return p
end
local one, two = player(52.98, 2.48, -50.95), player(0, 0, 0)
local eye1                                      -- camera 1, which the game asks for bodies too close to it
local C = { n = 1000, p1 = one, p2 = two, one = {}, two = {}, lens = {}, framing = { main = function() return eye1 and { read_float = function(_, o) return eye1[({ [0xF0] = 1, [0xF4] = 2, [0xF8] = 3 })[o]] end } end } }
local env = setmetatable({ C = C, S = {}, cast = {}, min = math.min, max = math.max, abs = math.abs, sqrt = math.sqrt, sin = math.sin, cos = math.cos, wall = wall, Vector3f = { new = vec }, log = { info = function(s) logs[#logs + 1] = s end },
    vec = function(p) return string.format("%.2f %.2f %.2f", p.x, p.y, p.z) end,
    comp = function() end,
    try = function(n, f, ...) local ok, a = pcall(f, ...) if not ok then errors[#errors + 1] = n .. ": " .. tostring(a) end return a end }, { __index = _G })
assert(load(part("local function go_to(stage)", "-- Who player 2 looks like.", " C.bring = bring bring_now = bring"), "bring", "t", env))()
env.bring = env.bring_now
if src:find("local spot = { n = 0", 1, true) then assert(load(part(";(function()\nlocal spot = { n = 0", "---------------------------------------------------------------- the kick of the weapons"), "places", "t", env))() end
local spot = C.spot or { step = function() end, bad = {} }
---- is the place where it was put a good one? by hand, without asking what is being tested
local function apart() return math.sqrt((two.x - one.x) ^ 2 + (two.z - one.z) ^ 2) end
local function fine()
    local h = ground(two.x, two.z)
    if not h or two.y < h - 0.01 or two.y > h + 0.35 then return false, "no floor" end
    for _, b in ipairs(boxes) do
        if two.x > b[1] - 0.25 and two.x < b[4] + 0.25 and two.z > b[3] - 0.25 and two.z < b[6] + 0.25 and b[5] > two.y + 0.3 and b[2] < two.y + 1.7 then return false, "in a wall" end
    end
    for i = 0, 40 do                            -- a straight way at the height of the waist
        local t = i / 40
        local x, y, z = one.x + (two.x - one.x) * t, one.y + 1, one.z + (two.z - one.z) * t
        for _, b in ipairs(boxes) do if x > b[1] and x < b[4] and y > b[2] and y < b[5] and z > b[3] and z < b[6] then return false, "behind a wall" end end
    end
    return true
end
local function scene(what, floor, make, deg)
    boxes, ground, warps, logs, spot.bad, spot.falls, spot.last = {}, floor, {}, {}, {}, 0, nil
    if make then make(one.x, one.y, one.z) end
    one.q, one.floor = turn(deg or 0), true
    C.n = C.n + 5000
    C.bring()
    local ok, why = fine()
    check(ok and #errors == 0, what .. ": " .. string.format("%.2f m away, %+.2f", apart(), two.y - one.y) .. (why and ", " .. why or "") .. (errors[1] or ""))
end
local Y = one.y
local function flat() return Y end
scene("an open place", flat) check(apart() > 0.85 and two.stage == 7, "at its side, in the same part of the game") local x, z = two.x, two.z
scene("a wall at that side", flat, function(a, b, c) box(a + 0.7, b - 1, c - 5, a + 1.1, b + 3, c + 5) box(a - 5, b - 1, c - 0.0, a - 4, b + 3, c + 5) end) check(two.x < one.x, "it comes in at the other side")
for d = 0, 315, 45 do scene("a wall next to player 1, who looks at " .. d .. " degrees", flat, function(a, b, c) box(a + 0.7, b - 1, c - 5, a + 1.1, b + 3, c + 5) end, d) end
scene("no floor at that side", function(a) return a < one.x + 0.5 and Y or nil end) check(two.x < one.x, "the other side too")
scene("a drop of three metres at that side", function(a) return a < one.x + 0.5 and Y or Y - 3 end) check(two.y > Y - 0.1, "it does not come in below")
scene("a passage one metre wide", flat, function(a, b, c) box(a - 1, b - 1, c - 9, a - 0.5, b + 3, c + 9) box(a + 0.5, b - 1, c - 9, a + 1, b + 3, c + 9) end) check(two.z < one.z, "behind")
scene("a bridge with nothing at the sides", function(a) return math.abs(a - one.x) < 0.6 and Y or nil end) check(two.z < one.z, "behind too")
scene("the end of a passage", flat, function(a, b, c) box(a - 1, b - 1, c - 9, a - 0.5, b + 3, c + 9) box(a + 0.5, b - 1, c - 9, a + 1, b + 3, c + 9) box(a - 1, b - 1, c + 0.5, a + 1, b + 3, c + 1) end, 180) check(two.z < one.z, "the only way there is, ahead")
scene("a hole all around", function(a, c) return (a - one.x) ^ 2 + (c - one.z) ^ 2 < 0.4 and Y or nil end) check(apart() < 0.01, "where player 1 stands")
scene("four walls around", flat, function(a, b, c) box(a - 1, b, c - 1, a - 0.5, b + 3, c + 1) box(a + 0.5, b, c - 1, a + 1, b + 3, c + 1) box(a - 1, b, c - 1, a + 1, b + 3, c - 0.5) box(a - 1, b, c + 0.5, a + 1, b + 3, c + 1) end) check(apart() < 0.3, "with player 1")
for d = 0, 270, 90 do scene("a slope of twenty five degrees, looking at " .. d, function(a) return Y + (a - one.x) * 0.466 end, nil, d) check(apart() > 0.5, "at its side") end
scene("stairs", function(a) return Y + math.floor((a - one.x) / 0.3 + 0.5) * 0.17 end) check(apart() > 0.5, "on another step")
scene("a low wall", flat, function(a, b, c) box(a + 0.5, b, c - 5, a + 0.7, b + 0.7, c + 5) end) check(two.x < one.x, "not at the other side of it")
scene("a table", flat, function(a, b, c) box(a + 0.4, b, c - 1, a + 2, b + 0.8, c + 1) end) check(two.y < Y + 0.1, "not on it")
---- camera 1. The first time on the console it came in at 90 cm from it, and the game took its body away
local function from_eye() return math.sqrt((two.x - eye1[1]) ^ 2 + (two.z - eye1[3]) ^ 2) end
local function corner(a, b, c) box(a + 0.7, b - 1, c - 5, a + 1.1, b + 3, c + 5) box(a - 1.1, b - 1, c - 0.3, a - 0.7, b + 3, c + 5) end
scene("a wall at each side", flat, corner) check(two.z < one.z and two.x < one.x, "behind, to the left: where it came in on the console")
eye1 = { two.x - 0.23, Y + 1.5, two.z + 0.88 } scene("the same with camera 1 there", flat, corner) check(from_eye() > 1.2, string.format("another place, %.2f m from camera 1", from_eye()))
for d = 0, 315, 45 do eye1 = { one.x - 0.45 * math.cos(math.rad(d)) - 1.6 * math.sin(math.rad(d)), Y + 1.6, one.z + 0.45 * math.sin(math.rad(d)) - 1.6 * math.cos(math.rad(d)) } scene("camera 1 behind it, looking at " .. d, flat, nil, d) check(from_eye() > 1.2, "away from it") end
eye1 = { one.x, Y + 1.5, one.z - 1.3 }
scene("a passage one metre wide with camera 1 behind", flat, function(a, b, c) box(a - 1, b - 1, c - 9, a - 0.5, b + 3, c + 9) box(a + 0.5, b - 1, c - 9, a + 1, b + 3, c + 9) end) check(two.z > one.z, "it comes in ahead")
scene("the same without a way ahead", flat, function(a, b, c) box(a - 1, b - 1, c - 9, a - 0.5, b + 3, c + 9) box(a + 0.5, b - 1, c - 9, a + 1, b + 3, c + 9) box(a - 1, b - 1, c + 0.5, a + 1, b + 3, c + 1) end) check(two.z < one.z and logs[#logs]:find("next to camera 1", 1, true), "next to camera 1, which is better than in a wall: " .. logs[#logs])
eye1 = nil
---- player 1 is not on the floor
boxes, ground = {}, flat C.n = C.n + 5 spot.step() local px, pz = one.x, one.z
one.y, one.x, one.floor = Y + 2.5, one.x + 0.5, false spot.step() C.bring() check(two.y < Y + 0.1 and math.abs(two.x - px) < 1.5, "player 1 is on a ladder: it waits at the foot of it") one.x, one.y, one.floor = px, Y, true
---- it falls
local function play(frames, move) for _ = 1, frames do C.n = C.n + 1 if move then move() end if C.n % 5 == 1 then spot.step() end end end
two.speed = 0
local function fall()
    local h = ground(two.x, two.z)
    if h and two.y <= h + 0.06 and two.y > h - 0.5 then two.floor, two.speed = true, 0 return end
    two.floor, two.speed = false, two.speed + 9.8 / 60
    two.y = two.y - two.speed / 60
end
scene("an open place again", flat) local trap = { two.x, two.z }
ground = function(a, c) if (a - trap[1]) ^ 2 + (c - trap[2]) ^ 2 < 0.1 then return nil end return Y end      -- the rays saw a floor that does not hold it
local real = env.wall env.wall = function(...) local g = ground ground = flat local r = wall(...) ground = g return r end
C.bring() local n0, was = C.n, #warps
play(200, function() local y = two.y fall() if #warps > was then was = 1e9 n0 = C.n - n0 end end)
check(two.floor and math.abs(two.y - Y) < 0.1 and n0 < 60, "it falls: it is brought back to another place in " .. n0 .. " frames")
check(#spot.bad == 1 and (two.x - trap[1]) ^ 2 + (two.z - trap[2]) ^ 2 > 0.25, "and not to the same one")
play(300, fall) C.bring() check(fine(), "neither the next time") play(300, fall) check(two.floor, "and there it stays")
ground = function() return nil end two.y = Y was = #warps two.speed = 0 play(400, fall) check(#warps - was >= 3 and #warps - was < 14 and spot.falls >= 3, "with no floor anywhere it keeps being brought back, " .. (#warps - was) .. " times") ground = flat env.wall = real
---- and what is not a fall
two.x, two.y, two.z, two.floor, two.speed = one.x - 1, Y, one.z, true, 0 C.n = C.n + 2000 play(60) was = #warps
play(60, function() if two.y > Y - 4 then two.floor = false two.y = two.y - 0.12 else two.floor = true end end) check(#warps == was, "it jumps down four metres on purpose")
two.y = Y play(30) play(300, function() two.floor = false one.y, two.y = one.y - 0.08, two.y - 0.08 end) check(#warps == was, "both go down together in a lift") one.y, two.y, two.floor = Y, Y, true play(100)
C.two.down = 1 play(120, function() two.y = two.y - 0.1 two.floor = false end) check(#warps == was, "it is down: nothing is done") C.two.down = nil
check(rays < 6000 and #errors == 0, "no errors: " .. tostring(errors[1]))
print("RESULT: player 2 comes in where there is floor")
