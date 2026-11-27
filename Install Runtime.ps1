$ErrorActionPreference = 'Stop'
$release = 'v0.42.0'
$archiveName = "mpv-$release-x86_64-w64-mingw32-full.zip"
$archive = Join-Path $PSScriptRoot $archiveName
$runtime = Join-Path $PSScriptRoot 'runtime'
$sha256 = 'c7d4ff6a67dd33659f71d81efa56335fea2213c7522fd67235f3abf0d9ea1dbd'

try {
    Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/mpv-player/mpv/releases/download/$release/$archiveName" -OutFile $archive
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $sha256) {
        throw 'The mpv archive did not match the pinned SHA-256.'
    }
    Expand-Archive -LiteralPath $archive -DestinationPath $runtime -Force
    Write-Output "Installed mpv $release in $runtime"
} finally {
    if (Test-Path -LiteralPath $archive) {
        Remove-Item -LiteralPath $archive
    }
}
