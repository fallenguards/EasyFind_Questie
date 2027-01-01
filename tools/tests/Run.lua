-- Every smoke mode and the guard's test, each in a lua of its own. Run from the repo's folder; the core
-- mode reads the EasyFind checked out beside this repo, or the one at EASYFIND_ROOT.
-- luacheck: std lua54
local lua = arg[-1]
local failed = false

local function Run(script, mode)
    io.stdout:write("== " .. (mode or script) .. "\n")
    io.stdout:flush()
    local ok = os.execute(('"%s" tools/tests/%s . EasyFind_Questie.toc EasyFind_Questie %s'):format(lua, script, mode or ""))
    if not ok then failed = true end
end

for _, mode in ipairs({ "normal", "noapi", "tooold", "questie", "data", "old", "core" }) do
    Run("smoke_test.lua", mode)
end
Run("test_guard.lua")
Run("test_checklist.lua")
Run("test_turnins.lua")
Run("test_abandon.lua")
io.stdout:write(failed and "FAILED\n" or "all passed\n")
os.exit(failed and 1 or 0)
