-- Self test: reads the game, draws a sign, changes the health for an instant and hooks damage.
-- Everything is put back. Lines starting with @ are shown as console notifications.
local HPC = sdk.find_type_definition("chainsaw.HitPoint")
local CUR = "<CurrentHitPoint>k__BackingField"
local WHITE, GREEN, YELLOW, BACK = 0xFFFFFFFF, 0xFF60FF60, 0xFF40E0FF, 0xB0000000
local n, stage, wait, t0, tries = 0, "find", 0, 0, 0
local note, pads_n, pads_s, life = "Testing...", 0, nil, nil
local once = {}
local function first(k, f)                  -- extra information: an error here does not stop the test
    if once[k] then return end
    local ok, e = pcall(f)
    once[k] = true
    if not ok then log.info("'" .. k .. "' unavailable: " .. tostring(e)) end
end

local function manager() return sdk.get_managed_singleton("chainsaw.CharacterManager") end
local function player()
    local cm = manager()
    local c = cm and cm:call("getPlayerContextRef()")
    local h = c and c:call("get_HitPoint")
    -- while the player is protected (cutscenes, menus) damage does not count: wait for it to end
    if h and h:call("get_DefaultHitPoint") > 0 and h:call("get_CurrentHitPoint") > 0 and not h:call("get_NoDamage") then return h, c end
end
local function hp(h)
    local a, b = h:call("get_CurrentHitPoint"), h:get_field(CUR)
    assert(a == b, "the two health readings differ: " .. a .. " and " .. b)
    return a
end

---------------------------------------------------------------- notes for the co-op
local SM = sdk.find_type_definition("via.SceneManager")
local function native(m) return sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), SM, m) end
local function pads()
    local devs = sdk.call_native_func(nil, sdk.find_type_definition("via.hid.GamePad"), "get_ConnectingDevices")
    local out, real = {}, 0
    for i = 0, (devs and devs:call("get_Count") or 0) - 1 do
        local d = devs:call("get_Item", i)
        if d then
            local kind, det, mer = d:call("get_DeviceKind"), d:call("get_DeviceKindDetails"), d:call("get_Merged")
            if kind == 1 and mer ~= true and det ~= 1 then real = real + 1 end
            out[#out + 1] = string.format("%s/%s/%s id %s", tostring(kind), tostring(det), tostring(mer), tostring(d:call("get_UniqueId")))
        end
    end
    return real, table.concat(out, " | ")
end
local function screen()
    local v = native("get_MainView")
    local cam = v and v:call("get_PrimaryCamera")
    local go = cam and cam:call("get_GameObject")
    local ro = go and go:call("getComponent(System.Type)", sdk.typeof("via.render.RenderOutput"))
    if not ro then log.info("screen: the camera has no RenderOutput") return end
    local r = ro:call("get_Region")
    log.info(string.format("screen: camera '%s', output %s, region %.2f %.2f %.2f %.2f", tostring(go:call("get_Name")), tostring(ro:call("get_RenderOutputID")),
        r:get_field("l"), r:get_field("t"), r:get_field("r"), r:get_field("b")))
end
local function interfaces()
    local sc = native("get_CurrentScene")
    log.info("scene: " .. tostring(sc and sc:call("get_Name")))
    local all = sc and sc:call("findComponents(System.Type)", sdk.typeof("via.gui.GUI"))
    local k = 0
    for i, g in ipairs(all and all:get_elements() or {}) do
        local go = g:call("get_GameObject")
        k = i
        if i <= 80 then log.info(string.format("interface %s: output %s, layer %s, ready %s", tostring(go and go:call("get_Name")), tostring(g:call("get_RenderOutputID")), tostring(g:call("get_Segment")), tostring(g:call("get_Ready")))) end
    end
    log.info("interfaces: " .. k)
end
local function show(what, c)
    if not c then log.info(what .. ": none") return end
    local go = c:call("get_BodyGameObject")
    local p = c:call("get_Position")
    log.info(string.format("%s: %s, kind %s, object '%s', position %.2f %.2f %.2f", what, c:get_type_definition():get_full_name(),
        tostring(c:call("get_KindID")), tostring(go and go:call("get_Name")), p.x, p.y, p.z))
end
local function people(c)
    local cm = manager()
    show("player", c)
    show("partner", cm:call("getPartnerContextRef()"))
    -- getControlTarget does not check its index: never go past the end of the list
    local slots = cm:call("get_ControlTargets")
    local many = slots and slots:get_size() or 0
    log.info("control slots: " .. many)
    for i = 0, many - 1 do show("control " .. i, cm:call("getControlTarget", i)) end
    for _, l in ipairs({ "get_PlayerContextList", "get_PartnerContextList", "get_EnemyContextList" }) do
        local all = cm:call(l)
        log.info(l .. ": " .. (all and tostring(all:call("get_Count")) or "missing"))
    end
    local f, g = cm:get_field("<PlayerManager>k__BackingField"), cm:call("get_PlayerManager")
    log.info("object field: " .. ((f and g and f:get_address() == g:get_address()) and "matches its getter" or "does NOT match"))
end

---------------------------------------------------------------- damage hook
local mode, inside, seen, hits, other = "watch", false, 0, 0, 0
local P                                     -- address of the player's health object
local function pre(args)
    local obj = sdk.to_managed_object(args[2])
    local dmg = sdk.to_int64(args[3]) & 0xFFFFFFFF
    local st = thread.get_hook_storage()
    st.obj, st.dmg, st.before, st.inside = obj, dmg, obj:call("get_CurrentHitPoint"), inside
    if not inside then return end
    seen = seen + 1
    if mode == "skip" then return sdk.PreHookResult.SKIP_ORIGINAL end
    if mode == "change" then args[3] = sdk.to_ptr(10) end
end
local function post(ret)
    local st = thread.get_hook_storage()
    if st.obj and not st.inside and st.dmg > 0 then
        local after, mine = st.obj:call("get_CurrentHitPoint"), st.obj:get_address() == P
        if mine then hits = hits + 1 else other = other + 1 end
        if mine and hits <= 40 or not mine and other <= 25 then
            log.info(string.format("hit on %s: %d damage, health %d -> %d", mine and "the player" or "someone else", st.dmg, st.before, after))
        end
    end
    return ret
end
local function hit(h, m, start)
    mode, inside = m, true
    local ok, e = pcall(h.call, h, "addDamage", 100)
    inside = false
    local ok2, r = pcall(hp, h)
    h:set_field(CUR, start)                 -- the health is always restored
    assert(ok, e) assert(ok2, r)
    return r
end

local function step()
    local h, c = player()
    if not h then wait, life = 0, nil return end
    wait = wait + 1
    if wait < 12 then return end            -- about 3 seconds with the player ready
    P, life = h:get_address(), h:call("get_CurrentHitPoint")
    if stage == "find" then
        __in_game()
        first("character", function() people(c) end)
        first("screen", screen)
        first("interfaces", interfaces)
        local start = hp(h)
        h:set_field(CUR, 600)
        local mid = hp(h)
        h:set_field(CUR, start)
        local back = hp(h)
        log.info(string.format("write: health %d -> %d -> %d", start, mid, back))
        assert(mid == 600 and back == start, "the health did not change as requested")
        sdk.hook(HPC:get_method("addDamage"), pre, post)
        stage = "hook"
    elseif stage == "hook" then
        local start = hp(h)
        if start <= 150 then return end
        local a = hit(h, "watch", start)
        if seen == 0 then                   -- the payload is still installing it
            tries = tries + 1
            assert(tries < 40, "the hook never became active")
            return
        end
        local b, d = hit(h, "skip", start), hit(h, "change", start)
        log.info(string.format("hit of 100 at health %d: normal %d, skipped %d, changed to 10 %d, at the end %d", start, a, b, d, hp(h)))
        assert(a == start - 100, "the normal hit was wrong")
        assert(b == start, "could not skip it")
        assert(d == start - 10, "could not change the damage")
        note = "Reads, writes and hooks: OK"
        log.info("@All OK. For 60 seconds, look for the RE4 CO-OP sign and play normally.")
        stage, t0 = "play", os.clock()
    elseif stage == "play" and os.clock() - t0 >= (__short or 60) then
        stage, t0 = "leaving", os.clock()
        log.info("sign: " .. (__draw.ready and "drawn" or "could not be drawn") .. ", based on " .. tostring(__draw.donor))
        log.info("layers hidden: " .. tostring(__draw.clear()))
    end
end
local function sign()
    if stage ~= "hook" and stage ~= "play" or not life then return end
    local x, y = 80, 80
    draw.filled_rect(x, y, 620, 150, BACK)
    draw.filled_rect(x, y, 8, 150, GREEN)
    imgui.push_font_size(40) draw.text("RE4 CO-OP", x + 28, y + 14, WHITE) imgui.pop_font_size()
    imgui.push_font_size(24)
    draw.text(note, x + 28, y + 66, GREEN)
    draw.text(string.format("Health %d   Controllers %d", life, pads_n), x + 28, y + 102, YELLOW)
    imgui.pop_font_size()
end
log.info("@Lua is running inside RE4. Load a save you can afford to lose and do not save over it.")
re.on_frame(function()
    n = n + 1
    if stage == "end" then return end
    if stage == "leaving" then            -- a few frames for the game to remove the sign
        if os.clock() - t0 > 2 then
            stage = "end"
            log.info(string.format("@END Lua, reads, writes and hooks work. Controllers: %d. Hits: %d on the player, %d on others.", pads_n, hits, other))
        end
        return
    end
    if n % 30 == 0 then
        local ok, c, s = pcall(pads)
        s = ok and s or "error: " .. tostring(c)
        if ok then pads_n = c end
        if s ~= pads_s then pads_s = s log.info("controllers: " .. s) end
    end
    if n % 15 == 0 then
        local ok, e = pcall(step)
        if not ok then log.info("@FAILED at '" .. stage .. "': " .. tostring(e)) stage = "end" pcall(__draw.clear) return end
    end
    pcall(sign)
end)
