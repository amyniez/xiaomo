param([switch]$SkipDownload)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent $PSScriptRoot
$rawDir = Join-Path $root 'assets\raw3'
foreach ($d in @($rawDir, (Join-Path $root 'assets\day'), (Join-Path $root 'assets\night'), (Join-Path $root 'ui\assets\day'), (Join-Path $root 'ui\assets\night'))) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}

$src = [ordered]@{
    'day_idle'    = 'https://aka.doubaocdn.com/s/SQNZbrPbZm'
    'day_typing'  = 'https://aka.doubaocdn.com/s/ZdMCOpFaNV'
    'day_typing_l'  = 'https://aka.doubaocdn.com/s/5w0Je08GMp'
    'day_typing_r'  = 'https://aka.doubaocdn.com/s/Gmjsoc7Jzb'
    'night_typing_l'= 'https://aka.doubaocdn.com/s/DTSD2SdVp4'
    'night_typing_r'= 'https://aka.doubaocdn.com/s/KOMlIlwgBT'
    'day_tea'     = 'https://aka.doubaocdn.com/s/Y5kcva0SPD'
    'day_sleep'   = 'https://aka.doubaocdn.com/s/0spKMfvDSM'
    'night_idle'  = 'https://aka.doubaocdn.com/s/eRXGLDUknQ'
    'night_typing'= 'https://aka.doubaocdn.com/s/kHExSEC6Rn'
    'night_tea'   = 'https://aka.doubaocdn.com/s/OCfQIspNAM'
    'night_sleep' = 'https://aka.doubaocdn.com/s/LHmNl5qoPi'
    'night_lamp'  = 'https://aka.doubaocdn.com/s/OPCYkLnx7D'
}

foreach ($k in $src.Keys) {
    $f = Join-Path $rawDir "$k.png"
    if (-not (Test-Path -LiteralPath $f)) {
        Invoke-WebRequest -Uri $src[$k] -OutFile $f -UseBasicParsing -TimeoutSec 120
    }
}

function Open-Argb([string]$path) {
    $img = [System.Drawing.Image]::FromFile($path)
    $bmp = New-Object System.Drawing.Bitmap $img.Width, $img.Height, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.DrawImage($img, (New-Object System.Drawing.Rectangle 0, 0, $img.Width, $img.Height))
    $g.Dispose(); $img.Dispose()
    return $bmp
}

function Remove-LightBg([System.Drawing.Bitmap]$bmp, [int]$LumMin = 226, [int]$SatMax = 14) {
    $w = $bmp.Width; $h = $bmp.Height
    $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $h)
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $mask = New-Object 'bool[]' ($w * $h)
    $stack = New-Object System.Collections.Generic.Stack[int]
    $ys = @(0, ($h - 1)); $xs = @(0, ($w - 1))
    for ($x = 0; $x -lt $w; $x++) {
        foreach ($y in $ys) {
            $i = $y * $stride + $x * 4
            $lum = 0.299 * $bytes[$i + 2] + 0.587 * $bytes[$i + 1] + 0.114 * $bytes[$i]
            $mx = [math]::Max($bytes[$i], [math]::Max($bytes[$i + 1], $bytes[$i + 2]))
            $mn = [math]::Min($bytes[$i], [math]::Min($bytes[$i + 1], $bytes[$i + 2]))
            if ($lum -ge $LumMin -and ($mx - $mn) -le $SatMax) { $mask[$y * $w + $x] = $true; $stack.Push($y * $w + $x) }
        }
    }
    for ($y = 0; $y -lt $h; $y++) {
        foreach ($x in $xs) {
            $i = $y * $stride + $x * 4
            $lum = 0.299 * $bytes[$i + 2] + 0.587 * $bytes[$i + 1] + 0.114 * $bytes[$i]
            $mx = [math]::Max($bytes[$i], [math]::Max($bytes[$i + 1], $bytes[$i + 2]))
            $mn = [math]::Min($bytes[$i], [math]::Min($bytes[$i + 1], $bytes[$i + 2]))
            if ($lum -ge $LumMin -and ($mx - $mn) -le $SatMax) { $mask[$y * $w + $x] = $true; $stack.Push($y * $w + $x) }
        }
    }
    while ($stack.Count -gt 0) {
        $idx = $stack.Pop()
        $x = $idx % $w; $y = [int](($idx - $x) / $w)
        for ($dy = -1; $dy -le 1; $dy++) {
            $ny = $y + $dy
            if ($ny -lt 0 -or $ny -ge $h) { continue }
            for ($dx = -1; $dx -le 1; $dx++) {
                if ($dx -eq 0 -and $dy -eq 0) { continue }
                $nx = $x + $dx
                if ($nx -lt 0 -or $nx -ge $w) { continue }
                $nidx = $ny * $w + $nx
                if ($mask[$nidx]) { continue }
                $i = $ny * $stride + $nx * 4
                $lum = 0.299 * $bytes[$i + 2] + 0.587 * $bytes[$i + 1] + 0.114 * $bytes[$i]
                $mx = [math]::Max($bytes[$i], [math]::Max($bytes[$i + 1], $bytes[$i + 2]))
                $mn = [math]::Min($bytes[$i], [math]::Min($bytes[$i + 1], $bytes[$i + 2]))
                if ($lum -ge $LumMin -and ($mx - $mn) -le $SatMax) { $mask[$nidx] = $true; $stack.Push($nidx) }
            }
        }
    }
    for ($y = 0; $y -lt $h; $y++) {
        $row = $y * $stride
        for ($x = 0; $x -lt $w; $x++) {
            if ($mask[$y * $w + $x]) { $bytes[$row + $x * 4 + 3] = 0 }
        }
    }
    for ($y = 1; $y -lt ($h - 1); $y++) {
        $row = $y * $stride
        for ($x = 1; $x -lt ($w - 1); $x++) {
            $idx = $y * $w + $x
            if ($mask[$idx]) { continue }
            $nb = $mask[$idx - 1] -or $mask[$idx + 1] -or $mask[($idx - $w)] -or $mask[($idx + $w)]
            if (-not $nb) { continue }
            $bytes[$row + $x * 4 + 3] = 70
        }
    }
    [Runtime.InteropServices.Marshal]::Copy($bytes, 0, $data.Scan0, $bytes.Length)
    $bmp.UnlockBits($data)
    return $bmp
}

function Get-AlphaBox([System.Drawing.Bitmap]$bmp) {
    $w = $bmp.Width; $h = $bmp.Height
    $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $h)
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $bmp.UnlockBits($data)
    $minX = $w; $minY = $h; $maxX = -1; $maxY = -1
    for ($y = 0; $y -lt $h; $y++) {
        $row = $y * $stride
        for ($x = 0; $x -lt $w; $x++) {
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

$items = @()
foreach ($k in $src.Keys) {
    $f = Join-Path $rawDir "$k.png"
    $bmp = Open-Argb $f
    $c = $bmp.GetPixel(3, 3)
    if ($c.A -gt 8) {
        "cutout: $k (corner alpha $($c.A))"
        $bmp.Dispose()
        $bmp = Open-Argb $f
        $bmp = Remove-LightBg $bmp
    }
    $box = Get-AlphaBox $bmp
    $items += [pscustomobject]@{ Key = $k; Bmp = $bmp; Box = $box }
    "$k box = $($box.Width)x$($box.Height)"
}

$canvasW = 1400; $canvasH = 1250
$padW = 1372; $padH = 1222
$maxW = ($items | ForEach-Object { $_.Box.Width } | Measure-Object -Maximum).Maximum
$maxH = ($items | ForEach-Object { $_.Box.Height } | Measure-Object -Maximum).Maximum
$scale = [math]::Min($padW / $maxW, $padH / $maxH)
"scale = {0:N4}" -f $scale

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

    $parts = $it.Key -split '_'
    $set = $parts[0]; $state = ($it.Key -replace "^(day|night)_", "")
    $target = Join-Path (Join-Path $root "assets\$set") "$state.png"
    $canvas.Save($target, [System.Drawing.Imaging.ImageFormat]::Png)
    $canvas.Dispose()
    Copy-Item -LiteralPath $target -Destination (Join-Path (Join-Path $root "ui\assets\$set") "$state.png") -Force
    $it.Bmp.Dispose()
}

# 预览：上排白天4态，中排夜晚4态，最后一格开灯
$cellW = 340; $cellH = 304
$pw = [int]($cellW * 4); $ph = [int]($cellH * 2)
$preview = New-Object System.Drawing.Bitmap -ArgumentList $pw, $ph
$pg = [System.Drawing.Graphics]::FromImage($preview)
$pg.Clear([System.Drawing.Color]::FromArgb(255, 246, 246, 248))
$pg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$order = @('idle', 'typing', 'tea', 'sleep')
for ($r = 0; $r -lt 2; $r++) {
    $set = if ($r -eq 0) { 'day' } else { 'night' }
    for ($c = 0; $c -lt 4; $c++) {
        $p = Join-Path (Join-Path $root "assets\$set") ($order[$c] + '.png')
        $im = [System.Drawing.Image]::FromFile($p)
        $pg.DrawImage($im, (New-Object System.Drawing.Rectangle ($c * $cellW), ($r * $cellH), $cellW, $cellH))
        $im.Dispose()
    }
}
$pg.Dispose()
$preview.Save((Join-Path $root 'docs\preview-v2.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$preview.Dispose()

# 头像
$idle = [System.Drawing.Bitmap]::FromFile((Join-Path $root 'assets\day\idle.png'))
$size = [int]($canvasW * 0.255); $cx = [int]($canvasW * 0.675); $cy = [int]($canvasH * 0.105)
$sx = [math]::Max(0, [math]::Min($canvasW - $size, $cx - [int]($size / 2)))
$sy = [math]::Max(0, [math]::Min($canvasH - $size, $cy - [int]($size / 2)))
$head = New-Object System.Drawing.Bitmap 512, 512, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$hg = [System.Drawing.Graphics]::FromImage($head)
$hg.Clear([System.Drawing.Color]::Transparent)
$hg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$hg.DrawImage($idle, (New-Object System.Drawing.Rectangle 0, 0, 512, 512), (New-Object System.Drawing.Rectangle $sx, $sy, $size, $size), [System.Drawing.GraphicsUnit]::Pixel)
$hg.Dispose(); $idle.Dispose()
$head.Save((Join-Path $root 'assets\icon.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$head.Dispose()
"done"
