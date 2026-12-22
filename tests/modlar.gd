extends Node
## Mod kurallarını beyinsiz botlarla dener:
## Godot --headless --fixed-fps 60 --path kapan res://tests/modlar.tscn -- <atlama|salgin|patates|bayrak|kral|kale|botlar|awp|awptek>

const Db := preload("res://scripts/db.gd")
const Game := preload("res://scripts/game.gd")

var g: Node
var md: Node
var bad := 0
var n := 0
var mod := "salgin"


func ok(name_: String, cond: bool, extra: Variant = "") -> void:
	n += 1
	if not cond:
		bad += 1
	print("%s  %s  %s" % ["TAMAM" if cond else "HATA ", name_, extra])


func sec(t: float) -> void:
	for i in ceili(t * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _ready() -> void:
	seed(5)
	# KAPAN_TIK=30: zayıf bilgisayardaki adım sayısıyla dener
	Engine.physics_ticks_per_second = int(OS.get_environment("KAPAN_TIK")) if OS.has_environment("KAPAN_TIK") else 60
	mod = OS.get_cmdline_user_args()[0]
	Net.solo()
	Net.game_mode = "salgin" if mod == "atlama" else mod
	Net.bot_ek = {salgin = 6, patates = 6, botlar = 2, atlama = 1, awptek = 9}.get(mod, 7)
	Net.bot_takim = [3, 4]
	if OS.get_cmdline_user_args().size() > 1:
		Net.kral_harita = OS.get_cmdline_user_args()[1]
	Net.match_started.connect(_go)
	Net.failed.connect(func(m: String) -> void: print("BASARISIZ ", m))
	if mod == "bayrak":
		# takım kuralları: tek kişi ve botsuz başlamaz
		Net.bot_takim = [0, 0]
		Net.start_match(7)
		ok("karşı takım boşken maç başlamıyor", not Net.in_match)
		for i in 3:
			Net.bot_ekle(0, 1)
		for i in 5:
			Net.bot_ekle(1, 1)
		Net.bot_ekle(1, -1)
		ok("takıma tek tek bot ekleniyor, çıkarılıyor", Net.bot_takim == [3, 4], Net.bot_takim)
	Net.start_match(7)


func _sustur() -> void:
	for f in g.fighters:
		if f.has_meta("bot"):
			f.get_meta("bot").set_physics_process(false)
			f.in_move = Vector2.ZERO
			f.in_fire = false


func _go(cfg: Dictionary) -> void:
	g = Game.new()
	Net.game = g
	g.setup(cfg)
	add_child(g)
	await g.ready_to_play
	_sustur()
	md = g.md
	g.cam_ctl.set_process(false)
	_harita()
	await call("_t_" + mod)
	print("MOD %s: %d denetim, %d hata" % [mod, n, bad])
	get_tree().quit(1 if bad > 0 else 0)


func _harita() -> void:
	ok("ada yok, maç doğrudan başlıyor", g.isle == null and g.phase == 1)
	var ic := true
	for f in g.fighters:
		if mod == "botlar" and f.takim == 1:
			continue
		ic = ic and Vector2(f.position.x, f.position.z).length() < g.world.limit and g.nav.reachable(f.position, 1.6) and f.position.y > g.world.water_y
	ok("herkes alanın içinde, yürünebilir yerde", ic)
	var y: Dictionary = g.world.yer
	var bagli := true
	var bozuk: Array = []
	for k in y:
		# tahtın koltuğu kapalıdır; halkasına _t_kral bakar
		if y[k] is Array and k != "taht":
			for q in y[k]:
				for p in (q if q is Array else [q]):
					if not g.nav.reachable(Vector3(p.x, 0, p.y), 1.6):
						bagli = false
						bozuk.append([k, p])
	ok("bütün özel noktalara yol var", bagli, bozuk)
	if mod in ["bayrak", "kral"]:
		# aynalı harita: iki tarafın ortaya ve birbirine yolu eşit
		var a: Array = y.dogma[0]
		var b: Array = y.dogma[1]
		var orta := Vector2(0, 4.5 if mod == "kral" else 17.0)
		var fark := 0.0
		for i in a.size():
			var f := absf(_uzun(a[i], orta) - _uzun(b[i], orta))
			if f > 1.5:
				print("   yol farkı ", a[i], " ", _uzun(a[i], orta), " / ", _uzun(b[i], orta))
			fark = maxf(fark, f)
		ok("iki takımın ortaya yolu eşit", fark < 3.0, "en büyük fark %.1f m" % fark)
	elif mod == "kale":
		var s: Vector2 = y.sancak
		ok("saldıranın yolu uzun, savunanınki kısa", _uzun(y.saldiran[0], s + Vector2(0, 5)) > 55.0 and _uzun(y.savunan[0], s + Vector2(0, 5)) < 25.0, "%.0f / %.0f m" % [_uzun(y.saldiran[0], s + Vector2(0, 5)), _uzun(y.savunan[0], s + Vector2(0, 5))])


func _uzun(a: Vector2, b: Vector2) -> float:
	var t := 0.0
	var p := a
	for tur in 6:
		var l: PackedVector2Array = g.nav.path(Vector3(p.x, 0, p.y), Vector3(b.x, 0, b.y))
		for i in range(1, l.size()):
			t += l[i].distance_to(l[i - 1])
		if l.is_empty() or l[-1].distance_to(b) < 3.0:
			break
		p = l[-1]
	return t


func _place(f: Node, p: Vector3) -> void:
	f.global_position = Vector3(p.x, g.world.height(p.x, p.z) + 0.05 + p.y, p.z)
	f.velocity = Vector3.ZERO
	f._prev = f.global_position


func _acik(r: float) -> Vector3:
	for i in 4000:
		var q: Vector2 = Vector2.from_angle(randf() * TAU) * randf() * (g.world.limit - 14.0)
		if g.world.free_at(q.x, q.y, r) and g.world.slope(q.x, q.y) < 0.2 and g.world.height(q.x, q.y) > 5.0:
			return Vector3(q.x, 0, q.y)
	return Vector3.ZERO


func _vur(f: Node, v: Node) -> void:
	f.fire_cd = 0.0
	f._stagger = 0.0
	f.aim_dir = (v.global_position - f.global_position).normalized()
	f.in_fire_new = true
	await sec(0.15)


# ------------------------------------------------------------- atlama ve isabet ---

func _isin(a: Vector3, b: Vector3, mask: int) -> Dictionary:
	return g.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, mask))


func _t_atlama() -> void:
	await sec(3.3)
	var a: Node = g.me
	var w: Node = g.world
	# pencere: evin yan penceresi (1,6 m genişlik, altı 0,95 m)
	var gecen := 0
	var denenen := 0
	for h in w.houses:
		if h.kind != "ev" or denenen >= 4:
			continue
		denenen += 1
		var dis: Vector3 = h.xf * Vector3(h.w * 0.5 + 1.0, 0, 0)
		var ic: Vector3 = h.xf * Vector3(h.w * 0.5 - 1.0, 0, 0)
		a.global_position = Vector3(dis.x, w.height(dis.x, dis.z) + 0.1, dis.z)
		a.velocity = Vector3.ZERO
		a.yaw = atan2(dis.x - ic.x, dis.z - ic.z)
		a.in_move = Vector2(0, 1)
		await sec(0.15)
		a.in_jump = true
		await sec(0.8)
		a.in_move = Vector2.ZERO
		var yerel: Vector3 = h.xf.affine_inverse() * a.global_position
		gecen += int(yerel.x < h.w * 0.5 - 0.3 and absf(yerel.y) < 0.6)
	ok("camdan içeri atlıyor", denenen > 0 and gecen == denenen, "%d / %d ev" % [gecen, denenen])
	# engeller: çit ve kum torbası
	for n in ["cit", "kumtorba"]:
		var p := _acik(6.0)
		w._put(n, p.x, p.z - 1.4, 0.0)
		_place(a, p)
		a.yaw = 0.0
		a.in_move = Vector2(0, 1)
		await sec(0.1)
		a.in_jump = true
		await sec(0.9)
		a.in_move = Vector2.ZERO
		ok("%s üstünden atlıyor" % n, a.global_position.z < p.z - 1.8, "%.1f m" % (p.z - a.global_position.z))
	# kamera: elle yapılan hızlı dönüş geçer, tarayıcının sahte sıçraması atılır
	var c: Node = g.cam_ctl
	c._kilit_ms = -9999
	var gecti := 0
	for i in 8:
		c._fare_ms = Time.get_ticks_msec() - 16
		gecti += int(not c._sahte(Vector2(90, 10)))
	c._fare_ms = Time.get_ticks_msec() - 16
	ok("hızlı fare hareketi geçiyor", gecti == 8, gecti)
	ok("sahte sıçrama atılıyor", c._sahte(Vector2(640, 0)) and c._sahte(Vector2(-300, 200)))
	# yüksek duvar: atlanmaz
	var q := _acik(6.0)
	g._wall(Vector3(q.x, w.height(q.x, q.z), q.z - 1.4), 0.0, 77, 100.0, 60.0)
	_place(a, q)
	a.yaw = 0.0
	a.in_move = Vector2(0, 1)
	await sec(0.1)
	a.in_jump = true
	await sec(0.9)
	a.in_move = Vector2.ZERO
	ok("1,8 m duvardan atlanmıyor", a.global_position.z > q.z - 1.4)
	# isabet: görünmez engel yok
	for n in ["cit", "masa", "kaya1", "kaya2"]:
		var p := _acik(7.0)
		var m: Mesh = load("res://assets/models/%s.res" % n)
		w._solid(n, Transform3D(Basis.IDENTITY, Vector3(p.x, 200.0, p.z)))
		var ts := ConcavePolygonShape3D.new()
		ts.set_faces(m.get_faces())
		ts.backface_collision = true
		var b := StaticBody3D.new()
		b.collision_layer = 16
		var cs := CollisionShape3D.new()
		cs.shape = ts
		b.add_child(cs)
		b.position = Vector3(p.x, 200.0, p.z)
		g.add_child(b)
		await sec(0.1)
		var yanlis := 0
		var top := 0
		for i in 40:
			for j in 24:
				var o := Vector3(p.x + (i / 39.0 - 0.5) * 4.4, 200.0 + j / 23.0 * 3.0, p.z)
				var gor := not _isin(o + Vector3(0, 0, 5), o - Vector3(0, 0, 5), 16).is_empty()
				var mer := not _isin(o + Vector3(0, 0, 5), o - Vector3(0, 0, 5), 8).is_empty()
				top += int(gor or mer)
				yanlis += int(gor != mer)
		ok("%s: mermi görünene çarpıyor" % n, yanlis * 100 / maxi(top, 1) <= 6, "yanlış %%%d" % (yanlis * 100 / maxi(top, 1)))
	# çatı turu: kalasların hepsi yürünebilir
	var eksik: Array = []
	var say := 0
	for y in w._yapi:
		if y[5] != "tahta" or absf(y[3].z - 1.3) > 0.01:
			continue
		say += 1
		var t := Transform3D(Basis(Vector3.UP, y[4]) * Basis(Vector3.BACK, y[8]), Vector3(y[0], w.height(y[0], y[2]) + y[1], y[2]))
		for yon in [1.0, -1.0]:
			var bas: Vector3 = t * Vector3(-yon * (y[3].x * 0.5 - 0.9), 0.1, 0)
			var son: Vector3 = t * Vector3(yon * (y[3].x * 0.5 + 0.9), 0.1, 0)
			a.global_position = bas + Vector3(0, 0.15, 0)
			a.velocity = Vector3.ZERO
			a.yaw = atan2(bas.x - son.x, bas.z - son.z)
			a.in_move = Vector2(0, 1)
			a.in_sprint = true
			var vardi := false
			for i in 150:
				await get_tree().physics_frame
				if i % 20 == 19 and Vector2(a.velocity.x, a.velocity.z).length() < 2.0:
					a.in_jump = true
				if Vector2(a.global_position.x - son.x, a.global_position.z - son.z).length() < 0.8:
					vardi = a.global_position.y > son.y - 1.6
					break
			a.in_move = Vector2.ZERO
			if not vardi:
				eksik.append([y[0], y[2], yon])
	ok("çatı kalaslarının hepsi iki yöne yürünüyor", eksik.is_empty() and say == 6, "%d kalas, takılan %s" % [say, str(eksik)])
	# iskele basamakları
	var cikan := 0
	for i in [[19.0, -26.0, -1.0], [-18.5, 31.5, 1.0]]:
		_place(a, Vector3(i[0], 0, i[1] + i[2] * 7.4))
		a.yaw = 0.0 if i[2] > 0.0 else PI
		a.in_move = Vector2(0, 1)
		var enust := 0.0
		for k in 260:
			await get_tree().physics_frame
			enust = maxf(enust, a.global_position.y - w.height(i[0], i[1]))
			if k == 259:
				print("   iskele ", i, " en yüksek ", enust, " kalan z ", a.global_position.z - i[1], " x ", a.global_position.x - i[0])
			if k % 12 == 11:
				a.in_jump = true
			if a.global_position.y > w.height(i[0], i[1]) + 4.2:
				cikan += 1
				break
		a.in_move = Vector2.ZERO
	ok("iki iskeleye basamaktan çıkılıyor", cikan == 2, cikan)
	# duvar merdivenleri: üstüne yürüyünce çatıya çıkılır
	var olmayan: Array = []
	var uzun := 0.0
	for m in w.merdiven:
		a._atla = 0.0
		a.in_jump = false
		a.global_position = m.p + m.n * 1.6 + Vector3(0, 0.2, 0)
		a.velocity = Vector3.ZERO
		a.yaw = atan2(m.n.x, m.n.z)
		a.in_move = Vector2(0, 1)
		a.in_sprint = true
		var tk2 := -1
		for k in 200:
			await get_tree().physics_frame
			var ic: float = (a.global_position - m.p).dot(m.n)
			if ic < -0.7 and a.is_on_floor() and a.global_position.y > m.ust - 0.1:
				tk2 = k
				break
		a.in_move = Vector2.ZERO
		if tk2 < 0:
			olmayan.append([snapped(m.p.x, 0.1), snapped(m.p.z, 0.1), snapped(a.global_position.y - m.p.y, 0.1), snapped((a.global_position - m.p).dot(m.n), 0.1), snapped(a.global_position.x - m.p.x, 0.1)])
		uzun = maxf(uzun, tk2 / 60.0)
	ok("duvar merdivenlerinin hepsinden çatıya çıkılıyor", olmayan.is_empty() and w.merdiven.size() >= 10, "%d merdiven, en uzun %.1f sn, çıkılmayan %s" % [w.merdiven.size(), uzun, str(olmayan)])


# ------------------------------------------------------------- kovalamaca ---

func _t_salgin() -> void:
	ok("başta kimse kıpırdayamıyor", g.fighters.all(func(f): return f.frozen))
	await sec(3.3)
	ok("BAŞLA ile çözülüyor", not g.me.frozen)
	ok("ilk 15 saniye enfekte yok", md.chase.is_empty())
	await sec(15.2)
	ok("7 kişiden 1 enfekte", md.chase.size() == 1, md.chase.size())
	var c: Node = g.by_slot[md.chase.keys()[0]]
	ok("ilk enfekte kısa süre yavaş", c._stagger > 1.0)
	var r: Array = md.runners()
	var p := _acik(7.0)
	# itme
	_place(r[0], p)
	_place(r[1], p + Vector3(1.2, 0, 0))
	await sec(0.2)
	await _vur(r[0], r[1])
	await sec(0.5)
	ok("sağlam itiyor", r[1].global_position.distance_to(r[0].global_position) > 2.0, "%.1f m" % r[1].global_position.distance_to(r[0].global_position))
	ok("itmenin 3 saniye beklemesi var", r[0].fire_cd > 1.8, r[0].fire_cd)
	ok("itme kimseyi enfekte etmiyor", md.chase.size() == 1)
	# eşyalar
	_place(r[1], p + Vector3(30, 0, 0))
	for k in Db.ITEM_ORDER:
		r[0].item = ""
		md._items.erase(r[0].slot)
		_place(r[0], p)
		_place(c, p + Vector3(0, 0, -40))
		g.s_md("s_drop", [900 + Db.ITEM_ORDER.find(k), k, r[0].global_position, Db.ITEMS[k].get("n", 1)])
		await sec(0.3)
		ok("%s yerden alınıyor" % k, r[0].item == k, r[0].item)
		r[0].yaw = 0.0
		match k:
			"sakiz":
				_place(c, p + Vector3(0, 0, -6))
				await sec(0.1)
				r[0].fire_cd = 0.0
				r[0].aim_dir = (c.chest() - r[0].eye()).normalized()
				md.use_item(r[0])
				await sec(0.5)
				ok("sakız kovalayanı yavaşlatıyor", c.slow_t > 1.0, c.slow_t)
				ok("sakızın 2 atışı kaldı", r[0].item_n == 2, r[0].item_n)
			"barikat":
				md.use_item(r[0])
				await sec(0.2)
				ok("barikat kuruldu", g.walls.size() == 1)
				var id: int = g.walls.keys()[0]
				var wp: Vector3 = g.walls[id].b.position
				_place(r[0], p + Vector3(12, 0, 0))
				_place(c, Vector3(wp.x, 0, wp.z + 1.3))
				for i in 2:
					c.fire_cd = 0.0
					c.aim_dir = Vector3(0, 0, -1)
					c.in_fire_new = true
					await sec(0.2)
				ok("kovalayan iki vuruşta kırıyor", g.walls.is_empty())
			"muz":
				md.use_item(r[0])
				await sec(0.1)
				ok("muz yere bırakıldı", _muz().size() == 1)
				c._stagger = 0.0
				_place(c, _muz()[0].p * Vector3(1, 0, 1))
				await sec(0.1)
				ok("muza basan sendeliyor, muz gidiyor", c._stagger > 0.8 and _muz().is_empty(), c._stagger)
			"yastik":
				var y0: float = r[0].global_position.y
				md.use_item(r[0])
				var tepe := 0.0
				for i in 60:
					await get_tree().physics_frame
					tepe = maxf(tepe, r[0].global_position.y - y0)
				ok("yastık çatıya kadar fırlatıyor", tepe > 3.4, "%.1f m" % tepe)
	# nefes
	_place(c, p)
	c._stagger = 0.0
	c.slow_t = 0.0
	c.winded = false
	c.stamina = Db.KOVA.nefes
	c.in_move = Vector2(0, 1)
	c.in_sprint = true
	await sec(4.6)
	ok("nefes 3,5 saniyede bitiyor", c.winded, c.stamina)
	c.in_sprint = false
	c.in_move = Vector2.ZERO
	await sec(3.5)
	ok("nefes doluyor", c.stamina > 1.3 and not c.winded, c.stamina)
	# dokunma (yastığın olmadığı bir yerde)
	p = _acik(6.0)
	_place(c, p)
	_place(r[0], p + Vector3(1.2, 0, 0))
	await sec(0.1)
	await _vur(c, r[0])
	ok("dokunulan enfekte oluyor", md.chase.has(r[0].slot) and r[0].item == "")
	ok("yeni enfekte 1 saniye sendeliyor", r[0]._stagger > 0.5)
	# alan dışı
	var z: Dictionary = g.zone
	z.c0 = Vector2(900, 900)
	z.c1 = z.c0
	z.r0 = 5.0
	z.r1 = 5.0
	await sec(4.0)
	ok("alan dışında 6 saniyeden önce bir şey olmuyor", not g.over)
	await sec(2.6)
	ok("6 saniye dışarıda kalan enfekte, maç bitiyor", g.over and md.result.side == "enfekte")
	await sec(2.0)
	ok("sonuç ekranı açılıyor", g.hud.end != null)


func _muz() -> Array:
	return md.traps.values().filter(func(t): return t.k == "muz")


func _t_patates() -> void:
	await sec(6.6)
	ok("ilk tur başladı, 7 kişide 1 bomba", md.chase.size() == 1 and md.round_i == 1)
	var kalan: float = md.bomb_end - g.t
	ok("sayaç 18-22 saniye", kalan > 16.5 and kalan < 22.0, kalan)
	var h: Node = g.by_slot[md.chase.keys()[0]]
	var r: Array = md.runners()
	var p := _acik(5.0)
	_place(h, p)
	_place(r[0], p + Vector3(1.2, 0, 0))
	await sec(0.1)
	var p0: Vector3 = h.global_position
	await _vur(r[0], h)
	await sec(0.3)
	ok("bombasız itemiyor", h.global_position.distance_to(p0) < 0.3)
	await _vur(h, r[0])
	ok("bomba geçti", md.chase.has(r[0].slot) and not md.chase.has(h.slot))
	await sec(0.6)
	await _vur(r[0], h)
	ok("aynı kişiye 2 saniye geri verilemiyor", md.chase.has(r[0].slot))
	await sec(1.6)
	await _vur(r[0], h)
	ok("2 saniye sonra verilebiliyor", md.chase.has(h.slot))
	md.bomb_end = g.t + 0.2
	await sec(0.6)
	ok("süre bitince bombacı elendi", not h.alive and g.alive_count() == 6, g.alive_count())
	ok("kovalayan kalmadı, ara verildi", md.chase.is_empty())
	await sec(4.4)
	ok("yeni tur, alan daraldı", md.round_i == 2 and md.chase.size() == 1 and g.zone.r1 < 50.0, g.zone.r1)
	while not g.over:
		md.bomb_end = g.t + 0.05
		await sec(4.6)
	ok("son kalan kazandı", g.alive_count() == 1 and g.by_slot[md.result.w].alive)
	await sec(2.0)
	ok("sonuç ekranı açılıyor", g.hud.end != null)


# ----------------------------------------------------------------- takım ---

func _ortak() -> Array:
	await sec(3.4)
	var a: Node = g.me
	var dost: Node = null
	var dusman: Node = null
	for f in g.fighters:
		if f != a and f.takim == a.takim and dost == null and md.krallar[f.takim] != f.slot:
			dost = f
		elif f.takim != a.takim and dusman == null and md.krallar[f.takim] != f.slot:
			dusman = f
	return [a, dost, dusman]


func _hazir(f: Node) -> void:
	md.kor.erase(f.slot)
	f.hp = f.max_hp
	f.armor = 0.0


func _t_bayrak() -> void:
	ok("takımlar eşit", md.takim(0).size() == 4 and md.takim(1).size() == 4)
	ok("herkes setiyle başlıyor", g.me.guns[0] != null and g.me.guns[0].id == "tufek" and g.me.guns[1].id == "tabanca")
	g.up(g.me, "c_md", ["c_set", [2]])
	ok("başlamadan set değişiyor", g.me.guns[0].id == "sniper")
	g.up(g.me, "c_md", ["c_set", [0]])
	var l: Array = await _ortak()
	var a: Node = l[0]
	var d: Node = l[1]
	var e: Node = l[2]
	for f in l:
		_hazir(f)
	g._hurt(d, 40.0, a.slot, "tufek", false)
	ok("takım arkadaşına hasar yok", d.hp == 100.0)
	g._hurt(e, 40.0, a.slot, "tufek", false)
	ok("düşmana hasar var", e.hp == 60.0, e.hp)
	# takım arkadaşının içinden ateş
	var p := _acik(8.0)
	_hazir(e)
	_place(a, p)
	_place(d, p + Vector3(0, 0, -4))
	_place(e, p + Vector3(0, 0, -9))
	await sec(0.3)
	a.in_aim = true
	a.aim_dir = (e.chest() - a.eye()).normalized()
	a.in_fire = true
	await sec(0.5)
	a.in_fire = false
	a.in_aim = false
	ok("mermi takım arkadaşından geçip düşmanı vuruyor", e.hp < 100.0 and d.hp == 100.0, e.hp)
	# yeniden doğma
	_hazir(e)
	g._hurt(e, 500.0, a.slot, "tufek", false)
	ok("düşman öldü, öldürme sayıldı", not e.alive and a.kills == 1)
	await sec(11.0)
	ok("12 saniyeden önce doğmuyor", not e.alive)
	await sec(1.3)
	ok("12 saniyede üssünde doğdu, setiyle", e.alive and e.guns[0] != null and e.hp == 100.0 and signf(e.position.x) == (1.0 if e.takim == 1 else -1.0), e.position)
	g._hurt(e, 50.0, a.slot, "tufek", false)
	ok("doğunca korumalı", e.hp == 100.0)
	await sec(3.2)
	g._hurt(e, 50.0, a.slot, "tufek", false)
	ok("koruma 3 saniyede bitiyor", e.hp < 100.0, e.hp)
	# bayrak
	var on: int = 1 - a.takim
	var b: Dictionary = md.bayrak[on]
	var ev: Vector3 = md._yer3(md.yer.bayrak[a.takim])
	_place(a, b.p * Vector3(1, 0, 1))
	await sec(0.25)
	ok("bayrak alındı", b.d == 1 and b.kim == a.slot)
	ok("taşıyan yüzde 15 yavaş", is_equal_approx(md.speed_k(a), 0.85))
	_hazir(a)
	_place(a, Vector3(0, 0, 9))
	await sec(0.2)
	g._hurt(a, 500.0, e.slot, "tufek", false)
	await sec(0.25)
	ok("taşıyan ölünce bayrak düştü", b.d == 2)
	_place(e, b.p * Vector3(1, 0, 1))
	await sec(0.25)
	ok("sahibi dokununca üssüne döndü", b.d == 0)
	_place(d, b.p * Vector3(1, 0, 1))
	await sec(0.25)
	ok("takım arkadaşı aldı", b.kim == d.slot)
	# kendi bayrağı kaçıkken sayılmaz
	var biz: Dictionary = md.bayrak[a.takim]
	g.s_md("s_bayrak", [a.takim, 2, -1, Vector3(0, g.world.height(0, 30), 30)])
	_place(e, Vector3(60 if e.takim == 1 else -60, 0, 30))
	_place(d, ev * Vector3(1, 0, 1))
	await sec(0.3)
	ok("kendi bayrağın yerinde değilken puan yok", md.puan[a.takim] == 0)
	biz.don = g.t
	await sec(0.3)
	ok("bayrak dönünce puan geldi", md.puan[a.takim] == 1 and b.d == 0, md.puan)
	md.puan[a.takim] = 2
	_place(d, b.p * Vector3(1, 0, 1))
	await sec(0.3)
	_place(d, ev * Vector3(1, 0, 1))
	await sec(0.3)
	ok("3 bayrak getiren kazandı", g.over and md.sonuc.w == a.takim, md.puan)
	await sec(2.0)
	ok("sonuç ekranı açılıyor", g.hud.end != null)


func _t_kral() -> void:
	var l: Array = await _ortak()
	var a: Node = l[0]
	var T: Array = g.world.yer.taht
	var KR: Dictionary = Db.TAKIM.kral
	var k0: Node = g.by_slot[md.krallar[0]]
	var k1: Node = g.by_slot[md.krallar[1]]
	ok("iki kral var, 4'e 4'te 410 canlı, zırhlı", k0.takim == 0 and k1.takim == 1 and k0.max_hp == 410.0 and k1.hp == 410.0 and k1.armor == 50.0, [k0.max_hp, k1.hp, k1.armor])
	ok("kral da setini taşıyor", k0.guns[0] != null and k0.guns[1] != null)
	ok("üç taht var, hepsi tam ortada (iki üsse eşit)", T.size() == 3 and T.all(func(p): return p.x == 0.0))
	var hepsi := true
	for t: Vector2 in T:
		for i in 8:
			var q := t + Vector2.from_angle(TAU * i / 8.0) * 5.2
			hepsi = hepsi and g.nav.reachable(Vector3(q.x, 0, q.y), 1.6) and absf(g.world.height(q.x, q.y) - g.world.height(t.x, t.y)) < 2.0
	ok("halkaların içi yürünebilir", hepsi)
	var fark := 0.0
	for t: Vector2 in T:
		var q := t + Vector2(0, 4.5 if t.y <= 0 else -4.5)
		fark = maxf(fark, absf(_uzun(g.world.yer.dogma[0][0], q) - _uzun(g.world.yer.dogma[1][0], q)))
	ok("iki takımın her tahta yolu eşit", fark < 2.0, fark)
	# üste doğma
	var d: Node = md.takim(0).filter(func(f): return f != k0)[0]
	var e: Node = md.takim(1).filter(func(f): return f != k1)[0]
	var bos: Vector2 = g.world.yer.kral[0]
	_hazir(d)
	g._hurt(d, 900.0, k1.slot, "tabanca", false)
	await sec(7.4)
	ok("7 saniyede üssünde doğdu", d.alive and d.global_position.x < -30.0, d.global_position)
	# aura, kalkan, çağrı
	_place(k0, Vector3(bos.x, 0, bos.y))
	_hazir(d)
	_place(d, Vector3(bos.x + 2, 0, bos.y + 2))
	g._hurt(d, 50.0, k1.slot, "tabanca", false)
	await sec(3.2)
	ok("kralın yanında iyileşiyor", d.hp > 50.0 and d.hp < 65.0, d.hp)
	md.kral_yetenek(k0, false)
	_hazir(d)
	g._hurt(d, 40.0, e.slot, "tufek", false)
	ok("kral kalkanı hasarı yarıya indiriyor", d.hp > 74.0 and d.hp < 81.0, d.hp)
	ok("kalkanın 22 saniye beklemesi var", md.kral_hazir[k0.slot][0] - g.t > 21.0)
	md.kalkan = {}
	_place(k0, Vector3(-24, 0, 12))
	_hazir(d)
	g._hurt(d, 900.0, k1.slot, "tabanca", false)
	await sec(0.2)
	md.kral_yetenek(k0, true)
	ok("çağrı ölen arkadaşı hemen kralın yanına getiriyor", d.alive and d.global_position.distance_to(k0.global_position) < 14.0, d.global_position.distance_to(k0.global_position))
	# taht puanı
	var c := Vector3(T[md.aktif].x, 0, T[md.aktif].y)
	_place(k0, c + Vector3(-4, 0, 3))
	await sec(3.0)
	ok("kral tahttayken saniyede 2 puan", md.puan[0] >= 5 and md.puan[0] <= 7 and md.tahtta == 0, md.puan)
	_place(e, c + Vector3(4, 0, 3))
	await sec(0.3)
	var p0: int = md.puan[0]
	await sec(1.5)
	ok("bire bir çekişmede puan durur", md.puan[0] == p0 and md.tahtta == 2, md.puan)
	_place(d, c + Vector3(-4, 0, -3))
	await sec(2.1)
	ok("halkada kalabalık olan yarım hızla alır", md.puan[0] - p0 in [1, 2, 3] and md.tahtta == 0, md.puan)
	_place(d, Vector3(bos.x, 0, bos.y))
	_place(k0, Vector3(bos.x + 2, 0, bos.y))
	_place(e, Vector3(-bos.x, 0, bos.y))
	_place(d, c + Vector3(-4, 0, -3))
	await sec(1.0)
	ok("kralsız takım puan alamaz", md.tahtta == -1, md.tahtta)
	# kral düşer, taç geçer
	p0 = md.puan[0]
	_hazir(k1)
	g._hurt(k1, 340.0, k0.slot, "tabanca", false)
	ok("kral 340 hasara dayanıyor", k1.alive, k1.hp)
	g._hurt(k1, 200.0, k0.slot, "tabanca", false)
	ok("kralı düşüren 10 puan aldı, maç sürüyor", md.puan[0] == p0 + 10 and md.krallar[1] == -1 and not g.over, md.puan)
	await sec(3.4)
	var y1: Node = g.by_slot.get(md.krallar[1])
	ok("taç 3 saniyede başkasına geçti, canı doldu", y1 != null and y1 != k1 and y1.alive and y1.hp == 410.0, md.krallar)
	await sec(4.4)
	ok("eski kral sıradan oyuncu olarak doğdu", k1.alive and k1.max_hp == 100.0 and not md.kral_mi(k1))
	# taht yer değiştirir
	var eski: int = md.aktif
	var sn: int = md.sonraki
	md.degis = g.t + 0.2
	await sec(0.6)
	ok("taht haber verilen yere geçti", md.aktif == sn and md.aktif != eski and md.sonraki != md.aktif, [eski, md.aktif, md.sonraki])
	_place(k0, c + Vector3(-4, 0, 3))
	await sec(0.5)
	ok("eski taht puan vermiyor", md.tahtta == -1, md.tahtta)
	# rüzgâr taşı
	if g.world.yer.has("firlat"):
		var r: Vector2 = g.world.yer.firlat[0]
		g.me.frozen = false
		_hazir(g.me)
		_place(g.me, Vector3(r.x, 0, r.y))
		var y0: float = g.me.global_position.y
		var en := y0
		for i in 60:
			await get_tree().physics_frame
			en = maxf(en, g.me.global_position.y)
		ok("rüzgâr taşı ikinci kata yetecek kadar fırlatıyor", en - y0 > 4.8 and en - y0 < 7.0, en - y0)
		await sec(1.0)
		ok("fırlatılan düşünce yaralanmıyor", g.me.hp >= g.me.max_hp, g.me.hp)
	# bitiş
	md._pf[0] = KR.hedef - 1.0
	c = Vector3(T[md.aktif].x, 0, T[md.aktif].y)
	_place(k0, c + Vector3(-4, 0, 3 if c.z <= 0 else -3))
	await sec(1.0)
	ok("hedef puana ulaşan kazandı", g.over and md.sonuc.w == 0 and md.puan[0] == KR.hedef, md.puan)
	await sec(2.0)
	ok("sonuç ekranı açılıyor", g.hud.end != null)
	ok("takım doğru", a.takim in [0, 1])


func _t_kale() -> void:
	await _ortak()
	var sv: Array = md.takim(md.savunan())
	var sl: Array = md.takim(1 - md.savunan())
	ok("hazırlık süresi işliyor", md.hazirlik())
	_place(sl[0], Vector3(0, 0, 20))
	await sec(0.2)
	ok("saldıran hazırlıkta kampta kalıyor", sl[0].position.z > 45.0, sl[0].position.z)
	g.up(sv[0], "c_md", ["c_barikat", [sv[0].global_position, 0.0]])
	await sec(0.1)
	ok("savunan barikat kurdu, 2 kaldı", g.walls.size() == 1 and md.barikat[sv[0].slot] == 2)
	g.up(sl[0], "c_md", ["c_barikat", [sl[0].global_position, 0.0]])
	ok("saldıran barikat kuramıyor", g.walls.size() == 1)
	await sec(18.6)
	ok("duvar hakkı 18 saniyede doluyor", md.barikat[sv[0].slot] == 3, md.barikat[sv[0].slot])
	ok("savunan 50 zırhla başlıyor", sv[1].armor == 50.0, sv[1].armor)
	# önizleme: ilk basış gösterir, ikincisi kurar
	var c: Node = g.cam_ctl
	if g.me.takim == md.savunan():
		_place(g.me, Vector3(3, 0, -9))
		g.me.yaw = PI
		await sec(0.2)
		c.kur_tikla("kale")
		ok("ilk basış yalnız gösteriyor", g.walls.size() == 1 and c.kur == "kale" and c._kur_n != null)
		var yer_: Vector3 = c._kur_n.position
		ok("boş yerde yeşil", c.kur_ok)
		c.kur_tikla("kale")
		await sec(0.1)
		var son: Node3D = g.walls[g.walls.keys().max()].b
		ok("ikinci basış gösterilen yere kuruyor", g.walls.size() == 2 and son.position.distance_to(yer_) < 0.15 and c.kur == "", son.position.distance_to(yer_))
		c.kur_tikla("kale")
		ok("dolu yerde kırmızı", not c.kur_ok)
		c.kur_birak()
	g._hurt(sv[1], 50.0, sl[0].slot, "tufek", false)
	ok("hazırlıkta hasar yok", sv[1].hp == 100.0)
	md.bas = g.t - Db.TAKIM.kale.hazirlik
	await sec(0.2)
	ok("saldırı başladı, 16 doğma hakkı", not md.hazirlik() and md.hak == 16, md.hak)
	var s := Vector3(md.yer.sancak.x, 0, md.yer.sancak.y)
	for i in sv.size():
		_place(sv[i], s + Vector3(-9 + i * 6, 0, -12))
	_place(sl[0], s + Vector3(3, 0, 0))
	await sec(3.0)
	ok("halkada tek başına: ilerliyor", md.ilerleme > 2.0, md.ilerleme)
	var x: float = md.ilerleme
	_place(sv[0], s + Vector3(-3, 0, 0))
	await sec(1.0)
	ok("savunan girince duruyor", md.ilerleme - x < 0.4, md.ilerleme)
	_hazir(sl[1])
	g._hurt(sl[1], 500.0, sv[0].slot, "tufek", false)
	ok("saldıranın ölümü hak düşürüyor", md.hak == 15, md.hak)
	await sec(7.4)
	ok("saldıran 7 saniyede doğdu", sl[1].alive)
	_place(sv[0], s + Vector3(-9, 0, -12))
	md.ilerleme = 29.5
	await sec(1.0)
	ok("sancak alındı, tur bitti", md.bitti and md.kayit.size() == 1 and md.kayit[0][1])
	await sec(9.6)
	_sustur()
	ok("taraflar değişti", md.tur == 1 and md.savunan() == 1 and md.hazirlik() and g.walls.is_empty())
	md.bas = g.t - Db.TAKIM.kale.hazirlik - Db.TAKIM.kale.sure
	await sec(0.4)
	ok("süre bitti, kaleyi alan kazandı", g.over and md.sonuc.w == 1, md.kayit)
	await sec(2.0)
	ok("sonuç ekranı açılıyor", g.hud.end != null)


func _t_botlar() -> void:
	await _ortak()
	var biz: Array = md.takim(0)
	ok("3 kişilik takım, haydutlar bekliyor", biz.size() == 3 and md.takim(1, true).is_empty() and md.takim(1).size() == 11, md.takim(1).size())
	ok("evlerde çanta var", g.bags.size() >= 6, g.bags.size())
	md.dalga_bas = g.t
	await sec(1.0)
	_sustur()
	ok("1. dalga geldi", md.dalga == 1 and md.takim(1, true).size() > 0, md.sag)
	var h: Node = md.takim(1, true)[0]
	ok("haydut yolun başında doğuyor", Vector2(h.position.x, h.position.z).length() > 55.0)
	_hazir(biz[1])
	g._hurt(biz[1], 40.0, h.slot, "tufek", false)
	ok("haydut hasarı azaltılmış (orta: 0,45)", is_equal_approx(biz[1].hp, 82.0), biz[1].hp)
	var hk: int = md.hak
	g._hurt(biz[1], 5000.0, h.slot, "tufek", false)
	ok("ölüm ortak candan düşüyor", md.hak == hk - 1 and hk == 5, md.hak)
	await sec(8.4)
	ok("ortak canla geri döndü", biz[1].alive)
	for i in 60:
		for f in md.takim(1, true):
			g._hurt(f, 5000.0, biz[0].slot, "tufek", false)
		await sec(0.2)
		if md.dalga_bas > 0.0:
			break
	ok("dalga bitti, ara verildi", md.dalga_bas > g.t)
	md.hak = 0
	for f in biz:
		_hazir(f)
		g._hurt(f, 5000.0, h.slot, "tufek", false)
	await sec(0.4)
	ok("herkes ölünce ve can bitince oyun bitti", g.over and md.sonuc.w == 1)
	await sec(2.0)
	ok("sonuç ekranı açılıyor", g.hud.end != null)


func _oldur(v: Node, o: Node) -> void:
	g._hurt(v, 60.0, o.slot, "sniper", false)


func _t_awp() -> void:
	ok("başta kimse kıpırdayamıyor", g.fighters.all(func(f): return f.frozen))
	await sec(6.4)
	var m: Array = md.takim(0)
	var k: Array = md.takim(1)
	ok("takımlar eşit, tur başladı", m.size() == 4 and k.size() == 4 and md.tur == 0 and not g.me.frozen)
	ok("herkeste yalnız sniper", g.fighters.all(func(f): return f.guns[0].id == "sniper" and f.guns[1] == null and f.weapon() == "sniper" and f.gren.el == 0))
	_gorus(m, k)
	g.me.use_ability(false)
	g.me.drop_gun()
	ok("yetenek yok, silah atılamıyor", g.me.ab_cd <= 0.0 and g.me.guns[0] != null)
	_oldur(m[1], m[0])
	ok("takım arkadaşına zarar yok", m[1].alive and m[1].hp == 100.0)
	_oldur(m[1], k[0])
	ok("tek atış düşürüyor", not m[1].alive)
	await sec(5.0)
	ok("ölen tur bitmeden doğmuyor", not m[1].alive and not md.bitti)
	for f in k:
		_oldur(f, m[0])
	await sec(0.4)
	ok("karşı takım bitince tur Mavi'nin", md.bitti and md.puan == [1, 0], md.puan)
	_oldur(m[0], k[0])
	ok("tur arasında ölünmüyor", m[0].alive)
	await sec(4.4)
	ok("herkes geri doğdu, donuk bekliyor", md.tur == 1 and g.fighters.all(func(f): return f.alive and f.frozen and f.hp == 100.0 and f.guns[0].mag == 5))
	await sec(3.2)
	# ölüyken ayrılan oyuncunun yerini bot alır
	_oldur(k[1], m[0])
	k[1].is_bot = false
	k[1].local = false
	g.player_left(k[1].slot)
	ok("ölüyken ayrılanın yerini bot alıyor", k[1].is_bot and k[1].local)
	md.bas = g.t - md.K.sure + 20.0
	await sec(0.3)
	ok("son saniyelerde herkes haritada", md._acik)
	md.bas = g.t - md.K.sure - 1.0
	await sec(0.3)
	ok("süre dolunca kalabalık takım alıyor", md.puan == [2, 0], md.puan)
	md.puan = [6, 0]
	await sec(7.4)
	_sustur()
	for f in k:
		_oldur(f, m[0])
	await sec(0.4)
	ok("7. tur alındı", md.puan == [7, 0] and not g.over, md.puan)
	await sec(4.4)
	ok("maç bitti, Mavi kazandı", g.over and md.sonuc.w == 0)


## İki grup başta birbirini görmemeli.
func _gorus(a: Array, b: Array) -> void:
	var s := 0
	for x in a:
		for y in b:
			if x != y and g.clear_line(x.eye(), y.eye()):
				s += 1
	ok("başta kimse karşısını görmüyor", s == 0, s)


func _t_awptek() -> void:
	await sec(6.4)
	var l: Array = g.fighters
	ok("10 kişi, herkes kendi başına", l.size() == 10 and not g.dost(l[0], l[1]))
	_gorus(l, l)
	for f in l.slice(2):
		_oldur(f, l[0])
	ok("iki kişi kaldı, tur sürüyor", not md.bitti and g.alive_count() == 2)
	_oldur(l[1], l[0])
	await sec(0.4)
	ok("son kalan turu alıyor", md.bitti and md.tekp.get(l[0].slot, 0) == 1, md.tekp)
	await sec(7.6)
	ok("herkes geri doğdu", md.tur == 1 and g.alive_count() == 10)
	_gorus(l, l)
	_oldur(l[0], l[1])
	ok("vurulan bekliyor", not l[0].alive)
	md.tekp[l[3].slot] = 4
	for f in l:
		if f != l[3] and f.alive:
			_oldur(f, l[3])
	await sec(5.0)
	ok("5. turu alan maçı kazanıyor", g.over and md.sonuc.w == l[3].slot)
