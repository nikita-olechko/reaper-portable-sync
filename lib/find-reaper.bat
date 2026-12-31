@echo off
rem Locates the REAPER resource folder that contains this repository.
rem Usage: call find-reaper.bat
rem Sets REAPER_ROOT and exits 0 when found. A REAPER_ROOT that is already set is used as is.

if defined REAPER_ROOT goto :check
for %%R in ("%~dp0..\..\..") do set "REAPER_ROOT=%%~fR"

:check
if exist "%REAPER_ROOT%\reaper.ini" exit /b 0
if exist "%REAPER_ROOT%\reaper.exe" exit /b 0

echo [ERROR] No REAPER install found at: %REAPER_ROOT%
echo [ERROR] Clone this repository into the Scripts folder of a REAPER install, or set REAPER_ROOT.
exit /b 1
