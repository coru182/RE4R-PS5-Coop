-- Split-screen co-op for RE4. Player 2 is a second playable character created with the game's own spawner
-- and driven by the second controller; the script adds a camera, splits the screen and keeps both apart.
-- Lines starting with @ are shown as console notifications.
local max, min, abs, sin, cos, sqrt, pi = math.max, math.min, math.abs, math.sin, math.cos, math.sqrt, math.pi
local PAD = { L2 = 512, R2 = 2048, TRIANGLE = 16, OPTIONS = 32768, TOUCH = 65536 }
local GROUP, INDEX = 2, 9                       -- context id of player 2; player 1 uses 2/0, and 2/4 and 2/5 are taken
local PURPOSE, SLOT = 2, 1                      -- use purpose "game", and the control slot of the second player
local RAYTRACE = 55                             -- OptionID.Tmp_RayTraceOnOff
local C = { n = 0, x = 0, y = 0, m = 0, moves = 0, looks = 0, stolen = 0, swaps = 0, fed = 0, shots = 0, sights = 0, skipped = 0 }
C.one, C.two = {}, {}                           -- health of each player: hp, down, last, shield, t, near, close, held
__coop = C
C.VERSION, C.BUILD = "Co-op 0.1.1 alpha", 20     -- the second one tells apart, in the reports, what was tried before it was published
-- What the menu of the co-op can change, kept in a file of ours. Speeds in %; damage: 2 all of it, 1 half, 0 none;
-- endless ammunition: 1 player 2, 2 both; friendly: the players hurt each other; share: what one picks up is for both;
-- assist: aim assist, -1 as player 1 has it, 0 none, 1 when it starts to aim, 2 and it follows. guns: the new weapons of player 1 too; enemies: how much they take to fall, in %; alone: seconds to get up without help, 0 never.
-- messages: the notices that only tell how things are going; the payload looks at it too.
C.USUAL, C.set = { camera = 100, aim = 100, invert = false, vibration = true, triggers = true, speaker = true, assist = -1, endless = 0, damage = 2, friendly = false, auto = false, share = false, guns = true, enemies = 100, alone = 30, messages = true }, {}
do
    local k = json.load_file("coop_settings.json") or {}
    for n, v in pairs(C.USUAL) do if type(k[n]) == type(v) then C.set[n] = k[n] else C.set[n] = v end end
end
function C.save_set() json.dump_file("coop_settings.json", C.set) end
C.wanted = C.set.auto                           -- is player 2 in? It joins and leaves with the touchpad and Options

---------------------------------------------------------------- helpers
local told = {}
C.time = {}                                     -- what each step has taken since the last pulse: all together, and the longest
local function try(name, f, ...)                -- an error does not stop the rest; each one is logged up to 3 times
    local from = os.clock()
    local ok, a, b = pcall(f, ...)
    local took, t = os.clock() - from, C.time[name]
    if not t then t = { 0, 0 } C.time[name] = t end
    t[1] = t[1] + took
    if took > t[2] then t[2] = took end
    if ok then return a, b end
    local e = name .. ": " .. tostring(a)
    told[e] = (told[e] or 0) + 1
    if told[e] <= 3 then log.info("ERROR " .. e) end
end
local function comp(go, t) return go and go:call("getComponent(System.Type)", sdk.typeof(t)) end
local function addr(o) return o and o:get_address() or 0 end
local function hold(o) return o and o:add_ref() end
local SMT = sdk.find_type_definition("via.SceneManager")
local function native(m) return sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), SMT, m) end
local function single(n) return sdk.get_managed_singleton(n) end
local function manager() return single("chainsaw.CharacterManager") end
local function vec(p) return string.format("%.2f %.2f %.2f", p.x, p.y, p.z) end
function C.tr(en, es) return C.lang and C.lang() == "es" and es or en end       -- what is written on the screen, in the language of the game
local function is_p2(ctx)
    if not ctx then return false end
    if C.p2 and addr(ctx) == addr(C.p2) then return true end
    local id = ctx:call("get_ID")
    return id ~= nil and id:call("get_Category") == 0 and id:call("get_Kind") == 0 and id:call("get_Group") == GROUP and id:call("get_Index") == INDEX
end

---------------------------------------------------------------- player 1
local function player1(dead)
    local cm = manager()
    local list = cm and cm:call("get_PlayerContextList")
    for i = 0, (list and list:call("get_Count") or 0) - 1 do
        local c = list:call("get_Item", i)
        if c and not is_p2(c) then
            local h = c:call("get_HitPoint")
            if h and h:call("get_DefaultHitPoint") > 0 and h:call("get_CurrentHitPoint") > 0 ~= (dead == true) and c:call("get_BodyGameObject") then return c end
        end
    end
end
-- The game rebuilds this list every frame and treats its first entry as the player.
sdk.hook(sdk.find_type_definition("chainsaw.CharacterManager"):get_method("onFrameHeadUpdate"), nil, function(ret)
    if not C.p2 then return ret end
    local list = manager():call("get_PlayerContextList")
    if list and list:call("get_Count") > 1 and addr(list:call("get_Item", 0)) == addr(C.p2) then
        local items = sdk.to_managed_object(list:read_qword(0x10))
        local a, b = items:read_qword(0x20), items:read_qword(0x28)
        items:write_qword(0x20, b) items:write_qword(0x28, a)
        C.swaps = C.swaps + 1
    end
    return ret
end)

---------------------------------------------------------------- controllers
-- For the game everything that is connected counts as a controller, and with the ones of PlayStation VR2 turned on there is
-- one more. It gives each of them to the first of its four users that has none, and player 1 plays with the first DualSense
-- of those. Player 2 has the best of the others, never the ones of the headset; and when somebody asks to play with another
-- one, that one is the controller of player 2 from then on.
local pads = (function()
local hands = { spare = {}, was = {}, SENSE = 10, KINDS = { [5] = "DualShock 4", [8] = "DualSense", [9] = "Remote Play", [10] = "PS VR2 Sense" } }       -- via.hid.DeviceKindDetails
C.hands = hands
local PADS = sdk.find_type_definition("via.hid.GamePad")
local LINK, DUALSENSE = "linkDevice(share.hid.User, via.hid.NativeDeviceBase)", 8
local TOUCH, OPTIONS, REAL = 65536, 32768, 0x1FFFF      -- via.hid.GamePadButton: the ones above are worked out from these
local function connected()                      -- all of them, in their order and by their number
    local devs, out, by = sdk.call_native_func(nil, PADS, "get_ConnectingDevices"), {}, {}
    for i = 0, (devs and devs:call("get_Count") or 0) - 1 do
        local d = devs:call("get_Item", i)
        local kind = d and d:call("get_DeviceKindDetails")
        if d and d:call("get_DeviceKind") == 1 and d:call("get_Merged") ~= true and kind ~= 1 then
            local p = { id = d:call("get_UniqueId"), pad = d, kind = kind, who = d:call("get_UserIndex") }        -- who: the user of the console
            out[#out + 1], by[p.id] = p, p
        end
    end
    return out, by
end
local function linked(sys, user)                -- controller the game has assigned to that user
    local list = sys:call("GetDeviceList(share.hid.User)", user)
    local many = list and list:call("get_Count") or 0
    for i = 0, many - 1 do
        local d = list:call("get_Item", i)
        local n = d and d:call("get_NativeDevice")
        if n and n:call("get_DeviceKind") == 1 then return n:call("get_UniqueId"), many, d end
    end
    return nil, many
end
local function whose(all, by, given)            -- the one of player 1 and the one of player 2
    local one, two, first = by[C.id1], by[C.id2], by[given[0]]
    if first and first.kind == hands.SENSE then first = nil end
    if not C.wanted then                        -- while there is no player 2 it is the game that says which is the one of player 1
        one = nil
        for u = 0, 3 do
            local p = by[given[u]]
            if p and p.kind == DUALSENSE then one = p break end
        end
        one = one or first
    end
    if two == one then two = nil end
    local function of(who, other)               -- turned off and on again it has another number: it is known by its user of the console
        for _, p in ipairs(who and hands.one ~= hands.two and all or {}) do
            if p.who == who and p ~= other and p.kind ~= hands.SENSE then return p end
        end
    end
    one = one or of(hands.one, two)
    two = two or of(hands.two, one)
    if not one and first ~= two then one = first end
    local best = 0
    for _, q in ipairs(two and {} or all) do    -- of another user of the console, and then the one the game gave to its second one
        local k = 1 + (one and q.who ~= one.who and 2 or 0) + (q.id == given[1] and 1 or 0)
        if q ~= one and q.kind ~= hands.SENSE and k > best then best, two = k, q end
    end
    return one, two
end
local function give(sys, by, given, user, p)    -- and whoever had it gets the one that user had, if any
    local had, from = by[given[user]], nil
    for u = 0, 3 do if u ~= user and given[u] == p.id then from = u end end
    if from then sys:call(LINK, from, nil) end
    local done = sys:call(LINK, user, p.pad)
    if from and had then sys:call(LINK, from, had.pad) end
    if from then given[from] = had and had.id end
    given[user], C.links, hands.at = p.id, (C.links or 0) + 1, os.clock()
    return tostring(done)
end
local function changed(old)                     -- player 2 has another controller: the last one, if it is still there, stops what it was doing
    local feel, mouth = C.feel, C.feel.loud.mouth
    if old then
        feel.glow.off("player 2 has another one")
        feel.loosen()
        for i = 0, (feel.power or 0) > 0 and 1 or -1 do old.pad:call("setMotorPower(via.hid.GamePadMotor, System.Single)", i, 0) end
    end
    feel.glow.color, feel.power = nil, nil
    if not mouth.shut then mouth.off, mouth.n, mouth.bit = nil, nil, 0 end        -- a speaker is of a user of the console
end
local function pads()
    local sys = single("share.hid.DeviceSystem")
    if not sys then return end
    local all, by = connected()
    local u1, n1 = linked(sys, 0)
    local u2, n2, d2 = linked(sys, 1)
    local given = { [0] = u1, u2 }
    if #all > 2 then given[2], given[3] = linked(sys, 2), (linked(sys, 3)) end
    local one, two = whose(all, by, given)
    local ids, names, spare = {}, {}, {}
    hands.vr = false
    for i, p in ipairs(all) do
        local is = p == one and "player 1" or p == two and "player 2" or p.kind == hands.SENSE and "not for playing" or "free"
        ids[i], names[i] = tostring(p.id), string.format("%s is a %s of user %s, %s", tostring(p.id), hands.KINDS[p.kind] or "controller of kind " .. tostring(p.kind), tostring(p.who), is)
        if is == "free" then spare[#spare + 1] = p hold(p.pad) elseif p.kind == hands.SENSE then hands.vr = true end
    end
    hands.spare = spare
    local s = string.format("connected %s; user 1 has %s (%d devices), user 2 has %s (%d devices)", table.concat(ids, ", "), tostring(u1), n1, tostring(u2), n2)
    if s ~= C.pads_s then C.pads_s = s log.info("controllers: " .. s) end
    s = table.concat(names, "; ")
    if s ~= hands.told then hands.told = s log.info("controllers, one by one: " .. s) end
    if two and hands.id and two.id ~= hands.id then changed(by[hands.id]) end
    hands.id = two and two.id or hands.id
    if one then C.id1, hands.one = one.id, one.who end
    C.pad = two and hold(two.pad) or nil
    C.pad1 = one and hold(one.pad) or nil
    C.dev = d2 and two and u2 == two.id and hold(d2) or nil
    if not two or not C.wanted then return end  -- alone, the game is left as it is
    C.id2, hands.two = two.id, two.who
    if (C.links or 0) >= 6 then                 -- somebody else is doing the same: not all the time
        if os.clock() - (hands.at or 0) < 60 then return end
        C.links = 0
    end
    if n2 == 0 then
        if C.made then return end
        C.made = true
        sys:call("createDevice(share.hid.User)", 1)
        log.info("created the device of user 2")
    elseif u2 ~= two.id then
        log.info("controller " .. tostring(two.id) .. " given to user 2: " .. give(sys, by, given, 1, two))
        local u, _, d = linked(sys, 1)
        C.dev = d and u == two.id and hold(d) or nil
    end
    if one and given[0] ~= one.id then log.info("controller " .. tostring(one.id) .. " given back to user 1: " .. give(sys, by, given, 0, one)) end
end
function hands.step()                           -- every frame, while there are more of them: somebody picks up another one
    for _, p in ipairs(hands.spare) do
        local b = p.pad:call("get_Button") or 0
        local down = b & ~(hands.was[p.id] or b)
        hands.was[p.id] = b
        local asks, idle = b & TOUCH ~= 0 and down & OPTIONS ~= 0, not hands.used or C.n - hands.used > 1800
        if asks and (idle or not C.wanted) or C.wanted and not hands.used and down & REAL ~= 0 then
            log.info(string.format("controller %s is picked up: it is the one of player 2 from now on, and %s is not", tostring(p.id), tostring(hands.id)))
            C.id2, C.links, hands.used = p.id, 0, C.n
            hands.held = C.wanted and b or 0    -- with player 2 in, what is held now is not an order
            if C.wanted then C.board.say({ news = true, en = "This is player 2's controller now", es = "Este es ahora el control del jugador 2" }, 3) end
            return pads()
        end
    end
end
return pads
end)()

---------------------------------------------------------------- creating player 2, as the game does with its own
local S = { stage = "idle", t = 0, tries = 0 }
local function go_to(stage) S.stage, S.t = stage, os.clock() end
local function bring()                          -- player 2 next to player 1, where there is floor and nothing in between
    local p = C.spot.find()
    C.p2:call("setTransform(via.vec3, via.Quaternion)", p, C.p1:call("get_Rotation"))
    C.p2:call("set_CurrentStageID", C.p1:call("get_CurrentStageID"))
    C.two.place = nil
    C.spot.placed(p)
end
-- Who player 2 looks like. It is always the character of player 1, with its moves, weapons and case, but the meshes
-- come from the costume of another one: the campaign has those of its companions at hand. It is chosen in the menu of
-- the co-op; by default it looks the same as player 1.
local cast = { list = {}, all = { { "Ada", 380000, 200031 }, { "Ashley", 110000, 200030 }, { "Luis", 200032, 200033 } } }      -- playable first, then the companion
cast.FIRST = 160198385                          -- CostumeID.Costume00, the same name for all of them
cast.NODES, cast.NEXT, cast.SETS, cast.PARTS = 0x10, 0x20, 0x10, 0x18  -- ConcurrentDictionary._tables and Tables._buckets, Node._next, Preset.DataList, Datas.Prefabs
function cast.at(o, i)                         -- the object a field points to
    local p = o and o:read_qword(i) or 0
    return p ~= 0 and sdk.to_managed_object(sdk.to_ptr(p)) or nil
end
function cast.file(path)
    local p = sdk.create_instance("via.Prefab")
    if not p then return nil end
    p = p:add_ref_permanent()
    p:call("set_Path", sdk.create_managed_string(path):add_ref())
    return p:call("get_Exist") == true
end
function cast.costumes(kind)                    -- costumes the game knows for a kind of character: { number, files }
    local list = cast.at(cast.at(manager():call("get_CostumeManager"):get_field("Catalog"), cast.NODES), cast.NODES)
    local out, preset = {}, nil
    for i = 0, (list and min(2000, list:read_dword(0x1C)) or 0) - 1 do
        local n = cast.at(list, 0x20 + i * 8)
        while n and not preset do
            if n:read_dword(0x10) == kind then preset = cast.at(n, 0x18) end
            n = cast.at(n, cast.NEXT)
        end
    end
    local d = cast.at(preset, cast.SETS)
    d = d and d:get_field("_MergedCatalog")
    local e = d and d:get_field("_entries")
    for i = 0, (e and min(100, e:read_dword(0x1C)) or 0) - 1 do
        local at = 0x20 + i * 24                -- hash, next, key, value
        local set = cast.at(e, at + 16)
        set = set and set:call("get_Item")
        local parts = cast.at(set, cast.PARTS)
        if parts then
            local c = { id = e:read_dword(at + 8) }
            for k = 0, min(40, parts:read_dword(0x1C)) - 1 do
                local f = cast.at(cast.at(parts, 0x20 + k * 8), 0x10)
                f = f and f:call("get_ResourcePath")
                if f then c[#c + 1] = tostring(f) end
            end
            if #c > 0 then out[#out + 1] = c end
        end
    end
    table.sort(out, function(a, b) return a.id == cast.FIRST and b.id ~= cast.FIRST end)
    return out
end
function cast.kinds()                           -- all of them, for the report
    local list, out = cast.at(cast.at(manager():call("get_CostumeManager"):get_field("Catalog"), cast.NODES), cast.NODES), {}
    for i = 0, (list and min(2000, list:read_dword(0x1C)) or 0) - 1 do
        local n = cast.at(list, 0x20 + i * 8)
        while n and #out < 200 do out[#out + 1] = n:read_dword(0x10) n = cast.at(n, cast.NEXT) end
    end
    table.sort(out)
    return table.concat(out, " ")
end
function cast.look()                           -- again for each load: every part of the game brings its own
    if cast.seen == addr(C.p1) then return end
    cast.seen, cast.list = addr(C.p1), {}
    local names = {}
    for _, c in ipairs(cast.all) do
        local pick
        for i = 2, #c do
            for _, k in ipairs(not pick and cast.costumes(c[i]) or {}) do
                if not pick then
                    local gone
                    for _, f in ipairs(k) do if not gone and not cast.file(f) then gone = f end end
                    log.info(string.format("costume of %s: kind %d, number %d, %d files, %s", c[1], c[i], k.id, #k, gone and "not found: " .. gone or "found: " .. k[1]))
                    if not gone then pick = { name = c[1], kind = c[i], costume = k.id } end
                end
            end
        end
        if pick then cast.list[#cast.list + 1] = pick names[#names + 1] = c[1] else log.info("costume of " .. c[1] .. ": none here") end
    end
    log.info("kinds of character with a costume here: " .. tostring(try("costumes", cast.kinds)))
    log.info("player 2 can look like: " .. (#names > 0 and table.concat(names, ", ") or "nobody else here"))
end
function cast.busy()                           -- while it changes, player 1 is alone and without protection
    for _, me in ipairs({ C.one, C.two }) do if me.down or me.held or me.by_n and C.n - me.by_n < 480 then return true end end
    return false
end
function cast.refs(what, c) if c then manager():call("get_CostumeManager"):call(what .. "(chainsaw.CharacterKindID, System.UInt32)", c.kind, c.costume) end end
function cast.ahead(name)                        -- it starts loading while it is being chosen, so that it is there when it is needed
    local c
    for _, k in ipairs(cast.list) do if k.name == name then c = k end end
    if c == cast.early then return end
    cast.refs("addRef", c)
    cast.refs("release", cast.early)
    cast.early = c
end
function cast.pick(name)                         -- from the menu; it changes as soon as it stays on one for a moment
    cast.name = name
    cast.changed = C.n
    if C.p2 and not cast.slow then try("look", cast.ahead, name) end
end
function cast.settle()
    if not cast.changed then return end
    local at = cast.changed
    cast.changed = nil
    if not C.p2 then return C.keep() end        -- for when it joins
    if cast.shown == cast.name then             -- back to the one it has
        C.recast = nil
        if not cast.since then try("look", cast.ahead, nil) end
        return
    end
    if cast.busy() then                         -- as soon as it can be
        cast.changed = at
        if not cast.waits then cast.waits = true log.info("the look of player 2 waits until nobody is in trouble") end
        return
    end
    cast.waits = nil
    log.info("player 2 will look like " .. (cast.name or "player 1"))
    C.recast = true
end
function cast.say(en, es) log.info(en) C.board.say({ en = en, es = es }, 5, 2) end
function cast.choose()                          -- when player 2 is asked for; the costume loads in the background
    cast.now, cast.shown = nil, cast.name
    if not cast.name then return end
    cast.look()
    for _, c in ipairs(cast.list) do if c.name == cast.name then cast.now = c end end
    cast.refs("addRef", cast.now)
end
function cast.done()
    local c = cast.now
    cast.now = nil
    cast.refs("release", c)
    cast.refs("release", cast.early)
    cast.early = nil
end
-- The game can change the clothes of somebody who is there, as in its menu of costumes, and that takes a moment: player 2
-- does not have to leave and come back, which took more than five seconds. It throws away what it wears, loads what it is
-- told and puts it on. If the game closes in the middle of one, the next time it leaves and comes back; twice, and it stays so.
cast.FILE, cast.VERSION, cast.PRESET = "re4coop_look.json", 1, 0x178        -- CharacterContext.CostumePresetID
do
    local k = json.load_file(cast.FILE)
    if k and k.version == cast.VERSION then
        cast.shut = (k.shut or 0) + (k.trying and 1 or 0)
        cast.slow = k.trying or cast.shut >= 2 or nil
        if k.trying then
            log.info("@Changing character is slower this time: the game closed in the middle of the last change.")
            json.dump_file(cast.FILE, { version = cast.VERSION, shut = cast.shut })
        end
    end
end
function cast.swap(p)                            -- true if it is on its way; what player 2 is, and the costume it was asked for with
    local worn = C.p1:call("get_CostumePresetID")                -- player 1 may have changed clothes since
    if cast.slow or not p.costume or not worn or worn == 0 or not C.body then return false end
    local old, go = cast.now, C.p2:call("get_BodyGameObject")
    if not go or go:call("get_Valid") ~= true then return false end
    json.dump_file(cast.FILE, { version = cast.VERSION, shut = cast.shut, trying = true })
    cast.choose()
    cast.fit.off() cast.fit.stop() cast.hip.stop()               -- its bones go back to where the game has them
    C.body = addr(go)
    C.p2:write_dword(cast.PRESET, 0)             -- all of them have the same number, and the game does nothing if it is the one it has
    manager():call("requestCostumeChange(chainsaw.CharacterContext, System.UInt32, System.Action`1<chainsaw.CostumeManager.Results>)", C.p2, worn, nil)
    cast.refs("release", { kind = p.kind, costume = p.costume })      -- the game has asked for it itself now: that one takes the place of the one of when it joined
    p.costume = worn
    cast.refs("release", old)
    cast.since, cast.from, cast.live, cast.risk = os.clock(), C.n, true, C.n
    return true
end
function cast.settled()                          -- two seconds after a change
    if not cast.risk or C.n - cast.risk < 120 then return end
    cast.risk, cast.shut = nil, 0
    json.dump_file(cast.FILE, { version = cast.VERSION })
end
function cast.whole(list)                        -- the game counts on a body, a head and hair: for one this costume lacks it gets another of its pieces
    local b, any, none = C.p2:call("get_BodyUpdater"), nil, {}
    for _, k in ipairs({ "Body", "Head", "Hair" }) do
        local m = b:call("get_" .. k .. "Mesh")
        if m and m:call("get_Valid") == true then any = any or m else none[#none + 1] = k end       -- the piece of the last look may be there, already gone
    end
    local e = not any and list and list:get_field("_entries")
    for i = 0, (e and min(20, e:read_dword(0x1C)) or 0) - 1 do any = any or cast.at(e, 0x20 + i * 24 + 16) end
    if #none == 0 then return end
    log.info("this look comes without: " .. table.concat(none, ", "))
    for _, k in ipairs(any and none or {}) do b:call("set_" .. k .. "Mesh(via.render.Mesh)", any) end
end
-- A look is drawn on the bones of player 1: whoever is shorter came out stretched, with arms and legs of another length.
-- Each bone is moved to where this character has it once the motion of the frame is done, and goes back before the next
-- one starts, so that the game never mixes the two.
cast.fit = { tall = 1, times = 0 }
;(function()
local fit = cast.fit
local JOINTS, COUNT, FIRST = 0xD0, 0x1C, 0x20   -- via.Transform: its joints; an array: how many, the first one
local X, Y, Z, TURN, SAME = 0x20, 0x24, 0x28, 0x30, 0x50    -- via.Joint: its place from the one above and how it is turned; its number in the object it hangs from
local LEAST = 0.0005                            -- metres that nobody would see
local function turned(q, x, y, z)
    local a, b, c = 2 * (q[2] * z - q[3] * y), 2 * (q[3] * x - q[1] * z), 2 * (q[1] * y - q[2] * x)
    return x + q[4] * a + q[2] * c - q[3] * b, y + q[4] * b + q[3] * a - q[1] * c, z + q[4] * c + q[1] * b - q[2] * a
end
local function both(a, b)                       -- one turn after another
    return { a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2], a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1],
        a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4], a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3] }
end
local function far(a, b) return max(abs(a[1] - b[1]), abs(a[2] - b[2]), abs(a[3] - b[3])) end
local function bone(j, seen)                    -- where it is with the character standing as it was drawn
    local at = addr(j)
    if seen[at] then return seen[at] end
    local p, q, up = j:call("get_BaseLocalPosition"), j:call("get_BaseLocalRotation"), j:call("get_Parent")
    local b = { j = j, p = { p.x, p.y, p.z }, q = { q.x, q.y, q.z, q.w }, deep = 0 }
    seen[at] = b
    local u = up and bone(up, seen)
    if not u then b.P, b.Q = b.p, b.q return b end
    local x, y, z = turned(u.Q, p.x, p.y, p.z)
    b.up, b.deep, b.P, b.Q = u, u.deep + 1, { u.P[1] + x, u.P[2] + y, u.P[3] + z }, both(u.Q, b.q)
    return b
end
local function body_of(c)
    local go = c and c:call("get_BodyGameObject")
    return go and go:call("get_Transform")
end
local function followed(j, body)                -- the bone of the body that one of the look follows
    for _ = 1, 4 do
        if j:read_dword(SAME) >= 0x80000000 then return end
        j = j:call("get_ConstraintJoint")
        if not j then return end
        if addr(j:call("get_Owner")) == body then return j end
    end
end
local function name(b) return tostring(b.j:call("get_Name")) end
local function long(p) return 100 * sqrt(p[1] * p[1] + p[2] * p[2] + p[3] * p[3]) end
-- With shorter shoulders and arms the hands go past each other. The left one goes back to where it is from the right one
-- in the motion, which is where the weapon that both hold needs it: its elbow bends or opens for that, as it was turned.
local arms = { NEAR = 0.55, FAR = 0.85 }        -- metres between the hands: up to the first one they hold the same thing
function arms.find(f, all)
    local by, got = {}, {}
    for _, p in ipairs(all) do by[name(p.two)] = p.two end
    for _, side in ipairs({ "L", "R" }) do      -- from the hand up to the chest
        local b, c = by[side .. "_Hand"], {}
        while b and b ~= by.Spine_2 do table.insert(c, 1, { j = hold(b.j) }) b = b.up end
        if not b or #c < 3 or addr(c[#c - 1].j) ~= addr(by[side .. "_Forearm"] and by[side .. "_Forearm"].j) then return "" end
        got[side] = c
    end
    for i = 1, #f do for _, c in pairs(got) do for _, x in ipairs(c) do if addr(x.j) == addr(f[i].j) then x.b = f[i] end end end end
    f.arms, f.guns = got, { by.L_Wep and hold(by.L_Wep.j), by.R_Wep and hold(by.R_Wep.j) }
    return ", and its left hand goes with the right one"
end
function arms.read(c)                           -- how they are turned, and where they are: as the motion has them and with their new length
    local p, n, q = { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0, 1 }
    for i = 1, #c do
        local a, j, b = c[i], c[i].j, c[i].b
        local x, y, z = b and b.wx or j:read_float(X), b and b.wy or j:read_float(Y), b and b.wz or j:read_float(Z)
        local r = { j:read_float(TURN), j:read_float(TURN + 4), j:read_float(TURN + 8), j:read_float(TURN + 12) }
        local ax, ay, az = turned(q, x, y, z)
        local bx, by, bz = ax, ay, az
        if b then bx, by, bz = turned(q, b.nx, b.ny, b.nz) end
        p, n = { p[1] + ax, p[2] + ay, p[3] + az }, { n[1] + bx, n[2] + by, n[3] + bz }
        a.up, q = q, both(q, r)
        a.r, a.q, a.p, a.n = r, q, p, n
    end
    return p, n
end
local function less(a, b) return a[1] - b[1], a[2] - b[2], a[3] - b[3] end
local function span(x, y, z) return sqrt(x * x + y * y + z * z) end
local function between(ax, ay, az, bx, by, bz)  -- the shortest turn from one direction to another
    local w = span(ax, ay, az) * span(bx, by, bz) + ax * bx + ay * by + az * bz
    local x, y, z = ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx
    local l = sqrt(x * x + y * y + z * z + w * w)
    if l < 1e-9 then return { 0, 0, 0, 1 } end
    return { x / l, y / l, z / l, w / l }
end
local function back(q) return { -q[1], -q[2], -q[3], q[4] } end
local function sizes(c)                         -- upper arm and forearm, and how far the hand can be from the shoulder
    local a, b = span(less(c[#c - 1].n, c[#c - 2].n)), span(less(c[#c].n, c[#c - 1].n))
    return a, b, (a + b) * 0.998
end
local function bend(t, c, x, y, z, turn)        -- the hand goes there, turned as it was or like that, and the elbow keeps pointing where it did
    local hand, fore, arm = c[#c], c[#c - 1], c[#c - 2]
    local s, e = arm.n, fore.n
    local a, b, most = sizes(c)
    local tx, ty, tz = x - s[1], y - s[2], z - s[3]
    local far_off = span(tx, ty, tz)
    if a < 0.05 or b < 0.05 or far_off < 0.05 then return end
    local r = max(abs(a - b) + 0.01, min(most, far_off))
    tx, ty, tz = tx / far_off, ty / far_off, tz / far_off
    local ux, uy, uz = less(e, s)
    local vx, vy, vz = less(hand.n, e)
    local along = ux * tx + uy * ty + uz * tz
    local kx, ky, kz = ux - tx * along, uy - ty * along, uz - tz * along
    local k = span(kx, ky, kz)
    if k < 0.002 then return end                -- the arm is straight that way: it does not say where its elbow points
    local on = (a * a - b * b + r * r) / (2 * r)
    local h = sqrt(max(0, a * a - on * on)) / k
    local ex, ey, ez = tx * on + kx * h, ty * on + ky * h, tz * on + kz * h
    local one = between(ux, uy, uz, ex, ey, ez)
    vx, vy, vz = turned(one, vx, vy, vz)
    local up = both(one, arm.q)
    local low = both(between(vx, vy, vz, tx * r - ex, ty * r - ey, tz * r - ez), both(one, fore.q))
    for _, w in ipairs({ { arm, both(back(arm.up), up) }, { fore, both(back(up), low) }, { hand, both(back(low), turn or hand.q) } }) do
        t[#t + 1] = w
        for n = 1, 4 do w[1].j:write_float(TURN + n * 4 - 4, w[2][n]) end
    end
end
function arms.step(f)
    local L, R = f.arms.L, f.arms.R
    local lp, ln = arms.read(L)
    local rp, rn = arms.read(R)
    local gx, gy, gz = less(lp, rp)
    local apart = span(gx, gy, gz)
    local much = min(1, (arms.FAR - apart) / (arms.FAR - arms.NEAR))
    f.apart, f.moved, f.pulled = apart, 0, 0
    if much <= 0 then return true end
    local x, y, z = ln[1] + (rn[1] + gx - ln[1]) * much, ln[2] + (rn[2] + gy - ln[2]) * much, ln[3] + (rn[3] + gz - ln[3]) * much
    local s, _, _, most = L[#L - 2].n, sizes(L)
    local dx, dy, dz = x - s[1], y - s[2], z - s[3]
    local d = span(dx, dy, dz)
    f.turns = {}
    if d > most then                            -- too long a weapon for these arms: it is held closer to the body
        local k = min(0.12, d - most) / d
        bend(f.turns, R, rn[1] - dx * k, rn[2] - dy * k, rn[3] - dz * k)
        x, y, z = x - dx * k, y - dy * k, z - dz * k
        f.pulled = k * d
    end
    bend(f.turns, L, x, y, z)
    f.moved = span(x - ln[1], y - ln[2], z - ln[3])
    return true
end
function arms.said(f)
    local t = {}
    for i, k in ipairs({ "left", "right" }) do local j = f.guns[i] t[i] = j and string.format("%.1f in the %s", long({ j:read_float(X), j:read_float(Y), j:read_float(Z) }), k) or nil end
    return string.format("weapons at %s, centimetres; the hands %.2f m apart, the left one put %.3f m away from where its arm left it, the weapon %.3f m closer; turned again after us %d times", table.concat(t, " and "),
        f.apart or 0, f.moved or 0, f.pulled or 0, f.again or 0)
end
function fit.said() local f = fit.now return f and f.arms and arms.said(f) or nil end
function arms.off(f)                            -- as the game left them
    local t, again = f.turns, false
    f.turns = nil
    for i = 1, t and #t or 0 do
        local a, q = t[i][1], t[i][2]
        if abs(a.j:read_float(TURN) - q[1]) > 0.0005 then again = true end
        for n = 1, 4 do a.j:write_float(TURN + n * 4 - 4, a.r[n]) end
    end
    if again then f.again = (f.again or 0) + 1 end
end
function fit.stop() fit.now, fit.want, fit.tall = nil, nil, 1 end
-- The same for the arm of any body, with or without a look: its hand to a place of the world.
function fit.arm(hand)                          -- from the hand up to the chest
    local c, j = {}, hand
    for _ = 1, 8 do
        if not j then return end
        if tostring(j:call("get_Name")) == "Spine_2" then c.chest = hold(j) return #c >= 3 and c or nil end
        table.insert(c, 1, { j = hold(j) })
        j = j:call("get_Parent")
    end
end
function fit.reach(c, much, p, q)               -- that much of the way there, turned like that
    arms.read(c)
    local o, r = c.chest:call("get_Position"), c.chest:call("get_Rotation")
    local inv, n, h = { -r.x, -r.y, -r.z, r.w }, c[#c].n, c[#c].q
    local x, y, z = turned(inv, p.x - o.x, p.y - o.y, p.z - o.z)
    local w = both(inv, { q.x, q.y, q.z, q.w })
    local s = h[1] * w[1] + h[2] * w[2] + h[3] * w[3] + h[4] * w[4] < 0 and -much or much
    local l = 0
    for i = 1, 4 do w[i] = h[i] * (1 - much) + w[i] * s l = l + w[i] * w[i] end
    l = sqrt(l)
    for i = 1, 4 do w[i] = w[i] / l end
    c.turns = {}
    bend(c.turns, c, n[1] + (x - n[1]) * much, n[2] + (y - n[2]) * much, n[3] + (z - n[3]) * much, w)
    local j = c[#c].j
    j:call("set_LocalPosition(via.vec3)", Vector3f.new(j:read_float(X), j:read_float(Y), j:read_float(Z)))      -- where it was: so that the game knows that the arm moved
end
function fit.loose(c) arms.off(c) end           -- as the game left it
-- Pairs of bones, the one of the body and the one of the look that is drawn with it. Each piece of the look brings its
-- own bones: the ones of the piece with most of them count first.
local function match(body, list)
    local e, parts, two, look, out, said = list:get_field("_entries"), {}, {}, {}, { by = {} }, {}
    for i = 0, (e and min(20, e:read_dword(COUNT)) or 0) - 1 do
        local m = cast.at(e, 0x20 + i * 24 + 16)
        local go = m and m:call("get_GameObject")
        local tf = go and go:call("get_Transform")
        local a = cast.at(tf, JOINTS)
        local n = a and min(900, a:read_dword(COUNT)) or 0
        local tied, part = tf ~= nil and tf:call("get_SameJointsConstraint") == true, { by = {} }
        for way = tied and 1 or 2, 2 do         -- as the game joins them; if it does not, by their names
            for k = 0, n - 1 do
                local j = cast.at(a, FIRST + k * 8)
                local o = j and (way == 1 and followed(j, addr(body)) or way == 2 and body:call("getJointByHash(System.UInt32)", j:call("get_NameHash"))) or nil
                if o and not part.by[addr(o)] then part[#part + 1], part.by[addr(o)] = { o, j }, j end
            end
            part.tied = way == 1
            if #part > 0 then break end
        end
        if m then
            parts[#parts + 1] = part
            said[#said + 1] = string.format("%s %d of %d%s", tostring(go and go:call("get_Name")), #part, n, tied and (part.tied and "" or " by name, although tied") or " by name")
        end
    end
    table.sort(parts, function(p, q) if p.tied ~= q.tied then return p.tied end return #p > #q end)
    for _, part in ipairs(parts) do
        for _, x in ipairs(part) do
            local o = addr(x[1])
            if not out.by[o] then
                local p = { two = bone(x[1], two), look = bone(x[2], look), kin = part.by }
                out[#out + 1], out.by[o] = p, p
            end
        end
    end
    function out.above(p)                       -- the bone of the look for the one that holds it in the body
        local o = addr(p.two.up.j)
        return p.kin[o] and bone(p.kin[o], look) or out.by[o] and out.by[o].look
    end
    return out, table.concat(said, ", ")
end
function fit.start(who)
    fit.now, fit.tall, fit.want, fit.next, fit.times = nil, 1, who, C.n + 120, fit.times + 1
    local body, one, list = body_of(C.p2), body_of(C.p1), C.p2:call("get_CostumeMeshList")
    local array = body and body:read_qword(JOINTS) or 0
    if array == 0 or not list then return log.info("bones of " .. who .. ": there are none to look at") end
    local all, said = match(body, list)
    if #all == 0 then return log.info("bones of " .. who .. ": none is the same: " .. said) end
    local ones, mate, hip, top, own = {}, {}, nil, nil, 0
    for _, p in ipairs(all) do                  -- the motions were made for the bones of player 1
        local j = one and one:call("getJointByHash(System.UInt32)", p.two.j:call("get_NameHash"))
        p.one = j and bone(j, ones) or p.two
        mate[addr(p.one.j)] = p
        if far(p.one.p, p.two.p) > LEAST then own = own + 1 end
        if not top or p.one.P[2] > top.one.P[2] then top = p end
    end
    local b = top.one                           -- from the head down to the last one that is not near the floor
    while b and b.P[2] > 0.6 do hip, b = mate[addr(b.j)] or hip, b.up end
    local s = hip and hip.look.P[2] / hip.one.P[2] or 1
    if s < 0.5 or s > 1.6 then s = 1 end
    local tall = top.one.P[2] > 1 and top.look.P[2] / top.one.P[2] or 1
    local f, lost, odd = { array = array, body = hold(body), keep = hold(cast.at(body, JOINTS)), s = s, n = C.n }, {}, {}
    for _, p in ipairs(all) do
        local up = p.two.up and all.above(p)
        if p.two.up and not up then lost[#lost + 1] = name(p.two)
        elseif up then
            local q, a, b = up.Q, p.look.P, up.P
            local x, y, z = turned({ -q[1], -q[2], -q[3], q[4] }, a[1] - b[1], a[2] - b[2], a[3] - b[3])
            local to, from = { x, y, z }, p.one.p
            local two = far(from, p.two.p) > LEAST and p.two.p or nil
            local d = max(far(to, from), two and far(to, two) or 0)
            if d > 0.5 then odd[#odd + 1] = name(p.two)
            elseif d > LEAST and not name(p.two):find("^[LR]_Wep$") then       -- the motions put the weapon in the palm, from the hand: that is its place in any hand
                f[#f + 1] = { j = hold(p.two.j), d = d, name = name(p.two), from = from, two = two, to = to,
                    x = to[1] - from[1] * s, y = to[2] - from[2] * s, z = to[3] - from[3] * s }
            end
        end
    end
    log.info(string.format("bones of %s: %s; %d pairs, %d to move, %d of their own; its hip at %.2f of %.2f, its head at %.2f of %.2f; without the one above %d %s; too far %d %s", who, said, #all, #f, own,
        hip and hip.look.P[2] or 0, hip and hip.one.P[2] or 0, top.look.P[2], top.one.P[2], #lost, table.concat(lost, " ", 1, min(8, #lost)), #odd, table.concat(odd, " ", 1, min(8, #odd))))
    fit.want = nil
    if #f == 0 then return end
    local with = try("arms of the look", arms.find, f, all)
    local most = {}
    for i, b in ipairs(f) do most[i] = b end
    table.sort(most, function(a, b) return a.d > b.d end)
    for i = 1, #most do most[i] = i <= 14 and string.format("%s %.1f to %.1f", most[i].name, long(most[i].from), long(most[i].to)) or nil end
    log.info("bones of " .. who .. ", centimetres: " .. table.concat(most, ", ") .. (with or ""))
    fit.now, fit.who, fit.tall = f, who, max(0.6, min(1.3, tall))
end
function fit.off()                              -- before the game moves it again
    local f = fit.now
    if not f or not f.on then return end
    f.on = nil
    local put = f.put
    if f.frames == 90 then                      -- once: does the game move some of them after us?
        local n, who = 0, {}
        for i = 1, #f do
            local b = f[i]
            if abs(b.j:read_float(X) - b.nx) + abs(b.j:read_float(Y) - b.ny) + abs(b.j:read_float(Z) - b.nz) > 0.0002 then n = n + 1 if n <= 12 then who[n] = b.name end end
        end
        log.info(string.format("bones of %s: %d moved by the motions, %d moved again after us %s", fit.who, f.moving or 0, n, table.concat(who, " ")) .. (f.arms and "; " .. arms.said(f) or ""))
    end
    for i = 1, #f do
        local b = f[i]
        local j = b.j
        put(j, X, b.wx) put(j, Y, b.wy) put(j, Z, b.wz)
    end
    arms.off(f)
end
function fit.step()                             -- once it has been moved
    local f = fit.now
    if not f then                               -- they may come a little later
        if fit.want and C.p2 and C.n >= fit.next and fit.times < 20 then fit.start(fit.want) end
        return
    end
    if f.on or not C.p2 then return end
    if f.bad or f.body:read_qword(JOINTS) ~= f.array then       -- its body has other bones now
        log.info("bones of " .. fit.who .. ": " .. (f.bad and "something went wrong" or "they are others now"))
        fit.now, fit.tall = nil, 1
        if fit.times < 20 then fit.start(fit.who) end
        return
    end
    f.bad = true                                -- an error on the way leaves it as it was
    local s, get, put = f.s, f[1].j.read_float, f[1].j.write_float
    f.put, f.frames = put, (f.frames or 0) + 1
    local count, moving = f.frames == 90, 0
    for i = 1, #f do
        local b = f[i]
        local j = b.j
        local x, y, z = get(j, X), get(j, Y), get(j, Z)
        b.wx, b.wy, b.wz = x, y, z
        local nx, ny, nz = b.x + x * s, b.y + y * s, b.z + z * s
        local o, t = b.from, b.two
        if t and abs(x - t[1]) + abs(y - t[2]) + abs(z - t[3]) < abs(x - o[1]) + abs(y - o[2]) + abs(z - o[3]) then      -- it was still as its own body has it
            o = t
            nx, ny, nz = b.to[1] + (x - t[1]) * s, b.to[2] + (y - t[2]) * s, b.to[3] + (z - t[3]) * s
        end
        if count and abs(x - o[1]) + abs(y - o[2]) + abs(z - o[3]) > 0.001 then moving = moving + 1 end
        b.nx, b.ny, b.nz = nx, ny, nz
        put(j, X, nx) put(j, Y, ny) put(j, Z, nz)
    end
    if count then f.moving = moving end
    if f.arms and not try("arms of the look", arms.step, f) then f.arms = nil end
    local b = f[#f]
    b.j:call("set_LocalPosition(via.vec3)", Vector3f.new(b.nx, b.ny, b.nz))      -- and so the game knows that they moved
    f.on, f.bad = true, nil
end
end)()
-- Ada carries her hook gun at the hip, just where a pistol goes: with one in her hands it looked like the same pistol twice.
-- It is a part of the model of her body, and the game has a switch for it.
cast.hip = { BODY = "cha200_00", PART = 2, changes = 0 }
;(function()
local hip = cast.hip
local SMALL = { [0] = true, [5] = true }        -- chainsaw.WeaponCategory: a handgun, a magnum
local function kind(id) return sdk.find_type_definition("chainsaw.ItemIDDefine"):get_method("getWeaponCategory(chainsaw.WeaponID)"):call(nil, id) end
function hip.stop() hip.mesh, hip.off, hip.id = nil, nil, nil end
function hip.start(list)                        -- with each look: does this one have it?
    hip.stop()
    local e = list and list:get_field("_entries")
    for i = 0, (e and min(20, e:read_dword(0x1C)) or 0) - 1 do
        local m = cast.at(e, 0x20 + i * 24 + 16)
        local go = m and m:call("get_GameObject")
        if go and tostring(go:call("get_Name")) == hip.BODY then
            hip.mesh = hold(m)
            return log.info("the hook gun at the hip of " .. (cast.now and cast.now.name or "?") .. ": drawn " .. tostring(m:call("getPartsEnable(System.UInt64)", hip.PART)))
        end
    end
end
function hip.step()
    if not hip.mesh or C.n % 4 ~= 0 then return end
    local g = C.p2 and C.p2:call("get_HeadUpdater"):call("get_Equipment")
    local id = g and g:call("get_EquipWeaponID")
    if not id or id == hip.id then return end   -- only when it takes another weapon
    hip.id = id
    local off = SMALL[kind(id)] == true
    if off == (hip.off == true) then return end
    if hip.mesh:call("get_Valid") ~= true then return hip.start(C.p2:call("get_CostumeMeshList")) end       -- its clothes are others now
    hip.mesh:call("setPartsEnable(System.UInt64, System.Boolean)", hip.PART, not off)
    hip.off, hip.changes = off, hip.changes + 1
end
end)()
-- The left hand on a long gun. The motions only bring it near; what puts it on the wood is the last thing the game does to
-- the arms: a solver of its own, which is told where by a part of the body that never gets to work for player 2. So that
-- hand stayed in the air, a palm away from a shotgun or a rifle. Here it is put on the same point of the gun that the game
-- uses for player 1, turned the same way, while it has nothing else to do.
C.grip = { FILE = "re4coop_grip.json", VERSION = 2, told = {}, lines = 0, put = 0, seen = {}, one = { who = 1 }, two = { who = 2 } }
;(function()
local grip = C.grip
local DRIVER, UNIT = sdk.find_type_definition("chainsaw.PlayerBodyWeaponArmFitDriver"), sdk.find_type_definition("chainsaw.IkArmFitUnit")
local WHO, HAND = 0x18, 0x58                    -- PlayerBodyWeaponArmFitDriver: Context, lHandJoint
local OWNER, SKIP, ACTIVE, STRENGTH = 0x20, 0x18, 0x1C, 0x44      -- AnimationControlUnit: Owner, SkipLayer, ActiveLayer, _CurrentBlendRate
local POINT = 0x29429D17                        -- "_100", the bone of a gun where the left hand goes: PlayerBodyWeaponArmFitDriver.TargetJointHash
local MARK, FREE = 2, 0x6A                      -- ActiveLayer.Sequence: the motion wants that hand on the gun; SkipLayer.Gimmick, Sequence, FsmAction and Jack: it is wanted for something else
local STATE, THERE = 0x270, 0x10                -- PlayerBaseContext.State; a joint that is still in use has its object here
local ENOUGH = 150                              -- frames, for the report
local STEP = 0.1                                -- of the way to the gun in each frame
-- how near the motion has to leave the hand, in metres, to be holding that gun; it lets go a little further away
local NEAR, SLACK = { raised = 0.80, lowered = 0.50, running = 0.42, light = 0.25 }, 0.08
local SMALL = { [0] = true, [5] = true }        -- chainsaw.WeaponCategory: handguns and magnums, that both hands hold in the same place
local LIGHT_ONE = 2                             -- a submachine gun: without its stock it is carried in one hand, as a pistol
local USED = { [0] = true, [1] = true, [2] = true, [4] = true, [5] = true, [8] = true, [9] = true }
local function any(...) local n = 0 for _, b in ipairs({ ... }) do n = n | 1 << b end return n end
-- chainsaw.PlayerDefine.State
local RAISED = any(7, 8, 10, 24, 35)            -- HoldStart, Hold, Shoot, HoldIdle, DryFire
local RUNS = any(3, 4, 6, 20, 21)               -- RunStart, Run, RunTurn, SprintStart, Sprint
local STANDS = any(0, 1, 2, 23, 26, 41, 46)     -- Idle, WalkStart, Walk, QuickTurn, CrouchSwitching, RunEnd, HoldEnd
local PUMP, LIGHT = any(62), any(56)            -- PumpAction, LightOn
local BUSY = any(5, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 22, 25, 27, 28, 30, 31, 32, 33, 34, 36, 37, 38, 39, 40, 42, 43, 44, 45, 47, 48, 50, 51, 52, 53, 58, 63)       -- everything that needs that hand, from Jump to HookShot
local function say(...)
    if grip.lines >= 70 then return end
    grip.lines = grip.lines + 1
    log.info(string.format(...))
end
local function save(what) json.dump_file(grip.FILE, { version = grip.VERSION, trying = what, fine = grip.fine }) end
do
    local k = json.load_file(grip.FILE)
    if k and k.version == grip.VERSION then
        grip.fine = k.fine
        if k.trying then
            grip.shut = true
            log.info("@The left hand of player 2 is as the game has it this time: the game closed just after trying it.")
            save()
        end
    end
end
local function trying()                         -- if the game closes by itself soon after something new, it is left out the next time
    if grip.fine or grip.began then return end
    grip.began = C.n
    save("hand")
end
local function far(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
local function doing(s)
    if s & BUSY ~= 0 then return "busy" end
    return s & RAISED ~= 0 and "raised" or s & RUNS ~= 0 and "running" or s & STANDS ~= 0 and "lowered" or "busy"
end
local function weapon(p, c)                     -- what it has in its hands, and the point of it where the left one goes
    if p.again and C.n < p.again and p.of == addr(c) and p.gear:call("get_EquipWeaponID") == p.id then return p.joint and p.joint:read_qword(THERE) ~= 0 end
    local e = c:call("get_HeadUpdater"):call("get_Equipment")
    local id = e and e:call("get_EquipWeaponID")
    if not id then p.again = nil return false end
    if id ~= p.id or p.of ~= addr(c) then p.held, p.much = nil, nil end
    local w = e:call("getWeapon(chainsaw.WeaponID)", id)
    local go = w and cast.at(w, 0x10)
    local tf = go and go:call("get_Transform")
    local j = tf and tf:call("getJointByHash(System.UInt32)", POINT)
    p.gear, p.id, p.of, p.again = hold(e), id, addr(c), C.n + 60
    p.kind = sdk.find_type_definition("chainsaw.ItemIDDefine"):get_method("getWeaponCategory(chainsaw.WeaponID)"):call(nil, id)
    p.joint = USED[p.kind] and j and hold(j) or nil
    if w and USED[p.kind] and not j and not grip.seen[id] then
        grip.seen[id] = true
        say("weapon %d of player %d has no place for the left hand", id, p.who)
    end
    return p.joint ~= nil
end
local function count(p, how, off, mark, skip)   -- for the report
    local key = p.who .. " " .. p.id .. " " .. how
    local t = grip.told[key]
    if not t then t = { n = 0, on = 0, skip = 0, sum = 0, most = 0, left = 0, strength = 0, put = 0, unit = 0 } grip.told[key] = t end
    t.n, t.sum = t.n + 1, t.sum + off
    if off > t.most then t.most = off end
    if mark then
        t.unit, t.skip = t.unit + 1, t.skip | skip
        if mark & MARK ~= 0 then t.on = t.on + 1 end
    end
    return t
end
---- player 1, only to compare
sdk.hook(DRIVER:get_method("onBeforeUpdateArmFit"), function(args)
    if not C.p2 or not C.p1 then return end
    local d = sdk.to_managed_object(args[2])
    if not d or d:read_qword(WHO) ~= addr(C.p1) then
        if d and d:read_qword(WHO) == addr(C.p2) then grip.driven = (grip.driven or 0) + 1 end
        return
    end
    local p, u = grip.one, sdk.to_managed_object(args[3])
    try("left hand of player 1", function()
        p.t = nil
        if not weapon(p, C.p1) then return end
        p.how = doing(C.p1:read_qword(STATE))
        local t = grip.told["1 " .. p.id .. " " .. p.how]
        if p.how == "busy" or t and t.n >= ENOUGH then return end
        local hand = cast.at(d, HAND)
        if hand then p.hand, p.unit, p.t = hand, u, count(p, p.how, far(hand:call("get_Position"), p.joint:call("get_Position")), u:read_dword(ACTIVE), u:read_dword(SKIP)) end
    end)
end, nil)
---- player 2
sdk.hook(UNIT:get_method("updateAnimation"), function(args)       -- what its motions ask for in this frame, if the game has got that far with it
    if not C.p2 or (C.body or 0) == 0 then return end
    local u = sdk.to_managed_object(args[2])
    if not u or u:read_qword(OWNER) ~= C.body then return end
    local p = grip.two
    p.marked, p.mark, p.skip = C.n, u:read_dword(ACTIVE), u:read_dword(SKIP)
end, nil)
local function arm(p, c)                        -- its hand; its body may have other bones since
    if p.body == C.body and p.hand and p.hand:read_qword(THERE) ~= 0 then return true end
    local go = c:call("get_BodyGameObject")
    local tf = go and go:call("get_Transform")
    local j = tf and tf:call("getJointByName(System.String)", "L_Hand")
    p.body, p.hand, p.arm, p.much = C.body, j and hold(j), nil, nil
    return j ~= nil
end
local function wanted(p, s, how, off)           -- does that hand go on the gun?
    if how == "busy" or SMALL[p.kind] or s & LIGHT ~= 0 or how == "raised" and s & PUMP ~= 0 and p.kind == 1 then return false end      -- the pump of a shotgun is worked by that hand
    if p.marked == C.n then
        if p.skip & FREE ~= 0 then return false end
        if p.mark & MARK ~= 0 then return true end
    end
    local near = p.kind == LIGHT_ONE and how ~= "raised" and NEAR.light or NEAR[how]
    return off < near + (p.held and SLACK or 0)
end
local function two(p, c)
    p.how, p.t = "busy", nil
    if (C.body or 0) == 0 or not weapon(p, c) or not arm(p, c) then p.held, p.much = nil, nil return end
    local s = c:read_qword(STATE)
    local how = doing(s)
    local off = far(p.hand:call("get_Position"), p.joint:call("get_Position"))
    p.how = how
    if how ~= "busy" then
        local now = p.marked == C.n
        p.t = count(p, how, off, now and p.mark, now and p.skip)
    end
    if grip.shut then return end
    p.held = wanted(p, s, how, off)
    p.much = max(0, min(1, (p.much or 0) + (p.held and STEP or -STEP)))
    if p.much < 0.01 then p.much = nil return end
    if not p.arm or p.arm.tip ~= addr(p.hand) then
        p.arm = cast.fit.arm(p.hand)
        if not p.arm then p.much = nil return end
        p.arm.tip = addr(p.hand)
    end
    trying()
    local m = p.much
    cast.fit.reach(p.arm, m * m * (3 - 2 * m), p.joint:call("get_Position"), p.joint:call("get_Rotation"))
    p.loose, grip.put = true, grip.put + 1
    if p.t then p.t.put = p.t.put + 1 end
end
local function tell(p)                          -- after everything
    local t = p.t
    p.t = nil
    if not t or t.n > ENOUGH then return end
    t.left = t.left + far(p.hand:call("get_Position"), p.joint:call("get_Position"))
    if p.who == 1 then t.strength = t.strength + p.unit:read_float(STRENGTH) end
    if t.n < ENOUGH then return end
    say("left hand of player %d, weapon %d %s: the motion leaves it %.1f cm from the gun, %.1f at most, and it ends at %.1f; its motions asked for it in %d of %d frames, left out by %x%s", p.who, p.id, p.how,
        100 * t.sum / t.n, 100 * t.most, 100 * t.left / t.n, t.on, t.unit, t.skip, p.who == 1 and string.format(", strength %.2f", t.strength / t.n) or string.format("; put there by the mod in %d", t.put))
end
function grip.step()                            -- once the game has moved everything
    if grip.began and C.n - grip.began > 180 then grip.began, grip.fine = nil, true save() end
    if grip.one.t then tell(grip.one) end
    if C.p2 then two(grip.two, C.p2) end
end
function grip.last() if grip.two.t then tell(grip.two) end end       -- and once its arms have the length of its look
function grip.off()                             -- before the game moves it again
    local p = grip.two
    if p.loose then p.loose = nil cast.fit.loose(p.arm) end
end
function grip.leave() grip.two = { who = 2 } end
---- for the report: why does the game not do it?
local function parts(who, c)                    -- the driver that says where, and the solver, as the game has them for one of the two
    local b = c:call("get_BodyUpdater")
    local a, l = b and b:call("get_AnimationController"), b and b:call("get_ManagedDrivers")
    local d
    for i = 0, l and l:call("get_Count") - 1 or -1 do
        local x = l:call("get_Item(System.Int32)", i)
        if x and x:get_type_definition():get_full_name() == "chainsaw.PlayerBodyWeaponArmFitDriver" then d = x break end
    end
    local e, n, u, ask = a and a:get_field("_ControlDict"), 0, nil, 0
    e = e and e:get_field("_entries")
    for i = 0, e and min(40, e:read_dword(0x1C)) - 1 or -1 do
        local x = cast.at(e, 0x20 + i * 24 + 16)
        if x then
            n = n + 1
            if e:read_dword(0x20 + i * 24 + 8) == 4 then          -- chainsaw.animation.ControlKind.IkArmFit
                local f = cast.at(x, 0x30)
                u, ask = cast.at(x, 0x20), f and f:read_dword(0x10) or 0
            end
        end
    end
    say("arms of player %d: driver %s%s, %d solvers, the one of the arms %s, asked by %d", who, d and "there" or "missing",
        d and string.format(" (its player %s, its hand %s, its solver %s)", d:read_qword(WHO) == addr(c) and "right" or d:read_qword(WHO) == 0 and "none" or "another", d:read_qword(HAND) ~= 0 and "right" or "none", d:read_qword(0xE8) == 0 and "none" or u and d:read_qword(0xE8) == addr(u) and "right" or "another") or "",
        n, u and string.format("there, ready %d, skip %x, active %x", u:read_byte(0x40), u:read_dword(SKIP), u:read_dword(ACTIVE)) or "missing", ask)
end
function grip.known()                           -- once for each body
    for who, c in pairs({ C.p1, C.p2 }) do
        local b = who == 1 and C.body1 or C.body
        if b and b ~= 0 and grip.seen["body " .. who] ~= b then
            grip.seen["body " .. who] = b
            try("arms of the players", parts, who, c)
        end
    end
end
function grip.report()
    return string.format("put on the gun by the mod in %d frames%s; the game did it itself in %d; now %s, weapon %s, %s", grip.put, grip.shut and ", left out this time" or "", grip.driven or 0,
        tostring(grip.two.how), tostring(grip.two.id), grip.two.held and "held" or "free")
end
end)()
function cast.watch()                           -- once it is there: did the costume arrive?
    if cast.keep and os.clock() > cast.keep then cast.keep = nil C.keep() end      -- remembered once it has worked for a while
    if not cast.since then return end
    local waited = os.clock() - cast.since
    if C.n < cast.from + (cast.live and 5 or 20) then return end
    if C.p2:call("get_IsCostumeChanging") ~= true then
        local list = C.p2:call("get_CostumeMeshList")
        log.info(string.format("player 2 looks like %s after %.1f s, %s meshes%s", cast.now and cast.now.name or "player 1", waited, tostring(list and list:call("get_Count")), cast.live and ", without leaving" or ""))
        cast.live = nil
        try("look", cast.ahead, nil)
        if cast.now then
            try("pieces of the look", cast.whole, list)
            cast.fit.times = 0
            try("bones of the look", cast.fit.start, cast.now.name)
            try("hip of the look", cast.hip.start, list)
        end
        cast.since, cast.keep = nil, C.kept_look ~= cast.name and os.clock() + 20 or nil
    elseif waited > 25 then
        cast.since, cast.live = nil, nil
        if cast.now and not cast.busy() then
            cast.say(cast.now.name .. " could not be loaded here", "Acá no se pudo cargar a " .. cast.now.name)
            cast.name, C.recast = nil, true
        else log.info("the costume of player 2 did not arrive") end
    end
end
local function request()
    local cm = manager()
    if not S.id then
        S.id = sdk.create_instance("chainsaw.ContextID"):add_ref_permanent()
        S.id:call("setRegion(chainsaw.ContextID.EntityCategory, System.Int32, System.Int32, System.Int32)", 0, 0, GROUP, INDEX)
        log.info("player 2 id: " .. tostring(S.id:call("get_String")))
    end
    if cm:call("getContextRef(chainsaw.ContextID)", S.id) then
        log.info("player 2 could not be created: its id is still in use")
        S.taken = (S.taken or 0) + 1
        if S.taken < 6 then return go_to("gone") end      -- the last one may not be gone yet
        return go_to("failed")
    end
    S.kind, S.costume = C.p1:call("get_KindID"), C.p1:call("get_CostumePresetID")
    try("costume", cast.choose)
    log.info(string.format("requesting player 2: kind %s, costume %s", tostring(S.kind), tostring(S.costume)) .. (cast.now and ", looking like " .. cast.now.name or ""))
    go_to("waiting")
    cm:call("get_CostumeManager"):call("addRef(chainsaw.CharacterKindID, System.UInt32)", S.kind, S.costume)
    S.head = cm:call("requestCreateHead(chainsaw.ContextID, chainsaw.CharacterKindID, chainsaw.CharacterUsePurposeFlag)", S.id, S.kind, PURPOSE)
    for _, m in ipairs(sdk.find_type_definition("chainsaw.CharacterManager"):get_methods()) do
        if m:get_name() == "requestCreateBody" then S.body = m:call(cm, S.id, S.kind, PURPOSE, nil) end
    end
    cm:call("requestSpawn(chainsaw.ContextID, chainsaw.ContextID, chainsaw.CharacterKindID, chainsaw.CharacterUsePurposeFlag, System.UInt32)", S.id, S.id, S.kind, PURPOSE, S.costume)
    log.info(string.format("requested: head %s, body %s", tostring(S.head), tostring(S.body)))
end
-- The game asks for the costume when the body gets its character: that request is the one that changes.
sdk.hook(sdk.find_type_definition("chainsaw.CostumeManager"):get_method("requestCostumeChange"), function(args)
    if not cast.now or not S.kind or sdk.to_int64(args[4]) & 0xFFFFFFFF ~= S.kind then return end
    local go = sdk.to_int64(args[3])
    if go == C.body1 or go ~= C.body and S.stage ~= "waiting" then return end
    args[4], args[5] = sdk.to_ptr(cast.now.kind), sdk.to_ptr(cast.now.costume)
    log.info("costume of player 2: " .. cast.now.name)
end, nil)
-- The game files every inventory under the kind of character, not under the player. Player 2 is the same character,
-- so its empty case would take the place of the one of player 1 in menus, pickups and saves. Keep it off that list.
local own = {}                                  -- keys of the inventories of player 2 that were kept off
local INV_OWNER = 0x58                          -- InventoryControllerBase._CharacterContext
local STORE = sdk.find_type_definition("chainsaw.InventoryManager")
sdk.hook(STORE:get_method("registerInventoryController"), function(args)
    local c = sdk.to_managed_object(args[4])
    local who = c and c:read_qword(INV_OWNER) or 0
    if who == 0 or not is_p2(sdk.to_managed_object(sdk.to_ptr(who))) then return end
    own[sdk.to_int64(args[3])] = sdk.to_managed_object(args[3]):add_ref()       -- held, so that the address is not reused
    C.kept = (C.kept or 0) + 1
    log.info("inventory of player 2 kept apart: " .. c:get_type_definition():get_full_name())
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
sdk.hook(STORE:get_method("unregisterInventoryController"), function(args)
    local k = sdk.to_int64(args[3])
    if not own[k] then return end
    own[k] = nil                                -- it was never listed: the entry with that key is the one of player 1
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)

local function remove(why)                      -- undoes request(), in the same order as the game
    log.info("removing player 2: " .. why)
    S.left = {}                                 -- what has to be gone before the next one
    for _, m in ipairs({ "get_BodyGameObject", "get_HeadGameObject" }) do pcall(function() S.left[#S.left + 1] = hold(C.p2:call(m)) end) end
    try("case", C.bag.close, why)               -- while it is still there: its case, its interface and its controller
    if C.p2 and C.armed then try("case", C.remember) end
    try("scope of player 2", C.lens.leave)
    try("lights of the players", C.lamp.leave)
    try("second interface", C.twin.drop, why)
    try("triggers", C.feel.loosen)
    cast.fit.stop() cast.hip.stop() C.grip.leave()
    C.past = nil                                -- its body stays for a few frames more, and goes on asking for its reticle
    if C.p2 and C.head then try("head", function() C.past = { head = C.head, keep = hold(C.p2:call("get_HeadUpdater")), n = C.n } end) end
    local cm, id = manager(), S.id
    C.p2, C.head, C.gear, C.armed, C.armt = nil, nil, nil, nil, nil
    C.two = {}
    try("health of player 1", C.free_one)
    if cm and S.kind then
        try("release costume", function() cm:call("get_CostumeManager"):call("release(chainsaw.CharacterKindID, System.UInt32)", S.kind, S.costume) end)
        try("suspend", function() cm:call("requestSuspend(chainsaw.ContextID)", id) end)
        if S.body then try("destroy body", function() cm:call("requestDestroyBody(System.Int32)", S.body) end) end
        if S.head then try("destroy head", function() cm:call("requestDestroyHead(System.Int32)", S.head) end) end
        try("release look", cast.done)
    end
    S.kind, S.head, S.body, S.told = nil, nil, nil, nil
    cast.live = nil
    go_to("gone")
    S.n = C.n
end
local function gone()                           -- is there nothing left of the last one? the game takes some frames, and five seconds are always enough
    local t = os.clock() - S.t
    if t > 5 then return true end
    if not S.id or t < 0.5 or C.n - (S.n or C.n) < 30 or manager():call("getContextRef(chainsaw.ContextID)", S.id) then return false end
    for _, o in ipairs(S.left or {}) do if o:call("get_Valid") == true then return false end end
    log.info(string.format("nothing is left of the last player 2 after %.1f s", t))
    return true
end
local function describe(c)
    local h = c:call("get_HitPoint")
    return string.format("%s, valid %s, head %s, body %s, health %s/%s, user %s, stage %s, at %s", c:get_type_definition():get_full_name(), tostring(c:call("get_Valid")), tostring(c:call("get_HeadUpdater") ~= nil),
        tostring(c:call("get_BodyUpdater") ~= nil), tostring(h and h:call("get_CurrentHitPoint")), tostring(h and h:call("get_DefaultHitPoint")), tostring(c:call("get_DeviceUser")), tostring(c:call("get_CurrentStageID")), vec(c:call("get_Position")))
end
local function adopt(c)
    C.p2, C.head, C.past = hold(c), addr(c:call("get_HeadUpdater")), nil
    log.info("player 2 created: " .. describe(c))
    try("health", function()
        local h, full = c:call("get_HitPoint"), C.p1:call("get_HitPoint"):call("get_DefaultHitPoint")
        if h:call("get_DefaultHitPoint") <= 0 then h:call("initHitPoint(System.Int32)", full) end
        if h:call("get_CurrentHitPoint") <= 1 then h:write_dword(0x14, math.floor(full / 4)) end      -- it left while it was down
        h:call("set_Invincible", false) h:call("set_NoDamage", false) h:call("set_NoDeath", true)
        C.two = { hp = hold(h) }
    end)
    C.reborn = nil
    try("place", bring)
    C.yaw, C.dist, C.free, S.asks, cast.since, cast.from = nil, nil, nil, 0, os.clock(), C.n
    C.see_yaw, C.see_pitch, C.kick.now, C.kick.shaking = nil, nil, nil, nil
    log.info("player 2 is here: " .. (C.joins or 0))
    if C.rode then C.rode = nil log.info("the ride is over and player 2 is back: " .. (C.rides or 0)) end
    log.info(string.format("it took %.1f s", os.clock() - S.t))
    C.board.say(nil)
    S.taken = nil
    if cast.shown ~= cast.name and not cast.changed then C.recast = true end       -- another one was chosen while it was coming
    go_to("ready")
end
-- Player 2 joins and leaves when it wants to. Until it joins, the game is the one of always.
local function leave(why)
    C.wanted, C.recast = false, nil
    remove(why)
end
function C.toggle()
    local now = os.clock()
    if now - (S.asked or -9) < 1 then return end
    S.asked = now
    if C.wanted then
        if C.one.down or C.one.held or C.two.down or C.two.held then
            log.info("player 2 wants to leave, but somebody is down or held")
            return C.board.say({ en = "Not now: somebody is down or held by an enemy", es = "Ahora no: hay alguien caído o agarrado por un enemigo" }, 4)
        end
        log.info("player 2 leaves")
        if S.stage == "ready" or S.stage == "waiting" then leave("it left") else C.wanted = false end
        C.board.say({ news = true, en = "Player 2 left", es = "Salió el jugador 2" }, 3)
        return
    end
    if not C.pad then
        return C.board.say(C.hands.vr and { en = "There is no second controller: the ones of PS VR2 cannot be used", es = "No hay un segundo control: los del PS VR2 no se pueden usar" }
            or { en = "There is no second controller", es = "No hay un segundo control" }, 4)
    end
    C.hands.used = nil                          -- until somebody touches it, any other can take its place
    C.joins = (C.joins or 0) + 1
    log.info("player 2 joins: " .. C.joins)
    C.wanted, C.links, C.arms, C.twin.tries, S.tries, S.taken = true, 0, 0, 0, 0, nil
    if S.stage == "failed" then go_to("idle") end
    if C.riding then C.rode = true return C.board.say({ en = "Both controllers work here. Player 2 comes in when the ride ends.", es = "Acá sirven los dos controles. El jugador 2 entra cuando termina el viaje." }, 7) end
    C.board.say({ news = true, en = "Player 2 is joining...", es = "Entrando el jugador 2..." }, 60)
end
-- The boat, the cart of the mine and the water scooter have one place for whoever plays and one camera, which goes far from
-- where player 2 would be left. Player 1 gets the whole screen, player 2 comes back when the ride ends, and meanwhile its
-- controller is added to the one of player 1: one can steer while the other one aims.
C.RIDES = 2                                     -- chainsaw.CameraDefine.CameraControlType.Vehicle
function C.ride()
    if S.stage ~= "ready" and S.stage ~= "waiting" then return end
    if C.p2 and (C.two.waits or 0) < 8 and C.p2:call("get_IsInGrappleDamage") == true then      -- an enemy has it: first it lets go
        C.two.waits, C.two.grab = (C.two.waits or 0) + 1, C.two.grab or { n = C.n, seen = C.n }
        C.two.grab.lost = true
        return
    end
    remove("player 1 rides something")
    C.rides, C.rode = (C.rides or 0) + 1, true
    C.board.say({ news = true, en = "Both controllers work here. Player 2 is back when the ride ends.", es = "Acá sirven los dos controles. El jugador 2 vuelve cuando termina el viaje." }, 7)
end
function C.rides_along()                        -- does what the second controller does count for player 1?
    if not C.wanted or C.kind ~= C.RIDES or not C.riding or C.menu or not C.dev or not C.pad or C.board.holds(1) or C.board.holds(2) then return false end
    return (C.pad:call("get_Button") or 0) & (PAD.TOUCH | PAD.OPTIONS | PAD.TRIANGLE) == 0      -- the menus are for player 1
end
-- Either of them can stop the game. The button is added to what player 1 presses while it is the only one that is held, and in
-- the menu that opens both controllers count until it is closed.
function C.stops()
    local h = C.halt
    if not C.dev or not C.pad or not C.p2 or h.menu and not C.menu then C.halt = nil return false end
    if C.menu then h.menu = true return true end
    if C.n - h.n > 60 then C.halt = nil return false end
    return (C.pad:call("get_Button") or 0) & 0x1FFFF == PAD.OPTIONS
end
local function spawn_step()
    if not C.wanted then return end
    if C.recast and S.stage == "ready" and not cast.since then      -- the last change first
        C.recast, S.tries = nil, 0
        local on = try("quick change", cast.swap, S)
        if on == true then return log.info("player 2 changes without leaving") end
        if on == nil then cast.slow = true json.dump_file(cast.FILE, { version = cast.VERSION, shut = cast.shut }) end     -- it could not even be asked for: not again this time
        return remove("another character")
    end
    if S.stage == "idle" then return request() end
    if S.stage == "failed" then
        C.wanted = false
        return C.board.say({ en = "Player 2 could not join. Go on a little and try again.", es = "El jugador 2 no pudo entrar. Avancen un poco y prueben de nuevo." }, 6)
    end
    if S.stage == "ready" and S.tries > 0 and os.clock() - S.t > 60 then S.tries = 0 end
    if S.stage == "gone" and gone() then
        S.tries = S.tries + 1
        if S.tries <= 10 then go_to("idle") else go_to("failed") end
    elseif S.stage == "waiting" then
        local c = manager():call("getContextRef(chainsaw.ContextID)", S.id)
        if c and not S.told then S.told = true log.info("context: " .. describe(c)) end
        if c and c:call("get_Valid") == true and c:call("get_HeadUpdater") and c:call("get_BodyUpdater") and c:call("get_BodyGameObject") then return adopt(c) end
        if os.clock() - S.t > 45 then
            log.info("player 2 did not appear" .. (c and ", last state: " .. describe(c) or ""))
            remove("timeout") go_to("failed")
        end
    elseif S.stage == "ready" then              -- the game ignores this while the head is still changing mode, so ask again
        try("costume", cast.watch)
        cast.settled()
        local u = C.p2:call("get_DeviceUser")
        if u ~= C.user2 then C.user2 = u log.info("player 2 reads user " .. tostring(u)) end
        if u ~= SLOT and C.n % 60 == 0 and (S.asks or 0) < 30 then
            S.asks = (S.asks or 0) + 1
            manager():call("requestControl(chainsaw.ContextID, chainsaw.CharacterControlIndex, System.Int32)", S.id, SLOT, 0)
        end
    end
end

---------------------------------------------------------------- keeping player 2 away from the camera of player 1
-- Its head asks for it when it gets a body, and again when it loses it: when player 2 left, the camera of player 1 went
-- on following somebody who was not there any more, and stayed where it was. So it is never given to it, also while it leaves.
sdk.hook(sdk.find_type_definition("chainsaw.CharacterHeadUpdater"):get_method("setCameraController"), function(args)
    if sdk.to_int64(args[3]) == 0 then return end
    local head = sdk.to_int64(args[2])
    if head == C.head or C.past and head == C.past.head or is_p2(sdk.to_managed_object(args[2]):call("get_Context")) then
        args[3] = sdk.to_ptr(0)
        C.stolen = C.stolen + 1
    end
end, nil)
function C.follow_one()                         -- in case it is left without anybody to follow for some other reason
    local s = single("chainsaw.CameraSystem")
    local c, b = s and s:call("get_MainCameraController"), C.p1:call("get_BodyGameObject")
    if not c or not b or b:call("get_Valid") ~= true then C.alone = 0 return end
    local o = c:call("get_CameraTargetObject")
    if o and o:call("get_Valid") == true and (addr(o) == addr(b) or addr(o) ~= C.body) then C.alone = 0 return end
    C.alone = (C.alone or 0) + 1
    if C.alone < 3 or (C.given or 0) >= 20 then return end
    C.alone, C.given = 0, (C.given or 0) + 1
    log.info("the camera of player 1 was following " .. (o and "somebody else" or "nobody") .. ": back to player 1, " .. C.given)
    C.p1:call("get_HeadUpdater"):call("setCameraController(chainsaw.MainCameraController)", c)
end

---------------------------------------------------------------- the frame player 2 gets a controller
-- Taking control adds a PlayerLookAt component to the body, and the body uses it in that same frame, before the
-- component has started and found its character. Player 1 avoids it by getting control before it can move.
local LOOK_HEAD = 0x88                          -- PlayerLookAt.HeadUpdater
sdk.hook(sdk.find_type_definition("chainsaw.PlayerLookAt"):get_method("requestCameraLookAt"), function(args)
    local st = thread.get_hook_storage()
    st.lent = nil
    local a = sdk.to_managed_object(args[2])
    local h = a and a:read_qword(LOOK_HEAD) or 0
    if h ~= 0 then
        if h == C.head then st.lent = C.framing.lend() end     -- its head looks where camera 2 does
        return
    end
    C.early = (C.early or 0) + 1
    return sdk.PreHookResult.SKIP_ORIGINAL
end, function(ret)
    local st = thread.get_hook_storage()
    if st.lent then C.framing.back(st.lent) st.lent = nil end
    return ret
end)

---------------------------------------------------------------- the commands of player 2
-- Each character asks for the commands of its own user, but on PS5 the game ignores that user and reads the first
-- DualSense it finds, so player 1 would drive both characters. For the second user the same step is done here with
-- the right device; without one the commands stay empty, because the game has already cleared them.
local FEED = "updateSub(share.hid.Device, share.hid.Command, System.Boolean)"
sdk.hook(sdk.find_type_definition("share.hid.Command"):get_method("updateKeyAssign"), function(args)
    local user = sdk.to_int64(args[4]) & 0xFFFFFFFF
    local st = thread.get_hook_storage()
    st.keys = nil
    if user ~= SLOT and C.kind == 14 and C.dev and C.pad then       -- the window of a new item: player 2 can close it too
        local pressed = (C.pad:call("get_Button") or 0) & (C.use_bit or CROSS) ~= 0
        if not pressed then C.let = true end                       -- not with the press that picked it up
        if pressed and C.let then st.keys, st.cmd = sdk.to_managed_object(args[3]), sdk.to_managed_object(args[2]) end
    elseif user ~= SLOT and (C.halt and C.stops() or C.riding and C.rides_along()) then
        st.keys, st.cmd = sdk.to_managed_object(args[3]), sdk.to_managed_object(args[2])
        if not C.shared and C.riding then C.shared = true log.info("the controller of player 2 is added to the one of player 1 for the ride") end
    elseif C.let and C.kind ~= 14 then C.let = nil end
    if user == 0 and (C.one.down and not C.one.held and C.n - C.one.down < 3 or C.board.holds(1)) then return sdk.PreHookResult.SKIP_ORIGINAL end
    if user ~= SLOT then return end
    local keys = sdk.to_managed_object(args[3])
    if C.dev and keys and (not C.two.down or C.two.held) and not C.bag.mute and not C.board.holds(2) then
        try("commands", keys.call, keys, FEED, C.dev, sdk.to_managed_object(args[2]), false)
        C.fed = C.fed + 1
    end
    return sdk.PreHookResult.SKIP_ORIGINAL
end, function(ret)
    local st = thread.get_hook_storage()
    if st.keys then                             -- added to what player 1 presses
        try("new item", st.keys.call, st.keys, FEED, C.dev, st.cmd, false)
        if C.kind == 14 and not C.closed then C.closed = true log.info("player 2 presses the button of the window of a new item") end
    end
    return ret
end)

---------------------------------------------------------------- directions of player 2, relative to camera 2
do
local DIR, INTENSITY, HEAD, WHICH = 0x20, 0x60, 0x68, 0x70       -- fields of the behaviour tree action
local BY_CAMERA, BY_COMMAND = 4, 5
sdk.hook(sdk.find_type_definition("chainsaw.BehaviorTreeScriptAction_RequestDirectionBase"):get_method("updateDirection"), function(args)
    local st = thread.get_hook_storage()
    st.act = nil
    if not C.head or not C.yaw then return end
    local a = sdk.to_managed_object(args[2])
    if a and a:read_qword(HEAD) == C.head then st.act = a end
end, function(ret)
    local a = thread.get_hook_storage().act
    if not a then return ret end
    local yaw, pitch = C.see_yaw or C.yaw, C.see_pitch or C.pitch
    local which, x, z = a:read_dword(WHICH), sin(yaw), cos(yaw)
    if which == BY_COMMAND and C.m > 0 then
        local dx, dz = x * C.y - z * C.x, z * C.y + x * C.x
        local l = sqrt(dx * dx + dz * dz)
        a:write_byte(DIR, 1)
        a:write_float(DIR + 0x10, dx / l) a:write_float(DIR + 0x14, 0) a:write_float(DIR + 0x18, dz / l)
        a:write_float(INTENSITY, C.m)
        C.moves = C.moves + 1
    elseif which == BY_CAMERA then
        local k = cos(pitch)
        a:write_byte(DIR, 1)
        a:write_float(DIR + 0x10, x * k) a:write_float(DIR + 0x14, sin(pitch)) a:write_float(DIR + 0x18, z * k)
        a:write_float(INTENSITY, 1)
        C.looks = C.looks + 1
    end
    return ret
end)
end

-- An animation for two keeps the skeleton of the other one until it ends. If that character is gone by then its lists
-- are already empty, and the game reads them anyway: it crashed when player 2 was removed in the middle of one.
do
local BONES, LISTS_OF = 0x28, 0x68              -- IkHumanRetargetSwitchAction.IkHumanRetarget and what it points at
sdk.hook(sdk.find_type_definition("chainsaw.IkHumanRetargetSwitchAction"):get_method("end"), function(args)
    local a = sdk.to_managed_object(args[2])
    local o = a and a:read_qword(BONES) or 0
    if o == 0 then return end
    local b = sdk.to_managed_object(sdk.to_ptr(o))
    if b and b:read_qword(LISTS_OF) ~= 0 then return end
    a:write_qword(BONES, 0)
    log.info("an animation for two ended after the other character was gone: nothing to put back")
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
end

---------------------------------------------------------------- weapons of player 2
-- The case of player 2 is filled the way the game loads a saved one, from what player 1 carries at that moment;
-- every item is a copy, so ammunition is not shared.
local CASE_BODY, NEXT_EQUIP = 0xA0, 0x50        -- CsInventoryController.CsInventory, CsInventory._TempEquipInfos
C.BODY = CASE_BODY
local function contents(ctl)
    local body = ctl:read_qword(CASE_BODY)
    body = body ~= 0 and sdk.to_managed_object(sdk.to_ptr(body))
    if body and body:get_type_definition():get_full_name() == "chainsaw.gui.inventory.CsInventory" then return body end
end
-- getItemList() and getItems() give copies, things included: they are gone at the end of the frame, and what is changed in
-- them is lost. These are the ones of the case.
local ITEMS = 0x38                              -- CsInventory._InventoryItems: a list
function C.slots(body)
    local out = {}
    local list = body:read_qword(ITEMS)
    list = list ~= 0 and sdk.to_managed_object(sdk.to_ptr(list))
    local all = list and list:read_qword(0x10) or 0
    all = all ~= 0 and sdk.to_managed_object(sdk.to_ptr(all))
    for i = 0, all and min(list:read_dword(0x18), all:read_dword(0x1C), 256) - 1 or -1 do
        local q = all:read_qword(0x20 + i * 8)
        local slot = q ~= 0 and sdk.to_managed_object(sdk.to_ptr(q))
        if slot then out[#out + 1] = slot end
    end
    return out
end
local function unhand(ctl)
    -- Loading a case empties what is equipped but not what was about to be, and the game refuses to equip an item it
    -- already sees there. A case that is loaded twice would end up with nothing in hand, and its gun would only click.
    local body = contents(ctl)
    if not body then log.info("the case has no known contents") return end
    local list = sdk.to_managed_object(sdk.to_ptr(body:read_qword(NEXT_EQUIP)))
    local n = 0
    for i = 0, list and min(list:read_dword(0x1C), 4) - 1 or -1 do
        local e = list:read_qword(0x20 + i * 8)
        e = e ~= 0 and sdk.to_managed_object(sdk.to_ptr(e))
        if e then
            if e:read_qword(0x10) ~= 0 or e:read_qword(0x18) ~= 0 then n = n + 1 end
            e:write_qword(0x10, 0) e:write_qword(0x18, 0)
        end
    end
    log.info("pending weapons cleared: " .. n)
end
-- Loading a case only equips what the game considers new, so the weapon in hand is set the way a weapon change does it:
-- write what comes next, then apply it. The copies keep the identifiers of the items of player 1.
local IN_HAND = 0x48                            -- CsInventory._EquipInfos
local APPLY, EQUIP = 0x28, 0                    -- TempInventoryEquipInfo.ApplyType
local function entry(body, list, i)
    local l = body:read_qword(list)
    l = l ~= 0 and sdk.to_managed_object(sdk.to_ptr(l))
    local e = l and i < l:read_dword(0x1C) and l:read_qword(0x20 + i * 8) or 0
    return e ~= 0 and sdk.to_managed_object(sdk.to_ptr(e)) or nil
end
local function hand_over(from, to)
    local a, b = contents(from), contents(to)
    if not a or not b then return end
    for i = 0, 1 do                             -- gun, knife
        local x, y = entry(a, IN_HAND, i), entry(b, NEXT_EQUIP, i)
        if x and y and (x:read_qword(0x10) ~= 0 or x:read_qword(0x18) ~= 0) then
            y:write_qword(0x10, x:read_qword(0x10)) y:write_qword(0x18, x:read_qword(0x18))
            y:write_dword(APPLY, EQUIP)
            b:call("applyEquipInfo(chainsaw.EquipType)", i)
            log.info("weapon handed over: " .. i)
        end
    end
end
local function carried(inv)
    local id = inv:call("getEquippedItemId(chainsaw.EquipType)", 0)
    local w = inv:call("getEquippedWeapon(chainsaw.EquipType)", 0)
    return string.format("equipped item %s, ammunition %s", tostring(id), tostring(w and w:call("get_CurrentAmmoCount")))
end
local function arm()
    local h1, h2 = C.p1:call("get_HeadUpdater"), C.p2:call("get_HeadUpdater")
    if not h1 or not h2 then return end          -- the game is changing player 1
    local from, to = h1:call("get_InventoryController"), h2:call("get_InventoryController")
    if not from or not to or addr(from) == addr(to) then log.info("player 2 has no case of its own: " .. addr(from) .. " " .. addr(to)) return end
    log.info("player 1 carries: " .. carried(from))
    local save = from:call("getSaveData")
    local items = save and save:get_field("InventoryItems")
    if not items then log.info("the case of player 1 could not be read") return end
    local n = 0
    for _, e in ipairs(items:get_elements()) do
        local item = e and e:get_field("Item")
        local twin = item and item:call("getCopy")
        if item and not twin then log.info("an item could not be copied") return end
        if twin then e:set_field("Item", twin) n = n + 1 end
    end
    log.info("items copied: " .. n)
    log.info("player 2 had: " .. carried(to))
    unhand(to)
    to:call("applySaveData(chainsaw.InventorySaveDataBase)", save)
    C.armed, C.found, C.bare = true, nil, nil
    log.info("player 2 carries: " .. carried(to))
    try("hand over", hand_over, from, to)
    local its = try("own case", C.restore, to, from)
    if C.arsenal then try("test weapons", C.arsenal, to) end
    if its then try("places of its case", C.bag.settle, its) end
    log.info("player 2 carries now: " .. carried(to))
    local eq = h2:call("get_Equipment")
    C.gear = addr(eq)
    if eq then eq:call("requestEquipGun") end
end
local function gear()                           -- for the report
    if not C.armed then return "unarmed" end
    local h = C.p2:call("get_HeadUpdater")
    return string.format("weapon %s, gun %s, %s; shots %d, sight %d, skipped %d", tostring(h:call("get_EquipWeaponID")), tostring(h:call("get_IsEquipGun")), carried(h:call("get_InventoryController")), C.shots, C.sights, C.skipped)
end

local EMPTY = 0xFFFFFFFF
local function rearm()                          -- player 1 found its first gun, or player 2 was left without one
    if not C.armed or C.armt or C.menu or C.bare or (C.arms or 0) >= 8 then return end        -- bare: it put its gun away
    local function has(c)
        local id = c:call("get_HeadUpdater"):call("get_InventoryController"):call("getEquippedItemId(chainsaw.EquipType)", 0)
        return id ~= nil and id & EMPTY ~= EMPTY
    end
    if has(C.p1) and not has(C.p2) then C.arms, C.armt, C.topped = (C.arms or 0) + 1, C.n + 60, true log.info("player 2 has no weapon in hand: filling its case again") end
end
local function trigger()                        -- why a shot leaves or not: only the first ones are logged
    if (C.pulls or 0) >= 24 or not C.armed then return end
    C.pulls = (C.pulls or 0) + 1
    local h = C.p2:call("get_HeadUpdater")
    local eq = h:call("get_IsEquipGun") and h:call("get_Equipment")     -- the two questions below need a gun in hand
    log.info(string.format("trigger: %s; can shoot %s/%s, can fire %s, gun empty %s, holding %s, dry %s, safe room %s/%s, shots %d", gear(), tostring(h:call("checkShootEnable")), tostring(C.p2:call("get_IsShootEnable")),
        tostring(eq and eq:call("isEnableFire")), tostring(eq and eq:call("isGunAmmoEmpty")), tostring(C.p2:call("get_IsHolding")), tostring(C.p2:call("get_IsShootDryFire")), tostring(C.p2:call("get_InSafeRoom")), tostring(C.p1:call("get_InSafeRoom")), C.shots))
end

-- Aiming asks the camera of the character for a position and a direction, and player 2 has none. These steps
-- would crash without it; they only serve the camera, the scope and the check that keeps guns off allies.
local function mine_head(a) return a == C.head end
local function skip(t, m, mine)
    sdk.hook(sdk.find_type_definition(t):get_method(m), function(args)
        if not C.head or not mine(sdk.to_int64(args[2])) then return end
        C.skipped = C.skipped + 1
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, nil)
end
skip("chainsaw.PlayerHeadUpdater", "castNPCCheckRay", mine_head)
skip("chainsaw.PlayerHeadUpdater", "castActiveScopeRay", mine_head)
skip("chainsaw.PlayerHeadUpdater", "startHug", mine_head)
skip("chainsaw.PlayerHeadUpdater", "endHug", mine_head)
skip("chainsaw.PlayerEquipment", "updateScopeWeapon", function(a) return a == C.gear end)
skip("chainsaw.PlayerBehaviorTreeAction_BT_ResetCamera", "resetCameraMoveTarget", function(a)
    local o = sdk.to_managed_object(sdk.to_ptr(a))
    return o ~= nil and o:read_qword(0x20) == C.head
end)
-- Thrown weapons read the camera directly: lend them the one of player 1.
local THROW_CAMERA = 0xF0                       -- ThrowingGrenadeGenerator.CameraController
sdk.hook(sdk.find_type_definition("chainsaw.ThrowingGrenadeGenerator"):get_method("calcStartVec"), function(args)
    local g = sdk.to_managed_object(args[3])          -- the first argument is where the result goes
    if not g or g:read_qword(THROW_CAMERA) ~= 0 then return end
    local s = single("chainsaw.CameraSystem")
    local c = s and s:call("get_MainCameraController")
    if c then g:write_qword(THROW_CAMERA, addr(c:add_ref_permanent())) end
end, nil)

local function sight(d)                         -- a point on the line of sight of camera 2, d metres past player 2
    local k = C.back + d
    return C.eye.x + C.fwd.x * k, C.eye.y + C.fwd.y * k, C.eye.z + C.fwd.z * k
end
-- Where a shot starts and where it goes. The game takes both from the camera while the reticle is on screen.
local SHOT_HEAD, BY_VIEW, BY_SCOPE = 0x28, 0, 3 -- BehaviorTreeAction_MFSM_GenerateShell.HeadUpdater, GenerateFollowTarget.Camera and ScopeCamera
sdk.hook(sdk.find_type_definition("chainsaw.BehaviorTreeAction_MFSM_GenerateShell"):get_method("trySetupTransform(chainsaw.BehaviorTreeAction_MFSM_GenerateShell.GenerateFollowTarget, via.vec3, via.Quaternion)"), function(args)
    if not C.head then return end
    local a = sdk.to_managed_object(args[2])
    if a and a:read_qword(SHOT_HEAD) == C.head1 then C.fired1 = C.n end
    local by = sdk.to_int64(args[3]) & 0xFFFFFFFF
    if not C.aim or not C.eye or by ~= BY_VIEW and by ~= BY_SCOPE then return end
    if not a or a:read_qword(SHOT_HEAD) ~= C.head then return end
    if by == BY_SCOPE and C.lens.through() then          -- it goes to what is in the middle of the glass: the game asks the small camera of its gun
        C.shots, C.fired2, C.lens.shots = C.shots + 1, C.n, C.lens.shots + 1
        return
    end
    local base, at, rot = a:get_address(), sdk.to_int64(args[4]), sdk.to_int64(args[5])
    if at == 0 or rot == 0 then return end
    local x, y, z = sight(0.3)
    a:write_float(at - base, x) a:write_float(at - base + 4, y) a:write_float(at - base + 8, z)
    local p, q = (C.see_yaw or C.yaw) / 2, -(C.see_pitch or C.pitch) / 2        -- shots leave along +Z
    local o = rot - base
    a:write_float(o, cos(p) * sin(q)) a:write_float(o + 4, sin(p) * cos(q)) a:write_float(o + 8, -sin(p) * sin(q)) a:write_float(o + 12, cos(p) * cos(q))
    C.shots, C.fired2 = C.shots + 1, C.n
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
-- The laser of a gun ends at what is under the crosshair: the game looks from the camera of whoever has the gun, and without
-- one it looked at nothing. Player 2 is lent its own for that moment; if it cannot be, it ends where it looks, a way ahead.
local GUN_OWNER, LASER_END = 0x68, 0xF0         -- Arms.OwnerEquipment, Gun.LaserSightTipPosition
sdk.hook(sdk.find_type_definition("chainsaw.Gun"):get_method("castLaserSightTip"), function(args)
    local st = thread.get_hook_storage()
    st.lent = nil
    if not C.gear or not C.eye then return end
    local g = sdk.to_managed_object(args[2])
    if not g or g:read_qword(GUN_OWNER) ~= C.gear then return end
    C.sights, C.laser = C.sights + 1, C.n
    st.lent = C.framing.lend()
    if st.lent then return end
    local x, y, z = sight(25)
    g:write_float(LASER_END, x) g:write_float(LASER_END + 4, y) g:write_float(LASER_END + 8, z)
    return sdk.PreHookResult.SKIP_ORIGINAL
end, function(ret)
    local st = thread.get_hook_storage()
    if st.lent then C.framing.back(st.lent) st.lent = nil end
    return ret
end)

-- The arms follow the height of the camera of the character. Without one the game answered zero, and player 2 held
-- the gun level whatever it looked at. The first result is how much of the range is used, the second the angle.
do
local UNIT_HEAD, LOW63 = 0x60, 0x7FFFFFFFFFFFFFFF    -- WeaponHoldStanceAdjusterUnit.HeadUpdater; the top bit of the results is a mark
local range = { up = 1.4, down = 1.4 }               -- the limits of the camera: the ones of the game for each weapon, or learned from player 1
C.reach = range
sdk.hook(sdk.find_type_definition("chainsaw.WeaponHoldStanceAdjusterUnit"):get_method("getRotateStatusByCamera"), function(args)
    local st = thread.get_hook_storage()
    st.unit = nil
    if not C.head or not C.pitch then return end
    local a = sdk.to_managed_object(args[2])
    local who = a and a:read_qword(UNIT_HEAD) or 0
    if who ~= C.head and (who ~= C.head1 or (range.n or 0) > 200) then return end
    local base = a:get_address()
    local rate, angle = (sdk.to_int64(args[3]) & LOW63) - base, (sdk.to_int64(args[4]) & LOW63) - base
    if who == C.head1 then st.unit, st.rate, st.angle = a, rate, angle return end
    local pitch = C.see_pitch or C.pitch        -- as the camera shows it: the arms go up with the kick too
    a:write_float(rate, min(1, abs(pitch) / (pitch < 0 and range.down or range.up)))
    a:write_float(angle, pitch)
    C.arms_n = (C.arms_n or 0) + 1
    if C.arms_n == 1 then log.info("the arms of player 2 follow its camera") end
    return sdk.PreHookResult.SKIP_ORIGINAL
end, function(ret)
    local st = thread.get_hook_storage()
    if not st.unit then return ret end
    local r, a = st.unit:read_float(st.rate), st.unit:read_float(st.angle)
    if r > 0.05 and r <= 1 and abs(a) > 0.05 and abs(a / r) < 1.6 then
        local k = a < 0 and "down" or "up"
        if not range[k .. "_n"] then range[k .. "_n"] = true log.info(string.format("arms of player 1: angle %.3f is %.2f of the range %s", a, r, k)) end
        range[k], range.n = abs(a / r), (range.n or 0) + 1
    end
    return ret
end)
end

---------------------------------------------------------------- the interface of player 1 follows player 1
-- When the game sets up the panel, the list of shortcuts and the rest of the interface, it looks for its player by the
-- kind of character and keeps the last one that matches. Player 2 is of the same kind and comes later in the list, so
-- the shortcuts on the half of player 1 followed the D-pad of player 2, and the ones of player 1 never showed. The kind
-- of player 2 is hidden during that step.
do
local PHASE, WHO, KIND, SETUP = 0x14, 0x28, 0x38, 1      -- PlayerGuiObserver.Observer: _CurrPhase, _SelfPlayerContext; Context.KindID
local seen, hidden = 0, { n = 0 }                      -- by how many at once
sdk.hook(sdk.find_type_definition("chainsaw.PlayerGuiObserver.Observer"):get_method("onLateUpdate"), function(args)
    local st = thread.get_hook_storage()
    st.c = nil
    C.twin.main = true                          -- the interface of the game is at work
    if not C.p2 then return end
    local o = sdk.to_managed_object(args[2])
    if not o or o:read_dword(PHASE) ~= SETUP then return end
    if hidden.n == 0 then hidden.kind = C.p2:read_dword(KIND) end
    st.o, st.c, hidden.n = o, C.p2, hidden.n + 1
    st.c:write_dword(KIND, 0xFFFFFFFF)
end, function(ret)
    local st = thread.get_hook_storage()
    if not st.c then return ret end
    hidden.n = hidden.n - 1
    if hidden.n == 0 then st.c:write_dword(KIND, hidden.kind) end
    seen = seen + 1
    local who = st.o:read_qword(WHO)
    if seen <= 20 then log.info("the interface of the game follows " .. (who == 0 and "nobody yet" or who == addr(st.c) and "player 2, which is WRONG" or "player 1")) end
    return ret
end)
-- For the report: who changes weapon with the D-pad, and in which case.
local n = 0
sdk.hook(sdk.find_type_definition("chainsaw.PlayerHeadUpdater"):get_method("execSwitchWeaponShortcut"), function(args)
    local st, who = thread.get_hook_storage(), sdk.to_int64(args[2])
    st.h = nil
    if C.head and who == C.head then C.twin.flick = { dir = sdk.to_int64(args[3]) & 0xFF, at = C.n } end
    if not C.head or n >= 60 then return end
    n = n + 1
    st.h, st.dir, st.who = sdk.to_managed_object(args[2]), sdk.to_int64(args[3]) & 0xFF, who == C.head and 2 or who == C.head1 and 1 or 0
end, function(ret)
    local st = thread.get_hook_storage()
    if not st.h then return ret end
    local ok = st.h:call("checkSwitchWeaponShortcut")
    local case = st.h:call("get_InventoryController")
    local other = st.who == 1 and C.p2 or C.p1
    local theirs = other and other:call("get_HeadUpdater")
    theirs = theirs and theirs:call("get_InventoryController")
    log.info(string.format("D-pad of player %d, direction %d: allowed %s, case %s, weapon item %s", st.who, st.dir, tostring(ok), case and addr(case) ~= addr(theirs) and "of its own" or "SHARED",
        tostring(case and case:call("getEquippedItemId(chainsaw.EquipType)", 0))))
    return ret
end)
end

---------------------------------------------------------------- triggers and vibration of the controller of player 2
do
local feel = { mine = {}, asked = {}, shakes = 0 }
C.feel = feel
local GEAR = 0x68                               -- Arms.OwnerEquipment
local function first(go)                        -- the same for player 1
    local a = addr(go)
    if a == 0 or not C.body1 then return false end
    if feel.base ~= C.body1 or C.n - (feel.since or 0) > 600 then feel.base, feel.since, feel.his = C.body1, C.n, {} end
    local r = feel.his[a]
    if r == nil then
        r = a == C.body1
        local t, left = not r and go:call("get_Transform"), 8
        while t and left > 0 and not r do
            t, left = t:call("get_Parent"), left - 1
            r = t ~= nil and addr(t:call("get_GameObject")) == C.body1
        end
        local w = not r and comp(go, "chainsaw.Arms")
        if w and C.gear then r = w:read_qword(GEAR) ~= C.gear and w:read_qword(GEAR) ~= 0 end
        feel.his[a] = r
    end
    return r
end
local function owned(go)                        -- does this object belong to player 2: itself, what hangs from it, or its weapon
    local a = addr(go)
    if a == 0 or not C.body then return false end
    if feel.body ~= C.body or C.n - (feel.at or 0) > 600 then feel.body, feel.at, feel.mine = C.body, C.n, {} end
    local r = feel.mine[a]
    if r == nil then
        r = a == C.body or a == feel.head
        local w = not r and comp(go, "chainsaw.Arms")
        if w then r = C.gear ~= nil and w:read_qword(GEAR) == C.gear end
        local t, left = not r and not w and go:call("get_Transform"), 8
        while t and left > 0 and not r do
            t, left = t:call("get_Parent"), left - 1
            r = t ~= nil and addr(t:call("get_GameObject")) == C.body
        end
        feel.mine[a] = r
    end
    return r
end
-- Triggers: the game works them out for the first player of its list only. The same step, for player 2 and its controller.
local PARAMS, MODE, OPTION = 0x30, 0x28, 0x45   -- PlayerManager.AdaptiveTriggerFeedbackParams, AdaptiveFeedBackControlMode; the option of the game
local PULL = { [0] = 0x78, [1] = 0x80 }         -- share.hid.Device: left and right trigger, value at 0x14
feel.TRIGGER = "setAdaptiveTriggerFeedback(via.hid.AdaptiveTriggerMotor, System.Single, System.Single, System.Single, System.Single)"
function feel.loosen()                          -- as if there was nothing in its hands
    if not feel.stiff or not C.dev then return end
    feel.stiff = nil
    for i = 0, 1 do C.dev:call(feel.TRIGGER, i, 0, 0, 0, 1) end
end
sdk.hook(sdk.find_type_definition("chainsaw.PlayerManager"):get_method("updateAdaptiveFeedBack"), function(args)
    thread.get_hook_storage().pm = args[2]
end, function(ret)
    if not C.p2 or not C.armed or not C.dev or not C.play or C.two.down or not C.set.triggers then return ret end
    try("triggers", function()
        local pm = sdk.to_managed_object(thread.get_hook_storage().pm)
        local opt = single("chainsaw.OptionManager")
        if not pm or pm:read_dword(MODE) ~= 0 or not opt or opt:call("getCurrentOptionValue(chainsaw.option.OptionID)", OPTION) == 0 then return end
        if pm:call("updatePlayerAdaptiveFeedBackParam(chainsaw.PlayerBaseContext)", C.p2) ~= true then return end
        local list = pm:read_qword(PARAMS)
        list = list ~= 0 and sdk.to_managed_object(sdk.to_ptr(list))
        for i = 0, list and min(list:read_dword(0x1C), 2) - 1 or -1 do
            local p = list:read_qword(0x20 + i * 8)
            p = p ~= 0 and sdk.to_managed_object(sdk.to_ptr(p))
            if p then
                local power, rate, from, to = p:read_float(0x10), p:read_float(0x14), p:read_float(0x18), p:read_float(0x1C)
                local v = C.dev:read_qword(PULL[i])
                v = v ~= 0 and sdk.to_managed_object(sdk.to_ptr(v)):read_float(0x14) or 0
                C.dev:call(feel.TRIGGER, i, power, v < from and 0 or rate, from, to)
                feel.stiff = true
                local s = string.format("%d: power %.2f, rate %.2f, from %.2f to %.2f", i, power, rate, from, to)
                if s ~= feel[i] and (feel.told or 0) < 30 then feel[i], feel.told = s, (feel.told or 0) + 1 log.info("trigger of player 2, " .. s) end
            end
        end
    end)
    return ret
end)
-- Vibration and speaker: the game has one controller in mind, the one of player 1. What player 2 causes is kept away from
-- it: the vibration a sound asks for, the one of the recordings it plays and the part of the sound meant for the speaker.
local VIB = sdk.find_type_definition("soundlib.SoundVibrationManager")
local RECENT = 20                               -- frames
feel.by = {}                                    -- for each thread, whose the sound is that is asking for it: the game has several going at once
sdk.hook(VIB:get_method("triggerVibration(System.UInt32, System.UInt32, soundlib.SoundVibrationManager.SideType, System.Single, System.Single)"), function(args)
    feel.all = (feel.all or 0) + 1
    if not C.p2 or not C.pad then return end
    local by = feel.by[sdk.to_int64(args[1])]
    if feel.hush or by or by == nil and feel.alone() then
        feel.shakes = feel.shakes + 1
        return sdk.PreHookResult.SKIP_ORIGINAL
    end
    if (feel.two or -99) >= C.n - RECENT then feel.let = (feel.let or 0) + 1 if feel.let <= 12 then log.info(string.format("vibration left to controller 1 while player 2 fires: of player 1 %s, player 1 fired %s frames ago", tostring(by), tostring(C.fired1 and C.n - C.fired1))) end end
end, nil)
function feel.alone()                           -- only player 2 has just fired or been hurt: the shells, the hits and the sparks are its own
    local n = C.n - RECENT
    return max(feel.two or -99, C.fired2 or -99) >= n and (C.fired1 or -99) < n and (feel.hurt1 or -99) < n
end
local OBJECT, SOUND_ID = 0xB0, 0xB8             -- SoundManager.RequestInfo: SrcGameObj, GameObjId
local EARS, SPEAKER = 0x8F, 4                   -- its _ListenerBitMask; the bit the game clears in objects that must not use the speaker
local function source(p)                        -- the object that makes a sound
    local i = sdk.to_managed_object(p)
    local go = i and i:read_qword(OBJECT) or 0
    return go ~= 0 and sdk.to_managed_object(sdk.to_ptr(go)) or nil, i
end
function feel.tell(what, p)                     -- for the report: which way the vibration of this game comes
    feel.ways = feel.ways or {}
    feel.ways[what] = (feel.ways[what] or 0) + 1
    if feel.ways[what] > 12 then return end
    pcall(function()
        local go = source(p)
        log.info(string.format("vibration %s: %s, of player 2 %s", what, go and tostring(go:call("get_Name")) or "nothing", tostring(go and owned(go))))
    end)
end
sdk.hook(sdk.find_type_definition("soundlib.SoundVibrationBehavior"):get_method("vibrationByTrigger"), function(args)
    local t = sdk.to_int64(args[1])
    thread.get_hook_storage().t, feel.by[t] = t, nil
    if not C.p2 or not C.pad then return end
    feel.tell("asked by a sound", args[3])
    local ok, r = pcall(function()
        local go = source(args[3])
        if not go then return end
        if owned(go) then return true elseif first(go) then return false end
    end)
    if ok then feel.by[t] = r end               -- true: of player 2, false: of player 1, nil: of something else
end, function(ret)
    feel.by[thread.get_hook_storage().t] = nil
    return ret
end)
-- What player 2 does has to be as loud as what player 1 does. The game has one pair of ears, at camera 1, and one body it
-- calls the player's, the first of its list: only the shots of that one get the echo of the place around it and come from
-- all around instead of from a point. So a shot of player 2 passes for one of that body while the game decides about it,
-- its distance to the ears is scaled to the one from its own camera, and nothing in between muffles it.
local BODY, LOUD, WALLS = 0xC8, 0x120, 0x8C     -- RequestInfo: TargetGameObj, AttenuationScalingFactor, _CalcObsOcl and _UpdateObsOcl
local TRIGGER, WIDTH, BOX, SHOT = 0x10, 0x94, 0xD0, 0x150        -- its _TriggerId, _Spatialization and Container; SoundGunContainer._TriggerShot
local TO_BODY = "set_TargetGameObj(via.GameObject)"
local loud = { passed = 0, scaled = 0, most = 1, told = { 0, 0 } }
feel.loud = loud
local function managed(a) return a and a ~= 0 and sdk.to_managed_object(sdk.to_ptr(a)) or nil end
local function apart(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
local function lend(i)                          -- true: from now on it passes for a sound of player 1
    local his = i:read_qword(BODY) == C.body and managed(C.body1)
    if not his then return false end
    i:call(TO_BODY, his)
    loud.passed = loud.passed + 1
    return true
end
local function give_back(i)
    local mine = i:read_qword(BODY) == C.body1 and managed(C.body)
    if mine then i:call(TO_BODY, mine) end
end
local function passes(args)
    if not C.p2 or not C.body or not C.body1 then return end
    local ok, i = pcall(function()
        local go, i = source(args[3])
        return go and owned(go) and lend(i) and hold(i) or nil
    end)
    if ok and i then thread.get_hook_storage().lent = i end
end
local function passed(ret)
    local i = thread.get_hook_storage().lent
    if i then pcall(give_back, i) end
    return ret
end
sdk.hook(sdk.find_type_definition("chainsaw.SoundGunContainer"):get_method("trigger(soundlib.SoundManager.RequestInfo)"), passes, passed)
sdk.hook(sdk.find_type_definition("chainsaw.SoundContainerApp"):get_method("<trigger>g__setPlayerListener|68_0(soundlib.SoundManager.RequestInfo)"), passes, passed)
local LISTENER = sdk.find_type_definition("chainsaw.SoundListenerApp")
function loud.ears()                            -- where the game listens from, and where it would with camera 2
    if loud.at ~= C.n then
        loud.at, loud.one, loud.two = C.n, nil, C.eye
        local o = LISTENER:get_method("getMainListener()"):call(nil)
        loud.one, loud.main = o and o:call("get_CurrentLisPos") or nil, o
        local d = o and C.eye and o:call("get_Offset")
        if d and abs(d.x) + abs(d.y) + abs(d.z) > 0.01 then      -- it may stand a little off its camera, which looks along -Z
            local f = C.fwd
            local w = max(sqrt(f.x * f.x + f.z * f.z), 0.01)
            local rx, rz = -f.z / w, f.x / w
            loud.two = { x = C.eye.x + rx * d.x - rz * f.y * d.y - f.x * d.z, y = C.eye.y + w * d.y - f.y * d.z, z = C.eye.z + rz * d.x + rx * f.y * d.y - f.z * d.z }
        end
    end
    return loud.one, loud.two
end
function loud.level(i, go)                      -- as loud as if the ears were at camera 2
    local one, two = loud.ears()
    local t = one and two and go:call("get_Transform")
    local at = t and t:call("get_Position")
    if not at then return end
    local far, near = apart(one, at), max(apart(two, at), 0.5)
    local k = min(max(far / near, 1), 60)
    local was = i:read_float(LOUD)
    if was == 1 or not (was > 0) then i:write_float(LOUD, k) loud.scaled = loud.scaled + 1 loud.most = max(loud.most, k) end
    i:write_byte(WALLS, 0) i:write_byte(WALLS + 1, 0)
    return far, near, k
end
function loud.tell(who, i, go, mask, far, near, k)       -- for the report: the first shots of each one
    if loud.told[who] >= 6 or not comp(go, "chainsaw.SoundGunContainer") then return end
    local box = managed(i:read_qword(BOX))
    if not box or box:read_dword(SHOT) ~= i:read_dword(TRIGGER) then return end
    loud.told[who] = loud.told[who] + 1
    if not far then
        local one, t = loud.ears(), go:call("get_Transform")
        far = one and apart(one, t:call("get_Position")) or -1
    end
    log.info(string.format("shot of player %d heard: %s, listeners %d, width %d, %.1f m from the ears%s, passed for one of player 1 %d times", who, tostring(go:call("get_Name")), mask, i:read_dword(WIDTH), far,
        k and string.format(", %.1f m from its own camera, scale %.2f", near, k) or string.format(", scale %.2f, walls %d", i:read_float(LOUD), i:read_byte(WALLS)), loud.passed))
end
-- Which controller has a speaker of its own: the engine keeps eight places where sounds come out, one for each listener.
local DRIVER = sdk.find_type_definition("via.simplewwise.Driver")
local THIS_ONE, SLOT_OF_IT, PLACES, WIDE = 0x4EFF50, 0x10F1E4D8, 0xDC0, 0x30      -- setOutputDeviceId and the pointer to the driver, from the start of the game
local MASK, USER, KIND, SET, DEVICE, NUMBER = 0xC, 0x10, 0x14, 0x18, 0x1C, 0x20
local function records()                        -- reads a number of one of them
    local o, f = C.p1, DRIVER:get_method("setOutputDeviceId(System.UInt32, System.UInt64)"):get_function()
    local base = f and sdk.to_int64(f) - THIS_ONE
    if not o or not base then return end
    local me = addr(o)
    local d = o:read_qword(base + SLOT_OF_IT - me)
    if d == 0 then return end
    return function(n, i) return o[i == NUMBER and "read_qword" or "read_dword"](o, d + PLACES + n * WIDE + i - me) end
end
function loud.places()
    local at = records()
    if not at then return end
    for n = 0, 7 do
        log.info(string.format("sounds come out, listener %d: mask %d, user %d, kind %d, set %x, device %x, number %x, active %s", n, at(n, MASK), at(n, USER), at(n, KIND), at(n, SET), at(n, DEVICE), at(n, NUMBER),
            tostring(DRIVER:get_method("getActivateListener(System.UInt32)"):call(nil, n))))
    end
    local p = DRIVER:get_method("get_PlayerPositionForDistanceDecay()"):call(nil)
    local one, two = loud.ears()
    log.info(string.format("sounds fade with the distance to the player %s (%s); ears at %s, for player 2 at %s; users %s and %s", tostring(DRIVER:get_method("get_CalcDistanceDecayAtPlayerPos()"):call(nil)), p and vec(p) or "nil", one and vec(one) or "nil", two and vec(two) or "nil",
        tostring(sdk.find_type_definition("via.UserService"):get_method("getNativeUserId(via.UserIndex)"):call(nil, 0)), tostring(sdk.find_type_definition("via.UserService"):get_method("getNativeUserId(via.UserIndex)"):call(nil, 1))))
end
-- The speaker of controller 2. The game gives one of those places to the controller of player 1, and what has to be heard
-- in it asks for that listener. One that nobody uses is given to the other controller in the same way: from then on the
-- shots of player 2 come out of its own. If the game closes just after asking for it, it is left out the next time.
local PAD, NOBODY = 5, 0xFFFFFFFF               -- the kind of the ones in a controller, and settings that are not there
local AXIS_Y, AXIS_Z = 0x66, 0x67               -- SoundListener._EnableAxisY and _InvertAxisZ
local mouth = { FILE = "re4coop_speaker.json", VERSION = 33, bit = 0, given = 0 }
loud.mouth = mouth
do
    local k = json.load_file(mouth.FILE)
    if k and k.version == mouth.VERSION and k.trying then
        mouth.off, mouth.shut = "the game closed just after asking for it", true
        log.info("@The speaker of controller 2 is left out this time: the game closed just after it was asked for.")
        json.dump_file(mouth.FILE, { version = mouth.VERSION })
    end
end
local function ask(at)                          -- nothing: not yet. A text: it can not be
    local his, mine = C.pad1 and C.pad1:call("get_UserIndex"), C.pad:call("get_UserIndex")
    if not his or not mine then return end
    for n = 0, 7 do if at(n, MASK) ~= 1 << n then return "the engine keeps something else there" end end
    if mine == his or mine == 4 or mine > 15 then return string.format("the controllers are of users %d and %d", his, mine) end
    if at(2, KIND) ~= PAD or at(2, SET) == NOBODY then return "the game does not use the one of controller 1" end
    if at(2, NUMBER) == 0 then return end
    local free
    for n = 7, 3, -1 do                         -- the ones without use have no kind and no settings; the game keeps one of them for each of its users
        if at(n, KIND) == PAD and at(n, USER) == mine and at(n, SET) ~= NOBODY then mouth.n = n return end
        local idle = at(n, SET) == NOBODY or at(n, KIND) == 0 and at(n, SET) == 0
        if idle and at(n, NUMBER) == 0 and not (free and at(free, USER) == mine) then free = n end
    end
    if not free then return "all of them are in use" end
    json.dump_file(mouth.FILE, { version = mouth.VERSION, trying = true })
    mouth.since = C.n
    if not __speaker(free, mine, at(2, SET)) then return "the engine was not asked" end
    mouth.n = free
    log.info(string.format("the speaker of controller 2 is asked for: listener %d, user %d, settings %x", free, mine, at(2, SET)))
end
function mouth.step()                           -- every frame
    if mouth.since and C.n - mouth.since > 600 then mouth.since = nil json.dump_file(mouth.FILE, { version = mouth.VERSION }) end
    if mouth.off or not C.pad or not C.p2 or not C.play or not C.set.speaker then return end
    if C.n % 30 == 0 then
        local at = records()
        if at and not mouth.n then mouth.off = ask(at) end
        if mouth.off then return log.info("controller 2 without its speaker: " .. mouth.off) end
        local on = at and mouth.n and at(mouth.n, NUMBER) ~= 0
        if on and mouth.bit == 0 then log.info(string.format("the speaker of controller 2 is on: listener %d, device %x, number %x", mouth.n, at(mouth.n, DEVICE), at(mouth.n, NUMBER))) end
        if mouth.bit ~= 0 and not on then log.info("the speaker of controller 2 is off") end
        mouth.bit = on and 1 << mouth.n or 0
    end
    local one = mouth.bit ~= 0 and loud.ears()  -- it hears from where the game does: what comes from player 2 is already made as loud
    if one then
        local o = loud.main
        DRIVER:get_method("setListenerPosition(System.UInt32, via.Transform, System.Boolean, System.Boolean, via.vec3)"):call(nil, mouth.n, o:call("get_GameObject"):call("get_Transform"), o:read_byte(AXIS_Y) ~= 0, o:read_byte(AXIS_Z) ~= 0, one)
    end
end
-- The finer ones are not asked for by a sound but by the recording it plays: the engine tells which one started and
-- for which object. A request only gets its numbers later, when it leaves the queue, so those of player 2 are kept a while.
function feel.keep(i, one)
    feel.asked[#feel.asked + 1] = { i = i:add_ref(), n = C.n, one = one }
    if #feel.asked > 256 then table.remove(feel.asked, 1) end
end
sdk.hook(sdk.find_type_definition("soundlib.SoundManager"):get_method("postRequestInfo"), function(args)
    if not C.p2 or not C.pad then return end
    feel.posts = (feel.posts or 0) + 1
    local ok, r, i, go = pcall(function() local go, i = source(args[2]) return go and (owned(go) and 2 or first(go) and 1), i, go end)
    if not ok or not r then return end
    local m = i:read_byte(EARS)
    if r == 1 then
        if loud.told[1] < 6 then try("sound of player 1", loud.tell, 1, i, go, m) end
        feel.keep(i, true)
        return
    end
    if m & SPEAKER ~= 0 then
        local bit = C.set.speaker and mouth.bit or 0
        i:write_byte(EARS, m & ~SPEAKER | bit)
        if bit ~= 0 then mouth.given = mouth.given + 1 else feel.quiet = (feel.quiet or 0) + 1 end
    end
    try("loudness of player 2", function()
        give_back(i)
        local far, near, k = loud.level(i, go)
        if loud.told[2] < 6 then loud.tell(2, i, go, m, far, near, k) end
    end)
    feel.keep(i)
    feel.names = feel.names or {}
    local name = tostring(go:call("get_Name"))
    if not feel.names[name] and (feel.named or 0) < 16 then feel.names[name], feel.named = true, (feel.named or 0) + 1 log.info(string.format("sound of player 2: %s, listeners %d", name, m)) end
end, nil)
sdk.hook(VIB:get_method("onWwiseDurationCallback"), function(args)
    feel.calls = (feel.calls or 0) + 1
    if not C.p2 or not C.pad then return end
    local i = sdk.to_managed_object(args[3])
    local id = i and i:call("get_GameObjId")
    if not id or id == 0 then return end
    for _, q in ipairs(feel.asked) do
        if q.i:read_qword(SOUND_ID) == id then
            if q.one then return end
            feel.fine = (feel.fine or 0) + 1
            return sdk.PreHookResult.SKIP_ORIGINAL
        end
    end
    if feel.alone() then feel.rest = (feel.rest or 0) + 1 return sdk.PreHookResult.SKIP_ORIGINAL end
end, nil)
local STEPS_OF = 0x68                           -- PlayerHapticsController._CurrentPlayerBaseContext: the steps
sdk.hook(sdk.find_type_definition("chainsaw.PlayerHapticsController"):get_method("onJointContactTrigger"), function(args)
    local o = C.p2 and sdk.to_managed_object(args[2])
    if o and o:read_qword(STEPS_OF) == addr(C.p2) then return sdk.PreHookResult.SKIP_ORIGINAL end
end, nil)
function feel.step()
    while feel.asked[1] and C.n - feel.asked[1].n > 600 do table.remove(feel.asked, 1) end
    local c = C.p1
    local hp = c and C.n % 2 == 0 and c:call("get_HitPoint")
    local v = hp and hp:read_dword(0x14)
    if v then if feel.life1 and v < feel.life1 then feel.hurt1 = C.n end feel.life1 = v end
    if loud.told[2] > 0 and not loud.listed then loud.listed = true try("where sounds come out", loud.places) end
    try("speaker of controller 2", mouth.step)
end
-- What player 2 has to feel is given to its controller directly: its shots and its wounds.
local VIBRATION = 3                             -- the option of the game
local function push(k)                          -- both motors, 0 to 1
    feel.power = k
    C.pad:call("setMotorPower(via.hid.GamePadMotor, System.Single)", 0, k)
    C.pad:call("setMotorPower(via.hid.GamePadMotor, System.Single)", 1, k)
end
function feel.buzz()                            -- every frame
    if not C.pad then feel.power, feel.shots, feel.life = nil, nil, nil return end
    local hp = C.p2 and C.two.hp
    local life = hp and hp:read_dword(0x14)
    if C.n % 60 == 0 or feel.wanted == nil then
        local om = single("chainsaw.OptionManager")
        feel.wanted = C.set.vibration and om ~= nil and om:call("getCurrentOptionValue(chainsaw.option.OptionID)", VIBRATION) ~= 0
    end
    local function ask(k, frames, why)
        feel.two = C.n
        if not feel.want or k >= feel.want then feel.want, feel.till = k, C.n + frames end
        feel.own = (feel.own or 0) + 1
        feel.whys = feel.whys or {}
        feel.whys[why] = (feel.whys[why] or 0) + 1
        if feel.whys[why] <= 5 then log.info("vibration given to player 2: " .. why) end
    end
    if life and feel.life and life < feel.life then ask(0.9, 14, "a wound") end
    if feel.shots and C.shots > feel.shots then ask(0.5, 5, "a shot") end
    feel.life, feel.shots = life, C.shots
    if feel.want and (C.n >= feel.till or not feel.wanted or not C.play or C.menu or not C.p2) then feel.want = nil end
    local k = feel.want or 0
    if k ~= (feel.power or 0) then push(k) end
end
-- The light of a controller tells how its player is. A component of the game does it, for controller 1 only: it is asked
-- for the colour that goes with the health of player 2, and controller 2 gets it. When the light of player 1 means
-- something else, because of the companion or because nobody is playing, both have the same.
;(function()
local glow = { BAR = 0x4E4, SETTINGS = 0x50, NOBODY = 0x20, TAKEN = 0x58, HURT = 0x5C, DANGER = 0x48, told = 0 }
feel.glow = glow                                -- PSGamePadDevice: its colour; LightbarController: settings, colour of the menus, times of the two blinks; PlayerCommonParamUserData._DangerThresholdHitPoint
local COLOR = sdk.find_type_definition("via.Color")
function glow.rate(c)                           -- as the game works it out: 0.6 to 0.9, and from 0.3 down to 0 in danger
    local h, state = c:call("get_HitPoint"), c:call("get_HitPointVital") or 0
    local life, full = h:read_dword(0x14), h:read_dword(0x10)
    local head = c:call("get_HeadUpdater")
    local p = head and head:call("get_CharacterParameter")
    p = p and p:call("get_PlayerCommonParamUserData")
    local d = p and p:read_dword(glow.DANGER) or 0
    if state == 3 then return life / max(full, 1) end
    if state == 2 or state == 4 or life <= d then return min(0.3, life * 0.3 / max(d, 1)) end
    return 0.6 + max(0, min(0.3, (life - d) * 0.3 / max(full - d, 1)))
end
local function sony(pad)                        -- others have no light
    if pad ~= glow.pad then glow.pad, glow.fits = pad, pad:get_type_definition():is_a("via.hid.PSGamePadDevice") end
    return glow.fits
end
function glow.off(why)                          -- the one the console gives it
    if not glow.color then return end
    glow.color = nil
    if C.pad and sony(C.pad) then C.pad:call("resetLightBarColor") end
    log.info("light of controller 2: left to the console, " .. why)
end
function glow.step(ctl)                         -- right after controller 1 got its own
    if not C.p2 then return glow.off("there is no player 2") end
    if not C.pad or C.n % 3 ~= 0 or not sony(C.pad) then return end
    local set = managed(ctl:read_qword(glow.SETTINGS))
    if not set then return end
    local his = C.pad1 and C.pad1:get_type_definition():is_a("via.hid.PSGamePadDevice") and C.pad1:read_dword(glow.BAR)
    local color, rate = his, nil
    local blinks = ctl:read_float(glow.TAKEN) >= 0 or ctl:read_float(glow.HURT) >= 0
    if not his or not blinks and (C.play or his ~= set:read_dword(glow.NOBODY)) then
        rate = C.two.down and 0 or glow.rate(C.p2)
        if rate ~= glow.last or not glow.mine then
            local v = ctl:call("determineCurrentColor_PlayerHP(System.Single)", rate)
            glow.last, glow.mine = rate, type(v) == "number" and v or v:read_dword(0)
        end
        color = glow.mine
    end
    if color == glow.color and C.n - (glow.at or 0) < 60 then return end
    if color ~= glow.color and glow.told < 12 then
        glow.told = glow.told + 1
        log.info(string.format("light of controller 2: %06x (blue, green, red), %s; the one of controller 1: %06x", color & 0xFFFFFF, rate and string.format("health %.2f", rate) or "as the one of player 1", (his or 0) & 0xFFFFFF))
    end
    glow.color, glow.at = color, C.n
    glow.v = glow.v or ValueType.new(COLOR)
    glow.v:write_dword(0, color)
    C.pad:call("set_LightBarColor(via.Color)", glow.v)
end
sdk.hook(sdk.find_type_definition("chainsaw.LightbarController"):get_method("lateUpdate"), function(args)
    thread.get_hook_storage().ctl = args[2]
end, function(ret)
    try("light of controller 2", glow.step, sdk.to_managed_object(thread.get_hook_storage().ctl))
    return ret
end)
end)()
function feel.report() return string.format("vibrations given %d; kept from controller 1: %d and %d + %d recordings, speaker %d times; in its own speaker %d; the game: %d vibrations, %d recordings, %d sounds; as loud as player 1: %d scaled, up to %.1f, %d passed", feel.own or 0, feel.shakes, feel.fine or 0, feel.rest or 0, feel.quiet or 0, mouth.given, feel.all or 0, feel.calls or 0, feel.posts or 0, loud.scaled, loud.most, loud.passed) end
end

---------------------------------------------------------------- what the script itself reads from the second controller
local cam = {}
local prev = 0
local CROSS = 32                                 -- via.hid.GamePadButton.RDown
local function dead(v) return abs(v) < 0.18 and 0 or v end
local function control()
    if not C.pad then C.m, C.aim = 0, nil return end
    local b, l, r = C.pad:call("get_Button") or 0, C.pad:call("get_AxisL"), C.pad:call("get_AxisR")
    local hands = C.hands
    if hands.held then prev, hands.held = hands.held, nil end         -- it is another controller since this frame
    local down = b & ~prev
    prev = b
    if b & PAD.TOUCH ~= 0 and down & PAD.OPTIONS ~= 0 then try("join or leave", C.toggle) hands.used = C.n return end
    if down & PAD.OPTIONS ~= 0 and C.p2 and C.play and not C.menu and not C.bag.on and not C.board.holds(1) and not C.board.holds(2) then C.halt = { n = C.n } log.info("player 2 asks for the pause") end
    if b & 0x1FFFF ~= 0 or dead(l.x) ~= 0 or dead(l.y) ~= 0 or dead(r.x) ~= 0 or dead(r.y) ~= 0 then hands.used = C.n end      -- somebody has it
    local use = C.use_bit or CROSS
    if not C.p2 and down & 0xFFFF ~= 0 and not C.wanted and C.play and not C.menu and os.clock() - (C.told or -99) > 45 then     -- somebody has picked it up
        C.told = os.clock()
        C.board.say({ news = true, en = "Player 2: hold the touchpad and press Options to join", es = "Jugador 2: mantené el panel táctil y apretá Options para entrar" }, 6)
    end
    if down & use ~= 0 then C.press, C.press_t = C.n, os.clock() end
    C.using = b & use ~= 0
    if b ~= 0 and b ~= C.b_seen and (C.nb or 0) < 40 then C.b_seen, C.nb = b, (C.nb or 0) + 1 log.info("player 2 button: " .. b) end
    local dt = min(0.05, max(0.005, os.clock() - (C.t or os.clock())))
    C.t = os.clock()
    C.x, C.y = dead(l.x), dead(l.y)
    C.m = min(1, sqrt(C.x * C.x + C.y * C.y))
    C.aim = b & PAD.L2 ~= 0
    local held = C.board.holds(2)               -- the menu of the co-op is for its buttons too
    local stick = not C.bag.on and not held and (dead(r.x) ~= 0 or dead(r.y) ~= 0)
    local own = try("turn of camera 2", C.spin.step, dt, stick)         -- a turn that it makes by itself: the stick waits
    if C.yaw and not C.bag.on and not held and not own then             -- with its case open the stick is for what is being examined, or for nothing
        local k = C.aim and 1.3 * C.set.aim / 100 * (try("scope of player 2", C.lens.slow) or 1) or 2.6 * C.set.camera / 100
        C.yaw = (C.yaw - dead(r.x) * k * dt) % (2 * pi)
        C.pitch = max(C.low, min(C.high, C.pitch + dead(r.y) * k * (C.set.invert and -0.7 or 0.7) * dt))
    end
    if not own then try("aim assist", C.assist.step, dt, stick) end
    C.turning = stick
    if C.two.down or held then C.x, C.y, C.m, C.aim, C.using, C.press, C.pull, C.cure = 0, 0, 0, false, false, nil, nil, nil return end
    if C.bag.mute then                          -- its case is open: the buttons are for it
        local x, y = C.x, C.y
        C.x, C.y, C.m, C.aim, C.using, C.press, C.pull, C.cure = 0, 0, 0, false, false, nil, nil, nil
        try("inventory of player 2", C.bag.input, b, down, x, y, dead(r.x), dead(r.y))
        return
    end
    if b & PAD.TRIANGLE ~= 0 and C.p2 and C.armed and C.play and not C.menu then       -- half a second, so that it is never by accident
        C.cure = C.cure or os.clock()
        if C.cure > 0 and os.clock() - C.cure > 0.5 then C.cure = -1 try("healing", C.heal) end
    else
        if (C.cure or 0) > 0 and os.clock() - C.cure < 0.35 then try("inventory of player 2", C.bag.open) end      -- a short press, as for player 1
        C.cure = nil
    end
    if C.p2 and C.aim and down & PAD.R2 ~= 0 then C.pull = C.n + 6 end
    if C.pull and C.n >= C.pull then C.pull = nil if C.p2 then try("trigger", trigger) end end
end

---------------------------------------------------------------- second camera
local PLAIN = { ["System.Single"] = true, ["System.Boolean"] = true, ["System.Int32"] = true, ["System.UInt32"] = true, ["System.Byte"] = true, ["System.UInt16"] = true, ["System.Int16"] = true,
    ["via.vec2"] = true, ["via.vec3"] = true, ["via.vec4"] = true, ["via.Color"] = true }
local function plain(t)
    local n = t:get_full_name()
    if PLAIN[n] then return true end
    if n:find("ResourceHolder$") and not n:find("RenderTarget") then return true end
    local p = t:get_parent_type()
    return p ~= nil and p:get_full_name() == "System.Enum"
end
local TEMPORAL = { setTemporalAA = true, setTemporalAAAlgorithm = true, setNeighborhoodClamp = true }      -- each camera keeps its own history
local LISTS = {}
local function settings(td)                     -- get_X and set_X pairs of a type and its parents, looked up once
    local key = td:get_full_name()
    if LISTS[key] then return LISTS[key] end
    local out = {}
    while td and td:get_full_name() ~= "via.Component" and td:get_full_name() ~= "System.Object" do
        local get = {}
        for _, m in ipairs(td:get_methods()) do
            local n = m:get_name()
            if n:find("^get_?%u") and m:get_num_params() == 0 then get[n:sub(4)] = m end
        end
        for _, m in ipairs(td:get_methods()) do
            local n = m:get_name()             -- some, like the automatic exposure, are written without the underscore
            local g = n:find("^set_?%u") and not TEMPORAL[n] and m:get_num_params() == 1 and get[n:sub(4)]
            local t = g and m:get_param_types()[1]
            if t and plain(t) then
                local tn = t:get_full_name()
                out[#out + 1] = { g, m, tn:find("ResourceHolder$") and "resource" or tn:find("^via%.vec") and "vec" or tn == "via.Color" and "color" or true, (n:gsub("^set_?", "")) }
            end
        end
        td = td:get_parent_type()
    end
    LISTS[key] = out
    return out
end
C.settings = settings
local function copy(from, to)                   -- copies the plain settings between two objects of the same type
    local k, bad = 0, 0
    for _, a in ipairs(settings(from:get_type_definition())) do
        local ok = pcall(function()
            local v = a[1]:call(from)
            if v ~= nil then a[2]:call(to, v) k = k + 1 end
        end)
        if not ok then bad = bad + 1 end
    end
    return k, bad
end
local function path(r) return r and tostring(r:call("get_ResourcePath")) or "" end
local function linear(a, b, tell)               -- the steps of the color correction; they change while the game blends two looks
    local n = a:call("get_LinearParamsCount")
    if tell then log.info("linear color steps: " .. tostring(n)) end
    if not n or n <= 0 or n > 8 then return end
    if b:call("get_LinearParamsCount") ~= n then b:call("set_LinearParamsCount", n) end
    for i = 0, n - 1 do
        local v = a:call("getLinearParamsAt(System.UInt32)", i)
        if v then b:call("setLinearParamsAt(System.UInt32, via.render.ColorCorrectLinearParams)", i, v) end
    end
end
local function apart(v, w)                      -- two vectors that are not the same
    for _, k in ipairs({ "x", "y", "z", "w" }) do
        local ok, p, q = pcall(function() return v[k], w[k] end)
        if ok and p ~= nil and q ~= nil and p ~= q then return true end
    end
end
local function follow(from, to)                 -- the game changes exposure and color from place to place: pass on what changed
    if from:get_type_definition():get_full_name() == "via.render.LDRColorCorrect" then linear(from, to) end
    for _, a in ipairs(settings(from:get_type_definition())) do
        if a[3] ~= "color" then
            local v, w = a[1]:call(from), a[1]:call(to)
            local new = v ~= w
            if a[3] == "resource" then new = v ~= nil and path(v) ~= path(w) elseif a[3] == "vec" then new = v ~= nil and w ~= nil and apart(v, w) end
            if v ~= nil and new then
                a[2]:call(to, v)
                C.follows = (C.follows or 0) + 1
                if C.follows <= 40 then log.info("camera 2 follows " .. a[4] .. ": " .. (a[3] == "resource" and path(v) or tostring(v))) end
            end
        end
    end
end
local function color(from, to)                  -- the color grading hangs from LDRPostProcess as an object of its own
    local a, b = from:call("get_ColorCorrect"), to:call("get_ColorCorrect")
    if not a or not b or a:read_qword(0x18) == 0 or b:read_qword(0x18) == 0 then log.info("no color correction to copy") return end    -- 0x18: the block that holds the values
    log.info(string.format("camera 2: color correction, %d settings, %d failed", copy(a, b)))
    log.info(string.format("color: on %s, tables %s | %s | %s, blend %s, %s", tostring(a:call("get_Enabled")), path(a:call("get_ColorCube0")), path(a:call("get_ColorCube1")), path(a:call("get_ColorCube2")),
        tostring(a:call("get_ColorCubeBlendRate")), tostring(a:call("get_BlendRate"))))
    try("linear color", linear, a, b, true)
    return a:add_ref(), b:add_ref()
end
-- Ray tracing does not support two cameras: each component updates the same character skins from its own
-- thread and the game crashes. Lens flares are left out as a precaution. The fog that hangs in the air is worked out
-- for each camera: if the game closes by itself soon after giving it to camera 2, it is left out the next time.
local SKIP = { ExperimentalRayTrace = true, RayTraceLensFlare = true, FakeLensflare = true,
    RenderOutput = true, CaptureToTexture = true, CapturePlane = true, RenderTargetHandles = true, StereoCelestialSphereView = true }
local fog = { FILE = "re4coop_fog.json", VERSION = 25 }
C.fog = fog
do
    local k = json.load_file(fog.FILE)
    if k and k.version == fog.VERSION and k.trying then
        SKIP.VolumetricFogControl = true
        log.info("@The fog of player 2 is left out this time: the game closed just after it was added.")
        json.dump_file(fog.FILE, { version = fog.VERSION })
    end
end
function fog.added(a, b)
    fog.a, fog.b = a, b
    if not fog.sure then fog.at = C.n json.dump_file(fog.FILE, { version = fog.VERSION, trying = true }) end
end
function fog.step()
    if not fog.at or C.n - fog.at < 600 then return end
    fog.at, fog.sure = nil, true
    json.dump_file(fog.FILE, { version = fog.VERSION })
    log.info("fog of player 2: ten seconds without trouble")
end
function fog.report()
    if not cam.on or not fog.b or fog.b:call("get_Valid") ~= true then return log.info("fog in the air: player 2 has none") end
    log.info(string.format("fog in the air, camera 1/camera 2: on %s/%s, running %s/%s, clouds %s/%s", tostring(fog.a:call("get_Enabled")), tostring(fog.b:call("get_Enabled")), tostring(fog.a:call("get_Running")),
        tostring(fog.b:call("get_Running")), tostring(fog.a:call("get_VolumetricFogCount")), tostring(fog.b:call("get_VolumetricFogCount"))))
end
local function rect(l, t, r, b)
    local v = ValueType.new(sdk.find_type_definition("via.Rect"))
    v:set_field("l", l + 0.0) v:set_field("t", t + 0.0) v:set_field("r", r + 0.0) v:set_field("b", b + 0.0)
    return v
end
local function main_camera()
    local v = native("get_MainView")
    local c = v and v:call("get_PrimaryCamera")
    local go = c and c:call("get_GameObject")
    if cam.go and (not go or addr(go) == addr(cam.go)) then      -- never take camera 2 for the main one
        if cam.mgo and cam.mgo:call("get_Valid") == true then return cam.mgo, cam.mcam, cam.mro end
        return nil
    end
    if not go then return nil end
    return go, c, comp(go, "via.render.RenderOutput")
end
local function numbers(tag, c, ro)
    try("numbers of " .. tag, function()
        local t = c:call("get_GameObject"):call("get_Transform")
        local q, r = t:call("get_Rotation"), ro:call("get_Region")
        log.info(string.format("%s: at %s, rotation %.3f %.3f %.3f %.3f, fov %s, near %s, far %s, aspect %s, type %s/%s", tag, vec(t:call("get_Position")), q.x, q.y, q.z, q.w, tostring(c:call("get_FOV")),
            tostring(c:call("get_NearClipPlane")), tostring(c:call("get_FarClipPlane")), tostring(c:call("get_AspectRatio")), tostring(c:call("get_CameraType")), tostring(c:call("get_ProjectionType"))))
        log.info(string.format("%s: output %s, region %.2f %.2f %.2f %.2f, quality %s, scale %s, interleave %s, own layer %s, clipping %s, manual aspect %s, cutscene %s", tag, tostring(ro:call("get_RenderOutputID")),
            r:get_field("l"), r:get_field("t"), r:get_field("r"), r:get_field("b"), tostring(ro:call("get_ImageQuality")), tostring(ro:call("get_HorizontalScreenScale")), tostring(ro:call("get_Interleave")),
            tostring(ro:call("get_UseCustomSceneLayer")), tostring(ro:call("get_ClipingEnable")), tostring(ro:call("get_ManualAspectUse")), tostring(ro:call("get_Cutscene"))))
    end)
end
local function build(mgo, mcam)
    local go = sdk.find_type_definition("via.GameObject"):get_method("create(System.String, via.Folder)"):call(nil, "re4coop_camera2", mgo:call("get_Folder"))
    cam.go = go:add_ref()
    cam.tr = go:call("get_Transform"):add_ref()
    local c = go:call("createComponent(System.Type)", sdk.typeof("via.Camera"))
    cam.c = c:add_ref()
    log.info(string.format("camera 2: %d settings, %d failed", copy(mcam, c)))
    local ro = go:call("createComponent(System.Type)", sdk.typeof("via.render.RenderOutput"))
    cam.ro = ro:add_ref()
    ro:call("set_RenderOutputID", 2)            -- output 1 is the main camera for the game: it has to stay with player 1
    ro:call("set_Region", rect(0.5, 0, 1, 1))
    cam.same, cam.blur, cam.dof = {}, {}, nil
    local all, names = mgo:call("get_Components"), {}
    for _, x in ipairs(all and all:get_elements() or {}) do
        local n = x:get_type_definition():get_full_name()
        names[#names + 1] = n
        local s = n:match("^via%.render%.(%w+)$")
        if s and not SKIP[s] then
            try("camera 2, " .. s, function()
                local y = go:call("createComponent(System.Type)", sdk.typeof(n))
                if y then log.info(string.format("camera 2: %s, %d settings, %d failed", s, copy(x, y))) end
                if y and (s == "DepthOfField" or s == "MotionBlur") then cam.blur[#cam.blur + 1] = y:add_ref() end
                if y and s == "DepthOfField" then cam.dof = { x:add_ref(), y:add_ref() } end
                if y and s ~= "DepthOfField" and s ~= "MotionBlur" then cam.same[#cam.same + 1] = { x:add_ref(), y:add_ref() } end
                if y and s == "VolumetricFogControl" then fog.added(cam.same[#cam.same][1], cam.same[#cam.same][2]) end
                if y and s == "ToneMapping" then cam.tone = { x:add_ref(), y:add_ref() } end
                if y and s == "LDRPostProcess" then
                    local a, b = color(x, y)
                    if a then cam.same[#cam.same + 1] = { a, b } end
                end
            end)
        end
    end
    if not C.listed then C.listed = true log.info("camera 1 has: " .. table.concat(names, ", ")) end
    local pv = native("get_MainView"):call("get_PrimaryCamera")
    log.info("main camera after creating camera 2: " .. tostring(pv and pv:call("get_GameObject"):call("get_Name")))
end
-- Some options of the game do not go with two cameras. They are turned off before there is a camera 2, and player 1 gets
-- them back as they were when player 2 leaves.
local rays = { id = RAYTRACE, name = "ray tracing", t = 0, n = 0, sorry = { en = "Turn ray tracing off in the options of the game: the screen can not be split with it", es = "Apaguen el trazado de rayos en las opciones del juego: con él no se puede dividir la pantalla" } }
local function option_off(w)                    -- true once it is off and some frames have passed
    local om = single("chainsaw.OptionManager")
    if not om then return false end
    local v = om:call("getCurrentOptionValue(chainsaw.option.OptionID)", w.id)
    if w.v ~= v then w.v = v log.info(w.name .. " option: " .. tostring(v)) end
    if v ~= 0 and C.n - w.t > 60 then
        w.was = w.was or v
        if w.n < 4 then
            w.t, w.n = C.n, w.n + 1
            local how = w.n <= 2 and "requestSetCurrentOptionValue" or "setCurrentOptionValue"
            log.info("turning " .. w.name .. " off, " .. how)
            om:call(how .. "(chainsaw.option.OptionID, System.Int32)", w.id, 0)
        elseif not w.told then
            w.told = true
            log.info(w.name .. " does not go off")
            C.board.say(w.sorry, 12)
        end
    end
    if v ~= 0 or w.n > 0 and C.n - w.t <= 45 then return false end
    w.n = 0                                     -- somebody may turn it on again in the middle
    return true
end
local function option_back(w)                   -- player 2 is not there any more
    local om = w.was and single("chainsaw.OptionManager")
    if not om then return end
    if om:call("getCurrentOptionValue(chainsaw.option.OptionID)", w.id) == 0 then
        log.info(w.name .. " as it was: " .. tostring(w.was))
        om:call("requestSetCurrentOptionValue(chainsaw.option.OptionID, System.Int32)", w.id, w.was)
    end
    w.t, w.n, w.was, w.told, w.v = 0, 0, nil, nil, nil
end
-- On a PS5 Pro, High Frame Rate makes the game draw a small picture that the console makes big (PSSR). The console prepares
-- that once, for a picture of the whole screen. If half of it is handed over it works outside of the picture, and the
-- graphics processor closes the game. The game itself leaves PSSR out whenever it draws with one more camera (the case, the
-- figures, the results) by means of a switch of its own. Here the game is made to decide as if that switch were on, from
-- before there is a camera 2 until a while after it has gone; the switch itself stays as the game has it, so nothing has to
-- be guessed afterwards. This also holds when a case is closed or somebody turns High Frame Rate on in the middle. The
-- option stays on. Only if the game closes all the same, the next time it is turned off as a whole while two play.
;(function()
    local big = { FILE = "re4coop_pssr.json", VERSION = 1, ALGORITHM = 9, t = 0, n = 0,
        fast = { id = 141, name = "High Frame Rate", t = 0, n = 0, sorry = { en = "Turn High Frame Rate off in the options of the game: the screen can not be split with it", es = "Apaguen High Frame Rate en las opciones del juego: con eso no se puede dividir la pantalla" } } }
    C.pssr = big
    local OUT, ELEMENT = 0x20, 0x18             -- GraphicsSettingElementApplierPSSR._Restricted, GraphicsSettingAggregatorPSSR._RefPSSR
    local k = json.load_file(big.FILE)
    if k and k.version == big.VERSION then
        big.sure, big.hard = k.fine == true, k.hard == true or k.trying == true
        if big.hard then log.info((k.trying and "@" or "") .. "High Frame Rate is turned off while two play: the game closed once just after the screen was split with it.") end
        if k.trying then json.dump_file(big.FILE, { version = big.VERSION, hard = true }) end
    end
    function big.working()
        local u = sdk.find_type_definition("via.render.UpscalingInterface")
        if not u or u:get_method("hasInstance"):call(nil) ~= true then return false end
        return u:get_method("getUpscalingAlgorithm"):call(nil) == big.ALGORITHM
    end
    local function decide() big.s:call("set_Restricted(System.Boolean)", big.s:read_byte(OUT) ~= 0) end        -- the same as it was, which makes the game decide again
    function big.off()                          -- true once it is out, and the pictures that were being made with it are over
        if not big.hold then
            local m = single("chainsaw.RenderingUtilityManager")
            big.s = hold(m and m:call("get_SettingPSSR"))
            if not big.s then return true end
            big.hold, big.seen, big.gone, big.n, big.t, big.kept = true, nil, nil, 0, C.n - 61, 0
        end
        if big.working() then
            big.seen, big.gone = big.seen or C.n, nil
            if C.n - big.t > 60 then
                big.t, big.n = C.n, big.n + 1
                if big.n <= 3 then log.info("High Frame Rate is on: leaving PSSR out") decide()
                elseif not big.hard then big.hard = true log.info("PSSR does not go out by itself") end
            end
            if big.n > 3 then option_off(big.fast) end
            return false
        end
        if big.seen and not big.gone then
            big.gone, big.since = C.n, os.clock()
            log.info(string.format("PSSR is out after %d frames", C.n - big.seen))
            if not big.sure and not big.hard then           -- noted well before the picture is cut: afterwards there may be no time
                big.noted = true
                json.dump_file(big.FILE, { version = big.VERSION, trying = true })
            end
        end
        if big.gone and (C.n - big.gone < 45 or big.noted and os.clock() - big.since < 0.7) then return false end
        return not big.hard or option_off(big.fast)
    end
    function big.added() if big.noted then big.at = big.at or C.n end end              -- there is a camera 2, with PSSR just out
    function big.step()
        if not big.at or C.n - big.at < 900 then return end
        big.at, big.noted, big.sure = nil, nil, true
        json.dump_file(big.FILE, { version = big.VERSION, fine = true })
        log.info("High Frame Rate with two players: nine hundred frames without trouble")
    end
    function big.back()                         -- player 2 is not there any more, and its camera neither
        if C.menu or C.n < (C.wait or 0) + 30 then return end
        big.hold = nil
        decide()
        if big.noted and not big.at then big.noted = nil json.dump_file(big.FILE, { version = big.VERSION }) end        -- it did not get that far
        if big.seen then log.info(string.format("PSSR is up to the game again, which wanted it %d times meanwhile", big.kept)) end
        option_back(big.fast)
    end
    local d = sdk.find_type_definition("chainsaw.GraphicsSettingAggregatorPSSR")
    local m = d and d:get_method("doAggregateAndApply")
    if m then
        sdk.hook(m, function(args)
            local st = thread.get_hook_storage()
            st.big = big.hold and cast.at(sdk.to_managed_object(args[2]), ELEMENT)
            if not st.big then return end
            st.was = st.big:read_byte(OUT)
            st.big:write_byte(OUT, 1)
            if st.was == 0 then big.kept = big.kept + 1 end
        end, function(r)
            local st = thread.get_hook_storage()
            if st.big then st.big:write_byte(OUT, st.was) st.big = nil end
            return r
        end)
    end
end)()
local function clear_way()                      -- nothing is on that does not go with two cameras
    local a, b = option_off(rays), C.pssr.off()
    return a and b
end
local function outputs()                        -- for the report: which output each interface uses (31 = both halves)
    local sc = native("get_CurrentScene")
    local all, k, some = sc and sc:call("findComponents(System.Type)", sdk.typeof("via.gui.GUI")), {}, {}
    for _, g in ipairs(all and all:get_elements() or {}) do
        local id, go = g:call("get_RenderOutputID"), g:call("get_GameObject")
        k[id] = (k[id] or 0) + 1
        if id ~= 1 and go and #some < 30 then some[#some + 1] = tostring(go:call("get_Name")) .. "=" .. tostring(id) end
    end
    for id, n in pairs(k) do log.info("interfaces on output " .. tostring(id) .. ": " .. n) end
    log.info("interfaces outside output 1: " .. table.concat(some, " "))
end
---------------------------------------------------------------- shape of the interface
-- The engine fits each interface to the size of its output, not to the part of it that is drawn, so on half a screen
-- everything comes out at half its width. Each interface keeps the scales for every way of fitting in two tables; they
-- are corrected here. The anchors stay where they are, so what hangs from a corner stays in that corner.
local FIT, SAFE, ANCHORS = 0x1E0, 0x280, 0x320  -- via.gui.GUI: scales, scales inside the safe area, anchor points (16 bytes each)
local FITTED = 0x50                             -- the size the tables were filled for
local NODE_ALL, NODE_DIRTY, CHILD, NEXT = 0x4C, 0x4E, 0x118, 0x38       -- via.gui.PlayObject
local VIEW_KIND, IN_WORLD, VIEW_SIZE = 0x1D3, 4, 0x1D8                  -- via.gui.View
local BIG, SMALL = 0.72, 0.5                    -- height kept: comfortable, and what always fits
local hud = { list = {}, order = {}, at = 0, logged = 0, seen = {}, nodes = {}, known = {} }
local function node(o, at)
    local q = o:read_qword(at)
    return q ~= 0 and sdk.to_managed_object(sdk.to_ptr(q)) or nil
end
local function dirty(o, left)                   -- the same walk the engine does after filling the tables
    o:write_byte(NODE_DIRTY, o:read_byte(NODE_DIRTY) | 1)
    local c = o:get_type_definition():is_a("via.gui.Control") and node(o, CHILD)
    while c and left > 0 do
        left = left - 1
        if c:read_byte(NODE_ALL) & 8 ~= 0 then left = dirty(c, left) end
        c = node(c, NEXT)
    end
    return left
end
local function on_screen(g)
    if g:call("get_Valid") ~= true or g:call("get_Ready") ~= true then return end
    local v = g:call("get_View")
    if v and v:read_byte(VIEW_KIND) & IN_WORLD == 0 and v:read_float(VIEW_SIZE) > 1 then return v end
end
local function factor(i, k)                     -- entries 0-2 stretch on purpose; 3-5 fit inside, 6-8 cover, 9 keeps the size in pixels
    if i < 3 then return 1, 1 elseif i < 6 then return 2 * k, k elseif i < 9 then return 2, 1 end
    return 2 * k, k
end
local function measure(h, v)                    -- would the comfortable size push something off the screen?
    local g, w = h.g, v:read_float(VIEW_SIZE)
    local notes, wide, left = {}, false, 120
    local function walk(o, anchor, depth)
        local c = node(o, CHILD)
        while c and left > 0 do
            left = left - 1
            if c:get_type_definition():is_a("via.gui.TransformObject") then
                local a = anchor
                if c:call("get_ResolutionAdjust") == true then
                    local n = c:call("get_ResAdjustAnchor")
                    if not a and n >= 0 and n <= 8 then a = g:read_float(ANCHORS + n * 16) end
                    if #notes < 6 then
                        local p = c:call("get_Position")
                        notes[#notes + 1] = string.format("%s:%d/%d/%d@%.0f,%.0f", tostring(c:call("get_Name")), c:call("get_ResAdjustCondition"), c:call("get_ResAdjustScale"), n, p.x, p.y)
                    end
                elseif depth == 1 and #notes < 6 then
                    local p = c:call("get_Position")
                    notes[#notes + 1] = string.format("%s:none@%.0f,%.0f", tostring(c:call("get_Name")), p.x, p.y)
                end
                if a then
                    local x = c:call("get_GlobalPosition").x
                    local to = a + (x - a) * 2 * BIG
                    if x > 0 and x < w and (to < w * 0.02 and x > w * 0.02 or to > w * 0.98 and x < w * 0.98) then wide = true end
                end
                if depth < 5 and c:get_type_definition():is_a("via.gui.Control") then walk(c, a, depth + 1) end
            end
            c = node(c, NEXT)
        end
    end
    walk(v, nil, 1)
    h.k = wide and SMALL or BIG
    return notes
end
local function given(g, t, i)                   -- what the engine puts in an entry: it never makes one side twice the other, so that is a correction
    local x, y = g:read_float(t + i * 16), g:read_float(t + i * 16 + 4)
    if abs(x - 2 * y) > 0.01 * abs(y) then return x, y, x, y end
    local w, h = g:read_float(t), g:read_float(t + 4)          -- nobody touches the first one: the size of the picture
    local s = i > 5 and i < 9 and max(w, h) or min(w, h)
    return s, s, x, y
end
local function shape(h, on)                     -- corrects the tables of one interface, or gives back what they had
    local g, touched = h.g, false
    local v = on_screen(g)
    if not v and (on or g:call("get_Valid") ~= true) then return end      -- one that is closed gets it back too: it may be opened on the whole screen
    if on and g:read_float(FITTED) <= 0 then return end         -- not filled by the engine yet
    if on and h[3] and g:read_float(FIT + 48) == h[3][3] and g:read_float(FIT + 52) == h[3][4] then return end
    if on and not h.k then
        local go = g:call("get_GameObject")
        local name = go and tostring(go:call("get_Name")) or "?"
        local same = h.mine and hud.known[name]                    -- the one of player 1 was measured already
        local notes = same and { "as the one of player 1" } or measure(h, v)
        h.k = same or h.k
        h.quick = name:find("Icon") ~= nil
        if not h.mine then hud.known[name] = h.k end
        if not hud.seen[name] and hud.logged < 60 then
            hud.seen[name], hud.logged = true, hud.logged + 1
            log.info(string.format("interface %s: output %s, own texture %s, screen %.0f x %.0f, scales %.2f %.2f | %.2f %.2f, size kept %.2f; %s", name, tostring(g:call("get_RenderOutputID")), tostring(g:call("get_RenderTarget") ~= nil),
                v:read_float(VIEW_SIZE), v:read_float(VIEW_SIZE + 4), g:read_float(FIT + 48), g:read_float(FIT + 52), g:read_float(SAFE + 48), g:read_float(SAFE + 52), h.k, table.concat(notes, " ")))
        end
    end
    for t = 0, 1 do
        for i = 3, 9 do
            local base = t == 0 and FIT or SAFE
            local at, n = base + i * 16, t * 10 + i
            local ox, oy, x, y = given(g, base, i)
            local m = h[n]
            local same = m and x == m[3] and y == m[4]              -- still what was written here
            if on and not same then                                 -- never written, or filled again by the engine
                local fx, fy = factor(i, h.k)
                g:write_float(at, ox * fx) g:write_float(at + 4, oy * fy)
                h[n] = { ox, oy, g:read_float(at), g:read_float(at + 4) }
                touched = true
            elseif not on then
                if same then ox, oy = m[1], m[2] end
                if ox ~= x or oy ~= y then g:write_float(at, ox) g:write_float(at + 4, oy) touched = true end
                h[n] = nil
            end
        end
    end
    if touched then
        if v then dirty(v, 400) end
        hud.fixed = (hud.fixed or 0) + 1
    end
end
function hud.fit(g, k)                          -- one made here, meant for the whole screen: it keeps this height, and is corrected on every frame
    local a = addr(g)
    local h = hud.list[a]
    if not h then h = { g = hold(g) } hud.list[a] = h end
    if h.k ~= k then shape(h, false) h.k, h.quick, h.own = k, true, true end
    shape(h, true)
end
function hud.mine(g)                            -- one of player 2 that is on the screen: from its first moment, without waiting for its turn
    local a = addr(g)
    local h = hud.list[a]
    if not h then h = { g = hold(g), own = true } hud.list[a] = h end
    h.mine = true
    shape(h, true)
end
-- Icons placed on top of things in the world do not use the tables. Their panel is scaled around its own position.
local PANEL = 0xB0                              -- GuiBehaviorBase._ControlPanel
local LOOSE = { "chainsaw.FloatIconGuiBehavior", "chainsaw.ReticleGuiBehavior" }
local function loose(on)
    for a, m in pairs(hud.nodes) do
        if m.away then                          -- it was left as the game had it: is it still there?
            if m.g:call("get_Valid") ~= true then hud.nodes[a] = nil goto next end
            m.away = nil
        end
        local s = m.o:call("get_Scale")
        local same = m.x and s.x == m.x and s.y == m.y
        if on and not same then
            m.ox, m.oy, m.oz = s.x, s.y, s.z
            m.o:call("set_Scale", Vector3f.new(s.x * 2 * BIG, s.y * BIG, s.z))
            s = m.o:call("get_Scale")
            m.x, m.y = s.x, s.y
        elseif not on and m.x then
            if same then m.o:call("set_Scale", Vector3f.new(m.ox, m.oy, m.oz)) end
            m.x = nil
        end
        if not on then m.away = true end
        ::next::
    end
end
local function find_loose(scene, i)             -- those of one kind
    local was, t = hud.nodes, LOOSE[i]
    local known, seen = hud.loose or {}, {}
    hud.loose, hud.nodes = hud.loose or {}, {}
    for a, m in pairs(was) do if m.i ~= i then hud.nodes[a] = m end end
    do
        local all = scene:call("findComponents(System.Type)", sdk.typeof(t))
        for _, b in ipairs(all and all:get_elements() or {}) do
            local o = b and b:get_type_definition():get_full_name() == t and node(b, PANEL)
            local a = addr(o)
            local k = known[i] and known[i][a]
            local g = o and (k and k.g or o:call("get_Component"))
            local v = g and on_screen(g)
            if v and k then                     -- how it is made does not change
                seen[a] = k
                hud.nodes[a] = was[a] or k
            elseif v then
                local free, up, p = true, o, o:call("get_Position")
                while up and up:get_type_definition():is_a("via.gui.TransformObject") and free do
                    if up:call("get_ResolutionAdjust") == true then free = false end
                    up = up:call("get_Parent")
                end
                local down = free and node(o, CHILD)
                while down and free do
                    if down:get_type_definition():is_a("via.gui.TransformObject") and down:call("get_ResolutionAdjust") == true then free = false end
                    down = node(down, NEXT)
                end
                -- a reticle whose origin is a corner would leave the centre of the screen
                if free and t:find("Reticle") then
                    local q = o:call("get_GlobalPosition")
                    free = abs(q.x - v:read_float(VIEW_SIZE) / 2) < 40 and abs(q.y - v:read_float(VIEW_SIZE + 4) / 2) < 40
                end
                if not hud.seen[t] then hud.seen[t] = true log.info(string.format("%s: panel %s at %.0f %.0f, scaled %s", t, tostring(o:call("get_Name")), p.x, p.y, tostring(free))) end
                if free then
                    hud.nodes[a] = was[a] or { o = hold(o), g = hold(g), i = i }
                    if not t:find("Reticle") then seen[a] = hud.nodes[a] end
                end
            end
        end
    end
    hud.loose[i] = seen
end
-- To look at all the interfaces of the game takes longer than a frame should. They are asked for once in a while and then
-- sorted out a few at a time; the first time, when nothing is known yet, all at once.
function hud.seek(most)
    local s = hud.search
    if not s then
        local scene = native("get_CurrentScene")
        local all = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.gui.GUI"))
        s = { keep = all and hold(all), all = all and all:get_elements() or {}, i = 0, list = {}, order = {} }
        hud.search, hud.at = s, C.n
        if most < #s.all then return end        -- from the next frame on
    end
    for i = s.i + 1, min(s.i + most, #s.all) do
        local g = s.all[i]
        s.i = i
        if g:call("get_Valid") == true then
            local id = g:call("get_RenderOutputID")
            if id == 1 or (id == 2 or id == C.out2) and not tostring(g:call("get_GameObject"):call("get_Name")):find("^re4coop_ps5") or id == 31 or g:call("get_RenderTarget") ~= nil then
                local a = addr(g)
                local h = hud.list[a]
                if not h then
                    h = { g = hold(g), go = hold(g:call("get_GameObject")) }
                    h.live = h.go:call("get_DrawSelf") == true
                    hud.list[a] = h             -- it may be one of ours, asked for before all of them are sorted out
                end
                s.list[a], s.order[#s.order + 1] = h, h
            end
        end
    end
    if s.i < #s.all then return end
    for a, h in pairs(hud.list) do if h.own and not s.list[a] and h.g:call("get_Valid") == true then s.list[a] = h end end       -- one made here in the meantime
    hud.list, hud.order, hud.i, hud.search = s.list, s.order, 0, nil
end
function hud.forget()                           -- the split is over, and maybe the scene: what is still there is remembered
    local list, order = {}, {}
    for a, h in pairs(hud.list) do if h.g:call("get_Valid") == true then list[a] = h end end
    for _, h in ipairs(hud.order) do if list[addr(h.g)] == h then order[#order + 1] = h end end
    hud.list, hud.order, hud.nodes, hud.loose, hud.search = list, order, {}, nil, nil
end
hud.PART, hud.BUDGET = 25, 0.0015               -- how many are sorted out in a frame; seconds for those that are corrected after a split
local function interfaces()                     -- every frame while the screen is split; a few of them at a time
    if not hud.on then
        hud.on, hud.since, hud.search = true, C.n, nil
        if #hud.order == 0 then hud.seek(1e9) else hud.at = C.n - 45 end    -- after a menu they are the ones that were there before
    end
    local since = C.n - hud.since
    if hud.search or C.n - hud.at >= 60 then try("interfaces found", hud.seek, hud.PART)
    elseif since == 0 and not hud.loose or C.n - hud.at == 40 or C.n - hud.at == 50 then
        local scene = native("get_CurrentScene")
        for i = 1, scene and #LOOSE or 0 do if since == 0 or C.n - hud.at == 30 + i * 10 then try("icons", find_loose, scene, i) end end
    end
    -- Right after a split everything is wrong at once. What was being seen before is corrected in the same frame, and again
    -- in the next ones, because the engine fills the tables more than once; the rest, as fast as it can be done without
    -- being noticed. Later on only a few are checked, plus the icons. To measure one that is new takes longer, and has to
    -- wait until the engine has put it in its place.
    local n, new, young = #hud.order, 8, since < 30
    local function one(h)
        if h.k then return try("interface", shape, h, true) end
        if young and since < 5 or new <= 0 then return end
        new = new - 1
        try("interface", shape, h, true)
    end
    for _, h in ipairs(hud.order) do if h.quick or young and h.live then one(h) end end
    local till = young and os.clock() + hud.BUDGET
    for k = 1, young and n or min(8, n) do
        if till and k % 4 == 0 and os.clock() > till then break end
        hud.i = hud.i % n + 1
        local h = hud.order[hud.i]
        if not (h.quick or young and h.live) then one(h) end
        if not young and (hud.i + C.n) % 4 == 0 and h.go then h.live = h.go:call("get_Valid") == true and h.go:call("get_DrawSelf") == true end
    end
    for _, b in pairs(C.twin.bodies) do if b.phase and b.phase < 5 then try("interface", hud.mine, b.g) end end
    try("icons", loose, true)
end
local function interfaces_back()                -- the whole screen again: everything as the game left it
    if not hud.on then return end
    hud.on, hud.search = false, nil
    for _, h in pairs(hud.list) do try("interface", shape, h, false) end
    try("icons", loose, false)
end
---------------------------------------------------------------- menus
-- The game draws its menus on the output of player 1, so half a screen would squeeze them: while one is open,
-- player 1 gets the whole screen back. Numbers are chainsaw.GuiType.
local MENUS = { 8, 9, 22, 34, 40, 41, 42, 43, 46, 48, 53, 56, 61, 69, 70, 73, 82, 83, 84, 107, 111, 112, 123, 124, 125, 131, 138 }
local menu = { stuck = {} }
local function menu_open()                      -- true, or nil; anything already open when play starts is ignored until it closes
    local gm = single("chainsaw.GuiManager")
    if not gm then return end
    local open
    for _, k in ipairs(MENUS) do
        if gm:call("isOpenGui(chainsaw.GuiType, chainsaw.RenderOutputType)", k, 2) == true and not (C.pane and C.pane.alone(k)) then
            if not menu.known then menu.stuck[k] = true log.info("interface " .. k .. " was already open") end
            if not menu.stuck[k] then open = open or k end
        else menu.stuck[k] = nil end
    end
    menu.known = true
    if open ~= menu.last then menu.last = open log.info(open and "menu open: " .. open or "menus closed") end
    return open ~= nil
end
-- The game works out the field of view from the shape of the picture, which the engine only updates on the next frame.
-- Both are changed together with the region, so that nothing sees the picture of one shape with the view of the other.
local function lens(c, aspect)
    local was, f = c:call("get_AspectRatio"), c:call("get_FOV")
    if not was or was < 0.1 or abs(was - aspect) < 0.01 then return end
    f = math.deg(2 * math.atan(math.tan(math.rad(f) / 2) * aspect / was))
    c:call("set_AspectRatio", aspect)
    c:call("set_FOV", f)
    return f
end
local function whole(on)                        -- full screen for player 1, keeping camera 2 for later
    if cam.whole == on then return end
    if cam.go:call("get_Valid") ~= true or not cam.mro or cam.mgo:call("get_Valid") ~= true then return end
    if not on and not clear_way() then return end       -- the menu may have been the one of the options
    cam.whole = on
    cam.at = C.n
    cam.wide = lens(cam.mcam, on and 16 / 9 or 8 / 9)
    if on then interfaces_back() try("scope of player 2", C.lens.leave) end
    cam.on, C.view = not on, not on and 0.5 or nil
    cam.mro:call("set_Region", rect(0, 0, on and 1 or 0.5, 1))
    cam.mro:call("set_RenderOutputID", on and cam.id0 or 1)
    cam.ro:call("set_Region", on and rect(0, 0, 0, 0) or rect(0.5, 0, 1, 1))
    cam.go:call("set_DrawSelf", not on)
end
local function split(on)
    if on then
        local mgo, mcam, mro = main_camera()
        if not mro then return end
        if cam.go and cam.go:call("get_Valid") ~= true then cam = {} hud.forget() log.info("camera 2 went away with the scene") end
        if cam.whole then return end
        if cam.fail or not cam.go and (C.menu or C.n < (C.wait or 0) or not clear_way()) then return end
        if not cam.go then
            -- the field of view is horizontal: half the width needs a narrower one to keep the same height
            local f, wide = mcam:call("get_FOV"), mcam:call("get_AspectRatio")
            cam.fov = wide > 1.2 and math.deg(2 * math.atan(math.tan(math.rad(f) / 2) / 2)) or f
            cam.usual = cam.fov
            local ok, e = pcall(build, mgo, mcam)
            if ok then C.pssr.added() else
                cam.fail = true
                log.info("ERROR camera 2: " .. tostring(e))
                log.info("@The camera of player 2 could not be made. The details are in /data/re4core/re4coop.txt.")
                if cam.go then cam.go:call("set_DrawSelf", false) end
                return
            end
        end
        if not cam.mro then cam.mgo, cam.mcam, cam.mro, cam.id0 = mgo:add_ref(), mcam:add_ref(), mro:add_ref(), mro:call("get_RenderOutputID") end
        if mro:call("get_RenderOutputID") ~= 1 then mro:call("set_RenderOutputID", 1) end
        if mro:call("get_Region"):get_field("r") > 0.6 then mro:call("set_Region", rect(0, 0, 0.5, 1)) lens(mcam, 8 / 9) end
        cam.c:call("set_NearClipPlane", mcam:call("get_NearClipPlane")) cam.c:call("set_FarClipPlane", mcam:call("get_FarClipPlane"))
        if not cam.on then cam.on = true cam.go:call("set_DrawSelf", true) C.view = 0.5 log.info("screen split") cam.show = C.n + 40 end
        if cam.show and C.n > cam.show then cam.show = nil if not C.outs then C.outs = true try("outputs", outputs) end numbers("camera 1", mcam, mro) numbers("camera 2", cam.c, cam.ro) end
    elseif cam.on or cam.whole then
        cam.on, C.view = false, nil
        interfaces_back()
        try("scope of player 2", C.lens.leave)
        local _, _, mro = main_camera()
        if mro then
            mro:call("set_Region", rect(0, 0, 1, 1))
            if cam.mcam and cam.mcam:call("get_Valid") == true then lens(cam.mcam, 16 / 9) end
            if cam.id0 then mro:call("set_RenderOutputID", cam.id0) end
        end
        if cam.go:call("get_Valid") == true then cam.ro:call("set_Region", rect(0, 0, 0, 0)) cam.go:call("set_DrawSelf", false) end
        log.info("full screen")
        if cam.go:call("get_Valid") == true then sdk.find_type_definition("via.GameObject"):get_method("destroy"):call(nil, cam.go) end
        cam = {}
        hud.forget()
        C.wait = C.n + 30
    end
    if on or C.wanted then return end
    if cam.fail then cam = {} end               -- the next time somebody joins it is tried again
    if rays.was then try("ray tracing", option_back, rays) end
    if C.pssr.hold then try("PSSR", C.pssr.back) end
end
-- The inventory and the map take several frames to appear, and before that the inventory measures the field of view to
-- place the case. Waiting for the menu to be open is too late, so player 1 gets the whole screen when it is asked for.
local function asked(what)
    C.ask = C.n
    if not cam.go or not cam.on then return end
    local f = cam.mcam and cam.mcam:call("get_FOV")
    whole(true)
    C.asks = (C.asks or 0) + 1
    if C.asks <= 10 then log.info(string.format("%s asked for: full screen before it appears, fov %s to %s", what, tostring(f), tostring(cam.wide))) end
end
sdk.hook(sdk.find_type_definition("chainsaw.ItemWindowGuiControlBehavior"):get_method("open(chainsaw.ItemWindowGuiOpenParam)"), function() try("inventory", asked, "inventory") end)
sdk.hook(sdk.find_type_definition("chainsaw.AttacheCaseSetupController"):get_method("open(chainsaw.AttacheCaseSetupController.OpenParam)"), function() try("case", asked, "case") end)
local case = {}
sdk.hook(sdk.find_type_definition("chainsaw.AttacheCaseSetupController"):get_method("update"), function(args)
    case.me = nil
    if not cam.whole or not cam.wide or C.n - cam.at > 8 then return end
    try("case size", function()                 -- a last frame of the old shape may still have narrowed the view
        local c = cam.mcam
        if c:call("get_Valid") ~= true then return end
        case.me = args[2]
        if c:call("get_AspectRatio") < 1.2 then lens(c, 16 / 9) case.fixed = (case.fixed or 0) + 1
        elseif c:call("get_FOV") < cam.wide * 0.75 then c:call("set_FOV", cam.wide) case.fixed = (case.fixed or 0) + 1 end
    end)
end, function(ret)
    if case.me and (case.logs or 0) < 40 then
        try("case size", function()
            local me = sdk.to_managed_object(case.me)
            local f = me and me:call("get_LastPlayerCameraFOV")
            if f and f ~= case.last then case.last, case.logs = f, (case.logs or 0) + 1 log.info(string.format("case measured with fov %.2f, screen %.2f wide, corrected %d times", f, cam.mcam:call("get_AspectRatio"), case.fixed or 0)) end
        end)
    end
    return ret
end)
-- What stops a camera is decided by a filter the game keeps in a static field, and those are not in the type database:
-- its place in memory is taken from that of a known function.
local CLEAR_AT, CAMERA_FILTER = 0x580B50, 0x10F239D8       -- CastRayQuery.clearOptions, CollisionUtil.Filter.TerrainCheckCamera
local ray = { at = CAMERA_FILTER, name = "camera 2" }
function C.fixed(o, at)                         -- what is in that place of the game's own data, reached from any object of it
    local base = sdk.to_int64(sdk.find_type_definition("via.physics.CastRayQuery"):get_method("clearOptions"):get_function()) - CLEAR_AT
    return o:read_qword(base + at - o:get_address())
end
local function filter_at(q, at)
    local f = C.fixed(q, at)
    f = f ~= 0 and sdk.to_managed_object(sdk.to_ptr(f))
    return f and f:get_type_definition():get_full_name() == "via.physics.FilterInfo" and f or nil
end
local function wall(x, y, z, ex, ey, ez, r)     -- how far the first thing on the way is; r: what counts, or else what the game's own camera stops at
    r = r or ray
    if r.off then return end
    if not r.q then
        local q = sdk.create_instance("via.physics.CastRayQuery")
        if not q then r.off = true return end
        local f = filter_at(q, r.at)
        if not f then r.off = true log.info(r.name .. ": no filter for the walls") return end
        r.f, r.q = f:add_ref(), q:add_ref()
        log.info(string.format("%s: walls on layer %s, mask %s", r.name, tostring(f:call("get_Layer")), tostring(f:call("get_MaskBits"))))
        r.q:call("clearOptions")
        r.q:call("enableAllHits")
        r.q:call("enableNearSort")
        r.q:call("set_FilterInfo", r.f)
    end
    r.q:call("setRay(via.vec3, via.vec3)", Vector3f.new(x, y, z), Vector3f.new(ex, ey, ez))
    if not r.r then
        local first = sdk.find_type_definition("via.physics.System"):get_method("castRay(via.physics.CastRayQuery)"):call(nil, r.q)
        if not first then r.off = true return end
        r.r = first:add_ref()
    else
        r.r:call("clear")
        r.cast = r.cast or sdk.find_type_definition("via.physics.System"):get_method("castRay(via.physics.CastRayQuery, via.physics.CastRayResult)")
        r.cast:call(nil, r.q, r.r)
    end
    local near
    for i = 0, min(r.r:call("get_NumContactPoints") or 0, 16) - 1 do
        local c = r.r:call("getContactPoint(System.UInt32)", i)
        local p = c and c:get_field("Position")
        if p then
            local dx, dy, dz = p.x - x, p.y - y, p.z - z
            local d = sqrt(dx * dx + dy * dy + dz * dz)
            if not near or d < near then near = d end
        end
    end
    return near
end
local function person(q, x, z, ex, ez)          -- the same for player 1, taken as a column; nothing if both stand together
    local dx, dz, px, pz, r = ex - x, ez - z, q.x - x, q.z - z, 0.38
    local l = sqrt(dx * dx + dz * dz)
    if l < 0.01 or px * px + pz * pz < r * r then return end
    local along, off = (px * dx + pz * dz) / l, (px * dz - pz * dx) / l
    if along <= 0 or abs(off) >= r then return end
    local at = along - sqrt(r * r - off * off)
    return at < l and at / l or nil             -- as a fraction of the way
end
---------------------------------------------------------------- a place for player 2
-- It used to come in always 90 cm to the right of player 1. With a wall there the game pushed it out to either side of it,
-- and where there was no floor it fell for good. A place is good when there is floor at about the height of player 1, also
-- around it, and nothing between the two; if there is none, the best one is where player 1 stands. Then it is watched.
;(function()
local spot = { n = 0, falls = 0, told = 0, bad = {} }
C.spot = spot
local WALLS, FLOOR = { at = 0x10F239C0, name = "places for player 2" }, { at = 0x10F239C8, name = "floor for player 2" }         -- CollisionUtil.Filter.TerrainAll and TerrainDefault
local WAYS = { { 1, 0, "right" }, { -1, 0, "left" }, { 0.7, -0.7, "right, behind" }, { -0.7, -0.7, "left, behind" }, { 0, -1, "behind" }, { 0.7, 0.7, "right, ahead" }, { -0.7, 0.7, "left, ahead" }, { 0, 1, "ahead" } }
local FAR, WIDE, UP, DOWN = { 0.9, 0.6 }, 0.35, 0.5, 0.7        -- metres: from player 1, half a body, and how much higher or lower its floor may be
spot.FALL, spot.DROP = 6, 1.5                   -- metres in a second and a half that nobody goes down on purpose; the same, just after being placed
local function say(s) spot.told = spot.told + 1 if spot.told <= 60 then log.info(s) end end
local function floor(x, y, z)                   -- the height of the floor there, if it is one player 2 can stand on
    local d = wall(x, y + 1, z, x, y - DOWN, z, FLOOR)
    local h = d and y + 1 - d
    return h and h <= y + UP and h or nil
end
local function good(p, x, z)                    -- a place next to p: the height of its floor, or what is wrong with it
    for _, b in ipairs(spot.bad) do
        if C.n - b.n < 3600 and (b.x - x) * (b.x - x) + (b.z - z) * (b.z - z) < 0.25 and abs(b.y - p.y) < 3 then return nil, "it fell there" end
    end
    local h = floor(x, p.y, z)
    if not h then return nil, "no floor" end
    for i = 0, 3 do
        local a = i * 1.5708 + 0.7854
        if not floor(x + sin(a) * 0.25, p.y, z + cos(a) * 0.25) then return nil, "an edge" end
    end
    local dx, dy, dz = x - p.x, h - p.y, z - p.z
    local l = sqrt(dx * dx + dz * dz)
    local k = (l + WIDE) / l
    for _, up in ipairs({ 0.45, 1, 1.5 }) do
        if wall(p.x, p.y + up, p.z, p.x + dx * k, p.y + up + dy * k, p.z + dz * k, WALLS) then return nil, "a wall" end
    end
    return h
end
local CLOSE = 1.2                               -- metres: the game makes a body vanish when its camera is less than one from it
local function search(p, q)
    local x, z = q * Vector3f.new(1, 0, 0), q * Vector3f.new(0, 0, 1)
    local c = C.framing.main()                  -- camera 1: next to it player 2 would not be seen by player 1, so any other place comes first
    local cx, cz = c and c:read_float(0xF0), c and c:read_float(0xF8)
    local no, spare, how = {}, nil, nil
    for _, far in ipairs(FAR) do
        for _, w in ipairs(WAYS) do
            local ex, ez = p.x + (x.x * w[1] + z.x * w[2]) * far, p.z + (x.z * w[1] + z.z * w[2]) * far
            local h, why = good(p, ex, ez)
            if h then
                local at, text = Vector3f.new(ex, h + 0.05, ez), string.format("%s, %.1f m, its floor %.2f from the one of player 1", w[3], far, h - p.y)
                if not cx or (ex - cx) ^ 2 + (ez - cz) ^ 2 > CLOSE * CLOSE then return at, text, no end
                if not spare then spare, how = at, text .. ", next to camera 1" end
                why = "next to camera 1"
            end
            no[#no + 1] = w[3] .. ": " .. why
        end
    end
    return spare, how, no
end
function spot.find()
    local p, q, now = C.p1:call("get_Position"), C.p1:call("get_Rotation"), C.p1:call("get_IsGround")
    local b = spot.last
    if now == false and b and (b.x - p.x) * (b.x - p.x) + (b.z - p.z) * (b.z - p.z) < 100 and abs(b.y - p.y) < 6 then p = Vector3f.new(b.x, b.y, b.z) end      -- on a ladder, or in the air
    local at, how, no
    if spot.falls < 3 then try("place", function() at, how, no = search(p, q) end) end
    spot.n = spot.n + 1
    say(string.format("place %d for player 2: %s%s", spot.n, how or "where player 1 " .. (now == false and "last stood" or "stands"), no and #no > 0 and "; not good: " .. table.concat(no, "; ", 1, min(7, #no)) or ""))
    return at or Vector3f.new(p.x, p.y + 0.05, p.z)
end
function spot.placed(p)
    spot.x, spot.y, spot.z, spot.at, spot.ys, spot.tell = p.x, p.y, p.z, C.n, {}, C.n + 90
    local b = C.p2:call("get_BodyUpdater")
    local g = b and b:call("get_GroundAdsorber")
    if g then try("fall", g.call, g, "resetVelocity()") end         -- in case it was falling
end
function spot.step()                            -- every 5 frames
    if C.p1:call("get_IsGround") == true then
        local p = C.p1:call("get_Position")
        spot.last = { x = p.x, y = p.y, z = p.z }
    end
    local ys = spot.ys
    if not C.p2 or not ys then return end
    if C.two.down or C.two.held or C.one.held then spot.ys = {} return end
    local q, y1 = C.p2:call("get_Position"), C.p1:call("get_Position").y
    ys[#ys + 1] = { q.y, y1 }
    if #ys > 18 then table.remove(ys, 1) end
    local top, top1 = q.y, y1
    for _, y in ipairs(ys) do top, top1 = max(top, y[1]), max(top1, y[2]) end
    local fresh = C.n - spot.at < 240
    if C.n - spot.at > 1200 then spot.falls = 0 end
    if top - q.y > (fresh and spot.falls < 4 and spot.DROP or spot.FALL) and top1 - y1 < 1 and C.p2:call("get_IsGround") ~= true then
        spot.falls = spot.falls + 1
        say(string.format("player 2 falls, %s: %.2f m down in %.1f s, at %s", fresh and string.format("%.1f s after being placed", (C.n - spot.at) / 60) or "on its own", top - q.y, #ys / 12, vec(q)))
        if fresh then spot.bad[#spot.bad % 12 + 1] = { x = spot.x, y = spot.y, z = spot.z, n = C.n } end
        try("bring", bring)
    elseif spot.tell and C.n >= spot.tell then
        spot.tell = nil
        try("is it seen", function()            -- one that cannot be seen would be noticed only by whoever plays
            local go, list = C.p2:call("get_BodyGameObject"), C.p2:call("get_CostumeMeshList")
            local e, n, seen = list and list:get_field("_entries"), 0, 0
            for i = 0, (e and min(20, e:read_dword(0x1C)) or 0) - 1 do
                local m = cast.at(e, 0x20 + i * 24 + 16)
                if m then
                    n = n + 1
                    if m:call("get_Enabled") == true and m:call("get_GameObject"):call("get_DrawSelf") == true then seen = seen + 1 end
                end
            end
            local h = comp(go, "chainsaw.HideCameraNear")           -- its _IsHide says the opposite: true is to be seen
            say(string.format("player 2 after 1.5 s: at %s, %.2f m from where it was placed, on the floor %s, body drawn %s, %d of %d pieces drawn%s%s", vec(q),
                sqrt((q.x - spot.x) ^ 2 + (q.y - spot.y) ^ 2 + (q.z - spot.z) ^ 2), tostring(C.p2:call("get_IsGround")), tostring(go and go:call("get_DrawSelf")), seen, n,
                h and string.format(", %s to a camera near it, %.1f of it seen", h:call("get_IsHide") == true and "not closed" or "closed", h:call("get_Alpha")) or "", C.lens.inside and ", left out of half 1" or ""))
        end)
    end
end
end)()
---------------------------------------------------------------- the kick of the weapons
-- With every shot the game asks the camera of whoever fired for two things kept with each weapon: a kick, which turns the
-- view up and a little to one side along a curve and leaves in the aim whatever the curve does not undo, and a shake.
-- Player 2 has no such camera, so its view never moved. Camera 2 gets both here: the numbers are the ones the game has for
-- the weapon in hand with its parts and upgrades, and the steps are those of its own camera.
;(function()
local kick = { n = 0, told = {}, watch = {}, mine = {}, heard = 0 }
C.kick, C.low, C.high = kick, -1.0, 0.9                     -- and how far down and up player 2 can look
local SIDE, UP, SECONDS, KEPT = 0x18, 0x20, 0x30, 0x34      -- CameraRecoilParam: two ranges in degrees (start, length), how long it lasts, how long the stick cannot end it
local LEVELS, PARTS, LIST = 0xB8, 0xC0, 0x10                -- Arms: its upgrades and its parts
local LIFE, MOVE, LOOP, FAR = 0x18, 0x20, 0x11, 0x48        -- CameraShakeParam: Life (IsLoop) and Move (UseDistanceAttenuation)
local SHAKES = 0x398                                        -- PlayerBodyUpdater.CameraPositionSetting, with the shakes of its movements at 0x68
local REQUEST = "request(chainsaw.CameraShakeParam, via.vec3, System.Single)"
local APPLY = "apply(via.vec3, via.Quaternion, via.Camera, System.Single, System.Single)"
local KINDS = "(chainsaw.WeaponID, chainsaw.CharacterKindID)"
local APP = sdk.find_type_definition("via.Application")
local function clock(m, rest)
    local v = APP:get_method(m):call(nil)
    return v and v == v and v > 0 and v or rest
end

---- turning
local function turned(yaw, pitch, side, up)     -- the rotation of a camera that looks that way, with the kick around its own axes
    local a, b, c, d = (yaw + pi) / 2, pitch / 2, -side / 2, up / 2
    local ax, ay, az, aw = cos(a) * sin(b), sin(a) * cos(b), -sin(a) * sin(b), cos(a) * cos(b)
    local bx, by, bz, bw = cos(c) * sin(d), sin(c) * cos(d), -sin(c) * sin(d), cos(c) * cos(d)
    return aw * bx + ax * bw + ay * bz - az * by, aw * by + ay * bw + az * bx - ax * bz,
        aw * bz + az * bw + ax * by - ay * bx, aw * bw - ax * bx - ay * by - az * bz
end
function kick.ahead(x, y, z, w) return -2 * (x * z + w * y), 2 * (w * x - y * z), 2 * (x * x + y * y) - 1 end      -- cameras look along their -Z axis
function kick.angles(x, y, z) return math.atan(x, z), math.asin(max(-1, min(1, y))) end
local function value(k, r)
    local v = k.curve:call("evaluate", r)
    return v and v == v and v or 0
end
local function keep(k, c)                       -- where the view is becomes where player 2 aims
    local yaw, pitch = kick.angles(kick.ahead(turned(C.yaw, C.pitch, k.side * c, k.up * c)))
    C.yaw, C.pitch = yaw % (2 * pi), max(C.low, min(C.high, pitch))
end
function kick.view()                            -- every frame: the rotation of camera 2
    local k = kick.now
    if k and C.play and not C.menu then
        local rate = k.time > 0 and min(1, k.t / k.time) or 1
        if k.t >= k.time or rate > k.kept and C.turning then keep(k, value(k, rate)) kick.now, k = nil, nil
        else
            k.t = min(k.time, k.t + min(0.2, clock("get_ElapsedSecond", 1 / 60)))
            k.c = value(k, k.t / k.time)
        end
    end
    if not k then return turned(C.yaw, C.pitch, 0, 0) end
    return turned(C.yaw, C.pitch, k.side * k.c, k.up * k.c)
end

---- asking
local function start(r)
    local old = kick.now
    if old then keep(old, old.c) end            -- another shot before the kick is over: it starts from where the view is
    local curve = r:call("get_Curve")
    if not curve then return end
    local time = r:read_float(SECONDS)
    local k = { curve = curve:add_ref(), time = time, t = 0, c = 0, kept = r:read_float(KEPT) / (time > 0 and time or 1) }
    k.side = math.rad(r:read_float(SIDE) + r:read_float(SIDE + 4) * math.random())
    k.up = math.rad(r:read_float(UP) + r:read_float(UP + 4) * math.random())
    keep(k, value(k, 0))
    kick.now, kick.n = k, kick.n + 1
    return k
end
local function shake(s, at)
    if not kick.shaker then return end
    kick.shaker:call(REQUEST, s, at, 0.0)
    kick.shaking, kick.shakes = C.n, (kick.shakes or 0) + 1
end
local function place(o) return o:call("get_GameObject"):call("get_Transform"):call("get_Position") end
local function told(who, k, id)                 -- for the report: the same weapon has to show the same numbers for both
    kick.told[who] = (kick.told[who] or 0) + 1
    if kick.told[who] <= 12 then
        log.info(string.format("kick of player %d, weapon %s: up %.2f, to the side %.2f, %.2f s, the stick may end it after %.2f of it", who, tostring(id), math.deg(k.up), math.deg(k.side), k.time, k.kept))
    end
    if not kick.watch[who] and kick.told[who] <= 12 then kick.watch[who] = { n = 0, top = 0 } end
end
local function whole(w)                         -- the game looks into both without asking
    local l, p = w:read_qword(LEVELS), node(w, PARTS)
    return l ~= 0 and p ~= nil and p:read_qword(LIST) ~= 0
end
local function fire(g)                          -- a shot of player 2, from its PlayerEquipment
    local id = g:call("get_EquipWeaponID")
    local w = g:call("getWeapon(chainsaw.WeaponID)", id)
    local own = w and whole(w) and single("chainsaw.WeaponCustomManager")
    local all, kind = single("chainsaw.EquipmentManager"), C.p2:call("get_KindID")
    local r = own and own:call("getCameraRecoilParam(chainsaw.Arms)", w) or all:call("getCameraRecoilParam" .. KINDS, id, kind)
    local k = r and start(r)
    if k then told(2, k, id) end
    local s = own and own:call("getCameraShakeParam(chainsaw.Arms)", w) or all:call("getCameraShakeParam" .. KINDS, id, kind)
    if s then shake(s, place(g)) end
    if not kick.first then
        kick.first = true
        log.info(string.format("first shot of player 2: kick %s, shake %s, its own numbers %s, %s", tostring(k ~= nil), tostring(s ~= nil), tostring(own and true or false), kick.heard > 0 and "as the game says it" or "seen by its bullet"))
    end
end
function kick.enter(st, t)                      -- something that only concerns player 1 begins, on this thread: others go on with the rest of the world meanwhile
    t = sdk.to_int64(t)
    st.one, kick.mine[t] = t, (kick.mine[t] or 0) + 1
end
function kick.leave(st)
    local t = st.one
    if t then st.one, kick.mine[t] = nil, kick.mine[t] > 1 and kick.mine[t] - 1 or nil end
end
sdk.hook(sdk.find_type_definition("chainsaw.PlayerEquipment"):get_method("execFire"), function(args)
    local st, who = thread.get_hook_storage(), sdk.to_int64(args[2])
    st.one = nil
    if not C.gear or not C.p2 then return end
    if who ~= C.gear then kick.enter(st, args[1]) return end
    kick.heard = kick.heard + 1
    try("kick", fire, sdk.to_managed_object(args[2]))
end, function(ret)
    kick.leave(thread.get_hook_storage())
    return ret
end)
sdk.hook(sdk.find_type_definition("chainsaw.PlayerCameraController"):get_method("requestRecoil"), function(args)
    thread.get_hook_storage().c = C.p2 and args[2] or nil
end, function(ret)
    local c = thread.get_hook_storage().c
    if c then
        try("kick of player 1", function()
            local r = sdk.to_managed_object(c):call("get_RecoilParam")
            if not r then return end
            local h = C.p1 and C.p1:call("get_HeadUpdater")
            local time = r:read_float(SECONDS)
            told(1, { side = r:read_float(0x10), up = r:read_float(0x14), time = time, kept = r:read_float(KEPT) / (time > 0 and time or 1) }, h and h:call("get_EquipWeaponID"))
        end)
    end
    return ret
end)

---- shaking: what the game does with the camera of player 1, done by a second one of the same kind
function kick.ready()                           -- on the main thread
    if kick.heard == 0 and C.gear and C.p2 and C.fired2 and C.fired2 ~= kick.seen and C.n - C.fired2 >= 3 then      -- should the game not say it, the bullets do
        kick.seen = C.fired2
        try("kick", fire, sdk.to_managed_object(sdk.to_ptr(C.gear)))
    end
    if kick.shaker or kick.failed or not C.p2 then return end
    kick.failed = true
    local o = sdk.create_instance("chainsaw.CameraShakeController"):add_ref()
    o:call(".ctor()")
    if o:call("get_WorkList") then kick.shaker, kick.failed = o, nil end
end
function kick.shake(pos, rot, camera)           -- both change; false if they are not to be used
    local o = kick.shaker
    if not o or not kick.shaking or not C.play or C.menu then return end
    local x, y, z, a, b, c, d = pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, rot.w
    o:call(APPLY, pos, rot, camera, min(10, clock("get_DeltaTime", 1)) / clock("get_BaseFps", 60), 1.0)
    local list = o:call("get_WorkList")
    if C.n - kick.shaking > 2 and (not list or list:read_dword(0x18) == 0) then kick.shaking = nil end
    local far, turn = abs(pos.x - x) + abs(pos.y - y) + abs(pos.z - z), abs(a * rot.x + b * rot.y + c * rot.z + d * rot.w)
    if not (far < 1 and turn > 0.9) then kick.wild = (kick.wild or 0) + 1 return false end
    kick.far, kick.bent = max(kick.far or 0, far), max(kick.bent or 0, 2 * math.acos(min(1, turn)))
end
-- What shakes the world is felt from both cameras, each one at its distance. What only concerns player 1 is not.
sdk.hook(sdk.find_type_definition("chainsaw.CameraShakeController"):get_method("request"), function(args)
    local o = kick.shaker
    if not o or not C.p2 or kick.mine[sdk.to_int64(args[1])] or sdk.to_int64(args[2]) == addr(o) then return end
    try("shake of the world", function()
        local s = sdk.to_managed_object(args[3])
        local life, move = s and node(s, LIFE), s and node(s, MOVE)
        if not life or not move or life:read_byte(LOOP) ~= 0 or move:read_byte(FAR) == 0 then return end
        local p = sdk.to_int64(args[4]) - addr(s)
        kick.world = (kick.world or 0) + 1
        shake(s, Vector3f.new(s:read_float(p), s:read_float(p + 4), s:read_float(p + 8)))
    end)
end, nil)
-- Kicks, falls and other movements of player 2 that shake the view of the one who does them.
sdk.hook(sdk.find_type_definition("chainsaw.PlayerBodyUpdater"):get_method("callbackTracks(chainsaw.CameraShakeTrack)"), function(args)
    local st = thread.get_hook_storage()
    st.one = nil
    if not C.p2 or not kick.shaker then return end
    local u = sdk.to_managed_object(args[2])
    if not u or addr(u:call("get_GameObject")) ~= C.body then kick.enter(st, args[1]) return end
    try("shake of a movement", function()
        local t = sdk.to_managed_object(args[3])
        local own = node(u, SHAKES)
        local data = own and node(own, 0x68)
        local name = t and t:call("get_Enabled") and t:call("get_KeyName")
        local s = data and name and data:call("getCameraShakeParam(System.UInt32)", name:read_dword(0x10))
        if s then kick.moves = (kick.moves or 0) + 1 shake(s, place(u)) end
    end)
end, function(ret)
    kick.leave(thread.get_hook_storage())
    return ret
end)

---- for the report: how much each view really rose
local was = {}
function kick.measure(one, two)                 -- the angle of each camera, once per frame
    for who, now in pairs({ one or false, two or false }) do
        local w = kick.watch[who]
        if w and now then
            w.from = w.from or was[who] or now  -- as it was before the shot
            w.n = w.n + 1
            if now - w.from > w.top then w.top, w.at = now - w.from, w.n end
            if w.n >= 40 then
                kick.watch[who] = nil
                log.info(string.format("view of player %d after a shot: up %.2f at frame %d, %.2f after 40", who, math.deg(w.top), w.at or 0, math.deg(now - w.from)))
            end
        end
        was[who] = now
    end
end
function kick.report() return string.format("shots %d, kicks %d, shakes %d (%d of movements, %d of the world), up to %.1f cm and %.2f degrees, %d left out", kick.heard, kick.n, kick.shakes or 0, kick.moves or 0, kick.world or 0, (kick.far or 0) * 100, math.deg(kick.bent or 0), kick.wild or 0) end
end)()

---------------------------------------------------------------- the camera of the game, for player 2
-- While somebody aims, the game asks the camera of that character three things: how far the thing under the crosshair is,
-- which turns the arms and the gun towards it; how much of its range the view has gone up or down; and where the head has to
-- look. Player 2 has no such camera, on purpose: it would take the view away from player 1. So its gun was held as if
-- everything were touching it, and pointed to one side of the crosshair. Here camera 2 takes the place of that camera for the
-- moment in which the game asks, and never longer.
-- The game also keeps, for each weapon and for what the character is doing, where its camera goes and how much it sees.
-- Camera 2 goes by the same numbers, or by ours if those are missing or make no sense.
;(function()
local framing = { known = {}, told = {}, tried = {}, lines = 0, lent = 0, users = 0, used = {}, units = {}, steady = {}, FILE = "re4coop_camera.json", VERSION = 1 }
C.framing = framing
local CAMERA = 0x190                            -- CharacterContext.CameraController
local SIZE, LIST, STATUS, LENS, WHERE, TURN = 0x1B0, 0x98, 0xD8, 0xE0, 0xF0, 0x100     -- MainCameraController: the cameras it has, how it is now, the one that draws, its place
local OBJECT, HELD, COUNT, FIRST = 0x10, 0x8, 0x1C, 0x20       -- of any component, of any object and of a list
local PARAM, STATE, NEXT_INFO = 0x188, 0x180, 0x28             -- PlayerCameraController: the numbers in use and what for; the ones it is going to
local FOV, LIMITS = 0x18, 0x24                                 -- PlayerCameraParam: field of view and how far down and up, in degrees
local GAZE = 0x3C                               -- via.Camera.LookAtDistance: the head looks at a point that far
local NORMAL, JOG, SPRINT, CROUCH, HOLD, GRENADE, PUMP, VARIED = 0, 2, 3, 4, 6, 16, 21, 33       -- CameraDefine.PlayerCameraState
local DOING, HURT = 0x270, 0x320                -- PlayerBaseContext: State and DamageType
local WAY = 16                                  -- frames from its shoulder to its gun
local EQUIPMENT, WEAPON, TARGET, THINKS = 0x68, 0x74, 0x80, 0xC4       -- WeaponHoldStanceAdjusterUnit
do
    local k = json.load_file(framing.FILE)
    if k and k.version == framing.VERSION and k.trying then
        framing.off = true
        log.info("@The arms of player 2 do not follow its camera this time: the game closed just after trying it.")
        json.dump_file(framing.FILE, { version = framing.VERSION })
    end
end
local function trying(what)                     -- if the game closes by itself soon after something new, it is left out the next time
    if framing.tried[what] then return end
    framing.tried[what], framing.began = true, C.n
    json.dump_file(framing.FILE, { version = framing.VERSION, trying = true })
    log.info("camera 2 like the one of the game: " .. what)
end
local function axes(x, y, z, w)                 -- of a camera: to its right, up and back
    return 1 - 2 * (y * y + z * z), 2 * (x * y + w * z), 2 * (x * z - w * y),
        2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x),
        2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y)
end
local function half(fov) return math.deg(2 * math.atan(math.tan(math.rad(fov) / 2) / 2)) end       -- half of the picture sees half as much, at the same size
framing.half = half
local function main()                           -- the camera of the game, the one that follows player 1 and the list it is in
    local s = single("chainsaw.CameraSystem")
    local c = s and s:call("get_MainCameraController")
    local l = c and node(c, LIST)
    local f = l and l:read_dword(COUNT) > 0 and node(l, FIRST)
    return c, f and f:get_type_definition():get_full_name() == "chainsaw.PlayerCameraController" and f or nil, l
end
framing.main = main

---- parts of a gun
-- When a part is put on a gun or taken off it, the game tells the camera of its owner how that gun shakes, and does not
-- look whether there is one. Player 2 has none of its own: for that moment it gets one with nothing in it, which the game
-- takes for one that is no longer there.
local OWNER = 0x140                             -- PlayerEquipment.Context
local function nothing()
    if framing.nothing then return framing.nothing end
    local c, _, l = main()
    if not c or not l then return end
    local s = sdk.create_managed_string(("."):rep(SIZE)):add_ref()     -- a text that nobody reads: twice as many bytes
    local k = addr(s) + 0x2F & ~0xF
    local o, m = k - addr(s), k - addr(s) + SIZE
    for i = 0, SIZE + 0x40, 8 do s:write_qword(o + i, 0) end
    s:write_qword(o, c:read_qword(0)) s:write_dword(o + HELD, 0x10000)
    for i = 0, 0x18, 8 do s:write_qword(m + i, l:read_qword(i)) end
    s:write_dword(m + HELD, 0x10000) s:write_dword(m + COUNT, 0)
    s:write_qword(o + LIST, k + SIZE)
    framing.nothing, framing.paper = k, s
    return k
end
sdk.hook(sdk.find_type_definition("chainsaw.PlayerEquipment"):get_method("onPartsEquippmentChanged"), function(args)
    local st = thread.get_hook_storage()
    st.bare = nil
    local e = sdk.to_managed_object(args[2])
    local p = e and node(e, OWNER)
    if not p or p:read_qword(CAMERA) ~= 0 then return end
    local k = nothing()
    if not k then                               -- the game has no camera either, so there is nobody to feel it
        if not C.p2 or addr(p) ~= addr(C.p2) then return end
        log.info("a part of a gun of player 2 changed, but the game has no camera to copy: left out")
        return sdk.PreHookResult.SKIP_ORIGINAL
    end
    p:write_qword(CAMERA, k)
    st.bare, framing.parts = p, (framing.parts or 0) + 1
    if framing.parts <= 10 then log.info("a part of a gun changed: its owner has no camera of the game and gets an empty one for that") end
end, function(ret)
    local st = thread.get_hook_storage()
    local p = st.bare
    st.bare = nil
    if p and p:read_qword(CAMERA) == framing.nothing then p:write_qword(CAMERA, 0) end
    return ret
end)

---- lending
function framing.lend()                         -- player 2, if it was given
    local p = C.p2
    if framing.off or not p or not framing.fresh or C.n - framing.fresh > 1 then return end
    if framing.users == 0 then
        if p:read_qword(CAMERA) ~= 0 then return end
        p:write_qword(CAMERA, framing.me)
    end
    framing.users, framing.lent = framing.users + 1, framing.lent + 1
    return p
end
function framing.back(p)
    framing.users = max(0, framing.users - 1)
    if framing.users == 0 and p:read_qword(CAMERA) == framing.me then p:write_qword(CAMERA, 0) end
end
-- The game reads that camera from memory, so what it reads is written in some of our own: a copy of the camera of player 1
-- in which the place, the direction and the lens are the ones of camera 2. Every frame, once camera 2 is in its place.
function framing.stand(q, one)                  -- q: how camera 2 is turned, one: camera 1
    if framing.users > 0 then                   -- nobody is asking now: one of the hooks was left without its turn
        framing.users, framing.left = 0, (framing.left or 0) + 1
        if C.p2 and C.p2:read_qword(CAMERA) == framing.me then C.p2:write_qword(CAMERA, 0) end
    end
    if framing.nothing and C.p2 and C.p2:read_qword(CAMERA) == framing.nothing then C.p2:write_qword(CAMERA, 0) end
    if framing.off or not C.p2 or not C.eye then framing.fresh = nil return end
    local c, _, l = main()
    if not c or not l then framing.fresh = nil return end
    local s = framing.room
    if not s then
        local now = node(c, STATUS)
        if not now then return end
        trying("lent to its arms and head")
        framing.status = hold(now:call("Clone"))
        s = sdk.create_managed_string(("."):rep(500)):add_ref()        -- a text that nobody reads: a thousand bytes
        framing.room, framing.me = s, addr(s) + 0x2F & ~0xF
    end
    local get, put, k = s.read_qword, s.write_qword, framing.me - addr(s)
    for i = 0, SIZE - 8, 8 do put(s, k + i, get(c, i)) end
    s:write_dword(k + HELD, 0x10000)            -- the game counts who uses each object: this one is never let go
    local n, m = min(16, l:read_dword(COUNT)), k + SIZE + 0x10
    for i = 0, 0x18, 8 do put(s, m + i, get(l, i)) end
    s:write_dword(m + HELD, 0x10000) s:write_dword(m + COUNT, n)
    for i = 0, n - 1 do put(s, m + FIRST + i * 8, 0) end       -- with nothing here it takes the point below
    local o, e, f = framing.status, C.eye, C.fwd
    local rx, ry, rz, ux, uy, uz, bx, by, bz = axes(q.x, q.y, q.z, q.w)
    for i, v in ipairs({ e.x, e.y, e.z, false, q.x, q.y, q.z, q.w, false, false, false, false, cam.fov or 40, false, false, false, rx, ry, rz, false, ux, uy, uz, false, bx, by, bz }) do
        if v then o:write_float(0xC + i * 4, v) end                    -- CameraStatus: place, rotation, field of view and the three axes
    end
    put(s, k + OBJECT, addr(cam.go)) put(s, k + LIST, addr(s) + m) put(s, k + STATUS, addr(o)) put(s, k + LENS, addr(cam.c))
    for i, v in ipairs({ e.x + f.x * C.back, e.y + f.y * C.back, e.z + f.z * C.back }) do s:write_float(k + WHERE + i * 4 - 4, v) end     -- beside its shoulder: from there the game measures
    for i, v in ipairs({ q.x, q.y, q.z, q.w }) do s:write_float(k + TURN + i * 4 - 4, v) end
    if one then cam.c:write_float(GAZE, one:read_float(GAZE)) end
    framing.fresh = C.n
end
function framing.ready() return not framing.off and C.p2 ~= nil and framing.fresh ~= nil and C.n - framing.fresh <= 1 end
function framing.hang(o, at, name)              -- something of player 2 that goes with its camera, which it keeps in at: name puts it there, at the camera itself and not beside the shoulder
    if framing.fresh ~= C.n or o:read_qword(at) ~= 0 then return end
    local s, e = framing.room, C.eye
    local k = framing.me - addr(s) + WHERE
    local x, y, z = s:read_float(k), s:read_float(k + 4), s:read_float(k + 8)
    s:write_float(k, e.x) s:write_float(k + 4, e.y) s:write_float(k + 8, e.z)
    o:write_qword(at, framing.me)
    local ok, what = pcall(o.call, o, name)
    o:write_qword(at, 0)
    s:write_float(k, x) s:write_float(k + 4, y) s:write_float(k + 8, z)
    if not ok then error(what, 0) end
end
-- The arms: every frame the game looks at what is under the crosshair, and when.
local UNIT_HEAD = 0x60                          -- WeaponHoldStanceAdjusterUnit.HeadUpdater
sdk.hook(sdk.find_type_definition("chainsaw.WeaponHoldStanceAdjusterUnit"):get_method("preupdate"), function(args)
    local st = thread.get_hook_storage()
    st.lent = nil
    if not C.head then return end
    local a = sdk.to_managed_object(args[2])
    local h = a and a:read_qword(UNIT_HEAD) or 0
    local who = h == C.head and 2 or h == C.head1 and 1
    if not who then return end
    local u = framing.units[who] or {}
    framing.units[who], u.a, u.n = u, a:get_address(), C.n
    if who == 2 then st.lent = framing.lend() end
end, function(ret)
    local st = thread.get_hook_storage()
    if st.lent then framing.back(st.lent) st.lent = nil end
    return ret
end)

---- where it goes and how much it sees
local function situation()                      -- what player 2 is doing, as the game sorts it for its camera; nothing if it is one of the moments in which ours stays as it was
    local s = C.p2:read_qword(DOING)
    if s & 0xC020 ~= 0 or s >> 44 & 1 ~= 0 or C.p2:read_dword(HURT) ~= 0 then return end       -- falling, climbing, jumping, dying, hurt
    if s & 0x18 ~= 0 then return JOG end
    if s & 0x300000 ~= 0 then return SPRINT end
    if s & 0x100 ~= 0 then
        local h = C.p2:call("get_HeadUpdater")
        if h and h:call("get_IsEquipGrenade") == true then return GRENADE end
        return try("scope of player 2", C.lens.state, s) or C.p2:call("get_IsHoldVariation") == true and VARIED or HOLD
    end
    if s >> 59 & 1 ~= 0 then return CROUCH end
    return s >> 60 & 1                          -- 1 with enemies around, 0 without
end
local function text(state, weapon) return string.format("situation %d, weapon %d", state, weapon) end
local function line(...)
    if framing.lines >= 100 then return end
    framing.lines = framing.lines + 1
    log.info(string.format(...))
end
local function numbers(state, weapon)           -- the ones the game has for that, or nothing
    local key = state << 32 | weapon & 0xFFFFFFFF
    local k = framing.known[key]
    if k and C.n - k.n < 300 then return k.o and k or nil end
    local known, c, f = k ~= nil, main()
    if not f and k and k.o then k.n = C.n return k end         -- the game looks through another camera for a while: what it said is still good
    k = { n = C.n }
    framing.known[key] = k
    if not f then return end
    if not framing.ask then
        framing.ask = sdk.create_instance("chainsaw.PlayerCameraStateParam"):add_ref()
        framing.ask:call(".ctor()")
    end
    framing.ask:write_dword(0x10, state) framing.ask:write_dword(0x14, weapon & 0xFFFFFFFF)
    local t = f:call("createTransitionParam(chainsaw.PlayerCameraStateParam)", framing.ask)
    local p, body = t and t:call("get_Param"), C.p2:call("get_BodyGameObject")
    if not p or not body then return end
    local o = sdk.create_instance("chainsaw.CameraPositionParam"):add_ref()
    o:call(".ctor(via.GameObject, chainsaw.PlayerCameraParam)", body, p)
    k.o, k.p, k.name = o, hold(p), text(state, weapon)
    k.fov = p:read_float(FOV) * (c:call("get_FovRate") or 1)   -- the option of the game
    local low, long = p:read_float(LIMITS), p:read_float(LIMITS + 4)
    if low < -20 and low > -90 and low + long > 20 and low + long < 90 then k.low, k.high = math.rad(low), math.rad(low + long) end
    k.new = not known
    return k
end
local function seen(a, q, e, t)                 -- how a camera is placed around a point: to its right, up and back, and how high it looks past it
    local rx, ry, rz, ux, uy, uz, bx, by, bz = axes(q.x, q.y, q.z, q.w)
    local x, y, z = e.x - a.x, e.y - a.y, e.z - a.z
    return x * rx + y * ry + z * rz, x * ux + y * uy + z * uz, x * bx + y * by + z * bz, t and t.y - a.y
end
function framing.place(p, q)                    -- p where player 2 stands, q the rotation of camera 2: from which height, the way from there and the field of view
    if framing.off or not C.p2 or not C.gear or (C.body or 0) == 0 then return end
    trying(C.aim and "its place while aiming" or "its place")
    local v = framing.v
    if not v or v.body ~= C.body then v = { body = C.body, state = NORMAL } framing.v, framing.known = v, {} end
    local state = situation() or C.lens.close(v.state) and HOLD or v.state
    if state == HOLD or state == VARIED or state == GRENADE or state == PUMP or C.lens.close(state) then v.held = C.n end
    if C.aim and v.held and C.n - v.held < 12 and v.state ~= state and (state == NORMAL or state == 1) then state = v.state end      -- between two motions the game forgets for a moment that it aims
    v.state = state
    local g = sdk.to_managed_object(sdk.to_ptr(C.gear))
    local weapon = g and g:call("get_EquipWeaponID") or -1
    local k, close = numbers(v.state, weapon), C.lens.close(v.state)
    local function without()                    -- a rifle is aimed over the shoulder then
        if not close and v.state ~= PUMP then return end
        C.lens.refuse(v.state, weapon)
        v.state = HOLD
        return framing.place(p, q)
    end
    if not k then framing.missing = (framing.missing or 0) + 1 return without() end
    if close then k.o:call("updateJoint()") end          -- the gun may have another scope by now
    local j = k.o:call("get_Joint")
    local a = j and j:call("get_Position") or p
    local e, t = k.o:call("getCameraPosition(via.Quaternion)", q), k.o:call("getTargetPosition(via.Quaternion)", q)
    local side, up, back, high = seen(a, q, e, t)
    if k.new then
        k.new = nil
        line("camera of player 2, %s: %s, %.2f to the right, %.2f up, %.2f behind, %.1f degrees, from %.2f above the floor", k.name, tostring(k.p:call("get_JointName")), side, up, back, k.fov, a.y - p.y)
    end
    local x, y, z = a.x - p.x, a.y - p.y, a.z - p.z
    local fine
    if close then fine = max(abs(side), abs(up), abs(back)) < 0.8 and x * x + z * z < 2.25 and e.y - p.y > 0.3 and e.y - p.y < 2.5 and k.fov > 2 and k.fov < 120
    else fine = back > 0.15 and back < 5 and abs(side) < 1.5 and abs(up) < 2.5 and t.y - p.y > 0.3 and t.y - p.y < 2.8 and k.fov > 12 and k.fov < 120 end
    if not fine then
        log.info("camera of player 2, " .. k.name .. ": those numbers make no sense, ours are used")
        k.o = nil
        return without()
    end
    framing.used[v.state] = (framing.used[v.state] or 0) + 1
    local rx, ry, rz, ux, uy, uz, bx, by, bz = axes(q.x, q.y, q.z, q.w)
    if not v.x then v.x, v.y, v.z, v.high, v.ds, v.du, v.db, v.df = x, y, z, high, 0, 0, 0, 0
    elseif v.k ~= k then                        -- it leaves from where it is
        local dx, dy, dz = 0, 0, 0
        if close or v.close then                -- to a gun, or back from it: what lies between both bones is part of the way
            dx, dy, dz = v.x - x, v.y - y, v.z - z
            v.x, v.y, v.z, v.high = x, y, z, high
        end
        v.ds, v.du, v.db, v.df = v.side - side + dx * rx + dy * ry + dz * rz, v.up - up + dx * ux + dy * uy + dz * uz, v.back - back + dx * bx + dy * by + dz * bz, v.fov - k.fov
        if close ~= (v.close or false) or C.n - (v.went or -99) <= WAY then v.went, v.left = C.n - 1, 1 end
    end
    v.k, v.close = k, close
    local left, t = 0.82, (C.n - (v.went or -99)) / WAY
    if t < 1 then                               -- that way is a long one: it starts and ends slowly
        local now = 1 - t * t * (3 - 2 * t)
        left, v.left = now / v.left, now
    elseif (v.left or 1) ~= 1 then left, v.left = 0, 1 end
    v.ds, v.du, v.db, v.df = v.ds * left, v.du * left, v.db * left, v.df * left
    if close then v.x, v.y, v.z, v.high = x, y, z, high         -- it is as good as part of the gun
    else v.x, v.y, v.z, v.high = v.x + (x - v.x) * 0.2, v.y + (y - v.y) * 0.12, v.z + (z - v.z) * 0.2, v.high + (high - v.high) * 0.18 end      -- the steps of the character are felt less
    v.side, v.up, v.back, v.fov = side + v.ds, up + v.du, back + v.db, k.fov + v.df
    if k.low and (v.state == HOLD or v.state == VARIED or close) then C.reach.down, C.reach.up, C.reach.n = -k.low, k.high, 1000 end
    local w = framing.way or {}
    framing.way = w
    w.y = p.y + v.y + v.high
    w.ox, w.oy, w.oz = v.x + rx * v.side + ux * v.up + bx * v.back, ry * v.side + uy * v.up + by * v.back - v.high, v.z + rz * v.side + uz * v.up + bz * v.back
    w.fov, w.back, w.state = v.fov, v.back, v.state
    return w
end

---- what is in focus
-- Everything that is not at a certain distance is blurred a little, more or less so in each situation: every frame the game
-- works it out from how far its camera is from the head of player 1. Camera 2 went on with what there was in the moment it
-- was made, which was right for nothing after that, and the glass of a scope, a foot away from it, was all a blot. Now it
-- has the numbers of what player 2 is doing. With its eye at a glass nothing of it is blurred: what is seen there has a
-- focus of its own.
local BLURS = { { "set_MaxCocSize", 0xB8, 0.001, 100 }, { "set_NearBokehSmoothPower", 0xBC, 0.001, 100 }, { "set_FNumber", 0xC0, 0.05, 200 }, { "set_SensorSize", 0xC4, 1e-5, 5 } }        -- PlayerCameraParam, and between which values it makes sense
local MOVED, CONTROL, QUARTER = 0xC8, 0xCC, 0x2000107C0        -- what that distance is moved by, and if what is near or far is left alone; the situations, as bits, with a quarter of it
local blur = { FILE = "re4coop_focus.json", VERSION = 1, frames = 0, now = {} }
framing.blur = blur
do
    local k = json.load_file(blur.FILE)
    if k and k.version == blur.VERSION then
        blur.fine = k.fine
        if k.trying then
            blur.off = true
            log.info("@What camera 2 has in focus is left as it was this time: the game closed just after trying it.")
            json.dump_file(blur.FILE, { version = blur.VERSION })
        end
    end
end
local function ahead(p, e)                      -- the distance that the game would have in focus: from how far the head is
    local c = main()
    local j = c and c:call("get_TargetHeadJoint")
    local go = C.p2:call("get_BodyGameObject")
    local h = j and go and go:call("get_Transform"):call("getJointByHash(System.UInt32)", j:call("get_NameHash"))
    local at = h and h:call("get_Position") or C.p2:call("get_Position")
    local up = h and 0 or 1.6
    return 0.6 * sqrt((at.x - e.x) ^ 2 + (at.y + up - e.y) ^ 2 + (at.z - e.z) ^ 2) + p:read_float(MOVED) + 1, h ~= nil
end
function framing.focus()                        -- every frame, once camera 2 is in its place
    local d, v, eye = cam.dof, framing.v, C.lens.on and C.lens.on ~= 7 and C.lens.n >= 6
    local k = v and v.k
    if framing.off or blur.off or not d or not k or not k.p or not C.p2 or not C.eye or C.model.clear then return end        -- with its case open the case sees to it
    local x, y = d[1], d[2]
    if x:call("get_Valid") ~= true or y:call("get_Valid") ~= true then return end
    if not blur.fine and not blur.began then
        blur.began = C.n
        json.dump_file(blur.FILE, { version = blur.VERSION, trying = true })
    elseif blur.began and C.n - blur.began > 600 then
        blur.began, blur.fine = nil, true
        json.dump_file(blur.FILE, { version = blur.VERSION, fine = true })
        log.info("what camera 2 has in focus: ten seconds without trouble")
    end
    local on = x:call("get_Enabled") == true and not eye       -- it is one of the options of the game
    if (y:call("get_Enabled") == true) ~= on then y:call("set_Enabled", on) end
    blur.frames = blur.frames + 1
    if blur.k ~= k then blur.k, blur.n = k, C.n end
    if k.blurs == false then return end
    if not k.blurs then                         -- the first time in this situation
        k.blurs = {}
        for i, b in ipairs(BLURS) do
            local n = k.p:read_float(b[2])
            if not (n >= b[3] and n <= b[4]) then k.blurs = false break end
            k.blurs[i] = i == 4 and QUARTER >> (v.state & 63) & 1 ~= 0 and n / 4 or n
        end
        if not k.blurs then line("focus of camera 2, %s: those numbers make no sense", k.name) return end
        k.kind = k.p:read_dword(CONTROL)
        if k.kind > 2 then k.kind = 0 end
    end
    local far, head = ahead(k.p, C.eye)
    if not (far > 0.05 and far < 1000) then return end
    local kind = x:call("getDepthOfFieldType")
    if y:call("getDepthOfFieldType") ~= kind then y:call("setDepthOfFieldType", kind) end
    if blur.kind ~= k.kind then blur.kind = k.kind y:call("set_BokehControl", k.kind) end
    for i, b in ipairs(BLURS) do                -- from one situation to the next in a third of a second
        local was = blur.now[i] or k.blurs[i]
        local n = abs(k.blurs[i] - was) < 1e-5 and k.blurs[i] or was + (k.blurs[i] - was) * 0.2
        if n ~= blur.now[i] then blur.now[i] = n y:call(b[1], n) end
    end
    blur.far = (blur.far or far) + (far - (blur.far or far)) * 0.2
    y:call("set_FocusDistance", blur.far)
    if C.n - blur.n == 60 and not k.said then
        k.said = true
        line("focus of camera 2, %s: %.2f m%s, f %.2f, sensor %.4f, most %.2f, near %.2f, leaves alone %d, kind %s, %s", k.name, far, head and "" or " without its head", k.blurs[3], k.blurs[4], k.blurs[1], k.blurs[2], k.kind, tostring(kind), on and "on" or "off")
    end
end

---- for the report
-- What says if the animations match the crosshair: the angle between where the gun points and what is under the crosshair,
-- for both players, after holding it still for a moment.
local function pointing(who, state)
    local u, shot = framing.units[who], who == 1 and C.fired1 or who == 2 and C.fired2
    if not u or C.n - u.n > 1 or (framing.told[who] or 0) >= 12 then return end
    local o, m = sdk.to_managed_object(sdk.to_ptr(u.a)), framing.steady[who]
    local id = o and o:read_dword(WEAPON)
    if not m or not id or m.id ~= id or state ~= HOLD and state ~= VARIED or shot and C.n - shot < 50 then framing.steady[who] = { id = id, n = C.n } return end
    if m.done or C.n - m.n < 60 then return end
    m.done = true
    local g = node(o, EQUIPMENT)
    local w = g and g:call("getWeapon(chainsaw.WeaponID)", id)
    if not w or not w:get_type_definition():is_a("chainsaw.Gun") or w:call("get_Valid") ~= true then return end
    local a, r = w:call("getMuzzleJointPosition"), w:call("getMuzzleJointRotation")
    local x, y, z = o:read_float(TARGET) - a.x, o:read_float(TARGET + 4) - a.y, o:read_float(TARGET + 8) - a.z
    local far = sqrt(x * x + y * y + z * z)
    if far < 0.05 then return end
    local _, _, _, _, _, _, zx, zy, zz = axes(r.x, r.y, r.z, r.w)
    local yaw, pitch = C.kick.angles(zx, zy, zz)
    local yaw2, pitch2 = C.kick.angles(x / far, y / far, z / far)
    local side, up = math.deg((yaw2 - yaw + pi) % (2 * pi) - pi), math.deg(pitch - pitch2)
    framing.told[who] = (framing.told[who] or 0) + 1
    log.info(string.format("aim of player %d, weapon %d: the gun points %.1f degrees to the %s and %.1f %s from what is under the crosshair, %.1f m away; its arms are set for %.1f m", who, id,
        abs(side), side < 0 and "left" or "right", abs(up), up < 0 and "down" or "up", far, o:read_float(THINKS)))
end
function framing.measure(mt, lens)              -- camera 1 and its transform
    if framing.off then return end
    if framing.began and C.n - framing.began > 600 then
        framing.began = nil
        json.dump_file(framing.FILE, { version = framing.VERSION })
        log.info("camera 2 like the one of the game: ten seconds without trouble")
    end
    if C.p2 and framing.v then pointing(2, framing.v.state) end
    if C.n % 6 ~= 0 or not mt or framing.lines >= 100 and (framing.told[1] or 0) >= 12 then return end
    local _, f = main()
    local s, i = f and node(f, STATE), f and node(f, PARAM)
    local o = i and node(i, NEXT_INFO)
    if not s or not o then return end
    local state, weapon = s:read_dword(0x10), s:read_dword(0x14)
    pointing(1, state)
    local key, one = state << 32 | weapon, framing.one or { said = {} }
    framing.one = one
    if one.key ~= key then one.key, one.n = key, C.n return end
    if one.said[key] or C.n - one.n < 60 then return end
    one.said[key] = true
    local j, q, e, p = o:call("get_Joint"), mt:call("get_Rotation"), mt:call("get_Position"), o:call("get_Param")
    local a = j and j:call("get_Position")
    if not a or not p then return end
    local side, up, back = seen(a, q, o:call("getCameraPosition(via.Quaternion)", q))
    local side2, up2, back2 = seen(a, q, e)
    line("camera of player 1, %s: %s, %.2f to the right, %.2f up, %.2f behind, %.1f degrees, %.1f in its half; really at %.2f, %.2f and %.2f, %.1f degrees", text(state, weapon >= 0x80000000 and -1 or weapon),
        tostring(p:call("get_JointName")), side, up, back, p:read_float(FOV), half(p:read_float(FOV)), side2, up2, back2, lens and lens:call("get_FOV") or 0)
    local d = cam.dof and cam.dof[1]
    if d and d:call("get_Valid") == true then
        line("focus of camera 1, %s: %.2f m, f %.2f, sensor %.4f, most %.2f, near %.2f, leaves alone %s, kind %s, %s", text(state, weapon >= 0x80000000 and -1 or weapon), d:call("get_FocusDistance") or 0, d:call("get_FNumber") or 0, d:call("get_SensorSize") or 0,
            d:call("get_MaxCocSize") or 0, d:call("get_NearBokehSmoothPower") or 0, tostring(d:call("get_BokehControl")), tostring(d:call("getDepthOfFieldType")), d:call("get_Enabled") == true and "on" or "off")
    end
end
function framing.report()
    if framing.off then return "left out this time" end
    local out = {}
    for k, n in pairs(framing.used) do out[#out + 1] = k .. " x" .. n end
    table.sort(out)
    return string.format("lent %d times, left there %d; situations %s; without numbers %d; range %.0f down and %.0f up", framing.lent, framing.left or 0, table.concat(out, ", "), framing.missing or 0, math.deg(C.reach.down), math.deg(C.reach.up))
end
end)()

---------------------------------------------------------------- rifles: scopes and iron sights, for player 2
-- With a rifle the game puts its camera behind the gun. What is seen through the glass of a scope is another picture: the
-- gun carries a small camera of its own, which draws there while its owner aims. The gun of player 2 did all of that
-- already, with nobody looking through it. Now camera 2 goes where the one of the game would. The picture on the glass may
-- be one and the same for both guns: then player 1 comes first, and player 2 aims over its shoulder meanwhile.
;(function()
local lens = { FILE = "re4coop_scope.json", VERSION = 3, off = {}, fine = {}, bad = {}, told = {}, calm = {}, own = {}, n = 0, uses = 0, shots = 0, waits = 0, kept = 0, hidden = 0 }
C.lens = lens
local IRON, OPTICAL, SPECIAL, THERMAL, PUMP = 7, 8, 9, 10, 21           -- CameraDefine.PlayerCameraState
local GEAR, SCOPE, MOUNTED = 0x328, 0x118, 0xC0 -- PlayerHeadUpdater: its equipment; Gun: its ScopeController and the parts on it
local GLASS, EYE, OUTPUT, DRAWS = 0x80, 0x110, 0x118, 0x180    -- ScopeController: the picture on the glass, the camera that draws it, its RenderOutput and whether it does
local FOCUS, CLEAR, AIMS, ZOOM = 0x148, 0x68, 0x6C, 0x70       -- its DepthOfField, how far the picture has come into focus, the zoom it goes to and the one it has
local CLOSE, WIDE = 0x30, 0x34                  -- ScopeParam: how fast the stick is with the most and with the least zoom
local AT_WALL, NO_AIM, ARMOUR = 0x2CD, 0x370, 0x372   -- PlayerBaseContext.IsGunWallHit; PlayerHeadUpdater: an ally is in the way, unless it is in armour
local NOW = 0x178                               -- PlayerCameraController: what it is for now
-- RenderOutputID is a set of five bits, and a camera draws what has any of its own. The game has 1 for its camera and 2 for
-- the glass, so what it lets be seen through one carries a 2: the ground, the walls, whoever walks on them. With another
-- number the glass is all but empty. It is also the one of camera 2, and what is only for half 2, its interface above all,
-- would be drawn on the glass as well. So while somebody looks through one, camera 2 has 8 too, and what is only for its
-- half has just that. The last two are for the glass of each player, when the body of the other is not for its own half.
local SCENE, HALF2, OWN = 2, 8, { 4, 16 }
C.out2 = SCENE                                  -- what is only for half 2 has this one
-- Each thing on its own: what is done for one is not to blame for another.
local THINGS = { "scope of player 1", "scope of player 2", "body of player 2 next to camera 1", "rifle of player 2 for player 1" }
local function save() json.dump_file(lens.FILE, { version = lens.VERSION, trying = lens.began and lens.began.who, one = lens.fine[1], two = lens.fine[2], body = lens.fine[3], rifle = lens.fine[4] }) end
do
    local k = json.load_file(lens.FILE)
    if k and k.version == 2 then lens.fine = { k.one, k.two } end               -- the last two are new
    if k and k.version == lens.VERSION then
        lens.fine = { k.one, k.two, k.body, k.rifle }
        if k.trying and THINGS[k.trying] then
            lens.off[k.trying] = true
            log.info(string.format("@The %s is left %s this time: the game closed just after trying it.", THINGS[k.trying], k.trying == 2 and "out" or "as the game has it"))
            save()
        end
    end
end
local function trying(who, what)                -- if the game closes by itself soon after something new, it is left out the next time. One thing after another: false if it has to wait
    if lens.fine[who] then return true end
    if lens.began then return lens.began.who == who end
    lens.began = { who = who, n = C.n }
    save()
    log.info(who < 3 and "player " .. who .. " looks along its gun for the first time, situation " .. what or THINGS[who] .. ": the first time")
    return true
end
local function alive(o) return o and o:call("get_Valid") == true end
local function gun_of(p)                        -- the equipment of a player, the gun in its hands, the scope on it and which gun it is
    local h = p and p:call("get_HeadUpdater")
    local g = h and node(h, GEAR)
    local id = g and g:call("get_EquipWeaponID")
    local w = id and g:call("getWeapon(chainsaw.WeaponID)", id)
    if not alive(w) or not w:get_type_definition():is_a("chainsaw.Gun") then return g end
    local o = node(w, SCOPE)
    return g, w, alive(o) and o or nil, id
end
local function taken(o)                         -- player 1 is looking through a glass with the same picture as this one
    local _, _, one = gun_of(C.p1)
    if not one or one:read_byte(DRAWS) == 0 then return false end
    local a, b = node(o, GLASS), node(one, GLASS)
    return not a or not b or a:read_qword(0x10) == b:read_qword(0x10)
end
function lens.close(state) return state ~= nil and state >= IRON and state <= THERMAL end
function lens.refuse(state, weapon) lens.bad[state << 32 | weapon] = true end
function lens.state(s)                          -- s: PlayerBaseContext.State, aiming. Which camera a rifle asks for, as PlayerCameraPositionSetting.getState sorts it; nothing if it is the one over the shoulder
    if s & 0x2000 ~= 0 then return end          -- changing weapon
    local g, w, o, id = gun_of(C.p2)
    if not w then return end
    local k = g:call("get_IsEnableIronSight") == true and IRON or g:call("get_IsEnableThermalScope") == true and THERMAL
        or g:call("get_IsEnableSpecialOpticalScope") == true and SPECIAL or g:call("get_IsEnableOpticalScope") == true and OPTICAL
    if not k then return end
    if s >> 62 & 1 ~= 0 then return not lens.off[2] and not lens.bad[PUMP << 32 | id] and PUMP or nil end      -- getting the next round in
    local h = C.p2:call("get_HeadUpdater")
    if s & 0x1000 ~= 0 or C.p2:read_byte(AT_WALL) ~= 0 or h:read_byte(NO_AIM) ~= 0 and h:read_byte(ARMOUR) == 0 then return end
    if not lens.off[2] and not lens.bad[k << 32 | id] then
        if k == IRON then return k end
        if o and not taken(o) then return k end
        if o and o:read_byte(DRAWS) ~= 0 then
            lens.waits = lens.waits + 1
            if lens.waits <= 5 then log.info("player 1 looks through a scope: player 2 aims over its shoulder until it ends") end
            g:call("deactivateScope")
        end
    end
    lens.blind = C.n                            -- a gun with a scope has no other reticle: ours has to do
end
-- A gun turns its glass on by itself while its owner aims: not the one of player 2 while player 1 looks through the same
-- picture. And one that is not in use is turned off again every frame, which took from player 1 the effect that goes with
-- its own.
sdk.hook(sdk.find_type_definition("chainsaw.PlayerEquipment"):get_method("activateScope"), function(args)
    if not C.gear or sdk.to_int64(args[2]) ~= C.gear then return end
    local _, _, o = gun_of(C.p2)
    if lens.off[2] or o and taken(o) then return sdk.PreHookResult.SKIP_ORIGINAL end
end, nil)
sdk.hook(sdk.find_type_definition("chainsaw.PlayerEquipment"):get_method("deactivateScope"), function(args)
    local st = thread.get_hook_storage()
    st.one = nil
    if not lens.first or not C.gear or sdk.to_int64(args[2]) ~= C.gear then return end
    local _, _, one = gun_of(C.p1)
    if not one or one:read_byte(DRAWS) == 0 then return end
    local _, _, o = gun_of(C.p2)
    if o and o:read_byte(DRAWS) == 0 then lens.kept = lens.kept + 1 return sdk.PreHookResult.SKIP_ORIGINAL end
    st.one = o and one or nil
end, function(ret)
    local st = thread.get_hook_storage()
    local one = st.one
    st.one = nil
    if one then lens.kept = lens.kept + 1 one:call("requestScopeLayerEnable(System.Boolean)", true) end
    return ret
end)
local function output(who)                      -- the number that a glass has to itself, while it is needed
    local _, _, o = gun_of(who == 1 and C.p1 or C.p2)
    local r = o and o:read_byte(DRAWS) ~= 0 and node(o, OUTPUT)
    local id = r and r:call("get_RenderOutputID")
    if not id or id & ~OWN[who] ~= SCENE then return end
    local now = lens.both and SCENE | OWN[who] or SCENE
    if now ~= id then r:call("set_RenderOutputID", now) end
    if lens.both then lens.own[who] = hold(r) end
    if not lens.told["output" .. who] then lens.told["output" .. who] = true log.info(string.format("the glass of player %d is drawn by output %d", who, now)) end
end
local function same()                           -- both glasses as the game has them
    for _, r in pairs(lens.own) do if alive(r) then r:call("set_RenderOutputID", SCENE) end end
    lens.own = {}
end
local function part(yes)                        -- half 2 and what the glass shows, told apart while somebody looks through one
    local n = yes and 0 or lens.parted and (lens.calm.part or 0) + 1
    if not n then return end
    lens.calm.part = n
    C.out2 = n < 4 and HALF2 or SCENE           -- camera 2 has both numbers for a little longer than its interface has the other one: nothing is missing for a single frame
    if not lens.parted then log.info("somebody looks through a glass: half 2 is drawn by outputs " .. SCENE .. " and " .. HALF2) end
    lens.parted = n < 10 or nil
    local now = lens.parted and SCENE | HALF2 or SCENE
    if cam.ro and cam.ro:call("get_RenderOutputID") ~= now then cam.ro:call("set_RenderOutputID", now) end
end
local function focus(o, c)                      -- the glass of player 2 stayed out of focus. What blurs it is left on only for as long as the game takes to focus, when it is raised and when its zoom changes
    if lens.blur and (not o or addr(lens.blur) ~= o:read_qword(FOCUS)) then
        if alive(lens.blur) then lens.blur:call("set_Enabled", true) end
        lens.blur, lens.still = nil, 0
    end
    if not o then lens.still = 0 return end
    local moves = abs(o:read_float(ZOOM) - o:read_float(AIMS)) > 0.01
    lens.still = moves and 0 or (lens.still or 0) + 1
    local d = node(o, FOCUS)
    if not alive(d) then return end
    if lens.still == 39 and not lens.told.focus then
        lens.told.focus = true
        local r = node(o, OUTPUT)
        log.info(string.format("focus of the glass of player 2: %.2f of the way, at %.2f m, zoom %.2f of %.2f, blurs %s, kind %s, f %.2f, sensor %.3f, middle at %.1f m; its picture has quality %.2f", o:read_float(CLEAR), d:call("get_FocusDistance") or 0,
            o:read_float(ZOOM), o:read_float(AIMS), tostring(d:call("get_Enabled")), tostring(d:call("getDepthOfFieldType")), d:call("get_FNumber") or 0, d:call("get_SensorSize") or 0, d:call("get_SnappedCenterDepth") or 0, r and r:call("get_ImageQuality") or 0))
    end
    local on = d:call("get_Enabled") == true
    if lens.still >= 40 and on then
        lens.blur = hold(d)
        d:call("set_Enabled", false)
    elseif lens.still < 40 and lens.blur then
        lens.blur = nil
        if not on then d:call("set_Enabled", true) end
    end
end

---- bodies
-- The game makes a body vanish while the camera of player 1 is in it, so that it is not in the way; and it does that for
-- everybody. Player 2 joined right next to that camera, and only its gun was to be seen in both halves. Now player 2 is
-- only left out of half 1 meanwhile, with everything it carries.
-- And whoever looks along its gun has the camera inside its own head: the game takes away the hair of player 1 for that.
-- That of player 2 is left out of half 2, and nobody else misses it.
local COPY = "re4coop_gun"                      -- what the copy of a gun is called, see below
local function pieces(p)                        -- everything that is drawn of a character: its clothes, its hair and what it carries
    local out, seen, left, n = {}, {}, {}, 0
    local go, b, list = p:call("get_BodyGameObject"), p:call("get_BodyUpdater"), p:call("get_CostumeMeshList")
    local hair = b and b:get_type_definition():is_a("chainsaw.PlayerBodyUpdater") and addr(b:call("get_HairMesh"))
    local function add(x, of_hair)
        if not x or seen[addr(x)] or not alive(x) then return end
        seen[addr(x)] = true
        out[#out + 1] = { x = x, hair = of_hair or hair == addr(x) }
    end
    local function look(o)
        local name = tostring(o:call("get_Name")):lower()
        if name == COPY then return end
        add(comp(o, "via.render.Mesh"), name:find("hair", 1, true) ~= nil)
        local s = comp(o, "chainsaw.StrandsController")
        if s then add(s:call("get_RefStrands"), true) end
    end
    local e = list and list:get_field("_entries")
    for i = 0, (e and min(20, e:read_dword(0x1C)) or 0) - 1 do
        local m = cast.at(e, 0x20 + i * 24 + 16)
        if m and alive(m) then look(m:call("get_GameObject")) end
    end
    left[1] = go and go:call("get_Transform")
    local _, w = gun_of(p)
    if w then left[#left + 1] = w:call("get_GameObject"):call("get_Transform") end
    while #left > 0 and n < 400 do
        local t = table.remove(left)
        n = n + 1
        look(t:call("get_GameObject"))
        local c = t:call("get_Child")
        while c and #left < 400 do left[#left + 1] = c c = c:call("get_Next") end
    end
    return out
end
local function number(m)                        -- the outputs that a piece of player 2 is left with; m.was: how the game has it
    local n = m.was
    if lens.inside then n = n & ~1 end
    if m.hair and lens.behind then n = n & 1 end
    return n == m.was and n or n | OWN[1]       -- the glass of player 1 sees it anyway, if that has a number of its own then
end
local function give(m, now)                     -- if somebody else has changed it since, it is left alone
    if now ~= m.now and alive(m.x) and m.x:call("get_RenderOutputID") == m.now then m.x:call("set_RenderOutputID", now) end
    m.now = now
end
local function veil(no)
    local v = lens.pieces
    if no or not lens.inside and not lens.behind then
        lens.pieces = nil
        for _, m in ipairs(v or {}) do give(m, m.was) end
        return
    end
    if not v or C.n >= v.again then             -- it may have another gun in its hands since
        local new, hairs = { again = C.n + 60, by = {} }, 0
        for _, m in ipairs(pieces(C.p2)) do
            local k = addr(m.x)
            local o = v and v.by[k]
            if not o then
                local id = m.x:call("get_RenderOutputID")
                o = id & 31 ~= 0 and { x = hold(m.x), hair = m.hair, was = id, now = id } or nil
            end
            if o then new[#new + 1], new.by[k] = o, o if o.hair then hairs = hairs + 1 end end
        end
        for _, m in ipairs(v or {}) do if not new.by[addr(m.x)] then give(m, m.was) end end
        lens.pieces, v = new, new
        local what = lens.inside and "inside" or "behind"
        if not lens.told[what] then
            lens.told[what] = true
            log.info(string.format("%s: %d pieces, %d of hair, output %s to %s", lens.inside and "camera 1 is inside player 2, who is left out of half 1 only" or "player 2 looks along its gun, and its hair is left out of its half", #v, hairs,
                tostring(v[1] and v[1].was), tostring(v[1] and number(v[1]))))
        end
    end
    for _, m in ipairs(v) do give(m, number(m)) end
end
sdk.hook(sdk.find_type_definition("chainsaw.HideCameraNear"):get_method("checkNear"), function(args)
    local st = thread.get_hook_storage()
    st.body = nil
    if lens.off[3] or not C.p2 or (C.body or 0) == 0 or not cam.on or cam.whole then return end
    local o = sdk.to_managed_object(args[2])
    st.body = o and o:read_qword(0x10) == C.body or nil
end, function(ret)
    local st = thread.get_hook_storage()
    if not st.body then return ret end
    st.body = nil
    if sdk.to_int64(ret) & 0xFF ~= 0 then lens.near = C.n end
    return sdk.to_ptr(0)
end)
local function first()                          -- player 1 looks along its gun
    local _, k = C.framing.main()
    local s = k and node(k, NOW)
    local state = s and s:read_dword(0x10)
    lens.first = lens.close(state) and (lens.first or 0) + 1 or nil
    lens.glass = lens.first and state ~= IRON and not lens.off[1] or nil
    if lens.first and not lens.off[1] then trying(1, state) end
end
-- The body of the gun would be in front of the glass, so it is not drawn. But the glass is a part of the same model, and a
-- part is drawn for both halves or for none: player 1 saw player 2 aim with a scope and no rifle. Half 1 has a copy of that
-- part meanwhile, that goes with the gun.
local function copy(w)
    local m = w:call("get_Mesh")
    if not alive(m) then return end
    local d = lens.copy
    if d and d.of == addr(m) and alive(d.go) and alive(d.m) then return d end
    if d and alive(d.go) then sdk.find_type_definition("via.GameObject"):get_method("destroy"):call(nil, d.go) end
    lens.copy = nil
    local go = sdk.find_type_definition("via.GameObject"):get_method("create(System.String, via.Folder)"):call(nil, COPY, cam.go:call("get_Folder")):add_ref()
    local t = go:call("get_Transform")
    t:call("set_Parent", m:call("get_GameObject"):call("get_Transform"))
    t:call("set_LocalPosition", Vector3f.new(0, 0, 0)) t:call("set_LocalRotation", Quaternion.new(1, 0, 0, 0))
    local y = go:call("createComponent(System.Type)", sdk.typeof("via.render.Mesh")):add_ref()
    y:call("set_RenderOutputID", 1 | OWN[1])
    y:call("setMesh", m:call("getMesh")) y:call("set_Material", m:call("get_Material"))
    local parts = min(64, m:call("getPartsEnableCount") or 0)
    for i = 0, parts - 1 do y:call("setPartsEnable(System.UInt64, System.Boolean)", i, i == 0) end
    lens.copy = { of = addr(m), go = go, m = y, shown = true }
    log.info(string.format("the rifle of player 2 is left out of its half only: half 1 has a copy of its first part, of %d; ready %s", parts, tostring(y:call("get_MeshReady"))))
    return lens.copy
end
local function open(w)                          -- without w it is back
    local g, d = lens.gun, lens.copy
    if g and (not w or addr(g) ~= addr(w)) then lens.gun = nil if alive(g) then g:call("setScopeWeaponDisp(System.Boolean)", true) end end
    if w then
        if not lens.gun then lens.gun = hold(w) end
        w:call("setScopeWeaponDisp(System.Boolean)", false)
        d = not lens.off[4] and trying(4) and try("rifle of player 2 for player 1", copy, w) or nil
    end
    if not d or not alive(d.m) then return end
    local yes = w ~= nil and not lens.inside
    if yes ~= d.shown then d.shown = yes d.go:call("set_DrawSelf", yes) end
end

---- for the report: does it look like it should?
local function glass(who, o, e, f, what)        -- from a camera at e that looks along f: where the small camera of the gun is, and how much it is turned
    local c = node(o, EYE)
    local t = c and c:call("get_GameObject"):call("get_Transform")
    if not t then return end
    local p, z = t:call("get_Position"), t:call("get_AxisZ")
    local x, y, k = p.x - e.x, p.y - e.y, p.z - e.z
    local far = x * f.x + y * f.y + k * f.z
    local off = sqrt(max(0, x * x + y * y + k * k - far * far))
    local turned = math.deg(math.acos(max(-1, min(1, -(z.x * f.x + z.y * f.y + z.z * f.z)))))
    local r = node(o, OUTPUT)
    log.info(string.format("scope of player %d, %s: its small camera is %.2f m ahead, %.1f cm off the middle and turned %.1f degrees; it sees %.1f degrees, output %s, picture %x", who, what, far, off * 100, turned,
        c:call("get_FOV") or 0, tostring(r and r:call("get_RenderOutputID")), node(o, GLASS) and node(o, GLASS):read_qword(0x10) or 0))
    return far, off
end

---- every frame, once camera 2 is in its place
function lens.step(state, e, f)                 -- state: what it was put there for; e and f: camera 1 and where it looks
    if not C.p1 or not C.p2 or not C.eye then return end
    local k = lens.close(state) and state or nil
    if k and not lens.on then lens.uses = lens.uses + 1 end
    lens.on = k
    lens.n = k and max(0, lens.n) + 1 or min(0, lens.n) - 1
    if k then trying(2, k) end
    local b = lens.began
    if b and C.n - b.n > 600 then
        lens.began, lens.fine[b.who] = nil, true
        save()
        log.info(THINGS[b.who] .. ": ten seconds without trouble")
    end
    first()
    part(lens.glass or k and k ~= IRON)
    -- both at once, and gone only after a moment, so that nothing flickers
    lens.behind = k and lens.n >= 4 or not k and lens.behind and lens.n > -4 or nil
    local was = lens.inside
    lens.inside = lens.near and C.n - lens.near < (was and 15 or 2) and trying(3) or nil
    if lens.inside and not was then lens.hidden = lens.hidden + 1 end
    local both = lens.glass and (k and k ~= IRON or lens.behind) and true or nil
    local new = both ~= lens.both
    lens.both = both
    if new and not both then same() end
    if lens.of ~= C.body then lens.of = C.body veil(true) end                 -- it has another body now
    veil()
    if lens.glass and (new or lens.first % 15 == 1) then output(1) end
    if k and k ~= IRON and (new or lens.n % 15 == 1) then output(2) end
    if lens.first == 60 then
        local _, _, o, id = gun_of(C.p1)
        if o and o:read_byte(DRAWS) ~= 0 and not lens.told["one" .. id] then lens.told["one" .. id] = true glass(1, o, e, f, "weapon " .. id) end
    end
    if not k or k == IRON or lens.n < 14 then
        if lens.gun then open() end
        if lens.blur then focus() end
        return
    end
    local _, w, o, id = gun_of(C.p2)
    focus(o)
    if w and (lens.n % 10 == 4 or lens.gun) then open(w) end
    if lens.n ~= 40 then return end
    local key = o and k << 32 | id
    if not key or lens.told[key] then return end
    lens.told[key] = true
    local far, off = glass(2, o, C.eye, C.fwd, "situation " .. k .. ", weapon " .. id)
    if far and (off > 0.3 or far < -0.3 or far > 1) then
        lens.refuse(k, id)
        log.info("scope of player 2: that is not in front of camera 2, so with this gun it aims over its shoulder")
    end
end
function lens.leave()                           -- the screen is not split any more, or player 2 leaves
    lens.on, lens.n = nil, 0
    if lens.gun then open() end
    local d = lens.copy
    lens.copy = nil
    if d and alive(d.go) then sdk.find_type_definition("via.GameObject"):get_method("destroy"):call(nil, d.go) end
    lens.inside, lens.behind, lens.near = nil, nil, nil
    veil(true)
    if lens.blur then focus() end
    same()
    if lens.parted and alive(cam.ro) then cam.ro:call("set_RenderOutputID", SCENE) end
    C.out2, lens.parted, lens.both, lens.glass = SCENE, nil, nil, nil
    lens.first = nil
    if lens.began then lens.began = nil save() end
end
function lens.through() return lens.on ~= nil and lens.on ~= IRON and lens.n > 10 end       -- what it hits is what is in the middle of the glass
function lens.slow()                            -- how fast the stick is, next to when it aims over its shoulder
    if not lens.on or lens.on == IRON then return 1 end
    local q = lens.stick
    if q and C.n - q.n < 6 then return q.k end
    local k
    local g, w = gun_of(C.p2)
    local l = w and node(w, MOUNTED)
    local all = l and l:read_qword(0x10) ~= 0 and single("chainsaw.WeaponCustomManager")       -- the game looks into both without asking
    local o = all and all:call("getScopeParam(chainsaw.Arms)", w)
    if o then
        local a, b = o:read_float(CLOSE), o:read_float(WIDE)
        k = (a - b) * (g:call("getScopeZoomRate") or 0) + b
    end
    if not k or not (k >= 0.03 and k <= 2) then k = 0.35 end
    lens.stick = { n = C.n, k = k }
    return k
end
function lens.report()
    local off = {}
    for i, n in ipairs(THINGS) do if lens.off[i] then off[#off + 1] = n .. " left out this time" end end
    return string.format("%s%d times, now %s; shots through the glass %d; left to player 1 %d; its effect kept %d; the stick at %.2f; left out of half 1 %d times, now %s; its rifle for player 1 %s", #off > 0 and table.concat(off, ", ") .. "; " or "",
        lens.uses, tostring(lens.on), lens.shots, lens.waits, lens.kept, lens.stick and lens.stick.k or 1, lens.hidden, lens.inside and "out" or "in", lens.copy and (lens.copy.shown and "shown" or "ready") or "none")
end
end)()

---------------------------------------------------------------- the lights of each player
-- In a dark place the lamp of a character goes on by itself: the lamp notices that it is in there and the game tells the
-- character. But whom it tells is kept by kind of character, one of each. With two of the same kind player 2 took the place
-- of player 1, so the lamp of player 1 stayed as it was and the one of player 2 went by both; and once player 2 had left,
-- nobody was told any more. Here each lamp tells the one that carries it.
-- The camera of each character also carries a soft light, which shows what is near it. The one of player 2 was always off,
-- because player 2 has no camera of the game. Now it goes with camera 2, placed as the game places the other one, and each
-- of them is only for the half and the glass of its own player.
;(function()
local lamp = { FILE = "re4coop_lamps.json", VERSION = 1, off = {}, fine = {}, at = {}, all = {}, kept = {}, seen = {}, checks = {}, told = { 0, 0 }, late = 0, lines = 0, soft = 0 }
C.lamp = lamp
local HEAD, INSIDE = 0xA0, 0x98                 -- Flashlight: the object of the head it hangs from, and whether it is in a dark place
local OBJECT, LIGHT, MORE, FOLLOWS = 0x10, 0x58, 0x78, 0xA0        -- of any component; AssistLightController: its light, others with it and the camera they go with
local OTHER = { 2 | 8, 1 | 4 }                  -- RenderOutputID: the half and the glass of the other player
local function save(what) json.dump_file(lamp.FILE, { version = lamp.VERSION, trying = what, lamp = lamp.fine.lamp, soft = lamp.fine.soft }) end
do
    local k = json.load_file(lamp.FILE)
    if k and k.version == lamp.VERSION then
        lamp.fine.lamp, lamp.fine.soft = k.lamp, k.soft
        if k.trying then
            lamp.off[k.trying] = true
            log.info("@The " .. (k.trying == "soft" and "soft light of player 2 is off" or "lamps are as the game has them") .. " this time: the game closed just after trying it.")
            save()
        end
    end
end
local function trying(what)                     -- if the game closes by itself soon after something new, it is left out the next time
    if lamp.fine[what] or lamp.began then return end
    lamp.began = { what = what, n = C.n }
    save(what)
end
local function say(...)
    if lamp.lines >= 24 then return end
    lamp.lines = lamp.lines + 1
    log.info(string.format(...))
end
local function alive(o) return o and o:call("get_Valid") == true end

---- the lamps
local function tell(a, on)                      -- a: the lamp. False if the one that carries it is not ready to be told
    local o = sdk.to_managed_object(sdk.to_ptr(a))
    local h = comp(o and node(o, HEAD), "chainsaw.PlayerHeadUpdater")
    local c = h and h:call("get_Context")
    local u = c and c:call("get_BodyUpdater")
    if not u or not u:get_type_definition():is_a("chainsaw.PlayerBodyUpdater") then return false end
    trying("lamp")
    u:call(on and "inLightZone" or "outLightZone")
    local who = is_p2(c) and 2 or 1
    lamp.told[who] = lamp.told[who] + 1
    say("player %d %s a dark place", who, on and "is in" or "leaves")
    if #lamp.checks < 4 then lamp.checks[#lamp.checks + 1] = { c = hold(c), who = who, on = on, n = C.n + 180 } end
    return true
end
local LAMP = sdk.find_type_definition("chainsaw.Flashlight")
sdk.hook(LAMP:get_method("lateUpdate"), function(args)
    if lamp.off.lamp then return end
    local a, o = sdk.to_int64(args[2]), sdk.to_managed_object(args[2])
    lamp.at[sdk.to_int64(args[1])] = a          -- it is the one that is going to ask for somebody to be told
    local on, k = o:read_byte(INSIDE) ~= 0, lamp.all[a]
    if not k or C.n - k.n > 1 then k = { on = on } lamp.all[a] = k end     -- seen for the first time, or again after a while: that is what its owner knows
    k.n = C.n
    if k.on == on then k.wait = nil return end
    k.wait = (k.wait or 0) + 1                  -- it changed and nobody could be told then: the character was not there yet
    if k.wait % 5 == 0 and k.wait < 600 and try("lamp", tell, a, on) == true then k.on, lamp.late = on, lamp.late + 1 end
end, nil)
sdk.hook(sdk.find_type_definition("chainsaw.LightSwitchZoneManager"):get_method("notifyLightSwitch"), function(args)
    local a = lamp.at[sdk.to_int64(args[1])]
    if lamp.off.lamp or not a then return end
    local on = sdk.to_int64(args[4]) & 1 ~= 0
    if try("lamp", tell, a, on) ~= true then return end
    lamp.all[a].on = on
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)

---- the soft lights
local function only(who, a)                     -- they are not for the other half
    local k, i = lamp.seen[who], addr(a)
    if k and k.a == i and C.n - k.n < 60 then return end
    lamp.seen[who] = { a = i, n = C.n }
    local list, m = { node(a, LIGHT) or nil }, node(a, MORE)
    for j = 0, min(8, m and m:call("get_Count") or 0) - 1 do list[#list + 1] = m:call("get_Item(System.Int32)", j) end
    for _, x in ipairs(list) do
        local id = alive(x) and x:call("get_RenderOutputID") or 0
        local now = id & ~OTHER[who]
        if now & 31 == 0 then now = who end
        if id & 31 ~= 0 and now ~= id then
            if not lamp.kept[addr(x)] then
                say("soft light of player %d: output %d to %d, intensity %.2f", who, id, now, x:call("get_Intensity") or 0)
                lamp.kept[addr(x)] = { x = hold(x), was = id, now = now }
            end
            x:call("set_RenderOutputID", now)
        end
    end
end
sdk.hook(sdk.find_type_definition("chainsaw.AssistLightController"):get_method("updateFromCameraInfo"), function(args)
    if not C.p2 or lamp.off.soft then return end
    local a = sdk.to_managed_object(args[2])
    local go = a and a:read_qword(OBJECT) or 0
    local who = go ~= 0 and (go == C.body and 2 or go == C.body1 and 1)
    if not who then return end
    try("soft light", only, who, a)
    if who == 1 or a:read_qword(FOLLOWS) ~= 0 or not C.framing.ready() then return end       -- without camera 2 the game puts it out
    lamp.two = { a = a, n = C.n }
    return sdk.PreHookResult.SKIP_ORIGINAL      -- camera 2 is not in its place yet
end, nil)
function lamp.step()                            -- every frame, once camera 2 is in its place
    local k, b = lamp.two, lamp.began
    lamp.two = nil
    if k and k.n == C.n then
        trying("soft")
        C.framing.hang(k.a, FOLLOWS, "updateFromCameraInfo")
        lamp.soft = lamp.soft + 1
        if lamp.soft == 60 then
            local l = node(k.a, LIGHT)
            local t = l and l:call("get_GameObject"):call("get_Transform"):call("get_Position")
            if t then say("soft light of player 2: %.2f m from camera 2, on %s", sqrt((t.x - C.eye.x) ^ 2 + (t.y - C.eye.y) ^ 2 + (t.z - C.eye.z) ^ 2), tostring(l:call("get_GameObject"):call("get_DrawSelf"))) end
        end
    end
    if b and C.n - b.n > 600 then lamp.began, lamp.fine[b.what] = nil, true save() end
    local c = lamp.checks[1]
    if c and C.n >= c.n then
        table.remove(lamp.checks, 1)
        if alive(c.c) then say("lamp of player %d, three seconds after it %s a dark place: %s", c.who, c.on and "was in" or "left", c.c:call("get_IsLightOn") == true and "on" or "off") end
    end
end
function lamp.leave()                           -- player 2 leaves
    for _, m in pairs(lamp.kept) do if alive(m.x) and m.x:call("get_RenderOutputID") == m.now then m.x:call("set_RenderOutputID", m.was) end end
    lamp.kept, lamp.seen, lamp.two = {}, {}, nil
    if lamp.began then lamp.began = nil save() end
end
function lamp.report()
    return (lamp.off.lamp and "lamps as the game has them this time; " or "") .. (lamp.off.soft and "no soft light for player 2 this time; " or "")
        .. string.format("told player 1 %d times, player 2 %d, late %d; soft light of player 2 in %d frames", lamp.told[1], lamp.told[2], lamp.late, lamp.soft)
end
end)()

---------------------------------------------------------------- turns that the camera makes by itself
-- With the quick turn the camera of a player goes round together with the character, and another button puts it behind the
-- character. The game asks both of the camera of that character, and player 2 has none: on foot it turned around and was
-- left looking at its own camera, and while running nothing happened at all. Camera 2 makes those turns with the numbers of
-- the game: from which angle on, towards where and in how long.
;(function()
local spin = { n = 0, lines = 0 }
C.spin = spin
local WALKS, DOING = 0xF0, 0x270                -- PlayerBaseContext: MoveDirection and State
local QUICK, DOWN = 23, 59                      -- bits of State: in a quick turn, crouching
local STANDING, CROUCHED = 24, 25               -- CameraDefine.PlayerCameraState during a quick turn
local SETTING, TURNS, LIST = 0x398, 0x60, 0x20  -- PlayerBodyUpdater.CameraPositionSetting, the turns of its camera and the list of them
local WHEN, HOW = 0x10, 0x18                    -- of each one: TriggerSetting and TwirlerSetting
local START, LATER, FACES, WALKS_TO = 0, 2, 1, 2        -- TriggerType: at once or after a time; BaseDirectionType: where the character faces or where it goes to
local EASE = { [0] = function(r) return r end, function(r) return r * r end, function(r) return r * (2 - r) end, function(r) return r * r * (3 - 2 * r) end }
local function around(a) return (a + pi) % (2 * pi) - pi end
local function say(...)
    if spin.lines >= 16 then return end
    spin.lines = spin.lines + 1
    log.info(string.format(...))
end
local function facing()                         -- where the character looks
    local b = C.p2:call("get_BodyGameObject")
    local q = b and b:call("get_Transform"):call("get_Rotation")
    return q and math.atan(2 * (q.x * q.z + q.w * q.y), 1 - 2 * (q.x * q.x + q.y * q.y))
end
local function going()                          -- where the stick sends it
    local x, z = C.p2:read_float(WALKS), C.p2:read_float(WALKS + 8)
    return x * x + z * z > 0.01 and math.atan(x, z) or nil
end

---- turning
local function start(k, why)                    -- to: gives the angle; time; ease: how it speeds up; wait; loose: the stick ends it; lasts: while the character does that
    local to = k.to()
    if not to then return false end
    k.from, k.by, k.t, k.level = C.yaw, around(to - C.yaw), 0, C.pitch
    spin.now, spin.n = k, spin.n + 1
    say("camera 2 turns by itself: %s, %.0f degrees in %.2f s", why, math.deg(k.by), k.time)
    return true
end
local function turn(k, dt)
    k.t = k.t + dt
    local t = k.t - (k.wait or 0)
    if t < 0 then return end
    local to = k.live and k.to()
    if to then k.by = k.by + around(to - k.from - k.by) end     -- the goal moves: always round the same side, so that it never jumps
    local e = k.time > 0 and EASE[k.ease](min(1, t / k.time)) or 1
    C.yaw = (k.from + k.by * e) % (2 * pi)
    if k.pitch then C.pitch = max(C.low, min(C.high, k.level + (k.pitch - k.level) * e)) end
    if t >= k.time then spin.now = nil end
end

---- on foot
local function made(o)                          -- one of the turns in the settings of the game
    local w, h = o and node(o, WHEN), o and node(o, HOW)
    if not w or not h then return end
    return { state = w:read_dword(0x10), at = w:read_dword(0x14), wait = w:read_float(0x18), to = h:read_dword(0x10), pitch = h:read_float(0x20), yaw = h:read_float(0x24), time = h:read_float(0x30),
        turns = h:read_byte(0x34) ~= 0, tilts = h:read_byte(0x35) ~= 0, loose = h:read_byte(0x36) ~= 0, live = h:read_byte(0x38) ~= 0, lasts = h:read_byte(0x39) ~= 0, ease = h:read_dword(0x3C) }
end
local function read()                           -- the ones of the character that player 2 is
    local u = C.p2:call("get_BodyUpdater")
    local s = u and node(u, SETTING)
    local d = s and node(s, TURNS)
    local l = d and node(d, LIST)
    local a, all, out = l and node(l, 0x10), {}, {}
    for i = 0, a and min(l:read_dword(0x18), a:read_dword(0x1C), 64) - 1 or -1 do
        local k = made(node(a, 0x20 + i * 8))
        if k then
            all[#all + 1] = k
            out[#out + 1] = string.format("%d/%d%s to %d%+.0f %.2fs e%d%s", k.state, k.at, k.wait > 0 and string.format(" after %.2f", k.wait) or "", k.to, math.deg(k.yaw), k.time, k.ease,
                (k.live and " live" or "") .. (k.tilts and string.format(" up %.0f", math.deg(k.pitch)) or "") .. (k.turns and "" or " still"))
        end
    end
    spin.of, spin.all = C.body, all
    say("turns that the camera of the game makes by itself, %d: %s", #all, table.concat(out, "; "):sub(1, 400))
end
local function quick(state)                     -- the quick turn, as the game has it for that camera
    for _, k in ipairs(spin.all) do
        if k.state == state and k.turns and (k.at == START or k.at == LATER) and (k.to == FACES or k.to == WALKS_TO) and EASE[k.ease] and k.time >= 0 and k.time < 3 and abs(k.yaw) < 7 then return k end
    end
end
local function watch()                          -- every frame
    if spin.of ~= C.body then read() end
    local s = C.p2:read_qword(DOING)
    local on = s >> QUICK & 1 ~= 0
    spin.quick = on
    if not on then spin.done = nil return end
    if spin.done then return end
    spin.done = true
    local k = quick(s >> DOWN & 1 ~= 0 and CROUCHED or STANDING)
    if k and start({ to = function() local a = k.to == FACES and facing() or k.to == WALKS_TO and going() return a and a + k.yaw end, time = k.time, ease = k.ease, wait = k.at == LATER and k.wait or 0,
        pitch = k.tilts and abs(k.pitch) < 1 and k.pitch or nil, loose = k.loose, live = k.live, lasts = k.lasts }, "a quick turn") then return end
    local to = going() or (facing() or C.yaw) + pi          -- the game has nothing for it: to where the stick points, which is behind
    start({ to = function() return to end, time = 0.45, ease = 3 }, "a quick turn, with our numbers")
end
function spin.step(dt, stick)                   -- every frame; true while the right stick has to wait
    if not C.p2 or not C.yaw or not C.play or not C.head then spin.now, spin.done = nil, nil return false end
    if C.menu then return spin.now ~= nil end
    watch()
    local k = spin.now
    if not k then return false end
    if k.loose and stick or k.lasts and not spin.quick then spin.now = nil return false end
    turn(k, dt)
    return true
end

---- running, and the button that puts it behind the character
local HEAD = 0x20                               -- of any action of a player: its PlayerHeadUpdater
local function asked(name, least, seconds, to, why)     -- where the angle under which nothing is done and the time are
    sdk.hook(sdk.find_type_definition("chainsaw.PlayerBehaviorTreeAction_BT_" .. name):get_method("resetCameraMoveTarget"), function(args)
        local st = thread.get_hook_storage()
        st.of, st.yes = nil, nil
        local a = C.head and C.p2 and C.yaw and sdk.to_managed_object(args[2])
        if not a or a:read_qword(HEAD) ~= C.head then return end
        st.of = true
        try("turn of camera 2", function()
            local yaw = to()
            if not yaw then return end
            local far = math.deg(math.acos(max(-1, min(1, cos(yaw - C.yaw) * cos(C.pitch or 0)))))
            if far > a:read_float(least) then st.yes = start({ to = function() return yaw end, time = max(0, min(3, a:read_float(seconds))), ease = 0 }, why) end
        end)
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, function(ret)
        local st = thread.get_hook_storage()
        if not st.of then return ret end
        st.of = nil
        return sdk.to_ptr(st.yes and 1 or 0)    -- with a yes the character goes on the same way until the stick moves
    end)
end
asked("RequestQuickTurn", 0x38, 0x3C, going, "a quick turn while running")
asked("ResetCamera", 0x30, 0x34, facing, "to be behind player 2")
function spin.report() return string.format("camera 2 turned by itself %d times", spin.n) end
end)()

---------------------------------------------------------------- aim assist
-- The game can take the camera to an enemy when the player starts to aim, and keep it there. It does that with the camera
-- of player 1, and only in the easiest mode. This is the same for camera 2, with an option of its own, because the one who
-- comes over to play is often the one who needs it. It goes to the chest of the enemy closest to the crosshair, if there
-- is nothing in between, and the stick always comes first.
;(function()
local assist = { n = 0, lines = 0, game = 0 }
C.assist = assist
local LIKE, SNAP, FOLLOW = -1, 1, 2             -- the option: as player 1 has it, once, and from then on
local OPTION, TIME, SETTLES = 68, 0.1, 0.4      -- OptionID.ControllerAimAssist; the seconds the game takes to get there, and what camera 2 takes to come close
local FAR, WIDE, STAYS = 25, 0.35, 0.09         -- metres; how far from the crosshair, in radians: when it starts, and once it follows
local BONE = "Spine_2"
local function around(a) return (a + pi) % (2 * pi) - pi end
local function mode()
    if C.set.assist ~= LIKE then return C.set.assist end
    if C.n >= (assist.look or 0) then
        assist.look = C.n + 120
        local all = single("chainsaw.OptionManager")
        local may = all and sdk.find_type_definition("chainsaw.option.OptionDefinition"):get_method("isAimAssistSelectable"):call(nil)
        assist.game = may == true and all:call("getCurrentOptionValue(chainsaw.option.OptionID)", OPTION) or 0
    end
    return assist.game
end
local function living(e)
    if e:call("get_Valid") ~= true then return false end
    local hp = e:call("get_HitPoint")
    return hp ~= nil and hp:call("get_IsLive") == true
end
local function spot(k)                          -- its chest; without that bone, about there
    local p = k.bone and k.bone:call("get_Valid") == true and k.bone:call("get_Position")
    if p then return p.x, p.y, p.z end
    p = k.e:call("get_Position")
    return p.x, p.y + 1.1, p.z
end
local function clear(k)
    local x, y, z = spot(k)
    local o = C.eye
    local d = wall(o.x, o.y, o.z, x, y, z)
    return not d or d > sqrt((x - o.x) ^ 2 + (y - o.y) ^ 2 + (z - o.z) ^ 2) - 0.5
end
local function pick(wide)
    local list, me, all = manager():call("get_EnemyContextList"), C.p2:call("get_Position"), {}
    local o, f = C.eye, C.fwd
    for i = 0, (list and list:call("get_Count") or 0) - 1 do
        local e = list:call("get_Item", i)
        local p = e and living(e) and e:call("get_Position")
        local dx, dz = p and p.x - me.x or 99, p and p.z - me.z or 99
        if dx * dx + dz * dz < FAR * FAR and dx * f.x + dz * f.z > 0.3 then      -- in front of player 2, not only of its camera
            local b = e:call("get_BodyGameObject")
            local t = b and b:call("get_Transform")
            local k = { e = hold(e), bone = t and hold(t:call("getJointByName(System.String)", BONE)) }
            local x, y, z = spot(k)
            x, y, z = x - o.x, y - o.y, z - o.z
            k.far = max(0.01, sqrt(x * x + y * y + z * z))
            k.off = math.acos(max(-1, min(1, (x * f.x + y * f.y + z * f.z) / k.far)))
            if k.off < min(wide, max(0.07, wide * 8 / k.far)) then all[#all + 1] = k end        -- from 8 metres on, as wide as it is there
        end
    end
    table.sort(all, function(a, b) return a.off < b.off end)
    for i = 1, min(3, #all) do if clear(all[i]) then return all[i] end end
end
function assist.step(dt, stick)                 -- every frame, once the stick has turned camera 2
    local how = C.aim and C.p2 and C.yaw and C.eye and C.play and not C.close and not C.menu and not C.bag.on and not C.two.down and not C.two.held and not C.board.holds(2) and mode() or 0
    if how ~= SNAP and how ~= FOLLOW then assist.on, assist.who = nil, nil return end
    if not assist.on then
        assist.on, assist.t, assist.quiet, assist.again = true, 0, 0, 0
        assist.who = not stick and pick(WIDE) or nil
        local k = assist.who
        if k then
            assist.n = assist.n + 1
            if assist.n <= 12 then log.info(string.format("aim assist of player 2: an enemy %.1f m away, %.0f degrees from the crosshair%s", k.far, math.deg(k.off), k.bone and "" or ", without a chest")) end
        end
    end
    if stick then assist.who, assist.quiet = nil, 0 return end
    assist.t, assist.quiet = assist.t + dt, assist.quiet + dt
    if not assist.who and how == FOLLOW and assist.quiet > 0.3 and C.n >= assist.again then
        assist.who, assist.again = pick(STAYS), C.n + 8
    end
    local k = assist.who
    if not k then return end
    if not living(k.e) or C.n >= (k.look or 0) and not clear(k) then assist.who = nil return end
    if C.n >= (k.look or 0) then k.look = C.n + 10 end
    local x, y, z = spot(k)
    x, y, z = x - C.eye.x, y - C.eye.y, z - C.eye.z
    local flat = sqrt(x * x + z * z)
    if flat < 0.3 then return end
    local yaw, pitch = around(math.atan(x, z) - C.yaw), math.atan(y, flat) - C.pitch
    local left = TIME - assist.t + dt           -- what is left of the way there: fast at first and then slower
    local share, most = 1, 99
    if left > 0 then share = min(1, 2 * dt / left) elseif assist.t > SETTLES then share, most = 1 - math.exp(-9 * dt), 1.5 * dt end
    C.yaw = (C.yaw + max(-most, min(most, yaw * share))) % (2 * pi)
    C.pitch = max(C.low, min(C.high, C.pitch + max(-most, min(most, pitch * share))))
    if how == SNAP and assist.t >= SETTLES then assist.who = nil end
end
function assist.report() return string.format("aim assist of player 2: %d times, the one of player 1 is %s", assist.n, tostring(assist.game)) end
end)()

local function aim_camera()
    if not cam.on then return end
    local who = C.p2 or C.p1
    if not who then return end
    local mgo, mcam = main_camera()
    local mt = mgo and mgo:call("get_Transform")
    if not C.yaw then                           -- start looking where player 1 looks; cameras look along their -Z axis
        if not mt then return end
        local z = mt:call("get_AxisZ")
        C.yaw, C.pitch = math.atan(-z.x, -z.z), -0.12
    end
    local p = who:call("get_Position")
    local want = C.aim and 1.05 or 2.1
    C.dist = (C.dist or want) + (want - (C.dist or want)) * 0.18
    C.kick.ready()
    local qx, qy, qz, qw = C.kick.view()        -- it turns before it finds its place, as the one of the game: a kick moves both
    local fx, fy, fz = C.kick.ahead(qx, qy, qz, qw)
    -- from the head to where the camera would be; it stops short of walls and of player 1
    local hy, ox, oy, oz
    local w = try("numbers of the camera", C.framing.place, p, Quaternion.new(qw, qx, qy, qz))
    if w then
        hy, ox, oy, oz, C.dist = w.y, w.ox, w.oy, w.oz, w.back
        cam.fov = C.framing.half(w.fov)
    else
        local rx, ry, rz, side = 1 - 2 * (qy * qy + qz * qz), 2 * (qx * qy + qw * qz), 2 * (qx * qz - qw * qy), 0.42
        hy = p.y + 1.5 * cast.fit.tall
        ox, oy, oz = rx * side - fx * C.dist, ry * side - fy * C.dist, rz * side - fz * C.dist
        cam.fov = cam.usual or cam.fov
    end
    local full = max(0.1, sqrt(ox * ox + oy * oy + oz * oz))
    local free, close = 1, w and C.lens.close(w.state)
    C.close = close
    if C.p2 and not close then                  -- behind its gun it is inside its own body, where nothing else is
        local d = try("camera 2 and walls", wall, p.x, hy, p.z, p.x + ox * 1.12, hy + oy * 1.12, p.z + oz * 1.12)
        if d then free = min(free, max(0.12, (d - 0.2) / full)) C.walls = (C.walls or 0) + 1 end
        local q = C.p1 and C.p1:call("get_Position")
        local f = q and abs(q.y - p.y) < 1.7 and person(q, p.x, p.z, p.x + ox, p.z + oz)
        if f then free = min(free, max(0.3, f - 0.1)) end
    end
    local was = C.free or 1
    C.free = free < was and free or was + (free - was) * (close and 0.3 or 0.12)        -- closes in at once, moves back slowly
    C.back = max(0, C.dist * C.free)            -- to be beside player 2, along the line of sight
    local at, turn = Vector3f.new(p.x + ox * C.free, hy + oy * C.free, p.z + oz * C.free), Quaternion.new(qw, qx, qy, qz)
    if try("shake", C.kick.shake, at, turn, cam.c) == false then at, turn = Vector3f.new(p.x + ox * C.free, hy + oy * C.free, p.z + oz * C.free), Quaternion.new(qw, qx, qy, qz) end
    fx, fy, fz = C.kick.ahead(turn.x, turn.y, turn.z, turn.w)
    C.eye, C.fwd = { x = at.x, y = at.y, z = at.z }, { x = fx, y = fy, z = fz }
    C.see_yaw, C.see_pitch = C.kick.angles(fx, fy, fz)
    cam.tr:call("set_Position", at)
    cam.tr:call("set_Rotation", turn)
    local z = mt and mt:call("get_AxisZ")
    C.kick.measure(z and select(2, C.kick.angles(-z.x, -z.y, -z.z)), C.see_pitch)
    if cam.fov then cam.c:call("set_FOV", cam.fov) end
    try("camera lent to player 2", C.framing.stand, turn, mcam)
    try("aim of both", C.framing.measure, mt, mcam)
    try("scope of player 2", C.lens.step, w and w.state, mt and mt:call("get_Position"), z and { x = -z.x, y = -z.y, z = -z.z })
    try("focus of camera 2", C.framing.focus)
end

---------------------------------------------------------------- doors for player 2
-- The game keeps one list of things to interact with for each player, but files player 2 with the allies, has no button
-- for it and draws no icon for a character without a camera of its own. Doors,
-- loose items, ladders, chests and furniture are allowed; puzzles, shops and typewriters were made for player 1 alone.
local WORK_BODY, WORK_KEY = 0x30, 0x70          -- InteractTriggerKey.WorkKey: who is there, and the trigger
local WORK_AREA = 0x28                          -- and the area of the trigger that was reached
local KEY_SET, KEY_KIND, KEY_CHECK = 0x14C, 0x150, 0xA0         -- InteractTriggerKey._InputKey (has value, then the value), KeyCheck
local SECOND, INTERACT, HOLD, HOLD_CUSTOM = 1, 1, 2, 3          -- WorkIndex.Pl2, InputKeyType.Interact, KeyCheckType
local use = { seen = {}, logged = 0, bits = {}, done = 0 }
local function of_p2(p)                         -- the entry, if it belongs to player 2
    if not C.body or C.body == 0 then return end
    local w = sdk.to_managed_object(p)
    return w and w:read_qword(WORK_BODY) == C.body and w or nil
end
local function key_kind(k) return k:read_byte(KEY_SET) ~= 0 and k:read_dword(KEY_KIND) or INTERACT end
use.MORE = { "GmUprightLadder", "GmLadder", "GmLowChest", "GmOpenBox", "GmItemBox", "GmSmoothWoodBox", "GmGrateBox", "GmShelves", "GmDumpster", "GmLocker", "GmTerrainActBase" }
function use.other(go)                          -- ladders, chests and furniture that opens: the game asks nothing of player 1 there
    for _, t in ipairs(use.MORE) do
        local x = sdk.find_type_definition("chainsaw." .. t) and comp(go, "chainsaw." .. t)
        if x then return x end
    end
end
local function door_of(k)                       -- what the trigger belongs to, looked up when it changes
    local a = addr(k)
    if use.key == a and C.n - use.at < 60 then use.at = C.n return use.door end
    use.key, use.at, use.door, use.item = a, C.n, false, nil
    local kind = k:get_type_definition():get_full_name()
    local go = k:call("get_Owner")
    local d = go and comp(go, "chainsaw.GmDoorBase")
    local it = go and not d and comp(go, "chainsaw.DropItem")
    use.item = it and hold(it) or nil
    local more = go and not d and not it and use.other(go)
    use.door = (d ~= nil or it ~= nil or more) and kind == "chainsaw.InteractTriggerKey" or false
    local name = (go and tostring(go:call("get_Name")) or "?") .. ", " .. kind
    if not use.seen[name] and use.logged < 60 then
        use.seen[name], use.logged = true, use.logged + 1
        log.info(string.format("player 2 is next to %s: %s, check %d, key %d", name, d and d:get_type_definition():get_full_name() or it and "an item" or more and more:get_type_definition():get_full_name() or "something it cannot use yet", k:read_dword(KEY_CHECK), key_kind(k)))
    end
    return use.door
end
-- Most doors are not opened with a button: the game waits for the left stick to push towards them, within 45 degrees and
-- for a moment. Running into one that way bursts it open. The reading below is the one of player 2, against camera 2.
local STICK_ANY, STICK_LAST, ALONG_X = 7, 11, 10                -- InputKeyType.StickAny to StickXM; the last two are sideways
local PUSH = cos(pi / 4)
local function by_stick(k) local n = key_kind(k) return n >= STICK_ANY and n <= STICK_LAST, n end
local function pushes(k)
    local yes, kind = by_stick(k)
    if not yes or C.m < 0.3 or not C.yaw then return false end
    if kind == STICK_ANY then return true end
    local t = k:call("get_Owner"):call("get_Transform")
    local q, at, me = t:call("get_Rotation"), t:call("get_Position"), C.p2:call("get_Position")
    local ax, az = 2 * (q.x * q.z + q.w * q.y), 1 - 2 * (q.x * q.x + q.y * q.y)     -- the way the door faces
    if kind >= ALONG_X then ax, az = az, -ax end
    if (at.x - me.x) * ax + (at.z - me.z) * az < 0 then ax, az = -ax, -az end       -- from player 2 to the door
    local x, z = sin(C.yaw), cos(C.yaw)
    local dx, dz = x * C.y - z * C.x, z * C.y + x * C.x
    return dx * ax + dz * az >= PUSH * sqrt((dx * dx + dz * dz) * (ax * ax + az * az))
end
local function hidden(p)                        -- an item behind a wall or a closed door, seen neither from the head nor from the waist
    if use.sight and use.sight_of == use.key and C.n - use.sight_n < 15 then return use.sight == 2 end
    local me = C.p2:call("get_Position")
    local n = 0
    for _, h in ipairs({ 1.5, 0.9 }) do
        local hit = wall(me.x, me.y + h, me.z, p.x, p.y, p.z)
        local dx, dy, dz = p.x - me.x, p.y - me.y - h, p.z - me.z
        if hit and hit < sqrt(dx * dx + dy * dy + dz * dz) - 0.5 then n = n + 1 end
    end
    use.sight, use.sight_of, use.sight_n = n == 2 and 2 or 1, use.key, C.n
    if n == 2 then use.behind = (use.behind or 0) + 1 end
    return n == 2
end
local function near(w)                          -- remembers where the icon goes; true if player 2 may use it
    local k = node(w, WORK_KEY)
    if not k or not door_of(k) then return false end
    local p = k:call("getIconPos(via.GameObject, chainsaw.collision.GimmickSensorUserData)", node(w, WORK_BODY), node(w, WORK_AREA))
    if use.item and p and hidden(p) then return false end
    if p then C.icon = { x = p.x, y = p.y, z = p.z, n = C.n, stick = by_stick(k) } end
    return true, k
end
function use.known(w) local k = node(w, WORK_KEY) return k and door_of(k) end
local function wants(w)                         -- the button of player 2 instead of the one of player 1
    local ok, k = near(w)
    if not ok or not cam.on or C.menu or not C.play then return false end
    local check, go = k:read_dword(KEY_CHECK), false
    if check == HOLD or check == HOLD_CUSTOM then
        go = C.using and C.press_t ~= nil and os.clock() - C.press_t >= k:call("get_KeyHoldDownSec")
    else go = C.press ~= nil and C.n - C.press <= 3 end
    local how, t = "button", os.clock()
    if not go and pushes(k) then
        if use.pushed ~= addr(k) or C.n - use.push_n > 3 then use.pushed, use.push_t = addr(k), t end
        use.push_n = C.n
        how, go = "stick", t - use.push_t >= ((check == HOLD or check == HOLD_CUSTOM) and k:call("get_KeyHoldDownSec") or 0) and t - (use.last or 0) > 0.5
    end
    if not go then return false end
    C.press, C.press_t, use.last = nil, nil, t
    use.done = use.done + 1
    if use.done <= 30 then log.info(string.format("player 2 uses the %s %s: %s, running %s", use.item and "item" or "door or object", tostring(k:call("get_Owner"):call("get_Name")), how, tostring(C.p2:call("get_IsRun")))) end
    return true
end
local INTERACTIONS, WORK = sdk.find_type_definition("chainsaw.InteractManager"), sdk.find_type_definition("chainsaw.InteractTriggerKey.WorkKey")
sdk.hook(INTERACTIONS:get_method("activateHitArea"), function(args)
    if not C.body or sdk.to_int64(args[3]) ~= C.body then return end
    args[5] = sdk.to_ptr(SECOND)
    use.hits = (use.hits or 0) + 1
end, nil)
sdk.hook(WORK:get_method("getInputBit"), function(args)
    local st = thread.get_hook_storage()
    st.kind, st.two = nil, nil
    local w = sdk.to_managed_object(args[2])
    local k = w and node(w, WORK_KEY)
    if k then st.kind, st.two = key_kind(k), of_p2(args[2]) ~= nil end
end, function(ret)
    local st = thread.get_hook_storage()
    if not st.kind then return ret end
    local b = sdk.to_int64(ret) & 0x3FFFF       -- without the directions of the stick
    if not st.two then
        if b ~= 0 then use.bits[st.kind] = b end
        return ret
    end
    b = use.bits[st.kind] or CROSS
    C.use_bit = b
    return sdk.to_ptr(b)
end)
sdk.hook(WORK:get_method("checkInput"), function(args)
    local st = thread.get_hook_storage()
    st.two = nil
    local w = of_p2(args[2])
    if not w then return end
    st.two = true
    st.go = try("door", wants, w) == true
    return sdk.PreHookResult.SKIP_ORIGINAL
end, function(ret)
    local st = thread.get_hook_storage()
    if not st.two then return ret end
    return sdk.to_ptr(st.go and 1 or 0)
end)
for _, m in ipairs({ "requestDrawKeyIcon", "requestDrawNoticeIcon" }) do
    sdk.hook(WORK:get_method(m), function(args)
        if C.twin.doing == sdk.to_int64(args[2]) then return end
        local w = of_p2(args[2])
        if not w then return end
        local key = m == "requestDrawKeyIcon"
        local ok = try("icon", key and near or use.known, w)
        if ok and C.twin.usable(44) and cam.on and not C.menu and C.play then
            if key then C.twin.later(w, "requestDrawKeyIcon(chainsaw.InteractTriggerKey.OverrideDisable)", sdk.to_int64(args[3]) & 0xFFFFFFFF) else C.twin.later(w, "requestDrawNoticeIcon()") end
        end
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, nil)
end
sdk.hook(sdk.find_type_definition("chainsaw.GmDoorBase"):get_method("onStartOpen"), function(args)
    if not C.p1 or not C.p2 or (use.opens or 0) >= 40 then return end                -- for the report
    use.opens = (use.opens or 0) + 1
    local a, b = sdk.to_int64(args[4]) & 0xFF, sdk.to_int64(args[5]) & 0xFF
    try("door opens", function() log.info(string.format("a door opens: %d %d; running: player 1 %s, player 2 %s", a, b, tostring(C.p1:call("get_IsRun")), tostring(C.p2:call("get_IsRun")))) end)
end, nil)
local function plate(x, y)                      -- the size and look of the buttons the game draws for player 1
    draw.filled_circle(x, y, 11, 0x80202020)
    draw.outline_circle(x, y, 11.8, 0xFFD8D8D8)
end
local function cross(x, y)
    local a, b = 4.6, 1.5                       -- half the length and the thickness of each stroke, seen at 45 degrees
    draw.filled_quad(x - a - b / 2, y - a + b / 2, x - a + b / 2, y - a - b / 2, x + a + b / 2, y + a - b / 2, x + a - b / 2, y + a + b / 2, 0xFFF0F0F0)
    draw.filled_quad(x + a - b / 2, y - a - b / 2, x + a + b / 2, y - a + b / 2, x - a + b / 2, y + a + b / 2, x - a - b / 2, y + a - b / 2, 0xFFF0F0F0)
end
local function project(p, free)                  -- where camera 2 sees a point, kept inside its half unless it is asked for as it is, and how far away
    if not p or not C.eye or not cam.fov then return end
    local x, y, z, f = p.x - C.eye.x, p.y - C.eye.y, p.z - C.eye.z, C.fwd
    local l = sqrt(f.x * f.x + f.z * f.z)
    local rx, rz = -f.z / l, f.x / l            -- to the right of the camera
    local depth = x * f.x + y * f.y + z * f.z
    if depth < 0.2 then return end
    local k = 480 / math.tan(math.rad(cam.fov) / 2) / depth
    local sx = 1440 + (x * rx + z * rz) * k
    local sy = 540 - (x * -rz * f.y + y * (rz * f.x - rx * f.z) + z * rx * f.y) * k
    if free then return sx, sy, depth end
    return max(1000, min(1880, sx)), max(80, min(1000, sy)), depth
end
local function door_icon()                      -- the button over the door, on the half of player 2
    local i = C.icon
    if not i or C.n - i.n > 4 or C.twin.on(44) then return end
    local sx, sy, depth = project(i)
    if not sx then return end
    if not use.shown then use.shown = true log.info(string.format("door icon of player 2 at %.0f %.0f, %.1f m away", sx, sy, depth)) end
    plate(sx, sy)
    if i.stick then                             -- the arrow of the doors that are pushed
        draw.filled_quad(sx - 5.5, sy - 3, sx, sy - 0.4, sx, sy + 5.6, sx - 5.5, sy - 3, 0xFFF0F0F0)
        draw.filled_quad(sx + 5.5, sy - 3, sx, sy - 0.4, sx, sy + 5.6, sx + 5.5, sy - 3, 0xFFF0F0F0)
        return
    end
    cross(sx, sy)
end

---------------------------------------------------------------- items picked up by player 2
-- Everything before and after this step is the one of the game: it reserves the item for whoever asked first, so the two
-- players cannot both have it. Inventories are filed under the kind of character, which leads to the case of player 1.
-- What player 2 can use by itself goes to its own case; weapons, treasures, money and keys are kept by player 1.
local loot = { taken = 0, shared = 0, notes = {} }
loot.ITEM, loot.ID, loot.WHO = 0x190, 0x28, 0x10         -- DropItem.Item, Item.ItemID, InteractActionArgs.Target
loot.OWN = { [1] = "Ammunition", [2] = "Herb", [4] = "Resources", [7] = "Grenade", [8] = "Knife" }        -- ItemType
loot.KIND = sdk.find_type_definition("chainsaw.ItemIDDefine"):get_method("getItemType")
function loot.case() local h = C.p2 and C.p2:call("get_HeadUpdater") return h and h:call("get_InventoryController") end
function loot.name(id) return loot.OWN[loot.KIND:call(nil, id)] end
function loot.note(t) loot.notes[#loot.notes + 1] = { t = t, till = os.clock() + 2.5 } if #loot.notes > 4 then table.remove(loot.notes, 1) end end
function loot.into(case, id, item)              -- how many went in: joining the stacks there are, as for player 1; the short way of the game only looks for an empty place
    local had = case:call("getItemCountSum(chainsaw.ItemID)", id) or 0
    case:call("add(chainsaw.Item, chainsaw.InventorySlotType)", item, 0)
    local n = (case:call("getItemCountSum(chainsaw.ItemID)", id) or 0) - had
    if n > 0 then return n end
    case:call("pickupItem(chainsaw.Item)", item)
    return (case:call("getItemCountSum(chainsaw.ItemID)", id) or 0) - had
end
function loot.take(drop, id)                    -- true if it was settled here
    local name, case = loot.name(id), loot.case()
    if not name or not case or not C.armed then return false end
    local item = drop:call("generateItemData")
    local left = drop:call("getCount") or 0
    if not item or left <= 0 then return true end
    local had = case:call("getItemCountSum(chainsaw.ItemID)", id) or 0
    local n = min(left, loot.into(case, id, item))
    if n > 0 then
        drop:call("addCount", -n, true)         -- only what fitted; the rest stays there
        loot.taken = loot.taken + 1
        C.found = true
        if not C.twin.got(id, n) or not C.twin.on(21) then loot.note(name .. " +" .. n) end
        if C.both and C.set.share then C.both.owe(1, id, n) end
    else loot.note("No room in the case") end
    if loot.taken <= 60 then log.info(string.format("player 2 picks up item %d (%s): %d of %d, carries %d", id, name, n, left, had + max(n, 0))) end
    return true
end
sdk.hook(sdk.find_type_definition("chainsaw.InventoryControllersInfo"):get_method("pickupItem(chainsaw.ContextID, chainsaw.DropItemContext, chainsaw.ItemID, System.Action, System.Action`1<chainsaw.ItemWindowGuiOpenResult>, chainsaw.VrDropItemPickupParam)"), function(args)
    local id = sdk.to_managed_object(args[3])
    if not C.p1 or not C.p2 or not id then return end
    if addr(id) ~= addr(C.p2:call("get_ID")) and (id:call("get_Group") ~= GROUP or id:call("get_Index") ~= INDEX) then return end
    local what = sdk.to_int64(args[5]) & 0xFFFFFFFF
    local ok, mine = pcall(loot.take, sdk.to_managed_object(args[4]), what)
    if not ok then log.info("ERROR item: " .. tostring(mine)) return sdk.PreHookResult.SKIP_ORIGINAL end      -- never both ways
    if mine then return sdk.PreHookResult.SKIP_ORIGINAL end
    loot.shared = loot.shared + 1
    if loot.shared <= 30 then log.info("player 2 picks up item " .. what .. " for player 1") end
    args[3] = sdk.to_ptr(addr(C.p1:call("get_ID")))
end, nil)
-- Whether there is room is asked to the case the item will go to. The game finds a case by the kind of character, which is
-- the same for both players. While something is done for player 2, those who ask get its case: whoever asks when it is
-- called from here (loot.asking), because nothing else gets to run in the meantime, and one thread when it is the game that
-- is doing it (loot.lent), because others may be asking for player 1 at the same time.
loot.lent = {}
sdk.hook(sdk.find_type_definition("chainsaw.DropItem"):get_method("checkEnablePickup"), function(args)
    local st, a, d = thread.get_hook_storage(), sdk.to_managed_object(args[3]), sdk.to_managed_object(args[2])
    st.t = nil
    if not C.body or not C.armed or not a or not d or a:read_qword(loot.WHO) ~= C.body then return end
    local item = d:read_qword(loot.ITEM)
    item = item ~= 0 and sdk.to_managed_object(sdk.to_ptr(item))
    if item and loot.name(item:read_dword(loot.ID)) then st.t = sdk.to_int64(args[1]) loot.lent[st.t] = addr(loot.case()) end
end, function(ret)
    local st = thread.get_hook_storage()
    if st.t then loot.lent[st.t] = nil end
    return ret
end)
sdk.hook(STORE:get_method("findInventoryController(chainsaw.InventoryManager.GetInventoryKey, chainsaw.InventoryControllerBase)"), function(args)
    local st = thread.get_hook_storage()
    local case = loot.asking or loot.lent[sdk.to_int64(args[1])] or 0
    st.case, st.out = case, case ~= 0 and sdk.to_int64(args[4]) or 0
end, function(ret)
    local st = thread.get_hook_storage()
    if st.out ~= 0 and sdk.to_int64(ret) & 0xFF ~= 0 then
        local o = sdk.to_managed_object(sdk.to_ptr(st.case))
        o:write_qword(st.out - st.case, st.case)
        loot.given = (loot.given or 0) + 1
    end
    return ret
end)
-- What player 2 carries is not in the saves of the game: it is kept in a file of ours, one for each slot, written when
-- the game finishes saving and read when it finishes loading. Weapons are always those of player 1; ammunition, herbs and
-- the like, where each thing is, the D-pad, the parts and what was in hand are its own. There is one for each kind of
-- character player 1 is, because each of them has a different case.
loot.FILE = "re4coop_case.json"
loot.kept = json.load_file(loot.FILE) or {}
loot.kept.slots = loot.kept.slots or {}
loot.now = {}
function loot.copy(t) local out = {} for k, v in pairs(t or {}) do out[k] = v end return out end
cast.name = loot.kept.look
C.kept_look = cast.name
function C.keep() loot.kept.look, C.kept_look = cast.name, cast.name json.dump_file(loot.FILE, loot.kept) end
function loot.each(case, f)                     -- the items of a case that player 2 has of its own
    if not case then return end
    local list = case:call("getItems()")
    for i = 0, (list and list:call("get_Count") or 0) - 1 do
        local item = list:call("get_Item", i)
        local id = item and item:call("get_ItemId")
        local name = id and loot.name(id)
        if name and name ~= "Knife" then f(id, item) end
    end
end
function loot.count(case)
    local out = {}
    loot.each(case, function(id, item) out[tostring(id)] = (out[tostring(id)] or 0) + (item:call("get_CurrentItemCount") or 0) end)
    return out
end
function loot.snap()                            -- what it carries and how its player has it, or nil if that cannot be told any more
    local case = C.p2 and C.armed and C.p2:call("get_Valid") == true and loot.case()
    if not case or not contents(case) then return nil end
    local items, l = loot.count(case), try("places in its case", C.bag.layout)         -- without them, what it carries still counts
    if l and #l.things == 0 or not l and not next(items) then return nil end
    return { items = items, found = C.found, layout = l }
end
function C.remember()                           -- every few seconds, and when player 2 leaves for a moment: it comes back with the same
    if loot.fresh or not S.kind then return end -- a load has just said what it carries
    loot.now[tostring(S.kind)] = loot.snap() or loot.now[tostring(S.kind)]
end
function C.forget()                             -- and the next time it gets what player 1 has
    if S.kind then loot.now[tostring(S.kind)] = nil end
    loot.fresh, loot.parts, C.found, C.bag.gone = nil, nil, nil, {}
end
function loot.same(l, case, loaded)             -- is this of the game being played? a weapon keeps its identifier for good
    local have, all, known = {}, 0, 0
    for _, x in ipairs(C.slots(contents(case))) do
        local item = node(x, 0x10)
        if item then have[item:read_qword(0x18) .. " " .. item:read_qword(0x20)], have[item:call("get_ItemId")] = true, true end
    end
    for _, x in ipairs(l and l.things or {}) do
        local id, key = C.bag.key_of(x)
        if not loot.name(id) then
            if have[key] then return true end
            all, known = all + 1, known + (have[id] and 1 or 0)
        end
    end
    return loaded and known * 2 >= all or all == 0          -- the slot that was loaded says it is, so there it takes less
end
function loot.give(case, id, n)
    while n > 0 do
        local item = sdk.create_instance("chainsaw.Item"):add_ref()
        item:call(".ctor(chainsaw.ItemID, System.Int32)", id, 1)
        local k = max(1, min(n, item:call("get_StackMax") or 1))
        item:call("setItemCount", k)
        local had = case:call("getItemCountSum(chainsaw.ItemID)", id) or 0
        case:call("pickupItem(chainsaw.Item)", item)
        if (case:call("getItemCountSum(chainsaw.ItemID)", id) or 0) <= had then return n end
        n = n - k
    end
    return 0
end
-- Supplies: what it takes to make things, ammunition for the guns they carry and parts that go with them. What is needed
-- comes from the recipes of the game; each thing is made as the one that is bought in the shop, and some cells stay
-- free, because what is made has to go somewhere.
loot.SPARE, loot.SHOP = 12, sdk.find_type_definition("chainsaw.gui.shop.InGameShopGuiUtil"):get_method("constructPurchaseItem(chainsaw.ItemID, System.Int32)")
function loot.needs()                           -- what recipes take that is not made with another one, and how many at once; what most of them take goes first
    local e, need, made, out, n = single("chainsaw.CraftManager"):get_field("_RecipeTable"):get_field("_entries"), {}, {}, {}, 0
    for i = 0, min(200, e:read_dword(0x1C)) - 1 do
        local r, all = cast.at(e, 0x20 + i * 24 + 16), {}           -- hash, next, key, value
        for _, m in ipairs(r and r:call("get_RequiredItems"):get_elements() or {}) do
            local id = m:call("get_ItemID")
            all[id] = (all[id] or 0) + max(1, m:call("get_RequiredNum") or 1)
        end
        for id, k in pairs(all) do
            local x = need[id] or { id = id, n = 0, uses = 0 }
            need[id], x.n, x.uses = x, max(x.n, k), x.uses + 1
        end
        for _, s in ipairs(r and r:call("get_ResultSettings"):get_elements() or {}) do
            local o = s:call("get_Result")
            if o then made[o:call("get_ItemID")] = true end
        end
        n = n + (r and 1 or 0)
    end
    for id, x in pairs(need) do if not made[id] and loot.name(id) then out[#out + 1] = x end end
    table.sort(out, function(a, b) if a.uses ~= b.uses then return a.uses > b.uses end return a.id < b.id end)
    local t = {}
    for i, x in ipairs(out) do t[i] = x.id .. " x " .. x.n end
    log.info("supplies: " .. n .. " recipes, they take " .. table.concat(t, ", "))
    return out
end
function loot.supply(case, who, list)           -- how many things went in, and how many cells are left
    local got, order, guns = {}, {}, {}
    local function free() local l = contents(case):call("getEmptySlotIndexList(chainsaw.InventorySlotType)", 0) return l and l:call("get_Count") or 0 end
    local function up_to(id, f)                 -- until it has as many as f says, which is told how many go in a stack
        local item = loot.SHOP:call(nil, id, 1)
        local top = item and max(1, item:call("get_StackMax") or 1)
        for _ = 1, 8 do
            local left = item and f(top) - (case:call("getItemCountSum(chainsaw.ItemID)", id) or 0) or 0
            if left <= 0 or free() <= loot.SPARE then return end
            item:call("setItemCount", min(left, top))
            local n = loot.into(case, id, item)
            if n <= 0 then return end
            if not got[id] then order[#order + 1] = id end
            got[id] = (got[id] or 0) + n
            item = loot.SHOP:call(nil, id, 1)
        end
    end
    for _, x in ipairs(list) do up_to(x.id, function() return x.n end) end            -- once each
    for _, s in ipairs(C.slots(contents(case))) do
        local g = node(s, 0x10)
        if g and loot.KIND:call(nil, g:call("get_ItemId")) == 5 then guns[#guns + 1] = g end
    end
    for _, g in ipairs(guns) do
        local a = g:call("get_CurrentAmmo")
        if a and a & 0xFFFFFFFF ~= 0xFFFFFFFF then up_to(a, function(top) return top end) end
    end
    local m, body = single("chainsaw.ItemManager"):call("get_WeaponPartsCustomManager"), addr(who == 1 and C.p1 or C.p2)
    loot.parts = loot.parts or {}
    if not loot.parts[who] or loot.parts[who].who ~= body then loot.parts[who] = { who = body } end
    local given = loot.parts[who]
    for _, g in ipairs(guns) do
        local l = m:call("getEquippablePartsList(chainsaw.ItemID)", g:call("get_ItemId"))
        local a = l and node(l, 0x10)
        for i = 0, a and min(l:read_dword(0x18), a:read_dword(0x1C), 2) - 1 or -1 do
            local id = a:read_dword(0x20 + i * 4)
            if not given[id] then given[id] = true up_to(id, function() return 1 end) end       -- once: whoever throws it away does not want it
        end
    end
    for _, x in ipairs(list) do up_to(x.id, function(top) return top > 1 and min(x.n * 3, top * 2) or min(x.n + 1, 3) end) end
    for i, id in ipairs(order) do order[i] = got[id] .. " of " .. id end
    log.info(string.format("supplies for player %d, %d guns: %s; %d cells free", who, #guns, #order > 0 and table.concat(order, ", ") or "nothing", free()))
    return #order, free()
end
function C.supply()
    local h = C.p1:call("get_HeadUpdater")
    local one, two = h and h:call("get_InventoryController"), loot.case()
    if not C.armed or not one or not two or addr(one) == addr(two) or not contents(one) or not contents(two) then return end
    try("case", C.bag.close, "supplies")
    local list, n, full = try("what recipes take", loot.needs) or {}, 0, false
    for i, case in ipairs({ one, two }) do
        local k, left = try("supplies", loot.supply, case, i, list)
        n, full = n + (k or 0), full or left ~= nil and left <= loot.SPARE
    end
    C.found, loot.supplied = true, (loot.supplied or 0) + 1
    if n > 0 then return C.board.say({ en = "Both cases have supplies now", es = "Los dos maletines ya tienen provisiones" }, 4, nil) end
    C.board.say(full and { en = "There is no room for more", es = "No queda lugar para más" } or { en = "Both have enough already", es = "Los dos ya tienen suficiente" }, 4, nil)
end
function C.restore(case, from)                  -- after its case was filled with a copy of from, the one of player 1. Tells how it was arranged
    local loaded, kind, more = loot.fresh, tostring(S.kind), C.topped      -- topped: only so that it has a weapon, so nothing is taken out
    loot.fresh, C.topped = nil, nil
    local had = loot.now[kind] or loot.now.items and { items = loot.now.items, found = loot.now.found }
    if not had or not had.items then return end
    if not loot.same(had.layout, from, loaded) then
        loot.now[kind] = nil
        log.info("what player 2 had is of another game: it starts with what player 1 has")
        return
    end
    local want, l = had.items, had.layout
    if l then try("hands of player 2", C.bag.hands, l) end
    local have, less, plus, lost = loot.count(case), 0, 0, 0
    for id, n in pairs(have) do
        local over = more and 0 or n - (want[id] or 0)
        if over > 0 then case:call("reduce(chainsaw.ItemID, System.Int32)", tonumber(id), over) less = less + over end
    end
    if l then try("room in its case", C.bag.arrange, l) end       -- what is missing goes to the places that are free now
    for id, n in pairs(want) do
        local miss = n - (have[id] or 0)
        if miss > 0 then local k = loot.give(case, tonumber(id), miss) plus, lost = plus + miss - k, lost + k end
    end
    C.found = had.found
    log.info(string.format("case of player 2 as it was: %d taken out, %d put in, %d without room", less, plus, lost))
    return l
end
sdk.hook(sdk.find_type_definition("chainsaw.SaveLoadMenuGuiManager"):get_method("onGameSaveCompleted"), function(args)
    local a = sdk.to_managed_object(args[3])
    local slot = a and a:call("get_SlotId")
    if not slot or slot < 0 or C.arsenal then return end        -- the game also saves things of its own, in none
    try("saving the case", function()
        C.remember()
        local h = not C.p2 and not loot.fresh and C.p1 and C.p1:call("get_HeadUpdater")       -- it left: is what it had of this game?
        local from, kind = h and h:call("get_InventoryController"), h and tostring(C.p1:call("get_KindID"))
        if from and loot.now[kind] and not loot.same(loot.now[kind].layout, from) then loot.now = {} end
        local k, any = tostring(slot), next(loot.now) ~= nil
        if not any and not loot.kept.slots[k] then return end     -- nobody has played as player 2 in it
        loot.kept.slots[k] = any and loot.copy(loot.now) or nil
        C.keep()
        log.info("the game was saved in slot " .. slot .. (any and ": case of player 2 saved too" or ": nothing of player 2 in it any more"))
    end)
end, nil)
sdk.hook(sdk.find_type_definition("chainsaw.SaveLoadMenuGuiManager"):get_method("onGameLoadCompleted"), function(args)
    local a = sdk.to_managed_object(args[3])
    local slot = a and a:call("get_SlotId")
    if not slot or slot < 0 then return end
    loot.now, loot.fresh = loot.copy(loot.kept.slots[tostring(slot)]), true
    log.info("the game loaded slot " .. slot .. (next(loot.now) and ": player 2 has a case of its own there" or ": nothing of player 2 there"))
end, nil)
-- What is found, for both: two options of the menu. With the first one, what a player picks up goes to the other one too,
-- as much of it. With the second one, so do the weapons that player 1 finds, buys or improves: player 2 cannot go to the
-- merchant, and without this has them the next time it joins, which is when its case is copied again.
;(function()
local both = { due = {}, gave = 0, guns = 0, better = 0, full = {}, done = {}, edge = {}, FILE = "re4coop_weapons.json", VERSION = 1 }
C.both = both
local GUN, BLADE, IDENT, LEVELS, PATTERN = 5, 6, 0x18, 0x58, 0x60       -- ItemType; Item.ID, WeaponItem.CustomLevelInWeapon and LimitBreakCustomPattern
local LISTS = { [0x18] = 0x50, [0x20] = 0x40, [0x28] = 0x14 }           -- the lists of levels, and the last number of the ones each of them has
local function player1s() local h = C.p1 and C.p1:call("get_HeadUpdater") return h and h:call("get_InventoryController") end
function both.owe(who, id, n)
    if #both.due < 40 then both.due[#both.due + 1] = { who = who, id = id, n = n } end
end
sdk.hook(sdk.find_type_definition("chainsaw.InventoryControllersInfo"):get_method("onPickupedItemBase"), function(args)        -- once it is in the case, and only for what was there to be picked up
    if not C.set.share or not C.p1 or not C.p2 or not C.armed then return end
    local id, what, n = sdk.to_managed_object(args[3]), sdk.to_int64(args[4]) & 0xFFFFFFFF, sdk.to_int64(args[5]) & 0xFFFFFFFF
    if not id or addr(id) ~= addr(C.p1:call("get_ID")) and (id:call("get_Group") ~= GROUP or id:call("get_Index") ~= 0) then return end
    if n > 0 and n < 10000 and loot.name(what) then both.owe(2, what, n) end
end, nil)
local function announce(who, id, n)             -- the line on the side of its half, which is the one of the game
    if who == 2 then
        if not C.twin.got(id, n) or not C.twin.on(21) then loot.note((loot.name(id) or "Weapon") .. " +" .. n) end
        return
    end
    local m = single("chainsaw.ActivityLogManager")
    local r = m and sdk.create_instance("chainsaw.gui.ItemGetLogRequest"):add_ref()
    if not r then return end
    r:call(".ctor(System.Int32, chainsaw.ItemID, chainsaw.gui.LogOwnerType, chainsaw.StatusEffectID)", n, id, 0, -1)
    m:call("requestLog(chainsaw.gui.LogRequestBase, System.Boolean)", r, false)
end
local function put(case, id, n)                 -- made-up things go in the way the supplies do; what did not fit
    for _ = 1, 8 do
        local item = n > 0 and loot.SHOP:call(nil, id, 1)
        if not item then break end
        item:call("setItemCount", min(n, max(1, item:call("get_StackMax") or 1)))
        local k = loot.into(case, id, item)
        if k <= 0 then break end
        n = n - k
    end
    return n
end
local function pay(x)
    local case = x.who == 1 and player1s() or x.who == 2 and loot.case()
    if not case or not contents(case) then return end
    local left = put(case, x.id, x.n)
    both.gave = both.gave + 1
    if both.gave <= 60 then log.info(string.format("item %d for both: %d of %d for player %d", x.id, x.n - left, x.n, x.who)) end
    if x.who == 2 and left < x.n then C.found = true end
    if left < x.n then announce(x.who, x.id, x.n - left) elseif x.who == 2 then loot.note("No room in the case") end
end
both.player1s, both.announce, both.put = player1s, announce, put
---- weapons
local function key(o) return o:read_qword(IDENT) .. " " .. o:read_qword(IDENT + 8) end
local function weapons(case)                    -- by its identifier, which a copy keeps
    local out = {}
    for _, s in ipairs(C.slots(contents(case))) do
        local o = node(s, 0x10)
        local kind = o and loot.KIND:call(nil, o:read_dword(loot.ID))
        if kind == GUN or kind == BLADE then out[key(o)] = o end
    end
    return out
end
function both.levels(o)                         -- everything that was improved in it, to compare
    local l, out = node(o, LEVELS), { o:read_dword(PATTERN) }
    for _, at in ipairs({ 0x18, 0x20, 0x28 }) do
        local list = l and node(l, at)
        local all = list and node(list, 0x10)
        local n = all and min(list:read_dword(0x18), all:read_dword(0x1C), 32) or 0
        out[#out + 1] = "/" .. n
        for i = 0, n - 1 do
            local x = node(all, 0x20 + i * 8)
            for k = 0x10, x and LISTS[at] or 0, 4 do out[#out + 1] = x:read_dword(k) end
        end
    end
    return table.concat(out, " ")
end
local function improve(from, to)                -- the levels of a copy are its own: they are changed for a copy of the ones there are now
    local twin = from:call("getCopy")
    local l = twin and node(twin, LEVELS)
    if not l then return false end
    l:add_ref()                                 -- its item keeps it from now on
    to:write_qword(LEVELS, addr(l))
    to:write_dword(PATTERN, twin:read_dword(PATTERN))
    to:call("onCustomized()")
    local g, eq = ValueType.new(sdk.find_type_definition("System.Guid")), C.p2:call("get_HeadUpdater"):call("get_Equipment")
    g:write_qword(0, to:read_qword(IDENT)) g:write_qword(8, to:read_qword(IDENT + 8))
    if eq then eq:call("onItemCustomized(System.Guid)", g) end      -- the one in hand is told
    return true
end
local function allowed()                        -- asked right before its case is touched: if the game closed the first time that was done, it is not done again
    if both.good then return true end
    if not both.note then
        both.note = json.load_file(both.FILE) or {}
        if both.note.version ~= both.VERSION then both.note = {} end
        if both.note.trying then both.off = true log.info("the game closed while a weapon was being copied: left out this time") end
        both.good = both.note.good
    end
    if both.off or both.good then return not both.off end
    if not both.since then both.since = C.n json.dump_file(both.FILE, { version = both.VERSION, trying = true }) end
    return true
end
local function copy_guns(one, two)
    local a, b, more = weapons(one), weapons(two), 0
    for k, o in pairs(a) do
        local mine, id = b[k], o:read_dword(loot.ID)
        local edge = o:call("get_CurrentDurability") or 0
        if not mine then
            if not C.bag.gone[k] and not both.full[k] and not both.done[k] then
                if not allowed() then return end
                if o:call("isPartsEquipped()") == true then return true end       -- its parts are other items: the whole case is copied again
                local had, twin = two:call("getItemCountSum(chainsaw.ItemID)", id) or 0, o:call("getCopy")
                if twin then two:call("pickupItem(chainsaw.Item)", twin) end
                if (two:call("getItemCountSum(chainsaw.ItemID)", id) or 0) > had then
                    both.done[k], both.guns, C.found = true, both.guns + 1, true
                    log.info("player 2 gets the weapon player 1 has now: item " .. id)
                    announce(2, id, 1)
                else
                    both.full[k] = true
                    log.info("no room in the case of player 2 for item " .. id)
                    C.board.say({ en = "No room in player 2's case for the new weapon", es = "No hay lugar en el maletín del jugador 2 para el arma nueva" }, 5, 2)
                end
            end
        elseif both.levels(o) ~= both.levels(mine) then
            if not allowed() then return end
            if improve(o, mine) then more, both.better = more + 1, both.better + 1 log.info("a weapon of player 2 is improved like the one of player 1: item " .. id) end
        end
        if mine and both.edge[k] and edge > both.edge[k] and edge > (mine:call("get_CurrentDurability") or 0) then       -- player 1 had it repaired
            mine:call("setDurability(System.Int32)", edge)
            log.info("a weapon of player 2 is repaired like the one of player 1: item " .. id)
        end
        both.edge[k] = edge
    end
    if more > 0 then C.board.say({ news = true, en = "Player 2's weapons have the same upgrades now", es = "Las armas del jugador 2 ya tienen las mismas mejoras" }, 5, 2) end
end
function both.step()                            -- every frame
    if both.since and C.n - both.since > 300 then both.good, both.since = true, nil json.dump_file(both.FILE, { version = both.VERSION, good = true }) end
    if not C.p2 or not C.armed or S.stage ~= "ready" then both.due, both.full, both.done, both.edge = {}, {}, {}, {} return end
    if C.menu or C.bag.on then both.look, both.full = C.n + 30, {} end      -- the merchant is there, or somebody is making room
    if not C.play or C.menu or C.armt then return end
    if both.due[1] and (both.due[1].who == 1 or not C.bag.on) then pay(table.remove(both.due, 1)) end
    if not C.set.guns or C.arsenal or both.off or C.bag.on or C.n < (both.look or 0) or C.two.down or C.two.held then return end
    both.look = C.n + 120
    local one, two = player1s(), loot.case()
    if not one or not two or addr(one) == addr(two) or not contents(one) or not contents(two) then return end
    local wide = one:call("get_CurrInventorySize")
    if wide and wide ~= two:call("get_CurrInventorySize") and allowed() and two:call("changeSize(chainsaw.AttacheCaseSize, System.Boolean)", wide, true) == true then      -- only if it is bigger, and before anything else has to go in
        log.info("the case of player 2 is as big as the one of player 1 now: size " .. wide)
        C.board.say({ news = true, en = "Player 2's case is as big as player 1's now", es = "El maletín del jugador 2 ya es tan grande como el del 1" }, 5, 2)
    end
    if copy_guns(one, two) and (both.whole or 0) < 5 then
        both.whole = (both.whole or 0) + 1
        log.info("player 1 has a new weapon with parts on it: the case of player 2 is copied again")
        C.remember()
        C.arms, C.armt = 0, C.n + 5
    end
end
end)()
-- Giving: one more option for ammunition, herbs, resources and grenades, in the case of each player. It is a line of the
-- list of the game: the command it has for selling, which its case does nothing with, and one of the two whose amount is
-- chosen with left and right. Here it has a name of its own, another picture, and its place is right after Examine.
;(function()
local gift = { FILE = "re4coop_gift.json", VERSION = 2, COMMAND = 12, KINDS = { [1] = true, [2] = true, [4] = true, [7] = true }, off = {}, fine = {}, news = {}, wide = {}, n = 0 }
C.gift = gift
local PICTURE, LOOK, DISCARD = 14, 8, 10        -- of the ones there are for commands, a box and an arrow; ItemCommandType
local OPTIONS = sdk.find_type_definition("chainsaw.InventoryManager")
local MENU, CHOOSING = sdk.find_type_definition("chainsaw.AcCommandMenuGuiBehavior"), sdk.find_type_definition("chainsaw.ItemWindowGuiState_AttacheCaseSelectCommand")
local OF, TARGET = 0x40, 0x20                   -- DrawMenuParam.Menu; _CurrEnterParam of that state, with the identifier of the thing
local KIND, READY, COUNT = 0x10, 0x14, 0x18     -- ItemCommandGui: CommandType, Selectable, CurrSelectedCount
local making, sorting = {}, {}                  -- by thread: the list of player 1 while it is being made, and one of ours while it is being put in order
---- if the game closes by itself soon after something new, it is left out the next time
local function save(what) json.dump_file(gift.FILE, { version = gift.VERSION, trying = what, fine = gift.fine }) end
do
    local k = json.load_file(gift.FILE)
    if k and k.version == gift.VERSION then
        gift.fine = k.fine or {}
        if k.trying then
            gift.off[k.trying], gift.fine[k.trying] = true, nil
            log.info("@Giving things to the other player is left out this time: the game closed just after trying it.")
            save()
        end
    end
end
local function trying(what)
    if gift.fine[what] or gift.began then return end
    gift.began = { what = what, at = C.n }
    save(what)
end
---- who gets it
local function name_of(who)
    if who == 2 and cast.now then return cast.now.name end                          -- without a look of its own it is as player 1
    local kind = C.p1 and C.p1:call("get_KindID")
    for _, x in ipairs(cast.all) do if kind == x[2] or kind == x[3] then return x[1] end end
    return kind == 100000 and "Leon" or nil
end
function gift.called(to)
    local a, b = name_of(1), name_of(2)
    local n = to == 1 and a or to == 2 and b
    if not n or a == b then return C.tr("Give to Player " .. to, "Dar al jugador " .. to) end
    return C.tr("Give to " .. n, "Dar a " .. n)
end
local function case_of(who) if who == 1 then return C.both.player1s() end return loot.case() end
function gift.can(to, item, discard)            -- nothing: it is not offered; false: there is no room for it. What cannot be thrown away is not given
    if not C.p1 or not C.p2 or not C.armed or S.stage ~= "ready" or gift.off["list " .. to] or gift.off["give " .. to] then return nil end
    if discard ~= true or not item or not gift.KINDS[loot.KIND:call(nil, item:read_dword(loot.ID))] then return nil end
    local case, own = case_of(to), case_of(3 - to)
    if not case or not own or addr(case) == addr(own) or not contents(case) then return nil end
    return case:call("enableAddItem(chainsaw.Item, chainsaw.AddItemType)", item, 0) == true
end
function gift.hand(to, id, n)                   -- how many of them are in the other case now
    trying("give " .. to)
    local went = n - C.both.put(case_of(to), id, n)
    gift.n = gift.n + 1
    if gift.n <= 60 then log.info(string.format("player %d gives item %d to player %d: %d of %d", 3 - to, id, to, went, n)) end
    if went <= 0 then return 0 end
    C.found = true                              -- the case of player 2 is not the one it had
    gift.news[#gift.news + 1] = { to, id, went }
    return went
end
---- the list
local function each(list, f)                    -- the lines of it
    local all = node(list, 0x10)
    for i = 0, all and min(list:read_dword(0x18), all:read_dword(0x1C), 32) - 1 or -1 do local o = node(all, 0x20 + i * 8) if o and f(o) then return o end end
end
function gift.line(b)                           -- the one of giving, of the panel with the options
    return each(b:get_field("_ItemCommandMenuGui"):get_field("_CommandGuis"), function(o) return o:read_dword(KIND) == gift.COMMAND end)
end
local function place(o)                         -- where something is on the panel, for the report
    local ok, s = pcall(function()
        local p = o:call("get_Position")
        return string.format("%.0f %.0f", p.x, p.y)
    end)
    return ok and s or "?"
end
-- That line was made for a shorter word: the arrow at the left of the amount was on top of the end of a name. There is some
-- room at the other side, so the amount goes that way as far as it needs to, and a name that is still too long is made
-- narrower. The lines are used for any option, so each one is put back before the next list.
local ROOM, SPACE, HALF = 13, 5, 4.5            -- in the units of the panel, as measured on the console: how far the amount can go, between the name and the arrow, and half an arrow
local rows = {}                                 -- by line, how it was
local function sized(o, m) local z = o:call(m) if z then return z:get_field("w"), z:get_field("h") end end
local function letters(r, k)                    -- the name, narrower
    if not r.w or k == r.k then return end
    r.k = k
    local z = ValueType.new(sdk.find_type_definition("via.Size"))
    z:set_field("w", r.w * k + 0.0) z:set_field("h", r.h + 0.0)
    r.text:call("set_FontSize(via.Size)", z)
end
local function amount_at(r, x) r.at = x r.panel:call("set_Position", Vector3f.new(x, r.y, r.z)) end
local function fit(r, wide)                     -- wide: what the name takes with its own letters
    local free = r.x - r.arrow - HALF - SPACE - r.from
    if not (free > 50 and free < 200) then free = 97 end        -- they do not hang from the same thing
    local move = max(0, min(ROOM, wide - free))
    r.move = move
    amount_at(r, r.x + move)
    letters(r, min(1, (free + move) / wide))
end
local function back(b)                          -- every line as it was
    if not next(rows) then return end
    local g = b:get_field("_ItemCommandMenuGui")
    local all = g and g:get_field("_CommandGuis")
    if not all then return end
    each(all, function(o)
        local r = rows[addr(o)]
        rows[addr(o)] = nil
        if r and addr(o:get_field("_CommandText")) == addr(r.text) then letters(r, 1) amount_at(r, r.x) end
    end)
end
local function named(b, to)
    local o = gift.line(b)
    if not o then return end
    local text, n, name = o:get_field("_CommandText"), o:get_field("_ItemCommandNumGui"), gift.called(to)
    text:call("set_Message(System.String)", name)
    o:get_field("_IconTexture"):call("set_UVPatternNo", PICTURE)
    if not gift["told" .. to] then
        gift["told" .. to] = true
        log.info(string.format("giving: %s, its text at %s; how many at %s, between %s and %s", name, place(text), place(n:get_field("_RootPanel")), place(n:get_field("_CursorLeftTex")), place(n:get_field("_CursorRightTex"))))
    end
    local panel = n:get_field("_RootPanel")
    local p, q, a = panel:call("get_Position"), text:call("get_Position"), n:get_field("_CursorLeftTex"):call("get_Position")
    local w, h = sized(text, "get_FontSize")
    local r = { to = to, name = name, text = hold(text), panel = hold(panel), x = p.x, y = p.y, z = p.z, from = q.x, arrow = max(10, min(60, -a.x)), k = 1, n = C.n }
    if w and w > 4 and w < 200 and h and h > 4 and h < 200 then r.w, r.h = w, h end
    rows[addr(o)] = r
    r.guess = 8.2 * #name:gsub("[\128-\191]", "")
    fit(r, gift.wide[name] or r.guess)
end
local function measure()                        -- how wide it really is, which is known once it has been drawn
    for _, r in pairs(rows) do
        local age = C.n - r.n
        if age == 3 or age == 12 or age == 40 then
            local p, w = r.panel:call("get_Position"), sized(r.text, "get_DisplaySize")
            local moved = abs(p.x - r.at) > 0.5                 -- one of its animations has put it where it was
            w = w and w / r.k
            local fine = w and w > r.guess * 0.6 and w < r.guess * 1.6
            if fine then gift.wide[r.name] = w end
            if moved or fine then fit(r, gift.wide[r.name] or r.guess) end
            if age == 12 and not gift["fits" .. r.name] then
                gift["fits" .. r.name] = true
                log.info(string.format("giving: %s is %s wide, %.0f was thought of; the amount goes from %.0f to %.0f%s, its letters are %.2f as wide", r.name, w and string.format("%.0f", w) or "?", r.guess, r.x, r.at, moved and " again" or "", r.k))
            end
        end
    end
end
sdk.hook(CHOOSING:get_method("onEnter"), function(args)
    local st = thread.get_hook_storage()
    st.t = sdk.to_int64(args[1])
    making[st.t] = { at = C.n }
end, function(ret) making[thread.get_hook_storage().t] = nil return ret end)
sdk.hook(OPTIONS:get_method("getItemCommandMenu"), function(args)      -- player 1 has chosen something in its case: what can be done with it
    local st = thread.get_hook_storage()
    st.now = making[sdk.to_int64(args[1])]
    st.item = st.now and node(sdk.to_managed_object(args[3]), 0x30)
end, function(ret)
    local st = thread.get_hook_storage()
    local d = st.item and sdk.to_managed_object(ret)
    if d then
        try("giving", function()
            local ours = d:call("ContainsKey(chainsaw.ItemCommandType)", gift.COMMAND) ~= true
            local can = ours and gift.can(2, st.item, d:call("ContainsKey(chainsaw.ItemCommandType)", DISCARD) == true and d:call("get_Item(chainsaw.ItemCommandType)", DISCARD))
            if can == nil or not ours then return end
            trying("list 2")
            d:call("Add(chainsaw.ItemCommandType, System.Boolean)", gift.COMMAND, can)
            st.now.list = addr(d)
        end)
    end
    return ret
end)
sdk.hook(MENU:get_method("drawMenu"), function(args)
    local st, t = thread.get_hook_storage(), sdk.to_int64(args[1])
    local list, one = node(sdk.to_managed_object(args[3]), OF), making[t]
    try("giving", back, sdk.to_managed_object(args[2]))
    st.to = list and (one and one.list == addr(list) and 2 or gift.list == addr(list) and list:call("ContainsKey(chainsaw.ItemCommandType)", gift.COMMAND) == true and 1) or nil
    if st.to then st.t, st.b, sorting[t] = t, sdk.to_managed_object(args[2]), true end
    if st.to == 1 then trying("list 1") end
end, function(ret)
    local st = thread.get_hook_storage()
    if st.to then sorting[st.t] = nil try("giving", named, st.b, st.to) end
    return ret
end)
sdk.hook(OPTIONS:get_method("getCommandMenuPriority"), function(args)  -- the place of each one in the list; of the ones with the same, the first is the one that was there before
    if sorting[sdk.to_int64(args[1])] and sdk.to_int64(args[3]) & 0xFFFFFFFF == gift.COMMAND then args[3] = sdk.to_ptr(LOOK) end
end, nil)
---- the case of player 1: how many, and doing it
local function list_of(state) return state:call("get__CommandMenuGuiBehavior()"):get_field("_ItemCommandMenuGui") end
sdk.hook(CHOOSING:get_method("onMove"), function(args)
    local way = sdk.to_int64(args[3]) & 0xFFFFFFFF         -- GuiDirectionType: left and right, which that list does not use
    if way == 2 or way == 3 then try("giving", function() list_of(sdk.to_managed_object(args[2])):call(way == 2 and "reduceCount(System.Int32)" or "addCount(System.Int32)", 1) end) end
end, nil)
local function sound(k)
    local m = single("chainsaw.GuiSoundManager")
    m:call("triggerVibration(chainsaw.gui.GuiSoundType)", k)
    node(m, 0x18):call("trigger(System.UInt32)", k)
end
local function give(state)
    local o = list_of(state):call("get__CurrSelectedCommandGui()")
    if not o or o:read_dword(KIND) ~= gift.COMMAND or o:read_byte(READY) == 0 then return end
    local p, case, g = node(state, TARGET), case_of(1), ValueType.new(sdk.find_type_definition("System.Guid"))
    g:write_qword(0, p:read_qword(0x18)) g:write_qword(8, p:read_qword(0x20))
    local item = case:call("getItem(System.Guid)", g)
    local id, all = item:read_dword(loot.ID), item:call("get_CurrentItemCount") or 1
    local n = max(1, min(all, o:read_dword(COUNT)))
    local went = gift.can(2, item, true) and gift.hand(2, id, n) or 0
    if went <= 0 then return sound(0xd35bf328) end
    -- out of its case, and out of the copy of it that its window works with, as when something is thrown away
    local copy = single("chainsaw.AttacheCaseManager"):call("get_AttacheCaseGuiDataHolder")
    if went >= all then
        contents(case):call("remove(System.Guid)", g)
        copy:call("removeInventoryItem(System.Guid)", g)
    else
        case:call("reduce(System.Guid, System.Int32)", g, went)
        copy:call("changeCount(System.Guid, System.Int32)", g, all - went)
    end
    sound(0x536a8a26)
end
sdk.hook(CHOOSING:get_method("decide"), function(args) try("giving", give, sdk.to_managed_object(args[2])) end, nil)        -- after this it goes back to the case by itself
-- The line of help below: the game has none for that command there, and left the one of the option before. It asks for
-- an empty one now, and that is given its words when the panel takes it.
sdk.hook(CHOOSING:get_method("onUpdateGuide"), function(args) thread.get_hook_storage().state = sdk.to_managed_object(args[2]) end, function(ret)
    local st = thread.get_hook_storage()
    local s = st.state
    st.state, gift.help = nil, nil
    if s and C.p2 then
        try("giving", function()
            local o = list_of(s):call("get__CurrSelectedCommandGui()")
            if not o or o:read_dword(KIND) ~= gift.COMMAND then return end
            local g, n = ValueType.new(sdk.find_type_definition("System.Guid")), C.p2 and name_of(2) or nil
            g:write_qword(0, 0) g:write_qword(8, 0)
            if not n or n == name_of(1) then n = C.tr("Player 2", "jugador 2") end
            gift.help = { text = C.tr("Give item to " .. n .. ".", "Dar el objeto " .. (n == "jugador 2" and "al " or "a ") .. n .. "."), n = C.n }
            s:call("updateGuide(chainsaw.gui.GuideButtonType, System.Guid, System.Single, System.Int32)", 0x14, g, -1.0, 0)
        end)
    end
    return ret
end)
sdk.hook(sdk.find_type_definition("chainsaw.GeneralGuideGuiBehavior"):get_method("setup"), function(args)
    local st = thread.get_hook_storage()
    st.help = gift.help and C.n - gift.help.n < 30 and gift.help or nil
    if not st.help then return end
    st.o = sdk.to_managed_object(args[2])
    local p = sdk.to_managed_object(args[3])
    if p:read_qword(0x18) ~= 0 or p:read_qword(0x20) ~= 0 then st.help = nil end           -- its GuideMsgId
end, function(ret)
    local st = thread.get_hook_storage()
    local h = st.help
    st.help = nil
    if h then try("giving", function() st.o:get_field("_GuideText"):call("set_Message(System.String)", h.text) end) end
    return ret
end)
function gift.step()                            -- every frame
    if gift.began and C.n - gift.began.at > 300 then gift.fine[gift.began.what], gift.began = true, nil save() end
    if next(rows) then try("giving", measure) end
    if not C.p2 then gift.news = {} return end
    if C.play and not C.menu and gift.news[1] then C.both.announce(table.unpack(table.remove(gift.news, 1))) end       -- on the half of who got it, once it can be seen
end
end)()
-- Healing: holding the button uses the item of its case that wastes the least. The ones that also raise the limit for good
-- are the last ones to go.
function loot.worth(item, full)                 -- the health an item gives, and how much it raises the limit for good, if it does
    if not item:call("get_HasUseResult") then return 0 end
    local list, g, more = item:call("get_UseResults"), 0, false
    for _, r in ipairs(list and list:get_elements() or {}) do
        local i = r:call("get_ResultInfo")      -- each result only says of which kind it is: how much is in here
        if i then
            local k = i:call("getIncreaseHitPoint") or 0
            if k > 0 then more = (more or 0) + k end
            g = g + (i:call("isFullHeal") == true and full or i:call("getHealHitPoint") or 0)
        end
    end
    return g, more
end
function loot.cure()
    local hp = C.two.hp
    local case = hp and C.armed and loot.case()
    if not case then return end
    local full, now = hp:call("get_DefaultHitPoint"), hp:call("get_CurrentHitPoint")
    local need, best, gain, raise = full - now, nil, 0, false
    if need <= 0 then return nil, 0 end
    loot.each(case, function(id, item)
        local g, more = loot.worth(item, full)
        if g <= 0 or best and more and not raise then return end
        if not best or raise and not more or gain < need and g > gain or g >= need and g < gain then best, gain, raise = id, g, more end
    end)
    return best, best and min(need + (raise or 0), gain), raise         -- with nothing after it, there is nothing to heal with
end
function loot.raise(more)                       -- both have the same limit, and the game saves the one of player 1
    C.p1:call("get_HeadUpdater"):call("addMaxHitPoint(System.Int32)", more)
    local hp, top = C.two.hp, C.p1:call("get_HitPoint"):call("get_DefaultHitPoint")
    local full = hp:call("get_DefaultHitPoint")
    if top > full then full = top hp:call("set_DefaultHitPoint", full) end
    return full
end
function loot.heal()                            -- a few times per second while the button is held, once when it is due
    local id, gain, raise = loot.cure()
    if not id then loot.note(gain == 0 and "Health is full" or "Nothing to heal with") return end
    if raise then
        local full = loot.raise(raise)
        gain = min(gain, full - C.two.hp:call("get_CurrentHitPoint"))
        log.info(string.format("item %d raises the limit of both by %d: %d", id, raise, full))
    end
    loot.eat(id, gain)
end
function loot.eat(id, gain, which)              -- which: that one and not any of its kind
    if which then contents(loot.case()):call("reduce(System.Guid, System.Int32)", which, 1) else loot.case():call("reduce(chainsaw.ItemID, System.Int32)", id, 1) end
    local now = C.two.hp:call("get_CurrentHitPoint") + gain
    C.two.hp:write_dword(0x14, now)
    C.two.last = now
    C.found = true
    log.info(string.format("player 2 heals with item %d: +%d, health %d", id, gain, now))
end
C.heal = loot.heal
-- Endless ammunition for player 2: an option of the menu. What its weapons have loaded is filled again and again, and the
-- game is told that they never run out, which is one of its own upgrades.
do
local ARMS = { { 275475456, 4400, "rifle", 116000000 }, { 274995456, 4100, "shotgun" }, { 275155456, 4200, "submachine gun" } }     -- item, weapon: of the test build. The rifle goes with its scope
local WEAPON, GUID = 5, 0x18                    -- ItemType, Item.ID
local mine, names, held = {}, {}, nil
local function room(case)                       -- with endless ammunition, spare rounds and resources only take space
    local n = 0
    for id, k in pairs(loot.count(case)) do
        local kind = loot.name(tonumber(id))
        if kind == "Ammunition" or kind == "Resources" then case:call("reduce(chainsaw.ItemID, System.Int32)", tonumber(id), k) n = n + 1 end
    end
    log.info("test weapons: room made, kinds of item taken out: " .. n)
end
local function find(case, id)
    local list = case:call("getItems()")
    for i = 0, (list and list:call("get_Count") or 0) - 1 do
        local item = list:call("get_Item", i)
        if item and item:call("get_ItemId") == id then return item end
    end
end
local function know(two, one)                    -- the weapons that never run out, in the case of each one
    local out = {}
    for _, case in ipairs({ two or false, one or false }) do
        local body = case and contents(case)    -- the list of the controller only has copies
        for _, slot in ipairs(body and C.slots(body) or {}) do
            local p = slot:read_qword(0x10)     -- CsInventoryItem.Item
            local item = p ~= 0 and sdk.to_managed_object(sdk.to_ptr(p))
            local id = item and item:call("get_ItemId")
            if id and loot.KIND:call(nil, id) == WEAPON then
                out[addr(item)] = true
                if case == two and C.arsenal then for _, a in ipairs(ARMS) do if id == a[1] then names[item:read_qword(GUID)] = true end end end      -- copies keep it, and nobody else has it: what comes from the case of player 1 has the same one there
                local full = item:call("get_CurrentAmmoMax") or 0
                if full > 0 and (item:call("get_CurrentAmmoCount") or full) < full then item:call("forceSetAmmoCount", full) C.filled = (C.filled or 0) + 1 end
            end
        end
    end
    mine = out
end
local function his() return C.set.endless == 2 and C.p1:call("get_HeadUpdater"):call("get_InventoryController") or nil end
function C.endless_step()                       -- twice a second; alone, player 1 has what it had
    if C.p2 and S.stage == "ready" and cam.on then
        if C.arsenal then return C.arsenal_watch() end
        if C.set.endless ~= 0 then return know(C.armed and loot.case(), his()) end
    end
    if next(mine) then mine = {} end
end
-- Only in the test build (make re4coop_test.elf): player 2 gets a shotgun, a submachine gun and a rifle with its scope too.
-- Its case is not in the saves of the game, and this build does not write it to our file either.
if __arsenal then
local wanted
local function put(case, id, make)              -- the second time, after making room
    for n = 1, 2 do
        if find(case, id) then break end
        if n == 2 then room(case) end
        make()
    end
    return find(case, id)
end
local function scope(case, gun, id)             -- as it is done in the case: it goes in first, and then on the gun
    if find(case, gun):call("isPartsEquipped()") then return end
    local function key(o) local k = ValueType.new(sdk.find_type_definition("System.Guid")) k:write_qword(0, o:read_qword(GUID)) k:write_qword(8, o:read_qword(GUID + 8)) return k end
    local part = put(case, id, function() loot.into(case, id, loot.SHOP:call(nil, id, 1)) end)
    if part then case:call("equipParts(System.Guid, System.Guid)", key(part), key(find(case, gun))) end
    log.info("test weapons: the scope " .. (part and "is on the rifle: " .. tostring(find(case, gun):call("isPartsEquipped()")) or "did NOT fit"))
end
function C.arsenal(case)
    for _, a in ipairs(ARMS) do                 -- the longest one goes first, while there is a place for it
        local got = put(case, a[1], function()
            local w = sdk.create_instance("chainsaw.WeaponItem"):add_ref()
            w:call(".ctor(chainsaw.ItemID, System.Int32, chainsaw.ItemID, System.Int32)", a[1], 1, -1, 1)      -- -1: its usual ammunition
            w:call("forceSetAmmoCount", w:call("get_CurrentAmmoMax"))
            case:call("pickupItem(chainsaw.Item)", w)               -- also gives it a free direction of the D-pad
        end)
        log.info(string.format("test weapons: %s %s, ammunition %s of %s", a[3], got and "in the case" or "did NOT fit", tostring(got and got:call("get_CurrentAmmoCount")), tostring(got and got:call("get_CurrentAmmoMax"))))
        if got and a[4] then try("scope", scope, case, a[1], a[4]) end
    end
    know(case)
    local first, body = nil, contents(case)
    for _, a in ipairs(ARMS) do                 -- in hand: the first one that did fit
        first = find(case, a[1])
        if first then wanted = a[2] break end
    end
    local e = first and body and entry(body, NEXT_EQUIP, 0)
    if e then
        e:write_qword(0x10, first:read_qword(GUID)) e:write_qword(0x18, first:read_qword(GUID + 8))
        e:write_dword(APPLY, EQUIP)
        body:call("applyEquipInfo(chainsaw.EquipType)", 0)
        held, C.arsenal_n = nil, C.n + 120
    end
end
function C.arsenal_watch()
    local h = C.p2:call("get_HeadUpdater")
    know(h and C.armed and loot.case(), his())
    if not h or not C.armed then return end
    local now = h:call("get_EquipWeaponID")
    if now ~= held then log.info("player 2 has weapon " .. tostring(now) .. " in hand") held = now end
    if C.arsenal_n and C.n >= C.arsenal_n then           -- the model may have been still loading when it was asked for
        C.arsenal_n = nil
        if now ~= wanted then
            log.info("test weapons: asking for it again")
            h:call("requestEquipInventory")     -- what the slot has; the other request keeps the one in hand
        end
    end
end
end
-- The game has weapons that never run out, as an upgrade: this is where it asks, for shooting, reloading and the counter.
sdk.hook(sdk.find_type_definition("chainsaw.WeaponItem"):get_method("get_IsBulletFull"), function(args)
    local a = sdk.to_int64(args[2])
    local o = not mine[a] and next(names) and sdk.to_managed_object(args[2])
    thread.get_hook_storage().mine = mine[a] or o and names[o:read_qword(GUID)]
end, function(ret)
    if thread.get_hook_storage().mine then C.endless = (C.endless or 0) + 1 if C.endless == 1 then log.info("endless ammunition: the game asks, and is told so") end return sdk.to_ptr(1) end
    return ret
end)
end
function loot.draw()
    if #loot.notes == 0 then return end
    local t, y = os.clock(), 900
    while loot.notes[1] and loot.notes[1].till < t do table.remove(loot.notes, 1) end
    imgui.push_font_size(22)
    for i = #loot.notes, 1, -1 do
        draw.text(loot.notes[i].t, 1880 - imgui.calc_text_size(loot.notes[i].t).x, y, 0xFFFFFFFF)
        y = y - 28
    end
    imgui.pop_font_size()
end

---------------------------------------------------------------- kicks and finishing moves of player 2
-- The game looks for enemies to kick or finish among those the camera of player 1 sees, needs a clear line between them
-- and player 1, and ranks them with the camera of the character, which player 2 does not have. For player 2 the search
-- is done here with camera 2; the game still decides which move each enemy allows and plays it.
local melee = { offers = 0, asks = 0 }
melee.HEAD, melee.TARGET, melee.TYPE = 0x50, 0x40, 0x74  -- PlayerTargetSelector: HeadUpdater, LockonTarget, _TargetType
melee.MARKS = { 0x284, 0x285, 0x286 }                    -- EnemyBaseContext: IsInsideCameraMain, HasRayToPlayer, HasRayToPlayerNPC
melee.MOVES = { { 1024, "Knife", 1.2 }, { 512, "Kick", 1.2 }, { 256, "Kick", 1.2 }, { 128, "Melee", 1.2 }, { 64, "Stealth kill", 1.3 }, { 32, "Finish", 0.4 }, { 16, "Stomp", 0.4 } }
melee.CHECK = "checkTargetType(chainsaw.EnemyBaseContext, System.Boolean, System.Boolean)"
local function own_selector(a)
    local o = C.head and sdk.to_managed_object(a)
    return o and o:read_qword(melee.HEAD) == C.head and o or nil
end
function melee.why(sel, e)                       -- for the report: an enemy that could be kicked or finished, but not by player 2
    local h = e:call("get_HeadUpdater")
    if not h or h:call("isEnableFatal", C.p2) ~= true then return end
    melee.whys, melee.why_n = (melee.whys or 0) + 1, C.n
    local p, q = e:call("get_Position"), C.p2:call("get_Position")
    log.info(string.format("melee: an enemy %.1f m away is open to move %s but the game refuses player 2: free %s", sqrt((p.x - q.x) ^ 2 + (p.z - q.z) ^ 2), tostring(h:call("getAvailableFatalType")), tostring(sel:call("checkFatal"))))
end
-- The game only offers a move to what is in front of the body, with the same angles for everybody. Player 1 is turned by
-- its camera all the time; player 2 looks somewhere else more often, so what its camera sees in reach is good for it,
-- and it turns to the enemy when the button is pressed.
melee.REACH = { [32] = 0, [1024] = 0, [256] = 1, [512] = 2, [1] = 3, [64] = 4 }     -- TargetType to CharacterFatalRange.Type
melee.PARAM = 0x150                              -- CharacterHeadUpdater: the numbers of its character
melee.SURE = { [0] = 1.5, 2.0, 2.0, 5.0, 1.2 }
-- Two panels of the game say it, and both can be there at once: one for what is done with the knife, and one for the rest.
melee.LEGS = 0x390
function melee.own() return C.twin.usable(39) and C.twin.usable(87) end
-- An enemy that is open to a move gets a mark from further away than the move reaches, and while the player aims, when
-- there is no move to do. The game puts it there in the middle of the question, so the answer for player 2 is always no,
-- and the question is asked again where its interface is in place.
melee.MARK = 1                                  -- TargetType.Fatal_Candidate
function melee.reach(t, again)                  -- metres, from the tables of the game
    local k = melee.REACH[t]
    if not k then return 0 end
    local key = k * 2 + (again and 1 or 0)
    melee.far = melee.far or {}
    if not melee.far[key] then
        local ok, d = pcall(function()
            local all = node(C.p2:call("get_HeadUpdater"), melee.PARAM):call("get_PlayerCommonParamUserData")
            return node(node(all, 0xB8), 0x20):call("getRangeXZ(chainsaw.CharacterFatalRange.Type, System.Boolean)", k, again)
        end)
        melee.far[key] = ok and type(d) == "number" and d > 0.3 and d < 6 and d or melee.SURE[k]
        log.info(string.format("melee: reach of move %d is %.2f m%s", t, melee.far[key], ok and "" or " (guessed)"))
    end
    return melee.far[key]
end
sdk.hook(sdk.find_type_definition("chainsaw.PlayerTargetSelector"):get_method("isInsideTargetArea"), function(args)
    local st = thread.get_hook_storage()
    st.t = melee.asked and sdk.to_int64(args[2]) == melee.asked.sel and sdk.to_int64(args[4]) & 0xFFFFFFFF or nil
    st.again = st.t and sdk.to_int64(args[6]) & 0xFF ~= 0
end, function(ret)
    local st = thread.get_hook_storage()
    if not st.t then return ret end
    local q, yes = melee.asked, sdk.to_int64(ret) & 0xFF ~= 0
    local seen = q.along >= 0.7 and abs(q.dy) <= 0.8 and q.far <= melee.reach(st.t, st.again)
    if st.t == melee.MARK then
        q.mark = yes or seen
        return sdk.to_ptr(q.mark and q.marking and 1 or 0)
    end
    if yes or not seen then return ret end
    q.turn = true
    return sdk.to_ptr(1)
end)
function melee.face()                           -- player 2 turns to the enemy it is about to hit
    local b = melee.now
    if not b or not b.turn or C.n - b.n > 3 or not C.p2 then return end
    local p = C.p2:call("get_Position")
    local a = math.atan(b.x - p.x, b.z - p.z) / 2
    C.p2:call("setTransform(via.vec3, via.Quaternion)", p, Quaternion.new(cos(a), 0, sin(a), 0))
    melee.turns = (melee.turns or 0) + 1
    if melee.turns <= 20 then log.info("melee of player 2: turned to the enemy") end
end
function melee.ask(sel, e, stealth, again)       -- which move the game allows; the marks are only lent while it answers
    local was = {}
    for i, m in ipairs(melee.MARKS) do was[i] = e:read_byte(m) e:write_byte(m, 1) end
    local ok, t = pcall(sel.call, sel, melee.CHECK, e, stealth, again)
    if ok and t == 0 and (melee.whys or 0) < 40 and C.n - (melee.why_n or -60) >= 30 then pcall(melee.why, sel, e) end
    for i, m in ipairs(melee.MARKS) do e:write_byte(m, was[i]) end
    if not ok then error(t, 0) end
    return (t or 0) & 0xFFFFFFFF
end
function melee.mark(sel, m)                     -- done where the interface of player 2 is in place
    if m.e:call("get_Valid") ~= true then return end
    melee.asked = { sel = addr(sel), along = m.along, dy = m.dy, far = m.far, marking = true }
    local ok, t = pcall(melee.ask, sel, m.e, m.stealth, m.again)
    melee.asked = nil
    if not ok then error(t, 0) end
    melee.marks = (melee.marks or 0) + 1
    if melee.marks == 1 then log.info(string.format("melee of player 2: the mark of the game over an enemy %.1f m away", m.far)) end
end
function melee.find(sel)
    local list = manager():call("get_EnemyContextList")
    local me = C.p2:call("get_Position")
    if not list or not C.eye then return end
    local h = C.p2:call("get_HeadUpdater")
    local stealth = h:call("hasStealthKillWeapon") == true and not h:call("get_IsBurning") and not h:call("get_IsOldBurning")
    local held, best, open = sel:read_qword(melee.TARGET), nil, nil
    local function clear(p, far, dy)
        local hit = wall(me.x, me.y + 1.3, me.z, p.x, p.y + 0.7, p.z)
        return not hit or hit > sqrt(far * far + (dy - 0.6) ^ 2) - 0.5
    end
    for i = 0, (list:call("get_Count") or 0) - 1 do
        local e = list:call("get_Item", i)
        local p = e and e:call("get_Valid") == true and e:call("get_Position")
        local dx, dy, dz = p and p.x - me.x or 99, p and p.y - me.y or 99, p and p.z - me.z or 99
        if dx * dx + dz * dz < 36 and abs(dy) < 3 then
            local x, y, z = p.x - C.eye.x, p.y + 0.8 - C.eye.y, p.z - C.eye.z
            local along = (x * C.fwd.x + y * C.fwd.y + z * C.fwd.z) / max(0.01, sqrt(x * x + y * y + z * z))
            local again = addr(e) == held
            melee.asked = { sel = addr(sel), along = along, dy = dy, far = sqrt(dx * dx + dz * dz) }
            local ok, t = pcall(function() return along > 0.35 and melee.ask(sel, e, stealth, again) or 0 end)
            local turn, mark = melee.asked.turn, melee.asked.mark
            melee.asked = nil
            if not ok then error(t, 0) end
            if t == 0 and mark and (not open or along > open.along) then open = { e = e, stealth = stealth, again = again, along = along, dy = dy, far = sqrt(dx * dx + dz * dz), p = p } end
            if t ~= 0 and (not best or t > best.t or t == best.t and along > best.along) then
                local far = sqrt(dx * dx + dz * dz)
                if clear(p, far, dy) then best = { e = e, t = t, along = along, x = p.x, y = p.y, z = p.z, far = far, n = C.n, turn = turn }
                else melee.walls = (melee.walls or 0) + 1 end
            end
        end
    end
    if open and not (best and best.t & melee.LEGS ~= 0) and melee.own() and not C.menu and clear(open.p, open.far, open.dy) then
        open.e = hold(open.e)
        C.twin.later(sel, melee.mark, open)
    end
    return best
end
sdk.hook(sdk.find_type_definition("chainsaw.PlayerTargetSelector"):get_method("findTarget"), function(args)
    thread.get_hook_storage().sel = own_selector(args[2])
end, function(ret)
    local sel = thread.get_hook_storage().sel
    if not sel then return ret end
    local b = not C.two.down and C.p2 and C.play and cam.on and try("melee", melee.find, sel) or nil
    melee.now = b
    sel:write_dword(melee.TYPE, b and b.t or 0)
    return sdk.to_ptr(b and addr(b.e) or 0)
end)
-- The game would draw the button with the camera of player 1, on the wrong half.
sdk.hook(sdk.find_type_definition("chainsaw.PlayerTargetSelector"):get_method("openGui"), function(args)
    if C.twin.doing == sdk.to_int64(args[2]) then return end
    local sel = own_selector(args[2])
    if not sel then
        local o = C.past and sdk.to_managed_object(args[2])
        if o and o:read_qword(melee.HEAD) == C.past.head then return sdk.PreHookResult.SKIP_ORIGINAL end       -- it is leaving
        return
    end
    if melee.own() and cam.on and not C.menu then C.twin.later(sel, "openGui()") end
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
for _, m in ipairs({ "requestFatal", "requestStompFatal", "requestKnifeFatal" }) do        -- for the report
    sdk.hook(sdk.find_type_definition("chainsaw.PlayerHeadUpdater"):get_method(m), function(args)
        thread.get_hook_storage().go = C.head ~= nil and sdk.to_int64(args[2]) == C.head
        if thread.get_hook_storage().go then try("turning", melee.face) end
    end, function(ret)
        if thread.get_hook_storage().go and (melee.now or sdk.to_int64(ret) & 0xFF ~= 0) and melee.asks < 40 then
            melee.asks = melee.asks + 1
            log.info(string.format("melee of player 2: %s answered %d, offered %s", m, sdk.to_int64(ret) & 0xFF, melee.now and melee.now.t or "nothing"))
        end
        return ret
    end)
end
function melee.move(t) for _, m in ipairs(melee.MOVES) do if t & m[1] ~= 0 then return m end end end
function melee.draw()
    local b = melee.now
    local m = b and C.n - b.n < 4 and melee.move(b.t)
    if not m then melee.last = nil return end
    if melee.last ~= m then
        melee.last, melee.since = m, C.n
        melee.offers = melee.offers + 1
        if melee.offers <= 40 then log.info(string.format("melee of player 2: %s offered (type %d), enemy %.1f m away", m[2], b.t, b.far)) end
    end
    local pressed = C.pad and (C.pad:call("get_Button") or 0) & PAD.R2 ~= 0
    if pressed and not melee.held and melee.offers <= 40 then log.info("melee of player 2: button pressed for " .. m[2]) end
    melee.held = pressed
    if melee.own() and (C.n - melee.since < 45 or C.twin.on(m[1] & melee.LEGS ~= 0 and 39 or 87)) then return end
    local x, y = project({ x = b.x, y = b.y + m[3], z = b.z })
    if not x then return end
    imgui.push_font_size(20)
    local w = imgui.calc_text_size(m[2]).x
    x = max(1000, min(1890 - w - 22, x))
    draw.filled_rect(x - 16, y - 11, 32, 22, 0xC0202020)
    draw.outline_rect(x - 16, y - 11, 32, 22, 0xFFD8D8D8)
    draw.text(m[2], x + 22, y - 10, 0xFFFFFFFF)
    imgui.pop_font_size()
    imgui.push_font_size(16)
    draw.text("R2", x - imgui.calc_text_size("R2").x / 2, y - 8, 0xFFF0F0F0)
    imgui.pop_font_size()
end

---------------------------------------------------------------- the warning of an attack that can be stopped or dodged
-- The game warns every player on its own, but there is one drawing for all, placed for the whole screen. The one of
-- player 2 is left out and drawn in its half.
do
local sign = { seen = 0, moment = {}, from = {}, life = { { n = 0 }, { n = 0 } } }
C.sign = sign
local OWNER, BIG, LAST = 0x10, 0x22, 0x24                    -- ActionSignGuiUnit: whose it is, whether the big one is up and its pattern
local PARRY, AVOID, ON, LARGE = 0x60, 0x68, 0x10, 0x4A       -- PlayerHeadActionSign.ParryInfo, AvoidInfo; Info.IsEnable, IsLargeActionSign
local PRESSED, RIGHT = 0x13, 0x4C                            -- Info.InputTrigger, JustTiming
local function own(a)                           -- the part of player 2 that receives them
    if not C.head or a == 0 then return false end
    if sign.head ~= C.head then
        local h = C.p2 and C.p2:call("get_HeadUpdater")
        if not h or addr(h) ~= C.head then return false end
        local o = h:call("get_ActionSignDriver")
        sign.head, sign.at = C.head, o and addr(o) or 0
        log.info("warnings of player 2: " .. (o and "found" or "none"))
    end
    return a == sign.at
end
local function info(p)
    if p and p:read_byte(ON) ~= 0 then return p:read_byte(LARGE) ~= 0 and 2 or 1 end
end
-- For the report: how long a warning is there for each player, when the right moment to press comes, and what was done.
local function follow(who, p, q)
    local k, now = sign.life[who], os.clock()
    local on, right = p and p:read_byte(ON) ~= 0 and "stop" or q and q:read_byte(ON) ~= 0 and "dodge", p and p:read_byte(RIGHT) ~= 0 or q and q:read_byte(RIGHT) ~= 0
    if on then
        if not k.t then k.t, k.from, k.frames, k.what, k.right, k.at, k.press, k.stopped = now, C.n, 0, on, 0, nil, nil, nil end
        k.last, k.till, k.frames = C.n, now, k.frames + 1
        if right then k.right, k.at = k.right + 1, k.at or now - k.t end
    end
    if not k.t then return end
    if not k.press and (p and p:read_byte(PRESSED) ~= 0 or q and q:read_byte(PRESSED) ~= 0) then k.press = now - k.t end
    if on or C.n - k.last < 12 then return end      -- some come and go: that is one with holes
    k.n = k.n + 1
    if k.n <= 25 then
        log.info(string.format("player %d was warned to %s for %.2f s, there in %d of %d frames; the right moment %s; the button %s%s", who, k.what, k.till - k.t, k.frames, k.last - k.from + 1,
            k.at and string.format("after %.2f s, for %d frames", k.at, k.right) or "did not come", k.press and string.format("after %.2f s", k.press) or "was not pressed", k.stopped and ", and it worked" or ""))
    end
    k.t = nil
end
-- The game forgets the right moment as soon as it has asked for the panel, and for player 2 the panel is asked for later.
local function show(u, a, b)
    local o = node(u, OWNER)
    local p, q = node(o, PARRY), node(o, AVOID)
    local x, y = p:read_byte(RIGHT), q:read_byte(RIGHT)
    p:write_byte(RIGHT, a) q:write_byte(RIGHT, b)
    local ok, why = pcall(u.call, u, "update()")
    p:write_byte(RIGHT, x) q:write_byte(RIGHT, y)
    if not ok then error(why, 0) end
end
local function close(u, how, last)
    local big, now = u:read_byte(BIG), u:read_dword(LAST)
    u:write_byte(BIG, 1) u:write_dword(LAST, last)
    local ok, why = pcall(u.call, u, "closeLargeGui(System.Boolean)", how)
    u:write_byte(BIG, big) u:write_dword(LAST, now)
    if not ok then error(why, 0) end
end
local function ours(args)                       -- is it the one of player 2? and what the game is told if it is not
    local a = sdk.to_int64(args[2])
    if C.twin.doing == a then return end
    local u = sdk.to_managed_object(args[2])
    local o = u and u:read_qword(OWNER) or 0
    if own(o) then return u, sdk.to_managed_object(sdk.to_ptr(o)) end
    if C.past and o ~= 0 and o == sign.at then return nil, nil, sdk.PreHookResult.SKIP_ORIGINAL end         -- also when it is leaving
    return nil, o ~= 0 and u or nil
end
local function usable() return C.twin.usable(101) and C.twin.usable(100) and cam.on and not C.menu end
local unit = sdk.find_type_definition("chainsaw.PlayerHeadActionSign.ActionSignGuiUnit")
sdk.hook(unit:get_method("update"), function(args)
    local u, o, skip = ours(args)
    if not u then
        o = o and node(o, OWNER)
        if o then try("warnings of player 1", follow, 1, node(o, PARRY), node(o, AVOID)) end
        return skip
    end
    local p, q = node(o, PARRY), node(o, AVOID)
    local parry, avoid = info(p), info(q)
    try("warnings of player 2", follow, 2, p, q)
    if parry or avoid then
        if not sign.n or C.n - sign.n > 30 then
            sign.seen, sign.t = sign.seen + 1, os.clock()
            if sign.seen <= 60 then log.info(string.format("player 2 is warned: parry %s, dodge %s, knife %s", tostring(parry), tostring(avoid), tostring(C.p2:call("get_HeadUpdater"):call("hasParryWeapon")))) end
        end
        sign.n, sign.parry, sign.avoid = C.n, parry, avoid
    end
    if p and q and usable() then C.twin.later(u, show, p:read_byte(RIGHT), q:read_byte(RIGHT)) end
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
sdk.hook(unit:get_method("closeLargeGui"), function(args)          -- the big one is put away from several places
    local u, _, skip = ours(args)
    if not u then return skip end
    if u:read_byte(BIG) ~= 0 then
        u:write_byte(BIG, 0)
        if usable() then C.twin.later(u, close, sdk.to_int64(args[3]) & 0xFF ~= 0, u:read_dword(LAST)) end
    end
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
-- The best moment to press is written in the attack or, in some of them, is when it is close enough to "the player", who is
-- always the first one. For player 2 it is measured with player 2: what is lit in its half, and what the enemy makes of it.
local NOW, GOING, HEAD, CONTEXT, PLACE = 0x10, 0x24, 0x30, 0x50, 0x60          -- EnemyActionSignUtility: _ActionSignInfo, _IsEnableActionSign, _OwnerHeadUpdater; the head and its context
local WRITTEN, NEAR, BEST, BUTTON = 0x18, 0x14, 0x39, 0x3C                     -- EnemyActionSignTrack: what the attack says; EnemyActionSignInfo: _JustDistance, _JustTiming, _ButtonSetting
function sign.measure(u, t)
    local a, i, w = u:get_address(), node(u, NOW), node(t, WRITTEN)
    if C.n - (sign.swept or 0) > 600 then       -- the ones that ended in the middle of an attack
        sign.swept = C.n
        for _, l in ipairs({ sign.moment, sign.from }) do for x, k in pairs(l) do if C.n - k.n > 60 then l[x] = nil end end end
    end
    if u:read_byte(GOING) == 0 or not i or not w then sign.moment[a] = nil return end
    local k = sign.moment[a] or { u = hold(u) }
    sign.moment[a] = k
    k.n, k.one, k.two = C.n, i:read_byte(BEST), w:read_byte(BEST)
    local far = i:read_float(NEAR)
    if k.two ~= 0 or i:read_dword(BUTTON) == 1 or far <= 0 then return end
    local h = node(u, HEAD)
    local c, p = h and node(h, CONTEXT), C.p2
    if c and (c:read_float(PLACE) - p:read_float(PLACE)) ^ 2 + (c:read_float(PLACE + 4) - p:read_float(PLACE + 4)) ^ 2 + (c:read_float(PLACE + 8) - p:read_float(PLACE + 8)) ^ 2 <= far * far then k.two = 1 end
end
local utility = sdk.find_type_definition("chainsaw.EnemyActionSignUtility")
local function lend(st, k)                      -- the answer of player 2, while the game asks for it
    if not k or C.n - k.n > 2 or k.one == k.two then return end
    local i = node(k.u, NOW)
    if not i then return end
    st.i, st.was = i, i:read_byte(BEST)
    i:write_byte(BEST, k.two)
    sign.lent = (sign.lent or 0) + 1
end
local function back(st)
    if st.i then st.i:write_byte(BEST, st.was) st.i = nil end
end
sdk.hook(utility:get_method("onUpdateTrack"), function(args)
    local st = thread.get_hook_storage()
    st.u = C.head and C.p2 and sdk.to_managed_object(args[2]) or nil
    st.t = st.u and sdk.to_managed_object(args[3])
end, function(ret)
    local st = thread.get_hook_storage()
    if st.u and st.t then try("right moment", sign.measure, st.u, st.t) end
    return ret
end)
sdk.hook(utility:get_method("sendActionSignInfo(via.GameObject, via.GameObject, chainsaw.EnemyActionSignTrack.EnemyActionSignInfo)"), function(args)
    local st = thread.get_hook_storage()
    st.i = nil
    if not C.p2 or (C.body or 0) == 0 or sdk.to_int64(args[4]) ~= C.body then return end
    local k = sign.moment[sdk.to_int64(args[2])]
    sign.from[sdk.to_int64(args[3])] = k
    lend(st, k)
end, function(ret)
    back(thread.get_hook_storage())
    return ret
end)
sdk.hook(sdk.find_type_definition("chainsaw.PlayerHeadActionSign"):get_method("onHitParry"), function(args)
    local st, a = thread.get_hook_storage(), sdk.to_int64(args[2])
    st.who, st.i = own(a) and 2 or 1, nil
    if st.who == 2 then lend(st, sign.from[sdk.to_int64(args[3])]) end
end, function(ret)
    local st = thread.get_hook_storage()
    back(st)
    local yes = sdk.to_int64(ret) & 0xFF ~= 0
    if yes then sign.life[st.who].stopped = true end
    if st.who == 2 then sign.stops = (sign.stops or 0) + 1 if sign.stops <= 30 then log.info("player 2 stops an attack with the knife: " .. (yes and 1 or 0)) end end
    return ret
end)
function sign.draw()
    if not sign.n or C.n - sign.n > 6 or C.two.down then return end
    local key, what = "L1", "Knife"
    if not sign.parry then key, what = "O", "Dodge" end
    local big = (sign.parry or sign.avoid) == 2
    if C.twin.on(big and 101 or 100) then return end
    local size = big and 34 or 26
    local w, h, x, y = size * 2.1, size * 1.5, 1440, 690
    local beat = (os.clock() - sign.t) * 2.5 % 1
    draw.outline_rect(x - w / 2 - beat * 14, y - h / 2 - beat * 14, w + beat * 28, h + beat * 28, math.floor((1 - beat) * 200) << 24 | 0xFFFFFF)
    draw.filled_rect(x - w / 2, y - h / 2, w, h, 0xE0202020)
    draw.outline_rect(x - w / 2, y - h / 2, w, h, 0xFFF0F0F0)
    imgui.push_font_size(size)
    draw.text(key, x - imgui.calc_text_size(key).x / 2, y - size / 2, 0xFFFFFFFF)
    imgui.pop_font_size()
    imgui.push_font_size(20)
    draw.text(what, x - imgui.calc_text_size(what).x / 2, y + h / 2 + 6, 0xFFFFFFFF)
    imgui.pop_font_size()
end
end

---------------------------------------------------------------- the enemies of player 2
-- The game takes pains only with the enemies that camera 1 sees or that are near player 1. The others have a single shape to
-- be hit in, so a shot in the head or in a leg is a shot like any other and never leaves them open to a kick; with many of
-- them they move ten times a second, and all wear the model of far away. And "the player" is always the first one: whether
-- there is a clear way to it, and whether it is aiming at them. Here what camera 2 sees counts as seen, distances are the ones
-- of the camera or the player that is closer, and for an enemy that is after player 2 the player is player 2.
-- What is asked for player 1 keeps the answer of the game, and so does the turn to attack player 1.
;(function()
local eyes = { known = {}, near = {}, all = 0, off = {}, fine = {}, lines = 0, given = 0, asked = 0, detail = 0, exact = 0, hits = { 0, 0 }, opens = 0, FILE = "re4coop_enemies.json", VERSION = 1 }
C.eyes = eyes
local CONTEXT, PLACE, HOLD, SEEN = 0x50, 0x60, 0x271, 0x284                 -- any updater; CharacterContext; PlayerBaseContext: State, bit 8; EnemyBaseContext: IsInsideCameraMain
local HATE, CURRENT, WHO, OPEN = 0x2E8, 0x90, 0x10, 0x34C                   -- EnemyHeadUpdater: HateController, its CurrentTarget and who that is; _EnableFatalState
local SPOT, NUMBERS, KEEP = 0xF0, 0x358, 0x480                              -- MainCameraController: _CameraPosition; Ch1c0BodyUpdaterCommon: its numbers, _KeepNormalDamageCollisionShapeDist
local ITEMS, COUNT, FIRST = 0x10, 0x18, 0x20                                -- a list, and what holds what is in it
local BODY = 0x18                                                           -- the drivers of a character: its BodyUpdater
local function save(what) json.dump_file(eyes.FILE, { version = eyes.VERSION, trying = what, fine = eyes.fine }) end
do
    local k = json.load_file(eyes.FILE)
    if k and k.version == eyes.VERSION then
        eyes.fine = type(k.fine) == "table" and k.fine or {}
        if k.trying then
            eyes.off[k.trying] = true
            log.info("@The enemies near player 2 are as the game has them this time: it closed just after trying \"" .. k.trying .. "\".")
            save()
        end
    end
end
local function free(what)                       -- if the game closes by itself soon after something new, it is left out the next time; new things start one by one
    if eyes.fine[what] then return true end
    if eyes.off[what] or eyes.began and eyes.began.what ~= what then return false end
    if not eyes.began then
        eyes.began = { what = what, n = C.n }
        save(what)
    end
    return true
end
local function say(...)
    if eyes.lines >= 30 then return end
    eyes.lines = eyes.lines + 1
    log.info(string.format(...))
end

---- what is the same for all of them in a frame
local function now()
    if eyes.n == C.n then return eyes.on end
    eyes.n, eyes.on = C.n, false
    if not (C.p1 and C.p2 and C.play and C.eye and cam.on and cam.fov and cam.c) then return false end
    local s = single("chainsaw.CameraSystem")
    eyes.main = s and s:call("get_MainCameraController")
    if not eyes.main then return false end
    local all, b = node(manager(), 0x48), node(C.p2, 0x258)                 -- CharacterManager: the enemies; PlayerBaseContext: its body
    eyes.many, eyes.goal = all and all:read_dword(0x40) >= 10, b and b:read_qword(0x10) or 0
    for i, p in ipairs({ C.p1, C.p2 }) do
        eyes[i] = eyes[i] or {}
        eyes[i].x, eyes[i].y, eyes[i].z = p:read_float(PLACE), p:read_float(PLACE + 4), p:read_float(PLACE + 8)
    end
    eyes.on = true
    return true
end
local function off(e, p) return (e.x - p.x) ^ 2 + (e.y - p.y) ^ 2 + (e.z - p.z) ^ 2 end
local function sees(e)                          -- in the picture of camera 2 and with nothing in between; the ray is only cast every few frames
    local x, y, depth = project({ x = e.x, y = e.y + 1, z = e.z }, true)
    local k = depth and 480 / math.tan(math.rad(cam.fov) / 2) / depth       -- pixels in a metre
    e.view = depth ~= nil and x > 960 - 0.6 * k and x < 1920 + 0.6 * k and y > -1.2 * k and y < 1080 + 1.2 * k
    if not e.view then e.clear = nil return false end
    if e.clear == nil or (C.n + e.turn) % 5 == 0 then
        local c = C.eye
        for _, h in ipairs({ 1.6, 0.9 }) do     -- its head, and if not its waist
            local hit = wall(c.x, c.y, c.z, e.x, e.y + h, e.z)
            e.clear = not hit or hit > sqrt((e.x - c.x) ^ 2 + (e.y + h - c.y) ^ 2 + (e.z - c.z) ^ 2) - 0.6
            if e.clear then break end
        end
    end
    return e.clear
end
local function after(h, e)                      -- is it player 2 that it is after? Without anybody, the one who is closer
    local k = node(h, HATE)
    local t = k and node(k, CURRENT)
    local who = t and t:read_qword(WHO) or 0
    if who == 0 then return e.d2 < e.d1 end
    return who == C.body
end
function eyes.look(h)                           -- h: the head of an enemy, just after the game looked at it with camera 1
    local a = h:read_qword(CONTEXT)
    if a == 0 then return end
    local e = eyes.known[a]
    if not e then
        eyes.all = eyes.all + 1
        e = { o = hold(sdk.to_managed_object(sdk.to_ptr(a))), turn = eyes.all % 5 }
        eyes.known[a] = e
    end
    local o = e.o
    e.n, e.x, e.y, e.z = C.n, o:read_float(PLACE), o:read_float(PLACE + 4), o:read_float(PLACE + 8)
    e.d1, e.d2 = off(e, eyes[1]), off(e, eyes[2])
    if e.mine == nil or (C.n + e.turn) % 5 == 0 then e.mine = after(h, e) end
    e.one, e.two = o:read_byte(SEEN) ~= 0, sees(e)
    if e.two and not e.one and free("seen") then
        o:write_byte(SEEN, 1)
        e.gave, eyes.given = true, eyes.given + 1
        if eyes.given == 1 then say("enemies that only camera 2 sees count as seen: the first one %.1f m from player 2 and %.1f from player 1", sqrt(e.d2), sqrt(e.d1)) end
    end
    local open = h:read_dword(OPEN)
    if open ~= e.open then
        if open ~= 0 and e.open and eyes.opens < 40 then
            eyes.opens = eyes.opens + 1
            log.info(string.format("an enemy is open to a move (%d), %.1f m from player 2 and %.1f from player 1, last hit by player %s", open, sqrt(e.d2), sqrt(e.d1), tostring(e.by)))
        end
        e.open = open
    end
end
function eyes.of(a)                             -- what is known of it in this frame or in the last one; a: where its context is
    local e = eyes.known[a]
    return e and C.n - e.n <= 1 and e or nil
end

function eyes.settle()                          -- once a frame
    if eyes.began and C.n - eyes.began.n > 300 then
        eyes.fine[eyes.began.what] = true
        eyes.began = nil
        save()
    end
    if C.n % 600 == 0 then
        for a, e in pairs(eyes.known) do if C.n - e.n > 300 then eyes.known[a] = nil end end
        for a, e in pairs(eyes.near) do if C.n - e.n > 300 then eyes.near[a] = nil end end
    end
end

---- the questions of the game
-- It moves several enemies at the same time, each in a thread. So nothing that others read is changed while one of these runs,
-- neither the list of the players nor camera 1: what changes is what is asked about one enemy, or what is answered.
local function hook(class, m, before, done)
    local t = sdk.find_type_definition("chainsaw." .. class)
    local f = t and t:get_method(m)
    if not f then log.info("enemies of player 2: the game has no " .. class .. "." .. m) return end
    sdk.hook(f, before, done)
end
local function whose(p)                         -- p: any updater of an enemy; what is known of it
    local o = sdk.to_managed_object(p)
    return o and eyes.of(o:read_qword(CONTEXT)), o
end
local function lend(e, seen)                    -- while the game asks about this one, it is or it is not in the picture
    if e.o:read_byte(SEEN) == seen then return end
    e.o:write_byte(SEEN, seen)
    return e
end
local function given_back(ret)
    local st = thread.get_hook_storage()
    if st.e then st.e.o:write_byte(SEEN, (st.e.one or st.e.gave) and 1 or 0) st.e = nil end
    return ret
end
hook("EnemyHeadUpdater", "updateCameraInside", function(args)
    local st, on = thread.get_hook_storage(), now()
    local h = (on or next(eyes.known)) and sdk.to_managed_object(args[2]) or nil
    local e = h and eyes.known[h:read_qword(CONTEXT)]
    if e and e.gave then e.o:write_byte(SEEN, 0) e.gave = nil end         -- one that was in the picture is let go later: the game looks at its own answer of the last frame
    st.h = on and h or nil
end, function(ret)
    local h = thread.get_hook_storage().h
    if h then try("what player 2 sees", eyes.look, h) end
    return ret
end)
-- The way to the player: some rays to the first one, answered in the next frame. One that is after player 2 casts them to
-- player 2, and when it is asked for player 1 (to be kicked it needs a clear way) it is looked at here.
local asks = {}                                 -- by thread: an enemy after player 2 is about to say from where to where
hook("EnemyHeadUpdater", "updateRayToPlayer", function(args)
    local st = thread.get_hook_storage()
    st.k = nil
    local e = now() and whose(args[2])
    if not e then return end
    e.about, e.told = e.told, e.mine and eyes.goal ~= 0 and free("player") or nil
    if not e.told then return end
    eyes.asked = eyes.asked + 1
    st.k = sdk.to_int64(args[1])
    asks[st.k] = true
end, function(ret)
    local st = thread.get_hook_storage()
    if st.k then asks[st.k] = nil end
    return ret
end)
hook("EnemyCommonParamUserData", "getCastRayPositions", function(args)
    if asks[sdk.to_int64(args[1])] then args[4] = sdk.to_ptr(eyes.goal) end
end)
for _, class in ipairs({ "Ch1c0HeadUpdaterCommon", "Ch1c8z0HeadUpdater" }) do
    hook(class, "checkRayToPlayerForFatal", function(args)
        local st = thread.get_hook_storage()
        local e = now() and sdk.to_int64(args[3]) == addr(C.p1) and whose(args[2])
        st.e = e and e.about and e or nil
    end, function(ret)
        local e = thread.get_hook_storage().e
        if not e then return ret end
        local p = eyes[1]
        local hit = wall(p.x, p.y + 1.3, p.z, e.x, e.y + 1.2, e.z)
        return sdk.to_ptr((not hit or hit > sqrt(e.d1) - 0.5) and 1 or 0)
    end)
end
-- What can be done to an enemy is only offered to who sees it: those that only camera 2 sees are not for player 1.
hook("PlayerTargetSelector", "checkTargetType", function(args)
    local st = thread.get_hook_storage()
    st.no = nil
    local e = C.head1 and now() and eyes.of(sdk.to_int64(args[3]))
    if not e or not e.gave then return end
    local o = sdk.to_managed_object(args[2])
    if not o or o:read_qword(0x50) ~= C.head1 then return end             -- PlayerTargetSelector.HeadUpdater
    st.no = true
    return sdk.PreHookResult.SKIP_ORIGINAL
end, function(ret)
    return thread.get_hook_storage().no and sdk.to_ptr(0) or ret
end)
-- Is the player aiming at it? The game follows the camera of the first one; here the one of player 2 too.
local function aimed(v)                         -- v: a capsule. How near the line of the camera goes to the segment in the middle of it
    local p, d = C.eye, C.fwd
    local x, y, z = v:read_float(0), v:read_float(4), v:read_float(8)
    local ux, uy, uz, r = v:read_float(16) - x, v:read_float(20) - y, v:read_float(24) - z, v:read_float(32)
    local wx, wy, wz = p.x - x, p.y - y, p.z - z
    local uu, ud, uw, dw = ux * ux + uy * uy + uz * uz, ux * d.x + uy * d.y + uz * d.z, ux * wx + uy * wy + uz * wz, d.x * wx + d.y * wy + d.z * wz
    local k = uu - ud * ud
    local s = k > 1e-6 and max(0, min(1, (uw - ud * dw) / k)) or 0
    local t = max(0, s * ud - dw)
    s = uu > 1e-6 and max(0, min(1, (uw + t * ud) / uu)) or 0
    wx, wy, wz = wx + t * d.x - s * ux, wy + t * d.y - s * uy, wz + t * d.z - s * uz
    return wx * wx + wy * wy + wz * wz <= r * r
end
hook("Ch1c0BodyUpdaterCommon", "isAimedByPlayer", function(args)
    thread.get_hook_storage().v = now() and C.p2:read_byte(HOLD) & 1 ~= 0 and free("player") and sdk.to_valuetype(args[3], "via.Capsule") or nil
end, function(ret)
    local v = thread.get_hook_storage().v
    if not v or sdk.to_int64(ret) & 0xFF ~= 0 then return ret end
    return sdk.to_ptr(try("aimed at", aimed, v) and 1 or 0)
end)
-- Its shapes to be hit in: the ones apart if it is seen or near the first player; here near player 2 as well.
hook("Ch1c0BodyUpdaterCommon", "updateDamageCollision", function(args)
    local st = thread.get_hook_storage()
    st.e = nil
    if not now() then return end
    local e, o = whose(args[2])
    if not e then return end
    if not e.keep then
        local k = node(o, NUMBERS)
        e.keep = k and k:read_float(KEEP) or 0
    end
    if e.d2 <= e.keep * e.keep and free("player") then st.e = lend(e, 1) end
end, given_back)
-- How finely each one is drawn and moved: by how far it is from the camera that is closer. With the distances of the game.
local function measure(d)                       -- d: one of the two drivers of a character
    local a = d:get_address()
    local k = eyes.near[a]
    if not k then
        eyes.all = eyes.all + 1
        k = { turn = eyes.all % 6 }
        eyes.near[a] = k
    end
    k.n = C.n
    if k.two and (C.n + k.turn) % 6 ~= 0 then return k end
    local b = node(d, BODY)
    k.context = b and b:read_qword(CONTEXT) or 0
    local c = k.context ~= 0 and node(b, CONTEXT)
    if not c then k.two = nil return end
    local m, e, x, y, z = eyes.main, C.eye, c:read_float(PLACE), c:read_float(PLACE + 4) + 1, c:read_float(PLACE + 8)
    k.one = (x - m:read_float(SPOT)) ^ 2 + (y - m:read_float(SPOT + 4)) ^ 2 + (z - m:read_float(SPOT + 8)) ^ 2
    k.two = (x - e.x) ^ 2 + (y - e.y) ^ 2 + (z - e.z) ^ 2
    return k
end
local function level(k, d, at)                  -- how many of its distances (they are squared) are left behind, seen from camera 2; at: where it keeps them
    local l = d:read_qword(at)
    if k.list ~= l then
        local o = node(d, at)
        local items = o and node(o, ITEMS)
        k.list, k.steps = l, {}
        for i = 1, items and min(o:read_dword(COUNT), 8) or 0 do k.steps[i] = items:read_float(FIRST + (i - 1) * 4) end
    end
    local n = 0
    for i, f in ipairs(k.steps) do if f < k.two then n = i end end
    return n, #k.steps
end
local function drawn(d)
    local k = measure(d)
    if not k then return end
    local n, most = level(k, d, 0x50)           -- CharacterLODControlDriver: _LODDistanceSqList; 0x38: BaseLODLevel
    local base = d:read_dword(0x38)
    n = n + (base < 0x80000000 and base or base - 0x100000000) - (cam.fov < 20 and 2 or cam.fov < 40 and 1 or 0)      -- a camera that brings things closer
    return max(0, min(most, n))
end
hook("CharacterLODControlDriver", "calcLODLevel", function(args)
    thread.get_hook_storage().d = now() and sdk.to_managed_object(args[2]) or nil
end, function(ret)
    local d, was = thread.get_hook_storage().d, sdk.to_int64(ret) & 0xFFFFFFFF
    local n = d and was > 0 and was < 100 and try("detail", drawn, d)
    if not n or n >= was or not free("detail") then return ret end
    eyes.detail = eyes.detail + 1
    return sdk.to_ptr(n)
end)
-- The one of the movements: with ten enemies or more, those that camera 1 has far away or does not see move every few frames.
-- For what camera 2 sees and has closer the level is worked out here, in the way of the game, which is then left out.
local OWN, FAR, NOW, BEFORE = 0x58, 0x48, 0x50, 0x54                        -- EnemyCpuLODControlDriver: EnemyBody, LODDistanceSqList, CurrentLODLevel, PrevLODLevel
local function moved(d)
    local k = eyes.many and measure(d)
    local e = k and eyes.of(k.context)
    if not e or not e.two or e.one and k.one <= k.two or d:read_qword(OWN) == 0 or eyes.main:read_byte(0xD0) ~= 0 then return end       -- MainCameraController: player 1 looks through a scope, and everything moves
    local n, most = level(k, d, FAR)
    if most == 0 or d:call("checkForceLOD_0") == true then return end
    return n
end
hook("EnemyCpuLODControlDriver", "updateLODControl", function(args)
    if not now() then return end
    local d = sdk.to_managed_object(args[2])
    local n = d and try("detail", moved, d)
    if not n or not free("detail") then return end
    eyes.moved = (eyes.moved or 0) + 1
    local was = d:read_dword(NOW)
    if n ~= was then d:call("invokeOnChangedLOD(chainsaw.LODControlUserData.LOD_LEVEL)", n) end
    d:write_dword(BEFORE, was)
    d:write_dword(NOW, n)
    return sdk.PreHookResult.SKIP_ORIGINAL
end)
-- Whose turn it is to attack is kept for each player, and those in its picture go first: in the picture of the one they attack.
local function exact(e, two)
    e = lend(e, (two and e.two or not two and e.one) and 1 or 0)
    if e then eyes.exact = eyes.exact + 1 end
    return e
end
hook("EnemyAttackPermitManager", "requestAttackPermit", function(args)
    local st = thread.get_hook_storage()
    local e = now() and eyes.of(sdk.to_int64(args[3]))
    st.e = e and exact(e, sdk.to_int64(args[4]) == addr(C.p2)) or nil
end, given_back)
hook("character.ActionCondition_EnemyAttackDefaultWorker", "isInsideCameraMain", function(args)
    local st = thread.get_hook_storage()
    local e = now() and eyes.of(sdk.to_int64(args[4]))
    st.e = e and exact(e, e.mine) or nil
end, given_back)

---- for the report: where each player hits them, and what they make of it
local PARTS = { [0] = "head", "chest", "stomach", "shoulder", "upper arm", "forearm", "hand", "thigh", "shin", "foot" }       -- chainsaw.EnemyDefine.BodyParts
function eyes.hit(h, i, what)
    local a = addr(i:call("get_AttackOwnerObject"))
    local who = a ~= 0 and (a == C.body and 2 or a == C.body1 and 1)
    local e = who and eyes.of(h:read_qword(CONTEXT))
    if not e then return end
    e.by = who
    if eyes.hits[who] >= 25 then return end
    eyes.hits[who] = eyes.hits[who] + 1
    local d = i:call("get_DamageUserData")
    local p = d and d:get_field("Parts")
    log.info(string.format("player %d hits an enemy: %s, it does %d; %.1f m from player 2 and %.1f from player 1, camera 1 %s it and camera 2 %s", who, PARTS[p] or "part " .. tostring(p), what,
        sqrt(e.d2), sqrt(e.d1), e.one and "sees" or "does not see", e.two and "does" or "does not"))
end
hook("EnemyHeadUpdater", "findDamageReaction", function(args)
    local st = thread.get_hook_storage()
    st.h = now() and sdk.to_managed_object(args[2]) or nil
    st.i = st.h and sdk.to_managed_object(args[3])
end, function(ret)
    local st = thread.get_hook_storage()
    if st.h and st.i then try("hit of an enemy", eyes.hit, st.h, st.i, sdk.to_int64(ret) & 0xFFFFFFFF) end
    return ret
end)
function eyes.report()
    local n, one, two, mine = 0, 0, 0, 0
    for _, e in pairs(eyes.known) do
        if C.n - e.n <= 1 then n = n + 1 one = one + (e.one and 1 or 0) two = two + (e.two and 1 or 0) mine = mine + (e.mine and 1 or 0) end
    end
    return string.format("%d now, camera 1 sees %d, camera 2 %d, after player 2 %d; seen only by camera 2 %d times; told of player 2 %d, drawn better for camera 2 %d, moved for it %d, turns to attack put right %d",
        n, one, two, mine, eyes.given, eyes.asked, eyes.detail, eyes.moved or 0, eyes.exact)
end
end)()

---------------------------------------------------------------- every frame
local ready = 0
local function playing()                        -- cutscenes, shops, photo mode and the inventory need the whole screen
    local s = single("chainsaw.CameraSystem")
    local c = s and s:call("get_MainCameraController")
    local t = c and c:call("get_BusyCameraType")
    if t ~= C.kind then C.kind = t log.info("camera type: " .. tostring(t)) end
    if t == C.RIDES then C.riding = true elseif t and t >= 0 and t <= 5 then C.riding = nil end     -- a menu or a scene in the middle does not end it
    return t ~= nil and t >= 0 and t <= 5 and t ~= C.RIDES
end
local function stray()                          -- the game only loads the ground around player 1: too far away, player 2 falls
    local p, q = C.p1:call("get_Position"), C.p2:call("get_Position")
    local dx, dy, dz = q.x - p.x, q.y - p.y, q.z - p.z
    local far = dx * dx + dz * dz > 25 * 25 or abs(dy) > 12
    C.far = far and (C.far or 0) + 1 or 0
    if C.far < 3 then return end
    C.far = 0
    try("bring", bring)
    C.brought = (C.brought or 0) + 1
    if C.brought <= 20 then log.info("player 2 was left behind and comes back: " .. vec(q)) end
end
---------------------------------------------------------------- health of player 2
-- Neither player reaches the game's own death while the other one stands: health stops at 1 and that player is out
-- of action until the other one, next to it, holds the button for a moment, or until some time passes. With both down the game ends.
local HP, NO_DAMAGE, NO_DEATH = 0x14, 0x19, 0x1A        -- fields of chainsaw.HitPoint
local LIFT, REACH = 2, 3                                -- seconds holding the button, metres
local DEAD_HEAD = 0x20                                  -- PlayerBehaviorTreeAction_MFSM_Base.HeadUpdater
local NORMAL = 1                                        -- PlayerDefine.DeadType.Normal
local hurt = { hits = 0, falls = 0, blocked = 0, friendly = 0, inside = {} }
sdk.hook(sdk.find_type_definition("chainsaw.PlayerHeadUpdater"):get_method("onHitDamage"), function(args)
    local st = thread.get_hook_storage()
    st.who = nil
    local who = sdk.to_int64(args[2])
    if not C.head or (who ~= C.head and who ~= C.head1) then return end
    local i = sdk.to_managed_object(args[3])
    local o = i and i:call("get_AttackOwnerObject")
    local a = addr(o)
    if a ~= 0 and a == (who == C.head and C.body1 or C.body) then      -- the players hurt each other only if they chose to
        local on = C.set.friendly == true
        local k = on and "friendly" or "blocked"
        hurt[k] = hurt[k] + 1
        if hurt[k] <= 5 then log.info(string.format("hit between players %s: %s to player %d", on and "let through" or "left out", tostring(i:call("get_Damage")), who == C.head and 2 or 1)) end
        if not on then return sdk.PreHookResult.SKIP_ORIGINAL end
    end
    local me = who == C.head and C.two or C.one
    me.by, me.by_n = o and tostring(o:call("get_Name")) or "nobody", C.n
    st.t = sdk.to_int64(args[1])
    st.who, hurt.inside[st.t] = who, who        -- on this thread: both can be hit at once
    -- the game takes this protection off after every hit: with two hits in one frame the second one killed for real
    if me.hp and (me == C.two or me.mine) and not hurt.ending then me.hp:write_byte(NO_DEATH, 1) end
end, function(ret)
    local st = thread.get_hook_storage()
    if st.who then hurt.inside[st.t] = nil end
    return ret
end)
-- Two players are twice the shots: an option of the menu makes enemies take more of them. Only the health they lose is less:
-- how they react stays the same, and so does a hit that the game has already marked as the last one.
do
local DAMAGE, KILLS, ENEMY = 0x88, 0xCD, "chainsaw.EnemyHeadUpdater"         -- HitController.DamageInfo
local kinds = {}
sdk.hook(sdk.find_type_definition("chainsaw.CharacterHeadUpdater"):get_method("onHitDamage"), function(args)       -- this is the step that takes the health away
    local st, k = thread.get_hook_storage(), C.set.enemies
    st.info = nil
    if k <= 100 or not C.head then return end
    local o, i = sdk.to_managed_object(args[2]), sdk.to_managed_object(args[3])
    local t = o and o:get_type_definition()
    local name = t and t:get_full_name()
    if not name or not i then return end
    if kinds[name] == nil then kinds[name] = t:is_a(ENEMY) == true end
    local d = i:read_dword(DAMAGE)
    if d >= 0x80000000 then d = d - 0x100000000 end
    if not kinds[name] or i:read_byte(KILLS) ~= 0 or abs(d) < 2 then return end
    st.info, st.was = i, d
    i:write_dword(DAMAGE, max(1, math.floor(abs(d) * 100 / k + 0.5)))
    hurt.tough = (hurt.tough or 0) + 1
    if hurt.tough <= 5 then log.info(string.format("enemies take more to fall: %d of %d for %s", i:read_dword(DAMAGE), d, name)) end
end, function(ret)
    local st = thread.get_hook_storage()
    if st.info then st.info:write_dword(DAMAGE, st.was & 0xFFFFFFFF) st.info = nil end
    return ret
end)
end
-- Deadly attacks ask for the death directly. For player 1 only those of a hit are held back: a fall or a trap
-- leaves nobody to lift.
sdk.hook(sdk.find_type_definition("chainsaw.PlayerHeadUpdater"):get_method("requestDead"), function(args)
    if not C.head or hurt.ending then return end
    local who = sdk.to_int64(args[2])
    local me = who == C.head and C.two or who == C.head1 and hurt.inside[sdk.to_int64(args[1])] == who and C.one.mine and C.one
    if not me then return end
    me.fatal = sdk.to_int64(args[3]) & 0xFFFFFFFF
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
-- What a hit calls when it leaves no health at all.
sdk.hook(sdk.find_type_definition("chainsaw.PlayerHeadUpdater"):get_method("onDead"), function(args)
    if not C.head or hurt.ending then return end
    local who = sdk.to_int64(args[2])
    local me = who == C.head and C.two or who == C.head1 and C.one.mine and C.one
    if not me or not me.hp then return end
    me.fatal = me.fatal or 0
    me.hp:write_dword(HP, 1)
    log.info("death of a hit held back: " .. (me == C.one and "player 1" or "player 2") .. ", by " .. tostring(me.by))
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
-- In case player 2 reaches the death some other way: it must not end the game while player 1 is alive.
sdk.hook(sdk.find_type_definition("chainsaw.PlayerBehaviorTreeAction_MFSM_PlayDeadMotion"):get_method("onStart"), function(args)
    local a = sdk.to_managed_object(args[2])
    if a and C.head and a:read_qword(DEAD_HEAD) == C.head then hurt.dying = C.n log.info("player 2 started the death of the game") end
end, nil)
-- Some enemies end the game themselves when their grab or attack kills "the player". The cause tells who asked:
-- 1 to 12 the death of a player, 18 to 65 an enemy; the rest (partner, time, vehicles) is never touched.
function hurt.not_over(what, cause)
    cause = sdk.to_int64(cause) & 0xFFFFFFFF
    if hurt.forced then return false end
    local h = C.p1 and C.p1:call("get_HitPoint")
    local hp, two = h and h:call("get_CurrentHitPoint") or 0, C.two
    local mine = hurt.dying and C.n - hurt.dying <= 1800
    if not hurt.ending and C.p2 and hp > 0 and not mine and (cause >= 1 and cause <= 12 or cause >= 18 and cause <= 65) then
        mine = not C.one.held and (two.held or two.by_n and C.n - two.by_n < 300)
    end
    local one_n = C.one.by_n or -9999
    if two.by_n and C.n - two.by_n <= 60 and two.by_n > one_n and cause >= 18 and cause <= 65 then mine = true end      -- player 1 may be held by another enemy
    if hurt.spared and C.n - hurt.spared <= 1800 and cause == hurt.spared_by then mine = true end      -- see GoGameOver below
    local block = mine and hp > 0 and not hurt.ending
    hurt.asked = (hurt.asked or 0) + 1
    if hurt.asked <= 60 then log.info(string.format("the game asks for its end (%s): cause %d, health of player 1 %d, player 1 held %s, player 2 held %s, last hit %s: %s", what, cause, hp,
        tostring(C.one.held), tostring(two.held), two.by_n and C.n - two.by_n .. " frames ago by " .. tostring(two.by) or "none", block and "left out" or "goes on")) end
    return block
end
sdk.hook(sdk.find_type_definition("chainsaw.CharacterManager"):get_method("reserveGameOver"), function(args)
    if hurt.not_over("reserve", args[3]) then return sdk.PreHookResult.SKIP_ORIGINAL end
end, nil)
sdk.hook(sdk.find_type_definition("chainsaw.CharacterManager"):get_method("requestGameOver"), function(args)
    if not hurt.not_over("request", args[4]) then return end
    -- the request of a deadly attack comes seconds later, player 2 may be up again by then; it may also come more than once
    if not hurt.spared or C.n - hurt.spared > 1800 then hurt.dying, C.reborn = nil, true
    elseif hurt.stuck then hurt.check, hurt.stuck = C.n + 30, nil end
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
-- The deadly attack of an enemy, such as the chainsaw: its behaviour tree takes the first character of the game, always
-- player 1, and empties its health, whoever was hit. When it was player 2, that part and the red screen are left out,
-- and player 2 falls instead.
do
local KIND, CAUSE, RED = 0x50, 0x54, 0x58               -- BehaviorTreeAction_MFSM_GoGameOver: GameOverType, GameOverCause, _PostEffectSetted
local PLAYER_DIES = 1
local function victim(arg)                             -- the player it hit, by what was last hit and by who is closer
    local tree = arg and arg:read_qword(0x10) or 0
    local go = tree ~= 0 and sdk.to_managed_object(sdk.to_ptr(tree)):call("get_GameObject")
    local p = go and go:call("get_Transform"):call("get_Position")
    local function far(c) local q = c:call("get_Position") return p and sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2) or 0 end
    local function since(me) return me.by_n and C.n - me.by_n or 9999 end
    local a, b, i, j = far(C.p1), far(C.p2), since(C.one), since(C.two)
    local two
    local own = go and addr(go)                         -- the tree may be the one of the player itself
    if own == C.body then two = true
    elseif own == C.body1 then two = false
    elseif hurt.sawn and C.n - hurt.sawn <= 1800 then two, hurt.sawn = false, nil       -- seen when it started
    elseif j <= 90 and i > j + 5 and (not p or b < 4) then two = true              -- just hit, and player 1 was not
    elseif i <= 90 and j > i + 5 and (not p or a < 4) then two = false
    else two = p ~= nil and b < a end
    log.info(string.format("deadly attack of %s: %.1f m from player 1, %.1f m from player 2, hits %d and %d frames ago: it was player %d", go and tostring(go:call("get_Name")) or "?", a, b, i, j, two and 2 or 1))
    return two
end
sdk.hook(sdk.find_type_definition("chainsaw.BehaviorTreeAction_MFSM_GoGameOver"):get_method("start"), function(args)
    local st = thread.get_hook_storage()
    st.act = nil
    if not C.head or not C.p2 or not C.two.hp or hurt.ending then return end
    local a = sdk.to_managed_object(args[2])
    if not a or a:read_dword(KIND) ~= PLAYER_DIES then return end
    if not try("deadly attack", victim, sdk.to_managed_object(args[3])) then hurt.spared = nil return end
    hurt.spared, hurt.spared_by, hurt.stuck = C.n, a:read_dword(CAUSE), true
    C.two.fatal = hurt.spared_by
    st.act = a
    a:write_dword(KIND, 0)
end, function(ret)
    local a = thread.get_hook_storage().act
    if a then a:write_dword(KIND, PLAYER_DIES) a:write_byte(RED, 1) end
    return ret
end)
end
-- The chainsaw kills with an animation for two that has no way out: the enemy would stay in its last pose, and the
-- player with it. It starts here, so it is left out: the enemy goes on with its swing, and the player falls.
do
local DEADLY = 0xD0C3ECBC                       -- the other action asked for here is the one of a dodge or a parry
sdk.hook(sdk.find_type_definition("chainsaw.Ch1d1z1HeadUpdater"):get_method("requestGrappleAction"), function(args)
    if sdk.to_int64(args[4]) & 0xFFFFFFFF ~= DEADLY or not C.p2 or hurt.ending then return end
    local who = sdk.to_int64(args[3])
    if who == C.body1 and not C.one.mine then hurt.sawn = C.n log.info("deadly grapple of the chainsaw on player 1, with nobody to lift it") end
    local me = who == C.body and C.two or who == C.body1 and C.one.mine and C.one
    if not me or not me.hp then return end
    hurt.saws = (hurt.saws or 0) + 1
    if hurt.saws <= 30 then log.info(string.format("deadly grapple of the chainsaw on player %d left out%s", me == C.one and 1 or 2, me.down and ", it was already down" or "")) end
    if not me.down then me.fatal, me.by, me.by_n = 45, "the chainsaw", C.n end          -- EM_Chd1 in GameOverCauseType
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
end
-- The end of the game may also get lost on the way: the enemy that has to ask for it is hit or replaced by another one,
-- and player 1 stays dead in front of a camera that no longer moves.
function hurt.watch()
    local cm = manager()
    local c = player1() or player1(true)
    if not c then hurt.limbo = nil return end      -- loading
    local hp = c:call("get_HitPoint"):call("get_CurrentHitPoint")
    local dead = hp <= 0 or hurt.ending or hp <= 1 and not C.one.down and cm:call("get_IsGameOverReserved") == true
    if not dead or cm:call("get_RequestedGameOver") == true then hurt.limbo = nil return end
    hurt.limbo = hurt.limbo or os.clock()
    if os.clock() - hurt.limbo < 12 then return end
    hurt.limbo, hurt.forced = nil, true
    log.info(string.format("player 1 has been dead for 12 s (health %d) and the end did not come: asking for it", hp))
    cm:call("requestGameOver(chainsaw.gui.GameOverGuiKind, chainsaw.gui.GameOverDefinition.GameOverCauseType)", 1, 1)
    hurt.forced = nil
end
---------------------------------------------------------------- grabs
-- While an enemy holds a player, this step of the enemy counts the presses of its button and frees it. It runs on
-- every frame of the grab. A player that is down is freed at once: otherwise the grab would never end, because the
-- game waits for a death that does not come.
do                                              -- a block of its own: Lua allows 200 names at a time
local ACTION = { TRIES = 0x24, OWN_BUTTON = 0x21, WHO = 0x38, COUNT = 0x48, WAITED = 0x4C, OWNER = 0x58 }   -- Ch1c0z0BehaviorTreeAction_CheckEscapeGrapple
local ESCAPE = sdk.find_type_definition("chainsaw.Ch1c0z0BehaviorTreeAction_CheckEscapeGrapple")
local DRIFT, LOST = 0.8, 4                      -- metres a grab may move by itself, and when it is given up
local function victim(a, at)
    local who = C.head and a and a:read_qword(at) or 0
    return who ~= 0 and (who == C.head and C.two or who == C.head1 and C.one) or nil
end
sdk.hook(ESCAPE:get_method("update"), function(args)
    local a = sdk.to_managed_object(args[2])
    local me = victim(a, ACTION.WHO)
    if not me then return end
    local g = me.grab
    if not g then g = { n = C.n } me.grab = g end
    g.seen = C.n
    if not g.foe and a:read_qword(ACTION.OWNER) ~= 0 then
        g.foe = hold(sdk.to_managed_object(sdk.to_ptr(a:read_qword(ACTION.OWNER))):call("get_Context"))
    end
    if me.down or g.lost then
        a:write_byte(ACTION.OWN_BUTTON, 1)
        a:write_dword(ACTION.TRIES, max(1, min(100, a:read_dword(ACTION.TRIES))))
        a:write_float(ACTION.COUNT, 1000)
        a:write_float(ACTION.WAITED, 1000)
        if not g.freed then g.freed = true log.info("grab ended: " .. (me.down and "the player is down" or "it went too far")) end
    end
end, nil)
-- What is shown to who is held is asked for by each kind of enemy, and there is one for all, placed for the whole screen:
-- player 1 would see it. For player 2 it is asked for later, with the second interface, in the same frames and with the same
-- numbers. The one drawn here stays until that one has been seen working.
local GRAB, GUIDE = 102, 20
local function shown(class, name, at, kind, how)        -- at: where who is held is kept; how: asks for it, and tells how far it is
    local d = sdk.find_type_definition("chainsaw." .. class)
    local m = d and d:get_method(name)
    if not m then return end
    sdk.hook(m, function(args)
        if C.twin.doing == sdk.to_int64(args[2]) then return end
        local a = sdk.to_managed_object(args[2])
        local who = a and a:read_qword(at) or 0
        if who ~= 0 and C.past and who == C.past.head then return sdk.PreHookResult.SKIP_ORIGINAL end     -- also when it is leaving
        if victim(a, at) ~= C.two then return end
        C.two.prompt, C.two.prompts = C.n, kind
        C.two.effort = try("break free", how, a, C.twin.usable(kind) and cam.on and not C.menu, args) or 0
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, nil)
end
local function same(a, usable, args)
    local far = a:call("getProgress()")
    if usable then C.twin.later(a, "openGUI(chainsaw.ActionSignGuiPattern, System.Single)", sdk.to_int64(args[3]) & 0xFFFFFFFF, far) end
    return far
end
shown("Ch1c0z0BehaviorTreeAction_CheckEscapeGrapple", "updateGUI", ACTION.WHO, GRAB, function(a, usable)
    if usable then C.twin.later(a, "updateGUI()") end
    return a:read_float(ACTION.COUNT) / max(1, a:read_dword(ACTION.TRIES))
end)
shown("EnemyBehaviorTreeAction_MFSM_CheckEscapeGrapple", "openGUI", 0x48, GRAB, same)
shown("Ch4f9z0BehaviorTreeAction_CheckEscapeGrapple", "openGUI", 0x48, GUIDE, same)
shown("Ch1d4z0BehaviorTreeAction_CheckEscapeGrapple", "openGUI", 0x80, GRAB, function(a, usable) if usable then C.twin.later(a, "openGUI()") end end)
-- Seen on console: held by an enemy, player 2 and the enemy slid together across the map. The place where the grab
-- began is kept, and both are taken back by the same distance.
function hurt.pin(me, c)
    local g = me.grab
    if g and C.n - g.seen > 5 and c:call("get_IsInGrappleDamage") ~= true then
        log.info(string.format("grab of %s over after %d frames, taken back %.1f m in total", me == C.one and "player 1" or "player 2", C.n - g.n, g.sum or 0))
        me.grab, g = nil, nil
    end
    if not g and c:call("get_IsInGrappleDamage") == true then g = { n = C.n, seen = C.n } me.grab = g end
    me.held = g ~= nil
    local p = c:call("get_Position")
    if not g then me.place = p return end
    local a = me.place or p
    me.place = a
    local dx, dy, dz = p.x - a.x, p.y - a.y, p.z - a.z
    local d = sqrt(dx * dx + dy * dy + dz * dz)
    g.logs = g.logs or 0
    if g.logs < 12 and (C.n - g.n) % 4 == 0 and (me.grabs or 0) < 4 then
        g.logs = g.logs + 1
        local f = g.foe and g.foe:call("get_Position")
        log.info(string.format("grab of %s, frame %d: %.2f m from the start, at %s, enemy at %s, grapple %s", me == C.one and "player 1" or "player 2", C.n - g.n, d, vec(p), f and vec(f) or "?", tostring(c:call("get_IsInGrappleDamage"))))
        if g.logs == 12 then me.grabs = (me.grabs or 0) + 1 end
    end
    if me ~= C.two or not g.foe or d <= DRIFT then return end
    if d > LOST and C.n - g.n > 90 then g.lost = true end
    local k = DRIFT / d - 1
    local f = g.foe:call("get_Position")
    c:call("setTransform(via.vec3, via.Quaternion)", Vector3f.new(p.x + dx * k, p.y + dy * k, p.z + dz * k), c:call("get_Rotation"))
    g.foe:call("setTransform(via.vec3, via.Quaternion)", Vector3f.new(f.x + dx * k, f.y + dy * k, f.z + dz * k), g.foe:call("get_Rotation"))
    g.sum = (g.sum or 0) - d * k
end
end
local function name(me) return me == C.one and "player 1" or "player 2" end
local function crouch(c, on)
    if c:call("get_IsCrouch") ~= on then c:call("requestSwitchCrouch") end
end
C.free_one = function()                         -- player 1 back to the rules of the game
    local me = C.one
    if me.mine then
        me.hp:write_byte(NO_DEATH, 0)
        if me.down or me.shield then me.hp:write_byte(NO_DAMAGE, 0) end
    end
    C.one, hurt.ending = {}, nil
end
local function get_up(me, c, part, why)
    local full = me.hp:call("get_DefaultHitPoint")
    me.hp:write_dword(HP, max(1, math.floor(full * part)))
    me.down, me.last, me.shield = nil, nil, 3
    try("stand up", crouch, c, false)
    log.info(string.format("%s is back on its feet (%s), health %d/%d", name(me), why, me.hp:call("get_CurrentHitPoint"), full))
end
local function fall(me, why)
    me.down, me.last, me.shield, me.t, me.near, me.close = C.n, 1, nil, 0, 0, nil
    hurt.falls = hurt.falls + 1
    me.hp:write_dword(HP, 1)
    me.hp:write_byte(NO_DAMAGE, 1)
    log.info(name(me) .. " is down: " .. why)
end
local function apart()
    local p, q = C.p1:call("get_Position"), C.p2:call("get_Position")
    local dx, dy, dz = q.x - p.x, q.y - p.y, q.z - p.z
    return dx * dx + dz * dz > REACH * REACH or abs(dy) > 1.8
end
local function track(me, c, dt)                 -- hits, falls and the moment of protection; returns the health
    local h = me.hp
    local hp = h:call("get_CurrentHitPoint")
    if me == C.two and me.last and not me.down and C.set.damage < 2 then       -- as chosen in the menu; a hit that leaves nothing is not halved
        if C.set.damage == 0 then me.fatal = nil end
        if hp < me.last and (hp > 1 or C.set.damage == 0) then
            hp = hp + math.ceil((me.last - hp) * (C.set.damage == 0 and 1 or 0.5))
            h:write_dword(HP, hp)
        end
    end
    if me.last and hp < me.last then
        hurt.hits, me.flash = hurt.hits + 1, 0.4
        local tick = me.held and me.last - hp < 50              -- a grab hurts little by little
        if not tick and hurt.hits <= 200 then log.info(string.format("%s hit: %d to %d by %s, reaction %s%s", name(me), me.last, hp, me.by_n and C.n - me.by_n < 5 and me.by or "something else", tostring(c:call("get_DamageType")), me.held and ", held" or "")) end
    end
    me.last, me.flash = hp, max(0, (me.flash or 0) - dt)
    if me.shield then                           -- a moment without damage after getting up
        me.shield = me.shield - dt
        if me.shield <= 0 then me.shield = nil end
        h:write_byte(NO_DAMAGE, me.shield and 1 or 0)
    end
    if not me.down and (me.fatal or hp <= 1) then fall(me, me.fatal and "deadly attack, kind " .. me.fatal or "no health left") end
    me.fatal = nil
    return hp
end
local function lifting(other)                   -- on purpose: just being near is not enough
    if other == C.two then return C.using == true end
    return C.pad1 ~= nil and (C.pad1:call("get_Button") or 0) & (C.use_bit or CROSS) ~= 0
end
local function wait_for_help(me, c, other, dt)
    me.down = C.n
    me.hp:write_byte(NO_DAMAGE, 1)
    if C.n % 30 == 0 then try("lie down", crouch, c, true) end
    me.t, me.close = me.t + dt, not apart()
    me.lifted = me.close and not other.held and lifting(other)
    if me.lifted then me.near = me.near + dt
    elseif not other.held then me.near = max(0, me.near - dt) end        -- held by an enemy: it waits
    if me.near >= LIFT then return get_up(me, c, 0.5, "lifted by " .. name(other)) end
    if C.set.alone <= 0 or me.t < C.set.alone then return end
    if me == C.two then try("bring", bring) end
    get_up(me, c, 0.25, "alone")
end
local function health()                         -- every frame of play
    if C.reborn then return remove("the game took it for dead") end
    if hurt.check and C.n >= hurt.check then              -- the animation of a deadly attack has no way out
        hurt.check = nil
        return remove("a deadly attack does not let it go")
    end
    if hurt.ending then                         -- until the game gives player 1 its health back
        if C.p1:call("get_HitPoint"):call("get_CurrentHitPoint") > 0 then C.free_one() end
        return
    end
    local now = os.clock()
    local dt = min(0.1, now - (hurt.clock or now))
    hurt.clock = now
    local h1 = C.p1:call("get_HitPoint")
    if not C.two.hp or not h1 then return end
    if addr(C.one.hp) ~= addr(h1) then C.one = { hp = hold(h1) } end
    local one, two = C.one, C.two
    try("grab of player 1", hurt.pin, one, C.p1)
    try("grab of player 2", hurt.pin, two, C.p2)
    local hp1 = h1:call("get_CurrentHitPoint")
    if hp1 <= 0 then                            -- the game is already ending
        if not hurt.over then
            hurt.over = true
            log.info(string.format("player 1 has no health: protected %s, it had %s, last hit by %s", tostring(one.mine), tostring(one.last), tostring(one.by)))
        end
        return
    end
    hurt.over = nil
    local full = h1:call("get_DefaultHitPoint")
    if full > 0 and two.hp:call("get_DefaultHitPoint") ~= full then two.hp:call("set_DefaultHitPoint", full) end
    two.hp:write_byte(NO_DEATH, 1)
    -- player 1 only falls while there is somebody to lift it; with player 2 down, or without its controller, it dies as usual
    if one.mine or h1:read_byte(NO_DEATH) == 0 then
        one.mine = one.down ~= nil or (C.pad ~= nil and not two.down)
        h1:write_byte(NO_DEATH, one.mine and 1 or 0)
    end
    -- without anything to heal with, player 2 recovers what player 1 does
    local hp2, up = two.hp:call("get_CurrentHitPoint"), one.last and hp1 - one.last or 0
    if up >= full * 0.05 and hp1 <= full and not two.down and hp2 > 0 and hp2 < full and not loot.cure() then
        local to = min(full, hp2 + up)
        two.hp:write_dword(HP, to)
        log.info(string.format("player 2 heals with player 1: %d to %d", hp2, to))
        two.last = to
    end
    if one.mine then track(one, C.p1, dt) else one.last, one.fatal = hp1, nil end
    hp2 = track(two, C.p2, dt)
    hurt.part = full > 0 and hp2 / full or 1
    if one.down and two.down then               -- nobody left: the death of the game, as it does it
        log.info("both players are down: the game ends")
        hurt.ending = true
        h1:write_byte(NO_DEATH, 0) h1:write_byte(NO_DAMAGE, 0)
        one.mine, one.down = nil, nil
        h1:write_dword(HP, 0)
        C.p1:call("get_HeadUpdater"):call("requestDead(chainsaw.PlayerDefine.DeadType, System.Action`1<System.Boolean>)", NORMAL, nil)
        return
    end
    if one.down then wait_for_help(one, C.p1, two, dt) end
    if two.down then wait_for_help(two, C.p2, one, dt) end
end
local function bar(x, y, w, h, k, c)
    draw.filled_rect(x - 2, y - 2, w + 4, h + 4, 0xA0000000)
    if k > 0 then draw.filled_rect(x, y, max(2, w * min(1, k)), h, c) end
end
local function centered(s, x, y) draw.text(s, x - imgui.calc_text_size(s).x / 2, y, 0xFFFFFFFF) end
-- The panel of player 2: the same ring, gun, knife and numbers the game shows to player 1, at the same place of its
-- half. Everything was measured on the panel of the game; the pictures of the gun and the knife are the game's own.
local ring = { X = 1817, Y = 976, arcs = {}, count = 0 }
-- a piece of a ring, from angle a to b in degrees clockwise from the top (180 at most), as thin rows
function ring.arc(r1, r2, a, b, col, step)
    if b <= a then return end
    local key = string.format("%g %g %g %g %g", r1, r2, a, b, step)
    local rows = ring.arcs[key]
    if not rows then
        rows = {}
        local ax, ay, bx, by = math.sin(math.rad(a)), -math.cos(math.rad(a)), math.sin(math.rad(b)), -math.cos(math.rad(b))
        local function clip(l, h, k, c)         -- the part of l..h where k * x + c >= 0
            if abs(k) < 1e-6 then if c < -1e-6 then return 1, 0 end return l, h end
            if k > 0 then return max(l, -c / k), h end
            return l, min(h, -c / k)
        end
        local function piece(y, l, h)
            local m = y + step / 2
            l, h = clip(l, h, -ay, ax * m)
            l, h = clip(l, h, by, -bx * m)
            if h - l > 0.05 then rows[#rows + 1] = { l, y, h - l } end
        end
        for i = 0, math.ceil(2 * r2 / step) - 1 do
            local y = -r2 + i * step
            local m = y + step / 2
            local o = r2 * r2 - m * m
            if o > 0 then
                o = sqrt(o)
                local n = r1 * r1 - m * m
                if n > 0 then n = sqrt(n) piece(y, -o, -n) piece(y, n, o) else piece(y, -o, o) end
            end
        end
        ring.count = ring.count + 1
        if ring.count > 300 then ring.arcs, ring.count = {}, 1 end
        ring.arcs[key] = rows
    end
    for i = 1, #rows do local w = rows[i] draw.filled_rect(ring.X + w[1], ring.Y + w[2], w[3], step, col) end
end
function ring.field(o, ...)
    for _, n in ipairs({ ... }) do o = o and o:get_field(n) end
    return o
end
function ring.middle(t)                        -- centre and size of a texture of the game
    local p, s, c = t:call("get_GlobalPosition"), t:call("get_Size"), t:call("get_ControlPoint") or 0
    local w, h = s:get_field("w"), s:get_field("h")
    return p.x + w * (0.5 - (c & 3) / 2), p.y + h * (0.5 - (c >> 2) / 2), w, h
end
function ring.pictures()                        -- finds the ones of player 1, to make ours like them
    local all = {}
    for k, n in pairs({ g = "chainsaw.RemainingBulletGuiBehavior", f = "chainsaw.KnifeHudGuiBehavior" }) do
        local list = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene"):call("findComponents(System.Type)", sdk.typeof(n))
        for _, c in ipairs(list and list:get_elements() or {}) do
            local t = c:get_field(k == "g" and "_SlotGuiOrg" or "_OrgTexPanel")
            if k == "g" then t = ring.field(t, "_IconTex") elseif t then ring.owner = hold(c) end
            if t then all[k] = hold(t) break end
        end
    end
    if not all.g then return end
    local s, like = 0.5, {}                     -- each half shows the interface at half its size
    for k, o in pairs(all) do
        local x, y, w, h = ring.middle(o)
        local text
        like[k], text = __draw.study(o)
        log.info(string.format("panel: %s %.0f x %.0f at %.0f %.0f: %s", k == "g" and "gun" or "knife", w, h, x, y, text))
        ring[k == "g" and "gun" or "knife"] = { w * s, h * s }
    end
    __draw.like = like
end
function ring.update(inv)                       -- a few times per second
    if not ring.gun and (ring.tries or 0) < 20 and C.n % 60 == 0 then
        ring.tries = (ring.tries or 0) + 1
        try("pictures of the panel", ring.pictures)
    end
    local w = inv and inv:call("getEquippedWeapon(chainsaw.EquipType)", 0)
    ring.item = w and w:call("get_ItemId") or nil
    ring.parts = w and w:call("get_WeaponCustomPartsId") or -1
    if w and (w:call("get_CurrentAmmoMax") or 0) > 0 then
        ring.mag, ring.full = w:call("get_CurrentAmmoCount") or 0, w:call("get_CurrentAmmoMax")
        ring.rest = inv:call("getItemCountSum(chainsaw.ItemID)", w:call("get_CurrentAmmo")) or 0
        local now = string.format("%d / %d", ring.mag, ring.rest)
        if now ~= C.ammo then C.ammo = now log.info("ammunition of player 2: " .. now) end
    else ring.mag = nil end
    local k = inv and inv:call("getEquippedWeapon(chainsaw.EquipType)", 1)
    ring.blade_item = k and k:call("get_ItemId") or nil
    ring.cure = C.p2:call("get_HitPointVital") ~= 0 and loot.cure() ~= nil
    ring.blade = k and (k:call("get_CurrentDurabilityProportion") or 1) or nil
end
function ring.knife_no(item)                    -- the picture of a knife: the panel of player 1 is asked for it, and left as it was
    ring.nos = ring.nos or {}
    if ring.nos[item] == nil and ring.owner then
        local all = {}
        for _, n in ipairs({ "_OrgTexPanel", "_OrgTexBasePanel", "_TexPanel_Color", "_TexBasePanel_Color" }) do
            local t = ring.owner:get_field(n)
            if t then all[#all + 1] = { t, t:call("get_UVPatternNo") } end
        end
        if not all[1] then return nil end
        local ok, e = pcall(ring.owner.call, ring.owner, "changeKnifeIconTex", item)
        local no = all[1][1]:call("get_UVPatternNo")
        for _, w in ipairs(all) do w[1]:call("set_UVPatternNo", w[2]) end
        ring.nos[item] = ok and no or false
        log.info(string.format("panel: picture of knife %d is %s, the one of player 1 is %s %s", item, tostring(no), tostring(all[1][2]), ok and "" or tostring(e)))
    end
    return ring.nos[item]
end
function ring.set_knife(o)
    local no = ring.knife_no(ring.blade_item)
    if no then o:call("set_UVPatternNo", no) end
end
function ring.set(o)
    sdk.find_type_definition("chainsaw.gui.GuiPlayObjectExtension"):get_method("setItemIcon_uvs2030"):call(nil, o, ring.item, ring.parts)
end
function ring.heal(X, Y)                        -- hold the triangle to heal
    if not ring.cure or C.two.down then return end
    imgui.push_font_size(18)
    local text = C.tr("Heal", "Curarse")
    local x = X - 62 - imgui.calc_text_size(text).x
    draw.filled_circle(x - 14, Y, 11, 0xC0202020)
    for i = 0, 10 do draw.filled_rect(x - 14 - i * 0.6, Y - 7 + i, i * 1.2 + 1, 1, 0xFFA0D860) end
    draw.text(text, x, Y - 9, 0xFFFFFFFF)
    imgui.pop_font_size()
end
function ring.draw(part, flash)
    if C.n % 6 == 0 or ring.item == nil then
        try("panel", ring.update, C.armed and C.p2:call("get_HeadUpdater"):call("get_InventoryController") or nil)
    end
    local X, Y = ring.X, ring.Y
    if C.twin.on(93, 77) then return ring.heal(X, Y) end
    if C.twin.expected() then                   -- the one of the game comes and goes, as that of player 1 does; this one is for when it should be there and is not
        if C.aim and not C.bag.on and not C.two.down then ring.missed = (ring.missed or 0) + 1 end
        if (ring.missed or 0) < 90 then return ring.heal(X, Y) end
    end
    local a = math.floor(max(0, min(1, part)) * 67.5 + 0.5) * 2
    if part > 0 and a == 0 then a = 2 end
    local vital = C.p2:call("get_HitPointVital") or 0          -- 0 fine, 1 caution, 2 danger
    local low = part <= 0 or vital == 2
    draw.filled_circle(X, Y, 36, low and 0x30101078 or 0x20000000)
    ring.arc(30, 35, a, 135, 0x70181818, 0.5)
    ring.arc(30, 35, 0, a, flash and 0xFFFFFFFF or low and 0xFF3238D0 or vital == 1 and 0xE878C8D8 or 0xE88CC890, 0.5)
    ring.arc(29.6, 30.3, 0, 135, 0x70C8C8C8, 0.75)
    ring.arc(34.7, 35.4, 0, 135, 0x70C8C8C8, 0.75)
    ring.arc(28, 37, 134, 136.5, 0xE0E8E8E8, 0.5)
    ring.arc(32, 33.1, 136.5, 270, 0xB0C8C8C8, 0.5)
    if ring.gun and ring.item then
        local w, h = ring.gun[1], ring.gun[2]
        draw.picture("g", X + 1.6 - w / 2, Y - 4.4 - h / 2, w, h, 0xFFFFFFFF, ring.item .. " " .. tostring(ring.parts), ring.set)
    end
    if ring.blade then
        if ring.knife then draw.picture("f", X - 23.3 - ring.knife[1] / 2, Y - 32 - ring.knife[2] / 2, ring.knife[1], ring.knife[2], 0xFFFFFFFF, ring.blade_item, ring.set_knife) end
        draw.filled_rect(X - 29, Y - 20.4, 15.5, 1.4, 0x60808080)
        draw.filled_rect(X - 29, Y - 20.4, 15.5 * max(0, min(1, ring.blade)), 1.4, 0xE0E0E0E0)
    end
    ring.heal(X, Y)
    if ring.mag then
        local s = tostring(ring.mag)
        imgui.push_font_size(14.5)
        draw.text(s, X + 1.2 - imgui.calc_text_size(s).x, Y + 9.4, ring.mag == 0 and 0xFF3030E0 or ring.mag >= ring.full and 0xFF80DC90 or 0xFFF0F0F0)
        imgui.pop_font_size()
        imgui.push_font_size(11)
        draw.text("/" .. ring.rest, X + 2.2, Y + 12, ring.rest == 0 and 0xFF3030E0 or 0xC0C0C0C0)
        imgui.pop_font_size()
    end
end
local function health_bar()
    if not C.two.hp or not hurt.part or hurt.ending then return end
    if not hurt.drawn then hurt.drawn = true log.info("health bar of player 2 on screen") end
    local k = C.two.down and 0 or hurt.part
    ring.draw(k, (C.two.flash or 0) > 0)
    if C.two.prompt and C.n - C.two.prompt < 4 and not C.two.down and not C.twin.on(C.two.prompts) then
        plate(1440, 579) cross(1440, 579)
        imgui.push_font_size(20)
        draw.text(C.tr("Break Free", "Soltarse"), 1462, 570, 0xFFFFFFFF)
        imgui.pop_font_size()
        if C.two.effort > 0 then bar(1390, 602, 100, 4, C.two.effort, 0xFFF0F0F0) end
    end
    local me = C.one.down and C.one or C.two
    if not me.down then return end
    local fallen, other = me == C.one and 1 or 2, me == C.one and 2 or 1
    local mine, yours = fallen * 960 - 480, other * 960 - 480           -- the middle of each half
    imgui.push_font_size(28)
    centered(C.tr("You are down", "Caíste"), mine, 640)
    centered(string.format(me.lifted and C.tr("Player %d is lifting you", "El jugador %d te está levantando") or C.set.alone <= 0 and C.tr("Player %d can lift you", "El jugador %d te puede levantar")
        or C.tr("Player %d can lift you, or wait %d s", "El jugador %d te puede levantar, o esperá %d s"), other, max(0, math.ceil(C.set.alone - me.t))), mine, 680)
    if me.close then
        local text = (me.lifted and C.tr("Lifting player ", "Levantando al jugador ") or C.tr("Hold to lift player ", "Mantené para levantar al jugador ")) .. fallen
        centered(text, yours + 16, 680)
        local x = yours - imgui.calc_text_size(text).x / 2 - 4
        plate(x, 696) cross(x, 696)
    else centered(string.format(C.tr("Player %d is down: get close to lift", "Cayó el jugador %d: acercate para levantarlo"), fallen), yours, 680) end
    imgui.pop_font_size()
    for x = 480, 1440, 960 do bar(x - 130, 725, 260, 8, me.near / LIFT, 0xFFF0F0F0) end
end
---------------------------------------------------------------- the game's own interface, a second time, for player 2
-- The game keeps one controller for each kind of interface in a table, and each controller makes and feeds its panels.
-- Here is a second table: the same, except for the kinds player 2 needs, which lead to controllers made here. Whatever
-- the game does for player 2 is done with that table in place, so the panels are the ones of the game, filled by the
-- game, and they are drawn on the output of camera 2. (A function of its own: Lua allows 200 local names in each.)
;(function()
local twin = { list = {}, bodies = {}, controllers = {}, seen = {}, depth = 0, logged = 0, state = "off" }
C.twin = twin
twin.TABLE = 0x70                               -- GuiManager._GuiControllerTableList
twin.KINDS = { 93, 77, 103, 98, 44, 63, 64, 20, 101, 102, 100, 39, 87, 80, 21, 35, 36, 37 }
twin.NAMES = { [93] = "health", [77] = "ammunition", [103] = "knife", [98] = "weapon shortcuts", [44] = "icon", [63] = "item preview", [64] = "lights over things", [20] = "action guide", [101] = "large warning", [102] = "grapple warning",
    [100] = "small warning", [39] = "kicks", [87] = "melee with the knife", [80] = "reticle", [21] = "log", [35] = "blood, low health", [36] = "blood, held", [37] = "blood, hit" }
twin.SELDOM = { [35] = true, [36] = true, [37] = true, [63] = true }                          -- they come and go all the time: only the first times for the report
twin.TYPE, twin.PREFAB, twin.POOL, twin.READY, twin.PHASE = 0x54, 0x78, 0x88, 0x50, 0x8C
twin.OPEN, twin.PLACE = 0x1E8, 0x20             -- FloatIconGuiBehavior._OpenParam, its WorldPos
twin.KNIFE, twin.KICKS = 0x208, 0x1F0           -- the _CameraGameObject of StealthKillIconGuiBehavior and of EnemyFatalIconGuiBehavior
twin.NEAR, twin.FAR = 0x20C, 0x208              -- ItemNoticeGuiBehavior._MinDistance, _MaxDistance
twin.FILE, twin.VERSION = "re4coop_interface.json", 36
twin.DICT = "System.Collections.Generic.Dictionary`2<chainsaw.GuiType,chainsaw.GuiControllerBehavior>"
do                                              -- if the game closed by itself while this was being set up, leave it out the next time
    local k = json.load_file(twin.FILE)
    if k and k.version == twin.VERSION and k.trying then
        twin.off = true
        log.info("@The original interface for player 2 is left out this time: the game closed while it was being set up.")
        json.dump_file(twin.FILE, { version = twin.VERSION, again = true })
    end
    twin.fine = k ~= nil and k.version == twin.VERSION and not k.trying and not k.again         -- it worked the last time
end
twin.most, twin.starts = 160, 0                 -- lines for the report: enough for each time it is set up, and not without end
local function say(s) twin.logged = twin.logged + 1 if twin.logged <= twin.most then log.info("second interface: " .. s) end end
local function manager_of() return single("chainsaw.GuiManager") end
local function alive() return cam.on and not cam.whole and C.p2 and C.play and not C.menu end
---- how many panels of each kind are open
-- The game keeps one count for everybody, and some panels stay on the screen because another one is open: the ammunition,
-- while there is a reticle. The ammunition of player 1 came up when player 2 aimed, and the other way around. The panels of
-- player 2 are left out of that count, and what is done for player 2 sees a count of its own.
twin.DATA, twin.KINDS_OPEN, twin.NUM = 0x18, 0x20, 0x18         -- GuiManager: PlayerGuiOpenCloseData; its ActiveGuiTypeDatas; ActiveGuiTypeData.ActiveNum
twin.notices = {}                               -- for the ones that watch player 2: what tells them that it loads its gun
twin.open, twin.late = {}, {}                   -- how many of its own are open; the ones that go away while they are open
local function counts(gm)                       -- where the game keeps the count of each kind that player 2 has
    local d = gm:read_qword(twin.DATA)
    if twin.counts and twin.counts.at == d then return twin.counts end
    local l = d ~= 0 and node(gm, twin.DATA)
    l = l and node(l, twin.KINDS_OPEN)
    if not l then return {} end
    local t = { at = d }
    for _, k in ipairs(twin.KINDS) do
        local x = node(l, 0x20 + k * 8)
        if x then t[#t + 1] = { k = k, o = hold(x) } end
    end
    twin.counts = t
    return t
end
function twin.counted(a, opens)                 -- a panel opens or closes; true if it is one of player 2, which the game must not count
    local b = twin.bodies[a]
    if not b or not opens and not b.open then return false end          -- one that opened before it was known here was counted by the game
    if opens and not b.open then twin.open[b.k] = (twin.open[b.k] or 0) + 1
    elseif not opens then twin.open[b.k] = max(0, (twin.open[b.k] or 0) - 1) end
    b.open = opens or nil
    if twin.depth > 0 then
        for _, x in ipairs(twin.counts or {}) do if x.k == b.k then x.put = twin.open[b.k] x.o:write_dword(twin.NUM, x.put) end end
    end
    return true
end
function twin.leaving(a)                        -- one that goes away: true if it was open and not in the count of the game
    local b = twin.bodies[a]
    local open = b and b.open or twin.late[a]
    if b and b.open then twin.open[b.k] = max(0, (twin.open[b.k] or 0) - 1) end
    twin.bodies[a], twin.late[a] = nil, nil
    return open == true
end
---- the table in place, only for what is done here and now
-- All of this happens at the end of the updates of a frame, in calls made from here. The game itself uses its interface from
-- whichever thread is free, so nothing of player 2 is done while the game is at it: it is noted, and done here (twin.later).
function twin.enter()
    if twin.state ~= "on" or not C.p2 then return false end
    twin.depth = twin.depth + 1
    if twin.depth > 1 then return true end
    local gm = manager_of()
    twin.gm = gm
    twin.first = gm:read_qword(twin.TABLE)
    gm:write_qword(twin.TABLE, twin.table)
    for _, x in ipairs(counts(gm)) do
        x.was, x.put = x.o:read_dword(twin.NUM), twin.open[x.k] or 0
        if x.was ~= x.put then x.o:write_dword(twin.NUM, x.put) end
    end
    twin.asking = loot.asking
    loot.asking = twin.case
    return true
end
function twin.leave()
    if twin.depth == 0 then return end
    twin.depth = twin.depth - 1
    if twin.depth > 0 then return end
    twin.gm:write_qword(twin.TABLE, twin.first)
    for _, x in ipairs(twin.counts or {}) do    -- the difference, in case the game counted something in the meantime
        if x.was and x.was ~= x.put then x.o:write_dword(twin.NUM, max(0, x.was + x.o:read_dword(twin.NUM) - x.put)) end
        x.was = nil
    end
    loot.asking = twin.asking
end
function twin.with(what, f, ...)
    if not twin.enter() then return end
    local d = twin.depth
    local r = try(what, f, ...)
    twin.depth = d
    twin.leave()
    return r
end
---- what the game asks for player 2 in the middle of its updates
twin.put_off, twin.kept, twin.done = {}, {}, {}
function twin.later(o, m, ...)                  -- o: the object, m: what is to be called, or a function that gets the object, and what with
    local a = addr(o)
    if #twin.put_off >= 40 then return end
    local k = twin.kept[a] or { o = hold(o) }
    k.n, twin.kept[a] = C.n, k
    twin.put_off[#twin.put_off + 1] = { a = a, o = k.o, m = m, s = C.p2 and C.p2:read_qword(twin.STATE), n = select("#", ...), ... }
end
function twin.catch_up()
    local list = twin.put_off
    if C.n % 300 == 0 then for a, k in pairs(twin.kept) do if C.n - k.n > 120 then twin.kept[a] = nil end end end
    if #list == 0 then return end
    twin.put_off = {}
    twin.with("put off", function()
        local now = C.p2:read_qword(twin.STATE)
        for _, x in ipairs(list) do
            local own = type(x.m) == "function"
            local name = own and "mark" or x.m:match("^%w+")
            local other = x.s and x.s ~= now    -- what player 2 was doing when it was asked: the game clears it every frame
            twin.doing = x.a
            if other then C.p2:write_qword(twin.STATE, x.s) end
            if own then try(name, x.m, x.o, table.unpack(x, 1, x.n)) else try(name, x.o.call, x.o, x.m, table.unpack(x, 1, x.n)) end
            if other and C.p2:read_qword(twin.STATE) == x.s then C.p2:write_qword(twin.STATE, now) end
            twin.doing = nil
            if not twin.done[name] then twin.done[name] = true say("asked by the game for player 2 and done here: " .. name) end
        end
    end)
    twin.doing = nil
end
function twin.on(...)                           -- have these been seen working? until then the drawings made here stay
    if twin.state ~= "on" then return false end
    for _, k in ipairs({ ... }) do if not twin.seen[k] then return false end end
    return true
end
function twin.usable(k) local t = twin.list[k] return twin.state == "on" and t ~= nil and t.ready == true end
function twin.expected() return not twin.off and (twin.state ~= "on" and (twin.tries or 0) < 8 or twin.usable(93) and twin.usable(77)) end      -- its health and ammunition are the ones of the game, or will be
---- making the controllers
-- A controller of the game with a single panel stops as soon as that panel is closed, and what hangs from it stops too. What
-- the game uses to open a panel starts it again. The panels of the case are opened in another way: theirs must never stop.
twin.AWAKE, twin.STOPS = {}, 0x68               -- the kinds; GuiControllerBehavior: it is allowed to stop
local BYTES, WORDS = { 0x68, 0x69, 0x6A, 0x6B, 0x6C }, { 0x54, 0x58, 0x5C, 0x60, 0x64, 0x70, 0x74, 0xAC }
local function fill(o, from)                    -- what a controller has written in the scene
    for _, i in ipairs(WORDS) do o:write_dword(i, from:read_dword(i)) end
    for _, i in ipairs(BYTES) do o:write_byte(i, from:read_byte(i)) end
    local p = from:get_field("_Prefab")
    if p then o:set_field("_Prefab", p) end
end
sdk.hook(sdk.find_type_definition("chainsaw.GuiControllerBehavior"):get_method("setup"), function(args)
    local a = sdk.to_int64(args[2])
    local t = twin.making or twin.controllers[a]
    if not t then return end
    twin.controllers[a] = t
    try("controller", fill, sdk.to_managed_object(args[2]), t.from)
    if twin.AWAKE[t.k] then sdk.to_managed_object(args[2]):write_byte(twin.STOPS, 0) end
end, nil)
for _, m in ipairs({ "registerGuiController", "unregisterGuiController" }) do
    sdk.hook(sdk.find_type_definition("chainsaw.GuiManager"):get_method(m), function(args)
        if twin.making or twin.controllers[sdk.to_int64(args[3])] then return sdk.PreHookResult.SKIP_ORIGINAL end
    end, nil)
end
local function keep_log()                       -- the panel of the log tells its manager that it is there: the one of player 1 has to stay
    local m = single("chainsaw.ActivityLogManager")
    local b = m and m:get_field("GuiBehavior")
    if b and not twin.bodies[addr(b)] and twin.state == "off" then twin.log_panel = hold(b) end
    local w = twin.log_panel
    if w and twin.state ~= "off" and addr(b) ~= addr(w) and w:call("get_Valid") == true then m:set_field("GuiBehavior", w) end
end
local CREATE = sdk.find_type_definition("via.GameObject"):get_method("create(System.String, via.Folder)")
local function behavior_in(from)                -- the panel a controller of the game already has
    local l = node(from, twin.POOL)
    local items = l and node(l, 0x10)
    local e = items and l:read_dword(0x18) > 0 and node(items, 0x20)
    local ref = e and e:get_field("<PoolObjectRef>k__BackingField")
    return ref and ref:call("get_Target")
end
local function own_fields(from, to)             -- the settings of a panel written in the scene; what it finds by itself is left alone
    local t, n = from:get_type_definition(), 0
    while t and t:get_full_name() ~= "chainsaw.AppBehaviorBase" and t:get_full_name() ~= "via.Behavior" do
        for _, f in ipairs(t:get_fields()) do
            local ft = not f:is_static() and f:get_type()
            local tn = ft and ft:get_full_name() or ""
            local base = ft and ft:get_parent_type()
            if not f:is_static() and not f:get_name():find("^<") and (PLAIN[tn] or base and base:get_full_name() == "System.Enum" or tn:find("UserData") or tn:find("Userdata")) then
                pcall(function() local v = from:get_field(f:get_name()) if v ~= nil then to:set_field(f:get_name(), v) n = n + 1 end end)
            end
        end
        t = t:get_parent_type()
    end
    return n
end
local function child(from, parent)              -- a panel placed in the scene has no mould: another one is put together like it
    local go = behavior_in(from)
    if not go then return false end
    local mine = CREATE:call(nil, tostring(go:call("get_Name")), go:call("get_Folder")):add_ref()
    mine:call("get_Transform"):call("set_Parent", parent:call("get_Transform"))
    local names, all = {}, go:call("get_Components")
    for _, x in ipairs(all and all:get_elements() or {}) do
        local d = x:get_type_definition()
        local n = d:get_full_name()
        if n ~= "via.Transform" then
            names[#names + 1] = n
            local y = mine:call("createComponent(System.Type)", sdk.typeof(n))
            if y and n:find("^via%.") then
                copy(x, y)
                if n == "via.gui.GUI" then y:call("set_Asset", x:call("get_Asset")) y:call("set_RenderOutputID", C.out2 or 2) end
            elseif y then own_fields(x, y) end
        end
    end
    say("panel put together: " .. table.concat(names, ", "))
    return true
end
local function make(k)
    local from = twin.game:call("get_Item(chainsaw.GuiType)", k)
    if not from then return say(twin.NAMES[k] .. ": the game has none") end
    local d = from:get_type_definition():get_full_name()
    local p = from:get_field("_Prefab")
    local mould = p and tostring(p:call("get_Path")) or ""
    local src = from:call("get_GameObject")
    say(string.format("%s: %s, mould %s, %d panels, single %d", twin.NAMES[k], d, mould ~= "" and mould or "none", from:read_dword(0x74), from:read_byte(0x6C)))
    local go = CREATE:call(nil, "re4coop_interface_" .. k, src:call("get_Folder")):add_ref()
    local t = { k = k, from = hold(from), go = go, at = C.n }
    twin.making = t
    local ok, e = pcall(function()
        if mould == "" then child(from, go) end
        t.c = go:call("createComponent(System.Type)", sdk.typeof(d)):add_ref()
        t.a = addr(t.c)
        twin.controllers[t.a] = t
    end)
    twin.making = nil
    if not ok then error(e, 0) end
    return t
end
twin.make = make
local function panels(t, f)                     -- the panels a controller has made
    local l = node(t.c, twin.POOL)
    local items = l and node(l, 0x10)
    for i = 0, items and min(l:read_dword(0x18), 32) - 1 or -1 do
        local e = node(items, 0x20 + i * 8)
        local ref = e and e:get_field("<PoolObjectRef>k__BackingField")
        local go = ref and ref:call("get_Target")
        if go then f(go) end
    end
end
twin.panels = panels
local function attend(t)                        -- finds the new panels and keeps them all on the output of camera 2
    local function look(b)
        local phase = b.b:read_dword(twin.PHASE)
        if phase == 6 and b.phase == 6 or b.g:call("get_Valid") ~= true then return end          -- put away
        local out = C.out2 or 2                 -- it changes while somebody looks through a glass
        if b.g:call("get_RenderOutputID") ~= out then b.g:call("set_RenderOutputID", out) end
        if phase ~= b.phase then
            b.phase = phase
            if t.k == 80 and phase == 5 then twin.gone = (twin.gone or 0) + 1 end
            t.said = (t.said or 0) + 1
            if t.k ~= 64 and (not twin.SELDOM[t.k] or t.said <= 8) then say(string.format("%s: phase %d, drawn %s", twin.NAMES[t.k], phase, tostring(b.go:call("get_DrawSelf")))) end
        end
        if phase == 2 and b.g:call("get_Ready") == true and not twin.seen[t.k] then twin.seen[t.k] = true say(twin.NAMES[t.k] .. " of the game in use for player 2") end
    end
    local l = node(t.c, twin.POOL)
    local n = l and l:read_dword(0x18)
    if n == t.size and C.n % 30 ~= 0 then       -- the same ones as before: some kinds have thirty, and all but a few are put away
        for _, b in pairs(t.bodies or {}) do look(b) end
        return
    end
    t.size = n
    panels(t, function(go)
        local a = addr(go)
        t.bodies = t.bodies or {}
        local b = t.bodies[a]
        if not b then
            local all, found = go:call("get_Components"), nil
            for _, x in ipairs(all and all:get_elements() or {}) do if x:get_type_definition():is_a("chainsaw.GuiBehaviorBase") then found = x end end
            local g = comp(go, "via.gui.GUI")
            if not found or not g then return end
            b = { b = hold(found), g = hold(g), go = hold(go), k = t.k, name = found:get_type_definition():get_full_name() }
            t.bodies[a], twin.bodies[addr(found)] = b, b
            t.n = (t.n or 0) + 1
            if t.n == 1 then say(string.format("%s: panel %s, ready %s", twin.NAMES[t.k], b.name, tostring(g:call("get_Ready")))) end
        end
        look(b)
    end)
end
---- the parts of the game that watch a player and open its panels
local function watch(name)
    local o = sdk.create_instance(name):add_ref()
    o:call(".ctor()")
    o:call("onSetup(chainsaw.PlayerBaseContext, chainsaw.CharacterControlIndex, chainsaw.PlayerBaseContext, chainsaw.CharacterControlIndex)", C.p2, twin.index or 0, nil, twin.index2 or 1)
    o:call("onStart()")
    say("watching player 2 with " .. name)
    twin.eyes[#twin.eyes + 1] = o
    twin.notices[#twin.eyes] = name == twin.HUD and sdk.create_instance("chainsaw.gui.GuiObserverNotify_OnReload"):add_ref() or nil
    if name:find("Shortcut") then twin.watchers = { [addr(o)] = o } end
end
local function unwatch(o) twin.with("closing", function() o:call("onClear()") o:call("onDestroy()") end) end
-- Each of them looks for the case of its player once, when it starts, and keeps it: with the wrong one, the ammunition of
-- player 1 is what shows on the half of player 2. It is looked at from time to time, and the watcher is made again.
twin.HUD, twin.WORKS = "chainsaw.gui.HudGuiObserver", 0x38     -- its _WorkList
twin.HOLDS = { ["chainsaw.gui.RemainingBulletGuiWork"] = 0x58, ["chainsaw.gui.KnifeHudGuiWork"] = 0x48, ["chainsaw.gui.WeaponShortcutGuiObserver"] = 0x38 }     -- _InventoryController
function twin.cases(f)                          -- everything that keeps a case: what it is, and which one it has (0: none yet)
    local function look(o)
        local n = o:get_type_definition():get_full_name()
        if twin.HOLDS[n] then f(o, n:match("%w+$"), o:read_qword(twin.HOLDS[n])) end
    end
    for _, o in ipairs(twin.eyes or {}) do
        look(o)
        local l = o:get_type_definition():get_full_name() == twin.HUD and node(o, twin.WORKS)
        local items = l and node(l, 0x10)
        for i = 0, items and min(l:read_dword(0x18), 32) - 1 or -1 do
            local w = node(items, 0x20 + i * 8)
            if w then look(w) end
        end
    end
end
function twin.check()
    local wrong, right = nil, {}
    twin.cases(function(_, n, has)
        if has ~= 0 and has ~= twin.case then wrong = (wrong and wrong .. ", " or "") .. n elseif has ~= 0 then right[#right + 1] = n end
    end)
    if not wrong then
        if #right > 0 and not twin.checked then twin.checked = true say("with the case of player 2: " .. table.concat(right, ", ") .. "; handed over " .. tostring(loot.given or 0) .. " times") end
        return
    end
    twin.mended = (twin.mended or 0) + 1
    say("with the case of somebody else: " .. wrong .. (twin.mended <= 3 and "; watching again" or "; given to it"))
    if twin.mended <= 3 then
        local names = {}
        for i, o in ipairs(twin.eyes) do names[i] = o:get_type_definition():get_full_name() unwatch(o) end
        twin.eyes, twin.watchers, twin.checked = {}, nil, nil
        for _, n in ipairs(names) do twin.with("watching", watch, n) end
    else
        local case = loot.case()
        twin.cases(function(o, _, has) if has ~= 0 and has ~= twin.case then o:set_field("_InventoryController", case) end end)
    end
end
local function trying(on) json.dump_file(twin.FILE, { version = twin.VERSION, trying = on or nil }) end
function twin.drop(why)
    if twin.state == "off" then return end
    say("put away: " .. why)
    if twin.state == "on" then for _, o in ipairs(twin.eyes or {}) do unwatch(o) end end
    for a, b in pairs(twin.bodies) do if b.open then twin.late[a] = true end end
    if twin.risk then trying(false) twin.risk = nil end
    for _, t in pairs(twin.list) do
        try("panel", function() if t.go:call("get_Valid") == true then sdk.find_type_definition("via.GameObject"):get_method("destroy"):call(nil, t.go) end end)
    end
    twin.back = C.n + 10
    twin.state, twin.list, twin.bodies, twin.seen, twin.eyes, twin.who, twin.at, twin.probe = "off", {}, {}, {}, {}, nil, C.n, nil
    twin.watchers, twin.told, twin.open, twin.put_off, twin.kept, twin.checked, twin.mended = nil, {}, {}, {}, {}, nil, nil
end
function twin.step()                            -- every frame, before the camera is placed
    if twin.off then return end
    if twin.back and C.n > twin.back then       -- and it comes back if ours said goodbye for it
        twin.back = nil
        local m, w = single("chainsaw.ActivityLogManager"), twin.log_panel
        if m and w and w:call("get_Valid") == true and not m:get_field("GuiBehavior") then m:set_field("GuiBehavior", w) end
    end
    if twin.state ~= "off" and (not C.p2 or twin.who ~= addr(C.p2)) then return twin.drop("player 2 left") end
    if twin.state ~= "off" and twin.probe and twin.probe:call("get_Valid") ~= true then return twin.drop("the scene ended") end
    if twin.state == "off" then
        if not alive() or not C.armed or C.two.down or not twin.main or C.n - (twin.at or -300) < 120 or cam.show then return end
        if (twin.tries or 0) >= 8 then return end
        twin.tries = (twin.tries or 0) + 1
        local gm = manager_of()
        twin.game = node(gm, twin.TABLE)
        twin.case = addr(loot.case())
        if not twin.game or twin.case == 0 then return end
        try("log", keep_log)
        trying(true)
        twin.risk = C.n
        twin.kinds = twin.game:call("get_Count")
        twin.starts = twin.starts + 1
        if twin.starts <= 6 then twin.logged = min(twin.logged, twin.most - 90) end        -- what happens the next times counts as much
        say("starting; kinds in the table: " .. tostring(twin.kinds))
        local d = sdk.create_instance(twin.DICT):add_ref()
        d:call(".ctor(System.Collections.Generic.IDictionary`2<chainsaw.GuiType,chainsaw.GuiControllerBehavior>)", twin.game)
        twin.dict, twin.table = d, addr(d)
        twin.state, twin.i, twin.who, twin.list, twin.eyes = "making", 0, addr(C.p2), {}, {}
        return
    end
    if twin.state == "making" then
        twin.i = twin.i + 1
        local k = twin.KINDS[twin.i]
        if k then
            if twin.game:call("ContainsKey(chainsaw.GuiType)", k) == true then twin.list[k] = try("second interface", make, k) else say(twin.NAMES[k] .. ": not in the table") end
            if twin.list[k] and not twin.probe then twin.probe = twin.list[k].go end
            return
        end
        if twin.i < #twin.KINDS + 5 then return end                 -- some frames for them to wake up
        for key, t in pairs(twin.list) do
            local l = node(t.c, twin.POOL)
            t.ready = t.c:read_byte(twin.READY) ~= 0 and l ~= nil and l:read_dword(0x18) > 0
            say(string.format("%s: set up %s, panels %s", twin.NAMES[key], tostring(t.c:read_byte(twin.READY) ~= 0), l and tostring(l:read_dword(0x18)) or "none"))
            if t.ready then twin.dict:call("set_Item(chainsaw.GuiType, chainsaw.GuiControllerBehavior)", key, t.c) end
        end
        -- Without a preview of its own there is none, instead of one on the half of player 1: those who open it do not look at what they get back.
        if not (twin.list[63] and twin.list[63].ready) then twin.dict:call("Remove(chainsaw.GuiType)", 63) end
        twin.state = "on"
        try("log", keep_log)
        twin.with("watching", watch, "chainsaw.gui.HudGuiObserver")
        if twin.usable(98) then twin.with("watching", watch, "chainsaw.gui.WeaponShortcutGuiObserver") end
        return
    end
    if twin.risk and C.n - twin.risk > (twin.fine and 90 or 300) then twin.risk = nil trying(false) say("set up without trouble") end
    if C.n % 30 == 0 then
        if twin.game:call("get_Count") ~= twin.kinds then return twin.drop("the game changed its table") end
        local case = addr(loot.case())
        if case ~= 0 then twin.case = case try("its case", twin.check) end
        try("log", keep_log)
    end
    for _, t in pairs(twin.list) do if t.ready then try("panels", attend, t) end end
    try("interface under the case", twin.dim)
    try("weapon shortcuts", twin.overdue)
    if alive() then twin.reticle() twin.tell() try("weapon shortcuts", twin.open_shortcuts) try("weapon shortcuts", twin.after_shortcuts) else twin.told, twin.flick = {}, nil end
    try("lights", twin.lights.step)
    try("put off", twin.catch_up)
    twin.with("updating", function()            -- the manager only updates the controllers of its own table
        for _, t in pairs(twin.list) do if t.ready then try("updating", t.c.call, t.c, "updateProcess()") end end
    end)
    if not alive() then return end
    local now = os.clock()
    local dt = min(0.05, max(0.005, now - (twin.t or now)))
    twin.t = now
    twin.with("watching", function() for _, o in ipairs(twin.eyes) do try("watching", o.call, o, "onLateUpdate(System.Single)", dt) end end)
end
---- what the game does for player 2 with its interface
-- The panel of the D-pad counts its own time and then asks its manager to close it. Without the second table in place, the
-- one that closed was the one of player 1, and this one stayed on the screen for good.
twin.STEP, twin.WAITING = 0x1E8, 4              -- WeaponShortcut2GuiBehavior.CurrStep: it has asked to be closed
sdk.hook(sdk.find_type_definition("chainsaw.WeaponShortcut2GuiBehavior"):get_method("lateUpdate"), function(args)
    local a = sdk.to_int64(args[2])
    if twin.doing == a or not twin.bodies[a] or twin.state ~= "on" then return end
    twin.later(sdk.to_managed_object(args[2]), "lateUpdate()")
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
-- Every action that loads a gun, whichever it is, and the button for it with nothing to load, brings the ammunition up: it
-- is told to the interface, and the game has only the one of player 1. With player 2 loading, the ammunition of player 1
-- came up on the half of player 1. Now it is told to the interface of whoever loads.
do
    local WHOSE, acting = 0x20, {}              -- PlayerBehaviorTreeAction_Base and _MFSM_Base: the player that does it; which action each thread is at
    for _, x in ipairs({ { "MFSM_Reload", "onUpdate" }, { "MFSM_ReloadImmediate", "onUpdate" }, { "MFSM_Wp6102Reload", "onUpdate" }, { "RequestReloadGui", "onStart" } }) do
        local d = sdk.find_type_definition("chainsaw.PlayerBehaviorTreeAction_" .. x[1])
        local m = d and d:get_method(x[2])
        if m then
            sdk.hook(m, function(args)
                local st = thread.get_hook_storage()
                st.t = C.head and sdk.to_int64(args[1]) or nil
                if st.t then acting[st.t] = sdk.to_int64(args[2]) end
            end, function(ret)
                local st = thread.get_hook_storage()
                if st.t then acting[st.t] = nil st.t = nil end
                return ret
            end)
        end
    end
    sdk.hook(sdk.find_type_definition(twin.HUD):get_method("onNotify(chainsaw.gui.GuiObserverNotifyBase)"), function(args)
        local a = acting[sdk.to_int64(args[1])]
        local o = a and C.head and sdk.to_managed_object(sdk.to_ptr(a))
        if not o or o:read_qword(WHOSE) ~= C.head then return end
        if twin.state == "on" and twin.loading ~= C.n then
            twin.loading, twin.loads = C.n, (twin.loads or 0) + 1
            for i, e in ipairs(twin.eyes) do if twin.notices[i] then twin.later(e, "onNotify(chainsaw.gui.GuiObserverNotifyBase)", twin.notices[i]) end end
        end
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, nil)
end
-- The blood around the screen: when health changes the game tells those who watch that player, from whichever thread did the
-- damage, and some of them open their panel right there. It has to be the one on the half of the player it belongs to.
twin.WATCHED = 0x18                             -- HudGuiObserver.WorkBase._PlayerBaseContext
for _, x in ipairs({ { "DangerGuiWork", 35, "onChangeHitPoint()" }, { "DangerGuiWork", 35, "onChangeHitPointVital(chainsaw.character.Vital)" }, { "DamageHudWork", 37, "onChangeHitPoint()" },
    { "VitalGuiWork", 93, "onChangeHitPointVital(chainsaw.character.Vital)" } }) do
    local vital = x[3]:find("Vital", 1, true) ~= nil
    sdk.hook(sdk.find_type_definition("chainsaw.gui." .. x[1]):get_method(x[3]), function(args)
        local a = sdk.to_int64(args[2])
        if twin.state ~= "on" or twin.doing == a or not C.p2 then return end
        local w = sdk.to_managed_object(args[2])
        if w:read_qword(twin.WATCHED) ~= addr(C.p2) then return end
        if not twin.usable(x[2]) then return sdk.PreHookResult.SKIP_ORIGINAL end         -- without a panel of its own, none
        if vital then twin.later(w, x[3], sdk.to_int64(args[3]) & 0xFFFFFFFF) else twin.later(w, x[3]) end
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, nil)
end
-- The panel of low health also asks for a flash of the picture, which is always the one of camera 1.
twin.EFFECTS, twin.DAMAGE, twin.NEXT = 0x220, 0xB8, 0x94        -- DangerEffectGuiBehavior.postEffectController, its _DamageLayerRef, DamageLayer._NextCondition
sdk.hook(sdk.find_type_definition("chainsaw.DangerEffectGuiBehavior"):get_method("draw"), function(args)
    local s = thread.get_hook_storage()
    s.layer = nil
    if not twin.bodies[sdk.to_int64(args[2])] then return end
    local e = node(sdk.to_managed_object(args[2]), twin.EFFECTS)
    local l = e and node(e, twin.DAMAGE)
    if l then s.layer, s.was = l, l:read_dword(twin.NEXT) end
end, function(ret)
    local s = thread.get_hook_storage()
    if s.layer then s.layer:write_dword(twin.NEXT, s.was) s.layer = nil end
    return ret
end)
function twin.overdue()                         -- in case it does not go away
    for _, b in pairs(twin.list[98] and twin.list[98].bodies or {}) do
        local late = b.phase and b.phase <= 2 and b.b:read_dword(twin.STEP) == twin.WAITING
        b.late = late and (b.late or 0) + 1 or 0
        if b.late == 40 then
            twin.overdues = (twin.overdues or 0) + 1
            if twin.overdues <= 5 then say("weapon shortcuts: still there, closed from here") end
            twin.with("weapon shortcuts", b.b.call, b.b, "close(System.Boolean)", false)
        end
    end
end
-- With its case open, what the game shows during play gives way, as it does for player 1. The log on the side stays.
function twin.dim()
    local on = C.bag.on == true
    for _, b in pairs(twin.bodies) do
        if on and not b.hid and b.k ~= 21 and b.phase and b.phase < 5 and b.g:call("get_Ready") == true then
            local v = b.g:call("get_View")
            local c = v and v:call("get_Child")
            b.hid = {}
            while c and #b.hid < 40 do
                if c:call("get_ForceInvisible") ~= true then c:call("set_ForceInvisible", true) b.hid[#b.hid + 1] = hold(c) end
                c = c:call("get_Next")
            end
        elseif b.hid and not on then
            if b.g:call("get_Valid") == true then for _, c in ipairs(b.hid) do c:call("set_ForceInvisible", false) end end
            b.hid = nil
        end
    end
end
twin.INPUT_HEAD, twin.STATE = 0x18, 0x270       -- PlayerActionUpdaterInputUnit.PlayerHeadUpdater; PlayerBaseContext.State
twin.HEAD_CONTEXT = 0x50                        -- CharacterHeadUpdater: the character it belongs to
twin.HOLD = 0x100                               -- PlayerDefine.State: aiming
twin.LEFT, twin.STAGE = 0x204, 0x1F0            -- ReticleGuiBehavior: RemainingDisplayTimeSec, CurrStep
-- The game asks for the reticle every frame, from whichever thread is free, and takes it away two frames after the last
-- time. The second table can only be used once the game is done with its updates, so what is asked is noted and done then.
-- By then the game may have cleared what the player is doing, which it looks at before showing anything: it is put back for
-- that moment.
sdk.hook(sdk.find_type_definition("chainsaw.PlayerActionUpdaterInputUnit"):get_method("procReticleGui"), function(args)
    local a = sdk.to_int64(args[2])
    if twin.sighting and twin.sighting == a then return end
    local o = (C.past or C.head and C.p2) and sdk.to_managed_object(args[2])
    local h = o and o:read_qword(twin.INPUT_HEAD)
    if h and C.past and h == C.past.head then return sdk.PreHookResult.SKIP_ORIGINAL end       -- it is leaving: the interface of player 1 would show it when it is not there any more
    if not h or not C.p2 or h ~= C.head then return end
    if a ~= twin.sight_a then twin.sight_a, twin.sight = a, o:add_ref() end
    local s = C.p2:read_qword(twin.STATE)
    twin.asks = (twin.asks or 0) + 1
    if s & twin.HOLD ~= 0 then twin.sight_n, twin.sight_s = C.n, s end
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
-- A reticle that was asked for is shown by the interface later on, and asks the one who wanted it what to show. The game
-- does not expect it to be gone by then.
sdk.hook(sdk.find_type_definition("chainsaw.PlayerActionUpdaterInputUnit"):get_method("applyGuiParam(chainsaw.ReticleGuiBehavior.OpenParam)"), function(args)
    local o = sdk.to_managed_object(args[2])
    local h = o and o:read_qword(twin.INPUT_HEAD) or 0
    h = h ~= 0 and sdk.to_managed_object(sdk.to_ptr(h))
    if h and h:read_qword(twin.HEAD_CONTEXT) ~= 0 then return end
    twin.orphans = (twin.orphans or 0) + 1
    if twin.orphans <= 5 then log.info("a reticle of somebody who is not there any more is left empty") end
    return sdk.PreHookResult.SKIP_ORIGINAL
end, nil)
-- What happens in the case of player 2 is told to its watcher from whichever thread is free, and outside of the moments in
-- which the second table is in place: the panel of the D-pad was asked to the interface of player 1, or to nobody. Those
-- of player 2 are noted, and told to it on the main thread with its own table.
twin.told, twin.NOTE = {}, "chainsaw.ActiveShortcutChangedArgs"
for _, m in ipairs({ "onActiveSlotChanged", "onChangeWeaponShortCut", "onRegisteredShortcut", "onWeaponUsed" }) do
    local d = sdk.find_type_definition("chainsaw.gui.WeaponShortcutGuiObserver"):get_method(m)
    if d then
        sdk.hook(d, function(args)
            local a = sdk.to_int64(args[2])
            if not twin.watchers or not twin.watchers[a] or twin.telling then return end
            twin.heard = (twin.heard or 0) + 1
            if #twin.told < 8 then
                local x = { m = m, o = twin.watchers[a] }
                if m == "onActiveSlotChanged" then
                    local o = sdk.to_managed_object(args[3])
                    for i = 0, 5 do x[i + 1] = o:read_dword(0x10 + i * 4) end
                else for i = 1, m == "onRegisteredShortcut" and 4 or 2 do x[i] = sdk.to_int64(args[2 + i]) & 0xFFFFFFFF end end
                twin.told[#twin.told + 1] = x
            end
            return sdk.PreHookResult.SKIP_ORIGINAL
        end, nil)
    end
end
function twin.tell()
    local list = twin.told
    if #list == 0 then return end
    twin.told = {}
    if not twin.usable(98) or C.bag.on then return end      -- with a case open the game does not show it to player 1 either
    for _, x in ipairs(list) do
        twin.telling = true
        twin.with("weapon shortcuts", function()
            if x.m == "onActiveSlotChanged" then
                local o = twin.note or sdk.create_instance(twin.NOTE):add_ref()
                twin.note = o
                for i = 0, 5 do o:write_dword(0x10 + i * 4, x[i + 1]) end
                x.o:call(x.m, o)
            elseif x.m == "onRegisteredShortcut" then x.o:call(x.m, x[1], x[2], x[3], x[4])
            elseif x.m == "onChangeWeaponShortCut" then x.o:call(x.m, x[1], x[2])
            else x.o:call(x.m, nil, 0) end      -- it only wants to know that one was used
        end)
        twin.telling = nil
        twin.tells = (twin.tells or 0) + 1
        if twin.tells <= 12 then say(string.format("told %s %s %s %s %s %s", x.m, tostring(x[1]), tostring(x[2]), tostring(x[3]), tostring(x[4]), tostring(x[5]))) end
    end
end
-- The watcher of player 2 may never get to hear about its D-pad, so its panel is opened here, the way the watcher does it:
-- which case, which direction, and nothing to register.
twin.PARAM, twin.PANEL_HEAD = "chainsaw.WeaponShortcut2GuiBehavior.OpenParam", "_HeadUpdater"
twin.W_PHASE, twin.W_CASE, twin.W_PANEL = 0x14, 0x38, 0x40      -- WeaponShortcutGuiObserver
twin.A_TYPE, twin.A_DIR = 0x18, 0x20            -- InventoryActiveShortcutInfo: ShortcutType, ShortcutDirection
function twin.open_shortcuts()
    local f = twin.flick
    if not f or C.n - f.at < 2 then return end  -- the change of weapon comes first
    twin.flick = nil
    twin.flicks = (twin.flicks or 0) + 1
    local t, o = twin.list[98], twin.watchers and select(2, next(twin.watchers))
    local told = twin.flicks <= 8
    if not o or not twin.usable(98) then if told then say("weapon shortcuts: the D-pad was used and there is no panel, " .. twin.state) end return end
    local case, h = loot.case(), C.p2:call("get_HeadUpdater")
    twin.with("weapon shortcuts", function()
        local now = case:call("getActiveShortcutInfo(chainsaw.EquipType)", 0)
        local kind, dir = now and now:read_dword(twin.A_TYPE) or 0, now and now:read_dword(twin.A_DIR) or f.dir
        if dir > 3 then dir = f.dir end
        if dir > 3 then return end
        for _, b in pairs(t.bodies or {}) do b.b:set_field(twin.PANEL_HEAD, h) end          -- it would follow player 1
        local p = twin.param or sdk.create_instance(twin.PARAM):add_ref()
        twin.param = p
        p:set_field("InventoryController", case)
        p:set_field("FocusDirection", dir) p:set_field("FocusSlotIndex", kind == 2 and 1 or 0)
        p:set_field("DisplayType", 0) p:set_field("RegistDirection", -1)
        o:call("openShortcutGui(chainsaw.WeaponShortcut2GuiBehavior.OpenParam)", p)
        if told then
            say(string.format("weapon shortcuts: opened for direction %d, asked %d, slot %d; watcher in phase %d, case %s, panel %s; interface hidden %s", dir, f.dir, kind, o:read_dword(twin.W_PHASE),
                o:read_qword(twin.W_CASE) ~= 0 and "yes" or "no", o:read_qword(twin.W_PANEL) ~= 0 and "yes" or "no", tostring(manager_of():call("get_IsHudOff"))))
        end
    end)
    twin.flick_n = told and C.n + 20 or nil
end
function twin.after_shortcuts()                 -- for the report: did it come up?
    if not twin.flick_n or C.n < twin.flick_n then return end
    twin.flick_n = nil
    local t = twin.list[98]
    for _, b in pairs(t and t.bodies or {}) do
        local go = b.g:call("get_GameObject")
        say(string.format("weapon shortcuts: 20 frames later phase %d, step %d, time left %.2f, drawn %s, output %s", b.b:read_dword(twin.PHASE), b.b:read_dword(0x1E8), b.b:read_float(0x1EC), tostring(go:call("get_DrawSelf")), tostring(b.g:call("get_RenderOutputID"))))
    end
end
function twin.reticle()
    local t = twin.list[80]
    if not twin.sight_n or C.n - twin.sight_n > 2 or not twin.usable(80) or C.two.down or C.bag.mute then return end
    local now = C.p2:read_qword(twin.STATE)
    if now & twin.HOLD == 0 then twin.lost = (twin.lost or 0) + 1 end
    C.p2:write_qword(twin.STATE, twin.sight_s)
    twin.sighting = twin.sight_a
    twin.with("reticle", twin.sight.call, twin.sight, "procReticleGui")
    twin.with("reticle", t.c.call, t.c, "updateProcess()")
    twin.sighting = nil
    local wanted = try("reticle", function()
        return C.p2:call("get_HeadUpdater"):call("get_Equipment"):call("get_IsReticle") == true and manager_of():call("get_IsHudOff") ~= true
    end)
    if C.p2:read_qword(twin.STATE) == twin.sight_s then C.p2:write_qword(twin.STATE, now) end
    for _, b in pairs(wanted and t.bodies or {}) do        -- and it stays while it is being asked for
        if b.b:read_dword(twin.PHASE) <= 2 and b.g:call("get_Valid") == true then
            if b.b:read_dword(twin.STAGE) ~= 0 then twin.held = (twin.held or 0) + 1 end
            b.b:write_dword(twin.STAGE, 0)
            b.b:write_float(twin.LEFT, 0.05)
        end
    end
end
-- Which half to draw on is worked out from the camera of the character; player 2 has none, so it gets what player 1 gets.
sdk.hook(sdk.find_type_definition("chainsaw.GuiUtil"):get_method("findRenderTarget(via.GameObject)"), function(args)
    thread.get_hook_storage().mine = twin.depth > 0 and C.body ~= nil and sdk.to_int64(args[2]) == C.body
end, function(ret)
    if thread.get_hook_storage().mine then return sdk.to_ptr(twin.half or 0) end
    return ret
end)
-- Panels that look for the case of their player by its kind.
for _, w in ipairs({ { "chainsaw.LargeActionSignGuiBase3Behavior", "findInventoryController" }, { "chainsaw.KnifeHudGuiBehavior", "initSetup" }, { "chainsaw.KnifeHudGuiBehavior", "setupInventoryController" } }) do
    local d = sdk.find_type_definition(w[1])
    local m = d and d:get_method(w[2])
    if m then
        sdk.hook(m, function(args)
            local st = thread.get_hook_storage()
            st.t = twin.bodies[sdk.to_int64(args[2])] ~= nil and sdk.to_int64(args[1]) or nil
            if st.t then st.was, loot.lent[st.t] = loot.lent[st.t], twin.case end
        end, function(ret)
            local st = thread.get_hook_storage()
            if st.t then loot.lent[st.t] = st.was st.t = nil end
            return ret
        end)
    end
end
---- the light over what enemies leave behind
-- So that it is seen from afar, the game puts a light over each thing that falls to the floor: a panel in the world, which it
-- opens once, when the thing comes to rest, and closes when somebody takes it. It is made for camera 1 only. The ones that
-- are open there are looked at, and each thing is asked to open another one for camera 2, as it does by itself.
local lights = { FILE = "re4coop_lights.json", VERSION = 1, asked = {}, n = 0 }
twin.lights = lights
lights.TABLE, lights.HANDLE, lights.CANCEL, lights.CONTEXT = 0x90, 0x18, 0x20, 0x20         -- GuiControllerBehavior._ManagedInfoTable; ManagedInfo.Handle and Cancel; GuiHandle._Context
lights.FORCED, lights.OWNER = 0x88, "chainsaw.DropItem"                                     -- its _ForceLightEffect: it does not look at what kind of thing it is, nor whether it is still there
do                                              -- if the game closed by itself soon after the first one, they are left out the next time
    local k = json.load_file(lights.FILE)
    if k and k.version == lights.VERSION and k.trying then
        lights.off = true
        log.info("@The lights over things are left out for player 2 this time: the game closed just after the first one.")
        json.dump_file(lights.FILE, { version = lights.VERSION })
    end
    lights.sure = k ~= nil and k.version == lights.VERSION and k.sure == true
end
local function lit(c, asked)                    -- what has its light on, in the table of a controller: by address
    local d, all = node(c, lights.TABLE), {}
    local n = d and min(d:read_dword(0x20), 64) or 0
    local e = n > 0 and node(d, 0x18)
    for i = 0, e and n - 1 or -1 do
        local at = 0x20 + i * 24                -- hash, next, key, value
        local key = node(e, at + 8)
        local x = key and node(e, at + 16)
        local h = x and node(x, lights.HANDLE)
        local c = h and node(h, lights.CONTEXT)
        local b = c and node(c, 0x10)
        local on
        if b then on = b:read_dword(twin.PHASE) < 3 else on = asked and h ~= nil and x:read_byte(lights.CANCEL) == 0 end       -- it has no panel yet
        if on then all[addr(key)] = key end
    end
    return all
end
local function light(o, on)
    lights.asked[addr(o)] = C.n
    local was = o:read_byte(lights.FORCED)
    o:write_byte(lights.FORCED, 1)
    twin.with("light", o.call, o, "setLightEffect(System.Boolean)", on)
    o:write_byte(lights.FORCED, was)
end
function lights.step()
    if lights.risk and C.n - lights.risk > 300 then
        lights.risk, lights.sure = nil, true
        json.dump_file(lights.FILE, { version = lights.VERSION, sure = true })
    end
    if lights.off or C.n % 3 ~= 0 or not twin.usable(64) then return end
    local t = twin.list[64]
    local his, mine = lit(t.from), lit(t.c, true)
    local function rest(a) return C.n - (lights.asked[a] or -99) < 20 end
    for a, o in pairs(his) do
        if not mine[a] and not rest(a) and o:get_type_definition():get_full_name() == lights.OWNER then
            if not lights.sure and not lights.risk then lights.risk = C.n json.dump_file(lights.FILE, { version = lights.VERSION, trying = true }) end
            lights.n = lights.n + 1
            if lights.n <= 5 then say("a light over " .. tostring(o:call("get_GameObject"):call("get_Name")) .. " for player 2 too") end
            light(o, true)
        end
    end
    for a, o in pairs(mine) do if not his[a] and not rest(a) then light(o, false) end end
    if C.n % 900 == 0 then for a, n in pairs(lights.asked) do if C.n - n > 900 then lights.asked[a] = nil end end end
end
---- panels that hang from something in the world
local function turn(q, x, y, z, back)           -- a vector turned by a rotation, or turned back
    local qx, qy, qz, qw = q.x, q.y, q.z, back and -q.w or q.w
    local tx, ty, tz = 2 * (qy * z - qz * y), 2 * (qz * x - qx * z), 2 * (qx * y - qy * x)
    return x + qw * tx + qy * tz - qz * ty, y + qw * ty + qz * tx - qx * tz, z + qw * tz + qx * ty - qy * tx
end
local function seen_from_one(x, y, z)           -- the point that camera 1 sees where camera 2 sees this one
    local a = cam.mgo:call("get_Transform")
    local p, q, p2, q2 = a:call("get_Position"), a:call("get_Rotation"), cam.tr:call("get_Position"), cam.tr:call("get_Rotation")
    x, y, z = turn(q2, x - p2.x, y - p2.y, z - p2.z, true)
    local k = math.tan(math.rad(cam.mcam:call("get_FOV")) / 2) / math.tan(math.rad(cam.c:call("get_FOV")) / 2)
    local a1, b1, c1 = turn(q, x * k, y * k, z)
    if not (abs(a1) + abs(b1) + abs(c1) < 1e5) then return end
    return a1 + p.x, b1 + p.y, c1 + p.z
end
twin.turn, twin.seen_from_one = turn, seen_from_one
local function around(type, before, after)
    sdk.hook(sdk.find_type_definition(type):get_method("lateUpdate"), function(args)
        local st = thread.get_hook_storage()
        st.b = cam.on and twin.bodies[sdk.to_int64(args[2])] or nil
        if st.b then try("panel in the world", before, st.b, st) end
    end, function(ret)
        local st = thread.get_hook_storage()
        if st.b then try("panel in the world", after, st.b, st) st.b = nil end
        return ret
    end)
end
around("chainsaw.FloatIconGuiBehavior", function(b, st)
    local o = node(b.b, twin.OPEN)
    st.o = o
    if not o then return end
    st.x, st.y, st.z = o:read_float(twin.PLACE), o:read_float(twin.PLACE + 4), o:read_float(twin.PLACE + 8)
    b.at = { x = st.x, y = st.y, z = st.z }
    local x, y, z = seen_from_one(st.x, st.y, st.z)
    if x then o:write_float(twin.PLACE, x) o:write_float(twin.PLACE + 4, y) o:write_float(twin.PLACE + 8, z) end
end, function(b, st)
    if st.o then st.o:write_float(twin.PLACE, st.x) st.o:write_float(twin.PLACE + 4, st.y) st.o:write_float(twin.PLACE + 8, st.z) st.o = nil end
end)
-- The picture, the name and the number of an item, beside its button. This panel stands itself where the item is.
around("chainsaw.ItemIconGuiBehavior", function(b, st)
    local t = b.b:call("get_GameObject"):call("get_Transform")
    local p = t:call("get_Position")
    st.t, st.x, st.y, st.z = t, p.x, p.y, p.z
    b.at = { x = p.x, y = p.y, z = p.z }
    local x, y, z = seen_from_one(p.x, p.y, p.z)
    if x then t:call("set_Position", Vector3f.new(x, y, z)) end
end, function(b, st)
    if st.t then st.t:call("set_Position", Vector3f.new(st.x, st.y, st.z)) st.t = nil end
end)
twin.in_view = {}                                  -- by thread: the panel of player 2 that is asking whether its enemy is in view
-- What can be done to an enemy, over it. These two stand in the world and turn to the camera they know. The one of the kicks
-- also counts its own time and asks its manager to close it, so it has to happen with the second table in place; the one
-- with the knife is hidden when camera 1 does not have the enemy in view, which for player 2 is a question for camera 2.
for type, at in pairs({ ["chainsaw.StealthKillIconGuiBehavior"] = twin.KNIFE, ["chainsaw.EnemyFatalIconGuiBehavior"] = twin.KICKS }) do
    sdk.hook(sdk.find_type_definition(type):get_method("lateUpdate"), function(args)
        local st, a = thread.get_hook_storage(), sdk.to_int64(args[2])
        st.b = twin.state == "on" and cam.on and twin.bodies[a] or nil
        if not st.b then return end
        if at == twin.KICKS and twin.doing ~= a then
            twin.later(st.b.b, "lateUpdate()")
            st.b = nil
            return sdk.PreHookResult.SKIP_ORIGINAL
        end
        st.was = st.b.b:read_qword(at)
        if st.was ~= 0 then st.b.b:write_qword(at, addr(cam.go)) end
        st.from = sdk.to_int64(args[1])
        twin.in_view[st.from] = a
    end, function(ret)
        local st = thread.get_hook_storage()
        if st.b then
            if st.was ~= 0 then st.b.b:write_qword(at, st.was) end
            st.b, twin.in_view[st.from] = nil, nil
        end
        return ret
    end)
end
sdk.hook(sdk.find_type_definition("chainsaw.MainCameraController"):get_method("isInside(via.vec3)"), function(args)
    local st = thread.get_hook_storage()
    st.p = nil
    if not twin.in_view[sdk.to_int64(args[1])] then return end
    local v = sdk.to_valuetype(args[3], "via.vec3")
    st.p = v and { x = v:read_float(0), y = v:read_float(4), z = v:read_float(8) }
end, function(ret)
    local p = thread.get_hook_storage().p
    if not p then return ret end
    local x, y = project(p, true)
    return sdk.to_ptr(x and x > 960 and x < 1920 and y > 0 and y < 1080 and 1 or 0)
end)
around("chainsaw.ItemNoticeGuiBehavior", function(b, st)            -- its size and strength go with the distance to the camera
    local p, a, c = b.b:call("get_GameObject"):call("get_Transform"):call("get_Position"), cam.mgo:call("get_Transform"):call("get_Position"), cam.tr:call("get_Position")
    local by = sqrt((p.x - a.x) ^ 2 + (p.y - a.y) ^ 2 + (p.z - a.z) ^ 2) - sqrt((p.x - c.x) ^ 2 + (p.y - c.y) ^ 2 + (p.z - c.z) ^ 2)
    st.f, st.n = b.b:read_float(twin.FAR), b.b:read_float(twin.NEAR)
    b.b:write_float(twin.FAR, st.f + by) b.b:write_float(twin.NEAR, st.n + by)
end, function(b, st)
    b.b:write_float(twin.FAR, st.f) b.b:write_float(twin.NEAR, st.n)
end)
-- Which camera it turns to is a question for the panel itself. The game moves several of them at the same time, each one in a
-- thread: with "the one that is being moved" written down in one place, one took it from another, and the light of player 2
-- jumped at random between its own camera and the one of player 1.
sdk.hook(sdk.find_type_definition("chainsaw.GuiUtil"):get_method("GuiLookAt"), function(args)
    local t = cam.on and cam.go and twin.list[64]
    if t and t.bodies and t.bodies[sdk.to_int64(args[2])] then args[3] = sdk.to_ptr(addr(cam.go)) end
end, nil)
twin.OVER = { ["chainsaw.FloatIconGuiBehavior"] = true, ["chainsaw.ItemIconGuiBehavior"] = true }
function twin.settle()                          -- once camera 2 is in its place for this frame, the icons go exactly over their things
    if twin.state ~= "on" or not alive() then return end
    for _, b in pairs(twin.bodies) do
        if twin.OVER[b.name] and b.at and b.phase and b.phase < 5 then
            local x, y = project(b.at)
            local o = x and node(b.b, 0xB0)     -- GuiBehaviorBase._ControlPanel
            local v = o and b.g:call("get_View")
            if v then
                local w, h = v:read_float(VIEW_SIZE), v:read_float(VIEW_SIZE + 4)
                local p, q = o:call("get_Position"), o:call("get_GlobalPosition")
                local nx, ny = p.x + (x - 960) / 960 * w - q.x, p.y + y / 1080 * h - q.y
                if not b.told then b.told = true say(string.format("%s at %.0f %.0f, moved to %.0f %.0f", b.k == 63 and "item preview" or "icon", p.x, p.y, nx, ny)) end
                if abs(nx - p.x) < w * 0.3 and abs(ny - p.y) < h * 0.3 then o:call("set_Position", Vector3f.new(nx, ny, p.z)) end
            end
        end
    end
end
---- the line on the side that says what was picked up
function twin.got(id, n)
    if not twin.usable(21) then return false end
    return twin.with("log", function()
        local r = sdk.create_instance("chainsaw.gui.ItemGetLogRequest"):add_ref()
        r:call(".ctor(System.Int32, chainsaw.ItemID, chainsaw.gui.LogOwnerType, chainsaw.StatusEffectID)", n, id, 0, -1)
        local q = sdk.create_instance("chainsaw.ActivityLogManager.ActivityLogRequest"):add_ref()
        q:call(".ctor(chainsaw.gui.LogRequestBase, System.Boolean)", r, false)
        if not twin.log then
            twin.log = sdk.create_instance("chainsaw.ActivityLogManager.Worker"):add_ref()
            twin.log:call(".ctor()")
        end
        twin.log:call("requestOpenGui(chainsaw.ActivityLogManager.ActivityLogRequest)", q)
        if not twin.logged_item then twin.logged_item = true say("item announced with the log of the game") end
        return true
    end) == true
end
function twin.report()
    local on, off = {}, {}
    for _, k in ipairs(twin.KINDS) do local t = twin.seen[k] and on or off t[#t + 1] = twin.NAMES[k] end
    log.info(string.format("second interface: %s; in use: %s; not seen yet: %s", twin.off and "left out" or twin.state, table.concat(on, ", "), table.concat(off, ", ")))
    log.info(string.format("reticle of player 2: asked for %d times, state already cleared %d, kept on %d, closed %d", twin.asks or 0, twin.lost or 0, twin.held or 0, twin.gone or 0))
end
end)()
---------------------------------------------------------------- around the case: more panels of the game, for player 2
-- Around its case the game shows panels of its own: what a thing is, what the buttons do, the places of the D-pad. One
-- more of each is made here for player 2, on the output of its camera. They are opened, told and closed from here, with
-- the same calls that the game makes, which does not know about them. What is drawn here stays until the original is on
-- the screen, and comes back if it fails.
;(function()
local twin = C.twin
local pane = { list = {}, fails = {}, good = {}, logged = 0, KINDS = { 23, 51, 22, 99, 48 } }
C.pane = pane
pane.FILE, pane.VERSION = "re4coop_panels.json", 3
local NAMES = { [22] = "options", [23] = "name and description", [48] = "question", [51] = "buttons", [99] = "register shortcut" }         -- GuiType
for k, n in pairs(NAMES) do twin.NAMES[k], twin.AWAKE[k] = n, true end
local PHASE, SETUP, SEGMENT, CONTROL = twin.PHASE, 0x70, 0x7C, 0xB0         -- GuiBehaviorBase: Phase, IsSetupped, GuiSegmentOrder, _ControlPanel
local LEVEL, DEAF = 0x80, 0x80000000            -- its GuiInputLevel: one that is below all the others never listens to controller 1
local TALL = 0.91                               -- of its height on the whole screen: as much smaller as the case
local SOON = 45                                 -- frames: the slowest of them needs less than 20 to be on the screen
pane.lates = {}
local function say(s) pane.logged = pane.logged + 1 if pane.logged <= 150 then log.info("panels of the case: " .. s) end end
-- If the game closes by itself while they are being set up, the note is still there the next time. Then they are tried one
-- by one, and the one that does it is left out. One that has already been seen working on this console is not suspected of
-- anything any more: whatever closed the game with it on the screen was something else.
local note = json.load_file(pane.FILE)
if type(note) ~= "table" or note.version ~= pane.VERSION or type(note.strikes) ~= "table" then note = { version = pane.VERSION, strikes = {} }
else pane.fine = not note.trying and not note.list and not note.careful and next(note.strikes) == nil end          -- the last time all went well: no need to wait
if type(note.fine) ~= "table" then note.fine = {} end
local function save() json.dump_file(pane.FILE, note) end
local function known(k) return pane.good[k] or note.fine[tostring(k)] == true end
local LISTS = { [2] = "recipes", [3] = "parts" }         -- CommandMenuMode: what the panel of the options shows besides them
pane.missed, pane.proven, pane.times = {}, {}, {}
if type(note.list) == "string" then             -- it was showing one of its lists for the first time: that is the one to leave out
    pane.skip = "list " .. note.list
    note.strikes[pane.skip] = (note.strikes[pane.skip] or 0) + 1
    note.list, note.trying = nil, nil
    save()
    log.info("@One of the original lists of the case is left out this time: the game closed while it was in use.")
elseif type(note.trying) == "string" then
    local s = note.trying
    local one = not s:find(" ")
    if one then note.strikes[s] = (note.strikes[s] or 0) + 1 pane.skip = s end
    note.careful, note.trying = true, nil
    save()
    log.info("@" .. (one and "One of the original panels of the case is left out this time: the game closed while it was in use." or "The original panels of the case are tried one by one: the game closed while they were in use."))
end
local function usable(k)
    local s = tostring(k)
    return twin.state == "on" and not twin.risk and pane.skip ~= s and (note.strikes[s] or 0) < 2 and (pane.fails[k] or 0) < 3 and C.model.usable()
end
-- The game counts how many interfaces of each kind are open, and what the two players may do depends on it: with the
-- options of player 2 on the screen, player 1 was in a menu. Those of player 2 are left out of the count, when they open,
-- when they close and when they are taken away.
pane.own, pane.kept_out = {}, 0
local BASE = sdk.find_type_definition("chainsaw.GuiBehaviorBase")
for i, m in ipairs({ "<onInstantiated>b__204_0", "<onInstantiated>b__204_1" }) do         -- what each one does when it opens, and once it is closed
    local d = BASE:get_method(m)
    if d then
        sdk.hook(d, function(args)
            local a = sdk.to_int64(args[2])
            if not pane.own[a] and not twin.counted(a, i == 1) then return end
            pane.kept_out = pane.kept_out + 1
            return sdk.PreHookResult.SKIP_ORIGINAL
        end, nil)
    else say("the game counts in another way: no " .. m) end
end
sdk.hook(BASE:get_method("onDestroy"), function(args)
    local a = sdk.to_int64(args[2])
    local open = twin.leaving(a)                -- those of the interface that is always there
    if not pane.own[a] and not open then return end
    pane.own[a] = nil
    sdk.to_managed_object(args[2]):write_dword(PHASE, 6)        -- one that goes away while it is open is taken out of the count
end, nil)
local function count(k)                         -- how many of a kind are open for the game
    local gm = single("chainsaw.GuiManager")
    local d = gm and node(gm, 0x18)             -- GuiManager: PlayerGuiOpenCloseData; its ActiveGuiTypeDatas; ActiveGuiTypeData.ActiveNum
    local l = d and node(d, 0x20)
    local x = l and node(l, 0x20 + k * 8)
    return x and x:read_dword(0x18) or 0
end
-- The question tells the game which buttons to write at the bottom, and to take them away when it closes: on the half of
-- player 1, who may be in the middle of something. The ones of player 2 are told from here, on a panel of their own.
for _, m in ipairs({ "initGuide", "onClosing" }) do
    local d = sdk.find_type_definition("chainsaw.GeneralDialogGuiBehavior"):get_method(m)
    if d then
        sdk.hook(d, function(args)
            if pane.own[sdk.to_int64(args[2])] ~= 48 then return end
            pane.unsaid = (pane.unsaid or 0) + 1
            return sdk.PreHookResult.SKIP_ORIGINAL
        end, nil)
    else say("the question tells its buttons in another way: no " .. m) end
end
function pane.alone(k)                          -- in case it is counted all the same: the only one that is open is the one of player 2
    local t = pane.list[k]
    return t ~= nil and t.counted == true and count(k) <= 1
end
local function drop(k)
    local t = pane.list[k]
    pane.list[k] = nil
    if t then try("panel", function() if t.go:call("get_Valid") == true then sdk.find_type_definition("via.GameObject"):get_method("destroy"):call(nil, t.go) end end) end
end
local function fail(k, e)
    pane.fails[k] = (pane.fails[k] or 0) + 1
    say(NAMES[k] .. ": " .. tostring(e))
    if pane.fails[k] >= 3 and pane.note then pane.note.set[k] = nil end
    drop(k)
end
local function good(k)                          -- it has been on the screen and nothing happened
    if pane.good[k] then return end
    local s = tostring(k)
    pane.good[k], note.strikes[s] = true, nil
    if not note.fine[s] then note.fine[s] = true save() end
    say(NAMES[k] .. " of the game in use for player 2")
    if pane.note then pane.note.set[k] = nil end
end
-- They are made as soon as the case itself is ready, out of sight, so that they are there when its player opens it.
local function calm() return C.armed and C.play and not C.menu and cam.on and not cam.whole end
local function early() return calm() and C.model.settled() or false end
local function noted(one)                       -- the note of those that have never been seen working; one: that is about to be opened
    local bag, n = C.bag, pane.note
    if n and one and not n.set[one] then n, pane.note = nil, nil end       -- it was about others
    if n and n.early then
        for k in pairs(n.set) do local t = pane.list[k] if not calm() or C.n - n.at > 400 or t and t.woke and C.n - t.woke > 30 then n.set[k] = nil end end
        if bag.on then n, pane.note = nil, nil end          -- now it is about opening them
    end
    if not n then
        local soon = not bag.on
        if soon and not early() then return end
        local set, s = {}, nil
        for _, k in ipairs(pane.KINDS) do
            if usable(k) and not known(k) and not (soon and pane.list[k]) and (not note.careful or not one or k == one) then
                set[k], s = true, s and s .. " " .. k or tostring(k)
                if note.careful then break end
            end
        end
        if not s then return end
        note.trying = s
        save()
        pane.note = { at = C.n, set = set, early = soon }
    elseif next(n.set) == nil or not n.early and not bag.on and C.n - (bag.closed or 0) > 90 then
        note.trying, pane.note = nil, nil
        save()
    end
end
function pane.can(m)                            -- 1: the options, 2: what can be made, 3: the parts
    local s = "list " .. m
    return m == 1 or pane.skip ~= s and (note.strikes[s] or 0) < 2 and (pane.missed[m] or 0) < 3
end
function pane.first(m)                          -- one of its lists is about to be shown
    if m < 2 or note.fine["list " .. m] or note.list == tostring(m) then return end
    note.list, pane.listed = tostring(m), C.n
    save()
end
function pane.seen(m)                           -- in every frame in which it is on the screen
    pane.listed = C.n
    if pane.proven[m] then return end
    pane.times[m] = (pane.times[m] or 0) + 1
    if pane.times[m] < 90 then return end
    pane.proven[m] = true
    if not note.fine["list " .. m] then note.fine["list " .. m], note.strikes["list " .. m], note.list = true, nil, nil save() end
    say(LISTS[m] .. " of the game in use for player 2")
end
function pane.clear()                           -- what comes now has a note of its own: if the game closes, the list on the screen is not to blame
    if note.list then note.list = nil save() end
end
function pane.miss(m, e)                        -- that list is drawn here this time, and always after three; the options are not to blame
    pane.missed[m] = (pane.missed[m] or 0) + 1
    say(LISTS[m] .. ": " .. tostring(e))
end
-- The options of a thing do not hang on the screen like the others: they stand in the world, next to the thing, and look
-- at the camera of player 1, which is where the game puts them. Here they are put again in every frame, for camera 2: by
-- the thing, as small as the case, on the side where there is room, and never out of the half.
local PARAMS, PIECES, MODE_PANEL, LINES = 0x200, 0x208, 0x210, 0x218       -- AcCommandMenuGuiBehavior: _ParamHolder, _GuiObjectList, _ModeSwitchPanelGui, _ItemCommandMenuGui
local FLAGS, OWN_CAMERA, POINT = 0x1D1, 0x400, 0.01     -- via.gui.View: how it is drawn, with a camera only for interfaces; metres of a point
local LEFT, RIGHT, LOW = 972, 1908, 776         -- as far as they can go: the half, and what is written under the case
local stand = {}
function stand.ready(t)
    local v, p = t.g:call("get_View"), node(t.b, PARAMS)
    if not v or v:call("get_ViewType") ~= 1 then error("it is not in the world", 0) end
    local bg, at, panel = p and node(p, 0x10), p and node(p, 0x18), node(t.b, MODE_PANEL)
    local function sizes(m)                     -- how wide it is, and how high without its lines
        local o = bg:call("getData(chainsaw.gui.commandmenu.CommandMenuMode)", m)
        return o and { o:read_float(0x14) + o:read_float(0x1C), o:read_float(0x18) }
    end
    local d = bg and sizes(1)
    t.root = panel and node(panel, 0x10)
    if not d or not at or not t.root or not node(t.b, PIECES) or not node(t.b, LINES) then error("it is not complete", 0) end      -- the game takes all of it for granted
    local flags = v:read_dword(FLAGS)
    if flags & OWN_CAMERA ~= 0 then v:write_dword(FLAGS, flags & ~OWN_CAMERA) end
    t.t = hold(t.body:call("get_Transform"))
    t.size = t.t:call("get_LocalScale").x
    t.off = { at:read_float(0x40), at:read_float(0x44) }        -- from the middle of the cell at the corner of the thing
    t.wide, t.high, t.line = d[1], d[2], bg:read_float(0x14)
    say(string.format("options: %.4f of its size, %.4f %.4f from the thing, %.0f wide, %.0f high and %.0f more for each, flags %x", t.size, t.off[1], t.off[2], t.wide, t.high, t.line, flags & 0xFFFFFF))
    if not (t.size > 0.03 and t.size < 0.3) then t.size = 0.082 end                     -- as big as it is seen in the case of player 1
    if not (t.wide > 60 and t.wide < 1200) then t.wide = 360 end
    if not (t.line > 5 and t.line < 200) then t.line = 44 end
    if not (t.high >= 0 and t.high < 600) then t.high = 60 end
    t.sizes = { { t.wide, t.high } }
    for m in pairs(LISTS) do                    -- the lists are wider
        local s = sizes(m) or t.sizes[1]
        t.sizes[m] = s[1] > 60 and s[1] < 2400 and s[2] >= 0 and s[2] < 900 and s or { 700, 90 }
    end
    say(string.format("its lists: recipes %.0f wide and %.0f high, parts %.0f and %.0f", t.sizes[2][1], t.sizes[2][2], t.sizes[3][1], t.sizes[3][2]))
    if not (abs(t.off[1]) < 0.4 and abs(t.off[2]) < 0.4) then t.off = { 0.03, 0.02 } end
    t.stand = stand.step
    t.body:call("set_DrawSelf(System.Boolean)", false)
end
function stand.place(t, tr, e, left)            -- where that would be on the screen, and what one of its points measures there
    local x, y, k = C.model.beside(tr, t.turned, t.size, e.r, left and e.c or e.c + e.w - 1, left and -t.off[1] or t.off[1], t.off[2])
    return x, y, k * t.size * POINT
end
function stand.use(t, m, lines, e)              -- what it shows from now on, how many lines, and by which thing
    t.wide, t.high = t.sizes[m][1], t.sizes[m][2]
    t.spot, t.lines, t.side = e, lines, stand.side(t, e)
    return t.side
end
function stand.side(t, e)                       -- 0: to its right, 1: to its left, if only there it fits
    local x, _, u = stand.place(t, nil, e, false)
    if x + t.wide * u <= RIGHT then return 0 end
    x, _, u = stand.place(t, nil, e, true)
    return x - t.wide * u >= LEFT and 1 or 0
end
function stand.step(t, wanted)                  -- they are seen from the moment in which they are full until they have gone away
    local on = wanted and C.model.ready() and t.spot ~= nil and (t.menu and C.n - t.came >= 2 or not t.menu and C.n - (t.left or -99) < 20) or false
    if t.body:call("get_DrawSelf") ~= on then t.body:call("set_DrawSelf(System.Boolean)", on) end
    if not wanted or not t.spot or not C.model.ready() then return end
    local x, y, u = stand.place(t, t.t, t.spot, t.side == 1)
    local dx = t.side == 1 and max(0, LEFT - (x - t.wide * u)) or -max(0, x + t.wide * u - RIGHT)
    local dy = -max(0, y + (t.high + t.line * t.lines) * u - LOW)
    dx, dy = dx / u, dy / u
    local p = t.root:call("get_Position")
    if not (abs(p.x - dx) < 0.5 and abs(p.y - dy) < 0.5) then t.root:call("set_Position", Vector3f.new(dx, dy, 0)) end
    if t.menu then pane.masks(t, x - 960, u) elseif C.n - (t.left or -99) >= 20 then pane.mask.back(t) end
    t.steps = (t.steps or 0) + (t.menu and 1 or 0)
    if t.steps == 30 or t.steps == 600 then
        local q, s = t.t:call("get_Rotation"), t.t:call("get_LocalScale")
        say(string.format("options: at %.0f %.0f of the screen, moved %.0f %.0f, a point is %.3f; in the world at %s, turned %.3f %.3f %.3f %.3f, scale %.4f, state %s, seen %s", x, y, dx, dy, u, vec(t.t:call("get_Position")), q.x, q.y, q.z, q.w, s.x,
            tostring(t.root:call("get_PlayState")), tostring(t.body:call("get_DrawSelf"))))
    end
end
pane.stand = stand
local function look(t)                          -- its panel, once the game has set it up
    twin.panels(t, function(go)
        if t.b then return end
        local g, b, all = comp(go, "via.gui.GUI"), nil, go:call("get_Components")
        for _, x in ipairs(all and all:get_elements() or {}) do if x:get_type_definition():is_a("chainsaw.GuiBehaviorBase") then b = x end end
        if not g or not b or b:read_byte(SETUP) == 0 or not node(b, CONTROL) then return end
        t.b, t.g, t.woke, t.body = hold(b), hold(g), C.n, hold(g:call("get_GameObject"))
        pane.own[addr(b)] = t.k
        if t.k == 22 then stand.ready(t) end
        if t.k == 48 then t.deaf, t.tall = true, 1 end          -- what darkens the screen behind it covers the whole half only with its own size
        say(string.format("%s: %s, ready %s, segment %d, phase %d, after %d frames", NAMES[t.k], b:get_type_definition():get_full_name(), tostring(g:call("get_Ready")), b:read_dword(SEGMENT), b:read_dword(PHASE), C.n - t.at))
    end)
end
local function walk(o, deep, left, f)           -- everything under an element of the game; left[1]: how many it may still look at
    local c = o:call("get_Child")
    while c and left[1] > 0 do
        left[1] = left[1] - 1
        local d = c:get_type_definition()
        if d:is_a("via.gui.Control") then if deep > 0 then walk(c, deep - 1, left, f) end elseif f(c, d) then return end
        c = c:call("get_Next")
    end
end
local function deep(o, depth, left, sx, sy, f)  -- the same, telling how much each one is enlarged, by itself and by what it hangs from
    local c = o:call("get_Child")
    while c and left[1] > 0 do
        left[1] = left[1] - 1
        local d = c:get_type_definition()
        if d:is_a("via.gui.TransformObject") then
            local s = c:call("get_Scale")
            local kx, ky = sx * s.x, sy * s.y
            if not d:is_a("via.gui.Control") then f(c, d, kx, ky, sx, sy)
            elseif depth > 0 then deep(c, depth - 1, left, kx, ky, f) end
        end
        c = c:call("get_Next")
    end
end
local function size_of(o) local s = o:call("get_Size") if s then return s:get_field("w"), s:get_field("h") end end      -- a text has none

-- What tells where these are: the pictures in them. For the D-pad also the background of each of its eight places, which does
-- not change with what they have, and what darkens the screen behind it, which has to cover the half wherever it is moved to.
function pane.marks(t, panels, places)
    t.marks = {}
    for _, p in ipairs(panels) do
        local n = 0
        walk(p, 4, { 60 }, function(c, d)
            if n < 6 and d:is_a("via.gui.Texture") then n = n + 1 t.marks[#t.marks + 1] = hold(c) end
        end)
    end
    if not places then return end
    t.cells, t.cloth = {}, {}
    for _, s in ipairs(places) do
        local p, best, area = s:get_field("_BgPanel") or s:get_field("_RootPanel"), nil, 0
        if p then walk(p, 4, { 40 }, function(c)
            local w, h = size_of(c)
            if w and w > 60 and w < 170 and h > 50 and h < 130 and w * h > area then best, area = c, w * h end
        end) end
        if best then t.cells[#t.cells + 1] = hold(best) end
    end
    local v, left, s, rest = t.g:call("get_View"), { 1500 }, {}, {}
    if v then deep(v, 12, left, 1, 1, function(c, d, sx, sy, px, py)
        local w, h = size_of(c)
        if not w then return end
        local wide, high = abs(w * sx), abs(h * sy)
        local what = string.format("%s of %.0f x %.0f", d:get_full_name(), wide, high)
        if wide > 900 and high > 900 then s[#s + 1] = what t.cloth[#t.cloth + 1] = { o = hold(c), sx = sx, sy = sy, px = px, py = py }
        elseif wide * high > 1e5 and #rest < 8 then rest[#rest + 1] = what end
    end) end
    say(string.format("%s: %d of its places found; %d pieces looked at, behind it: %s", NAMES[t.k], #t.cells, 1500 - left[1], #s > 0 and table.concat(s, ", ") or "nothing; the big ones: " .. table.concat(rest, ", ")))
end
-- What darkens the screen behind it has a light side and a dark one, and was made for the place it has on the whole screen:
-- once this is in the middle of the half, it is brought to the edges it does not reach.
local EDGE = 24
local function cover(t)
    local k = t.tall or TALL
    for _, x in ipairs(t.cloth) do
        local p, c, w, h = x.o:call("get_GlobalPosition"), x.o:call("get_ControlPoint") or 0, size_of(x.o)
        local cx, cy, kx, ky = (c & 3) / 2, (c >> 2) / 2, 2 * k * x.sx, k * x.sy          -- from its size to the one it has on the screen
        local l, u = p.x - w * kx * cx, p.y - h * ky * cy
        local r, d = l + w * kx, u + h * ky
        if kx > 0 and ky > 0 and l > -1e4 and r < 1e4 and u > -1e4 and d < 1e4 and (l > 0 or r < 1920 or u > 0 or d < 1080) then
            local l2, r2, u2, d2 = min(l, -EDGE), max(r, 1920 + EDGE), min(u, -EDGE), max(d, 1080 + EDGE)
            pane.size = pane.size or ValueType.new(sdk.find_type_definition("via.Size"))
            pane.size:set_field("w", (r2 - l2) / kx + 0.0) pane.size:set_field("h", (d2 - u2) / ky + 0.0)
            local q = x.o:call("get_Position")
            x.o:call("set_Size(via.Size)", pane.size)
            x.o:call("set_Position", Vector3f.new(q.x + (l2 + (r2 - l2) * cx - p.x) / (2 * k * x.px), q.y + (u2 + (d2 - u2) * cy - p.y) / (k * x.py), q.z))
            t.covers = (t.covers or 0) + 1
            if t.covers <= 4 then say(string.format("%s: what is behind it went from %.0f to %.0f and from %.0f to %.0f, brought to the edges", NAMES[t.k], l, r, u, d)) end
        end
    end
end
-- If it was not found, the edges it leaves are drawn, as they were seen on the screen: lighter to the left.
function pane.curtain()
    local t = pane.list[99]
    if not t or not t.cloth or #t.cloth > 0 or not t.placed or (t.phase or 9) > 2 or t.tall then return end
    draw.filled_rect(1792, 0, 128, 1080, 0xEC0E0E0E)
    for i = 0, 15 do
        local c = math.floor(255 * min(0.94, 0.25 + i * i * 0.075)) << 24 | 0x0E0E0E
        draw.filled_rect(960 + i * 52, 0, 52, 48, c) draw.filled_rect(960 + i * 52, 1032, 52, 48, c)
    end
end
-- What cuts the lines of a list at its edges, and what shows for how long a button has been held, are masks, one inside the
-- other: that of the whole panel, that of the list, that of each bar. The game draws each one where it is, and what is only
-- under one of them is right. But a mask that is inside another looks the outer one up as if this half were the whole
-- screen, at twice its distance from the left edge of the half: past half of where the outer one ended, the lines were cut.
-- So while a list is shown the outer ones are put away, and that of the list too if there is nothing in it to scroll; if
-- there is, it is made to reach twice the half, for its bars. The options are only under that of the panel, which is where
-- it has to be: nothing of theirs is ever touched, and what a list has put away is back before they are seen again.
local mask = { MOST = 48, UP = 0xD0, TO_PARENT = 4, FROM = -16, TO = 1936, told = {} }          -- via.gui.TransformObject: from what is in it to the whole interface; MaskMode.ApplyToParent
pane.mask = mask
function mask.find(t)
    local path, left, was, o = {}, { 1500 }, t.masks or {}, t.list and t.scroll
    local own = o and addr(o)
    for _ = 1, 16 do                            -- the list, and all that it hangs from
        if not o then break end
        path[addr(o)], o = true, o:call("get_Parent")
    end
    t.masks = {}
    local function under(o, deep, cuts)         -- cuts: a mask cuts what comes after it in the same place, so what is found here, before the list, cuts it
        local c = o:call("get_Child")
        while c and left[1] > 0 do
            left[1] = left[1] - 1
            if c:get_type_definition():is_a("via.gui.Control") then
                local on = path[addr(c)]
                if deep > 0 then under(c, deep - 1, on or cuts and c:call("get_MaskMode") == mask.TO_PARENT) end
                if on then cuts = false end
            elseif (c:call("get_MaskType") or 0) >= 2 and #t.masks < mask.MOST then
                local a = addr(c)
                local m = was[a] or { o = hold(c), up = hold(o) }
                m.cuts, m.own = cuts and true or false, addr(o) == own
                t.masks[a], t.masks[#t.masks + 1] = m, m
            end
            c = c:call("get_Next")
        end
    end
    local v = t.g:call("get_View")
    under(v, 12, path[addr(v)])
    for _, m in ipairs(was) do if not t.masks[addr(m.o)] then mask.show(m) end end
    t.looked = 1500 - left[1]
end
function mask.show(m) if m.hidden then m.hidden = nil m.o:call("set_Visible(System.Boolean)", true) end end
function mask.hide(m)                           -- it says if it was seen
    m.hidden = m.hidden or 0
    if not m.o:call("get_Visible") then return false end
    m.hidden = m.hidden + 1
    m.o:call("set_Visible(System.Boolean)", false)
    return true
end
function mask.back(t) for _, m in ipairs(t.masks or {}) do mask.show(m) end end
function mask.ends(m, x, u)                     -- from where to where it goes in the half, and what one of its own points measures; nothing if it does not start at its place
    local w, h = size_of(m.o)
    if not w or (m.o:call("get_ControlPoint") or 0) & 3 ~= 0 then return end
    local s = m.up:read_float(mask.UP)
    if not (s > 0.01 and s < 100) then s = 1 end
    local a = x + m.o:call("get_GlobalPosition").x * u
    return a, a + w * s * u, s * u, h
end
function mask.widen(m, x, u)                    -- it says if it was not so already
    local a, b, k, h = mask.ends(m, x, u)
    if not a or abs(a - mask.FROM) < 0.5 and abs(b - mask.TO) < 0.5 then return false end
    local p = m.o:call("get_Position")
    pane.size = pane.size or ValueType.new(sdk.find_type_definition("via.Size"))
    pane.size:set_field("w", (mask.TO - mask.FROM) / k + 0.0) pane.size:set_field("h", h + 0.0)
    m.o:call("set_Size(via.Size)", pane.size)
    m.o:call("set_Position", Vector3f.new(p.x + (mask.FROM - a) / k, p.y, p.z))
    m.wide = (m.wide or 0) + 1
    return true
end
function mask.tell(t, k, x, u)
    mask.told[k] = (mask.told[k] or 0) + 1
    say(string.format("%s: list %d with %d of %s lines, %d pieces looked at, %d masks; it starts at %.0f of the half", NAMES[t.k], k, #t.menu, tostring(t.lines), t.looked, #t.masks, x))
    local n = 0
    for _, m in ipairs(t.masks) do
        local a, b, _, h = mask.ends(m, x, u)
        if m.cuts or (h or 0) > 80 or n < 1 then
            n = n + 1
            say(string.format("%s: %s in %s, kind %s, %.0f high, from %.0f to %.0f%s%s%s%s", NAMES[t.k], tostring(m.o:call("get_Name")), tostring(m.up:call("get_Name")), tostring(m.o:call("get_MaskType")), h or 0, a or -1, b or -1,
                m.cuts and (m.own and ", of the list" or ", around the list") or "", m.hidden and ", put away " .. m.hidden .. " times" or "", m.wide and ", made wider " .. m.wide .. " times" or "", m.late and ", late " .. m.late .. " times" or ""))
        end
    end
end
function pane.masks(t, x, u)                    -- x: how far from the left edge of the half the panel starts; u: what one of its points measures
    local age, k = C.n - t.came, t.list or 1
    local tell = age == 45 and (mask.told[k] or 0) < 2
    if not t.list then
        mask.back(t)
        if tell then mask.find(t) mask.tell(t, 1, x, u) end
        return
    end
    if t.masked ~= t.came or age == 12 then t.masked = t.came mask.find(t) end          -- the lines are made as they are needed
    local fits = #t.menu <= t.lines
    for _, m in ipairs(t.masks) do
        if m.cuts and (fits or not m.own) then mask.hide(m) else mask.show(m) end
        if m.cuts and m.own and not fits then mask.widen(m, x, u) end
    end
    if tell then mask.tell(t, k, x, u) end
end
function mask.last()                            -- just before it is drawn: the game may have brought them back in between
    local t = pane.list[22]
    if not t or not t.menu or not t.list or not t.masks or t.masked ~= t.came or C.n - (t.asked or -10) > 1 then return end
    for _, m in ipairs(t.masks) do if m.hidden and mask.hide(m) then m.late = (m.late or 0) + 1 end end
end
-- What is not in the middle of the whole screen would be out of the half: the places are looked for and brought there.
local SLIP = 146                                -- of 1920: the middle of its pictures is this far to the right of the middle of the D-pad, as seen on the screen
local function cross(t, k)                      -- the middle of the D-pad: two places on each side, and four in the column of the middle
    local x = {}
    for i, o in ipairs(t.cells) do
        local at, p = ring.middle(o), o:call("get_GlobalPosition")
        x[i] = p.x + (at - p.x) * 2 * k
    end
    table.sort(x)
    local fine = #x == 8 and abs(x[4] - x[5]) < 8 and abs((x[1] + x[8]) / 2 - x[4]) < 12 and x[8] - x[1] > 300 and x[8] - x[1] < 1400
    return fine and x[4] or nil, x
end
local function middle(t)
    local k, x0, x1, y0, y1 = t.tall or TALL, 1e9, -1e9, 1e9, -1e9
    for _, o in ipairs(t.marks) do
        local x, y, w, h = ring.middle(o)
        if x == x and y == y and abs(x) < 1e5 and abs(y) < 1e5 then
            local p = o:call("get_GlobalPosition")
            x, y = p.x + (x - p.x) * 2 * k, p.y + (y - p.y) * k      -- its size does not know about the correction
            x0, x1, y0, y1 = min(x0, x - w * k), max(x1, x + w * k), min(y0, y - h * k / 2), max(y1, y + h * k / 2)
        end
    end
    if x1 < x0 then return end
    local at, wide = (x0 + x1) / 2, x1 - x0
    t.told = (t.told or 0) + 1
    if t.told <= 6 then say(string.format("%s: from %.0f to %.0f of 1920, from %.0f to %.0f of 1080, size kept %.2f", NAMES[t.k], x0, x1, y0, y1, k)) end
    if t.cells then
        local x, all = cross(t, k)
        if t.told <= 6 then
            for i, v in ipairs(all) do all[i] = string.format("%.0f", v) end
            say(string.format("%s: its middle is at %s; its places at %s", NAMES[t.k], x and string.format("%.0f", x) or "(by its pictures) " .. math.floor(at - SLIP), table.concat(all, " ")))
        end
        at = x or at - SLIP
    end
    if wide > 1880 and not t.tall then t.tall = TALL * 1860 / wide return end
    local far = 960 - at
    t.placed = abs(far) < 20
    if t.placed and t.cloth then cover(t) end
    if t.placed or abs(far) > 2000 then return end
    local c = node(t.b, CONTROL)
    local p = c:call("get_Position")
    c:call("set_Position", Vector3f.new(p.x + far / (2 * k), p.y, p.z))
end
local function running(t)                       -- one whose controller has been stopped stays in its first frame, out of sight
    if t.body:call("get_Update") ~= false then t.slept = nil return end
    t.slept = (t.slept or 0) + 1
    if t.slept ~= 1 then return end
    say(string.format("%s: it is stopped (its controller runs: %s) and is started again", NAMES[t.k], tostring(t.go:call("get_UpdateSelf"))))
    t.c:write_byte(twin.STOPS, 0)
    t.go:call("set_UpdateSelf(System.Boolean)", true)
end
local function late(k, t, n)                    -- it is not on the screen yet: what is drawn here takes its place, and this one does not come any more
    t.late, pane.lates[k] = true, (pane.lates[k] or 0) + 1
    local c = node(t.b, CONTROL)
    say(string.format("%s: not on the screen %d frames after it was opened: phase %d, state %s at frame %s, it runs: %s, its controller: %s", NAMES[k], n, t.phase, tostring(c and c:call("get_PlayState")), tostring(c and c:call("get_PlayFrame")),
        tostring(t.body:call("get_Update")), tostring(t.go:call("get_Update"))))
    if not t.stand then t.body:call("set_DrawSelf(System.Boolean)", false) end
    if pane.lates[k] >= 3 then pane.fails[k] = 3 end
end
local function attend(k, t)
    if t.go:call("get_Valid") ~= true then pane.list[k] = nil return end
    if not t.b then
        if C.n - t.at < 4 then return end
        look(t)
        if not t.b and C.n - t.at > 240 then error("it does not wake up", 0) end
        return
    end
    local want = C.n - (t.asked or -10) <= 1
    if t.phase == 6 and not want and C.n % 10 ~= 0 and t.b:read_dword(PHASE) == 6 then return end      -- waiting for the case to be opened
    twin.with(NAMES[k], t.c.call, t.c, "updateProcess()")
    local out = C.out2 or 2
    if t.g:call("get_RenderOutputID") ~= out then t.g:call("set_RenderOutputID", out) end
    if t.deaf then t.b:write_dword(LEVEL, DEAF) end
    local phase = t.b:read_dword(PHASE)
    if phase ~= t.phase then
        t.phase = phase
        if phase == 6 then t.counted = nil end
        if (t.opens or 0) <= 3 then say(string.format("%s: phase %d, %d frames after it was opened, ready %s, drawn %s", NAMES[k], phase, C.n - (t.since or C.n), tostring(t.g:call("get_Ready")), tostring(t.g:call("get_GameObject"):call("get_DrawSelf")))) end
    end
    if t.stand then t.stand(t, want and phase < 5 and not t.late) end
    if phase < 5 then
        if not t.stand then hud.fit(t.g, t.tall or TALL) end
        if want then
            if not t.idle and not t.late then t.shown = (t.shown or 0) + 1 end
            if t.shown == 120 then good(k) end
            local n = C.n - t.since
            if t.late then return end
            if n >= 3 then running(t) end
            if phase == 2 then t.came_up, pane.lates[k] = true, nil end
            if n >= SOON and not t.came_up or (t.slept or 0) > 9 then return late(k, t, n) end
            if t.marks then
                if n > 1 and (n < 30 and n % 4 == 2 or n % 60 == 0) then middle(t) end
                local seen = t.placed == true or n > 14                 -- not before it is in its place
                if t.body:call("get_DrawSelf") ~= seen then t.body:call("set_DrawSelf(System.Boolean)", seen) end
            end
        elseif C.n - (t.asked_out or -60) > 3 then t.asked_out = C.n t.b:call("close(System.Boolean)", false) end       -- if it was still opening, the first time only ends that
    elseif phase == 6 and (t.shown or 0) > 10 then good(k) end
end
function pane.step()                            -- every frame
    if note.list and C.n - (pane.listed or 0) > 90 then note.list = nil save() end
    if twin.state ~= "on" then
        for k in pairs(pane.list) do drop(k) end
        if pane.note and not C.bag.on then noted() end
        return
    end
    noted()
    for _, k in ipairs(pane.KINDS) do
        local t = pane.list[k]
        if t then
            local ok, e = pcall(attend, k, t)
            if not ok then fail(k, e) end
        elseif (C.bag.on or early()) and usable(k) and C.n - (pane.made or 0) >= 3 and (known(k) or pane.note and pane.note.set[k] and C.n - pane.note.at >= (pane.fine and 0 or 45)) then
            pane.made = C.n
            local ok, e = pcall(function() return twin.game:call("ContainsKey(chainsaw.GuiType)", k) == true and twin.make(k) or nil end)
            if ok and e then pane.list[k] = e else pane.fails[k] = 2 fail(k, ok and "the game has none" or e) end
        end
    end
end
-- Asked for in every frame in which it is wanted; it closes by itself afterwards. `before` gets it ready to be opened and
-- `after` tells it what to show, whenever the sign is another one.
function pane.show(k, sign, before, after)
    local t = pane.list[k]
    if not t or not t.b or not usable(k) or not C.model.ready() then return false end
    if not known(k) and (not pane.note or pane.note.early or not pane.note.set[k]) then noted(k) end         -- the note goes first
    local was = feel and feel.hush
    if feel then feel.hush = true end           -- what the game does with it must not shake controller 1
    local ok, e = pcall(function()
        t.asked = C.n
        if t.b:read_dword(PHASE) >= 5 then
            before(t.b, t)
            if t.go:call("get_UpdateSelf") == false then t.go:call("set_UpdateSelf(System.Boolean)", true) say(NAMES[k] .. ": its controller was stopped") end
            t.late, t.slept, t.placed, t.came_up = nil, nil, nil, nil
            local n = count(k)
            t.b:call("open()")
            t.counted = count(k) > n
            if t.counted and not pane.told_count then pane.told_count = true say(NAMES[k] .. ": the game counts it as one of player 1") end
            t.sign, t.since, t.opens, t.phase = nil, C.n, (t.opens or 0) + 1, nil
        end
        if t.sign ~= sign then
            local first = t.sign == nil
            t.sign = sign
            after(t.b, first, t)
        end
    end)
    if feel then feel.hush = was end
    if not ok then fail(k, e) end
    return ok
end
function pane.up(k)                             -- it is on the screen, or will be in a moment: nothing has to be drawn here
    local t = pane.list[k]
    return t ~= nil and t.b ~= nil and not t.late and C.n - (t.asked or -10) <= 2 and (t.phase == 2 or C.n - (t.since or 0) < SOON + 3)
end
function pane.report()
    local out = {}
    for _, k in ipairs(pane.KINDS) do
        local t, s = pane.list[k], tostring(k)
        out[#out + 1] = string.format("%s %s, opened %d times", NAMES[k], pane.skip == s and "left out this time" or (note.strikes[s] or 0) >= 2 and "left out" or (pane.fails[k] or 0) >= 3 and "failed" or not t and "not made" or not t.b and "waiting" or t.phase == 2 and "on" or "off", t and t.opens or 0)
    end
    out[#out + 1] = "left out of the count of the game " .. pane.kept_out .. " times"
    for m, n in pairs(LISTS) do out[#out + 1] = string.format("list of %s %s", n, not pane.can(m) and "left out" or pane.proven[m] and "on" or pane.times[m] and "seen" or "not used") end
    return table.concat(out, "; ")
end
end)()

---------------------------------------------------------------- the case of player 2, on its half
-- The case of the game is a model placed in front of the camera of player 1, with lights of its own. The one of player 2
-- is made of the same models: when player 1 opens the case, the pieces, the lights, the places for the things and the
-- camera are written down. With that another one is built for the half of player 2 alone, small and close to its camera
-- so that it does not go through walls. The things in it are the models the game makes for the case.
;(function()
local model = { FILE = "re4coop_models.json", TRY = "re4coop_models_try.json", VERSION = 3, BUILD = 34, told = 0, state = "off" }
C.model = model
local faces = { mine = {}, fails = 0 }          -- the interfaces of the game that stand in the case: plates, numbers and cursor
model.faces = faces
local OPEN, REST = 7, 40                        -- AttacheCaseSetupController.Phase: SetupCompleted; frames for it to settle
local LIGHTS, ITEM = 0x38, 0x18                 -- AttacheCaseManager._LightControllerList; Item.ID
local OWN, SETTINGS, POSTURES = 0xB8, 0xE0, 0x50        -- AcItemModelController._ModelControlObject; the settings of its two helpers
local WIDE, HIGH, AWAY, MIDDLE = 620, 400, 0.35, 432       -- how big the tray is on the screen, how far from the camera, and how low: as in the one of player 1
local function say(s) model.told = model.told + 1 if model.told <= 200 then log.info("models of the case: " .. s) end end
local CREATE = sdk.find_type_definition("via.GameObject"):get_method("create(System.String, via.Folder)")
---- vectors and turns, as plain tables
local function v3(v) return { v.x, v.y, v.z } end
local function v4(q) return { q.x, q.y, q.z, q.w } end
local function mul(a, b) return { a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2], a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1],
    a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4], a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3] } end
local function back(q) return { -q[1], -q[2], -q[3], q[4] } end
local function turn(q, v)
    local x, y, z, w = q[1], q[2], q[3], q[4]
    local tx, ty, tz = 2 * (y * v[3] - z * v[2]), 2 * (z * v[1] - x * v[3]), 2 * (x * v[2] - y * v[1])
    return { v[1] + w * tx + y * tz - z * ty, v[2] + w * ty + z * tx - x * tz, v[3] + w * tz + x * ty - y * tx }
end
local function add(a, b, k) k = k or 1 return { a[1] + b[1] * k, a[2] + b[2] * k, a[3] + b[3] * k } end
local function size(a) return sqrt(a[1] * a[1] + a[2] * a[2] + a[3] * a[3]) end
local function between(a, b)                    -- the turn that takes one direction to another
    local la, lb = size(a), size(b)
    local x, y, z = (a[2] * b[3] - a[3] * b[2]) / (la * lb), (a[3] * b[1] - a[1] * b[3]) / (la * lb), (a[1] * b[2] - a[2] * b[1]) / (la * lb)
    local w = 1 + (a[1] * b[1] + a[2] * b[2] + a[3] * b[3]) / (la * lb)
    local l = sqrt(x * x + y * y + z * z + w * w)
    return { x / l, y / l, z / l, w / l }
end
local function vec3(v) return Vector3f.new(v[1], v[2], v[3]) end
local function quat(q) return Quaternion.new(q[4], q[1], q[2], q[3]) end
local function show(v) local s = {} for i, x in ipairs(v) do s[i] = string.format("%.3f", x) end return table.concat(s, " ") end
local function fine(n) return n == n and abs(n) < 1e30 end
local TURNS = { [0] = { 0, 0, 0, 1 }, [1] = { 0, -0.70710678, 0, 0.70710678 } }         -- ItemDirection
---- kept in a file, so that it does not have to be looked at again in each session
local data = json.load_file(model.FILE)
if data and data.version == 2 and data.case then            -- all of it but how the lid is: that comes the next time player 1 opens the case
    local all = { data.case.pieces }
    for _, l in pairs(data.items or {}) do all[#all + 1] = l end
    for _, l in ipairs(all) do for _, p in ipairs(l) do p.lid, p.n, p.moved, p.joints = #p.joints > 100, #p.joints, {}, nil end end
    data.version = model.VERSION
end
if not data or data.version ~= model.VERSION then data = { version = model.VERSION, items = {} } end
data.items = data.items or {}
-- Some of it comes with the mod, from a console that had seen it: the case as it is when the game starts, and what one carries
-- by then. So the one of player 2 is there from the first time. What player 1 shows when it opens its own goes before that.
local given = __case and json.load_string(__case)
__case = nil
if not given or given.version ~= model.VERSION then given = { items = {} } end
for id, l in pairs(given.items) do data.items[id] = data.items[id] or l end
if given.case and (not data.case or data.given) then data.case, data.given = given.case, true end
model.data = data
do
    local t = json.load_file(model.TRY)
    if t and t.build == model.BUILD then
        local own = t.trying == "interfaces"                            -- those can be left out on their own
        model.strikes = (t.strikes or 0) + (t.trying and not own and 1 or 0)        -- one is forgiven after a session without it
        faces.strikes = (t.faces or 0) + (own and 1 or 0)
        if t.trying then json.dump_file(model.TRY, { build = model.BUILD, strikes = model.strikes, faces = faces.strikes }) end
        if own or faces.strikes >= 2 then
            faces.off = true
            log.info("@The original plates, numbers and cursor of the case are left out" .. (faces.strikes < 2 and " this time" or "") .. ": the game closed while they were being used. The drawn ones are used.")
        end
        model.fine = not t.trying and model.strikes == 0 and faces.strikes == 0         -- all of it worked the last time: no need to wait
        if t.trying and not own or model.strikes >= 2 then
            model.off = true
            log.info("@The original case for player 2 is left out" .. (model.strikes < 2 and " this time" or "") .. ": the game closed while it was being used. The drawn one is used.")
            say("closed while: " .. tostring(t.trying))
        end
    end
    if data.case then say((data.given and "known from the start: " or "known from before: ") .. #data.case.pieces .. " pieces") end
end
local function risky(what)                      -- true once it is safe to go on: the note is out of the console's memory
    if model.risk then return C.n >= model.risk end
    json.dump_file(model.TRY, { build = model.BUILD, trying = what, strikes = model.strikes, faces = faces.strikes })
    model.risk = C.n + ((model.proven or model.fine) and 0 or 45)       -- once it has worked there is no need to wait each time
    return C.n >= model.risk
end
local function safe()
    if not model.risk then return end
    model.risk, faces.note = nil, nil
    json.dump_file(model.TRY, { build = model.BUILD, strikes = model.strikes, faces = faces.strikes })
end
local function save() json.dump_file(model.FILE, data) end
---- writing down a piece
local NEVER = { RenderOutputID = true, DrawDefault = true, Enabled = true, Mesh = true, Material = true, SharedSkeleton = true, StaticMesh = true }
local function path(r) return r and tostring(r:call("get_ResourcePath")) or nil end
local function values(o)
    local out = {}
    for _, a in ipairs(C.settings(o:get_type_definition())) do
        local name = a[4]
        if not NEVER[name] then
            local ok, v = pcall(function() return a[1]:call(o) end)
            if ok and v ~= nil then
                if a[3] == "resource" then v = { r = path(v), h = v:get_type_definition():get_full_name() }
                elseif a[3] == "vec" then
                    local t = {}
                    for _, k in ipairs({ "x", "y", "z", "w" }) do local good, n = pcall(function() return v[k] end) if good and type(n) == "number" and fine(n) then t[#t + 1] = n end end
                    v = #t >= 2 and t or nil
                elseif a[3] == "color" or type(v) == "number" and not fine(v) or type(v) ~= "number" and type(v) ~= "boolean" then v = nil end
                out[name] = v
            end
        end
    end
    return out
end
-- The joints of a model can follow the ones with the same names in the object it hangs from. The case of the game opens like
-- that: what its joints say of themselves is how they are when it is closed.
local function ruler(j, up, shared)             -- the joint that decides where this one is
    for _ = 1, 8 do
        local c = j:call("get_ConstraintJoint")
        if not c then break end
        j, shared = c, false
    end
    return shared and up and up:call("getJointByName(System.String)", j:call("get_Name")) or j
end
local function alike(a, b) return abs(a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4]) > 0.99999 end
local function joints(t, m)                     -- how many it has, and those that are not as the model has them
    local all, up = t:call("get_Joints"), t:call("get_Parent")
    local list, out, led = all and all:get_elements() or {}, {}, 0
    local shared = m:call("get_SharedSkeleton") == true
    for i, j in ipairs(list) do
        if i > 400 then break end
        local c = ruler(j, up, shared)
        local follows = addr(c) ~= addr(j)
        if follows then led = led + 1 end
        local w = { p = v3(c:call("get_LocalPosition")), q = v4(c:call("get_LocalRotation")), s = v3(c:call("get_LocalScale")),
            p0 = v3(j:call("get_BaseLocalPosition")), q0 = v4(j:call("get_BaseLocalRotation")), s0 = v3(j:call("get_BaseLocalScale")) }
        if i > 1 and (size(add(w.p, w.p0, -1)) > 0.0002 or not alike(w.q, w.q0) or size(add(w.s, w.s0, -1)) > 0.001) then
            w.i, w.n = i, tostring(j:call("get_Name"))
            local b = j:call("get_Parent")
            local seen = b and mul(back(v4(b:call("get_Rotation"))), v4(j:call("get_Rotation")))
            if #out < 12 then say(string.format("joint %d, %s, under %s, %s: at %s turned %s; closed %s turned %s%s", i, w.n, b and tostring(b:call("get_Name")) or "nothing", follows and "follows another" or "on its own", show(w.p), show(w.q), show(w.p0), show(w.q0),
                seen and not alike(seen, w.q) and "; it is seen turned " .. show(seen) or "")) end
            if follows and seen then w.q = seen end
            out[#out + 1] = w
        end
    end
    if #list > 100 then say(string.format("%d joints, %d follow others%s, %d are not as in the model", #list, led, shared and ", shared" or "", #out)) end
    return #list, out
end
local function scale(t)                         -- with those of its parents
    local s = { 1, 1, 1 }
    while t do local k = t:call("get_LocalScale") s = { s[1] * k.x, s[2] * k.y, s[3] * k.z } t = t:call("get_Parent") end
    return s
end
local held = {}
local function mesh_of(m, go)
    local h, w = m:call("getMesh"), m:call("get_Material")
    if not h then return end
    held["via.render.MeshResource" .. path(h)] = h:add_ref()       -- already loaded
    if w then held["via.render.MeshMaterialResource" .. path(w)] = w:add_ref() end
    local p = { kind = "mesh", name = tostring(go:call("get_Name")), mesh = path(h), mat = path(w), set = values(m), parts = {} }
    p.n, p.moved = joints(go:call("get_Transform"), m)
    for i = 0, min(tonumber(m:call("getPartsEnableCount")) or 0, 512) - 1 do p.parts[i + 1] = m:call("getPartsEnable(System.UInt64)", i) == true end
    p.mats = {}                                 -- the sizes of the case are all in one model: those not in use are turned off
    for i = 0, min(tonumber(m:call("getMaterialsEnableCount")) or 0, 128) - 1 do p.mats[i + 1] = m:call("getMaterialsEnable(System.UInt64)", i) == true end
    return p
end
local function off(l)                           -- which ones are turned off
    local out, a = {}, nil
    for i = 1, #l + 1 do
        if l[i] == false then a = a or i - 1 elseif a then out[#out + 1] = a == i - 2 and tostring(a) or a .. "-" .. i - 2 a = nil end
    end
    return #out == 0 and "none" or table.concat(out, ",")
end
local function each(t, f, left, deep)           -- an object and everything that hangs from it, unless it says false
    left, deep = left or { n = 400 }, deep or 0
    if not t or left.n <= 0 or deep > 12 then return end
    left.n = left.n - 1
    if f(t:call("get_GameObject"), t) == false then return end
    local c = t:call("get_Child")
    while c and left.n > 0 do each(c, f, left, deep + 1) c = c:call("get_Next") end
end
local function shown(go) return go:call("get_Draw") ~= false and go:call("get_DrawSelf") ~= false end
---- the model of a thing: its pieces as they are around the middle of the cells it takes
local function setting(o, at)                   -- the one for the case, from the list a helper has
    local l = o and node(o, at)
    for i = 0, l and min(l:read_dword(0x1C), 12) - 1 or -1 do
        local s = node(l, 0x20 + i * 8)
        if s and s:read_dword(0x10) == 0 then return s end
    end
end
local function float(o, at) return { o:read_float(at), o:read_float(at + 4), o:read_float(at + 8) } end
local function thing(id, c, live)
    local own = c:call("get_GameObject"):call("get_Transform")
    local ctl = node(c, OWN)
    local base = ctl and ctl:call("get_Transform") or own
    local out, from = {}, addr(base)
    local ph = c:call("get_PostureController")
    local post = ph and addr(ph:call("get_GameObject"))         -- the turn is not on the model but on the object that holds it
    each(own, function(go, t)
        local m = comp(go, "via.render.Mesh")
        if not m or #out >= 12 then return end
        local p = mesh_of(m, go)
        if not p then return end
        local pos, rot, s = { 0, 0, 0 }, { 0, 0, 0, 1 }, { 1, 1, 1 }
        local a, first = t, true
        while a and addr(a) ~= from do
            local lp, lq, ls = v3(a:call("get_LocalPosition")), v4(a:call("get_LocalRotation")), v3(a:call("get_LocalScale"))
            if first then                       -- the game puts these in place when the case is opened
                local mc = setting(c:call("get_MeshController"), SETTINGS)
                local was = show(lp) .. " | " .. show(lq) .. " | " .. show(ls)
                if mc then ls, lp = float(mc, 0x20), float(mc, 0x30) end
                model.compared = (model.compared or 0) + 1
                if model.compared <= 14 then say(string.format("item %d, %s%s: it is at %s; for the case %s | %s | %s", id, p.name, live and " in the case" or "", was, show(lp), show(lq), show(ls))) end
                first = false
            elseif addr(a:call("get_GameObject")) == post then
                local pc, was = setting(ph, POSTURES), show(lq)
                if pc then lq = { pc:read_float(0x20), pc:read_float(0x24), pc:read_float(0x28), pc:read_float(0x2C) } end
                if model.compared <= 14 then say(string.format("item %d is held turned %s; for the case %s", id, was, show(lq))) end
            end
            pos = add(lp, turn(lq, { pos[1] * ls[1], pos[2] * ls[2], pos[3] * ls[3] }))
            rot = mul(lq, rot)
            s = { s[1] * ls[1], s[2] * ls[2], s[3] * ls[3] }
            a = a:call("get_Parent")
        end
        p.p, p.q, p.s = pos, rot, s
        out[#out + 1] = p
    end, { n = 40 })
    if #out == 0 then return end
    data.items[tostring(id)] = out
    model.learned = (model.learned or 0) + 1
    if model.learned <= 30 then say(string.format("item %d: %d pieces, %s, %d parts, %d joints", id, #out, tostring(out[1].mesh), #out[1].parts, out[1].n)) end
    return out
end
local function guid(item)
    local g = ValueType.new(sdk.find_type_definition("System.Guid"))
    g:write_qword(0, item:read_qword(ITEM)) g:write_qword(8, item:read_qword(ITEM + 8))
    return g
end
local function held_by(who)                     -- what somebody carries, and in which case
    local h = who and who:call("get_HeadUpdater")
    local case = h and h:call("get_InventoryController")
    local body = case and node(case, C.BODY)
    local out = {}
    for _, slot in ipairs(body and C.slots(body) or {}) do local i = node(slot, 0x10) if i and slot:read_dword(0x30) == 0 then out[#out + 1] = i end end
    return out, case, body
end
local function exposure(i, go)
    local ok, v = pcall(function() return (go and comp(go, "via.render.ToneMapping") or cam.tone[i]):call("get_SnappedRealEV") end)
    return ok and type(v) == "number" and fine(v) and v or nil
end
---- looking at the case of player 1
local look = {}
local function cell(b, r, c)
    local i = ValueType.new(sdk.find_type_definition("chainsaw.CsSlotIndex"))
    i:write_dword(0, r) i:write_dword(4, c)
    return v3(b:call("getJointCenterPos(chainsaw.InventorySlotType, chainsaw.CsSlotIndex)", 0, i))
end
local function relative(t)                      -- a place as the camera has it
    return turn(back(look.q), add(v3(t:call("get_Position")), look.p, -1)), mul(back(look.q), v4(t:call("get_Rotation")))
end
local function light_of(o, go, t, name)
    if o:call("get_Enabled") == false or not shown(go) then return end
    local p, q = relative(t)
    look.case.lights[#look.case.lights + 1] = { kind = "light", type = name, name = tostring(go:call("get_Name")), p = p, q = q, set = values(o) }
end
local function collect(t, meshes)               -- the pieces from here down, once each
    each(t, function(go, x)
        local a = addr(go)
        if look.seen[a] then return end
        look.seen[a] = true
        local all = go:call("get_Components")
        for _, o in ipairs(all and all:get_elements() or {}) do
            local n = o:get_type_definition():get_full_name()
            if n == "chainsaw.AcItemModelController" then return false end      -- a thing of player 1
            if n == "via.render.Mesh" and meshes and o:call("get_DrawDefault") ~= false and shown(go) then look.found[#look.found + 1] = { o, go, x }
            elseif n:find("^via%.render%.%a*Light$") then light_of(o, go, x, n) end
        end
    end)
end
local PIECES = { 1, 2, 10, 4 }                  -- AcBehaviorType: the case, its grid, the charm, the lights; not the background, the cursor or the effects
local function watch(k)                         -- one step for each frame; true when it is over
    local m = look.m
    if k == 1 then
        local c = sdk.get_primary_camera()
        local t = c:call("get_GameObject"):call("get_Transform")
        look.p, look.q = v3(t:call("get_Position")), v4(t:call("get_Rotation"))
        look.case = { fov = c:call("get_FOV"), aspect = c:call("get_AspectRatio"), ev = exposure(1, c:call("get_GameObject")), pieces = {}, lights = {} }
        look.seen, look.found = {}, {}
        say(string.format("camera at %s, turned %s, field %.2f, shape %.3f, exposure %s", show(look.p), show(look.q), look.case.fov, look.case.aspect, tostring(look.case.ev)))
    elseif k == 2 then
        local b = m:call("findBehavior(chainsaw.AcBehaviorType)", 1)
        local _, _, body = held_by(C.p1)
        local rows, cols = body:call("get_CurrRowSize"), body:call("get_CurrColumnSize")
        local a, r, d = cell(b, 0, 0), cell(b, 0, cols - 1), cell(b, rows - 1, 0)
        local iq = back(look.q)
        local n = look.case
        n.rows, n.cols = rows, cols
        n.o = turn(iq, add(a, look.p, -1))
        local x, y = turn(iq, add(r, a, -1)), turn(iq, add(d, a, -1))
        n.x, n.y = { x[1] / (cols - 1), x[2] / (cols - 1), x[3] / (cols - 1) }, { y[1] / (rows - 1), y[2] / (rows - 1), y[3] / (rows - 1) }
        local mid = cell(b, rows // 2, cols // 2)
        local guess = add(add(n.o, n.x, cols // 2), n.y, rows // 2)
        n.skin = b:call("get_CurrTargetSkinItemId")
        say(string.format("%d x %d cells, the first at %s, to the right %s, down %s; the middle one is off by %.5f", cols, rows, show(n.o), show(n.x), show(n.y), size(add(turn(iq, add(mid, look.p, -1)), guess, -1))))
        if not (size(n.x) > 0.0001 and size(n.y) > 0.0001) then error("the cells are all in the same place", 0) end
    elseif k == 3 then                          -- how the case is turned: the things in it have its orientation
        local turned = mul(back(look.q), v4(m:call("findBehavior(chainsaw.AcBehaviorType)", 1):call("getRotation")))
        say("the case is turned " .. show(turned))
        for _, item in ipairs(held_by(C.p1)) do
            local c = m:call("getItemModelController(System.Guid)", guid(item))
            if c then
                local t = c:call("get_GameObject"):call("get_Transform")
                local p, q = relative(t)
                local up = t:call("get_Parent")
                local n = look.case
                local mid = add(add(n.o, n.x, n.cols / 2), n.y, n.rows / 2)
                if not n.q and size(add(p, mid, -1)) < size(n.x) * n.cols then           -- one that is really in it
                    look.case.q, look.case.k = q, scale(t)[1]
                    local ctl = node(c, OWN)
                    ctl = ctl and ctl:call("get_Transform")
                    if ctl then say(string.format("what holds the model: at %s, turned %s, scale %s", show(v3(ctl:call("get_LocalPosition"))), show(v4(ctl:call("get_LocalRotation"))), show(v3(ctl:call("get_LocalScale"))))) end
                end
                say(string.format("a thing of player 1, item %s, is at %s, turned %s, scale %s, under %s", tostring(item:call("get_ItemId")), show(p), show(q), show(scale(t)), up and tostring(up:call("get_GameObject"):call("get_Name")) or "nothing"))
                look.shown = (look.shown or 0) + 1
                if look.shown >= 3 then break end
            end
        end
        if not look.case.q then look.case.q, look.case.k = turned, 1 say("nothing of player 1 is in place, the turn of the case is used") end
    elseif k <= 3 + #PIECES then
        local n = PIECES[k - 3]
        local b = m:call("findBehavior(chainsaw.AcBehaviorType)", n)
        local before, lit = #look.found, #look.case.lights
        if b then collect(b:call("get_GameObject"):call("get_Transform"), n ~= 4) end
        say(string.format("%s: %d models, %d lights", b and b:get_type_definition():get_full_name() or "piece " .. n .. " is missing", #look.found - before, #look.case.lights - lit))
    elseif k == 4 + #PIECES then
        local l = node(m, LIGHTS)
        for i = 0, l and min(l:call("get_Count") or 0, 12) - 1 or -1 do
            local b = l:call("get_Item", i)
            if b then collect(b:call("get_GameObject"):call("get_Transform"), false) end
        end
        for i, x in ipairs(look.case.lights) do
            if i <= 12 then say(string.format("light %s, %s, at %s: intensity %s, range %s, color %s", x.name, x.type, show(x.p), tostring(x.set.Intensity), tostring(x.set.ReferenceEffectiveRange), x.set.Color and show(x.set.Color) or "-")) end
        end
    elseif k == 5 + #PIECES then
        local ok, e = pcall(faces.look, m, look.case)       -- without them there are the drawn ones
        if not ok then look.case.faces = nil say("interfaces: " .. tostring(e)) end
    elseif k <= 5 + #PIECES + #look.found then
        local f = look.found[k - 5 - #PIECES]
        if #look.case.pieces >= 60 then return end
        local p = mesh_of(f[1], f[2])
        if not p then return end
        p.p, p.q = relative(f[3])
        p.s, p.lid = scale(f[3]), p.n > 100
        look.case.pieces[#look.case.pieces + 1] = p
        if #look.case.pieces <= 40 then say(string.format("%s: %s, material %s, at %s, scale %s, %d parts, off %s, %d materials, off %s, %d joints", p.name, tostring(p.mesh), tostring(p.mat), show(p.p), show(p.s), #p.parts, off(p.parts), #p.mats, off(p.mats), p.n)) end
    else
        local i = k - 5 - #PIECES - #look.found
        local items = held_by(C.p1)
        local item = items[i]
        if item then
            local id = item:call("get_ItemId")
            if look.ids[id] then return end
            look.ids[id] = true
            local c = m:call("getItemModelController(System.Guid)", guid(item))
            if c then thing(id, c, true) end
            return
        end
        if #look.case.pieces == 0 then error("it has no models", 0) end
        data.case, data.given = look.case, nil
        save()
        model.drop("a new look at it")
        say(string.format("done: %d pieces, %d lights, %d things", #data.case.pieces, #data.case.lights, model.learned or 0))
        log.info("the case of player 1 was copied: the one of player 2 now has the original models.")
        return true
    end
end
function model.watch()
    local m = single("chainsaw.AttacheCaseManager")
    local setup = m and m:call("get_AcSetupController")
    local ph = setup and C.p1 and setup:call("get_CurrPhase")
    if ph ~= OPEN then
        if look.k and not look.done then safe() end
        look = {}
        return
    end
    if look.done then return end
    look.since = look.since or C.n
    if C.n - look.since < REST or not risky("look") then return end
    look.m, look.k, look.ids = m, (look.k or 0) + 1, look.ids or {}
    local ok, e = pcall(watch, look.k)
    if not ok then say("step " .. look.k .. ": " .. tostring(e)) end
    if not ok or e == true or look.k > 300 then look.done = true safe() end
end
function model.busy() return not model.off and not look.done end
local function destroy(x)
    x.gone = true
    pcall(function() if x.go:call("get_Valid") == true then sdk.find_type_definition("via.GameObject"):get_method("destroy"):call(nil, x.go) end end)
end
---- the models of what player 2 carries: the game makes them when it is asked to
model.lost = {}                                 -- known, but their files do not come: "ask" the game for it, or "asked" already
local function fresh(id)                        -- it was one of those: its pieces are made again, with what the game has loaded
    if model.lost[id] ~= "ask" then return end
    model.lost[id] = "asked"
    for k, t in pairs(model.rig and model.rig.things or {}) do
        if t.id == id then for _, x in ipairs(t.list) do destroy(x) end model.rig.things[k] = nil end
    end
end
function model.learn()
    if C.n % 8 ~= 0 or not data.case then return end
    local m = single("chainsaw.AttacheCaseManager")
    if not m then return end
    local w = model.wait
    if w then
        local c = m:call("getItemModelController(System.Guid)", w.g)
        if c and c:call("get_IsSetupCompleted") == true then
            if not thing(w.id, c) then model.none[w.id] = true say("item " .. w.id .. " has an empty model") end
            model.wait, model.dirty, model.learned = nil, true, (model.learned or 0) + 1
            fresh(w.id)
            safe()
        elseif C.n - w.at > 600 then
            say("item " .. w.id .. " got no model")
            model.none[w.id], model.wait = true, nil
            fresh(w.id)
            safe()
        end
        return
    end
    model.none = model.none or {}
    local items, case = held_by(C.p2)
    for _, item in ipairs(items) do
        local id = item:call("get_ItemId")
        if (not data.items[tostring(id)] or model.lost[id] == "ask") and not model.none[id] then
            local g = guid(item)
            local c = m:call("getItemModelController(System.Guid)", g)
            if not c then
                if not risky("item " .. id) then return end
                m:call("instantiateItemModel(System.Guid, chainsaw.CsInventoryController)", g, case)
                model.asked = (model.asked or 0) + 1
            end
            model.wait, model.known = { g = g, id = id, at = C.n }, nil
            return
        end
    end
    if model.dirty then model.dirty = nil save() end            -- nothing else is missing
    model.known = C.n
end
---- building
local function resource(p, type, holder)
    if not p or p == "" then return end
    local key = type .. p
    if held[key] == nil then
        local r = sdk.create_resource(type, p)
        local h = r and r:create_holder(holder)
        held[key] = h and h:add_ref() or false
        if not h then say("could not be loaded: " .. p) end
    end
    return held[key] or nil
end
local function put(o, set, skip)                -- the plain settings that were written down
    local bad
    for _, a in ipairs(C.settings(o:get_type_definition())) do
        local v = set[a[4]]
        if v ~= nil and not (skip and skip[a[4]]) then
            local ok, e = pcall(function()
                if a[3] == "resource" then v = type(v) == "table" and resource(v.r, (v.h:gsub("Holder$", "")), v.h) if not v then return end
                elseif a[3] == "vec" then v = #v == 2 and Vector2f.new(v[1], v[2]) or #v == 3 and vec3(v) or Vector4f.new(v[1], v[2], v[3], v[4])
                elseif type(v) == "number" and v % 1 == 0 then v = math.tointeger(v) end
                a[2]:call(o, v)
            end)
            if not ok then bad = bad or a[4] .. ": " .. tostring(e) end
        end
    end
    if bad and not model.bad then model.bad = true say("a setting was not taken: " .. bad) end
end
local function place(t, p, q, s)
    t:call("set_LocalPosition", vec3(p)) t:call("set_LocalRotation", quat(q))
    if s then t:call("set_LocalScale", vec3(s)) end
end
local function object(name, parent)
    local go = CREATE:call(nil, name, cam.go:call("get_Folder")):add_ref()
    if parent then go:call("get_Transform"):call("set_Parent", parent) end
    return go
end
local MESH = "via.render.Mesh"
local function piece(p, parent)                 -- a model
    local go = object("re4coop_" .. p.name, parent)
    local t = go:call("get_Transform")
    local m = go:call("createComponent(System.Type)", sdk.typeof(MESH)):add_ref()
    m:call("set_RenderOutputID", 2)
    local h, w = resource(p.mesh, "via.render.MeshResource", "via.render.MeshResourceHolder"), resource(p.mat, "via.render.MeshMaterialResource", "via.render.MeshMaterialResourceHolder")
    if h then m:call("setMesh", h) end
    if w then m:call("set_Material", w) end
    put(m, p.set)
    m:call("set_RenderOutputID", 2)
    m:call("set_DrawShadowCast", false)
    place(t, p.p, p.q, p.s)
    return { go = go, t = t, m = m, p = p, at = C.n }
end
-- The engine looks only once at whether the files of a model are there: when it is given them. Those that the game is not
-- using take some frames to come, and a model that was given them before that stays empty for good. So it is made again
-- until they are there; if they do not come, the game is asked for that model, and it brings them.
local EVERY, LONG = 4, 240                      -- frames from one try to the next, at first; and those after which it is not worth waiting
local function there(x) return x.m:call("get_MeshReady") == true and (not x.p.mat or x.told or x.m:call("get_MaterialReady") == true) end
local function again(x, parent, id)             -- true if it is a new one, to be put in its place
    if x.set or x.gone or C.n - x.at < EVERY * (1 + (x.tries or 0) // 8) or there(x) then return false end
    local tries, since = (x.tries or 0) + 1, x.since or x.at
    if C.n - since > LONG and not x.told then
        x.told, model.missed = true, (model.missed or 0) + 1
        say(string.format("the files of %s do not come: %s", x.p.name, tostring(x.p.mesh)))
        if id and not model.lost[id] then model.lost[id] = "ask" end
    end
    local told = x.told
    destroy(x)
    for k, v in pairs(piece(x.p, parent)) do x[k] = v end
    x.gone, x.tries, x.since, x.told = nil, tries, since, told
    return true
end
local function pending(r)                       -- is there a thing whose files are still on their way?
    for _, t in pairs(r.things) do for _, x in ipairs(t.list) do if not x.set and not x.told then return true end end end
end
local SHRINK = { Radius = true, ReferenceEffectiveRange = true, AttenuationStartDistance = true, Length = true, Width = true, Height = true }
local function lamp(p, parent, s)               -- a light, for a case that is this many times smaller
    local go = object("re4coop_" .. p.name, parent)
    local o = go:call("createComponent(System.Type)", sdk.typeof(p.type)):add_ref()
    o:call("set_RenderOutputID", 2)
    local set = {}
    for k, v in pairs(p.set) do set[k] = type(v) == "number" and SHRINK[k] and v * s or v end
    local ev = exposure(2)
    local bright = data.case.ev and ev and abs(ev - data.case.ev) < 12 and 2 ^ (ev - data.case.ev) or 1
    if type(set.Intensity) == "number" then set.Intensity = set.Intensity * bright * (p.type:find("Directional") and 1 or s * s) end
    if set.ShadowEnable then set.ShadowEnable = false end
    set.RayTracingShadowEnable, set.VolumetricScatteringIntensity = nil, 0.0
    put(o, set)
    o:call("set_RenderOutputID", 2)
    place(go:call("get_Transform"), p.p, p.q)
    return { go = go }
end
local WIDTH, HINGE = math.rad(110), { 0, 0.025, -0.168 }     -- how far the game opens it, and where it turns if its joint does not say
local function lid(x, list)                     -- nobody has seen it open yet: the joint that is not one of the known ones
    local best
    for i, j in ipairs(list) do
        local n = tostring(j:call("get_Name"))
        if i > 1 and n ~= "_00" and not (n:find("^I?Slot") or n:find("^Root") or n:find("^Charm")) then
            if not model.lids then say(string.format("joint %d, %s, at %s, could be the lid", i, n, show(v3(j:call("get_BaseLocalPosition"))))) end
            if not best or n == "_01" then best = j end
        end
    end
    model.lids = true
    if not best then return end
    local w = { n = tostring(best:call("get_Name")), p0 = v3(best:call("get_BaseLocalPosition")), q0 = v4(best:call("get_BaseLocalRotation")), s0 = v3(best:call("get_BaseLocalScale")) }
    local by = { -math.sin(WIDTH / 2), 0, 0, math.cos(WIDTH / 2) }
    local h = size(w.p0) > 0.05 and w.p0 or HINGE
    w.p, w.q, w.s = add(h, turn(by, add(w.p0, h, -1))), mul(by, w.q0), w.s0
    x.joints = { { j = best, to = w } }
end
local function settle(x)                        -- once its model is loaded: which parts it shows and how its joints are
    if x.set or x.gone then return true end
    if not there(x) then return false end
    if x.since then model.slow, model.slowest = (model.slow or 0) + 1, max(model.slowest or 0, C.n - x.since) end
    local p = x.p
    local n = tonumber(x.m:call("getPartsEnableCount")) or 0
    for i, on in ipairs(p.parts) do if i <= n then x.m:call("setPartsEnable(System.UInt64, System.Boolean)", i - 1, on) end end
    local k = tonumber(x.m:call("getMaterialsEnableCount")) or 0
    for i, on in ipairs(p.mats) do if i <= k and not on then x.m:call("setMaterialsEnable(System.UInt64, System.Boolean)", i - 1, false) end end
    x.set, x.joints = true, {}
    if p.lid or #p.moved > 0 then
        local all = x.t:call("get_Joints")
        local list = all and all:get_elements() or {}
        for _, w in ipairs(p.moved) do
            local j = list[w.i]
            if not j or tostring(j:call("get_Name")) ~= w.n then j = x.t:call("getJointByName(System.String)", w.n) end
            if j then x.joints[#x.joints + 1] = { j = j, to = w }
            elseif not model.odd then model.odd = true say(string.format("%s has %d joints, it had %d; %s is missing", p.name, #list, p.n, w.n)) end
        end
        if p.lid and #x.joints == 0 then lid(x, list) end
    end
    return true
end
local function pose(x, open)                    -- the joints, from how the model has them (0) to how they were (1); every frame if something puts them back
    if #(x.joints or {}) == 0 then return end
    if x.open == open and not x.always then
        if not x.sure and C.n - x.pose_at >= 2 then
            x.sure = true
            for _, a in ipairs(x.joints) do if not alike(v4(a.j:call("get_LocalRotation")), a.q) then x.always = true end end
            if x.always and not model.puts_back then model.puts_back = true say(x.p.name .. ": its joints go back by themselves") end
        end
        if C.n % 20 ~= 0 and not x.always then return end
    end
    if x.open ~= open then x.open, x.pose_at = open, C.n end
    for _, a in ipairs(x.joints) do
        local w = a.to
        local near = w.q0[1] * w.q[1] + w.q0[2] * w.q[2] + w.q0[3] * w.q[3] + w.q0[4] * w.q[4] < 0 and -1 or 1
        local q = {}
        for i = 1, 4 do q[i] = w.q0[i] * near * (1 - open) + w.q[i] * open end
        local l = sqrt(q[1] * q[1] + q[2] * q[2] + q[3] * q[3] + q[4] * q[4])
        a.q = { q[1] / l, q[2] / l, q[3] / l, q[4] / l }
        a.j:call("set_LocalPosition", vec3(add(w.p0, add(w.p, w.p0, -1), open)))
        a.j:call("set_LocalRotation", quat(a.q))
        a.j:call("set_LocalScale", vec3(add(w.s0, add(w.s, w.s0, -1), open)))
    end
end
local function sharp(on)                         -- so close to the camera everything is out of focus: nothing of this half is blurred meanwhile
    if on == (model.clear ~= nil) then return end
    if on then
        model.clear = {}
        for _, o in ipairs(cam.blur or {}) do
            pcall(function() if o:call("get_Enabled") == true then o:call("set_Enabled", false) model.clear[#model.clear + 1] = o end end)
        end
        if not model.focused then model.focused = true say("effects that blur turned off: " .. #model.clear) end
        return
    end
    local l = model.clear
    model.clear = nil
    for _, o in ipairs(l) do pcall(function() if o:call("get_Valid") ~= false then o:call("set_Enabled", true) end end) end
end
function model.drop(why)
    sharp(false)
    local r = model.rig
    if not r then return end
    model.rig, model.state = nil, "off"
    for _, l in ipairs({ r.pieces, r.lights }) do for _, x in ipairs(l) do destroy(x) end end
    for _, t in pairs(r.things) do for _, x in ipairs(t.list) do destroy(x) end end
    faces.drop(r)
    destroy(r.root)
    model.drops = (model.drops or 0) + 1
    if model.drops <= 10 then say("put away: " .. why) end
    safe()
end
---- where it goes
local function lens() return 480 / math.tan(math.rad(cam.fov) / 2) end          -- the field of view is horizontal, and the half is 960 wide
local function fit(rows, cols, far)             -- far: how far from the camera, if it is there already
    local n = data.case
    local g = add(add(n.o, n.x, (cols - 1) / 2), n.y, (rows - 1) / 2)            -- the middle of the tray
    local s0 = size(n.x) * cols
    local tilt = abs(n.y[2]) / max(1e-6, size(n.y))                             -- how much of its depth is seen as height
    far = far or min(AWAY, (C.back or 2) * 0.4)
    local f = lens()
    local px = min(WIDE, HIGH / max(0.2, tilt) * (size(n.x) * cols) / (size(n.y) * rows))
    local s = px * far / f / s0
    local to = { 0, (540 - MIDDLE) / f * far, -far }
    return { s = s, g = g, to = to, q = between(g, to), rows = rows, cols = cols, f = f }
end
local function inside(v)                        -- from the camera of player 1 to that of player 2
    local w = model.fit
    return add(w.to, turn(w.q, add(v, w.g, -1)), w.s)
end
function model.spot(r, c)                       -- where a point of the tray is on the screen: rows and columns, from the corner of the first cell
    local n = data.case
    local v = inside(add(add(n.o, n.x, c - 0.5), n.y, r - 0.5))
    local k = model.fit.f / -v[3]
    return 1440 + v[1] * k, 540 - v[2] * k
end
-- What stands by a thing and looks at the camera. t: its place, or nil only to know where it would be; turned: its front or
-- its back, as the game has it; more: its size; dx, dy: how far from the middle of the cell the game puts it.
function model.beside(t, turned, more, r, c, dx, dy)
    local n, w = data.case, model.fit
    local v = add(inside(add(add(n.o, n.x, c), n.y, r)), { dx, dy, 0 }, w.s)
    local k = w.f / -v[3]
    if t then
        local p, q = v3(cam.tr:call("get_Position")), v4(cam.tr:call("get_Rotation"))
        t:call("set_Position", vec3(add(p, turn(q, v))))
        t:call("set_Rotation", quat(turned and mul(q, turned) or q))
        t:call("set_LocalScale", Vector3f.new(more * w.s, more * w.s, more * w.s))
    end
    return 1440 + v[1] * k, 540 - v[2] * k, k * w.s
end
function model.turned(t)                        -- how the game has just turned it, for the camera of player 1: its hand shakes, but it can only be one of two
    local g = single("chainsaw.CameraSystem"):call("get_MainCamera()")
    local q = mul(back(v4(g:call("get_Transform"):call("get_Rotation"))), v4(t:call("get_Rotation")))
    return abs(q[2]) > abs(q[4]) and { 0, 1, 0, 0 } or { 0, 0, 0, 1 }, q
end
local function stand(e, r, c, w, h, turned, up) -- a thing on its cells
    local n = data.case
    local mid = add(add(n.o, n.x, c + (w - 1) / 2), n.y, r + (h - 1) / 2)
    if up then                                  -- lifted towards the camera
        local k = size(n.x) * 1.2 / size(mid)
        mid = add(mid, mid, -k)
    end
    return mid, mul(n.q, TURNS[turned and 1 or 0])
end
local function close(s)                         -- the thing that is being examined: in front of everything, as its player turns it
    local n, w, e = data.case, model.fit, s.e
    local wide = e.kind >= 5 and e.kind <= 8 or e.w >= e.h      -- guns and knives are looked at lying down
    local cw, ch = max(e.w, e.h), min(e.w, e.h)
    if not wide then cw, ch = ch, cw end
    local on = e.turned
    if (e.w >= e.h) ~= wide then on = not on end
    local far = 0.7 * -w.to[3]
    local k = min(560 / (size(n.x) * cw), 330 / (size(n.y) * ch)) * far / (w.s * w.f) * s.near
    local at = add(turn(back(w.q), { -w.to[1] / w.s, ((540 - MIDDLE) / w.f * far - w.to[2]) / w.s, (-far - w.to[3]) / w.s }), w.g)
    local by = mul({ sin(s.pitch / 2), 0, 0, cos(s.pitch / 2) }, { 0, sin(s.yaw / 2), 0, cos(s.yaw / 2) })
    local q = mul(back(w.q), mul(by, mul(between(n.y, { 0, -1, 0 }), mul(n.q, TURNS[on and 1 or 0]))))
    local mid, from = stand(e, e.r, e.c, e.w, e.h, e.turned)
    local t = max(0, min(1, (C.n - s.at) / 12))                 -- it comes from its cells
    t = t * t * (3 - 2 * t)
    local sign, r = from[1] * q[1] + from[2] * q[2] + from[3] * q[3] + from[4] * q[4] < 0 and -1 or 1, {}
    for i = 1, 4 do r[i] = from[i] * sign * (1 - t) + q[i] * t end
    local l = sqrt(r[1] * r[1] + r[2] * r[2] + r[3] * r[3] + r[4] * r[4])
    return add(mid, add(at, mid, -1), t), { r[1] / l, r[2] / l, r[3] / l, r[4] / l }, 1 + (k - 1) * t
end
local function lay(t, mid, q, more)
    local k = (data.case.k or 1) * (more or 1)
    local key = string.format("%.5f %.5f %.5f %.4f %.4f %.4f %.4f", mid[1], mid[2], mid[3], q[1], q[2], q[3], k)
    if t.key == key then return end
    t.key = key
    for _, x in ipairs(t.list) do place(x.t, add(mid, turn(q, x.p.p), k), mul(q, x.p.q), { x.p.s[1] * k, x.p.s[2] * k, x.p.s[3] * k }) end
end
---- the interfaces of the game that stand in the case: the plates under the things, their numbers and the cursor
-- Each one is an interface with a component of the game that fills it in. The same are made for player 2, on the output
-- of its camera and as small as the rest; they are told what is in its case and where, the way the game does it.
;(function()
local KINDS = { [6] = "plates", [7] = "numbers", [8] = "cursor" }       -- AcBehaviorType
local GUI, ASSET = "via.gui.GUI", "via.gui.GUIResource"
local PHASE, LERP, TURN = 0x58, 0x68, 0x28      -- of the components: CurrPhase, _LerpTime; CsInventoryItem.CurrDirection
local FLAGS, OWN_CAMERA = 0x1D1, 0x400          -- of via.gui.View: how it is drawn; with a camera only for interfaces
local NEW, OLD, MOVED, FROM = 0, 1, 2, 3        -- CursorGuiType
local HIDE = 1                                  -- AcSlotInfoGui.CoverPanelState
local BASE = "(chainsaw.AttacheCaseControlBehaviorBase)"
for _, m in ipairs({ "register", "unregister" }) do             -- the game keeps one of each kind, and it has to be the one of player 1
    sdk.hook(sdk.find_type_definition("chainsaw.AttacheCaseManager"):get_method(m .. BASE), function(args)
        local a = sdk.to_int64(args[3])
        local x = faces.mine[a]
        if not faces.making and (not x or x.till and C.n > x.till) then return end
        if m == "unregister" then faces.mine[a] = nil end
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, nil)
end
local function index(r, c)
    local i = ValueType.new(sdk.find_type_definition("chainsaw.CsSlotIndex"))
    i:write_dword(0, r) i:write_dword(4, c)
    return i
end
function faces.look(m, n)                       -- those of player 1, and where the cells are for them
    local b = m:call("findBehavior(chainsaw.AcBehaviorType)", 1)
    local h, root = b:get_field("_JointHolder"), b:call("getRootAcJoint(chainsaw.InventorySlotType)", 0)
    local from = root and v3(root:call("get_LocalPos")) or { 0, 0, 0 }
    local function at(r, c) return add(from, v3(h:call("getJointLocalPos(chainsaw.InventorySlotType, chainsaw.CsSlotIndex)", 0, index(r, c)))) end
    local o, x, y = at(0, 0), at(0, n.cols - 1), at(n.rows - 1, 0)
    local grid = { o = o, x = add({ 0, 0, 0 }, add(x, o, -1), 1 / (n.cols - 1)), y = add({ 0, 0, 0 }, add(y, o, -1), 1 / (n.rows - 1)) }
    say(string.format("for the interfaces the first cell is at %s, to the right %s, down %s", show(grid.o), show(grid.x), show(grid.y)))
    if size(grid.x) < 0.0001 or size(grid.y) < 0.0001 then error("the cells are all in the same place", 0) end
    local list = {}
    for _, kind in ipairs({ 6, 7, 8 }) do
        local f = m:call("findBehavior(chainsaw.AcBehaviorType)", kind)
        local go = f and f:call("get_GameObject")
        local g = go and comp(go, GUI)
        local a = g and g:call("get_Asset")
        if not a then error(KINDS[kind] .. ": not there", 0) end
        held[ASSET .. path(a)] = a:add_ref()
        local t, v = go:call("get_Transform"), g:call("get_View")
        local p, q = relative(t)
        local e = { kind = kind, type = f:get_type_definition():get_full_name(), name = tostring(go:call("get_Name")), asset = path(a), p = p, q = q, s = scale(t), set = values(g),
            lerp = kind ~= 8 and f:read_float(LERP) or nil, flags = v and v:read_dword(FLAGS) & 0xFFFFFF or 0 }
        if e.lerp and not (fine(e.lerp) and e.lerp >= 0 and e.lerp < 5) then e.lerp = nil end
        list[#list + 1] = e
        say(string.format("%s: %s, %s, at %s turned %s, scale %s, type %s, flags %x, camera %s, segment %s, steps %s, soft %s %s, corrected to %s", KINDS[kind], e.name, e.asset, show(p), show(q), show(e.s), v and tostring(v:call("get_ViewType")) or "-", e.flags,
            tostring(e.set.GUICameraTargetID), tostring(e.set.Segment), tostring(e.lerp), tostring(e.set.SoftParticleDistType), tostring(e.set.SoftParticleDist), e.set.CoordCorrectionTargetPos and show(e.set.CoordCorrectionTargetPos) or "-"))
    end
    n.grid, n.faces = grid, list
end
---- building them
local function face(p, parent, s)
    local go = object("re4coop_" .. p.name, parent)
    local x = { go = go, t = go:call("get_Transform"), p = p, step = 0, at = C.n }
    x.g = go:call("createComponent(System.Type)", sdk.typeof(GUI)):add_ref()
    x.g:call("set_RenderOutputID", 2)
    place(x.t, p.p, p.q, p.s)
    local a = resource(p.asset, ASSET, ASSET .. "Holder")
    if not a then error("without " .. tostring(p.asset), 0) end
    local set = {}
    for k, v in pairs(p.set) do set[k] = v end
    if type(set.SoftParticleDist) == "number" then set.SoftParticleDist = set.SoftParticleDist * s end
    put(x.g, set, { Asset = true, GUISound = true, RenderTarget = true, VirtualMouseIndex = true })
    x.g:call("set_Asset", a)
    x.g:call("set_RenderOutputID", 2)
    return x
end
local function awake(x)                         -- true once its component is working
    if x.step == 0 then
        if x.g:call("get_Ready") ~= true then return false end
        local v = x.g:call("get_View")
        local flags = v and v:read_dword(FLAGS) or 0
        if flags & OWN_CAMERA ~= 0 then v:write_dword(FLAGS, flags & ~OWN_CAMERA) end      -- there is none for this half
        faces.making = true                     -- it introduces itself to the game now or in the next frame
        local ok, b = pcall(function() return x.go:call("createComponent(System.Type)", sdk.typeof(x.p.type)):add_ref() end)
        faces.making = nil
        if not ok then error(KINDS[x.p.kind] .. ": " .. tostring(b), 0) end
        x.b, x.a, x.step, x.at = b, addr(b), 1, C.n
        faces.mine[x.a] = {}
    elseif x.step == 1 and C.n - x.at >= 4 then
        if not x.b:get_field("_GuiController") then
            if C.n - x.at > 90 then error(KINDS[x.p.kind] .. ": it does not wake up", 0) end
            return false
        end
        if x.p.lerp then x.b:write_float(LERP, x.p.lerp) end
        x.b:call("setup(chainsaw.AttacheCaseControlBehaviorSetupParamBase)", nil)
        if x.p.kind == 7 then x.b:call("setVisible(System.Boolean)", true) end
        x.step = 2
    elseif x.step == 2 and x.b:read_dword(PHASE) ~= 1 then
        x.b:call("setup(chainsaw.AttacheCaseControlBehaviorSetupParamBase)", nil)
    end
    return x.step == 2
end
---- what they are told
local function holder(r, c, w, h)               -- the middle of some cells
    if not faces.holder then
        local j = sdk.create_instance("chainsaw.AcJoint"):add_ref()
        faces.holder = sdk.create_instance("chainsaw.AcTargetJointHolder"):add_ref()
        faces.holder:call(".ctor(chainsaw.AcJoint, chainsaw.AcJoint, via.vec3)", j, j, vec3({ 0, 0, 0 }))
    end
    local g = data.case.grid
    local p = add(add(g.o, g.x, c + (w - 1) / 2), g.y, r + (h - 1) / 2)
    for i = 1, 3 do faces.holder:write_float(0x1C + i * 4, p[i]) end      -- _Center
    return faces.holder
end
local function turned(s, on, f)                 -- the game asks the thing how it is turned: while it is moved, it is as in the hand
    local was, now = s:read_dword(TURN), on and 1 or 0
    if was ~= now then s:write_dword(TURN, now) end
    local ok, e = pcall(f)
    if was ~= now then s:write_dword(TURN, was) end
    if not ok then error(e, 0) end
end
local function param(bag, e, g, moving)
    local d = faces.param
    if not d then
        d = sdk.create_instance("chainsaw.AcSlotInfoGui.DrawParam"):add_ref()
        d:call(".ctor()")
        faces.param = d
    end
    local held = e.held
    if e.kind == 3 then held = bag.body:call("isEquippedParts(System.Guid)", g) == true end
    d:set_field("InventoryItem", e.s)
    d:set_field("Target", faces.holder)
    d:write_byte(0x18, held and 1 or 0)
    d:write_dword(0x1C, bag.case:call("getRegisteredEquipType(System.Guid)", g) or -1)
    d:write_dword(0x20, bag.case:call("getRegisteredShortcutDirection(System.Guid)", g) or -1)
    d:write_dword(0x24, bag.case:call("getRegisteredShortcutType(System.Guid)", g) or -1)
    d:write_dword(0x30, HIDE)
    d:write_byte(0x34, moving and 1 or 0)
    d:write_float(0x38, 0.0)
    return d
end
local ITEM = "(chainsaw.CsInventoryItem, chainsaw.AcTargetJointHolder)"
local CURSOR = "updateCursor(chainsaw.gui.CursorGuiType, chainsaw.CsInventoryItem, chainsaw.AcTargetJointHolder, System.Boolean, System.Boolean)"
local ID, KIND = "(System.Guid)", "(chainsaw.gui.CursorGuiType)"
local function things(f, bag)                   -- the plates and the numbers
    local m = bag.move
    if f.seen ~= bag.list then                  -- it has been read again: is anything gone, or not the same object?
        f.seen = bag.list
        local now, gone = {}, false
        for _, e in ipairs(bag.list) do now[e.key] = addr(e.s) end
        for k, x in pairs(f.have) do if now[k] ~= x.s then gone = true end end
        if gone then                            -- the game does not take out one either
            f.plates:call("removeAll()") f.numbers:call("removeAll()")
            f.have, f.focus, f.mode, f.wiped = {}, nil, nil, (f.wiped or 0) + 1
            f.cursor:call("hideAll()")
        end
    end
    local left = 0
    for _, e in ipairs(bag.list) do
        local r, c, w, h, on, moving = e.r, e.c, e.w, e.h, e.turned, m ~= nil and m.key == e.key
        if moving then r, c, w, h, on = bag.r, bag.c, m.w, m.h, m.turned end
        local x = f.have[e.key]
        local sign = string.format("%d %d %d %d %s %d %s %s %s %.2f", r, c, w, h, tostring(on), e.n, tostring(e.ammo), tostring(e.held), tostring(moving), e.edge or 0)
        if not x and left >= 6 then f.busy = true return end            -- some for each frame
        if not x or x.sign ~= sign or C.n - x.at > 60 and e.kind >= 5 and e.kind <= 8 then      -- the D-pad may have changed as well
            local g, at = guid(e.item), holder(r, c, w, h)
            turned(e.s, on, function()
                if not x then
                    left = left + 1
                    f.plates:call("generate" .. ITEM, e.s, at)
                    f.numbers:call("generate(chainsaw.AcSlotInfoGui.DrawParam)", param(bag, e, g, moving))
                else
                    f.plates:call("draw" .. ITEM, e.s, at)
                    f.numbers:call("draw(chainsaw.AcSlotInfoGui.DrawParam)", param(bag, e, g, moving))
                    if x.on ~= on then f.numbers:call("rotate(System.Guid, chainsaw.ItemDirection)", g, on and 1 or 0) end
                end
            end)
            f.have[e.key] = { sign = sign, s = addr(e.s), o = x and x.o or hold(e.s), on = on, at = C.n, g = g }
            faces.told = (faces.told or 0) + 1
        end
    end
    f.busy = nil
end
local function point(f, bag, kind, e, now, at)  -- the cursor on a thing, or on an empty cell
    local r, c, w, h = at.r, at.c, at.w, at.h
    local function go() f.cursor:call(CURSOR, kind, e and e.s or nil, holder(r, c, w, h), now, false) end
    if e then turned(e.s, at.on, go) else go() end
end
local function pointer(f, bag)
    local k, m = f.cursor, bag.move
    local mode = m and m.key or "look"
    if f.mode ~= mode then
        if f.mode and f.mode ~= "look" then     -- it was let go
            local x = f.have[f.mode]
            if x then f.numbers:call("showGuide(System.Guid, System.Boolean)", x.g, false) f.plates:call("resetBg" .. ID, x.g) end
            k:call("setEnabledCursor(System.Boolean)", true)
        end
        k:call("hideAll()")
        if m and f.have[m.key] then
            local x = f.have[m.key]
            f.plates:call("move" .. ID, x.g) f.numbers:call("showGuide(System.Guid, System.Boolean)", x.g, true)
        end
        f.mode, f.cell, f.last, f.menu, f.good, f.focus = mode, nil, nil, nil, nil, nil
    end
    local e = m and m.e or not m and bag.under() or nil
    local at = m and { r = bag.r, c = bag.c, w = m.w, h = m.h, on = m.turned } or e and { r = e.r, c = e.c, w = e.w, h = e.h, on = e.turned } or { r = bag.r, c = bag.c, w = 1, h = 1 }
    local cell = string.format("%d %d %d %d %s %s", at.r, at.c, at.w, at.h, tostring(at.on), e and e.key or "")
    if f.cell ~= cell then
        local first = not f.cell
        point(f, bag, m and MOVED or NEW, e, first, at)
        if first then k:call("focus" .. KIND, m and MOVED or NEW)
        elseif f.last then point(f, bag, m and FROM or OLD, f.last.e, true, f.last.at) end
        f.cell, f.last = cell, { e = e, at = at }
        f.menu = nil
    end
    if m then
        local good = bag.fits()
        if f.good ~= good then f.good = good k:call("setEnabledCursor(System.Boolean)", good) end
        return
    end
    local menu = (bag.menu or bag.recipes or bag.parts or bag.wheel or bag.look or bag.ask) and true or false
    if f.menu ~= menu then
        if menu or f.menu ~= nil then k:call((menu and "select" or "focus") .. KIND, NEW) end
        f.menu = menu
    end
    local on = e and f.have[e.key] and e.key or nil
    if f.focus ~= on then
        local x = f.focus and f.have[f.focus]
        if x then f.plates:call("unfocus" .. ID, x.g) end
        if on then f.plates:call("focus" .. ID, f.have[on].g) end
        f.focus = on
    end
end
---- every frame
function faces.usable() return not faces.off and faces.fails < 2 and data.case and data.case.grid and #(data.case.faces or {}) == 3 or false end
function faces.shown() local f = model.rig and model.rig.faces return f ~= nil and f.on ~= nil end
function faces.drop(r)
    local f = r.faces
    if not f then return end
    r.faces = nil
    for _, x in ipairs(f.list) do
        if x.a and faces.mine[x.a] then faces.mine[x.a].till = C.n + 120 end
        destroy(x)
    end
    if faces.param then pcall(function() faces.param:set_field("InventoryItem", nil) end) end
end
local function details(f)                       -- for the report: if they are not seen, why
    for _, x in ipairs(f.list) do
        local v = x.g:call("get_View")
        say(string.format("%s: at %s turned %s, scale %s, output %s, camera %s, type %s, flags %x, drawn %s, enabled %s, phase %d", KINDS[x.p.kind], show(v3(x.t:call("get_Position"))), show(v4(x.t:call("get_Rotation"))), show(scale(x.t)), tostring(x.g:call("get_RenderOutputID")),
            tostring(x.g:call("get_GUICameraTargetID")), v and tostring(v:call("get_ViewType")) or "-", v and v:read_dword(FLAGS) & 0xFFFFFF or 0, tostring(x.go:call("get_DrawSelf")), tostring(x.g:call("get_Enabled")), x.b:read_dword(PHASE)))
        local all = x.p.kind ~= 8 and x.b:get_field("_SlotAllPanel") or x.b:get_field("_RootPanel")
        local c, n, first = all and all:call("get_Child"), 0, nil
        while c and n < 60 do
            n = n + 1
            if n <= 4 then local p = c:call("get_Position") first = (first and first .. "; " or "") .. string.format("%s %.0f %.0f %.0f%s", tostring(c:call("get_Name")), p.x, p.y, p.z, c:call("get_Visible") == false and " hidden" or "") end
            c = c:call("get_Next")
        end
        say(string.format("  %d inside: %s", n, first or "-"))
    end
end
local function run(bag, r)
    local f = r.faces
    if not f then
        if not faces.proven then                -- the first time, once the case itself is in place and with a note of its own
            local since = r.on or r.ready
            if not since or C.n - since < (model.fine and 0 or 20) then return true end
            if not faces.note then
                json.dump_file(model.TRY, { build = model.BUILD, trying = "interfaces", strikes = model.strikes, faces = faces.strikes })
                faces.note = C.n + (model.fine and 0 or 45)
                model.risk = faces.note
            end
            if C.n < faces.note then return true end
        end
        f = { list = {}, have = {}, at = C.n }
        r.faces = f
        for i, p in ipairs(data.case.faces) do f.list[i] = face(p, r.root.t, model.fit.s) end
        f.plates, f.numbers, f.cursor = nil, nil, nil
        return false
    end
    local all = true
    for _, x in ipairs(f.list) do if not awake(x) then all = false end end
    if not all then
        if C.n - f.at > 300 then error("they are not ready", 0) end
        return false
    end
    if not f.plates then f.plates, f.numbers, f.cursor = f.list[1].b, f.list[2].b, f.list[3].b end
    things(f, bag)
    if f.busy then return false end
    pointer(f, bag)
    faces.see(f, bag.look ~= nil)
    if not f.on then
        f.on = C.n
        faces.shows = (faces.shows or 0) + 1
        if faces.shows <= 6 then say(string.format("plates, numbers and cursor in place after %d frames", C.n - f.at)) end
    end
    if C.n - f.on > 60 and (r.on or r.ready) and not faces.proven then faces.proven = true say("plates, numbers and cursor work") end
    if r.on and C.n - max(f.on, r.on) > 60 and not faces.checked then faces.checked = true details(f) end
    return true
end
function faces.see(f, away)                     -- the numbers and the cursor are seen through anything, so they are away while something is being examined
    local dark = away or false
    if (f.dark or false) == dark then return end
    f.dark = dark
    for _, x in ipairs(f.list) do x.go:call("set_DrawSelf", not dark) end
end
function faces.step(bag, r)                     -- true when they are in place, or will not be
    if not faces.usable() then return true end
    local ok, e = pcall(run, bag, r)
    if ok then return e end
    faces.fails = faces.fails + 1
    say("interfaces: " .. tostring(e))
    faces.drop(r)
    return true
end
function faces.report()
    local f = model.rig and model.rig.faces
    local n = 0
    for _ in pairs(f and f.have or {}) do n = n + 1 end
    return string.format("plates, numbers and cursor %s, shown %d times, %d things, told %d times, failed %d", faces.off and "left out" or not faces.usable() and "not copied" or f and f.on and "on" or "off", faces.shows or 0, n, faces.told or 0, faces.fails)
end
end)()
function model.usable() return not model.off and data.case ~= nil and (model.fails or 0) < 3 end
function model.ready() return model.state == "on" end
function model.soon()                           -- about to be there: the drawn one does not need to show up for a moment
    return model.usable() and model.state ~= "on" and C.n - max(model.rig and model.rig.at or 0, model.asked_at or 0) < 60
end
function model.has(key)                         -- is the model of this thing in place?
    local t = model.rig and model.rig.things[key]
    return t ~= nil and #t.list > 0 and t.list[1].set == true
end
local awaited = {}
function model.coming(key)                      -- or on its way? Nothing else has to be seen in its place for that long
    if model.has(key) then awaited[key] = nil return true end
    awaited[key] = awaited[key] or C.n
    return C.n - awaited[key] < 90
end
local function build(bag)
    local n = data.case
    if data.given and (bag.rows ~= n.rows or bag.cols ~= n.cols) then       -- it has been made bigger: the drawn one, until player 1 opens its own
        say(string.format("the case of player 2 is %d x %d and the one that comes with the mod %d x %d", bag.cols, bag.rows, n.cols, n.rows))
        data.case = nil
        return
    end
    if not risky("build") then return end
    model.fit = fit(bag.rows, bag.cols)
    local root = { go = object("re4coop_case") }
    root.t = root.go:call("get_Transform")
    local r = { root = root, pieces = {}, lights = {}, things = {}, at = C.n, i = 0, rows = bag.rows, cols = bag.cols }
    model.rig, model.state = r, "building"
    if bag.rows ~= n.rows or bag.cols ~= n.cols then say(string.format("the case of player 2 is %d x %d and the one copied %d x %d", bag.cols, bag.rows, n.cols, n.rows)) end
end
function model.aim()                            -- after camera 2 has been placed
    local r = model.rig
    if not r or not cam.on or model.state == "off" or model.state == "ready" and r.done and C.n % 30 ~= 0 then return end
    local w = model.fit
    if abs(lens() - w.f) > 0.5 then             -- its camera sees more or less than when it was put together: it stays as big on the screen, and in the same place
        for k, v in pairs(fit(w.rows, w.cols, -w.to[3])) do w[k] = v end
    end
    local t = cam.tr
    local p, q = v3(t:call("get_Position")), v4(t:call("get_Rotation"))
    local rise = max(0, 1 - (C.n - (r.on or C.n)) / 10)
    local base = add(w.to, turn(w.q, w.g), -w.s)                -- where the camera of player 1 would be
    sharp(model.state == "on")
    if model.state ~= "on" then base[2] = base[2] - 100 else base[2] = base[2] - 0.05 * rise * rise end        -- out of sight until it is whole
    r.root.t:call("set_Position", vec3(add(p, turn(q, base))))
    r.root.t:call("set_Rotation", quat(mul(q, w.q)))
    r.root.t:call("set_LocalScale", Vector3f.new(w.s, w.s, w.s))
end
-- Its player should not have to wait for it. Once player 2 is in and nothing else is going on, the case is put together
-- far under its camera, with its things and its interfaces, and stays there: to open it is to bring it up. When it is
-- closed it goes back to wait there. A menu or a scene takes it away, and then it is made again.
local CALM = 45                                 -- frames of play before that
local function early(bag)                       -- is there anything to do for it while it is closed?
    if not model.usable() or (model.fails or 0) > 0 then return false end
    local r = model.rig
    if not r then
        if not model.known or model.wait or C.n - model.calm < CALM or C.two.down or model.risk and C.n < model.risk then return false end
        return (model.fine or not (C.twin and C.twin.risk)) and bag.read()          -- one new thing at a time, if they have never been seen working
    end
    if r.done then                              -- something was picked up, or used, or its model is known now
        if C.n % 30 ~= 0 then return false end
        local sign = (loot and loot.taken + (loot.supplied or 0) or 0) .. " " .. (bag.closed or 0) .. " " .. (model.learned or 0)
        if r.sign == sign then return false end
        r.sign = sign
        if not bag.read() then return false end
        r.done = nil
    end
    return true
end
local function park(r)                          -- out of sight, as it is
    sharp(false)
    safe()
    model.state, r.on, r.ready, r.done = "ready", nil, C.n, nil
end
function model.settled() return model.state == "ready" and model.rig.done == true end       -- nothing left to do for it
-- What this console knows of the case and did not come with the mod goes in the report, once in each session, for a later
-- version to bring it. It is long and says the same things again and again: what is already there is told as a ~, how far back
-- it is and how long it goes on, in digits of base 93, and numbers are as long as they have to be. tests/case_data.py reads it.
local letter
local LEAST, MOST, REACH = 8, 100, 93 ^ 3 // 1 | 0           -- letters that are worth it, the most at once and the furthest
local function digits(n, many) local s = "" for _ = 1, many do s, n = string.char(33 + n % 93) .. s, n // 93 end return s end
local function short(s) s = string.format("%.6g", tonumber(s)) return s:find("[.e]") and s or s .. ".0" end
local function written(k, v) return json.dump_string(tostring(k)) .. ":" .. json.dump_string(v):gsub("~", "\\u007e"):gsub("%-?%d+%.%d%d%d%d%d%d%d+", short) end
local function squeeze(l, many)                 -- the next letters
    local t = l.text
    local stop = min(#t, l.at + many)
    while l.at <= stop do
        local i, n = l.at, 0
        if i + LEAST <= #t then
            local k = string.unpack("<i8", t, i) * 0x9E3779B97F4A7C15 >> 50
            local was = l.last[k]
            l.last[k] = i
            if was and i - was < REACH then while n < MOST and t:byte(was + n) == t:byte(i + n) and i + n <= #t do n = n + 1 end end
            if n >= LEAST then
                l.out[#l.out + 1] = t:sub(l.from, i - 1) .. "~" .. digits(i - was, 3) .. digits(n - LEAST, 1)
                l.from = i + n
            end
        end
        l.at = i + (n >= LEAST and n or 1)
    end
    if stop == #t then l.out[#l.out + 1], l.whole = t:sub(l.from), true end
    l.out = { table.concat(l.out) }
end
function model.tell()
    local l = letter
    if not l then
        if model.sent or not data.case or model.dirty or C.n < 1200 or C.n % 30 ~= 0 then return end
        local names, n = {}, given.case
        for id in pairs(data.items) do if not given.items[id] then names[#names + 1] = id end end
        local case = not data.given and not (n and n.rows == data.case.rows and n.cols == data.case.cols)
        if #names == 0 and not case then return end
        table.sort(names)
        model.sent, letter = true, { parts = {}, names = names, case = case, n = 0, at = 1, from = 1, last = {}, out = {} }
        return
    end
    if not l.text then                          -- one thing in each frame
        local id = l.names[#l.parts]
        l.parts[#l.parts + 1] = #l.parts == 0 and "{" .. written("version", data.version) .. "," .. (l.case and written("case", data.case) .. "," or "") .. json.dump_string("items") .. ":{" or id and (#l.parts > 1 and "," or "") .. written(id, data.items[id] or {}) or "}}"
        if not id and #l.parts > 1 then l.text, l.parts = table.concat(l.parts), nil end
        return
    end
    if not l.whole then squeeze(l, 800) end
    for _ = 1, 2 do
        local s = l.out[1]
        if #s < 380 and not l.whole then return end
        if s == "" then
            letter = nil
            log.info(string.format("case as known: that is all, %d lines for %d letters", l.n, #l.text))
            return
        end
        l.n = l.n + 1
        log.info(string.format("case as known %d: %s", l.n, s:sub(1, 380)))
        l.out[1] = s:sub(381)
    end
end
function model.step(bag)                        -- every frame, before the camera is placed
    if letter or not model.sent then
        local ok, e = pcall(model.tell)
        if not ok then model.sent, letter = true, nil say("telling: " .. tostring(e)) end
    end
    if model.off then return end
    if not cam.whole and model.rig and cam.go and model.rig.root.go:call("get_Valid") ~= true then model.rig, model.state = nil, "off" end
    if C.menu or cam.whole then
        model.calm = nil
        model.drop("a menu")
        return model.watch()
    end
    if not C.p2 or not C.armed or not C.play or not cam.on then model.calm = nil return model.drop("not the moment") end
    model.calm = model.calm or C.n
    if (model.stuck or 0) < 3 and (not bag.on or model.state ~= "building") then
        local ok, e = pcall(model.learn)
        if not ok then model.stuck = (model.stuck or 0) + 1 model.wait = nil say("learning: " .. tostring(e)) safe() end
    end
    if not bag.on then
        local shut, r = C.n - (bag.closed or 0) > 2, model.rig
        if model.state == "on" then
            if not shut then return end
            if (model.fails or 0) > 0 or bag.rows ~= r.rows or bag.cols ~= r.cols then return model.drop("closed") end
            park(r)
        end
        if not early(bag) then
            if shut and model.state == "building" then model.drop("closed") end
            return
        end
    end
    if not model.usable() then return end
    if bag.on and model.rig and (bag.rows ~= model.rig.rows or bag.cols ~= model.rig.cols) then model.drop("another case") end
    local ok, e = pcall(function()
        local r = model.rig
        if not r then return build(bag) end
        local n = data.case
        for _ = 1, 6 do                         -- some for each frame
            r.i = r.i + 1
            local p, l = n.pieces[r.i], n.lights[r.i - #n.pieces]
            if p then r.pieces[#r.pieces + 1] = piece(p, r.root.t) elseif l then r.lights[#r.lights + 1] = lamp(l, r.root.t, model.fit.s) end
        end
        local built, seen = r.i >= #n.pieces + #n.lights, {}
        for _, e in ipairs(built and bag.list or {}) do
            local rec = data.items[tostring(e.id)]
            seen[e.key] = true
            if rec then
                local t = r.things[e.key]
                if not t and (r.made or 0) < C.n then
                    r.made = C.n
                    t = { list = {}, id = e.id }
                    r.things[e.key] = t
                    for _, p in ipairs(rec) do t.list[#t.list + 1] = piece(p, r.root.t) end
                end
                if t then
                    for _, x in ipairs(t.list) do if again(x, r.root.t, e.id) then t.key = nil end end
                    local m = bag.move
                    if bag.look and bag.look.key == e.key then lay(t, close(bag.look))
                    elseif m and m.key == e.key then lay(t, stand(e, bag.r, bag.c, m.w, m.h, m.turned, true)) else lay(t, stand(e, e.r, e.c, e.w, e.h, e.turned)) end
                end
            end
        end
        for k, t in pairs(r.things) do if not seen[k] and built then for _, x in ipairs(t.list) do destroy(x) end r.things[k] = nil end end
        local whole = built
        local open = max(0, min(1, (C.n - (r.on or C.n) - 3) / 14))              -- it opens as it comes up
        for _, x in ipairs(r.pieces) do again(x, r.root.t) if settle(x) then pose(x, x.p.lid and open * open * (3 - 2 * open) or 1) else whole = false end end
        for _, t in pairs(r.things) do for _, x in ipairs(t.list) do if settle(x) then pose(x, 1) end end end
        for _, e in ipairs(whole and bag.list or {}) do if data.items[tostring(e.id)] and not r.things[e.key] then whole = false end end
        local set = not built or faces.step(bag, r)
        if faces.proven and not set and C.n - r.at < 90 then whole = false end          -- they show up at the same time, if they do not take long
        r.whole = r.whole or whole              -- from then on it does not wait for anything: what is missing comes up when it is ready
        if r.whole and bag.on and model.state ~= "on" then
            local waited = model.state == "ready"
            if not model.proven then risky("show") end
            model.state, r.on, r.done = "on", C.n, nil
            model.shows = (model.shows or 0) + 1
            local n = 0
            for _ in pairs(r.things) do n = n + 1 end
            if model.shows <= 10 then say(string.format("in place after %d frames%s: %d pieces, %d lights, %d of %d things; %.4f of its size, %.3f away", C.n - max(waited and 0 or r.at, model.asked_at or 0), waited and ", it was ready" or "", #r.pieces, #r.lights, n, #bag.list, model.fit.s, -model.fit.to[3])) end
        elseif r.whole and not bag.on and model.state == "building" then
            model.state, r.ready = "ready", C.n
            model.waits = (model.waits or 0) + 1
            if model.waits <= 5 then say(string.format("put together out of sight in %d frames", C.n - r.at)) end
        elseif model.state == "ready" and not bag.on then
            local sure = model.fine and 10 or 60
            if whole and not pending(r) and (not faces.usable() or set and (faces.proven or r.faces and r.faces.on and C.n - r.faces.on > sure)) and C.n - r.ready > sure then
                r.done = true
                safe()
            end
        elseif not r.whole and model.state ~= "on" and C.n - r.at > 420 then
            local k = 0
            for _, x in ipairs(r.pieces) do if not x.set then k = k + 1 end end
            error(string.format("%d models are not ready", k), 0)
        end
        if r.on and C.n - r.on > 60 then model.proven = true end
        if r.on and C.n - r.on > 240 and (not faces.usable() or r.faces and r.faces.on and C.n - max(r.on, r.faces.on) > 240) then safe() end
        if r.on and C.n - r.on == 60 and not model.checked then
            model.checked = true
            for i, x in ipairs(r.pieces) do
                if i <= 6 then
                    say(string.format("%s: at %s, scale %s, output %s, material ready %s", x.p.name, show(v3(x.t:call("get_Position"))), show(scale(x.t)), tostring(x.m:call("get_RenderOutputID")), tostring(x.m:call("get_MaterialReady"))))
                    for k, a in ipairs(x.joints or {}) do if k <= 4 then say(string.format("  its joint %s is turned %s, wanted %s; seen %s", a.to.n, show(v4(a.j:call("get_LocalRotation"))), show(a.to.q), show(v4(a.j:call("get_Rotation"))))) end end
                end
            end
        end
    end)
    if not ok then
        model.fails = (model.fails or 0) + 1
        say("building: " .. tostring(e))
        model.drop("it did not work")
        safe()
    end
end
function model.report()
    local n, k = 0, 0
    for _ in pairs(data.items) do n = n + 1 end
    for _ in pairs(model.none or {}) do k = k + 1 end
    log.info(string.format("models of the case: %s, copied %s, %d things known, %d without model, asked %d, shown %d times, failed %d%s", model.off and "left out" or model.state, data.case and #data.case.pieces .. " pieces" or "not yet", n, k, model.asked or 0, model.shows or 0, model.fails or 0,
        model.slow and string.format("; %d waited for their files, up to %d frames; %d did not get them", model.slow, model.slowest, model.missed or 0) or model.missed and "; " .. model.missed .. " did not get their files" or ""))
    log.info("interfaces of the case: " .. faces.report())
end
end)()

-- The case of the game takes the whole screen, stops everybody and shows whichever case it finds first. This one is
-- drawn on the half of player 2 while the game goes on. What is in it, where each thing is, the pictures, the names and
-- the recipes are those of the game, and the game moves, equips, stacks and takes out.
;(function()
local bag = { n = 0, r = 0, c = 0, list = {}, texts = {}, bad = {}, pairs = {}, ranks = {}, gone = {}, told = 0 }
C.bag = bag
local CELLS, TURNED, PLACE, GUID, ID = 0x20, 0x28, 0x30, 0x18, 0x28     -- CsInventoryItem: ConnectedSlotIndexes, CurrDirection, CurrSlotType; Item: ID, ItemID
local UP, DOWN, LEFT, RIGHT, TRI, X, SQ, O, L1, R1, L3, R3 = 1, 2, 4, 8, 16, 32, 64, 128, 256, 1024, 4096, 8192
local AMMO, GUN, MELEE, THROWN, KNIFE = 1, 5, 6, 7, 8        -- ItemType
local DEFINE = sdk.find_type_definition("chainsaw.ItemIDDefine")
local ICONS = sdk.find_type_definition("chainsaw.gui.GuiPlayObjectExtension")
local WHITE, GREY, DARK = 0xFFF0F0F0, 0xFFA8A8A8, 0xFF606060
local function say(s) bag.told = bag.told + 1 if bag.told <= 200 then log.info("case of player 2: " .. s) end end
local function text_of(id, what)                -- the name or the description of an item, in the language of the game
    local key = what .. id
    local s = bag.texts[key]
    if s then return s end
    local ok, v = pcall(function()
        local g = DEFINE:get_method(what .. "(chainsaw.ItemID, chainsaw.ItemConditionFlag)"):call(nil, id, 0)
        return sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)"):call(nil, g)
    end)
    s = ok and v and tostring(v) or ""
    s = s:gsub("<[^>]*>", ""):gsub("\r", "")
    if s == "" and (bag.missing or 0) < 6 then bag.missing = (bag.missing or 0) + 1 say(string.format("no %s for item %d: %s", what, id, ok and "empty" or tostring(v))) end
    if s == "" and what == "getNameMsgID" then s = loot.name(id) or "Item" end
    bag.texts[key] = s
    return s
end
local function name(id) return text_of(id, "getNameMsgID") end
local function guid(q1, q2)
    local g = ValueType.new(sdk.find_type_definition("System.Guid"))
    g:write_qword(0, q1) g:write_qword(8, q2)
    return g
end
local function index(r, c)
    local v = ValueType.new(sdk.find_type_definition("chainsaw.CsSlotIndex"))
    v:write_dword(0, r) v:write_dword(4, c)
    return v
end
---- what is in it
function bag.in_hand() return C.p2:call("get_HeadUpdater"):call("get_Equipment"):call("get_EquipWeaponID") end
function bag.weapon(id) return DEFINE:get_method("getWeaponID(chainsaw.ItemID)"):call(nil, id) end
function bag.read()
    local case = loot.case()
    local body = case and contents(case)
    if not body then return false end
    bag.case, bag.body = case, body
    bag.rows, bag.cols = body:call("get_CurrRowSize") or 0, body:call("get_CurrColumnSize") or 0
    if bag.rows < 1 or bag.cols < 1 or bag.rows > 30 or bag.cols > 30 then return false end
    local out, at, held, hand, plan, there = {}, {}, {}, bag.in_hand(), bag.plan, {}
    for i = 0, 1 do local e = entry(body, IN_HAND, i) if e and (e:read_qword(0x10) ~= 0 or e:read_qword(0x18) ~= 0) then held[e:read_qword(0x10) .. " " .. e:read_qword(0x18)] = true end end
    for _, slot in ipairs(C.slots(body)) do
        local item, cells = node(slot, 0x10), node(slot, CELLS)
        local n = cells and min(cells:read_dword(0x1C), 64) or 0       -- an array: how many, and from 0x20 the pairs
        if item and n > 0 and slot:read_dword(PLACE) == 0 then
            local r0, c0, r1, c1 = 99, 99, -1, -1
            for k = 0, n - 1 do
                local r, c = cells:read_dword(0x20 + k * 8), cells:read_dword(0x24 + k * 8)
                r0, c0, r1, c1 = min(r0, r), min(c0, c), max(r1, r), max(c1, c)
            end
            local id = item:call("get_ItemId")
            local e = { item = item, s = slot, id = id, q1 = item:read_qword(GUID), q2 = item:read_qword(GUID + 8), r = r0, c = c0, h = r1 - r0 + 1, w = c1 - c0 + 1, turned = slot:read_dword(TURNED) == 1,
                kind = loot.KIND:call(nil, id), n = item:call("get_CurrentItemCount") or 1, most = item:call("get_StackMax") or 1 }
            e.key = e.q1 .. " " .. e.q2
            there[e.key] = true
            local v = plan and plan.at[e.key]   -- not told to the game yet
            if v then e.r, e.c, e.w, e.h, e.turned = v.r, v.c, v.w, v.h, v.turned end
            if plan and plan.n[e.key] then e.n = plan.n[e.key] end
            e.slot = held[e.key]                -- the slot of its player has it; a gun may be there and not in its hands
            e.held = e.slot and (e.kind ~= GUN or bag.weapon(id) == hand)
            if e.kind == GUN then e.ammo, e.full = (item:call("get_CurrentAmmoCount") or 0) + (plan and plan.load[e.key] or 0), item:call("get_CurrentAmmoMax") or 0 end
            if e.kind == KNIFE or e.kind == MELEE then e.edge = item:call("get_CurrentDurabilityProportion") end
            out[#out + 1] = e
            if not bag.move or bag.move.key ~= e.key then for r = e.r, e.r + e.h - 1 do for c = e.c, e.c + e.w - 1 do at[r * 100 + c] = e end end end
        end
    end
    bag.list, bag.at = out, at
    bag.r, bag.c = max(0, min(bag.rows - 1, bag.r)), max(0, min(bag.cols - 1, bag.c))
    local lost = bag.move and not there[bag.move.key]           -- something that was being moved may have been used up
    for _, l in ipairs(plan and { plan.at, plan.n } or {}) do for k in pairs(l) do if not there[k] then lost = true end end end
    if lost then
        bag.move, bag.plan = nil, nil
        return bag.read()
    end
    if bag.move then for _, e in ipairs(out) do if e.key == bag.move.key then bag.move.e = e end end end
    return true
end
local function under() return bag.at and bag.at[bag.r * 100 + bag.c] end
bag.under = under
---- open and close
local function able() return C.p2 and C.armed and C.play and not C.menu and not C.two.down and not C.twohands and cam.on and not cam.whole end
function bag.open()
    if bag.on or not able() or C.aim then return end
    bag.move, bag.plan = nil, nil
    if not bag.read() then return say("it cannot be read") end
    bag.on, bag.mute, bag.n = true, true, bag.n + 1
    C.model.asked_at = C.n
    if not bag.explained and not C.model.off and not C.model.data.case then      -- the drawn one is there until its models are known
        bag.explained = true
        C.board.say({ news = true, en = "As soon as player 1 opens their case, this one will look the same. Once is enough.", es = "Cuando el jugador 1 abra su maletín, este va a ser igual. Alcanza con una sola vez." }, 7, 2)
    end
    for _, k in ipairs({ "menu", "move", "plan", "recipes", "parts", "wheel", "look", "ask", "hint" }) do bag[k] = nil end
    bag.hp = C.two.hp and C.two.hp:call("get_CurrentHitPoint")
    if bag.n <= 12 then say(string.format("open, %d x %d, %d things", bag.cols, bag.rows, #bag.list)) end
    if bag.n == 1 then for _, e in ipairs(bag.list) do say(string.format("item %d (%s), kind %d, %d x %d at %d %d, turned %s, %d%s", e.id, name(e.id), e.kind, e.w, e.h, e.c, e.r, tostring(e.turned), e.n, e.held and ", in use" or e.slot and ", in its slot" or "")) end end
end
function bag.close(why)
    if not bag.on then return end
    bag.on, bag.closed, bag.move, bag.plan, bag.look = false, C.n, nil, nil, nil        -- what was in the hand never left its place
    if bag.n <= 12 then say("closed, " .. why) end
end
function bag.step()
    if bag.risk then bag.risk() end
    if bag.humming and not (bag.on and bag.recipes and bag.recipes.since) then bag.hum(false) end
    if bag.hand then local ok, e = pcall(bag.take) if not ok then bag.hand = nil say("equip: " .. tostring(e)) end end
    if bag.on then
        local hp = C.two.hp and C.two.hp:call("get_CurrentHitPoint")
        if not able() then bag.close("not the moment")
        elseif hp and bag.hp and hp < bag.hp then bag.close("a wound")
        elseif C.n % 10 == 0 and not bag.read() then bag.close("it cannot be read") end
        bag.hp = hp
        if bag.later and C.n >= bag.later.at then local f = bag.later.f bag.later = nil try("case of player 2", f) end
        if bag.on and bag.around then try("panels of the case", bag.around) end
    elseif bag.mute and (not C.pad or (C.pad:call("get_Button") or 0) & 0xFFFF == 0 or C.n - (bag.closed or 0) > 60) then bag.mute = nil end      -- the press that closed it is not for the game
end
---- what can be done
local function hint(s) bag.hint, bag.hint_t = s, os.clock() + 2 end
local SOUNDS = { ask_move = 0x60e8967b, yes = 0x536a8a26, back = 0x68bc365, hold = 0x5185729b, slide = 0xb1642c09, equip = 0xa855669a, off = 0x1b6aa7b2, no = 0x46934523, bad = 0xd35bf328, put = 0x788e0080, join = 0xdfd5b77b,
    count = 0xf565d2b3, making = 0x7f2dbc18, made = 0x2b60b77c, m_open = 0xef5d99d0, m_close = 0x5d95fcc3, m_move = 0x37fc9a21, m_page = 0x39d3f28b, m_ok = 0x54f4d19b, m_no = 0xe69c3db7 }       -- GuiSoundType: its case and, for our menu, its options
local function sound(k)                         -- the ones the game has for its case
    if (bag.mutes or 0) >= 2 then return end
    local ok, e = pcall(function()
        local m = single("chainsaw.GuiSoundManager")
        local b = m and node(m, 0x18)
        if b then b:call("trigger(System.UInt32)", SOUNDS[k]) end
    end)
    if not ok then bag.mutes = (bag.mutes or 0) + 1 say("sound " .. k .. ": " .. tostring(e)) end
end
bag.sound = sound
local function hum(on)                          -- the one of holding to make something goes on until it is told to stop
    if (bag.humming or false) == on then return end
    bag.humming = on
    if on then return sound("making") end
    pcall(function() node(single("chainsaw.GuiSoundManager"), 0x18):call("stopTriggered(System.UInt32, System.UInt32)", SOUNDS.making, 0) end)
end
bag.hum = hum
local function quiet(f)                         -- what the game does with it must not shake controller 1, and what it shows is for player 2
    local ok, r
    local function go() ok, r = pcall(f) end
    if feel then feel.hush = true end
    if C.twin.with then C.twin.with("case of player 2", go) end
    if ok == nil then go() end
    if feel then feel.hush = nil end
    if not ok then error(r, 0) end
    return r
end
local function find(key) for _, e in ipairs(bag.list) do if e.key == key then return e end end end
local function head() return C.p2:call("get_HeadUpdater") end
local function keys_of() local h = C.p1 and C.p1:call("get_HeadUpdater") return h and h:call("get_UniqueInventoryController") end      -- where the game looks for recipes and key items
local function values(l, at, step, f)           -- the contents of a list of the game
    local out, a = {}, l and node(l, 0x10)
    for i = 0, a and min(l:read_dword(0x18), a:read_dword(0x1C), 64) - 1 or -1 do local v = f(a, at + i * step) if v then out[#out + 1] = v end end
    return out
end
local function objects(l) return values(l, 0x20, 8, node) end
local function ids(l) return values(l, 0x20, 16, function(a, i) return a:read_qword(i) .. " " .. a:read_qword(i + 8) end) end
-- The game puts it in the slot, and then its player is asked to take in hand what the slot has, which is what it does
-- when the case of player 1 is closed. If the hand still has something else after a moment, it is asked in other ways.
local TAKE = { function() head():call("requestEquipInventory()") end, function() head():call("requestWeaponEquip(chainsaw.EquipType)", 0) end, function() head():call("requestEquipGun()") end }
local LEAVE = { TAKE[1], function() head():call("get_Equipment"):call("requestEquipBareHand(System.Boolean, System.Boolean)", false, false) end }
local in_hand = bag.in_hand
local CENTER, FEW = 4, { [0x1083d600] = true, [0x1083dc40] = true, [0x1083e280] = true, [0x1083e8c0] = true, [0x1083f540] = true, [0x1083ef00] = true }     -- ShortcutDirection; things the D-pad knows by what they are
local function steer(e)                         -- the D-pad follows what is in the slot: its place there, or none
    local kind, way = 0, CENTER
    for _, i in ipairs(e and not FEW[e.id] and objects(bag.case:call("getShortcutInfos()")) or {}) do
        if i:read_dword(0x20) == 0 and i:read_qword(0x10) .. " " .. i:read_qword(0x18) == e.key then kind, way = i:read_dword(0x24), i:read_dword(0x28) break end
    end
    bag.case:call("changeActiveShortcutDirection(chainsaw.EquipType, chainsaw.ShortcutType, chainsaw.ShortcutDirection)", 0, kind, way)
    return way
end
local function close_combat(e) return e.kind == KNIFE or e.kind == MELEE end
local function equip(e)
    bag.case:call("equip(System.Guid)", guid(e.q1, e.q2))
    C.found = true
    sound("equip")
    if close_combat(e) then return say(string.format("item %d (%s) is the one for close combat", e.id, name(e.id))) end
    local way = steer(e)
    C.bare = nil
    bag.hand = { id = e.id, weapon = bag.weapon(e.id), i = 1, at = C.n + 1 }
    say(string.format("item %d (%s) asked for; weapon %s, in hand %s, place %d of the D-pad%s", e.id, name(e.id), tostring(bag.hand.weapon), tostring(in_hand()), way, e.slot and ", its slot had it already" or ""))
end
local function let_go(e)                        -- its slot is empty now, and its hands have to be
    steer()
    C.found = true
    if close_combat(e) then return end
    C.bare = true                               -- on purpose: its case does not have to be filled again
    bag.hand = { id = e.id, weapon = bag.weapon(e.id), i = 1, at = C.n + 1, bare = true }
end
local function unequip(e)
    bag.body:call("unequip(System.Guid, System.Boolean)", guid(e.q1, e.q2), false)
    sound("off")
    let_go(e)
    say(string.format("item %d (%s) out of its slot", e.id, name(e.id)))
end
function bag.take()                             -- until it is in hand, or out of it
    local h = bag.hand
    if not h or C.n < h.at then return end
    if not C.p2 or C.two.down then bag.hand = nil return end
    local now = in_hand()
    if (now == h.weapon) ~= (h.bare == true) then
        say(string.format("weapon %s is %s, way %d", tostring(h.weapon), h.bare and "out of the hand, which has " .. tostring(now) or "in hand", h.i - 1))
        bag.hand = nil
        return
    end
    local w = (h.bare and LEAVE or TAKE)[h.i]
    if not w then say(string.format("weapon %s did not get %s the hand, it has %s", tostring(h.weapon), h.bare and "out of" or "to", tostring(now))) bag.hand = nil return end
    h.i, h.at = h.i + 1, C.n + 75
    w()
end
local function use(e)
    local hp = C.two.hp
    local full, now = hp:call("get_DefaultHitPoint"), hp:call("get_CurrentHitPoint")
    local g, more = loot.worth(e.item, full)
    if more then
        full = loot.raise(more)
        say(string.format("item %d raises the limit of both by %d: %d", e.id, more, full))
    elseif now >= full then sound("no") return hint(C.tr("Health is full", "La vida ya está completa")) end
    loot.eat(e.id, min(full - now, g), guid(e.q1, e.q2))
    if more then hint(C.tr("Maximum health of both players raised", "Subió la vida máxima de los dos jugadores")) end
    bag.hp = nil
end
---- several changes at once: the game tries them on a copy of the case first, and does all of them or none
local OPERATION, LIST = "chainsaw.gui.inventory.InventoryOperation_", "System.Collections.Generic.List`1<chainsaw.gui.inventory.InventoryOperationBase>"
local function apply(list)
    local l = sdk.create_instance(LIST):add_ref()
    l:call(".ctor()")
    for _, o in ipairs(list) do l:call("Add(chainsaw.gui.inventory.InventoryOperationBase)", o) end
    return quiet(function() return bag.case:call("applyOperations(" .. LIST .. ", System.Boolean)", l, true) end) == true
end
local function operation(kind, e, ...)
    local o, a, b, c = sdk.create_instance(OPERATION .. kind):add_ref(), ...
    o:call(".ctor()")
    o:write_qword(0x10, e.q1) o:write_qword(0x18, e.q2)
    if kind == "Move" then o:write_dword(0x20, 0) o:write_dword(0x24, a) o:write_dword(0x28, b) o:write_dword(0x2C, c and 1 or 0)
    elseif kind == "ChangeCount" then o:write_dword(0x20, a)
    else o:write_qword(0x20, a.q1) o:write_qword(0x28, a.q2) end
    return o
end
---- making things
local function carried(id) return bag.case:call("getItemCountSum(chainsaw.ItemID)", id) or 0 end
local INFO = "chainsaw.gui.commandmenu.CraftMenuDrawInfo"
local function learned(e)                       -- the recipes the game would list for it: those player 1 has found
    local d = sdk.create_instance(INFO):add_ref()
    d:call(".ctor(chainsaw.ContextID, System.Guid, chainsaw.ItemID, chainsaw.CsInventoryController, chainsaw.UniqueInventoryController)", bag.case:call("getOwnerContextID()"), guid(e.q1, e.q2), e.id, bag.case, keys_of())
    local out = objects(node(d, 0x30))
    for i, r in ipairs(out) do out[i] = r:add_ref() end
    return out, d
end
local function every(e)                         -- if that does not work: all that need it
    local list, out = single("chainsaw.CraftManager"):call("getCraftableRecipeList(chainsaw.ItemID)", e.id), {}
    for i = 0, min(list and list:call("get_Count") or 0, 40) - 1 do local r = list:call("get_Item", i) if r then out[#out + 1] = r:add_ref() end end
    return out
end
local function recipes(e)                       -- what can be made with it
    local out = { e = e, i = 1 }
    local ok, list, info = pcall(learned, e)
    if not ok then
        bag.unread = (bag.unread or 0) + 1
        if bag.unread <= 3 then say("recipes of the game: " .. tostring(list)) end
        list = every(e)
    else out.info = info end                    -- what the list of the game is made with
    for k, r in ipairs(list) do
        local res = bag.case:call("getCraftResultCount(chainsaw.ItemCraftRecipe)", r)
        local need = r:call("get_RequiredItems")
        if res and need and #out < 12 then
            local x = { k = k - 1, r = r, id = res:read_dword(0x10), n = max(1, res:read_dword(0x14)), need = {}, ok = true, time = max(0, min(1.5, r:call("get_CraftTime") or 0)) }
            local all = {}
            for _, m in ipairs(need:get_elements()) do       -- an array
                all[m:call("get_ItemID")] = (all[m:call("get_ItemID")] or 0) + max(1, m:call("get_RequiredNum") or 1)
            end
            for id, n in pairs(all) do x.need[#x.need + 1] = { id, n } if carried(id) < n then x.ok = false end end
            table.sort(x.need, function(a, b) return a[1] < b[1] end)
            if #x.need > 0 then out[#out + 1] = x end
        end
    end
    if (bag.crafts or 0) < 8 then bag.crafts = (bag.crafts or 0) + 1 say(string.format("recipes with item %d: %d%s", e.id, #out, ok and "" or ", all that need it")) end
    return out
end
local function by_hand(x)                       -- if the game does not do it
    for _, m in ipairs(x.need) do bag.case:call("reduce(chainsaw.ItemID, System.Int32)", m[1], m[2]) end
    local left = loot.give(bag.case, x.id, x.n)
    if left < x.n then return true end
    for _, m in ipairs(x.need) do loot.give(bag.case, m[1], m[2]) end      -- no room for it: everything as it was
end
local function craft(x, e)
    if not x.ok then sound("no") return hint(C.tr("Something is missing", "Falta algo para hacerlo")) end
    local had = carried(x.id)
    local ok, r = pcall(function()
        local o = sdk.create_instance(OPERATION .. "Craft"):add_ref()
        o:call(".ctor(chainsaw.ItemCraftRecipe, chainsaw.CsInventoryController, chainsaw.CsInventoryItem, chainsaw.gui.commandmenu.CraftSlotGui.CraftMaterialVariation)", x.r, bag.case, e.s, nil)
        return apply({ o })
    end)
    if not ok then
        say("making it: " .. tostring(r))
        r = carried(x.id) > had or by_hand(x)
    end
    local n = carried(x.id) - had
    say(string.format("%s item %d (%s), %d%s", r and "made" or "did not make", x.id, name(x.id), n, ok and "" or ", by hand"))
    if not r then sound("bad") return hint(C.tr("No room in the case", "No hay lugar en el maletín")) end
    C.found = true
    sound("made")
    hint(name(x.id) .. " +" .. n)
    return true
end
---- parts of a gun: a list of what goes with it, and choosing one puts it on or takes it off
local PART = 3                                  -- ItemType
local function on_gun(part)                     -- the gun that has it
    local g = bag.case:call("getPartsEquippedID(System.Guid)", guid(part.q1, part.q2))
    return g and (g:read_qword(0) ~= 0 or g:read_qword(8) ~= 0) and g:read_qword(0) .. " " .. g:read_qword(8) or nil
end
local parts = { FILE = "re4coop_parts.json", VERSION = 1 }      -- if the game closes just after changing one, the next time they stay as they are
do
    local k = json.load_file(parts.FILE)
    if k and k.version == parts.VERSION and k.trying then
        parts.off = true
        log.info("@The parts of the guns of player 2 stay as they are this time: the game closed just after changing one.")
        json.dump_file(parts.FILE, { version = parts.VERSION })
    end
end
function parts.change()                         -- right before one
    local at = C.n
    json.dump_file(parts.FILE, { version = parts.VERSION, trying = true })
    bag.risk = function() if C.n - at > 120 then bag.risk = nil json.dump_file(parts.FILE, { version = parts.VERSION }) end end
end
local function fittings(e)
    local mine = e.kind == PART
    local out = { e = e, i = 1 }
    for _, k in ipairs(ids(bag.body:call((mine and "getPartsEquippableIDList" or "getEquippablePartsIDList") .. "(System.Guid)", guid(e.q1, e.q2)))) do
        local o = find(k)
        if o and #out < 12 then
            local part, gun = mine and e or o, mine and o or e
            out[#out + 1] = { k = #out, o = o, part = part, gun = gun, on = on_gun(part) == gun.key }
        end
    end
    say(string.format("parts for item %d: %d", e.id, #out))
    return out
end
local function fit(x)
    if parts.off then sound("no") return hint(C.tr("Not this time: the game closed when a part was changed", "Esta vez no: el juego se cerró al cambiar una pieza")) end
    local part, gun, on = guid(x.part.q1, x.part.q2), guid(x.gun.q1, x.gun.q2), on_gun(x.part)
    C.pane.clear()
    parts.change()
    quiet(function()
        if on then bag.case:call("unequipParts(System.Guid)", part) end
        if on ~= x.gun.key then bag.case:call("equipParts(System.Guid, System.Guid)", part, gun) end      -- in this order: the other way round the game does nothing
    end)
    C.found = true
    sound("equip")                              -- the same for both, as in the original
    say(string.format("part %d %s item %d: it is on %s now", x.part.id, on == x.gun.key and "taken from" or "put on", x.gun.id, tostring(on_gun(x.part))))
end
---- the D-pad: four directions with two places each
local DIRECTIONS = { [LEFT] = 0, [RIGHT] = 1, [DOWN] = 2, [UP] = 3 }    -- ShortcutDirection
local function place_of(way, k)                 -- what is there
    local i = bag.case:call("getShortcutInfo(chainsaw.EquipType, chainsaw.ShortcutType, chainsaw.ShortcutDirection)", 0, k, way)
    local id = i and i:read_dword(0x2C) or -1
    return id ~= 0xFFFFFFFF and id > 0 and { id = id, key = i:read_qword(0x10) .. " " .. i:read_qword(0x18), n = i:read_dword(0x30) } or nil
end
local function wheel(e)
    local g = guid(e.q1, e.q2)
    local way, k = bag.case:call("getRegisteredShortcutDirection(System.Guid)", g), bag.case:call("getRegisteredShortcutType(System.Guid)", g)
    return { e = e, way = way and way >= 0 and way <= 3 and way or 3, k = k == 2 and 2 or 0 }
end
local function register(w)
    bag.case:call("regist(System.Guid, chainsaw.EquipType, chainsaw.ShortcutType, chainsaw.ShortcutDirection)", guid(w.e.q1, w.e.q2), 0, w.k, w.way)
    C.found = true
    sound("yes")
    local p = place_of(w.way, w.k)
    say(string.format("item %d in place %d %d of the D-pad: it has %s", w.e.id, w.way, w.k, tostring(p and p.id)))
end
---- how its player has it: each time player 2 comes back its case is filled again with a copy of the one of player 1, so
-- where things are, the D-pad, the parts, what is loaded and what is in hand are noted before and put back after
do
local THING = "%d %d %d %d %d %d %d %d %d %d %d %d"     -- item, how many, row, column, turned, identifier (2), loaded, wear, gun it is on, its identifier (2)
local function words(s) local out = {} for w in tostring(s):gmatch("%S+") do out[#out + 1] = math.tointeger(tonumber(w)) or 0 end return out end
local function in_slot(i)                       -- what its player has in the slot of guns (0) or of knives (1)
    local e = entry(bag.body, IN_HAND, i)
    return e and find(e:read_qword(0x10) .. " " .. e:read_qword(0x18)) or nil
end
function bag.key_of(x) local v = words(x) return v[1] or 0, (v[6] or 0) .. " " .. (v[7] or 0) end
function bag.layout()                           -- as lines of numbers, which is how it is kept in the file
    local plan, move = bag.plan, bag.move
    bag.plan, bag.move = nil, nil               -- for the game, what is being moved is still in its place
    local ok, l = pcall(function()
        if not bag.read() then return nil end
        local l = { things = {}, pad = {}, hand = {}, gone = {} }
        for i, e in ipairs(bag.list) do
            local g = e.kind == PART and find(on_gun(e) or "") or { id = 0, q1 = 0, q2 = 0 }
            l.things[i] = THING:format(e.id, e.n, e.r, e.c, e.turned and 1 or 0, e.q1, e.q2, e.ammo or -1, e.edge and e.item:call("get_CurrentDurability") or -1, g.id, g.q1, g.q2)
        end
        for way = 0, 3 do for k = 0, 2, 2 do
            local p = place_of(way, k)
            if p then l.pad[#l.pad + 1] = string.format("%d %d %d %s", way, k, p.id, p.key) end
        end end
        for i = 0, 1 do local e = in_slot(i) l.hand[i + 1] = e and e.id .. " " .. e.key or "0" end
        for k in pairs(bag.gone) do l.gone[#l.gone + 1] = k end
        return l
    end)
    bag.plan, bag.move = plan, move
    if plan or move then bag.read() end
    if not ok then error(l, 0) end
    return l
end
local function then_and_now(l)                  -- each thing of now with what it was then: the same one, another pile like it, or one of its kind
    local left, was = {}, {}
    for i, x in ipairs(l.things or {}) do
        local v = words(x)
        left[i] = { id = v[1], n = v[2], r = v[3], c = v[4], turned = v[5] == 1, key = v[6] .. " " .. v[7], ammo = v[8], edge = v[9], on = v[10] > 0 and { id = v[10], key = v[11] .. " " .. v[12] } or nil }
    end
    for pass = 1, 3 do for _, e in ipairs(bag.list) do
        for i, p in ipairs(was[e.key] and {} or left) do
            if p.id == e.id and (p.key == e.key or pass == 2 and p.n == e.n or pass == 3) then
                was[e.key] = table.remove(left, i)
                break
            end
        end
    end end
    return was
end
local function now(id, key, was)                -- the thing that was that one
    local e = find(key)
    if e and e.id == id then return e end
    for _, o in ipairs(bag.list) do if was[o.key] and was[o.key].key == key and o.id == id then return o end end
    for _, o in ipairs(bag.list) do if o.id == id then return o end end
end
function bag.hands(l)                           -- before its amounts: what it had in hand, and out with what it had thrown away
    if not bag.read() then return end
    local was, out, n = then_and_now(l), {}, 0
    for i = 0, 1 do
        local v, y = words(l.hand and l.hand[i + 1] or ""), entry(bag.body, NEXT_EQUIP, i)
        local e = v[3] and y and now(v[1], v[2] .. " " .. v[3], was)
        if e and e ~= in_slot(i) and (i == 0 and e.kind == GUN or i == 1 and close_combat(e)) then
            y:write_qword(0x10, e.q1) y:write_qword(0x18, e.q2) y:write_dword(APPLY, EQUIP)
            bag.body:call("applyEquipInfo(chainsaw.EquipType)", i)
            out[#out + 1] = tostring(e.id)
        end
    end
    bag.gone = {}
    for _, k in ipairs(l.gone or {}) do
        local e = find(k)
        bag.gone[k] = true
        if e and e ~= in_slot(0) and e ~= in_slot(1) then
            quiet(function() bag.body:call("remove(System.Guid)", guid(e.q1, e.q2)) end)
            n = n + 1
        end
    end
    say(string.format("back in hand: %s; thrown away before: %d", #out > 0 and table.concat(out, ", ") or "the same as player 1", n))
end
function bag.arrange(l)                         -- everything where it was. What was not there goes where there is room, and if there is none nothing is moved
    if not bag.read() then return end
    local was, busy, to, rest = then_and_now(l), {}, {}, {}
    local function put(e, r, c, turned)
        local w, h = e.w, e.h
        if turned ~= e.turned then w, h = h, w end
        if r < 0 or c < 0 or r + h > bag.rows or c + w > bag.cols then return false end
        for i = r, r + h - 1 do for k = c, c + w - 1 do if busy[i * 100 + k] then return false end end end
        for i = r, r + h - 1 do for k = c, c + w - 1 do busy[i * 100 + k] = true end end
        to[e.key] = { r, c, turned }
        return true
    end
    for _, e in ipairs(bag.list) do
        local p = was[e.key]
        if not p or not put(e, p.r, p.c, p.turned) then rest[#rest + 1] = e end
    end
    table.sort(rest, function(a, b) if a.w * a.h ~= b.w * b.h then return a.w * a.h > b.w * b.h end return a.key < b.key end)      -- the big ones first
    for _, e in ipairs(rest) do
        local done = put(e, e.r, e.c, e.turned)
        for _, turned in ipairs({ e.turned, not e.turned }) do
            for r = 0, bag.rows - 1 do for c = 0, bag.cols - 1 do done = done or put(e, r, c, turned) end end
        end
        if not done then return say("its case cannot be arranged as it was: there is no room for item " .. e.id) end
    end
    local list = {}
    for _, e in ipairs(bag.list) do
        local p = to[e.key]
        if p[1] ~= e.r or p[2] ~= e.c or p[3] ~= e.turned then list[#list + 1] = operation("Move", e, p[1], p[2], p[3]) end
    end
    local ok = #list == 0 or apply(list)
    say(string.format("arranged as it was: %d of %d things moved%s", #list, #bag.list, ok and "" or ", but the game did not take it"))
    bag.read()
end
local function part(l, what, f)                 -- one that does not work does not stop the others
    local ok, n = pcall(f)
    l[#l + 1] = what .. " " .. (ok and tostring(n) or "ERR " .. tostring(n))
end
function bag.settle(l)                          -- the rest, once everything is in the case
    bag.arrange(l)
    local was, told = then_and_now(l), {}
    part(told, "parts", function()
        if parts.off then return "as they were" end
        local off, on = {}, {}
        for _, e in ipairs(bag.list) do
            local p = e.kind == PART and was[e.key]
            if p then
                local g, has = p.on and now(p.on.id, p.on.key, was), on_gun(e)
                if has ~= (g and g.key) then
                    if has then off[#off + 1] = e end
                    if g then on[#on + 1] = { e, g } end
                end
            end
        end
        if #off + #on == 0 then return 0 end
        parts.change()
        quiet(function()
            for _, e in ipairs(off) do bag.case:call("unequipParts(System.Guid)", guid(e.q1, e.q2)) end
            for _, x in ipairs(on) do bag.case:call("equipParts(System.Guid, System.Guid)", guid(x[1].q1, x[1].q2), guid(x[2].q1, x[2].q2)) end
        end)
        return #off + #on
    end)
    part(told, "loaded or worn", function()     -- a knife that player 1 had repaired stays repaired: player 2 cannot go to the merchant
        local n = 0
        for _, e in ipairs(bag.list) do
            local p = was[e.key]
            if p and p.key == e.key then
                if e.kind == GUN and p.ammo >= 0 and p.ammo ~= e.ammo and p.ammo <= e.full then e.item:call("forceSetAmmoCount(System.Int32)", p.ammo) n = n + 1 end
                if e.edge and p.edge > (e.item:call("get_CurrentDurability") or 0) then e.item:call("setDurability(System.Int32)", p.edge) n = n + 1 end
            end
        end
        if n > 0 then bag.body:call("updateReloadInfos()") end
        return n
    end)
    part(told, "D-pad", function()
        local want, n = {}, 0
        for _, x in ipairs(l.pad) do
            local v = words(x)                  -- direction, place, item, identifier (2)
            local e = now(v[3], v[4] .. " " .. v[5], was)
            if e or FEW[v[3]] then want[v[1] * 10 + v[2]] = { id = v[3], q1 = e and e.q1 or 0, q2 = e and e.q2 or 0, n = FEW[v[3]] and carried(v[3]) or 1 } end
        end
        for way = 0, 3 do for k = 0, 2, 2 do
            local w, p = want[way * 10 + k], place_of(way, k)
            if w and (not p or p.id ~= w.id or p.key ~= w.q1 .. " " .. w.q2) then
                local d = sdk.create_instance("chainsaw.InventoryShortcutSaveData"):add_ref()      -- as when the game loads them
                d:write_qword(0x10, w.q1) d:write_qword(0x18, w.q2)
                for i, v in ipairs({ 0, k, way, w.id, w.n }) do d:write_dword(0x1C + i * 4, v) end
                bag.body:call("loadShortcutInfo(chainsaw.InventoryShortcutSaveData)", d)
                n = n + 1
            elseif not w and p and was[p.key] then
                bag.case:call("unregist(chainsaw.EquipType, chainsaw.ShortcutType, chainsaw.ShortcutDirection)", 0, k, way)
                n = n + 1
            end
        end end
        local e = in_slot(0)
        if e then steer(e) end
        return n
    end)
    say("as its player had it, changed: " .. table.concat(told, ", "))
end
end
---- the options: which ones each thing has, when they can be chosen and how they are called is up to the game
local USE, EQUIP_IT, UNEQUIP, PARTS, WHEEL, CRAFT, LOOK, DISCARD, GIVE = 0, 1, 2, 3, 6, 7, 8, 10, 12       -- ItemCommandType; the last one is ours (C.gift)
local WORDS = { [USE] = "Use", [EQUIP_IT] = "Equip", [UNEQUIP] = "Unequip", [PARTS] = "Attach Parts", [WHEEL] = "Set Shortcut", [CRAFT] = "Craft", [LOOK] = "Examine", [DISCARD] = "Discard" }
local ORDER = { [USE] = 1, [EQUIP_IT] = 2, [UNEQUIP] = 3, [CRAFT] = 4, [PARTS] = 5, [WHEEL] = 6, [LOOK] = 7, [DISCARD] = 8 }
local WHY = { [USE] = { "Health is full", "La vida ya está completa" }, [EQUIP_IT] = { "It is broken", "Está roto" }, [CRAFT] = { "No recipe for it yet", "Todavía no hay una receta" }, [PARTS] = { "Nothing in the case goes with it", "En el maletín no hay nada que le vaya" }, [GIVE] = { "No room in the other case", "No hay lugar en el otro maletín" } }
local function why(k) return C.tr(table.unpack(WHY[k] or { "Not now", "Ahora no" })) end
local COMMANDS = sdk.find_type_definition("chainsaw.ItemCommandEnumExtension")
local function word(k)
    if k == GIVE then return C.gift.called(1) end
    local key = "option " .. k
    if bag.texts[key] then return bag.texts[key] end
    local ok, v = pcall(function() return sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)"):call(nil, COMMANDS:get_method("getMsgId(chainsaw.ItemCommandType)"):call(nil, k)) end)
    local s = ok and v and tostring(v):gsub("<[^>]*>", ""):gsub("%s+", " ") or ""
    if s == "" then s = WORDS[k] say(string.format("no word for option %d: %s", k, ok and "empty" or tostring(v))) end
    bag.texts[key] = s
    return s
end
local function rank(k)
    if k == GIVE then return rank(LOOK) + 0.5 end
    if not bag.ranks[k] then
        local ok, v = pcall(function() return single("chainsaw.InventoryManager"):call("getCommandMenuPriority(chainsaw.ItemCommandType)", k) end)
        bag.ranks[k] = ok and type(v) == "number" and v or 1000 + ORDER[k]
    end
    return bag.ranks[k]
end
local ASK = "chainsaw.InventoryManager.GetCommandMenuArgs"
local function by_game(e)                       -- option, and whether it can be chosen now
    local a = sdk.create_instance(ASK):add_ref()
    a:call(".ctor()")
    a:set_field("InventoryController", bag.case)
    a:set_field("UniqueInventoryController", keys_of())
    a:write_dword(0x20, 0) a:write_dword(0x24, e.r) a:write_dword(0x28, e.c)
    a:set_field("Item", e.item)
    local d = single("chainsaw.InventoryManager"):call("getItemCommandMenu(" .. ASK .. ")", a)
    if not d then error("no answer", 0) end
    local out, n = {}, 0
    for k = 0, 15 do if d:call("ContainsKey(chainsaw.ItemCommandType)", k) == true then out[k], n = d:call("get_Item(chainsaw.ItemCommandType)", k) == true, n + 1 end end
    if n == 0 then error("no options", 0) end
    return out
end
local function by_rules(e)                      -- the same, if it does not answer
    local out = { [LOOK] = true, [DISCARD] = true }
    if e.kind == GUN or close_combat(e) then
        out[e.slot and UNEQUIP or EQUIP_IT] = true
        if not FEW[e.id] then out[WHEEL] = true end
        if e.kind == GUN and #fittings(e) > 0 then out[PARTS] = true end
    elseif e.kind == THROWN then if not e.slot then out[EQUIP_IT] = true end
    elseif e.kind == PART then out[PARTS] = #fittings(e) > 0
    elseif loot.worth(e.item, 1) > 0 or select(2, loot.worth(e.item, 1)) then out[USE] = C.two.hp:call("get_CurrentHitPoint") < C.two.hp:call("get_DefaultHitPoint") or select(2, loot.worth(e.item, 1)) and true or false end
    if e.kind ~= GUN and not close_combat(e) and e.kind ~= PART and #recipes(e) > 0 then out[CRAFT] = true end
    return out
end
local ACTS = { [USE] = use, [EQUIP_IT] = equip, [UNEQUIP] = unequip,
    [PARTS] = function(e) local l = fittings(e) if #l > 0 then bag.parts = l else hint(why(PARTS)) end end,
    [WHEEL] = function(e) bag.wheel = wheel(e) end,
    [CRAFT] = function(e) local l = recipes(e) if #l > 0 then bag.recipes = l else hint(why(CRAFT)) end end,
    [LOOK] = function(e) bag.look = { e = e, key = e.key, yaw = 0, pitch = 0, near = 1, at = C.n } end,
    [DISCARD] = function(e) bag.ask = { e = e, i = 2, at = C.n } end,           -- 1 is yes and 2 is no, which is the one it starts from
    [GIVE] = function(e, o)
        local n = C.gift.hand(1, e.id, min(o.n, e.n))
        if n <= 0 then sound("bad") return hint(why(GIVE)) end
        quiet(function()
            if n >= e.n then bag.body:call("remove(System.Guid)", guid(e.q1, e.q2)) else bag.case:call("reduce(System.Guid, System.Int32)", guid(e.q1, e.q2), n) end
        end)
        hint(name(e.id) .. " -" .. n)
        if n >= e.n and e.slot then let_go(e) end
    end }
local function options(e, at)                   -- at: the one to start from
    local ok, can = pcall(by_game, e)
    if not ok then
        bag.guess = (bag.guess or 0) + 1
        if bag.guess <= 3 then say("options of the game: " .. tostring(can)) end
        can = by_rules(e)
    end
    if e.slot and not e.held and can[UNEQUIP] ~= nil then can[EQUIP_IT] = true end      -- its slot has it, but the hand has something else
    if C.gift then can[GIVE] = C.gift.can(1, e.item, can[DISCARD]) end
    local out, other = { e = e, i = 1 }, ""
    for k, on in pairs(can) do if ACTS[k] then out[#out + 1] = { word(k), ACTS[k], on, k } else other = other .. " " .. k end end
    table.sort(out, function(a, b) if rank(a[4]) ~= rank(b[4]) then return rank(a[4]) < rank(b[4]) end return a[4] < b[4] end)
    for i = #out, 1, -1 do if out[i][3] then out.i = i end end
    for i, o in ipairs(out) do
        if o[4] == at then out.i = i end
        if o[4] == GIVE then o.n = e.n end      -- all of them, as the game does when something is sold
    end
    bag.listed = (bag.listed or 0) + 1
    if bag.listed <= 16 then
        local s = {}
        for i, o in ipairs(out) do s[i] = string.format("%s (%d, %s)%s", o[1], o[4], tostring(rank(o[4])), o[3] and "" or " not now") end
        say(string.format("options of item %d, kind %d%s: %s%s", e.id, e.kind, ok and "" or ", by our rules", table.concat(s, ", "), other ~= "" and "; left out" .. other or ""))
    end
    return out
end
---- moving things
local function free(e, r, c, w, h)              -- what is in the way of it there: nothing, one thing, or false
    if r < 0 or c < 0 or r + h > bag.rows or c + w > bag.cols then return false end
    local one
    for i = r, r + h - 1 do for k = c, c + w - 1 do
        local o = bag.at[i * 100 + k]
        if o and o.key ~= e.key then if one and one ~= o then return false end one = o end
    end end
    return true, one
end
local function feeds(a, g)                      -- if that is the ammunition of that gun: how many it can still take
    if not a or not g or a.kind ~= AMMO or g.kind ~= GUN or g.item:call("get_CurrentAmmo") ~= a.id then return nil end
    return max(0, (g.item:call("getReloadableCount") or 0) - (bag.plan and bag.plan.load[g.key] or 0))
end
function bag.fits()                             -- can what is being moved be put here? over one thing, they are joined or they change places
    local m = bag.move
    local ok, other = free(m.e, bag.r, bag.c, m.w, m.h)
    return ok and feeds(m.e, other) ~= 0
end
local function goes_on(a, g)                    -- is that a part for that gun, which it does not have yet?
    if a.kind ~= PART or g.kind ~= GUN or on_gun(a) == g.key then return false end
    for _, k in ipairs(ids(bag.body:call("getPartsEquippableIDList(System.Guid)", guid(a.q1, a.q2)))) do if k == g.key then return true end end
    return false
end
local function charge(key, k)                   -- what the game does when a gun is reloaded, without its player having to do it
    local g = find(key)
    if not g then return say("the gun to load is not there") end
    local id = g.item:call("get_CurrentAmmo")
    g.item:call("addAmmoCount(System.Int32, System.Boolean)", k, false)
    bag.body:call("updateReloadInfos()")
    local ok, e = pcall(quiet, function()
        local o = sdk.create_instance("chainsaw.Item"):add_ref()
        o:call(".ctor(chainsaw.ItemID, System.Int32)", id, k)
        bag.case:call("onReloadWeapon(chainsaw.WeaponItem, chainsaw.Item)", g.item, o)
        if g.held then head():call("get_Equipment"):call("updateGunAmmo()") end       -- it is not empty any more
    end)
    say(string.format("item %d loaded with %d of item %d: it has %s of %s%s", g.id, k, id, tostring(g.item:call("get_CurrentAmmoCount")), tostring(g.full), ok and "" or ", but " .. tostring(e)))
    hint(string.format("%s  %d / %d", name(g.id), g.item:call("get_CurrentAmmoCount") or 0, g.full))
end
local function mixes(a, b)                      -- do they make something when they are put together?
    local key = a.id .. " " .. b.id
    if bag.pairs[key] == nil then
        local ok, r = pcall(function()
            local k = sdk.create_instance("chainsaw.ItemCombineKey"):add_ref()
            k:call(".ctor(chainsaw.ItemID, chainsaw.ItemID)", a.id, b.id)
            return single("chainsaw.ItemManager"):call("get_ItemDefinitionManager"):call("existsCombineDefinition(chainsaw.ItemCombineKey)", k) == true
        end)
        if not ok then say("putting them together: " .. tostring(r)) end
        bag.pairs[key] = ok and r
    end
    return bag.pairs[key]
end
local function commit(p, what)                  -- what was done with things in the hand, once it is empty
    bag.plan, bag.move = nil, nil
    local list = {}
    local ok, r = pcall(function()
        for i, o in ipairs(p.ops) do list[i] = operation(table.unpack(o, 1, 6)) end
        return apply(list)
    end)
    if ok and r and next(p.load) then           -- the ammunition has left its box: now it is in the gun
        bag.read()
        for key, k in pairs(p.load) do try("loading a gun of player 2", charge, key, k) end
    end
    if not ok and #p.ops == 1 and p.ops[1][1] == "Move" then           -- the simple way
        local o = p.ops[1]
        say("moving: " .. tostring(r))
        r = bag.body:call("move(System.Guid, chainsaw.InventorySlotType, chainsaw.CsSlotIndex, chainsaw.ItemDirection)", guid(o[2].q1, o[2].q2), 0, index(o[3], o[4]), o[5] and 1 or 0)
        ok = true
    end
    if ok and r then C.found = what ~= "put" or C.found sound(what) else sound("bad") hint(C.tr("That cannot be done", "Eso no se puede hacer")) end
    bag.moves = (bag.moves or 0) + 1
    if bag.moves <= 24 then
        local s = {}
        for i, o in ipairs(p.ops) do s[i] = string.format("%s item %d %s", o[1], o[2].id, type(o[3]) == "table" and "with " .. o[3].id or table.concat({ tostring(o[3]), tostring(o[4]), tostring(o[5]) }, " ")) end
        say(string.format("%s: %s", table.concat(s, "; "), ok and tostring(r) or "ERR " .. tostring(r)))
    end
    bag.read()
end
local function put(m)                           -- as in the case of player 1
    local e = m.e
    local ok, other = free(e, bag.r, bag.c, m.w, m.h)
    if not ok then sound("bad") return hint(C.tr("It does not fit", "Ahí no entra")) end
    if not other and not bag.plan and e.r == bag.r and e.c == bag.c and e.turned == m.turned then       -- back where it was
        bag.move = nil
        sound("put")
        return bag.read()
    end
    local p = bag.plan or { ops = {}, at = {}, n = {}, load = {} }
    local function op(...) p.ops[#p.ops + 1] = { ... } end
    local room = feeds(e, other)
    if room == 0 then sound("bad") return hint(C.tr("It is fully loaded", "Ya está llena")) end
    if room then                                -- ammunition over its gun: it goes in, and the rest is left where it was
        local k = min(e.n, room)
        op("ChangeCount", e, e.n - k)
        p.load[other.key] = (p.load[other.key] or 0) + k
        if k == e.n or not bag.plan then return commit(p, "join") end
        p.n[e.key] = e.n - k                    -- its place has something else now, so the rest stays in the hand
        sound("join")
        return bag.read()
    end
    if other and mixes(e, other) then op("Combine", e, other) return commit(p, "join") end
    if other and goes_on(e, other) then         -- a part over a gun it goes with: it is put on, and is left where it was
        fit({ part = e, gun = other })
        if not bag.plan then bag.move = nil end
        return bag.read()
    end
    if other and other.id == e.id and other.n < other.most then         -- the same thing: one pile
        local k = min(e.n, other.most - other.n)
        op("ChangeCount", other, other.n + k) op("ChangeCount", e, e.n - k)
        if k == e.n then return commit(p, "join") end
        p.n[other.key], p.n[e.key], bag.plan = other.n + k, e.n - k, p   -- the rest stays in the hand
        sound("join")
        return bag.read()
    end
    op("Move", e, bag.r, bag.c, m.turned)
    if not other then return commit(p, "put") end
    p.at[e.key], p.at[other.key], bag.plan = { r = bag.r, c = bag.c, w = m.w, h = m.h, turned = m.turned }, nil, p      -- they change places: the other one is in the hand now
    bag.move = { e = other, key = other.key, w = other.w, h = other.h, turned = other.turned }
    bag.r, bag.c = max(0, min(bag.rows - other.h, bag.r)), max(0, min(bag.cols - other.w, bag.c))
    sound("join")
    bag.read()
end
---- the buttons
local SUBS = { "ask", "look", "wheel", "parts", "recipes", "menu" }      -- what can be open over the case
local function go(dx, dy)
    local r, c = bag.r, bag.c
    if bag.move then
        r, c = max(0, min(bag.rows - bag.move.h, r + dy)), max(0, min(bag.cols - bag.move.w, c + dx))
    else
        local e = under()                       -- from the edge of the thing it is on
        if e then
            if dx > 0 then c = e.c + e.w - 1 elseif dx < 0 then c = e.c end
            if dy > 0 then r = e.r + e.h - 1 elseif dy < 0 then r = e.r end
        end
        r, c = r + dy, c + dx
        if r < 0 or c < 0 or r >= bag.rows or c >= bag.cols then return end
    end
    if r ~= bag.r or c ~= bag.c then sound("slide") end
    bag.r, bag.c = r, c
end
local function back_to(s, k) sound("back") bag.menu = options(s.e, k) end        -- from what an option opened to the options
local function choose(l, dy)                    -- up and down a list; what cannot be chosen now is passed over, as in the original
    if dy == 0 or #l < 2 then return end
    local i = l.i
    repeat i = (i - 1 + dy) % #l + 1 until i == l.i or l[i][3] ~= false
    if i == l.i then return end
    l.i, l.since = i, nil
    sound("slide")
end
local function pick_up(e) bag.move = { e = e, key = e.key, w = e.w, h = e.h, turned = e.turned } end
function bag.input(b, down, x, y, rx, ry)
    if not bag.on then return end
    local d = b & 15                            -- the D-pad, or the left stick
    if d == 0 and max(abs(x), abs(y)) > 0.55 then d = abs(x) > abs(y) and (x > 0 and RIGHT or LEFT) or (y > 0 and UP or DOWN) end
    local now, dx, dy, fresh = os.clock(), 0, 0, d ~= 0 and d ~= bag.dir
    if d ~= 0 and (fresh or now > bag.next) then
        bag.next = now + (fresh and 0.35 or 0.09)
        dx, dy = (d & RIGHT ~= 0 and 1 or 0) - (d & LEFT ~= 0 and 1 or 0), (d & DOWN ~= 0 and 1 or 0) - (d & UP ~= 0 and 1 or 0)
        if dx ~= 0 then dy = 0 end
    end
    bag.dir = d
    local yes, no = down & X ~= 0, down & O ~= 0
    local stick                                 -- one of the two, when it is let go: both together are for the menu
    if down & (L3 | R3) ~= 0 then bag.stick = b & (L3 | R3) if bag.stick == L3 | R3 then bag.stick = nil end end
    if bag.stick and b & (L3 | R3) == 0 then stick, bag.stick, down = bag.stick, nil, down | bag.stick << 32 end
    if down ~= 0 then                           -- what is in the case may have changed since: never act on what was there before
        if not bag.read() then return bag.close("it cannot be read") end
        for _, k in ipairs(SUBS) do
            local s = bag[k]
            local e = s and find(s.e.key)
            if e then s.e = e elseif s then bag[k] = nil end
        end
    end
    if bag.ask then
        local s = bag.ask
        local to = dy == 0 and s.i or s.loop and 3 - s.i or dy < 0 and 1 or 2
        if to ~= s.i then
            s.i = to
            if not C.pane.up(48) then sound("ask_move") end        -- the one of the game sounds by itself
        end
        if yes and s.i == 1 then
            bag.ask = nil
            quiet(function() bag.body:call("remove(System.Guid)", guid(s.e.q1, s.e.q2)) end)
            C.found = true
            sound("off")
            say(string.format("item %d (%s) thrown away%s", s.e.id, name(s.e.id), s.e.slot and ", it was in its slot" or ""))
            if (loot.name(s.e.id) or "Knife") == "Knife" then bag.gone[s.e.key] = true end      -- the next copy of the case of player 1 would bring it back
            if s.e.slot then let_go(s.e) end
            bag.read()
        elseif yes or no then bag.ask = nil back_to(s, DISCARD) end
        return
    end
    if bag.look then
        local s = bag.look
        local dt = min(0.05, now - (s.t or now))
        s.t = now
        local h, v = (rx or 0) + (b & RIGHT ~= 0 and 1 or 0) - (b & LEFT ~= 0 and 1 or 0), (ry or 0) + (b & UP ~= 0 and 1 or 0) - (b & DOWN ~= 0 and 1 or 0)
        s.yaw = (s.yaw + h * 2.8 * dt) % (2 * math.pi)
        s.pitch = max(-1.5, min(1.5, s.pitch - v * 2.8 * dt))
        s.near = max(0.7, min(2, s.near * (1 + (b & 15 == 0 and y or 0) * 1.4 * dt)))
        if no then bag.look = nil back_to(s, LOOK) end
        return
    end
    if bag.wheel then
        local w = bag.wheel
        if w.done then return end               -- it closes by itself
        if fresh and DIRECTIONS[d] then
            if DIRECTIONS[d] == w.way then w.k = w.k == 0 and 2 or 0 else w.way, w.k = DIRECTIONS[d], 0 end
            sound("slide")
        end
        if yes then
            register(w)
            if C.pane.up(99) then w.done, w.v = C.n, (w.v or 0) + 1 else bag.wheel = nil end
            bag.read()
        elseif down & SQ ~= 0 and place_of(w.way, w.k) then
            bag.case:call("unregist(chainsaw.EquipType, chainsaw.ShortcutType, chainsaw.ShortcutDirection)", 0, w.k, w.way)
            w.v = (w.v or 0) + 1
            sound("off")
        elseif no then bag.wheel = nil back_to(w, WHEEL) end
        return
    end
    if bag.parts then
        local l = bag.parts
        if l.done then return end               -- it closes by itself, once it has been seen
        choose(l, dy)
        if yes then
            fit(l[l.i])
            bag.read()
            local e = find(l.e.key)
            local after = e and fittings(e) or {}
            after.i, after.done = min(l.i, #after), C.n
            bag.parts = #after > 0 and after or nil
        elseif no then bag.parts = nil back_to(l, PARTS) end
        return
    end
    if bag.recipes then
        local l = bag.recipes
        choose(l, dy)
        local p = l[l.i]
        if yes then l.since = now end
        if l.since and b & X == 0 then l.since = nil end
        hum(l.since ~= nil and p.ok and p.time > 0)
        if l.since and (not p.ok or now - l.since >= p.time) then           -- held as long as the game wants
            l.since = nil
            local had = {}
            for _, e in ipairs(bag.list) do had[e.key] = e.n end
            local made = craft(p, l.e)
            bag.read()
            if not made then return end
            bag.recipes = nil                   -- and the cursor goes to what was made, as in the original
            for _, e in ipairs(bag.list) do if e.id == p.id and e.n > (had[e.key] or 0) then bag.r, bag.c = e.r, e.c break end end
        elseif no then bag.recipes = nil back_to(l, CRAFT) end
        return
    end
    if bag.menu then
        local m = bag.menu
        choose(m, dy)
        local o = m[m.i]
        if dx ~= 0 and o and o.n and o[3] and o.n + dx >= 1 and o.n + dx <= m.e.n then
            o.n, o.way = o.n + dx, dx < 0 and 5 or 6           -- ItemCommandNumGui.RootPanelState: the arrow of that side
            sound("count")
        end
        if yes then
            if not o[3] then sound("no") return hint(why(o[4])) end
            bag.menu = nil
            if o[4] ~= EQUIP_IT and o[4] ~= UNEQUIP then sound("yes") end
            o[2](m.e, o)
            bag.read()
        elseif no then sound("back") bag.menu = nil end
        return
    end
    if dx ~= 0 or dy ~= 0 then go(dx, dy) end
    if bag.move then
        local m = bag.move
        if down & (L1 | R1) ~= 0 and m.w ~= m.h then
            m.w, m.h, m.turned = m.h, m.w, not m.turned
            go(0, 0)
        end
        if yes or down & SQ ~= 0 then put(m)
        elseif no then                          -- everything as it was before it was picked up
            bag.move, bag.plan = nil, nil
            sound("back")
            bag.read()
        end
        return
    end
    local e = under()
    if yes and e then sound("yes") bag.menu = options(e)
    elseif down & SQ ~= 0 and e then sound("hold") bag.r, bag.c = e.r, e.c pick_up(e)
    elseif stick == L3 then bag.case:call("sort()") sound("put") bag.read() say("sorted")
    elseif no or down & TRI ~= 0 then sound("back") bag.close("by its player") end
end
---- the panels of the game around it: they are told what is going on
local GUIDE = { menu = 20, parts = 20, recipes = 22, wheel = 25, ask = 3 }       -- GuideButtonType; moving 24, nothing open 18
local R_STEP, R_BEFORE, R_SLOT = 0x1E8, 0x1F4, 0x1F8        -- WeaponShortcutRegistGuiBehavior: CurrStep, PrevFocusSlot, CurrFocusSlot
local PLACE = "(chainsaw.ShortcutDirection, chainsaw.gui.ShortcutSlotGuiKind)"
local function caption(b)                       -- only what a thing is: the money and the rest are for player 1
    for _, o in ipairs({ b:get_field("_MoneyPanel") or false, b:get_field("_SpinelPanel") or false, ring.field(b, "_Ticket00InfoGui", "_RootPanel") or false, ring.field(b, "_Ticket01InfoGui", "_RootPanel") or false }) do
        if o then o:call("set_ForceInvisible", true) end
    end
    local m = b:get_field("_ModePanel")
    if m then m:call("set_Visible(System.Boolean)", true) end
    b:call("setMode(chainsaw.AcHudGuiBehavior.ModeState)", 0)
end
local HOLD = 0x28                               -- GeneralGuideGuiBehavior.OpenParam.HoldValue, of 100
local function guide_of(kind)
    return function(b)
        local p = b:get_field("_OpenParam")
        p:write_dword(0x10, kind)
        p:write_float(HOLD, 0)
        b:call("setup(chainsaw.GeneralGuideGuiBehavior.OpenParam)", p)
    end
end
local function places(w)                        -- the four directions with their two places each
    return function(b, first, t)
        local root, k = b:get_field("_RootGui"), w.k == 2 and 1 or 0
        if first or t.v ~= w.v then             -- what each one has
            t.v = w.v
            local d = bag.drawn or sdk.create_instance("chainsaw.WeaponShortcutRegistGuiBehavior.DrawParam2"):add_ref()
            bag.drawn = d
            d:set_field("InventoryController", bag.case)
            b:call("drawShortcut(chainsaw.WeaponShortcutRegistGuiBehavior.DrawParam2)", d)
            d:set_field("InventoryController", nil)
        end
        b:call("focusDirection(chainsaw.ShortcutDirection, System.Boolean)", w.way, first)
        local was = b:read_dword(R_SLOT)        -- not with its own function: that one makes controller 1 vibrate
        if was ~= k then b:write_dword(R_BEFORE, was) b:write_dword(R_SLOT, k) end
        root:call("focusSlot(chainsaw.ShortcutDirection, chainsaw.gui.ShortcutSlotGuiKind, System.Boolean)", w.way, k, first)
        if w.done and not w.played then w.played = true root:call("decideAnimPlay" .. PLACE, w.way, k) end
        if first and not t.marks then
            local list, each = {}, {}
            for _, o in ipairs(objects(root:get_field("_Slots"))) do
                local r = o:get_field("_RootPanel")
                if r then list[#list + 1] = r end
                for _, x in ipairs(objects(o:get_field("_Slots"))) do each[#each + 1] = x end
            end
            C.pane.marks(t, list, each)
        end
    end
end
local MODE, MENU, CHOICES = "updateMode(chainsaw.gui.commandmenu.CommandMenuMode)", "chainsaw.AcCommandMenuGuiBehavior.DrawMenuParam", "System.Collections.Generic.Dictionary`2<chainsaw.ItemCommandType,System.Boolean>"
local M_STEP, M_MODE, M_BEFORE, M_SLOT = 0x1E8, 0x1F0, 0x10, 0x14   -- AcCommandMenuGuiBehavior: CurrStep, CurrMode; its _ItemCommandMenuGui: PrevSelectedSlotIndex, CurrSelectedSlotIndex
local NONE = 0xFFFFFFFF
local function line_of(b, m)                    -- the option that is chosen. Not with its own function: that one makes controller 1 vibrate
    local g, to = b:get_field("_ItemCommandMenuGui"), nil
    local l, was = objects(g:get_field("_CommandGuis")), g:read_dword(M_SLOT)
    for i, o in ipairs(l) do if o:read_dword(0x10) == m[m.i][4] then to = i - 1 end end         -- ItemCommandGui.CommandType
    if not to then error("option " .. m[m.i][4] .. " is not in it", 0) end
    if to == was then return end
    if l[was + 1] then l[was + 1]:call("unfocus()") end
    g:write_dword(M_BEFORE, was) g:write_dword(M_SLOT, to)
    l[to + 1]:call("focus()")
end
local function amount(b, o)                     -- how many would be given. Not with its own function either
    if not o.n or o.n == o.told then return end
    local l = C.gift.line(b)
    if not l then return end
    if l:read_dword(0x18) ~= o.n then           -- ItemCommandGui.CurrSelectedCount
        l:write_dword(0x18, o.n)
        if o.way then l:get_field("_ItemCommandNumGui"):call("setState(chainsaw.gui.commandmenu.ItemCommandNumGui.RootPanelState)", o.way) end
        l:call("refreshNumPanel()")
    end
    o.told = o.n
end
local function drawn(b, t, e, list)             -- the options of a thing, by the thing
    local d, p = sdk.create_instance(CHOICES):add_ref(), sdk.create_instance(MENU):add_ref()
    d:call(".ctor()") p:call(".ctor()")
    for _, o in ipairs(list) do d:call("Add(chainsaw.ItemCommandType, System.Boolean)", o[4], o[3] and true or false) end
    if b:read_dword(M_MODE) ~= 0 then b:call(MODE, 0) end
    p:write_dword(0x10, 1) p:write_dword(0x14, C.pane.stand.use(t, 1, #list, e))
    p:set_field("Item", e.item) p:set_field("Menu", d)
    b:get_field("_ItemCommandMenuGui"):write_dword(M_SLOT, NONE)         -- so that nothing sounds
    if C.gift then C.gift.list = addr(d) end
    local ok, why_not = pcall(b.call, b, "drawMenu(" .. MENU .. ")", p)
    if C.gift then C.gift.list = nil end
    if not ok then error(why_not, 0) end
    if not t.turned then
        local q
        t.turned, q = C.model.turned(t.t)
        say(string.format("the options look at the camera turned %.3f %.3f %.3f %.3f", q[1], q[2], q[3], q[4]))
    end
    t.of, t.paper = e.key, p
end
-- The same panel has two lists: what can be made with a thing, and the parts that go with it. They are filled as the game
-- does it, and the one that is chosen is told as if none had been before: otherwise controller 1 vibrates.
local LIST_OF = { [2] = "_CraftListGui", [3] = "_PartsListGui" }
local ROWS, ROW_COUNT, SEEN_ROWS, SCROLL = 0x1D0, 0x1D8, 0x18, 0x28         -- of via.gui.ScrollList: its lines, how many; VisibleSlotNum and _ScrollList of both lists
local PARTS_OF, PART_OF = "chainsaw.gui.commandmenu.PartsListGui.", "System.Collections.Generic.List`1<chainsaw.gui.commandmenu.PartsListGui.SetupInfo>"
local function listed(b, t, m, k)
    local g = b:get_field(LIST_OF[k])
    local s = g and node(g, SCROLL)
    if not s or s:read_qword(ROWS) == 0 or s:read_dword(ROW_COUNT) == 0 then error("it has no lines", 0) end
    if t.of ~= m.e.key then drawn(b, t, m.e, { { "", nil, true, LOOK } }) end               -- where it goes comes from there
    local p
    if k == 2 then
        p = sdk.create_instance("chainsaw.gui.commandmenu.CraftListGui.SetupParam"):add_ref()
        p:call(".ctor()")
        p:set_field("DrawInfo", m.info)
        b:call("setupCraftList(chainsaw.gui.commandmenu.CraftListGui.SetupParam)", p)
    else
        local l = sdk.create_instance(PART_OF):add_ref()
        l:call(".ctor()")
        for _, x in ipairs(m) do
            local i = sdk.create_instance(PARTS_OF .. "SetupInfo"):add_ref()
            i:call(".ctor()")
            i:write_qword(0x10, x.o.q1) i:write_qword(0x18, x.o.q2) i:write_dword(0x20, x.o.id) i:write_byte(0x24, x.on and 1 or 0)
            l:call("Add(" .. PARTS_OF .. "SetupInfo)", i)
        end
        p = sdk.create_instance(PARTS_OF .. "SetupParam"):add_ref()
        p:call(".ctor()")
        p:set_field("Infos", l)
        g:call("setup(" .. PARTS_OF .. "SetupParam)", p)
    end
    local n, was = g:read_dword(SEEN_ROWS), b:read_dword(M_MODE)
    if n < 1 or n > 12 then error(string.format("it has %d lines for %d", n, #m), 0) end
    if was == k and n ~= t.lines then b:call(MODE, 0) was = 0 end           -- as tall as it has to be
    local side = C.pane.stand.use(t, k, n, m.e)
    if was ~= k then
        b:get_field("_ModeSwitchPanelGui"):call("setStatePattern(System.UInt32)", side)
        b:call(MODE, k)
        t.came = C.n
    end
    t.sheet, t.rate, t.list, t.scroll = p, nil, k, s
    if not t["told" .. k] then t["told" .. k] = true say(string.format("the list %d of the game has %d lines, %d of them seen, side %d", k, #m, n, side)) end
end
local function row_of(b, m, k)
    local g, to = b:get_field(LIST_OF[k]), m[m.i].k
    if g:read_dword(M_SLOT) == to then return end
    g:write_dword(M_SLOT, NONE)
    g:call("selectSlot(System.Int32)", to)
end
local function choices(m, k)                    -- the options of a thing, or the list that one of them opens; without them it waits out of sight
    return function(b, first, t)
        if first then t.menu, t.left, t.of = nil, nil, nil end
        if m and k > 1 then
            C.pane.first(k)
            local ok, e = pcall(function()
                if t.menu ~= m then listed(b, t, m, k) end
                row_of(b, m, k)
            end)
            if ok then t.menu, t.idle = m, nil return end
            C.pane.miss(k, e)
            m.bad, m = true, nil
        end
        if not m then
            if t.menu then t.menu, t.left = nil, C.n end
            t.idle = true
            return b:call(MODE, 0)
        end
        if t.menu ~= m then
            drawn(b, t, m.e, m)
            t.menu, t.idle, t.came, t.list = m, nil, C.n, nil
            for _, o in ipairs(m) do o.told, o.way = nil, nil end
        end
        line_of(b, m)
        amount(b, m[m.i])
    end
end
-- Before something is thrown away the game asks. Its question is told as the game tells it, and which of the two answers
-- is lit is told from here: by itself it would listen to controller 1.
local ASKED, WORDS, TEXTS = "chainsaw.GeneralDialogGuiBehavior.OpenParam", 0x10F51E28, "System.Collections.Generic.List`1<System.String>"      -- and where the game keeps which text it is
local Q_STEP, Q_LINES, Q_LINE = 0x1E8, 0x1D8, 0x1F8         -- its CurrStep, 2 when it is waiting for an answer; of via.gui.ScrollList: how many lines, the one that is lit
local function wording()
    local ok, s = pcall(function()
        local a, b = C.fixed(bag.case, WORDS), C.fixed(bag.case, WORDS + 8)
        if a == 0 and b == 0 then error("the game has no text for it", 0) end
        return sdk.find_type_definition("chainsaw.MessageManager"):get_method("getMessage(System.Guid, System.Boolean)"):call(nil, guid(a, b), false)
    end)
    if ok and type(s) == "string" and #s > 3 then return s end
    if not bag.unworded then bag.unworded = true say("the text of the question: " .. tostring(s)) end
    return C.tr("Discarded items cannot be recovered.\n\nDiscard item?", "Los objetos descartados no se pueden recuperar.\n\n¿Descartar objeto?")
end
local function question(a)
    return function(b, first, t)
        local l = b:get_field("_ScrollList")
        if first or t.of ~= a then
            local p, s = sdk.create_instance(ASKED):add_ref(), sdk.create_instance(TEXTS):add_ref()
            p:call(".ctor()") s:call(".ctor()")
            s:call("Add(System.String)", wording())
            p:write_dword(0x10, 1) p:write_dword(0x40, a.i - 1)         -- LayoutType: yes and no; DefaultCursor
            p:set_field("Messages", s)
            b:call("recieveGuiParam(" .. ASKED .. ")", p)
            local step, n = b:read_dword(Q_STEP), l and l:read_dword(Q_LINES) or 0
            if step ~= 2 or n ~= 2 then error(string.format("it does not ask: step %d, %d lines", step, n), 0) end
            t.of, t.paper, a.loop = a, { p, s }, l:call("get_Loop") == true
            if not t.told_of then t.told_of = true say(string.format("the question of the game: line %d lit, goes round %s", l:read_dword(Q_LINE), tostring(a.loop))) end
        end
        if l:read_dword(Q_LINE) ~= a.i - 1 then l:call("setSelectedIndex(System.Int32, System.Boolean)", a.i - 1, false) end
    end
end
local function shown()                          -- what that panel has to show now, and in which of its ways
    local m, k = bag.menu or bag.recipes or bag.parts, bag.menu and 1 or bag.recipes and 2 or 3
    if not m or m.bad or not C.pane.can(k) or k == 2 and not m.info then return nil, 0 end
    return m, k
end
local GENERATE = "generateItem(chainsaw.ItemID, System.Int32, System.Int32, chainsaw.ItemID, System.Int32, System.Boolean)"
local function sample(id)                       -- what a recipe gives, as a thing that can be described
    bag.samples = bag.samples or {}
    if bag.samples[id] == nil then
        local ok, o = pcall(function() return sdk.find_type_definition("chainsaw.ChainsawGuiUtil"):get_method(GENERATE):call(nil, id, 1, -1, -1, 0, false) end)
        bag.samples[id] = ok and o and o:add_ref() or false
        if not bag.samples[id] then say(string.format("no description for item %d: %s", id, tostring(o))) end
    end
    return bag.samples[id] or nil
end
local function gauge(m)                         -- how much is left to hold: on the line of the list and on its button
    local rate = m.since and m[m.i].time > 0 and min(1, (os.clock() - m.since) / m[m.i].time) or 0
    if rate == (m.rate or 0) then return end
    m.rate = rate
    local t, g = C.pane.list[22], C.pane.list[51]
    if t and t.menu == m and C.pane.up(22) then t.b:call("setCraftGauge(System.Single)", rate) end
    if g and g.b and C.pane.up(51) then
        local p = g.b:get_field("_OpenParam")
        p:write_float(HOLD, rate * 100)
        g.b:call("applyHoldValue(chainsaw.GeneralGuideGuiBehavior.OpenParam)", p)
    end
end
local function around()
    local p, w, e, kind = C.pane, bag.wheel, bag.move and bag.move.e or under(), bag.move and 24 or 18
    for _, k in ipairs(SUBS) do if bag[k] then kind = GUIDE[k] or nil break end end
    local l = bag.recipes
    local item, key = e and e.item or nil, e and e.key or ""
    if l and not bag.menu and sample(l[l.i].id) then item, key = sample(l[l.i].id), "made " .. l[l.i].id end        -- in that list, what would be made
    p.show(23, key, caption, function(b) b:call("updateCaption(chainsaw.Item)", item) end)
    if kind then local f = guide_of(kind) p.show(51, kind, f, f) end
    local m, k = shown()
    if m then m.sign = m.sign or C.n end
    p.show(22, m and k .. " " .. m.sign .. " " .. m.i .. " " .. (m[m.i].n or "") or "", function(b) b:call("setup()") b:write_dword(M_STEP, 1) end, choices(m, k))
    if m and k > 1 and p.up(22) then p.seen(k) end
    if l and not bag.menu then try("holding", gauge, l) end
    if bag.parts and bag.parts.done and C.n - bag.parts.done > 30 then bag.parts = nil end
    if bag.ask then p.show(48, bag.ask.at .. " " .. bag.ask.i, function() end, question(bag.ask)) end
    if not w then return end
    local on = p.show(99, string.format("%d %d %d", w.way, w.k, w.v or 0), function(b) b:call("setup(chainsaw.WeaponShortcutRegistGuiBehavior.OpenParam)", nil) b:write_dword(R_STEP, 1) end, places(w))
    if w.done then
        local n = C.n - w.done
        local root = on and n > 4 and p.list[99].b:get_field("_RootGui")
        if not on or n > 60 or root and root:call("isDecideAnimPlayEnd" .. PLACE, w.way, w.k == 2 and 1 or 0) == true then bag.wheel = nil end
    end
end
bag.around = around
---- how it looks
local function picture(o, id, gun)              -- the pictures of the case; the ones of the panel if those are not loaded
    for _, m in ipairs({ "setItemIcon_uvs0100(via.gui.Texture, chainsaw.ItemID)", gun and "setItemIcon_uvs2030" or false, "setItemIcon_uvs3501" }) do
        if m then
            local ok, e = pcall(function()
                local f = ICONS:get_method(m)
                if m:find("2030") then f:call(nil, o, id, -1) elseif m:find("3501") then f:call(nil, o, id, 0) else f:call(nil, o, id) end
                return o:call("get_UVSequence") ~= nil
            end)
            if ok and e then
                bag.shown = (bag.shown or 0) + 1
                if bag.shown <= 12 then say(string.format("picture of item %d: %s, sequence %s, pattern %s", id, m:sub(1, 19), tostring(o:call("get_UVSequenceNo")), tostring(o:call("get_UVPatternNo")))) end
                bag.bad[id] = nil
                return
            end
        end
    end
    if not bag.bad[id] then bag.bad[id] = true say("no picture for item " .. id) end
end
local function icon(id, kind, x, y, w, h, col)
    if not __draw.like.i then __draw.like.i = __draw.like.g end
    if not __draw.like.i then bag.bad[id] = true return end
    local gun = kind == GUN or kind == KNIFE or kind == MELEE
    local k = gun and 2 or 1                    -- weapons are twice as wide as they are tall
    local a = min(w / k, h)
    draw.picture("i", x + (w - a * k) / 2, y + (h - a) / 2, a * k, a, col or 0xFFFFFFFF, id, function(o) picture(o, id, gun) end)
end
local function width(s) return imgui.calc_text_size(s).x end
local function right(s, x, y, col) draw.text(s, x - width(s), y, col) end
local function lines(s, w)                      -- broken where it does not fit
    local out = {}
    for part in (s .. "\n"):gmatch("(.-)\n") do
        local now = ""
        for word in part:gmatch("%S+") do
            local t = now == "" and word or now .. " " .. word
            if now ~= "" and width(t) > w then out[#out + 1] = now now = word else now = t end
        end
        if now ~= "" then out[#out + 1] = now end
    end
    return out
end
local function key(k, x, y)
    if #k == 2 then
        draw.filled_rect(x - 14, y - 10, 28, 20, 0x80202020) draw.outline_rect(x - 14, y - 10, 28, 20, 0xFFD8D8D8)
        imgui.push_font_size(15) draw.text(k, x - width(k) / 2, y - 8, WHITE) imgui.pop_font_size()
        return
    end
    plate(x, y)
    if k == "X" then cross(x, y)
    elseif k == "O" then draw.outline_circle(x, y, 5.5, WHITE)
    elseif k == "S" then draw.outline_rect(x - 5, y - 5, 10, 10, WHITE)
    elseif k == "+" then draw.filled_rect(x - 7, y - 2, 14, 5, WHITE) draw.filled_rect(x - 2, y - 7, 5, 14, WHITE)
    else imgui.push_font_size(15) draw.text(k, x - width(k) / 2, y - 8, WHITE) imgui.pop_font_size() end
end
local function keys(low, ...)                   -- the line at the bottom, as the game writes it
    imgui.push_font_size(19)
    local list, w = { ... }, 0
    for _, k in ipairs(list) do w = w + 38 + width(k[2]) + 22 end
    local x = 1440 - (w - 22) / 2
    for _, k in ipairs(list) do
        key(k[1], x + 12, low)
        draw.text(k[2], x + 34, low - 10, 0xFFD0D0D0)
        x = x + 38 + width(k[2]) + 22
    end
    imgui.pop_font_size()
end
local function box(x, y, w, h, title)
    draw.filled_rect(x, y, w, h, 0xF0141614) draw.outline_rect(x, y, w, h, 0xFF707870)
    if title then imgui.push_font_size(22) draw.text(title, x + 14, y + 10, WHITE) imgui.pop_font_size() end
end
local function open_case(gx, gy, gw, gh)        -- as big as the one of player 1 looks on the screen: lid, tray and handle
    local STEEL, EDGE, DEEP = 0xFF3A3C3E, 0xFF9A9EA0, 0xFF101112
    local top, low = max(20, gy - 250), gy - 20
    draw.filled_quad(gx - 40, top, gx + gw + 40, top, gx + gw + 18, low, gx - 18, low, STEEL)
    draw.filled_quad(gx - 33, top, gx + gw + 33, top, gx + gw + 11, low - 7, gx - 11, low - 7, DEEP)
    for r = 0, 12 do                            -- the padding of the lid
        local y = top + 6 + r * 17
        local k = 28 - 20 * (y - top) / (low - top)
        local n = 18
        local step = (gw + 2 * k) / n
        for c = 0, n - 1 do
            local x = gx - k + (c + r % 2 / 2) * step
            if x + step * 0.6 < gx + gw + k and y + 9 < low - 8 then draw.filled_rect(x, y, step * 0.6, 8, 0xFF1C1E1F) end
        end
    end
    draw.filled_rect(gx - 18, low, gw + 36, 7, 0xFF6A6E70)
    draw.filled_rect(gx - 18, low, gw + 36, 1, EDGE)
    draw.filled_rect(gx - 18, gy - 13, gw + 36, gh + 28, STEEL)
    draw.outline_rect(gx - 18, gy - 13, gw + 36, gh + 28, EDGE)
    draw.outline_rect(gx - 8, gy - 5, gw + 16, gh + 10, 0xFF75797B)
    draw.filled_rect(gx - 7, gy - 4, gw + 14, gh + 8, 0xFF1E2022)
    for k = 1, 7 do                             -- lit from below
        local a = k * 0.065
        draw.filled_rect(gx + gw * a, gy + gh * a * 1.5, gw * (1 - 2 * a), gh * (1 - a * 1.6), 0x0CB4C4D0)
    end
    local y = gy + gh + 15
    for _, x in ipairs({ gx + gw * 0.12, gx + gw * 0.88 }) do draw.filled_rect(x - 9, y, 18, 6, 0xFF6A6E70) end
    draw.filled_rect(1440 - 62, y, 12, 14, 0xFF6A6E70) draw.filled_rect(1440 + 50, y, 12, 14, 0xFF6A6E70)
    draw.filled_quad(1440 - 62, y + 12, 1440 + 62, y + 12, 1440 + 54, y + 28, 1440 - 54, y + 28, 0xFF26282A)
    draw.filled_rect(1440 - 60, y + 12, 120, 1, 0xFF6A6E70)
end
local FULL, HALF, WEAK = 0xFFFFFFFF, 0x70FFFFFF, 0xFF4040E8
local function list_box(title, n, row, mid, f)  -- a list over the case, with one of its lines chosen
    local h = 56 + n * row
    local top = max(24, mid - h / 2)
    box(1080, top, 720, h, title)
    for i = 1, n do f(i, top + 48 + (i - 1) * row) end
end
local function over(real, spot)                 -- the options of a thing and what they open
    local mid = real and 432 or 540
    if shown() and C.pane.up(22) then return end
    if bag.menu then
        local a, w, h = bag.menu, 170, 12 + #bag.menu * 38
        imgui.push_font_size(22)
        local function text(k) return k.n and a.e.n > 1 and string.format("%s  < %d >", k[1], k.n) or k[1] end
        for _, k in ipairs(a) do w = max(w, width(text(k)) + 38) end
        local x, top = spot(a.e.r, a.e.c + a.e.w)
        x = x + 8
        if x + w > 1910 then x = max(968, spot(a.e.r, a.e.c) - w - 8) end
        top = max(20, min(top, 1000 - h))
        box(x, top, w, h)
        for i, k in ipairs(a) do
            if i == a.i then draw.filled_rect(x + 5, top + 6 + (i - 1) * 38, w - 10, 38, k[3] and 0xFF5A625E or 0xFF343836) end
            draw.text(text(k), x + 18, top + 13 + (i - 1) * 38, not k[3] and DARK or i == a.i and WHITE or GREY)
        end
        imgui.pop_font_size()
    elseif bag.recipes then
        local l = bag.recipes
        list_box(word(CRAFT), #l, 74, mid, function(i, y)
            local p = l[i]
            if i == l.i then
                draw.filled_rect(1086, y, 708, 72, 0xFF4A524E)
                if l.since and p.time > 0 then draw.filled_rect(1086, y + 67, 708 * min(1, (os.clock() - l.since) / p.time), 5, WHITE) end
            end
            icon(p.id, loot.KIND:call(nil, p.id), 1094, y + 4, 64, 64, p.ok and FULL or HALF)
            imgui.push_font_size(20)
            draw.text(name(p.id) .. (p.n > 1 and " x" .. p.n or ""), 1170, y + 24, p.ok and WHITE or DARK)
            for k, q in ipairs(p.need) do
                local x, have = 1790 - (#p.need - k + 1) * 104, carried(q[1])
                icon(q[1], 0, x, y + 10, 52, 52, p.ok and FULL or HALF)
                draw.text(have .. "/" .. q[2], x + 52, y + 38, have >= q[2] and WHITE or WEAK)
            end
            imgui.pop_font_size()
        end)
    elseif bag.parts then
        local l = bag.parts
        list_box(word(PARTS), #l, 74, mid, function(i, y)
            local p = l[i]
            if i == l.i then draw.filled_rect(1086, y, 708, 72, 0xFF4A524E) end
            icon(p.o.id, p.o.kind, 1094, y + 4, 128, 64)
            imgui.push_font_size(20)
            draw.text(name(p.o.id), 1236, y + 24, WHITE)
            if p.on then draw.filled_circle(1764, y + 36, 7, WHITE) draw.filled_circle(1764, y + 36, 4, 0xFF60C070) end
            imgui.pop_font_size()
        end)
    elseif bag.wheel then
        if C.pane.up(99) then return C.pane.curtain() end
        local w = bag.wheel
        box(1140, mid - 250, 600, 500, word(WHEEL))
        draw.filled_rect(1440 - 30, mid + 22 - 10, 60, 20, 0xFF50585A) draw.filled_rect(1440 - 10, mid + 22 - 30, 20, 60, 0xFF50585A)
        for way, at in pairs({ [0] = { -196, 0 }, { 196, 0 }, { 0, 142 }, { 0, -142 } }) do        -- left, right, down, up
            for k = 0, 2, 2 do
                local x, y = 1440 + at[1] - 74, mid + 22 + at[2] - 56 + k * 28
                local on, p = w.way == way and w.k == k, place_of(way, k)
                draw.filled_rect(x, y, 148, 54, on and 0xFF5A625E or 0xFF202422)
                draw.outline_rect(x, y, 148, 54, on and WHITE or 0xFF50585A)
                if p then
                    icon(p.id, loot.KIND:call(nil, p.id), x + 20, y + 2, 108, 50, p.key == w.e.key and FULL or HALF)
                    if p.key == w.e.key then draw.filled_circle(x + 138, y + 10, 5, WHITE) draw.filled_circle(x + 138, y + 10, 3, 0xFF60C070) end
                elseif on then icon(w.e.id, w.e.kind, x + 20, y + 2, 108, 50, 0x50FFFFFF) end
            end
        end
    elseif bag.ask then
        if C.pane.up(48) then return end
        local a = bag.ask
        draw.filled_rect(960, 0, 960, 1080, 0xD0080808)
        imgui.push_font_size(22)
        a.text = a.text or wording():gsub("\r", "")
        for i, s in ipairs(lines(a.text, 640)) do centered(s, 1440, mid - 120 + i * 34) end
        for i, s in ipairs({ C.tr("Yes", "Sí"), "No" }) do
            if i == a.i then draw.filled_rect(1290, mid + 6 + i * 44, 300, 40, 0xFF5A625E) end
            centered(s, 1440, mid + 14 + i * 44, i == a.i and WHITE or GREY)
        end
        imgui.pop_font_size()
    end
end
local function guide()                          -- what the buttons do now
    local tr, back = C.tr, { "O", C.tr("Back", "Volver") }
    if bag.move then return { { "L1", tr("Rotate", "Girar") }, { "X", tr("Place", "Poner") }, { "O", tr("Cancel", "Cancelar") } } end
    if bag.recipes then return { { "X", bag.recipes[bag.recipes.i].time > 0 and tr("Hold to craft", "Mantener para fabricar") or tr("Craft", "Fabricar") }, back } end
    if bag.parts then return { { "X", bag.parts[bag.parts.i].on and tr("Take off", "Sacar") or tr("Attach", "Poner") }, back } end
    if bag.wheel then return { { "+", tr("Choose", "Elegir") }, { "X", tr("Confirm", "Confirmar") }, { "S", tr("Clear", "Vaciar") }, back } end
    if bag.look then return { { "R", tr("Rotate", "Girar") }, { "L", "Zoom" }, back } end
    if bag.menu or bag.ask then return { { "X", tr("Confirm", "Confirmar") }, { "O", tr("Cancel", "Cancelar") } } end
    return { { "L3", tr("Auto-sort", "Ordenar") }, { "S", tr("Move", "Mover") }, { "X", tr("Confirm", "Confirmar") }, { "O", tr("Close", "Cerrar") } }
end
function bag.draw()
    if not bag.at then return end
    local rows, cols = bag.rows, bag.cols
    local real = C.model.ready()                -- the models of the game are there: only what is written goes on top
    local near = real and bag.look and C.model.has(bag.look.key)        -- one of them is being examined: nothing of the case is written over it
    local faces = real and (C.model.faces.shown() or near)              -- and those of its interface: plates, numbers and cursor
    if not real and C.model.soon() then return end
    local s = math.floor(min(48, 560 / cols, 380 / rows))
    local gx, gy = math.floor(1440 - s * cols / 2), 330
    local gw, gh = s * cols, s * rows
    local function spot(r, c) if real then return C.model.spot(r, c) end return gx + c * s, gy + r * s end
    if real then
        local x0, y0 = spot(0, 0)
        local x1, y1 = spot(rows, cols)
        gx, gy, gw, gh = x0, y0, x1 - x0, y1 - y0
        s = gw / cols
        for i = 0, 11 do draw.filled_rect(960, 726 + i * 6, 960, i == 11 and 288 or 6, (i + 1) * 14 << 24 | 0x101010) end
    else
        draw.filled_rect(960, 0, 960, 1080, 0xA0101010)
        open_case(gx, gy, gw, gh)
        for c = 1, cols - 1 do draw.filled_rect(gx + c * s, gy, 1, gh, 0x38B0B4B8) end
        for r = 1, rows - 1 do draw.filled_rect(gx, gy + r * s, gw, 1, 0x38B0B4B8) end
    end
    local up = real and 20 or 0
    if not near then
        draw.outline_rect(1424, 150 - up, 32, 20, 0xFFD0D0D0) draw.outline_rect(1434, 145 - up, 12, 6, 0xFFD0D0D0) draw.filled_rect(1424, 158 - up, 32, 1, 0xFFD0D0D0)
        draw.filled_rect(1405, 180 - up, 70, 2, 0xFFD0D0D0)
        imgui.push_font_size(20) centered(C.tr("ITEMS", "OBJETOS"), 1440, 188 - up) imgui.pop_font_size()
    end
    local m, sel = bag.move, not bag.move and under() or nil
    local function frame(r, c, h, w, fill, line)        -- some cells, as they are seen
        local x1, y1 = spot(r, c)
        local x2, y2 = spot(r, c + w)
        local x3, y3 = spot(r + h, c + w)
        local x4, y4 = spot(r + h, c)
        if fill then draw.filled_quad(x1, y1, x2, y2, x3, y3, x4, y4, fill) end
        if line then
            for i = 0, 1 do draw.line(x1 + i, y1 + i, x2 - i, y2 + i, line) draw.line(x2 - i, y2 + i, x3 - i, y3 - i, line) draw.line(x3 - i, y3 - i, x4 + i, y4 - i, line) draw.line(x4 + i, y4 - i, x1 + i, y1 + i, line) end
        end
        return x4, y4, x3, y3, x2, y2
    end
    local function tile(e, r, c, w, h, on, dim)
        local x, y = gx + c * s, gy + r * s
        local lx, ly, rx, ry, tx, ty = x, y + h * s, x + w * s, y + h * s, x + w * s, y
        local flat = not real or not near and not C.model.coming(e.key)       -- its picture, only if there is no model; and never over what is being examined
        if real then lx, ly, rx, ry, tx, ty = frame(r, c, h, w, on and not faces and 0x28FFFFFF or nil, on and not faces and WHITE or nil)
        else
            draw.filled_rect(x + 1, y + 1, w * s - 1, h * s - 1, on and 0xE0646668 or 0xD8141516)
            draw.outline_rect(x + 1, y + 1, w * s - 1, h * s - 1, on and WHITE or 0xFF4A4C4E)
        end
        if flat then
            local x0, y0 = spot(r, c)
            icon(e.id, e.kind, x0 + 2, y0 + 2, rx - x0 - 4, ry - y0 - 4, dim and 0x60FFFFFF or nil)
            imgui.push_font_size(14)
            if bag.bad[e.id] then draw.text(name(e.id):sub(1, math.max(3, w * 6)), x0 + 6, y0 + 6, GREY) end
            imgui.pop_font_size()
        end
        if faces then return end
        imgui.push_font_size(real and 17 or 14)
        local k = e.kind == GUN and e.ammo or e.most > 1 and e.n or nil
        if k then
            if real then right(tostring(k), rx - 4, ry - 20, 0xFF000000) end        -- readable over anything
            right(tostring(k), rx - (real and 5 or 6), ry - (real and 21 or 18), e.kind == GUN and k == 0 and 0xFF4040E8 or WHITE)
        end
        imgui.pop_font_size()
        if e.edge then
            draw.filled_rect(lx + 8, ly - 7, rx - lx - 16, 3, 0x80808080)
            draw.filled_rect(lx + 8, ly - 7, (rx - lx - 16) * max(0, min(1, e.edge)), 3, 0xFFE0E0E0)
        end
        if e.held then draw.filled_circle(tx - 11, ty + 11, 5, 0xFFF0F0F0) draw.filled_circle(tx - 11, ty + 11, 3, 0xFF60C070) end
    end
    local see = bag.look
    for _, e in ipairs(bag.list) do if not (real and m and e.key == m.key) then tile(e, e.r, e.c, e.w, e.h, e == sel, m and e.key == m.key) end end
    if see and not (real and C.model.has(see.key)) then
        box(1180, (real and 432 or 540) - 180, 520, 360)
        icon(see.e.id, see.e.kind, 1200, (real and 432 or 540) - 160, 480, 320)
    end
    if m then
        tile(m.e, bag.r, bag.c, m.w, m.h, true)
        if not faces then frame(bag.r, bag.c, m.h, m.w, bag.fits() and 0x4060C060 or 0x603030D0) end
    elseif not sel and not faces then if real then frame(bag.r, bag.c, 1, 1, 0x20FFFFFF, WHITE) else draw.outline_rect(gx + bag.c * s + 1, gy + bag.r * s + 1, s - 1, s - 1, WHITE) end end
    local e, y = m and m.e or sel, real and 764 or gy + gh + 72
    if e and not C.pane.up(23) then
        local id = bag.recipes and bag.recipes[bag.recipes.i].id or e.id         -- in that list, what would be made
        imgui.push_font_size(26) centered(name(id), 1440, y) imgui.pop_font_size()
        imgui.push_font_size(19)
        for i, l in ipairs(lines(text_of(id, "getCaptionMsgID"), 620)) do if i <= (real and 3 or 5) then draw.text(l, 1440 - width(l) / 2, y + 17 + i * 25, 0xFFC0C0C0) end end
        imgui.pop_font_size()
    end
    if bag.hint and os.clock() < bag.hint_t then
        imgui.push_font_size(22) centered(bag.hint, 1440, real and 728 or 976) imgui.pop_font_size()
    end
    over(real, spot)
    if not C.pane.up(51) then keys(real and 997 or 1022, table.unpack(guide())) end
end
function bag.report()
    local bad = 0
    for _ in pairs(bag.bad) do bad = bad + 1 end
    log.info(string.format("case of player 2: opened %d times, %d things, moved %d, without picture %d", bag.n, #bag.list, bag.moves or 0, bad))
end
end)()

local function light()                          -- for the report: do both cameras see the same light?
    if not cam.tone then return end
    local out = {}
    for _, k in ipairs({ "get_SnappedRealEV", "get_EV", "getAutoExposure", "getVignetting", "getTemporalAA", "get_Contrast", "get_MaxWhitePoint" }) do
        local ok, v = pcall(cam.tone[1].call, cam.tone[1], k)
        local ok2, w = pcall(cam.tone[2].call, cam.tone[2], k)
        if ok and ok2 and v ~= nil then out[#out + 1] = string.format("%s %s/%s", k:gsub("^get_?", ""), tostring(v), tostring(w)) end
    end
    log.info("light, camera 1/camera 2: " .. table.concat(out, ", "))
end
---------------------------------------------------------------- the menu of the co-op
-- What it says and what each option does here. How it works and how it looks is in menu.lua, the same for other games.
;(function()
local GUI, SPANISH = sdk.find_type_definition("via.gui.GUISystem"), { [5] = true, [32] = true }       -- via.Language
local tongue
local function lang()                           -- the one of the texts of the game
    if not tongue or C.n - tongue.n > 120 then tongue = { n = C.n, v = SPANISH[sdk.call_native_func(nil, GUI, "get_MessageLanguage")] and "es" or "en" } end
    return tongue.v
end
C.lang = lang
local function kept(name, label, help, more)    -- an option that is only a number or a word in our file
    local x = { label = label, help = help, get = function() return C.set[name] end, set = function(v) C.set[name] = v end }
    for k, v in pairs(more) do x[k] = v end
    return x
end
---- what helps to understand a report
local rate = { {}, {} }                         -- frames per second, with one player and with two
C.rate = rate
function rate.step()
    local now = os.clock()
    local took, was = now - (rate.at or now), rate.n
    rate.at, rate.n = now, C.n
    if was ~= C.n - 1 or took <= 0 or took > 1 or not C.play or C.menu then rate.n = not C.play and -9 or C.n return end      -- only while it is played: a load is not slowness
    local k = rate[cam.on and 2 or 1]
    k.n, k.t, k.sn, k.st = (k.n or 0) + 1, (k.t or 0) + took, (k.sn or 0) + 1, (k.st or 0) + took
    if k.st >= 1 then
        k.worst = min(k.worst or 1e9, k.sn / k.st)
        k.sn, k.st = 0, 0
    end
end
function rate.report()
    local out = {}
    for i, k in ipairs({ rate[1], rate[2] }) do
        if (k.t or 0) > 2 then out[#out + 1] = string.format("%s %.1f, in the worst second %.1f (%.0f s)", i == 2 and "with two players" or "with one player", k.n / k.t, k.worst or 0, k.t) rate[i] = {} end
    end
    return #out > 0 and table.concat(out, "; ") or "not measured"
end
local ASKED = { { 78, "priority" }, { 46, "speed mode" }, { 141, "high frame rate" }, { RAYTRACE, "ray tracing" }, { 44, "HDR" }, { 41, "field of view" }, { 6, "buttons" }, { 5, "aiming" }, { 45, "running" }, { 60, "crouching" }, { 58, "quick turn" }, { 59, "parry" }, { 67, "mashing" }, { 68, "aim assist" } }       -- chainsaw.option.OptionID
function C.setup()                              -- how the game and the co-op are set, in one line each
    local om, out, mine = single("chainsaw.OptionManager"), {}, {}
    for _, o in ipairs(om and ASKED or {}) do out[#out + 1] = o[2] .. " " .. tostring(om:call("getCurrentOptionValue(chainsaw.option.OptionID)", o[1])) end
    for n in pairs(C.USUAL) do mine[#mine + 1] = n .. " " .. tostring(C.set[n]) end
    table.sort(mine)
    out[#out + 1] = "PSSR " .. (C.pssr.working() and "on" or "off")
    log.info("options of the game: " .. table.concat(out, ", "))
    log.info("options of the co-op: " .. table.concat(mine, ", "))
end
function C.mark()                               -- somebody saw something wrong and wants the report to tell what was going on
    C.marks = (C.marks or 0) + 1
    log.info(string.format("MARK %d, at frame %d: somebody saw something wrong", C.marks, C.n))
    try("options", C.setup)
    if C.p1 then try("report", C.state) end
    C.board.say({ en = "Moment " .. C.marks .. " marked in the report", es = "Momento " .. C.marks .. " marcado en el informe" }, 4)
end
local REPORT, HOME = "/data/re4core/re4coop.txt", "github.com/coru182/RE4R-PS5-Coop"

local function here() return C.p2 ~= nil and S.stage == "ready" end
local ALONE = { en = "Player 2 is not playing.", es = "El jugador 2 no está jugando." }
local function fetch()                          -- player 2 next to player 1
    if not here() or not C.play or C.two.down or C.two.held then return end
    try("bring", bring)
    log.info("player 2 brought back")
end
local function looks()
    local out, known = { { "", { en = "Like player 1", es = "Igual al jugador 1" } } }, cast.name == nil
    for _, c in ipairs(cast.list) do
        out[#out + 1] = { c.name, c.name }
        known = known or c.name == cast.name
    end
    if not known then out[#out + 1] = { cast.name, cast.name } end
    return out
end
local PERCENT = { min = 40, max = 250, step = 10, unit = " %" }
local AGAIN = { en = "Press again", es = "Apretá otra vez" }
local function row(name, what, help) return { label = name, value = what, help = help } end       -- only to be read
C.board = coop_menu({
    game = "RESIDENT EVIL 4", version = C.VERSION:gsub("^%S+ ", "") .. ", build " .. C.BUILD, lang = lang,
    area = function(p)
        if not cam.on or p == 0 then return 0, 0, 1920, 1080 end
        return (p - 1) * 960, 0, 960, 1080
    end,
    ready = function(p) return C.p1 ~= nil and C.play == true and not C.menu and not (p == 2 and C.bag.on) end,
    opened = function(p)
        try("other looks", cast.look)
        log.info("menu of the co-op opened by player " .. p)
    end,
    tap = function(p) if p == 2 then fetch() end end,
    changed = C.save_set,
    sound = function(what) C.bag.sound("m_" .. (what == "change" and "move" or what)) end,
    pages = {
        { title = { en = "PLAY", es = "JUGAR" },
            { label = { en = "Resume", es = "Continuar" }, help = { en = "Close this menu and keep playing.", es = "Cierra este menú y sigue la partida." }, action = function() end, close = true },
            { label = function() return C.wanted and { en = "Player 2 leaves", es = "Sale el jugador 2" } or { en = "Player 2 joins", es = "Entra el jugador 2" } end,
                help = { en = "The same as holding the touchpad and pressing Options on the second controller.", es = "Lo mismo que mantener el panel táctil y apretar Options en el segundo control." },
                enabled = function() return C.wanted or C.pad ~= nil, { en = "There is no second controller.", es = "No hay un segundo control." } end, action = C.toggle, close = true },
            { label = { en = "Bring player 2 to player 1", es = "Traer al jugador 2 con el 1" }, help = { en = "The same as pressing L3 and R3 for a moment on the second controller.", es = "Lo mismo que apretar L3 y R3 un momento en el segundo control." },
                enabled = function() return here(), ALONE end, action = fetch, close = true },
            kept("friendly", { en = "Friendly fire", es = "Fuego amigo" }, { en = "The shots and blows of one player also hurt the other one.", es = "Los disparos y golpes de un jugador también lastiman al otro." }, { values = "switch" }),
            kept("share", { en = "Items picked up", es = "Lo que se junta" }, { en = "Ammunition, herbs, materials and grenades. For both: what one player picks up, the other one gets too.", es = "Balas, hierbas, materiales y granadas. Para los dos: lo que junta uno también lo recibe el otro." },
                { values = { { false, { en = "Each their own", es = "Cada uno lo suyo" } }, { true, { en = "For both", es = "Para los dos" } } } }),
            kept("guns", { en = "New weapons for both", es = "Armas nuevas para los dos" }, { en = "What player 1 finds, buys or upgrades is for player 2 too, right away. Off: the next time they join.", es = "Lo que el jugador 1 encuentra, compra o mejora también es para el 2, en el momento. Si no, cuando vuelva a entrar." }, { values = "switch" }),
            kept("enemies", { en = "Enemies with two players", es = "Enemigos con dos jugadores" }, { en = "How much it takes to bring them down while player 2 is playing.", es = "Cuánto aguantan mientras juega el jugador 2." },
                { values = { { 100, { en = "Normal", es = "Normales" } }, { 150, { en = "Tougher", es = "Más resistentes" } }, { 200, { en = "Twice as tough", es = "El doble de resistentes" } } } }),
            kept("alone", { en = "Getting up alone", es = "Levantarse solo" }, { en = "How long a player who is down waits to get up, with little health, if nobody lifts them.", es = "Cuánto espera el que cayó para levantarse, con poca vida, si nadie lo levanta." },
                { values = { { 30, "30 s" }, { 60, "60 s" }, { 0, { en = "Never", es = "Nunca" } } } }) },
        { title = { en = "PLAYER 2", es = "JUGADOR 2" },
            { label = { en = "Look", es = "Aspecto" }, get = function() return cast.name or "" end, set = function(v) cast.pick(v ~= "" and v or nil) end, values = looks,
                help = { en = "Only characters that are loaded in this part of the game.", es = "Solo los personajes cargados en esta parte del juego." },
                enabled = function() return #cast.list > 0 or cast.name ~= nil, { en = "No other character is loaded in this part of the game.", es = "En esta parte del juego no hay otro personaje cargado." } end },
            kept("endless", { en = "Infinite ammo", es = "Balas infinitas" }, { en = "Whose weapons are always loaded.", es = "De quién son las armas que están siempre cargadas." },
                { values = { { 0, { en = "Off", es = "No" } }, { 1, { en = "Player 2", es = "Jugador 2" } }, { 2, { en = "Both", es = "Los dos" } } } }),
            kept("damage", { en = "Damage taken", es = "Daño que recibe" }, { en = "How much health player 2 loses with each hit.", es = "Cuánta vida le sacan los golpes al jugador 2." },
                { values = { { 2, { en = "Normal", es = "Normal" } }, { 1, { en = "Half", es = "La mitad" } }, { 0, { en = "None", es = "Nada" } } } }),
            { label = { en = "Copy player 1's case", es = "Copiar el maletín del jugador 1" }, enabled = function() return here() and C.armed ~= nil, ALONE end, close = true, sure = AGAIN,
                help = { en = "Player 2 gets a copy of everything player 1 is carrying, new weapons included, and loses what they had.", es = "El jugador 2 recibe una copia de todo lo que lleva ahora el jugador 1, también las armas nuevas, y pierde lo que tenía." },
                action = function() C.refill() end },
            { label = { en = "Supplies for both", es = "Provisiones para los dos" }, enabled = function() return here() and C.armed ~= nil, ALONE end, close = true,
                help = { en = "Materials, ammunition and herbs, as much as fits. What player 1 gets is saved with the game.", es = "Materiales, balas y hierbas, lo que entre. Lo que recibe el jugador 1 queda guardado en la partida." },
                action = function() if not C.menu then C.supply() end end },
            kept("auto", { en = "Join automatically", es = "Entrar automáticamente" }, { en = "Player 2 joins as soon as a save is loaded, without pressing anything.", es = "El jugador 2 entra apenas carga la partida, sin apretar nada." }, { values = "switch" }) },
        { title = { en = "CONTROLS", es = "CONTROLES" },
            { head = { en = "PLAYER 2'S CAMERA", es = "CÁMARA DEL JUGADOR 2" } },
            kept("camera", { en = "Camera speed", es = "Velocidad de cámara" }, { en = "How fast player 2's camera turns.", es = "Qué tan rápido gira la cámara del jugador 2." }, PERCENT),
            kept("aim", { en = "Aiming speed", es = "Velocidad al apuntar" }, { en = "How fast it turns while player 2 aims.", es = "Qué tan rápido gira mientras el jugador 2 apunta." }, PERCENT),
            kept("assist", { en = "Aim assist", es = "Ayuda para apuntar" }, { en = "Takes player 2's crosshair to a nearby enemy when they start to aim. The stick always comes first.", es = "Lleva la mira del jugador 2 a un enemigo cercano cuando empieza a apuntar. El stick siempre manda." },
                { values = { { -1, { en = "Like player 1", es = "Igual al jugador 1" } }, { 0, { en = "Off", es = "No" } }, { 1, { en = "On", es = "Sí" } }, { 2, { en = "On, and it follows", es = "Sí, y lo sigue" } } } }),
            kept("invert", { en = "Invert vertical axis", es = "Invertir eje vertical" }, { en = "Pushing the right stick up looks down.", es = "Arriba en el stick derecho mira hacia abajo." }, { values = "switch" }),
            { head = { en = "SECOND CONTROLLER", es = "SEGUNDO CONTROL" } },
            kept("vibration", { en = "Vibration", es = "Vibración" }, { en = "When player 2 shoots or gets hurt.", es = "Con los disparos y las heridas del jugador 2." }, { values = "switch" }),
            kept("triggers", { en = "Trigger effect", es = "Efecto de los gatillos" }, { en = "L2 and R2 push back according to player 2's weapon.", es = "L2 y R2 se endurecen según el arma del jugador 2." }, { values = "switch" }),
            kept("speaker", { en = "Speaker", es = "Parlante" }, { en = "Player 2's shots also come out of their controller.", es = "Los disparos del jugador 2 también salen por su control." }, { values = "switch" }),
            { label = { en = "Restore defaults", es = "Valores de fábrica" }, help = { en = "Puts every option in this menu back to its original value.", es = "Todas las opciones de este menú como estaban al principio." }, sure = AGAIN,
                action = function()
                    for n, v in pairs(C.USUAL) do C.set[n] = v end
                    C.save_set()
                    if cast.name then cast.pick(nil) end
                end } },
        { title = { en = "HELP", es = "AYUDA" },
            { head = { en = "PLAYER 2'S BUTTONS", es = "BOTONES DEL JUGADOR 2" } },
            row({ en = "Join or leave", es = "Entrar o salir" }, { en = "Touchpad + Options", es = "Panel táctil + Options" }, { en = "Hold the touchpad down and press Options. Everything player 2 carries is kept.", es = "Con el panel táctil apretado, Options. Lo que lleva el jugador 2 queda guardado." }),
            row({ en = "Come back to player 1", es = "Volver con el jugador 1" }, "L3 + R3", { en = "Press both sticks for a moment. Held for a second, they open this menu.", es = "Apretá los dos sticks un momento. Un segundo apretados abren este menú." }),
            row({ en = "Lift the other player", es = "Levantar al otro" }, { en = "Hold Cross", es = "Mantener X" }, { en = "Next to whoever is down. The game ends when both are.", es = "Al lado del que está caído. La partida termina si caen los dos." }),
            row({ en = "Heal", es = "Curarse" }, { en = "Hold Triangle", es = "Mantener Triángulo" }, { en = "Uses the herb or food that is enough and wastes the least.", es = "Usa la hierba o comida que alcanza y desperdicia menos." }),
            row({ en = "Attaché case", es = "Maletín" }, { en = "Triangle", es = "Triángulo" }, { en = "It opens on their half, and player 1 keeps playing.", es = "Se abre en su mitad, y el jugador 1 sigue jugando." }),
            row({ en = "Change weapon", es = "Cambiar de arma" }, { en = "D-pad", es = "Cruceta" }, { en = "Each player has their own shortcuts, set in the case.", es = "Cada jugador tiene los suyos, y se eligen en el maletín." }),
            row({ en = "Pause", es = "Pausa" }, "Options", { en = "Either controller stops the game, and both work in its menu.", es = "Cualquiera de los dos controles frena el juego, y en su menú sirven los dos." }),
            row({ en = "Quick turn", es = "Media vuelta" }, { en = "Stick back + Circle", es = "Stick atrás + Círculo" }, { en = "The same as player 1. Everything else is as in the game too.", es = "Igual que el jugador 1. Todo lo demás también es como en el juego." }) },
        { title = { en = "REPORT", es = "INFORME" },
            { label = { en = "Mark this moment", es = "Marcar este momento" }, action = function() C.mark() end, close = true,
                help = { en = "Something looks wrong? The report will say what was going on right now.", es = "¿Viste algo mal? El informe va a decir qué estaba pasando justo ahora." } },
            kept("messages", { en = "Debug messages", es = "Mensajes de debug" }, { en = "The notices of the mod at the top of the screen. Problems are always shown.", es = "Los avisos del mod arriba de la pantalla. Los problemas se muestran siempre." }, { values = "switch" }),
            row({ en = "Report file", es = "Archivo del informe" }, REPORT, { en = "Close the game first, then copy it by FTP.", es = "Primero cerrá el juego y después copialo por FTP." }),
            row({ en = "Where to send it", es = "Dónde mandarlo" }, HOME, { en = "Open an issue there, with the report and what you saw.", es = "Abrí un issue ahí, con el informe y lo que viste." }),
            row({ en = "Version", es = "Versión" }, C.VERSION:gsub("^%S+ ", "") .. ", build " .. C.BUILD, { en = "Say it in the report.", es = "Decila en el reporte." }) },
    },
})
function C.refill()                             -- the case of player 2, copied again from the one of player 1
    if not here() or C.menu then return end
    try("case", C.bag.close, "it is filled again")
    C.forget()
    C.arms, C.armt = 0, C.n + 5
    C.board.say({ en = "Player 2 has a copy of player 1's case", es = "El jugador 2 tiene una copia del maletín del jugador 1" }, 4, 2)
end
-- What only tells how things are going is not written with that option off. What answers something that somebody asked for,
-- or says that it cannot be done, always is.
local write = C.board.say
function C.board.say(t, seconds, p)
    if t and t.news and not C.set.messages then return log.info("not shown: " .. t.en) end
    return write(t, seconds, p)
end
function C.board_step()                         -- every frame, before the buttons do anything else
    local m, pads = C.board, {}
    for i, p in ipairs({ C.pad1 or false, C.pad or false }) do
        local l = p and p:call("get_AxisL")
        pads[i] = p and { buttons = p:call("get_Button") or 0, x = l.x, y = l.y }
    end
    if m.open and (not C.play or C.menu or not C.p1) then m.shut() end
    m.step(pads)
    if not m.open or cast.changed and not cast.slow and C.n - cast.changed > 20 then cast.settle() end          -- with the menu open, once it has stayed on one for a moment
    if not m.open and C.set.triggers ~= true then C.feel.loosen() end
    if __draw.raise then __draw.raise(m.open ~= nil) end
    -- the first moment of the session in which something can be done
    if not C.hinted and C.play and C.p1 and not C.menu then
        C.hint_n = (C.hint_n or 0) + 1
        if C.hint_n > 150 then
            C.hinted = true
            if not C.wanted then m.say({ news = true, en = "Co-op: on the second controller, hold the touchpad and press Options to join. L3 + R3 for a second: options.",
                es = "Co-op: en el segundo control, mantené el panel táctil y apretá Options para entrar. L3 + R3 un segundo: opciones." }, 10) end
        end
    end
    -- without its controller player 2 stands still: better to say why
    local gone = C.p2 ~= nil and not C.pad
    if gone ~= (C.gone == true) then
        C.gone = gone
        m.say(gone and { en = "The second controller is missing", es = "Falta el segundo control" } or nil, 1e6, 2)
    end
end
end)()

function C.state()
    log.info("frames per second: " .. C.rate.report())
    try("second interface", C.twin.report)
    try("light", light)
    try("fog", C.fog.report)
    try("inventory of player 2", C.bag.report)
    if C.bag.n > 0 then log.info("panels of the case: " .. C.pane.report()) end
    try("models of the case", C.model.report)
    local cm = manager()
    local list = cm:call("get_PlayerContextList")
    local l = C.dev and C.dev:call("get_AxisL")
    local axis = l and string.format("%.2f %.2f", l.x, l.y) or "none"
    log.info(string.format("health: hits %d, falls %d, between players %d left out and %d not, down %s", hurt.hits, hurt.falls, hurt.blocked, hurt.friendly, tostring(C.one.down and "player 1" or C.two.down and "player 2")))
    log.info(string.format("doors: player 2 reached %d areas, used %d", use.hits or 0, use.done))
    log.info(string.format("items: player 2 took %d, %d more for player 1, %d out of sight; for both %d, weapons %d, improved %d", loot.taken, loot.shared, use.behind or 0, C.both.gave, C.both.guns, C.both.better))
    log.info("controller of player 2: " .. C.feel.report())
    log.info("camera 2 and the weapons: " .. C.kick.report())
    log.info("camera 2 like the one of the game: " .. C.framing.report())
    log.info("along the gun: " .. C.lens.report())
    log.info("lights of the players: " .. C.lamp.report())
    log.info(string.format("melee: offered to player 2 %d times, asked %d, behind a wall %d", melee.offers, melee.asks, melee.walls or 0))
    log.info("enemies of player 2: " .. C.eyes.report())
    log.info("left hands on the guns: " .. C.grip.report())
    local arms = cast.now and cast.fit.said()
    if arms then log.info(string.format("hands of %s: %s", cast.now.name, arms)) end
    if cast.hip.mesh then log.info(string.format("hook gun of %s: %s, %d changes, with weapon %s in the hands", cast.now and cast.now.name or "?", cast.hip.off and "out of sight" or "at the hip", cast.hip.changes, tostring(cast.hip.id))) end
    log.info(C.assist.report())
    log.info(string.format("camera 2: %.2f of the way back, stopped %d times, turned by itself %d times; interfaces followed %d, corrected %d times", C.free or 1, C.walls or 0, C.spin.n, #hud.order, hud.fixed or 0))
    log.info(string.format("P1 %s; P2 %s; list %s, swapped %d; moves %d, looks %d, camera kept %d, early looks %d; commands %d; stick %.2f %.2f, device %s; %s", vec(C.p1:call("get_Position")), C.p2 and describe(C.p2) or S.stage,
        tostring(list and list:call("get_Count")), C.swaps, C.moves, C.looks, C.stolen, C.early or 0, C.fed, C.x, C.y, axis, C.p2 and try("gear", gear) or ""))
end
re.on_pre_application_entry("UpdateBehavior", function()
    C.n = C.n + 1
    try("bones of the look", cast.fit.off)
    try("left hand on the gun", C.grip.off)
    try("enemies of player 2", C.eyes.settle)
    if not C.p2 then C.body, C.icon = nil, nil
    elseif C.n % 15 == 0 or not C.body then C.body = addr(try("body", function() return C.p2:call("get_BodyGameObject") end)) end
    if C.n % 15 == 0 then
        local c = try("player 1", player1)
        ready = c and ready + 1 or 0
        if c and C.p1 and addr(c) ~= addr(C.p1) then
            log.info("player 1 changed")
            if S.stage == "ready" or S.stage == "waiting" then try("remove", remove, "player 1 changed") end
            ready = 1
        end
        C.p1 = c and hold(c) or C.p1
        if c then C.head1, C.body1 = addr(c:call("get_HeadUpdater")), addr(c:call("get_BodyGameObject")) end
        C.missing = c and 0 or (C.missing or 0) + 1
        if C.missing == 8 and S.stage == "ready" then try("remove", remove, "player 1 is gone") end
        if C.missing >= 8 then C.p1, C.riding = nil, nil end
        try("end of the game", hurt.watch)
        if C.p2 and try("player 2", function() return C.p2:call("get_Valid") end) ~= true then
            C.lost = (C.lost or 0) + 1
            if C.lost > 8 then try("remove", remove, "it is no longer valid") end
        else C.lost = 0 end
        if ready == 12 then __in_game() __draw.play = true log.info("player 1: " .. describe(C.p1)) end
        C.play = ready >= 16 and try("camera", playing) == true
        if C.riding then try("ride", C.ride) end
        if C.play and S.id and C.p1 and C.n % 30 == 0 then try("camera of player 1", C.follow_one) end      -- once player 2 has been here
    end
    if C.n % 30 == 0 and ready > 0 then try("controllers", pads) end
    if ready >= 16 and C.p1 and (C.play or S.stage == "waiting") and C.n % 5 == 0 then try("spawn", spawn_step) end
    if ready >= 16 and C.p1 and C.play and C.n % 5 == 1 then try("place", C.spot.step) end
    try("how fast it goes", C.rate.step)
    local told = C.reports or 0                 -- often at first, which is when most things go wrong, and then now and then for as long as it lasts
    if C.n % (told < 12 and C.p2 and 60 or C.arsenal and 300 or told < 40 and 1800 or 9000) == 0 and ready >= 16 and C.p1 then
        C.reports = told + 1
        if told == 0 then try("options", C.setup) end
        try("report", C.state)
    end
    -- one second after the split, so that a problem here is easy to tell apart in the report
    if C.p2 and S.stage == "ready" and not C.armed and not C.armt and (C.arms or 0) < 5 and cam.on and C.user2 == SLOT then C.armt = C.n + 60 end
    if C.armt and C.n >= C.armt then
        C.armt = nil
        if C.p1 and C.p2 then try("weapons", arm) end
        if not C.armed then C.arms = (C.arms or 0) + 1 end
    end
    if C.p2 and C.p1 and S.stage == "ready" and C.play and cam.on and C.n % 30 == 0 then try("stray", stray) if not C.two.down then try("rearm", rearm) end end
    if C.p1 and C.play and C.n % 30 == 0 then try("endless ammunition", C.endless_step) end
    if C.p1 then try("what is for both", C.both.step) try("giving", C.gift.step) end
    if C.n % 120 == 0 and C.p1 and C.p2 and S.stage == "ready" and C.play then try("arms of the players", C.grip.known) end
    if (C.n % 600 == 0 or C.noted ~= (C.bag.closed or 0) + loot.taken) and C.n % 30 == 0 and C.p2 and C.armed and S.stage == "ready" and C.play and not C.bag.on then
        C.noted = (C.bag.closed or 0) + loot.taken      -- now and then, and after something changed
        try("its case", C.remember)
    end
    if C.p2 and C.p1 and S.stage == "ready" and C.play and cam.on then try("health", health) else hurt.clock = nil end
    if C.hands.spare[1] then try("controller of player 2", C.hands.step) end
    try("menu of the co-op", C.board_step)
    try("control", control)
    try("vibration", C.feel.step)
    try("vibration", C.feel.buzz)
end)
re.on_pre_application_entry("BeginRendering", function() try("panels of the case", C.pane.mask.last) end)
re.on_application_entry("LateUpdateBehavior", function()
    try("left hand on the gun", C.grip.step)
    try("bones of the look", cast.fit.step)
    try("left hand on the gun", C.grip.last)
    try("hip of the look", cast.hip.step)
    if C.n % 2 == 0 and ready >= 16 then
        C.menu = try("menus", menu_open)
        if C.menu then C.ask = nil              -- it is already there
        elseif C.ask and C.n - C.ask < 60 then C.menu = true end
        if cam.go and (cam.on or cam.whole) then try("full screen", whole, C.menu == true) end
    end
    if C.n % 5 == 0 then try("screen", split, C.play == true and C.p1 ~= nil and S.stage == "ready") end
    if cam.on and cam.same and #cam.same > 0 and C.n % 3 == 0 then
        local p = cam.same[C.n // 3 % #cam.same + 1]
        if p and cam.go:call("get_Valid") == true and cam.mgo and cam.mgo:call("get_Valid") == true then try("colors", follow, p[1], p[2]) end
    end
    try("second interface", C.twin.step)
    try("models of the case", C.model.step, C.bag)
    try("camera 2", aim_camera)
    try("lights of the players", C.lamp.step)
    try("models of the case", C.model.aim)
    if cam.on and not cam.whole then try("interfaces", interfaces) end
    try("icons of player 2", C.twin.settle)
    try("inventory of player 2", C.bag.step)
    try("panels of the case", C.pane.step)
    try("fog", C.fog.step)
    try("PSSR", C.pssr.step)
end)
local function half_two()                      -- what is drawn for player 2
    if not C.two.down and not C.bag.on then try("door icon", door_icon) try("melee prompt", melee.draw) try("warning", C.sign.draw) end
    if C.bag.on then try("inventory of player 2", C.bag.draw) end
    if C.p2 then try("health bar", health_bar) try("items", loot.draw) end
    local blind = C.n - (C.lens.blind or -9) < 3         -- a gun with a scope has its reticle on the glass, and nobody is looking through it
    local bare = C.aim and C.armed and not C.lens.on and (blind or not C.twin.on(80) and C.n - (C.laser or -99) > 10)       -- a gun with a laser has no reticle
    if bare then C.unseen = (C.unseen or 0) + 1 end
    if bare and (blind or not C.twin.usable(80) or C.unseen > 45) then         -- where player 2 shoots, the middle of its half, if the reticle of the game does not come
        local open = 5 + 9 * (C.m or 0) + (C.shots ~= C.shot_seen and 12 or 0)      -- wider when walking or after a shot
        C.shot_seen = C.shots
        C.open = (C.open or open) + (open - (C.open or open)) * (open > (C.open or 0) and 0.6 or 0.12)
        for _, a in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local x, y = 1440 + a[1] * (C.open + 8), 540 + a[2] * (C.open + 8)
            local w, h = a[1] ~= 0 and 16 or 1.4, a[1] ~= 0 and 1.4 or 16
            draw.filled_rect(x - w / 2 - 0.8, y - h / 2 - 0.8, w + 1.6, h + 1.6, 0x50000000)
            draw.filled_rect(x - w / 2, y - h / 2, w, h, 0xE0FFFFFF)
        end
    end
end
re.on_frame(function()
    if C.n == 1 then log.info("build " .. C.BUILD) log.info((C.set.messages and "@" or "") .. C.VERSION .. (__arsenal and " with test weapons" or "") .. " is ready. Load your game. Player 2 joins with its touchpad held and Options.") end
    if C.n % ((C.reports or 0) < 40 and 1800 or 9000) == 0 and C.n > 0 then
        local frames = C.n - (C.pulsed or 0)
        C.pulsed = C.n
        local h, m, k, a, x, all, most, threads, met = __stats()
        log.info(string.format("pulse: frame %d, co-op %.2f ms (max %.1f), hooks %d, waits %d, memory %d KB; run by %d threads of the game, two at the same moment %d times", C.n, a, x, h, m, k, threads or 0, met or 0))
        local l, out = {}, { {}, {} }
        for name, t in pairs(C.time) do l[#l + 1] = { t[1] * 1000 / frames, t[2] * 1000, name } end      -- some steps are part of others
        for by = 1, 2 do
            table.sort(l, function(p, q) if p[by] ~= q[by] then return p[by] > q[by] end return p[3] < q[3] end)
            for i = 1, math.min(by == 1 and 7 or 5, #l) do out[by][i] = string.format("%s %.2f", l[i][3], l[i][by]) end
        end
        C.time = {}
        log.info(string.format("ms in a frame: hooks %.2f (%s); steps: %s; the longest ones: %s", all, most, table.concat(out[1], ", "), table.concat(out[2], ", ")))
    end
    if cam.on then try("half of player 2", half_two) end
    try("menu of the co-op", C.board.draw)      -- on top of everything else
end)
