# Oyun modları

Oda sahibi lobide modu seçer. Botlar isteğe bağlıdır: arkadaş odası botsuz açılır, oda sahibi
"Bot ekle" ile, takım modlarında "Mavi takıma bot ekle" / "Kırmızı takıma bot ekle" ile tek tek ekler.

Her modda: koşarken Boşluk ile pencereden, çitten, kasadan atlanır (en çok 1,45 m). Duvar kuran her şey
(Kunduz'un siperi, barikat, kale duvarı) önce yeşil hayalet gösterir, ikinci basışta ya da sol tıkta kurulur.

Mermi ve ok, kamera çizgisinin omuz hizasından çıkar: imleç neyi gösteriyorsa oraya gider (test: `tests/nisan.tscn`).

Durum: [x] yapıldı, [ ] sırada. Sayılar `scripts/db.gd` (KOVA, SALGIN, PATATES, TAKIM, SETLER), haritalar `scripts/world_mod.gd`.
Test: `tests/modlar.tscn -- <mod>`, harita görüntüsü: `tests/goster_mod.gd`.

## [x] Klasik
Adaya düşüş, ortadaki karakter çantaları, herkese yay, silahlar evlerde, daralan alan, son kalan kazanır.

## [x] Salgın (yetenek yok, ada yok)
- Harita: Kasaba. 32 ev, meydan, çıkmaz sokak yok. Çatıdan çatıya kapalı parkur turu, dört iskele, sokak
  engelleri ve altı sabit zıplama yastığı. Kaçan engelden çabuk (x0,9), kovalayan yavaş (x1,55) atlar.
- Herkes yaklaşık 110 m'lik çemberde rastgele yere ışınlanır, karakter görünüşü rastgeledir, yetenek yoktur.
- İlk 15 sn kaçma süresi. Sonra her 8 kişiden 1'i (en az 1) rastgele enfekte olur, 2,5 sn dönüşür. Enfekteler yeşil parlar.
- Kovalayan (enfekte) sol tıkla 1,5 m'deki sağlama dokunur; o da enfekte olur (2 sn sendeler), dokunan 1,2 sn yavaşlar.
  Oda sahibi uzaklığı küçük payla yeniden denetler.
- Kovalayanın nefesi: dolu nefesle en çok 3,5 sn %10 (patateste %15) daha hızlı koşar, nefes 7 sn'de dolar.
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

## [x] Sıcak Patates (yalnız kovalamaca)
- Harita: Pazar yeri, iki halka tezgâh. Yaklaşık 55 m'lik çemberde başlar, her tur daralır. Yetenek, eşya ve itme yok.
- Her turda kalanların 5'te 1'i (en az 1) rastgele bomba alır. Sayaç 18-22 sn, herkes görür, son 5 sn bip hızlanır.
- Bombacı kırmızı parlar, tepesinde bomba, herkesin haritasında görünür. Nefesli hız Salgın'daki gibi.
- Bombacı sol tıkla 1,6 m'deki birine bombayı geçirir; aynı kişiye 2 sn geri veremez.
- Süre bitince bombacı elenir ve izler. 4 sn ara, yeni tur. Alan dışında 6 sn kalan elenir. Son kalan kazanır.

## [x] Arkadaşlar botlara karşı
- Harita: Çiftlik. Çitli avlu, dört yol, çevrede silah evleri.
- Gerçek oyuncular (istenirse bot yardımcılarla) aynı takımda; 8 dalga haydut gelir, 4. ve 8. dalgada reis.
- İlk 35 sn ve dalga aralarında 24 sn evlerden silah toplanır; çantalar her arada yenilenir.
- Haydut sayısı ve silahı dalga ve oyuncu sayısıyla artar. Bot zorluğu haydut hasarını belirler.
- Ortak can: 2 + oyuncu sayısı, her dalga +1. Ölen 8 sn'de döner; can biterse dalga sonunu bekler.
  Herkes ölürse biter, 8. dalgayı atlatan kazanır.

## Takım modlarının ortak düzeni
- Mavi ve Kırmızı takım; herkes lobide kendi takımını seçer, oda sahibinde "Karıştır" var.
- Takım arkadaşının adı ve kol şeridi takım renginde, küçük haritada görünür; takım arkadaşına hasar gitmez.
- Her doğuşta 3 setten biri seçilir: Tüfek+tabanca, Pompalı+makineli, Keskin nişancı+altıpatlar. Herkeste 25 zırh.
- Karakter ve yeteneği her doğuşta rastgele gelir. Doğunca 3 sn dokunulmazlık.
- Her takım modu için ayrı harita. Bayrak ve Kral haritaları birebir aynalı (evlerin içi dahil), yollar eşit.
- Eksik takım 50 zırhla başlar ve %40 çabuk doğar.

## [x] Bayrak kapmaca
- Harita: İkiz Vadi; kuzeyde kayalık sırt, ortada yıkık meydan, güneyde köy sokağı.
- İki üs yaklaşık 110 m arayla. Karşı bayrağa dokunan alır; taşıyan %15 yavaş ve herkesin haritasında görünür.
- Taşıyan ölünce bayrak düşer; kendi takımından biri dokunursa hemen, kimse dokunmazsa 20 sn sonra üssüne döner.
- Kendi bayrağın yerindeyken getirirsen sayılır. 3 bayrak ya da 10 dk; berabere biterse ilk getiren kazanır.
- Yeniden doğma 12 sn.

## [x] Kral koruma
- Harita: Taht Vadisi; iki avlu, ortada dört rampalı taş set üstünde taht (iki takıma da önü dönük), çevresinde
  alçak siperler ve pazar tezgâhları, iki yan koridor.
- Takımlar eşit değilse eksik takımın kralı kişi başına 250 fazla canla başlar (en çok 2 kişi), tahtta 1,4 kat hızlı sayar.
- Her takımda rastgele bir kral: taç, 450 can, 100 zırh, yalnız tabanca. Yeri 15 sn'de bir karşı takıma kısa görünür.
- Tur iki yolla kazanılır: kral ortadaki taht halkasında (6,5 m) toplam 40 sn durur (düşman varken süre işlemez)
  ya da karşı kral düşürülür.
- Kralın 12 m yakınındakiler saniyede 4 can iyileşir, %15 fazla vurur.
- Kral Q Kalkan: 14 m içindeki takım 5 sn yarı hasar alır (22 sn bekleme). E Çağrı: ölenler hemen yanında doğar (40 sn).
- Kral yaşarken takım arkadaşları 10 sn'de kralın yanında doğar.
- Tur en çok 4 dk, sona doğru alan daralır. 3 turdan 2'sini alan kazanır; her tur kral değişir.

## [x] Kale kuşatması
- Harita: tepede surlu köy; ana kapı, iki yan gedik, iki köşe yıkığı.
- Savunanlar köyde 60 sn hazırlanır, herkese 3 duvar (220 can). Duvar hakkı maç boyunca 18 sn'de bir dolar,
  sahada en çok 16 duvar durur. Savunan 50 zırhla başlar.
- Saldıranlar sancak halkasında toplam 30 sn durarak sancağı alır; halkada savunan varsa sayaç durur.
- Saldıranların ortak can havuzu (kişi başına 4) var, 7 sn'de kampta doğarlar; savunanlar 12 sn'de köyde doğar.
- Saldırı en çok 5 dk, sonra taraflar değişir. Sancağı daha kısa sürede alan, alınamazsa daha çok ilerleyen kazanır.
