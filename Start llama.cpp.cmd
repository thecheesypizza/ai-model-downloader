@echo off
rem Updates the model list, starts llama.cpp with it and opens its chat page.
where pwsh >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 is needed. Install it with:  winget install --id Microsoft.PowerShell --source winget
  pause
  exit /b 1
)
echo Updating the model list and starting llama.cpp.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Get-AIModels.ps1" -Llama start %*
if errorlevel 1 pause
