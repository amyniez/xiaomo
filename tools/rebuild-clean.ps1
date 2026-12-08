<#
  从 assets\raw5 的原始生成图重新抠图、对齐、落盘，得到干净的 13 帧（不带任何后期配饰）。
  对齐方式：用现有 assets 里同名帧的 alpha 外框做参照——同宽、底边对齐，保证和之前的镜头一致。
  用法: rebuild-clean.ps1 -Root <mopet 根目录>
#>
param([Parameter(Mandatory = $true)][string]$Root)

Add-Type -AssemblyName System.Drawing

$W = 1400; $H = 1250
$rawDir = Join-Path $Root 'assets\raw5'
$assetDir = Join-Path $Root 'assets'

function Open-Argb([string]$path) {
    $img = [System.Drawing.Image]::FromFile($path)
    $bmp = [System.Drawing.Bitmap]::new($img.Width, $img.Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear([System.Drawing.Color]::Transparent)
    $g.DrawImage($img, 0, 0, $img.Width, $img.Height)
    $g.Dispose(); $img.Dispose()
    return $bmp
}

function Remove-LightBg([System.Drawing.Bitmap]$bmp, [int]$LumMin = 226, [int]$SatMax = 14) {
    $w = $bmp.Width; $h = $bmp.Height
    $rect = [System.Drawing.Rectangle]::new(0, 0, $w, $h)
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $h)
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $mask = New-Object 'bool[]' ($w * $h)
    $stack = New-Object System.Collections.Generic.Stack[int]
    $test = {
        param($i)
        $lum = 0.299 * $bytes[$i + 2] + 0.587 * $bytes[$i + 1] + 0.114 * $bytes[$i]
        $mx = [math]::Max($bytes[$i], [math]::Max($bytes[$i + 1], $bytes[$i + 2]))
        $mn = [math]::Min($bytes[$i], [math]::Min($bytes[$i + 1], $bytes[$i + 2]))
        return ($lum -ge $LumMin -and ($mx - $mn) -le $SatMax)
    }
    for ($x = 0; $x -lt $w; $x++) {
        foreach ($y in @(0, ($h - 1))) {
            $i = $y * $stride + $x * 4
            if (& $test $i) { $mask[$y * $w + $x] = $true; $stack.Push($y * $w + $x) }
        }
    }
    for ($y = 1; $y -lt $h - 1; $y++) {
        foreach ($x in @(0, ($w - 1))) {
            $i = $y * $stride + $x * 4
            if (& $test $i) { $mask[$y * $w + $x] = $true; $stack.Push($y * $w + $x) }
        }
    }
    while ($stack.Count -gt 0) {
        $p = $stack.Pop()
        $y = [int][math]::Floor($p / $w); $x = $p - $y * $w
        $dxs = -1, 1, 0, 0; $dys = 0, 0, -1, 1
        for ($k = 0; $k -lt 4; $k++) {
            $nx = $x + $dxs[$k]; $ny = $y + $dys[$k]
            if ($nx -lt 0 -or $nx -ge $w -or $ny -lt 0 -or $ny -ge $h) { continue }
            $np = $ny * $w + $nx
            if ($mask[$np]) { continue }
            $i = $ny * $stride + $nx * 4
            if (& $test $i) { $mask[$np] = $true; $stack.Push($np) }
        }
    }
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            if ($mask[$y * $w + $x]) { $bytes[$y * $stride + $x * 4 + 3] = 0 }
        }
    }
    [Runtime.InteropServices.Marshal]::Copy($bytes, 0, $data.Scan0, $bytes.Length)
    $bmp.UnlockBits($data)
    return $bmp
}

function Get-AlphaBox([System.Drawing.Bitmap]$bmp, [int]$th = 16) {
    $w = $bmp.Width; $h = $bmp.Height
    $data = $bmp.LockBits([System.Drawing.Rectangle]::new(0, 0, $w, $h), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $h)
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $bmp.UnlockBits($data)
    $minX = $w; $minY = $h; $maxX = -1; $maxY = -1
    for ($y = 0; $y -lt $h; $y++) {
        $row = $y * $stride
        for ($x = 0; $x -lt $w; $x++) {
            if ($bytes[$row + $x * 4 + 3] -ge $th) {
                if ($x -lt $minX) { $minX = $x }; if ($x -gt $maxX) { $maxX = $x }
                if ($y -lt $minY) { $minY = $y }; if ($y -gt $maxY) { $maxY = $y }
            }
        }
    }
    if ($maxX -lt 0) { return $null }
    return [System.Drawing.Rectangle]::new($minX, $minY, ($maxX - $minX + 1), ($maxY - $minY + 1))
}

$sets = @{
    'day'   = @('idle', 'typing', 'typing_l', 'typing_r', 'tea', 'sleep')
    'night' = @('idle', 'typing', 'typing_l', 'typing_r', 'tea', 'sleep', 'lamp')
}

foreach ($setName in $sets.Keys) {
    foreach ($name in $sets[$setName]) {
        $rawPath = Join-Path $rawDir "${setName}_${name}.png"
        $assetPath = Join-Path $assetDir "$setName\$name.png"
        if (-not (Test-Path -LiteralPath $rawPath)) { Write-Output "skip $setName\$name (no raw)"; continue }
        if (-not (Test-Path -LiteralPath $assetPath)) { Write-Output "skip $setName\$name (no asset to align)"; continue }

        $refBmp = Open-Argb $assetPath
        $rbox = Get-AlphaBox $refBmp
        $refBmp.Dispose()

        $raw = Open-Argb $rawPath
        $raw = Remove-LightBg $raw
        $bx = Get-AlphaBox $raw

        $scale = $rbox.Width / $bx.Width
        $dw = [int]($bx.Width * $scale); $dh = [int]($bx.Height * $scale)
        $dx = [int]$rbox.X
        $dy = [int]($rbox.Y + $rbox.Height - $dh)

        $canvas = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g = [System.Drawing.Graphics]::FromImage($canvas)
        $g.Clear([System.Drawing.Color]::Transparent)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.DrawImage($raw, [System.Drawing.Rectangle]::new($dx, $dy, $dw, $dh), $bx, [System.Drawing.GraphicsUnit]::Pixel)
        $g.Dispose()
        $canvas.Save($assetPath, [System.Drawing.Imaging.ImageFormat]::Png)
        $canvas.Dispose(); $raw.Dispose()
        Write-Output ("ok {0}\{1}.png  raw {2}x{3} -> {4}x{5} @ {6},{7}" -f $setName, $name, $bx.Width, $bx.Height, $dw, $dh, $dx, $dy)
    }
}
