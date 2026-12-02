@echo off
rem  IconKeeper - save the current desktop icon layout
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0IconKeeper.ps1" -Action Save
echo.
pause
