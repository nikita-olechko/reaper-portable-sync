@echo off
rem Stand-in for the GitHub CLI that keeps bare repositories in %GH_STUB_ROOT%.
rem Supports: --version, repo view <name> [--json url ...], repo create <name> ...
if "%~1"=="--version" (
    echo gh version 0.0.0
    exit /b 0
)
if "%~2"=="view" goto :view
if "%~2"=="create" (
    git init --bare --quiet --initial-branch=main "%GH_STUB_ROOT%\%~3.git"
    rem GitHub serves a repository with and without the .git suffix
    mklink /J "%GH_STUB_ROOT%\%~3" "%GH_STUB_ROOT%\%~3.git" >nul
    exit /b
)
exit /b 2

:view
if not exist "%GH_STUB_ROOT%\%~3.git" goto :missing
echo file:///%GH_STUB_ROOT:\=/%/%~3
exit /b 0

rem A plain "exit /b 1" is reported as success when run through cmd /c
:missing
cmd /c exit 1
