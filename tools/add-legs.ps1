# 把"桌子下的一双腿"合成进所有帧
# 来源：用 image_edit 在 day/idle 上补腿得到的新图（带透明通道），
#       这里抠出"相对原图新增"的那部分像素（腿部），按同一位置贴到昼夜两套的所有帧上，
#       保证切换状态时腿不会乱跳，也不会把原来的桌腿、阴影糊上一层。
param(
    [string]$Source = "$env:TEMP\legs_test2.png",
    [string]$Root   = (Split-Path -Parent $PSScriptRoot),
    [int]$ShiftX = 0
)

Add-Type -AssemblyName System.Drawing

$W = 1400; $H = 1250
# 只处理这块区域（1400x1250 画布坐标），避免全图逐像素太慢
$ROI = New-Object System.Drawing.Rectangle (200 + $ShiftX), 700, 800, 550

$refPath = Join-Path $Root 'assets\_backup-nolegs\day_idle.png'

$src = New-Object System.Drawing.Bitmap $Source
# 先铺白底再画：模型出的图带透明通道，直接画到透明画布上会得到"黑色"像素
$flat = New-Object System.Drawing.Bitmap $W, $H, ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g = [System.Drawing.Graphics]::FromImage($flat)
$g.Clear([System.Drawing.Color]::White)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.DrawImage($src, 0, 0, $W, $H)
$g.Dispose()
$src.Dispose()

$ref = New-Object System.Drawing.Bitmap $refPath

function Build-Sprite([double]$dim) {
    $sp = New-Object System.Drawing.Bitmap $W, $H, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    for ($y = $ROI.Top; $y -lt ($ROI.Top + $ROI.Height); $y++) {
        for ($x = $ROI.Left; $x -lt ($ROI.Left + $ROI.Width); $x++) {
            $c = $flat.GetPixel($x - $ShiftX, $y)
            $min = [Math]::Min($c.R, [Math]::Min($c.G, $c.B))
            $max = [Math]::Max($c.R, [Math]::Max($c.G, $c.B))
            # 纯白（背景）→ 透明；越白越透明，边缘留一点柔和过渡
            $w = ($min - 205) / 50.0
            if ($max - $min -gt 18) { $w = [Math]::Min($w, 0.35) }
            $w = [Math]::Max(0, [Math]::Min(1, $w))
            $a = [int](255 * (1 - $w))
            if ($a -lt 10) { continue }

            # 只贴"相对原图真正变了"的像素，否则会把原图的桌腿、阴影又糊一遍，留下接缝
            $r0 = $ref.GetPixel($x, $y)
            if ($r0.A -lt 12) {
                $k = 1.0
            } else {
                $d = [Math]::Abs($c.R - $r0.R) + [Math]::Abs($c.G - $r0.G) + [Math]::Abs($c.B - $r0.B)
                $k = [Math]::Min(1.0, [Math]::Max(0.0, ($d - 26) / 40.0))
            }
            $a = [int]($a * $k)
            if ($a -lt 10) { continue }

            $sp.SetPixel($x, $y, [System.Drawing.Color]::FromArgb($a,
                [int]($c.R * $dim), [int]($c.G * $dim), [int]($c.B * $dim)))
        }
    }
    return $sp
}

# 白天用原色，夜晚压暗一点
$spriteDay = Build-Sprite 1.0
$spriteNight = Build-Sprite 0.52

$targets = @{
    'day\idle.png'      = $spriteDay
    'day\typing.png'    = $spriteDay
    'day\typing_l.png'  = $spriteDay
    'day\typing_r.png'  = $spriteDay
    'day\tea.png'       = $spriteDay
    'day\sleep.png'     = $spriteDay
    'night\idle.png'    = $spriteNight
    'night\typing.png'  = $spriteNight
    'night\typing_l.png'= $spriteNight
    'night\typing_r.png'= $spriteNight
    'night\tea.png'     = $spriteNight
    'night\sleep.png'   = $spriteNight
    'night\lamp.png'    = $spriteNight
}

$backup = Join-Path $Root 'assets\_backup-nolegs'
if (-not (Test-Path $backup)) { New-Item -ItemType Directory -Path $backup -Force | Out-Null }

foreach ($rel in $targets.Keys) {
    $p = Join-Path (Join-Path $Root 'assets') $rel
    if (-not (Test-Path $p)) { Write-Output "skip $rel"; continue }
    $bk = Join-Path $backup ($rel -replace '\\', '_')
    if (-not (Test-Path $bk)) { Copy-Item $p $bk -Force }
    $frame = New-Object System.Drawing.Bitmap $p
    $gg = [System.Drawing.Graphics]::FromImage($frame)
    $gg.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
    $gg.DrawImage($targets[$rel], 0, 0, $W, $H)
    $gg.Dispose()
    $tmp = "$p.tmp.png"
    $frame.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
    $frame.Dispose()
    Move-Item $tmp $p -Force
    Write-Output "ok $rel"
}

$spriteDay.Dispose(); $spriteNight.Dispose(); $flat.Dispose(); $ref.Dispose()
