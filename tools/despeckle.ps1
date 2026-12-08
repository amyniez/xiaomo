param([int]$MinArea = 80)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent $PSScriptRoot
$files = @()
foreach ($set in @('day', 'night')) {
    foreach ($state in @('idle', 'typing', 'tea', 'sleep', 'lamp')) {
        $p = Join-Path $root "assets\$set\$state.png"
        if (Test-Path -LiteralPath $p) { $files += $p }
    }
}

foreach ($f in $files) {
    $img = [System.Drawing.Image]::FromFile($f)
    $w = $img.Width; $h = $img.Height
    $bmp = New-Object System.Drawing.Bitmap $w, $h, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.DrawImage($img, (New-Object System.Drawing.Rectangle 0, 0, $w, $h))
    $g.Dispose(); $img.Dispose()

    $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $bytes = New-Object byte[] ($stride * $h)
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)

    $seen = New-Object 'bool[]' ($w * $h)
    $removed = 0
    $stack = New-Object System.Collections.Generic.Stack[int]
    $comp = New-Object System.Collections.Generic.List[int]

    for ($i = 0; $i -lt ($w * $h); $i++) {
        if ($seen[$i]) { continue }
        $x0 = $i % $w; $y0 = [int](($i - $x0) / $w)
        $a0 = $bytes[$y0 * $stride + $x0 * 4 + 3]
        $seen[$i] = $true
        if ($a0 -le 8) { continue }
        $comp.Clear()
        $stack.Push($i)
        while ($stack.Count -gt 0) {
            $idx = $stack.Pop()
            $comp.Add($idx)
            $x = $idx % $w; $y = [int](($idx - $x) / $w)
            for ($dy = -1; $dy -le 1; $dy++) {
                $ny = $y + $dy
                if ($ny -lt 0 -or $ny -ge $h) { continue }
                for ($dx = -1; $dx -le 1; $dx++) {
                    $nx = $x + $dx
                    if ($nx -lt 0 -or $nx -ge $w) { continue }
                    $nidx = $ny * $w + $nx
                    if ($seen[$nidx]) { continue }
                    if ($bytes[$ny * $stride + $nx * 4 + 3] -le 8) { $seen[$nidx] = $true; continue }
                    $seen[$nidx] = $true
                    $stack.Push($nidx)
                }
            }
        }
        if ($comp.Count -lt $MinArea) {
            foreach ($idx in $comp) {
                $x = $idx % $w; $y = [int](($idx - $x) / $w)
                $bytes[$y * $stride + $x * 4 + 3] = 0
                $removed++
            }
        }
    }

    [Runtime.InteropServices.Marshal]::Copy($bytes, 0, $data.Scan0, $bytes.Length)
    $bmp.UnlockBits($data)
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()

    $name = Split-Path $f -Leaf
    $setName = Split-Path (Split-Path $f -Parent) -Leaf
    "despeckle $setName/$name : removed $removed px"
    Copy-Item -LiteralPath $f -Destination (Join-Path $root "ui\assets\$setName\$name") -Force
}
"done"
