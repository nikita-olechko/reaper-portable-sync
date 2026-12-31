@echo off
rem Sets the console title and brings the window to the foreground.
rem Usage: call focus-window.bat "Window title"

title %~1
powershell -NoProfile -Command "[void](New-Object -ComObject WScript.Shell).AppActivate('%~1')" <nul >nul 2>&1
exit /b 0
