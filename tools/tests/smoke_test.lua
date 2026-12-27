-- Loads an addon's toc files against a stubbed game and a recording EasyFind.API, then checks what it
-- registered. Usage: lua smoke_test.lua <addon dir> <toc> <addon name> [noapi|tooold|questie|data|old|noquestie|core]
-- noapi: no EasyFind; tooold: an EasyFind older than Guard.lua's (one chat line, nothing else); questie:
-- Questie says it is ready without its quest data; data: Questie ready with a stand-in quest database;
-- old: settings saved before the Show choice; core: the API file of the EasyFind checked out beside this
-- repo (or at EASYFIND_ROOT) in place of the recording one, Questie ready with the stand-in database.
-- luacheck: std lua54
-- luacheck: ignore 111 112 113 121 122 212
local dir, tocName, addon, mode = arg[1], arg[2], arg[3], arg[4] or "normal"
local data = mode == "data" or mode == "core"

local Stub
local stubMeta = {}
stubMeta.__index = function(t, k)
    -- EasyFind's own tables hold nothing under the extension's key before it registers.
    if mode == "core" and k == "questie" then return nil end
    if k == "GetName" then return function() return nil end end
    if k == "GetWidth" or k == "GetHeight" or k == "GetScale" or k == "GetStringWidth" then
        return function() return 1 end
    end
    if k == "IsShown" or k == "IsVisible" or k == "GetChecked" or k == "IsEventRegistered" then
        return function() return false end
    end
    local v = Stub()
    rawset(t, k, v)
    return v
end
stubMeta.__call = function() return Stub() end
stubMeta.__concat = function(a, b) return tostring(type(a) == "table" and "" or a) .. tostring(type(b) == "table" and "" or b) end
for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__unm", "__mod", "__pow" }) do stubMeta[op] = function() return 0 end end
stubMeta.__lt = function() return false end
stubMeta.__le = function() return false end
stubMeta.__len = function() return 0 end
function Stub() return setmetatable({}, stubMeta) end

local frames = {}
local function NewFrame(_, name)
    local f = Stub()
    local scripts, events = {}, {}
    rawset(f, "SetScript", function(self, which, fn) scripts[which] = fn end)
    rawset(f, "HookScript", function(self, which, fn) scripts[which] = scripts[which] or fn end)
    rawset(f, "RegisterEvent", function(self, e) events[e] = true end)
    rawset(f, "UnregisterEvent", function(self, e) events[e] = nil end)
    rawset(f, "IsEventRegistered", function(self, e) return events[e] == true end)
    f.scripts, f.events = scripts, events
    frames[#frames + 1] = f
    return f
end

local toc = assert(io.open(dir .. "/" .. tocName)):read("a")
local title = toc:match("## Title:%s*([^\r\n]+)")
-- The oldest EasyFind, from the line CI reads.
local minEasyFind = assert(io.open(dir .. "/Guard.lua")):read("a"):match('\nlocal MIN_EASYFIND = "([%d.]+)"')
-- Saved variables start empty, as on a first login.
local saved = {}
for list in toc:gmatch("## SavedVariables[%w]*:%s*([^\r\n]+)") do
    for name in list:gmatch("[%w_]+") do saved[name] = true end
end

-- The game's own strings (QUESTS_LABEL and the like) are absent here, so the addon's English fallbacks show.
local env = setmetatable({}, { __index = function(t, k)
    local v = rawget(_G, k)
    if v ~= nil or saved[k] or k:match("^[A-Z][A-Z0-9_]+$") then return v end
    v = Stub()
    rawset(t, k, v)
    return v
end })
_G.CreateFrame = NewFrame
_G.GetLocale = function() return "enUS" end
_G.GetTime = function() return 100 end
_G.InCombatLockdown = function() return false end
_G.UnitLevel = function() return 10 end
-- The keys held, for a row's gestures.
local held = {}
_G.IsShiftKeyDown = function() return held.shift == true end
_G.IsAltKeyDown = function() return held.alt == true end
_G.IsControlKeyDown = function() return held.ctrl == true end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
-- Timers wait until RunTimers, which runs them in order (slices queue more).
local timers = {}
local function RunTimers()
    for _ = 1, 1000 do
        local fn = table.remove(timers, 1)
        if not fn then return end
        fn()
    end
end
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return Stub() end,
               NewTimer = function() return Stub() end }
_G.debugprofilestop = function() return os.clock() * 1000 end
local function Say(s) io.stdout:write(s, "\n") end
-- EasyFind's version as the guard reads it: the oldest it takes, an older one, the checkout's own.
local efRoot = os.getenv("EASYFIND_ROOT") or (dir .. "/../EasyFind")
local efVersion = mode == "tooold" and "3.4.4" or minEasyFind
if mode == "core" then
    local f = io.open(efRoot .. "/EasyFind.toc")
    if not f then
        Say("FAIL no EasyFind at " .. efRoot .. ": check it out beside this repo or set EASYFIND_ROOT")
        os.exit(1)
    end
    efVersion = f:read("a"):match("## Version:%s*([%d.]+)")
    f:close()
end
-- Loaded beside Questie (OptionalDeps): the files return at once without it.
_G.C_AddOns = {
    IsAddOnLoaded = function(name) return name == "Questie" and mode ~= "noquestie" end,
    GetAddOnMetadata = function(name, field)
        if name == "EasyFind" and field == "Version" then return efVersion end
        if name == addon and field == "Title" then return title end
    end,
}
-- The files load before the login.
_G.IsLoggedIn = function() return false end
local errors = {}
_G.geterrorhandler = function() return function(e) errors[#errors + 1] = tostring(e) end end
_G.strsplit = function(sep, s) local out = {} for p in s:gmatch("[^" .. sep .. "]+") do out[#out + 1] = p end return table.unpack(out) end
_G.unpack = table.unpack
_G.tinsert, _G.tremove = table.insert, table.remove
-- A post-hook, as the game runs one: the original first, then the hook.
_G.hooksecurefunc = function(t, name, fn)
    if type(t) ~= "table" then t, name, fn = _G, t, name end
    local orig = t[name]
    t[name] = function(...) local r = orig(...) fn(...) return r end
end

local printed = {}
_G.print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(parts, " ")
end

-- EasyFind.API as an extension sees it, every registration kept.
local registered = { extensions = {}, providers = {}, refreshes = 0, calls = {}, heard = {}, actions = {}, real = {} }
if mode == "core" then
    -- EasyFind's own API file on a stub of its namespace: each call counted, its first answer kept.
    local core, utils = Stub(), Stub()
    rawset(utils, "slower", string.lower)
    rawset(utils, "sfind", string.find)
    rawset(utils, "SafeAfter", function(_, fn) timers[#timers + 1] = fn end)
    rawset(utils, "Unsliced", function(fn, ...) return fn(...) end)
    rawset(core, "Utils", utils)
    rawset(core, "RegisterExtensionPage", function(page) registered.page = page end)
    _G.EasyFind = {}
    assert(loadfile(efRoot .. "/Core/API.lua", "t", env))("EasyFind", core)
    local keep = {
        RegisterExtension = function(def) registered.extensions[def.id] = def end,
        RegisterSearchProvider = function(def) registered.providers[def.key] = def end,
    }
    local API = _G.EasyFind.API
    for name, fn in pairs(API) do
        if type(fn) == "function" then
            local seen = { calls = 0 }
            registered.real[name] = seen
            API[name] = function(...)
                local got = table.pack(fn(...))
                seen.calls, seen.took = seen.calls + 1, got[1]
                if got[1] == true and keep[name] then keep[name](...) end
                return table.unpack(got, 1, got.n)
            end
        end
    end
elseif mode ~= "noapi" then
    local API = { VERSION = 1, MINOR = 1 }
    function API.RegisterExtension(def) registered.extensions[def.id] = def return true end
    function API.RegisterSearchProvider(def) registered.providers[def.key] = def return true end
    function API.RefreshSearchProvider() registered.refreshes = registered.refreshes + 1 end
    function API.RegisterInstancePage(id, fn) registered.instancePage = { id = id, fn = fn } return true end
    -- The GPS is installed in the questie mode: its entry joins Questie's menu.
    -- In the data mode it takes a quest's creatures too, and its route news is heard.
    function API.HasAction(id, name)
        if id ~= "gps" then return false end
        return (mode == "questie" and name == "navigate") or (mode == "data" and registered.gps == true)
    end
    function API.CallAction(id, name, ...)
        if id == "gps" then registered.calls[#registered.calls + 1] = { name, ... } end
    end
    function API.On(id, event, fn) if id == "gps" then registered.heard[event] = fn end end
    function API.RegisterAction(id, name, fn) if id == "questie" then registered.actions[name] = fn end end
    function API.RegisterTrackerPiece(frame, show) registered.tracker = { frame = frame, show = show } end
    function API.ShowRows(key, title, rows) registered.rowsPage = { key, title, rows } return true end
    function API.CanShowQuestRewards() return true end
    function API.ShowQuestRewards(id, title) registered.rewards = { id, title } return true end
    _G.EasyFind = { API = API }
end
local onReady, questUpdate
-- Questie's tracker menu module, as its tracker calls it: a list ending in Cancel.
local trackerMenu = { GetMenuForQuest = function() return { { text = "Focus Quest" }, { text = "Cancel" } } end }
-- Two quests the game names alike, one leading to the other, and two alike with no link (one per faction).
local quests = {
    [7507] = { name = "Foror's Compendium", nextQuestInChain = 7508 },
    [7508] = { name = "The Forging of Quel'Serrar", preQuestSingle = { 7507 } },
    [7509] = { name = "The Forging of Quel'Serrar", preQuestSingle = { 7508 } },
    [100] = { name = "Twin Errand" },
    [101] = { name = "Twin Errand" },
    -- A dungeon's quest (a sort, no zone of its own), given by a man in the ruins and ended by another in town.
    [200] = { name = "The Wrath of Rath'mael", zoneOrSort = -2999, startedBy = { { 5000 } }, finishedBy = { { 5001 } } },
    -- Filed under a part of a zone that has a name of its own (a dungeon's doorstep): the zone's map, the part's name.
    [300] = { name = "Blueleaf Tubers", zoneOrSort = 1717 },
    -- The second is the lower level and still comes after the one it needs.
    [600] = { name = "Kolkar Leaders", zoneOrSort = 1717, questLevel = 8 },
    [610] = { name = "Kolkar Scouts", zoneOrSort = 1717, questLevel = 5, preQuestSingle = { 600 } },
    -- Done in Scarlet Monastery's Graveyard.
    [1051] = { name = "Vorrel's Revenge", zoneOrSort = 796 },
    -- On Questie's hidden list: two of another season, one kept off its map only, one an event's.
    [80324] = { name = "The Mad King" },
    [80325] = { name = "The Mad King" },
    [400] = { name = "Kept Off The Map" },
    [401] = { name = "Lunar Errand" },
    -- Another race's and another class's (the character is race 1, class 1).
    [500] = { name = "Horde Business", requiredRaces = 2 },
    [501] = { name = "Call of Water", requiredClasses = 64 },
    -- A quest that needs two others first, and leads two ways.
    [900] = { name = "Gather the Scrolls" },
    [901] = { name = "Find the Tome" },
    [902] = { name = "The Binding", preQuestGroup = { 900, 901 } },
    [903] = { name = "The First Way", preQuestSingle = { 902 } },
    [904] = { name = "The Second Way", preQuestSingle = { 902 } },
    -- One name at three levels, the chain forked: no part numbers.
    [906] = { name = "Gulch Duty", questLevel = 19 },
    [907] = { name = "Gulch Duty", questLevel = 29, preQuestSingle = { 906 } },
    [908] = { name = "Gulch Duty", questLevel = 39, preQuestSingle = { 906 } },
    -- A daily.
    [905] = { name = "Daily Bread", questLevel = 10 },
    -- A cave's three, two given on the player's map and one in a town with no map.
    [1700] = { name = "Deviate Hides", zoneOrSort = 2100, startedBy = { { 7000 } } },
    [1701] = { name = "Deviate Eradication", zoneOrSort = 2100, startedBy = { { 7000 } } },
    [1702] = { name = "Trouble at the Docks", zoneOrSort = 2100, startedBy = { { 7001 } } },
    -- Two chains of two parts that cross two zones: each zone has a part of each.
    [1920] = { name = "Scout Report", questLevel = 12, zoneOrSort = 2200 },
    [1921] = { name = "Scout Report", questLevel = 14, zoneOrSort = 2300, preQuestSingle = { 1920 } },
    [1930] = { name = "Ore Run", questLevel = 40, zoneOrSort = 2300 },
    [1931] = { name = "Ore Run", questLevel = 41, zoneOrSort = 2200, preQuestSingle = { 1930 } },
}
local corrections = { hiddenQuests = { [80324] = true, [80325] = true, [400] = "HIDE_ON_MAP", [401] = true } }
local questEvent = { IsEventQuest = function(id) return id == 401 end }
local questPlayer = {
    HasRequiredRace = function(mask) return not mask or mask == 0 or mask % 2 == 1 end,
    HasRequiredClass = function(mask) return not mask or mask == 0 or mask % 2 == 1 end,
}
-- The giver stands in a subzone (no map of its own) of a zone with one.
local npcs = {
    [5000] = { name = "Deathguard Kristof", zoneID = 1497, spawns = { [85] = { { 61, 65 } } } },
    [5001] = { name = "Magistrate Sevren", zoneID = 159 },
    -- A quest's creatures: two for one kill credit (the second on the player's map), one that drops its item.
    [6001] = { name = "Kolkar Drudge", spawns = { [85] = { { 40, 40 } } } },
    [6002] = { name = "Kolkar Outrunner", spawns = { [1717] = { { 50, 50 } } } },
    [6003] = { name = "Barrens Giraffe", spawns = { [1717] = { { 55, 52 } } } },
    [7000] = { name = "Nalpak", zoneID = 1717 },
    [7001] = { name = "Crane Operator Bigglefuzz", zoneID = 159 },
}
-- A log quest with a kill credit and an item still open, and one objective done.
local objectiveData = {
    [600] = {
        { Type = "killcredit", IdList = { 6001, 6002 } },
        { Type = "monster", Id = 5000 },
        { Type = "item", Id = 700 },
    },
}
local liveObjectives = { [600] = { { finished = false }, { finished = true }, { finished = false } } }
local itemDrops = { [700] = { 6003 } }
local areaNames = { [1497] = "Ruins of Lordaeron", [159] = "Brill", [1717] = "Razorfen Kraul", [2100] = "Wailing Caverns",
                    [2200] = "Stonetalon Peak", [2300] = "Windshear Crag" }
local questDB = {
    QuestPointers = {},
    QueryQuestSingle = function(id, field) return quests[id] and quests[id][field] end,
    QueryNPCSingle = function(id, field) return npcs[id] and npcs[id][field] end,
    QueryObjectSingle = function() return nil end,
    QueryItemSingle = function(id, field) return field == "npcDrops" and itemDrops[id] or nil end,
    GetQuest = function(id) return objectiveData[id] and { ObjectiveData = objectiveData[id] } or nil end,
    IsDoable = function() return false end,
    IsDailyQuest = function(id) return id == 905 end,
}
for id in pairs(quests) do questDB.QuestPointers[id] = true end
local zoneDB = { GetUiMapIdByAreaId = function(_, areaId) return areaId == 85 and 1420 or areaId == 1717 and 1413 or nil end }
-- Questie's tracker frame and module, its own show counted.
local trackerShows = 0
local trackerModule = { Show = function() trackerShows = trackerShows + 1 end }
-- Questie's map icon tooltip, which shows itself on the icon's hover.
local mapIconTooltip = { ShowOnTooltip = function() end }
if mode == "questie" or data then
    _G.Questie = { API = { RegisterOnReady = function(fn) onReady = fn end, RegisterForQuestUpdates = function(fn) questUpdate = fn end } }
    _G.QuestieLoader = { ImportModule = function(_, name)
        if name == "TrackerMenu" then return trackerMenu end
        if name == "MapIconTooltip" then return mapIconTooltip end
        if data and name == "QuestieDB" then return questDB end
        if data and name == "ZoneDB" then return zoneDB end
        if data and name == "QuestieTracker" then return trackerModule end
        if data and name == "TrackerUtils" then return {} end
        if data and name == "QuestieCorrections" then return corrections end
        if data and name == "QuestieEvent" then return questEvent end
        if data and name == "QuestiePlayer" then return questPlayer end
        if data and name == "QuestieQuestBlacklist" then return { HIDE_ON_MAP = "HIDE_ON_MAP" } end
    end }
    if data then _G.Questie_BaseFrame = { Hide = function() end } end
    _G.CANCEL = "Cancel"
end
if mode == "old" then _G.EasyFindQuestieDB = { inLog = true } end

local ns = {}
local count = 0
local sources = {}
for line in toc:gmatch("[^\r\n]+") do
    if line:match("%.lua$") and not line:match("^#") then
        local path = dir .. "/" .. line:gsub("\\", "/")
        sources[#sources + 1] = assert(io.open(path)):read("a")
        local chunk, err = loadfile(path, "t", env)
        if not chunk then Say("LOAD " .. err) os.exit(1) end
        local ok, runErr = pcall(chunk, addon, ns)
        if not ok then Say("RUN " .. line .. ": " .. tostring(runErr)) os.exit(1) end
        count = count + 1
    end
end
Say("loaded " .. count .. " files (" .. mode .. ")")

local failed = false
local function Check(ok, what)
    Say((ok and "PASS " or "FAIL ") .. what)
    if not ok then failed = true end
end

local ext, provider = registered.extensions.questie, registered.providers.questie
if mode == "tooold" then
    Check(next(registered.extensions) == nil and next(registered.providers) == nil and next(registered.actions) == nil
        and next(registered.heard) == nil, "nothing registers with an EasyFind too old")
    -- The locale's strings and the generated wings load before any code.
    local set = {}
    for k in pairs(ns) do
        if k ~= "tooOld" and k ~= "L" and k ~= "QUEST_WINGS" then set[#set + 1] = tostring(k) end
    end
    Check(ns.tooOld == true and #set == 0, "every code file stops at its first lines" .. (#set > 0 and (": " .. table.concat(set, ", ")) or ""))
    Check(#printed == 0, "no chat line while the game loads")
    for i = 1, #frames do
        local f = frames[i]
        if f.scripts.OnEvent and f.events.PLAYER_LOGIN then f.scripts.OnEvent(f, "PLAYER_LOGIN") end
    end
    Check(#printed == 1 and printed[1]:find(title, 1, true) ~= nil
        and printed[1]:find("Needs EasyFind " .. minEasyFind .. " or later", 1, true) ~= nil,
        "one chat line at login naming the EasyFind it needs: " .. tostring(printed[1]))
    os.exit(failed and 1 or 0)
end
if mode == "noapi" or mode == "noquestie" then
    Check(ext == nil and provider == nil, "nothing registered without EasyFind's API or Questie")
    os.exit(failed and 1 or 0)
end
if mode == "core" then
    Check(ns.tooOld == nil, "EasyFind " .. tostring(efVersion) .. " is not older than Guard.lua's " .. tostring(minEasyFind))
    if failed then os.exit(1) end
end

Check(ext ~= nil and type(ext.name) == "string" and ext.icon ~= nil, "the extension, with its name and icon")
Check(provider ~= nil and provider.extension == "questie", "its search provider, under the extension")
Check(provider ~= nil and type(provider.label) == "string", "the provider's label is text: " .. tostring(provider and provider.label))
Check(provider ~= nil and provider.lowResults == true, "a quest's name alone finds it, without quest or @quest")
for _, fn in ipairs({ "rows", "select", "tooltip", "hint", "place", "menu", "browse" }) do
    Check(provider ~= nil and type(provider[fn]) == "function", "provider." .. fn)
end
if provider then
    local ok, rows = pcall(provider.rows)
    Check(ok and type(rows) == "table" and #rows == 0, "no rows before Questie is ready")
    local choice
    for _, o in ipairs(provider.options or {}) do if o.choice then choice = o end end
    Check(choice ~= nil, "the Show choice on its filter row")
    if choice then
        Check(choice.get() == (mode == "old" and "inLog" or "notDone"),
            "Show reads " .. tostring(choice.get()) .. (mode == "old" and " from the old In log switch" or ""))
        ok = pcall(choice.set, "all")
        Check(ok and choice.get() == "all", "Show takes a new value")
    end
end
if ext and ext.settings then
    local kit = setmetatable({}, { __index = function() return function() return Stub() end end })
    local ok, err = pcall(ext.settings, Stub(), kit)
    Check(ok, "the settings page builds" .. (ok and "" or (": " .. tostring(err))))
end
if mode == "questie" then
    Check(onReady ~= nil, "waits for Questie's ready signal")
    local ok = onReady and pcall(onReady)
    Check(ok and printed[#printed] ~= nil and printed[#printed]:find("not available", 1, true) ~= nil,
        "no quest data: says quest search is off")
    local menu = trackerMenu.GetMenuForQuest(trackerMenu, { Id = 7 })
    Check(#menu == 3 and menu[2].text == "EasyFind Directions" and menu[3].text == "Cancel",
        "EasyFind Directions in Questie's tracker menu, before Cancel")
    Check(menu[2].func ~= nil and pcall(menu[2].func), "its entry runs")
end
-- The EasyFind checked out: its API file takes the extension and has every call the code makes without
-- asking for it first.
if mode == "core" then
    local API, real = _G.EasyFind.API, registered.real
    local function Calls(name) return real[name] and real[name].calls or 0 end
    Check((API.MINOR or 0) >= 1, "it has the Show choice and the gray marks (API MINOR 1): MINOR " .. tostring(API.MINOR))
    -- A name read without a call is asked for first; one called under another's check came with it.
    local with = { ShowQuestRewards = "CanShowQuestRewards" }
    local called, asked = {}, {}
    for _, src in ipairs(sources) do
        for name, after in (src:gsub("%-%-[^\n]*", "")):gmatch("[^%w_%.]API%.([%a_][%w_]*)%s*(.?)") do
            if after == "(" then called[name] = true else asked[name] = true end
        end
    end
    local plain, missing = {}, {}
    for name in pairs(called) do
        if not (asked[name] or asked[with[name]]) then
            plain[#plain + 1] = name
            if type(API[name]) ~= "function" then missing[#missing + 1] = name end
        end
    end
    table.sort(plain)
    table.sort(missing)
    Check(#plain > 0 and #missing == 0, "every call made without asking is in it (" .. table.concat(plain, ", ") .. ")"
        .. (#missing > 0 and (", missing: " .. table.concat(missing, ", ")) or ""))
    for name, other in pairs(with) do
        Check((API[name] == nil) == (API[other] == nil), name .. " is there where " .. other .. " is")
    end
    Check(real.RegisterExtension.took == true and real.RegisterSearchProvider.took == true,
        "its RegisterExtension and RegisterSearchProvider take the extension as written")
    -- Its settings page, built by EasyFind's own kit.
    local drawn = 0
    local sheet = Stub()
    rawset(sheet, "CreateFontString", function() drawn = drawn + 1 return Stub() end)
    local page = registered.page
    local built = page ~= nil and page.id == "questie" and pcall(page.build, sheet, Stub())
    Check(built and drawn > 0 and #errors == 0, "the settings page builds with its settings kit")
    rawset(env.C_QuestLog, "IsQuestFlaggedCompleted", function() return false end)
    rawset(env.C_QuestLog, "IsOnQuest", function() return false end)
    rawset(env.C_QuestLog, "IsComplete", function() return false end)
    rawset(env.C_Map, "GetAreaInfo", function(id) return areaNames[id] end)
    rawset(env.C_Map, "GetMapInfo", function(m) return m == 1413 and { name = "The Barrens" } or nil end)
    local ok = onReady and pcall(onReady)
    RunTimers()
    Check(ok and Calls("RefreshSearchProvider") > 0, "Questie ready: its RefreshSearchProvider hears the rows are in")
    local byName = {}
    for _, r in ipairs(provider.rows()) do byName[r.name] = r end
    local giver, twins = byName["The Wrath of Rath'mael"], byName["Twin Errand"]
    local place = giver and provider.place(giver)
    Check(type(place) == "table" and place.mapID == 1420 and Calls("CallAction") > 0,
        "a row's place, with no GPS to ask through its CallAction")
    local asks = Calls("HasAction")
    Check(giver ~= nil and pcall(provider.select, giver) and Calls("HasAction") > asks, "a click asks its HasAction for the GPS")
    local opener = API.ShowRows and "ShowRows" or "ShowScope"
    local opened = Calls(opener)
    Check(twins ~= nil and pcall(provider.select, twins) and Calls(opener) == opened + 1 and real[opener].took == true,
        "a click on a name's row opens its quests through its " .. opener)
    RunTimers()
    for _, e in ipairs(errors) do Check(false, "error: " .. e) end
    os.exit(failed and 1 or 0)
end
-- A row's line names a level once: "Needs level 60", never "Needs level 60: Level 60".
if mode == "data" then
    rawset(env.C_QuestLog, "IsQuestFlaggedCompleted", function() return false end)
    local inLog = {}
    rawset(env.C_QuestLog, "IsOnQuest", function(id) return inLog[id] == true end)
    rawset(env.C_QuestLog, "IsComplete", function() return false end)
    local ok = onReady and pcall(onReady)
    Check(ok, "Questie ready with its quest data")
    local tracker = registered.tracker
    Check(tracker ~= nil and tracker.frame == _G.Questie_BaseFrame, "Questie's tracker goes with Toggle Objective Tracker")
    Check(tracker ~= nil and tracker.show ~= nil and pcall(tracker.show) and trackerShows == 1,
        "and comes back through Questie's own show")
    rawset(env.C_Map, "GetAreaInfo", function(id) return areaNames[id] end)
    rawset(env.C_Map, "GetMapInfo", function(m) return m == 1413 and { name = "The Barrens" } or nil end)
    local rows
    ok, rows = pcall(provider.rows)
    local byId, rowOf = {}, {}
    local zoneRow
    for _, r in ipairs(ok and rows or {}) do
        if r.questId then byId[r.questId], rowOf[r.questId] = r.name, r end
        if r.zoneQuests == "The Barrens" then zoneRow = r end
    end
    -- A zone's row opens its quests by chain; a quest row says its level for EasyFind's level range.
    Check((rowOf[905] or {}).level == 10, "a quest row carries its level")
    Check(zoneRow ~= nil and zoneRow.name == zoneRow.zoneQuests .. " quests" and zoneRow.questId == nil
        and zoneRow.searchCommandDesc == "3 quests, by chain", "a zone with a few quests has a row: "
        .. tostring(zoneRow and zoneRow.name) .. ", " .. tostring(zoneRow and zoneRow.searchCommandDesc))
    Check(zoneRow ~= nil and provider.hint(zoneRow) == "Click: Quests by chain", "its hint says what a click lists")
    local minorWas = _G.EasyFind.API.MINOR
    _G.EasyFind.API.MINOR = 18
    registered.rowsPage = nil
    local zoneOk = zoneRow ~= nil and pcall(provider.select, zoneRow)
    local zonePage, shape = (registered.rowsPage or {})[3] or {}, {}
    for i, r in ipairs(zonePage) do shape[i] = r.heading or tostring(r.questId) end
    Check(zoneOk and (registered.rowsPage or {})[2] == (zoneRow or {}).name
        and table.concat(shape, " | ") == "Kolkar Leaders chain | 600 | 610 | Other quests | 300",
        "a click lists the zone's chains in order, then the rest: " .. table.concat(shape, " | "))
    -- EasyFind counts a folded heading's rows after its text: a count of the heading's own would be said twice.
    local counted
    for _, r in ipairs(zonePage) do
        if r.heading and r.heading:find("%(%d+%)%s*$") then counted = r.heading end
    end
    Check(counted == nil, "a heading carries no count of its own: " .. tostring(counted))
    _G.EasyFind.API.MINOR = 5
    registered.rowsPage = nil
    if zoneRow then pcall(provider.select, zoneRow) end
    local plain = {}
    for i, r in ipairs((registered.rowsPage or {})[3] or {}) do plain[i] = r.heading or tostring(r.questId) end
    Check(table.concat(plain, " | ") == "600 | 610 | 300",
        "an EasyFind without headings gets the same order with none: " .. table.concat(plain, " | "))
    -- A zone's quests run lowest level first, whatever part of another name's chain each is.
    local cragRow
    for _, r in ipairs(ok and rows or {}) do if r.zoneQuests == "Windshear Crag" then cragRow = r end end
    registered.rowsPage = nil
    if cragRow then pcall(provider.select, cragRow) end
    local crag = {}
    for i, r in ipairs((registered.rowsPage or {})[3] or {}) do crag[i] = tostring(r.name) end
    Check(table.concat(crag, " | ") == "Scout Report (part 2) | Ore Run (part 1)",
        "a zone's quests by level, not by another chain's part numbers: " .. table.concat(crag, " | "))
    -- Near me on: a zone's row counts the quests the list keeps, and its page lists those.
    local nearMe
    for _, o in ipairs(provider.options or {}) do if o.label == "Near me" then nearMe = o end end
    rawset(env.C_Map, "GetBestMapForUnit", function() return 1413 end)
    if nearMe then nearMe.set(true) end
    local caveRow
    for _, r in ipairs(provider.rows()) do if r.zoneQuests == "Wailing Caverns" then caveRow = r end end
    registered.rowsPage = nil
    if caveRow then pcall(provider.select, caveRow) end
    local cave = {}
    for i, r in ipairs((registered.rowsPage or {})[3] or {}) do cave[i] = tostring(r.questId) end
    table.sort(cave)
    Check(caveRow ~= nil and caveRow.searchCommandDesc == "2 quests, by chain" and table.concat(cave, ",") == "1700,1701",
        "Near me: a zone's page lists the quests its row counts: " .. tostring(caveRow and caveRow.searchCommandDesc)
        .. " / " .. table.concat(cave, ","))
    -- Reset to default on its page puts Near me and the Show pick back.
    local reset = registered.extensions.questie and registered.extensions.questie.resetSettings
    local showPick
    for _, o in ipairs(provider.options or {}) do if o.choice then showPick = o end end
    if showPick then showPick.set("all") end
    if reset then reset() end
    Check(reset ~= nil and nearMe ~= nil and nearMe.get() == false and showPick ~= nil and showPick.get() == "notDone",
        "Reset to default: Near me off, Show back to its default")
    rawset(env.C_Map, "GetBestMapForUnit", nil)
    provider.rows()
    _G.EasyFind.API.MINOR = minorWas
    registered.rowsPage = nil
    local dungeonQuest = rowOf[200] or {}
    Check(dungeonQuest.keywords ~= nil and dungeonQuest.keywords[1] == "Ruins of Lordaeron",
        "a dungeon's quest answers to the dungeon's name: " .. tostring(dungeonQuest.keywords and dungeonQuest.keywords[1]))
    Check(dungeonQuest.mapID == 1420, "and stands on its giver's map: " .. tostring(dungeonQuest.mapID))
    -- "rfk quests" found none of Razorfen Kraul's (2026-11-22): Questie files them under the part of
    -- The Barrens named for the dungeon, and the row answered to its map's name alone.
    local partQuest = rowOf[300] or {}
    local words = table.concat(partQuest.keywords or {}, " / ")
    Check(words == "The Barrens / Razorfen Kraul", "a quest filed under a named part of a zone answers to both names: " .. words)
    Check(partQuest.mapID == 1413, "and stands on the zone's map: " .. tostring(partQuest.mapID))
    -- "smgy quests" found none of the Graveyard's (2026-12-07).
    local wingWords = " " .. table.concat(rowOf[1051] and rowOf[1051].keywords or {}, " ") .. " "
    Check(wingWords:find(" smgy ", 1, true) ~= nil and wingWords:find(" graveyard ", 1, true) ~= nil,
        "a wing's quest answers to the wing's words: " .. wingWords)
    -- A dungeon's page lists the quests filed under it (EasyFind 2026-12-07).
    local dungeonPage = registered.instancePage
    local given = dungeonPage and dungeonPage.fn("Ruins of Lordaeron", 2999)
    local section = given and given.sections and given.sections[1]
    Check(section ~= nil and section.key == "quests" and section.rows[1] == rowOf[200],
        "a dungeon's page gets its quests: " .. tostring(section and section.rows[1] and section.rows[1].name))
    Check(dungeonQuest.searchCommandDesc ~= nil and dungeonQuest.searchCommandDesc:find("Ruins of Lordaeron, Deathguard Kristof", 1, true) ~= nil,
        "its line names the zone and the giver: " .. tostring(dungeonQuest.searchCommandDesc))
    local said = {}
    local tip = { SetText = function() end, AddLine = function(_, text) said[#said + 1] = text end }
    ok = pcall(provider.tooltip, dungeonQuest, tip)
    local starts, ends = false, false
    for _, line in ipairs(said) do
        if line == "Starts at Deathguard Kristof in Ruins of Lordaeron" then starts = true end
        if line == "Ends at Magistrate Sevren in Brill" then ends = true end
    end
    Check(ok and starts, "the tooltip says where the giver stands: " .. table.concat(said, " | "))
    Check(ok and ends, "and where the ender stands")
    -- Quests of one name are one row (clutter at "gnomer quest", 2026-11-24): the current one's,
    -- under the bare name, its parts on the row in order, numbered where one chain links them.
    local byName = {}
    for _, r in ipairs(ok and rows or {}) do byName[r.name] = r end
    local forging = byName["The Forging of Quel'Serrar"] or {}
    local parts = forging.questGroup or {}
    Check(#parts == 2 and parts[1].name == "The Forging of Quel'Serrar (part 1)" and parts[2].name == "The Forging of Quel'Serrar (part 2)"
        and forging.questChain == true and forging.questId == 7508,
        "alike names one chain links are one row, its parts numbered in order: " .. tostring(parts[1] and parts[1].name))
    Check(byId[7509] == nil, "no row for a part of its own")
    local partTwo = tostring(parts[2] and parts[2].searchCommandDesc)
    Check(partTwo:find("^Needs The Forging of Quel'Serrar %(part 1%) first") ~= nil,
        "a part names the part it needs first: " .. partTwo)
    Check(byId[7507] == "Foror's Compendium", "a name of its own keeps it")
    local twins = byName["Twin Errand"] or {}
    Check(twins.questGroup ~= nil and #twins.questGroup == 2 and twins.questChain == nil
        and tostring(twins.searchCommandDesc):find("^2 quests%. ") ~= nil,
        "alike names with no link are one row too, saying how many: " .. tostring(twins.searchCommandDesc))
    local hint = tostring(provider.hint(forging))
    Check(hint:find("^Click: All parts | ") ~= nil and tostring(provider.hint(twins)):find("^Click: All quests | ") ~= nil,
        "its click's word: all of them: " .. hint)
    Check(pcall(provider.select, forging) and registered.rowsPage ~= nil and registered.rowsPage[1] == "questie"
        and registered.rowsPage[2] == "The Forging of Quel'Serrar" and registered.rowsPage[3][1].questId == 7508
        and registered.rowsPage[3][2].questId == 7509, "a click lists its parts, in order")
    -- Ctrl lists the quest's whole chain in order, by Questie's links; a
    -- quest in none offers no Ctrl (2026-11-25: tracking moved to the
    -- right-click menu).
    local foror = byName["Foror's Compendium"] or {}
    Check(provider.hint(foror) == "Click: GPS | Shift: Link | Ctrl: Show chain | Alt: Quest log"
        and tostring(provider.hint(twins)):find("Ctrl", 1, true) == nil,
        "the gestures in order, Ctrl's chain where there is one: " .. tostring(provider.hint(foror)))
    registered.rowsPage = nil
    held.ctrl = true
    local chainOk = pcall(provider.select, foror)
    held.ctrl = nil
    local page = registered.rowsPage or {}
    local ids = {}
    for i, r in ipairs(page[3] or {}) do ids[i] = r.questId end
    Check(chainOk and page[2] == "Foror's Compendium chain" and table.concat(ids, ",") == "7507,7508,7509",
        "Ctrl lists the chain in order: " .. table.concat(ids, ","))
    -- Every branch: both quests it needs first, then it, then both ways on.
    registered.rowsPage = nil
    held.ctrl = true
    local branchOk = pcall(provider.select, byName["The Binding"] or {})
    held.ctrl = nil
    local at = {}
    for i, r in ipairs((registered.rowsPage or {})[3] or {}) do if r.questId then at[r.questId] = i end end
    Check(branchOk and at[900] and at[901] and at[902] and at[903] and at[904] and at[900] < at[902] and at[901] < at[902]
        and at[903] > at[902] and at[904] > at[902], "Ctrl lists every branch, each side of the quest")
    _G.EasyFind.API.MINOR = 18
    registered.rowsPage = nil
    held.ctrl = true
    pcall(provider.select, byName["The Binding"] or {})
    held.ctrl = nil
    _G.EasyFind.API.MINOR = 1
    local heads = {}
    for _, r in ipairs((registered.rowsPage or {})[3] or {}) do if r.heading then heads[#heads + 1] = r.heading end end
    Check(table.concat(heads, " / ") == "Needed first / This quest / Leads to", "under headings: " .. table.concat(heads, " / "))
    local gulch = ""
    for _, m in ipairs((byName["Gulch Duty"] or {}).questGroup or {}) do
        if m.questId == 907 then gulch = tostring(m.searchCommandDesc) end
    end
    Check(gulch:find("^Needs Gulch Duty %(level 19%) first") ~= nil,
        "one needing a quest of its own name and no part number says that one's level: " .. gulch)
    local binding = (byName["The Binding"] or {}).searchCommandDesc or ""
    Check(binding:find("^Needs Gather the Scrolls first") ~= nil, "a quest not available names what it needs first: " .. binding)
    local daily = byName["Daily Bread"] or {}
    local dailyWords = " " .. table.concat(daily.keywords or {}, " ") .. " "
    Check(dailyWords:find(" dailies ", 1, true) ~= nil and (daily.searchCommandDesc or ""):find("Level 10 Daily", 1, true) ~= nil,
        "a daily answers to dailies and says so: " .. tostring(daily.searchCommandDesc))
    -- Hovered, Questie's own reason in its brief words, the leading word taken off.
    for _, case in ipairs({ { "Unavailable: Reputation too low", "Not available: Reputation too low" },
                            { "\228\184\141\229\143\175\231\148\168\239\188\154\229\163\176\230\156\155", "Not available: \229\163\176\230\156\155" } }) do
        questDB.IsDoableVerbose = function() return case[1] end
        local lines = {}
        pcall(provider.tooltip, byName["The Binding"] or {}, { SetText = function() end, AddLine = function(_, t) lines[#lines + 1] = t end })
        local found = false
        for _, t in ipairs(lines) do if t == case[2] then found = true end end
        Check(found, "the tooltip gives Questie's reason: " .. case[2])
    end
    questDB.IsDoableVerbose = nil
    -- Shift links the game's own quest link in chat, else one built in the
    -- game's shape (level 0 on Forever); the rewards are on the menu.
    local linked
    local gameLinks = { [7507] = "GAME:7507" }
    rawset(env, "GetQuestLink", function(id) return gameLinks[id] end)
    rawset(env, "ChatEdit_GetActiveWindow", function() return nil end)
    rawset(env, "ChatEdit_InsertLink", function() return false end)
    rawset(env, "ChatFrame_OpenChat", function(text) linked = text end)
    local function ShiftClick(row)
        linked = nil
        held.shift = true
        local clicked = pcall(provider.select, row)
        held.shift = nil
        return clicked
    end
    registered.rewards = nil
    Check(ShiftClick(foror) and linked == "GAME:7507" and registered.rewards == nil,
        "Shift links the game's quest link: " .. tostring(linked))
    ShiftClick(parts[2] or {})
    Check(linked == "|cffffff00|Hquest:7509:0|h[The Forging of Quel'Serrar]|h|r",
        "with no game link, one built under the quest's own name: " .. tostring(linked))
    local gulchRow = {}
    for _, m in ipairs((byName["Gulch Duty"] or {}).questGroup or {}) do if m.questId == 907 then gulchRow = m end end
    ShiftClick(gulchRow)
    local classicLink = linked
    rawset(env, "WOW_PROJECT_CAMELOT", 19)
    rawset(env, "WOW_PROJECT_ID", 19)
    ShiftClick(gulchRow)
    rawset(env, "WOW_PROJECT_CAMELOT", nil)
    rawset(env, "WOW_PROJECT_ID", nil)
    Check(classicLink == "|cffffff00|Hquest:907:29|h[Gulch Duty]|h|r" and linked == "|cffffff00|Hquest:907:0|h[Gulch Duty]|h|r",
        "a built link carries the quest's level, 0 on Forever: " .. tostring(classicLink) .. " / " .. tostring(linked))
    local rewardsRow
    for _, r in ipairs(provider.menu(foror) or {}) do if r.label == "Show Rewards" then rewardsRow = r end end
    Check(rewardsRow ~= nil and pcall(rewardsRow.onClick) and registered.rewards and registered.rewards[1] == 7507
        and registered.rewards[2] == "Foror's Compendium", "the menu's Show Rewards lists the quest's rewards")
    -- A route to a log quest's objective brings its open objectives' creatures under the GPS arrow
    -- (2026-12-06): by name, the ones on the player's map first, a done objective's left out.
    registered.gps = true
    rawset(env.C_Map, "GetBestMapForUnit", function() return 1413 end)
    rawset(env.C_QuestLog, "GetQuestObjectives", function(id) return liveObjectives[id] end)
    rawset(env, "UnitGUID", function() return "Player-1-0000ABCD" end)
    inLog[600] = true
    local place = provider.place({ questId = 600, name = "Kolkar Leaders" })
    Check(type(place) == "table" and (place.npcName == "Kolkar Outrunner" or place.npcName == "Kolkar Drudge"),
        "an objective's spot names its creature for the Target button: " .. tostring(place and place.npcName))
    local function LastTargets()
        for i = #registered.calls, 1, -1 do
            if registered.calls[i][1] == "setQuestTargets" then
                local names = {}
                for n, t in ipairs(registered.calls[i][2]) do names[n] = t.name .. ":" .. tostring(t.kind) end
                return table.concat(names, ", ")
            end
        end
    end
    Check(registered.heard.routeStarted ~= nil and registered.heard.routeCleared ~= nil, "hears the GPS's routes")
    registered.heard.routeStarted({ name = place.name, category = "questie" })
    Check(LastTargets() == "Kolkar Outrunner:kill, Kolkar Drudge:kill, Barrens Giraffe:kill",
        "the open objectives' creatures, the player's map first: " .. tostring(LastTargets()))
    local keptDB = rawget(env, "EasyFindQuestieDB") or {}
    Check(keptDB.lead ~= nil and keptDB.lead["Player-1-0000ABCD"] == 600, "kept for a reload")
    liveObjectives[600][1].finished = true
    for i = 1, #frames do
        if frames[i].events.QUEST_LOG_UPDATE then frames[i].scripts.OnEvent(frames[i], "QUEST_LOG_UPDATE") end
    end
    RunTimers()
    Check(LastTargets() == "Barrens Giraffe:kill", "an objective done: its creatures go: " .. tostring(LastTargets()))
    registered.heard.arrived()
    registered.heard.routeCleared()
    Check(LastTargets() == "Barrens Giraffe:kill", "arrived and the route over: they stay for the killing")
    registered.heard.routeCleared("player")
    Check(LastTargets() == "", "arrived, then the player's own clear: gone")
    registered.heard.routeStarted({ name = place.name, category = "questie" })
    registered.heard.arrived()
    registered.heard.routeCleared("auto")
    Check(LastTargets() == "Barrens Giraffe:kill", "the GPS's own clear at the journey's end: they stay")
    registered.heard.routeStarted({ name = "Orgrimmar", category = "city" })
    Check(LastTargets() == "", "another route: gone")
    Check(keptDB.lead == nil, "and nothing kept")
    registered.heard.routeStarted({ name = place.name, category = "questie" })
    registered.heard.routeCleared()
    Check(LastTargets() == "", "its own route cleared short of the end: gone")
    inLog[600] = nil
    -- The GPS's following of a tracked quest: no wait once Questie is
    -- ready, and the quest focused in its tracker (2026-12-11).
    local actions = registered.actions
    Check(type(actions.loading) == "function" and actions.loading() == false, "ready: the GPS's following waits no more")
    _G.Questie.db = { char = { TrackerFocus = 600 } }
    Check(actions.focusedQuest() == 600, "the quest focused in Questie's tracker")
    _G.Questie.db.char.TrackerFocus = "600 2"
    Check(actions.focusedQuest() == 600, "a focused objective's quest")
    _G.Questie.db = nil
    Check(actions.focusedQuest() == nil, "none focused")
    -- An Alt-click on one of Questie's map icons: the GPS asks what it is
    -- (2026-12-11: the route named the spot's numbers, no quest).
    local quest600 = { Id = 600 }
    local icon = { UiMapID = 1413, x = 45.5, y = 60.25, miniMapIcon = false,
                   data = { Id = 600, QuestData = quest600, Type = "monster", Name = "Barrens Giraffe" } }
    inLog[600] = true
    local spot = actions.mapIcon(icon)
    Check(spot and spot.name == "Kolkar Leaders: objective" and spot.questID == 600, "an objective's icon: its quest, in the log")
    -- Our centered copies of the game's "!" and "?" (tools/center_icons.py), shipped beside the code.
    local tex = spot and type(spot.icon) == "string" and spot.icon:match("textures\\(.+)$")
    local file = tex and io.open(dir .. "/textures/" .. tex .. ".tga", "rb")
    Check(file ~= nil, "the objective's icon is our centered file, on disk")
    if file then file:close() end
    Check(spot and spot.mapID == 1413 and spot.x == 0.455 and spot.y == 0.6025, "at the icon's own spot")
    Check(spot and spot.npcName == "Barrens Giraffe" and spot.category == "questie", "its creature for the Target button")
    registered.heard.routeStarted(spot)
    Check(LastTargets() ~= "", "a route to it brings the quest's creatures under the arrow")
    registered.heard.routeStarted({ name = "Orgrimmar", category = "city" })
    inLog[600] = nil
    icon.data.Type = "available"
    spot = actions.mapIcon(icon)
    Check(spot and spot.name == "Kolkar Leaders: pickup" and spot.questID == nil and spot.npcName == nil, "a quest not taken yet: its pickup")
    icon.data.Type = "complete"
    Check(actions.mapIcon(icon).name == "Kolkar Leaders: turn-in", "a turn-in's icon")
    icon.data = { Id = 3482, Type = "manual", Name = "Innkeeper Boorand" }
    spot = actions.mapIcon(icon)
    Check(spot and spot.name == "Innkeeper Boorand" and spot.questID == nil, "a place of Questie's own: its name")
    icon.miniMapIcon = true
    Check(actions.mapIcon(icon) == nil, "a minimap icon is not the map's")
    Check(actions.mapIcon({}) == nil and actions.mapIcon(nil) == nil, "any other frame: nothing")
    -- Its world map icons' tooltips say what the GPS's Alt-click does (2026-12-12:
    -- "can we add \"Alt+click for GPS.\" hint to these objective tooltips").
    local iconTip = { lines = {} }
    function iconTip:GetOwner() return self.owner end
    function iconTip:AddLine(text) self.lines[#self.lines + 1] = text end
    function iconTip:Show() end
    _G.GameTooltip, _G.WorldMapFrame = iconTip, {}
    local pin = { owningMap = _G.WorldMapFrame }
    local hovered = { UiMapID = 1413, x = 45.5, y = 60.25, miniMapIcon = false, GetParent = function() return pin end,
                      data = { Id = 600, QuestData = quest600, Type = "complete", Name = "Barrens Giraffe" } }
    iconTip.owner = hovered
    mapIconTooltip.ShowOnTooltip(hovered, iconTip)
    Check(iconTip.lines[1] == "Alt+click for GPS.", "a world map icon's tooltip says what an Alt-click does")
    pin.owningMap = {}
    mapIconTooltip.ShowOnTooltip(hovered, iconTip)
    Check(#iconTip.lines == 1, "on another map no Alt-click is caught: no line")
    pin.owningMap = _G.WorldMapFrame
    mapIconTooltip.ShowOnTooltip(hovered, iconTip, {})
    Check(#iconTip.lines == 1, "a hovered path's tooltip: no line")
    registered.gps = false
    mapIconTooltip.ShowOnTooltip(hovered, iconTip)
    Check(#iconTip.lines == 1, "without the GPS: no line")
    registered.gps = true
    -- What Questie keeps off its lists, and another race's or class's, are left out.
    Check(byName["The Mad King"] == nil, "a quest Questie hides is left out")
    Check(byName["Kept Off The Map"] ~= nil, "one it keeps off its map only stays")
    Check(byName["Lunar Errand"] ~= nil, "an event's stays")
    Check(byName["Horde Business"] == nil and byName["Call of Water"] == nil, "another race's and another class's are left out")
    -- A quest update re-reads states only: an unmoved row keeps its table,
    -- and with no row moved EasyFind is not asked to refresh.
    RunTimers()
    local before = registered.refreshes
    Check(questUpdate ~= nil, "listens to Questie's quest updates")
    if questUpdate then
        questUpdate()
        RunTimers()
        Check(registered.refreshes == before, "a quest update that moves no row asks for no refresh")
        inLog[7508] = true
        questUpdate()
        RunTimers()
        Check(registered.refreshes == before + 1, "a quest taken: one refresh, got " .. (registered.refreshes - before))
        local again = provider.rows()
        local lead = again[1] or {}
        Check(lead.questId == 7508 and lead.inLog == true and lead.questGroup ~= nil, "the log's quest leads, its name's row")
        Check(lead.searchCommandDesc == "Part 1 of 2. In your log", "its line says so: " .. tostring(lead.searchCommandDesc))
        local was, now = {}, {}
        for _, r in ipairs(ok and rows or {}) do if r.questId then was[r.questId] = r end end
        for _, r in ipairs(again) do if r.questId then now[r.questId] = r end end
        Check(now[7507] ~= nil and now[7507] == was[7507], "an unmoved quest keeps its row")
    end
end
if ns.Subtext then
    rawset(env.C_QuestLog, "IsQuestFlaggedCompleted", function() return false end)
    local quest = { questLevel = 60, requiredLevel = 60 }
    local bound = ns.Q.db
    ns.Q.db = {
        QueryQuestSingle = function(_, field) return quest[field] end,
        IsDoable = function() return false end,
    }
    local ok, line = pcall(ns.Subtext, 7509, false, 10)
    Check(ok and line == "Needs level 60", "the needed level said once: " .. tostring(line))
    quest.requiredLevel = 58
    ok, line = pcall(ns.Subtext, 7509, false, 10)
    Check(ok and line == "Needs level 58: Level 60", "a different quest level still shown: " .. tostring(line))
    ns.Q.db = bound
end
for i = 1, #frames do
    local f = frames[i]
    if f.scripts.OnEvent then
        for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA" }) do
            local ok, err = pcall(f.scripts.OnEvent, f, e)
            if not ok then Check(false, "event " .. e .. ": " .. tostring(err)) end
        end
    end
end
os.exit(failed and 1 or 0)
