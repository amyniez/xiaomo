# 去掉透明区里残留的小白点（生成图边缘的碎屑）
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [int]$MinArea = 150
)
Add-Type -AssemblyName System.Drawing

$W = 1400; $H = 1250
$files = @()
foreach ($set in @('day', 'night')) {
    foreach ($state in @('idle', 'typing', 'typing_l', 'typing_r', 'tea', 'sleep', 'lamp')) {
        $p = Join-Path $Root "assets\$set\$state.png"
        if (Test-Path -LiteralPath $p) { $files += $p }
    }
}

foreach ($f in $files) {
    $bmp = New-Object System.Drawing.Bitmap $f
    $rect = New-Object System.Drawing.Rectangle 0, 0, $W, $H
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $H)
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)

    $seen = New-Object 'bool[]' ($W * $H)
    $removed = 0
    # 先削掉白边：半透明 + 浅色 = 抠图留下的白晕，直接打掉
    for ($y = 0; $y -lt $H; $y++) {
        for ($x = 0; $x -lt $W; $x++) {
            $i = $y * $stride + $x * 4
            $a = $bytes[$i + 3]
            if ($a -eq 0 -or $a -ge 205) { continue }
            $b0 = $bytes[$i]; $g0 = $bytes[$i + 1]; $r0 = $bytes[$i + 2]
            $lum = 0.299 * $r0 + 0.587 * $g0 + 0.114 * $b0
            $mx = [math]::Max($r0, [math]::Max($g0, $b0))
            $mn = [math]::Min($r0, [math]::Min($g0, $b0))
            if ($lum -ge 185 -and ($mx - $mn) -le 30) { $bytes[$i + 3] = 0 }
        }
    }
    for ($y0 = 0; $y0 -lt $H; $y0++) {
        for ($x0 = 0; $x0 -lt $W; $x0++) {
            $idx0 = $y0 * $W + $x0
            if ($seen[$idx0]) { continue }
            if ($bytes[$y0 * $stride + $x0 * 4 + 3] -lt 8) { $seen[$idx0] = $true; continue }
            # BFS 收集一个连通块
            $comp = New-Object System.Collections.Generic.List[int]
            $stack = New-Object System.Collections.Generic.Stack[int]
            $stack.Push($idx0); $seen[$idx0] = $true
            while ($stack.Count -gt 0) {
                $idx = $stack.Pop()
                $x = $idx % $W; $y = [int](($idx - $x) / $W)
                $comp.Add($idx)
                for ($d = 0; $d -lt 4; $d++) {
                    $nx = $x; $ny = $y
                    if ($d -eq 0) { $nx = $x - 1 } elseif ($d -eq 1) { $nx = $x + 1 } elseif ($d -eq 2) { $ny = $y - 1 } else { $ny = $y + 1 }
                    if ($nx -lt 0 -or $nx -ge $W -or $ny -lt 0 -or $ny -ge $H) { continue }
                    $nidx = $ny * $W + $nx
                    if ($seen[$nidx]) { continue }
                    if ($bytes[$ny * $stride + $nx * 4 + 3] -lt 8) { $seen[$nidx] = $true; continue }
                    $seen[$nidx] = $true
                    $stack.Push($nidx)
                }
            }
            if ($comp.Count -lt $MinArea) {
                foreach ($idx in $comp) {
                    $x = $idx % $W; $y = [int](($idx - $x) / $W)
                    $bytes[$y * $stride + $x * 4 + 3] = 0
                    $removed++
                }
            }
        }
    }
    [Runtime.InteropServices.Marshal]::Copy($bytes, 0, $data.Scan0, $bytes.Length)
    $bmp.UnlockBits($data)
    $tmp = "$f.tmp.png"
    $bmp.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Move-Item $tmp $f -Force
    Write-Output ("{0}: 清掉 {1} 像素" -f (Split-Path $f -Leaf), $removed)
}
