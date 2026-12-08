param([string]$Root = (Split-Path -Parent $PSScriptRoot))
<#
  一次性把素材按正确顺序重建好：
    1) rebuild-clean   从原始生成图重建 13 张干净底图（对齐、抠底）
    2) add-accessories 只贴便利贴（手串已去掉，脚本里默认不画）
    3) hole_fix2       清掉被围住的死白口袋、补 1-2px 透明缝、压灯臂死白高光
    4) night_clean     夜间帧轮廓外一律透明（必须在 fix-lamp 之前）
    5) fix-lamp        夜里台灯 ROI 抹白 + 垫一层程序画的暖柔光
    6) build-exit      重新合成下班离场帧
  用法: tools\finish-assets.ps1 -Root <mopet 根目录>
#>
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path -LiteralPath $Root).Path
$py = 'python'

& (Join-Path $Root 'tools\rebuild-clean.ps1') -Root $Root | Select-Object -Last 2
& (Join-Path $Root 'tools\add-accessories.ps1') -Root $Root -Only note | Select-Object -Last 1
& $py (Join-Path $Root 'tools\hole_fix2.py') | Select-Object -Last 3
& $py (Join-Path $Root 'tools\night_clean.py') | Select-Object -Last 3
& (Join-Path $Root 'tools\fix-lamp.ps1') -Root $Root | Select-Object -Last 2
& (Join-Path $Root 'tools\build-exit.ps1') -Root $Root | Select-Object -Last 2
& $py (Join-Path $Root 'tools\build_hands.py') | Select-Object -Last 2
& $py (Join-Path $Root 'tools\speck_clean.py') | Select-Object -Last 1

Copy-Item (Join-Path $Root 'assets\day\*.png') (Join-Path $Root 'ui\assets\day\') -Force
Copy-Item (Join-Path $Root 'assets\night\*.png') (Join-Path $Root 'ui\assets\night\') -Force
Copy-Item (Join-Path $Root 'assets\exit\day\*.png') (Join-Path $Root 'ui\assets\exit\day\') -Force
Copy-Item (Join-Path $Root 'assets\exit\night\*.png') (Join-Path $Root 'ui\assets\exit\night\') -Force
Write-Output 'assets rebuilt + synced'
