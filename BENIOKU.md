# KAPAN

Arkadan görüşlü, voksel, 20 kişiye kadar dokuz modlu arkadaş oyunu. Godot 4.8, GDScript.
Tarayıcıda ve masaüstünde aynı odada oynanır. Modların kuralları: `MODLAR.md`.

## Çalıştırma

| Amaç | Dosya |
|---|---|
| Bilgisayarda oyna | `OYNA.bat` |
| Aynı Wi-Fi'da tarayıcıdan oyna | `SUNUCU.bat` (ekrandaki adresi arkadaşların açar) |
| Web çıktısı al ve GitHub'a gönder | `yayinla.ps1` (yalnız çıktı: `-SadeceCikti`) |
| Masaüstü paketi | `paketle.ps1` |

## Site

`web/` klasörü tek başına çalışan sitedir: `node sunucu.js` hem oyunun sayfasını verir hem odaları taşır,
ek paket istemez. `render.yaml` Render içindir; depo bağlanınca GitHub'a her gönderimde site yenilenir.

Yayın iki parçadır:
- Sayfa: https://kapan-dun.vercel.app (Vercel, `vercel.json`). GitHub'a her gönderimde kendiliğinden yenilenir.
- Odalar: https://kapan.onrender.com (Render, `render.yaml`). Depoya bağlı değil; `web/sunucu.js` değişirse
  Render panelinde "Manual Deploy" gerekir. Ücretsiz planda 15 dakika boş kalınca uyur, ilk açılış yavaştır.

Render adresi değişirse `web/site/oda-sunucusu.js` içindeki `RENDER` satırını güncelle. Vercel odaları taşıyamaz:
ücretsiz planda WebSocket en çok 5 dakika açık kalır ve bir odanın oyuncuları ayrı kopyalara düşebilir.

Akış: seçim adası (karakter çantaları, herkes yalnız bıçaklı) -> çanta alan yayla rastgele yere ışınlanır -> maç.
Silahlar ev çantalarında (`world.gd` `house_spots`), açıkta en çok 6 çanta vardır.

Sunucu yalnız mesaj taşır. Maçı oda sahibinin bilgisayarı yürütür, bu yüzden:
- odayı en güçlü bilgisayar ve en iyi internet kurmalı,
- oda sahibi tarayıcıdaysa oynarken sekmeyi arkaya atmamalı; çıkarsa maç biter.

Kopan oyuncunun yerini bot alır. Maç sürerken odaya girilemez.

## Dosyalar

| Dosya | İş |
|---|---|
| `scripts/db.gd` | Bütün denge sayıları |
| `scripts/game.gd` | Maç: seçim adası, ışınlanma, mermiler, alan. `c_` sunucuda, `s_` herkeste çalışır |
| `scripts/net.gd`, `relay_peer.gd` | Odalar, gecikme ayarı, site bağlantısı |
| `scripts/fighter.gd`, `rig.gd`, `player_ctl.gd` | Hareket ve envanter, görüntü, kamera ve nişan |
| `scripts/bot.gd`, `nav.gd` | Botlar |
| `scripts/mode_kova.gd`, `mode_takim.gd`, `mode_awp.gd` | Modlar: kovalamaca, takım, sniper |
| `scripts/world.gd`, `island.gd`, `grass.gd` | Klasik haritası, ada, çimen |
| `scripts/world_mod.gd`, `world_awp.gd` | Mod ve sniper haritaları |
| `scripts/hud.gd`, `menu.gd`, `settings_box.gd`, `ayar.gd` | Arayüz, ayarlar, tuşlar |
| `shaders/ana.gdshader`, `saydam.gdshader` | Bütün malzemeler. Yeni malzeme için yeni dosya açma: tarayıcıda ilk açılışı uzatır |
| `shaders/ortak.gdshaderinc` | Ortak renk işlevleri. `ayrinti` değeri zayıf modda (kalite 0) 0 olur, pahalı ayrıntılar atlanır |
| `tools/build_assets.gd` | Model, doku ve sesleri üretir |

## Testler

`G`, `araclar/godot` içindeki `..._console.exe` dosyasıdır; komutlar bu klasörden çalışır.

- Derleme: `G --headless --path . res://tests/denetle.tscn`
- Modlar: `G --headless --fixed-fps 60 --path . res://tests/modlar.tscn -- <mod>`
- Kurallar: `G --headless --fixed-fps 60 --path . res://tests/kurallar.tscn`
- Klavye, fare ve ekranlar: `G --path . res://tests/giris.tscn -- <klasör>` (pencere açılmalı)
- Botlarla tam maç: `G --headless --fixed-fps 60 --path . -- --solo --auto --log --bots=20 --once`
- Tarayıcı ölçümü: sunucu açıkken `node tests/web.mjs "http://localhost:8080/?solo&auto&olc" 40 4` (son sayı işlemciyi yavaşlatır)
- Görsel karşılaştırma (hep aynı açılar, ekran kartı süresiyle): `G --path . --rendering-method gl_compatibility --resolution 1280x720 --script res://tests/goster_gorsel.gd -- <klasör> <kalite>`
- Zayıf bilgisayardaki adım sayısıyla dene: testlerin başına `KAPAN_TIK=30`, oyuna `--tik=30`
- Kötü internet: sunucuyu `GECIKME=90 OYNAKLIK=120` ile aç

## Akıcılık ve gecikme

- Hareket saniyede 60 adım hesaplanır; kare hızı 45'in altında kalırsa 30'a iner (`main.gd`, `_adim_ayari`). Adım başına çalışan yeni kodda sabit oran ya da `randf() < x` kullanma, `dt` ile ölçekle (`bot.gd`, `_sans`).
- Uzaktaki oyuncular `Net.Hat.pay` kadar geriden gösterilir. Pay, konumların geliş düzenine göre kendisi ayarlanır.
- Hız karşılaştırırken eski ve yeni sürümü aynı anda, yan yana ölç: bilgisayarın hızı dakikadan dakikaya iki kat değişebiliyor.

## Bilinen sınırlar

- İsabeti ateş eden bildirir; sunucu merminin atıldığını ve hasarın üst sınırını denetler. Arkadaş arası içindir, hile koruması değildir.
- Tarayıcılar doğrudan bağlanır; ağ buna izin vermezse trafik oda sunucusundan geçer ve gecikme artar.

Yazı tipleri: Kenney Pixel (CC0), Space Grotesk (OFL, `assets/OFL-SpaceGrotesk.txt`).
