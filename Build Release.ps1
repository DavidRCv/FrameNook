param([switch]$LauncherOnly)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$version = '1.0.7'
$name = "FrameNook-$version-win-x64"
$release = Join-Path $PSScriptRoot 'release'
$folder = Join-Path $release $name
$archive = "$folder.zip"
if (!$LauncherOnly -and ((Test-Path -LiteralPath $folder) -or (Test-Path -LiteralPath $archive))) {
    throw "Move the existing $name release before rebuilding."
}

$runtime = Join-Path $PSScriptRoot 'runtime'
$runtimeHash = 'DD3E3ADB8987BF88FC26D5F7D9CF9B5B096980F86B63698C3B1E2F34C654FE3B'
if ((Get-FileHash -LiteralPath (Join-Path $runtime 'mpv.exe') -Algorithm SHA256).Hash -ne $runtimeHash) {
    throw 'Run Install Runtime.ps1 to install the pinned mpv runtime.'
}

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$studio = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $studio) { throw 'Install the Visual Studio C++ x64 build tools and Windows SDK.' }

$build = Join-Path $release ('.build-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $build -Force | Out-Null
$launcherSources = 'FrameNook.cpp', 'FrameNook.rc', 'BrandRuntime.cpp' |
    ForEach-Object { Join-Path $PSScriptRoot "launcher\$_" }
Copy-Item -LiteralPath $launcherSources -Destination $build
& (Join-Path $PSScriptRoot 'launcher\New-Icon.ps1') -Path (Join-Path $build 'FrameNook.ico')
$existingVcVars = $env:FRAMENOOK_VCVARS
$env:FRAMENOOK_VCVARS = Join-Path $studio 'VC\Auxiliary\Build\vcvars64.bat'
Push-Location -LiteralPath $build
try {
    & cmd.exe /d /c 'call "%FRAMENOOK_VCVARS%" && rc.exe /nologo FrameNook.rc && cl.exe /nologo /std:c++17 /EHsc /W4 /WX /O2 /MT FrameNook.cpp FrameNook.res /link /SUBSYSTEM:WINDOWS /Brepro User32.lib Shell32.lib Ole32.lib && cl.exe /nologo /std:c++17 /EHsc /W4 /WX /O2 /MT BrandRuntime.cpp'
    if ($LASTEXITCODE -ne 0) { throw "Windows launcher build failed ($LASTEXITCODE)." }
} finally {
    Pop-Location
    $env:FRAMENOOK_VCVARS = $existingVcVars
}

$launcher = Join-Path $build 'FrameNook.exe'
$engine = Join-Path $build 'FrameNookEngine.exe'
# Use a writable temporary directory for Windows resource updates.
$temporaryEngine = [IO.Path]::GetTempFileName()
try {
    Copy-Item -LiteralPath (Join-Path $runtime 'mpv.exe') -Destination $temporaryEngine -Force
    & (Join-Path $build 'BrandRuntime.exe') $launcher $temporaryEngine
    if ($LASTEXITCODE -ne 0) { throw "Playback engine branding failed ($LASTEXITCODE)." }
    Move-Item -LiteralPath $temporaryEngine -Destination $engine
} finally {
    if (Test-Path -LiteralPath $temporaryEngine) {
        Remove-Item -LiteralPath $temporaryEngine
    }
}

if ($LauncherOnly) {
    $artifacts = Join-Path $PSScriptRoot 'artifacts'
    New-Item -ItemType Directory -Path $artifacts -Force | Out-Null
    Copy-Item -LiteralPath $engine -Destination (Join-Path $runtime 'FrameNook.exe')
    Copy-Item -LiteralPath $launcher -Destination $artifacts
    return
}

$package = Join-Path $build $name
$packageConfig = Join-Path $package 'config'
$packageRuntime = Join-Path $package 'runtime'
New-Item -ItemType Directory -Path $packageConfig, $packageRuntime -Force | Out-Null
Copy-Item -LiteralPath $launcher, (Join-Path $PSScriptRoot 'launcher\Start Here.txt') -Destination $package
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'config\mpv.conf'), (Join-Path $PSScriptRoot 'config\input.conf') -Destination $packageConfig
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'config\scripts') -Destination $packageConfig -Recurse
Copy-Item -LiteralPath $engine -Destination (Join-Path $packageRuntime 'FrameNook.exe')
Copy-Item -LiteralPath (Join-Path $runtime 'LICENSE.GPL') -Destination $packageRuntime
$stagedArchive = Join-Path $build "$name.zip"
Compress-Archive -LiteralPath $package -DestinationPath $stagedArchive
Move-Item -LiteralPath $package -Destination $folder
Move-Item -LiteralPath $stagedArchive -Destination $archive
Get-FileHash -LiteralPath $archive -Algorithm SHA256
