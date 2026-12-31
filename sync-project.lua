-- Opens the project sync in a console window
local folder = debug.getinfo(1, "S").source:match("@(.+[\\/])") or ""
dofile(folder .. "lib/open-script.lua")(folder, "sync-project")
