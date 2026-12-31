-- add-project.lua
-- Creates a REAPER project folder with a git repository, connects it to GitHub and adds it to the project mappings.
-- Shows one dialog for the name and one for the result.

local script_path = debug.getinfo(1, "S").source:match("@(.+[\\/])") or ""
local mapping_file = script_path .. "config/project-mappings.txt"
local settings_file = script_path .. "config/settings.ini"
local is_windows = reaper.GetOS():match("^Win") ~= nil
local NULL_DEVICE = is_windows and "nul" or "/dev/null"
local projects_root = reaper.GetResourcePath() .. "/Projects"
local LFS_PATTERNS = { "*.wav", "*.mp4", "*.mov", "*.gif" }

local warnings = {}

local function trim(s)
    return (s or ""):match("^%s*(.-)%s*$")
end

local function warn(message, detail)
    detail = trim(detail)
    warnings[#warnings + 1] = "- " .. message .. (detail ~= "" and ("\n  " .. detail) or "")
end

-- Commands

local function run(cmd)
    -- Apps started from Finder do not have Homebrew on their PATH
    if not is_windows then cmd = 'export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"; ' .. cmd end
    local handle = io.popen(cmd)
    if not handle then return false, "Could not run: " .. cmd end
    local output = handle:read("*a")
    return handle:close() == true, output
end

local function run_step(cmd, failure_message)
    local ok, output = run(cmd .. " 2>&1")
    if not ok then warn(failure_message, output) end
    return ok
end

local function git(path, args)
    return 'git -C "' .. path .. '" ' .. args
end

-- Files and folders

-- Creates missing parent folders too
local function create_folder(path)
    if is_windows then return run('mkdir "' .. path:gsub("/", "\\") .. '" 2>&1') end
    return run('mkdir -p "' .. path .. '" 2>&1')
end

local function write_file(path, mode, text)
    local file, err = io.open(path, mode)
    if not file then return false, err end
    file:write(text)
    file:close()
    return true
end

-- Project name

local function basename(path)
    return path:gsub("/", "\\"):match("([^\\]+)$") or path
end

local function find_existing(full_name)
    local target = full_name:lower()
    local map = io.open(mapping_file, "r")
    if map then
        for line in map:lines() do
            local mapped = not line:match("^%s*#") and line:match("^([^:]+):")
            if mapped and basename(trim(mapped)):lower() == target then
                map:close()
                return trim(mapped)
            end
        end
        map:close()
    end

    local _, folders
    if is_windows then
        _, folders = run('dir /b /s /ad "' .. projects_root:gsub("/", "\\") .. '" 2>nul')
    else
        _, folders = run('find "' .. projects_root .. '" -type d 2>/dev/null')
    end
    for line in (folders or ""):gmatch("[^\r\n]+") do
        if basename(trim(line)):lower() == target then return trim(line) end
    end
end

-- Problems are shown in the prompt's title, so a rejected name needs no extra dialog
local function prompt_for_name()
    local title, name = "Add New Project", ""
    while true do
        local accepted, entered = reaper.GetUserInputs(title, 1, "Project name:,extrawidth=200", name)
        if not accepted then return nil end
        name = trim(entered)
        if name == "" then
            title = "Name cannot be empty"
        elseif name:match("[^%w_%-]") then
            title = "Use only letters, numbers, _ and -"
        elseif find_existing("reaper-projects-" .. name) then
            title = "Name already in use"
        else
            return name
        end
    end
end

-- Repository setup

local function has_lfs_server()
    local ok, server = run('git config -f "' .. settings_file .. '" --get lfs.server 2>' .. NULL_DEVICE)
    return ok and trim(server) ~= ""
end

local function configure_lfs(path, full_name)
    run_step(git(path, "lfs install --local"), "Git LFS could not be initialized.")
    for _, pattern in ipairs(LFS_PATTERNS) do
        run_step(git(path, 'lfs track "' .. pattern .. '"'), "Git LFS is not tracking " .. pattern .. ".")
    end
    if not has_lfs_server() then return end
    local command = 'bash "%slfs/lfs-server.sh" Configure "%s" "%s"'
    if is_windows then
        command = 'powershell -NoProfile -ExecutionPolicy Bypass -File "%slfs/lfs-server.ps1"'
            .. ' -Action Configure -RepoPath "%s" -Repo "%s"'
    end
    run_step(command:format(script_path, path, full_name), "The Git LFS server could not be configured.")
end

local function create_local_repo(path, name, full_name)
    if not run_step('git init "' .. path .. '"', "Git could not be initialized.") then return false end
    if not run_step(git(path, "symbolic-ref HEAD refs/heads/main"), "The main branch could not be set up.") then
        return false
    end
    configure_lfs(path, full_name)

    local readme = string.format("# %s\n\nREAPER project: %s\nCreated: %s\n", full_name, name, os.date("%Y-%m-%d %H:%M:%S"))
    local ok, err = write_file(path .. "/README.md", "w", readme)
    if not ok then warn("README.md could not be written.", err) end

    return run_step(git(path, "add ."), "Files could not be staged.")
        and run_step(git(path, 'commit -m "Initial commit for ' .. name .. '"'), "The initial commit failed.")
end

-- Returns the repository URL, creating the repository when GitHub does not have it yet
local function ensure_github_repo(name, full_name)
    if run('gh repo view "' .. full_name .. '" >' .. NULL_DEVICE .. " 2>&1") then
        warn("The GitHub repository already existed, so it was reused.")
    elseif not run_step('gh repo create "' .. full_name .. '" --private --description "REAPER project: ' .. name .. '"',
        "The GitHub repository could not be created.") then
        return nil
    end

    local ok, url = run('gh repo view "' .. full_name .. '" --json url -q .url')
    if ok and trim(url) ~= "" then return trim(url) end
    warn("The GitHub repository URL could not be read.")
end

local function push_to_github(path, url)
    return run_step(git(path, 'remote add origin "' .. url .. '.git"'), "The GitHub remote could not be added.")
        -- The LFS pre-push hook would open a login window for the LFS server; LFS files go up on the next sync
        and run_step(git(path, "push --no-verify -u origin main"), "The initial commit could not be pushed.")
end

-- Result dialog

local function show_result(headline, details)
    local text = headline .. "\n\n" .. details
    if #warnings > 0 then text = text .. "\n\nNeeds attention:\n" .. table.concat(warnings, "\n") end
    reaper.ShowMessageBox(text, "Add New Project", 0)
end

local function main()
    local name = prompt_for_name()
    if not name then return end

    local full_name = "reaper-projects-" .. name
    local path = projects_root .. "/" .. full_name
    local details = "Project: " .. full_name .. "\nLocation: " .. path

    if not run("gh --version >" .. NULL_DEVICE .. " 2>&1") then
        warn("GitHub CLI was not found. Install it from https://cli.github.com/ and try again.")
        return show_result("Project was not created.", details)
    end

    local created, err = create_folder(path)
    if not created then
        warn("The project folder could not be created.", err)
        return show_result("Project was not created.", details)
    end

    local committed = create_local_repo(path, name, full_name)
    local url = ensure_github_repo(name, full_name)
    if not url then
        return show_result("Project folder was created, but it is not on GitHub.", details)
    end

    details = details .. "\nRepository: " .. url
    local pushed = committed and push_to_github(path, url)

    local mapped, map_err = write_file(mapping_file, "a", full_name .. ": " .. url .. "\n")
    if not mapped then warn("It could not be added to " .. mapping_file .. ".", map_err) end

    show_result(pushed and "Project created." or "Project created, but nothing was pushed to GitHub.", details)
end

main()
