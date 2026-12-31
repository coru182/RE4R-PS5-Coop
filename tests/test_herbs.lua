-- What each herb gives, on its own, with the shape the game has: an item says what it does in a list, each entry of the list
-- only says of which kind it is, and how much is one step further in.
local src = io.open("ingame/coop.lua"):read("a")
local function part(a, b) local i = assert(src:find(a, 1, true), a) local j = assert(src:find(b, i, true), b) return src:sub(i, j - 1) end
local function check(ok, what) if not ok then print("FAIL " .. what) print(debug.traceback()) os.exit(1) end print("ok   " .. what) end
local function make(calls) return setmetatable(calls, { __index = { call = function(o, n, ...) local f = o[n:match("^[%w_]+")] if type(f) == "function" then return f(o, ...) end return f end } }) end       -- as on the console: what is not there answers nothing
local function result(kind, heal, all, more)    -- ItemUseResult and the ItemUseResultInfoBase it carries
    return make { get_ResultType = kind, get_ResultInfo = make { get_ResultType = kind, getHealHitPoint = heal or 0, isFullHeal = all == true, getIncreaseHitPoint = more or 0 } }
end
local HERBS = { [1] = { 500, { result(1, 300) } }, [2] = { 1, { result(1, 600) } }, [3] = { 1, { result(1, 0, true) } }, [4] = { 1, { result(1, 0, true), result(2, 0, false, 120) } }, [5] = { 1 }, [6] = { 1, { result(1, 900) } } }
local has, taken, notes, logs = {}, {}, {}, {}
local hp = make { full = 1400, v = 1000, get_DefaultHitPoint = function(o) return o.full end, get_CurrentHitPoint = function(o) return o.v end, write_dword = function(o, at, v) assert(at == 0x14) o.v = v end }
local function item(id) return make { get_HasUseResult = HERBS[id][2] ~= nil, get_UseResults = function() return HERBS[id][2] and { get_elements = function() return HERBS[id][2] end } end } end
local case = make { reduce = function(_, id, n) assert(n == 1 and has[id] > 0) has[id] = has[id] - 1 taken[#taken + 1] = id end }
hp.set_DefaultHitPoint = function(o, v) o.full = v end
local one = make { full = 1400, get_DefaultHitPoint = function(o) return o.full end }          -- player 1: the limit of both is its own
local C = { armed = true, two = { hp = hp }, p1 = make { get_HitPoint = one, get_HeadUpdater = make { addMaxHitPoint = function(_, n) one.full = one.full + n end } } }
local loot = { case = function() return case end, note = function(s) notes[#notes + 1] = s end, each = function(_, f) for id = 1, 6 do if (has[id] or 0) > 0 then f(id, item(id)) end end end }
assert(load("local C, loot, log, min, contents = ...\n" .. part("function loot.worth(", "C.heal = loot.heal")))(C, loot, { info = function(s) logs[#logs + 1] = s end }, math.min, function(c) return c end)
local function is(id, g, more, what) local a, b = loot.worth(item(id), 1400) check(a == g and b == more, string.format("%s: %s, %s", what, tostring(a), tostring(b))) end
is(1, 300, false, "one that gives something") is(3, 1400, false, "one that gives all of it") is(4, 1400, 120, "one that also raises the limit") is(5, 0, nil, "something that is not for that")
has = { 2, 1, 1, 1 } hp.v = 1000
local id, gain = loot.cure() check(id == 2 and gain == 400, "400 are missing: the smallest one that is enough")
hp.v = 1200 id, gain = loot.cure() check(id == 1 and gain == 200, "200 are missing: the small one")
hp.v = 100 id, gain = loot.cure() check(id == 3 and gain == 1300, "almost everything is: the one that gives it all, and not the one that also raises the limit")
has = { 1, 0, 0, 1 } loot.heal() check(hp.v == 400 and taken[1] == 1 and has[1] == 0, "holding the button: it heals, and it is spent")
check(#notes == 0, "without a word: the bar of the game is what says it")
local best, gives, raise = loot.cure() check(best == 4 and raise == 120, "only the one that raises the limit is left: it is the one")
loot.heal() check(hp.v == 1520 and hp.full == 1520 and one.full == 1520 and has[4] == 0 and taken[2] == 4, "it heals, and the limit of both goes up, as when it is used in the case")
hp.v = 400 loot.heal() check(hp.v == 400 and notes[#notes] == "Nothing to heal with", "with nothing left it says so")
has = { 0, 0, 1, 1, 0, 0 } hp.v = 100 best, gives, raise = loot.cure() check(best == 3 and not raise, "the one that raises the limit is the last one to go")
has = { 0, 0, 0, 1, 0, 1 } hp.v = 600 best, gives, raise = loot.cure() check(best == 6 and gives == 900 and not raise, "also when it comes first in the case and the other gives less")
hp.v = 1520 loot.heal() check(notes[#notes] == "Health is full" and has[4] == 1 and one.full == 1520, "with all its health it does nothing")
print("RESULT: herbs give what they should")
