# Oyunu web'e çıkarır ve GitHub'a gönderir. Site GitHub'daki değişikliği kendisi çeker.
# Yalnız çıktı almak için: .\yayinla.ps1 -SadeceCikti
param([string]$Not = 'Oyun güncellendi', [switch]$SadeceCikti)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$g = Join-Path (Split-Path $PSScriptRoot) 'araclar\godot\Godot_v4.8-stable_win64_console.exe'
$eski = if (Test-Path 'web\site\index.pck') { (Get-Item 'web\site\index.pck').LastWriteTime } else { [datetime]0 }
& $g --headless --path . --export-release Web | Out-Null
if (-not (Test-Path 'web\site\index.pck') -or (Get-Item 'web\site\index.pck').LastWriteTime -le $eski) { throw 'Web çıktısı alınamadı.' }
'Web çıktısı hazır: web\site'
if ($SadeceCikti) { return }
git add -A
git commit -m $Not
if ($LASTEXITCODE -ne 0) { 'Gönderilecek değişiklik yok.'; return }
git push
if ($LASTEXITCODE -ne 0) { throw 'GitHub''a gönderilemedi.' }
'GitHub''a gönderildi. Site birkaç dakikada yenilenir.'
