-- Who player 2 looks like, on its own, with a made-up game that changes clothes in the same steps as the real one: it changes
-- without leaving, soon, and what was loaded for it is given back; and when that cannot be, it leaves and comes back at once.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b, tail) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) .. (tail or "") end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local mem, at, hooks, logs, errors, files = {}, 0x1000, {}, {}, {}, {}
local O = {}
O.__index = O
local function obj(type, does) at = at + 0x1000 local o = setmetatable({ a = at, m = {}, f = {}, type = type, does = does or {} }, O) mem[at] = o return o end
function O:read_qword(i) return self.m[i] or 0 end
O.read_dword = O.read_qword
function O:write_dword(i, v) self.m[i] = v end
O.write_qword = O.write_dword
function O:add_ref() return self end
O.add_ref_permanent = O.add_ref
function O:get_field(n) return self.f[n] end
function O:get_type_definition() local t = self.type return { get_full_name = function() return t end } end
function O:call(n, ...)
    local f = self.does[n:match("^%.?[%w_]+")]
    if f == nil then error("not in the made-up game: " .. self.type .. "." .. n) end
    if type(f) == "function" then return f(self, ...) end
    return f
end
---- the game
local LEON, ADA, LUIS, COSTUME = 100000, 380000, 200033, 160198385
local NAMES = { [LEON] = "Leon", [ADA] = "Ada", [LUIS] = "Luis" }
local time, frame, LOAD = 0, 0, 6               -- frames that a costume takes to load
local refs, since, applying, asked = {}, {}, {}, 0
local PRESET = 0x178                            -- CharacterContext.CostumePresetID
local costumes = obj("chainsaw.CostumeManager", {
    addRef = function(_, k, c) if c == OTHER and k == LEON then other = (other or 0) + 1 return end if c ~= COSTUME or not NAMES[k] then return end refs[k] = (refs[k] or 0) + 1 if refs[k] == 1 then since[k] = frame end end,
    release = function(_, k, c) if c == OTHER and k == LEON then other = other - 1 if other < 0 then check(false, "nothing is given back twice") end return end if c ~= COSTUME or not NAMES[k] then return end refs[k] = (refs[k] or 0) - 1 if refs[k] < 0 then check(false, "nothing is given back twice") end end,
})
local function change(go, kind, costume, done) -- CostumeManager.requestCostumeChange, with its hook
    local a = { 7, costumes.a, go.a, kind, costume }
    local h = hooks["chainsaw.CostumeManager.requestCostumeChange"]
    if h then h[1](a) end
    applying[go] = { kind = a[4], costume = a[5], done = done }
end
local world = {}                                -- the contexts there are, by their number
local ID = obj("chainsaw.ContextID", { setRegion = function() end, get_String = "player 2" })
local GONE, MADE = 25, 12                       -- frames until nothing is left of one that leaves, and until a new one is there
local leaving, coming, made = {}, nil, 0
local function context(name)
    local c = obj("chainsaw.PlayerBaseContext") c.name, c.m[PRESET], c.meshes, c.go = name, COSTUME, {}, obj("via.GameObject", { get_Valid = function(o) return not o.gone end })
    c.head = obj("via.GameObject", { get_Valid = function(o) return not o.gone end })
    c.does = { get_BodyGameObject = c.go, get_HeadGameObject = c.head, get_KindID = LEON, get_CostumePresetID = COSTUME, get_IsCostumeChanging = function(o) return o.changing == true end, get_Valid = true, get_HeadUpdater = c.head, get_BodyUpdater = c.go,
        get_CostumeMeshList = function(o) return { call = function() return #o.meshes end, get_field = function() return nil end } end, get_DeviceUser = 1,
        get_HitPoint = obj("chainsaw.HitPoint", { get_CurrentHitPoint = 900, get_DefaultHitPoint = 1200, set_Invincible = 1, set_NoDamage = 1, set_NoDeath = 1 }), get_CurrentStageID = 7, get_Position = "here" }
    return c
end
local function wear(c, kind) c.changing = nil c.m[PRESET] = COSTUME c.meshes = { NAMES[kind] .. " body", NAMES[kind] .. " head" } c.looks = kind end
local manager
manager = obj("chainsaw.CharacterManager", {
    get_CostumeManager = costumes, getContextRef = function(_, id) return world[id] end,
    requestCreateHead = 5, requestSpawn = function() coming = frame + MADE made = made + 1 end,
    requestSuspend = function(_, id) leaving[#leaving + 1] = { id = id, c = world[id], at = frame + GONE } end, requestDestroyBody = function() end, requestDestroyHead = function() end,
    requestCostumeChange = function(_, c, costume, tell)       -- the steps of the game, in its order
        asked = asked + 1
        if c.fails then error("something in the game") end
        if c.m[PRESET] == costume then return end
        c.meshes, c.changing = {}, true
        costumes:call("release", LEON, c.m[PRESET]) costumes:call("addRef", LEON, costume)
        change(c.go, LEON, costume, function(kind) wear(c, kind) if tell then tell() end end)
    end,
})
local function game()                           -- one frame of it
    frame, time = frame + 1, time + 1 / 60
    for go, x in pairs(applying) do
        if (x.costume == OTHER and x.kind == LEON and other or refs[x.kind] or 0) > 0 and frame - (x.costume == OTHER and 0 or since[x.kind] or 0) >= LOAD and not x.stuck then applying[go] = nil x.done(x.kind) end
    end
    for i = #leaving, 1, -1 do local l = leaving[i] if frame >= l.at then world[l.id] = nil if l.c then l.c.go.gone, l.c.head.gone = true, true end table.remove(leaving, i) end end
    if coming and frame >= coming then coming = nil local c = context("two") world[ID] = c c.changing = true change(c.go, LEON, COSTUME, function(kind) wear(c, kind) end) end
end
---- the mod
local one = context("one") one.go.name = "body of player 1"
local fits = {}
local C = { n = 1000, set = {}, hands = {}, one = {}, two = {}, p1 = one, wanted = true, kick = {}, board = { say = function(t) if t then logs[#logs + 1] = "says " .. t.en end end }, bag = { close = function() end }, grip = { leave = function() end }, lens = { leave = function() end }, lamp = { leave = function() end }, twin = { drop = function() fits[#fits + 1] = "interface away" end },
    feel = { loosen = function() end }, free_one = function() end, remember = function() end, keep = function() kept = (kept or 0) + 1 end, pad = true, joins = 1, stolen = 0 }
local S = { stage = "idle", t = 0, tries = 0, id = ID }
local store, saves = nil, {}
local env = setmetatable({ C = C, S = S, SLOT = 1, PURPOSE = 2, GROUP = 2, INDEX = 9, min = math.min, max = math.max, abs = math.abs, os = { clock = function() return time end }, manager = function() return manager end, hold = function(o) return o end,
    addr = function(o) return o and o.a or 0 end, vec = tostring, log = { info = function(s) logs[#logs + 1] = s end }, is_p2 = function(c) return c ~= nil and c == C.p2 end, bring = function() fits[#fits + 1] = "placed" end, go_to = function(s) S.stage, S.t = s, time end,
    describe = function(c) return c.name end, json = { load_file = function() return store end, dump_file = function(n, t) saves[#saves + 1] = t store = t end },
    try = function(n, f, ...) local ok, a = pcall(f, ...) if not ok then errors[#errors + 1] = n .. ": " .. tostring(a) return end return a end, thread = { get_hook_storage = function() return {} end },
    sdk = { PreHookResult = { SKIP_ORIGINAL = "skip" }, to_int64 = function(p) return p or 0 end, to_ptr = function(p) return p end, to_managed_object = function(p) return mem[p] end, create_instance = function() return obj("thing") end,
        find_type_definition = function(t) return { get_method = function(_, m) return t .. "." .. m end, get_methods = function() return {} end } end, hook = function(m, a, b) hooks[m] = { a, b } end } }, { __index = _G })
local function start()                          -- as when the game starts: what was kept in the file is read
    assert(load(part("local cast = { list = {}", "-- A look is drawn on the bones of player 1", " cast_ = cast"), "looks", "t", env))()
    env.cast = env.cast_
    env.cast.hip = { stop = function() end, start = function() end }
    env.cast.fit = { stop = function() fits[#fits + 1] = "bones stop" end, off = function() fits[#fits + 1] = "bones back" end, start = function(n) fits[#fits + 1] = "bones of " .. n end }
    env.cast.look = function() env.cast.list = { { name = "Ada", kind = ADA, costume = COSTUME }, { name = "Luis", kind = LUIS, costume = COSTUME } } end
    env.cast.whole = function() end
    assert(load(part("function cast.watch()", "-- The game files every inventory under the kind of character", " request_ = request"), "request", "t", env))()
    env.request = env.request_
    assert(load(part("local function remove(why)", "---------------------------------------------------------------- keeping player 2 away", " step_ = spawn_step"), "leaving", "t", env))()
    return env.cast
end
local cast = start()
local menu                                      -- open or not
local function frames(n, f)
    for i = 1, n do
        C.n = C.n + 1
        if C.p2 and (C.n % 15 == 0 or not C.body) then C.body = C.p2.go.a elseif not C.p2 then C.body = nil end
        if C.n % 5 == 0 then env.step_() end
        if not menu or cast.changed and not cast.slow and C.n - cast.changed > 20 then cast.settle() end
        game()
        if f and f() then return i end
    end
    return n
end
local function looks(kind) return C.p2 and C.p2.looks == kind and C.p2.changing == nil and #C.p2.meshes == 2 end
local function held(t) for k in pairs(NAMES) do if (refs[k] or 0) ~= (t[k] or 0) then return false end end return true end
local function said(s) for _, l in ipairs(logs) do if l:find(s, 1, true) then return l end end end
---- it joins looking like player 1
frames(120) check(S.stage == "ready" and looks(LEON) and held { [LEON] = 1 } and #errors == 0, "it joins: " .. tostring(errors[1])) check(said("it took "), "and the report says how long it took")
local me = C.p2 cast.look() C.body1 = one.go.a
---- it changes
fits, logs = {}, {} cast.pick("Ada") local n = frames(300, function() return looks(ADA) end)
check(n < 30 and C.p2 == me and S.stage == "ready" and made == 1, "with the menu closed it looks like Ada in " .. n .. " frames, and it never left") frames(30)
check(held { [LEON] = 1, [ADA] = 1 } and table.concat(fits, ", ") == "bones back, bones stop, bones of Ada", "what is loaded is what it wears, and its bones go back before it changes: " .. table.concat(fits, ", "))
check(said("player 2 looks like Ada after") and said("without leaving") and not said("removing"), "the report says it")
frames(200) check(store and not store.trying and not store.shut, "and after a while it is noted that it went well")
---- in the menu: going through the names
menu = true cast.pick("Luis") frames(8) cast.pick(nil) frames(8) cast.pick("Ada") frames(60) check(asked == 1 and held { [LEON] = 1, [ADA] = 1 }, "passing by the names and back does nothing, and nothing is left loaded")
cast.pick("Luis") n = frames(300, function() return looks(LUIS) end) check(n < 45 and menu, "it changes with the menu open, " .. n .. " frames after choosing") frames(30) check(held { [LEON] = 1, [LUIS] = 1 }, "and only that one is kept")
cast.pick(nil) n = frames(300, function() return looks(LEON) end) frames(30) check(n < 45 and held { [LEON] = 1 }, "like player 1 again") menu = nil
---- one right after another
cast.pick("Ada") frames(3) cast.pick("Luis") frames(2) cast.pick("Ada") frames(1) cast.pick("Luis") frames(200) check(looks(LUIS) and held { [LEON] = 1, [LUIS] = 1 } and #errors == 0, "several in a row: the last one stays: " .. tostring(errors[1]))
for _, k in ipairs { "Ada", "Luis", false, "Ada", false, "Luis", "Ada" } do cast.pick(k or nil) frames(70) end check(looks(ADA) and held { [LEON] = 1, [ADA] = 1 } and C.p2 == me, "back and forth: nothing is left behind")
---- somebody is in trouble
C.two.down = 1 cast.pick("Luis") frames(100) check(looks(ADA), "with somebody down it waits") C.two.down = nil n = frames(300, function() return looks(LUIS) end) check(n < 45, "and then it changes")
frames(200)
---- player 2 leaves in the middle of one, and comes back
env.go_to("ready") time = time + 2
cast.pick("Ada") n = frames(300, function() return C.p2.changing end) check(n < 8 and C.p2.changing, "it is changing") C.toggle() check(C.p2 == nil and S.stage == "gone", "and player 2 leaves in the middle of it")
frames(120) check(held {} and next(world) == nil and made == 1, "nothing is left loaded, and it does not come back by itself")
C.toggle() n = frames(600, function() return looks(ADA) end) check(n < 120 and made == 2 and C.p2 ~= me, "it comes back as the one that was chosen, " .. n .. " frames after asking") me = C.p2 frames(60) check(held { [LEON] = 1, [ADA] = 1 }, "with what it wears")
---- another one is chosen while it comes
C.toggle() frames(120) C.toggle() n = frames(300, function() return S.stage == "waiting" end) cast.pick("Luis") n = frames(300, function() return looks(LUIS) end) check(n < 60 and made == 3, "chosen while it comes: it is the last one, " .. n .. " frames later") me = C.p2 frames(60) check(held { [LEON] = 1, [LUIS] = 1 }, "with what it wears")
C.toggle() cast.pick(nil) frames(120) C.toggle() n = frames(300, function() return looks(LEON) end) check(n < 120 and made == 4, "chosen while it is away: that one") me = C.p2 frames(60) check(held { [LEON] = 1 }, "with what it wears")
---- player 1 changed clothes in between
local NEW = COSTUME + 1 OTHER = NEW one.does.get_CostumePresetID = NEW cast.pick("Ada") frames(60) check(looks(ADA) and S.costume == NEW and held { [ADA] = 1, [LEON] = 0 } and other == 1, "the clothes of player 1 changed: it is asked for with the ones of now")
cast.pick(nil) frames(60) check(looks(LEON) and other == 1 and held {}, "and like player 1 is like player 1 is now")
one.does.get_CostumePresetID = COSTUME cast.pick("Luis") frames(60) check(looks(LUIS) and other == 0 and held { [LEON] = 1, [LUIS] = 1 }, "and back") cast.pick("Ada") frames(60)
---- a costume that never arrives
LOAD = 1e9 since[LUIS] = frame cast.pick("Luis") frames(60 * 24) check(C.p2 == me and C.p2.changing, "it does not arrive: it waits") LOAD = 6 since[LEON] = 0
for go, x in pairs(applying) do x.stuck = true end
frames(60 * 4) check(said("could not be loaded"), "after a while it gives up, and says so") frames(200) check(looks(LEON) and cast.name == nil and held { [LEON] = 1 }, "and it looks like player 1 again")
---- something goes wrong while it is asked for
me.fails, errors, logs = true, {}, {} cast.pick("Ada") local t = time n = frames(900, function() return C.p2 ~= me and looks(ADA) end)
check(#errors == 1 and said("removing player 2: another character") and n < 120, "it cannot change there: it leaves and comes back, " .. n .. " frames in all") check(said("nothing is left of the last player 2"), "as soon as the last one is gone") frames(60)
check(held { [LEON] = 1, [ADA] = 1 } and fits[#fits] == "bones of Ada", "with what it wears, and nothing else") errors = {}
check(cast.slow and store and not store.trying, "and it is not tried again this time, but nobody will think that the game closed") cast.slow = nil
---- the game closed in the middle of one: the next time the slow way, then the quick one again, and twice is enough
store = { version = cast.VERSION, trying = true } cast = start() check(cast.slow and store.shut == 1 and not store.trying, "the game closed while it changed: this time it is not done like that")
cast.look() cast.shown, cast.name, cast.now = "Ada", "Ada", cast.list[1] me = C.p2 menu = true cast.pick("Luis") frames(60) check(C.p2 == me and looks(ADA), "with the menu open it stays") menu = nil frames(300) check(C.p2 ~= me and looks(LUIS), "it leaves and comes back when the menu closes")
cast = start() check(not cast.slow, "the time after that it is tried again") store.trying = true cast = start() check(cast.slow and store.shut == 2, "it closes again") cast = start() check(cast.slow, "and from then on it leaves and comes back")
print("RESULT: player 2 changes its look at once")
