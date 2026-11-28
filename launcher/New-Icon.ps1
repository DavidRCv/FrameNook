param([Parameter(Mandatory)][string]$Path)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$background = [Drawing.Drawing2D.GraphicsPath]::new()
foreach ($corner in @(@(3,3,180), @(39,3,270), @(39,39,0), @(3,39,90))) {
    $background.AddArc($corner[0], $corner[1], 22, 22, $corner[2], 90)
}
$background.CloseFigure()
$points = [Drawing.PointF[]]@(
    [Drawing.PointF]::new(28,21), [Drawing.PointF]::new(28,43), [Drawing.PointF]::new(45,32)
)
$gradient = [Drawing.Drawing2D.LinearGradientBrush]::new(
    [Drawing.RectangleF]::new(3,3,58,58),
    [Drawing.ColorTranslator]::FromHtml('#303D55'),
    [Drawing.ColorTranslator]::FromHtml('#151A25'), 55.0
)
$frame = [Drawing.Pen]::new([Drawing.ColorTranslator]::FromHtml('#B2C3E5'), 4.0)
$frame.StartCap = $frame.EndCap = [Drawing.Drawing2D.LineCap]::Round
$play = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#FFDFD8'))
$sizes = @(16, 24, 32, 48, 64, 128, 256)
$images = [Collections.Generic.List[byte[]]]::new()

try {
    foreach ($size in $sizes) {
        $bitmap = [Drawing.Bitmap]::new($size, $size, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $canvas = [Drawing.Graphics]::FromImage($bitmap)
        $stream = [IO.MemoryStream]::new()
        try {
            $canvas.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $canvas.ScaleTransform($size / 64.0, $size / 64.0)
            $canvas.FillPath($gradient, $background)
            $canvas.DrawLines($frame, [Drawing.PointF[]]@(
                [Drawing.PointF]::new(15,28), [Drawing.PointF]::new(15,16), [Drawing.PointF]::new(27,16)
            ))
            $canvas.DrawLines($frame, [Drawing.PointF[]]@(
                [Drawing.PointF]::new(49,36), [Drawing.PointF]::new(49,48), [Drawing.PointF]::new(37,48)
            ))
            $canvas.FillPolygon($play, $points)
            $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
            $images.Add($stream.ToArray())
        } finally {
            $stream.Dispose()
            $canvas.Dispose()
            $bitmap.Dispose()
        }
    }
} finally {
    $play.Dispose()
    $frame.Dispose()
    $gradient.Dispose()
    $background.Dispose()
}

# The Windows ICO directory stores one PNG for each requested display size.
$file = [IO.BinaryWriter]::new([IO.File]::Create($Path))
try {
    $file.Write([uint16]0)
    $file.Write([uint16]1)
    $file.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $dimension = [byte]($sizes[$i] % 256)
        $file.Write($dimension)
        $file.Write($dimension)
        $file.Write([uint16]0)
        $file.Write([uint16]1)
        $file.Write([uint16]32)
        $file.Write([uint32]$images[$i].Length)
        $file.Write([uint32]$offset)
        $offset += $images[$i].Length
    }
    foreach ($image in $images) { $file.Write($image) }
} finally {
    $file.Dispose()
}
