@echo off
rem Double-click to run both win-tweaks scripts as administrator.
rem Uses the Windows PowerShell that ships with Windows; nothing to install.

set "WT_SELF=%~f0"
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"

fltmc >nul 2>&1 || (
    echo Asking for administrator permission...
    "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:WT_SELF -Verb RunAs"
    exit /b
)

title win-tweaks

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0disable_setup_prompts.ps1"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0remove_microsoft_bloat.ps1"

echo.
echo All done. Restart the PC to finish the cleanup.
pause
