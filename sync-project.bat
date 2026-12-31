@echo off
setlocal EnableExtensions EnableDelayedExpansion

call "%~dp0lib\focus-window.bat" "REAPER Project Sync"

set "scriptDir=%~dp0"
set "mappingFile=%scriptDir%config\project-mappings.txt"
set "lastProjectFile=%scriptDir%last-project.txt"
set "projectsSubpath=Projects"
set "lastProject="
set "listUnsorted=%temp%\reaper_sync_projects_%random%_%random%.txt"
set "listSorted=%temp%\reaper_sync_projects_sorted_%random%_%random%.txt"
set "oldMappingSnapshot=%temp%\reaper_sync_mapping_before_%random%_%random%.txt"

if exist "%mappingFile%" copy /y "%mappingFile%" "%oldMappingSnapshot%" >nul 2>&1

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

if exist "%lastProjectFile%" (
    set /p lastProject=<"%lastProjectFile%"
    call :Trim lastProject
)

rem Find REAPER installation
call "%scriptDir%lib\find-reaper.bat"
if errorlevel 1 (
    pause
    exit /b 1
)

set "reaperRoot=%REAPER_ROOT%"
set "projectsRoot=%reaperRoot%\%projectsSubpath%"

if not exist "%projectsRoot%\" (
    echo Creating Projects folder: !projectsRoot!
    mkdir "%projectsRoot%"
    if errorlevel 1 (
        echo [ERROR] Failed to create Projects folder: !projectsRoot!
        pause
        exit /b 1
    )
)

if exist "%oldMappingSnapshot%" (
    call :HandleRemoteSubdirMoves "%oldMappingSnapshot%"
    if errorlevel 1 (
        echo [ERROR] Failed while handling project move to subdirectory.
        del /q "%oldMappingSnapshot%" >nul 2>&1
        pause
        exit /b 1
    )
    del /q "%oldMappingSnapshot%" >nul 2>&1
)

set /a count=0
set /a updateCount=0
if exist "%listUnsorted%" del /q "%listUnsorted%" >nul 2>&1
if exist "%listSorted%" del /q "%listSorted%" >nul 2>&1

for /f "usebackq eol=# tokens=1* delims=:" %%A in ("%mappingFile%") do (
    set "mappedPath=%%~A"
    set "repoUrl=%%~B"
    call :Trim mappedPath
    call :Trim repoUrl

    if defined mappedPath if defined repoUrl (
        call :NormalizeRelativePath mappedPath
        call :ResolveProjectPath "!mappedPath!" resolvedPath mappingWasUpdated
        if "!mappingWasUpdated!"=="1" call :QueueMappingUpdate "!mappedPath!" "!resolvedPath!"
        call :WriteProjectListEntry "!resolvedPath!" "!repoUrl!"
    )
)

if %updateCount% GTR 0 (
    echo [INFO] Updating project mappings...
    for /L %%I in (1,1,%updateCount%) do (
        call :UpdateMappingPath "!updateOld[%%I]!" "!updateNew[%%I]!"
    )

    call "%scriptDir%lib\config-repo.bat" push "Update project mappings %date% %time%"
    if errorlevel 1 (
        echo [ERROR] Failed to push updated project mappings immediately.
        pause
        exit /b 1
    )
)

if not exist "%listUnsorted%" (
    echo [ERROR] No projects found in !mappingFile!
    pause
    exit /b 1
)

"%SystemRoot%\System32\sort.exe" "%listUnsorted%" /o "%listSorted%"
if errorlevel 1 (
    echo [ERROR] Failed to sort project list.
    pause
    exit /b 1
)

for /f "usebackq tokens=1,2,3,4 delims=|" %%A in ("%listSorted%") do (
    call :AddProject "%%~C" "%%~D"
)

if %count% EQU 0 (
    echo [ERROR] No projects found in !mappingFile!
    pause
    exit /b 1
)

echo Found REAPER at: %reaperRoot%
echo.
echo Select a project to sync:
set "currentFolderGroup="
for /L %%I in (1,1,%count%) do (
    set "relativePath=!project[%%I]!"
    call :NormalizeRelativePath relativePath
    call :SplitRelativePath "!relativePath!" folderName projectName

    set "displayFolder=Root"
    if defined folderName set "displayFolder=!folderName!"

    if /I not "!displayFolder!"=="!currentFolderGroup!" (
        echo.
        echo   [!displayFolder!]
        set "currentFolderGroup=!displayFolder!"
    )

    if /I "!relativePath!"=="!lastProject!" (
        echo   %%I. !projectName! ^(last used^)
    ) else (
        echo   %%I. !projectName!
    )
)
echo.
set /p choice=Enter number [1]: 
if not defined choice set "choice=1"

set "selectedProject=!project[%choice%]!"
set "selectedRepo=!repo[%choice%]!"

if not defined selectedProject (
    echo [ERROR] Invalid selection.
    pause
    exit /b 1
)

echo.
call :SyncProject "!selectedProject!" "!selectedRepo!"
if errorlevel 1 (
    echo.
    echo [ERROR] Sync failed for !selectedProject!
    pause
    exit /b 1
)

> "%lastProjectFile%" echo !selectedProject!

call "%scriptDir%lib\config-repo.bat" push "Update config %date% %time%"
if errorlevel 1 (
    echo.
    pause
    exit /b 1
)

if exist "%listUnsorted%" del /q "%listUnsorted%" >nul 2>&1
if exist "%listSorted%" del /q "%listSorted%" >nul 2>&1

echo.
echo Sync complete for !selectedProject!.
pause
exit /b 0

:AddProject
set /a count+=1
set "project[%count%]=%~1"
set "repo[%count%]=%~2"
exit /b 0

:HandleRemoteSubdirMoves
setlocal EnableDelayedExpansion
set "oldMap=%~1"
if not exist "!oldMap!" (
    endlocal
    exit /b 0
)

for /f "usebackq eol=# tokens=1* delims=:" %%A in ("%mappingFile%") do (
    set "newPath=%%~A"
    set "repoUrl=%%~B"
    call :Trim newPath
    call :Trim repoUrl

    if defined newPath if defined repoUrl (
        call :NormalizeRelativePath newPath
        call :PathHasSubdir "!newPath!" newHasSubdir
        if "!newHasSubdir!"=="1" (
            call :GetFolderName "!newPath!" projectName
            call :FindMappedPathByProjectName "!oldMap!" "!projectName!" oldPath
            if defined oldPath (
                call :NormalizeRelativePath oldPath
                call :PathHasSubdir "!oldPath!" oldHasSubdir
                if "!oldHasSubdir!"=="0" (
                    if /I not "!oldPath!"=="!newPath!" (
                        call :PromptAndCopyMovedProject "!projectName!" "!oldPath!" "!newPath!"
                        if errorlevel 1 (
                            endlocal
                            exit /b 1
                        )
                    )
                )
            )
        )
    )
)

endlocal
exit /b 0

:FindMappedPathByProjectName
setlocal EnableDelayedExpansion
set "sourceMap=%~1"
set "targetProject=%~2"
set "foundPath="

if not exist "!sourceMap!" (
    endlocal & set "%~3="
    exit /b 0
)

for /f "usebackq eol=# tokens=1* delims=:" %%A in ("!sourceMap!") do (
    set "mappedPath=%%~A"
    set "mappedRepo=%%~B"
    call :Trim mappedPath
    call :Trim mappedRepo

    if defined mappedPath if defined mappedRepo (
        call :NormalizeRelativePath mappedPath
        call :GetFolderName "!mappedPath!" mappedProjectName
        if /I "!mappedProjectName!"=="!targetProject!" (
            set "foundPath=!mappedPath!"
        )
    )
)

endlocal & set "%~3=%foundPath%"
exit /b 0

:PathHasSubdir
setlocal EnableDelayedExpansion
set "pathValue=%~1"
set "hasSubdir=0"
echo !pathValue!| findstr /C:"\" >nul
if not errorlevel 1 set "hasSubdir=1"
endlocal & set "%~2=%hasSubdir%"
exit /b 0

:PromptAndCopyMovedProject
setlocal EnableDelayedExpansion
set "projectName=%~1"
set "oldRelative=%~2"
set "newRelative=%~3"
set "oldAbsolute=%projectsRoot%\!oldRelative!"
set "newAbsolute=%projectsRoot%\!newRelative!"

if not exist "!oldAbsolute!\" (
    endlocal
    exit /b 0
)

if /I "!oldRelative!"=="!newRelative!" (
    endlocal
    exit /b 0
)

echo.
echo [MOVE SUGGESTED] !projectName!
echo Mapping moved from: !oldRelative!
echo Mapping moved to  : !newRelative!
set "moveChoice="
set /p moveChoice=Copy all files from old folder into new subdirectory location? [y/N]: 

if /I not "!moveChoice!"=="y" (
    endlocal
    exit /b 0
)

if not exist "!newAbsolute!\" (
    echo Creating target folder: !newAbsolute!
    mkdir "!newAbsolute!"
    if errorlevel 1 (
        echo [ERROR] Failed to create target folder for move: !newAbsolute!
        endlocal
        exit /b 1
    )
)

echo Copying files from:
echo   !oldAbsolute!
echo to:
echo   !newAbsolute!
robocopy "!oldAbsolute!" "!newAbsolute!" /E /COPY:DAT /DCOPY:DAT /R:2 /W:1 /NFL /NDL /NJH /NJS /NP >nul
set "copyCode=!errorlevel!"
if !copyCode! GEQ 8 (
    echo [ERROR] Failed to copy files for !projectName! ^(robocopy exit code !copyCode!^)
    endlocal
    exit /b 1
)

echo [INFO] Copy completed for !projectName!.
echo [IMPORTANT] Please delete the old folder manually when REAPER is not using it:
echo   !oldAbsolute!
set "openOldFolderChoice="
set /p openOldFolderChoice=Open old folder in Explorer now? [y/N]: 
if /I "!openOldFolderChoice!"=="y" (
    start "" explorer "!oldAbsolute!"
)
set /p cleanupPrompt=Press Enter to continue.

endlocal
exit /b 0

:QueueMappingUpdate
set /a updateCount+=1
set "updateOld[%updateCount%]=%~1"
set "updateNew[%updateCount%]=%~2"
exit /b 0

:WriteProjectListEntry
setlocal EnableDelayedExpansion
set "relativePath=%~1"
set "repoUrl=%~2"
set "group=1"
if "!relativePath!"=="" goto :WriteProjectListEntryDone
if "!relativePath!"=="\" goto :WriteProjectListEntryDone

echo !relativePath!| findstr /C:"\" >nul
if errorlevel 1 set "group=0"

>> "%listUnsorted%" echo !group!^|!relativePath!^|!relativePath!^|!repoUrl!
:WriteProjectListEntryDone
endlocal
exit /b 0

:NormalizeRelativePath
setlocal EnableDelayedExpansion
set "value=!%~1!"
set "value=!value:/=\!"
if defined value (
    if "!value:~0,1!"=="\" set "value=!value:~1!"
)
:NormalizeRelativePathTrim
if defined value if "!value:~-1!"=="\" (
    set "value=!value:~0,-1!"
    goto :NormalizeRelativePathTrim
)
endlocal & set "%~1=%value%"
exit /b 0

:ResolveProjectPath
setlocal EnableDelayedExpansion
set "mappedPath=%~1"
set "resolvedPath=%~1"
set "mappingWasUpdated=0"

if exist "%projectsRoot%\!mappedPath!\" goto :ResolveProjectPathDone

call :GetFolderName "!mappedPath!" folderName
if not defined folderName goto :ResolveProjectPathDone

call :FindProjectFolder "!folderName!" foundPath foundCount
if "!foundCount!"=="1" (
    if defined foundPath (
        set "resolvedPath=!foundPath!"
        if /I not "!resolvedPath!"=="!mappedPath!" (
            set "mappingWasUpdated=1"
            echo [INFO] Updated mapping for !folderName!: !mappedPath! ^> !resolvedPath!
        )
    )
) else (
    if not "!foundCount!"=="0" (
        echo [WARNING] Multiple folders named !folderName! found under !projectsRoot!.
        echo [WARNING] Keeping mapped path: !mappedPath!
    )
)

:ResolveProjectPathDone
endlocal & set "%~2=%resolvedPath%" & set "%~3=%mappingWasUpdated%"
exit /b 0

:GetFolderName
setlocal EnableDelayedExpansion
set "inputPath=%~1"
set "folderName="
for %%F in ("!inputPath!") do set "folderName=%%~nxF"
endlocal & set "%~2=%folderName%"
exit /b 0

:SplitRelativePath
setlocal EnableDelayedExpansion
set "inputPath=%~1"
set "normalized=!inputPath:/=\!"
set "parentPath="
set "leafName="

if defined normalized if "!normalized:~0,1!"=="\" set "normalized=!normalized:~1!"
if defined normalized if "!normalized:~-1!"=="\" set "normalized=!normalized:~0,-1!"

set "remaining=!normalized!"
:SplitRelativePathLoop
for /f "tokens=1* delims=\" %%A in ("!remaining!") do (
    set "part=%%A"
    set "rest=%%B"
)

if defined rest (
    if defined parentPath (
        set "parentPath=!parentPath!\!part!"
    ) else (
        set "parentPath=!part!"
    )
    set "remaining=!rest!"
    goto :SplitRelativePathLoop
)

set "leafName=!remaining!"
endlocal & set "%~2=%parentPath%" & set "%~3=%leafName%"
exit /b 0

:FindProjectFolder
setlocal EnableDelayedExpansion
set "targetName=%~1"
set "foundPath="
set /a foundCount=0
set "rootPrefix=%projectsRoot%\"
call :StrLen rootPrefixLength rootPrefix

for /f "delims=" %%D in ('dir /b /s /ad "%projectsRoot%" 2^>nul') do (
    if /I "%%~nxD"=="!targetName!" (
        set /a foundCount+=1
        if !foundCount! EQU 1 (
            set "candidate=%%~fD"
            set "relativePath=!candidate:~%rootPrefixLength%!"
            set "foundPath=!relativePath!"
        )
    )
)

endlocal & set "%~2=%foundPath%" & set "%~3=%foundCount%"
exit /b 0

:UpdateMappingPath
setlocal EnableDelayedExpansion
set "oldPath=%~1"
set "newPath=%~2"
set "tempMap=%mappingFile%.tmp"

if not exist "%mappingFile%" (
    endlocal
    exit /b 0
)

> "%tempMap%" (
    for /f "usebackq tokens=* delims=" %%L in ("%mappingFile%") do (
        set "line=%%L"
        if not defined line (
            echo.
        ) else (
            if "!line:~0,1!"=="#" (
                echo(!line!
            ) else (
                set "left="
                set "right="
                for /f "tokens=1* delims=:" %%A in ("!line!") do (
                    set "left=%%~A"
                    set "right=%%~B"
                )

                call :Trim left
                call :Trim right

                if /I "!left!"=="!oldPath!" (
                    echo !newPath!: !right!
                ) else (
                    echo !left!: !right!
                )
            )
        )
    )
)

move /y "%tempMap%" "%mappingFile%" >nul
endlocal
exit /b 0

:SyncProject
set "projectRelativePath=%~1"
set "repoUrl=%~2"
set "targetPath=%projectsRoot%\%projectRelativePath%"

for %%F in ("%projectRelativePath%") do set "projectName=%%~nxF"

echo [SYNC] %projectRelativePath%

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
    echo Cloning !repoUrl! into !targetPath!
    git clone "%repoUrl%" "%targetPath%"
    if errorlevel 1 (
        echo [ERROR] git clone failed for !targetPath!
        exit /b 1
    )
)

call :RemoteHasBranches
if errorlevel 1 (
    echo Remote is empty - the first push will create its branch: !repoUrl!
) else (
    echo Pulling latest changes in: !targetPath!
    git -C "%targetPath%" pull --ff-only
    if errorlevel 1 (
        echo [ERROR] git pull failed for !targetPath!
        exit /b 1
    )
)

set "GIT_LFS_SKIP_SMUDGE="

echo Tracking WAV/MP4/MOV/GIF files with Git LFS in: %targetPath%
git -C "%targetPath%" lfs install --local
if errorlevel 1 (
    echo [ERROR] Failed to initialize Git LFS for !targetPath!. Ensure Git LFS is installed.
    exit /b 1
)
for %%E in (wav mp4 mov gif) do (
    git -C "%targetPath%" lfs track "*.%%E"
    if errorlevel 1 (
        echo [ERROR] Failed to configure Git LFS tracking for %%E files in !targetPath!
        exit /b 1
    )
)

call :RunLfs Configure

echo Pulling Git LFS objects in: %targetPath%
call :RunLfs Download

echo Staging changes in: %targetPath%
git -C "%targetPath%" add .
if errorlevel 1 (
    echo [ERROR] git add failed for !targetPath!
    exit /b 1
)

git -C "%targetPath%" diff --cached --quiet
if errorlevel 1 (
    set "commitMessage=Sync %projectRelativePath% files %date% %time%"
    echo Committing changes: !commitMessage!
    git -C "%targetPath%" commit -m "!commitMessage!"
    if errorlevel 1 (
        echo [ERROR] git commit failed for !targetPath!
        exit /b 1
    )
) else (
    echo No local changes to commit in: !targetPath!
)

echo Uploading Git LFS objects in: %targetPath%
call :RunLfs Upload

rem LFS was handled above; --no-verify stops its pre-push hook from blocking the commits
echo Pushing changes in: %targetPath%
git -C "%targetPath%" push --no-verify -u origin HEAD
if errorlevel 1 (
    echo [ERROR] git push failed for !targetPath!
    exit /b 1
)

if defined lfsPending (
    echo.
    echo [WARNING] Commits were pushed, but LFS files did not fully sync for !projectRelativePath!.
    echo [WARNING] Sync this project again to retry. Other machines will not get those files until then.
    echo.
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

:StrLen
setlocal EnableDelayedExpansion
set "s=!%~2!"
set /a len=0
:StrLenLoop
if defined s (
    set "s=!s:~1!"
    set /a len+=1
    goto :StrLenLoop
)
endlocal & set "%~1=%len%"
exit /b 0
