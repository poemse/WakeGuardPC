@echo off
chcp 65001 >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Create-Shortcut.ps1" -RebuildIcon
echo.
pause
