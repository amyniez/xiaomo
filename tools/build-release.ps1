<#
  打一个「发给别人用」的免安装发布包。

  产出：
    release\小墨\            可直接运行（双击 运行小墨.bat）
    release\小墨-桌宠.zip    给别人的压缩包

  只带运行必需的文件：pet.ps1 + 昼夜两套画 + 离场六帧 + 图标。
  备份、原始生成图、tools、docs、ui 副本都不进包。

  用法: pwsh -File tools\build-release.ps1
#>
param([string]$Root = (Split-Path -Parent $PSScriptRoot))

$ErrorActionPreference = 'Stop'
$out = Join-Path $Root 'release'
$app = Join-Path $out '小墨'
if (Test-Path $app) { Remove-Item $app -Recurse -Force }
New-Item -ItemType Directory -Path $app -Force | Out-Null

# 1) 主程序
New-Item -ItemType Directory -Path (Join-Path $app 'runner') -Force | Out-Null
Copy-Item (Join-Path $Root 'runner\pet.ps1') (Join-Path $app 'runner') -Force

# 2) 画面素材
$assetRoot = Join-Path $Root 'assets'
$dst = Join-Path $app 'assets'
foreach ($d in 'day', 'night') {
    New-Item -ItemType Directory -Path (Join-Path $dst $d) -Force | Out-Null
    $names = if ($d -eq 'day') { 'idle', 'typing', 'typing_l', 'typing_r', 'tea', 'sleep', 'patch_l', 'patch_r' }
             else { 'idle', 'typing', 'typing_l', 'typing_r', 'tea', 'sleep', 'lamp', 'patch_l', 'patch_r' }
    foreach ($n in $names) {
        $src = Join-Path $assetRoot "$d\$n.png"
        if (Test-Path $src) { Copy-Item $src (Join-Path $dst "$d\$n.png") -Force }
        else { Write-Warning "缺少素材: $d\$n.png" }
    }
}
foreach ($d in 'day', 'night') {
    New-Item -ItemType Directory -Path (Join-Path $dst "exit\$d") -Force | Out-Null
    for ($i = 1; $i -le 6; $i++) {
        Copy-Item (Join-Path $assetRoot "exit\$d\e$i.png") (Join-Path $dst "exit\$d\e$i.png") -Force
    }
}
Copy-Item (Join-Path $assetRoot 'icon.png') (Join-Path $dst 'icon.png') -Force

# 3) 托盘图标（脚本里读 src-tauri\icons\icon.ico，缺了会退回系统图标）
$icoSrc = Join-Path $Root 'src-tauri\icons\icon.ico'
if (Test-Path $icoSrc) {
    New-Item -ItemType Directory -Path (Join-Path $app 'src-tauri\icons') -Force | Out-Null
    Copy-Item $icoSrc (Join-Path $app 'src-tauri\icons\icon.ico') -Force
}

# 4) 启动器
Copy-Item (Join-Path $Root '运行小墨.bat') (Join-Path $app '运行小墨.bat') -Force

# 5) 给使用者的说明
$readme = @'
小墨 · 桌面宠物（免安装）

【怎么跑】
双击 运行小墨.bat 就行，不用安装任何东西。
如果 Windows 提示"此文件来自网络"，右键压缩包 → 属性 → 勾选"解除锁定"，
或者解压后右键 pet.ps1 属性里解除锁定，再双击 .bat。

【系统要求】
Windows 10 / 11（自带 PowerShell 5.1 和 .NET Framework，无需另装）。
支持多显示器和高 DPI 缩放，窗口会自动贴着主屏右下角出现。

【怎么用】
· 左键拖动：换位置
· 右键菜单：设置… / 隐藏桌宠 / 暂停键鼠响应 / 开启鼠标穿透 / 重置位置 / 退出
· 你打字它就会跟着打字，连续快速敲 30 秒以上头顶会冒烟
· 7:00–18:00 白天画面（开灯前的自然光），18:00 之后自动换夜晚画面，夜里有台灯
· 退出走完整动效：起身 → 说出"下班" → 转身走开 → 淡出

【设置存在哪】
%APPDATA%\local.mopet.app\settings.json（缩放、位置、是否置顶等）
删掉这个文件夹就恢复默认。

【怎么彻底退出】
右键菜单 → 退出（或托盘图标右键退出）。直接关掉看不见，它是无边框透明窗口。
'@
Set-Content (Join-Path $app '使用说明.txt') -Value $readme -Encoding UTF8

# 6) 压缩
$zip = Join-Path $out '小墨-桌宠.zip'
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path $app -DestinationPath $zip -CompressionLevel Optimal

$size = (Get-Item $zip).Length / 1MB
$cnt = (Get-ChildItem $app -Recurse -File | Measure-Object).Count
Write-Output ("发布完成: {0}  ({1:N1} MB, {2} 个文件)" -f $zip, $size, $cnt)
