# 显示器背面那张黄色便利贴（在 1400x1250 画布坐标上画，所有帧位置完全一致）
function Add-Note([System.Drawing.Bitmap]$bmp) {
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit

    $nw = 154; $nh = 134
    $note = [System.Drawing.Bitmap]::new($nw, $nh, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gn = [System.Drawing.Graphics]::FromImage($note)
    $gn.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $gn.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $gn.Clear([System.Drawing.Color]::Transparent)

    $paper = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $paper.AddRectangle([System.Drawing.Rectangle]::new(3, 3, $nw - 6, $nh - 10))
    $pgb = [System.Drawing.Drawing2D.LinearGradientBrush]::new([System.Drawing.Point]::new(0, 0), [System.Drawing.Point]::new(0, $nh), [System.Drawing.Color]::FromArgb(252, 236, 150), [System.Drawing.Color]::FromArgb(240, 214, 108))
    $gn.FillPath($pgb, $paper); $pgb.Dispose(); $paper.Dispose()

    $curl = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $curl.AddPolygon([System.Drawing.Point[]]@(
            [System.Drawing.Point]::new(($nw - 46), ($nh - 7)),
            [System.Drawing.Point]::new(($nw - 3), ($nh - 7)),
            [System.Drawing.Point]::new(($nw - 3), ($nh - 46))))
    $cb = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(214, 186, 92))
    $gn.FillPath($cb, $curl); $cb.Dispose(); $curl.Dispose()

    $font = $null
    foreach ($fn in @('Segoe Script', 'Bradley Hand ITC', 'Comic Sans MS')) {
        $f2 = New-Object System.Drawing.Font $fn, 24, ([System.Drawing.FontStyle]::Regular), ([System.Drawing.GraphicsUnit]::Pixel)
        if ($f2.Name -eq $fn) { $font = $f2; break }
        $f2.Dispose()
    }
    if (-not $font) { $font = New-Object System.Drawing.Font 'Segoe Print', 24, ([System.Drawing.FontStyle]::Regular), ([System.Drawing.GraphicsUnit]::Pixel) }
    $tb = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(52, 56, 72))
    $gn.DrawString("Jackson", $font, $tb, 14, 20)
    $gn.DrawString("Zhao", $font, $tb, 37, 60)
    $tb.Dispose(); $font.Dispose()
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(60, 150, 120, 40)), 1
    $gn.DrawRectangle($pen, 3, 3, $nw - 7, $nh - 11); $pen.Dispose()
    $gn.Dispose()

    # 贴到显示器背板上：按背板的透视方向做仿射（u 沿背板顶边、v 沿背板左边），
    # 这样便利贴和屏幕是同一个倾角，而不是平贴在画面上。
    $ox = 300.0; $oy = 215.0          # 背板左上角
    $ux = 250.0; $uy = 84.0           # 背板横向（向右略下斜，跟着顶边走）
    $vx = 32.0; $vy = 245.0           # 背板纵向（向下略右斜，跟着左边走）
    $fx = 0.05; $fy = 0.09            # 便利贴左上角在背板上的位置（比例）
    $fw = 0.46; $fh = 0.44            # 便利贴占背板宽高的比例

    $px = $ox + $fx * $ux + $fy * $vx
    $py = $oy + $fx * $uy + $fy * $vy
    $m11 = $fw * $ux / $nw; $m12 = $fw * $uy / $nw
    $m21 = $fh * $vx / $nh; $m22 = $fh * $vy / $nh
    $g.Transform = [System.Drawing.Drawing2D.Matrix]::new([single]$m11, [single]$m12, [single]$m21, [single]$m22, [single]$px, [single]$py)
    $shadow = [System.Drawing.Imaging.ImageAttributes]::new()
    $m = New-Object System.Drawing.Imaging.ColorMatrix
    $m.Matrix00 = 0; $m.Matrix11 = 0; $m.Matrix22 = 0; $m.Matrix33 = 0.35; $m.Matrix44 = 1
    $shadow.SetColorMatrix($m)
    $g.DrawImage($note, [System.Drawing.Rectangle]::new(5, 7, $nw, $nh), 0, 0, $nw, $nh, [System.Drawing.GraphicsUnit]::Pixel, $shadow)
    $shadow.Dispose()
    $g.DrawImage($note, 0, 0, $nw, $nh)
    $g.ResetTransform()
    $g.Dispose()
    $note.Dispose()
}
