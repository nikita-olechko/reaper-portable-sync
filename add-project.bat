@echo off
setlocal EnableExtensions EnableDelayedExpansion

call "%~dp0lib\focus-window.bat" "REAPER Add Project"

set "scriptDir=%~dp0"
set "mappingFile=%scriptDir%config\project-mappings.txt"
set "nameExists=0"
set "existingPath="

rem Get the latest mappings so names stay unique across machines
call "%scriptDir%lib\config-repo.bat" pull
if errorlevel 1 (
    pause
    exit /b 1
)
if not exist "%mappingFile%" (
    echo [ERROR] Project mapping file not found: !mappingFile!
    echo [ERROR] Run bootstrap.ps1 to create it.
    pause
    exit /b 1
)
echo.

rem Find REAPER installation
call "%scriptDir%lib\find-reaper.bat"
if errorlevel 1 (
    pause
    exit /b 1
)

set "reaperRoot=%REAPER_ROOT%"
set "projectsRoot=%reaperRoot%\Projects"

if not exist "%projectsRoot%\" (
    echo Creating Projects folder: !projectsRoot!
    mkdir "%projectsRoot%"
    if errorlevel 1 (
        echo [ERROR] Failed to create Projects folder: !projectsRoot!
        pause
        exit /b 1
    )
)

echo Found REAPER at: %reaperRoot%
echo Projects directory: %projectsRoot%
echo.

rem Prompt for project name
:prompt
set /p projectName="Enter project name: "
call :Trim projectName

if "%projectName%"=="" (
    echo [ERROR] Project name cannot be empty
    goto :prompt
)

rem Validate project name (no special characters)
echo %projectName%| findstr /R /C:"[^a-zA-Z0-9_-]" >nul
if not errorlevel 1 (
    echo [ERROR] Project name can only contain letters, numbers, underscores, and hyphens
    goto :prompt
)

set "fullProjectName=reaper-projects-%projectName%"
set "projectPath=%projectsRoot%\%fullProjectName%"

rem Enforce globally unique project names (mapping + all subdirectories)
call :ProjectNameExists "%fullProjectName%"
if "!nameExists!"=="1" (
    echo [ERROR] A project with that name already exists: !fullProjectName!
    if defined existingPath echo Existing location: !existingPath!
    echo Please enter a different name.
    echo.
    goto :prompt
)

echo.
echo Creating new project: %fullProjectName%
echo Location: %projectPath%
echo.

rem Create project folder
mkdir "%projectPath%"
if errorlevel 1 (
    echo [ERROR] Failed to create project folder: !projectPath!
    pause
    exit /b 1
)

rem Initialize git repository
echo Initializing git repository...
git init "%projectPath%"
if errorlevel 1 (
    echo [ERROR] Failed to initialize git repository
    rmdir /s /q "%projectPath%" 2>nul
    pause
    exit /b 1
)

rem Ensure Git LFS is initialized and WAV/MP4/MOV/GIF files are tracked
echo Initializing Git LFS and tracking WAV/MP4/MOV/GIF files...
git -C "%projectPath%" lfs install --local
if errorlevel 1 (
    echo [ERROR] Failed to initialize Git LFS. Ensure Git LFS is installed.
    rmdir /s /q "%projectPath%" 2>nul
    pause
    exit /b 1
)

for %%E in (wav mp4 mov gif) do (
    git -C "%projectPath%" lfs track "*.%%E"
    if errorlevel 1 (
        echo [ERROR] Failed to configure Git LFS tracking for %%E files.
        rmdir /s /q "%projectPath%" 2>nul
        pause
        exit /b 1
    )
)

rem Point the repo at the self-hosted LFS server when one is configured
powershell -NoProfile -ExecutionPolicy Bypass -File "%scriptDir%lfs\lfs-server.ps1" -Action Configure -RepoPath "%projectPath%" -Repo "%fullProjectName%"
if errorlevel 1 (
    echo [ERROR] Failed to configure the Git LFS server.
    rmdir /s /q "%projectPath%" 2>nul
    pause
    exit /b 1
)

rem Set up main branch from the start
echo Setting up main branch...
git -C "%projectPath%" symbolic-ref HEAD refs/heads/main

rem Create initial README.md
echo # %fullProjectName% > "%projectPath%\README.md"
echo. >> "%projectPath%\README.md"
echo REAPER project: %projectName% >> "%projectPath%\README.md"
echo Created: %date% %time% >> "%projectPath%\README.md"

rem Initial commit
echo Making initial commit...
git -C "%projectPath%" add .
git -C "%projectPath%" commit -m "Initial commit for %projectName%"
if errorlevel 1 (
    echo [ERROR] Failed to make initial commit
    rmdir /s /q "%projectPath%" 2>nul
    pause
    exit /b 1
)

rem Check if GitHub CLI is available
echo.
echo Checking GitHub CLI availability...
call gh --version >nul 2>&1
if errorlevel 1 (
    echo [ERROR] GitHub CLI not found. GitHub CLI is required for this script.
    echo Download from: https://cli.github.com/
    echo Please install GitHub CLI and try again.
    pause
    exit /b 1
)
echo GitHub CLI found. Checking if repository already exists...

rem Check if GitHub repository already exists
call gh repo view "%fullProjectName%" >nul 2>&1
if not errorlevel 1 (
    echo [INFO] GitHub repository already exists: !fullProjectName!

    rem Get the existing repository URL
    for /f "tokens=*" %%i in ('gh repo view "%fullProjectName%" --json url -q .url') do set "repoUrl=%%i"
    echo Repository URL: !repoUrl!

    rem Set up remote connection to existing repository
    echo Connecting to existing GitHub repository...
    git -C "%projectPath%" remote add origin "!repoUrl!.git"
    if errorlevel 1 (
        echo [WARNING] Failed to add remote origin
    )

    rem Fetch remote to understand its state
    echo Fetching from remote...
    git -C "%projectPath%" fetch origin
    if errorlevel 1 (
        echo [WARNING] Failed to fetch from remote
    )

    rem Set up tracking and push
    echo Setting up tracking and pushing...
    git -C "%projectPath%" branch --set-upstream-to=origin/main main
    git -C "%projectPath%" push --no-verify origin main
    if errorlevel 1 (
        echo [WARNING] The existing repository already has history, so nothing was pushed.
        echo [WARNING] Merge origin/main in !projectPath! and push it yourself.
    ) else (
        echo [SUCCESS] Connected and pushed to existing GitHub repository!
    )
) else (
    echo Repository does not exist. Creating new remote repository...

    rem Create GitHub repository
    call gh repo create "%fullProjectName%" --private --description "REAPER project: %projectName%"
    if errorlevel 1 (
        echo [ERROR] Failed to create GitHub repository.
        echo This may happen if:
        echo - Repository already exists
        echo - Authentication failed
        echo - Network issues
        pause
        exit /b 1
    ) else (
        echo [SUCCESS] GitHub repository created!

        rem Get the repository URL and set up remote connection
        for /f "tokens=*" %%i in ('gh repo view "%fullProjectName%" --json url -q .url') do set "repoUrl=%%i"
        echo Repository URL: !repoUrl!

        rem Set up remote connection
        echo Setting up remote connection...
        git -C "%projectPath%" remote add origin "!repoUrl!.git"
        if errorlevel 1 (
            echo [ERROR] Failed to add remote origin
        ) else (
            rem Push with upstream tracking
            echo Pushing with upstream tracking...
            git -C "%projectPath%" push --no-verify -u origin main
            if errorlevel 1 (
                echo [WARNING] Failed to push to remote repository
            ) else (
                echo [SUCCESS] Repository connected and initial commit pushed!

                rem Verify tracking is set up
                git -C "%projectPath%" branch -vv
            )
        )
    )
)

rem Add to project mappings
echo.
echo Adding to project mappings...
echo %fullProjectName%: %repoUrl% >> "%mappingFile%"
if errorlevel 1 (
    echo [ERROR] Failed to add project to mappings file
    pause
    exit /b 1
)

call "%scriptDir%lib\config-repo.bat" push "Add %fullProjectName%"

echo.
echo [SUCCESS] Project created successfully!
echo Project name: %fullProjectName%
echo Location: %projectPath%
echo Repository URL: %repoUrl%
echo Added to: %mappingFile%
echo.
pause
exit /b 0

:Trim
setlocal
set "str=!%~1!"
for /f "tokens=* delims= " %%a in ("!str!") do set "str=%%a"
for /l %%i in (1,1,100) do if "!str:~-1!"==" " set "str=!str:~0,-1!"
endlocal & set "%~1=%str%"
goto :eof

:ProjectNameExists
set "nameExists=0"
set "existingPath="

if exist "%mappingFile%" (
    for /f "usebackq eol=# tokens=1* delims=:" %%A in ("%mappingFile%") do (
        set "mappedPath=%%~A"
        call :Trim mappedPath
        if defined mappedPath (
            set "mappedPath=!mappedPath:/=\!"
            for %%P in ("!mappedPath!") do set "mappedName=%%~nxP"
            if /I "!mappedName!"=="%~1" (
                set "nameExists=1"
                set "existingPath=!mappedPath!"
            )
        )
    )
)

if "!nameExists!"=="0" (
    for /f "delims=" %%D in ('dir /b /s /ad "%projectsRoot%" 2^>nul') do (
        if /I "%%~nxD"=="%~1" (
            set "nameExists=1"
            set "existingPath=%%~fD"
        )
    )
)

goto :eof