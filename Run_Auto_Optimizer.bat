@echo off
setlocal
cd /d "%~dp0"
title Game Assistant - PC Auto Optimizer
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0AutoOptimize.ps1"
if errorlevel 1 (
  echo.
  echo The optimizer exited with an error. See the log under %%LOCALAPPDATA%%\GameAssistant\PCOptimizer\Logs
  pause
)
endlocal
