-- Draws the mod with the game's own GUI: every rectangle, circle or text requested through
-- draw.* / imgui.* becomes a via.gui.Rect / Circle / Text element. Elements are pooled and only what
-- changed is touched. In split screen there is one layer per half, since each half is its own output.
local W, H = 1920, 1080
local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt
local UI = { ready = false, note = nil }
__draw = UI

---------------------------------------------------------------- requested this frame
local function blank() return { r = {}, c = {}, t = {}, g = {}, f = {}, i = {}, k = {} } end   -- k: the order they were requested in, bottom to top
local cur = blank()
local LIM = { r = 1400, c = 160, t = 260, g = 1, f = 1, i = 90 }     -- g, f and i: pictures of the game: gun, knife, items
local function add(k, v) local l = cur[k] if #l < LIM[k] then l[#l + 1] = v cur.k[#cur.k + 1] = k end end
local function rect(x, y, w, h, col)
    if w < 0 then x, w = x + w, -w end
    if h < 0 then y, h = y + h, -h end
    if w <= 0 or h <= 0 or col >> 24 == 0 or x >= W or y >= H or x + w <= 0 or y + h <= 0 then return end
    add("r", { x, y, w, h, col & 0xFFFFFFFF })
end
local function circle(x, y, r, col, inner)
    if r > 0 and col >> 24 ~= 0 then add("c", { x - r, y - r, 2 * r, 2 * r, col & 0xFFFFFFFF, inner or 0 }) end
end
-- four points: a rectangle if it is one, otherwise strips
local function quad(x1, y1, x2, y2, x3, y3, x4, y4, col)
    local px, py = { x1, x2, x3, x4 }, { y1, y2, y3, y4 }
    local lx, hx = min(x1, x2, x3, x4), max(x1, x2, x3, x4)
    local ly, hy = min(y1, y2, y3, y4), max(y1, y2, y3, y4)
    if hy - ly < 0.01 or hx - lx < 0.01 then return end
    local square = true
    for i = 1, 4 do
        if not ((abs(px[i] - lx) < 0.3 or abs(px[i] - hx) < 0.3) and (abs(py[i] - ly) < 0.3 or abs(py[i] - hy) < 0.3)) then square = false end
    end
    if square and abs((x1 * y2 - x2 * y1 + x2 * y3 - x3 * y2 + x3 * y4 - x4 * y3 + x4 * y1 - x1 * y4) / 2) > (hx - lx) * (hy - ly) * 0.98 then
        return rect(lx, ly, hx - lx, hy - ly, col)
    end
    local flat = hx - lx < hy - ly                       -- strips along the short side
    local a, b, lo, hi = px, py, ly, hy
    if flat then a, b, lo, hi = px, py, ly, hy else a, b, lo, hi = py, px, lx, hx end
    local n = max(2, min(40, math.ceil(hi - lo)))
    local s = (hi - lo) / n
    for i = 0, n - 1 do
        local m, u, v = lo + (i + 0.5) * s, nil, nil
        for j = 1, 4 do
            local k = j % 4 + 1
            local p, q = b[j], b[k]
            if (p <= m and q > m) or (q <= m and p > m) then
                local z = a[j] + (a[k] - a[j]) * (m - p) / (q - p)
                u, v = u and min(u, z) or z, v and max(v, z) or z
            end
        end
        if u and v - u > 0.05 then
            if flat then rect(u, lo + i * s, v - u, s, col) else rect(lo + i * s, u, s, v - u, col) end
        end
    end
end
local d = draw
d.world_to_screen = nil                                  -- the mod brings its own
d.filled_rect = rect
d.outline_rect = function(x, y, w, h, c) rect(x, y, w, 1, c) rect(x, y + h - 1, w, 1, c) rect(x, y, 1, h, c) rect(x + w - 1, y, 1, h, c) end
d.filled_circle = function(x, y, r, c) circle(x, y, r, c) end
d.outline_circle = function(x, y, r, c) circle(x, y, r, c, r > 2 and (r - 1.2) / r or 0) end
d.filled_quad = quad
-- A picture of the game: k is "g", "f" or "i", UI.like[k] what UI.study read from a texture of the game, set(o) picks its image.
-- The texture of the game is only read: copyProperties, called on ours, wrote on the one of player 1 instead.
UI.like = {}
local TRAITS = { "AssetType", "UVType", "AlphaChannelType", "SamplerType", "ReverseType", "IgnoreAlpha", "UVSequence", "UVSequenceNo", "UVPatternNo" }
-- not the corners (U0, UVU...): they share their place with the numbers of the sequence, and writing them left a blank picture
function UI.study(o)
    local out, text = {}, {}
    for _, n in ipairs(TRAITS) do
        local ok, v = pcall(o.call, o, "get_" .. n)
        if ok and v ~= nil then
            if type(v) == "userdata" then v = v:add_ref() end
            out[#out + 1] = { "set_" .. n, v }
            text[#text + 1] = n .. " " .. tostring(v)
        end
    end
    local ok, v = pcall(o.call, o, "getTexture")
    if ok and v then out[#out + 1] = { "setTexture", v:add_ref() } text[#text + 1] = "texture" end
    return out, table.concat(text, ", ")
end
d.picture = function(k, x, y, w, h, col, id, set) if UI.like[k] and w > 0 then add(k, { x, y, w, h, col & 0xFFFFFFFF, id, set }) end end
d.outline_quad = function() end
d.line = function(x1, y1, x2, y2, c)
    local dx, dy = x2 - x1, y2 - y1
    local l = max(0.001, sqrt(dx * dx + dy * dy))
    local nx, ny = -dy / l * 0.6, dx / l * 0.6
    quad(x1 + nx, y1 + ny, x2 + nx, y2 + ny, x2 - nx, y2 - ny, x1 - nx, y1 - ny, c)
end

------------------------------------------------------------------------------- text
-- advance of each glyph (32 to 126) in hundredths of its size, measured on console with the game's font 0
local ADV, DEF = {}, 600
for i, w in ipairs({ 33, 25, 36, 68, 58, 87, 75, 22, 41, 41, 47, 61, 26, 42, 26, 46, 68, 68, 68, 68, 68, 68, 68, 68, 68, 68, 35, 35, 56, 61, 56, 54, 90, 74, 65, 76, 83, 59, 60, 88, 83, 30, 47, 71, 56, 97, 82, 92, 62, 92, 66, 58, 64, 81, 74, 108, 76, 71, 69, 40, 46, 40, 50, 50, 33, 57, 65, 53, 64, 60, 35, 60, 58, 26, 26, 54, 27, 86, 58, 65, 65, 64, 35, 42, 36, 58, 52, 74, 53, 53, 49, 34, 28, 34, 61 }) do ADV[31 + i] = w * 10 end
UI.adv = ADV
local EM = 0.895                                         -- from line height (imgui) to font size
local UP = 0.28                                          -- the game's font sits this much lower (in line heights), measured on screen
local size, sizes, cx, cy, x0 = 16, {}, 8, 8, 8
-- PlayStation button names (display only; the mod itself is unchanged)
local PS = { LB = "L1", RB = "R1", LT = "L2", RT = "R2", LS = "L3", RS = "R3" }
local function plain(s)
    s = tostring(s):gsub("%%%%", "%%")
    if #s <= 2 then return PS[s] or s end
    if s:find("[LR][BTS]") then s = s:gsub("%f[%w][LR][BTS]%f[%W]", PS) end
    if s:find("Start + Back", 1, true) then s = s:gsub("Start %+ Back", "Touchpad + Options") end
    return s
end
local function width(s, px)
    local best, w = 0, 0
    for _, ch in utf8.codes(utf8.len(s) and s or "?") do
        if ch == 10 then best, w = max(best, w), 0 else w = w + (ADV[ch] or DEF) end
    end
    return max(best, w) * px * EM / 1000
end
UI.width = width
local function text(s, x, y, col, px, slot) if s ~= "" and col >> 24 ~= 0 then add("t", { x, y, px or size, col & 0xFFFFFFFF, s, slot or 0 }) end end
local function flow(s, col)
    s = plain(s)
    text(s, cx, cy, col)
    local _, nl = s:gsub("\n", "")
    UI.lx, UI.ly = cx + width(s, size), cy
    cx, cy = x0, cy + (nl + 1) * size * 1.25
end
d.text = function(s, x, y, c) text(plain(s), x, y, c) end
local g = imgui
g.push_font_size = function(n) sizes[#sizes + 1] = size size = max(6, min(200, tonumber(n) or 16)) end
g.pop_font_size = function() size = table.remove(sizes) or 16 end
g.push_font = function() sizes[#sizes + 1] = size end
g.pop_font = g.pop_font_size
g.calc_text_size = function(s)
    s = plain(s)
    local _, nl = s:gsub("\n", "")
    return Vector2f.new(width(s, size), (nl + 1) * size)
end
g.set_next_window_pos = function(p) if p then UI.nx, UI.ny = p.x, p.y end end
g.begin_window = function() x0 = (UI.nx or 60) + 8 cx, cy = x0, (UI.ny or 60) + 8 UI.nx, UI.ny = nil, nil return true end
g.end_window = function() end
g.set_cursor_screen_pos = function(p) cx, cy = p.x, p.y end
g.text = function(s) flow(s, 0xFFFFFFFF) end
g.text_colored = function(s, c) flow(s, c or 0xFFFFFFFF) end
g.same_line = function() if UI.lx then cx, cy = UI.lx + 8, UI.ly end end
g.spacing = function() cy = cy + 6 end
g.new_line = function() cy = cy + size end
g.tree_node = function() return false end                -- the REFramework panel does not exist here

------------------------------------------------------------------------ game elements
local T = {}
local function M(t, n)                                   -- a type's method, looked up once
    local k = t .. n
    local m = T[k]
    if not m then m = sdk.find_type_definition(t):get_method(n) T[k] = m end
    return m
end
local KIND = { r = "via.gui.Rect", c = "via.gui.Circle", t = "via.gui.Text", g = "via.gui.Texture", f = "via.gui.Texture", i = "via.gui.Texture" }
local vsize, vcol
local function set_size(t, o, n, w, h) vsize:set_field("w", w + 0.0) vsize:set_field("h", h + 0.0) M(t, n):call(o, vsize) end
local function set_color(t, o, c) vcol:set_field("rgba", c) M(t, "set_Color"):call(o, vcol) end
-- The game rejects two siblings with the same name, and new elements have none. There is no set_Name:
-- the name is a UTF-16 pointer at +0x10 (only freed when owned). It is pointed at the text of a game
-- String that stays retained and is shared between layers.
local names = {}
local function name_ptr(k, i)
    local s = k .. i .. "_ps5"
    local v = names[s]
    if not v then v = sdk.create_managed_string(s):add_ref() names[s] = v end
    return v:get_address() + 0x14
end
local function make(host, k)
    local t = KIND[k]
    local o = sdk.create_instance(t)
    if not o then return nil end
    o = o:add_ref()
    host.made = (host.made or 0) + 1
    -- It is created pointing at a fixed empty string (not null), so always overwrite it.
    -- Bit 0x20 of +0x50 (0x40 in RE2 and RE3) means "the name is mine, free it": this one is not, so clear it.
    local was, flags = o:read_qword(0x10), o:read_dword(0x50)
    o:write_qword(0x10, name_ptr(k, host.made))
    if flags & 0x20 ~= 0 then o:write_dword(0x50, flags & ~0x20) end
    if not UI.named then
        UI.named = true
        log.info(string.format("[draw] initial name %x, flags %x; now '%s'", was, flags, tostring(o:call("get_Name"))))
    end
    local ok = host.view:call("addChild", o)
    if ok ~= true then
        -- fallback: clone one already attached; that path names the copy by itself
        local first = host[k][1]
        local dup = first and first.o:call("duplicate", k .. host.made .. "_ps5")
        if not UI.diag then
            UI.diag = true
            log.info(string.format("[draw] addChild returned %s (%s %d, initial name %x, flags %x); clone %s", tostring(ok), t, host.made, was, flags, tostring(dup)))
            local c, i = host.view:call("get_Child"), 0
            while c and i < 6 do
                log.info(string.format("[draw]   child %d: %s '%s' order %s, +10 %x +30 %x +38 %x +50 %x, view %x", i, c:get_type_definition():get_full_name(), tostring(c:call("get_Name")),
                    tostring(c:call("get_Priority")), c:read_qword(0x10), c:read_qword(0x30), c:read_qword(0x38), c:read_dword(0x50), host.view:get_address()))
                c, i = c:call("get_Next"), i + 1
            end
        end
        if not dup then return nil end
        o = dup:add_ref()
    end
    o:call("set_ControlPoint", 0)
    for _, a in ipairs(UI.like[k] or {}) do
        local fine, e = pcall(o.call, o, a[1], a[2])
        if not fine and not UI.traits then UI.traits = true log.info("[draw] " .. a[1] .. ": " .. tostring(e)) end
    end
    if k == "t" then
        o:call("set_AutoWrap", false) o:call("set_DisableMessageTag", true)
        o:call("set_PageAlignment", 0) o:call("set_LetterAlignment", 0)
        o:call("set_GlowEnable", false) o:call("set_ShadowEnable", false)
        set_size(t, o, "set_RegionSize", 1900, 200)
    elseif k == "c" then o:call("set_Subdiv", 32) end
    return { o = o, t = t, on = true }
end
local function put(host, k, e, v)
    local o, t, sx, sy = e.o, e.t, host.sx, host.sy
    if e.p ~= e.want then M("via.gui.PlayObject", "set_Priority"):call(o, e.want) e.p = e.want end
    local x, y = (v[1] - host.x) * sx, (v[2] - (k == "t" and v[3] * UP or 0) - host.y) * sy
    if e.x ~= x or e.y ~= y then M(t, "set_Position"):call(o, Vector3f.new(x, y, 0)) e.x, e.y = x, y end
    if k == "t" then
        local fw, fh = v[3] * EM * sx, v[3] * EM * sy
        if e.w ~= fw or e.h ~= fh then set_size(t, o, "set_FontSize", fw, fh) e.w, e.h = fw, fh end
        if e.col ~= v[4] then set_color(t, o, v[4]) e.col = v[4] end
        if e.slot ~= v[6] then M(t, "set_FontSlot"):call(o, v[6]) e.slot = v[6] end
        if e.s ~= v[5] then M(t, "set_Message"):call(o, v[5]) e.s = v[5] end
    else
        local w, h = v[3] * sx, v[4] * sy
        if e.w ~= w or e.h ~= h then set_size(t, o, "set_Size", w, h) e.w, e.h = w, h end
        if e.col ~= v[5] then set_color(t, o, v[5]) e.col = v[5] end
        if v[7] and e.id ~= v[6] then v[7](o) e.id = v[6] end
        if k == "c" and e.inner ~= v[6] then M(t, "set_InnerRatio"):call(o, v[6] + 0.0) e.inner = v[6] end
    end
    if not e.on then M("via.gui.PlayObject", "set_Visible"):call(o, true) e.on = true end
end

------------------------------------------------------------------------------- layers
local GO, GUI = "via.GameObject", "via.gui.GUI"
local DONORS = { "Gui_ui3121", "Gui_ui3120", "Gui_ui3020" }          -- seen to work; otherwise, the first one that is not of a cutscene
local hosts, n, wait = {}, 0, 0
local function comp(go, t) return go and go:call("getComponent(System.Type)", sdk.typeof(t)) end
local function scene() return sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene") end
local function main_out()                                -- output and region of the main camera
    local v = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_MainView")
    local cam = v and v:call("get_PrimaryCamera")
    local ro = cam and comp(cam:call("get_GameObject"), "via.render.RenderOutput")
    if not ro then return nil end
    local r = ro:call("get_Region")
    return ro:call("get_RenderOutputID"), r:get_field("r"), r:get_field("b")
end
local function build(i, out)
    local sc = scene()
    local src, sgui
    local first = i == 2 and hosts[1]                    -- what already draws one half also draws the other
    if first and first.view and M(GUI, "get_Asset"):call(first.gui) then src, sgui, UI.donor = first.go, first.gui, "layer 1" end
    for _, name in ipairs(sgui and {} or DONORS) do
        src = sc and sc:call("findGameObject(System.String)", name)
        sgui = src and comp(src, GUI)
        if sgui and M(GUI, "get_Asset"):call(sgui) then UI.donor = name break end
        sgui = nil
    end
    if not sgui and sc then
        local all = sc:call("findComponents(System.Type)", sdk.typeof(GUI))
        for _, c in ipairs(all and all:get_elements() or {}) do
            if M(GUI, "get_Asset"):call(c) and c:call("get_Ready") == true then
                sgui, src = c, c:call("get_GameObject")
                UI.donor = src and tostring(src:call("get_Name"))
                -- the GUI of a cutscene loads and reports itself ready, but nothing put in it is ever seen
                if src and not UI.donor:find("Timeline") and not UI.donor:find("^re4coop") then break end
                sgui = nil
            end
        end
    end
    if not sgui then return nil end
    local go = sdk.find_type_definition(GO):get_method("create(System.String, via.Folder)"):call(nil, "re4coop_ps5_ui" .. i, src:call("get_Folder"))
    if not go then return nil end
    go = go:add_ref()
    local gui = go:call("createComponent(System.Type)", sdk.typeof(GUI))
    if not gui then return nil end
    gui = gui:add_ref()
    local seg = M(GUI, "get_Segment"):call(sgui) or 0
    gui:call("set_Segment", seg)
    gui:call("set_RenderOutputID", out)
    gui:call("set_Asset", M(GUI, "get_Asset"):call(sgui))
    log.info(string.format("[draw] output %d: segment %d", out, seg))
    return { go = go, gui = gui, r = {}, c = {}, t = {}, g = {}, f = {}, i = {}, src = UI.donor, age = 0, seg = seg, own = seg }
end
local function prepare(h)                                -- once loaded: hide its original content, leaving an empty view
    if h.view then return true end
    h.age = h.age + 1
    if h.gui:call("get_Ready") ~= true then return false end
    local v = h.gui:call("get_View")
    if not v then return false end
    v = v:add_ref()
    local c, k = v:call("get_Child"), 0
    while c and k < 200 do c:call("set_ForceInvisible", true) c, k = c:call("get_Next"), k + 1 end
    h.go:call("set_DrawSelf", true)
    h.view = v
    log.info(string.format("[draw] layer ready: base %s, %d elements hidden, output %s", tostring(h.src), k, tostring(h.gui:call("get_RenderOutputID"))))
    return true
end
local function inside(h, k, v)
    local w = k == "t" and width(v[5], v[3]) or v[3]
    return v[1] < h.x2 and v[1] + w > h.x and v[2] < h.y2 and v[2] + (k == "t" and v[3] or v[4]) > h.y
end
-- Priority decides what is on top (higher = above; the game uses up to 8191). Keep the priority
-- each element already had while it keeps increasing, to touch as little as possible.
local TOP, GAP = 8000, 4
local function flush(list)
    for _, h in ipairs(hosts) do
        if h.use and h.view then
            local budget = 60                                -- new elements per frame
            local at, used, show, shown, full = { r = 0, c = 0, t = 0, g = 0, f = 0, i = 0 }, { r = 0, c = 0, t = 0, g = 0, f = 0, i = 0 }, {}, 0, {}
            local prev = 0
            for _, k in ipairs(list.k) do
                at[k] = at[k] + 1
                local v = list[k][at[k]]
                if not full[k] and inside(h, k, v) then
                    local pool, m = h[k], used[k] + 1
                    local e = pool[m]
                    if not e and budget > 0 then
                        budget = budget - 1
                        e = make(h, k)
                        if not e and not UI.bad then UI.bad = true log.info("[draw] could not create " .. KIND[k]) end
                        pool[m] = e
                    end
                    if e then
                        used[k] = m
                        local p = e.p or 0
                        if p <= prev then p = prev + GAP end
                        e.want, prev = p, p
                        shown = shown + 1
                        show[shown] = { k, e, v }
                    else full[k] = true end
                end
            end
            if prev > TOP then for i = 1, shown do show[i][2].want = i * GAP end end
            for i = 1, shown do local x = show[i] put(h, x[1], x[2], x[3]) end
            for k, m in pairs(used) do
                local pool = h[k]
                for i = m + 1, h["n" .. k] or 0 do
                    local e = pool[i]
                    if e.on then M("via.gui.PlayObject", "set_Visible"):call(e.o, false) e.on = false end
                end
                h["n" .. k] = m
                if m > (h["max" .. k] or 0) and n % 60 == 0 then h["max" .. k] = m log.info(string.format("[draw] output %s: %d %s visible", tostring(h.out), m, KIND[k])) end
            end
        end
    end
end
local ABOVE = 49                                          -- GuiSegmentOrder.MENU_HIGHEST: over what the game shows while playing
function UI.raise(on) if (UI.above or false) ~= on then UI.above, UI.ready = on, false end end      -- for a menu of ours
local function layers()
    local out, r, b = main_out()
    if not out then return false end
    local half = __coop and __coop.view                      -- share of the screen player 1 has while the co-op splits it
    if half then out, r, b = 1, half, 1 end
    local split = half ~= nil
    local two = __coop and __coop.out2 or 2                  -- what is only for half 2
    local want = split and { { 1, 0, 0, r, b }, r < 0.9 and { two, r, 0, 1, 1 } or { two, 0, b, 1, 1 } } or { { UI.full or 31, 0, 0, 1, 1 } }
    for i = 1, 2 do
        local w, h = want[i], hosts[i]
        if h and h.go:call("get_Valid") ~= true then hosts[i], h = nil, nil end
        if w then
            if not h and i == 2 and not (hosts[1] and hosts[1].view) then break end      -- it is made from the first one
            if not h then h = build(i, w[1]) hosts[i] = h end
            if not h then return false end
            h.x, h.y, h.x2, h.y2 = w[2] * W, w[3] * H, w[4] * W, w[5] * H
            h.sx, h.sy = 1 / (w[4] - w[2]), 1 / (w[5] - w[3])
            h.use, h.out = true, w[1]
            if h.gui:call("get_RenderOutputID") ~= w[1] then h.gui:call("set_RenderOutputID", w[1]) end
            local seg = UI.above and max(h.own, ABOVE) or h.own
            if h.seg ~= seg then h.seg = seg h.gui:call("set_Segment", seg) end
            prepare(h)
            if h.view and h.shown ~= true then h.go:call("set_DrawSelf", true) h.shown = true end
        elseif h then
            h.use = false
            if h.shown ~= false then h.go:call("set_DrawSelf", false) h.shown = false end
        end
    end
    return true
end

-- hides everything and stops drawing; the elements go away with the scene
function UI.clear()
    local k = 0
    for i, h in pairs(hosts) do
        if h.go:call("get_Valid") == true then h.go:call("set_DrawSelf", false) k = k + 1 end
        hosts[i] = nil
    end
    UI.off = true
    return k
end
local broken = 0
re.on_frame(function()
    n = n + 1
    local list = cur
    cur = blank()
    size, sizes = 16, {}
    UI.last = list
    if UI.off or broken > 5 or n < wait then return end
    if not vsize then
        vsize = ValueType.new(sdk.find_type_definition("via.Size"))
        vcol = ValueType.new(sdk.find_type_definition("via.Color"))
    end
    if #list.k == 0 and not hosts[1] and not UI.play then return end
    local ok, e = pcall(function()
        if n % 5 == 0 or not UI.ready then UI.ready = layers() end
        if not UI.ready then wait = n + 30 return end
        flush(list)
    end)
    if not ok then
        broken = broken + 1
        log.info("[draw] error: " .. tostring(e))
        hosts, UI.ready, wait = {}, false, n + 60
    elseif UI.ready and n % 600 == 0 then broken = 0 end
end)
