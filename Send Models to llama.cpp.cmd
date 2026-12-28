@echo off
rem Gives every finished model that llama.cpp can open to llama.cpp. Run it on any day.
where pwsh >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 is needed. Install it with:  winget install --id Microsoft.PowerShell --source winget
  pause
  exit /b 1
)
echo Looking through your downloads.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Get-AIModels.ps1" -Llama update %*
pause
