@echo off
setlocal
if not exist "%~dp0runtime\mpv.exe" (
    echo The local mpv runtime is missing. Run Install Runtime.ps1 first.
    pause
    exit /b 1
)
if not exist "%~dp0artifacts\FrameNook.exe" (
    powershell.exe -NoProfile -File "%~dp0Build Release.ps1" -LauncherOnly
    if errorlevel 1 exit /b 1
)
start "" "%~dp0artifacts\FrameNook.exe" %*
