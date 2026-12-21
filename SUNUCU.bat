@echo off
rem Ayni Wi-Fi: bu pencere acikken herkes ekranda yazan adresten girer.
cd /d "%~dp0web"
set LISTE=1
start "" http://localhost:8080
node sunucu.js
pause
