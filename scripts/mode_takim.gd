extends Node
## Takım modları: Bayrak kapmaca, Kral koruma, Kale kuşatması, Botlara karşı (kurallar BENIOKU.md'de).
## Kurallar oda sahibinde yürür; herkes s_ mesajlarıyla aynı durumu tutar. 0 = Mavi, 1 = Kırmızı.

const Db := preload("res://scripts/db.gd")
const A := preload("res://scripts/assets.gd")
const Rig := preload("res://scripts/rig.gd")

const RENK := [Color("5b9bf0"), Color("f0604d")]
const AD := ["Mavi", "Kırmızı"]
const GO := 3.0

var game: Node
var kind := "bayrak"
var K: Dictionary
var yer := {}
var center := Vector2.ZERO
var puan := [0, 0]
var tur := 0
var bas := GO                    # turun başladığı an (hazırlık dahil)
var bitti := false               # tur bitti, yenisi bekleniyor
var dogus := {}                  # slot -> yeniden doğma anı
var setler := {}                 # slot -> seçili set
var kor := {}                    # slot -> doğuş koruması bitişi
var ozel := {}                   # slot -> bayrak / sancak / kral puanı
var olum := {}                   # slot -> ölme sayısı
var sonuc := {}

# bayrak: takım -> {d: 0 yerinde 1 taşınıyor 2 yerde, kim, p, don, n: düğüm}
var bayrak: Array = []
var _ilk := -1
# kral
var krallar := [-1, -1]
var tur_kill := [0, 0]
var aktif := 0                   # puan veren taht
var sonraki := 0
var degis := INF                 # tahtın yer değiştireceği an
var _pf := [0.0, 0.0]            # sunucu: küsuratlı puan
var _tac_t := [0.0, 0.0]         # düşen tacın yeniden takılacağı an
var _isik: MeshInstance3D
var _uyari := false
var _firla_t := {}
var tahtta := -1                 # şu an tahtı işleten takım (-1 yok, 2 çekişmeli)
var kalkan := {}                 # slot -> kral kalkanının bitişi
var kral_hazir := {}             # slot -> [kalkan, çağrı] hazır olacağı an
# kale
var ilerleme := 0.0              # sancağın alınma süresi (sn)
var halka := [0, 0]              # halkadaki saldıran, savunan
var hak := 0                     # saldıranların kalan yeniden doğma hakkı
var kayit: Array = []            # tur sonuçları [saldıran takım, alındı mı, süre, ilerleme]
var barikat := {}                # slot -> kalan barikat
var _bar_t := {}                 # sunucu: slot -> sonraki barikatın geleceği an
# botlara karşı
var dalga := 0
var dalga_bas := -1.0            # sonraki dalganın başlayacağı an, dalga sürerken -1
var kalan := 0                   # bu dalgada daha doğacak düşman
var sag := 0                     # sahadaki düşman (ekran için)

var _rng := RandomNumberGenerator.new()
var _tick := 0.0
var _hp_t := 0.0
var _coz := false                # tur başında donmuş oyuncular çözülecek mi
var _next := INF                 # sunucu: sonraki tur anı
var _tac := {}
var _halka: MeshInstance3D
var _bot := {}                   # slot -> {gorev, yol, t}
var _duvarlar: Array = []


func setup(g: Node, k: String, seed_: int) -> void:
	game = g
	kind = k
	K = Db.TAKIM[k]
	yer = game.world.yer
	_rng.seed = seed_ + 5
	var L: float = game.world.limit
	game.s_zone(-1, center, L, center, L, 1e9, 1e9, 0.0)
	if kind == "bayrak":
		for tm in 2:
			var n := _bayrak_dugum(tm)
			game.add_child(n)
			bayrak.append({d = 0, kim = -1, p = _yer3(yer.bayrak[tm]), don = 0.0, n = n})
			n.position = bayrak[tm].p + Vector3(0, 0.3, 0)
	elif kind == "kral":
		_halka = _yerdeki_halka(yer.taht[0], K.taht_r)
		_isik = game.fx.beam(Color("ffc93c"), 60.0, 0.8)
		game.add_child(_isik)
		_isik.position = _yer3(yer.taht[0]) + Vector3(0, 30, 0)
		for p: Vector2 in yer.get("firlat", []):
			_ruzgar_tasi(p)
	elif kind == "kale":
		_halka = _yerdeki_halka(yer.sancak, yer.sancak_r)
		var n := _bayrak_dugum(0)
		game.add_child(n)
		n.position = _yer3(yer.sancak) + Vector3(0, 0.3, 0)
		_halka.set_meta("sancak", n)


## Arayüz kurulduktan sonra: takım işaretleri ve ilk donanım.
func hazirla() -> void:
	for f in game.fighters:
		setler[f.slot] = Db.SET_VARSAYILAN if not f.is_bot else (f.slot * 7 + 3) % Db.SETLER.size()
		_isaretle(f)
		_donat(f)
	if kind == "kral":
		game.hud.msg("Kralın ışıklı tahtta dursun, puan toplayın. Karşı kralı düşürmek +%d." % int(K.odul), Ayar.C_TEXT)


func _yer3(p: Vector2) -> Vector3:
	return Vector3(p.x, game.world.height(p.x, p.y) + 0.1, p.y)


## Yeteneksiz, tek silahlı mod mu? (mode_awp.gd)
func sade() -> bool:
	return false


func tekli() -> bool:
	return false


func spots(n: int, _seed: int) -> Array:
	var c := [0, 0]
	var out: Array = []
	for i in n:
		var tm: int = game.cfg.list[i].get("takim", i % 2)
		out.append(_yer3(_baslangic(tm, c[tm])))
		c[tm] += 1
	return out


func _yerler(tm: int) -> Array:
	match kind:
		"kale":
			return yer.savunan if tm == savunan() else yer.saldiran
		"botlar":
			return yer.dogma if tm == 0 else yer.dalga
	return yer.dogma[tm]


func _baslangic(tm: int, i: int) -> Vector2:
	var l := _yerler(tm)
	var p: Vector2 = l[i % l.size()]
	if i >= l.size():
		p += Vector2.from_angle(i * 2.4) * 1.6
	return p


func bakis(f: Node, p: Vector3) -> float:
	var h := center
	if kind == "kale":
		h = yer.sancak if f.takim != savunan() else Vector2(0, 40)
	elif kind == "botlar" and f.takim == 0:
		h = Vector2(p.x, p.z) * 3.0
	return atan2(p.x - h.x, p.z - h.y)


## Eksik takım mı? Eksik olan daha çabuk doğar ve daha zırhlı başlar.
func eksik(tm: int) -> bool:
	return kind != "botlar" and takim(tm).size() < takim(1 - tm).size()


func savunan() -> int:
	return tur % 2


func takim(tm: int, canli: bool = false) -> Array:
	return game.fighters.filter(func(f): return f.takim == tm and (f.alive or not canli))


# ------------------------------------------------------------- görüntüler ---

func _kutu(par: Node3D, p: Vector3, s: Vector3, c: Color, e: float = 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = s
	m.mesh = b
	m.material_override = A.color(c, e)
	m.position = p
	par.add_child(m)
	return m


func _bayrak_dugum(tm: int) -> Node3D:
	var n := Node3D.new()
	_kutu(n, Vector3(0, 1.3, 0), Vector3(0.09, 2.6, 0.09), Color("8a6242"))
	for i in 4:
		_kutu(n, Vector3(0.18 + i * 0.27, 2.15 + sin(i * 1.4) * 0.04, 0), Vector3(0.28, 0.78, 0.06), RENK[tm].darkened(0.08 * (i % 2)), 0.25)
	_kutu(n, Vector3(0, 2.66, 0), Vector3(0.18, 0.18, 0.18), Color("ffc04a"), 0.4)
	return n


func _sancak_renk(n: Node3D, c: Color) -> void:
	for i in range(1, 5):
		n.get_child(i).material_override = A.color(c.darkened(0.08 * (i % 2)), 0.25)


func _yerdeki_halka(p: Vector2, r: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = r - 0.14
	t.outer_radius = r + 0.14
	t.rings = 48
	t.ring_segments = 4
	m.mesh = t
	m.material_override = A.color(Color("f3ead2"), 0.8)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.add_child(m)
	m.position = _yer3(p)
	return m


## Boyundaki takım atkısı ve isim rengi. Karakter her doğuşta değiştiği için yeniden takılır.
func _isaretle(f: Node) -> void:
	var c: Color = RENK[f.takim]
	_kutu(f.rig.torso, Vector3(0, 0.5, 0), Vector3(0.5, 0.11, 0.42), c, 0.2)
	_kutu(f.rig.torso, Vector3(0.12, 0.33, 0.23), Vector3(0.13, 0.3, 0.05), c, 0.2)
	if f.tag:
		f.tag.modulate = c.lightened(0.35)
		f.tag.visible = f.takim == game.me.takim
	if krallar[f.takim] == f.slot:
		_tac_tak(f)


# ---------------------------------------------------------------- donanım ---

func _donat(f: Node) -> void:
	var it: Array
	f.armor = 0.0
	if kind == "botlar":
		if f.takim == 1:
			it = _haydut_silahi(f.slot)
		else:
			it = Db.BOTLAR_ILK
			f.armor = 25.0
	else:
		it = Db.SETLER[setler.get(f.slot, 0)].esya
		f.armor = Db.SET_ZIRH * (2.0 if eksik(f.takim) else 1.0)
		if kind == "kale" and f.takim == savunan():
			f.armor = K.savunan_zirh
		if kral_mi(f):
			_kral_can(f)
	if f.local:
		f.guns = [null, null]
		f.gren = {el = 0, molotof = 0, sisb = 0}
		f.heals = {sargi = 0, ilkyardim = 0}
		f.cur = 2
		f.reload_t = 0.0
		f.add_items(it)


func _haydut_silahi(s: int) -> Array:
	var l: Array = Db.HAYDUT[clampi(dalga - 1, 0, Db.HAYDUT.size() - 1)]
	return [l[(s * 7 + dalga * 3) % l.size()]]


func c_set(slot: int, i: int) -> void:
	if i >= 0 and i < Db.SETLER.size() and kind != "botlar":
		Net.to_all("s_md", ["s_set", [slot, i]])


func s_set(slot: int, i: int) -> void:
	setler[slot] = i
	var f: Node = game.by_slot[slot]
	# başlamadan önce seçen hemen kuşanır
	if f.alive and (f.frozen or hazirlik()):
		_donat(f)


# ------------------------------------------------------------------- akış ---

func s_go() -> void:
	game.started = true
	game.t = 0.0
	if kind in ["kral", "kale", "botlar"]:
		game.hud.big(K.ad.to_upper(), 1.6)
		if game.server:
			_tur_baslat(0, GO)
	else:
		game._count("BAŞLA!")


func hazirlik() -> bool:
	return kind == "kale" and game.t < bas + _hazirlik_sure() and not bitti


func _hazirlik_sure() -> float:
	return K.hazirlik


func _tur_baslat(i: int, t0: float) -> void:
	var kr := [-1, -1]
	if kind == "kral":
		for tm in 2:
			var l := takim(tm)
			var f: Node = l[_rng.randi() % l.size()]
			f.set_meta("kral_oldu", 1)
			kr[tm] = f.slot
	var h := ceili(takim(1 - i % 2).size() * K.get("hak", 0.0))
	if kind == "botlar":
		h = K.can + takim(0).size()
	Net.to_all("s_md", ["s_tur", [i, kr, t0, h, _rng.randi()]])
	if kind == "kral":
		Net.to_all("s_md", ["s_yer", [0, 1 + _rng.randi() % 2, t0 + K.yer_sure]])


func s_tur(i: int, kr: Array, t0: float, h: int, sd: int) -> void:
	tur = i
	bas = t0
	krallar = kr
	bitti = false
	hak = h
	ilerleme = 0.0
	halka = [0, 0]
	tur_kill = [0, 0]
	tahtta = -1
	kalkan = {}
	kral_hazir = {}
	dogus = {}
	barikat = {}
	_bar_t = {}
	game.cam_ctl.kur_birak()
	_bot = {}
	for id in game.walls.keys():
		game.s_wall_gone(id)
	var L: float = game.world.limit
	game.s_zone(-1, center, L, center, L, 1e9, 1e9, 0.0)
	var r := RandomNumberGenerator.new()
	r.seed = sd
	var c := [0, 0]
	for f in game.fighters:
		var tm: int = f.takim
		if kind == "botlar" and tm == 1:
			# haydutlar dalga gelene kadar sahada değil
			if f.alive:
				f.die()
				f.rig.visible = false
			continue
		var p := _yer3(_baslangic(tm, c[tm]))
		if krallar[tm] == f.slot:
			p = _yer3(yer.kral[tm])
		else:
			c[tm] += 1
		f.revive(r.randi() % Db.CHAR_COUNT, p, 0.0)
		f.yaw = bakis(f, p)
		f.frozen = true
		_isaretle(f)
		_donat(f)
		if kind == "kale" and tm == savunan():
			barikat[f.slot] = K.barikat
	_coz = true
	var me: Node = game.me
	game.cam_ctl.target = me
	game.cam_ctl.jump_to(me.yaw)
	if kind == "kral":
		game.hud.big(Db.KRAL_HARITA[game.world.harita].ad.to_upper(), 1.6)
		for tm in 2:
			var f: Node = game.by_slot[krallar[tm]]
			game.hud.msg("%s kralı: %s" % [AD[tm], f.ad + (" (sen!)" if f == me else "")], RENK[tm].lightened(0.2))
	elif kind == "kale":
		var s: bool = me.takim == savunan()
		game.hud.big("SAVUN!" if s else "SALDIR!", 1.6)
		game.hud.msg("Hazırlık: %s ile barikat kur." % Ayar.key_name("al") if s else "Savunma hazırlanıyor, kampta bekle.", Ayar.C_TEXT)
		_sancak_renk(_halka.get_meta("sancak"), RENK[savunan()])
	if game.log_on:
		print("%.1f TUR %d krallar %s hak %d" % [game.t, i, str(krallar), hak])


## Sunucu: ölen için yeniden doğma zamanı ve modun kuralı.
func oldu(f: Node, o: Node, how: String) -> void:
	if o and o != f:
		tur_kill[o.takim] += 1
	var w := -1.0
	match kind:
		"bayrak":
			w = K.dogma
		"kral":
			if krallar[f.takim] == f.slot:
				var vur: int = o.slot if o and o != f else -1
				if vur >= 0:
					_pf[1 - f.takim] += K.odul
				Net.to_all("s_md", ["s_dustu", [f.takim, vur, [mini(int(_pf[0]), K.hedef), mini(int(_pf[1]), K.hedef)]]])
				_kral_bitti()
				if game.over:
					return
			w = K.dogma
		"kale":
			if f.takim == savunan():
				w = K.dogma_savunan
			elif hak > 0:
				hak -= 1
				w = K.dogma_saldiran
		"botlar":
			if f.takim == 0 and hak > 0:
				hak -= 1
				w = K.dogma
			elif f.takim == 1 and _rng.randf() < K.dusurme:
				game._add_bag(Vector3(f.global_position.x, game._floor_y(f.global_position), f.global_position.z), 2, [["mermi", "sargi", "mermi", "el"][_rng.randi() % 4]])
	if w > 0.0 and eksik(f.takim):
		w *= 0.6
	Net.to_all("s_md", ["s_oldu", [f.slot, game.t + w if w >= 0.0 else -1.0, hak]])
	if game.log_on:
		print("  %s %s" % [kind, how])


func s_oldu(slot: int, tt: float, h: int) -> void:
	hak = h
	olum[slot] = olum.get(slot, 0) + 1
	if tt > 0.0:
		dogus[slot] = tt
	kor.erase(slot)


func s_puan(slot: int, n: int) -> void:
	ozel[slot] = ozel.get(slot, 0) + n


## Hasar süzgeci: takım arkadaşı, doğuş koruması, hazırlık.
func hasar(f: Node, dmg: float, by: int, _how: String) -> float:
	var o: Node = game.by_slot.get(by)
	if o and o != f and o.takim == f.takim:
		return 0.0
	if game.t < kor.get(f.slot, 0.0) or bitti or hazirlik():
		return 0.0
	if kind == "kral":
		if game.t < kalkan.get(f.slot, 0.0):
			dmg *= 1.0 - K.kalkan_azalt
		if o and o != f and kral_yaninda(o):
			dmg *= K.aura_hasar
	if kind == "botlar" and o and o.takim == 1:
		return dmg * K.haydut_hasar[game.cfg.get("level", 1)]
	return dmg


## Ateş eden doğuş korumasını bırakır.
func ates_etti(slot: int) -> void:
	if kor.has(slot) and game.t < kor[slot] - 0.2:
		kor.erase(slot)
		Net.to_all("s_md", ["s_kor", [slot]])


func s_kor(slot: int) -> void:
	kor.erase(slot)
	game.by_slot[slot].rig.glow(Color(0, 0, 0, 0))


func speed_k(f: Node) -> float:
	if kind == "bayrak" and tasidigi(f.slot) >= 0:
		return K.tasiyan_hiz
	if kind == "botlar" and f.takim == 1:
		return 0.94
	return 1.0


func tasidigi(slot: int) -> int:
	for tm in bayrak.size():
		if bayrak[tm].d == 1 and bayrak[tm].kim == slot:
			return tm
	return -1


func server(dt: float) -> void:
	if game.over:
		return
	_tick += dt
	if _tick < 0.1:
		return
	var step := _tick
	_tick = 0.0
	var t: float = game.t
	# yeniden doğma
	if not bitti:
		for s in dogus.keys():
			if t >= dogus[s]:
				dogus.erase(s)
				_dogur(game.by_slot[s])
	# koruma bitişi
	for s in kor.keys():
		if t >= kor[s]:
			kor.erase(s)
			Net.to_all("s_md", ["s_kor", [s]])
	if bitti and t >= _next:
		_next = INF
		_tur_baslat(tur + 1, t + K.get("ara", 4.0))
		return
	call("_srv_" + kind, t, step)


func _dogur(f: Node, yaninda: bool = false) -> void:
	var l: Array = _yerler(f.takim)
	if yaninda and krallar[f.takim] >= 0:
		var kf: Node = game.by_slot[krallar[f.takim]]
		if kf.alive:
			l = []
			for i in 14:
				var q := Vector2(kf.global_position.x, kf.global_position.z) + Vector2.from_angle(TAU * i / 14.0) * _rng.randf_range(4.0, 9.0)
				if game.world.free_at(q.x, q.y, 0.8) and game.nav.reachable(Vector3(q.x, 0, q.y), 1.0) and q.length() < game.world.limit - 2.0:
					l.append(q)
			if l.is_empty():
				l = _yerler(f.takim)
	var best: Vector2 = l[0]
	var bv := -INF
	for q: Vector2 in l:
		var v := _rng.randf() * 4.0
		for o in game.fighters:
			if o == f or not o.alive:
				continue
			var d := Vector2(o.global_position.x, o.global_position.z).distance_to(q)
			if d < 1.6:
				v -= 20.0
			elif o.takim != f.takim and d < 30.0:
				v -= (30.0 - d) * 0.6
		if v > bv:
			bv = v
			best = q
	if kind == "botlar" and f.takim == 1:
		best += Vector2.from_angle(_rng.randf() * TAU) * _rng.randf() * 5.0
	Net.to_all("s_md", ["s_dog", [f.slot, _rng.randi() % Db.CHAR_COUNT, _yer3(best), dalga]])


func s_dog(slot: int, c: int, p: Vector3, d: int) -> void:
	var f: Node = game.by_slot[slot]
	dalga = d
	dogus.erase(slot)
	f.revive(c, p, 0.0)
	f.yaw = bakis(f, p)
	f.rig.visible = true
	_isaretle(f)
	_donat(f)
	_bot.erase(slot)
	if kind == "botlar" and f.takim == 1:
		var reis: bool = f.has_meta("reis")
		f.max_hp = K.haydut_can[mini(dalga - 1, K.haydut_can.size() - 1)] * (3.2 if reis else 1.0)
		f.hp = f.max_hp
		f.rig.scale = Vector3.ONE * (1.25 if reis else 1.0)
	else:
		kor[slot] = game.t + Db.DOGUS_KORUMA
		f.rig.glow(Color(0.9, 0.95, 1.0, 0.8))
		game.fx.ring(p, 1.2, false)
	Sfx.at("buyu", p, -4.0, 1.2)
	if f.has_meta("bot"):
		f.get_meta("bot").sifirla()
	if f == game.me:
		game.hud._dead = {}
		game.cam_ctl.target = f
		game.cam_ctl.jump_to(f.yaw)
		game.hud.warp()


func _physics_process(_dt: float) -> void:
	if not game.started:
		return
	var t: float = game.t
	if _coz and t >= bas:
		_coz = false
		for f in game.fighters:
			if f.alive:
				f.frozen = false
		if not hazirlik():
			game.hud.big("BAŞLA!", 1.0)
			Sfx.ui("yaris_iyi", -3.0, 1.2)
	# hazırlıkta saldıranlar kamptan çıkamaz
	if hazirlik():
		for f in game.fighters:
			if f.local and f.alive and f.takim != savunan() and f.position.z < K.kamp_z:
				f.position.z = K.kamp_z
				f.velocity.z = 0.0
	if kind == "kral":
		_firlat()
		# sıradaki tahtın haberi
		if not _uyari and not bitti and t > degis - K.yer_uyari:
			_uyari = true
			game.hud.msg("%d saniye sonra taht: %s" % [int(K.yer_uyari), taht_ad(sonraki)], Color("ffc93c"))
			Sfx.ui("uyari", -8.0, 1.2)
	# taşınan bayrak
	for tm in bayrak.size():
		var b: Dictionary = bayrak[tm]
		if b.d == 1:
			var f: Node = game.by_slot[b.kim]
			b.p = f.global_position
			b.n.position = f.rig.position + Basis(Vector3.UP, f.yaw) * Vector3(0, 0.35, 0.32)
			b.n.rotation = Vector3(0.3, f.yaw, 0)


# ----------------------------------------------------------------- bayrak ---

func _srv_bayrak(t: float, _step: float) -> void:
	for tm in 2:
		var b: Dictionary = bayrak[tm]
		if b.d == 1:
			var f: Node = game.by_slot[b.kim]
			if not f.alive:
				var p: Vector3 = f.global_position
				p.y = game._floor_y(p)
				if Vector2(p.x, p.z).length() > game.world.limit - 1.0 or p.y < game.world.water_y - 0.5:
					Net.to_all("s_md", ["s_bayrak", [tm, 0, -1, Vector3.ZERO]])
				else:
					Net.to_all("s_md", ["s_bayrak", [tm, 2, b.kim, p]])
				continue
			# kendi bayrağı yerindeyken üsse getirdi
			var ev: Vector3 = _yer3(yer.bayrak[f.takim])
			if bayrak[f.takim].d == 0 and _yakin(f.global_position, ev, K.birakma):
				Net.to_all("s_md", ["s_skor", [f.slot, tm]])
				if puan[f.takim] >= K.hedef:
					_bitir(f.takim)
					return
			continue
		if b.d == 2 and t >= b.don:
			Net.to_all("s_md", ["s_bayrak", [tm, 0, -1, Vector3.ZERO]])
			continue
		for f in game.fighters:
			if not f.alive or f.frozen or not _yakin(f.global_position, b.p, K.alma):
				continue
			if f.takim == tm:
				if b.d == 2:
					Net.to_all("s_md", ["s_bayrak", [tm, 0, f.slot, Vector3.ZERO]])
					break
			elif t >= kor.get(f.slot, 0.0):
				Net.to_all("s_md", ["s_bayrak", [tm, 1, f.slot, Vector3.ZERO]])
				break
	if t >= GO + K.sure:
		_bitir(0 if puan[0] > puan[1] else (1 if puan[1] > puan[0] else _ilk))


func _yakin(a: Vector3, b: Vector3, r: float) -> bool:
	return Vector2(a.x - b.x, a.z - b.z).length() < r and absf(a.y - b.y) < 2.2


func s_bayrak(tm: int, d: int, kim: int, p: Vector3) -> void:
	var b: Dictionary = bayrak[tm]
	var f: Node = game.by_slot.get(kim)
	b.d = d
	b.kim = kim if d == 1 else -1
	var benim: bool = game.me.takim == tm
	match d:
		0:
			b.p = _yer3(yer.bayrak[tm])
			b.n.position = b.p + Vector3(0, 0.3, 0)
			b.n.rotation = Vector3.ZERO
			game.hud.msg("%s bayrağı üssüne döndü." % AD[tm], RENK[tm].lightened(0.2))
			Sfx.ui("sifa", -6.0)
		1:
			game.hud.msg("%s, %s bayrağını aldı!" % [f.ad, AD[tm].to_lower()], RENK[f.takim].lightened(0.2))
			if f == game.me:
				game.hud.big("ÜSSE GÖTÜR!", 1.2)
			Sfx.ui("uyari" if benim else "al", -3.0)
		2:
			b.p = p
			b.don = game.t + K.donus
			b.n.position = p
			b.n.rotation = Vector3(0, 0, 0.35)
			game.hud.msg("%s bayrağı yere düştü." % AD[tm], RENK[tm].lightened(0.2))
	if game.log_on:
		print("%.1f BAYRAK %s %s %s" % [game.t, AD[tm], ["yerinde", "alindi", "dustu"][d], f.ad if f else ""])


func s_skor(slot: int, tm: int) -> void:
	var f: Node = game.by_slot[slot]
	puan[f.takim] += 1
	ozel[slot] = ozel.get(slot, 0) + 1
	if _ilk < 0:
		_ilk = f.takim
	var b: Dictionary = bayrak[tm]
	b.d = 0
	b.kim = -1
	b.p = _yer3(yer.bayrak[tm])
	b.n.position = b.p + Vector3(0, 0.3, 0)
	b.n.rotation = Vector3.ZERO
	game.hud.big("%s  %d - %d" % [AD[f.takim].to_upper(), puan[0], puan[1]], 2.0)
	game.hud.msg("%s bayrağı getirdi!" % f.ad, RENK[f.takim].lightened(0.2))
	Sfx.ui("kazandin", -8.0, 1.2)
	if game.log_on:
		print("%.1f SKOR %s %d-%d (%s)" % [game.t, AD[f.takim], puan[0], puan[1], f.ad])


# ------------------------------------------------------------------- kral ---

func _srv_kral(t: float, step: float) -> void:
	if bitti or t < bas:
		return
	_hp_t += step
	if _hp_t >= 1.0:
		_hp_t = 0.0
		# kralın yanındakiler yavaş yavaş iyileşir
		for f in game.fighters:
			if f.alive and f.hp < f.max_hp and kral_yaninda(f):
				f.hp = minf(f.hp + (K.kral_iyi if kral_mi(f) else K.aura_can), f.max_hp)
				Net.to_all("s_hp", [f.slot, f.hp, f.armor, -1, 0.0, false, "sifa"])
	# düşen tacı sıradaki takar: önce az kral olmuşlar
	for tm in 2:
		if krallar[tm] < 0 and t >= _tac_t[tm]:
			var l: Array = takim(tm, true)
			if not l.is_empty():
				l.shuffle()
				l.sort_custom(func(a, b): return a.get_meta("kral_oldu", 0) < b.get_meta("kral_oldu", 0))
				l[0].set_meta("kral_oldu", l[0].get_meta("kral_oldu", 0) + 1)
				Net.to_all("s_md", ["s_tac", [tm, l[0].slot]])
	# taht yer değiştirir
	if t >= degis:
		var sira: Array = [0, 1, 2].filter(func(i): return i != sonraki)
		Net.to_all("s_md", ["s_yer", [sonraki, sira[_rng.randi() % 2], degis + K.yer_sure]])
	# puan: kral açık tahtın halkasındayken işler
	var c: Vector2 = yer.taht[aktif]
	var n := [0, 0]
	var kr := [false, false]
	for f in game.fighters:
		if f.alive and halkada(f, c):
			n[f.takim] += 1
			if kral_mi(f):
				kr[f.takim] = true
	var kim := -1
	if kr[0] and kr[1]:
		kim = 2
	else:
		for tm in 2:
			if kr[tm]:
				if n[1 - tm] == 0:
					kim = tm
					_pf[tm] += K.taht_puan * step
				elif n[tm] > n[1 - tm]:
					kim = tm
					_pf[tm] += K.cekisme_puan * step
				else:
					kim = 2
	var y := [mini(int(_pf[0]), K.hedef), mini(int(_pf[1]), K.hedef)]
	if kim != tahtta or y != puan:
		Net.to_all("s_md", ["s_taht", [y, kim]])
	_kral_bitti()


func _kral_bitti() -> void:
	if bitti or game.over:
		return
	for tm in 2:
		if puan[tm] >= K.hedef:
			_bitir(tm)
			return
	if game.t >= bas + K.sure:
		var w := -1
		if puan[0] != puan[1]:
			w = 0 if puan[0] > puan[1] else 1
		elif tur_kill[0] != tur_kill[1]:
			w = 0 if tur_kill[0] > tur_kill[1] else 1
		_bitir(w)


func halkada(f: Node, c: Vector2) -> bool:
	return Vector2(f.global_position.x, f.global_position.z).distance_to(c) < K.taht_r and absf(f.global_position.y - game.world.height(c.x, c.y)) < 3.0


func s_taht(y: Array, kim: int) -> void:
	if kim != tahtta and kim in [0, 1]:
		game.hud.msg("%s kralı tahtta, puan topluyor!" % AD[kim], RENK[kim].lightened(0.2))
		Sfx.ui("uyari", -6.0)
	puan = y
	tahtta = kim
	_halka.material_override = A.color(RENK[kim] if kim in [0, 1] else (Color("ffc04a") if kim == 2 else Color("f3ead2")), 0.9)


## Açık taht, sıradaki taht ve değişme anı.
func s_yer(a: int, b: int, tt: float) -> void:
	var ilk := degis == INF
	aktif = a
	sonraki = b
	degis = tt
	var p := _yer3(yer.taht[a])
	_halka.position = p
	_isik.position = Vector3(p.x, p.y + 30.0, p.z)
	_uyari = false
	if not ilk:
		game.hud.big(taht_ad(a).to_upper(), 1.6)
		game.hud.msg("Açık taht değişti. Kral oraya!", Color("ffc93c"))
		game.fx.ring(p, K.taht_r, true)
	if game.log_on:
		print("%.1f TAHT %d sonra %d skor %s" % [game.t, a, b, str(puan)])


func taht_ad(i: int) -> String:
	return Db.KRAL_HARITA[game.world.harita].taht[i]


## Kral düştü: vuran takım puan alır, taç kısa süre sonra başkasına geçer.
func s_dustu(tm: int, o: int, y: Array) -> void:
	puan = y
	krallar[tm] = -1
	_tac_t[tm] = game.t + K.tac_sure
	var kim: Node = game.by_slot.get(o)
	if kim:
		ozel[o] = ozel.get(o, 0) + 1
		game.hud.big("%s KRALI DÜŞTÜ  +%d" % [AD[tm].to_upper(), int(K.odul)], 1.8)
		game.hud.msg("%s kralı düşürdü!" % kim.ad, RENK[1 - tm].lightened(0.2))
	Sfx.ui("kazandin", -8.0, 1.2 if tm != game.me.takim else 0.8)
	if game.log_on:
		print("%.1f KRAL DUSTU %s skor %s" % [game.t, AD[tm], str(puan)])


func s_tac(tm: int, slot: int) -> void:
	krallar[tm] = slot
	var f: Node = game.by_slot[slot]
	kral_hazir.erase(slot)
	_tac_tak(f)
	_kral_can(f)
	game.fx.ring(f.global_position, 1.6, true)
	_bot.erase(slot)
	if f == game.me:
		game.hud.big("TAÇ SENDE!", 1.8)
		Sfx.ui("yaris_iyi", -3.0, 1.2)
	game.hud.msg("%s kralı: %s" % [AD[tm], f.ad + (" (sen!)" if f == game.me else "")], RENK[tm].lightened(0.2))
	if game.log_on:
		print("%.1f TAC %s %s" % [game.t, AD[tm], f.ad])


## Kralın canı karşı takımın kalabalığına göre: 5 kişiye karşı 450. Eksik takımınki daha çok.
func _kral_can(f: Node) -> void:
	var ben: int = takim(f.takim).size()
	var on: int = takim(1 - f.takim).size()
	f.max_hp = K.kral_can + K.kral_can_kisi * on + K.kral_eksik * clampi(on - ben, 0, 2)
	f.hp = f.max_hp
	f.armor = maxf(f.armor, K.kral_zirh)


func _tac_tak(f: Node) -> void:
	for i in 5:
		var a := TAU * i / 5.0
		_kutu(f.rig.head, Vector3(cos(a) * 0.17, 0.62, sin(a) * 0.17), Vector3(0.08, 0.2, 0.08), Color("ffc93c"), 0.6)
	_kutu(f.rig.head, Vector3(0, 0.55, 0), Vector3(0.42, 0.08, 0.42), Color("ffc93c"), 0.6)


## Yerdeki rüzgâr taşı: üstüne basanı havaya fırlatır.
func _ruzgar_tasi(p: Vector2) -> void:
	var n := Node3D.new()
	game.add_child(n)
	n.position = _yer3(p) - Vector3(0, 0.1, 0)
	_kutu(n, Vector3(0, 0.03, 0), Vector3(2.3, 0.16, 2.3), Color("8f98a3"))
	_kutu(n, Vector3(0, 0.09, 0), Vector3(1.7, 0.12, 1.7), Color("7fe0ff"), 0.9)
	var h: Node3D = game.fx.beam(Color("7fe0ff"), 7.0, 0.95)
	n.add_child(h)


func _firlat() -> void:
	for f in game.fighters:
		if not f.local or f.is_bot or not f.alive or f.frozen or f.mode != Rig.Mode.GROUND or not f.is_on_floor() or game.t < _firla_t.get(f.slot, 0.0):
			continue
		for p: Vector2 in yer.get("firlat", []):
			if _yakin(f.global_position, _yer3(p), 1.15):
				_firla_t[f.slot] = game.t + 0.6
				f.velocity.y = K.firlat
				f.position.y += 0.05
				f._was_floor = false
				f.rig.squash(-0.4)
				Sfx.at("atilma", f.global_position, 0.0, 0.6)


func s_tur_bitti(w: int, how: String, deger: float) -> void:
	bitti = true
	dogus = {}
	var s := 1 - savunan()
	kayit.append([s, how == "alindi", deger, ilerleme])
	if how == "alindi":
		puan[s] += 1
	game.hud.big("KALE DÜŞTÜ!" if how == "alindi" else "KALE DAYANDI!", 2.4)
	game.hud.msg("%s: %s" % [AD[s], "%d saniyede aldı" % int(deger) if how == "alindi" else "ilerleme yüzde %d" % int(ilerleme / K.alma * 100.0)], RENK[s].lightened(0.2))
	Sfx.ui("kazandin", -6.0, 1.0)
	if game.log_on:
		print("%.1f TUR BITTI %s %s %.0f ilerleme %.0f skor %s kill %s duvar %d" % [game.t, AD[w], how, deger, ilerleme, str(puan), str(tur_kill), game.walls.size()])


func kral_mi(f: Node) -> bool:
	return kind == "kral" and krallar[f.takim] == f.slot


func kral_yaninda(f: Node) -> bool:
	if krallar[f.takim] < 0:
		return false
	var kf: Node = game.by_slot[krallar[f.takim]]
	return kf.alive and kf.global_position.distance_to(f.global_position) < K.aura_r


## Kralın iki gücü. Q Kalkan: yanındakiler 5 sn yarı hasar alır. E Çağrı: ölenler hemen yanında doğar.
func kral_yetenek(f: Node, second: bool) -> void:
	var i := 1 if second else 0
	if not f.alive or f.frozen or bitti or game.t < bas or game.t < kral_hazir.get(f.slot, [0.0, 0.0])[i]:
		if f.mine:
			Sfx.ui("bos", -6.0, 0.6)
		return
	game.up(f, "c_md", ["c_kral", [i]])


func c_kral(slot: int, i: int) -> void:
	var f: Node = game.by_slot[slot]
	if not kral_mi(f) or not f.alive or bitti or not i in [0, 1] or game.t < kral_hazir.get(slot, [0.0, 0.0])[i]:
		return
	var l: Array = []
	if i == 0:
		for o in takim(f.takim, true):
			if o.global_position.distance_to(f.global_position) < K.kalkan_r:
				l.append(o.slot)
	else:
		for s in dogus.keys():
			if game.by_slot[s].takim == f.takim:
				l.append(s)
		if l.is_empty():
			return
	Net.to_all("s_md", ["s_kral", [slot, i, l]])
	if i == 1:
		for s in l:
			_dogur(game.by_slot[s], true)


func s_kral(slot: int, i: int, l: Array) -> void:
	var f: Node = game.by_slot[slot]
	var h: Array = kral_hazir.get(slot, [0.0, 0.0]).duplicate()
	h[i] = game.t + (K.kalkan_bekleme if i == 0 else K.cagri_bekleme)
	kral_hazir[slot] = h
	game.fx.ring(f.global_position, 1.4, i == 1)
	Sfx.at("kabuk" if i == 0 else "buyu", f.global_position, 2.0, 0.9)
	if i == 0:
		for s in l:
			kalkan[s] = game.t + K.kalkan_sure
			game.by_slot[s].start_eff("zirh", K.kalkan_sure)
			game.by_slot[s].rig.glow(Color(1.0, 0.8, 0.25, 1.0))
	if f.takim == game.me.takim:
		game.hud.msg("Kral %s" % ("kalkan açtı: yarı hasar!" if i == 0 else "takımı yanına çağırdı!"), Color("ffc93c"))
	if game.log_on:
		print("%.1f KRALGUC %s %s %d" % [game.t, f.ad, ["kalkan", "cagri"][i], l.size()])


func kral_ekran(h: Node, S: Vector2) -> void:
	var me: Node = game.me
	var hz: Array = kral_hazir.get(me.slot, [0.0, 0.0])
	var bk := [K.kalkan_bekleme, K.cagri_bekleme]
	var x := 28.0
	var y := S.y - 88.0
	var nh: int = me.heals.sargi + me.heals.ilkyardim
	for i in 3:
		var kal: float = maxf(hz[i] - game.t, 0.0) if i < 2 else 0.0
		var var_: bool = i < 2 or nh > 0
		var a := 0.92 if kal <= 0.0 and var_ else 0.35
		h._icon(["s_y_kabuk", "s_y_zipla", "s_e_ilkyardim"][i], Rect2(x, y, 46, 46), a)
		if kal > 0.0:
			h._t(Vector2(x + 23, y + 32), str(ceili(kal)), 22, Color(1, 1, 1, 0.85), 1, true)
			h.draw.draw_rect(Rect2(x, y + 49, 46.0 * (1.0 - kal / bk[i]), 2), Color(1, 1, 1, 0.6))
		h._t(Vector2(x + 23, y + 70), "%s %s" % [Ayar.key_name(["yetenek", "yetenek2", "iyiles"][i]), ["Kalkan", "Çağrı", "Can"][i]], 14, Color(1, 1, 1, 0.8), 1)
		x += 78.0


# ------------------------------------------------------------------- kale ---

func _srv_kale(t: float, step: float) -> void:
	if bitti:
		return
	# savunanın duvar hakkı süreyle dolar
	for f in takim(savunan(), true):
		var n: int = barikat.get(f.slot, 0)
		if n >= K.barikat:
			_bar_t.erase(f.slot)
		elif not _bar_t.has(f.slot):
			_bar_t[f.slot] = t + K.barikat_dol
		elif t >= _bar_t[f.slot]:
			_bar_t.erase(f.slot)
			Net.to_all("s_md", ["s_bar", [f.slot, n + 1]])
	if hazirlik():
		return
	var n := [0, 0]
	for f in game.fighters:
		if f.alive and _yakin(f.global_position, _yer3(yer.sancak), yer.sancak_r):
			n[1 if f.takim == savunan() else 0] += 1
	var p := ilerleme
	if n[0] > 0 and n[1] == 0:
		p = minf(p + step * minf(1.0 + 0.25 * (n[0] - 1), 1.75), K.alma)
	if n != halka or p != ilerleme:
		Net.to_all("s_md", ["s_halka", [p, n[0], n[1]]])
		if p > 0.0 and n[0] > 0 and n[1] == 0:
			for f in game.fighters:
				if f.alive and f.takim != savunan() and _yakin(f.global_position, _yer3(yer.sancak), yer.sancak_r):
					ozel[f.slot] = ozel.get(f.slot, 0.0) + step
	var gecen := t - bas - _hazirlik_sure()
	var canli: int = takim(1 - savunan(), true).size()
	var bekleyen := dogus.keys().any(func(s): return game.by_slot[s].takim != savunan())
	if p >= K.alma:
		_kale_turu("alindi", gecen)
	elif canli == 0 and hak <= 0 and not bekleyen:
		_kale_turu("hak bitti", gecen)
	elif gecen >= K.sure and n[0] == 0:
		_kale_turu("sure", gecen)


func s_halka(p: float, a: int, b: int) -> void:
	ilerleme = p
	halka = [a, b]
	var c := Color("f3ead2")
	if a > 0:
		c = Color("ffc04a") if b > 0 else RENK[1 - savunan()]
	_halka.material_override = A.color(c, 0.9)


func _kale_turu(how: String, gecen: float) -> void:
	Net.to_all("s_md", ["s_tur_bitti", [1 - savunan() if how == "alindi" else savunan(), how, gecen]])
	Net.to_all("s_md", ["s_ozel", [ozel]])
	if kayit.size() < 2:
		_next = game.t + 5.0
		return
	var a: Array = kayit[0]
	var b: Array = kayit[1]
	var w := -1
	if a[1] != b[1]:
		w = a[0] if a[1] else b[0]
	elif a[1]:
		w = a[0] if a[2] < b[2] - 0.5 else (b[0] if b[2] < a[2] - 0.5 else -1)
	elif absf(a[3] - b[3]) > 0.5:
		w = a[0] if a[3] > b[3] else b[0]
	_bitir(w)


func s_ozel(o: Dictionary) -> void:
	ozel = o


func s_bar(slot: int, n: int) -> void:
	barikat[slot] = n
	if slot == game.me.slot:
		Sfx.ui("al", -8.0, 1.2)


func c_barikat(slot: int, pos: Vector3, yaw: float) -> void:
	var f: Node = game.by_slot[slot]
	if kind != "kale" or f.takim != savunan() or barikat.get(slot, 0) <= 0 or not f.alive or pos.distance_to(f.global_position) > 6.0:
		return
	# çok duvar birikirse en eskisi gider
	var eski: Array = game.walls.keys().filter(func(id): return game.walls[id].get("kale", false))
	if eski.size() >= K.barikat_azami:
		eski.sort()
		Net.to_all("s_wall_gone", [eski[0]])
	Net.to_all("s_md", ["s_barikat", [slot, pos + Basis(Vector3.UP, yaw) * Vector3(0, 0, -Db.DUVAR_ILERI), yaw, game._new_id()]])


func s_barikat(slot: int, p: Vector3, yaw: float, id: int) -> void:
	barikat[slot] = barikat.get(slot, 1) - 1
	game._wall(p, yaw, id, K.barikat_can, 900.0)
	game.walls[id].takim = savunan()
	game.walls[id].kale = true


# ----------------------------------------------------------- botlara karşı ---

func _srv_botlar(t: float, _step: float) -> void:
	var biz: int = takim(0, true).size()
	if biz == 0 and t > GO + 1.0 and not dogus.keys().any(func(s): return game.by_slot[s].takim == 0):
		_bitir(1)
		return
	if dalga_bas < 0.0 and dalga == 0:
		Net.to_all("s_md", ["s_ara", [0, t + K.ilk_ara]])
		_canta_dagit()
	elif dalga_bas > 0.0:
		if t >= dalga_bas:
			var d := dalga + 1
			var ins: int = takim(0).size()
			var n := roundi((K.dalga_taban + d * K.dalga_artis) * (0.5 + 0.4 * ins))
			kalan = n
			for f in takim(1):
				f.remove_meta("reis")
			Net.to_all("s_md", ["s_dalga", [d, n]])
			if d % 4 == 0:
				takim(1)[0].set_meta("reis", true)
		return
	else:
		# sahada yer açıldıkça sıradaki haydut gelir
		var can: Array = takim(1, true)
		var azami := mini(takim(1).size(), 3 + takim(0).size() * 2 + dalga / 2)
		if kalan > 0 and can.size() < azami:
			for f in takim(1):
				if not f.alive:
					kalan -= 1
					_dogur(f)
					break
		elif kalan <= 0 and can.is_empty():
			if dalga >= K.dalga_sayi:
				_bitir(0)
				return
			Net.to_all("s_md", ["s_ara", [dalga, t + K.ara_sure]])
			_canta_dagit()
			for f in takim(0):
				if not f.alive:
					dogus.erase(f.slot)
					_dogur(f)
				else:
					f.hp = minf(f.hp + 50.0, f.max_hp)
					Net.to_all("s_hp", [f.slot, f.hp, f.armor, -1, 0.0, false, "ara"])
		if can.size() + kalan != sag:
			Net.to_all("s_md", ["s_sag", [can.size() + kalan]])


func s_sag(n: int) -> void:
	sag = n


func s_ara(d: int, tt: float) -> void:
	if d > 0:
		hak += 1
	dalga = d
	dalga_bas = tt
	sag = 0
	if d > 0:
		game.hud.big("DALGA %d BİTTİ" % d, 1.8)
		Sfx.ui("kazandin", -8.0, 1.1)
	game.hud.msg("Evlerden silah topla, sonra çiftliğe dön.", Ayar.C_GOLD)
	if game.log_on:
		print("%.1f ARA dalga %d bitti, sag %d" % [game.t, d, takim(0, true).size()])


func s_dalga(d: int, n: int) -> void:
	dalga = d
	dalga_bas = -1.0
	sag = n
	game.hud.big("DALGA %d" % d + ("  REİS GELİYOR" if d % 4 == 0 else ""), 1.8)
	Sfx.ui("uyari", -2.0)
	if game.log_on:
		print("%.1f DALGA %d haydut %d" % [game.t, d, n])


func _canta_dagit() -> void:
	# evlerdeki çantalar her dalga arasında yenilenir, dalga ilerledikçe silahlar güçlenir
	for id in game.bags.keys():
		if game.bags[id].kind == 0:
			Net.to_all("s_taken", [id, game.me.slot])
	var n := 0
	for p in game.world.house_spots:
		if _rng.randf() < 0.75:
			var it: Array = [Db.weighted(_rng, Db.LOOT_GUN if dalga < 4 else Db.LOOT_GUN_IYI)] if n % 2 == 0 else [["mermi", "ilkyardim", "yelek", "sargi", "el"][_rng.randi() % 5]]
			it.append(Db.weighted(_rng, Db.LOOT_EXTRA).replace("yetenek", "sargi"))
			game._add_bag(p, 0, it)
			n += 1


# -------------------------------------------------------------- maç sonu ---

func _bitir(w: int) -> void:
	game._wait = 0.0
	var st: Array = []
	for f in game.fighters:
		st.append([f.slot, f.kills, roundi(f.dmg_done)])
	Net.to_all("s_md", ["s_over", [w, st]])


func s_over(w: int, st: Array) -> void:
	game.over = true
	game.winner = -1
	bitti = true
	sonuc = {w = w}
	for s in st:
		var f: Node = game.by_slot[s[0]]
		f.kills = s[1]
		f.dmg_done = s[2]
	var won: bool = w == game.me.takim
	game.hud.over(-1)
	if game.log_on:
		print("%.1f SONUC takim=%d skor %s dalga %d kayit %s" % [game.t, w, str(puan), dalga, str(kayit)])
	Sfx.ui("kazandin", -3.0 if won else -8.0, 1.0 if won else 0.8)


# ------------------------------------------------------------- oyuncu girişi ---

## T tuşu: kalede barikat. Çantalı modda ana koda bırakır.
func interact(pressed: bool) -> bool:
	if kind == "botlar":
		return false
	var me: Node = game.me
	if kind == "kale" and pressed and me.takim == savunan():
		if barikat.get(me.slot, 0) > 0:
			game.cam_ctl.kur_tikla("kale")
		else:
			Sfx.ui("bos", -4.0, 0.6)
	return kind == "kale"


func _process(_dt: float) -> void:
	if not game.started or game.hud == null:
		return
	var me: Node = game.me
	# ölüyken ya da başlamadan 1-2-3 ile set seçimi
	if kind != "botlar" and (not me.alive or me.frozen or hazirlik()) and not game.over and not game.auto:
		for i in Db.SETLER.size():
			if Input.is_action_just_pressed("silah%d" % (i + 1)) and not (me.alive and not me.frozen and Input.is_action_pressed("tablo") == false and not hazirlik()):
				if setler.get(me.slot, 0) != i and not (hazirlik() and me.alive and me.takim == savunan() and not me.frozen):
					game.up(me, "c_md", ["c_set", [i]])
	for f in game.fighters:
		if f.tag:
			f.tag.visible = f.alive and (f.takim == me.takim or not me.alive)


# ------------------------------------------------------------------- botlar ---

## Botun görevi: gideceği yer. null dönerse bot kendi bildiğini yapar.
func bot_hedef(f: Node) -> Variant:
	if not _bot.has(f.slot):
		var i: int = takim(f.takim).find(f)
		_bot[f.slot] = {no = i, yol = _yol_sec(f), t = 0.0, r = _rng.randf() * TAU}
	return call("_bot_" + kind, f, _bot[f.slot])


## Düşman bu uzaklıktan ötedeyse bot çatışmaz, göreve koşar.
func bot_kos(f: Node) -> float:
	if kind == "bayrak":
		if tasidigi(f.slot) >= 0:
			return 4.0
		var on: Dictionary = bayrak[1 - f.takim]
		if on.d != 1 and f.global_position.distance_to(on.p) < 18.0:
			return 5.0
		var no: int = _bot.get(f.slot, {no = 1}).no
		return 20.0 if no % 3 == 0 else INF
	if kind == "kral":
		var c: Vector2 = yer.taht[aktif]
		var u := Vector2(f.position.x, f.position.z).distance_to(c)
		if kral_mi(f):
			return INF if u < K.taht_r - 1.0 else 11.0
		return 16.0 if u > 24.0 else INF
	if kind == "kale" and f.takim != savunan() and not hazirlik():
		var d := Vector2(f.position.x, f.position.z).distance_to(yer.sancak)
		return 5.0 if d < 17.0 and d > yer.sancak_r - 1.5 else INF
	return INF


## Çatışırken durmayıp hedefe ilerleyenler: saldıran roller.
func bot_ilerle(f: Node) -> bool:
	var no: int = _bot.get(f.slot, {no = 0}).no
	match kind:
		"bayrak":
			return no % 3 != 1
		"kral":
			return Vector2(f.position.x, f.position.z).distance_to(yer.taht[aktif]) > K.taht_r - 1.5
		"kale":
			return f.takim != savunan()
		"botlar":
			return f.takim == 1
	return false


func _cevre(p: Vector2, r: float, B: Dictionary) -> Vector3:
	if game.t > B.t:
		B.t = game.t + _rng.randf_range(4.0, 8.0)
		B.r = _rng.randf() * TAU
	var q := p + Vector2.from_angle(B.r) * r
	return Vector3(q.x, 0, q.y)


## Koridor noktaları: orta, kuzey, güney. Takıma göre yönü döner.
func _yol_sec(f: Node) -> Array:
	var s := -1.0 if f.takim == 0 else 1.0
	var k := _rng.randi() % 3
	match kind:
		"bayrak":
			return [[Vector2(20 * s, 3), Vector2(-20 * s, -3)], [Vector2(42 * s, -28), Vector2(0, -31), Vector2(-42 * s, -28)], [Vector2(46 * s, 33), Vector2(0, 35), Vector2(-46 * s, 33)]][k].duplicate()
		"kale":
			return [[Vector2(0, 10), Vector2(0, -6)], [Vector2(-42, 14), Vector2(-34, -16.5)], [Vector2(42, 14), Vector2(34, -16.5)]][k].duplicate()
	return []


func _yolda(f: Node, B: Dictionary, son: Vector3) -> Vector3:
	var p := Vector2(f.position.x, f.position.z)
	while not B.yol.is_empty() and (p.distance_to(B.yol[0]) < 7.0 or p.distance_to(Vector2(son.x, son.z)) < B.yol[0].distance_to(Vector2(son.x, son.z))):
		B.yol.pop_front()
	if B.yol.is_empty():
		return son
	return Vector3(B.yol[0].x, 0, B.yol[0].y)


func _bot_bayrak(f: Node, B: Dictionary) -> Variant:
	var tm: int = f.takim
	var biz: Dictionary = bayrak[tm]
	var on: Dictionary = bayrak[1 - tm]
	var ev: Vector3 = _yer3(yer.bayrak[tm])
	if tasidigi(f.slot) >= 0:
		return ev if biz.d == 0 else _cevre(yer.bayrak[tm], 9.0, B)
	if biz.d == 2 and f.position.distance_to(biz.p) < 45.0:
		return biz.p
	if on.d == 2 and f.position.distance_to(on.p) < 45.0:
		return on.p
	match B.no % 3:
		1:
			# savunma: bayrağın çevresi; bayrak kaçırıldıysa taşıyanın peşinde
			return biz.p if biz.d == 1 else _cevre(yer.bayrak[tm], 8.0, B)
		2:
			if on.d == 1:
				return _cevre(Vector2(on.p.x, on.p.z), 4.0, B)
			if biz.d == 1:
				return biz.p
			return _yolda(f, B, on.p)
	if on.d == 1:
		return biz.p if biz.d == 1 else _cevre(Vector2(on.p.x, on.p.z), 6.0, B)
	return _yolda(f, B, on.p)


func _bot_kral(f: Node, B: Dictionary) -> Variant:
	var tm: int = f.takim
	var bk: Node = game.by_slot.get(krallar[tm])
	var dk: Node = game.by_slot.get(krallar[1 - tm])
	# taht değişmek üzereyse yarısı erkenden yeni yere gider
	var git: int = sonraki if degis - game.t < (6.0 if kral_mi(f) else (9.0 if B.no % 2 == 0 else 2.0)) else aktif
	var c: Vector2 = yer.taht[git]
	if f == bk:
		var dusman: int = takim(1 - tm, true).filter(func(o): return o.global_position.distance_to(f.global_position) < 24.0).size()
		if dusman > 0 and f.hp < f.max_hp * 0.85:
			kral_yetenek(f, false)
		if dogus.keys().filter(func(s): return game.by_slot[s].takim == tm).size() >= 2:
			kral_yetenek(f, true)
		# canı azalan kral kalabalıktan kaçar, üste toparlanır
		if f.hp < f.max_hp * 0.28 and dusman >= 2:
			return _cevre(yer.kral[tm], 3.0, B)
		return _cevre(c, 4.2, B)
	if dk and dk.alive and B.no % 5 >= 3 and halkada(dk, yer.taht[aktif]):
		return dk.global_position
	if bk and bk.alive and B.no % 5 < 2:
		return _cevre(Vector2(bk.global_position.x, bk.global_position.z), 5.0, B)
	return _cevre(c, 4.6, B)


func _bot_kale(f: Node, B: Dictionary) -> Variant:
	var s: Vector2 = yer.sancak
	if f.takim == savunan():
		var kapilar := [Vector2(0, -4), Vector2(-26, -16.5), Vector2(26, -16.5)]
		if hazirlik():
			# herkes kendi kapısına barikat kurar
			var g: Vector2 = kapilar[B.no % 3]
			var o := Vector2((B.no / 3) * 2.8 - 1.4, 0) if B.no % 3 == 0 else Vector2(0, (B.no / 3) * 2.8 - 1.4)
			var p := g + o
			if barikat.get(f.slot, 0) > 1 and Vector2(f.position.x, f.position.z).distance_to(p) < 1.6 and game.t > bas + 4.0:
				f.yaw = PI if B.no % 3 == 0 else (PI * 0.5 if g.x < 0 else -PI * 0.5)
				c_barikat(f.slot, f.global_position, f.yaw)
			return Vector3(p.x, 0, p.y)
		if halka[0] > 0:
			return _cevre(s, 3.0, B)
		# saldırı sürerken de dolan duvarları sancağın çevresine diker
		if barikat.get(f.slot, 0) > 1 and game.t > B.get("duvar", 0.0):
			B.duvar = game.t + _rng.randf_range(7.0, 14.0)
			var yn := Vector2(f.position.x, f.position.z) - s
			if yn.length() > 5.0 and yn.length() < 16.0:
				c_barikat(f.slot, f.global_position, atan2(-yn.x, -yn.y))
		if B.no % 2 == 0:
			return _cevre(s, 7.0, B)
		return _cevre(kapilar[B.no % 3] + (s - kapilar[B.no % 3]).normalized() * 5.0, 3.0, B)
	if hazirlik():
		return null
	return _yolda(f, B, _cevre(s, 3.5, B))


func _bot_botlar(f: Node, B: Dictionary) -> Variant:
	if f.takim == 0:
		if dalga_bas > 0.0 and game.t < dalga_bas - 9.0:
			return null          # ara: eşya toplasın
		return _cevre(yer.ev, 12.0, B)
	var best: Vector3 = _yer3(yer.ev)
	var bd := INF
	for o in game.fighters:
		if o.alive and o.takim == 0:
			var d: float = o.global_position.distance_to(f.global_position)
			if d < bd:
				bd = d
				best = o.global_position
	return best


# -------------------------------------------------------------------- ekran ---

func _dk(s: float) -> String:
	s = maxf(s, 0.0)
	return "%d:%02d" % [int(s) / 60, int(s) % 60]


func hud_draw(h: Node, S: Vector2) -> void:
	var me: Node = game.me
	var t: float = game.t
	var cx := S.x * 0.5
	var bizim: Color = RENK[me.takim]
	if kind != "botlar":
		# üst orta: mavi skor, süre, kırmızı skor
		for tm in 2:
			var r := Rect2(cx - 158 + tm * 236, 20, 80, 52)
			h._box(r, Color(RENK[tm].darkened(0.45), 0.72), Color(RENK[tm], 0.9), 3.0 if tm == me.takim else 1.0)
			h._t(r.position + Vector2(40, 38), str(puan[tm]), 34, Color.WHITE, 1, true)
	h._box(Rect2(cx - 74, 20, 148, 52), Color(Ayar.C_BG, 0.55), Color(Ayar.C_LINE, 0.6))
	var ust := ""
	var alt := ""
	var col := Ayar.C_TEXT
	match kind:
		"bayrak":
			ust = _dk(GO + K.sure - t)
			alt = "%d bayrak kazanır" % K.hedef
		"kral":
			ust = _dk(bas + K.sure - t) if t > bas else _dk(K.sure)
			alt = "%d puan kazanır" % K.hedef
		"kale":
			if hazirlik():
				ust = _dk(bas + _hazirlik_sure() - t)
				alt = "Hazırlık"
				col = Ayar.C_GOLD
			else:
				ust = _dk(bas + _hazirlik_sure() + K.sure - t)
				alt = "%s saldırıyor  •  %d doğma hakkı" % [AD[1 - savunan()], hak]
		"botlar":
			if dalga_bas > 0.0:
				ust = _dk(dalga_bas - t)
				alt = "Dalga %d geliyor" % (dalga + 1)
				col = Ayar.C_GOLD
			else:
				ust = "%d / %d" % [dalga, K.dalga_sayi]
				alt = "%d haydut kaldı  •  %d ortak can" % [sag, hak]
	h._t(Vector2(cx, 58), ust, 32, col, 1, true)
	h._t(Vector2(cx, 94), alt, 17, Ayar.C_TEXT, 1)
	# sancak ilerlemesi
	if kind == "kale" and not hazirlik():
		var w := 300.0
		var c: Color = RENK[1 - savunan()]
		h._box(Rect2(cx - w * 0.5 - 3, 106, w + 6, 18), Color(Ayar.C_BG, 0.55), Color(Ayar.C_LINE, 0.6))
		h.draw.draw_rect(Rect2(cx - w * 0.5, 109, w * ilerleme / K.alma, 12), c)
		if halka[0] > 0:
			h._t(Vector2(cx, 146), "SANCAK ÇEKİŞMELİ" if halka[1] > 0 else "SANCAK ALINIYOR", 18, Ayar.C_GOLD if halka[1] > 0 else c.lightened(0.2), 1)
	if game.over:
		return
	# hedef işaretleri
	match kind:
		"bayrak":
			for tm in 2:
				var b: Dictionary = bayrak[tm]
				if b.d == 1 and b.kim == me.slot:
					continue
				_isaret(h, S, b.p + Vector3(0, 3.3 if b.d != 1 else 2.6, 0), ["Bayrak", "Taşınıyor", "Düştü %d" % ceili(b.don - t)][b.d], RENK[tm])
			if tasidigi(me.slot) >= 0:
				_isaret(h, S, _yer3(yer.bayrak[me.takim]) + Vector3(0, 1.5, 0), "ÜS", Ayar.C_GOLD)
		"kral":
			for tm in 2:
				if krallar[tm] < 0 or krallar[tm] == me.slot:
					continue
				var f: Node = game.by_slot[krallar[tm]]
				if f.alive:
					_isaret(h, S, f.rig.position + Vector3(0, 2.6, 0), "Kralın" if tm == me.takim else "Karşı kral", Color("ffc93c") if tm == me.takim else RENK[tm])
			var kal := degis - t
			_isaret(h, S, _yer3(yer.taht[aktif]) + Vector3(0, 5.4, 0), "TAHT", RENK[tahtta] if tahtta in [0, 1] else Color("ffe9b0"))
			if kal < K.yer_uyari and kal > 0.0:
				_isaret(h, S, _yer3(yer.taht[sonraki]) + Vector3(0, 5.4, 0), "Sıradaki taht %d" % ceili(kal), Color("9fb0c0"))
			var ds := "%s  •  %d sn" % [taht_ad(aktif), maxi(ceili(kal), 0)]
			if tahtta == 2:
				ds = "TAHT ÇEKİŞMELİ"
			elif tahtta in [0, 1]:
				ds = "%s puan topluyor  •  %d sn" % [AD[tahtta], maxi(ceili(kal), 0)]
			h._t(Vector2(cx, 120), ds, 17, RENK[tahtta].lightened(0.3) if tahtta in [0, 1] else Ayar.C_GOLD, 1)
			if me.alive and not bitti:
				if kral_mi(me):
					h._t(Vector2(cx, 146), "KRAL SENSİN: ışıklı tahtta dur" if not halkada(me, yer.taht[aktif]) else ("Tahttasın, dayan!" if tahtta == me.takim else "Düşmanı halkadan at!"), 21, Color("ffc93c"), 1)
				elif krallar[me.takim] < 0:
					h._t(Vector2(cx, 146), "Taç el değiştiriyor", 17, Color("ffe08a"), 1)
				elif kral_yaninda(me):
					h._t(Vector2(cx, 146), "Kralın yanındasın: iyileşir, %15 fazla vurursun", 17, Color("ffe08a"), 1)
		"kale":
			_isaret(h, S, _yer3(yer.sancak) + Vector3(0, 3.6, 0), "Sancak", RENK[savunan()])
			if me.takim == savunan() and me.alive:
				var bn: int = barikat.get(me.slot, 0)
				h._t(Vector2(cx, S.y - 74), "%s  duvar kur  (%d/%d)" % [Ayar.key_name("al"), bn, K.barikat] + ("   her %d saniyede bir dolar" % int(K.barikat_dol) if bn < K.barikat else ""), 19, Ayar.C_GOLD if bn > 0 else Ayar.C_DIM, 1)
			elif me.takim != savunan() and hazirlik():
				h._t(Vector2(cx, S.y * 0.3), "Savunma hazırlanıyor", 24, Ayar.C_TEXT, 1)
		"botlar":
			if dalga_bas < 0.0 and sag <= 4:
				for f in takim(1, true):
					_isaret(h, S, f.rig.position + Vector3(0, 2.4, 0), "", RENK[1])
	if me.alive and t < kor.get(me.slot, 0.0):
		h._t(Vector2(cx, S.y * 0.5 + 84), "Korumalısın", 18, Color(0.9, 0.95, 1.0), 1)
	if me.alive and (me.frozen or (hazirlik() and me.takim != savunan())) and game.started and kind != "botlar":
		_set_sec(h, S, S.y * 0.62)


## Dünyadaki bir hedefin ekrandaki yeri; ekran dışındaysa kenara yapışır.
func _isaret(h: Node, S: Vector2, p: Vector3, s: String, c: Color) -> void:
	var cam: Camera3D = game.cam_ctl.cam
	var d := cam.global_position.distance_to(p)
	var q := cam.unproject_position(p)
	if cam.is_position_behind(p):
		q = Vector2(S.x - q.x, S.y)
	else:
		q *= S / Vector2(cam.get_viewport().get_visible_rect().size)
	q = q.clamp(Vector2(60, 170), S - Vector2(60, 150))
	var a := 0.95 if d > 14.0 else 0.55
	var r := 8.0
	h.draw.draw_colored_polygon(PackedVector2Array([q + Vector2(0, r + 3), q + Vector2(-r - 3, 0), q + Vector2(0, -r - 3), q + Vector2(r + 3, 0)]), Color(Ayar.C_BG, a))
	h.draw.draw_colored_polygon(PackedVector2Array([q + Vector2(0, r), q + Vector2(-r, 0), q + Vector2(0, -r), q + Vector2(r, 0)]), Color(c, a))
	if s != "":
		h._t(q + Vector2(0, -16), "%s  %d m" % [s, int(d)], 15, Color(c.lightened(0.35), a), 1)


func _set_sec(h: Node, S: Vector2, y: float) -> void:
	var w := 250.0
	var n := Db.SETLER.size()
	var x := S.x * 0.5 - (w + 12) * n * 0.5 + 6
	for i in n:
		var e: Dictionary = Db.SETLER[i]
		var on: bool = setler.get(game.me.slot, 0) == i
		var r := Rect2(x + i * (w + 12), y, w, 92)
		h._box(r, Color(Ayar.C_BG, 0.7 if on else 0.45), Color(Ayar.C_GOLD, 0.95) if on else Color(Ayar.C_LINE, 0.6), 3.0 if on else 2.0)
		h._small_key(r.position + Vector2(8, 8), Ayar.key_name("silah%d" % (i + 1)), on)
		h._t(r.position + Vector2(40, 26), e.ad, 19, Ayar.C_GOLD if on else Ayar.C_TEXT)
		h._icon("w_" + e.esya[0], Rect2(r.position + Vector2(12, 38), Vector2(118, 44)))
		h._icon("w_" + e.esya[1], Rect2(r.position + Vector2(140, 42), Vector2(92, 36)), 0.85)


func dead_draw(h: Node, S: Vector2) -> void:
	var me: Node = game.me
	var o: Node = h._dead.get("by")
	h._t(Vector2(S.x * 0.5, S.y * 0.3), "VURULDUN", 46, Ayar.C_RED, 1)
	if o and o != me:
		h._t(Vector2(S.x * 0.5, S.y * 0.3 + 34), "%s vurdu" % o.ad, 20, Ayar.C_TEXT, 1)
	var s := ""
	if dogus.has(me.slot):
		s = "Doğmana %d saniye" % maxi(ceili(dogus[me.slot] - game.t), 0)
	elif kind == "botlar":
		s = "Dalga bitince döneceksin, takımın dayansın!"
	elif kind == "kale" and not bitti:
		s = "Takımın doğma hakkı bitti"
	h._t(Vector2(S.x * 0.5, S.y * 0.3 + 70), s, 26, Ayar.C_GOLD, 1)
	var tg: Node = game.cam_ctl.target
	if is_instance_valid(tg) and tg != me:
		h._t(Vector2(S.x * 0.5, S.y - 40), "İzleniyor: %s   •   Sol tık: sonraki" % tg.ad, 18, Ayar.C_DIM, 1)
	if kind != "botlar" and dogus.has(me.slot):
		_set_sec(h, S, S.y * 0.56)


func help_lines() -> Array:
	var l := [["yetenek", "Karakterinin yeteneği"], ["iyiles", "Can yenile"], ["bomba", "Bomba"], ["tablo", "Skor tablosu"]]
	if kind == "kale":
		l.push_front(["al", "Duvar: göster, tekrar bas kur"])
	elif kind == "kral":
		l.push_front(["yetenek2", "Kral: takımı yanına çağır"])
		l.push_front(["yetenek", "Kral: kalkan"])
	elif kind == "botlar":
		l.push_front(["al", "Çanta aç, silah al"])
	return l


func map_draw(map: Control, to: Callable, _p: Vector3, s: Vector2) -> void:
	var me: Node = game.me
	var nokta := func(p: Vector3, c: Color, r: float, kenar: bool) -> void:
		var q: Vector2 = to.call(Vector2(p.x, p.z))
		if kenar:
			q = q.clamp(Vector2(8, 8), s - Vector2(8, 8))
		map.draw_rect(Rect2(q - Vector2(r + 1, r + 1), Vector2(r + 1, r + 1) * 2.0), Color("14211c"))
		map.draw_rect(Rect2(q - Vector2(r, r), Vector2(r, r) * 2.0), c)
	for f in game.fighters:
		if f.alive and f != me and f.takim == me.takim:
			nokta.call(f.global_position, RENK[f.takim], 3.0, false)
	match kind:
		"bayrak":
			for tm in 2:
				nokta.call(bayrak[tm].p, RENK[tm].lightened(0.25), 5.0, true)
		"kral":
			for i in 3:
				nokta.call(_yer3(yer.taht[i]), Color("ffe9b0") if i == aktif else Color("6f7a78"), 5.0 if i == aktif else 3.0, true)
			for tm in 2:
				if krallar[tm] >= 0:
					var f: Node = game.by_slot[krallar[tm]]
					if f.alive:
						nokta.call(f.global_position, Color("ffc93c") if tm == me.takim else RENK[tm], 5.0, true)
		"kale":
			nokta.call(_yer3(yer.sancak), RENK[savunan()].lightened(0.2), 5.0, true)
		"botlar":
			for f in takim(1, true):
				if sag <= 4 or f.global_position.distance_to(me.global_position) < 40.0:
					nokta.call(f.global_position, RENK[1], 3.0, sag <= 4)


func over_panel(h: Node, v: Control) -> void:
	var me: Node = game.me
	var w: int = sonuc.get("w", -1)
	var bas_yazi := ""
	if kind == "botlar":
		bas_yazi = "ÇİFTLİK KURTULDU!" if w == 0 else "%d dalga dayandınız" % maxi(dalga - 1, 0)
	elif w < 0:
		bas_yazi = "BERABERE"
	else:
		bas_yazi = ("KAZANDINIZ!  " if w == me.takim else "") + "%s takım kazandı" % AD[w]
	h._label(v, bas_yazi, 42, Ayar.C_GOLD if w == me.takim else Ayar.C_TEXT)
	if kind == "kale":
		for e in kayit:
			h._label(v, "%s saldırısı: %s" % [AD[e[0]], "kaleyi %d saniyede aldı" % int(e[2]) if e[1] else "alamadı, ilerleme yüzde %d" % int(e[3] / K.alma * 100.0)], 18, RENK[e[0]].lightened(0.25))
	elif kind != "botlar":
		h._label(v, "%s %d  -  %d %s" % [AD[0], puan[0], puan[1], AD[1]], 24)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = minf(46.0 + game.fighters.size() * 41.0, 520.0)
	v.add_child(sc)
	var g := GridContainer.new()
	g.columns = 6
	g.add_theme_constant_override("h_separation", 26)
	g.add_theme_constant_override("v_separation", 3)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(g)
	for b in ["Oyuncu", "Takım", {bayrak = "Bayrak", kral = "Kral düşürme", kale = "Sancak (sn)", botlar = ""}[kind], "Kill", "Ölüm", "Hasar"]:
		h._label(g, b, 16, Ayar.C_DIM)
	var l: Array = game.fighters.filter(func(f): return kind != "botlar" or f.takim == 0)
	l.sort_custom(func(a, b):
		if a.takim != b.takim:
			return a.takim < b.takim
		var pa: float = ozel.get(a.slot, 0) * 3.0 + a.kills
		var pb: float = ozel.get(b.slot, 0) * 3.0 + b.kills
		return pa > pb)
	for f in l:
		var c := Ayar.C_GOLD if f == me else Ayar.C_TEXT
		var hb := HBoxContainer.new()
		g.add_child(hb)
		h._pic(hb, "k_%d" % f.ch, Vector2(38, 38))
		h._label(hb, f.ad + (" (bot)" if f.is_bot else ""), 19, c)
		h._label(g, AD[f.takim], 18, RENK[f.takim].lightened(0.2))
		h._label(g, "" if kind == "botlar" else str(int(ozel.get(f.slot, 0))), 19, c)
		h._label(g, str(f.kills), 19, c)
		h._label(g, str(olum.get(f.slot, 0)), 19, c)
		h._label(g, str(roundi(f.dmg_done)), 19, c)
