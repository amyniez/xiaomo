# 小墨桌宠 · 新风格（白天 / 夜晚）素材构建
# 下载 8 张原图 → 统一裁边与缩放 → 输出 assets/day|night 与 ui/assets/day|night
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent $PSScriptRoot
$rawDir = Join-Path $root 'assets\raw2'
$outDay = Join-Path $root 'assets\day'
$outNight = Join-Path $root 'assets\night'
$uiDay = Join-Path $root 'ui\assets\day'
$uiNight = Join-Path $root 'ui\assets\night'
foreach ($d in @($rawDir, $outDay, $outNight, $uiDay, $uiNight)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }

$src = [ordered]@{
    'day/idle'    = 'https://aka.doubaocdn.com/s/UjsUUxwctI'
    'day/typing'  = 'https://aka.doubaocdn.com/s/lsThNmpWxV'
    'day/tea'     = 'https://aka.doubaocdn.com/s/kOjM4qTvUa'
    'day/sleep'   = 'https://aka.doubaocdn.com/s/r02eIctqto'
    'night/idle'  = 'https://aka.doubaocdn.com/s/jV4ZTVxJEX'
    'night/typing'= 'https://aka.doubaocdn.com/s/6Cs1tYSVxp'
    'night/tea'   = 'https://aka.doubaocdn.com/s/rba1UTUYQV'
    'night/sleep' = 'https://aka.doubaocdn.com/s/1Cxv9fCChL'
}

foreach ($key in $src.Keys) {
    $file = Join-Path $rawDir (($key -replace '/', '_') + '.png')
    if (-not (Test-Path -LiteralPath $file)) {
        Invoke-WebRequest -Uri $src[$key] -OutFile $file -UseBasicParsing -TimeoutSec 120
    }
}

function Get-AlphaBox([System.Drawing.Bitmap]$bmp) {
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
    return New-Object System.Drawing.Rectangle $minX, $minY, ($maxX - $minX + 1), ($maxY - $minY + 1)
}

$canvasW = 1400
$canvasH = 1250
$padW = 1372
$padH = 1222

$items = @()
foreach ($key in $src.Keys) {
    $file = Join-Path $rawDir (($key -replace '/', '_') + '.png')
    $bmp = [System.Drawing.Bitmap]::FromFile($file)
    $box = Get-AlphaBox $bmp
    $items += [pscustomobject]@{ Key = $key; Bmp = $bmp; Box = $box }
}

$maxW = ($items | ForEach-Object { $_.Box.Width } | Measure-Object -Maximum).Maximum
$maxH = ($items | ForEach-Object { $_.Box.Height } | Measure-Object -Maximum).Maximum
$scale = [math]::Min($padW / $maxW, $padH / $maxH)
"content max = ${maxW}x${maxH}, scale = {0:N4}" -f $scale

foreach ($it in $items) {
    $dstW = [int][math]::Round($it.Box.Width * $scale)
    $dstH = [int][math]::Round($it.Box.Height * $scale)
    $canvas = New-Object System.Drawing.Bitmap $canvasW, $canvasH, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($canvas)
    $g.Clear([System.Drawing.Color]::Transparent)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $dstRect = New-Object System.Drawing.Rectangle ([int](($canvasW - $dstW) / 2)), ($canvasH - $dstH - 6), $dstW, $dstH
    $g.DrawImage($it.Bmp, $dstRect, $it.Box, [System.Drawing.GraphicsUnit]::Pixel)
    $g.Dispose()

    $parts = $it.Key -split '/'
    $set = $parts[0]; $state = $parts[1]
    $target = Join-Path (Join-Path $root "assets\$set") "$state.png"
    $canvas.Save($target, [System.Drawing.Imaging.ImageFormat]::Png)
    $canvas.Dispose()

    $uiTarget = Join-Path (Join-Path $root "ui\assets\$set") "$state.png"
    Copy-Item -LiteralPath $target -Destination $uiTarget -Force
}
$items | ForEach-Object { $_.Bmp.Dispose() }

# 对比图：上排白天，下排夜晚
$sets = @('idle', 'typing', 'tea', 'sleep')
$cellW = 340; $cellH = 304
$preview = New-Object System.Drawing.Bitmap ($cellW * 4), ($cellH * 2)
$pg = [System.Drawing.Graphics]::FromImage($preview)
$pg.Clear([System.Drawing.Color]::FromArgb(255, 244, 244, 246))
$pg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
for ($r = 0; $r -lt 2; $r++) {
    $set = if ($r -eq 0) { 'day' } else { 'night' }
    for ($c = 0; $c -lt 4; $c++) {
        $p = Join-Path (Join-Path $root "assets\$set") ($sets[$c] + '.png')
        $img = [System.Drawing.Image]::FromFile($p)
        $pg.DrawImage($img, (New-Object System.Drawing.Rectangle ($c * $cellW), ($r * $cellH), $cellW, $cellH))
        $img.Dispose()
    }
}
$pg.Dispose()
$preview.Save((Join-Path $root 'docs\preview-new.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$preview.Dispose()

# 头像：从白天待机图里裁头部
$idle = [System.Drawing.Bitmap]::FromFile((Join-Path $root 'assets\day\idle.png'))
$size = [int]($canvasW * 0.30)
$cx = [int]($canvasW * 0.695); $cy = [int]($canvasH * 0.115)
$sx = [math]::Max(0, [math]::Min($canvasW - $size, $cx - [int]($size / 2)))
$sy = [math]::Max(0, [math]::Min($canvasH - $size, $cy - [int]($size / 2)))
$headRect = New-Object System.Drawing.Rectangle $sx, $sy, $size, $size
$head = New-Object System.Drawing.Bitmap 512, 512, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$hg = [System.Drawing.Graphics]::FromImage($head)
$hg.Clear([System.Drawing.Color]::Transparent)
$hg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$hg.DrawImage($idle, (New-Object System.Drawing.Rectangle 0, 0, 512, 512), $headRect, [System.Drawing.GraphicsUnit]::Pixel)
$hg.Dispose(); $idle.Dispose()
$head.Save((Join-Path $root 'assets\icon.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$head.Dispose()

"done"
