-- Questie's quests as EasyFind search rows: found by name, a click asks
-- EasyFind's GPS for directions to the giver, the objectives or the turn-in.
-- Quest data is read from Questie at runtime, never copied.
local _, ns = ...
local API = EasyFind and EasyFind.API
if not (API and API.VERSION == 1) or ns.tooOld then return end

local L = ns.L
-- Loaded beside Questie (OptionalDeps), nothing without it.
local IsAddOnLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
if not (IsAddOnLoaded and IsAddOnLoaded("Questie")) then return end
local KEY = "questie"
local ICON = "Interface\\AddOns\\EasyFind_Questie\\quest"
local MAX_SOURCES = 12    -- drop sources read for an item objective
-- The game's quest marks: ! to pick up, ? in the log (gray until done), a
-- check once turned in (the ready-check mark).
-- The game's gossip "!" and "?", centered (tools/center_icons.py): its own
-- files set the "?" 1.5 px right of the middle.
local ART = "Interface\\AddOns\\EasyFind_Questie\\textures\\"
local ICON_AVAILABLE, ICON_TURN_IN, ICON_IN_PROGRESS = ART .. "quest_available", ART .. "quest_turnin", ART .. "quest_incomplete"
local ICON_DONE = 136814

local C_QuestLog, C_Map = C_QuestLog, C_Map
local IsShiftKeyDown, IsAltKeyDown, IsControlKeyDown = IsShiftKeyDown, IsAltKeyDown, IsControlKeyDown
local sformat, mhuge, tconcat = string.format, math.huge, table.concat

-- The quest log by client: retail and Forever answer through C_QuestLog;
-- Era, Anniversary and Mists keep the log-index calls (C_QuestLog.IsComplete
-- is nil there and every row died on it, 2026-10-28).
local function LogIndex(id)
    if C_QuestLog.GetLogIndexForQuestID then return C_QuestLog.GetLogIndexForQuestID(id) end
    local index = GetQuestLogIndexByID and GetQuestLogIndexByID(id)
    return index and index > 0 and index or nil
end

local function IsDone(id)
    if C_QuestLog.IsComplete then return C_QuestLog.IsComplete(id) end
    local index = LogIndex(id)
    if not index then return false end
    local isComplete = select(6, GetQuestLogTitle(index))
    return isComplete ~= nil and isComplete > 0
end

local function IsWatched(id)
    if C_QuestLog.GetQuestWatchType then return C_QuestLog.GetQuestWatchType(id) ~= nil end
    local index = LogIndex(id)
    return index ~= nil and IsQuestWatched(index) and true or false
end

local function SetWatched(id, on)
    if C_QuestLog.AddQuestWatch then
        if on then C_QuestLog.AddQuestWatch(id, Enum.QuestWatchType and Enum.QuestWatchType.Manual)
        else C_QuestLog.RemoveQuestWatch(id) end
        return
    end
    local index = LogIndex(id)
    if not index then return end
    if on then AddQuestWatch(index) else RemoveQuestWatch(index) end
end

-- The quest chosen in the log, true when it could be.
local function SelectInLog(id)
    if C_QuestLog.SetSelectedQuest then
        C_QuestLog.SetSelectedQuest(id)
        return true
    end
    local index = LogIndex(id)
    if index and SelectQuestLogEntry then
        SelectQuestLogEntry(index)
        return true
    end
    return false
end

-- Questie's modules, bound when it says it is ready; nil until then.
local Q = {}
local ready = false

-- dbVersion 2: the three state switches became one Show choice.
local function DB()
    EasyFindQuestieDB = EasyFindQuestieDB or {}
    local db = EasyFindQuestieDB
    if (db.dbVersion or 1) < 2 then
        if db.inLog then db.show = "inLog"
        elseif db.available then db.show = "available"
        elseif db.hideDone == false then db.show = "all" end
        db.inLog, db.available, db.hideDone = nil, nil, nil
        db.dbVersion = 2
    end
    return db
end

-- ==== Questie ================================================================

local function Bind()
    local Loader = QuestieLoader
    if not (Loader and Loader.ImportModule) then return false end
    local QDB = Loader:ImportModule("QuestieDB")
    local Zones = Loader:ImportModule("ZoneDB")
    if type(QDB) ~= "table" or type(Zones) ~= "table" then return false end
    local need = { "QueryQuestSingle", "QueryNPCSingle", "QueryObjectSingle", "QueryItemSingle", "GetQuest", "IsDoable" }
    for i = 1, #need do
        if type(QDB[need[i]]) ~= "function" then return false end
    end
    if type(QDB.QuestPointers) ~= "table" or type(Zones.GetUiMapIdByAreaId) ~= "function" then return false end
    Q.db, Q.zones = QDB, Zones
    -- The tracker's own actions, for the row menu; each probed when used.
    Q.tracker, Q.quest, Q.trackerFrame = Loader:ImportModule("TrackerUtils"), Loader:ImportModule("QuestieQuest"), Loader:ImportModule("QuestieTracker")
    -- What Questie keeps off its lists, and whose character this is (Listed).
    Q.corrections, Q.event, Q.player = Loader:ImportModule("QuestieCorrections"), Loader:ImportModule("QuestieEvent"), Loader:ImportModule("QuestiePlayer")
    local blacklist = Loader:ImportModule("QuestieQuestBlacklist")
    Q.hideOnMap = type(blacklist) == "table" and blacklist.HIDE_ON_MAP or "HIDE_ON_MAP"
    return true
end

local function QuestName(id)
    local name = Q.db.QueryQuestSingle(id, "name")
    return type(name) == "string" and name ~= "" and name or nil
end

local function MapOfArea(areaId)
    return areaId and areaId > 0 and Q.zones:GetUiMapIdByAreaId(areaId) or nil
end

local function AreaName(areaId)
    local mapID = MapOfArea(areaId)
    local info = mapID and C_Map.GetMapInfo(mapID)
    if info then return info.name end
    return areaId and areaId > 0 and C_Map.GetAreaInfo(areaId) or nil
end

local function Starters(id)
    local by = Q.db.QueryQuestSingle(id, "startedBy")
    if type(by) ~= "table" then return nil end
    return by[1], by[2], by[3]
end

local function Finishers(id)
    local by = Q.db.QueryQuestSingle(id, "finishedBy")
    if type(by) ~= "table" then return nil end
    return by[1], by[2]
end

local function FirstGiver(id)
    local npcs, objects, items = Starters(id)
    if npcs and npcs[1] then return "npc", npcs[1] end
    if objects and objects[1] then return "object", objects[1] end
    if items and items[1] then return "item", items[1] end
    return nil
end

local function EntityName(kind, eid)
    local name
    if kind == "npc" then name = Q.db.QueryNPCSingle(eid, "name")
    elseif kind == "object" then name = Q.db.QueryObjectSingle(eid, "name")
    elseif kind == "item" then name = Q.db.QueryItemSingle(eid, "name") end
    return type(name) == "string" and name or nil
end

-- Where a quest's giver or ender stands: the area, and its name.
local function EntityArea(kind, eid)
    if kind == "npc" then return Q.db.QueryNPCSingle(eid, "zoneID") end
    if kind == "object" then return Q.db.QueryObjectSingle(eid, "zoneID") end
    return nil
end

local function EntityZone(kind, eid)
    return AreaName(EntityArea(kind, eid))
end

-- The map a giver stands on: its first spawn's zone (its own area is a
-- subzone with no map of its own).
local function EntityMap(kind, eid)
    local spawns = kind == "npc" and Q.db.QueryNPCSingle(eid, "spawns")
        or kind == "object" and Q.db.QueryObjectSingle(eid, "spawns")
    if type(spawns) ~= "table" then return nil end
    for areaId in pairs(spawns) do
        local mapID = MapOfArea(areaId)
        if mapID then return mapID end
    end
    return nil
end

-- A quest's zone: its own area, else where its giver stands.
local function ZoneName(id)
    return AreaName(Q.db.QueryQuestSingle(id, "zoneOrSort")) or EntityZone(FirstGiver(id))
end

-- ==== spots =================================================================

-- Where the player stands, as world coordinates on its continent.
local function PlayerWorld()
    local m = C_Map.GetBestMapForUnit("player")
    local pos = m and C_Map.GetPlayerMapPosition(m, "player")
    if not pos then return nil end
    local ci, wp = C_Map.GetWorldPosFromMapPos(m, pos)
    if not wp then return nil end
    local x, y = wp:GetXY()
    return ci, x, y
end

-- Questie's spawns ({ [areaId] = { { x, y }, ... } }, map percent) as
-- EasyFind destinations; instance markers (negative) left out. npc: a
-- creature's, named for the GPS's Target button near it.
local function SpawnSpots(spawns, name, out, npc)
    if type(spawns) ~= "table" then return out end
    for areaId, list in pairs(spawns) do
        local mapID = MapOfArea(areaId)
        if mapID and type(list) == "table" then
            for i = 1, #list do
                local c = list[i]
                if c and c[1] and c[1] >= 0 and c[2] and c[2] >= 0 then
                    out[#out + 1] = { name = name, mapID = mapID, x = c[1] / 100, y = c[2] / 100,
                                      npcName = npc and name or nil }
                end
            end
        end
    end
    return out
end

-- A creature's spots from Questie's spawns.
local function NpcSpots(npcId, out)
    return SpawnSpots(Q.db.QueryNPCSingle(npcId, "spawns"), EntityName("npc", npcId), out, true)
end

local function ObjectSpots(objectId, out)
    return SpawnSpots(Q.db.QueryObjectSingle(objectId, "spawns"), EntityName("object", objectId), out)
end

local function ListSpots(kind, ids, out, limit)
    if type(ids) ~= "table" then return out end
    for i = 1, limit and math.min(#ids, limit) or #ids do
        if kind == "npc" then NpcSpots(ids[i], out) else ObjectSpots(ids[i], out) end
    end
    return out
end

-- The spot nearest the player on its continent, else the first the GPS
-- can reach.
local function Nearest(spots)
    local ci, px, py = PlayerWorld()
    local best, bestD
    for i = 1, #spots do
        local s = spots[i]
        if API.CallAction("gps", "canNavigate", s) ~= false then
            local d = mhuge
            if ci then
                local sci, wp = C_Map.GetWorldPosFromMapPos(s.mapID, CreateVector2D(s.x, s.y))
                if wp and sci == ci then
                    local wx, wy = wp:GetXY()
                    d = (wx - px) ^ 2 + (wy - py) ^ 2
                end
            end
            if not best or d < bestD then best, bestD = s, d end
        end
    end
    return best
end

local function Navigate(dest, step)
    if API.HasAction("gps", "navigate") then
        dest.step = step
        API.CallAction("gps", "navigate", dest, { popout = true })
    elseif C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(dest.mapID) then
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(dest.mapID, dest.x, dest.y))
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    end
end

-- The destination is named for the quest and its state ("Cave Mushrooms:
-- pickup"); the last step's sentence says what stands there. Its category
-- is the provider's, so the route's end pin draws the mark in its well.
local function DestFor(spots, questName, nameKey, stepKey, icon)
    local dest = Nearest(spots)
    if not dest then return nil end
    dest.name = sformat(L[nameKey], questName)
    dest.step = L[stepKey]
    dest.icon = icon
    dest.category = KEY
    return dest
end

local function StarterDest(id, questName)
    local npcs, objects = Starters(id)
    return DestFor(ListSpots("object", objects, ListSpots("npc", npcs, {})), questName, "DEST_PICKUP_FMT", "STEP_GIVER", ICON_AVAILABLE)
end

local function FinisherDest(id, questName)
    local npcs, objects = Finishers(id)
    return DestFor(ListSpots("object", objects, ListSpots("npc", npcs, {})), questName, "DEST_TURN_IN_FMT", "STEP_TURN_IN", ICON_TURN_IN)
end

-- The spots an objective is done at, by its kind.
local function ObjectiveSpots(data)
    local out = {}
    local kind = data.Type
    if kind == "monster" then
        NpcSpots(data.Id, out)
    elseif kind == "object" then
        ObjectSpots(data.Id, out)
    elseif kind == "item" then
        ListSpots("npc", Q.db.QueryItemSingle(data.Id, "npcDrops"), out, MAX_SOURCES)
        ListSpots("object", Q.db.QueryItemSingle(data.Id, "objectDrops"), out, MAX_SOURCES)
    elseif kind == "killcredit" then
        ListSpots("npc", data.IdList, out, MAX_SOURCES)
    elseif kind == "event" then
        SpawnSpots(data.Coordinates, data.Text, out)
    end
    return out
end

-- An objective's destination name, the quest it is of: a route there
-- brings the quest's creatures under the GPS arrow (Targets, below).
local objectiveQuest = {}

-- The first objective still open, in Questie's order (matched to the log);
-- the turn-in when none has a place.
local function ObjectiveDest(id, questName)
    local quest = Q.db.GetQuest(id)
    local data = quest and quest.ObjectiveData
    local live = data and data[1] and C_QuestLog.GetQuestObjectives(id)
    for i = 1, data and #data or 0 do
        if not (live and live[i] and live[i].finished) then
            local spots = ObjectiveSpots(data[i])
            if #spots > 0 then
                local dest = DestFor(spots, questName, "DEST_OBJECTIVE_FMT", "STEP_OBJECTIVE", ICON_IN_PROGRESS)
                if dest then objectiveQuest[dest.name] = id end
                return dest
            end
        end
    end
    return FinisherDest(id, questName)
end

-- Where a click goes, by the quest's state; nil when nowhere is known.
local function QuestDest(id, questName)
    if C_QuestLog.IsOnQuest(id) then
        if IsDone(id) then return FinisherDest(id, questName) end
        return ObjectiveDest(id, questName)
    end
    return StarterDest(id, questName)
end

-- What each gesture does, by the quest's state.
-- A quest's chain, its quests' rows in order (below, with the walk's state).
local Chain

-- The chain's page: what comes first, the quest, what it leads to, each
-- under its heading (EasyFind 5.12, API MINOR 18); a plain list before it.
local function ChainPage(chain, before)
    if (API.MINOR or 0) < 18 then return chain end
    local page = {}
    if before > 0 then page[#page + 1] = { heading = L["CHAIN_BEFORE"] } end
    for i = 1, #chain do
        if i == before + 1 then page[#page + 1] = { heading = L["CHAIN_THIS"] } end
        if i == before + 2 then page[#page + 1] = { heading = L["CHAIN_AFTER"] } end
        page[#page + 1] = chain[i]
    end
    return page
end

-- A quest's item rewards, as a boss's loot, where EasyFind has them (5.8 on
-- Forever, Era, TBC): on the right-click menu.
local function Rewarding()
    return API.CanShowQuestRewards ~= nil and API.CanShowQuestRewards() == true
end

-- A sentence, as a table's words put Shift last.
local function Hint(row)
    if row.zoneQuests then return L["HINT_CLICK"] .. ": " .. L["HINT_ZONE"] end
    local id = row.questId
    if not (ready and id) then return nil end
    -- A name's quests: the click lists them, the rest act on the current one.
    local click = L["HINT_GPS"]
    if row.questGroup then click = row.questChain and L["HINT_PARTS"] or L["HINT_QUESTS"] end
    local s = L["HINT_CLICK"] .. ": " .. click .. " | Shift: " .. L["HINT_LINK"]
    if API.ShowRows and Chain(id) then s = s .. " | Ctrl: " .. L["HINT_CHAIN"] end
    return s .. " | Alt: " .. L["HINT_QUEST_LOG"]
end

local function InsertChatLink(link)
    local active = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    if active and active:IsShown() then
        active:Insert(link)
    elseif not (ChatEdit_InsertLink and ChatEdit_InsertLink(link)) and ChatFrame_OpenChat then
        ChatFrame_OpenChat(link)
    end
end

-- The game's own quest link where it has one (a quest in the log), else one
-- built under the quest's own name. A sent line keeps a link only in the
-- game's shape: on Forever its level is 0, on the classic clients the quest's.
local function LinkQuest(row)
    local id = row.questId
    local link = GetQuestLink and GetQuestLink(id)
    if not link or link == "" then
        local forever = WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT
        local level = forever and 0 or Q.db.QueryQuestSingle(id, "questLevel") or 0
        link = sformat("|cffffff00|Hquest:%d:%d|h[%s]|h|r", id, level, row.baseName or row.name)
    end
    InsertChatLink(link)
end

local function OpenQuestLog(id)
    local onQuest = C_QuestLog.IsOnQuest(id)
    if onQuest and QuestMapFrame_OpenToQuestDetails then
        C_QuestLog.SetSelectedQuest(id)
        QuestMapFrame_OpenToQuestDetails(id)
    elseif onQuest and QuestLog_SetSelection and QuestLogFrame and LogIndex(id) then
        -- The classic log: shown, then set to the quest's entry.
        ShowUIPanel(QuestLogFrame)
        QuestLog_SetSelection(LogIndex(id))
    elseif ToggleQuestLog then
        ToggleQuestLog()
    end
end

-- Shift links it in chat, Alt opens the log to it, Ctrl lists its chain in
-- order (EasyFind 5.8, API MINOR 14); a plain click asks the GPS.
local ShowZone

local function Select(row)
    if row.zoneQuests then return ready and ShowZone(row.zoneQuests) end
    local id = row.questId
    if not (ready and id) then return end
    if IsShiftKeyDown() then return LinkQuest(row) end
    if IsAltKeyDown() then return OpenQuestLog(id) end
    if IsControlKeyDown() then
        local chain, before = nil, 0
        if API.ShowRows then chain, before = Chain(id) end
        if chain then API.ShowRows(KEY, sformat(L["CHAIN_FMT"], row.baseName or row.name), ChainPage(chain, before)) end
        return
    end
    -- A name's quests: all of them in order, on a page (EasyFind 5.8, API
    -- MINOR 14); an older EasyFind searches the name.
    if row.questGroup then
        if API.ShowRows then return API.ShowRows(KEY, row.name, row.questGroup) end
        return API.ShowScope(KEY, row.name)
    end
    ns.Directions(id, row.name)
end

-- Directions to the quest's current step (the giver, the next objective,
-- the turn-in); said when it has none. A row's plain click, and the entry
-- in Questie's own tracker menu (TrackerMenu.lua).
function ns.Directions(id, name)
    if not ready then return end
    name = name or QuestName(id) or ""
    local dest = QuestDest(id, name)
    if dest then return Navigate(dest, dest.step) end
    local _, _, items = Starters(id)
    if not C_QuestLog.IsOnQuest(id) and items and items[1] then
        print(sformat(L["ITEM_START"], name, EntityName("item", items[1]) or items[1]))
    else
        print(sformat(L["NO_PLACE"], name))
    end
end

-- The GPS asks here first for a quest's next step (its focused-quest key, a
-- quest the player tracks, the step after an objective): Era and TBC place
-- no quest of their own.
if API.RegisterAction then
    API.RegisterAction("questie", "questDestination", function(id)
        if not (ready and type(id) == "number") then return nil end
        return QuestDest(id, QuestName(id) or "")
    end)
    -- The quest focused in Questie's tracker (its own focus or one of its
    -- objectives'), for the GPS to follow.
    API.RegisterAction("questie", "focusedQuest", function()
        local focus = ready and Questie.db and Questie.db.char and Questie.db.char.TrackerFocus
        if type(focus) == "number" then return focus end
        return type(focus) == "string" and tonumber(focus:match("^(%d+)")) or nil
    end)
    -- True until Questie has said it is ready: the GPS holds its following.
    API.RegisterAction("questie", "loading", function() return not ns.settled end)
    -- One of Questie's icons on the world map, handed over by the GPS's
    -- Alt-click: its own spot, named for its quest and what stands there.
    local ICON_KINDS = { available = { "DEST_PICKUP_FMT", "STEP_GIVER", ICON_AVAILABLE },
                         complete = { "DEST_TURN_IN_FMT", "STEP_TURN_IN", ICON_TURN_IN },
                         objective = { "DEST_OBJECTIVE_FMT", "STEP_OBJECTIVE", ICON_IN_PROGRESS } }
    local function MapIconDest(frame)
        if not (ready and type(frame) == "table") or frame.miniMapIcon then return nil end
        local data, mapID, x, y = frame.data, frame.UiMapID, frame.x, frame.y
        if not (type(data) == "table" and type(mapID) == "number" and type(x) == "number" and type(y) == "number") then return nil end
        local dest = { mapID = mapID, x = x / 100, y = y / 100 }
        local id = data.QuestData and data.Id
        local questName = type(id) == "number" and QuestName(id)
        if not questName then
            -- A place of Questie's own (a trainer, a mailbox): its name.
            dest.name = type(data.Name) == "string" and data.Name ~= "" and data.Name or nil
            return dest
        end
        local kind = ICON_KINDS[data.Type] or ICON_KINDS.objective
        dest.name, dest.step, dest.icon, dest.category = sformat(L[kind[1]], questName), L[kind[2]], kind[3], KEY
        -- In the log: the GPS tracks it, an objective's creatures go under its arrow.
        if C_QuestLog.IsOnQuest(id) then
            dest.questID = id
            if kind == ICON_KINDS.objective then
                objectiveQuest[dest.name] = id
                if data.Type == "monster" or data.Type == "killcredit" then dest.npcName = data.Name end
            end
        end
        return dest
    end
    API.RegisterAction("questie", "mapIcon", MapIconDest)
    -- Its icons' tooltips on the world map say what the GPS's Alt-click does
    -- there, where it leads somewhere.
    function ns.HintMapIcons()
        local tips = QuestieLoader:ImportModule("MapIconTooltip")
        if not (type(tips) == "table" and type(tips.ShowOnTooltip) == "function") then return end
        hooksecurefunc(tips, "ShowOnTooltip", function(icon, tooltip, owner)
            if owner or tooltip ~= GameTooltip or tooltip:GetOwner() ~= icon or not API.HasAction("gps", "navigate") then return end
            local pin = icon:GetParent()
            if not (pin and pin.owningMap == WorldMapFrame and MapIconDest(icon)) then return end
            local green = GREEN_FONT_COLOR
            tooltip:AddLine(L["ALT_CLICK_GPS"], green and green.r or 0.1, green and green.g or 1, green and green.b or 0.1)
            tooltip:Show()
        end)
    end
end

-- The GPS looks again at the quest it follows: Questie's spots are up, or
-- the focus in its tracker moved (no event of the game's tells it).
local function FollowAgain()
    if API.HasAction("gps", "followQuest") then API.CallAction("gps", "followQuest") end
end

-- ==== targets under the GPS arrow ============================================

-- The quest whose objective the GPS last led to: its open objectives'
-- creatures go under the arrow as Target buttons (the GPS's
-- setQuestTargets) until they are done, another route starts, or its own
-- is cleared short of its end. Kept per character over a reload.
local MAX_TARGETS, PER_OBJECTIVE = 6, 3
local lead = { sent = "" }   -- quest, arrived, sent (the names last given)

local function SpawnsOnMap(npcId, mapID)
    local spawns = Q.db.QueryNPCSingle(npcId, "spawns")
    if type(spawns) ~= "table" then return false end
    for areaId in pairs(spawns) do
        if MapOfArea(areaId) == mapID then return true end
    end
    return false
end

-- Up to limit of those creatures by name, the ones on the player's map first.
local function AddCreatures(out, seen, ids, limit, mapID)
    if type(ids) ~= "table" then return end
    local took = 0
    for pass = 1, 2 do
        for i = 1, math.min(#ids, MAX_SOURCES) do
            if took < limit and #out < MAX_TARGETS and (pass == 2 or (mapID and SpawnsOnMap(ids[i], mapID))) then
                local name = EntityName("npc", ids[i])
                if name and name ~= "" and not seen[name] then
                    seen[name] = true
                    out[#out + 1] = { name = name, kind = "kill" }
                    took = took + 1
                end
            end
        end
    end
end

-- The creatures a log quest's open objectives want: the one to kill, a
-- kill credit's, an item's droppers.
local function QuestTargets(id)
    local out = {}
    if not C_QuestLog.IsOnQuest(id) or IsDone(id) then return out end
    local quest = Q.db.GetQuest(id)
    local data = quest and quest.ObjectiveData
    if type(data) ~= "table" then return out end
    local live = C_QuestLog.GetQuestObjectives(id)
    local mapID, seen, one = C_Map.GetBestMapForUnit("player"), {}, {}
    for i = 1, #data do
        local objective = data[i]
        if not (type(live) == "table" and live[i] and live[i].finished) then
            if objective.Type == "monster" then
                one[1] = objective.Id
                AddCreatures(out, seen, one, 1, mapID)
            elseif objective.Type == "killcredit" then
                AddCreatures(out, seen, objective.IdList, PER_OBJECTIVE, mapID)
            elseif objective.Type == "item" then
                AddCreatures(out, seen, Q.db.QueryItemSingle(objective.Id, "npcDrops"), PER_OBJECTIVE, mapID)
            end
        end
    end
    return out
end

local function Remember(id)
    local guid = UnitGUID and UnitGUID("player")
    if type(guid) ~= "string" then return end
    local db = DB()
    if id then
        db.lead = db.lead or {}
        db.lead[guid] = id
    elseif db.lead then
        db.lead[guid] = nil
        if not next(db.lead) then db.lead = nil end
    end
end

local progress = CreateFrame("Frame")

local function SyncTargets()
    if not (ready and API.HasAction("gps", "setQuestTargets")) then return end
    local list = lead.quest and QuestTargets(lead.quest) or {}
    if #list == 0 then lead.quest = nil end
    local names = {}
    for i = 1, #list do names[i] = list[i].name end
    local key = tconcat(names, "\n")
    if key ~= lead.sent then
        lead.sent = key
        API.CallAction("gps", "setQuestTargets", list)
    end
    Remember(lead.quest)
    -- The log's news matters only while a quest's creatures are up.
    if lead.quest then progress:RegisterEvent("QUEST_LOG_UPDATE") else progress:UnregisterEvent("QUEST_LOG_UPDATE") end
end

progress:SetScript("OnEvent", function()
    if lead.waiting then return end
    lead.waiting = true
    C_Timer.After(0.2, function()
        lead.waiting = nil
        SyncTargets()
    end)
end)

local function RestoreLead()
    local guid = UnitGUID and UnitGUID("player")
    local kept = type(guid) == "string" and DB().lead
    local id = kept and kept[guid]
    if not id then return end
    -- No route of its own to be cleared short: it stays until done or another route starts.
    lead.quest, lead.arrived = id, true
    SyncTargets()
end

if API.On then
    API.On("gps", "routeStarted", function(dest)
        if not ready then return end
        lead.quest = type(dest) == "table" and dest.category == KEY and objectiveQuest[dest.name] or nil
        lead.arrived = false
        SyncTargets()
    end)
    API.On("gps", "arrived", function() lead.arrived = true end)
    -- Kept past the GPS's own clear at a journey's end; the player's own takes them.
    API.On("gps", "routeCleared", function(by)
        if not ready or (lead.arrived and by ~= "player") then return end
        lead.quest = nil
        SyncTargets()
    end)
end

-- For the map search and the GPS box: where a pick would go, right now.
local function Place(row)
    if not (ready and row.questId) then return nil end
    return QuestDest(row.questId, row.name)
end

-- ==== the row's Questie menu =================================================

local function Action(label, fn)
    return { kind = "action", label = label, onClick = fn }
end

local function Focused(questId, objectiveIndex)
    local focus = Questie.db and Questie.db.char and Questie.db.char.TrackerFocus
    if objectiveIndex then return focus == questId .. " " .. objectiveIndex end
    return focus == questId
end

local function Unfocus()
    Q.tracker:UnFocus()
    if Q.quest.ToggleNotes then Q.quest:ToggleNotes(true) end
end

-- Questie's per-character tracker tables, written as its own menu writes
-- them; nil when this version keeps them elsewhere.
local function CharTable(name)
    local char = Questie.db and Questie.db.char
    local t = char and char[name]
    return type(t) == "table" and t or nil
end

local function TrackerRedraw()
    if InCombatLockdown() then return end
    if Q.trackerFrame.Update then Q.trackerFrame:Update() end
end

local function MinimizeRow(id)
    local collapsed = CharTable("collapsedQuests")
    if not collapsed then return nil end
    local on = collapsed[id] and true or false
    return Action(on and L["MENU_MAXIMIZE"] or L["MENU_MINIMIZE"], function()
        collapsed[id] = not on
        TrackerRedraw()
    end)
end

-- Hide Icons for the quest (objective nil) or one objective: the flag on
-- Questie's live object and in its saved table, then its icons redraw.
local function HideIconsRow(id, quest, objective)
    local saved = CharTable(objective and "TrackerHiddenObjectives" or "TrackerHiddenQuests")
    local redraw = Q.quest.ToggleQuestNotes
    if not (saved and redraw) then return nil end
    local target = objective or quest
    local key = objective and (id .. " " .. objective.Index) or id
    local hidden = target.HideIcons and true or false
    return Action(hidden and L["MENU_SHOW_ICONS"] or L["MENU_HIDE_ICONS"], function()
        target.HideIcons = (not hidden) or nil
        saved[key] = (not hidden) or nil
        redraw(hidden)
    end)
end

local function LockRow()
    local profile = Questie.db and Questie.db.profile
    local Base = QuestieLoader:ImportModule("TrackerBaseFrame")
    if not (profile and Base.Update) then return nil end
    local locked = profile.trackerLocked and true or false
    return Action(locked and L["MENU_UNLOCK_TRACKER"] or L["MENU_LOCK_TRACKER"], function()
        profile.trackerLocked = not locked
        Base:Update()
    end)
end

-- ==== abandon, asked in EasyFind's box ========================================

-- Marks the quest as the one to abandon: true, its name and the items
-- lost with it. Forever gives item ids, the older clients the names joined.
local function MarkForAbandon(id)
    if not LogIndex(id) then return false end
    if C_QuestLog.GetAbandonQuestItems then
        local selected = C_QuestLog.GetSelectedQuest()
        C_QuestLog.SetSelectedQuest(id)
        C_QuestLog.SetAbandonQuest()
        C_QuestLog.SetSelectedQuest(selected)
        local names = {}
        for _, itemID in ipairs(C_QuestLog.GetAbandonQuestItems() or names) do
            names[#names + 1] = C_Item.GetItemNameByID(itemID)
        end
        return true, C_QuestLog.GetTitleForQuestID(id), names[1] and tconcat(names, ", ") or nil
    end
    if not SelectInLog(id) then return false end
    SetAbandonQuest()
    return true, GetAbandonQuestName(), GetAbandonQuestItems()
end

-- The game's question and its Yes, in a box of EasyFind's: a question of
-- ours in the game's popups leaves them refusing the player's next click.
local function AbandonPrompt(id, name)
    local marked, title, items = MarkForAbandon(id)
    if not marked then return end
    title = title or name or ""
    local abandon = C_QuestLog.AbandonQuest or AbandonQuest
    API.ShowDialog({
        text = items and sformat(ABANDON_QUEST_CONFIRM_WITH_ITEMS, title, items) or sformat(ABANDON_QUEST_CONFIRM, title),
        acceptText = YES, cancelText = NO,
        onAccept = function()
            if not MarkForAbandon(id) then return end
            abandon()
            PlaySound(SOUNDKIT.IG_QUEST_LOG_ABANDON_QUEST)
        end,
    })
end

-- One objective's flyout: Questie's focus and map, and our GPS to it.
local function ObjectiveMenu(id, quest, objective)
    local rows = {}
    local index = objective.Index
    if Focused(id, index) then
        rows[#rows + 1] = Action(L["MENU_UNFOCUS"], Unfocus)
    elseif Q.tracker.FocusObjective then
        rows[#rows + 1] = Action(L["MENU_FOCUS_OBJECTIVE"], function()
            if Q.tracker:FocusObjective(id, index, objective, quest) and Q.quest.ToggleNotes then Q.quest:ToggleNotes(false) end
        end)
    end
    local data = quest.ObjectiveData and quest.ObjectiveData[index]
    if data then
        rows[#rows + 1] = Action(L["MENU_GPS_OBJECTIVE"], function()
            local dest = DestFor(ObjectiveSpots(data), quest.name, "DEST_OBJECTIVE_FMT", "STEP_OBJECTIVE", ICON_IN_PROGRESS)
            if dest then Navigate(dest, dest.step) else print(sformat(L["NO_PLACE"], objective.Description or quest.name)) end
        end)
    end
    if Q.tracker.ShowObjectiveOnMap then
        rows[#rows + 1] = Action(L["MENU_SHOW_ON_MAP"], function() Q.tracker:ShowObjectiveOnMap(objective) end)
    end
    rows[#rows + 1] = HideIconsRow(id, quest, objective)
    return { kind = "menu", label = objective.Description or tostring(index), rows = rows }
end

-- Questie's tracker menu for the quest, as the row's right-click flyout.
local function QuestieMenu(row)
    local id = row.questId
    if not (ready and id and Questie and Q.tracker) then return nil end
    local rows = {}
    rows[#rows + 1] = Action(L["MENU_LINK_CHAT"], function() LinkQuest(row) end)
    if Rewarding() then
        rows[#rows + 1] = Action(L["MENU_REWARDS"], function() API.ShowQuestRewards(id, row.baseName or row.name) end)
    end
    if not C_QuestLog.IsOnQuest(id) then return rows end
    local quest = Q.db.GetQuest(id)
    if not quest then return rows end
    if Focused(id) then
        rows[#rows + 1] = Action(L["MENU_UNFOCUS"], Unfocus)
    elseif Q.tracker.FocusQuest then
        rows[#rows + 1] = Action(L["MENU_FOCUS_QUEST"], function()
            if Q.tracker:FocusQuest(id, quest) and Q.quest.ToggleNotes then Q.quest:ToggleNotes(false) end
        end)
    end
    rows[#rows + 1] = MinimizeRow(id)
    rows[#rows + 1] = HideIconsRow(id, quest)
    if Q.tracker.ShowFinisherOnMap then
        rows[#rows + 1] = Action(L["MENU_SHOW_ON_MAP"], function() Q.tracker:ShowFinisherOnMap(quest) end)
    end
    if Q.tracker.ShowQuestLog then
        rows[#rows + 1] = Action(L["MENU_SHOW_QUEST_LOG"], function() Q.tracker:ShowQuestLog(quest) end)
    end
    if IsWatched(id) then
        rows[#rows + 1] = Action(L["MENU_UNTRACK"], function()
            if Q.trackerFrame.UntrackQuestId then Q.trackerFrame:UntrackQuestId(id) else SetWatched(id, false) end
        end)
    else
        rows[#rows + 1] = Action(L["MENU_TRACK"], function() SetWatched(id, true) end)
    end
    rows[#rows + 1] = Action(L["MENU_ABANDON"], function() AbandonPrompt(id, quest.name) end)
    rows[#rows + 1] = LockRow()
    local objectives = quest.Objectives
    if objectives and next(objectives) and not IsDone(id) then
        rows[#rows + 1] = { kind = "separator" }
        for _, objective in pairs(objectives) do
            if objective.Index then rows[#rows + 1] = ObjectiveMenu(id, quest, objective) end
        end
    end
    return rows
end

-- ==== rows ==================================================================

local function Available(id, level)
    local need = Q.db.QueryQuestSingle(id, "requiredLevel")
    if need and need > level then return false end
    return Q.db.IsDoable(id) == true
end

-- Whether the quest starts or plays out on the map the player is on.
local function OnMap(id, mapID)
    if MapOfArea(Q.db.QueryQuestSingle(id, "zoneOrSort")) == mapID then return true end
    local npcs, objects = Starters(id)
    for i = 1, npcs and #npcs or 0 do
        if MapOfArea(Q.db.QueryNPCSingle(npcs[i], "zoneID")) == mapID then return true end
    end
    for i = 1, objects and #objects or 0 do
        if MapOfArea(Q.db.QueryObjectSingle(objects[i], "zoneID")) == mapID then return true end
    end
    return false
end

-- Where the player stands with the quest, as its word's key: in the log,
-- turned in, or whether it can be picked up (and if not, for the level).
local function StateKey(id, onQuest, level, need)
    if onQuest then return IsDone(id) and "STATE_TURN_IN" or "STATE_IN_LOG" end
    if C_QuestLog.IsQuestFlaggedCompleted(id) then return "STATE_DONE" end
    if need and need > level then return "STATE_NEEDS_LEVEL" end
    return Q.db.IsDoable(id) == true and "STATE_AVAILABLE" or "STATE_UNAVAILABLE"
end

-- A quest's zone and giver, the subtext after its state and level.
local function Where(id, zone)
    zone = zone or ZoneName(id)
    local kind, eid = FirstGiver(id)
    local giver = kind and EntityName(kind, eid)
    if zone and giver then return zone .. ", " .. giver end
    return zone or giver
end

-- why: the quest still needed first, for one not available; kind: its
-- word ("Daily", "Raid"), after the level.
local function Compose(key, need, level, where, why, kind)
    local state = key == "STATE_NEEDS_LEVEL" and sformat(L[key], need) or L[key]
    if why then state = sformat(L["STATE_NEEDS_FIRST_FMT"], why) end
    local kindWord = kind and L["KIND_" .. kind]
    -- "Needs level 60" says it already: no "Level 60" after it.
    if level and level > 0 and not (key == "STATE_NEEDS_LEVEL" and need == level) then
        local said = kindWord and sformat(L["LEVEL_KIND_FMT"], level, kindWord) or sformat(L["LEVEL_FMT"], level)
        where = where and said .. ", " .. where or said
    elseif kindWord then
        where = where and kindWord .. ", " .. where or kindWord
    end
    return where and sformat(L["STATE_SUBTEXT_FMT"], state, where) or state
end

local KEY_ICON = { STATE_TURN_IN = ICON_TURN_IN, STATE_IN_LOG = ICON_IN_PROGRESS, STATE_DONE = ICON_DONE }

-- A row's subtext and the game's mark for its state, gray for a quest the
-- player cannot pick up yet.
local function Paint(row, key, need, level, where, why, kind)
    row.searchCommandDesc = Compose(key, need, level, where, why, kind)
    row.icon = KEY_ICON[key] or ICON_AVAILABLE
    row.iconDimmed = (key == "STATE_NEEDS_LEVEL" or key == "STATE_UNAVAILABLE") or nil
end

local function Subtext(id, onQuest, playerLevel)
    local need = Q.db.QueryQuestSingle(id, "requiredLevel")
    return Compose(StateKey(id, onQuest, playerLevel, need), need, Q.db.QueryQuestSingle(id, "questLevel"), Where(id))
end

-- ==== EasyFind links ========================================================

-- A quest row's share key: its id and, from the log, the sender's progress
-- per objective ("1234:2/5,0/1"). The receiver's row carries that progress.
local function ShareKey(row)
    local id = row.questId
    if not (ready and id) then return nil end
    local key = tostring(id)
    local live = C_QuestLog.IsOnQuest(id) and C_QuestLog.GetQuestObjectives(id)
    if live and live[1] then
        local parts = {}
        for i = 1, #live do parts[i] = (live[i].numFulfilled or 0) .. "/" .. (live[i].numRequired or 0) end
        key = key .. ":" .. tconcat(parts, ",")
    end
    return key
end

-- Quests the game names alike that one chain links: each one's part,
-- numbered on the first full pass over Questie's quests; nil until then.
local partOf

-- One name's quests: where Questie's links make each a simple chain, its
-- parts by order. Any fork leaves the name's quests unnumbered.
local function NumberChains(ids)
    local inGroup = {}
    for i = 1, #ids do inGroup[ids[i]] = true end
    local before, after, fork = {}, {}, false
    local function Link(a, b)
        if a == b or not (inGroup[a] and inGroup[b]) or after[a] == b then return end
        if after[a] or before[b] then fork = true return end
        after[a], before[b] = b, a
    end
    for i = 1, #ids do
        local id = ids[i]
        local single = Q.db.QueryQuestSingle(id, "preQuestSingle")
        for j = 1, type(single) == "table" and #single or 0 do Link(single[j], id) end
        local group = Q.db.QueryQuestSingle(id, "preQuestGroup")
        for j = 1, type(group) == "table" and #group or 0 do Link(math.abs(group[j]), id) end
        local nextId = Q.db.QueryQuestSingle(id, "nextQuestInChain")
        if nextId and nextId ~= 0 then Link(id, nextId) end
    end
    if fork then return end
    for i = 1, #ids do
        local at = ids[i]
        if after[at] and not before[at] then
            local n = 0
            while at and not partOf[at] do
                n = n + 1
                partOf[at] = n
                at = after[at]
            end
        end
    end
end

local function Labeled(id, name)
    local part = partOf and partOf[id]
    return part and sformat(L["PART_FMT"], name, part) or name
end

local function ResolveShareKey(tail)
    if not ready then return nil end
    local id, progress = tail:match("^(%d+):?(.*)$")
    id = tonumber(id)
    local name = id and QuestName(id)
    if not name then return nil end
    local needed = Q.db.QueryQuestSingle(id, "requiredLevel")
    local key = StateKey(id, C_QuestLog.IsOnQuest(id), UnitLevel("player"), needed)
    local row = { name = Labeled(id, name), questId = id }
    Paint(row, key, needed, Q.db.QueryQuestSingle(id, "questLevel"), Where(id))
    if progress ~= "" then
        row.shared = {}
        for done, need in progress:gmatch("(%d+)/(%d+)") do
            row.shared[#row.shared + 1] = { tonumber(done), tonumber(need) }
        end
    end
    return row
end

-- Which quests the search lists, by their state.
local SHOW_DEFAULT = "notDone"
local function Shows(show, key)
    if show == "all" then return true end
    if show == "inLog" then return key == "STATE_IN_LOG" or key == "STATE_TURN_IN" end
    if show == "done" then return key == "STATE_DONE" end
    if key == "STATE_DONE" then return false end
    if show == "available" then return key == "STATE_AVAILABLE" end
    return true
end

-- Each quest's row, read from Questie once; a quest update re-reads only
-- states (a full rebuild per update stuttered ~100 ms over 5,000 quests).
local S = {
    rows = {}, need = {}, level = {}, where = {}, key = {}, order = nil,
    -- Questie's links: a quest's row, the quests it needs first (a number,
    -- or a list for several) and the quests that need it (the same).
    slot = {}, pre = {}, leads = {},
    -- Its kind ("DAILY", "RAID"), the name of the quest it still needs.
    kind = {}, why = {},
    queue = nil, at = 1, named = nil,
    passAt = 1, fresh = false, changed = false, force = false, scheduled = false,
    here = nil, near = {},
}
local SLICE_MS, CHECK_EVERY = 4, 50

-- Whether Questie lists the quest for this character, as its own journal
-- does: off its hidden list (Season of Discovery's on any other client,
-- removed ones) unless kept off its map only or an event's; and of the
-- character's race and class (two Mad Kings at "gnomer quest", 2026-11-24).
local function Listed(id)
    local corrections = Q.corrections
    local hidden = type(corrections) == "table" and type(corrections.hiddenQuests) == "table" and corrections.hiddenQuests[id]
    if hidden and hidden ~= Q.hideOnMap then
        local event = Q.event
        if not (type(event) == "table" and type(event.IsEventQuest) == "function" and event.IsEventQuest(id)) then return false end
    end
    local player = Q.player
    if type(player) == "table" then
        if type(player.HasRequiredRace) == "function" and not player.HasRequiredRace(Q.db.QueryQuestSingle(id, "requiredRaces")) then return false end
        if type(player.HasRequiredClass) == "function" and not player.HasRequiredClass(Q.db.QueryQuestSingle(id, "requiredClasses")) then return false end
    end
    return true
end

-- A number, or a list once there are several.
local function Push(map, key, id)
    local had = map[key]
    if had == nil then map[key] = id
    elseif type(had) == "number" then if had ~= id then map[key] = { had, id } end
    else had[#had + 1] = id end
end

local function Each(v, fn)
    if type(v) == "number" then return fn(v) end
    for i = 1, v and #v or 0 do fn(v[i]) end
end

-- One quest leads to another: every link kept, so a quest that needs two
-- others first shows both, and one that leads two ways shows each way.
local function Linked(a, b)
    if a == b then return end
    Push(S.pre, b, a)
    Push(S.leads, a, b)
end

-- The quest's chain: every listed quest it needs first, each after the ones
-- it needs; then the quest; then every quest it leads to, each after the
-- one before it. Second, how many come before the quest.
Chain = function(id)
    local slot, rows = S.slot, S.rows
    if not slot[id] then return nil end
    local out, seen = {}, { [id] = true }
    local function Before(q)
        Each(S.pre[q], function(p)
            if slot[p] and not seen[p] then
                seen[p] = true
                Before(p)
                out[#out + 1] = rows[slot[p]]
            end
        end)
    end
    Before(id)
    local before = #out
    out[#out + 1] = rows[slot[id]]
    local function After(q)
        Each(S.leads[q], function(n)
            if slot[n] and not seen[n] then
                seen[n] = true
                out[#out + 1] = rows[slot[n]]
                After(n)
            end
        end)
    end
    After(id)
    if #out < 2 then return nil end
    return out, before
end

-- A needed quest by its row's name; one named as the asking quest, with no
-- part number, says its level.
local function NeededName(p, id)
    local name = Labeled(p, QuestName(p))
    if name ~= QuestName(id) then return name end
    local level = Q.db.QueryQuestSingle(p, "questLevel")
    return level and level > 0 and sformat(L["SAME_NAME_LEVEL_FMT"], name, level) or name
end

-- The first listed quest the quest still needs, by its row's name: one of its
-- either-or quests when none is done, else one of those it needs all of.
local function MissingFirst(id)
    local done = C_QuestLog.IsQuestFlaggedCompleted
    local single = Q.db.QueryQuestSingle(id, "preQuestSingle")
    if type(single) == "table" and #single > 0 then
        local first
        for j = 1, #single do
            if done(single[j]) then first = false break end
            if first == nil and S.slot[single[j]] then first = single[j] end
        end
        if first then return NeededName(first, id) end
    end
    local group = Q.db.QueryQuestSingle(id, "preQuestGroup")
    for j = 1, type(group) == "table" and #group or 0 do
        local p = math.abs(group[j])
        if not done(p) and S.slot[p] then return NeededName(p, id) end
    end
    return nil
end

-- Its kind as Questie files it, the first that fits; and the search words
-- of every kind it is.
local KINDS = { { "RAID", "IsRaidQuest" }, { "DUNGEON", "IsDungeonQuest" }, { "PVP", "IsPvPQuest" },
                { "ELITE", "IsGroupQuest" }, { "DAILY", "IsDailyQuest" }, { "WEEKLY", "IsWeeklyQuest" },
                { "REPEATABLE", "IsRepeatable" } }
local function Kind(id, keywords)
    local first
    for i = 1, #KINDS do
        local fn = Q.db[KINDS[i][2]]
        if type(fn) == "function" and fn(id) then
            first = first or KINDS[i][1]
            for word in L["KIND_WORDS_" .. KINDS[i][1]]:gmatch("%S+") do keywords[#keywords + 1] = word end
        end
    end
    return first
end

local function ReadQuest(id)
    if not Listed(id) then return end
    local name = QuestName(id)
    if not name then return end
    local had = S.named[name]
    if had == nil then S.named[name] = id
    elseif type(had) == "number" then S.named[name] = { had, id }
    else had[#had + 1] = id end
    local n = #S.rows + 1
    -- The zone's name is a search word too ("ruins of lord quests"); a
    -- dungeon's quests, with no map of their own, stand on their giver's.
    -- So is the area's own name where Questie files a quest under a part
    -- of a zone or a dungeon that has one (Razorfen Kraul in The Barrens,
    -- the City of Dalaran): its map's name alone left "rfk quests" and
    -- "dalaran quests" with none of them.
    local zone = ZoneName(id)
    local area = Q.db.QueryQuestSingle(id, "zoneOrSort")
    local own = type(area) == "number" and area > 0 and C_Map.GetAreaInfo(area) or nil
    local keywords = zone and { zone } or nil
    if own and own ~= zone then
        keywords = keywords or {}
        keywords[#keywords + 1] = own
    end
    -- The wings it is done in, as players say them ("smgy quests").
    local wings = ns.QUEST_WINGS and ns.QUEST_WINGS[id]
    if wings then
        keywords = keywords or {}
        for word in wings:gmatch("%S+") do keywords[#keywords + 1] = word end
    end
    keywords = keywords or {}
    local kind = Kind(id, keywords)
    if #keywords == 0 then keywords = nil end
    S.rows[n] = { name = name, baseName = name, slot = n, questId = id, keywords = keywords, zone = zone,
                  mapID = MapOfArea(area) or EntityMap(FirstGiver(id)) }
    S.slot[id] = n
    local single = Q.db.QueryQuestSingle(id, "preQuestSingle")
    for j = 1, type(single) == "table" and #single or 0 do Linked(single[j], id) end
    local group = Q.db.QueryQuestSingle(id, "preQuestGroup")
    for j = 1, type(group) == "table" and #group or 0 do Linked(math.abs(group[j]), id) end
    local nextId = Q.db.QueryQuestSingle(id, "nextQuestInChain")
    if nextId and nextId ~= 0 then Linked(id, nextId) end
    S.kind[n] = kind or false
    S.need[n] = Q.db.QueryQuestSingle(id, "requiredLevel") or false
    S.level[n] = Q.db.QueryQuestSingle(id, "questLevel") or false
    -- EasyFind's level range ("@quest 30-35") reads it off the row.
    S.rows[n].level = S.level[n] or nil
    S.where[n] = Where(id, zone) or false
end

-- Reads Questie's quests for up to budget ms; true once all are read,
-- their parts numbered and their names in order.
local function Warm(budget)
    if S.order then return true end
    if not S.queue then
        S.queue, S.named, S.at = {}, {}, 1
        for id in pairs(Q.db.QuestPointers) do S.queue[#S.queue + 1] = id end
    end
    local stop, queue = debugprofilestop() + budget, S.queue
    while S.at <= #queue do
        ReadQuest(queue[S.at])
        S.at = S.at + 1
        if S.at % CHECK_EVERY == 0 and debugprofilestop() > stop then return false end
    end
    partOf = {}
    for _, ids in pairs(S.named) do
        if type(ids) == "table" then NumberChains(ids) end
    end
    local rows, order = S.rows, {}
    for i = 1, #rows do
        rows[i].name = Labeled(rows[i].questId, rows[i].name)
        order[i] = i
    end
    table.sort(order, function(a, b) return rows[a].name < rows[b].name end)
    S.order, S.queue, S.named = order, nil, nil
    return true
end

-- Re-reads each quest's state for up to budget ms, repainting a row only
-- when its state moved; true once all are read.
local function Pass(budget)
    if S.fresh then return true end
    local stop, level = debugprofilestop() + budget, UnitLevel("player")
    local rows, keys, need = S.rows, S.key, S.need
    local i = S.passAt
    while i <= #rows do
        local row = rows[i]
        local onQuest = C_QuestLog.IsOnQuest(row.questId)
        local key = StateKey(row.questId, onQuest, level, need[i])
        local why = key == "STATE_UNAVAILABLE" and MissingFirst(row.questId) or false
        if key ~= keys[i] or why ~= S.why[i] then
            keys[i], S.why[i] = key, why
            Paint(row, key, need[i], S.level[i], S.where[i], why or nil, S.kind[i] or nil)
            row.inLog = onQuest or nil
            S.changed = true
        end
        i = i + 1
        if i % CHECK_EVERY == 0 and debugprofilestop() > stop then
            S.passAt = i
            return false
        end
    end
    S.passAt, S.fresh = 1, true
    return true
end

-- EasyFind 5.4.0 on: the frame goes between pieces while it builds rows.
local Checkpoint = API.SliceCheckpoint or function() end

-- ==== one row a name =========================================================

-- A name's quests in order: a chain's by part, the rest by level.
local function MemberLess(a, b)
    local pa, pb = partOf and partOf[a.questId], partOf and partOf[b.questId]
    if pa and pb and pa ~= pb then return pa < pb end
    local la, lb = S.level[a.slot] or 0, S.level[b.slot] or 0
    if la ~= lb then return la < lb end
    return a.questId < b.questId
end

-- The one that counts now: in the log, else one to pick up, else one not
-- yet done, else the first.
local function Current(members)
    for i = 1, #members do
        if members[i].inLog then return i end
    end
    for i = 1, #members do
        if S.key[members[i].slot] == "STATE_AVAILABLE" then return i end
    end
    for i = 1, #members do
        if S.key[members[i].slot] ~= "STATE_DONE" then return i end
    end
    return 1
end

-- The row for a name's quests: the current one's, under the bare name,
-- its subtext saying which of how many; a click lists them all (Select).
local function GroupRow(name, members)
    table.sort(members, MemberLess)
    local at = Current(members)
    local cur = members[at]
    local chain = partOf ~= nil and partOf[cur.questId] ~= nil
    local words, seen = {}, {}
    for i = 1, #members do
        local kw = members[i].keywords
        for k = 1, kw and #kw or 0 do
            if not seen[kw[k]] then seen[kw[k]], words[#words + 1] = true, kw[k] end
        end
    end
    local sub = cur.searchCommandDesc or ""
    return { name = name, baseName = name, questId = cur.questId, slot = cur.slot, mapID = cur.mapID, level = cur.level,
             keywords = #words > 0 and words or nil, icon = cur.icon, iconDimmed = cur.iconDimmed,
             inLog = cur.inLog, questGroup = members, questChain = chain or nil,
             searchCommandDesc = chain and sformat(L["GROUP_PART_FMT"], at, #members, sub)
                 or sformat(L["GROUP_COUNT_FMT"], #members, sub) }
end

-- Quests of one name in the list are one row (a chain's parts, an errand
-- from several givers; clutter at "gnomer quest", 2026-11-24).
local function Grouped(list)
    local count = {}
    for k = 1, #list do
        local b = list[k].baseName
        count[b] = (count[b] or 0) + 1
    end
    local out, members = {}, {}
    for k = 1, #list do
        local row = list[k]
        local b = row.baseName
        if count[b] < 2 then
            out[#out + 1] = row
        else
            local m = members[b]
            if not m then
                m = {}
                members[b] = m
                out[#out + 1] = b
            end
            m[#m + 1] = row
        end
    end
    for k = 1, #out do
        if type(out[k]) == "string" then out[k] = GroupRow(out[k], members[out[k]]) end
    end
    return out
end

-- Whether the list keeps a quest (Show, Near me).
local function Kept(i, show)
    if not Shows(show, S.key[i]) then return false end
    if not S.here then return true end
    if S.near[i] == nil then S.near[i] = OnMap(S.rows[i].questId, S.here) end
    return S.near[i]
end

-- ==== a zone's quests by chain ===============================================

-- A zone's quests in order: lowest level first.
local function LevelLess(a, b)
    local la, lb = S.level[a.slot] or 0, S.level[b.slot] or 0
    if la ~= lb then return la < lb end
    return a.questId < b.questId
end

-- The zone's quests one quest leads to or needs, through any listed quest
-- between them, each after the ones it needs; marks them placed.
local function ZoneChain(id, inZone, placed)
    local seen, stack, found = { [id] = true }, { id }, {}
    local function Visit(q)
        if S.slot[q] and not seen[q] then
            seen[q] = true
            stack[#stack + 1] = q
        end
    end
    while #stack > 0 do
        local q = table.remove(stack)
        if inZone[q] then found[#found + 1] = inZone[q] end
        Each(S.pre[q], Visit)
        Each(S.leads[q], Visit)
    end
    table.sort(found, LevelLess)
    local out, done = {}, {}
    local function Emit(row)
        local q = row.questId
        if done[q] then return end
        done[q], placed[q] = true, true
        Each(S.pre[q], function(p)
            if inZone[p] and seen[p] then Emit(inZone[p]) end
        end)
        out[#out + 1] = row
    end
    for i = 1, #found do Emit(found[i]) end
    return out
end

local function InLog(members)
    for i = 1, #members do
        if members[i].inLog then return true end
    end
    return false
end

local function AllDone(members)
    for i = 1, #members do
        if S.key[members[i].slot] ~= "STATE_DONE" then return false end
    end
    return true
end

-- The log's chains first, then by their first quest.
local function ChainLess(a, b)
    local la, lb = InLog(a), InLog(b)
    if la ~= lb then return la end
    return LevelLess(a[1], b[1])
end

-- The zone's shown quests as a page: each chain under a heading (folded
-- once all done), then the quests of no chain.
local function ZonePage(zone)
    local show = DB().show or SHOW_DEFAULT
    local inZone, list = {}, {}
    for i = 1, #S.rows do
        local row = S.rows[i]
        if row.zone == zone and Kept(i, show) then
            inZone[row.questId] = row
            list[#list + 1] = row
        end
    end
    table.sort(list, LevelLess)
    local chains, singles, placed = {}, {}, {}
    for i = 1, #list do
        local row = list[i]
        if not placed[row.questId] then
            local members = ZoneChain(row.questId, inZone, placed)
            if #members >= 2 then chains[#chains + 1] = members else singles[#singles + 1] = row end
        end
    end
    -- Headings came with EasyFind 5.12 (API MINOR 18): the same order with none before it.
    local headed = (API.MINOR or 0) >= 18
    table.sort(chains, ChainLess)
    -- No count: EasyFind adds one to a folded heading.
    local page = {}
    for c = 1, #chains do
        local members = chains[c]
        if headed then
            page[#page + 1] = { heading = sformat(L["CHAIN_FMT"], members[1].baseName or members[1].name),
                                folded = AllDone(members) or nil }
        end
        for i = 1, #members do page[#page + 1] = members[i] end
    end
    if headed and #singles > 0 and #chains > 0 then page[#page + 1] = { heading = L["ZONE_SINGLES"] } end
    for i = 1, #singles do page[#page + 1] = singles[i] end
    return page
end

ShowZone = function(zone)
    API.ShowRows(KEY, sformat(L["ZONE_ROW_FMT"], zone), ZonePage(zone))
end

-- A zone's own row ("Elwynn Forest quests"), kept from one build to the next.
local function ZoneRow(zone, count)
    S.zoneRows = S.zoneRows or {}
    local row = S.zoneRows[zone]
    if not row then
        -- A zone's list is no place: the map search leaves it out.
        row = { name = sformat(L["ZONE_ROW_FMT"], zone), zoneQuests = zone, icon = ICON_AVAILABLE, noPin = true,
                noPlace = true }
        S.zoneRows[zone] = row
    end
    row.searchCommandDesc = sformat(L["ZONE_SUB_FMT"], count)
    return row
end

local function Rows()
    if not ready then return {} end
    while not Warm(SLICE_MS) do Checkpoint() end
    while not Pass(SLICE_MS) do Checkpoint() end
    S.changed, S.force = false, false
    local db = DB()
    local show = db.show or SHOW_DEFAULT
    local here = db.nearMe and C_Map.GetBestMapForUnit("player") or nil
    if here ~= S.here then S.here, S.near = here, {} end
    -- The log's quests lead, by name: what an empty @quest lists.
    local out, rest, zones = {}, {}, {}
    for k = 1, #S.order do
        if k % 256 == 0 then Checkpoint() end
        local i = S.order[k]
        local row = S.rows[i]
        if Kept(i, show) then
            if row.inLog then out[#out + 1] = row else rest[#rest + 1] = row end
            if row.zone then zones[row.zone] = (zones[row.zone] or 0) + 1 end
        end
    end
    for k = 1, #rest do out[#out + 1] = rest[k] end
    local list = Grouped(out)
    -- Each zone with a few quests: a row that opens them by chain (EasyFind 5.8, API MINOR 14).
    if API.ShowRows then
        local names = {}
        for zone, count in pairs(zones) do
            if count >= 2 then names[#names + 1] = zone end
        end
        table.sort(names)
        for k = 1, #names do list[#list + 1] = ZoneRow(names[k], zones[names[k]]) end
    end
    return list
end

local function State(id)
    if C_QuestLog.IsOnQuest(id) then
        if IsDone(id) then return L["STATE_TURN_IN"], 0, 1, 0 end
        return L["STATE_IN_LOG"], 1, 0.82, 0
    end
    if C_QuestLog.IsQuestFlaggedCompleted(id) then return L["STATE_DONE"], 0.6, 0.6, 0.6 end
    if Available(id, UnitLevel("player")) then return L["STATE_AVAILABLE"], 0, 1, 0 end
    return nil
end

-- Why the quest is not available, in Questie's own brief words, read only
-- for the row under the cursor (too slow for every quest).
local function Unavailable(id)
    local verbose = Q.db.IsDoableVerbose
    if type(verbose) == "function" then
        local text = verbose(id, true, true)
        local reason = type(text) == "string" and text:match("^[^:\239]+[:\239][\128-\191]*%s*(.+)$")
        if reason and reason ~= "" then return sformat(L["UNAVAILABLE_FMT"], reason) end
    end
    return L["STATE_UNAVAILABLE"]
end

local function Tooltip(row, tt)
    local id = row.questId
    if not (ready and id) then return false end
    local level = Q.db.QueryQuestSingle(id, "questLevel") or 0
    local color = GetQuestDifficultyColor and GetQuestDifficultyColor(level)
    tt:SetText(row.name, color and color.r or 1, color and color.g or 1, color and color.b or 1)
    local need = Q.db.QueryQuestSingle(id, "requiredLevel")
    if level > 0 then
        if need and need ~= level then
            tt:AddLine(sformat(L["LEVEL_REQ_FMT"], level, need), 1, 1, 1)
        else
            tt:AddLine(sformat(L["LEVEL_FMT"], level), 1, 1, 1)
        end
    end
    local zone = ZoneName(id)
    if zone then tt:AddLine(zone, 1, 1, 1) end
    local kind, eid = FirstGiver(id)
    local giver = kind and EntityName(kind, eid)
    if giver then
        local at = EntityZone(kind, eid)
        tt:AddLine(kind == "item" and sformat(L["STARTS_FROM_ITEM"], giver)
            or at and sformat(L["STARTS_AT_IN_FMT"], giver, at) or sformat(L["STARTS_AT"], giver), 1, 1, 1)
    end
    local npcs, objects = Finishers(id)
    local enderKind, enderId = npcs and npcs[1] and "npc" or objects and objects[1] and "object", npcs and npcs[1] or objects and objects[1]
    local ender = enderKind and EntityName(enderKind, enderId)
    if ender and ender ~= giver then
        local at = EntityZone(enderKind, enderId)
        tt:AddLine(at and sformat(L["ENDS_AT_IN_FMT"], ender, at) or sformat(L["ENDS_AT"], ender), 1, 1, 1)
    end
    local state, r, g, b = State(id)
    if state then tt:AddLine(state, r, g, b)
    else tt:AddLine(Unavailable(id), 1, 0.25, 0.25, true) end
    -- A link's row: the sender's progress, against Questie's objectives.
    if row.shared then
        local quest = Q.db.GetQuest(id)
        local data = quest and quest.ObjectiveData or {}
        tt:AddLine(" ")
        tt:AddLine(L["SHARED_PROGRESS"])
        for i = 1, #row.shared do
            local got, goal = row.shared[i][1], row.shared[i][2]
            local text = data[i] and data[i].Text or ""
            local full = goal > 0 and got >= goal
            tt:AddLine(sformat("%d/%d %s", got, goal, text), full and 0.5 or 1, full and 0.5 or 1, full and 0.5 or 1, true)
        end
    end
    local live = C_QuestLog.IsOnQuest(id) and C_QuestLog.GetQuestObjectives(id)
    local text = Q.db.QueryQuestSingle(id, "objectivesText")
    if (live and live[1]) or (type(text) == "table" and text[1]) then
        tt:AddLine(" ")
        tt:AddLine(L["OBJECTIVES"])
        if live and live[1] then
            for i = 1, #live do
                local o = live[i]
                if o.text and o.text ~= "" then
                    if o.finished then tt:AddLine(o.text, 0.5, 0.5, 0.5, true) else tt:AddLine(o.text, 1, 1, 1, true) end
                end
            end
        else
            for i = 1, #text do tt:AddLine(text[i], 0.8, 0.8, 0.8, true) end
        end
    end
    return true
end

-- ==== registration ==========================================================

-- A slice a frame; EasyFind refreshes only when a row moved or the list's
-- rule did (most objective ticks move none).
local function Run()
    if not (Warm(SLICE_MS) and Pass(SLICE_MS)) then
        C_Timer.After(0, Run)
        return
    end
    S.scheduled = false
    if S.changed or S.force then API.RefreshSearchProvider(KEY) end
end

local function Schedule()
    if S.scheduled or not ready then return end
    S.scheduled = true
    C_Timer.After(0.5, Run)
end

-- Questie's quests or the player's level moved: every state is read again.
local function Restate()
    S.fresh, S.passAt = false, 1
    Schedule()
end

-- What the list shows moved (Show, Near me, the zone), the states did not.
local function Relist()
    S.force = true
    Schedule()
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LEVEL_UP" then Restate() else Relist() end
end)

local function WatchZone()
    if DB().nearMe then events:RegisterEvent("ZONE_CHANGED_NEW_AREA") else events:UnregisterEvent("ZONE_CHANGED_NEW_AREA") end
end

-- One state to show (a quest is in only one), and the zone on its own.
local SHOW_CHOICES = {
    { label = L["SHOW_NOT_DONE"], value = "notDone", tooltip = L["SHOW_NOT_DONE_TIP"] },
    { label = L["OPT_AVAILABLE"], value = "available", tooltip = L["OPT_AVAILABLE_TIP"] },
    { label = L["OPT_IN_LOG"], value = "inLog", tooltip = L["OPT_IN_LOG_TIP"] },
    { label = L["SHOW_DONE"], value = "done", tooltip = L["SHOW_DONE_TIP"] },
    { label = L["SHOW_ALL"], value = "all", tooltip = L["SHOW_ALL_TIP"] },
}
local function GetShow() return DB().show or SHOW_DEFAULT end
local function SetShow(value)
    DB().show = value ~= SHOW_DEFAULT and value or nil
    Relist()
end
local function GetNearMe() return DB().nearMe == true end
local function SetNearMe(on)
    DB().nearMe = on or nil
    WatchZone()
    Relist()
end

local function FilterOptions()
    return {
        { header = L["OPT_SHOW"] },
        { choice = SHOW_CHOICES, get = GetShow, set = SetShow },
        { separator = true },
        { label = L["OPT_NEAR_ME"], tooltip = L["OPT_NEAR_ME_TIP"], get = GetNearMe, set = SetNearMe },
    }
end

API.RegisterExtension({
    id = KEY,
    name = L["EXT_NAME"],
    description = L["EXT_DESC"],
    icon = ICON,
    keywords = { "quest", "quests" },
    scope = KEY,
    settings = function(page, kit)
        local below = kit.Title(page, L["EXT_NAME"], L["SETTINGS_HINT"])
        local show = kit.Choice(page, L["OPT_SHOW"], SHOW_CHOICES, GetShow, SetShow, L["OPT_SHOW_TIP"], SHOW_DEFAULT)
        show:SetPoint("TOPLEFT", below, "BOTTOMLEFT", -8, -8)   -- its label under the title's first letter
        local near = kit.Checkbox(page, L["OPT_NEAR_ME"], GetNearMe, SetNearMe, L["OPT_NEAR_ME_TIP"])
        near:SetPoint("TOPLEFT", show, "BOTTOMLEFT", 0, -4)
    end,
    resetSettings = function()
        SetShow(SHOW_DEFAULT)
        SetNearMe(false)
    end,
})

API.RegisterSearchProvider({
    key = KEY,
    label = L["PROVIDER_LABEL"],
    extension = KEY,
    catalog = true,
    words = { "quest", "quests" },
    -- A quest's name alone finds it: loaded once a search finds little,
    -- then searched every time after.
    lowResults = true,
    aliases = { "quest", "quests", "questie" },
    -- The game's small "!" and "?" are lost in the map's art on its pin.
    iconWell = true,
    options = FilterOptions(),
    rows = Rows,
    select = Select,
    tooltip = Tooltip,
    hint = Hint,
    -- With nothing typed, the scope lists the quests in the log.
    browse = function(row) return row.inLog == true end,
    -- An EasyFind link names the quest and carries the sender's progress.
    link = { key = ShareKey, resolve = ResolveShareKey },
    -- The map tab and the GPS box route to where a click would go.
    place = Place,
    -- Right-click: Questie's tracker actions, a flyout per objective.
    menu = QuestieMenu,
})

-- A dungeon's quests on its page (EasyFind's RegisterInstancePage, API
-- MINOR 16): the quests Questie files under it, lowest level first, the
-- search's own rows; they stand in for EasyFind's guesses.
local pageRows = {}
local function PageLess(a, b)
    local la, lb = S.level[a] or 0, S.level[b] or 0
    if la ~= lb then return la < lb end
    return S.rows[a].name < S.rows[b].name
end

local function DungeonQuests(name)
    if not ready or type(name) ~= "string" then return nil end
    while not Warm(SLICE_MS) do Checkpoint() end
    while not Pass(SLICE_MS) do Checkpoint() end
    local want = name:lower()
    wipe(pageRows)
    for i = 1, #S.rows do
        local words = S.rows[i].keywords
        for k = 1, words and #words or 0 do
            if type(words[k]) == "string" and words[k]:lower() == want then
                pageRows[#pageRows + 1] = i
                break
            end
        end
    end
    if #pageRows == 0 then return nil end
    table.sort(pageRows, PageLess)
    local out = {}
    for k = 1, #pageRows do
        local row = S.rows[pageRows[k]]
        row.category = row.category or KEY
        out[k] = row
    end
    return { sections = { { key = "quests", rows = out } } }
end

if API.RegisterInstancePage then API.RegisterInstancePage(KEY, DungeonQuests) end

-- Questie's tracker stands in for the game's quest watch: it hides and shows
-- with EasyFind's Toggle Objective Tracker (API MINOR 9), and comes back
-- through Questie's own show, so its rules (instances, nothing tracked) hold.
local function RegisterTracker()
    local base = _G.Questie_BaseFrame
    if not (base and API.RegisterTrackerPiece) then return end
    local tracker = QuestieLoader:ImportModule("QuestieTracker")
    local show = tracker and type(tracker.Show) == "function" and function() tracker:Show() end or nil
    API.RegisterTrackerPiece(base, show)
end

local function OnReady()
    RegisterTracker()
    ns.settled = true
    if not Bind() then
        print("|cff66ccff" .. L["EXT_NAME"] .. ":|r " .. L["NOT_READY"])
        FollowAgain()
        return
    end
    ready = true
    for _, name in ipairs({ "FocusQuest", "FocusObjective", "UnFocus" }) do
        if type(Q.tracker) == "table" and type(Q.tracker[name]) == "function" then
            hooksecurefunc(Q.tracker, name, FollowAgain)
        end
    end
    FollowAgain()
    RestoreLead()
    Questie.API.RegisterForQuestUpdates(Restate)
    events:RegisterEvent("PLAYER_LEVEL_UP")
    WatchZone()
    if ns.InstallTrackerMenu then ns.InstallTrackerMenu() end
    if ns.HintMapIcons then ns.HintMapIcons() end
    Relist()
end

if Questie and Questie.API and Questie.API.RegisterOnReady then
    Questie.API.RegisterOnReady(OnReady)
else
    ns.settled = true
end

-- ==== a quest list saved as a checklist ======================================

local TIP_NAMES = 10   -- names the button's hover shows

local function QuestLeft(row)
    return row.questId ~= nil and not C_QuestLog.IsQuestFlaggedCompleted(row.questId)
end

local function LeftCount(rows)
    local n = 0
    for i = 1, #rows do
        if QuestLeft(rows[i]) then n = n + 1 end
    end
    return n
end

-- The quests left as lines Notes ticks by quest, and their one zone if any.
local function ChecklistEntries(rows)
    local out, zone = {}, nil
    for i = 1, #rows do
        local row = rows[i]
        if QuestLeft(row) then
            out[#out + 1] = { ref = "quest:" .. row.questId, line = { link = "quest", quest = row.questId,
                text = row.baseName or row.name, level = type(row.level) == "number" and row.level > 0 and row.level or nil } }
            if #out == 1 then zone = row.zone elseif zone ~= row.zone then zone = false end
        end
    end
    return out, zone or nil
end

-- Lacked, but EasyFind recommends it: its button opens that page (MINOR 27).
local function Offered(addon) return API.ExtensionOffered and API.ExtensionOffered(addon) end

local function NotesOn()
    local State = C_AddOns and C_AddOns.GetAddOnEnableState
    if not State then return false end
    local ok, state = pcall(State, "EasyFind_Notes", UnitGUID("player"))
    return ok and (tonumber(state) or 0) > 0
end

-- One note a zone, one for any other list.
local function SaveChecklist(rows)
    local entries, zone = ChecklistEntries(rows)
    if #entries == 0 then return end
    local noteID = API.LinkedChecklist(KEY, zone and ("zone:" .. zone) or "list",
        zone and sformat(L["ZONE_ROW_FMT"], zone) or L["NOTE_TITLE"], true)
    if not noteID then return print("|cff66ccff" .. L["EXT_NAME"] .. ":|r " .. L["NEED_NOTES"]) end
    -- A Notes that ticks only items takes the names, to tick by hand.
    if not (API.HasAction and API.HasAction("notes", "checklistKinds")) then
        for i = 1, #entries do entries[i].line = { text = entries[i].line.text } end
    end
    API.SyncChecklist(noteID, entries)
    API.OpenNote(noteID)
end

local function ChecklistLabel(rows, scoped)
    -- A plain search is no list to save.
    if not scoped then return nil end
    local n = LeftCount(rows)
    if n < 2 then return nil end
    return sformat(L["LIST_CHECKLIST_FMT"], n), n
end

local function ChecklistTip(rows, scoped)
    if not scoped or LeftCount(rows) < 2 then return nil end
    local taken = {}
    for i = 1, #rows do
        local row = rows[i]
        if QuestLeft(row) then
            taken[#taken + 1] = #taken < TIP_NAMES and { name = row.baseName or row.name } or row
        end
    end
    return { text = (NotesOn() or Offered("EasyFind_Notes")) and L["LIST_CHECKLIST_TIP"] or L["NEED_NOTES"], rows = taken }
end
ns.Checklist = { Entries = ChecklistEntries, Label = ChecklistLabel, Tip = ChecklistTip, Save = SaveChecklist }

if (API.MINOR or 0) >= 22 and API.RegisterListAction and API.LinkChecklists then
    API.LinkChecklists(KEY, { category = { key = "Questie", label = L["EXT_NAME"] } })
    API.RegisterListAction({ key = KEY, extension = KEY, kind = "checklist", label = ChecklistLabel, onClick = SaveChecklist, tooltip = ChecklistTip })
end

-- ==== every turn-in on one route =============================================

local MAX_STOPS = 12

local function CanTour()
    return API.HasAction and API.HasAction("gps", "navigateTrip") or Offered("EasyFind_GPS")
end

local function ReadyRow(row)
    return row.questId ~= nil and C_QuestLog.IsOnQuest(row.questId) and IsDone(row.questId)
end

-- Who takes each finished quest, once a spot: named for the taker, its
-- step naming the quests.
local function TurnInStops(rows)
    local stops, at = {}, {}
    for i = 1, #rows do
        local row = rows[i]
        if ReadyRow(row) then
            local npcs, objects = Finishers(row.questId)
            local spot = Nearest(ListSpots("object", objects, ListSpots("npc", npcs, {})))
            local key = spot and spot.mapID .. ":" .. spot.x .. ":" .. spot.y
            local name = row.baseName or row.name
            if key and at[key] then
                at[key].quests[#at[key].quests + 1] = name
            elseif key then
                spot.quests, spot.icon, spot.category = { name }, ICON_TURN_IN, KEY
                at[key] = spot
                stops[#stops + 1] = spot
            end
        end
    end
    for i = 1, #stops do
        stops[i].step = sformat(L["STEP_TURN_IN_FMT"], tconcat(stops[i].quests, ", "))
        stops[i].quests = nil
    end
    return stops
end

-- From where the player stands, always the nearest stop left; another
-- continent's come last.
local function WalkOrder(stops)
    local ci, x, y = PlayerWorld()
    local out = {}
    while #stops > 0 and #out < MAX_STOPS do
        local best, bestD, bci, bx, by = 1, mhuge, ci, x, y
        for i = 1, #stops do
            local sci, wp = C_Map.GetWorldPosFromMapPos(stops[i].mapID, CreateVector2D(stops[i].x, stops[i].y))
            if wp and (sci == ci or not ci) then
                local wx, wy = wp:GetXY()
                local d = x and (wx - x) ^ 2 + (wy - y) ^ 2 or 0
                if d < bestD then best, bestD, bci, bx, by = i, d, sci, wx, wy end
            end
        end
        -- Nothing left on this continent: the next one starts it.
        if bestD == mhuge then
            local sci, wp = C_Map.GetWorldPosFromMapPos(stops[1].mapID, CreateVector2D(stops[1].x, stops[1].y))
            bci, bx, by = sci, nil, nil
            if wp then bx, by = wp:GetXY() end
        end
        ci, x, y = bci, bx, by
        out[#out + 1] = table.remove(stops, best)
    end
    return out
end

local function ReadyCount(rows)
    local n = 0
    for i = 1, #rows do
        if ReadyRow(rows[i]) then n = n + 1 end
    end
    return n
end

local function TourLabel(rows, scoped)
    if not (scoped and ready and CanTour()) then return nil end
    local n = ReadyCount(rows)
    if n < 2 then return nil end
    return sformat(L["LIST_TURN_IN_FMT"], n), n
end

local function TourTip(rows)
    local taken = {}
    for i = 1, #rows do
        if ReadyRow(rows[i]) then taken[#taken + 1] = { name = rows[i].baseName or rows[i].name } end
    end
    return { text = L["LIST_TURN_IN_TIP"], rows = taken }
end

local function Tour(rows)
    local stops = WalkOrder(TurnInStops(rows))
    if #stops > 0 then API.CallAction("gps", "navigateTrip", stops, { popout = true }) end
end
ns.Tour = { Label = TourLabel, Go = Tour, Tip = TourTip }

if (API.MINOR or 0) >= 22 and API.RegisterListAction then
    API.RegisterListAction({ key = KEY .. "TurnIn", extension = KEY, kind = "route", label = TourLabel, onClick = Tour, tooltip = TourTip })
end

-- For the smoke test: the subtext against a stand-in quest database.
ns.Q, ns.Subtext = Q, Subtext
