# Oyunu web'e çıkarır ve GitHub'a gönderir. Site GitHub'daki değişikliği kendisi çeker.
# Yalnız çıktı almak için: .\yayinla.ps1 -SadeceCikti
param([string]$Not = 'Oyun güncellendi', [switch]$SadeceCikti)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$g = Join-Path (Split-Path $PSScriptRoot) 'araclar\godot\Godot_v4.8-stable_win64_console.exe'
$eski = if (Test-Path 'web\site\index.pck') { (Get-Item 'web\site\index.pck').LastWriteTime } else { [datetime]0 }
& $g --headless --path . --export-release Web | Out-Null
if (-not (Test-Path 'web\site\index.pck') -or (Get-Item 'web\site\index.pck').LastWriteTime -le $eski) { throw 'Web çıktısı alınamadı.' }
# Tarayıcı belleği: motorun başlatıcısında üç küçük düzeltme
$eskiOku = "\t\t\tstart: function (controller) {`n\t\t\t\tonloadprogress(reader, controller).then(function () {`n\t\t\t\t\tcontroller.close();`n\t\t\t\t});`n\t\t\t},`n\t\t}), {".Replace('\t', "`t")
# parça parça okur, işi biten parçayı hemen boşaltır (yoksa 40 MB'lık indirme bellekte kalıyor)
$yeniOku = @'
			pull: function (controller) {
				return new Promise(function (resolve) {
					// kopan bağlantı burada yakalanmaz: sayfanın kendi "yeniden dene" düzeni görsün
					reader.read().then(function (result) {
						const bos = function (p) { if (window.chrome && p && p.buffer.transfer) p.buffer.transfer(0); };
						bos(load_status.eski);
						load_status.eski = load_status.son;
						load_status.son = result.value;
						if (result.done) {
							load_status.done = true;
							controller.close();
							bos(load_status.eski);
						} else {
							load_status.loaded += result.value.length;
							controller.enqueue(result.value);
						}
						resolve();
					});
				});
			},
		}, { highWaterMark: 0 }), {
'@.Replace("`r`n", "`n").TrimEnd()
$js = 'web\site\index.js'
$m = [IO.File]::ReadAllText($js)
foreach ($d in @(
    @($eskiOku, $yeniOku),
    @('response.clone().body', 'response.body'),          # 32 MB'lık motor dosyasının kullanılmayan kopyası tutulmasın
    @('oldSize*(1+.2/cutDown)', 'oldSize*(1+.04/cutDown)') # bellek gerektiği kadar büyüsün, %20 fazladan ayırmasın
)) {
    if (-not $m.Contains($d[0])) { throw "Motorun başlatıcısı değişmiş, bulunamadı: $($d[0])" }
    $m = $m.Replace($d[0], $d[1])
}
[IO.File]::WriteAllText($js, $m)
'Web çıktısı hazır: web\site'
if ($SadeceCikti) { return }
git add -A
git commit -m $Not
if ($LASTEXITCODE -ne 0) { 'Gönderilecek değişiklik yok.'; return }
git push
if ($LASTEXITCODE -ne 0) { throw 'GitHub''a gönderilemedi.' }
'GitHub''a gönderildi. Site birkaç dakikada yenilenir.'
