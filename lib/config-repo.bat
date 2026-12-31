@echo off
rem Pulls or pushes the config folder when it is a git repository with an origin remote.
rem Usage: call config-repo.bat pull
rem        call config-repo.bat push "Commit message"

setlocal EnableExtensions DisableDelayedExpansion
for %%C in ("%~dp0..\config") do set "configDir=%%~fC"

if not exist "%configDir%\.git" (
    echo [INFO] The config folder is not a git repository - mappings stay on this machine.
    exit /b 0
)
git -C "%configDir%" remote get-url origin >nul 2>&1
if errorlevel 1 (
    echo [INFO] The config repository has no origin remote - mappings stay on this machine.
    exit /b 0
)

if /i "%~1"=="pull" goto :pull
if /i "%~1"=="push" goto :push
echo [ERROR] Unknown config-repo action: %~1
exit /b 1

:pull
echo Pulling latest config in: %configDir%
git -C "%configDir%" pull --rebase --autostash
if errorlevel 1 (
    echo [ERROR] git pull failed for the config repository: "%configDir%"
    exit /b 1
)
exit /b 0

:push
git -C "%configDir%" add .
if errorlevel 1 (
    echo [ERROR] git add failed for the config repository: "%configDir%"
    exit /b 1
)

git -C "%configDir%" diff --cached --quiet
if errorlevel 1 (
    echo Committing config changes: "%~2"
    git -C "%configDir%" commit -m "%~2"
    if errorlevel 1 (
        echo [ERROR] git commit failed for the config repository: "%configDir%"
        exit /b 1
    )
)

git -C "%configDir%" push
if errorlevel 1 (
    echo [ERROR] git push failed for the config repository: "%configDir%"
    exit /b 1
)
exit /b 0
