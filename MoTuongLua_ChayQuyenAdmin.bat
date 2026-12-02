@echo off
chcp 65001 >nul
REM Bam chuot phai - Run as administrator: mo cong 8686 tren tuong lua de dien thoai ket noi duoc
REM Chi cho phep may trong cung mang noi bo (localsubnet), chi mang Rieng tu / Mien (khong mo tren mang Cong cong)
netsh advfirewall firewall delete rule name="GioDayPro 8686" >nul 2>nul
netsh advfirewall firewall add rule name="GioDayPro 8686" dir=in action=allow protocol=TCP localport=8686 profile=private,domain remoteip=localsubnet
echo Da mo cong 8686 cho mang Rieng tu (Private), chi may cung mang noi bo. Neu wifi dang de "Public", hay doi sang "Private".
pause
