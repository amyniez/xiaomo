Add-Type -AssemblyName System.Drawing

$root = "C:\Users\YiPei\Doubao\chats\2026-12-07\new-chat\mopet"
$icons = Join-Path $root "src-tauri\icons"
$src = [System.Drawing.Bitmap]::FromFile((Join-Path $root "assets\icon.png"))

function New-RoundedPath($rect, $radius) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $radius * 2
    $p.AddArc($rect.X, $rect.Y, $d, $d, 180, 90)
    $p.AddArc($rect.Right - $d, $rect.Y, $d, $d, 270, 90)
    $p.AddArc($rect.Right - $d, $rect.Bottom - $d, $d, $d, 0, 90)
    $p.AddArc($rect.X, $rect.Bottom - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

$S = 1024
$tile = New-Object System.Drawing.Bitmap $S, $S, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($tile)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.Clear([System.Drawing.Color]::Transparent)

$rect = New-Object System.Drawing.Rectangle 32, 32, ($S - 64), ($S - 64)
$path = New-RoundedPath $rect 190
$brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush $rect, ([System.Drawing.Color]::FromArgb(255, 58, 62, 72)), ([System.Drawing.Color]::FromArgb(255, 28, 30, 36)), 60
$g.FillPath($brush, $path)
$brush.Dispose()

# subtle inner highlight
$pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(36, 255, 255, 255)), 6
$g.DrawPath($pen, $path)
$pen.Dispose()

# draw avatar: fit width 72% of tile, anchored bottom
$targetW = [int]($S * 0.74)
$scale = $targetW / $src.Width
$w = $targetW
$h = [int]($src.Height * $scale)
if ($h -gt $S * 0.86) { $h = [int]($S * 0.86); $w = [int]($src.Width * ($h / $src.Height)) }
$x = [int](($S - $w) / 2)
$y = [int]($S - 96 - $h)
# fade the cut-off bottom edge so the avatar dissolves into the tile
$avatar = New-Object System.Drawing.Bitmap $w, $h, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$ga = [System.Drawing.Graphics]::FromImage($avatar)
$ga.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$ga.DrawImage($src, 0, 0, $w, $h)
$ga.Dispose()
$fadeH = [int]($h * 0.14)
$ar = New-Object System.Drawing.Rectangle 0, 0, $w, $h
$ad = $avatar.LockBits($ar, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$stride = $ad.Stride
$buf = New-Object byte[] ($stride * $h)
[System.Runtime.InteropServices.Marshal]::Copy($ad.Scan0, $buf, 0, $buf.Length)
for ($yy = $h - $fadeH; $yy -lt $h; $yy++) {
    $t = ($h - $yy) / $fadeH
    $row = $yy * $stride
    for ($xx = 0; $xx -lt $w; $xx++) {
        $idx = $row + $xx * 4 + 3
        $buf[$idx] = [byte]([math]::Min(255, $buf[$idx] * $t))
    }
}
[System.Runtime.InteropServices.Marshal]::Copy($buf, 0, $ad.Scan0, $buf.Length)
$avatar.UnlockBits($ad)

$clip = New-RoundedPath $rect 190
$g.SetClip($clip)
$g.DrawImage($avatar, $x, $y, $w, $h)
$g.ResetClip()
$avatar.Dispose()
$g.Dispose()

foreach ($size in @(512, 256, 128, 32)) {
    $out = New-Object System.Drawing.Bitmap $size, $size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gg = [System.Drawing.Graphics]::FromImage($out)
    $gg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gg.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $gg.Clear([System.Drawing.Color]::Transparent)
    $gg.DrawImage($tile, 0, 0, $size, $size)
    $gg.Dispose()
    $name = switch ($size) { 512 { "icon.png" } 256 { "128x128@2x.png" } 128 { "128x128.png" } 32 { "32x32.png" } }
    $out.Save((Join-Path $icons $name), [System.Drawing.Imaging.ImageFormat]::Png)
    $out.Dispose()
}
$tile.Save((Join-Path $root "assets\icon-tile.png"), [System.Drawing.Imaging.ImageFormat]::Png)
$tile.Dispose()
$src.Dispose()

# build .ico containing 256x256 png
$pngBytes = [System.IO.File]::ReadAllBytes((Join-Path $icons "128x128@2x.png"))
$ms = New-Object System.IO.MemoryStream
$bw = New-Object System.IO.BinaryWriter $ms
$bw.Write([UInt16]0); $bw.Write([UInt16]1); $bw.Write([UInt16]1)
$bw.Write([Byte]0); $bw.Write([Byte]0); $bw.Write([Byte]0); $bw.Write([Byte]0)
$bw.Write([UInt16]1); $bw.Write([UInt16]32)
$bw.Write([UInt32]$pngBytes.Length); $bw.Write([UInt32]22)
$bw.Write($pngBytes)
$bw.Flush()
[System.IO.File]::WriteAllBytes((Join-Path $icons "icon.ico"), $ms.ToArray())
$bw.Dispose(); $ms.Dispose()
"icons done"
