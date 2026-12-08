Add-Type -AssemblyName System.Drawing

$root = "C:\Users\YiPei\Doubao\chats\2026-12-07\new-chat\mopet"
$assets = Join-Path $root "assets"
$CW = 1400
$CH = 1250

function Get-AlphaBounds($bmp) {
    $rect = New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $bmp.Height)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $bmp.UnlockBits($data)
    $minX = $bmp.Width; $minY = $bmp.Height; $maxX = -1; $maxY = -1
    for ($y = 0; $y -lt $bmp.Height; $y++) {
        $row = $y * $stride
        for ($x = 0; $x -lt $bmp.Width; $x++) {
            if ($bytes[$row + $x * 4 + 3] -ge 16) {
                if ($x -lt $minX) { $minX = $x }
                if ($x -gt $maxX) { $maxX = $x }
                if ($y -lt $minY) { $minY = $y }
                if ($y -gt $maxY) { $maxY = $y }
            }
        }
    }
    if ($maxX -lt 0) { return $null }
    New-Object System.Drawing.Rectangle $minX, $minY, ($maxX - $minX + 1), ($maxY - $minY + 1)
}

foreach ($name in @("idle", "typing", "tea", "sleep")) {
    $bmp = [System.Drawing.Bitmap]::FromFile((Join-Path $assets "raw_$name.png"))
    $b = Get-AlphaBounds $bmp
    $crop = $bmp.Clone($b, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $scale = [math]::Min(($CW - 16) / $crop.Width, ($CH - 12) / $crop.Height)
    $w = [int]($crop.Width * $scale); $h = [int]($crop.Height * $scale)
    $canvas = New-Object System.Drawing.Bitmap $CW, $CH, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($canvas)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $x = [int](($CW - $w) / 2)
    $g.DrawImage($crop, $x, ($CH - $h), $w, $h)
    $g.Dispose()
    $canvas.Save((Join-Path $assets "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    "$name -> crop $($crop.Width)x$($crop.Height) -> draw ${w}x${h} on ${CW}x${CH}"
    $canvas.Dispose(); $crop.Dispose(); $bmp.Dispose()
}

# preview on light blue
$preview = New-Object System.Drawing.Bitmap 1440, 330, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gp = [System.Drawing.Graphics]::FromImage($preview)
$gp.Clear([System.Drawing.Color]::FromArgb(255, 208, 224, 238))
$i = 0
foreach ($name in @("idle", "typing", "tea", "sleep")) {
    $img = [System.Drawing.Bitmap]::FromFile((Join-Path $assets "$name.png"))
    $h = 310; $sc = $h / $img.Height; $w = [int]($img.Width * $sc)
    $gp.DrawImage($img, ($i * 360 + 5), (330 - $h - 8), $w, $h)
    $img.Dispose(); $i++
}
$gp.Dispose()
$preview.Save((Join-Path $root "tools\preview2.png"), [System.Drawing.Imaging.ImageFormat]::Png)
"ok"
