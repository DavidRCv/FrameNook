@echo off
if not exist "%~dp0artifacts\Spectrum Study.mkv" (
    echo Generate the sample video with New Demo Clip.ps1 first.
    pause
    exit /b 1
)
call "%~dp0Open Player.cmd" "%~dp0artifacts\Spectrum Study.mkv"
