@echo off
rem  IconKeeper - auto-backup scheduler setup
rem  Choose: daily at HH:mm / every N hours / remove, then it creates the task.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup-AutoBackup.ps1"
echo.
pause
