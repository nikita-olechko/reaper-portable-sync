-- startup.lua
-- Runs when REAPER starts (from Scripts/__startup.lua): registers this repository's scripts in the action list

local ACTIONS = { "add-project.lua" }
if reaper.GetOS():match("^Win") then
    ACTIONS = { "add-project.lua", "sync-project.lua", "sync-config.lua" }
end

local script_dir = debug.getinfo(1, "S").source:match("@(.+[\\/])") or ""

for i, name in ipairs(ACTIONS) do
    if reaper.AddRemoveReaScript(true, 0, script_dir .. name, i == #ACTIONS) == 0 then
        reaper.ShowConsoleMsg("reaper-portable-sync: could not register " .. name .. "\n")
    end
end
