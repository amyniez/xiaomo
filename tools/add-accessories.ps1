<#
  给已出的精灵图加小配饰（画在画布坐标上，所有帧位置一致，镜头切换不会跳）：
    - bracelet : 左手腕木珠手串（棕褐圆珠 + 一颗米白大珠 + 金色隔珠）
    - note     : 显示器背面一张黄色便利贴，手写 Jackson Zhao
  用法: add-accessories.ps1 -Root <mopet 根目录> [-Only bracelet|note] [-Out <目录，用于试画预览>]
#>
param(
    [Parameter(Mandatory = $true)][string]$Root,
    [ValidateSet('all', 'bracelet', 'note')][string]$Only = 'all',
    [switch]$WithBracelet,   # 手串默认不画；要画就加这个开关
    [string]$Out = ''
)

Add-Type -AssemblyName System.Drawing

$W = 1400; $H = 1250

# 每帧手腕位置：中心点 + 手串绕的轴角（度，负数是往右上）
$wrist = @{
    'day\idle.png'      = @(800, 530, -13, 1.00)
    'day\typing.png'    = @(794, 526, -12, 1.00)
    'day\typing_l.png'  = @(776, 528, -10, 0.98)
    'day\typing_r.png'  = @(814, 524, -16, 1.00)
    'day\tea.png'       = @(802, 534, -12, 1.00)
    'night\idle.png'    = @(800, 530, -13, 1.00)
    'night\typing.png'  = @(794, 526, -12, 1.00)
    'night\typing_l.png' = @(776, 528, -10, 0.98)
    'night\typing_r.png' = @(814, 524, -16, 1.00)
    'night\tea.png'     = @(802, 534, -12, 1.00)
}

function Draw-Bead($g, $x, $y, $r, $c1, $c2, $hi) {
    # 多层同心圆伪装球体：外圈深、中间本色、左上高光
    for ($i = 10; $i -ge 1; $i--) {
        $t = $i / 10.0
        $rr = $r * $t
        $col = [System.Drawing.Color]::FromArgb(
            [int]($c2.A * (1 - $t) + $c1.A * $t),
            [int]($c2.R * (1 - $t) + $c1.R * $t),
            [int]($c2.G * (1 - $t) + $c1.G * $t),
            [int]($c2.B * (1 - $t) + $c1.B * $t))
        $br = New-Object System.Drawing.SolidBrush $col
        $g.FillEllipse($br, ($x - $rr), ($y - $rr), ($rr * 2), ($rr * 2))
        $br.Dispose()
    }
    # 高光
    $hb = New-Object System.Drawing.SolidBrush $hi
    $g.FillEllipse($hb, ($x - $r * 0.42 - $r * 0.16), ($y - $r * 0.46 - $r * 0.16), ($r * 0.42), ($r * 0.42))
    $hb.Dispose()
}

function Draw-SandalBead($g, $x, $y, $r, $k) {
    # 小叶紫檀：紫红发暗、细密木纹、哑光
    $dark = [System.Drawing.Color]::FromArgb(42, 12, 18)
    $mid = [System.Drawing.Color]::FromArgb(92, 30, 38)
    $lite = [System.Drawing.Color]::FromArgb(132, 56, 62)
    for ($i = 8; $i -ge 1; $i--) {
        $f = $i / 8.0
        $rr = $r * $f
        $col = [System.Drawing.Color]::FromArgb(255,
            [int]($dark.R * (1 - $f) + $lite.R * $f),
            [int]($dark.G * (1 - $f) + $lite.G * $f),
            [int]($dark.B * (1 - $f) + $lite.B * $f))
        if ($f -lt 0.55) { $col = [System.Drawing.Color]::FromArgb(255, [int](($col.R + $mid.R) / 2), [int](($col.G + $mid.G) / 2), [int](($col.B + $mid.B) / 2)) }
        $br = New-Object System.Drawing.SolidBrush $col
        $g.FillEllipse($br, ($x - $rr), ($y - $rr), ($rr * 2), ($rr * 2))
        $br.Dispose()
    }
    $seed = ((($x * 41) + ($y * 29)) % 360)
    $gp = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(70, 58, 18, 24)), (0.7 * $k)
    $g.DrawArc($gp, ($x - $r * 0.80), ($y - $r * 0.80), ($r * 1.60), ($r * 1.60), $seed, 96)
    $g.DrawArc($gp, ($x - $r * 0.56), ($y - $r * 0.56), ($r * 1.12), ($r * 1.12), ($seed + 150), 70)
    $gp.Dispose()
    $hb = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(52, 246, 206, 200))
    $g.FillEllipse($hb, ($x - $r * 0.44), ($y - $r * 0.50), ($r * 0.36), ($r * 0.30)); $hb.Dispose()
    $op = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(140, 38, 8, 14)), (0.9 * $k)
    $g.DrawEllipse($op, ($x - $r), ($y - $r), ($r * 2), ($r * 2)); $op.Dispose()
}
function Add-Bracelet($bmp, $cx, $cy, $ang, $k) {
    # 小叶紫檀细珠三圈：三圈小珠叠在腕上，沿手臂方向错开一点，只画朝向观者的那半圈
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic

    $rad = $ang * [math]::PI / 180
    $vx = [math]::Cos($rad); $vy = [math]::Sin($rad)      # 沿手臂（指向手肘）
    $ux = -$vy; $uy = $vx                                   # 横过手腕

    $a = 26.0 * $k
    $b = $a * 0.52
    $n = 11
    $loops = @(@(-0.42, 0.97), @(0.0, 1.0), @(0.42, 0.97))   # 沿手臂的偏移(比例) + 半径系数

    foreach ($lp in $loops) {
        $off = $lp[0] * $a
        $rc = $lp[1]
        $lcx = $cx + $vx * $off
        $lcy = $cy + $vy * $off
        for ($i = 0; $i -lt $n; $i++) {
            $phi = 2 * [math]::PI * $i / $n
            $px = $lcx + $a * $rc * [math]::Cos($phi) * $ux + $b * [math]::Sin($phi) * $vx
            $py = $lcy + $a * $rc * [math]::Cos($phi) * $uy + $b * [math]::Sin($phi) * $vy
            if (($py - $lcy) -lt (0.02 * $a)) { continue }
            $dep = [math]::Min(1.0, [math]::Max(0.0, (($py - $lcy) / (0.9 * $a))))
            $r = (4.55 + 0.55 * $dep) * $k
            Draw-SandalBead $g $px $py $r $k
        }
    }
    $g.Dispose()
}
. (Join-Path $PSScriptRoot 'lib-note.ps1')   # Add-Note 统一从 lib-note.ps1 来

$files = @()
if ($Only -eq 'all' -or $Only -eq 'bracelet') {
    $files += 'day\idle.png', 'day\typing.png', 'day\typing_l.png', 'day\typing_r.png', 'day\tea.png',
              'night\idle.png', 'night\typing.png', 'night\typing_l.png', 'night\typing_r.png', 'night\tea.png'
}
if ($Only -eq 'all' -or $Only -eq 'note') {
    $files += 'day\sleep.png', 'night\sleep.png', 'night\lamp.png', 'day\idle.png', 'day\typing.png',
              'day\typing_l.png', 'day\typing_r.png', 'day\tea.png',
              'night\idle.png', 'night\typing.png', 'night\typing_l.png', 'night\typing_r.png', 'night\tea.png'
}
$files = $files | Select-Object -Unique

foreach ($f in $files) {
    $p = Join-Path (Join-Path $Root 'assets') $f
    if (-not (Test-Path $p)) { Write-Output "missing $f"; continue }
    $bmp = [System.Drawing.Bitmap]::FromFile($p)
    $canvas = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gc = [System.Drawing.Graphics]::FromImage($canvas)
    $gc.Clear([System.Drawing.Color]::Transparent)
    $gc.DrawImage($bmp, 0, 0, $W, $H)
    $gc.Dispose(); $bmp.Dispose()

    if ($WithBracelet -and $wrist.ContainsKey($f)) { $wv = $wrist[$f]; Add-Bracelet $canvas $wv[0] $wv[1] $wv[2] $wv[3] }
    Add-Note $canvas

    $target = if ($Out) { New-Item -ItemType Directory -Force -Path $Out | Out-Null; Join-Path $Out ($f -replace '\\', '_') } else { $p }
    $tmp = "$target.tmp.png"
    $canvas.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
    $canvas.Dispose()
    Move-Item $tmp $target -Force
    Write-Output "ok $f"
}
