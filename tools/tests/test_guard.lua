-- Guard.lua: an EasyFind older than the one it names gets one chat line, in the extension's own words,
-- and every code file stops before it touches anything.
-- Usage: lua test_guard.lua <addon dir> <toc> <addon name>
-- luacheck: std lua54
local dir, tocName, addon = arg[1], arg[2], arg[3]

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

local toc = Read(tocName)
local title = toc:match("## Title:%s*([^\n]+)")
local oldest = Read("Guard.lua"):match('\nlocal MIN_EASYFIND = "(%d+%.%d+%.%d+)"\n')
Check(oldest ~= nil, "the oldest EasyFind is a line CI reads: " .. tostring(oldest))
if not oldest then os.exit(1) end

local tocFiles, order = {}, {}
for line in toc:gmatch("[^\n]+") do
    local file = line:match("^([%w_/\\]+%.lua)")
    if file then
        file = file:gsub("\\", "/")
        tocFiles[#tocFiles + 1] = file
        order[file] = #tocFiles
    end
end

-- The toc's code files: not the locale, the generated data or the guard.
local codeFiles = {}
for _, file in ipairs(tocFiles) do
    if not (file:find("^Locales/") or file == "Wings.lua" or file == "Guard.lua") then codeFiles[#codeFiles + 1] = file end
end

-- The guard on an EasyFind of that version; locale: the extension's strings loaded before it.
local function RunGuard(version, loggedIn, locale)
    local printed, frames = {}, {}
    local env = setmetatable({
        C_AddOns = { GetAddOnMetadata = function(name, field)
            if name == "EasyFind" and field == "Version" then return version end
            if name == addon and field == "Title" then return title end
        end },
        IsLoggedIn = function() return loggedIn end,
        print = function(s) printed[#printed + 1] = s end,
        CreateFrame = function()
            local f = { events = {} }
            function f:Hide() end
            function f:RegisterEvent(e) self.events[e] = true end
            function f:UnregisterAllEvents() self.events = {} end
            function f:SetScript(_, fn) self.onEvent = fn end
            frames[#frames + 1] = f
            return f
        end,
    }, { __index = _G })
    local own = {}
    if locale then
        assert(loadfile(dir .. "/Locales/enUS.lua", "t", env))(addon, own)
        if type(locale) == "string" then own.L["NEEDS_EASYFIND_FMT"] = locale end
    end
    assert(loadfile(dir .. "/Guard.lua", "t", env))(addon, own)
    return own, printed, frames
end

local major, minor, patch = oldest:match("(%d+)%.(%d+)%.(%d+)")
major, minor, patch = tonumber(major), tonumber(minor), tonumber(patch)
local older = { "3.4.4" }
if patch > 0 then older[#older + 1] = major .. "." .. minor .. "." .. (patch - 1) end
if minor > 0 then older[#older + 1] = major .. "." .. (minor - 1) .. ".9" end
for _, v in ipairs(older) do
    local own, printed = RunGuard(v, true, true)
    Check(own.tooOld == true, v .. ": the files are told to stop")
    Check(#printed == 1 and printed[1]:find(title, 1, true) ~= nil
        and printed[1]:find("Needs EasyFind " .. oldest .. " or later: update EasyFind.", 1, true) ~= nil,
        v .. ": one line, the addon and the EasyFind it needs: " .. tostring(printed[1]))
end

local _, waiting, frames = RunGuard("3.4.4", false, true)
Check(#waiting == 0 and frames[1] ~= nil and frames[1].events.PLAYER_LOGIN == true, "before the login the line waits for it")
if frames[1] then frames[1]:onEvent("PLAYER_LOGIN") end
Check(#waiting == 1, "and is said once at the login")

local newer = { oldest, major .. "." .. minor .. "." .. (patch + 1), major .. "." .. (minor + 1) .. ".0",
                (major + 1) .. ".0.0", "10.0.0", "@project-version@" }
for _, v in ipairs(newer) do
    local own, printed = RunGuard(v, true, true)
    Check(own.tooOld == nil and #printed == 0, v .. " runs as is")
end
Check(RunGuard(nil, true, true).tooOld == nil, "a version it cannot read never stops anything")

local _, translated = RunGuard("3.4.4", true, "In the locale's words: EasyFind %s.")
Check(translated[1] ~= nil and translated[1]:find("In the locale's words: EasyFind " .. oldest .. ".", 1, true) ~= nil,
    "the line's words are the extension's own locale's: " .. tostring(translated[1]))
local _, bare = RunGuard("3.4.4", true, false)
Check(bare[1] ~= nil and bare[1]:find("Needs EasyFind " .. oldest .. " or later: update EasyFind.", 1, true) ~= nil,
    "with no locale loaded the line is said in English")

Check(order["Guard.lua"] ~= nil, "the guard is listed in the toc")
for _, file in ipairs(tocFiles) do
    if file:find("^Locales/") then
        Check(order[file] < (order["Guard.lua"] or 0), file .. " before the guard")
    elseif file ~= "Guard.lua" then
        Check(order[file] > (order["Guard.lua"] or math.huge), file .. " after the guard")
    end
end

-- Each code file on an EasyFind too old, everything else in place: Questie loaded, an API to register
-- with, what the files before it left on the addon's table.
Check(#codeFiles >= 2, "the code files: " .. #codeFiles)
for _, file in ipairs(codeFiles) do
    local touched
    local api = setmetatable({ VERSION = 1, MINOR = 99 }, { __index = function(_, k)
        touched = touched or ("API." .. tostring(k))
        return function() end
    end })
    local env = setmetatable({
        EasyFind = { API = api },
        C_AddOns = { IsAddOnLoaded = function() return true end },
        CreateFrame = function() touched = touched or "CreateFrame" end,
    }, { __index = _G })
    local left = { tooOld = true, L = setmetatable({}, { __index = function(_, k) return k end }), Directions = function() end }
    local own = setmetatable({}, { __index = left, __newindex = function(_, k) touched = touched or ("ns." .. tostring(k)) end })
    local ok, err = pcall(assert(loadfile(dir .. "/" .. file, "t", env)), addon, own)
    Check(ok and touched == nil, file .. " stops before touching anything" .. (ok and "" or (": " .. tostring(err)))
        .. (touched and (": " .. touched) or ""))
end

os.exit(failed and 1 or 0)
