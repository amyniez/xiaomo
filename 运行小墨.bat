@echo off
rem 小墨桌面宠物 · 免安装启动
setlocal
cd /d "%~dp0"
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0runner\pet.ps1"
endlocal
