@echo off
setlocal
if not exist "%~dp0runtime\mpv.exe" (
    echo The local mpv runtime is missing. Run Install Runtime.ps1 first.
    pause
    exit /b 1
)
start "" "%~dp0runtime\mpv.exe" "--config-dir=%~dp0config" -- %*
