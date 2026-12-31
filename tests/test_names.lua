-- The script keeps what it knows in a few tables that many parts of it share, and Lua says nothing when two parts choose
-- the same name for different things: one of them finds a table where it had left a number, and fails in the middle of the
-- game. This reads the script and looks for names that are given a number in one place and something else in another.
local function check(ok, what) if not ok then print("FAIL " .. what) os.exit(1) end print("ok   " .. what) end
local function kind(name, v)                    -- what is being given, when it can be told by looking at it
    if v:find("^{") then return "a table" end
    if v:find("^%-?%d") then return "a number" end
    if v:find("^true%f[%W]") or v:find("^false%f[%W]") then return "yes or no" end
    if v:find('^"') then return "a text" end
    if v:find("^function%f[%W]") then return "a function" end
    local e = name:gsub("%p", "%%%0")
    if v:find("^%(?" .. e .. "%f[^%w_.][%sor0%)]*[%+%-] ") then return "a number" end       -- it counts
end
local function values(s)                        -- what is after the =, one by one
    local all, d, from = {}, 0, 1
    for i = 1, #s do
        local c = s:sub(i, i)
        if c:find("[%(%[{]") then d = d + 1 elseif c:find("[%)%]}]") then d = d - 1 end
        if d < 0 then s = s:sub(1, i - 1) break end
        if c == "," and d == 0 then all[#all + 1], from = s:sub(from, i - 1), i + 1 end
    end
    all[#all + 1] = s:sub(from)
    return all
end
local function read(text)
    local use, n = {}, 0
    local function note(name, k, line)
        if not use[name] then use[name] = {} n = n + 1 end
        use[name][k] = use[name][k] or line
    end
    local line = 0
    for l in (text .. "\n"):gmatch("(.-)\n") do
        line = line + 1
        l = l:gsub('\\"', ""):gsub('"[^"]*"', '""'):gsub("%-%-.*", "")
        for name in l:gmatch("%f[%w_]function%s+([%a_][%w_]*%.[%w_.]+)") do note(name, "a function", line) end
        for at, left, right in (" " .. l):gmatch("()%f[%w_]([%a_][%w_%.]*[%w_%.,%s]*)=()") do
            local rest, before = (" " .. l):sub(right), (" " .. l):sub(1, right - 2)
            local _, opened = before:gsub("[%(%[{]", "")
            local _, closed = before:gsub("[%)%]}]", "")
            if not rest:find("^=") and opened == closed then       -- not the ones inside a table
                local names, v = {}, values(rest)
                left = left:gsub("^.*%f[%w_]then%f[^%w_]", ""):gsub("^.*%f[%w_]do%f[^%w_]", ""):gsub("^.*%f[%w_]else%f[^%w_]", "")
                for w in (left .. ","):gmatch("%s*(.-)%s*,") do names[#names + 1] = w:match("([%a_][%w_%.]*)$") or "" end
                for i, name in ipairs(names) do
                    local k = name:find(".", 1, true) and v[i] and kind(name, (v[i]:gsub("^%s+", "")))
                    if k then note(name, k, line) end
                end
            end
        end
    end
    return use, n
end
local function wrong(use)
    local all = {}
    for name, k in pairs(use) do
        if k["a number"] then for what, line in pairs(k) do if what ~= "a number" then all[#all + 1] = string.format("%s is a number in line %d and %s in line %d", name, k["a number"], what, line) end end end
    end
    table.sort(all)
    return all
end
local a = wrong((read('a.asks = (a.asks or 0) + 1\nlocal t = 1\na.asks = {}   -- by thread\nif x then a.told = a.told + 1 end\na.x, a.told = "a = 1", true\na.f = 1 function a.f() end a.g, a.h = f(1, 2), 3 a.h = 4')))
check(#a == 3 and a[1]:find("^a.asks") and a[2]:find("^a.f") and a[3]:find("^a.told"), "one that is used for two things is found: " .. table.concat(a, "; "))
for _, f in ipairs({ "ingame/coop.lua", "ingame/menu.lua", "ingame/compat.lua", "ingame/draw.lua" }) do
    local h = io.open(f)
    if h then
        local use, n = read(h:read("a"))
        h:close()
        local all = wrong(use)
        check(#all == 0, f .. ": no name is a number in one place and something else in another" .. (all[1] and ": " .. table.concat(all, "; ") or ""))
        if f == "ingame/coop.lua" then check(n > 400, "and that is out of more than 400 names") end
    end
end
