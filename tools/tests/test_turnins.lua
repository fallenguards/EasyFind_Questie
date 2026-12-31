-- The Route to the turn-ins button: which lists get it, its stops and their order.
-- Usage: lua test_turnins.lua <addon dir> <toc> <addon name>
-- luacheck: std lua54
local dir = arg[1]

local function Read(path)
    local f = assert(io.open(dir .. "/" .. path, "rb"))
    local s = f:read("a"):gsub("\r\n", "\n")
    f:close()
    return s
end

local failed = false
local function Check(ok, what)
    io.stdout:write((ok and "PASS " or "FAIL ") .. what, "\n")
    if not ok then failed = true end
end

local src = Read("Quests.lua")
local from = assert(src:find("-- ==== every turn-in on one route", 1, true))
local to = assert(src:find("-- For the smoke test: the subtext", from, true))
local L = {}
for key, text in Read("Locales/enUS.lua"):gmatch('L%["([%w_]+)"%]%s*=%s*"([^"\n]*)"') do L[key] = text end

-- Maps 1 and 2 share a continent, 9 is another; the player stands at 0, 0 of map 1.
local WORLD = { [1] = { 0, 0 }, [2] = { 0, 1000 }, [9] = { 1, 0 } }
local SPOTS = { [101] = { "Gornek", 2, 0.5 }, [102] = { "Kaltunk", 1, 0.2 }, [103] = { "Gornek", 2, 0.5 },
                [104] = { "Far Clerk", 9, 0.1 }, [105] = { "Nowhere" }, [106] = { "Orgnil", 1, 0.6 } }

local function Load(minor, gps, offered)
    local s = { done = { [101] = true, [102] = true, [103] = true, [104] = true, [105] = true } }
    local API = { MINOR = minor }
    function API.RegisterListAction(def) s.action = def end
    function API.HasAction(id, name) return gps and id == "gps" and name == "navigateTrip" end
    function API.CallAction(id, name, stops, opts) s.call = { id = id, name = name, stops = stops, opts = opts } end
    local env = setmetatable({
        API = API, L = L, KEY = "questie", ICON_TURN_IN = "turnin", ns = {}, ready = true,
        sformat = string.format, tconcat = table.concat, mhuge = math.huge,
        Offered = function(addon) return offered and addon == "EasyFind_GPS" end,
        C_QuestLog = { IsOnQuest = function(id) return id ~= 107 end },
        IsDone = function(id) return s.done[id] == true end,
        Finishers = function(id) return { id } end,
        ListSpots = function(kind, ids, out)
            local at = kind == "npc" and SPOTS[ids[1]]
            if at and at[2] then out[#out + 1] = { name = at[1], mapID = at[2], x = at[3], y = 0, npcName = at[1] } end
            return out
        end,
        Nearest = function(spots) return spots[1] end,
        PlayerWorld = function() return 0, 0, 0 end,
        CreateVector2D = function(x, y) return { x = x, y = y } end,
        C_Map = { GetWorldPosFromMapPos = function(map, pos)
            return WORLD[map][1], { GetXY = function() return WORLD[map][2] + pos.x * 1000, pos.y * 1000 end }
        end },
    }, { __index = _G })
    assert(load(src:sub(from, to - 1), "=Quests.lua turn-ins", "t", env))()
    return s
end

local ROWS = {
    { name = "Far Away", questId = 104 },
    { name = "[4] Sarkoth", baseName = "Sarkoth", questId = 101 },
    { name = "Your Place", questId = 102 },
    { name = "Cactus Apples", questId = 103 },
    { name = "Lost Clerk", questId = 105 },
    { name = "Not Done", questId = 106 },
    { name = "Done, Not Held", questId = 107 },
    { name = "Durotar quests", zoneQuests = "Durotar" },
}

local s = Load(25, true)
Check(s.action.label(ROWS, false) == nil, "a plain search gets no button")
Check(s.action.label(ROWS, true) == "Route to the turn-ins (5)", "the finished quests: " .. tostring(s.action.label(ROWS, true)))
Check(s.action.label({ ROWS[2], ROWS[6] }, true) == nil, "one turn-in is the row's own click")
local tip = s.action.tooltip(ROWS, true)
Check(#tip.rows == 5 and tip.rows[2].name == "Sarkoth", "the hover names the quests")

s.action.onClick(ROWS)
local stops = s.call.stops
local names = {}
for i = 1, #stops do names[i] = stops[i].name end
Check(s.call.name == "navigateTrip" and s.call.opts.popout == true, "one trip, in the GPS's own window")
Check(table.concat(names, ", ") == "Kaltunk, Gornek, Far Clerk",
    "nearest first, the other continent last, one stop for one taker: " .. table.concat(names, ", "))
Check(stops[2].step == "Turn in Sarkoth, Cactus Apples", "the stop names its quests: " .. tostring(stops[2].step))
Check(stops[2].icon == "turnin" and stops[2].category == "questie" and stops[2].quests == nil, "marked as a turn-in")

Check(not Load(25, false).action.label(ROWS, true), "no GPS: no button")
Check(Load(27, false, true).action.label(ROWS, true) == "Route to the turn-ins (5)", "no GPS, but EasyFind recommends it")
Check(Load(21, true).action == nil, "an EasyFind before list buttons knew a scope registers none")

os.exit(failed and 1 or 0)
