extends RefCounted
## Oyunun bütün sayıları burada. Denge ayarı için yalnızca bu dosya değiştirilir.

const MAX_PLAYERS := 20
const CHAR_COUNT := 10           # seçilebilen karakter sayısı; 11. sıradaki "çaylak" seçilemez
const ROOKIE := 10
const MAX_HP := 100.0
const MAX_ARMOR := 50.0
const ARMOR_ABSORB := 0.4        # zırh varken hasarın bu kadarını zırh yer

# Hızlar m/sn. İlk sürüm (4,6 / 6,9) ile gerçekçi sürüm (3,8 / 5,2) arası; silah ağırlaştıkça biraz düşer.
const WALK := 4.5
const SPRINT := 6.4
const CROUCH := 2.3
const AIM_WALK := 2.8
const JUMP := 5.9
const GRAVITY := 15.0
const HEAD_Y := 1.12             # bu yüksekliğin üstü kafa sayılır

# Seçim adası
const ISLE_Y := 260.0
const ISLE_R := 46.0
const DROP_HEIGHT := 85.0
const FREEFALL := 21.0
const FREEFALL_H := 13.0
const CHUTE_FALL := 7.0
const CHUTE_H := 8.0
const CHUTE_AUTO := 24.0
const PICK_TIME := 40.0          # atlayıştan sonra; süre bitince kalan çantalar dağıtılır
const PICK_HOLD := 0.8
const RING_TIME := 2.6           # beyaz halka ve ışık, sonra ışınlanma

## Karakterler: her birinin kendi yeteneği ve çantası var.
const CHARS := [
	{id="ayi", ad="Boz", tur="Ayı", yetenek="sifa", renk=Color("c8433a")},
	{id="tilki", ad="Kızıl", tur="Tilki", yetenek="atilma", renk=Color("e8792b")},
	{id="bukalemun", ad="Alaca", tur="Bukalemun", yetenek="gorunmez", renk=Color("8fce3a")},
	{id="kedi", ad="Gölge", tur="Kedi", yetenek="sessiz", renk=Color("5f72a8")},
	{id="tavsan", ad="Zıpır", tur="Tavşan", yetenek="zipla", renk=Color("5b9bd8")},
	{id="kaplumbaga", ad="Kubbe", tur="Kaplumbağa", yetenek="kabuk", renk=Color("4f9a5b")},
	{id="baykus", ad="Puhu", tur="Baykuş", yetenek="goru", renk=Color("a98a5f")},
	{id="kunduz", ad="Kütük", tur="Kunduz", yetenek="siper", renk=Color("f0b429")},
	{id="kokarca", ad="Duman", tur="Kokarca", yetenek="sis", renk=Color("9b6fc4")},
	{id="boga", ad="Toros", tur="Boğa", yetenek="ofke", renk=Color("a8382f")},
	{id="caylak", ad="Çaylak", tur="Çaylak", yetenek="", renk=Color("b9c4bd")},
]

const ABILITIES := {
	sifa = {ad="Kış Uykusu", kisa="Can doldur", aciklama="3,5 saniyede 35 can. Yavaşlatır, ateş edersen bozulur.", bekleme=32.0, sure=3.5, can=35.0},
	atilma = {ad="Atılma", kisa="Fırla", aciklama="Gittiği yöne 6 metre fırlar.", bekleme=16.0, sure=0.2},
	gorunmez = {ad="Renk Oyunu", kisa="Görünmez ol", aciklama="3,5 saniye neredeyse görünmez. Yakından silüeti seçilir, ateş edince bozulur.", bekleme=34.0, sure=3.5},
	sessiz = {ad="Kadife Pati", kisa="Sessiz ol", aciklama="8 saniye adımı ve silahı duyulmaz, biraz hızlı yürür.", bekleme=24.0, sure=8.0},
	zipla = {ad="Dev Sıçrayış", kisa="Yükseğe zıpla", aciklama="Teras çatılara çıkacak kadar zıplar. Havadayken isabeti düşer.", bekleme=20.0, sure=0.1},
	kabuk = {ad="Kabuk", kisa="Korun", aciklama="3 saniye hasarın yüzde 40'ını keser. Bu sırada koşamaz.", bekleme=30.0, sure=3.0, azalt=0.4},
	goru = {ad="Gece Gözü", kisa="Düşman gör", aciklama="45 metredeki düşmanları 3 saniye duvar arkasından gösterir.", bekleme=32.0, sure=3.0, menzil=45.0},
	siper = {ad="Tahta Siper", kisa="Duvar kur", aciklama="14 saniye duran, 160 canlık tahta duvar kurar.", bekleme=24.0, sure=14.0, can=160.0},
	sis = {ad="Koku Bulutu", kisa="Sis bırak", aciklama="Bulunduğu yere 10 saniyelik, 6 metrelik sis bırakır.", bekleme=20.0, sure=10.0, yaricap=6.0},
	ofke = {ad="Öfke", kisa="Hızlan", aciklama="5 saniye daha hızlı koşar ve silahını daha çabuk doldurur.", bekleme=30.0, sure=5.0, hiz=1.15, doldur=1.25},
}
const ABILITY_GAP := 3.0         # iki yetenek arka arkaya basılamaz

## Sıra ağda sayı olarak gider, araya ekleme yapma, sona ekle.
const WEAPON_ORDER := ["bicak", "tabanca", "altipatlar", "makineli", "pompali", "tufek", "sniper", "yay"]
## v: mermi hızı m/sn. agir: taşırken hız çarpanı.
## sekme: yukarı tepme (derece). dagilma: kalçadan, nisanli: nişandayken (derece).
const WEAPONS := {
	bicak = {ad="Bıçak", hasar=40.0, hiz=1.8, menzil=2.3, sarjor=0, sekme=0.0, dagilma=0.0, nisanli=0.0, kafa=1.0, oto=true, sarsinti=0.05, agir=1.05, v=0.0},
	tabanca = {ad="Tabanca", hasar=20.0, hiz=5.5, menzil=160.0, sarjor=12, doldur=1.4, sekme=0.9, dagilma=0.9, nisanli=0.3, kafa=1.7, oto=false, sarsinti=0.10, agir=1.0, v=260.0},
	altipatlar = {ad="Altıpatlar", hasar=48.0, hiz=1.7, menzil=200.0, sarjor=6, doldur=2.3, sekme=2.6, dagilma=0.7, nisanli=0.2, kafa=1.9, oto=false, sarsinti=0.22, agir=1.0, v=330.0},
	makineli = {ad="Hafif Makineli", hasar=16.0, hiz=12.5, menzil=160.0, sarjor=28, doldur=1.9, sekme=0.5, dagilma=1.6, nisanli=0.6, kafa=1.4, oto=true, sarsinti=0.08, agir=0.98, v=300.0},
	pompali = {ad="Pompalı", hasar=10.0, hiz=1.15, menzil=55.0, sarjor=6, doldur=2.5, sekme=3.4, dagilma=4.0, nisanli=3.2, kafa=1.25, oto=false, sacma=9, sarsinti=0.34, agir=0.96, v=250.0},
	tufek = {ad="Piyade Tüfeği", hasar=23.0, hiz=8.0, menzil=340.0, sarjor=30, doldur=2.2, sekme=0.75, dagilma=0.85, nisanli=0.2, kafa=1.6, oto=true, sarsinti=0.11, agir=0.96, v=480.0},
	sniper = {ad="Keskin Nişancı", hasar=78.0, hiz=0.7, menzil=520.0, sarjor=5, doldur=2.9, sekme=5.0, dagilma=3.4, nisanli=0.02, kafa=2.0, oto=false, durbun=true, sarsinti=0.4, agir=0.94, v=620.0},
	yay = {ad="Yay", hasar=48.0, hiz=1.3, menzil=170.0, sarjor=1, doldur=0.9, sekme=0.5, dagilma=1.6, nisanli=0.15, kafa=1.8, oto=false, sarsinti=0.05, agir=1.0, v=80.0, sessiz=true},
}
## Silah mermisi bu mesafeye kadar anında ve düz gider (ilk sürümün hissi).
## Ötesinde uçuş süresi ve düşüş başlar: çok uzaktakinin önüne ve üstüne nişan alınır.
const INSTANT := 80.0
const BULLET_G := 14.0
const ARROW_G := 9.8
const RUN_SPREAD := 0.16         # her m/sn hız için eklenen dağılma (derece); nişanda yarısı

const GRENADE_ORDER := ["el", "molotof", "sisb"]
const GRENADES := {
	el = {ad="El Bombası", fitil=2.6, hasar=100.0, yaricap=7.0},
	molotof = {ad="Yangın Şişesi", fitil=6.0, hasar=13.0, yaricap=3.6, sure=7.0},
	sisb = {ad="Sis Bombası", fitil=1.4, yaricap=5.0, sure=10.0},
}

const HEALS := {
	ilkyardim = {ad="İlk Yardım", can=70.0, sure=4.5},
	sargi = {ad="Sargı", can=25.0, sure=2.4},
}

## Ev çantaları: [ad, ağırlık]
const LOOT_GUN := [["tabanca", 22], ["altipatlar", 14], ["makineli", 22], ["pompali", 18], ["tufek", 16], ["sniper", 8]]
const LOOT_GUN_GOLD := [["pompali", 15], ["tufek", 45], ["sniper", 40]]
const LOOT_EXTRA := [["mermi", 34], ["sargi", 30], ["ilkyardim", 9], ["yelek", 12], ["el", 12], ["molotof", 8], ["sisb", 9], ["yetenek", 9]]
## Karakter çantasında yalnız basit bir yay vardır; silahlar evlerden toplanır.
const START_KIT := ["yay"]

const BAG_HOLD := 0.8            # sıradan çantayı açma süresi
const RACE_PASSIVE := 0.07       # yarış çantası: saniyede kendiliğinden dolan
const RACE_GOOD := 0.17          # doğru anda basınca
const RACE_BAD := 0.08           # yanlış anda basınca kaybedilen
const BAG_RANGE := 2.6

const MAP_R := 143.0
## Daralma: [bekleme, daralma süresi, yeni yarıçap oranı, saniyelik hasar]
const ZONES := [
	[65.0, 45.0, 0.62, 1.5],
	[50.0, 40.0, 0.38, 3.0],
	[42.0, 34.0, 0.20, 6.0],
	[34.0, 28.0, 0.08, 10.0],
	[24.0, 22.0, 0.0, 16.0],
]
const AIRDROPS := [75.0, 160.0, 240.0]

const BOT_NAMES := ["Çakır", "Fındık", "Paşa", "Kestane", "Limon", "Şimşek", "Boncuk", "Tarçın", "Zeytin", "Poyraz", "Mercan", "Kavak", "Tosun", "Karamel", "Yaprak", "Duman", "Pamuk", "Ceviz", "Rüzgar", "Bulut", "Kaya", "Şeker"]


static func weighted(rng: RandomNumberGenerator, table: Array) -> String:
	var w := PackedFloat32Array()
	for t in table:
		w.append(float(t[1]))
	return table[rng.rand_weighted(w)][0]


static func any_ability(rng: RandomNumberGenerator, not_this: String = "") -> String:
	var k: Array = ABILITIES.keys().filter(func(x): return x != not_this)
	return "y:" + str(k[rng.randi() % k.size()])


static func roll_bag(rng: RandomNumberGenerator, gold: bool, house: bool = true) -> Array:
	var out: Array = []
	if gold:
		out = [weighted(rng, LOOT_GUN_GOLD), "yelek", "yetenek", ["ilkyardim", "el", "mermi"][rng.randi() % 3]]
	else:
		out = [weighted(rng, LOOT_GUN) if rng.randf() < (0.78 if house else 0.15) else weighted(rng, LOOT_EXTRA), weighted(rng, LOOT_EXTRA)]
	for i in out.size():
		if out[i] == "yetenek":
			out[i] = any_ability(rng)
	return out


static func item_name(it: String) -> String:
	if it.begins_with("y:"):
		return ABILITIES[it.substr(2)].ad
	if it.begins_with("g:"):
		it = it.split(":")[1]
	if WEAPONS.has(it):
		return WEAPONS[it].ad
	if GRENADES.has(it):
		return GRENADES[it].ad
	if HEALS.has(it):
		return HEALS[it].ad
	return {mermi="Mermi", yelek="Yelek"}.get(it, it)


## Eşyanın küçük resminin adı (yoksa boş).
static func icon_of(it: String) -> String:
	if it.begins_with("y:"):
		return "y_" + it.substr(2)
	if it.begins_with("g:"):
		it = it.split(":")[1]
	if WEAPONS.has(it) or GRENADES.has(it):
		return "w_" + it
	return "e_" + it


## Ok 25 metrede tam nişana gitsin diye gereken küçük kaldırma açısı. Silahlar düz atar.
static func zero_angle(w: String) -> float:
	var v: float = WEAPONS[w].v
	return ARROW_G * 25.0 / (2.0 * v * v) if w == "yay" else 0.0


## Hedefe varış süresi: silahta ilk INSTANT metre bedava.
static func flight(w: String, d: float) -> float:
	return (d if w == "yay" else maxf(d - INSTANT, 0.0)) / float(WEAPONS[w].v)
