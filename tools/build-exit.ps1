<#
  离场动画素材：
    空场景（去掉人物）→ 按 day/idle 的同一套变换对齐到 1400x1250 → 贴上"起身 / 走路"的角色贴片。
  产出 assets\exit\day\e1..e6.png 与 assets\exit\night\e1..e6.png
  用法: build-exit.ps1 -Root <mopet 根目录>
#>
param([Parameter(Mandatory = $true)][string]$Root, [string]$Out = '')

Add-Type -AssemblyName System.Drawing
. (Join-Path $PSScriptRoot 'lib-note.ps1')

$W = 1400; $H = 1250
$spriteDir = Join-Path $Root 'assets\sprites'
$outRoot = if ($Out) { $Out } else { Join-Path $Root 'assets\exit' }

function Open-Argb([string]$path) {
    $img = [System.Drawing.Image]::FromFile($path)
    $bmp = [System.Drawing.Bitmap]::new($img.Width, $img.Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear([System.Drawing.Color]::Transparent)
    $g.DrawImage($img, 0, 0, $img.Width, $img.Height)
    $g.Dispose(); $img.Dispose()
    return $bmp
}

function Remove-LightBg([System.Drawing.Bitmap]$bmp, [int]$LumMin = 206, [int]$SatMax = 30) {
    $w = $bmp.Width; $h = $bmp.Height
    $rect = [System.Drawing.Rectangle]::new(0, 0, $w, $h)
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
    for ($y = 1; $y -lt $h - 1; $y++) {
        foreach ($x in $xs) {
            $i = $y * $stride + $x * 4
            $lum = 0.299 * $bytes[$i + 2] + 0.587 * $bytes[$i + 1] + 0.114 * $bytes[$i]
            $mx = [math]::Max($bytes[$i], [math]::Max($bytes[$i + 1], $bytes[$i + 2]))
            $mn = [math]::Min($bytes[$i], [math]::Min($bytes[$i + 1], $bytes[$i + 2]))
            if ($lum -ge $LumMin -and ($mx - $mn) -le $SatMax) { $mask[$y * $w + $x] = $true; $stack.Push($y * $w + $x) }
        }
    }
    while ($stack.Count -gt 0) {
        $p = $stack.Pop()
        $y = [int][math]::Floor($p / $w); $x = $p - $y * $w
        $dxs = -1, 1, 0, 0
        $dys = 0, 0, -1, 1
        for ($k = 0; $k -lt 4; $k++) {
            $nx = $x + $dxs[$k]; $ny = $y + $dys[$k]
            if ($nx -lt 0 -or $nx -ge $w -or $ny -lt 0 -or $ny -ge $h) { continue }
            $np = $ny * $w + $nx
            if ($mask[$np]) { continue }
            $i = $ny * $stride + $nx * 4
            $lum = 0.299 * $bytes[$i + 2] + 0.587 * $bytes[$i + 1] + 0.114 * $bytes[$i]
            $mx = [math]::Max($bytes[$i], [math]::Max($bytes[$i + 1], $bytes[$i + 2]))
            $mn = [math]::Min($bytes[$i], [math]::Min($bytes[$i + 1], $bytes[$i + 2]))
            if ($lum -ge $LumMin -and ($mx - $mn) -le $SatMax) { $mask[$np] = $true; $stack.Push($np) }
        }
    }
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            $i = $y * $stride + $x * 4
            if ($mask[$y * $w + $x]) { $bytes[$i + 3] = 0 }
        }
    }
    [Runtime.InteropServices.Marshal]::Copy($bytes, 0, $data.Scan0, $bytes.Length)
    $bmp.UnlockBits($data)
    return $bmp
}


# 角色贴片用的抠底：从边角色出发按颜色距离泛洪，能吃掉整片带渐变的米白底和地上的软阴影
function Remove-BgNear([System.Drawing.Bitmap]$bmp, [int]$Tol = 26) {
    $w = $bmp.Width; $h = $bmp.Height
    $data = $bmp.LockBits([System.Drawing.Rectangle]::new(0, 0, $w, $h), [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $h)
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    # 边角平均色当底色
    $sr = 0; $sg = 0; $sb = 0; $n = 0
    foreach ($pt in @(@(2, 2), @(($w - 3), 2), @(2, ($h - 3)), @(($w - 3), ($h - 3)))) {
        $i = $pt[1] * $stride + $pt[0] * 4
        $sb += $bytes[$i]; $sg += $bytes[$i + 1]; $sr += $bytes[$i + 2]; $n++
    }
    $sr = $sr / $n; $sg = $sg / $n; $sb = $sb / $n
    $mask = New-Object 'bool[]' ($w * $h)
    $stack = New-Object System.Collections.Generic.Stack[int]
    for ($x = 0; $x -lt $w; $x++) {
        foreach ($y in @(0, ($h - 1))) {
            $i = $y * $stride + $x * 4
            $d = [math]::Abs($bytes[$i + 2] - $sr) + [math]::Abs($bytes[$i + 1] - $sg) + [math]::Abs($bytes[$i] - $sb)
            if ($d -le $Tol) { $mask[$y * $w + $x] = $true; $stack.Push($y * $w + $x) }
        }
    }
    for ($y = 1; $y -lt $h - 1; $y++) {
        foreach ($x in @(0, ($w - 1))) {
            $i = $y * $stride + $x * 4
            $d = [math]::Abs($bytes[$i + 2] - $sr) + [math]::Abs($bytes[$i + 1] - $sg) + [math]::Abs($bytes[$i] - $sb)
            if ($d -le $Tol) { $mask[$y * $w + $x] = $true; $stack.Push($y * $w + $x) }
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
            $d = [math]::Abs($bytes[$i + 2] - $sr) + [math]::Abs($bytes[$i + 1] - $sg) + [math]::Abs($bytes[$i] - $sb)
            if ($d -le $Tol) { $mask[$np] = $true; $stack.Push($np) }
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

# ── 1. 对齐基准：用已经出好的 assets\day\idle.png 当参照（桌面和椅子在两张图里是同一套几何）
$idleCanvas = Open-Argb (Join-Path $Root 'assets\day\idle.png')
$idleCBox = Get-AlphaBox $idleCanvas
$idleCanvas.Dispose()
"idle canvas box: $($idleCBox.X),$($idleCBox.Y) $($idleCBox.Width)x$($idleCBox.Height)"

# ── 2. 空场景（桌 + 空椅）───────────────────────────────────────────────
$empty = Open-Argb (Join-Path $spriteDir 'empty_scene.png')
$empty = Remove-LightBg $empty
$eBox = Get-AlphaBox $empty
$scale = $idleCBox.Width / $eBox.Width
$dw = [int]($eBox.Width * $scale); $dh = [int]($eBox.Height * $scale)
$dx = [int]$idleCBox.X
$dy = [int]($idleCBox.Y + $idleCBox.Height - $dh)
"empty box: $($eBox.X),$($eBox.Y) $($eBox.Width)x$($eBox.Height)  scale=$([math]::Round($scale,4)) dest=$dx,$dy ${dw}x$dh"

$baseDay = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($baseDay)
$g.Clear([System.Drawing.Color]::Transparent)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$g.DrawImage($empty, [System.Drawing.Rectangle]::new($dx, $dy, $dw, $dh), $eBox, [System.Drawing.GraphicsUnit]::Pixel)
$g.Dispose(); $empty.Dispose()
Add-Note $baseDay

# 夜里：同样的暗部压暗 + 一点点偏蓝
# 夜里：逐像素压暗（ColorMatrix 在这里会出白块，直接改像素最稳）
$baseNight = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$rcN = [System.Drawing.Rectangle]::new(0, 0, $W, $H)
$dn = $baseNight.LockBits($rcN, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$sd = $baseDay.LockBits($rcN, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$bufN = New-Object byte[] ($dn.Stride * $H)
[Runtime.InteropServices.Marshal]::Copy($sd.Scan0, $bufN, 0, $bufN.Length)
$baseDay.UnlockBits($sd)
for ($i = 0; $i -lt $bufN.Length; $i += 4) {
    if ($bufN[$i + 3] -eq 0) { continue }
    $bufN[$i] = [byte][math]::Min(255, $bufN[$i] * 0.62 + 14)
    $bufN[$i + 1] = [byte][math]::Min(255, $bufN[$i + 1] * 0.58 + 9)
    $bufN[$i + 2] = [byte][math]::Min(255, $bufN[$i + 2] * 0.56 + 8)
}
[Runtime.InteropServices.Marshal]::Copy($bufN, 0, $dn.Scan0, $bufN.Length)
$baseNight.UnlockBits($dn)

# ── 3. 角色贴片 ───────────────────────────────────────────────────────
function Load-Sprite([string]$name) {
    $b = Open-Argb (Join-Path $spriteDir $name)
    $b = Remove-BgNear $b 30
    return $b
}
$stand = Load-Sprite 'stand.png'
$walkA = Load-Sprite 'walk_a.png'
$walkB = Load-Sprite 'walk_b.png'

$plan = @(
    # name, sprite, 身高, 脚底 y, 中心 x, 透明度
    @('e1', $stand, 1010, 1150, 1010, 1.00),
    @('e2', $walkA, 960, 1136, 1058, 1.00),
    @('e3', $walkB, 870, 1112, 1120, 1.00),
    @('e4', $walkA, 760, 1074, 1186, 0.95),
    @('e5', $walkB, 620, 1022, 1248, 0.85),
    @('e6', $walkA, 470, 968, 1300, 0.60)
)

foreach ($set in @(@('day', $baseDay), @('night', $baseNight))) {
    $tag = $set[0]; $base = $set[1]
    $dir = Join-Path $outRoot $tag
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    foreach ($p in $plan) {
        $name = $p[0]; $spr = $p[1]; $th = $p[2]; $footY = $p[3]; $cx = $p[4]; $op = $p[5]
        $sbox = Get-AlphaBox $spr
        $s = $th / $sbox.Height
        $sw = [int]($sbox.Width * $s); $sh = [int]($sbox.Height * $s)
        $px = [int]($cx - $sw / 2); $py = [int]($footY - $sh)
        $canvas = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $gc = [System.Drawing.Graphics]::FromImage($canvas)
        $gc.Clear([System.Drawing.Color]::Transparent)
        $gc.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $gc.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $gc.DrawImage($base, 0, 0, $W, $H)
        if ($op -lt 1.0) {
            $ia2 = [System.Drawing.Imaging.ImageAttributes]::new()
            $cm2 = New-Object System.Drawing.Imaging.ColorMatrix
            $cm2.Matrix33 = $op
            $ia2.SetColorMatrix($cm2)
            $gc.DrawImage($spr, [System.Drawing.Rectangle]::new($px, $py, $sw, $sh), $sbox.X, $sbox.Y, $sbox.Width, $sbox.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia2)
            $ia2.Dispose()
        }
        else {
            $gc.DrawImage($spr, [System.Drawing.Rectangle]::new($px, $py, $sw, $sh), $sbox.X, $sbox.Y, $sbox.Width, $sbox.Height, [System.Drawing.GraphicsUnit]::Pixel)
        }
        $gc.Dispose()
        $canvas.Save((Join-Path $dir "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        $canvas.Dispose()
        Write-Output ("{0}\{1}.png  sprite {2}x{3} @ {4},{5}" -f $tag, $name, $sw, $sh, $px, $py)
    }
}
$stand.Dispose(); $walkA.Dispose(); $walkB.Dispose(); $baseDay.Dispose(); $baseNight.Dispose()
