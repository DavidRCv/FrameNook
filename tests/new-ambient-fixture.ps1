param([Parameter(Mandatory)][string]$Scratch)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$target = (Resolve-Path -LiteralPath $Scratch).Path
$bounds = [Drawing.Rectangle]::new(0, 0, 1280, 720)

function Fill-Oval($canvas, [string]$color, [int]$x, [int]$y, [int]$width, [int]$height) {
    $brush = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml($color))
    try { $canvas.FillEllipse($brush, $x, $y, $width, $height) }
    finally { $brush.Dispose() }
}

function New-Scene([string]$path, [int]$phase) {
    $bitmap = [Drawing.Bitmap]::new($bounds.Width, $bounds.Height)
    $canvas = [Drawing.Graphics]::FromImage($bitmap)
    $canvas.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $sky = @('#163886', '#552875')[$phase]
    $water = @('#0878A8', '#9F4276')[$phase]
    $gradient = [Drawing.Drawing2D.LinearGradientBrush]::new($bounds,
        [Drawing.ColorTranslator]::FromHtml($sky), [Drawing.ColorTranslator]::FromHtml($water), [single]90)
    try {
        $canvas.FillRectangle($gradient, $bounds)
        $cream = @('#F9EEE3', '#EFBDFF')[$phase]
        $gold = @('#FFD876', '#8CF1E8')[$phase]
        Fill-Oval $canvas $cream (72 + 30 * $phase) 63 212 83
        Fill-Oval $canvas $cream (117 + 30 * $phase) 37 101 97
        Fill-Oval $canvas $cream 1030 (88 + 37 * $phase) 192 79
        Fill-Oval $canvas $cream 1093 (65 + 37 * $phase) 104 97
        Fill-Oval $canvas $gold 1095 260 147 110
        Fill-Oval $canvas '#B1E8EA' 12 350 239 58
        Fill-Oval $canvas '#C8F6F2' 73 334 117 69
        Fill-Oval $canvas '#78BCC4' 0 570 310 55
        Fill-Oval $canvas $gold 992 570 282 79
        Fill-Oval $canvas '#4F9AAE' 75 644 220 19
        Fill-Oval $canvas '#264785' 420 513 442 51
        Fill-Oval $canvas '#192748' 578 475 130 59
        Fill-Oval $canvas $cream 626 462 15 20

        # Small distant clouds and reflections give the projection detail between the landmarks.
        foreach ($i in 0..19) {
            $x = (29 + 317 * $i) % 1240
            $y = 420 + (($i * 47) % 52)
            Fill-Oval $canvas '#AEDBE5' $x $y (22 + ($i % 5) * 12) (6 + $i % 6)
            Fill-Oval $canvas '#457CAB' $x ($y + 68) (30 + ($i % 5) * 13) 4
        }
        $bitmap.Save($path, [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $gradient.Dispose()
        $canvas.Dispose()
        $bitmap.Dispose()
    }
}

$first = Join-Path $target 'ambient-first.png'
$second = Join-Path $target 'ambient-second.png'
$clip = Join-Path $target 'Ambient projection.mkv'
New-Scene $first 0
New-Scene $second 1
& ffmpeg -hide_banner -loglevel error -nostdin -y -loop 1 -framerate 30 -t 8 -i $first `
    -loop 1 -framerate 30 -t 8 -i $second -filter_complex '[0:v][1:v]concat=n=2:v=1:a=0' `
    -c:v libx264 -preset veryfast -crf 13 -pix_fmt yuv420p $clip
if ($LASTEXITCODE -ne 0) { throw 'Could not encode the Ambient projection fixture.' }
Get-Item -LiteralPath $clip
