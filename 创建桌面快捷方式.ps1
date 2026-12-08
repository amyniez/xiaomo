# 在桌面创建「小墨桌宠」快捷方式（免安装版）
$root = Split-Path -Parent $MyInvocation.MyCommand.Path

$desktop = [Environment]::GetFolderPath('Desktop')
$linkPath = Join-Path $desktop '小墨桌宠.lnk'

$shell = New-Object -ComObject WScript.Shell
$lnk = $shell.CreateShortcut($linkPath)
$lnk.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$root\runner\pet.ps1`""
$lnk.WorkingDirectory = $root
$lnk.IconLocation = "$root\src-tauri\icons\xiaomo.ico"
$lnk.Description = '小墨 · 桌面宠物'
$lnk.Save()

Write-Host "已创建快捷方式：$linkPath"
