extends Node
## Kovalamaca modları: Salgın ve Sıcak Patates (kurallar BENIOKU.md'de).
## Kurallar oda sahibinde yürür; herkes s_ mesajlarıyla aynı durumu tutar.
## Kovalayan: Salgın'da enfekte, Sıcak Patates'te bombacı.

const Db := preload("res://scripts/db.gd")
const A := preload("res://scripts/assets.gd")
const Rig := preload("res://scripts/rig.gd")

const C_SALGIN := Color(0.4, 1.0, 0.3, 1.0)
const C_BOMBA := Color(1.0, 0.25, 0.1, 1.0)
const C_SAKIZ := Color("ff7fc8")
const GO := 3.0                      # BAŞLA! anı (oyun saati)

var game: Node
var kind := "salgin"
var center := Vector2.ZERO
var radius := 110.0
var chase := {}                      # slot -> true
var by := {}                         # slot -> bulaştıran / bombayı veren (-1: oyun)
var since := {}                      # slot -> kovalayan olduğu an
var count := {}                      # slot -> bulaştırma / bomba geçirme sayısı
var drops := {}                      # id -> {k, p, n, m}
var traps := {}                      # id -> {k, p, m, son, sahip}
var bomb_end := -1.0
var round_i := 0
var result := {}

var _next_round := -1.0
var _stages: Array = []              # salgın alanı: [c0, r0, c1, r1, t0, t1]
var _items := {}                     # sunucu: slot -> [eşya, kalan]
var _out := {}                       # sunucu: slot -> alan dışında geçen
var _my_out := 0.0                   # benim alan dışı sürem (ekran için)
var _tick := 0.0
var _drop_t := 0.0
var _push_cd := {}
var _push_safe := {}
var _noback := {}                    # slot -> [geri veremeyeceği, bitiş]
var _pass_cd := {}
var _bombs := {}                     # slot -> başındaki bomba
var _beep := 0.0
var _used := {}                      # bu bilgisayarda tetiklenen muzlar
var _jump_cd := {}
var _rng := RandomNumberGenerator.new()


func setup(g: Node, k: String, seed_: int) -> void:
	game = g
	kind = k
	_rng.seed = seed_ + 5
	radius = Db.SALGIN.r if kind == "salgin" else Db.PATATES.r
	# moda özel haritanın ortasından başlar
	var r := RandomNumberGenerator.new()
	r.seed = seed_ + 7
	center = Vector2.ZERO
	if kind == "salgin":
		var c0 := center
		var r0 := radius
		for s in Db.SALGIN.alan:
			var r1: float = s[2]
			var c1 := c0 + Vector2.from_angle(r.randf() * TAU) * r.randf() * (r0 - r1) * 0.7
			_stages.append([c0, r0, c1, r1, GO + s[0], GO + s[1]])
			c0 = c1
			r0 = r1
		_stages.append([c0, r0, c0, r0, 1e9, 1e9])
		_apply_stage(0)
	else:
		game.s_zone(0, center, radius, center, radius, 1e9, 1e9, 0.0)


## Herkese aynı başlangıç yerleri (tohumdan): alanın içinde, açıkta, birbirinden uzak.
func spots(n: int, seed_: int) -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = seed_ + 11
	var w: Node = game.world
	var out: Array = []
	for i in n:
		var best := Vector3(center.x, w.height(center.x, center.y) + 0.1, center.y)
		var bd := -1.0
		for k in 50:
			var q := center + Vector2.from_angle(r.randf() * TAU) * sqrt(r.randf()) * radius * 0.8
			var y: float = w.height(q.x, q.y)
			if y < w.water_y + 0.5 or w.slope(q.x, q.y) > 0.45 or not w.free_at(q.x, q.y, 1.2):
				continue
			var p := Vector3(q.x, y + 0.1, q.y)
			var d := 999.0
			for o in out:
				d = minf(d, p.distance_to(o))
			if d > bd:
				bd = d
				best = p
		out.append(best)
	return out


func is_chaser(f: Node) -> bool:
	return chase.has(f.slot)


func runners() -> Array:
	return game.fighters.filter(func(x): return x.alive and not chase.has(x.slot))


func reveal() -> bool:
	if kind == "patates":
		return true
	return game.t > GO + Db.SALGIN.sure - Db.SALGIN.goster or (not chase.is_empty() and runners().size() <= 2)


func end_time() -> float:
	return GO + Db.SALGIN.sure


# ------------------------------------------------------------------- akış ---

func s_go() -> void:
	game.started = true
	game.t = 0.0
	# haritanın sabit zıplama yastıkları: herkes kullanır, bitmez
	var no := -1
	for q in game.world.yer.get("yastik", []):
		s_trap(no, "yastik", Vector3(q.x, game.world.height(q.x, q.y), q.y), -1)
		traps[no].son = INF
		no -= 1
	game._count("BAŞLA!")
	if kind == "salgin":
		game.hud.msg("15 saniye sonra enfekteler seçilecek: dağılın!", Ayar.C_TEXT)


func server(dt: float) -> void:
	if game.over:
		return
	var t: float = game.t
	_tick += dt
	if _tick < 0.1:
		return
	var step := _tick
	_tick = 0.0
	# alan dışı
	var z: Array = game.zone_now()
	for f in game.fighters:
		if not f.alive or f.frozen or (kind == "salgin" and chase.has(f.slot)):
			_out.erase(f.slot)
			continue
		if Vector2(f.global_position.x, f.global_position.z).distance_to(z[0]) > z[1]:
			_out[f.slot] = _out.get(f.slot, 0.0) + step
			if _out[f.slot] >= Db.KOVA.alan_disi:
				_out.erase(f.slot)
				if kind == "salgin":
					Net.to_all("s_md", ["s_role", [[f.slot], -1, "alan"]])
				else:
					_eliminate(f, -1, "alan")
		else:
			_out.erase(f.slot)
	if kind == "salgin":
		_server_salgin(t)
	else:
		_server_patates(t)


func _server_salgin(t: float) -> void:
	if chase.is_empty() and t >= GO + Db.SALGIN.kac:
		var l: Array = runners()
		_shuffle(l)
		var n := maxi(1, roundi(l.size() / float(Db.SALGIN.oran)))
		Net.to_all("s_md", ["s_role", [l.slice(0, n).map(func(x): return x.slot), -1, "ilk"]])
		return
	# eşyalar
	if t >= GO and _drop_t == 0.0:
		_drop_t = t
		for i in Db.SALGIN.esya_ilk:
			_spawn_drop(0.0)
	var p := clampf((t - GO) / Db.SALGIN.sure, 0.0, 1.0)
	var every := lerpf(Db.SALGIN.esya_bas, Db.SALGIN.esya_son, smoothstep(0.0, 0.8, p))
	if _drop_t > 0.0 and t - _drop_t > every:
		_drop_t = t
		if drops.size() < Db.SALGIN.esya_en_cok:
			_spawn_drop(p)
	# eşya alma
	for f in runners():
		if f.item != "" or f.frozen:
			continue
		for id in drops:
			var d: Dictionary = drops[id]
			if _near(f.global_position, d.p, 1.4):
				_items[f.slot] = [d.k, d.n]
				Net.to_all("s_md", ["s_got", [id, f.slot]])
				break
	# bitiş
	if not chase.is_empty():
		var left: int = runners().size()
		if left == 0:
			_over("enfekte")
		elif t >= end_time():
			_over("saglam")


func _server_patates(t: float) -> void:
	if bomb_end < 0.0 and _next_round < 0.0:
		_next_round = GO + Db.PATATES.ilk
	if bomb_end < 0.0 and t >= _next_round:
		var l: Array = game.fighters.filter(func(x): return x.alive)
		_shuffle(l)
		var n := maxi(1, int(l.size() / float(Db.PATATES.oran)))
		var dur := _rng.randf_range(Db.PATATES.sure0, Db.PATATES.sure1)
		_next_round = INF
		Net.to_all("s_md", ["s_round", [l.slice(0, n).map(func(x): return x.slot), t + dur, round_i + 1]])
	elif bomb_end > 0.0 and t >= bomb_end:
		var gone: Array = chase.keys()
		Net.to_all("s_md", ["s_explode", [gone]])
		for s in gone:
			var f: Node = game.by_slot[s]
			if f.alive:
				_eliminate(f, by.get(s, -1), "el")
		if game.alive_count() > 1 and not game.over:
			# yeni tur: alan biraz daralır
			var z: Array = game.zone_now()
			var r1 := maxf(Db.PATATES.en_az, z[1] * Db.PATATES.dar)
			var c1: Vector2 = z[0] + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf() * (z[1] - r1) * 0.5
			Net.to_all("s_zone", [round_i, z[0], z[1], c1, r1, t, t + Db.PATATES.ara, 0.0])
			_next_round = t + Db.PATATES.ara


func _eliminate(f: Node, b: int, how: String) -> void:
	var left: int = game.alive_count() - 1
	Net.to_all("s_kill", [f.slot, b, how, left + 1, 0])
	if left <= 1 and not game.over:
		var w := -1
		for x in game.fighters:
			if x.alive and x != f:
				w = x.slot
		_over("tek", w)


func _over(side: String, w: int = -1) -> void:
	game._wait = 0.0
	Net.to_all("s_md", ["s_over", [side, w]])


func _shuffle(l: Array) -> void:
	for i in range(l.size() - 1, 0, -1):
		var j := _rng.randi() % (i + 1)
		var tmp: Variant = l[i]
		l[i] = l[j]
		l[j] = tmp


func _near(a: Vector3, b: Vector3, r: float) -> bool:
	return Vector2(a.x - b.x, a.z - b.z).length() < r and absf(a.y - b.y) < 2.0


# --------------------------------------------------------------- dokunma ---

## Sunucu: dokunma / itme / sakız isabeti. Yakınlığı kendi gördüğü konumla, gecikme payıyla denetler.
func on_hit(f: Node, v: Node, w: String) -> void:
	if game.over or not f.alive or not v.alive or f.frozen:
		return
	var t: float = game.t
	if w == "sakiz":
		if game.log_on:
			print("%.1f SAKIZ isabet %s" % [t, v.ad])
		if chase.has(v.slot) and not chase.has(f.slot):
			Net.to_all("s_md", ["s_slow", [v.slot, f.slot]])
		return
	if w != "bicak":
		return
	var d: float = Vector2(f.global_position.x - v.global_position.x, f.global_position.z - v.global_position.z).length()
	if chase.has(f.slot):
		if chase.has(v.slot) or d > Db.KOVA.dokun + Db.KOVA.pay:
			return
		if kind == "salgin":
			Net.to_all("s_md", ["s_role", [[v.slot], f.slot, "dokundu"]])
		else:
			var nb: Array = _noback.get(f.slot, [-1, 0.0])
			if (nb[0] == v.slot and t < nb[1]) or t < _pass_cd.get(f.slot, 0.0):
				return
			Net.to_all("s_md", ["s_pass", [f.slot, v.slot]])
	elif kind == "salgin":
		if d > Db.KOVA.it + Db.KOVA.pay or t < _push_safe.get(v.slot, 0.0) or t < _push_cd.get(f.slot, 0.0):
			return
		if game.log_on:
			print("%.1f ITME %s -> %s" % [t, f.ad, v.ad])
		_push_safe[v.slot] = t + Db.KOVA.it_bagisik
		_push_cd[f.slot] = t + Db.KOVA.it_bekle - 0.3
		var dir: Vector3 = v.global_position - f.global_position
		dir.y = 0.0
		Net.to_all("s_push", [v.slot, f.slot, dir.normalized()])


## Dokunma ve itme uzaklığı (vuruşu yapan bilgisayar kullanır).
func reach(f: Node) -> float:
	return Db.KOVA.dokun if chase.has(f.slot) else Db.KOVA.it


func can_swing(f: Node) -> bool:
	return chase.has(f.slot) or kind == "salgin"


func s_role(l: Array, b: int, how: String) -> void:
	var me: Node = game.me
	for s in l:
		var f: Node = game.by_slot[s]
		chase[s] = true
		by[s] = b
		since[s] = game.t
		f.item = ""
		f.item_n = 0
		f.stamina = nefes()
		_items.erase(s)
		f.rig.glow(C_SALGIN)
		game.fx.burst(f.chest(), C_SALGIN, {n = 22, hiz = 4.0, omur = 0.7, boy = 0.09})
		Sfx.at("buyu", f.global_position, 0.0, 0.7)
		var o: Node = game.by_slot.get(b)
		if o:
			count[b] = count.get(b, 0) + 1
		# yeni enfekte kısa süre sendeler: zincirleme yakalama olmaz
		if f.local:
			f._stagger = 2.5 if how == "ilk" else 2.0
		f.fire_cd = maxf(f.fire_cd, 2.5 if how == "ilk" else 2.0)
		if game.by_slot.has(b) and game.by_slot[b].local:
			game.by_slot[b]._stagger = Db.KOVA.dokun_dur
		if how != "ilk":
			game.hud.feed(o, f, "alan" if how == "alan" else "bulaştı")
		if f == me:
			game.hud.big("ENFEKTE OLDUN!", 1.6)
			game.hud.msg("Artık sen de kovalıyorsun: sol tıkla dokun.", C_SALGIN)
			Sfx.ui("can_yandi", -2.0, 0.7)
		elif o == me:
			game.hud.hit(false, true)
			Sfx.ui("oldurme", -2.0)
		if game.log_on:
			print("%.1f ENFEKTE %s <- %s (%s)" % [game.t, f.ad, o.ad if o else "-", how])
	if how == "ilk":
		var names: Array = l.map(func(x): return game.by_slot[x].ad)
		game.hud.msg("Enfekte: " + ", ".join(names), C_SALGIN)
		if not chase.has(me.slot):
			game.hud.big("KAÇ!", 1.2)
		Sfx.ui("uyari", -4.0)


func s_pass(a: int, b: int) -> void:
	var fa: Node = game.by_slot[a]
	var fb: Node = game.by_slot[b]
	chase.erase(a)
	chase[b] = true
	by[b] = a
	since[b] = game.t
	count[a] = count.get(a, 0) + 1
	_noback[b] = [a, game.t + Db.PATATES.geri]
	_pass_cd[b] = game.t + 0.5
	fa.rig.glow(Color(0, 0, 0, 0))
	fb.rig.glow(C_BOMBA)
	fb.stamina = nefes()
	_move_bomb(a, b)
	Sfx.at("al", fb.global_position, 2.0, 0.8)
	game.fx.burst(fb.chest(), C_BOMBA, {n = 16, hiz = 4.0, omur = 0.5, boy = 0.08})
	if fb == game.me:
		game.hud.big("BOMBA SENDE!", 1.0)
		Sfx.ui("uyari", -2.0, 1.3)
	elif fa == game.me:
		game.hud.msg("Bombayı %s'e geçirdin." % fb.ad, Ayar.C_TEXT)
		Sfx.ui("isabet", -2.0)
	if game.log_on:
		print("%.1f BOMBA %s -> %s" % [game.t, fa.ad, fb.ad])


func s_round(l: Array, end: float, i: int) -> void:
	round_i = i
	bomb_end = end
	for s in chase.keys():
		_drop_bomb(s)
	chase = {}
	for s in l:
		var f: Node = game.by_slot[s]
		chase[s] = true
		by[s] = -1
		since[s] = game.t
		f.stamina = nefes()
		f.rig.glow(C_BOMBA)
		_add_bomb(s)
	game.hud.big("TUR %d" % i, 1.0)
	if chase.has(game.me.slot):
		game.hud.msg("Bomba sende! Birine dokunup geçir.", C_BOMBA)
		Sfx.ui("uyari", -2.0, 1.3)
	if game.log_on:
		print("%.1f TUR %d bombacilar %s" % [game.t, i, str(l.map(func(x): return game.by_slot[x].ad))])


func s_explode(l: Array) -> void:
	bomb_end = -1.0
	for s in l:
		var f: Node = game.by_slot[s]
		game.fx.boom(f.global_position + Vector3(0, 0.8, 0))
		Sfx.at("patlama", f.global_position)
		f.rig.glow(Color(0, 0, 0, 0))
		_drop_bomb(s)
		if f == game.me or game.me.global_position.distance_to(f.global_position) < 12.0:
			game.cam_ctl.add_trauma(0.5)
	chase = {}


func s_slow(v: int, b: int) -> void:
	var f: Node = game.by_slot[v]
	f.slow_t = Db.ITEMS.sakiz.yavas
	game.fx.burst(f.chest(), C_SAKIZ, {n = 18, hiz = 3.0, omur = 0.8, boy = 0.1})
	Sfx.at("tahta", f.chest(), -4.0, 1.8)
	if b == game.me.slot:
		game.hud.hit(false, false)
	if f == game.me:
		game.hud.msg("Sakıza yapıştın, yavaşladın!", C_SAKIZ)


func s_over(side: String, w: int) -> void:
	game.over = true
	game.winner = w
	result = {side = side, w = w}
	var me: Node = game.me
	var won := false
	if kind == "salgin":
		won = (side == "saglam") == (not chase.has(me.slot))
		for f in game.fighters:
			f.place = 2 if chase.has(f.slot) == (side == "saglam") else 1
	else:
		won = w == me.slot
		if game.by_slot.has(w):
			game.by_slot[w].place = 1
	for s in _bombs.keys():
		_drop_bomb(s)
	game.hud.over(w)
	if game.log_on:
		print("%.1f SONUC %s kazanan=%d enfekte=%d" % [game.t, side, w, chase.size()])
	Sfx.ui("kazandin", -3.0 if won else -8.0, 1.0 if won else 0.8)


func _add_bomb(s: int) -> void:
	_drop_bomb(s)
	var f: Node = game.by_slot[s]
	var b := Node3D.new()
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.2
	sm.height = 0.4
	sm.radial_segments = 10
	sm.rings = 6
	body.mesh = sm
	body.material_override = A.color(Color("2a2730"))
	b.add_child(body)
	var fuse := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.07, 0.12, 0.07)
	fuse.mesh = bm
	fuse.position.y = 0.23
	fuse.material_override = A.color(Color("ffb52e"), 3.0)
	fuse.name = "fitil"
	b.add_child(fuse)
	b.position.y = 2.45
	f.rig.add_child(b)
	_bombs[s] = b


func _drop_bomb(s: int) -> void:
	if _bombs.has(s):
		if is_instance_valid(_bombs[s]):
			_bombs[s].queue_free()
		_bombs.erase(s)


func _move_bomb(a: int, b: int) -> void:
	_drop_bomb(a)
	_add_bomb(b)


# ---------------------------------------------------------------- eşyalar ---

func _spawn_drop(p: float) -> void:
	var w := {sakiz = 1.0, barikat = 1.0, muz = 1.0, yastik = lerpf(0.15, 1.3, p)}
	var tot := 0.0
	for k in w:
		tot += w[k]
	var x := _rng.randf() * tot
	var k := "sakiz"
	for q in w:
		x -= w[q]
		if x <= 0.0:
			k = q
			break
	var z: Array = game.zone_now()
	var cand: Array = []
	for s in game.world.house_spots + game.world.bag_spots:
		if Vector2(s.x, s.z).distance_to(z[0]) < z[1] - 4.0:
			var ok := true
			for d in drops.values():
				if d.p.distance_to(s) < 6.0:
					ok = false
					break
			if ok:
				cand.append(s)
	if cand.is_empty():
		return
	var pos: Vector3 = cand[_rng.randi() % cand.size()]
	Net.to_all("s_md", ["s_drop", [game._new_id(), k, pos, Db.ITEMS[k].get("n", 1)]])


func s_drop(id: int, k: String, p: Vector3, n: int) -> void:
	var root := Node3D.new()
	var m := A.inst("w_sakiz" if k == "sakiz" else "e_" + k)
	m.scale = Vector3.ONE * (3.2 if k == "sakiz" else 2.6)
	m.position.y = 0.7
	root.add_child(m)
	var ring := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.55
	cm.bottom_radius = 0.55
	cm.height = 0.04
	cm.radial_segments = 16
	ring.mesh = cm
	ring.material_override = A.color(Color(1.0, 0.9, 0.5, 0.35), 1.5, true)
	ring.position.y = 0.03
	root.add_child(ring)
	game.add_child(root)
	root.position = p
	drops[id] = {k = k, p = p, n = n, m = m, root = root}


func s_got(id: int, slot: int) -> void:
	var d: Dictionary = drops.get(id, {})
	if d.is_empty():
		return
	drops.erase(id)
	d.root.queue_free()
	var f: Node = game.by_slot[slot]
	f.item = d.k
	f.item_n = d.n
	Sfx.at("al", d.p, -2.0, 1.2)
	if f == game.me:
		game.hud.msg("%s aldın  •  %s ile kullan" % [Db.ITEMS[d.k].ad, Ayar.key_name("yetenek")], Ayar.C_GOLD)


## T: elindekini yerdekiyle değiştir.
func interact(pressed: bool) -> bool:
	var me: Node = game.me
	if not pressed or not me.alive or chase.has(me.slot) or me.item == "":
		return true
	var id := near_drop(me)
	if id >= 0:
		game.up(me, "c_md", ["c_swap", [id]])
	return true


func bakis(_f: Node, p: Vector3) -> float:
	return atan2(p.x - center.x, p.z - center.y)


func near_drop(f: Node) -> int:
	var best := -1
	var bd := 2.4
	for id in drops:
		var d: float = drops[id].p.distance_to(f.global_position)
		if d < bd:
			bd = d
			best = id
	return best


func c_swap(slot: int, id: int) -> void:
	var f: Node = game.by_slot[slot]
	var d: Dictionary = drops.get(id, {})
	if d.is_empty() or not f.alive or chase.has(slot) or d.p.distance_to(f.global_position) > 2.4 + Db.KOVA.pay:
		return
	var old: Array = _items.get(slot, ["", 0])
	_items[slot] = [d.k, d.n]
	Net.to_all("s_md", ["s_got", [id, slot]])
	if old[0] != "" and old[1] > 0:
		Net.to_all("s_md", ["s_drop", [game._new_id(), old[0], d.p, old[1]]])


## Q: eşyayı kullan. Oyuncunun ya da botun kendi bilgisayarında çalışır.
func use_item(f: Node) -> void:
	if f.item == "" or chase.has(f.slot) or not f.alive or f.frozen or f.mode != Rig.Mode.GROUND or game.over:
		return
	var k: String = f.item
	if k == "sakiz":
		if f.fire_cd > 0.0:
			return
		var W: Dictionary = Db.WEAPONS.sakiz
		f.fire_cd = f._atis_arasi(W)
		var side: Vector3 = f.aim_dir.cross(Vector3.UP).normalized()
		var up := side.cross(f.aim_dir)
		var from: Vector3 = f.fire_from()
		var dirs := PackedVector3Array([(f.aim_dir + up * tan(f.zero("sakiz"))).normalized()])
		game.up(f, "c_fire", [Db.WEAPON_ORDER.find("sakiz"), from, dirs])
		game.show_shot(f, "sakiz", from, dirs)
	f.item_n -= 1
	if f.item_n <= 0:
		f.item = ""
	if game.log_on:
		print("%.1f ESYA %s %s" % [game.t, f.ad, k])
	# oyuncu barikatı önizlediği yere, önüne kurar; bot kaçarken arkasına
	var one: bool = k == "barikat" and f.mine and not game.auto
	game.up(f, "c_md", ["c_use", [k, f.global_position, f.yaw + (PI if one else 0.0)]])


func c_use(slot: int, k: String, pos: Vector3, yaw: float) -> void:
	var f: Node = game.by_slot[slot]
	var it: Array = _items.get(slot, ["", 0])
	if it[0] != k or it[1] <= 0 or not f.alive or chase.has(slot) or pos.distance_to(f.global_position) > 6.0:
		return
	it[1] -= 1
	_items[slot] = it
	Net.to_all("s_md", ["s_used", [slot, k if it[1] > 0 else "", it[1]]])
	var back := Basis(Vector3.UP, yaw) * Vector3(0, 0, 1)
	match k:
		"barikat":
			Net.to_all("s_md", ["s_wall", [pos + back * Db.DUVAR_ILERI, yaw, game._new_id()]])
		"muz":
			Net.to_all("s_md", ["s_trap", [game._new_id(), "muz", pos + back * 1.1, slot]])
		"yastik":
			Net.to_all("s_md", ["s_trap", [game._new_id(), "yastik", pos, slot]])


func s_used(slot: int, k: String, n: int) -> void:
	var f: Node = game.by_slot[slot]
	f.item = k
	f.item_n = n


func s_wall(p: Vector3, yaw: float, id: int) -> void:
	game._wall(p, yaw, id, Db.ITEMS.barikat.can, Db.ITEMS.barikat.sure)


func s_trap(id: int, k: String, p: Vector3, owner: int) -> void:
	p.y = game._floor_y(p + Vector3(0, 0.5, 0))
	var m := A.inst("e_" + k)
	m.scale = Vector3.ONE * (2.4 if k == "muz" else 3.0)
	game.add_child(m)
	m.position = p + Vector3(0, 0.08, 0)
	m.rotation.y = randf() * TAU
	traps[id] = {k = k, p = p, m = m, son = game.t + Db.ITEMS[k].omur, sahip = owner}
	Sfx.at("tahta", p, -6.0, 1.4)


func c_trap(_slot: int, id: int) -> void:
	if traps.has(id) and traps[id].k == "muz":
		Net.to_all("s_md", ["s_trap_gone", [id]])


func s_trap_gone(id: int) -> void:
	var tr: Dictionary = traps.get(id, {})
	if tr.is_empty():
		return
	traps.erase(id)
	game.fx.burst(tr.p + Vector3(0, 0.3, 0), Color("f2d64b"), {n = 12, hiz = 3.0, omur = 0.5, boy = 0.08})
	Sfx.at("atilma", tr.p, -2.0, 1.4)
	tr.m.queue_free()


# ------------------------------------------------------------ hareket ---

## Kovalayanın dolu nefesi (sn): enfekteninki bombacıdan uzundur.
func nefes() -> float:
	return Db.SALGIN.nefes if kind == "salgin" else Db.KOVA.nefes


## Hız çarpanı: kovalayanın nefesli koşusu ve sakız yavaşlatması.
func speed_k(f: Node, sprint: bool, dt: float) -> float:
	var k := 1.0
	if chase.has(f.slot):
		if sprint and f.stamina > 0.0 and not f.winded:
			k = Db.KOVA.hiz if kind == "salgin" else 1.15
			f.stamina = maxf(f.stamina - dt, 0.0)
			if f.stamina <= 0.0:
				f.winded = true
		else:
			f.stamina = minf(f.stamina + dt * nefes() / Db.KOVA.nefes_dol, nefes())
			if f.stamina > nefes() * 0.35:
				f.winded = false
	if f.slow_t > 0.0:
		f.slow_t -= dt
		k *= Db.ITEMS.sakiz.k
	return k


## Kaçan engelden biraz daha çevik atlar. Enfekte az yavaşlar, bombacı daha çok takılır.
func atlama_k(f: Node) -> float:
	return (1.12 if kind == "salgin" else 1.55) if chase.has(f.slot) else 0.9


func _physics_process(_dt: float) -> void:
	if not game.started:
		return
	var t: float = game.t
	# zamanla alan
	if kind == "salgin":
		var i: int = game.zone.i
		if i < _stages.size() - 1 and t > _stages[i][5]:
			_apply_stage(i + 1)
	# tuzaklar ve yastıklar: kendi yönettiğim karakterler için
	for id in traps.keys():
		var tr: Dictionary = traps[id]
		if t > tr.son:
			tr.m.queue_free()
			traps.erase(id)
			continue
		for f in game.fighters:
			if not f.local or not f.alive or f.frozen or f.mode != Rig.Mode.GROUND:
				continue
			if not _near(f.global_position, tr.p, 0.95):
				continue
			if tr.k == "muz" and chase.has(f.slot) and not _used.has(id):
				_used[id] = true
				f._stagger = Db.ITEMS.muz.sendele
				f.velocity += Basis(Vector3.UP, f.yaw) * Vector3(0, 0, -5.0)
				f.rig.squash(0.3)
				game.up(f, "c_md", ["c_trap", [id]])
				if f == game.me:
					game.cam_ctl.add_trauma(0.35)
					game.hud.msg("Muz kabuğuna bastın!", Color("f2d64b"))
			elif tr.k == "yastik" and t > _jump_cd.get(f.slot, 0.0) and f.is_on_floor():
				_jump_cd[f.slot] = t + 0.8
				f.velocity.y = Db.ITEMS.yastik.guc
				f.position.y += 0.05
				f._was_floor = false
				f.rig.squash(-0.4)
				Sfx.at("atilma", f.global_position, 0.0, 0.6)
	# benim alan dışı sürem
	var me: Node = game.me
	var z: Array = game.zone_now()
	if me.alive and not (kind == "salgin" and chase.has(me.slot)) and Vector2(me.global_position.x, me.global_position.z).distance_to(z[0]) > z[1]:
		_my_out += _dt
	else:
		_my_out = 0.0


func _apply_stage(i: int) -> void:
	var s: Array = _stages[i]
	game.s_zone(i, s[0], s[1], s[2], s[3], s[4], s[5], 0.0)


func _process(dt: float) -> void:
	var t: float = game.t
	for id in drops:
		var d: Dictionary = drops[id]
		d.m.rotation.y += dt * 1.6
		d.m.position.y = 0.7 + sin(t * 2.4 + id) * 0.12
	# bombanın fitili yanıp söner, son saniyelerde hızlanır
	if bomb_end > 0.0:
		var left := bomb_end - t
		var rate := 2.0 if left > 5.0 else lerpf(10.0, 3.0, left / 5.0)
		for s in _bombs:
			var b: Node3D = _bombs[s]
			if is_instance_valid(b):
				b.get_node("fitil").visible = fmod(t * rate, 1.0) < 0.5
				b.position.y = 2.45 + sin(t * 5.0) * 0.05
		_beep -= dt
		if _beep <= 0.0 and left > 0.0:
			_beep = 1.0 if left > 5.0 else lerpf(0.12, 0.5, left / 5.0)
			var mine: bool = chase.has(game.me.slot)
			if left <= 5.0 or mine:
				Sfx.ui("yaris_iyi", -12.0 if not mine else -6.0, 1.9 if left <= 5.0 else 1.5)


# ------------------------------------------------------------------ ekran ---

func hud_draw(h: Node, S: Vector2) -> void:
	var me: Node = game.me
	var t: float = game.t
	var c := S * 0.5
	# sağ üst: sayılar
	h._box(Rect2(S.x - 236, 24, 212, 50), Color(Ayar.C_BG, 0.5), Color(Ayar.C_LINE, 0.6))
	if kind == "salgin":
		var sag: int = runners().size()
		var enf: int = chase.size()
		h._t(Vector2(S.x - 206, 60), str(sag), 30, Ayar.C_TEXT, 1, true)
		h._t(Vector2(S.x - 186, 56), "Sağlam", 17, Ayar.C_TEXT)
		h._t(Vector2(S.x - 100, 60), str(enf), 30, C_SALGIN, 1, true)
		h._t(Vector2(S.x - 80, 56), "Enfekte", 17, C_SALGIN.lightened(0.3))
	else:
		h._t(Vector2(S.x - 150, 60), str(game.alive_count()), 30, Ayar.C_TEXT, 1, true)
		h._t(Vector2(S.x - 126, 56), "KALDI", 18, Ayar.C_TEXT)
	# üst orta: süre
	var top := ""
	var col := Ayar.C_TEXT
	var big := false
	if not game.started or t < GO:
		top = ""
	elif kind == "salgin":
		if chase.is_empty():
			top = "Enfekte seçilecek: %d" % ceili(GO + Db.SALGIN.kac - t)
			col = C_SALGIN
		else:
			var left := maxf(end_time() - t, 0.0)
			top = "%d:%02d" % [int(left) / 60, int(left) % 60]
			big = true
	elif bomb_end > 0.0:
		var left := maxf(bomb_end - t, 0.0)
		top = str(ceili(left))
		col = C_BOMBA if left <= 5.0 else Ayar.C_TEXT
		big = true
	elif not game.over:
		top = "Yeni tur geliyor"
	if top != "":
		var w := 170.0 if big else 330.0
		h._box(Rect2(c.x - w * 0.5, 20, w, 52), Color(Ayar.C_BG, 0.5), Color(Ayar.C_LINE, 0.6))
		h._t(Vector2(c.x, 58), top, 36 if big else 22, col, 1, big)
		if kind == "patates" and bomb_end > 0.0:
			h._t(Vector2(c.x, 92), "Tur %d  •  %d bomba" % [round_i, chase.size()], 17, Ayar.C_DIM, 1)
	# rol
	if me.alive and game.started and t >= GO and not game.over:
		var s := ""
		var rc := Ayar.C_TEXT
		if chase.has(me.slot):
			if kind == "salgin":
				s = "ENFEKTESİN  •  sol tıkla dokun"
				rc = C_SALGIN
			else:
				s = "BOMBA SENDE!  •  birine dokun"
				rc = Color(C_BOMBA, 0.6 + 0.4 * absf(sin(t * 6.0)))
		elif kind == "salgin" and not chase.is_empty():
			s = "Sağlamsın  •  kaç, it, eşya topla"
		elif kind == "patates" and bomb_end > 0.0:
			s = "Bombacılardan kaç"
		if s != "":
			h._t(Vector2(c.x, 124), s, 22, rc, 1)
		if reveal() and kind == "salgin" and chase.has(me.slot):
			h._t(Vector2(c.x, 152), "Sağlamlar haritada görünüyor", 18, C_SALGIN.lightened(0.3), 1)
	if not me.alive:
		return
	# alan dışı uyarısı
	if _my_out > 0.3:
		var left := maxf(Db.KOVA.alan_disi - _my_out, 0.0)
		h._t(Vector2(c.x, S.y * 0.3), "ALANA DÖN!  %d" % ceili(left), 34, Ayar.C_RED, 1)
	# alt orta: nefes
	if chase.has(me.slot):
		var w := 300.0
		var x := c.x - w * 0.5
		var y := S.y - 46.0
		h._box(Rect2(x - 3, y - 3, w + 6, 18), Color(Ayar.C_BG, 0.5), Color(Ayar.C_LINE, 0.6))
		var k: float = me.stamina / nefes()
		h.draw.draw_rect(Rect2(x, y, w * k, 12), (Color("a0a0a0") if me.winded else (C_SALGIN if kind == "salgin" else C_BOMBA)))
		h._t(Vector2(c.x, y - 10), "Nefes  •  %s ile hızlı koş" % Ayar.key_name("kos"), 16, Color(1, 1, 1, 0.75), 1)
	if me.slow_t > 0.0:
		h._t(Vector2(c.x, S.y - 80), "Yavaşladın", 20, C_SAKIZ, 1)
	# sol alt: eşya ve itme
	if kind == "salgin" and not chase.has(me.slot):
		var x := 28.0
		var y := S.y - 122.0
		var ww := 72.0
		if me.item != "":
			var ic: String = "w_sakiz" if me.item == "sakiz" else "s_e_" + me.item
			h._icon(ic, Rect2(x, y, ww * (1.6 if me.item == "sakiz" else 1.0), ww), 0.95)
			if me.item_n > 1:
				h._t(Vector2(x + ww * 1.6 + 4, y + 16), str(me.item_n), 16, Color(1, 1, 1, 0.85), 2, true)
			h._t(Vector2(x, y + ww + 26), Ayar.key_name("yetenek") + "  " + Db.ITEMS[me.item].ad, 20, Color(1, 1, 1, 0.9))
		else:
			h._t(Vector2(x, y + ww + 26), "Eşya yok", 20, Color(1, 1, 1, 0.45))
		var cd: float = me.fire_cd
		var px := x + 230.0
		h._t(Vector2(px, y + ww + 26), "Sol tık: it" + ("  %d" % ceili(cd) if cd > 0.7 else ""), 20, Color(1, 1, 1, 0.8 if cd <= 0.7 else 0.35))
		var id := near_drop(me)
		if id >= 0 and me.item != "":
			h._t(Vector2(c.x, S.y * 0.5 + 110), "%s  %s ile değiştir" % [Ayar.key_name("al"), Db.ITEMS[drops[id].k].ad], 20, Ayar.C_TEXT, 1)


func help_lines() -> Array:
	if kind == "patates":
		return [["ates", "Bomba sendeyse dokun"], ["kos", "Hızlı koş (bombacı: nefesli)"], ["zipla", "Zıpla"]]
	return [["ates", "Dokun (enfekte) / it (sağlam)"], ["yetenek", "Eşyayı kullan"], ["al", "Eşyayı değiştir"], ["kos", "Koş (enfekte: nefesli)"], ["zipla", "Zıpla"]]


## Küçük haritaya: yakındaki eşyalar, bombacılar, sona doğru sağlamlar.
func map_draw(map: Control, to: Callable, p: Vector3, s: Vector2) -> void:
	var me: Node = game.me
	for d in drops.values():
		if Vector2(d.p.x - p.x, d.p.z - p.z).length() < 45.0:
			var q: Vector2 = to.call(Vector2(d.p.x, d.p.z))
			map.draw_rect(Rect2(q - Vector2(4, 4), Vector2(8, 8)), Color("2a1a08"))
			map.draw_rect(Rect2(q - Vector2(3, 3), Vector2(6, 6)), Ayar.C_GOLD)
	var spect: bool = not me.alive
	for f in game.fighters:
		if not f.alive or f == me:
			continue
		var col := Color.TRANSPARENT
		if kind == "patates" and chase.has(f.slot):
			col = C_BOMBA
		elif kind == "salgin" and not chase.has(f.slot) and (spect or (chase.has(me.slot) and reveal())):
			col = Color.WHITE
		elif kind == "salgin" and chase.has(f.slot) and spect:
			col = C_SALGIN
		if col.a > 0.0:
			var q: Vector2 = (to.call(Vector2(f.global_position.x, f.global_position.z)) as Vector2).clamp(Vector2(7, 7), s - Vector2(7, 7))
			map.draw_rect(Rect2(q - Vector2(5, 5), Vector2(10, 10)), Color("14211c"))
			map.draw_rect(Rect2(q - Vector2(4, 4), Vector2(8, 8)), col)


## Maç sonu tablosu.
func over_panel(h: Node, v: Control) -> void:
	var me: Node = game.me
	var side: String = result.get("side", "")
	if kind == "salgin":
		var won: bool = (side == "saglam") == (not chase.has(me.slot))
		h._label(v, ("KAZANDIN!  " if won else "") + ("Sağlamlar kazandı" if side == "saglam" else "Enfekteler kazandı"), 42, Ayar.C_GOLD if won else Ayar.C_TEXT)
	else:
		var wf: Node = game.by_slot.get(result.get("w", -1))
		h._label(v, "KAZANDIN!" if wf == me else ("%s kazandı" % wf.ad if wf else "Kazanan yok"), 42, Ayar.C_GOLD)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = minf(46.0 + game.fighters.size() * 41.0, 560.0)
	v.add_child(sc)
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 30)
	g.add_theme_constant_override("v_separation", 3)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(g)
	var of := {}
	for s in by:
		if by[s] >= 0 and kind == "salgin":
			if not of.has(by[s]):
				of[by[s]] = []
			of[by[s]].append(game.by_slot[s].ad)
	var l: Array = game.fighters.duplicate()
	if kind == "salgin":
		for hd in ["Oyuncu", "Durum", "Bulaştırdıkları", "Ona bulaştıran"]:
			h._label(g, hd, 16, Ayar.C_DIM)
		var start := GO + Db.SALGIN.kac
		l.sort_custom(func(a, b):
			var ta: float = since.get(a.slot, INF)
			var tb: float = since.get(b.slot, INF)
			return ta > tb if ta != tb else count.get(a.slot, 0) > count.get(b.slot, 0))
		for f in l:
			var c := Ayar.C_GOLD if f == me else Ayar.C_TEXT
			var hb := HBoxContainer.new()
			g.add_child(hb)
			h._pic(hb, "k_%d" % f.ch, Vector2(38, 38))
			h._label(hb, f.ad + (" (bot)" if f.is_bot else ""), 19, c)
			if chase.has(f.slot):
				var b: int = by.get(f.slot, -1)
				var alive_t := maxf(since[f.slot] - start, 0.0)
				h._label(g, "İlk enfekte" if b < 0 and alive_t < 1.0 else "Enfekte (%d:%02d)" % [int(alive_t) / 60, int(alive_t) % 60], 18, C_SALGIN.lightened(0.2))
			else:
				h._label(g, "Sağ kaldı", 18, Color("7fd06a"))
			var kl: Label = h._label(g, ", ".join(of.get(f.slot, ["-"])), 17, Ayar.C_TEXT if of.has(f.slot) else Ayar.C_DIM.darkened(0.4))
			kl.custom_minimum_size.x = 320
			kl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var b2: int = by.get(f.slot, -1)
			h._label(g, game.by_slot[b2].ad if b2 >= 0 else ("Alan" if chase.has(f.slot) and since[f.slot] > start + 1.0 else "-"), 17, Ayar.C_TEXT)
	else:
		for hd in ["Sıra", "Oyuncu", "Bomba geçirme", "Elenme"]:
			h._label(g, hd, 16, Ayar.C_DIM)
		var how := {}
		for k in game.klog:
			how[k[0]] = k
		l.sort_custom(func(a, b): return a.place < b.place)
		for f in l:
			var c := Ayar.C_GOLD if f == me else Ayar.C_TEXT
			h._label(g, str(f.place), 19, c)
			var hb := HBoxContainer.new()
			g.add_child(hb)
			h._pic(hb, "k_%d" % f.ch, Vector2(38, 38))
			h._label(hb, f.ad + (" (bot)" if f.is_bot else ""), 19, c)
			h._label(g, str(count.get(f.slot, 0)), 19, c)
			var e := "Kazandı" if f.place == 1 else "-"
			if how.has(f.slot):
				var k: Array = how[f.slot]
				e = "Alandan çıktı" if k[2] == "alan" else ("Patladı (%s verdi)" % game.by_slot[k[1]].ad if k[1] >= 0 else "Patladı")
			h._label(g, e, 17, Color("7fd06a") if f.place == 1 else Ayar.C_TEXT)
