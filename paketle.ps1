# Arkadaşlara gönderilecek zip'i hazırlar: D:\oyun\kapan_paket\KAPAN.zip
$ErrorActionPreference = 'Stop'
$kok = $PSScriptRoot
$cikis = Join-Path (Split-Path $kok) 'kapan_paket'
$ic = Join-Path $cikis 'KAPAN'
if (Test-Path $ic) { Remove-Item $ic -Recurse -Force -Confirm:$false }
New-Item -ItemType Directory -Force "$ic\oyun" | Out-Null
foreach ($x in 'assets', 'scripts', 'shaders', 'main.tscn', 'project.godot') { Copy-Item (Join-Path $kok $x) "$ic\oyun" -Recurse }
Copy-Item (Join-Path (Split-Path $kok) 'araclar\godot\Godot_v4.8-stable_win64.exe') "$ic\oyun\KAPAN.exe"
Set-Content "$ic\OYNA.bat" "@echo off`r`ncd /d `"%~dp0oyun`"`r`nstart `"`" KAPAN.exe --path ." -Encoding ascii
Copy-Item (Join-Path $kok 'OYUNCUYA.txt') $ic
$zip = Join-Path $cikis 'KAPAN.zip'
Compress-Archive -Path $ic -DestinationPath $zip -Force
'{0}  {1:N0} MB' -f $zip, ((Get-Item $zip).Length / 1MB)
