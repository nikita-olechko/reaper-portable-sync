@echo off
setlocal EnableExtensions DisableDelayedExpansion

if "%~1"=="/?" goto :usage
if /I "%~1"=="-h" goto :usage
if /I "%~1"=="--help" goto :usage

set "RepoPath=%~1"
if not defined RepoPath set "RepoPath=."

set "MinSizeGB=%~2"
if not defined MinSizeGB set "MinSizeGB=2"

set "scriptDir=%~dp0"
set "psScript=%scriptDir%add-large-to-gitignore.ps1"

if not exist "%psScript%" (
    echo [ERROR] Required script not found: "%psScript%"
    call :WaitForExit
    exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%psScript%" -RepoPath "%RepoPath%" -MinSizeGB %MinSizeGB%

if errorlevel 1 (
    call :WaitForExit
    exit /b 1
)

call :WaitForExit
exit /b 0

:usage
echo Usage:
echo   add-large-to-gitignore.bat [RepoPath] [MinSizeGB]
echo.
echo Examples:
echo   add-large-to-gitignore.bat
echo   add-large-to-gitignore.bat "C:\REAPER\Projects\reaper-projects-my-song"
echo   add-large-to-gitignore.bat . 2
call :WaitForExit
exit /b 0

:WaitForExit
echo.
pause
exit /b 0
