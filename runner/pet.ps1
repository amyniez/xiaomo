# 小墨 · 桌面宠物（免安装运行版）
# 仅需 Windows 自带的 .NET Framework / WPF，无需 Node、Rust 或任何第三方库。
# 用法：双击「运行小墨.bat」，或在本文件所在目录执行
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\runner\pet.ps1

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public class MoPetNative
{
    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X; public int Y; }

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT r);

    [DllImport("user32.dll")]
    public static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);

    [DllImport("user32.dll")]
    public static extern short GetAsyncKeyState(int vKey);

    // 一次取回整张键盘状态，比逐键调用 GetAsyncKeyState 便宜得多
    [DllImport("user32.dll")]
    public static extern bool GetKeyboardState(byte[] lpKeyState);

    [DllImport("user32.dll")]
    public static extern bool GetCursorPos(out POINT p);

    [DllImport("user32.dll")]
    public static extern int GetWindowLong(IntPtr hWnd, int nIndex);

    [DllImport("user32.dll")]
    public static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);

    [DllImport("user32.dll")]
    public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);

    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();

    [DllImport("user32.dll")]
    public static extern uint GetDpiForWindow(IntPtr hWnd);

    // 物理像素口径的工作区/虚拟屏，用来做定位（避免高分屏下 DIP 与像素混算）
    [DllImport("user32.dll")]
    public static extern bool SystemParametersInfo(uint action, uint param, ref RECT r, uint winIni);

    [DllImport("user32.dll")]
    public static extern int GetSystemMetrics(int index);

    [DllImport("shcore.dll")]
    public static extern int GetProcessDpiAwareness(IntPtr hProcess, out int awareness);
}
"@

# 必须在加载 WPF 之前声明 DPI 感知，否则高分屏下窗口尺寸与坐标会被虚拟化
$dpiOk = $false
try { $dpiOk = [MoPetNative]::SetProcessDpiAwarenessContext([IntPtr](-4)) } catch { }
if (-not $dpiOk) { try { [void][MoPetNative]::SetProcessDPIAware() } catch { } }

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$ErrorActionPreference = 'Stop'

$script:Root = Split-Path -Parent $PSScriptRoot
$script:AssetDir = Join-Path $script:Root 'assets'
$script:ConfigDir = Join-Path $env:APPDATA 'local.mopet.app'
$script:ConfigFile = Join-Path $script:ConfigDir 'settings.json'

$script:BaseW = 336
$script:BaseH = 300
$script:Scale = 1.0
$script:Paused = $false
$script:ClickThrough = $false
$script:State = 'idle'
$script:LastInput = Get-Date
$script:TypingUntil = Get-Date
$script:LastTea = (Get-Date).AddMinutes(-10)
$script:TeaDone = $false
$script:FrontIsA = $true
$script:ShownFrame = 'idle'
$script:Exiting = $false
$script:KeyZone = 'c'
$script:KeyStamps = New-Object System.Collections.ArrayList
$script:SteamUntil = [DateTime]::MinValue
$script:LastFrameSwap = [DateTime]::MinValue
$script:Hwnd = [IntPtr]::Zero
$script:AlwaysOnTop = $true
$script:AutoStart = $false
$script:Keycap = $true
$script:lastSave = [DateTime]::MinValue
$script:SettingsWin = $null

# ---------------------------- 配置读写 ----------------------------
function Load-Config {
    try {
        if (Test-Path -LiteralPath $script:ConfigFile) {
            $cfg = Get-Content -LiteralPath $script:ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($cfg.scale) { $script:Scale = [double]$cfg.scale }
            if ($cfg.always_on_top -ne $null) { $script:AlwaysOnTop = [bool]$cfg.always_on_top }
            if ($cfg.keycap -ne $null) { $script:Keycap = [bool]$cfg.keycap }
            if ($cfg.autostart -ne $null) { $script:AutoStart = [bool]$cfg.autostart }
            return $cfg
        }
    } catch { }
    return $null
}

function Save-Config {
    param([switch]$Force)
    if (-not $Force -and ((Get-Date) - $script:lastSave).TotalMilliseconds -lt 400) { return }
    try {
        if (-not (Test-Path -LiteralPath $script:ConfigDir)) {
            New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null
        }
        $cfg = [ordered]@{
            scale          = [math]::Round($script:Scale, 2)
            x              = [int]$script:Window.Left
            y              = [int]([Math]::Max(0, $script:Window.Top + $script:SteamRoom))
            always_on_top  = [bool]$script:AlwaysOnTop
            autostart      = [bool]$script:AutoStart
            keycap         = [bool]$script:Keycap
            typing_react   = $true
            mouse_follow   = $true
        }
        $cfg | ConvertTo-Json | Set-Content -LiteralPath $script:ConfigFile -Encoding UTF8
        $script:lastSave = Get-Date
    } catch { }
}

# ---------------------------- 素材 ----------------------------
function Load-Bitmap([string]$path) {
    $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
    $bmp.BeginInit()
    $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $bmp.UriSource = New-Object System.Uri($path)
    $bmp.EndInit()
    $bmp.Freeze()
    return $bmp
}

$script:DayFrames = @{
    idle   = Load-Bitmap (Join-Path $script:AssetDir 'day\idle.png')
    typing = Load-Bitmap (Join-Path $script:AssetDir 'day\typing.png')
    typing_l = Load-Bitmap (Join-Path $script:AssetDir 'day\typing_l.png')
    typing_r = Load-Bitmap (Join-Path $script:AssetDir 'day\typing_r.png')
    patch_l = Load-Bitmap (Join-Path $script:AssetDir 'day\patch_l.png')
    patch_r = Load-Bitmap (Join-Path $script:AssetDir 'day\patch_r.png')
    tea    = Load-Bitmap (Join-Path $script:AssetDir 'day\tea.png')
    sleep  = Load-Bitmap (Join-Path $script:AssetDir 'day\sleep.png')
}
$script:NightFrames = @{
    idle   = Load-Bitmap (Join-Path $script:AssetDir 'night\idle.png')
    typing = Load-Bitmap (Join-Path $script:AssetDir 'night\typing.png')
    typing_l = Load-Bitmap (Join-Path $script:AssetDir 'night\typing_l.png')
    typing_r = Load-Bitmap (Join-Path $script:AssetDir 'night\typing_r.png')
    patch_l = Load-Bitmap (Join-Path $script:AssetDir 'night\patch_l.png')
    patch_r = Load-Bitmap (Join-Path $script:AssetDir 'night\patch_r.png')
    tea    = Load-Bitmap (Join-Path $script:AssetDir 'night\tea.png')
    sleep  = Load-Bitmap (Join-Path $script:AssetDir 'night\sleep.png')
    lamp   = Load-Bitmap (Join-Path $script:AssetDir 'night\lamp.png')
}

# 手部贴片在画布上的矩形（tools/build_hands.py 生成的坐标）
$script:PatchRect = @{ x = 470; y = 340; w = 540; h = 300 }

# 7:00-18:00 白天套，18:00-次日 7:00 夜晚套
function Test-NightTime {
    $hour = (Get-Date).Hour
    return ($hour -ge 18 -or $hour -lt 7)
}

$script:IsNight = Test-NightTime
$script:Frames = if ($script:IsNight) { $script:NightFrames } else { $script:DayFrames }

# 下班离场：起身 → 说下班 → 转身走 → 走出画面
$script:ExitDay = @()
$script:ExitNight = @()
for ($i = 1; $i -le 6; $i++) {
    $script:ExitDay += Load-Bitmap (Join-Path $script:AssetDir "exit\day\e$i.png")
    $script:ExitNight += Load-Bitmap (Join-Path $script:AssetDir "exit\night\e$i.png")
}

# ---------------------------- 窗口 ----------------------------
$cfg = Load-Config

$win = New-Object System.Windows.Window
$win.WindowStyle = [System.Windows.WindowStyle]::None
$win.AllowsTransparency = $true
$win.Background = [System.Windows.Media.Brushes]::Transparent
$win.Topmost = $true
$win.ShowInTaskbar = $false
$win.ResizeMode = [System.Windows.ResizeMode]::NoResize
$win.UseLayoutRounding = $true
$win.SnapsToDevicePixels = $true

# 头顶冒烟要往上飘，而人物发顶几乎贴着窗口上沿。以前是冒烟时临时加高窗口再收回，
# 每改一次窗口尺寸，整块分层窗口都要重画一遍，屏幕上看就是“闪一下”。
# 现在开局就把这块透明空当一次给足，运行中窗口尺寸不再变化。
function Get-SteamRoomPx {
    return [Math]::Round($script:BaseH * $script:Scale * 0.22)
}
$script:SteamRoom = Get-SteamRoomPx

$win.Width = $script:BaseW * $script:Scale
$win.Height = $script:BaseH * $script:Scale + $script:SteamRoom
$win.WindowStartupLocation = [System.Windows.WindowStartupLocation]::Manual
if ($cfg -and $cfg.always_on_top -eq $false) { $win.Topmost = $false; $script:AlwaysOnTop = $false }

if ($cfg -and $cfg.x -ne $null -and $cfg.y -ne $null) {
    $win.Left = [double]$cfg.x
    # 配置里存的是画面顶部（不含头顶那块透明空当），这里换回窗口左上角
    $win.Top = [double]$cfg.y - $script:SteamRoom
} else {
    $win.Left = 60
    $win.Top = 60
}

$script:Window = $win

$rootGrid = New-Object System.Windows.Controls.Grid
$win.Content = $rootGrid

$scaleT = New-Object System.Windows.Media.ScaleTransform 1, 1
$moveT = New-Object System.Windows.Media.TranslateTransform 0, 0
$group = New-Object System.Windows.Media.TransformGroup
$group.Children.Add($scaleT) | Out-Null
$group.Children.Add($moveT) | Out-Null
$rootGrid.RenderTransform = $group
$rootGrid.RenderTransformOrigin = New-Object System.Windows.Point 0.5, 1

$imgA = New-Object System.Windows.Controls.Image
$imgA.Stretch = [System.Windows.Media.Stretch]::Uniform
$imgA.VerticalAlignment = 'Bottom'
$imgA.Height = $script:BaseH * $script:Scale
$imgA.Source = $script:Frames['idle']
$imgA.UseLayoutRounding = $true
[System.Windows.Media.RenderOptions]::SetBitmapScalingMode($imgA, [System.Windows.Media.BitmapScalingMode]::HighQuality)
$imgB = New-Object System.Windows.Controls.Image
$imgB.Stretch = [System.Windows.Media.Stretch]::Uniform
$imgB.VerticalAlignment = 'Bottom'
$imgB.Height = $script:BaseH * $script:Scale
$imgB.Opacity = 0
$rootGrid.Children.Add($imgA) | Out-Null
$rootGrid.Children.Add($imgB) | Out-Null

$canvas = New-Object System.Windows.Controls.Canvas
$canvas.IsHitTestVisible = $false
$canvas.Background = $null
$rootGrid.Children.Add($canvas) | Out-Null

# 原来这里让整棵树做 1.0→1.009 的持续缩放呼吸。分层透明窗口上做全画布动画，
# 每一帧都要重采样整张位图，是“打字时画面闪、糊”的主因，这里直接去掉呼吸。
$scaleT.ScaleY = 1.0

# 手部贴片：底色永远是同一张 typing 图，只有手那块用带羽化的贴片替换，
# 这样换手时除了手以外一个像素都不动，画面不会整屏抖。
$handImg = New-Object System.Windows.Controls.Image
$handImg.Stretch = [System.Windows.Media.Stretch]::Fill
$handImg.IsHitTestVisible = $false
$handImg.Visibility = [System.Windows.Visibility]::Collapsed
[System.Windows.Media.RenderOptions]::SetBitmapScalingMode($handImg, [System.Windows.Media.BitmapScalingMode]::HighQuality)
$canvas.Children.Add($handImg) | Out-Null
$script:HandShown = ''

function Layout-HandPatch {
    $ih = [Math]::Max(1.0, $script:BaseH * $script:Scale)
    $iw = $ih * ($script:CanvasW / $script:CanvasH)
    $offX = ($win.ActualWidth - $iw) / 2.0
    $offY = [Math]::Max(0.0, $win.ActualHeight - $ih)
    $sx = $iw / $script:CanvasW
    $sy = $ih / $script:CanvasH
    $p = $script:PatchRect
    [System.Windows.Controls.Canvas]::SetLeft($handImg, $offX + $p.x * $sx)
    [System.Windows.Controls.Canvas]::SetTop($handImg, $offY + $p.y * $sy)
    $handImg.Width = $p.w * $sx
    $handImg.Height = $p.h * $sy
}

function Show-Hand([string]$which) {
    if ($which -eq '') {
        if ($handImg.Visibility -ne [System.Windows.Visibility]::Collapsed) {
            $handImg.Visibility = [System.Windows.Visibility]::Collapsed
        }
        $script:HandShown = ''
        return
    }
    if ($which -eq $script:HandShown) { return }
    $bmp = $null
    try { $bmp = $script:Frames["patch_$which"] } catch { $bmp = $null }
    if (-not $bmp) { return }
    $script:HandShown = $which
    Layout-HandPatch
    if ($handImg.Source -ne $bmp) { $handImg.Source = $bmp }
    if ($handImg.Visibility -ne [System.Windows.Visibility]::Visible) {
        $handImg.Visibility = [System.Windows.Visibility]::Visible
    }
}

# ---------------------------- 状态机 ----------------------------
# 直接换图，不做交叉淡入：逐键切换时交叉淡入会让整张图反复变暗，看起来就是闪一下
function Show-Frame($key) {
    $bmp = $script:Frames[$key]
    if (-not $bmp) { return }
    if ($imgA.Source -ne $bmp) { $imgA.Source = $bmp }
    if ($imgA.Opacity -ne 1) { $imgA.Opacity = 1 }
    if ($imgB.Opacity -ne 0) { $imgB.Opacity = 0 }
    $script:FrontIsA = $true
}

# 离场动画只换位图，不查 $script:Frames。那里是「状态名 -> 位图」的哈希表，
# 拿位图当下标会抛 "Cannot convert ... to Int32"，动画链断在第一帧 ——
# 也就是「点退出只冒一句下班、画面不动、窗口关不掉」的老毛病。
function Show-Bitmap($bmp) {
    if (-not $bmp) { return }
    if ($imgA.Source -ne $bmp) { $imgA.Source = $bmp }
    if ($imgA.Opacity -ne 1) { $imgA.Opacity = 1 }
    if ($imgB.Opacity -ne 0) { $imgB.Opacity = 0 }
}

function Set-PetState([string]$next, [string]$frame) {
    if ($script:Exiting) { return }
    if ([string]::IsNullOrEmpty($frame)) { $frame = $next }
    if ($next -ne 'typing') { try { Show-Hand '' } catch { } }
    if ($next -eq $script:State -and $frame -eq $script:ShownFrame) { return }
    $prev = $script:State
    $script:State = $next
    $script:ShownFrame = $frame
    Show-Frame $frame

    if ($next -eq $prev) { return }

    if ($next -eq 'tea') {
        $script:LastTea = Get-Date
        $script:TeaDone = $true
        $t = New-Object System.Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromSeconds(6)
        $t.Add_Tick({
            $this.Stop()
            if ($script:State -eq 'tea') { Set-PetState 'idle' }
        })
        $t.Start()
    }

    if ($next -eq 'sleep') { Start-Zzz } else { Stop-Zzz }
}

$script:ZzzTimer = $null

# ---------------------------- 下班离场 ----------------------------
function Show-ExitBubble {
    try {
        if (-not $win.ActualWidth) { return }
        $bd = New-Object System.Windows.Controls.Border
        $bd.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#FFFDF6EC'))
        $bd.CornerRadius = New-Object System.Windows.CornerRadius 9
        $bd.Padding = New-Object System.Windows.Thickness 9, 3, 9, 5
        $bd.Opacity = 0
        $sh = New-Object System.Windows.Media.Effects.DropShadowEffect
        $sh.BlurRadius = 6
        $sh.ShadowDepth = 1.5
        $sh.Opacity = 0.35
        $sh.Color = [System.Windows.Media.Colors]::Black
        $bd.Effect = $sh
        $tx = New-Object System.Windows.Controls.TextBlock
        $tx.Text = '下班！'
        $tx.FontSize = 15
        $tx.FontWeight = 'Bold'
        $tx.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#FF3D4256'))
        $bd.Child = $tx
        $canvas.Children.Add($bd) | Out-Null
        $bpt = Get-CanvasPoint ($script:CanvasW * 0.55) ($script:CanvasH * 0.03)
        [System.Windows.Controls.Canvas]::SetLeft($bd, [double]$bpt[0])
        [System.Windows.Controls.Canvas]::SetTop($bd, [double]$bpt[1])
        $pop = New-Object System.Windows.Media.Animation.DoubleAnimation
        $pop.From = 0.0; $pop.To = 1.0
        $pop.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(160))
        $bd.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $pop)
        $t = New-Object System.Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds(900)
        $t.Tag = $bd
        $t.Add_Tick({
            $this.Stop()
            $out = New-Object System.Windows.Media.Animation.DoubleAnimation
            $out.From = 1.0; $out.To = 0.0
            $out.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(220))
            $this.Tag.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $out)
        })
        $t.Start()
    } catch { }
}

# 关窗 + 收托盘 + 结束进程，一步到位。
# 只调 Close() 时，ShowDialog() 不一定马上返回（窗口上还挂着动画），进程会挂在后台，
# 表现就是“画面没了但托盘/进程还在”。
function Quit-App {
    try { if ($script:Tray) { $script:Tray.Visible = $false; $script:Tray.Dispose() } } catch { }
    try { $win.Close() } catch { }
    # [Environment]::Exit(0) 在 WPF 消息循环里偶尔不生效（进程挂着、窗口已经没了），
    # 直接杀掉当前进程最干脆：托盘已经收干净，不会留图标。
    try { [System.Diagnostics.Process]::GetCurrentProcess().Kill() } catch { [Environment]::Exit(0) }
}

function Start-ExitSequence {
    if ($script:Exiting) { return }
    $script:Exiting = $true
    $script:Paused = $true
    $script:State = 'exit'
    try { Save-Config -Force } catch { }
    try { Stop-Zzz } catch { }
    foreach ($t in @($keysTimer, $mouseTimer, $idleTimer, $steamTimer)) {
        try { if ($t) { $t.Stop() } } catch { }
    }
    try {
        $scaleT.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $null)
        $scaleT.ScaleY = 1.0
    } catch { }
    try { Exit-SteamRoom } catch { }

    # 起身前把画布上的叠加层（键帽气泡 / Zzz / 蒸汽）全部撤掉，
    # 否则人已经离席，画面上还挂着刚才那几个气泡
    try { $canvas.Children.Clear() } catch { }

    # 起身时说一句"下班！"
    Show-ExitBubble

    $script:ExitFrames = if ($script:IsNight) { $script:ExitNight } else { $script:ExitDay }
    $script:ExitShown = -1
    $script:ExitFading = $false
    $script:ExitSW = [Diagnostics.Stopwatch]::StartNew()

    # 时间轴驱动：每个时刻只做「该做什么」，不复用上一次 tick 的状态，
    # 任何一次 tick 抛异常都不会把后面的帧和关窗一起带走。
    $script:ExitPlan = @(
        @{ at = 0;    frame = 0 },
        @{ at = 620;  frame = 1 },
        @{ at = 920;  frame = 2 },
        @{ at = 1220; frame = 3 },
        @{ at = 1520; frame = 4 },
        @{ at = 1840; frame = 5 }
    )
    $script:ExitFadeAt = 2220
    $script:ExitQuitAt = 2720

    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(50)
    $script:ExitTimer = $timer
    $timer.Add_Tick({
        try {
            $ms = $script:ExitSW.Elapsed.TotalMilliseconds
            foreach ($step in $script:ExitPlan) {
                if ($ms -ge $step.at -and $script:ExitShown -lt $step.frame) {
                    $script:ExitShown = $step.frame
                    Show-Bitmap $script:ExitFrames[$step.frame]
                }
            }
            if (-not $script:ExitFading -and $ms -ge $script:ExitFadeAt) {
                $script:ExitFading = $true
                $fade = New-Object System.Windows.Media.Animation.DoubleAnimation
                $fade.From = 1.0; $fade.To = 0.0
                $fade.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(420))
                $win.BeginAnimation([System.Windows.Window]::OpacityProperty, $fade)
            }
            if ($ms -ge $script:ExitQuitAt) {
                $this.Stop()
                Quit-App
            }
        } catch {
            try { Add-Content -LiteralPath (Join-Path $env:TEMP 'mopet_exit.log') -Value ("tick err: " + $_.Exception.Message) } catch { }
        }
    })

    # 兜底：真出了预料之外的情况，8 秒也一定收口
    $wd = New-Object System.Windows.Threading.DispatcherTimer
    $wd.Interval = [TimeSpan]::FromSeconds(8)
    $wd.Add_Tick({
        $this.Stop()
        try { Quit-App } catch { [Environment]::Exit(0) }
    })
    $script:ExitWatchdog = $wd
    $wd.Start()
    Show-Bitmap $script:ExitFrames[0]
    $script:ExitShown = 0
    $timer.Start()
}

function Start-Zzz {
    Stop-Zzz
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(900)
    $script:ZzzTimer = $t
    $t.Add_Tick({ Add-Zzz })
    $t.Start()
    Add-Zzz
}

function Stop-Zzz {
    if ($script:ZzzTimer) { $script:ZzzTimer.Stop(); $script:ZzzTimer = $null }
}

function Add-Zzz {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = 'Z'
    $tb.FontSize = 15 + (Get-Random -Minimum 0 -Maximum 6)
    $tb.FontWeight = 'Bold'
    $tb.Foreground = [System.Windows.Media.Brushes]::White
    $tb.Effect = $null
    $shadow = New-Object System.Windows.Media.Effects.DropShadowEffect
    $shadow.ShadowDepth = 1
    $shadow.BlurRadius = 4
    $shadow.Opacity = 0.55
    $shadow.Color = [System.Windows.Media.Colors]::Black
    $tb.Effect = $shadow
    $tb.RenderTransform = New-Object System.Windows.Media.TranslateTransform 0, 0
    $zpt = Get-CanvasPoint ($script:CanvasW * (0.30 + (Get-Random -Minimum 0 -Maximum 6) / 100)) ($script:CanvasH * (0.14 + (Get-Random -Minimum 0 -Maximum 5) / 100))
    [System.Windows.Controls.Canvas]::SetLeft($tb, $zpt[0])
    [System.Windows.Controls.Canvas]::SetTop($tb, $zpt[1])
    $canvas.Children.Add($tb) | Out-Null

    $move = New-Object System.Windows.Media.Animation.DoubleAnimation
    $move.From = 0
    $move.To = -62
    $move.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(2600))
    $tb.RenderTransform.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $move)

    $fade = New-Object System.Windows.Media.Animation.DoubleAnimation
    $fade.From = 0.625
    $fade.To = 0.0
    $fade.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(2600))
    $tb.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fade)

    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(2650)
    $timer.Tag = $tb
    $timer.Add_Tick({
        $this.Stop()
        $canvas.Children.Remove($this.Tag)
    })
    $timer.Start()
}

$script:CanvasW = 1400
$script:CanvasH = 1250
$script:KbdLeft = 566
$script:KbdRight = 734
$script:KbdTop = 487
$script:KbdBottom = 578

# 每个键在键盘上的横向比例(0-1)与行号(0=数字行 4=空格行)
$script:KeyGeo = @{
    '1' = @(0.03, 0); '2' = @(0.12, 0); '3' = @(0.21, 0); '4' = @(0.30, 0); '5' = @(0.39, 0)
    '6' = @(0.48, 0); '7' = @(0.57, 0); '8' = @(0.66, 0); '9' = @(0.75, 0); '0' = @(0.84, 0)
    'Q' = @(0.04, 1); 'W' = @(0.13, 1); 'E' = @(0.22, 1); 'R' = @(0.31, 1); 'T' = @(0.40, 1)
    'Y' = @(0.50, 1); 'U' = @(0.59, 1); 'I' = @(0.68, 1); 'O' = @(0.77, 1); 'P' = @(0.86, 1)
    'A' = @(0.08, 2); 'S' = @(0.17, 2); 'D' = @(0.26, 2); 'F' = @(0.35, 2); 'G' = @(0.44, 2)
    'H' = @(0.53, 2); 'J' = @(0.62, 2); 'K' = @(0.71, 2); 'L' = @(0.80, 2); ';' = @(0.89, 2)
    'Z' = @(0.12, 3); 'X' = @(0.21, 3); 'C' = @(0.30, 3); 'V' = @(0.39, 3); 'B' = @(0.48, 3)
    'N' = @(0.57, 3); 'M' = @(0.66, 3); ',' = @(0.75, 3); '.' = @(0.84, 3); '/' = @(0.92, 3)
    '-' = @(0.92, 0)
}
$script:KeyGeo[[string][char]0x2423] = @(0.45, 4)
$script:KeyGeo[[string][char]0x21B5] = @(0.86, 4)
$script:KeyGeo[[string][char]0x232B] = @(0.95, 0)

function Get-KeyGeo([int]$vk) {
    $label = [string]$script:VkMap[$vk]
    $g = if ($label -ne '' -and $script:KeyGeo.ContainsKey($label)) { $script:KeyGeo[$label] } else { $null }
    $nx = if ($g) { [double]$g[0] } else { 0.45 }
    $row = if ($g) { [int]$g[1] } else { 2 }
    $zone = 'c'
    if ($nx -lt 0.36) { $zone = 'l' } elseif ($nx -gt 0.62) { $zone = 'r' }
    [pscustomobject]@{ Label = $label; Nx = $nx; Row = $row; Zone = $zone }
}

# ---------------------------- 键位高亮 / 键帽气泡（预建池，运行时不增删元素） ----------------------------
# 以前每按一个键都要新建 Border + 渐变画刷 + 动画 + 一个定时器，用完再从画布删掉。
# 分层透明窗口里反复增删可视元素会触发整块表面重绘，快速打字时就是“闪一下”+掉帧。
# 现在开局把元素一次建好、常驻画布（透明度 0），用的时候只改位置/文字/透明度，不再碰可视树结构。

$script:GlowOuterBrush = New-Object System.Windows.Media.RadialGradientBrush
$gs1 = New-Object System.Windows.Media.GradientStop
$gs1.Color = [System.Windows.Media.Color]::FromArgb(200, 255, 232, 160); $gs1.Offset = 0.0
$gs2 = New-Object System.Windows.Media.GradientStop
$gs2.Color = [System.Windows.Media.Color]::FromArgb(78, 255, 210, 110); $gs2.Offset = 0.62
$gs3 = New-Object System.Windows.Media.GradientStop
$gs3.Color = [System.Windows.Media.Color]::FromArgb(0, 255, 205, 110); $gs3.Offset = 1.0
$script:GlowOuterBrush.GradientStops.Add($gs1) | Out-Null
$script:GlowOuterBrush.GradientStops.Add($gs2) | Out-Null
$script:GlowOuterBrush.GradientStops.Add($gs3) | Out-Null
$script:GlowOuterBrush.Freeze()

$script:GlowCoreBrush = New-Object System.Windows.Media.LinearGradientBrush
$script:GlowCoreBrush.StartPoint = New-Object System.Windows.Point 0, 0
$script:GlowCoreBrush.EndPoint = New-Object System.Windows.Point 0, 1
$gc1 = New-Object System.Windows.Media.GradientStop
$gc1.Color = [System.Windows.Media.Color]::FromArgb(255, 255, 253, 240); $gc1.Offset = 0.0
$gc2 = New-Object System.Windows.Media.GradientStop
$gc2.Color = [System.Windows.Media.Color]::FromArgb(255, 255, 214, 120); $gc2.Offset = 1.0
$script:GlowCoreBrush.GradientStops.Add($gc1) | Out-Null
$script:GlowCoreBrush.GradientStops.Add($gc2) | Out-Null
$script:GlowCoreBrush.Freeze()

$script:GlowEdgeBrush = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(230, 255, 186, 80))
$script:GlowEdgeBrush.Freeze()
$script:KeycapBgBrush = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(255, 255, 255))
$script:KeycapBgBrush.Freeze()
$script:KeycapFgBrush = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(42, 46, 53))
$script:KeycapFgBrush.Freeze()

function New-GlowSlot {
    $host2 = New-Object System.Windows.Controls.Grid
    $host2.IsHitTestVisible = $false
    $host2.Opacity = 0
    $outer = New-Object System.Windows.Controls.Border
    $outer.Background = $script:GlowOuterBrush
    $outer.IsHitTestVisible = $false
    $core = New-Object System.Windows.Controls.Border
    $core.Background = $script:GlowCoreBrush
    $core.BorderBrush = $script:GlowEdgeBrush
    $core.BorderThickness = New-Object System.Windows.Thickness 1
    $core.IsHitTestVisible = $false
    $host2.Children.Add($outer) | Out-Null
    $host2.Children.Add($core) | Out-Null
    $canvas.Children.Add($host2) | Out-Null
    [pscustomobject]@{ Visual = $host2; Outer = $outer; Core = $core; FreeAt = [DateTime]::MinValue }
}

function New-KeycapSlot {
    $bd = New-Object System.Windows.Controls.Border
    $bd.Background = $script:KeycapBgBrush
    $bd.CornerRadius = New-Object System.Windows.CornerRadius 6
    $bd.Padding = New-Object System.Windows.Thickness 6, 3, 6, 3
    $bd.IsHitTestVisible = $false
    $bd.Opacity = 0
    $bd.RenderTransform = New-Object System.Windows.Media.TranslateTransform 0, 0
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.FontSize = 11
    $tb.FontWeight = 'SemiBold'
    $tb.Foreground = $script:KeycapFgBrush
    $bd.Child = $tb
    $canvas.Children.Add($bd) | Out-Null
    [pscustomobject]@{ Visual = $bd; Text = $tb; FreeAt = [DateTime]::MinValue }
}

$script:GlowSlots = @()
for ($i = 0; $i -lt 8; $i++) { $script:GlowSlots += New-GlowSlot }
$script:KeycapSlots = @()
for ($i = 0; $i -lt 6; $i++) { $script:KeycapSlots += New-KeycapSlot }

# 画面是底对齐的（窗口顶部多留了一块透明空当给烟），所以画布坐标换算成窗口坐标时要带上这个偏移
function Get-CanvasPoint([double]$cx, [double]$cy) {
    $imgH = [Math]::Max(1.0, $script:BaseH * $script:Scale)
    $imgW = $imgH * ($script:CanvasW / $script:CanvasH)
    $offX = ($win.ActualWidth - $imgW) / 2.0
    $offY = [Math]::Max(0.0, $win.ActualHeight - $imgH)
    return @(($offX + $cx / $script:CanvasW * $imgW), ($offY + $cy / $script:CanvasH * $imgH))
}

# 画面键盘上被按到的那颗键亮一下（复用池里的元素）
function Add-KeyGlow($geo) {
    $now = Get-Date
    $slot = $null
    foreach ($s in $script:GlowSlots) { if ($s.FreeAt -le $now) { $slot = $s; break } }
    if (-not $slot) { return }

    $w = [Math]::Max(8.0, $win.ActualWidth * 0.026)
    $h = [Math]::Max(5.0, $win.ActualWidth * 0.017)

    $outer = $slot.Outer
    $core = $slot.Core
    $outer.Width = $w * 1.9
    $outer.Height = $h * 2.3
    $outer.CornerRadius = New-Object System.Windows.CornerRadius ($h * 1.15)
    $core.Width = $w
    $core.Height = $h
    $core.CornerRadius = New-Object System.Windows.CornerRadius ($h * 0.45)

    $pt = Get-CanvasPoint ($script:KbdLeft + $geo.Nx * ($script:KbdRight - $script:KbdLeft)) ($script:KbdTop + ($geo.Row / 4.0) * ($script:KbdBottom - $script:KbdTop))
    $cx = $pt[0]
    $cy = $pt[1]
    [System.Windows.Controls.Canvas]::SetLeft($slot.Visual, $cx - $w * 1.9 / 2)
    [System.Windows.Controls.Canvas]::SetTop($slot.Visual, $cy - $h * 2.3 / 2)

    $vis = $slot.Visual
    $vis.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
    $vis.Opacity = 1
    $fade = New-Object System.Windows.Media.Animation.DoubleAnimation
    $fade.From = 1.0
    $fade.To = 0.0
    $fade.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(380))
    $fade.EasingFunction = New-Object System.Windows.Media.Animation.QuadraticEase
    $vis.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fade)
    $slot.FreeAt = $now.AddMilliseconds(360)
}

function Add-Keycap([string]$text, [double]$nx) {
    $now = Get-Date
    $slot = $null
    foreach ($s in $script:KeycapSlots) { if ($s.FreeAt -le $now) { $slot = $s; break } }
    if (-not $slot) { return }

    $border = $slot.Visual
    $slot.Text.Text = $text
    $border.Measure([System.Windows.Size]::new(1000, 1000))
    $w = $border.DesiredSize.Width

    $kx = if ($nx -gt 0) { $nx } else { 0.45 }
    $pt = Get-CanvasPoint ($script:KbdLeft + $kx * ($script:KbdRight - $script:KbdLeft)) $script:KbdTop
    $cx = $pt[0]
    $capTop = $pt[1] - 22
    $left = [Math]::Min([Math]::Max($cx - $w / 2, 2.0), [Math]::Max($win.ActualWidth - $w - 2, 2.0))
    [System.Windows.Controls.Canvas]::SetLeft($border, $left)
    [System.Windows.Controls.Canvas]::SetTop($border, $capTop)

    $border.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
    $border.RenderTransform.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $null)
    $border.RenderTransform.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $null)
    $border.RenderTransform.Y = 0
    $border.Opacity = 1

    $move = New-Object System.Windows.Media.Animation.DoubleAnimation
    $move.From = 0
    $move.To = -26
    $move.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(700))
    $border.RenderTransform.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $move)

    $fade = New-Object System.Windows.Media.Animation.DoubleAnimation
    $fade.From = 1.0
    $fade.To = 0.0
    $fade.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(780))
    $border.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fade)
    $slot.FreeAt = $now.AddMilliseconds(760)
}

# ---------------------------- 头冒烟 ----------------------------
# 头顶在 1400x1250 画布里的位置（发顶最高点约 y=25）
$script:HeadX = 930
$script:HeadTop = 26

# 人物顶在窗口上沿，冒烟的上升空间在窗口创建时就一次性留成了透明空当，
# 这里只记“在不在冒烟”，不再去改窗口尺寸（改尺寸=整块重绘=肉眼可见地闪一下）。
$script:SteamOn = $false
function Enter-SteamRoom { $script:SteamOn = $true }
function Exit-SteamRoom { $script:SteamOn = $false }

# 烟团也用池子：预建 16 团，轮流复用，不再每 90ms 现建 Grid+Ellipse 再删。
$script:PuffBrushes = @()
foreach ($a in @(30, 58, 96, 145)) {
    $br = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb($a, 255, 255, 255))
    $br.Freeze()
    $script:PuffBrushes += $br
}
$script:PuffLayers = @(1.00, 0.80, 0.56, 0.32)

function New-PuffSlot {
    $host2 = New-Object System.Windows.Controls.Grid
    $host2.IsHitTestVisible = $false
    $host2.Opacity = 0
    $ellipses = @()
    for ($i = 0; $i -lt 4; $i++) {
        $e = New-Object System.Windows.Shapes.Ellipse
        $e.HorizontalAlignment = 'Center'
        $e.VerticalAlignment = 'Center'
        $e.Fill = $script:PuffBrushes[$i]
        $host2.Children.Add($e) | Out-Null
        $ellipses += $e
    }
    $scaleT2 = New-Object System.Windows.Media.ScaleTransform 0.55, 0.55
    $moveT2 = New-Object System.Windows.Media.TranslateTransform 0, 0
    $grp = New-Object System.Windows.Media.TransformGroup
    $grp.Children.Add($scaleT2) | Out-Null
    $grp.Children.Add($moveT2) | Out-Null
    $host2.RenderTransform = $grp
    $host2.RenderTransformOrigin = New-Object System.Windows.Point 0.5, 0.5
    $canvas.Children.Add($host2) | Out-Null
    [pscustomobject]@{ Visual = $host2; Dots = $ellipses; Scale = $scaleT2; Move = $moveT2; FreeAt = [DateTime]::MinValue }
}

$script:PuffSlots = @()
for ($i = 0; $i -lt 16; $i++) { $script:PuffSlots += New-PuffSlot }

function Add-SteamPuff([string]$side) {
    $now = Get-Date
    $slot = $null
    foreach ($s in $script:PuffSlots) { if ($s.FreeAt -le $now) { $slot = $s; break } }
    if (-not $slot) { return }

    $aw = $win.ActualWidth
    $imgH = [Math]::Max(1.0, $script:BaseH * $script:Scale)
    $imgW = $imgH * ($script:CanvasW / $script:CanvasH)
    $offX = ($aw - $imgW) / 2.0
    $offY = [Math]::Max(0.0, $win.ActualHeight - $imgH)

    # 从头顶点往上冒，两侧交替稍微错开，每团大小/走向都带点随机，堆起来才像热气不像柱子
    $size = $aw * (0.038 + (Get-Random -Minimum 0 -Maximum 26) / 1000.0)
    if ($side -eq 'l') {
        $baseX = 908 + (Get-Random -Minimum -18 -Maximum 6)
        $baseY = 44 + (Get-Random -Minimum -16 -Maximum 18)
        $driftTo = -1.0 - (Get-Random -Minimum 0 -Maximum 70) / 10.0
    } else {
        $baseX = 948 + (Get-Random -Minimum -6 -Maximum 20)
        $baseY = 40 + (Get-Random -Minimum -16 -Maximum 18)
        $driftTo = 0.8 + (Get-Random -Minimum 0 -Maximum 70) / 10.0
    }

    $host2 = $slot.Visual
    $host2.Width = $size
    $host2.Height = $size
    for ($i = 0; $i -lt 4; $i++) {
        $d = $size * $script:PuffLayers[$i]
        $slot.Dots[$i].Width = $d
        $slot.Dots[$i].Height = $d
    }

    $x = $offX + $baseX / $script:CanvasW * $imgW - $size / 2
    $y = $offY + $baseY / $script:CanvasH * $imgH - $size / 2
    [System.Windows.Controls.Canvas]::SetLeft($host2, $x)
    [System.Windows.Controls.Canvas]::SetTop($host2, $y)

    $dur = 1400
    $host2.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
    $slot.Move.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $null)
    $slot.Move.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $null)
    $slot.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $null)
    $slot.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $null)
    $slot.Move.X = 0
    $slot.Move.Y = 0
    $slot.Scale.ScaleX = 0.55
    $slot.Scale.ScaleY = 0.55
    $host2.Opacity = 0.62

    $rise = New-Object System.Windows.Media.Animation.DoubleAnimation
    $rise.From = 0
    $rise.To = -($imgH * 0.20)
    $rise.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds($dur))
    $rise.EasingFunction = New-Object System.Windows.Media.Animation.CubicEase
    $slot.Move.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $rise)

    $drift = New-Object System.Windows.Media.Animation.DoubleAnimation
    $drift.From = 0
    $drift.To = [double]$driftTo
    $drift.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds($dur))
    $slot.Move.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $drift)

    $grow = New-Object System.Windows.Media.Animation.DoubleAnimation
    $grow.From = 0.55
    $grow.To = 2.0
    $grow.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds($dur))
    $slot.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $grow)
    $slot.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $grow)

    $fade = New-Object System.Windows.Media.Animation.DoubleAnimation
    $fade.From = 0.62
    $fade.To = 0.0
    $fade.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds($dur))
    $host2.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fade)

    $slot.FreeAt = $now.AddMilliseconds($dur + 40)
}

# 冒烟门槛：必须“连续快速打字满 30 秒”，中途停手超过 2 秒就重新计时。
# 快速 = 最近 3 秒里按了 6 个键以上（约 2 键/秒以上）。
$script:TypeStreakStart = [DateTime]::MinValue
$script:LastKeyAt = [DateTime]::MinValue
$script:SteamNeedSeconds = 30
$script:SteamLogged = $false
$script:SteamLogFile = Join-Path $env:TEMP 'mopet_steam.log'

function Test-SteamHeat {
    $now = Get-Date
    $gap = if ($script:LastKeyAt -eq [DateTime]::MinValue) { 99.0 } else { ($now - $script:LastKeyAt).TotalSeconds }
    $script:LastKeyAt = $now

    $window = [TimeSpan]::FromSeconds(3.0)
    $script:KeyStamps.Add($now.Ticks) | Out-Null
    while ($script:KeyStamps.Count -gt 0 -and ($now.Ticks - [long]$script:KeyStamps[0]) -gt $window.Ticks) {
        $script:KeyStamps.RemoveAt(0)
    }

    if ($gap -gt 2.0 -or $script:TypeStreakStart -eq [DateTime]::MinValue) { $script:TypeStreakStart = $now; $script:SteamLogged = $false }

    if ($script:KeyStamps.Count -lt 6) { $script:TypeStreakStart = $now; $script:SteamLogged = $false; return }   # 打得不够快，不算连打

    $seconds = ($now - $script:TypeStreakStart).TotalSeconds
    if ($seconds -ge $script:SteamNeedSeconds) {
        if (-not $script:SteamLogged) {
            $script:SteamLogged = $true
            try { Add-Content -LiteralPath $script:SteamLogFile -Value ("{0:HH:mm:ss} 连续快速打字 {1:N0} 秒，头顶开始冒烟" -f $now, $seconds) } catch { }
        }
        $script:SteamUntil = $now.AddSeconds(1.3)
    }
}

function Note-Input([string]$kind, [string]$zone) {
    $script:LastInput = Get-Date
    $script:TeaDone = $false
    if ($script:State -eq 'sleep') { Set-PetState 'idle' }
    if ($kind -eq 'key') {
        if ([string]::IsNullOrEmpty($zone)) { $zone = 'c' }
        $script:KeyZone = $zone
        # 底图固定用 typing，靠手部贴片表现左右手 —— 整张换图会让整屏跟着抖
        $now = Get-Date
        if ($script:State -ne 'typing') {
            Set-PetState 'typing' 'typing'
            $script:LastFrameSwap = $now
        }
        if ($zone -eq 'l' -or $zone -eq 'r') {
            Show-Hand $zone
        } elseif ($script:HandShown -eq '') {
            Show-Hand 'r'
        }
        Test-SteamHeat
        $script:TypingUntil = $now.AddMilliseconds(1100)
    }
}

# ---------------------------- 键鼠监听 ----------------------------
$script:VkMap = @{
    0x41 = 'A'; 0x42 = 'B'; 0x43 = 'C'; 0x44 = 'D'; 0x45 = 'E'; 0x46 = 'F'; 0x47 = 'G'
    0x48 = 'H'; 0x49 = 'I'; 0x4A = 'J'; 0x4B = 'K'; 0x4C = 'L'; 0x4D = 'M'; 0x4E = 'N'
    0x4F = 'O'; 0x50 = 'P'; 0x51 = 'Q'; 0x52 = 'R'; 0x53 = 'S'; 0x54 = 'T'; 0x55 = 'U'
    0x56 = 'V'; 0x57 = 'W'; 0x58 = 'X'; 0x59 = 'Y'; 0x5A = 'Z'
    0x30 = '0'; 0x31 = '1'; 0x32 = '2'; 0x33 = '3'; 0x34 = '4'
    0x35 = '5'; 0x36 = '6'; 0x37 = '7'; 0x38 = '8'; 0x39 = '9'
    0x20 = [char]0x2423; 0x0D = [char]0x21B5; 0x08 = [char]0x232B
    0x09 = [char]0x21E5; 0x1B = 'Esc'; 0x10 = 'Shift'; 0x11 = 'Ctrl'; 0x12 = 'Alt'
    0x25 = [char]0x2190; 0x26 = [char]0x2191; 0x27 = [char]0x2192; 0x28 = [char]0x2193
    0xBA = ';'; 0xBC = ','; 0xBE = '.'; 0xBD = '-'; 0xBF = '/'; 0xDE = "'"
}
$script:PrevKeys = @{}
foreach ($vk in $script:VkMap.Keys) { $script:PrevKeys[$vk] = $false }

$keysTimer = New-Object System.Windows.Forms.Timer
$keysTimer.Interval = 32
# 只轮询我们认识的那几十个键；GetAsyncKeyState 对非前台线程也准，
# 不能用 GetKeyboardState（那个只在窗口拿到键盘焦点时才会更新）
$script:WatchKeys = @($script:VkMap.Keys)
$keysTimer.Add_Tick({
    if ($script:Paused) { return }
    foreach ($vk in $script:WatchKeys) {
        $down = (([int][MoPetNative]::GetAsyncKeyState($vk)) -band 0x8000) -ne 0
        if ($down -and -not $script:PrevKeys[$vk]) {
            $script:PrevKeys[$vk] = $true
            $geo = Get-KeyGeo $vk
            Note-Input 'key' $geo.Zone
            if ($script:Keycap) {
                try {
                    Add-KeyGlow $geo
                    if ($geo.Label -ne '') { Add-Keycap $geo.Label $geo.Nx }
                } catch { }
            }
        } elseif (-not $down) {
            $script:PrevKeys[$vk] = $false
        }
    }
})
$keysTimer.Start()

# 头顶冒烟：连续快速打字满 30 秒才开始吐白气
$steamTimer = New-Object System.Windows.Forms.Timer
$steamTimer.Interval = 95
$steamTimer.Add_Tick({
    if ($script:Paused) { return }
    $now = Get-Date
    if ($now -lt $script:SteamUntil -and $script:State -ne 'sleep') {
        Enter-SteamRoom
        Add-SteamPuff 'l'
        if ((Get-Random -Minimum 0 -Maximum 100) -lt 55) { Add-SteamPuff 'r' }
    } elseif ($script:SteamOn) {
        Exit-SteamRoom
    }
})
$steamTimer.Start()

$mouseTimer = New-Object System.Windows.Forms.Timer
$mouseTimer.Interval = 80
$mouseTimer.Add_Tick({
    try {
        $p = [MoPetNative+POINT]::new()
        if (-not [MoPetNative]::GetCursorPos([ref]$p)) { return }
        $src = [System.Windows.PresentationSource]::FromVisual($win)
        if (-not $src) { return }
        $pt = $src.CompositionTarget.TransformFromDevice.Transform((New-Object System.Windows.Point $p.X, $p.Y))
        $cx = $win.Left + $win.Width / 2
        $cy = $win.Top + $script:SteamRoom + ($script:BaseH * $script:Scale) * 0.42
        $nx = [math]::Max(-1, [math]::Min(1, ($pt.X - $cx) / 520))
        $ny = [math]::Max(-1, [math]::Min(1, ($pt.Y - $cy) / 520))
        $moveT.X = $nx * 7

        # 窗口顶部那块透明空当只给烟用；光标落到里面时把窗口设成穿透，别挡住桌面点击
        $inStrip = ($pt.Y - $win.Top) -lt ($script:SteamRoom - 2)
        if ($inStrip -ne $script:StripThrough) {
            $script:StripThrough = $inStrip
            try { Apply-ClickThrough } catch { }
        }
        if ($script:State -eq 'sleep' -and [math]::Abs($nx) -gt 0.55) {
            $script:LastInput = Get-Date
            Set-PetState 'idle'
        }
    } catch { }
})
$mouseTimer.Start()

$idleTimer = New-Object System.Windows.Threading.DispatcherTimer
$idleTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$idleTimer.Add_Tick({
    $idleFor = (Get-Date) - $script:LastInput
    if ($script:State -eq 'typing' -and $script:TypingUntil -and (Get-Date) -gt $script:TypingUntil) {
        Set-PetState 'idle'
    }
    if ($script:State -eq 'idle' -and $idleFor.TotalSeconds -gt 45 -and -not $script:TeaDone -and ((Get-Date) - $script:LastTea).TotalSeconds -gt 150) {
        Set-PetState 'tea'
        return
    }
    if ($script:State -ne 'sleep' -and $idleFor.TotalSeconds -gt 180) {
        Set-PetState 'sleep'
    }
})
$idleTimer.Start()

# 夜晚模式：先播一段"伸手开灯"，再切到灯已亮的待机
function Show-LampOn {
    if (-not $script:IsNight) { return }
    Set-PetState 'lamp'
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromSeconds(3.2)
    $t.Add_Tick({
        $this.Stop()
        if ($script:State -eq 'lamp') { Set-PetState 'idle' }
    })
    $t.Start()
}

# 每 30 秒核对一次时间，跨过 7:00 / 18:00 边界时自动换套
$dayNightTimer = New-Object System.Windows.Threading.DispatcherTimer
$dayNightTimer.Interval = [TimeSpan]::FromSeconds(30)
$dayNightTimer.Add_Tick({
    $night = Test-NightTime
    if ($night -ne $script:IsNight) {
        $script:IsNight = $night
        $script:Frames = if ($night) { $script:NightFrames } else { $script:DayFrames }
        # 换套后手部贴片也要跟着换（贴片按明暗两套各存一份）
        $was = $script:HandShown
        $script:HandShown = ''
        if (-not [string]::IsNullOrEmpty($was)) { Show-Hand $was }
        if ($night) { Show-LampOn } else { Show-Frame $script:ShownFrame }
    }
})
$dayNightTimer.Start()

# ---------------------------- 菜单与交互 ----------------------------
$script:StripThrough = $false

function Apply-ClickThrough {
    if ($script:Hwnd -eq [IntPtr]::Zero) { return }
    $GWLEXSTYLE = -20
    $WS_EX_TRANSPARENT = 0x20
    $WS_EX_LAYERED = 0x80000
    $style = [MoPetNative]::GetWindowLong($script:Hwnd, $GWLEXSTYLE)
    if ($script:ClickThrough -or $script:StripThrough) { $style = $style -bor $WS_EX_TRANSPARENT -bor $WS_EX_LAYERED }
    else { $style = $style -band (-bnot $WS_EX_TRANSPARENT) }
    [MoPetNative]::SetWindowLong($script:Hwnd, $GWLEXSTYLE, $style) | Out-Null
}

function Set-ClickThrough([bool]$on) {
    $script:ClickThrough = $on
    Apply-ClickThrough
}

function Get-DpiScale {
    if ($script:Hwnd -ne [IntPtr]::Zero) {
        try {
            $dpi = [MoPetNative]::GetDpiForWindow($script:Hwnd)
            if ($dpi -gt 0) { return $dpi / 96.0 }
        } catch { }
    }
    return 1.0
}

function Place-BottomRight {
    # 只用 WPF 自己的设备无关单位摆位，交给 WPF 去做 DPI 换算；
    # 千万别把 GetWindowRect 的物理像素和 DIP 混着算，多显示器 + 150% 缩放下会被推到屏幕外面。
    $wa = [System.Windows.SystemParameters]::WorkArea
    $win.Left = [Math]::Max(0, $wa.Right - $win.Width - 24)
    $win.Top = [Math]::Max(0, $wa.Bottom - $win.Height - 24)
}

function Ensure-OnScreen {
    $wa = [System.Windows.SystemParameters]::WorkArea
    $pad = 120
    if ($win.Left -lt ($wa.Left - $pad) -or $win.Top -lt ($wa.Top - $pad) -or
        ($win.Left + $win.Width) -gt ($wa.Right + $pad) -or ($win.Top + $win.Height) -gt ($wa.Bottom + $pad)) {
        Place-BottomRight
    }
}

function Reset-Position {
    Place-BottomRight
    Save-Config
}

function Set-Scale([double]$value) {
    Exit-SteamRoom
    $script:Scale = [math]::Max(0.25, [math]::Min(1.5, $value))
    $script:SteamRoom = Get-SteamRoomPx
    $win.Width = $script:BaseW * $script:Scale
    $win.Height = $script:BaseH * $script:Scale + $script:SteamRoom

    $wa = [System.Windows.SystemParameters]::WorkArea
    if ($win.Left + $win.Width -gt $wa.Right) { $win.Left = [Math]::Max(0, $wa.Right - $win.Width) }
    if ($win.Top + $win.Height -gt $wa.Bottom) { $win.Top = [Math]::Max(0, $wa.Bottom - $win.Height) }
    try { Layout-HandPatch } catch { }
    Save-Config
}

function Toggle-Visible {
    if ($win.IsVisible) { $win.Hide() } else { $win.Show(); $win.Activate() | Out-Null }
}

# ---------------------------- 菜单样式（对齐一二布布） ----------------------------
$script:MenuRes = $null
function Get-MenuResources {
    if ($script:MenuRes) { return $script:MenuRes }
    $xaml = @'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <Style x:Key="MoMenu" TargetType="ContextMenu">
    <Setter Property="OverridesDefaultStyle" Value="True"/>
    <Setter Property="SnapsToDevicePixels" Value="True"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="ContextMenu">
          <Grid Margin="0,0,10,10">
            <Border Background="#FBF4F3" BorderBrush="#E7D8D3" BorderThickness="1" CornerRadius="12" Padding="6">
              <Border.Effect>
                <DropShadowEffect BlurRadius="20" ShadowDepth="3" Opacity="0.22" Color="#3A2A22"/>
              </Border.Effect>
              <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Cycle"/>
            </Border>
          </Grid>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>

  <Style x:Key="MoMenuItem" TargetType="MenuItem">
    <Setter Property="OverridesDefaultStyle" Value="True"/>
    <Setter Property="Foreground" Value="#4A3B34"/>
    <Setter Property="FontFamily" Value="Microsoft YaHei UI"/>
    <Setter Property="FontSize" Value="14"/>
    <Setter Property="Height" Value="37"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="MenuItem">
          <Border x:Name="bd" Background="Transparent" CornerRadius="8" Padding="12,0,30,0">
            <ContentPresenter ContentSource="Header" VerticalAlignment="Center" RecognizesAccessKey="False"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsHighlighted" Value="True">
              <Setter TargetName="bd" Property="Background" Value="#EFE3F1"/>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False">
              <Setter Property="Foreground" Value="#B9A9A1"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>

  <Style x:Key="MoMenuSep" TargetType="Separator">
    <Setter Property="OverridesDefaultStyle" Value="True"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="Separator">
          <Border Height="1" Background="#E7D8D3" Margin="12,6,12,6"/>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
</ResourceDictionary>
'@
    $script:MenuRes = [System.Windows.Markup.XamlReader]::Parse($xaml)
    return $script:MenuRes
}

function Add-MenuEntry($menu, [string]$text, [scriptblock]$onClick) {
    $res = Get-MenuResources
    $mi = New-Object System.Windows.Controls.MenuItem
    $mi.Header = $text
    $mi.Style = $res['MoMenuItem']
    if ($onClick) { $mi.Add_Click($onClick) }
    $menu.Items.Add($mi) | Out-Null
    return $mi
}

function Show-PetMenu {
    $res = Get-MenuResources
    $menu = New-Object System.Windows.Controls.ContextMenu
    $menu.Style = $res['MoMenu']

    Add-MenuEntry $menu '设置…' { Show-Settings } | Out-Null
    Add-MenuEntry $menu '隐藏桌宠' { $win.Hide() } | Out-Null
    if ($script:Paused) {
        Add-MenuEntry $menu '恢复键鼠响应' { $script:Paused = $false; Save-Config } | Out-Null
    } else {
        Add-MenuEntry $menu '暂停键鼠响应' { $script:Paused = $true } | Out-Null
    }
    if ($script:ClickThrough) {
        Add-MenuEntry $menu '关闭鼠标穿透' { Set-ClickThrough $false } | Out-Null
    } else {
        Add-MenuEntry $menu '开启鼠标穿透' { Set-ClickThrough $true } | Out-Null
    }
    Add-MenuEntry $menu '重置位置' { Reset-Position } | Out-Null

    $sep = New-Object System.Windows.Controls.Separator
    $sep.Style = $res['MoMenuSep']
    $menu.Items.Add($sep) | Out-Null

    Add-MenuEntry $menu '退出' { Start-ExitSequence } | Out-Null

    $menu.PlacementTarget = $win
    $menu.Placement = [System.Windows.Controls.Primitives.PlacementMode]::MousePoint
    $menu.IsOpen = $true
}

# ---------------------------- 设置窗口（对齐一二布布） ----------------------------
# 老版本把整行命令行塞进注册表 Run 值，路径带空格/引号时很容易写坏
# （这台机器上那条 MOPET 就是空字符串，等于开机什么都不启动）。
# 改成在启动文件夹放一个快捷方式：目标、参数、工作目录、图标都由系统托管。
function Get-AutoStartLink {
    return (Join-Path ([Environment]::GetFolderPath('Startup')) '小墨.lnk')
}

function Get-AutoStartCommand {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $script = Join-Path $script:Root 'runner\pet.ps1'
    return "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""
}

function Test-AutoStart {
    $lnk = Get-AutoStartLink
    if (-not (Test-Path -LiteralPath $lnk)) { return $false }
    try {
        $ws = New-Object -ComObject WScript.Shell
        $sc = $ws.CreateShortcut($lnk)
        # 项目被挪过位置的话，旧快捷方式指向的是旧路径 —— 视为没开
        return ($sc.Arguments -and $sc.Arguments.Contains((Join-Path $script:Root 'runner\pet.ps1')))
    } catch { return $false }
}

function Set-AutoStart([bool]$on) {
    try {
        $lnk = Get-AutoStartLink
        if ($on) {
            $ws = New-Object -ComObject WScript.Shell
            $sc = $ws.CreateShortcut($lnk)
            $sc.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            $sc.Arguments = Get-AutoStartCommand
            $sc.WorkingDirectory = $script:Root
            $sc.WindowStyle = 7          # 最小化，配合 -WindowStyle Hidden 完全不闪窗
            $ico = Join-Path $script:Root 'src-tauri\icons\xiaomo.ico'
            if (Test-Path -LiteralPath $ico) { $sc.IconLocation = "$ico,0" }
            $sc.Save()
        } elseif (Test-Path -LiteralPath $lnk) {
            Remove-Item -LiteralPath $lnk -Force
        }
        # 清掉旧版写坏的注册表项
        Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'MOPET' -ErrorAction SilentlyContinue
        $script:AutoStart = $on
        Save-Config -Force
    } catch {
        try { Add-Content -LiteralPath (Join-Path $env:TEMP 'mopet_crash.txt') -Value ("自启设置失败: " + $_.Exception.Message) } catch { }
    }
}

$script:SettingsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="小墨 · 设置" Width="430" Height="452" FontFamily="Microsoft YaHei UI"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="NoResize" WindowStartupLocation="Manual" ShowInTaskbar="False">
  <Window.Resources>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="CornerRadius" Value="14"/>
      <Setter Property="Padding" Value="18,15,18,15"/>
      <Setter Property="Margin" Value="0,0,0,13"/>
    </Style>
    <Style x:Key="CardTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Foreground" Value="#A08C82"/>
      <Setter Property="Margin" Value="0,0,0,9"/>
    </Style>
    <Style x:Key="RowText" TargetType="TextBlock">
      <Setter Property="FontSize" Value="14.5"/>
      <Setter Property="Foreground" Value="#4A3B34"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="MoCheck" TargetType="CheckBox">
      <Setter Property="Width" Value="22"/>
      <Setter Property="Height" Value="22"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="box" Width="22" Height="22" CornerRadius="4"
                    Background="#FFFFFF" BorderBrush="#CDBAB0" BorderThickness="1.5">
              <Path x:Name="tick" Data="M 5.5,11 L 9.5,15 L 16.8,6.2" Stroke="White" StrokeThickness="2.4"
                    StrokeStartLineCap="Round" StrokeEndLineCap="Round" Visibility="Collapsed"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="box" Property="Background" Value="#7A4A34"/>
                <Setter TargetName="box" Property="BorderBrush" Value="#7A4A34"/>
                <Setter TargetName="tick" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="FlatBtn" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Foreground" Value="#8B7B72"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Width" Value="30"/>
      <Setter Property="Height" Value="26"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="Transparent" CornerRadius="6">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#F1E7E1"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="MoSlider" TargetType="Slider">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Slider">
            <Grid Height="26" VerticalAlignment="Center">
              <Border Height="6" CornerRadius="3" Background="#E9DED7" VerticalAlignment="Center"/>
              <Track x:Name="PART_Track">
                <Track.DecreaseRepeatButton>
                  <RepeatButton Command="Slider.DecreaseLarge" OverridesDefaultStyle="True">
                    <RepeatButton.Template>
                      <ControlTemplate TargetType="RepeatButton">
                        <Border Background="Transparent"/>
                      </ControlTemplate>
                    </RepeatButton.Template>
                  </RepeatButton>
                </Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton>
                  <RepeatButton Command="Slider.IncreaseLarge" OverridesDefaultStyle="True">
                    <RepeatButton.Template>
                      <ControlTemplate TargetType="RepeatButton">
                        <Border Background="Transparent"/>
                      </ControlTemplate>
                    </RepeatButton.Template>
                  </RepeatButton>
                </Track.IncreaseRepeatButton>
                <Track.Thumb>
                  <Thumb Width="19" Height="19" Cursor="Hand">
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb">
                        <Grid>
                          <Ellipse Fill="#8B5A3C" Width="19" Height="19"/>
                          <Ellipse Fill="#FFFFFF" Width="6" Height="6"/>
                        </Grid>
                      </ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Border Background="#FBF7F4" CornerRadius="14" BorderBrush="#EADFD8" BorderThickness="1">
    <Border.Effect>
      <DropShadowEffect BlurRadius="26" ShadowDepth="5" Opacity="0.18" Color="#3A2A22"/>
    </Border.Effect>
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="42"/>
        <RowDefinition Height="*"/>
      </Grid.RowDefinitions>

      <Grid x:Name="TitleBar" Grid.Row="0" Background="Transparent">
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="14,0,0,0">
          <Image x:Name="TitleIcon" Width="17" Height="17" VerticalAlignment="Center"/>
          <TextBlock Text="小墨 · 设置" FontSize="12" Foreground="#8B7B72" Margin="8,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,8,0">
          <Button x:Name="BtnMin" Content="—" Style="{StaticResource FlatBtn}"/>
          <Button x:Name="BtnClose" Content="✕" Style="{StaticResource FlatBtn}"/>
        </StackPanel>
      </Grid>

      <StackPanel Grid.Row="1" Margin="26,0,26,18">
        <TextBlock Text="桌宠设置" FontSize="26" FontWeight="Bold" Foreground="#3E332C" Margin="0,0,0,15"/>

        <Border Style="{StaticResource Card}">
          <StackPanel>
            <TextBlock Text="外观" Style="{StaticResource CardTitle}"/>
            <Grid>
              <TextBlock Text="尺寸" Style="{StaticResource RowText}"/>
              <TextBlock x:Name="SizeValue" Text="100%" HorizontalAlignment="Right" FontSize="15"
                         FontWeight="Bold" Foreground="#5C4033" VerticalAlignment="Center"/>
            </Grid>
            <Slider x:Name="SizeSlider" Minimum="25" Maximum="150" SmallChange="1" LargeChange="10" IsMoveToPointEnabled="True"
                    Style="{StaticResource MoSlider}" Margin="0,4,0,0"/>
            <Grid Margin="0,0,0,0">
              <TextBlock Text="25%" FontSize="11.5" Foreground="#A08C82"/>
              <TextBlock Text="150%" FontSize="11.5" Foreground="#A08C82" HorizontalAlignment="Right"/>
            </Grid>
          </StackPanel>
        </Border>

        <Border Style="{StaticResource Card}">
          <StackPanel>
            <TextBlock Text="窗口" Style="{StaticResource CardTitle}"/>
            <Grid Margin="0,0,0,10">
              <TextBlock Text="始终置顶" Style="{StaticResource RowText}"/>
              <CheckBox x:Name="ChkTop" Style="{StaticResource MoCheck}" HorizontalAlignment="Right"/>
            </Grid>
            <Grid>
              <TextBlock Text="开机自启动" Style="{StaticResource RowText}"/>
              <CheckBox x:Name="ChkAuto" Style="{StaticResource MoCheck}" HorizontalAlignment="Right"/>
            </Grid>
          </StackPanel>
        </Border>

        <Border Style="{StaticResource Card}">
          <StackPanel>
            <TextBlock Text="交互" Style="{StaticResource CardTitle}"/>
            <Grid>
              <TextBlock Text="按键投影" Style="{StaticResource RowText}"/>
              <CheckBox x:Name="ChkKeycap" Style="{StaticResource MoCheck}" HorizontalAlignment="Right"/>
            </Grid>
          </StackPanel>
        </Border>
      </StackPanel>
    </Grid>
  </Border>
</Window>
'@

function Show-Settings {
    if ($script:SettingsWin) {
        try {
            if ($script:SettingsWin.IsVisible) { $script:SettingsWin.Activate() | Out-Null; return }
        } catch { }
    }

    $sw = [System.Windows.Markup.XamlReader]::Parse($script:SettingsXaml)
    $script:SettingsWin = $sw
    $sw.Topmost = $true
    $factor = Get-DpiScale
    $screen = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $sw.Left = ($screen.Right / $factor - $sw.Width) / 2
    $sw.Top = ($screen.Bottom / $factor - $sw.Height) / 2

    try { $sw.FindName('TitleIcon').Source = Load-Bitmap (Join-Path $script:AssetDir 'icon.png') } catch { }

    $titleBar = $sw.FindName('TitleBar')
    $titleBar.Add_MouseLeftButtonDown({ try { $script:SettingsWin.DragMove() } catch { } })

    $sw.FindName('BtnMin').Add_Click({ $script:SettingsWin.WindowState = [System.Windows.WindowState]::Minimized })
    $sw.FindName('BtnClose').Add_Click({ $script:SettingsWin.Close() })

    $slider = $sw.FindName('SizeSlider')
    $sizeValue = $sw.FindName('SizeValue')
    $script:SwSlider = $slider
    $script:SwSizeValue = $sizeValue

    $slider.Value = [math]::Round($script:Scale * 100)
    $sizeValue.Text = ('{0}%' -f [int]$slider.Value)

    $slider.Add_ValueChanged({
        param($sender, $e)
        try {
            $v = [math]::Round($sender.Value)
            $script:SwSizeValue.Text = ('{0}%' -f [int]$v)
            if ($v -ne [math]::Round($script:Scale * 100)) { Set-Scale ($v / 100.0) }
        } catch { }
    })

    $chkTop = $sw.FindName('ChkTop')
    $chkTop.IsChecked = [bool]$win.Topmost
    $chkTop.Add_Checked({ $script:AlwaysOnTop = $true; $win.Topmost = $true; Save-Config -Force })
    $chkTop.Add_Unchecked({ $script:AlwaysOnTop = $false; $win.Topmost = $false; Save-Config -Force })

    $chkAuto = $sw.FindName('ChkAuto')
    $chkAuto.IsChecked = Test-AutoStart
    $chkAuto.Add_Checked({ Set-AutoStart $true })
    $chkAuto.Add_Unchecked({ Set-AutoStart $false })

    $chkKey = $sw.FindName('ChkKeycap')
    $chkKey.IsChecked = [bool]$script:Keycap
    $chkKey.Add_Checked({ $script:Keycap = $true; Save-Config -Force })
    $chkKey.Add_Unchecked({ $script:Keycap = $false; Save-Config -Force })
    $sw.Add_Closed({
        Save-Config -Force
        $script:SettingsWin = $null
    })

    $sw.Show()
    $sw.Activate() | Out-Null
}

$win.Add_MouseLeftButtonDown({
    try { $win.DragMove() } catch { }
})
$win.Add_MouseRightButtonUp({ Show-PetMenu })
$win.Add_SourceInitialized({
    $helper = New-Object System.Windows.Interop.WindowInteropHelper $win
    $script:Hwnd = $helper.Handle
})
$win.Add_Closed({
    try { Save-Config -Force } catch { }
    foreach ($t in @($keysTimer, $mouseTimer, $idleTimer, $steamTimer, $sweatTimer, $script:ExitTimer, $script:ExitWatchdog)) {
        try { if ($t) { $t.Stop() } } catch { }
    }
    if ($script:Tray) { try { $script:Tray.Visible = $false; $script:Tray.Dispose() } catch { } }
})

# 托盘图标
$script:Tray = New-Object System.Windows.Forms.NotifyIcon
try {
    $script:Tray.Icon = New-Object System.Drawing.Icon((Join-Path $script:Root 'src-tauri\icons\xiaomo.ico'))
} catch {
    $script:Tray.Icon = [System.Drawing.SystemIcons]::Application
}
$script:Tray.Text = '小墨 · 桌面宠物'
$script:Tray.Visible = $true

$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$itemSettings = $trayMenu.Items.Add('设置…')
$itemSettings.Add_Click({ Show-Settings })
$itemToggle = $trayMenu.Items.Add('显示 / 隐藏桌宠')
$itemToggle.Add_Click({ Toggle-Visible })
$itemPause = $trayMenu.Items.Add('暂停 / 恢复键鼠响应')
$itemPause.Add_Click({ $script:Paused = -not $script:Paused })
$itemThrough = $trayMenu.Items.Add('开启 / 关闭鼠标穿透')
$itemThrough.Add_Click({ Set-ClickThrough (-not $script:ClickThrough) })
$itemReset = $trayMenu.Items.Add('重置位置')
$itemReset.Add_Click({ Reset-Position })
$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$itemQuit = $trayMenu.Items.Add('退出')
$itemQuit.Add_Click({ Start-ExitSequence })
$script:Tray.ContextMenuStrip = $trayMenu
$script:Tray.Add_MouseClick({
    if ($_.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Toggle-Visible }
})

$win.Add_Loaded({
    $script:TypingUntil = Get-Date
    if (-not $cfg -or $cfg.x -eq $null -or $cfg.y -eq $null) { Place-BottomRight } else { Ensure-OnScreen }
    # 多屏 + 不同缩放时，窗口刚创建这一刻还不知道自己在哪块屏上，第一次摆位可能算偏。
    # 等 DPI 稳定后再校一次，越界就拉回工作区。（必须用 script 作用域，否则回调里取不到局部变量）
    $script:FixPosTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:FixPosTimer.Interval = [TimeSpan]::FromMilliseconds(900)
    $script:FixPosTimer.Add_Tick({
        try {
            $script:FixPosTimer.Stop()
            Ensure-OnScreen
            Save-Config
        } catch { }
    })
    $script:FixPosTimer.Start()
    if ($script:IsNight) { Show-LampOn }
    # 自检用：MOPET_SELFTEST_EXIT=秒数，到点自动走一遍离场，验证动画与进程退出
    $selfTest = $env:MOPET_SELFTEST_EXIT
    if ($selfTest) {
        try {
            $sec = [double]$selfTest
            $st = New-Object System.Windows.Threading.DispatcherTimer
            $st.Interval = [TimeSpan]::FromSeconds($sec)
            $st.Add_Tick({ $this.Stop(); try { Start-ExitSequence } catch { } })
            $st.Start()
        } catch { }
    }
})

$dispatcher = [System.Windows.Threading.Dispatcher]::CurrentDispatcher
$dispatcher.add_UnhandledException({
    param($sender, $args)
    try {
        Add-Content -LiteralPath (Join-Path $env:TEMP 'mopet_crash.txt') -Value ($args.Exception.ToString())
    } catch { }
})

[void]$win.ShowDialog()

# 窗口关掉后直接结束进程：托盘已释放，不给任何后台定时器留活口
[Environment]::Exit(0)
