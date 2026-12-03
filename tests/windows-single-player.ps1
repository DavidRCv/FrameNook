param(
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][string]$Scratch
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class FrameNookTestWindow {
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr window, int mode);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindow(string windowClass, string title);
}
'@

if ([FrameNookTestWindow]::FindWindow('FrameNook.Broker.5c2a6a52-5d4f-454b-b0f2-a20a82b9ef7a', $null) -ne 0) {
    throw 'Close FrameNook before running this test so the sample clips go to the disposable player.'
}

function Wait-Until([scriptblock]$Check, [string]$Description) {
    $deadline = [DateTime]::UtcNow.AddSeconds(16)
    do {
        $value = & $Check
        if ($value) { return $value }
        Start-Sleep -Milliseconds 60
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "Timed out waiting for $Description."
}

$archivePath = (Resolve-Path -LiteralPath $Archive).Path
$scratchPath = (Resolve-Path -LiteralPath $Scratch).Path
$trial = Join-Path $scratchPath ('one-player-' + [guid]::NewGuid().ToString('N'))
$first = Join-Path $trial 'First Copy'
$second = Join-Path $trial 'Second Copy'
$fixtures = Join-Path $trial 'Videos 100%'
New-Item -ItemType Directory -Path $fixtures -Force | Out-Null
Expand-Archive -LiteralPath $archivePath -DestinationPath $first
Expand-Archive -LiteralPath $archivePath -DestinationPath $second
$first = (Get-ChildItem -LiteralPath $first -Directory | Select-Object -First 1).FullName
$second = (Get-ChildItem -LiteralPath $second -Directory | Select-Object -First 1).FullName
$enginePaths = @( (Join-Path $first 'runtime\FrameNook.exe'), (Join-Path $second 'runtime\FrameNook.exe') )
$firstExe = Join-Path $first 'FrameNook.exe'
$secondExe = Join-Path $second 'FrameNook.exe'
$logPath = Join-Path $trial 'plays.txt'
$actionPath = Join-Path $trial 'action.txt'
$names = @('Episode 2.mkv', ("Episode 10 & caf" + [char]0xe9 + ' 100%.mkv'), 'Episode 20.mkv')
$ffmpeg = (Get-Command ffmpeg.exe).Source
$inputOptions = @('-f', 'lavfi', '-i', 'color=green:size=320x180:rate=12:d=30')
& $ffmpeg -hide_banner -loglevel error @inputOptions -an -c:v libx264 -threads 1 -preset ultrafast (Join-Path $fixtures $names[0])
if ($LASTEXITCODE -ne 0) { throw 'Could not generate the test video.' }
Copy-Item -LiteralPath (Join-Path $fixtures $names[0]) -Destination (Join-Path $fixtures $names[1])
Copy-Item -LiteralPath (Join-Path $fixtures $names[0]) -Destination (Join-Path $fixtures $names[2])
'ignored' | Set-Content -LiteralPath (Join-Path $fixtures 'Episode 4.txt')

$probe = @'
local mp = require("mp")

local function write(line)
    local file = assert(io.open(os.getenv("FRAMENOOK_TEST_LOG"), "ab"))
    file:write(line .. "\n")
    file:close()
end

mp.register_event("file-loaded", function() write("loaded " .. mp.get_property("filename")) end)
mp.register_event("end-file", function(event) if event.reason == "eof" then write("eof") end end)

local previous
mp.add_periodic_timer(0.1, function()
    local marker = io.open(os.getenv("FRAMENOOK_TEST_ACTION"), "rb")
    if not marker then return end
    local action = marker:read("*a"):match("%a+")
    marker:close()
    if not action or action == previous then return end
    previous = action
    if action == "seed" then
        mp.commandv("seek", "12", "absolute", "exact")
        mp.add_timeout(0.6, function()
            if mp.get_property_number("time-pos", 0) >= 12 then write("resume position seeded") end
        end)
    elseif action == "eof" then
        mp.commandv("seek", "99.5", "absolute-percent", "exact")
    elseif action == "browse" then
        mp.commandv("keypress", "b")
        mp.add_timeout(0.5, function()
            mp.commandv("keypress", "DOWN")
            mp.add_timeout(0.15, function() mp.commandv("keypress", "ENTER") end)
        end)
    elseif action == "resume" then
        if not mp.get_property_native("pause", false) then return end
        mp.commandv("keypress", "ENTER")
        mp.add_timeout(0.6, function()
            local time = mp.get_property_number("time-pos", 0)
            if not mp.get_property_native("pause", true) and time >= 12 and time < 20 then
                write("resumed after switching videos")
            end
        end)
    elseif action == "quit" then
        mp.command("quit")
    end
end)
'@
foreach ($folder in @($first, $second)) {
    $probe | Set-Content -LiteralPath (Join-Path $folder 'config\scripts\package-probe.lua') -Encoding ascii
}

function Test-Log([string]$Line) {
    if (Test-Path -LiteralPath $logPath) {
        return [IO.File]::ReadAllLines($logPath, [Text.Encoding]::UTF8) -contains $Line
    }
    return $false
}

function Find-TestEngine {
    Get-Process FrameNook -ErrorAction SilentlyContinue | Where-Object { $_.Path -in $enginePaths }
}

function Start-Player([string]$Executable, [string]$Video) {
    $launch = @{
        FilePath = $Executable
        WorkingDirectory = $fixtures
        WindowStyle = 'Hidden'
        PassThru = $true
    }
    if ($Video) { $launch.ArgumentList = ('"' + $Video + '"') }
    Start-Process @launch
}

function Confirm-Forwarded($Process) {
    if (!$Process.WaitForExit(16000) -or $Process.ExitCode -ne 0) {
        throw 'The secondary launcher failed to exit successfully.'
    }
}

$owners = @()
$env:FRAMENOOK_TEST_LOG = $logPath
$env:FRAMENOOK_TEST_ACTION = $actionPath
try {
    $owner = Start-Player $firstExe $names[0]
    $owners += $owner
    Wait-Until { Test-Log "loaded $($names[0])" } 'the first video' | Out-Null
    $engine = Wait-Until { Find-TestEngine | Where-Object MainWindowHandle -NE 0 } 'one native playback window'
    if (@($engine).Count -ne 1) { throw 'Multiple playback windows appeared.' }
    $initialId = $engine.Id
    $initialWindow = $engine.MainWindowHandle

    [FrameNookTestWindow]::ShowWindowAsync($initialWindow, 6) | Out-Null
    Wait-Until { [FrameNookTestWindow]::IsIconic($initialWindow) } 'the fixture window to minimize' | Out-Null
    $empty = Start-Player $secondExe ''
    $owners += $empty
    Confirm-Forwarded $empty
    Wait-Until { ![FrameNookTestWindow]::IsIconic($initialWindow) } 'the existing window to restore' | Out-Null
    if (@(Get-Content -LiteralPath $logPath).Count -ne 1) {
        throw 'Reopening without a file interrupted playback.'
    }
    'PASS opening without a file restored the existing minimized window'

    'seed' | Set-Content -LiteralPath $actionPath -Encoding ascii
    Wait-Until { Test-Log 'resume position seeded' } 'the first video to reach the saved position' | Out-Null
    $forwarded = Start-Player $secondExe $names[1]
    $owners += $forwarded
    Confirm-Forwarded $forwarded
    Wait-Until { Test-Log "loaded $($names[1])" } 'the forwarded relative Unicode path' | Out-Null
    $active = @(Find-TestEngine)
    if ($active.Count -ne 1 -or $active[0].Id -ne $initialId -or
        $active[0].MainWindowHandle -ne $initialWindow) { throw 'The new video used a different player.' }
    'PASS opening another package copy reused the original window and engine'

    'eof' | Set-Content -LiteralPath $actionPath -Encoding ascii
    Wait-Until { Test-Log 'eof' } 'the end of the forwarded video' | Out-Null
    'browse' | Set-Content -LiteralPath $actionPath -Encoding ascii
    Wait-Until { Test-Log "loaded $($names[2])" } 'selection from the episode picker after EOF' | Out-Null
    'PASS keyboard picker selected Episode 20 after Episode 10 finished'

    $reopened = Start-Player $secondExe $names[0]
    $owners += $reopened
    Confirm-Forwarded $reopened
    Wait-Until {
        @([IO.File]::ReadAllLines($logPath, [Text.Encoding]::UTF8) |
            Where-Object { $_ -eq "loaded $($names[0])" }).Count -eq 2
    } 'the first video to reopen' | Out-Null
    Start-Sleep -Milliseconds 350
    'resume' | Set-Content -LiteralPath $actionPath -Encoding ascii
    Wait-Until { Test-Log 'resumed after switching videos' } 'the resume prompt to restore playback' | Out-Null
    'PASS switching videos retained the existing resume workflow'

    'quit' | Set-Content -LiteralPath $actionPath -Encoding ascii
    if (!$owner.WaitForExit(12000)) { throw 'The owner did not exit when playback closed.' }
    if (Find-TestEngine) { throw 'The engine survived normal playback close.' }
    Set-Content -LiteralPath $actionPath -Value '' -Encoding ascii

    $left = Start-Player $firstExe $names[0]
    $right = Start-Player $secondExe $names[1]
    $owners += @($left, $right)
    Wait-Until { $left.HasExited -xor $right.HasExited } 'one of two near-simultaneous launchers to yield' | Out-Null
    $winner = if ($left.HasExited) { $right } else { $left }
    $loser = if ($left.HasExited) { $left } else { $right }
    Confirm-Forwarded $loser
    $active = @(Find-TestEngine)
    if ($active.Count -ne 1 -or $active[0].Id -eq $initialId) {
        throw 'Concurrent startup did not settle on exactly one new engine.'
    }
    'PASS near-simultaneous launches produced one engine'
    Stop-Process -Id $winner.Id
    Wait-Until { !(Find-TestEngine) } 'the owner job to end the engine' | Out-Null
    'PASS forced owner termination cleaned up the remaining engine'
} finally {
    foreach ($process in $owners) {
        if (!$process.HasExited) { Stop-Process -Id $process.Id }
    }
    $env:FRAMENOOK_TEST_LOG = $null
    $env:FRAMENOOK_TEST_ACTION = $null
}
