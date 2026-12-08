# 换装帧落地：白底抠图 → 裁边 → 统一缩放并锚定到参考帧的位置 → 输出 1400x1250 透明 PNG
# 用的是和 build-sets2.ps1 同一套抠底参数，保证成品和之前那批素材一个味。
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$RawDir = 'assets\raw5'
)

Add-Type -AssemblyName System.Drawing

$W = 1400; $H = 1250
$refPath = Join-Path $Root 'assets\_backup-navy\day_idle.png'   # 参考构图（换装前的 day/idle）
$rawDirFull = Join-Path $Root $RawDir

function Open-Argb([string]$path) {
    $img = [System.Drawing.Image]::FromFile($path)
    $bmp = New-Object System.Drawing.Bitmap $img.Width, $img.Height, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear([System.Drawing.Color]::Transparent)
    $g.DrawImage($img, 0, 0, $img.Width, $img.Height)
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

# 台灯溢光：已经是透明的地方，往外"吃"一圈浅色（奶白）像素，把灯照到背景上的光斑清掉。
# 只从已有的透明像素扩散，所以不会碰到大头贴内部的白色物体（茶杯、纸张、地图）。
function Soften-Spill([System.Drawing.Bitmap]$bmp, [int]$LumMin = 172, [int]$SatCap = 95) {
    $w = $bmp.Width; $h = $bmp.Height
    $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $h)
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $stack = New-Object System.Collections.Generic.Stack[int]
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            if ($bytes[$y * $stride + $x * 4 + 3] -lt 8) { $stack.Push($y * $w + $x) }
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
                $i = $ny * $stride + $nx * 4
                if ($bytes[$i + 3] -lt 8) { continue }
                $lum = 0.299 * $bytes[$i + 2] + 0.587 * $bytes[$i + 1] + 0.114 * $bytes[$i]
                $mx = [math]::Max($bytes[$i], [math]::Max($bytes[$i + 1], $bytes[$i + 2]))
                $mn = [math]::Min($bytes[$i], [math]::Min($bytes[$i + 1], $bytes[$i + 2]))
                $sat = $mx - $mn
                if ($lum -ge $LumMin -and $sat -le $SatCap) {
                    # 越靠灯越暖、越实；越远越淡，直到完全透明，像参考图那样一片柔和的光
                    $a = [int]([math]::Min(238, ($sat - 2) / 34.0 * 255))
                    if ($a -lt 0) { $a = 0 }
                    if ($a -lt $bytes[$i + 3]) { $bytes[$i + 3] = [byte]$a }
                    $stack.Push($ny * $w + $nx)
                }
            }
        }
    }
    [Runtime.InteropServices.Marshal]::Copy($bytes, 0, $data.Scan0, $bytes.Length)
    $bmp.UnlockBits($data)
    return $bmp
}

# 参考锚点：换装前 day/idle 的内容框
$refBmp = Open-Argb $refPath
$refBox = Get-AlphaBox $refBmp
$refBmp.Dispose()
$refBottom = $refBox.Y + $refBox.Height
$refCenterX = $refBox.X + $refBox.Width / 2
"参考框: $($refBox.X),$($refBox.Y) $($refBox.Width)x$($refBox.Height)"

$map = @(
    @('day_idle.png',      'day\idle.png'),
    @('day_typing.png',    'day\typing.png'),
    @('day_typing_l.png',  'day\typing_l.png'),
    @('day_typing_r.png',  'day\typing_r.png'),
    @('day_tea.png',       'day\tea.png'),
    @('day_sleep.png',     'day\sleep.png'),
    @('night_idle.png',    'night\idle.png'),
    @('night_typing.png',  'night\typing.png'),
    @('night_typing_l.png','night\typing_l.png'),
    @('night_typing_r.png','night\typing_r.png'),
    @('night_tea.png',     'night\tea.png'),
    @('night_sleep.png',   'night\sleep.png'),
    @('night_lamp.png',    'night\lamp.png')
)

# 所有帧用同一个缩放系数：按参考框高度对齐（高度最稳定，宽度会被抬手/端杯改变）
$scaleRef = $null

foreach ($m in $map) {
    $raw = Join-Path $rawDirFull $m[0]
    $dst = Join-Path (Join-Path $Root 'assets') $m[1]
    if (-not (Test-Path $raw)) { Write-Output "missing $($m[0])"; continue }

    $bmp = Open-Argb $raw
    $bmp = Remove-LightBg $bmp
    $box = Get-AlphaBox $bmp
    if (-not $box) { Write-Output "empty $($m[0])"; $bmp.Dispose(); continue }

    if (-not $scaleRef) { $scaleRef = $refBox.Height / $box.Height }

    $crop = New-Object System.Drawing.Bitmap $box.Width, $box.Height, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($crop)
    $g.DrawImage($bmp, (New-Object System.Drawing.Rectangle 0, 0, $box.Width, $box.Height), $box, [System.Drawing.GraphicsUnit]::Pixel)
    $g.Dispose(); $bmp.Dispose()

    $dw = [int]($box.Width * $scaleRef)
    $dh = [int]($box.Height * $scaleRef)
    $dx = [int]($refCenterX - $dw / 2)
    $dy = [int]($refBottom - $dh)

    $out = New-Object System.Drawing.Bitmap $W, $H, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g2 = [System.Drawing.Graphics]::FromImage($out)
    $g2.Clear([System.Drawing.Color]::Transparent)
    $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g2.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g2.DrawImage($crop, $dx, $dy, $dw, $dh)
    $g2.Dispose(); $crop.Dispose()

$tmp = "$dst.tmp.png"
    $out.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
    $out.Dispose()
    Move-Item $tmp $dst -Force
    Write-Output ("ok {0}  {1}x{2} -> {3}x{4} @ {5},{6}" -f $m[1], $box.Width, $box.Height, $dw, $dh, $dx, $dy)
}
"scale = {0:N4}" -f $scaleRef
