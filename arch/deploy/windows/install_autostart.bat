@echo off
REM Run this ONCE to make "Start Web Apps.bat" launch automatically every
REM time this Windows computer starts (adds a shortcut to the Startup
REM folder — the standard, built-in Windows mechanism, nothing extra to
REM install).
setlocal
set "TARGET=%~dp0..\Start Web Apps.bat"
set "STARTUP=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup"
set "SHORTCUT=%STARTUP%\KAKNNEA Web Apps.lnk"

powershell -NoProfile -Command ^
  "$s = (New-Object -ComObject WScript.Shell).CreateShortcut('%SHORTCUT%');" ^
  "$s.TargetPath = '%TARGET%';" ^
  "$s.WorkingDirectory = (Split-Path '%TARGET%');" ^
  "$s.WindowStyle = 7;" ^
  "$s.Save()"

if exist "%SHORTCUT%" (
    echo Done. "Start Web Apps.bat" will now run automatically at every login.
    echo To undo this, delete: "%SHORTCUT%"
) else (
    echo Something went wrong - the shortcut was not created.
)
pause
