@echo off
setlocal EnableExtensions EnableDelayedExpansion


set "scriptDir=%~dp0"
set "mappingFile=%scriptDir%config\sync-mappings.txt"

rem Find REAPER installation
call "%scriptDir%lib\find-reaper.bat"
if errorlevel 1 (
    pause
    exit /b 1
)

set "reaperRoot=%REAPER_ROOT%"

if not exist "%mappingFile%" (
    echo [ERROR] Mapping file not found: !mappingFile!
    echo [ERROR] Run bootstrap.ps1 to create it.
    pause
    exit /b 1
)

rem Setup ANSI color codes
for /f %%a in ('echo prompt $E^| cmd /q /k exit') do set "ESC=%%a"
set "RED=!ESC![91m"
set "YELLOW=!ESC![93m"
set "RESET=!ESC![0m"

set /a failCount=0

if /i "%~1"=="--worker" (
    set "relativePath=%~2"
    set "repoUrl=%~3"
    set "resultFile=%~4"

    call :SyncRepo "!relativePath!" "!repoUrl!"
    if errorlevel 1 (
        > "!resultFile!" echo FAIL
        exit /b 1
    ) else (
        > "!resultFile!" echo OK
        exit /b 0
    )
)

call "%scriptDir%lib\focus-window.bat" "REAPER Config Sync"

echo Found REAPER at: %reaperRoot%
echo Using mappings from: %mappingFile%
echo.

rem Get the latest mappings before reading them
call "%scriptDir%lib\config-repo.bat" pull
if errorlevel 1 echo [WARNING] Continuing with the local mappings
echo.

call :LoadMappings
if !totalSections! EQU 0 (
    echo [INFO] No valid mappings found.
    pause
    exit /b 0
)

rem Register this repository's actions to load when REAPER starts
powershell -NoProfile -ExecutionPolicy Bypass -File "%scriptDir%install-startup.ps1"
if errorlevel 1 echo [WARNING] Could not update Scripts\__startup.lua

echo Select sync option:
echo   [1] Update all sections sequentially (single window)
echo   [2] Update all sections concurrently (one PowerShell window per section)
echo   [3] Choose sections by number, then pick sequential or concurrent
choice /c 123 /n /m "Enter option (1, 2 or 3): "
if errorlevel 3 goto :OptionChooseSections
if errorlevel 2 goto :OptionAllConcurrent
goto :OptionAllSequential

:OptionChooseSections
echo.
call :ChooseSections
if errorlevel 1 (
    echo [INFO] No sections selected.
    pause
    exit /b 0
)
echo.
echo Select mode for selected sections:
echo   [1] Sequential (single window)
echo   [2] Concurrent (one PowerShell window per section)
choice /c 12 /n /m "Enter mode (1 or 2): "
if errorlevel 2 (
    echo.
    echo [MODE] Running selected sections in concurrent mode
    echo.
    call :RunConcurrent
) else (
    echo.
    echo [MODE] Running selected sections in sequential mode
    echo.
    call :RunSequential
)
goto :AfterRun

:OptionAllConcurrent
call :SelectAll
echo.
echo [MODE] Running all sections in concurrent mode
echo.
call :RunConcurrent
goto :AfterRun

:OptionAllSequential
call :SelectAll
echo.
echo [MODE] Running all sections in sequential mode
echo.
call :RunSequential
goto :AfterRun

:AfterRun

call :ShowSummary
pause
exit /b 0

:LoadMappings
set /a totalSections=0
for /f "usebackq eol=# tokens=1* delims=:" %%A in ("%mappingFile%") do (
    set "relativePath=%%~A"
    set "repoUrl=%%~B"

    call :Trim relativePath
    call :Trim repoUrl

    if defined relativePath if defined repoUrl (
        set /a totalSections+=1
        set "sectionPath_!totalSections!=!relativePath!"
        set "sectionUrl_!totalSections!=!repoUrl!"
    )
)
exit /b 0

:ClearSelection
set /a selectedCount=0
for /l %%i in (1,1,!totalSections!) do set "selected_%%i="
exit /b 0

:SelectAll
call :ClearSelection
for /l %%i in (1,1,!totalSections!) do (
    set "selected_%%i=1"
    set /a selectedCount+=1
)
exit /b 0

:ChooseSections
call :ClearSelection
echo Available sections:
for /l %%i in (1,1,!totalSections!) do (
    echo   [%%i] !sectionPath_%%i!
)
echo.
set /p "selectionInput=Enter section numbers (comma or space separated): "
if not defined selectionInput exit /b 1

set "selectionInput=!selectionInput:,= !"
for %%N in (!selectionInput!) do (
    echo %%N| findstr /r "^[0-9][0-9]*$" >nul
    if not errorlevel 1 (
        if defined sectionPath_%%N (
            if not defined selected_%%N (
                set "selected_%%N=1"
                set /a selectedCount+=1
            )
        )
    )
)

if !selectedCount! EQU 0 exit /b 1
echo.
echo Selected sections:
for /l %%i in (1,1,!totalSections!) do (
    if defined selected_%%i echo   [%%i] !sectionPath_%%i!
)
exit /b 0

:RunSequential
for /l %%i in (1,1,!totalSections!) do (
    if defined selected_%%i (
        set "relativePath=!sectionPath_%%i!"
        set "repoUrl=!sectionUrl_%%i!"
        call :SyncRepo "!relativePath!" "!repoUrl!"
        if errorlevel 1 (
            echo.
            echo !RED![WARNING] Sync failed for !relativePath! - continuing with next section!RESET!
            set /a failCount+=1
            set "failedSection_!failCount!=!relativePath!"
        )
        echo.
    )
)
exit /b 0

:RunConcurrent
set "resultDir=%temp%\reaper-sync-workers-%random%%random%"
set /a launchedCount=0
mkdir "%resultDir%" >nul 2>&1

for /l %%i in (1,1,!totalSections!) do (
    if defined selected_%%i (
        set "relativePath=!sectionPath_%%i!"
        set "repoUrl=!sectionUrl_%%i!"
        set /a launchedCount+=1
        set "resultFile=%resultDir%\result_!launchedCount!.txt"
        set "sectionFile=%resultDir%\section_!launchedCount!.txt"

        > "!sectionFile!" echo(!relativePath!
        echo [LAUNCH] !relativePath!
        start "Sync !launchedCount! - !relativePath!" powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "cmd /c \"\"%~f0\" --worker \"!relativePath!\" \"!repoUrl!\" \"!resultFile!\"\""
    )
)

if !launchedCount! EQU 0 (
    echo [INFO] No valid mappings found.
    exit /b 0
)

:WaitWorkers
set /a completedCount=0
for /l %%i in (1,1,!launchedCount!) do (
    if exist "%resultDir%\result_%%i.txt" set /a completedCount+=1
)

if !completedCount! LSS !launchedCount! (
    echo Waiting for workers: !completedCount!/!launchedCount!...
    ping -n 2 127.0.0.1 >nul
    goto :WaitWorkers
)
echo.

for /l %%i in (1,1,!launchedCount!) do (
    set "workerStatus="
    set "sectionName="
    set /p workerStatus=<"%resultDir%\result_%%i.txt"
    set /p sectionName=<"%resultDir%\section_%%i.txt"
    if /i not "!workerStatus!"=="OK" (
        echo !RED![WARNING] Sync failed for !sectionName! - completed with errors!RESET!
        set /a failCount+=1
        set "failedSection_!failCount!=!sectionName!"
    )
)

del /q "%resultDir%\*" >nul 2>&1
rd "%resultDir%" >nul 2>&1
exit /b 0

:ShowSummary
if !failCount! GTR 0 (
    echo !RED!+------------------------------------------------------+!RESET!
    echo !RED!^|              SYNC COMPLETED WITH ERRORS              ^|!RESET!
    echo !RED!+------------------------------------------------------+!RESET!
    echo !RED!The following sections failed to sync:!RESET!
    for /l %%i in (1,1,!failCount!) do (
        echo !RED!  [FAILED] !failedSection_%%i!!RESET!
    )
    echo !RED!+------------------------------------------------------+!RESET!
) else (
    echo Sync complete.
)
exit /b 0

:SyncRepo
set "relativePath=%~1"
set "repoUrl=%~2"
set "targetPath=%reaperRoot%\%relativePath%"

echo [SYNC] %relativePath%

rem LFS objects are fetched separately so an unreachable LFS server cannot block git
set "GIT_LFS_SKIP_SMUDGE=1"
set "lfsPending="

if not exist "%targetPath%" (
    echo Creating folder: !targetPath!
    mkdir "%targetPath%"
    if errorlevel 1 (
        echo [ERROR] Failed to create folder: !targetPath!
        exit /b 1
    )
)

if not exist "%targetPath%\.git\" (
    call :ConnectRepo
    if errorlevel 1 exit /b 1
)

call :RemoteHasBranches
if errorlevel 1 (
    echo Remote is empty - the first push will create its branch: !repoUrl!
) else (
    echo Pulling latest changes in: !targetPath!
    git -C "%targetPath%" pull
    if errorlevel 1 (
        echo [ERROR] git pull failed for !targetPath!
        exit /b 1
    )
)

set "GIT_LFS_SKIP_SMUDGE="

call :RunLfs Configure
call :RunLfs Download

echo Staging changes in: %targetPath%
git -C "%targetPath%" add .
if errorlevel 1 (
    echo [ERROR] git add failed for !targetPath!
    exit /b 1
)

git -C "%targetPath%" diff --cached --quiet
if errorlevel 1 (
    set "commitMessage=Sync %relativePath% files %date% %time%"
    echo Committing changes: !commitMessage!
    git -C "%targetPath%" commit -m "!commitMessage!"
    if errorlevel 1 (
        echo [ERROR] git commit failed for !targetPath!
        exit /b 1
    )
) else (
    echo No local changes to commit in: !targetPath!
)

call :RunLfs Upload

git -C "%targetPath%" rev-parse --verify --quiet HEAD >nul
if errorlevel 1 (
    echo Nothing to push yet in: !targetPath!
    exit /b 0
)

rem LFS was handled above; --no-verify stops its pre-push hook from blocking the commits
echo Pushing changes in: %targetPath%
git -C "%targetPath%" push --no-verify -u origin HEAD
if errorlevel 1 (
    echo [ERROR] git push failed for !targetPath!
    exit /b 1
)

if defined lfsPending (
    echo !YELLOW![WARNING] Commits were pushed, but LFS files did not fully sync for !relativePath!.!RESET!
    exit /b 1
)

exit /b 0

rem Clones into an empty folder, or merges the remote into a folder that already has files
:ConnectRepo
set "dirIsEmpty=1"
for /f %%F in ('dir /b /a "%targetPath%" 2^>nul') do set "dirIsEmpty=0"

if "!dirIsEmpty!"=="1" (
    echo Cloning !repoUrl! into !targetPath!
    git clone "%repoUrl%" "%targetPath%"
    if errorlevel 1 (
        echo [ERROR] git clone failed for !targetPath!
        exit /b 1
    )
    exit /b 0
)

echo Folder already contains files - connecting it to %repoUrl%
git -C "%targetPath%" init
if errorlevel 1 (
    echo [ERROR] git init failed for !targetPath!
    exit /b 1
)

git -C "%targetPath%" remote add origin "%repoUrl%"
if errorlevel 1 (
    echo [ERROR] git remote add failed for !targetPath!
    exit /b 1
)

git -C "%targetPath%" fetch origin
if errorlevel 1 (
    echo [ERROR] git fetch failed for !targetPath!
    rd /s /q "%targetPath%\.git"
    exit /b 1
)

set "remoteBranch=main"
for /f "tokens=2" %%R in ('git -C "%targetPath%" ls-remote --symref origin HEAD ^| findstr /b "ref:"') do (
    set "remoteBranch=%%R"
    set "remoteBranch=!remoteBranch:refs/heads/=!"
)

git -C "%targetPath%" symbolic-ref HEAD "refs/heads/!remoteBranch!"
if errorlevel 1 (
    echo [ERROR] Failed to select branch !remoteBranch! in !targetPath!
    exit /b 1
)

call :RemoteHasBranches
if errorlevel 1 exit /b 0

rem Attributes from the remote decide which local files go through LFS
if not exist "%targetPath%\.gitattributes" (
    git -C "%targetPath%" checkout "origin/!remoteBranch!" -- .gitattributes >nul 2>&1
)

git -C "%targetPath%" add .
git -C "%targetPath%" commit -m "Existing local files before sync" >nul 2>&1

git -C "%targetPath%" merge "origin/!remoteBranch!" --allow-unrelated-histories -m "Merge remote %relativePath% history into existing local files"
if errorlevel 1 (
    echo [ERROR] Failed to merge existing remote history into !targetPath! - resolve conflicts manually
    exit /b 1
)

git -C "%targetPath%" branch --set-upstream-to="origin/!remoteBranch!" "!remoteBranch!"
if errorlevel 1 (
    echo [ERROR] Failed to set upstream tracking branch for !targetPath!
    exit /b 1
)
exit /b 0

:RemoteHasBranches
git -C "%targetPath%" ls-remote --heads --exit-code origin >nul 2>&1
if errorlevel 2 if not errorlevel 3 exit /b 1
exit /b 0

:RunLfs
powershell -NoProfile -ExecutionPolicy Bypass -File "%scriptDir%lfs\lfs-server.ps1" -Action %~1 -RepoPath "%targetPath%" -Repo "%repoUrl%"
if errorlevel 1 set "lfsPending=1"
exit /b 0

:Trim
for /f "tokens=* delims= " %%T in ("!%~1!") do set "%~1=%%T"
:TrimRight
if defined %~1 if "!%~1:~-1!"==" " (
    set "%~1=!%~1:~0,-1!"
    goto :TrimRight
)
exit /b 0
