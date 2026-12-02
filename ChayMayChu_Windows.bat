@echo off
chcp 65001 >nul
title GioDayPro v3 - May chu mang LAN
cd /d "%~dp0"
REM Tuy chon: bo dau REM o dong duoi va sua thanh dia chi GitHub Pages cua ban de ban online tren CHINH may nay dong bo duoc
REM set GDP_ORIGINS=https://ten-tai-khoan.github.io
python -c "import sys" >nul 2>nul && (python GioDayPro_MayChu.py 8686 & goto :end)
py -3 -c "import sys" >nul 2>nul && (py -3 GioDayPro_MayChu.py 8686 & goto :end)
echo Khong thay Python - dung PowerShell co san cua Windows...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0GioDayPro_MayChu.ps1" -Port 8686
:end
pause
