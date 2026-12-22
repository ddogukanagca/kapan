# KAPAN

Arkadan görüşlü, voksel, 20 kişiye kadar dokuz modlu arkadaş oyunu. Godot 4.8, GDScript.
Tarayıcıda ve masaüstünde aynı odada oynanır. Modların kuralları bu dosyanın sonunda.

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

## Modların kuralları

Oda sahibi lobide modu seçer. Botlar isteğe bağlıdır: arkadaş odası botsuz açılır, oda sahibi
"Bot ekle" ile, takım modlarında "Mavi takıma bot ekle" / "Kırmızı takıma bot ekle" ile tek tek ekler.

Her modda: koşarken Boşluk ile pencereden, çitten, kasadan atlanır (en çok 1,45 m). Duvar kuran her şey
(Kunduz'un siperi, barikat, kale duvarı) önce yeşil hayalet gösterir, ikinci basışta ya da sol tıkta kurulur.

Mermi ve ok, kamera çizgisinin omuz hizasından çıkar: imleç neyi gösteriyorsa oraya gider (test: `tests/nisan.tscn`).

Sayılar `scripts/db.gd` (KOVA, SALGIN, PATATES, TAKIM, SETLER), haritalar `scripts/world_mod.gd`.
Test: `tests/modlar.tscn -- <mod>`, harita görüntüsü: `tests/goster_mod.gd`.

### Klasik
Adaya düşüş, ortadaki karakter çantaları, herkese yay, silahlar evlerde, daralan alan, son kalan kazanır.

### Salgın (yetenek yok, ada yok)
- Harita: Kasaba. 32 ev, meydan, çıkmaz sokak yok. Çatıdan çatıya altı kalas; çatılara iki iskeleden ya da 15 evin
  arkasındaki duvar merdiveninden (yürüyerek, herkes 4,2 m/sn) çıkılır. Sokak engelleri ve altı sabit zıplama yastığı.
  Engelden kaçan x0,9, enfekte x1,12 sürede atlar (Patates'te bombacı x1,55).
- Herkes yaklaşık 110 m'lik çemberde rastgele yere ışınlanır, karakter görünüşü rastgeledir, yetenek yoktur.
- İlk 15 sn kaçma süresi. Sonra her 8 kişiden 1'i (en az 1) rastgele enfekte olur, 2,5 sn dönüşür. Enfekteler yeşil parlar.
- Kovalayan (enfekte) sol tıkla 1,5 m'deki sağlama dokunur; o da enfekte olur (2 sn sendeler), dokunan 1,2 sn yavaşlar.
  Oda sahibi uzaklığı küçük payla yeniden denetler.
- Kovalayanın nefesi: dolu nefesle en çok 4,5 sn (patateste 3,5 sn) %10 (patateste %15) daha hızlı koşar, nefes 7 sn'de dolar.
- Sağlam sol tıkla 1,5 m iter (3 sn bekleme, itilen 1,4 sn sendeler, 2 sn itilemez).
- Sağlamlar eşya toplar (tek eşya taşır, Q ile kullanır, T ile yerdekiyle değiştirir). Kovalayan eşya alamaz.
  - Sakız tabancası: 3 atış, vurulan kovalayan 2,5 sn yavaşlar.
  - Barikat: 5 sn duran tahta duvar, kovalayan iki vuruşta kırar.
  - Muz kabuğu: yere bırakılır, basan kovalayan 1,5 sn kayıp sendeler.
  - Zıplama yastığı: yere konur, basan çatıya fırlar.
- Eşyalar rastgele türde, evlere ve dışarıya, alanın içine düşer. Başta 6 tane, yenisi önce 18 sn'de bir,
  son dakikada 5 sn'de bir gelir. Zıplama yastığı başta seyrek, sona doğru sık.
- Alan zamanla daralır. Dışında 6 sn kalan sağlam enfekte olur.
- Son 60 sn ya da 2 sağlam kalınca sağlamlar enfektelerin haritasında görünür.
- 4 dakika. Süre bitince sağ kalan sağlamlar, herkes enfekte olursa enfekteler kazanır.
- Sonuç: kim kime bulaştırdı, ne kadar sağlam kaldı.

### Sıcak Patates (yalnız kovalamaca)
- Harita: Pazar yeri, iki halka tezgâh. Yaklaşık 55 m'lik çemberde başlar, her tur daralır. Yetenek, eşya ve itme yok.
- Her turda kalanların 5'te 1'i (en az 1) rastgele bomba alır. Sayaç 18-22 sn, herkes görür, son 5 sn bip hızlanır.
- Bombacı kırmızı parlar, tepesinde bomba, herkesin haritasında görünür. Nefesli hız Salgın'daki gibi.
- Bombacı sol tıkla 1,6 m'deki birine bombayı geçirir; aynı kişiye 2 sn geri veremez.
- Süre bitince bombacı elenir ve izler. 4 sn ara, yeni tur. Alan dışında 6 sn kalan elenir. Son kalan kazanır.

### Arkadaşlar botlara karşı
- Harita: Çiftlik. Çitli avlu, dört yol, çevrede silah evleri.
- Gerçek oyuncular (istenirse bot yardımcılarla) aynı takımda; 8 dalga haydut gelir, 4. ve 8. dalgada reis.
- İlk 35 sn ve dalga aralarında 24 sn evlerden silah toplanır; çantalar her arada yenilenir.
- Haydut sayısı ve silahı dalga ve oyuncu sayısıyla artar. Bot zorluğu haydut hasarını belirler.
- Ortak can: 2 + oyuncu sayısı, her dalga +1. Ölen 8 sn'de döner; can biterse dalga sonunu bekler.
  Herkes ölürse biter, 8. dalgayı atlatan kazanır.

### Takım modlarının ortak düzeni
- Mavi ve Kırmızı takım; herkes lobide kendi takımını seçer, oda sahibinde "Karıştır" var.
- Takım arkadaşının adı ve kol şeridi takım renginde, küçük haritada görünür; takım arkadaşına hasar gitmez.
- Her doğuşta 3 setten biri seçilir: Tüfek+tabanca, Pompalı+makineli, Keskin nişancı+altıpatlar. Herkeste 25 zırh.
- Karakter ve yeteneği her doğuşta rastgele gelir. Doğunca 3 sn dokunulmazlık.
- Her takım modu için ayrı harita. Bayrak ve Kral haritaları birebir aynalı (evlerin içi dahil), yollar eşit.
- Eksik takım 50 zırhla başlar ve %40 çabuk doğar.

### Bayrak kapmaca
- Harita: İkiz Vadi; kuzeyde kayalık sırt, ortada yıkık meydan, güneyde köy sokağı.
- İki üs yaklaşık 110 m arayla. Karşı bayrağa dokunan alır; taşıyan %15 yavaş ve herkesin haritasında görünür.
- Taşıyan ölünce bayrak düşer; kendi takımından biri dokunursa hemen, kimse dokunmazsa 20 sn sonra üssüne döner.
- Kendi bayrağın yerindeyken getirirsen sayılır. 3 bayrak ya da 10 dk; berabere biterse ilk getiren kazanır.
- Yeniden doğma 12 sn.

### Kral koruma
- Tur yok, maç kesintisiz: 150 puana ilk ulaşan ya da 8 dakika sonunda önde olan kazanır.
- Üç taht var, aynı anda biri açık (ışık sütunu). 45 saniyede bir yer değiştirir, yenisi 10 saniye önceden haber verilir.
- Kral açık tahtın halkasında (6,5 m) dururken saniyede 2 puan. Halkada düşman varsa: bizimkiler kalabalıksa 1 puan, değilse çekişmeli.
  İki kral birden halkadaysa kimse alamaz.
- Karşı kralı düşürmek +10. Düşen takımın tacı 3 saniye sonra az kral olmuş birine geçer, canı dolar.
- Kral: 250 + rakip başına 40 can (5'e 5'te 450), en az 50 zırh, kendi seti. Eksik takımın kralına kişi başına 150 can daha (en çok 2 kişi).
- İki kral da herkese sürekli görünür, saklanmak işe yaramaz.
- Kralın 12 m yakınındakiler saniyede 4 can iyileşir, %15 fazla vurur.
- Kral Q Kalkan: 14 m içindeki takım 5 sn yarı hasar alır (22 sn bekleme). E Çağrı: ölenler hemen yanında doğar (45 sn).
- Herkes 7 saniyede kendi üssünde doğar.
- Üç harita, lobide seçilir ya da rastgele gelir; hepsi doğu-batı aynalı:
  - Kanyon: nehir, üç kara geçidi, iki asma köprü. Nehirden yavaş ama gizli geçilir.
  - Tapınak: üç katlı piramit, tepede taht. Rüzgâr taşları ikinci kata fırlatır. İki yanda harabeler.
  - Saray: sütunlu taht salonu, üstünden atlanan çit bahçesi, havuzlu avlu.

### Kale kuşatması
- Harita: tepede surlu köy; ana kapı, iki yan gedik, iki köşe yıkığı.
- Savunanlar köyde 60 sn hazırlanır, herkese 3 duvar (220 can). Duvar hakkı maç boyunca 18 sn'de bir dolar,
  sahada en çok 16 duvar durur. Savunan 50 zırhla başlar.
- Saldıranlar sancak halkasında toplam 30 sn durarak sancağı alır; halkada savunan varsa sayaç durur.
- Saldıranların ortak can havuzu (kişi başına 4) var, 7 sn'de kampta doğarlar; savunanlar 12 sn'de köyde doğar.
- Saldırı en çok 5 dk, sonra taraflar değişir. Sancağı daha kısa sürede alan, alınamazsa daha çok ilerleyen kazanır.

### Sniper (takımlı `awp`, herkes tek `awptek`)
- Haritalar: Kum Tapınağı, Kar Kalesi (`Db.AWP_HARITA`), lobide seçilir ya da rastgele. Herkes tek sürümünde ek duvar var.
- Yalnız sniper (5 mermi, bol yedek) ve bıçak. Yetenek, bomba, can eşyası, silah atma yok.
- Ölen tur bitene kadar bekler, takım arkadaşını (herkes tekte herkesi) izler. Tur bitince herkes geri doğar, 3 sn donuk bekler.
- Takımlı: karşı takım bitince tur alınır. Süre (120 sn) dolarsa çok kişisi kalan alır, eşitse kimse almaz. 7 tur, en çok 13.
- Herkes tek: son kalan turu alır, süre dolarsa kimse almaz. 5 tur, en çok 13; eşitlikte çok vuran kazanır.
- Turun son 25 sn'sinde herkes haritada görünür. Takım arkadaşına zarar yok, tur arasında ölünmez.
- Tek mermi neresine değerse düşürür (`TAKIM.awp.tek_atis`).
- Kod: `scripts/mode_awp.gd`, `scripts/world_awp.gd`. Ölçüm: `tests/goster_awp.gd -- <klasör> <harita> [tek] olc`.
