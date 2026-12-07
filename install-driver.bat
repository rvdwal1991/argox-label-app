@echo off
REM Start install-driver.ps1 als beheerder. Voorbeeld: install-driver.bat -DriverPath C:\Downloads\argox.zip
cd /d "%~dp0"
net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process cmd -Verb RunAs -ArgumentList '/k cd /d \"%~dp0\" && \"%~f0\" %*'"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-driver.ps1" %*
pause
