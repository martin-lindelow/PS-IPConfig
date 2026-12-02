# Creates PS-IPConfig.ico: a blue rounded square with "IP" and a network port.
# Every size is drawn separately so that the small ones stay sharp; below 32 px only "IP" is drawn.
# Run: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tools\New-Icon.ps1 [-PreviewFile preview.png]
[CmdletBinding()]
param(
    # Default: PS-IPConfig.ico in the repository root
    [string]$OutFile,
    # Optional PNG with all sizes side by side, to look at the result
    [string]$PreviewFile
)
$ErrorActionPreference = "Stop"
if (-not $OutFile) { $OutFile = Join-Path (Split-Path $PSScriptRoot) "PS-IPConfig.ico" }
Add-Type -AssemblyName System.Drawing

$Sizes = 16, 20, 24, 32, 40, 48, 64, 256
$Light = [Drawing.Color]::FromArgb(0, 120, 212)
$Dark = [Drawing.Color]::FromArgb(0, 60, 125)

# Adds a rounded rectangle to a path
function Add-RoundedRectangle {
    param($Path, [float]$X, [float]$Y, [float]$Width, [float]$Height, [float]$Radius)
    $d = $Radius * 2
    $Path.AddArc($X, $Y, $d, $d, 180, 90)
    $Path.AddArc($X + $Width - $d, $Y, $d, $d, 270, 90)
    $Path.AddArc($X + $Width - $d, $Y + $Height - $d, $d, $d, 0, 90)
    $Path.AddArc($X, $Y + $Height - $d, $d, $d, 90, 90)
    $Path.CloseFigure()
}

# Draws "IP" centered in the given area, as large as fits
function Add-Text {
    param($Graphics, [string]$Text, [float]$X, [float]$Y, [float]$Width, [float]$Height)
    $Path = New-Object Drawing.Drawing2D.GraphicsPath
    $Path.AddString($Text, (New-Object Drawing.FontFamily "Segoe UI"), [int][Drawing.FontStyle]::Bold, 100, (New-Object Drawing.PointF 0, 0), [Drawing.StringFormat]::GenericTypographic)
    $Bounds = $Path.GetBounds()
    $Scale = [math]::Min($Width / $Bounds.Width, $Height / $Bounds.Height)
    $Matrix = New-Object Drawing.Drawing2D.Matrix
    $Matrix.Translate($X + ($Width - $Bounds.Width * $Scale) / 2, $Y + ($Height - $Bounds.Height * $Scale) / 2)
    $Matrix.Scale($Scale, $Scale)
    $Matrix.Translate(-$Bounds.X, -$Bounds.Y)
    $Path.Transform($Matrix)
    $Graphics.FillPath([Drawing.Brushes]::White, $Path)
}

function New-IconImage {
    param([int]$Size)

    $Bitmap = New-Object Drawing.Bitmap $Size, $Size
    $G = [Drawing.Graphics]::FromImage($Bitmap)
    $G.SmoothingMode = "AntiAlias"
    $G.PixelOffsetMode = "HighQuality"
    $G.Clear([Drawing.Color]::Transparent)

    # Background: rounded square that fills almost the whole icon
    $Margin = if ($Size -le 24) { 0 } else { $Size / 32 }
    $Side = $Size - 2 * $Margin
    $Background = New-Object Drawing.Drawing2D.GraphicsPath
    Add-RoundedRectangle $Background $Margin $Margin $Side $Side ($Side * 0.2)
    $Rect = New-Object Drawing.RectangleF $Margin, $Margin, $Side, $Side
    $G.FillPath((New-Object Drawing.Drawing2D.LinearGradientBrush $Rect, $Light, $Dark, 90), $Background)

    if ($Size -lt 32) {
        # Small sizes: only "IP", as large as possible
        Add-Text $G "IP" ($Side * 0.14) ($Side * 0.2) ($Side * 0.72) ($Side * 0.6)
    }
    else {
        # "IP" in the upper part
        Add-Text $G "IP" ($Margin + $Side * 0.16) ($Margin + $Side * 0.1) ($Side * 0.68) ($Side * 0.4)

        # Network port (RJ45) in the lower part: white frame, dark opening with a tab at the bottom and gold contacts
        $PortWidth = $Side * 0.66; $PortHeight = $Side * 0.34
        $PortX = $Margin + ($Side - $PortWidth) / 2; $PortY = $Margin + $Side * 0.57
        $Frame = New-Object Drawing.Drawing2D.GraphicsPath
        Add-RoundedRectangle $Frame $PortX $PortY $PortWidth $PortHeight ($Side * 0.04)
        $G.FillPath([Drawing.Brushes]::White, $Frame)

        $Border = $Side * 0.055
        $HoleX = $PortX + $Border; $HoleY = $PortY + $Border
        $HoleWidth = $PortWidth - 2 * $Border; $HoleHeight = $PortHeight - 2 * $Border
        $G.FillRectangle((New-Object Drawing.SolidBrush $Dark), $HoleX, $HoleY, $HoleWidth, $HoleHeight)
        $TabWidth = $HoleWidth * 0.36
        $G.FillRectangle([Drawing.Brushes]::White, $HoleX + ($HoleWidth - $TabWidth) / 2, $HoleY + $HoleHeight * 0.62, $TabWidth, $HoleHeight * 0.38 + 1)

        # Contacts: fewer and wider in small sizes so they are still visible
        $Count = if ($Size -le 48) { 4 } else { 8 }
        $Gap = $HoleWidth / ($Count * 2 + 1)
        $Gold = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, 200, 40))
        for ($i = 0; $i -lt $Count; $i++) {
            $G.FillRectangle($Gold, $HoleX + $Gap * (1 + 2 * $i), $HoleY, $Gap, $HoleHeight * 0.45)
        }
    }
    $G.Dispose()
    return $Bitmap
}

# Writes the .ico file with one PNG image per size
$Images = foreach ($Size in $Sizes) {
    $Bitmap = New-IconImage $Size
    $Stream = New-Object IO.MemoryStream
    $Bitmap.Save($Stream, [Drawing.Imaging.ImageFormat]::Png)
    [PSCustomObject]@{ Size = $Size; Bitmap = $Bitmap; Data = $Stream.ToArray() }
}
$File = New-Object IO.MemoryStream
$Writer = New-Object IO.BinaryWriter $File
$Writer.Write([uint16]0); $Writer.Write([uint16]1); $Writer.Write([uint16]$Images.Count)
$Offset = 6 + 16 * $Images.Count
foreach ($Image in $Images) {
    $Dimension = if ($Image.Size -ge 256) { 0 } else { $Image.Size }
    $Writer.Write([byte]$Dimension); $Writer.Write([byte]$Dimension); $Writer.Write([byte]0); $Writer.Write([byte]0)
    $Writer.Write([uint16]1); $Writer.Write([uint16]32)
    $Writer.Write([uint32]$Image.Data.Length); $Writer.Write([uint32]$Offset)
    $Offset += $Image.Data.Length
}
foreach ($Image in $Images) { $Writer.Write($Image.Data) }
[IO.File]::WriteAllBytes($OutFile, $File.ToArray())
Write-Host "Created $OutFile"

if ($PreviewFile) {
    # Every size in natural size on a light and a dark background, and the 32 px one enlarged
    $Width = [int](($Sizes | Measure-Object -Sum).Sum + 20 * $Sizes.Count + 20)
    $Preview = New-Object Drawing.Bitmap $Width, 640
    $G = [Drawing.Graphics]::FromImage($Preview)
    $G.Clear([Drawing.Color]::White)
    $G.FillRectangle((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(32, 32, 32))), 0, 280, $Width, 280)
    $x = 20
    foreach ($Image in $Images) {
        $G.DrawImage($Image.Bitmap, $x, 10 + 256 - $Image.Size, $Image.Size, $Image.Size)
        $G.DrawImage($Image.Bitmap, $x, 290 + 256 - $Image.Size, $Image.Size, $Image.Size)
        $x += $Image.Size + 20
    }
    $G.InterpolationMode = "NearestNeighbor"
    $Small = ($Images | Where-Object Size -eq 32).Bitmap
    $G.DrawString("32 px enlarged 2x, 16 px enlarged 4x:", (New-Object Drawing.Font "Segoe UI", 10), [Drawing.Brushes]::Black, 20, 572)
    $G.DrawImage($Small, 280, 568, 64, 64)
    $G.DrawImage(($Images | Where-Object Size -eq 16).Bitmap, 360, 568, 64, 64)
    $Preview.Save($PreviewFile, [Drawing.Imaging.ImageFormat]::Png)
    Write-Host "Created $PreviewFile"
}
