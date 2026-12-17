@echo off
title KAKNNEA - starting web apps
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0serve_apps.ps1"
echo.
echo Server stopped. Press any key to close this window.
pause >nul
