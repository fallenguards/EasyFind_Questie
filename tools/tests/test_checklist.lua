-- The Save as checklist button over a list of quests: which lists get it, what it saves and where.
-- Usage: lua test_checklist.lua <addon dir> <toc> <addon name>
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
local from = assert(src:find("-- ==== a quest list saved as a checklist", 1, true))
local to = assert(src:find("-- ==== every turn-in on one route", from, true))
local L = {}
for key, text in Read("Locales/enUS.lua"):gmatch('L%["([%w_]+)"%]%s*=%s*"([^"\n]*)"') do L[key] = text end

-- One load of the section over a stand-in EasyFind: minor, whether Notes is there, whether it ticks quests.
local function Load(minor, notes, ticks)
    local s = { done = {}, said = {}, linked = {} }
    local API = { MINOR = minor }
    function API.LinkChecklists(id, handlers) s.linked[id] = handlers end
    function API.RegisterListAction(def) s.action = def end
    function API.LinkedChecklist(id, key, title, make)
        s.asked = { id = id, key = key, title = title, make = make }
        return notes and 7 or nil
    end
    function API.HasAction(id, name) return ticks and id == "notes" and name == "checklistKinds" end
    function API.SyncChecklist(noteID, entries) s.synced = { noteID = noteID, entries = entries } end
    function API.OpenNote(noteID) s.opened = noteID end
    local env = setmetatable({
        API = API, L = L, KEY = "questie", sformat = string.format, ns = {},
        C_QuestLog = { IsQuestFlaggedCompleted = function(id) return s.done[id] == true end },
        C_AddOns = { GetAddOnEnableState = function() return notes and 2 or 0 end }, UnitGUID = function() return "Player-1" end,
        print = function(text) s.said[#s.said + 1] = text end,
    }, { __index = _G })
    assert(load(src:sub(from, to - 1), "=Quests.lua checklist", "t", env))()
    s.Checklist = env.ns.Checklist
    return s
end

local function Rows(zoneOfThird)
    return {
        { name = "[12] Cutting Teeth", baseName = "Cutting Teeth", questId = 101, level = 12, zone = "Durotar" },
        { name = "Sting of the Scorpid", questId = 102, level = 3, zone = "Durotar" },
        { name = "Lazy Peons", questId = 103, level = 0, zone = zoneOfThird or "Durotar" },
        { name = "Durotar quests", zoneQuests = "Durotar" },
    }
end

local s = Load(23, true, true)
Check(s.action and s.action.key == "questie" and s.action.extension == "questie", "the button is registered as the extension's")
Check(s.linked.questie and s.linked.questie.category.key == "Questie", "its notes go under a Questie category")
Check(s.action.label(Rows(), false) == nil, "a plain search gets no button")
Check(s.action.label(Rows(), true) == "Save as checklist (3 quests)", "a list of three quests: " .. tostring(s.action.label(Rows(), true)))
s.done[102] = true
Check(s.action.label(Rows(), true) == "Save as checklist (2 quests)", "a finished quest is not counted")
s.done[103] = true
Check(s.action.label(Rows(), true) == nil, "one quest left is no list to save")
s.done[103] = nil

s.action.onClick(Rows())
Check(s.asked.id == "questie" and s.asked.key == "zone:Durotar" and s.asked.title == "Durotar quests" and s.asked.make == true,
    "one zone's quests go to that zone's note: " .. tostring(s.asked.key) .. ", " .. tostring(s.asked.title))
local e = s.synced.entries
Check(#e == 2 and e[1].ref == "quest:101" and e[2].ref == "quest:103", "the quests left, by quest")
Check(e[1].line.link == "quest" and e[1].line.quest == 101 and e[1].line.text == "Cutting Teeth" and e[1].line.level == 12,
    "a line carries the quest, its plain name and its level")
Check(e[2].line.level == nil, "a quest with no level carries none")
Check(s.opened == 7, "the note opens")

s.action.onClick(Rows("The Barrens"))
Check(s.asked.key == "list" and s.asked.title == "Quests to do", "quests of several zones go to one list: " .. tostring(s.asked.title))

local tip = s.action.tooltip(Rows(), true)
Check(tip.text == L["LIST_CHECKLIST_TIP"] and #tip.rows == 2 and tip.rows[1].name == "Cutting Teeth", "the hover says what it saves and names the quests")
Check(s.action.tooltip(Rows(), false) == nil, "no hover on a plain search")

local old = Load(23, true, false)
old.action.onClick(Rows())
Check(old.synced.entries[1].line.link == nil and old.synced.entries[1].line.text == "Cutting Teeth", "a Notes that ticks only items takes the names")

local none = Load(23, false, false)
none.action.onClick(Rows())
Check(none.synced == nil and #none.said == 1 and none.said[1]:find("Notes Extension", 1, true) ~= nil, "without Notes one chat line says what it needs")
Check(none.action.tooltip(Rows(), true).text == L["NEED_NOTES"], "and the hover says so first")

Check(Load(21, true, true).action == nil, "an EasyFind before list buttons knew a scope registers none")

os.exit(failed and 1 or 0)
