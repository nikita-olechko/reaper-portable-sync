-- Runs a REAPER action outside REAPER with a minimal stand-in for the reaper API.
-- Usage: lua run-action.lua <script> <resource path> <os name> [dialog input]
-- Prints dialogs, console output and registered actions to stdout.

local script, resource_path, os_name, input = arg[1], arg[2], arg[3], arg[4]
local prompts = 0

reaper = {
    GetOS = function() return os_name end,
    GetResourcePath = function() return resource_path end,
    ShowConsoleMsg = function(text) io.write("CONSOLE: ", text) end,
    ShowMessageBox = function(text) io.write("DIALOG: ", text, "\n") return 1 end,
    GetUserInputs = function(title)
        prompts = prompts + 1
        io.write("PROMPT: ", title, "\n")
        return input ~= nil and prompts == 1, input or ""
    end,
    AddRemoveReaScript = function(_, _, path)
        local file = io.open(path, "r")
        if not file then return 0 end
        file:close()
        io.write("ACTION: ", path:match("[^\\/]+$"), "\n")
        return 1
    end,
}

dofile(script)
