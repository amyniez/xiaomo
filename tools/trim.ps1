Add-Type -AssemblyName System.Drawing

$root = "C:\Users\YiPei\Doubao\chats\2026-12-07\new-chat\mopet"
$assets = Join-Path $root "assets"

function Get-AlphaStats($bmp) {
    $rect = New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $bmp.Height)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $bmp.UnlockBits($data)

    $minX = $bmp.Width; $minY = $bmp.Height; $maxX = -1; $maxY = -1; $transparent = 0
    for ($y = 0; $y -lt $bmp.Height; $y++) {
        $row = $y * $stride
        for ($x = 0; $x -lt $bmp.Width; $x++) {
            $a = $bytes[$row + $x * 4 + 3]
            if ($a -lt 16) { $transparent++ } else {
                if ($x -lt $minX) { $minX = $x }
                if ($x -gt $maxX) { $maxX = $x }
                if ($y -lt $minY) { $minY = $y }
                if ($y -gt $maxY) { $maxY = $y }
            }
        }
    }
    [pscustomobject]@{
        Width = $bmp.Width; Height = $bmp.Height
        TransparentRatio = [math]::Round($transparent / ($bmp.Width * $bmp.Height), 3)
        Bounds = @($minX, $minY, $maxX, $maxY)
    }
}

function Save-Cropped($bmp, $rect, $outPath, $targetH) {
    $crop = $bmp.Clone($rect, $bmp.PixelFormat)
    if ($targetH -gt 0 -and $crop.Height -gt $targetH) {
        $scale = $targetH / $crop.Height
        $w = [int]($crop.Width * $scale)
        $h = [int]($crop.Height * $scale)
        $res = New-Object System.Drawing.Bitmap $w, $h, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g = [System.Drawing.Graphics]::FromImage($res)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $g.DrawImage($crop, 0, 0, $w, $h)
        $g.Dispose(); $crop.Dispose(); $crop = $res
    }
    $crop.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $crop.Dispose()
}

foreach ($name in @("idle", "typing", "tea", "sleep")) {
    $src = Join-Path $assets "raw_$name.png"
    $bmp = [System.Drawing.Bitmap]::FromFile($src)
    $st = Get-AlphaStats $bmp
    $b = $st.Bounds
    "$name : $($st.Width)x$($st.Height) transparent=$($st.TransparentRatio) bounds=$($b -join ',')"
    if ($b[2] -gt $b[0]) {
        $pad = 6
        $x = [math]::Max(0, $b[0] - $pad); $y = [math]::Max(0, $b[1] - $pad)
        $w = [math]::Min($bmp.Width - $x, $b[2] - $b[0] + 1 + 2 * $pad)
        $h = [math]::Min($bmp.Height - $y, $b[3] - $b[1] + 1 + 2 * $pad)
        $rect = New-Object System.Drawing.Rectangle $x, $y, $w, $h
        Save-Cropped $bmp $rect (Join-Path $assets "$name.png") 760
    }
    $bmp.Dispose()
}

# icon: trim + export 512 png
$iconSrc = Join-Path $assets "raw_icon.png"
$bmp = [System.Drawing.Bitmap]::FromFile($iconSrc)
$st = Get-AlphaStats $bmp
"icon : $($st.Width)x$($st.Height) transparent=$($st.TransparentRatio) bounds=$($st.Bounds -join ',')"
$b = $st.Bounds
$pad = 8
$x = [math]::Max(0, $b[0] - $pad); $y = [math]::Max(0, $b[1] - $pad)
$w = [math]::Min($bmp.Width - $x, $b[2] - $b[0] + 1 + 2 * $pad)
$h = [math]::Min($bmp.Height - $y, $b[3] - $b[1] + 1 + 2 * $pad)
$side = [math]::Max($w, $h)
$square = New-Object System.Drawing.Bitmap $side, $side, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($square)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.DrawImage($bmp, [int](($side - $w) / 2), [int](($side - $h) / 2), $w, $h)
$g.Dispose()
$icon = New-Object System.Drawing.Bitmap 512, 512, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g2 = [System.Drawing.Graphics]::FromImage($icon)
$g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g2.DrawImage($square, 0, 0, 512, 512)
$g2.Dispose()
$icon.Save((Join-Path $assets "icon.png"), [System.Drawing.Imaging.ImageFormat]::Png)

# preview composite on light blue background
$preview = New-Object System.Drawing.Bitmap 1500, 420, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gp = [System.Drawing.Graphics]::FromImage($preview)
$gp.Clear([System.Drawing.Color]::FromArgb(255, 210, 226, 240))
$i = 0
foreach ($name in @("idle", "typing", "tea", "sleep")) {
    $img = [System.Drawing.Bitmap]::FromFile((Join-Path $assets "$name.png"))
    $h = 380; $sc = $h / $img.Height; $w = [int]($img.Width * $sc)
    $gp.DrawImage($img, ($i * 375 + 10), (420 - $h - 10), $w, $h)
    $img.Dispose(); $i++
}
$gp.Dispose()
$preview.Save((Join-Path $root "tools\preview.png"), [System.Drawing.Imaging.ImageFormat]::Png)
"done"
