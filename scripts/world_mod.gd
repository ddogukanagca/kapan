extends "res://scripts/world.gd"
## Modların elle tasarlanmış haritaları (BENIOKU.md). Klasik haritanın parçalarını kullanır:
## evler, arazi, eşya, ağaç. Harita her maçta aynıdır, oyuncular öğrenebilsin.
## Takım haritaları x ekseninde aynalıdır (sol = Mavi, sağ = Kırmızı): iki taraf birebir eşittir.

const MAVI := Color("4a7fd0")
const KIRMIZI := Color("d0503f")
const TAS := Color("d9d0bf")
const TAS2 := Color("b9b0a2")
const ALTIN := Color("f2b632")
const AHSAP := Color("c99b66")

var harita := "salgin"
var yer := {}                    # moda özel noktalar (üs, bayrak, doğma...)

var _ayna := false               # açıkken konan her şeyin aynadaki eşi de konur
var _tepe: Array = []            # [merkez, yarıçap, yükseklik, düz tepe yarıçapı]
var _yol: Array = []             # [a, b, genişlik]
var _boya: Array = []            # [merkez, yarıçap, güç]
var _duz: Array = []             # [merkez, yarım boy, geçiş]
var _kat: Array = []             # [merkez, yarım boy, yükseklik, rampa yarım genişliği, rampa boyu] taş basamaklar
var _asma: Array = []            # asma köprülerin z'si
var _gecit: Array = []           # nehri kesen kara geçitleri [z, yarım genişlik]
var _nehir := 0.0                # x = 0 boyunca akan nehrin yarım genişliği (0: yok)
var _esya: Array = []            # [ad, x, z, açı, üst üste]
var _yapi: Array = []            # [x, y, z, boy, açı, malzeme, renk, katı, eğim]
var _agac: Array = []            # [x, z, model]
var _serp: Array = []            # [adet, iç r, dış r]
var _orman := 0.0                # alan içindeki ağaç sıklığı
var _taban := 9.0
var _dalga := 2.4                # zemin dalgasının boyu


func _layout() -> void:
	rng.seed = hash(harita)
	noise.seed = 4242
	fog_c = Vector2(600, 600)
	fog_r = 1.0
	plaza = Vector2(600, 600)
	call("_h_" + harita)
	for h in houses:
		var s: Vector2 = {kulube = Vector2(6, 6), ev = Vector2(10, 7), teras = Vector2(9, 8), konak = Vector2(9, 8), ahir = Vector2(12, 8), yikik = Vector2(8, 7)}[h.kind]
		h.w = s.x
		h.d = s.y
		h.half = (Vector2(s.y, s.x) if h.rot % 2 == 1 else s) * 0.5


# ----------------------------------------------------------- yapı taşları ---

func _ev(kind: String, x: float, z: float, rot: int, tint: String = "f7efe0") -> void:
	houses.append({kind = kind, pos = Vector2(x, z), rot = rot, tint = Color(tint)})
	if _ayna and absf(x) > 0.1:
		houses.append({kind = kind, pos = Vector2(-x, z), rot = [0, 3, 2, 1][rot], tint = Color(tint), ayna = true})


func _hill(x: float, z: float, r: float, h: float, flat: float = 0.0) -> void:
	_tepe.append([Vector2(x, z), r, h, flat])
	if _ayna and absf(x) > 0.1:
		_tepe.append([Vector2(-x, z), r, h, flat])


func _road_to(ax: float, az: float, bx: float, bz: float, w: float = 3.0) -> void:
	_yol.append([Vector2(ax, az), Vector2(bx, bz), w])
	if _ayna and (absf(ax) > 0.1 or absf(bx) > 0.1):
		_yol.append([Vector2(-ax, az), Vector2(-bx, bz), w])


func _ground(x: float, z: float, r: float, k: float = 0.9) -> void:
	_boya.append([Vector2(x, z), r, k])
	if _ayna and absf(x) > 0.1:
		_boya.append([Vector2(-x, z), r, k])


func _pad(x: float, z: float, hx: float, hz: float, m: float = 8.0) -> void:
	_duz.append([Vector2(x, z), Vector2(hx, hz), m])
	if _ayna and absf(x) > 0.1:
		_duz.append([Vector2(-x, z), Vector2(hx, hz), m])


func _prop(n: String, x: float, z: float, yaw: float = 0.0, ust: bool = false) -> void:
	_esya.append([n, x, z, yaw, ust])
	if _ayna and absf(x) > 0.1:
		_esya.append([n, -x, z, -yaw, ust])


func _tree_at(x: float, z: float, m: String = "agac0") -> void:
	_agac.append([x, z, m])
	if _ayna and absf(x) > 0.1:
		_agac.append([-x, z, m])


## y: zeminden yükseklik (kutunun ortası). egim: x ekseninde yatma (rampa).
func _blok(x: float, y: float, z: float, s: Vector3, yaw: float = 0.0, mat: String = "tas", col: Color = TAS, kati: bool = true, egim: float = 0.0) -> void:
	_yapi.append([x, y, z, s, yaw, mat, col, kati, egim])
	if _ayna and absf(x) > 0.1:
		_yapi.append([-x, y, z, s, -yaw, mat, col, kati, -egim])


## Mazgallı sur parçası: a'dan b'ye, her 4 metre kendi zeminine oturur.
func _sur(ax: float, az: float, bx: float, bz: float, h: float = 3.2, kalin: float = 0.9) -> void:
	var a := Vector2(ax, az)
	var b := Vector2(bx, bz)
	var n := maxi(1, roundi(a.distance_to(b) / 4.0))
	var d := (b - a) / n
	var yaw := -d.angle()
	for i in n:
		var c := a + d * (i + 0.5)
		_blok(c.x, h * 0.5 - 0.4, c.y, Vector3(d.length() + 0.02, h + 0.8, kalin), yaw)
		var u := d.normalized()
		for q in [-0.27, 0.23]:
			var m: Vector2 = c + u * d.length() * q
			_blok(m.x, h + 0.35, m.y, Vector3(1.05, 0.7, kalin), yaw, "tas", TAS2)


func _kule(x: float, z: float, h: float = 5.0, s: float = 3.4) -> void:
	_blok(x, h * 0.5 - 0.5, z, Vector3(s, h + 1.0, s), 0.0, "tas", TAS)
	_blok(x, h + 0.15, z, Vector3(s + 0.5, 0.5, s + 0.5), 0.0, "tas", TAS2)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_blok(x + sx * (s * 0.5 - 0.2), h + 0.8, z + sz * (s * 0.5 - 0.2), Vector3(0.9, 0.8, 0.9), 0.0, "tas", TAS2, false)


## Pazar tezgâhı: tezgâh siper olur, çevresinde dönülür.
func _tezgah(x: float, z: float, yaw: float, renk: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	_blok(x, 0.45, z, Vector3(3.0, 1.0, 1.1), yaw, "tahta", AHSAP)
	for sx in [-1.4, 1.4]:
		for sz in [-0.9, 0.9]:
			var o: Vector3 = b * Vector3(sx, 0, sz)
			_blok(x + o.x, 1.2, z + o.z, Vector3(0.14, 2.5, 0.14), yaw, "tahta", Color("a87a50"), false)
	for i in 5:
		var o: Vector3 = b * Vector3(-1.4 + i * 0.7, 0, 0)
		_blok(x + o.x, 2.5, z + o.z, Vector3(0.7, 0.12, 2.5), yaw, "siva", renk if i % 2 == 0 else Color("f6efe0"), false)


## Takım sancağı: direk ve bez. Yalnız görüntü.
func _bez(x: float, z: float, col: Color, h: float = 5.0) -> void:
	var on := _ayna
	_ayna = false
	_blok(x, h * 0.5, z, Vector3(0.16, h, 0.16), 0.0, "tahta", Color("8a6242"), false)
	_blok(x, h - 0.9, z + 0.62, Vector3(0.07, 1.5, 1.1), 0.0, "siva", col, false)
	_ayna = on


func _bezler(x: float, z: float, h: float = 5.0) -> void:
	_bez(-absf(x), z, MAVI, h)
	_bez(absf(x), z, KIRMIZI, h)


## Altın taht: taş kaide, kırmızı minder, tepesinde taç. Önü yaw = 0 iken +z.
func _taht(x: float, z: float, yaw: float, renk: Color, s: float = 1.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	var ko := func(o: Vector3, boy: Vector3, col: Color, kati: bool = false, mat: String = "siva") -> void:
		var q: Vector3 = b * o * s
		_blok(x + q.x, q.y, z + q.z, boy * s, yaw, mat, col, kati)
	var koyu := ALTIN.darkened(0.22)
	ko.call(Vector3(0, 0.05, 0.1), Vector3(3.4, 0.6, 2.8), TAS2, true, "tas")
	ko.call(Vector3(0, 0.4, 0.1), Vector3(3.0, 0.14, 2.4), TAS, false, "tas")
	ko.call(Vector3(0, 0.49, 0.75), Vector3(1.1, 0.06, 1.14), renk)
	# oturak, minder, kollar
	ko.call(Vector3(0, 0.8, -0.05), Vector3(1.7, 0.7, 1.3), ALTIN, true)
	ko.call(Vector3(0, 1.2, 0.02), Vector3(1.2, 0.14, 1.14), renk)
	for sx in [-1.0, 1.0]:
		ko.call(Vector3(sx * 0.76, 1.42, 0.0), Vector3(0.26, 0.56, 1.3), ALTIN, true)
		ko.call(Vector3(sx * 0.76, 1.74, 0.06), Vector3(0.36, 0.12, 1.5), koyu)
		ko.call(Vector3(sx * 0.76, 1.0, 0.68), Vector3(0.36, 1.3, 0.2), koyu)
		# arkalık direkleri
		ko.call(Vector3(sx * 0.82, 2.15, -0.68), Vector3(0.28, 3.4, 0.36), koyu)
		ko.call(Vector3(sx * 0.82, 3.98, -0.68), Vector3(0.4, 0.3, 0.48), ALTIN)
	ko.call(Vector3(0, 1.95, -0.68), Vector3(1.8, 3.0, 0.3), ALTIN, true)
	ko.call(Vector3(0, 2.25, -0.5), Vector3(1.1, 1.9, 0.12), renk)
	# taç
	ko.call(Vector3(0, 3.6, -0.68), Vector3(1.16, 0.34, 0.36), koyu)
	for i in 3:
		ko.call(Vector3((i - 1) * 0.44, 3.95 + (0.12 if i == 1 else 0.0), -0.68), Vector3(0.24, 0.4 + (0.24 if i == 1 else 0.0), 0.3), ALTIN)
	ko.call(Vector3(0, 3.62, -0.48), Vector3(0.22, 0.22, 0.1), renk)


## Alçak siper dizisi: arkasında çömelince tam korur.
func _siper(x: float, z: float, yaw: float, n: int = 2) -> void:
	var u := Vector2(cos(-yaw), sin(-yaw))
	for i in n:
		var o := u * (i - (n - 1) * 0.5) * 2.4
		_prop("kumtorba", x + o.x, z + o.y, yaw)


# --------------------------------------------------------------- haritalar ---

## SALGIN: Kasaba. Kovalamaca için: çıkmaz sokak yok, her evin iki çıkışı var, meydan ortada.
func _h_salgin() -> void:
	limit = 112.0
	villages = [Vector2(0, 9)]
	_taban = 9.0
	# ortada düz kasaba, çevrede tepeler
	_hill(-78, -62, 40, 8.0, 6.0)
	_hill(82, 58, 36, 6.0, 5.0)
	_hill(-70, 74, 30, 5.0)
	_pad(0, 0, 58, 54, 26.0)
	lakes = [[Vector2(76, -60), 15.0]]
	# meydan: çeşme, pazar
	_ground(0, 0, 17.0)
	_blok(0, 0.35, 0, Vector3(5.2, 0.9, 5.2), 0.0, "tas", TAS)
	_blok(0, 0.35, 0, Vector3(5.2, 0.9, 5.2), PI * 0.25, "tas", TAS)
	_blok(0, 0.82, 0, Vector3(4.2, 0.1, 4.2), PI * 0.125, "siva", Color("5fb4d8"), false)
	_blok(0, 1.6, 0, Vector3(0.9, 2.4, 0.9), 0.0, "tas", TAS2)
	_blok(0, 2.9, 0, Vector3(1.7, 0.3, 1.7), 0.0, "tas", TAS)
	for i in 6:
		var a := TAU * (i + 0.5) / 6.0
		_tezgah(cos(a) * 11.5, sin(a) * 11.5, -a + PI * 0.5, [Color("d0503f"), Color("4a7fd0"), Color("e0a83c")][i % 3])
	# iç halka: sırt sırta ikişer ev, aralarında dar geçit
	var kinds := ["ev", "teras", "konak", "ev", "teras", "ahir", "ev", "teras"]
	var t := ["f7efe0", "e9b98a", "b9cfc4", "e6d08a", "c9d6e6", "e2a08c"]
	var k := 0
	for c in [[-28, -26], [0, -31], [28, -26], [-32, 0], [32, 0], [-28, 26], [0, 31], [28, 26]]:
		var x: float = c[0]
		var z: float = c[1]
		if absf(x) < 1.0:
			_ev("ev", x - 7.5, z, 0 if z < 0 else 2, t[k % 6])
			_ev(kinds[k], x + 7.0, z, 0 if z < 0 else 2, t[(k + 2) % 6])
		else:
			_ev(kinds[k], x, z - 6.2, 2, t[k % 6])
			_ev("teras" if kinds[k] != "teras" else "ev", x, z + 6.2, 0, t[(k + 3) % 6])
		k += 1
	# dış halka: seyrek evler ve ahırlar
	for e in [["ahir", -56, -34, 1], ["yikik", -60, 4, 1], ["ev", -54, 40, 1], ["konak", -22, 58, 2], ["ahir", 14, 60, 2],
			["teras", 50, 44, 3], ["ev", 60, 8, 3], ["yikik", 54, -30, 3], ["teras", 20, -58, 0], ["ev", -18, -60, 0],
			["ahir", -84, -14, 1], ["yikik", 84, 18, 3], ["teras", -46, 78, 2], ["konak", 44, -82, 0], ["ev", 2, 88, 2], ["yikik", -10, -90, 0]]:
		_ev(e[0], e[1], e[2], e[3], t[k % 6])
		k += 1
	# sokaklar: ızgara ve çevre yolu
	for q in [-15.0, 15.0]:
		_road_to(q, -48, q, 48, 3.4)
		_road_to(-48, q, 48, q, 3.4)
	for q in [-44.0, 44.0]:
		_road_to(q, -46, q, 46, 3.0)
		_road_to(-46, q, 46, q, 3.0)
	for a in [[-44, -10, -100, -10], [44, 10, 100, 12], [-10, 44, -10, 100], [12, -44, 12, -100]]:
		_road_to(a[0], a[1], a[2], a[3], 3.0)
	# sokak eşyası: üstünden atlanır, arkasına saklanılır
	for p in [["sandik", -20, -14, 0.2], ["varil", -19, -12.6, 0.0], ["saman", 20, 14, 0.4], ["sandik", 21, -15, 0.7], ["sandik", 21, -15, 0.2, 1],
			["varil", -21, 15, 0.0], ["cit", -44, -16, 1.57], ["cit", -44, -14, 1.57], ["cit", 44, 18, 1.57], ["cit", 44, 20, 1.57],
			["saman", -52, -22, 0.3], ["saman", -50, -21, 1.1], ["saman", 24, 50, 0.6], ["saman", 26, 51, 0.1], ["kutuk", -34, 46, 0.5], ["kutuk", 40, -44, 2.1],
			["cit", -6, 46, 0.0], ["cit", -4, 46, 0.0], ["cit", 6, -46, 0.0], ["cit", 8, -46, 0.0], ["sandik", 0, -20.5, 0.4], ["varil", 0, 21, 0.0]]:
		_prop(p[0], p[1], p[2], p[3], p.size() > 4)
	_parkur()
	for p in [[-16, -40], [16, 40], [-40, 16], [40, -16], [-9, 17], [9, -17], [17, 5], [-17, -5]]:
		_tree_at(p[0], p[1], "agac%d" % (absi(int(p[0])) % 3))
	_serp = [[70, 46.0, 108.0]]
	_orman = 0.55
	yer = {merkez = Vector2.ZERO, yastik = _iki([[-15, 0], [15, 0], [-44, 30], [44, -30], [0, 46], [0, -46]])}


## Kasabanın çatı parkuru.
## Yalnız altı geçit var: çatılar ikişerli kümeler, biter bitmez yere inilir.
## Çıkış yolları: teras evlerin iç merdiveni, iskele basamakları (yürünür), öteki evlerin duvar merdiveni (tırmanılır).
func _parkur() -> void:
	var T1 := 4.3        # teras korkuluğunun üstü
	var E := 4.05        # kiremit çatının eteği
	var M := 5.75        # kiremit çatının mahyası
	# her sırada iki çatı birbirine bağlı
	_kalas(-29.5, -16.0, T1, -29.5, -8.2, E)
	_kalas(-28.0, 22.2, 5.1, -28.0, 28.6, T1)
	_kalas(32.0, -2.6, T1, 32.0, 4.2, E)
	_kalas(28.0, 23.4, T1, 28.0, 30.4, E)
	# kuzeyde ve güneyde birer iskele
	_iskele(19.0, -26.0, T1)
	_iskele(-18.5, 31.5, T1)
	_kalas(11.2, -30.4, T1, 18.2, -26.8, T1)
	_kalas(-17.6, 31.4, T1, -12.2, 31.0, M)
	# sokak engelleri: üstünden atlanır, dolanmak uzun sürer
	for q in [[-15, -38, 0.0], [15, 38, 0.0], [-44, -2, 0.0], [44, 2, 0.0], [-38, 15, 1.57], [38, -15, 1.57], [2, -44, 1.57], [-2, 44, 1.57],
			[-15, 24, 0.0], [15, -24, 0.0], [-52, 22, 0.4], [54, -14, 0.5], [-34, -48, 1.2], [36, 50, 1.9]]:
		_blok(q[0], 0.45, q[1], Vector3(5.2, 1.0, 0.45), q[2], "tahta", AHSAP)
		for sg in [-1.0, 1.0]:
			_blok(q[0] + cos(q[2]) * 2.7 * sg, 0.7, q[1] - sin(q[2]) * 2.7 * sg, Vector3(0.4, 1.6, 0.6), q[2], "tahta", Color("a87a50"))


## Duvar merdivenleri: iç merdiveni olmayan evlere ve ahırlara. Evler kurulunca yeri bellidir.
func _merdivenler(mb: MB) -> void:
	for h in houses:
		if not h.kind in ["ev", "ahir"]:
			continue
		# arka duvarın kapı ve cam olmayan yeri
		var o := Vector3(-1.35, 0, -(h.d * 0.5 + 0.72))
		var q: Vector3 = h.xf * o
		var n3: Vector3 = (h.xf.basis * Vector3(0, 0, -1)).normalized()
		var y0 := height(q.x, q.z)
		var duvar := WALL_H if h.kind == "ev" else 3.6
		var ust: float = h.xf.origin.y + duvar - 0.1
		var b := Basis(Vector3.UP, atan2(n3.x, n3.z))
		var boy := ust + 0.55 - y0
		for sx in [-0.42, 0.42]:
			mb.box(Transform3D(b, Vector3(q.x, y0, q.z)), Vector3(sx, boy * 0.5 - 0.15, 0), Vector3(0.11, boy + 0.3, 0.11), "tahta", Color("a87a50"))
		for i in int((ust + 0.2 - y0) / 0.34):
			mb.box(Transform3D(b, Vector3(q.x, y0, q.z)), Vector3(0, 0.3 + i * 0.34, 0), Vector3(0.8, 0.08, 0.1), "tahta", Color("f2d49a"))
		merdiven.append({p = Vector3(q.x, y0, q.z), n = n3, ust = ust, yar = 0.62})


## İki çatı arasında yürünen kalas. y: kasaba zemininden yükseklik.
func _kalas(ax: float, az: float, ay: float, bx: float, bz: float, by: float) -> void:
	var d := Vector2(bx - ax, bz - az)
	var ln := d.length()
	_blok((ax + bx) * 0.5, (ay + by) * 0.5 - 0.08, (az + bz) * 0.5, Vector3(Vector2(ln, by - ay).length() + 0.5, 0.16, 1.3), -d.angle(), "tahta", AHSAP, true, atan2(by - ay, ln))


## Üstünde durulan iskele ve yanında üç basamak.
func _iskele(x: float, z: float, y: float) -> void:
	_blok(x, y - 0.3, z, Vector3(2.8, 0.6, 2.8), 0.0, "tahta", AHSAP)
	for sx in [-1.25, 1.25]:
		for sz in [-1.25, 1.25]:
			_blok(x + sx, y * 0.5 - 0.2, z + sz, Vector3(0.22, y + 0.2, 0.22), 0.0, "tahta", Color("a87a50"))
	var yon := -1.0 if z < 0.0 else 1.0
	for i in 3:
		var h := 1.15 * (3 - i) - 0.1
		_blok(x, h * 0.5 - 0.15, z + yon * (2.15 + i * 1.5), Vector3(1.9, h + 0.3, 1.5), 0.0, "tahta", Color("b98a5c"))


## SICAK PATATES: Pazar yeri. Küçük, yuvarlak, her engelin çevresinde dönülür.
func _h_patates() -> void:
	limit = 57.0
	villages = [Vector2(0, 6)]
	_pad(0, 0, 30, 30, 22.0)
	_ground(0, 0, 30.0)
	# orta: iki basamaklı kaide ve heykel
	_blok(0, 0.2, 0, Vector3(7.0, 0.7, 7.0), 0.0, "tas", TAS)
	_blok(0, 0.75, 0, Vector3(4.4, 0.7, 4.4), PI * 0.25, "tas", TAS2)
	_blok(0, 2.4, 0, Vector3(1.2, 2.8, 1.2), 0.0, "tas", TAS)
	_blok(0, 4.2, 0, Vector3(1.1, 1.1, 1.1), 0.6, "siva", Color("ffc04a"), false)
	# iki halka tezgâh: aralarından zikzak kaçılır
	for i in 6:
		var a := TAU * i / 6.0
		_tezgah(cos(a) * 11.0, sin(a) * 11.0, -a + PI * 0.5, [KIRMIZI, Color("e0a83c")][i % 2])
	for i in 10:
		var a := TAU * (i + 0.5) / 10.0
		var x := cos(a) * 20.0
		var z := sin(a) * 20.0
		if i % 2 == 0:
			_tezgah(x, z, -a, [MAVI, Color("5a9a5f")][(i / 2) % 2])
		else:
			_prop("sandik", x, z, a)
			_prop("sandik", x + 1.2, z + 0.3, a + 0.4)
			_prop("varil", x + 0.4, z + 1.3, 0.0)
	# köşelerde iki çıkışlı yapılar, ana yönlerde tak
	for i in 4:
		var a := TAU * (i + 0.5) / 4.0
		var x := cos(a) * 36.0
		var z := sin(a) * 36.0
		_ev(["ahir", "teras", "ahir", "teras"][i], roundf(x), roundf(z), [3, 2, 1, 0][i] if i % 2 == 0 else [3, 2, 1, 0][i], ["e9b98a", "c9d6e6", "e6d08a", "b9cfc4"][i])
		var g := TAU * i / 4.0
		var c := Vector2.from_angle(g) * 31.0
		var s := Vector2.from_angle(g + PI * 0.5)
		for sg in [-1.0, 1.0]:
			_blok(c.x + s.x * 2.6 * sg, 1.8, c.y + s.y * 2.6 * sg, Vector3(1.0, 4.4, 1.0), 0.0, "tas", TAS)
		_blok(c.x, 4.2, c.y, Vector3(1.1, 0.8, 6.6), -g, "tas", TAS2, false)
		_road_to(c.x * 0.6, c.y * 0.6, cos(g) * 54.0, sin(g) * 54.0, 3.0)
	# dış halka: çit ve kaya, aralarından geçilir
	for i in 14:
		var a := TAU * (i + 0.5) / 14.0
		var x := cos(a) * 47.0
		var z := sin(a) * 47.0
		_prop(["cit", "kaya1", "saman", "cit", "kutuk", "kaya0", "cit"][i % 7], x, z, -a + PI * 0.5)
	_serp = [[10, 40.0, 54.0]]
	_orman = 0.25
	yer = {merkez = Vector2.ZERO}


## BAYRAK: İkiz Vadi. Üç koridor: kuzeyde kayalık sırt, ortada yıkık meydan, güneyde köy sokağı.
func _h_bayrak() -> void:
	limit = 82.0
	villages = [Vector2(0, 8)]
	_ayna = true
	# kuzey sırtı: görüş verir ama açık
	_hill(0, -40, 26, 5.5, 7.0)
	_hill(34, -44, 18, 3.0, 4.0)
	_pad(58, 0, 14, 15, 9.0)
	_pad(0, 0, 13, 13, 9.0)
	# üs: yarım avlu; bayrak ortada, üç giriş (orta, kuzey, güney)
	_ground(58, 0, 14.0)
	_sur(47, -14, 47, -4.5, 2.6)
	_sur(47, 4.5, 47, 14, 2.6)
	_sur(47, -14, 55, -14, 2.6)
	_sur(47, 14, 55, 14, 2.6)
	_kule(47, -14, 4.0, 2.4)
	_kule(47, 14, 4.0, 2.4)
	_blok(55, 0.1, 0, Vector3(5.0, 0.5, 5.0), 0.0, "tas", TAS)
	_ev("konak", 69, -9, 3, "e8e2d4")
	_ev("ev", 69, 9, 3, "e8e2d4")
	_siper(52, -7, 1.57, 1)
	_siper(52, 7, 1.57, 1)
	_prop("sandik", 61, -10, 0.3)
	_prop("sandik", 61, -10, 0.6, true)
	_prop("sandik", 61, 10, 0.3)
	_prop("varil", 62.2, 9, 0.0)
	_bezler(47, -4.6)
	_bezler(47, 4.6)
	# orta: yıkık meydan, dikilitaş; kesintisiz görüş hattı yok
	_ground(0, 0, 13.0)
	_blok(0, 0.3, 0, Vector3(4.6, 1.0, 4.6), 0.0, "tas", TAS)
	_blok(0, 3.0, 0, Vector3(1.4, 5.0, 1.4), 0.0, "tas", TAS2)
	_sur(0, -12, 0, -6.5, 2.2, 0.7)
	_sur(0, 6.5, 0, 12, 2.2, 0.7)
	_sur(9, -4, 9, 4, 1.5, 0.7)
	_prop("sandik", 5, -9, 0.4)
	_prop("sandik", 5, 9, 0.9)
	_siper(18, -4, 1.57, 2)
	_siper(27, 5, 1.57, 2)
	_prop("kaya2", 23, -9, 0.7)
	_prop("kaya1", 34, -5, 2.0)
	_prop("sandik", 38, 3, 0.2)
	_prop("varil", 39, 4.4, 0.0)
	_prop("kaya1", 15, 7, 1.0)
	# güney: köy sokağı, yakın dövüş
	_ev("teras", 11, 27, 2, "e9b98a")
	_ev("ev", 11, 43, 0, "b9cfc4")
	_ev("yikik", 30, 27, 2, "d8d0c4")
	_ev("ahir", 32, 43, 0, "d8c49c")
	_prop("sandik", 0, 33, 0.3)
	_prop("saman", 0, 37, 0.2)
	_siper(21, 35, 1.57, 1)
	_prop("varil", 20, 32, 0.0)
	_prop("saman", 41, 33, 0.5)
	_prop("cit", 46, 26, 0.0)
	_prop("cit", 48, 26, 0.0)
	_road_to(0, 35, 48, 34, 3.4)
	_road_to(48, 34, 58, 12, 3.0)
	_road_to(0, 0, 58, 0, 3.6)
	# kuzey: kaya ve kütük, uzun menzil
	_prop("kaya2", 0, -40, 0.4)
	_prop("kaya1", 7, -36, 1.9)
	_prop("kaya2", 14, -46, 0.9)
	_prop("kutuk", 13, -33, 0.5)
	_prop("kaya2", 25, -36, 2.2)
	_prop("kaya1", 30, -48, 0.4)
	_prop("kaya1", 37, -34, 1.3)
	_prop("kutuk", 45, -38, 1.2)
	_prop("kaya0", 20, -24, 0.4)
	_prop("kaya1", 33, -20, 0.8)
	_road_to(58, -12, 40, -30, 2.4)
	_road_to(40, -30, 0, -30, 2.4)
	for p in [[6, -54], [20, -56], [42, -52], [52, -26], [38, -26], [28, 14], [40, 16], [22, 54], [44, 52], [54, 40], [17, -17], [8, 19]]:
		_tree_at(p[0], p[1], "cam%d" % (int(p[0]) % 2) if p[1] < 0 else "agac%d" % (int(p[0]) % 3))
	_serp = [[6, 20.0, 50.0], [8, 56.0, 78.0]]
	_orman = 0.6
	yer = {
		bayrak = [Vector2(-55, 0), Vector2(55, 0)],
		dogma = [_iki([[-66, -2], [-66, 2], [-63, -5], [-63, 5], [-70, 0], [-60, -8], [-60, 8], [-75, -4], [-75, 4], [-73, 16]]), []],
	}
	yer.dogma[1] = _aynala(yer.dogma[0])


# --- KRAL haritaları: üç taht x = 0 üstünde (orta, kuzey, güney), üsler batıda ve doğuda. ---

## Yükseltinin (x, z) noktasındaki payı. Basamaklar keskin, rampalar eğimli.
func _kat_h(x: float, z: float) -> float:
	var h := 0.0
	for k in _kat:
		var d: Vector2 = (Vector2(x, z) - k[0]).abs()
		var a: Vector2 = k[1]
		var v := clampf(minf(a.x + 1.0 - d.x, a.y + 1.0 - d.y), 0.0, 1.0)
		if d.y <= k[3]:
			v = maxf(v, clampf((a.x + k[4] - d.x) / k[4], 0.0, 1.0))
		if d.x <= k[3]:
			v = maxf(v, clampf((a.y + k[4] - d.y) / k[4], 0.0, 1.0))
		h += k[2] * v
	return h


## Taş basamak: düz üst (yarım boy a), dört yönde w genişlikte rampa (uzunluğu l). x = 0 üstünde durur.
func _basamak(z: float, a: Vector2, y: float, w: float, l: float, col: Color, rampa: Color) -> void:
	var c := Vector2(0, z)
	_kat.append([c, a, y, w, l])
	var s := Vector3(1.12, y + 0.12, 0)
	# dört yüz, rampa ağızları açık (x < 0 aynadan gelir)
	var ln := a.y + 1.05 - w
	for sg in [-1.0, 1.0]:
		_blok(a.x + 0.5, 0.0, z + sg * (w + ln * 0.5), Vector3(s.x, s.y, ln), 0.0, "tas", col)
		var lx := a.x - 0.06 - w
		_blok(w + lx * 0.5, 0.0, z + sg * (a.y + 0.5), Vector3(lx, s.y, s.x), 0.0, "tas", col)
	var eg := atan2(y, l)
	var h := sqrt(l * l + y * y)
	_blok(a.x + l * 0.5, 0.0, z, Vector3(h, 0.14, w * 2.0), 0.0, "tas", rampa, false, -eg)
	for sg in [-1.0, 1.0]:
		_blok(0, 0.0, z + sg * (a.y + l * 0.5), Vector3(h, 0.14, w * 2.0), PI * 0.5 * sg, "tas", rampa, false, eg)


## Düz yerlere iki renkli taş döşeme. Bütün basamaklar tanımlandıktan sonra çağrılır.
func _doseme(z: float, a: Vector2, c1: Color, c2: Color) -> void:
	for i in int(a.x / 2.0) + 1:
		for j in range(-int(a.y / 2.0), int(a.y / 2.0) + 1):
			var p := Vector2(i * 2.0, z + j * 2.0)
			var h := _kat_h(p.x, p.y)
			var duz := true
			for o in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				duz = duz and absf(_kat_h(p.x + o.x, p.y + o.y) - h) < 0.01
			if duz and p.x <= a.x and absf(p.y - z) <= a.y:
				_blok(p.x, -0.06, p.y, Vector3(1.98, 0.2, 1.98), 0.0, "tas", c1 if (i + j) % 2 == 0 else c2, false)


func _sutun(x: float, z: float, h: float, s: float = 1.0, col: Color = TAS, bas_: Color = ALTIN) -> void:
	_blok(x, 0.3, z, Vector3(s * 1.5, 0.9, s * 1.5), 0.0, "tas", TAS2)
	_blok(x, h * 0.5, z, Vector3(s, h + 0.4, s), 0.0, "tas", col)
	_blok(x, h + 0.2, z, Vector3(s * 1.5, 0.4, s * 1.5), 0.0, "siva", bas_, false)


## Üs: arkada üç yapı, önde üç açıklıklı alçak sur. Üç haritada da aynı düzen, yapılar değişir.
func _kral_us(orta: String, yan1: String, yan2: String, r1: String, r2: String) -> void:
	limit = 64.0
	villages = [Vector2(0, 8)]
	_ayna = true
	_pad(44, 0, 15, 17, 8.0)
	_ground(44, 0, 15.0)
	_ev(orta, 50, 0, 3, r1)
	_ev(yan1, 46, -17, 3, r2)
	_ev(yan2, 46, 17, 3, r2)
	_sur(33, -21, 33, -13, 2.2)
	_sur(33, -7, 33, -3.5, 2.2)
	_sur(33, 3.5, 33, 7, 2.2)
	_sur(33, 13, 33, 21, 2.2)
	_siper(38, -7, 1.57, 1)
	_siper(38, 7, 1.57, 1)
	_bezler(33, -3.3)
	_bezler(33, 3.3)
	yer = {
		kral = [Vector2(-43, 3), Vector2(43, 3)],
		dogma = [_iki([[-42, -6], [-42, 6], [-39, -3], [-39, 9], [-44, -9], [-44, 10], [-37, 0], [-58, -5], [-58, 5], [-36, -14]]), []],
	}
	yer.dogma[1] = _aynala(yer.dogma[0])


## KANYON: ortadan nehir akar. Üç kara geçidi (tahtlar), aralarında iki dar asma köprü.
## Nehre inen yavaşlar ama köprünün altından gizlice geçer.
func _h_kanyon() -> void:
	_taban = 7.6
	_nehir = 14.0
	_kral_us("ahir", "kulube", "yikik", "d8b08a", "e0bf9a")
	var K1 := Color("c98f62")
	var K2 := Color("a9704a")
	yer.taht = _iki([[0, 0], [0, -36], [0, 36]])
	# geçitler
	_gecit = [[0.0, 10.0], [-36.0, 9.0], [36.0, 9.0]]
	_pad(0, 0, 15, 9, 3.0)
	_pad(0, -36, 15, 8, 3.0)
	_pad(0, 36, 15, 8, 3.0)
	for c in [[0.0, 9.0], [-36.0, 8.0], [36.0, 8.0]]:
		_ground(0, c[0], 11.0)
		for sg in [-1.0, 1.0]:
			# kenar korkulukları ve altta taş ayaklar: geçit taş köprü gibi görünür
			for x in [2.6, 9.0]:
				_blok(x, 0.35, c[0] + sg * c[1], Vector3(3.6, 1.3, 0.7), 0.0, "tas", K1)
				_blok(x, 1.05, c[0] + sg * c[1], Vector3(3.8, 0.16, 0.9), 0.0, "tas", K2, false)
			for x in [5.8, 12.2]:
				_blok(x, 0.6, c[0] + sg * c[1], Vector3(1.0, 1.9, 1.0), 0.0, "tas", K2)
	_taht(1.0, 0, PI * 0.5, Color("b3352f"), 1.0)
	_taht(0, -36, 0.0, Color("b3352f"), 0.9)
	_taht(0, 36, PI, Color("b3352f"), 0.9)
	# siper: tahtın çevresinde, halkanın kenarında
	for z in [-36.0, 36.0]:
		_prop("sandik", 6.2, z + (3.0 if z < 0 else -3.0), 0.3)
		_prop("kaya1", 12, z + (-3.0 if z < 0 else 3.0), 0.8)
	_siper(8.6, -4.2, 1.57, 1)
	_siper(8.6, 4.2, 1.57, 1)
	# asma köprüler
	for z in [-18.0, 18.0]:
		_pad(16, z, 2, 3, 4.0)
		_asma.append(z)
	# kanyon tepeleri: geçitleri gören iki sekili kaya
	for z in [-19.0, 19.0]:
		_hill(24, z, 11, 3.6, 3.5)
		_prop("kaya1", 21.6, z - 1.6, 0.4)
		_prop("kaya0", 22.4, z + 2.2, 1.9)
	_prop("kaya2", 22, -40, 0.6)
	_prop("kaya2", 23, 41, 2.0)
	_siper(24, -5, 1.57, 1)
	_siper(24, 5, 1.57, 1)
	_prop("kaya1", 18.5, 0, 0.9)
	_prop("saman", 27, -30, 0.4)
	_prop("saman", 27, 30, 1.1)
	_prop("kutuk", 32, -28, 1.0)
	_prop("kutuk", 32, 28, 2.1)
	# nehirde sığınılacak kayalar
	for z in [-21.5, -15.0, 15.0, 21.5]:
		_prop("kaya0", 3.8, z, z)
	_road_to(12, 0, 44, 0, 3.4)
	_road_to(38, -12, 14, -36, 3.0)
	_road_to(38, 12, 14, 36, 3.0)
	for p in [[30, -44], [18, -50], [40, -34], [30, 45], [18, 50], [40, 35], [56, -26], [56, 26], [20, -10], [20, 10]]:
		_tree_at(p[0], p[1], "agac%d" % (int(p[0]) / 2 % 3))
	_serp = [[5, 26.0, 60.0]]
	_orman = 0.35


## TAPINAK: ortada üç katlı piramit, tepesinde taht. Rampalar dört yönde; rüzgâr taşları ikinci kata fırlatır.
func _h_tapinak() -> void:
	_taban = 9.0
	_kral_us("teras", "yikik", "yikik", "d9cba8", "cfc09a")
	var T1 := Color("ecdcb0")
	var T2 := Color("d2bc88")
	yer.taht = _iki([[0, 0], [0, -40], [0, 40]])
	_pad(0, 0, 21, 21, 7.0)
	_pad(0, -40, 13, 10, 6.0)
	_pad(0, 40, 13, 10, 6.0)
	_ground(0, 0, 23.0, 0.7)
	_basamak(0, Vector2(16, 16), 1.9, 3.0, 4.0, T2, T1)
	_basamak(0, Vector2(11, 11), 1.9, 3.0, 4.0, T1, T2)
	_basamak(0, Vector2(7, 7), 1.9, 2.0, 3.0, T2, T1)
	_doseme(0, Vector2(16, 16), T1.lightened(0.12), T1)
	_taht(1.0, 0, PI * 0.5, Color("2f8f7a"), 1.0)
	# tepe: köşelerde dikmeler, aralarında alçak siper
	for sz in [-1.0, 1.0]:
		_sutun(6.2, 6.2 * sz, 4.2, 0.9, T1)
		_blok(6.4, 0.45, 3.6 * sz, Vector3(0.6, 1.1, 2.0), 0.0, "tas", T1)
		_blok(3.6, 0.45, 6.4 * sz, Vector3(2.0, 1.1, 0.6), 0.0, "tas", T1)
		# ikinci ve birinci kat siperleri
		_blok(9.6, 0.5, 8.4 * sz, Vector3(2.0, 1.2, 0.7), 0.0, "tas", T2)
		_blok(14, 0.5, 9.0 * sz, Vector3(0.7, 1.2, 2.4), 0.0, "tas", T1)
		_blok(9.0, 0.5, 14 * sz, Vector3(2.4, 1.2, 0.7), 0.0, "tas", T1)
		_sutun(15, 15 * sz, 3.4, 1.1, T2)
	# rüzgâr taşları: piramidin dört köşesi
	yer.firlat = _iki([[-18.5, -12], [18.5, -12], [-18.5, 12], [18.5, 12], [-12, -18.5], [12, -18.5], [-12, 18.5], [12, 18.5]])
	# kuzey ve güney harabeleri: kırık sütun halkası, ortada taht
	for z in [-40.0, 40.0]:
		var s := signf(z)
		_ground(0, z, 11.0)
		_doseme(z, Vector2(6, 6), T1, T1.darkened(0.08))
		_taht(0, z, 0.0 if z < 0 else PI, Color("2f8f7a"), 0.9)
		_sutun(5.6, z - 6.6 * s, 3.8, 1.0, T1)
		_sutun(8.4, z, 2.2, 1.0, T1, T2)
		_sutun(5.6, z + 6.6 * s, 4.6, 1.0, T1)
		_blok(0, 1.2, z + 8.4 * s, Vector3(7.0, 3.0, 0.8), 0.0, "tas", T2)
		_blok(11, 0.4, z - 4.4 * s, Vector3(3.2, 1.1, 0.9), 0.5, "tas", T1)
		_blok(2.6, 0.4, z - 9.4 * s, Vector3(2.4, 1.1, 0.8), 0.0, "tas", T1)
	_siper(26, -6, 1.57, 1)
	_siper(26, 6, 1.57, 1)
	_prop("kaya1", 25, -20, 0.6)
	_prop("kaya1", 25, 20, 1.6)
	_prop("kaya2", 24, -33, 0.6)
	_prop("kaya2", 24, 33, 2.4)
	_prop("kutuk", 17, -29, 0.4)
	_prop("kutuk", 17, 29, 2.7)
	_road_to(20, 0, 44, 0, 3.4)
	_road_to(38, -12, 10, -38, 3.0)
	_road_to(38, 12, 10, 38, 3.0)
	for p in [[20, -48], [32, -42], [30, -28], [20, 48], [32, 42], [30, 28], [56, -26], [56, 26], [12, -26], [12, 26]]:
		_tree_at(p[0], p[1], "agac%d" % (int(p[0]) / 2 % 3))
	_serp = [[5, 28.0, 60.0]]
	_orman = 0.7


## SARAY: ortada sütunlu taht salonu, kuzeyde üstünden atlanan çit labirenti, güneyde havuzlu avlu.
func _h_saray() -> void:
	_taban = 9.0
	_kral_us("konak", "teras", "ev", "f2ead8", "e6d9ee")
	var D := Color("efe8da")
	var D2 := Color("cfc6d8")
	var CIM := Color("5fa046")
	yer.taht = _iki([[0, 0], [0, -37], [0, 37]])
	_pad(0, 0, 20, 58, 8.0)
	# salon: dört geniş kapı, iki yanda pencereler
	_ground(0, 0, 17.0)
	_basamak(0, Vector2(7, 7), 0.8, 2.0, 2.0, D2, Color("b3352f"))
	_doseme(0, Vector2(14, 12), D, D2)
	for sz in [-1.0, 1.0]:
		# doğu-batı duvarı: kapı (5 m), pencere, köşe
		_blok(16, 2.3, 4.0 * sz, Vector3(1.0, 5.4, 2.4), 0.0, "siva", D)
		_blok(16, 0.45, 7.2 * sz, Vector3(1.0, 1.2, 4.0), 0.0, "siva", D)
		_blok(16, 4.2, 7.2 * sz, Vector3(1.0, 1.6, 4.0), 0.0, "siva", D)
		_blok(16, 2.3, 11.6 * sz, Vector3(1.0, 5.4, 4.8), 0.0, "siva", D)
		# kuzey-güney duvarı
		_blok(4.4, 2.3, 14 * sz, Vector3(3.2, 5.4, 1.0), 0.0, "siva", D)
		_blok(8.0, 0.45, 14 * sz, Vector3(4.0, 1.2, 1.0), 0.0, "siva", D)
		_blok(8.0, 4.2, 14 * sz, Vector3(4.0, 1.6, 1.0), 0.0, "siva", D)
		_blok(13.0, 2.3, 14 * sz, Vector3(6.0, 5.4, 1.0), 0.0, "siva", D)
		# saçak
		_blok(8.2, 5.2, 14 * sz, Vector3(16.6, 0.4, 1.5), 0.0, "siva", ALTIN, false)
		_blok(16, 5.2, 7.6 * sz, Vector3(1.5, 0.4, 14.2), 0.0, "siva", ALTIN, false)
		_blok(16, 6.6, 14 * sz, Vector3(2.4, 2.8, 2.4), 0.0, "siva", Color("6a5aa8"), false)
		_blok(16, 8.4, 14 * sz, Vector3(1.4, 1.0, 1.4), 0.0, "siva", ALTIN, false)
		_sutun(9.6, 9.0 * sz, 4.6, 1.1, D)
		_sutun(11.8, 3.6 * sz, 4.6, 0.9, D)
	_taht(1.0, 0, PI * 0.5, Color("6a4a8c"), 1.1)
	# kuzey: çit labirenti; alçak çitten atlanır, çömelince saklar
	var cit := func(x: float, z: float, bx: float, bz: float) -> void:
		_blok(x, 0.5, z, Vector3(bx, 1.4, bz), 0.0, "siva", CIM)
		_blok(x, 1.2, z, Vector3(bx + 0.12, 0.14, bz + 0.12), 0.0, "siva", CIM.lightened(0.14), false)
	var topiari := func(x: float, z: float) -> void:
		_blok(x, 0.9, z, Vector3(1.4, 2.2, 1.4), 0.0, "siva", CIM.darkened(0.12))
		_blok(x, 2.4, z, Vector3(1.0, 1.0, 1.0), 0.0, "siva", CIM)
		_blok(x, 3.1, z, Vector3(0.5, 0.5, 0.5), 0.0, "siva", CIM.lightened(0.14), false)
	_ground(0, -37, 9.0)
	_taht(0, -37, 0.0, Color("6a4a8c"), 0.9)
	for sz in [-1.0, 1.0]:
		cit.call(8.0, -37 + 5.4 * sz, 0.9, 5.2)
		cit.call(5.4, -37 + 8.0 * sz, 5.2, 0.9)
		cit.call(12.6, -37 + 2.6 * sz, 0.9, 7.6)
		cit.call(3.6, -37 + 12.2 * sz, 7.2, 0.9)
		topiari.call(12.4, -37 + 11.6 * sz)
		topiari.call(8.0, -37 + 8.0 * sz)
	cit.call(17.4, -42, 0.9, 6.0)
	cit.call(17.4, -32, 0.9, 6.0)
	# güney: havuzlu avlu, iki yanda kemerli yol
	_ground(0, 37, 13.0)
	_doseme(37, Vector2(6, 6), D, D2)
	_taht(0, 37, PI, Color("6a4a8c"), 0.9)
	_blok(11, 0.2, 37, Vector3(5.0, 0.9, 7.0), 0.0, "tas", D)
	_blok(11, 0.62, 37, Vector3(4.2, 0.12, 6.2), 0.0, "siva", Color("5fc4e8"), false)
	_blok(11, 1.3, 37, Vector3(0.8, 2.0, 0.8), 0.0, "tas", D2)
	_blok(11, 2.4, 37, Vector3(1.6, 0.3, 1.6), 0.0, "siva", ALTIN, false)
	for z in [29.0, 45.0]:
		_sutun(5.0, z, 4.0, 1.0, D)
		_sutun(11.0, z, 4.0, 1.0, D)
		_blok(8.0, 4.5, z, Vector3(7.4, 0.5, 1.2), 0.0, "siva", ALTIN, false)
		_blok(8.0, 0.45, z, Vector3(3.0, 1.1, 0.8), 0.0, "tas", D2)
	_siper(18, 33, 1.57, 1)
	_siper(18, 41, 1.57, 1)
	# yan yollar
	_siper(24, -5, 1.57, 1)
	_siper(24, 5, 1.57, 1)
	topiari.call(22.0, -14.0)
	topiari.call(22.0, 14.0)
	topiari.call(27.0, -24.0)
	topiari.call(27.0, 24.0)
	cit.call(21.0, -22.0, 5.0, 0.9)
	cit.call(21.0, 22.0, 5.0, 0.9)
	cit.call(28.0, -34.0, 0.9, 5.0)
	cit.call(28.0, 34.0, 0.9, 5.0)
	_road_to(18, 0, 44, 0, 3.6)
	_road_to(38, -12, 18, -37, 3.0)
	_road_to(38, 12, 18, 37, 3.0)
	_road_to(0, 15, 0, 28, 3.0)
	_road_to(0, -15, 0, -28, 3.0)
	for p in [[24, -46], [34, -42], [24, 47], [34, 43], [56, -26], [56, 26], [40, -30], [40, 30]]:
		_tree_at(p[0], p[1], "agac%d" % (int(p[0]) / 2 % 3))
	_serp = [[3, 34.0, 60.0]]
	_orman = 0.4


## KALE KUŞATMASI: tepede surlu köy. Ana kapı + iki yan gedik + iki köşe yıkığı; sancak ortada.
## Taraflar tur arasında yer değiştirdiği için harita sağ-sol eşit, savunma-saldırı değil.
func _h_kale() -> void:
	limit = 84.0
	villages = [Vector2(0, 30)]
	_ayna = true
	_hill(0, -22, 62, 6.0, 40.0)
	_pad(0, -22, 31, 23, 7.0)
	# surlar (x ±30, z -44..0)
	_sur(4, 0, 22, 0, 3.4)
	_sur(30, -6, 30, -14, 3.4)
	_sur(30, -19, 30, -44, 3.4)
	_sur(0, -44, 30, -44, 3.4)
	_kule(4.6, 0, 5.4, 3.0)
	_kule(30, 0, 1.2, 3.0)
	_kule(30, -44, 5.0, 3.6)
	_blok(0, 5.1, 0, Vector3(7.0, 1.0, 1.4), 0.0, "tas", TAS2)
	# köşe yıkığının molozu: içeri ve dışarı siper
	_prop("kaya1", 25.5, 2.5, 0.5)
	_prop("kaya0", 26.5, -4, 1.4)
	# sur içi yürüme yolu: rampadan çıkılır, mazgaldan ateş edilir
	_blok(13, 0.9, -1.6, Vector3(12.0, 0.3, 2.3), 0.0, "tahta", AHSAP)
	for x in [7.6, 13.0, 18.4]:
		_blok(x, 0.35, -2.5, Vector3(0.3, 1.0, 0.3), 0.0, "tahta", Color("a87a50"), false)
	_blok(21.2, 0.38, -1.6, Vector3(5.0, 0.3, 2.3), 0.0, "tahta", AHSAP, true, -0.245)
	# köy
	_ground(0, -22, 15.0)
	_ev("konak", 0, -38.5, 0, "efe3c8")
	_ev("teras", 20, -34, 3, "e9b98a")
	_ev("ev", 21, -14, 3, "b9cfc4")
	_prop("sandik", 9, -30, 0.4)
	_prop("varil", 10.2, -29, 0.0)
	_siper(9, -21, 1.57, 1)
	_siper(5, -13, 0.0, 1)
	_prop("sandik", 13, -8, 0.2)
	_prop("saman", 12, -27, 0.4)
	_prop("sandik", 26, -24, 0.6)
	# sancak kaidesi
	_blok(0, 0.1, -22, Vector3(3.0, 0.5, 3.0), 0.0, "tas", TAS)
	# dışarısı: üç yaklaşma yolu, her 8-10 metrede siper
	_siper(4, 13, 0.0, 1)
	_prop("kaya2", 11, 10, 0.8)
	_siper(17, 17, 0.2, 2)
	_prop("kaya1", 6, 22, 1.7)
	_prop("kutuk", 13, 27, 0.2)
	_ev("yikik", 27, 21, 2, "cfc6b8")
	_siper(5, 34, 0.0, 2)
	_prop("kaya2", 20, 36, 1.1)
	_prop("kaya1", 38, 8, 0.4)
	_prop("kaya2", 42, -8, 1.8)
	_prop("kutuk", 38, -18, 1.5)
	_prop("kaya1", 44, -26, 0.6)
	_siper(37, -2, 1.2, 1)
	_prop("kaya1", 44, 22, 0.2)
	# saldıranların kampı
	_ground(0, 58, 12.0)
	_ground(28, 52, 7.0)
	for c in [[7, 62], [15, 57]]:
		_blok(c[0], 1.0, c[1], Vector3(3.6, 0.12, 2.6), 0.4, "siva", Color("e6d7b8"), true, 0.7)
		_blok(c[0] + 2.4, 1.0, c[1] - 0.9, Vector3(3.6, 0.12, 2.6), 0.4, "siva", Color("d8c6a2"), true, -0.7)
	_prop("sandik", 4, 52, 0.2)
	_prop("sandik", 24, 55, 0.7)
	_prop("varil", 5.4, 53, 0.0)
	_road_to(0, 58, 0, -22, 3.6)
	_road_to(6, 56, 30, 50, 2.6)
	_road_to(30, 50, 42, 14, 2.6)
	_road_to(42, 14, 33, -16.5, 2.6)
	_road_to(33, -16.5, 0, -22, 2.4)
	for p in [[34, 34], [40, 42], [52, 30], [50, 2], [52, -18], [48, -40], [36, -54], [14, -56], [12, 44], [58, 14], [30, 66], [22, 70]]:
		_tree_at(p[0], p[1], "cam%d" % (int(p[0]) / 2 % 2))
	_serp = [[8, 48.0, 80.0]]
	_orman = 0.5
	yer = {
		sancak = Vector2(0, -22), sancak_r = 6.0,
		savunan = _iki([[-3, -31], [3, -31], [-6, -34], [6, -34], [-10, -36], [10, -36], [-12, -31], [12, -31], [-8, -41], [8, -41]]),
		saldiran = _iki([[0, 60], [-3, 57], [3, 57], [-2, 64], [2, 64], [-28, 52], [28, 52], [-26, 49], [26, 49], [0, 54]]),
	}


## ARKADAŞLAR BOTLARA KARŞI: Çiftlik. Ortada savunulacak ev, dört yönden dalga, yakında silah evleri.
func _h_botlar() -> void:
	limit = 80.0
	villages = [Vector2(0, 9)]
	_pad(0, 0, 21, 19, 11.0)
	_hill(-46, -46, 26, 5.0, 4.0)
	_hill(48, 44, 26, 5.0, 4.0)
	lakes = [[Vector2(48, -44), 9.0]]
	_ground(0, 0, 17.0, 0.7)
	# çiftlik evi ve müştemilat
	_ev("konak", 0, 0, 0, "f0d8b0")
	_ev("ahir", -15, -8, 1, "d8c49c")
	_ev("teras", 15, 6, 3, "e2c49c")
	# avlu çiti: her yönde bir açıklık, alçak siperler savunanın
	for s in [[-1, -1], [1, -1], [-1, 1], [1, 1]]:
		var sx: float = s[0]
		var sz: float = s[1]
		_sur(sx * 23, sz * 20, sx * 23, sz * 5, 1.2, 0.6)
		_sur(sx * 23, sz * 20, sx * 5, sz * 20, 1.2, 0.6)
	for a in [[0, -13, 0.0], [0, 14, 0.0], [-9, 6, 1.57], [9, -7, 1.57]]:
		_siper(a[0], a[1], a[2], 2)
	for p in [["sandik", 7, 11, 0.3], ["sandik", 7, 11, 0.6, 1], ["varil", 8.3, 12, 0.0], ["saman", -10, -15, 0.4], ["saman", -8.4, -15.3, 0.1],
			["sandik", -17, 11, 0.5], ["varil", 18, -8, 0.0], ["sandik", 18, -10, 0.2]]:
		_prop(p[0], p[1], p[2], p[3], p.size() > 4)
	# silah evleri: dalga arasında koşup alınır
	_ev("kulube", 12, -38, 0, "e9b98a")
	_ev("kulube", 40, 8, 3, "e9b98a")
	_ev("kulube", -12, 40, 2, "e9b98a")
	_ev("kulube", -40, -8, 1, "e9b98a")
	_ev("yikik", 34, 34, 3, "d8d0c4")
	_ev("yikik", -34, -34, 1, "d8d0c4")
	# yollar: dalgalar buradan gelir
	for d in [[0, -20, 6, -76], [23, 0, 76, -6], [0, 20, -6, 76], [-23, 0, -76, 6]]:
		_road_to(d[0], d[1], d[2], d[3], 3.4)
	# tarla: saman ve taş siperler, saldıranı tamamen saklamaz
	for p in [["saman", 28, -16], ["saman", 30, -14.6], ["kaya1", -8, -34], ["kutuk", -12, -28], ["kaya1", 30, 18], ["saman", 14, 31], ["kaya0", -13, 32],
			["kaya1", -30, 16], ["saman", -30, -16], ["kutuk", 32, -30], ["kaya2", -28, 32], ["kaya2", 26, -44], ["kaya1", -46, 20], ["kaya1", 50, 18], ["kaya2", -18, 52], ["kaya1", 18, 54], ["kaya1", -16, -54], ["kaya2", -54, -16]]:
		_prop(p[0], p[1], p[2], rng.randf() * TAU)
	_serp = [[16, 44.0, 76.0]]
	_orman = 0.55
	yer = {
		ev = Vector2.ZERO,
		dogma = _iki([[-3, 9], [3, 9], [-6, 10], [0, 10], [-3, -9], [3, -9], [6, -10], [0, -10], [-12, 3], [11, -3]]),
		dalga = _iki([[6, -72], [72, -6], [-6, 72], [-72, 6]]),
	}


func _iki(l: Array) -> Array:
	return l.map(func(q): return Vector2(q[0], q[1]))


func _aynala(l: Array) -> Array:
	return l.map(func(q): return Vector2(-q.x, q.y))


# ------------------------------------------------------------------- arazi ---

func _raw(x: float, z: float) -> float:
	var p := Vector2(x, z)
	# aynalı haritada dalgalar da aynalı: iki tarafın zemini aynıdır
	var nx := absf(x) if _ayna else x
	var h := _taban + noise.get_noise_2d(nx * 1.1, z * 1.1) * _dalga
	for t in _tepe:
		h += t[2] * (1.0 - smoothstep(t[3], t[1], p.distance_to(t[0])))
	for l in lakes:
		h = lerpf(1.6, h, smoothstep(l[1] * 0.45, l[1] * 1.6, p.distance_to(l[0])))
	h = maxf(h, water_y + 0.7) if lakes.is_empty() else h
	var kiyi := 1.0
	if _nehir > 0.0:
		kiyi = smoothstep(_nehir * 0.42, _nehir, absf(x))
		for g in _gecit:
			kiyi = maxf(kiyi, 1.0 - smoothstep(g[1], g[1] + 3.5, absf(z - g[0])))
		h = lerpf(water_y - 0.65, h, kiyi)
	# çevre dağları alanın hemen dışında başlar
	var r := p.length()
	if r > limit:
		h += kiyi * smoothstep(limit, limit + 34.0, r) * (24.0 + noise.get_noise_2d(nx * 1.6 + 77.0, z * 1.6) * 20.0)
	return h


func _heights() -> void:
	W.resize(N * N * 2)
	var M := HALF + 1
	var c := PackedFloat32Array()
	c.resize(M * M)
	for j in M:
		for i in M:
			c[j * M + i] = _raw(i * 2 - HALF, j * 2 - HALF)
	H = _upscale(c, M)
	for d in _duz:
		_flatten(d[0], d[1], d[2])
	if not _kat.is_empty():
		for z in range(-60, 61):
			for x in range(-24, 25):
				H[(z + HALF) * N + x + HALF] += _kat_h(x, z)
	for h in houses:
		_flatten(h.pos, h.half + Vector2(1.2, 1.2), 5.0)
	for s in _yol:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var w: float = s[2]
		var lo := a.min(b) - Vector2(8, 8)
		var hi := a.max(b) + Vector2(8, 8)
		for z in range(maxi(int(lo.y), -HALF), mini(int(hi.y), HALF) + 1):
			for x in range(maxi(int(lo.x), -HALF), mini(int(hi.x), HALF) + 1):
				var nx := absf(x) if _ayna else float(x)
				var o := Vector2(0, noise.get_noise_2d(nx * 3.0, z * 3.0)) * 3.0
				var q := Vector2(x, z) + o
				var d := q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b))
				if d < w:
					_road(x, z, 1.0 - smoothstep(w * 0.35, w, d))
	for p in _boya:
		_paint(p[0], p[1], p[2])
	if _nehir > 0.0:
		for z in range(-HALF, HALF + 1):
			for x in range(-int(_nehir), int(_nehir) + 1):
				var id := (z + HALF) * N + x + HALF
				var k := 1.0 - smoothstep(water_y + 0.2, water_y + 1.2, H[id])
				W[id * 2 + 1] = maxi(W[id * 2 + 1], int(k * 255.0))
				W[id * 2] = int(W[id * 2] * (1.0 - k))
	for l in lakes:
		var r := ceili(l[1] * 1.7)
		for z in range(maxi(int(l[0].y) - r, -HALF), mini(int(l[0].y) + r, HALF) + 1):
			for x in range(maxi(int(l[0].x) - r, -HALF), mini(int(l[0].x) + r, HALF) + 1):
				var id := (z + HALF) * N + x + HALF
				if H[id] < water_y + 1.3 and lake_at(Vector2(x, z), 1.7):
					var k := 1.0 - smoothstep(water_y + 0.35, water_y + 1.3, H[id])
					W[id * 2 + 1] = int(k * 255.0)
					W[id * 2] = int(W[id * 2] * (1.0 - k))


# ---------------------------------------------------------- yapı ve eşyalar ---

func _center() -> void:
	var mb := MB.new()
	var body := _body()
	if harita == "salgin":
		_merdivenler(mb)
	for b in _yapi:
		var x: float = b[0]
		var z: float = b[2]
		var s: Vector3 = b[3]
		var t := Transform3D(Basis(Vector3.UP, b[4]) * Basis(Vector3.BACK, b[8]), Vector3(x, height(x, z) + b[1], z))
		mb.box(t, Vector3.ZERO, s, b[5], b[6])
		if b[7]:
			_shape(body, t, s)
			var n := maxi(1, ceili(s.x / 2.0))
			for i in n:
				var q := t * Vector3((i + 0.5) / n * s.x - s.x * 0.5, 0, 0)
				_take(q.x, q.z, minf(maxf(s.z, 1.0) * 0.5 + 0.6, 3.0))
	for z: float in _asma:
		_asma_kopru(mb, body, z)
	if not mb.V.is_empty():
		add_child(mb.build())
	add_child(body)
	for t: Vector2 in yer.get("taht", []):
		for i in 9:
			_take(t.x + (i % 3 - 1) * 4.0, t.y + (i / 3 - 1) * 4.0, 3.0)
	for p: Vector2 in yer.get("firlat", []):
		_take(p.x, p.y, 2.0)


## İki kıyı arasında tahta köprü. Altından nehirde yürünür.
func _asma_kopru(mb: MB, body: StaticBody3D, z: float) -> void:
	var u := _nehir + 0.6
	var y := height(u, z)
	var ip := Color("7a5636")
	_shape(body, Transform3D(Basis.IDENTITY, Vector3(0, y - 0.1, z)), Vector3(u * 2.0, 0.3, 2.6))
	var n := int(u * 2.0 / 0.7)
	for i in n:
		var x := (i + 0.5) / n * u * 2.0 - u
		mb.box(Transform3D(Basis.IDENTITY, Vector3(x, y - 0.08 + (0.03 if i % 2 == 0 else 0.0), z)), Vector3.ZERO, Vector3(0.62, 0.2, 2.6), "tahta", AHSAP if i % 3 else AHSAP.darkened(0.1))
	for sz in [-1.25, 1.25]:
		for i in 7:
			var x := (i / 6.0 * 2.0 - 1.0) * u
			mb.box(Transform3D(Basis.IDENTITY, Vector3(x, y + 0.5, z + sz)), Vector3.ZERO, Vector3(0.16, 1.2, 0.16), "tahta", ip)
		mb.box(Transform3D(Basis.IDENTITY, Vector3(0, y + 0.95, z + sz)), Vector3.ZERO, Vector3(u * 2.0, 0.1, 0.1), "tahta", ip)
	_take(0, z, 3.0)


func _water() -> void:
	super()
	if _nehir <= 0.0:
		return
	var m := PlaneMesh.new()
	m.size = Vector2(_nehir * 2.0, 2.0 * HALF - 4.0)
	m.subdivide_depth = 24
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = A.mat("su")
	mi.position = Vector3(0, water_y, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _village_props() -> void:
	for e in _esya:
		if e[4]:
			_solid(e[0], Transform3D(Basis(Vector3.UP, e[3]), Vector3(e[1], height(e[1], e[2]) + 1.06, e[2])))
		else:
			var kaya: bool = e[0].begins_with("kaya")
			_put(e[0], e[1], e[2], e[3], -0.2 if kaya else -0.04, {kaya2 = 2.4, kaya1 = 1.9}.get(e[0], 1.3))
	# açık alandaki eşya yerleri (Salgın'da düşen eşyalar)
	for i in 400:
		if bag_spots.size() >= 40:
			break
		var q := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * (limit - 6.0)
		if free_at(q.x, q.y, 1.4) and slope(q.x, q.y) < 0.4 and height(q.x, q.y) > water_y + 0.5:
			bag_spots.append(Vector3(q.x, height(q.x, q.y), q.y))


## Serpme siperler: aynalı haritada her parçanın eşi karşı tarafta da vardır.
func _covers() -> void:
	for s in _serp:
		var n := 0
		for tr in 900:
			if n >= s[0]:
				break
			var q := Vector2.from_angle(rng.randf() * TAU) * sqrt(lerpf(s[1] * s[1], s[2] * s[2], rng.randf()))
			if _ayna:
				q.x = absf(q.x) + 3.0
			if not _bos(q, 3.4) or _w(q.x, q.y).r > 0.3 or slope(q.x, q.y) > 0.5:
				continue
			n += 1
			var yaw := rng.randf() * TAU
			var m: String = ["kaya1", "kaya0", "kutuk", "kaya2", "saman"][rng.randi() % 5]
			for sg in ([1.0, -1.0] if _ayna else [1.0]):
				_put(m, q.x * sg, q.y, yaw * sg, -0.18 if m.begins_with("kaya") else -0.06, 2.2)


func _bos(q: Vector2, r: float) -> bool:
	if not free_at(q.x, q.y, r) or height(q.x, q.y) < water_y + 0.4:
		return false
	for l in yer.values():
		if l is Array:
			for a in l:
				for p in (a if a is Array else [a]):
					if p is Vector2 and p.distance_to(q) < r + 1.0:
						return false
	return not _ayna or free_at(-q.x, q.y, r)


func _trees() -> void:
	for a in _agac:
		_agac_koy(a[2], a[0], a[1], 1.05, a[0] * 0.7)
	var n := 0
	for tr in 5000:
		if n >= 400:
			break
		var q := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * minf(limit + 46.0, 178.0)
		var r := q.length()
		var yaw := rng.randf() * TAU
		var s := rng.randf_range(0.82, 1.25)
		var m := ("cam%d" % (rng.randi() % 2)) if (r > limit or rng.randf() < 0.3) else ("agac%d" % (rng.randi() % 3))
		# alanın içinde seyrek; görüşü kapatmasın
		if r < limit and (rng.randf() > _orman * smoothstep(limit * 0.45, limit, r) or _w(q.x, q.y).r > 0.2):
			continue
		if _ayna:
			q.x = absf(q.x) + 1.0
		if not _bos(q, 1.8):
			continue
		for sg in ([1.0, -1.0] if _ayna else [1.0]):
			n += 1
			_agac_koy(m, q.x * sg, q.y, s, yaw * sg)
	for i in 240:
		var q := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * (limit + 6.0)
		if _ayna:
			q.x = absf(q.x)
		var m := "cali%d" % (rng.randi() % 2)
		var s := rng.randf_range(0.7, 1.15)
		if _w(q.x, q.y).r > 0.2 or not _bos(q, 0.5):
			continue
		for sg in ([1.0, -1.0] if _ayna else [1.0]):
			_add_mm(m, Transform3D(Basis(Vector3.UP, q.y * sg).scaled(Vector3.ONE * s), Vector3(q.x * sg, height(q.x * sg, q.y) - 0.1, q.y)))


func _agac_koy(m: String, x: float, z: float, s: float, yaw: float) -> void:
	_take(x, z, 0.7)
	var t := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), Vector3(x, height(x, z) - 0.12, z))
	_add_mm(m, t)
	if Vector2(x, z).length() > limit + 10.0:
		return
	solids.append([Transform3D(Basis.IDENTITY, t.origin + Vector3(0, 2, 0)), Vector3(0.5 * s, 4, 0.5 * s)])
	var c := CylinderShape3D.new()
	c.radius = 0.3 * s
	c.height = 4.0
	var cs := CollisionShape3D.new()
	cs.shape = c
	var b := _body()
	b.position = t.origin + Vector3(0, 2, 0)
	b.add_child(cs)
	add_child(b)
