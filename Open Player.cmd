@echo off
setlocal
if not exist "%~dp0runtime\mpv.exe" (
    echo The local mpv runtime is missing. Run Install Runtime.ps1 first.
    pause
    exit /b 1
)
if exist "%~dp0artifacts\FrameNook.exe" if exist "%~dp0runtime\FrameNook.exe" goto launch
where.exe /q pwsh.exe
if errorlevel 1 (
    set "PSModulePath="
    powershell.exe -NoProfile -File "%~dp0Build Release.ps1" -LauncherOnly
) else (
    pwsh.exe -NoProfile -File "%~dp0Build Release.ps1" -LauncherOnly
)
if errorlevel 1 exit /b 1
:launch
start "" "%~dp0artifacts\FrameNook.exe" %*
