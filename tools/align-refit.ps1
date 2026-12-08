# 把新生成的换装帧对齐到原帧的内容包围盒，输出 1400x1250 透明 PNG
# 目的：换装后键盘坐标、头部位置、蒸汽出生点都跟原来一致，不需要改 pet.ps1
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot)
)
Add-Type -AssemblyName System.Drawing

$W = 1400; $H = 1250

function Get-BBox([System.Drawing.Bitmap]$bmp) {
    $minX = $bmp.Width; $minY = $bmp.Height; $maxX = -1; $maxY = -1
    for ($y = 0; $y -lt $bmp.Height; $y += 2) {
        for ($x = 0; $x -lt $bmp.Width; $x += 2) {
            if ($bmp.GetPixel($x, $y).A -gt 12) {
                if ($x -lt $minX) { $minX = $x }
                if ($x -gt $maxX) { $maxX = $x }
                if ($y -lt $minY) { $minY = $y }
                if ($y -gt $maxY) { $maxY = $y }
            }
        }
    }
    return @($minX, $minY, $maxX, $maxY)
}

$pairs = @(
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

$rawDir = Join-Path $Root 'assets\raw5'
$backup = Join-Path $Root 'assets\_backup-navy'
if (-not (Test-Path $backup)) { New-Item -ItemType Directory -Path $backup -Force | Out-Null }

foreach ($p in $pairs) {
    $raw = Join-Path $rawDir $p[0]
    $dst = Join-Path (Join-Path $Root 'assets') $p[1]
    if (-not (Test-Path $raw)) { Write-Output "missing $($p[0])"; continue }

    $src = New-Object System.Drawing.Bitmap $raw
    $old = New-Object System.Drawing.Bitmap $dst
    $ob = Get-BBox $old
    $nb = Get-BBox $src

    $ow = [Math]::Max(1, $ob[2] - $ob[0]); $oh = [Math]::Max(1, $ob[3] - $ob[1])
    $nw = [Math]::Max(1, $nb[2] - $nb[0]); $nh = [Math]::Max(1, $nb[3] - $nb[1])
    $sx = $ow / $nw; $sy = $oh / $nh

    $out = New-Object System.Drawing.Bitmap $W, $H, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($out)
    $g.Clear([System.Drawing.Color]::Transparent)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    # 新图 bbox 的左上角对准老图 bbox 的左上角
    $dx = $ob[0] - $nb[0] * $sx
    $dy = $ob[1] - $nb[1] * $sy
    $destRect = New-Object System.Drawing.RectangleF $dx, $dy, ($src.Width * $sx), ($src.Height * $sy)
    $g.DrawImage($src, $destRect)
    $g.Dispose()

    $bk = Join-Path $backup ($p[1] -replace '\\', '_')
    if (-not (Test-Path $bk)) { Copy-Item $dst $bk -Force }
    $tmp = "$dst.tmp.png"
    $out.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
    $out.Dispose(); $src.Dispose(); $old.Dispose()
    Move-Item $tmp $dst -Force
    Write-Output ("ok {0}  scale {1:N3}/{2:N3}" -f $p[1], $sx, $sy)
}
