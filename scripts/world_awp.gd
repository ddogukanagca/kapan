extends "res://scripts/world_mod.gd"
## Yalnız keskin nişancı haritaları. Hepsi duvarla çevrili dikdörtgen alan, x ekseninde aynalı.
## tek = true: herkes tek sürümü; yan yollara perdeler eklenir, doğma yerleri dağılır.

const TUGLA := Color("d08a68")
const KUM := Color("e8cf98")
const KUM2 := Color("cdae74")
const KAR := Color("d3deea")
const BUZ := Color("86cdec")
const LAMBA := Color("ffd45e")

## Herkes tek doğma yerleri: birbirini görmeyen, en az 11 m aralıklı noktalar (tests/goster_awp.gd ölçümünden).
## Seçilen iki haritada sondaki birkaç yer 20 kişiye tamamlar: yalnız kalabalıkta kullanılır.
const TEKLI := {
	sandik = [[-43,-2],[2,13],[-43,10],[26,-20],[44,-8],[32,19],[38,4],[-34,-20],[-19,-17],[-31,16],[41,-20],[-16,16],[44,19],[-46,-20],[-1,-14]],
	kumtapinak = [[44,22],[5,-14],[44,-8],[-43,-11],[-10,19],[44,7],[-43,13],[26,-2],[20,-20],[-25,-23],[-43,1],[-25,1],[-31,16],[44,-2],[32,-2],[-13,-11],[20,10],[8,10],[-46,7],[44,13]],
	karkale = [[-45,-10],[-42,8],[-30,5],[45,-16],[-3,20],[39,17],[42,2],[30,-4],[-9,-22],[-48,20],[33,-16],[27,8],[18,17],[-33,17],[3,-19],[-27,-10],[48,8],[-48,-1],[48,-10],[-42,-16]],
	gar = [[-18,-17],[27,-23],[6,-14],[-42,19],[-30,22],[48,16],[42,-8],[-45,-2],[-48,-23],[33,10],[-6,-14],[0,22],[39,-23],[45,4],[-36,-20],[15,19],[-33,-2]],
	liman = [[37,-11],[-41,-23],[-41,-11],[-44,10],[-23,22],[31,16],[43,10],[46,-20],[25,-14],[-29,7],[-47,22],[49,22],[-35,19],[46,-2],[-50,-2],[28,1]],
	iskele = [[-43,16],[41,-5],[-31,-26],[20,-23],[8,-26],[44,22],[20,25],[-43,-17],[8,19],[29,7],[44,10],[-16,25],[-43,-2],[-22,1],[35,-20],[-31,10]],
	teras = [[-41,-29],[46,1],[25,28],[-47,-14],[-50,19],[-29,28],[43,-14],[49,13],[-8,4],[37,22],[46,-29],[49,25],[-38,19],[-44,4]],
}

var tek := false
var _kopruler: Array = []        # [z, genişlik, yükseklik, yarım düz boy, rampa boyu, renk]
var _plat: Array = []            # [merkez, yarım boy, yükseklik, [[yön, kayma, yarım genişlik, uzunluk]]]


# ----------------------------------------------------------- yapı taşları ---

## Alan: yarım boylar, çevre duvarı ve doğma sırası.
func _alan(hx: float, hz: float, h: float, col: Color, ust: Color, mat: String = "tas") -> void:
	limit = 66.0
	villages = [Vector2(hx - 5.0, 0)]
	_ayna = true
	_dalga = 0.0
	arazi_yakin = 175.0          # dürbünle bakınca kaba arazi görünmesin
	yer = {alan = Vector2(hx, hz), tekli = _iki(TEKLI[harita])}
	_blok(hx + 0.6, h * 0.5 - 0.3, 0, Vector3(1.2, h + 0.6, hz * 2.0 + 2.4), 0.0, mat, col)
	_blok(hx + 0.6, h + 0.15, 0, Vector3(1.6, 0.3, hz * 2.0 + 2.8), 0.0, mat, ust, false)
	for sg in [-1.0, 1.0]:
		if _nehir > 0.0 and _gecit.is_empty():
			_blok(0, h * 0.5 - 0.3, sg * (hz + 0.6), Vector3(_nehir * 2.6, h * 2.0 + 10.0, 1.2), 0.0, mat, col)
		_blok(hx * 0.5, h * 0.5 - 0.3, sg * (hz + 0.6), Vector3(hx, h + 0.6, 1.2), 0.0, mat, col)
		_blok(hx * 0.5, h + 0.15, sg * (hz + 0.6), Vector3(hx, 0.3, 1.6), 0.0, mat, ust, false)


func _dogma_sira(x: float, zler: Array, x2: float) -> void:
	var l: Array = []
	for z in zler:
		l.append([-x, z])
	for z in zler:
		l.append([-x2, z])
	yer.dogma = [_iki(l), []]
	yer.dogma[1] = _aynala(yer.dogma[0])


## Duvar parçası: z boyunca uzun (yan = true ise x boyunca). Üstünde açık renk şerit.
func _perde(x: float, z: float, boy: float, h: float, col: Color, ust: Color, yan: bool = false, kalin: float = 0.9, mat: String = "tas") -> void:
	var s := Vector3(boy, h + 0.4, kalin) if yan else Vector3(kalin, h + 0.4, boy)
	_blok(x, h * 0.5 - 0.2, z, s, 0.0, mat, col)
	_blok(x, h + 0.07, z, Vector3(s.x + 0.24, 0.14, s.z + 0.24), 0.0, mat, ust, false)


## Büyük tahta kasa: çerçeveli.
func _kasa(x: float, z: float, s: float, h: float, col: Color = Color("d7a565")) -> void:
	_blok(x, h * 0.5 - 0.1, z, Vector3(s, h + 0.2, s), 0.0, "tahta", col)
	var k := col.darkened(0.28)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_blok(x + sx * (s * 0.5 - 0.1), h * 0.5, z + sz * (s * 0.5 - 0.1), Vector3(0.28, h + 0.06, 0.28), 0.0, "tahta", k, false)
	for y in [0.16, h - 0.1]:
		for sg in [-1.0, 1.0]:
			_blok(x + sg * (s * 0.5 - 0.02), y, z, Vector3(0.12, 0.24, s - 0.3), 0.0, "tahta", k, false)
			_blok(x, y, z + sg * (s * 0.5 - 0.02), Vector3(s - 0.3, 0.24, 0.12), 0.0, "tahta", k, false)


## Yük konteyneri. yan: x boyunca. kat: üst üste kaç tane.
func _konteyner(x: float, z: float, yan: bool, col: Color, kat: int = 1) -> void:
	for i in kat:
		var c := col if i == 0 else col.lerp(Color("f3ead2"), 0.45)
		var s := Vector3(6.4, 2.6, 2.6) if yan else Vector3(2.6, 2.6, 6.4)
		_blok(x, 1.3 + i * 2.65 - (0.1 if i == 0 else 0.0), z, s, 0.0, "siva", c)
		for j in 7:
			var o := (j - 3) * 0.92
			for sg in [-1.0, 1.0]:
				_blok(x + (o if yan else 1.32 * sg), 1.3 + i * 2.65, z + (1.32 * sg if yan else o), Vector3(0.34, 2.3, 0.1) if yan else Vector3(0.1, 2.3, 0.34), 0.0, "siva", c.darkened(0.16), false)


## Taş set. rampa: [yön, kayma, yarım genişlik, uzunluk]; yön -1/1: x'e doğru dışa/içe, 2/-2: z'ye doğru.
func _set_kur(x: float, z: float, a: Vector2, y: float, rampa: Array, col: Color, rk: Color, mat: String = "tas") -> void:
	for sg in ([1.0, -1.0] if absf(x) > 0.1 else [1.0]):
		var l: Array = []
		for r in rampa:
			l.append([r[0] if absi(r[0]) == 2 else int(r[0] * sg), r[1] if absi(r[0]) != 2 else r[1] * sg, r[2], r[3]])
		_plat.append([Vector2(x * sg, z), a, y, l])
	# dört yüz: rampa ağızları açık
	for yon in [1, -1, 2, -2]:
		var ux: bool = absi(yon) == 1
		var ucu: float = (a.y if ux else a.x) + (1.05 if ux else -0.05)
		var kes: Array = [[-ucu, -ucu]]
		var rl: Array = rampa.filter(func(r): return r[0] == yon)
		rl.sort_custom(func(p, q): return p[1] < q[1])
		for r in rl:
			kes.append([r[1] - r[2], r[1] + r[2]])
		kes.append([ucu, ucu])
		for i in kes.size() - 1:
			var b0: float = kes[i][1]
			var b1: float = kes[i + 1][0]
			if b1 - b0 < 0.2:
				continue
			var o := (b0 + b1) * 0.5
			var sgn := signf(yon)
			if ux:
				_blok(x + sgn * (a.x + 0.5), 0.0, z + o, Vector3(1.12, y + 0.14, b1 - b0), 0.0, mat, col)
			else:
				_blok(x + o, 0.0, z + sgn * (a.y + 0.5), Vector3(b1 - b0, y + 0.14, 1.12), 0.0, mat, col)
		for r in rl:
			var e := atan2(y, r[3])
			var h := Vector2(r[3], y).length()
			var sgn := signf(yon)
			if ux:
				_blok(x + sgn * (a.x + r[3] * 0.5), 0.0, z + r[1], Vector3(h, 0.14, r[2] * 2.0), 0.0, mat, rk, false, -e * sgn)
			else:
				_blok(x + r[1], 0.0, z + sgn * (a.y + r[3] * 0.5), Vector3(h, 0.14, r[2] * 2.0), PI * 0.5 * sgn, mat, rk, false, e)
	_blok(x, -0.05, z, Vector3(a.x * 2.0, 0.16, a.y * 2.0), 0.0, mat, rk, false)


func _plat_h(x: float, z: float) -> float:
	var h := 0.0
	for k in _plat:
		var o: Vector2 = Vector2(x, z) - k[0]
		var a: Vector2 = k[1]
		var v := clampf(minf(a.x + 1.0 - absf(o.x), a.y + 1.0 - absf(o.y)), 0.0, 1.0)
		for r in k[3]:
			var ux: bool = absi(r[0]) == 1
			var ileri: float = (o.x if ux else o.y) * signf(r[0]) - (a.x if ux else a.y)
			var yana: float = absf((o.y if ux else o.x) - r[1])
			if yana <= r[2] and ileri >= 0.0:
				v = maxf(v, clampf(1.0 - ileri / r[3], 0.0, 1.0))
		h = maxf(h, k[2] * v)
	return h


func _heights() -> void:
	super()
	for z in range(-40, 41):
		for x in range(-60, 61):
			H[(z + HALF) * N + x + HALF] += _plat_h(x, z)


## Zemini tek renk plakayla kaplar (kar, taş).
func _kapla(hx: float, hz: float, col: Color, mat: String = "siva") -> void:
	for i in 5:
		_boya.append([Vector2((i - 2) * hx * 0.5, 0), hz + 14.0, 1.0])
	_blok(0, -0.06, 0, Vector3(hx * 2.0, 0.18, hz * 2.0), 0.0, mat, col, false)


func _lamba(x: float, z: float, h: float = 3.6) -> void:
	_blok(x, h * 0.5, z, Vector3(0.18, h, 0.18), 0.0, "tahta", Color("4a4f5a"), false)
	_blok(x, h + 0.2, z, Vector3(0.5, 0.5, 0.5), 0.0, "siva", LAMBA, false)


# ------------------------------------------------------------- CS tarzı 1 ---

## SANDIK TARLASI (awp_map tarzı): çimen, tuğla duvarlar, büyük kasalar. İki sıra perde, ortada alçak duvar.
func _h_sandik() -> void:
	_alan(48, 22, 5.0, TUGLA, Color("f0dcc0"))
	_dogma_sira(44.5, [-17.5, -14.5, 0.0, 14.5, 17.5], 39.0)
	var U := Color("f0dcc0")
	# ön perde: üç parça, iki geniş ağız
	_perde(35, 0, 12, 3.2, TUGLA, U)
	for sg in [-1.0, 1.0]:
		_perde(35, 16.8 * sg, 9.6, 3.2, TUGLA, U)
		# ağızları karşıdan kapatan kasalar
		_kasa(30, 9.0 * sg, 3.2, 3.0)
		_kasa(27.6, 9.6 * sg, 1.3, 1.25)
		_kasa(26, 17.6 * sg, 2.4, 2.4)
		_kasa(23.6, 18.2 * sg, 1.3, 1.25)
		_perde(17, 14.5 * sg, 6, 3.0, TUGLA, U)
		_kasa(12, 7.0 * sg, 1.4, 1.25)
		_kasa(8.4, 19.6 * sg, 3.0, 3.0)
		_perde(0, 11 * sg, 7.0, 3.0, TUGLA, U)
		_ground(27, 9 * sg, 6.0, 0.8)
	_perde(24, 0, 6, 1.2, TUGLA, U)
	_kasa(16.5, 0, 3.0, 3.0)
	_kasa(14.2, 1.0, 1.4, 1.25)
	_perde(0, 0, 6, 1.2, TUGLA, U)
	_ground(0, 0, 7.0, 0.8)
	_ground(42, 0, 8.0, 0.8)
	if tek:
		for sg in [-1.0, 1.0]:
			_perde(41.5, 5.0 * sg, 6.0, 3.0, TUGLA, U, true)
			_kasa(42, 13.0 * sg, 3.0, 3.0)
			_perde(6.5, 5.0 * sg, 5.0, 3.0, TUGLA, U, true)
	_serp = []
	_orman = 0.0


# ------------------------------------------------------------- CS tarzı 2 ---

## KUM TAPINAĞI (awp_india tarzı): iki yanda sütunlu yüksek tapınak, ortada havuzlu avlu, yanlarda kemerli yollar.
func _h_kumtapinak() -> void:
	_alan(48, 25, 5.4, KUM2, KUM)
	for i in 5:
		_ground(i * 12.0, 0, 27.0, 1.0)
	_dogma_sira(45, [-20.0, -10.0, 0.0, 10.0, 20.0], 42.5)
	# tapınak seti
	_set_kur(34, 0, Vector2(6, 13), 2.0, [[-1, -8.0, 2.0, 5.0], [-1, 8.0, 2.0, 5.0], [1, 0.0, 2.0, 4.0]], KUM2, KUM)
	for sg in [-1.0, 1.0]:
		for z in [3.0, 12.4]:
			_sutun(28.8, z * sg, 4.4, 1.2, KUM, Color("d8573f"))
		_blok(28.8, 5.0, 7.7 * sg, Vector3(1.6, 0.6, 11.4), 0.0, "tas", KUM2, false)
		_perde(38.6, 7.5 * sg, 9.0, 3.4, KUM, Color("d8573f"))
		# kubbeli köşe kuleleri
		_blok(44, 5.0, 24 * sg, Vector3(5, 11, 3), 0.0, "tas", KUM)
		_blok(44, 11.0, 24 * sg, Vector3(3.6, 1.4, 3.6), 0.0, "siva", Color("2f9f95"), false)
		_blok(44, 12.1, 24 * sg, Vector3(2.0, 1.0, 2.0), 0.0, "siva", Color("2f9f95"), false)
		_blok(44, 13.0, 24 * sg, Vector3(0.6, 1.4, 0.6), 0.0, "siva", ALTIN, false)
		# yan yol: kemerli duvar
		_perde(21, 17 * sg, 8.0, 3.4, KUM2, KUM, true)
		_perde(8.5, 17 * sg, 8.0, 3.4, KUM2, KUM, true)
		_blok(14.8, 3.7, 17 * sg, Vector3(5.4, 0.8, 1.0), 0.0, "tas", KUM, false)
		_perde(26, 21.4 * sg, 4.0, 1.2, KUM2, KUM)
		_perde(0, 21.6 * sg, 6.6, 3.0, KUM2, KUM)
		# avlu siperleri
		_perde(17, 6.5 * sg, 5.0, 1.2, KUM2, KUM)
		_perde(10.5, 11 * sg, 4.6, 2.8, KUM2, KUM)
	_perde(29, 0, 2.8, 1.15, KUM, KUM2)
	# havuz ve dikilitaş
	_blok(0, 0.2, 0, Vector3(9.0, 0.9, 11.0), 0.0, "tas", KUM)
	_blok(0, 0.63, 0, Vector3(8.0, 0.1, 10.0), 0.0, "siva", Color("49bfe0"), false)
	_blok(0, 2.4, 0, Vector3(2.6, 4.8, 4.4), 0.0, "tas", KUM2)
	_blok(0, 5.4, 0, Vector3(1.4, 1.6, 2.2), 0.0, "siva", Color("2f9f95"), false)
	_blok(0, 6.6, 0, Vector3(0.6, 1.2, 0.8), 0.0, "siva", ALTIN, false)
	if tek:
		_perde(23.5, 0, 5.0, 3.0, KUM2, KUM)
		for sg in [-1.0, 1.0]:
			_perde(43.6, 5.0 * sg, 5.0, 3.0, KUM2, KUM, true)
			_perde(44.8, 15.5 * sg, 6.0, 3.0, KUM2, KUM, true)
			_perde(45, 10.0 * sg, 5.0, 3.0, KUM2, KUM, true)
			_perde(4.4, 12.6 * sg, 5.0, 3.0, KUM2, KUM, true)
	_orman = 0.0


# ------------------------------------------------------------- CS tarzı 3 ---

## KAR KALESİ (fy_snow / awp_snow tarzı): karşılıklı iki kar kalesi, arada buz blokları olan açık alan.
func _h_karkale() -> void:
	_alan(50, 24, 4.6, Color("a9c0d4"), KAR, "siva")
	_kapla(50, 24, KAR)
	_dogma_sira(47, [-18.0, -9.0, 0.0, 9.0, 18.0], 44.5)
	var K := Color("b7cbdd")
	# sur: arkadan rampayla çıkılır, mazgallı
	_set_kur(35, 0, Vector2(3, 13), 2.4, [[1, -8.0, 2.0, 5.0], [1, 8.0, 2.0, 5.0]], K, KAR, "siva")
	for i in 5:
		_perde(32.2, (i - 2) * 6.2, 2.4, 2.1, K, BUZ, false, 0.8, "siva")
	for i in 4:
		_perde(32.2, (i - 1.5) * 6.2, 3.8, 0.95, K, BUZ, false, 0.8, "siva")
	for sg in [-1.0, 1.0]:
		_kule(35, 15.6 * sg, 5.0, 3.2)
		_bezler(33, 15.6 * sg, 8.0)
		_buz(24, 9.0 * sg, 5.0, 2.6)
		_buz(25, 20.0 * sg, 4.0, 1.2)
		_buz(15, 17.0 * sg, 6.0, 2.8)
		_buz(14, 4.6 * sg, 3.4, 1.2)
		_buz(6.5, 10.5 * sg, 4.0, 1.2)
		_buz(0, 19.0 * sg, 8.0, 2.8)
		# yaprak mermi kesmez, kamerayı kapatır: içeride ağaç yok, buz sütunu var
		for q in [[20.0, 13.5], [8.0, 20.5], [28.0, 14.5]]:
			_blok(q[0], 1.4, q[1] * sg, Vector3(1.7, 3.2, 1.7), 0.0, "siva", BUZ)
			_blok(q[0], 3.05, q[1] * sg, Vector3(2.0, 0.3, 2.0), 0.0, "siva", KAR, false)
		for i in 5:
			_tree_at(6.0 + i * 10.0, (28.5 + (i % 2) * 2.5) * sg, "cam%d" % (i % 2))
	_buz(20, 0, 3.4, 2.6)
	_blok(0, 1.3, 0, Vector3(4.6, 3.0, 7.0), 0.0, "siva", BUZ)
	_blok(0, 3.4, 0, Vector3(3.0, 1.4, 4.4), 0.0, "siva", KAR, false)
	# kardan adam
	for p in [[0.7, 1.5], [1.9, 1.1], [2.75, 0.75]]:
		_blok(29, p[0], -20.5, Vector3(p[1], p[1], p[1]), 0.3, "siva", Color("ffffff"), p[0] < 1.0)
	_blok(29, 3.2, -20.5, Vector3(0.9, 0.12, 0.9), 0.3, "siva", Color("3a3f4c"), false)
	_blok(29, 3.5, -20.5, Vector3(0.6, 0.6, 0.6), 0.3, "siva", Color("3a3f4c"), false)
	if tek:
		for sg in [-1.0, 1.0]:
			_perde(45, 4.5 * sg, 7.0, 3.0, K, BUZ, true, 0.9, "siva")
			_perde(45, 14.0 * sg, 7.0, 3.0, K, BUZ, true, 0.9, "siva")
			_perde(7.5, 5.0 * sg, 5.0, 2.8, K, BUZ, true, 0.9, "siva")
			_perde(26, 5.2 * sg, 4.0, 2.8, K, BUZ, true, 0.9, "siva")
	_orman = 0.0


func _buz(x: float, z: float, boy: float, h: float) -> void:
	_blok(x, h * 0.5 - 0.1, z, Vector3(1.3, h + 0.2, boy), 0.0, "siva", BUZ)
	_blok(x, h + 0.12, z, Vector3(1.6, 0.26, boy + 0.3), 0.0, "siva", KAR, false)


# ---------------------------------------------------------------- benim 1 ---

## TREN GARI: ortadan kuzey-güney tren geçer, geçerken görüşü keser. İki yanda peronlar ve gar binası.
func _h_gar() -> void:
	var D := Color("efe2c6")
	var Y := Color("3f8a6b")
	_alan(50, 25, 5.0, Color("b9654c"), D)
	for i in 5:
		_ground(i * 12.0, 0, 27.0, 1.0)
	_dogma_sira(46.5, [-20.0, -10.0, 0.0, 10.0, 20.0], 43.5)
	# gar binası cephesi: üç kapı, pencereler
	for p in [[0.0, 5.0], [11.0, 6.0], [-11.0, 6.0], [21.5, 6.0], [-21.5, 6.0]]:
		_perde(37, p[0], p[1], 4.4, D, Y, false, 0.9, "siva")
	for z in [-16.2, 16.2]:
		_perde(37, z, 4.6, 1.2, D, Y, false, 0.9, "siva")
	_blok(37, 4.75, 0, Vector3(1.8, 0.5, 50), 0.0, "siva", Y, false)
	_blok(37, 6.2, 0, Vector3(1.2, 2.6, 6.0), 0.0, "siva", D, false)
	_blok(36.3, 6.4, 0, Vector3(0.2, 1.7, 1.7), 0.0, "siva", Color("ffffff"), false)
	_blok(36.15, 6.7, 0, Vector3(0.1, 0.8, 0.14), 0.0, "siva", Color("2c3038"), false)
	_blok(36.15, 6.4, 0.25, Vector3(0.1, 0.14, 0.6), 0.0, "siva", Color("2c3038"), false)
	# peron
	_set_kur(25, 0, Vector2(4, 20), 0.9, [[1, -13.0, 3.0, 3.0], [1, 0.0, 3.0, 3.0], [1, 13.0, 3.0, 3.0], [-1, -8.0, 2.0, 2.0], [-1, 8.0, 2.0, 2.0]], Color("bdb7ae"), Color("d9d3c8"))
	for z in [-18.0, -6.0, 6.0, 18.0]:
		_blok(26, 2.0, z, Vector3(0.7, 4.4, 0.7), 0.0, "siva", Y)
	_blok(26, 4.4, 0, Vector3(5.0, 0.3, 41), 0.0, "siva", Y.lightened(0.1), false)
	for z in [-12.0, 12.0]:
		_blok(24.5, 0.55, z, Vector3(1.0, 1.1, 4.0), 0.0, "tahta", AHSAP)
		_kasa(27.4, z * 1.5, 1.4, 1.25)
	_blok(24, 1.3, 0, Vector3(2.6, 2.8, 5.0), 0.0, "siva", Color("d8573f"))
	_blok(24, 2.8, 0, Vector3(3.2, 0.24, 5.6), 0.0, "siva", D, false)
	# park etmiş vagonlar (ikinci hat) ve alçak yük vagonu
	_ray(12.5)
	_vagon(12.5, -15.5, 12.0, Color("e0a83c"))
	_vagon(12.5, 14.5, 9.0, Color("4a7fd0"))
	_blok(12.5, 0.6, 1.5, Vector3(2.8, 0.8, 9.0), 0.0, "tahta", Color("8a6242"))
	_kasa(12.5, 4.0, 1.6, 2.4)
	# orta hat: hareketli tren buradan geçer
	_ray(0)
	yer.tren = {x = 0.0, boy = 11.0, ara = 4.0}
	_vagon(0, -15.0, 11.0, Color("d8573f"))
	_vagon(0, 0, 11.0, Color("d8573f"))
	_vagon(0, 15.0, 11.0, Color("d8573f"))
	for sg in [-1.0, 1.0]:
		_kasa(6.0, 7.5 * sg, 1.5, 1.25)
		_kasa(6.2, 21.5 * sg, 2.6, 2.6)
		_lamba(19, 21 * sg)
	if tek:
		for sg in [-1.0, 1.0]:
			_perde(43.5, 5.5 * sg, 6.0, 3.0, D, Y, true, 0.9, "siva")
			_perde(43.5, 15.5 * sg, 6.0, 3.0, D, Y, true, 0.9, "siva")
			_kasa(32.5, 7.0 * sg, 2.6, 2.6)
	_orman = 0.0


func _ray(x: float) -> void:
	for i in 17:
		_blok(x, 0.0, (i - 8) * 3.0, Vector3(2.6, 0.12, 0.5), 0.0, "tahta", Color("7a5636"), false)
	for o in [-0.8, 0.8]:
		_blok(x + o, 0.1, 0, Vector3(0.14, 0.14, 50), 0.0, "siva", Color("8f98a3"), false)


func _vagon(x: float, z: float, boy: float, col: Color) -> void:
	_blok(x, 1.75, z, Vector3(2.8, 3.1, boy), 0.0, "siva", col)
	_blok(x, 3.45, z, Vector3(2.5, 0.35, boy - 0.3), 0.0, "siva", col.darkened(0.25), false)
	_blok(x, 0.5, z, Vector3(2.5, 0.6, boy - 0.4), 0.0, "siva", Color("3a3f4c"), false)
	for sg in [-1.0, 1.0]:
		_blok(x + 1.42 * sg, 2.35, z, Vector3(0.06, 0.9, boy - 1.6), 0.0, "siva", Color("bfe6f5"), false)
		_blok(x + 1.42 * sg, 1.2, z, Vector3(0.06, 0.2, boy - 0.2), 0.0, "siva", Color("f3ead2"), false)


# ---------------------------------------------------------------- benim 2 ---

## LİMAN: ortada kanal ve demirli gemi. Renkli konteynerler, vinçler. Geçiş gemiden ya da sığ sudan.
func _h_liman() -> void:
	_taban = 6.4
	_nehir = 12.0
	var B := Color("c9c4b8")
	_alan(52, 25, 5.0, Color("8fb3c4"), Color("f3ead2"), "siva")
	for i in 3:
		_ground(20 + i * 14.0, 0, 27.0, 1.0)
	_dogma_sira(48.5, [-20.0, -10.0, 0.0, 10.0, 20.0], 46.0)
	var R := [Color("d8573f"), Color("3f8fc4"), Color("e8b13c"), Color("4fa065"), Color("e07b3a")]
	_konteyner(40, -16, false, R[0], 2)
	_konteyner(40, -6, false, R[1], 1)
	_konteyner(40, 4, false, R[2], 2)
	_konteyner(40, 14, false, R[3], 1)
	_konteyner(40, 22.6, false, R[4], 1)
	_konteyner(31, -20, true, R[3], 1)
	_konteyner(30, -11, true, R[2], 1)
	_konteyner(31, -1, false, R[4], 1)
	_konteyner(30, 9, true, R[0], 1)
	_konteyner(30, 19, true, R[1], 2)
	_konteyner(20.5, -16, false, R[1], 1)
	_konteyner(20.5, 3, false, R[3], 1)
	_konteyner(20.5, 16, false, R[2], 1)
	_kasa(20, -6.5, 1.5, 1.25)
	_kasa(24.5, 13, 1.4, 1.25)
	_kasa(25, -7, 1.4, 1.25)
	_kasa(35.5, -10.5, 1.4, 1.25)
	_kasa(35.5, 0.5, 1.4, 1.25)
	# rıhtım babaları
	for z in [-22.0, -12.0, -3.0, 8.0, 22.0]:
		_blok(14.6, 0.35, z, Vector3(0.7, 0.9, 0.7), 0.0, "siva", Color("3a3f4c"))
	# vinç
	for z in [-13.0, -9.0]:
		_blok(16.5, 4.0, z, Vector3(0.6, 8.4, 0.6), 0.0, "siva", Color("e8b13c"))
	_blok(12, 8.3, -11, Vector3(13, 0.7, 1.2), 0.0, "siva", Color("e8b13c"), false)
	_blok(16.5, 7.2, -11, Vector3(2.4, 2.0, 2.6), 0.0, "siva", Color("f3ead2"), false)
	yer.gemi = true
	if tek:
		_konteyner(46.5, -5, true, R[2], 1)
		_konteyner(46.5, 5, true, R[0], 1)
		_konteyner(46.5, -15, true, R[4], 1)
		_konteyner(46.5, 15, true, R[1], 1)
		_konteyner(25.5, -3, true, R[1], 1)
	_orman = 0.0


# --------------------------------------------------------------- Gemini 1 ---

## TUZLU İSKELE (Gemini'nin tasarımı): beyaz kireç duvarlar, turkuaz kanal, ortada yüksek ince köprü.
func _h_iskele() -> void:
	var B := Color("ece6d8")
	var M := Color("3f9fc0")
	_taban = 7.6
	_nehir = 9.0
	_gecit = [[-22.0, 7.0], [22.0, 7.0]]
	_alan(48, 28, 4.6, B, M, "siva")
	for i in 5:
		_ground(i * 12.0, 0, 30.0, 0.9)
	_dogma_sira(45.5, [-12.6, -2.6, 0.0, 2.6, 12.6], 42.0)
	# doğma platformu; önünde siper duvarları (köprüden doğrudan görünmesin)
	_set_kur(43, 0, Vector2(4, 13), 1.2, [[-1, -8.0, 2.0, 3.0], [-1, 8.0, 2.0, 3.0], [2, 0.0, 2.0, 3.0], [-2, 0.0, 2.0, 3.0]], B, Color("d8c9a8"), "siva")
	_perde(38.6, 0, 9.0, 3.0, B, M, false, 0.9, "siva")
	for sg in [-1.0, 1.0]:
		_perde(38.6, 12.0 * sg, 3.6, 3.0, B, M, false, 0.9, "siva")
		_kasa(32.5, 8.0 * sg, 2.8, 2.8, Color("f0a04a"))
		_kasa(30, 8.6 * sg, 1.4, 1.25, Color("f0a04a"))
	# orta köprü
	_kopru(0.0, 3.6, 2.2, 9.0, 7.0, B)
	_perde(20, 0, 5.0, 2.6, B, M, false, 0.9, "siva")
	_kasa(26, 0, 1.5, 1.25, Color("f0a04a"))
	# kuzey: çatısına çıkılan ev ve kule
	_set_kur(20, 18, Vector2(5, 3), 2.6, [[1, 0.0, 2.0, 5.0]], B, M, "siva")
	for z in [14.4]:
		for x in [17.0, 23.0]:
			_blok(x, 1.4, z, Vector3(1.0, 1.0, 0.16), 0.0, "siva", M, false)
	_kule_alcak(36, 21, 4.0, 2.8, B, M)
	_perde(28.5, 23.5, 5.0, 1.2, B, M, false, 0.9, "siva")
	_perde(7, 21, 6.0, 2.6, B, M, false, 0.9, "siva")
	# güney: kayalı yol
	for p in [["kaya2", 30, -19, 0.4], ["kaya1", 24, -24, 1.2], ["kaya1", 17, -18, 2.0], ["kaya2", 10, -24, 0.8], ["kaya1", 36, -24, 0.2]]:
		_prop(p[0], p[1], p[2], p[3])
	_perde(20.5, -22, 4.0, 2.4, B, M, true, 0.9, "siva")
	_perde(0, -22, 7.0, 2.8, B, M, false, 0.9, "siva")
	_perde(13, -11, 5.0, 2.6, B, M, false, 0.9, "siva")
	_perde(13, 11, 5.0, 2.6, B, M, false, 0.9, "siva")
	for p in [[22, -10], [33, -13], [27, 13], [41, 24], [41, -24]]:
		_tree_at(p[0], p[1], "agac0")
	if tek:
		for sg in [-1.0, 1.0]:
			_perde(44.6, 4.6 * sg, 5.0, 2.8, B, M, true, 0.9, "siva")
			_perde(26, 5.4 * sg, 6.0, 2.8, B, M, true, 0.9, "siva")
			_perde(42, 20.0 * sg, 5.0, 2.8, B, M, true, 0.9, "siva")
		_perde(0, 22, 7.0, 2.8, B, M, false, 0.9, "siva")
	_orman = 0.0


# --------------------------------------------------------------- Gemini 2 ---

## GÜNEŞLİ TERASLAR (Gemini'nin tasarımı): ortada havuz ve iki köprü, en iyi açı siperi az orta platformda.
func _h_teras() -> void:
	var T := Color("dd9468")
	var S := Color("f4d79a")
	_taban = 7.6
	_nehir = 10.0
	_gecit = [[-26.0, 9.5], [26.0, 9.5]]
	_alan(52, 31, 4.8, T, S, "siva")
	_ground(47, 0, 10.0, 0.8)
	_ground(19, 0, 12.0, 0.9)
	_ground(28, 20, 10.0, 0.8)
	_ground(24, -21, 9.0, 0.8)
	_dogma_sira(48.5, [-14.0, -11.0, 0.0, 11.0, 14.0], 45.0)
	# doğma duvarları ve ortadaki ağzı kapatan kasa
	if not tek:
		for sg in [-1.0, 1.0]:
			_perde(39, 11.0 * sg, 13.0, 3.0, T, S, false, 0.9, "siva")
	_kasa(35, 0, 3.0, 3.0, Color("e8b13c"))
	_kasa(37.2, 0.6, 1.3, 1.25, Color("e8b13c"))
	# orta platform: iyi açı, az siper; rampa arkada, her yandan zıplanır
	_set_kur(19, 0, Vector2(4, 6), 1.4, [[1, 0.0, 2.0, 3.5]], T, S, "siva")
	_kasa(16.6, -3.4, 1.3, 1.2, Color("e8b13c"))
	_kasa(16.6, 3.4, 1.3, 1.2, Color("e8b13c"))
	for z in [-10.5, 10.5]:
		_kopru(z, 2.6, 0.7, 9.0, 2.5, Color("e8b13c"))
		_perde(26.5, z, 5.0, 2.6, T, S, false, 0.9, "siva")
	# havuzun ortasında fıskiye: karşı platformu yarım kapatır
	_blok(0, 3.2, 0, Vector3(3.0, 8.0, 4.6), 0.0, "siva", S)
	_blok(0, 7.5, 0, Vector3(3.8, 0.4, 5.4), 0.0, "siva", T, false)
	# kuzey: çatısına çıkılan ev
	_set_kur(28, 22, Vector2(4, 4), 2.5, [[1, 0.0, 2.0, 5.0]], S, T, "siva")
	_perde(16, 21, 5.0, 2.6, T, S, false, 0.9, "siva")
	_perde(0, 26, 9.0, 2.8, T, S, false, 0.9, "siva")
	_kasa(9, 20, 1.4, 1.25, Color("e8b13c"))
	# güney: kule ve kayalı bahçe
	if tek:
		# çatıdan bütün alan görünmesin
		_perde(28, 16.4, 9.0, 4.6, T, S, true, 0.9, "siva")
	_kule_alcak(34, -24, 4.0, 2.6, S, T)
	for p in [["kaya2", 15, -20, 0.5], ["kaya2", 25, -26, 1.7], ["kaya1", 21, -17, 0.9], ["kaya1", 8, -27, 2.0], ["kaya1", 29, -17, 0.3]]:
		_prop(p[0], p[1], p[2], p[3])
	_perde(0, -26, 8.0, 2.8, T, S, false, 0.9, "siva")
	for p in [[18, -25], [24, -20], [30, -22], [44, 24], [44, -24], [36, 14], [36, -14], [12, 27]]:
		_tree_at(p[0], p[1], "agac%d" % (absi(int(p[0])) / 2 % 3))
	if tek:
		for sg in [-1.0, 1.0]:
			_prop("kaya2", 39, 8.0 * sg, 0.8)
			_prop("kaya2", 42, 18.0 * sg, 2.1)
			_perde(45, 5.0 * sg, 6.0, 2.8, T, S, true, 0.9, "siva")
			_perde(46, 23.0 * sg, 6.0, 2.8, T, S, true, 0.9, "siva")
	_orman = 0.0


## Kanalın üstünden ince köprü: düz kısmı 2*uc, iki ucunda rampa. y: kıyıdan yükseklik.
func _kopru(z: float, w: float, y: float, uc: float, rampa: float, col: Color) -> void:
	_kopruler.append([z, w, y, uc, rampa, col])


## Üstüne basamakla çıkılan küçük kule.
func _kule_alcak(x: float, z: float, s: float, h: float, col: Color, ust: Color) -> void:
	_blok(x, h * 0.5 - 0.1, z, Vector3(s, h + 0.2, s), 0.0, "siva", col)
	_blok(x, h + 0.04, z, Vector3(s + 0.3, 0.12, s + 0.3), 0.0, "siva", ust, false)
	_kasa(x + s * 0.5 + 0.8, z, 1.5, 1.35, Color("e8b13c"))


## Gemi: güvertesi rıhtımla aynı yükseklikte; iki iskeleyle iki yakaya bağlı.
func _gemi(mb: MB, body: StaticBody3D) -> void:
	var y := height(16, 0)
	var ko := func(p: Vector3, s: Vector3, c: Color, kati: bool = true, m: String = "siva") -> void:
		var t := Transform3D(Basis.IDENTITY, Vector3(p.x, y + p.y, p.z))
		mb.box(t, Vector3.ZERO, s, m, c)
		if kati:
			_shape(body, t, s)
	ko.call(Vector3(0, -2.2, 0), Vector3(9.0, 3.6, 34), Color("2f4f7a"))
	ko.call(Vector3(0, -0.2, 0), Vector3(9.4, 0.4, 34.4), Color("c99b66"), true, "tahta")
	for sg in [-1.0, 1.0]:
		# küpeşte: iskele ağzı açık
		for q in [[-13.2, 8.0], [0.0, 12.0], [13.2, 8.0]]:
			ko.call(Vector3(4.5 * sg, 0.5, q[0]), Vector3(0.3, 1.05, q[1]), Color("f3ead2"))
		for z in [-7.6, 7.6]:
			ko.call(Vector3(9.4 * sg, -0.12, z), Vector3(10.4, 0.24, 2.6), Color("c99b66"), true, "tahta")
	ko.call(Vector3(0, 1.5, 0), Vector3(5.2, 3.0, 6.4), Color("f7f3ea"))
	ko.call(Vector3(0, 3.6, 0), Vector3(4.0, 1.6, 4.6), Color("f7f3ea"))
	ko.call(Vector3(0, 3.7, 0), Vector3(4.1, 0.7, 3.8), Color("6fc3e0"), false)
	ko.call(Vector3(0, 5.4, 0.8), Vector3(1.2, 2.4, 1.2), Color("d8573f"), false)
	for z in [-12.5, 12.5]:
		ko.call(Vector3(0, 1.3, z), Vector3(5.4, 2.6, 2.4), Color("e8b13c") if z < 0 else Color("4fa065"))


func _center() -> void:
	super()
	if yer.has("gemi") or not _kopruler.is_empty():
		var mb := MB.new()
		var body := _body()
		if yer.has("gemi"):
			_gemi(mb, body)
		for k in _kopruler:
			var y := height(limit * 0.4, k[0])
			var ko := func(x: float, yy: float, s: Vector3, eg: float) -> void:
				var t := Transform3D(Basis(Vector3.BACK, eg), Vector3(x, y + yy, k[0]))
				mb.box(t, Vector3.ZERO, s, "tahta" if k[2] < 2.0 else "siva", k[5])
				_shape(body, t, s)
			ko.call(0.0, k[2] - 0.15, Vector3(k[3] * 2.0, 0.3, k[1]), 0.0)
			for sg in [-1.0, 1.0]:
				var e := atan2(k[2], k[4])
				ko.call(sg * (k[3] + k[4] * 0.5), k[2] * 0.5 - 0.15, Vector3(Vector2(k[4], k[2]).length() + 0.1, 0.3, k[1]), -e * sg)
		add_child(mb.build())
		add_child(body)
