-- The options menu of the co-op: pages, options with their value, help for the chosen one, and the buttons.
-- It knows nothing about the game: it draws with draw.* and imgui.*, in a screen of 1920 x 1080, and is told the rest.
--
--   local menu = coop_menu({
--       game = "RESIDENT EVIL", version = "0.1",
--       lang = function() return "en" end,                  -- "es" for Spanish; anything else is English
--       area = function(player) return 0, 0, 960, 1080 end, -- x, y, width and height of the part of the screen it goes on;
--                                                              for player 0, where the messages for everybody go
--       tap = function(player) end,                         -- both sticks pressed and let go in less than a second
--       changed = function() end,                           -- an option has a new value: time to save them
--       opened = function(player) end, closed = function(player) end,
--       sound = function(what) end,                         -- "open", "close", "page", "move", "change", "ok" or "no"
--       ready = function(player) return true end,           -- may it open now?
--       pages = { { title = { en = "PLAY", es = "JUGAR" }, option, option... }, ... },
--   })
--   Every frame, with what each controller has pressed (via.hid.GamePadButton) and its left stick:
--       menu.step({ { buttons = b, x = 0, y = 0 }, { buttons = b, x = 0, y = 0 } })      -- a missing controller: false
--   In re.on_frame:         menu.draw()
--   menu.open               who has it open, 1 or 2, or nil
--   menu.holds(player)      true while the buttons of that player must not reach the game
--   menu.shut()             closes it, for example because the scene ended
--   menu.say(text, seconds, player)      a message over the game; without a player, for both
--
-- Every text is a string, or { en = , es = }, or a function that gives one of them. An option has label and help, and:
--   action = function() end, close = true          does something, and closes the menu if close is set
--   get, set, values = "switch"                    on or off
--   get, set, values = { { value, text }, ... }    one of a list, or a function that gives the list
--   get, set, min, max, step, unit                 a number
--   value = text                                   nothing to choose, only something to read: the text goes where the values go
--   sure = text                                    with an action: the first press shows this instead of a value, the second one does it
--   enabled = function() return false, why end     cannot be used now; why goes in the line of help
--   head = text                                    not an option: a heading for the ones that follow
local max, min, floor = math.max, math.min, math.floor
local UP, DOWN, LEFT, RIGHT, CROSS, CIRCLE, L1, R1, STICKS = 1, 2, 4, 8, 32, 128, 256, 1024, 4096 | 8192
local WAYS = UP | DOWN | LEFT | RIGHT
local HOLD, FIRST, NEXT = 1, 0.38, 0.09         -- seconds: both sticks to open it, before repeating, between repeats
local WHITE, SOFT, GREY, DARK, LINE, ASK = 0xFFFFFFFF, 0xFFD4D4D4, 0xFFA0A0A0, 0xFF6A6A6A, 0x58FFFFFF, 0xFF80B8F0
local ROW, HEAD = 46, 42

function coop_menu(o)
    local M = { page = 1, at = {}, top = {} }
    local who, notes = { {}, {} }, {}
    local last, ways, again = 0, 0, 0
    local function fine(ok, ...)
        if ok then return ... end
        if not M.failed then M.failed = true log.info("ERROR menu: " .. tostring((...))) end
    end
    local function safe(f, ...) if f then return fine(pcall(f, ...)) end end      -- what the mod gives must not break the menu
    local function tr(t)
        if type(t) == "function" then t = safe(t) end
        if type(t) == "table" then t = safe(o.lang) == "es" and t.es or t.en end
        return t == nil and "" or tostring(t)
    end
    local function usable(x)
        if x.head then return false end
        if not x.enabled then return true end
        local ok, why = safe(x.enabled)
        return ok == true, why
    end
    local function choices(x) if type(x.values) == "function" then return safe(x.values) or {} end return x.values end
    local asked                                 -- the option that has been pressed once and has to be pressed again
    local function value(x)                     -- as it is written
        if asked == x then return tr(x.sure) end
        if not x.get then return tr(x.value) end
        local v = safe(x.get)
        if x.values == "switch" then return tr(v and { en = "On", es = "Sí" } or { en = "Off", es = "No" }) end
        if x.values then for _, c in ipairs(choices(x)) do if c[1] == v then return tr(c[2]) end end end
        if type(v) == "number" and v % 1 == 0 then v = floor(v) end
        return (v == nil and "" or tostring(v)) .. tr(x.unit)
    end
    local function change(x, by)
        local v = safe(x.get)
        if x.values == "switch" then v = not v
        elseif x.values then
            local l, at = choices(x), 0
            for i, c in ipairs(l) do if c[1] == v then at = i end end
            if #l < 2 and at == 1 or #l == 0 then return false end
            v = l[(max(at, 1) - 1 + (at == 0 and 0 or by)) % #l + 1][1]
        else
            local n = min(x.max, max(x.min, (v or x.min) + by * (x.step or 1)))
            if n == v then return false end
            v = n
        end
        safe(x.set, v)
        safe(o.changed)
        return true
    end
    local function pages() return o.pages end
    local function here() return pages()[M.page] end
    local function settle(from, by)             -- the next option that is not a heading, that way
        local l = here()
        local i = from
        for _ = 1, #l do
            i = (i - 1) % #l + 1
            if not l[i].head then break end
            i = i + by
        end
        M.at[M.page] = i
    end
    local function show(p)
        if o.ready and safe(o.ready, p) ~= true then return end
        M.open, M.page, last, ways, asked = p, 1, ~0, 0, nil
        settle(1, 1)
        safe(o.opened, p) safe(o.sound, "open")
    end
    function M.shut()
        local p = M.open
        if not p then return end
        M.open = nil
        who[p].wait = true                      -- the button that closed it is still down: not for the game
        safe(o.closed, p)
    end
    function M.holds(p) return M.open == p or who[p].wait == true end
    function M.say(t, seconds, p) notes[p or 0] = t and { t = t, till = os.clock() + (seconds or 4) } or nil end

    local function press(down, fresh)
        local l = here()
        local x, was = l[M.at[M.page]], asked
        asked = nil
        if down & (L1 | R1) ~= 0 and #pages() > 1 then
            M.page = (M.page - 1 + (down & R1 ~= 0 and 1 or -1)) % #pages() + 1
            if not M.at[M.page] then settle(1, 1) end
            return safe(o.sound, "page")
        elseif down & (UP | DOWN) ~= 0 then
            local by, was = down & DOWN ~= 0 and 1 or -1, M.at[M.page]
            settle(was + by, by)
            if not fresh and (M.at[M.page] - was) * by <= 0 then M.at[M.page] = was return end      -- it goes round only with a new press
            return safe(o.sound, "move")
        elseif down & CIRCLE ~= 0 then
            safe(o.sound, "close")
            return M.shut()
        end
        if not x or down & (LEFT | RIGHT | CROSS) == 0 then return end
        if not usable(x) then return fresh and safe(o.sound, "no") end
        if x.get then
            if down & CROSS ~= 0 and not x.values or not fresh and x.values then return end
            if change(x, down & LEFT ~= 0 and -1 or 1) then safe(o.sound, "change") end
        elseif x.action and down & CROSS ~= 0 then
            if x.sure and was ~= x then asked = x return safe(o.sound, "change") end
            safe(o.sound, "ok")
            if x.close then M.shut() end
            safe(x.action)
        end
    end
    function M.step(pads, now)
        now = now or os.clock()
        for p = 1, 2 do
            local m, b = who[p], pads[p] and pads[p].buttons or 0
            if b & STICKS == STICKS then
                if not m.since then m.since, m.done = now, false end
                if not m.done and now - m.since >= HOLD then
                    m.done = true
                    if M.open == p then safe(o.sound, "close") M.shut() elseif not M.open then show(p) end
                end
            elseif m.since then
                if not m.done and M.open ~= p then safe(o.tap, p) end
                m.since = nil
            end
            if m.wait and M.open ~= p and b & (WAYS | CROSS | CIRCLE | L1 | R1 | STICKS) == 0 then m.wait = nil end
        end
        local d = M.open and pads[M.open]
        if M.open and not d then M.shut() end
        if not M.open then return nil end
        local b, x, y = d.buttons, d.x or 0, d.y or 0
        if b & WAYS == 0 then b = b | (y > 0.6 and UP or y < -0.6 and DOWN or x < -0.6 and LEFT or x > 0.6 and RIGHT or 0) end
        local down = b & ~last
        last = b
        if down ~= 0 then
            ways, again = down & WAYS, now + FIRST
            press(down, true)
        elseif ways ~= 0 and b & ways ~= 0 then
            if now >= again then again = now + NEXT press(b & ways, false) end
        else ways = 0 end
        return M.open
    end

    ---------------------------------------------------------------- how it looks
    local function wide(s, px)
        imgui.push_font_size(px)
        local w = imgui.calc_text_size(s).x
        imgui.pop_font_size()
        return w
    end
    local function write(s, x, y, px, col, side)        -- side: 0.5 centred on x, 1 ending there
        if side then x = x - wide(s, px) * side end
        imgui.push_font_size(px)
        draw.text(s, x, y, col)
        imgui.pop_font_size()
    end
    local function lines(s, px, w)              -- cut where the words end
        local out, now = {}, ""
        for word in s:gmatch("%S+") do
            local t = now == "" and word or now .. " " .. word
            if now ~= "" and wide(t, px) > w then out[#out + 1], now = now, word else now = t end
        end
        if now ~= "" then out[#out + 1] = now end
        return out
    end
    local function button(k, x, y)              -- centred on that point; gives half its width
        if k == "<>" then                       -- left and right
            draw.filled_quad(x - 14, y, x - 4, y - 7, x - 4, y + 7, x - 14, y, WHITE)
            draw.filled_quad(x + 14, y, x + 4, y - 7, x + 4, y + 7, x + 14, y, WHITE)
            return 14
        end
        if #k == 2 then                         -- L1, R1
            draw.filled_rect(x - 10, y - 12, 20, 24, 0xFF5C5C5C)
            draw.filled_circle(x - 10, y, 12, 0xFF5C5C5C) draw.filled_circle(x + 10, y, 12, 0xFF5C5C5C)
            write(k, x, y - 9, 17, WHITE, 0.5)
            return 22
        end
        draw.filled_circle(x, y, 13, 0xFF383838)
        if k == "X" then
            for s = -1, 1, 2 do draw.filled_quad(x - 6.5, y - 5 * s, x - 5, y - 6.5 * s, x + 6.5, y + 5 * s, x + 5, y + 6.5 * s, 0xFFF0B070) end
        else draw.filled_circle(x, y, 7.5, 0xFF6060E8) draw.filled_circle(x, y, 5.2, 0xFF383838) end
        return 13
    end
    local function arrow(x, y, way, col) draw.filled_quad(x + 5 * way, y, x - 5 * way, y - 8, x - 5 * way, y + 8, x + 5 * way, y, col) end
    local function note(p, n)
        local x, y, w = safe(o.area, p)
        if not x then x, y, w = 0, 0, 1920 end
        local l = lines(tr(n.t), 25, w - 120)
        local most = 0
        for _, s in ipairs(l) do most = max(most, wide(s, 25)) end
        local mid, top, h = x + w / 2, y + 170, #l * 34 + 20
        draw.filled_rect(mid - most / 2 - 34, top, most + 68, h, 0xD0101112)
        draw.filled_rect(mid - most / 2 - 34, top, most + 68, 1, LINE) draw.filled_rect(mid - most / 2 - 34, top + h - 1, most + 68, 1, LINE)
        for i, s in ipairs(l) do write(s, mid, top + 13 + (i - 1) * 34, 25, WHITE, 0.5) end
    end
    local function board(p)
        local ax, ay, aw, ah = safe(o.area, p)
        if not ax then ax, ay, aw, ah = 0, 0, 1920, 1080 end
        local most = 0                          -- as tall as its longest page needs
        for _, g in ipairs(pages()) do
            local t = 0
            for _, e in ipairs(g) do t = t + (e.head and HEAD or ROW) end
            most = max(most, t)
        end
        local w, h = min(1060, aw - 40), min(max(most, 5 * ROW) + 316, ah - 120)
        local x, y = floor(ax + (aw - w) / 2), floor(ay + (ah - h) / 2)
        local list, chosen = here(), M.at[M.page]
        local right, low = x + w - 30, y + h
        draw.filled_rect(x, y, w, h, 0xF00D0E0F)
        draw.filled_rect(x, y, w, 1, LINE) draw.filled_rect(x, low - 1, w, 1, LINE)
        write(o.game .. "   " .. tr({ en = "CO-OP OPTIONS", es = "OPCIONES DEL CO-OP" }), x + 30, y + 20, 19, GREY)
        if o.version then write(o.version, right, y + 20, 19, DARK, 1) end
        write(tr(list.title), x + 30, y + 44, 38, WHITE)
        -- the pages
        draw.filled_rect(x, y + 98, w, 1, LINE) draw.filled_rect(x, y + 146, w, 1, LINE)
        local each = (w - 150) / #pages()
        for i, g in ipairs(pages()) do
            local left = x + 75 + (i - 1) * each
            if i == M.page then
                draw.filled_rect(left + 4, y + 99, each - 8, 47, 0x50B0B0B0) draw.filled_rect(left + 16, y + 141, each - 32, 3, WHITE)
            end
            write(tr(g.title), left + each / 2, y + 112, 22, i == M.page and WHITE or GREY, 0.5)
        end
        button("L1", x + 44, y + 122) button("R1", x + w - 44, y + 122)
        -- the options: as many as fit, with the chosen one always there
        local from, till = y + 160, low - 138
        local first = min(M.top[M.page] or 1, chosen)
        if first == 2 and list[1].head then first = 1 end
        local function tall(a, b) local t = 0 for i = a, b do t = t + (list[i].head and HEAD or ROW) end return t end
        while first < chosen and tall(first, chosen) > till - from do first = first + 1 end
        while first > 1 and tall(first - 1, #list) <= till - from do first = first - 1 end
        M.top[M.page] = first
        local at, final = from, first
        for i = first, #list do
            local e = list[i]
            local size = e.head and HEAD or ROW
            if at + size > till then break end
            final = i
            if e.head then
                local s = tr(e.head)
                write(s, x + 30, at + 15, 18, GREY)
                draw.filled_rect(x + 42 + wide(s, 18), at + 25, right - x - 42 - wide(s, 18), 1, LINE)
            else
                local ok, on = usable(e), i == chosen
                local ink = on and (ok and WHITE or GREY) or ok and SOFT or DARK     -- one that cannot be used now is darker
                if on then
                    local n = 24                -- it fades towards the value
                    for k = 0, n - 1 do
                        local a, b = floor(k * (w - 44) / n), floor((k + 1) * (w - 44) / n)
                        draw.filled_rect(x + 22 + a, at + 1, b - a, ROW - 4, floor(150 * (1 - k / n) + 14) << 24 | 0x9A9A9A)
                    end
                    draw.filled_rect(x + 22, at + 1, 3, ROW - 4, WHITE)
                end
                local name, v, px = tr(e.label), value(e), 25
                write(name, x + 38, at + 9, 25, ink)
                if v ~= "" then
                    local turns, room = on and ok and e.get ~= nil, w - 100 - wide(name, 25)
                    while px > 16 and wide(v, px) > room do px = px - 1 end      -- a long one goes smaller
                    if turns then
                        arrow(right - 12, at + 22, 1, WHITE)
                        arrow(right - 40 - wide(v, px), at + 22, -1, WHITE)
                    end
                    write(v, e.get and right - 26 or right - 8, at + 9 + (25 - px) / 2, px, asked == e and ASK or ink, 1)
                end
            end
            at = at + size
        end
        if first > 1 or final < #list then
            local tallest = till - from
            draw.filled_rect(x + w - 14, from, 3, tallest, 0x30FFFFFF)
            draw.filled_rect(x + w - 14, from + tallest * (first - 1) / #list, 3, tallest * (final - first + 1) / #list, WHITE)
        end
        -- what the chosen one does, or why it cannot be used
        local e = list[chosen]
        local ok, why = usable(e)
        draw.filled_rect(x + 30, low - 128, w - 60, 1, LINE)
        local l = lines(not ok and why and tr(why) or tr(e.help), 21, w - 60)
        for i = 1, min(2, #l) do write(l[i], x + 30, low - 118 + (i - 1) * 27, 21, ok and SOFT or ASK) end
        -- the buttons
        draw.filled_rect(x, low - 54, w, 1, LINE)
        local keys = { { "O", tr({ en = "Close", es = "Cerrar" }) } }
        if e.action then keys[#keys + 1] = { "X", tr({ en = "Select", es = "Elegir" }) } end
        if e.get then keys[#keys + 1] = { "<>", tr({ en = "Change", es = "Cambiar" }) } end
        local kx = right
        for _, k in ipairs(keys) do
            write(k[2], kx, low - 37, 20, SOFT, 1)
            kx = kx - wide(k[2], 20) - 8
            local half = k[1] == "<>" and 14 or 13
            button(k[1], kx - half, low - 27)
            kx = kx - half * 2 - 26
        end
    end
    function M.draw()
        local now = os.clock()
        for p, n in pairs(notes) do
            if now > n.till then notes[p] = nil elseif M.open ~= p then note(p, n) end
        end
        if M.open then board(M.open) end
    end
    return M
end
