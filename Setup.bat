@echo off
REM Eenmalige installatie: driver, printer en snelkoppeling. Dubbelklik, of: Setup.bat -Port USB001
cd /d "%~dp0"
net session >nul 2>&1
if errorlevel 1 (
  echo Beheerdersrechten nodig, even bevestigen...
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup.ps1" %*
echo.
pause
