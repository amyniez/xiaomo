<#
  台灯光斑修正：
  1. 把白天/夜里台灯溢出来那块"实心奶白斑"整块抠掉（只在灯的 ROI 内，遇到底色透明的连通区才吃，
     所以灯罩内部的亮面、头发、衬衫都不会被误伤；灯罩内部另加保护框）。
  2. 在精灵图下面垫一层程序画的柔和暖光（高斯衰减，峰值 alpha 约 0.45），再把精灵图盖上去，
     显示器、灯罩这些不透明的东西自然把光挡住，只在空气里看到一层"透明但没全透明"的光。
  调用: fix-lamp.ps1 -Root <mopet 根目录>
#>
param([Parameter(Mandatory = $true)][string]$Root)

Add-Type -AssemblyName System.Drawing

$W = 1400; $H = 1250

# 需要处理的帧（只有亮灯的夜里有光斑）
$files = @(
    'night\idle.png', 'night\typing.png', 'night\typing_l.png', 'night\typing_r.png',
    'night\tea.png', 'night\sleep.png', 'night\lamp.png'
)

# ROI（画布坐标）：灯罩下方到显示器右上的那片空气
$rx0 = 40; $ry0 = 40; $rx1 = 720; $ry1 = 520
# 保护框：灯罩内部的发光面，不许抠
$px0 = 348; $py0 = 118; $px1 = 472; $py1 = 182

# ── 柔光层（1/4 分辨率算高斯，再双三次放大，天然没有硬边）────────────────
$qw = [int]($W / 4); $qh = [int]($H / 4)
$blobs = @(
    @{ cx = 428; cy = 186; sx = 56; sy = 36; a = 0.62 },   # 灯口最亮处
    @{ cx = 472; cy = 232; sx = 56; sy = 54; a = 0.40 },   # 光锥上段
    @{ cx = 522; cy = 300; sx = 70; sy = 66; a = 0.24 },   # 光锥中段
    @{ cx = 578; cy = 378; sx = 84; sy = 70; a = 0.13 }    # 光锥下段，散到桌面就没了
)

function New-GlowBitmap {
    $q = [System.Drawing.Bitmap]::new($qw, $qh, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $qd = $q.LockBits([System.Drawing.Rectangle]::new(0, 0, $qw, $qh), [System.Drawing.Imaging.ImageLockMode]::WriteOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $qd.Stride
    $buf = [byte[]]::new($stride * $qh)
    for ($y = 0; $y -lt $qh; $y++) {
        for ($x = 0; $x -lt $qw; $x++) {
            $cx = $x * 4; $cy = $y * 4
            $acc = 0.0
            foreach ($b in $blobs) {
                $dx = ($cx - $b.cx) / $b.sx
                $dy = ($cy - $b.cy) / $b.sy
                $acc += $b.a * [math]::Exp(-($dx * $dx + $dy * $dy) * 0.5)
            }
            if ($acc -le 0.0) { continue }
            $a = [int]([math]::Min(1.0, $acc) * 255)
            if ($a -lt 2) { continue }
            $i = $y * $stride + $x * 4
            # 暖光：偏黄，靠灯口更黄一点
            $warm = [math]::Min(1.0, $acc / 0.34)
            $buf[$i] = [byte](140 + 24 * $warm)      # B
            $buf[$i + 1] = [byte](210 + 16 * $warm)  # G
            $buf[$i + 2] = 255                       # R
            $buf[$i + 3] = [byte]$a
        }
    }
    [Runtime.InteropServices.Marshal]::Copy($buf, 0, $qd.Scan0, $buf.Length)
    $q.UnlockBits($qd)
    $full = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($full)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.DrawImage($q, 0, 0, $W, $H)
    $g.Dispose(); $q.Dispose()
    return $full
}

$glow = New-GlowBitmap

function Clear-Patch([System.Drawing.Bitmap]$bmp) {
    $rc = [System.Drawing.Rectangle]::new(0, 0, $W, $H)
    $d = $bmp.LockBits($rc, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $d.Stride
    $buf = [byte[]]::new($stride * $H)
    [Runtime.InteropServices.Marshal]::Copy($d.Scan0, $buf, 0, $buf.Length)

    $seen = [bool[]]::new($W * $H)
    $stack = [System.Collections.Generic.Stack[int]]::new()
    # 种子：整个透明区域（只看 ROI 外一圈也够，直接扫全图更稳）
    for ($y = 0; $y -lt $H; $y++) {
        $row = $y * $stride
        for ($x = 0; $x -lt $W; $x++) {
            if ($buf[$row + $x * 4 + 3] -lt 6) {
                $seen[$y * $W + $x] = $true
                $stack.Push($y * $W + $x)
            }
        }
    }
    $killed = 0
    $dxs = -1, 1, 0, 0
    $dys = 0, 0, -1, 1
    while ($stack.Count -gt 0) {
        $p = $stack.Pop()
        $y = [int][math]::Floor($p / $w); $x = $p - $y * $W
        for ($k = 0; $k -lt 4; $k++) {
            $nx = $x + $dxs[$k]; $ny = $y + $dys[$k]
            if ($nx -lt $rx0 -or $nx -ge $rx1 -or $ny -lt $ry0 -or $ny -ge $ry1) { continue }
            $np = $ny * $W + $nx
            if ($seen[$np]) { continue }
            if ($nx -ge $px0 -and $nx -lt $px1 -and $ny -ge $py0 -and $ny -lt $py1) { continue }
            $i = $ny * $stride + $nx * 4
            if ($buf[$i + 3] -lt 6) { $seen[$np] = $true; $stack.Push($np); continue }
            $b0 = $buf[$i]; $g0 = $buf[$i + 1]; $r0 = $buf[$i + 2]
            $lum = 0.299 * $r0 + 0.587 * $g0 + 0.114 * $b0
            $mx = [math]::Max($r0, [math]::Max($g0, $b0))
            $mn = [math]::Min($r0, [math]::Min($g0, $b0))
            if ($lum -ge 178 -and ($mx - $mn) -le 92) {
                $buf[$i + 3] = 0
                $killed++
                $seen[$np] = $true
                $stack.Push($np)
            }
        }
    }
    [Runtime.InteropServices.Marshal]::Copy($buf, 0, $d.Scan0, $buf.Length)
    $bmp.UnlockBits($d)
    return $killed
}

foreach ($f in $files) {
    $p = Join-Path (Join-Path $Root 'assets') $f
    if (-not (Test-Path $p)) { Write-Output "missing $f"; continue }
    $src = [System.Drawing.Bitmap]::FromFile($p)
    $sprite = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gs = [System.Drawing.Graphics]::FromImage($sprite)
    $gs.DrawImage($src, 0, 0, $W, $H)
    $gs.Dispose(); $src.Dispose()

    $killed = Clear-Patch $sprite

    $out = [System.Drawing.Bitmap]::new($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $go = [System.Drawing.Graphics]::FromImage($out)
    $go.Clear([System.Drawing.Color]::Transparent)
    $go.DrawImage($glow, 0, 0, $W, $H)
    $go.DrawImage($sprite, 0, 0, $W, $H)
    $go.Dispose()
    $sprite.Dispose()

    $tmp = "$p.tmp.png"
    $out.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
    $out.Dispose()
    Move-Item $tmp $p -Force
    Write-Output ("lamp ok {0}  killed={1}" -f $f, $killed)
}
$glow.Dispose()
