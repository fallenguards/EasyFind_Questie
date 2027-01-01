-- The Abandon Quest entry: asked in EasyFind's box in the game's words, never in one of the game's popups.
-- Usage: lua test_abandon.lua <addon dir> <toc> <addon name>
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
local from = assert(src:find("-- ==== abandon, asked in EasyFind's box", 1, true))
local to = assert(src:find("-- One objective's flyout", from, true))

local ITEMS = { [501] = "Cracked Totem", [502] = "Worn Map" }

-- A game with quests 11 and 12 in its log; forever picks the C_QuestLog calls, else the log's own.
local function Load(forever)
    local s = { log = { [11] = "Cutting Teeth", [12] = "Sting of the Scorpid" }, selected = 0, popups = 0, sounds = 0 }
    local C_QuestLog = {}
    local env = setmetatable({
        API = { ShowDialog = function(opts) s.dialog = opts end },
        C_QuestLog = C_QuestLog, sformat = string.format, tconcat = table.concat,
        LogIndex = function(id) return s.log[id] and id or nil end,
        SelectInLog = function(id) s.selected = id return true end,
        ABANDON_QUEST_CONFIRM = 'Abandon "%s"?',
        ABANDON_QUEST_CONFIRM_WITH_ITEMS = 'Abandoning "%s" will also destroy %s. Are you sure?',
        YES = "Yes", NO = "No",
        SOUNDKIT = { IG_QUEST_LOG_ABANDON_QUEST = 846 },
        PlaySound = function() s.sounds = s.sounds + 1 end,
        StaticPopup_Show = function() s.popups = s.popups + 1 end,
        QuestMapQuestOptions_AbandonQuest = function() s.popups = s.popups + 1 end,
    }, { __index = _G })
    local function Abandon()
        s.abandoned = s.marked
        s.log[s.marked] = nil
    end
    if forever then
        C_QuestLog.GetSelectedQuest = function() return s.selected end
        C_QuestLog.SetSelectedQuest = function(id) s.selected = id end
        C_QuestLog.SetAbandonQuest = function() s.marked = s.selected end
        C_QuestLog.GetAbandonQuestItems = function() return s.items end
        C_QuestLog.GetTitleForQuestID = function(id) return s.log[id] end
        C_QuestLog.AbandonQuest = Abandon
        env.C_Item = { GetItemNameByID = function(id) return ITEMS[id] end }
    else
        env.SetAbandonQuest = function() s.marked = s.selected end
        env.GetAbandonQuestName = function() return s.log[s.marked] end
        env.GetAbandonQuestItems = function() return s.items end
        env.AbandonQuest = Abandon
    end
    s.prompt = assert(load(src:sub(from, to - 1) .. "\nreturn AbandonPrompt", "=Quests.lua abandon", "t", env))()
    return s
end

for _, forever in ipairs({ true, false }) do
    local client = forever and "Forever" or "the older clients"

    local s = Load(forever)
    s.selected = 12
    s.prompt(11, "Cutting Teeth")
    Check(s.dialog and s.dialog.text == 'Abandon "Cutting Teeth"?', client .. ": the question is the game's, in EasyFind's box")
    Check(s.dialog and s.dialog.acceptText == "Yes" and s.dialog.cancelText == "No", client .. ": its buttons are Yes and No")
    Check(s.popups == 0, client .. ": none of the game's popups is shown")
    Check(s.abandoned == nil and s.log[11] ~= nil, client .. ": nothing is abandoned before Yes")
    if forever then Check(s.selected == 12, client .. ": the log's selected quest is put back") end

    -- Another quest marked while the box is up: Yes still abandons the one asked about.
    s.marked = 12
    s.dialog.onAccept()
    Check(s.abandoned == 11 and s.log[11] == nil and s.log[12] ~= nil, client .. ": Yes abandons the quest asked about")
    Check(s.sounds == 1, client .. ": Yes plays the game's abandon sound")

    s = Load(forever)
    s.items = forever and { 501, 502 } or "Cracked Totem, Worn Map"
    s.prompt(12, "Sting of the Scorpid")
    Check(s.dialog and s.dialog.text == 'Abandoning "Sting of the Scorpid" will also destroy Cracked Totem, Worn Map. Are you sure?',
        client .. ": items lost with the quest are named")

    s = Load(forever)
    s.prompt(99, "Gone")
    Check(s.dialog == nil, client .. ": a quest not in the log asks nothing")

    -- Turned in while the box is up: Yes does nothing.
    s = Load(forever)
    s.prompt(11, "Cutting Teeth")
    s.log[11] = nil
    s.dialog.onAccept()
    Check(s.abandoned == nil and s.sounds == 0, client .. ": Yes after the quest left the log does nothing")
end

-- No file of the extension asks through the game's popups.
local toc = Read(arg[2])
for file in toc:gmatch("[^\n]+") do
    file = file:gsub("\\", "/"):match("^%s*([%w_/%.%-]+%.lua)%s*$")
    if file then
        local text = Read(file)
        Check(not (text:find("StaticPopup_Show%(") or text:find("StaticPopupDialogs%[") or text:find("QuestMapQuestOptions_AbandonQuest")),
            file .. ": no question through the game's popups")
    end
end

os.exit(failed and 1 or 0)
