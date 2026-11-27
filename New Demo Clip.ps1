$ErrorActionPreference = 'Stop'
$ffmpeg = (Get-Command ffmpeg -ErrorAction Stop).Source
$artifactFolder = Join-Path $PSScriptRoot 'artifacts'
New-Item -Path $artifactFolder -ItemType Directory -Force | Out-Null
$captionFile = Join-Path $artifactFolder "captions-$([Guid]::NewGuid().ToString('N')).srt"
$clip = Join-Path $artifactFolder 'Spectrum Study.mkv'
$gradient = 'gradients=s=1280x720:r=30:d=24:c0=0x13142c:c1=0x365e94:c2=0xe2c9a8:c3=0x395576:n=4:x0=230:y0=135:x1=1040:y1=610:speed=0.025:type=radial'

try {
    @'
1
00:00:02,000 --> 00:00:06,000
Selectable subtitle track

2
00:00:10,000 --> 00:00:14,000
The controls fade over the video.
'@ | Set-Content -LiteralPath $captionFile -Encoding ASCII
    $encodeArgs = @(
        '-y', '-nostdin', '-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i', $gradient,
        '-f', 'lavfi', '-i', 'sine=f=293.66:r=48000:d=24',
        '-f', 'lavfi', '-i', 'sine=f=440:r=48000:d=24',
        '-i', $captionFile, '-map', '0:v', '-map', '1:a', '-map', '2:a', '-map', '3:s',
        '-filter:a', 'volume=0.15', '-c:v', 'libx264', '-preset', 'fast', '-crf', '19',
        '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '96k', '-c:s', 'srt',
        '-metadata:s:a:0', 'title=Low tone', '-metadata:s:a:0', 'language=eng',
        '-metadata:s:a:1', 'title=High tone', '-metadata:s:a:1', 'language=jpn',
        '-metadata:s:s:0', 'title=Demo captions', '-metadata:s:s:0', 'language=eng',
        '-disposition:s:0', '0', '-t', '24', $clip
    )
    & $ffmpeg @encodeArgs
    if ($LASTEXITCODE -ne 0) { throw "FFmpeg failed with exit code $LASTEXITCODE." }
    Write-Output "Generated $clip"
} finally {
    if (Test-Path -LiteralPath $captionFile) { Remove-Item -LiteralPath $captionFile }
}
