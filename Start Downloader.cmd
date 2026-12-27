@echo off
where pwsh >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 is needed. Install it with:  winget install --id Microsoft.PowerShell --source winget
  pause
  exit /b 1
)
echo Starting the AI Model Downloader. This can take a minute.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Get-AIModels.ps1" %*
if errorlevel 1 pause
