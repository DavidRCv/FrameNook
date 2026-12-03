param(
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][string]$Scratch
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class FrameNookBrandingWindow {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindow(string windowClass, IntPtr title);
    [DllImport("user32.dll", EntryPoint = "GetClassLongPtrW")]
    public static extern IntPtr GetClassIcon(IntPtr window, int index);
}
'@

function Get-IconPixels([Drawing.Icon]$Icon) {
    $bitmap = $Icon.ToBitmap()
    try {
        $pixels = [Collections.Generic.List[int]]::new()
        for ($row = 0; $row -lt $bitmap.Height; $row++) {
            for ($column = 0; $column -lt $bitmap.Width; $column++) {
                $pixels.Add($bitmap.GetPixel($column, $row).ToArgb())
            }
        }
        return "$($bitmap.Width)x$($bitmap.Height) $($pixels -join ',')"
    } finally {
        $bitmap.Dispose()
    }
}

if ([FrameNookBrandingWindow]::FindWindow('FrameNook.Broker.5c2a6a52-5d4f-454b-b0f2-a20a82b9ef7a', [IntPtr]::Zero) -ne [IntPtr]::Zero) {
    throw 'Close the running single-player copy before testing this ZIP.'
}

$trial = Join-Path (Resolve-Path -LiteralPath $Scratch).Path ('branding-' + [guid]::NewGuid().ToString('N'))
Expand-Archive -LiteralPath $Archive -DestinationPath $trial
$package = (Get-ChildItem -LiteralPath $trial -Directory | Select-Object -First 1).FullName
$launcher = Join-Path $package 'FrameNook.exe'
$engine = Join-Path $package 'runtime\FrameNook.exe'

foreach ($file in @($launcher, $engine)) {
    $version = (Get-Item -LiteralPath $file).VersionInfo
    if ($version.FileDescription -cne 'FrameNook' -or $version.ProductName -cne 'FrameNook' -or
        $version.OriginalFilename -cne 'FrameNook.exe') {
        throw "Incorrect Windows name on $file."
    }
}

$launcherIcon = [Drawing.Icon]::ExtractAssociatedIcon($launcher)
$engineIcon = [Drawing.Icon]::ExtractAssociatedIcon($engine)
try {
    $expected = Get-IconPixels $launcherIcon
    if ((Get-IconPixels $engineIcon) -cne $expected) {
        throw 'The packaged engine and launcher use different executable icons.'
    }
} finally {
    $launcherIcon.Dispose()
    $engineIcon.Dispose()
}
'PASS launcher and engine have the same Windows name and executable icon'

$started = Start-Process -FilePath $launcher -PassThru
$player = $null
try {
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    do {
        $player = Get-Process FrameNook -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -eq $engine } | Select-Object -First 1
        if ($player -and $player.MainWindowHandle -ne [IntPtr]::Zero) { break }
        Start-Sleep -Milliseconds 80
    } while ([DateTime]::UtcNow -lt $deadline)

    if (!$player -or $player.MainWindowHandle -eq [IntPtr]::Zero -or $player.MainWindowTitle -cne 'FrameNook') {
        throw 'The packaged FrameNook.exe engine did not open the FrameNook window.'
    }

    # The native mpv window class supplies the icon Windows uses for this window.
    $windowHandle = [FrameNookBrandingWindow]::GetClassIcon($player.MainWindowHandle, -14)
    if ($windowHandle -eq [IntPtr]::Zero) { throw 'The live FrameNook window has no class icon.' }
    $windowIcon = [Drawing.Icon]::FromHandle($windowHandle)
    try {
        if ((Get-IconPixels $windowIcon) -cne $expected) {
            throw 'The live FrameNook window uses a different icon from the launcher.'
        }
    } finally {
        $windowIcon.Dispose()
    }
    "PASS live FrameNook window belongs to the branded process and uses the launcher icon"
} finally {
    if ($player -and !$player.HasExited) {
        if (!$player.CloseMainWindow() -or !$player.WaitForExit(5000)) {
            Stop-Process -InputObject $player -Force
        }
    }
    if (!$started.WaitForExit(5000)) {
        Stop-Process -InputObject $started -Force
    }
}
