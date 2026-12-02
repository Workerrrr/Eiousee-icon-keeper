@echo off
rem  IconKeeper - restore the newest saved desktop icon layout
rem  (no explorer restart, no black screen)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0IconKeeper.ps1" -Action Restore
echo.
pause
