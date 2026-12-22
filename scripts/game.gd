extends Node3D
## Maçın kendisi. c_ ile başlayanlar sunucuda çalışır (istemciden istek),
## s_ ile başlayanlar bütün bilgisayarlarda çalışır (sunucunun kararı).
##
## Akış: seçim adası (phase 0) -> çanta alan ışınlanır -> herkes yerine gelince maç (phase 1).

const Db := preload("res://scripts/db.gd")
const World := preload("res://scripts/world.gd")
const Island := preload("res://scripts/island.gd")
const Fighter := preload("res://scripts/fighter.gd")
const Rig := preload("res://scripts/rig.gd")
const Bag := preload("res://scripts/bag.gd")
const Fx := preload("res://scripts/fx.gd")
const Nav := preload("res://scripts/nav.gd")
const Bot := preload("res://scripts/bot.gd")
const Ctl := preload("res://scripts/player_ctl.gd")
const Hud := preload("res://scripts/hud.gd")
const A := preload("res://scripts/assets.gd")

signal ready_to_play
signal loading(k: float)

var cfg := {}
var server := false
var world: World
var isle: Island
var fx: Fx
var nav: Nav
var hud: Hud
var cam_ctl: Ctl
var fighters: Array = []          # sıra = dizideki yer, slot ile bul
var by_slot := {}
var me: Fighter
var bags := {}
var phase := 0
var t := 0.0                      # evrenin saati (sunucununki); her evre 0'dan başlar
var started := false
var over := false
var winner := -1
var died_at := 0
var klog: Array = []              # [ölen, öldüren, neyle]
var log_on := false
var auto := false                 # test: benim oyuncumu da bot yönetir

var rng := RandomNumberGenerator.new()
var zone := {i = -1, c0 = Vector2.ZERO, r0 = Db.MAP_R, c1 = Vector2.ZERO, r1 = Db.MAP_R, t0 = 1e9, t1 = 1e9, dmg = 1.0}
var smokes: Array = []            # [konum, yarıçap, bitiş]
var fires: Array = []             # sunucu: [konum, bitiş, sahibi, sayaç]
var shots: Array = []             # küçük haritadaki silah sesi izleri [konum, zaman]
var walls := {}                   # tahta siperler: id -> {b, hp}
var bullets: Array = []
var _throws: Array = []
var _inv := {}                    # slot -> son bilinen envanter
var _credit := {}                 # sunucu: "slot:silah" -> onay bekleyen mermi
var _due := {}                    # sunucu: slot -> ışınlanma zamanı
var _spots: Array = []            # kullanılan başlangıç yerleri
var _push_safe := {}
var _next_id := 1
var _snap_t := 0.0
var _state_t := 0.0
var _race_t := 0.0
var _zone_tick := 0.0
var _drops := 0
var _wait := 0.0
var _all_placed := 0.0
var _path_budget := 0
var _zone_mesh: MeshInstance3D
var _my_bag := -1
var mode := "klasik"
var md: Node = null               # klasik dışındaki modların kuralları
var kova: Node = null             # = md, kovalamaca modunda (mode_kova.gd)
var tk: Node = null               # = md, takım modunda (mode_takim.gd)


func setup(c: Dictionary) -> void:
	cfg = c
	mode = cfg.get("mode", "klasik")
	server = Net.multiplayer.is_server()
	rng.randomize()
	if cfg.get("test", false):
		rng.seed = cfg.seed


func _ready() -> void:
	# kurulum karelere yayılır; bitene kadar döngüler durur
	set_process(false)
	set_physics_process(false)
	var awp := mode in ["awp", "awptek"]
	if mode == "klasik":
		world = World.new()
	else:
		world = preload("res://scripts/world_awp.gd").new() if awp else preload("res://scripts/world_mod.gd").new()
		world.harita = cfg.get("harita", mode)
		if mode == "awptek":
			world.tek = true
	add_child(world)
	await world.build(cfg.seed, func(k: float) -> void: loading.emit(k * 0.7))
	loading.emit(0.75)
	if mode == "klasik":
		isle = Island.new()
		add_child(isle)
		isle.build(cfg.seed, cfg.list.size())
	add_child(preload("res://scripts/quality.gd").new())
	fx = Fx.new()
	add_child(fx)
	_make_zone_mesh()
	# kovalamaca modları: ada yok, herkes alanda rastgele yerde ve rastgele görünüşle başlar
	var spots: Array = []
	var looks: Array = []
	if mode != "klasik":
		phase = 1
		if mode in Db.TAKIM_MODLARI:
			tk = preload("res://scripts/mode_awp.gd").new() if awp else preload("res://scripts/mode_takim.gd").new()
			md = tk
		else:
			kova = preload("res://scripts/mode_kova.gd").new()
			md = kova
		add_child(md)
		md.setup(self, mode, cfg.seed)
		spots = md.spots(cfg.list.size(), cfg.seed)
		var lr := RandomNumberGenerator.new()
		lr.seed = cfg.seed + 13
		while looks.size() < cfg.list.size():
			var l := range(Db.CHAR_COUNT)
			for i in range(l.size() - 1, 0, -1):
				var j := lr.randi() % (i + 1)
				var tmp: int = l[i]
				l[i] = l[j]
				l[j] = tmp
			looks.append_array(l)
	var sr := RandomNumberGenerator.new()
	sr.seed = cfg.seed + 99
	var a0 := sr.randf() * TAU
	var my_slot: int = Net.me().get("slot", 0)
	var n: int = cfg.list.size()
	for i in n:
		var info: Dictionary = cfg.list[i]
		# herkes adanın kenarından, yüzü ortaya dönük süzülür
		var p := Vector2.from_angle(a0 + TAU * i / n) * (Db.ISLE_R + sr.randf_range(6.0, 12.0))
		var f := Fighter.new()
		f.mine = info.slot == my_slot and not info.bot
		f.local = f.mine or (server and info.bot)
		add_child(f)
		f.takim = info.get("takim", -1)
		f.setup(self, info, spots[i] if md else Vector3(p.x, Db.ISLE_Y + Db.DROP_HEIGHT, p.y))
		if md:
			f.become(looks[i])
			var sp: Vector3 = spots[i]
			f.teleport(sp, md.bakis(f, sp))
			f.placed = true
		fighters.append(f)
		by_slot[f.slot] = f
		if f.mine:
			me = f
	cam_ctl = Ctl.new()
	add_child(cam_ctl)
	cam_ctl.auto = auto
	cam_ctl.setup(self, me)
	if md:
		cam_ctl.jump_to(me.yaw)
	hud = Hud.new()
	add_child(hud)
	hud.setup(self)
	if tk:
		tk.hazirla()
	await get_tree().physics_frame
	await get_tree().physics_frame
	loading.emit(0.85)
	await fx.warm(cam_ctl.cam)
	if server or auto:
		nav = Nav.new()
		nav.build(world)
	for f in fighters:
		if f.local and (f.is_bot or auto):
			_add_bot(f)
	if DisplayServer.get_name() != "headless" and not auto:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	set_process(true)
	set_physics_process(true)
	Net.report_loaded()
	ready_to_play.emit()


func _add_bot(f: Fighter) -> void:
	var b := Bot.new()
	add_child(b)
	b.setup(self, f, cfg.get("level", 1))
	f.set_meta("bot", b)


func up(f: Fighter, m: String, a: Array = []) -> void:
	if server:
		callv(m, [f.slot] + a)
	else:
		Net.to_server(m, a)


## Ayak altındaki zeminin yüksekliği: adada ada, aşağıda harita.
func ground(p: Vector3) -> float:
	if p.y > Db.ISLE_Y - 40.0:
		if isle and Vector2(p.x, p.z).length() < Db.ISLE_R:
			return Db.ISLE_Y + isle.h(p.x, p.z)
		return 0.0
	return world.height(p.x, p.z)


# ------------------------------------------------------------------- döngü ---

func _physics_process(dt: float) -> void:
	_path_budget = 2
	if server and not started:
		_wait += dt
		if (Net.all_loaded() or _wait > 40.0) and md:
			started = true
			Net.to_all("s_md", ["s_go", []])
			var here0: Array = Net.roster.map(func(r): return r.slot)
			for f in fighters:
				if not f.is_bot and not f.slot in here0:
					player_left(f.slot)
		elif Net.all_loaded() or _wait > 40.0:
			started = true
			var ch: Array = []
			while ch.size() < fighters.size():
				var l := range(Db.CHAR_COUNT)
				for i in range(9, 0, -1):
					var j := rng.randi() % (i + 1)
					var tmp: int = l[i]
					l[i] = l[j]
					l[j] = tmp
				ch.append_array(l)
			var list: Array = []
			for i in fighters.size():
				list.append([_new_id(), isle.bag_spots[i], ch[i]])
			Net.to_all("s_go", [list])
			# yükleme sırasında çıkanların yerini hemen bot alsın
			var here: Array = Net.roster.map(func(r): return r.slot)
			for f in fighters:
				if not f.is_bot and not f.slot in here:
					player_left(f.slot)
	if not started:
		return
	t += dt
	for i in range(smokes.size() - 1, -1, -1):
		if smokes[i][2] < t:
			smokes.remove_at(i)
	_move_throws(dt)
	_move_bullets(dt)
	if me.alive and not server:
		_state_t += dt
		var ara := 0.0333 if Net.sik() else 0.05
		if _state_t > ara - 0.001:
			_state_t = clampf(_state_t - ara, 0.0, ara * 0.5)
			var a := PackedByteArray()
			me.pack(a)
			Net.to_server("c_state", [a], true)
	if server:
		_server(dt)


func _server(dt: float) -> void:
	_snap_t += dt
	# doğrudan bağlantıda ve aynı ağda konumlar daha sık gider
	var ara := 0.0333 if Net.sik() else 0.05
	if _snap_t > ara - 0.001:
		_snap_t = clampf(_snap_t - ara, 0.0, ara * 0.5)
		if Net.roster.size() > 1:
			var a := PackedByteArray()
			a.resize(5)
			a.encode_float(0, t)
			a[4] = phase
			for f in fighters:
				if f.alive:
					f.pack(a)
			Net._down_fast.rpc("s_snap", [a])
	if over:
		_wait += dt
		if _wait > 16.0:
			_wait = -999.0
			Net.end_match()
		return
	if md:
		md.server(dt)
		if tk:
			_server_bags(dt)
			_server_effects(dt)
		return
	_server_bags(dt)
	if phase == 0:
		_server_pick(dt)
		return
	# alan
	if t > 4.0 and zone.i < 0:
		_next_zone()
	elif zone.i >= 0 and t > zone.t1 and zone.i < Db.ZONES.size() - 1:
		_next_zone()
	_zone_tick += dt
	if _zone_tick > 1.0:
		_zone_tick = 0.0
		var z := zone_now()
		for f in fighters:
			if f.alive and Vector2(f.global_position.x, f.global_position.z).distance_to(z[0]) > z[1]:
				_hurt(f, zone.dmg, -1, "alan", false, true)
	_server_effects(dt)
	# gökten yarış çantası
	if _drops < Db.AIRDROPS.size() and t > Db.AIRDROPS[_drops]:
		_drops += 1
		_airdrop()


## İyileşme yeteneği ve yerdeki ateş.
func _server_effects(dt: float) -> void:
	for f in fighters:
		if f.alive and f.has_eff("sifa") and f.hp < f.max_hp:
			f.hp = minf(f.hp + Db.ABILITIES.sifa.can / Db.ABILITIES.sifa.sure * dt, f.max_hp)
			if Engine.get_physics_frames() % 15 == 0:
				Net.to_all("s_hp", [f.slot, f.hp, f.armor, -1, 0.0, false, "sifa"])
	# ateş
	for i in range(fires.size() - 1, -1, -1):
		var fi: Array = fires[i]
		if fi[1] < t:
			fires.remove_at(i)
			continue
		fi[3] += dt
		if fi[3] > 0.5:
			fi[3] = 0.0
			for f in fighters:
				var d: Vector3 = f.global_position - fi[0]
				if f.alive and Vector2(d.x, d.z).length() < Db.GRENADES.molotof.yaricap and absf(d.y) < 1.8:
					_hurt(f, Db.GRENADES.molotof.hasar * 0.5, fi[2], "molotof", false, true)


## Takım modunda aynı takımdan mı? Diğer modlarda herkes tek başınadır.
func dost(a: Fighter, b: Fighter) -> bool:
	return a == b or (tk != null and a.takim == b.takim)


## Merminin içinden geçtiği gövdeler: atanın kendisi ve takım arkadaşları.
func _gecer(f: Fighter) -> Array[RID]:
	var l: Array[RID] = [f.get_rid()]
	if tk:
		for o in fighters:
			if o != f and o.takim == f.takim:
				l.append(o.get_rid())
	return l


func _new_id() -> int:
	_next_id += 1
	return _next_id


func take_path_budget() -> bool:
	_path_budget -= 1
	return _path_budget >= 0


func _count(s: String) -> void:
	for i in 3:
		hud.big(str(3 - i), 0.8)
		Sfx.ui("yaris_iyi", -6.0, 0.7)
		await get_tree().create_timer(1.0).timeout
		if not is_inside_tree():
			return
	hud.big(s, 1.0)
	Sfx.ui("yaris_iyi", -3.0, 1.2)
	for f in fighters:
		if f.alive:
			f.frozen = false


# ------------------------------------------------------------ seçim adası ---

func s_go(list: Array) -> void:
	started = true
	t = 0.0
	for b in list:
		s_bag(b[0], b[1], 4, "", false)
		bags[b[0]].set_kit(b[2], Db.START_KIT)
	_count("ATLA!")


func _server_pick(dt: float) -> void:
	# süre dolunca kalan çantalar dağıtılır
	if t > 3.0 + Db.PICK_TIME:
		for f in fighters:
			if not f.picked:
				var left: Array = bags.values().filter(func(b): return b.kind == 4)
				if not left.is_empty():
					_pick(left[rng.randi() % left.size()], f)
	var done := true
	for f in fighters:
		if _due.has(f.slot) and t > _due[f.slot]:
			_due.erase(f.slot)
			var p := _start_spot()
			Net.to_all("s_place", [f.slot, p, atan2(p.x, p.z)])
		done = done and f.placed
	if done:
		_all_placed += dt
		if _all_placed > 1.2:
			# silahlar evlerin içinde; açıkta yalnız birkaç küçük çanta
			var list: Array = []
			var inside := {}
			for p in world.house_spots:
				if rng.randf() < 0.85:
					list.append([_new_id(), p, 0])
					inside[_next_id] = true
			var spots := world.bag_spots.duplicate()
			for i in mini(6, spots.size()):
				var k := rng.randi() % spots.size()
				list.append([_new_id(), spots[k], 0])
				spots.remove_at(k)
			Net.to_all("s_begin", [list])
			for b in list:
				bags[b[0]].items = Db.roll_bag(rng, false, inside.has(b[0]))


func _pick(b: Bag, f: Fighter) -> void:
	var its: Array = b.items.duplicate()
	_due[f.slot] = t + Db.RING_TIME
	Net.to_all("s_pick", [b.id, f.slot])
	_give(f, its, 4)


func s_pick(id: int, slot: int) -> void:
	var b: Bag = bags.get(id)
	var f: Fighter = by_slot[slot]
	if b == null:
		return
	bags.erase(id)
	hud.race_end(id)
	if _my_bag == id or f == me:
		_my_bag = -1
	var c: int = b.ch
	b.queue_free()
	f.become(c)
	fx.ring(f.global_position, Db.RING_TIME, true)
	Sfx.at("al", f.global_position)
	Sfx.at("buyu", f.global_position, 2.0, 0.8)
	if f == me:
		hud.became(c)
	if log_on:
		print("%.1f SECTI %s -> %s" % [t, f.ad, Db.CHARS[c].id])


## Diğerlerinden uzak, açıkta ve yürünebilir bir başlangıç yeri.
func _start_spot() -> Vector3:
	var best := Vector3.ZERO
	var bd := -INF
	for i in 60:
		var q := Vector2.from_angle(rng.randf() * TAU) * lerpf(14.0, 126.0, sqrt(rng.randf()))
		var p := Vector3(q.x, world.height(q.x, q.y) + 0.1, q.y)
		if not world.free_at(p.x, p.z, 1.2) or world.slope(p.x, p.z) > 0.45 or p.y < world.water_y + 0.5 or not nav.reachable(p, 1.5):
			continue
		var d := 400.0
		for s in _spots:
			d = minf(d, p.distance_to(s))
		if d > bd:
			bd = d
			best = p
	_spots.append(best)
	return best


func s_place(slot: int, p: Vector3, yaw: float) -> void:
	var f: Fighter = by_slot[slot]
	fx.beam_out(f.global_position)
	f.teleport(p, yaw)
	f.placed = true
	f.frozen = true
	fx.ring(p, 2.2, false)
	Sfx.at("buyu", p, 2.0, 1.2)
	if f == me:
		cam_ctl.jump_to(yaw)
		hud.warp()


func s_begin(list: Array) -> void:
	phase = 1
	t = 0.0
	for b in bags.values():
		b.queue_free()
	bags = {}
	_my_bag = -1
	for b in list:
		s_bag(b[0], b[1], b[2], "", false)
	if isle:
		isle.queue_free()
		isle = null
	_count("BAŞLA!")


# --------------------------------------------------------------- konumlar ---

func c_state(slot: int, a: PackedByteArray) -> void:
	var f: Fighter = by_slot.get(slot)
	if f and not f.local and a.size() == Fighter.PACK:
		f.hat.geldi()
		f.unpack(a, 0)


func s_snap(a: PackedByteArray) -> void:
	if a.size() < 5 or a[4] != phase:
		return
	var st := a.decode_float(0)
	if absf(st - t) > 0.3:
		t = st
	var o := 5
	while o + Fighter.PACK <= a.size():
		var f: Fighter = by_slot.get(a[o])
		if f and not f.local:
			f.unpack(a, o)
		o += Fighter.PACK


# --------------------------------------------------------------------- can ---

func _hurt(f: Fighter, dmg: float, by: int, how: String, head: bool, raw: bool = false) -> void:
	if kova:
		return
	if tk:
		dmg = tk.hasar(f, dmg, by, how)
		if dmg <= 0.0:
			return
	if not f.alive or over or phase == 0 or f.frozen and how != "ayrildi":
		return
	if f.has_eff("kabuk"):
		dmg *= 1.0 - Db.ABILITIES.kabuk.azalt
	if not raw and f.armor > 0.0:
		var ab := minf(dmg * Db.ARMOR_ABSORB, f.armor)
		f.armor -= ab
		dmg -= ab
	var o: Fighter = by_slot.get(by)
	if o and o != f:
		o.dmg_done += minf(dmg, f.hp)
	f.hp -= dmg
	if f.has_meta("bot") and o and o != f:
		f.get_meta("bot").hurt_by(o)
	Net.to_all("s_hp", [f.slot, maxf(f.hp, 0.0), f.armor, by, dmg, head, how])
	if f.hp <= 0.0:
		_kill(f, by, how)


func s_hp(slot: int, hp: float, armor: float, by: int, dmg: float, head: bool, how: String) -> void:
	var f: Fighter = by_slot[slot]
	var up_ := hp > f.hp
	f.hp = hp
	f.armor = armor
	if dmg > 0.0:
		f.rig.flash()
		f.rig.squash(0.12)
		if by >= 0 and by != slot:
			var o: Fighter = by_slot[by]
			var dir := (f.global_position - o.global_position).normalized()
			fx.fluff(f.eye() if head else f.chest(), dir, Db.CHARS[f.ch].renk, head)
			if o == me and me.alive:
				hud.hit(head, hp <= 0.0)
				fx.number(f.eye() + Vector3(0, 0.3, 0), dmg, head)
				Sfx.ui("kafa" if head else "isabet", -3.0, randf_range(0.95, 1.05))
		if f == me:
			hud.hurt(dmg, by)
			cam_ctl.add_trauma(clampf(dmg / 60.0, 0.12, 0.6))
			Sfx.ui("can_yandi", -3.0)
	elif up_ and f == me and how != "sifa":
		Sfx.ui("sifa", -6.0)


func _kill(f: Fighter, by: int, how: String) -> void:
	var left := 0
	for x in fighters:
		if x.alive and x != f:
			left += 1
	var o: Fighter = by_slot.get(by)
	if o and o != f:
		o.kills += 1
	if tk:
		Net.to_all("s_kill", [f.slot, by, how, 0, o.kills if o else 0])
		tk.oldu(f, o, how)
		return
	# ölenin eşyaları yağmalanır
	var its: Array = _inv.get(f.slot, [])
	if f.local:
		its = f.inv_list()
	Net.to_all("s_kill", [f.slot, by, how, left + 1, o.kills if o else 0])
	if not its.is_empty():
		var p := f.global_position
		p.y = _floor_y(p)
		_add_bag(p, 2, its)
	if left <= 1 and not over:
		var w := -1
		for x in fighters:
			if x.alive:
				w = x.slot
		var st: Array = []
		for x in fighters:
			st.append([x.slot, x.kills, roundi(x.dmg_done)])
		_wait = 0.0
		Net.to_all("s_over", [w, st])


func _floor_y(p: Vector3) -> float:
	var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.8, 0), p - Vector3(0, 30, 0), 5))
	return h.position.y if not h.is_empty() else world.height(p.x, p.z)


func s_kill(slot: int, by: int, how: String, place: int, kills: int) -> void:
	var f: Fighter = by_slot[slot]
	f.place = place
	f.die()
	klog.append([slot, by, how])
	Sfx.at("inis", f.global_position, 2.0, 0.8)
	fx.burst(f.global_position + Vector3(0, 0.8, 0), Db.CHARS[f.ch].renk, {n = 26, hiz = 6.0, omur = 0.8, boy = 0.12})
	var o: Fighter = by_slot.get(by)
	if o:
		o.kills = kills
	hud.feed(o, f, how)
	if log_on:
		print("%.1f ELEME %s <- %s (%s) kalan %d" % [t, f.ad, o.ad if o else "-", how, place - 1])
	if f == me:
		died_at = Time.get_ticks_msec()
		cancel_bag()
		hud.dead(o, place)
		if o and o != me:
			cam_ctl.target = me
	elif o == me:
		hud.killed(f)
		Sfx.ui("oldurme", -2.0)


func s_over(w: int, stats: Array) -> void:
	over = true
	winner = w
	for s in stats:
		var f: Fighter = by_slot[s[0]]
		f.kills = s[1]
		f.dmg_done = s[2]
	if by_slot.has(w):
		by_slot[w].place = 1
	hud.over(w)
	if log_on:
		print("%.1f SONUC kazanan=%d %s" % [t, w, str(stats)])
	Sfx.ui("kazandin", -3.0 if w == me.slot else -8.0, 1.0 if w == me.slot else 0.8)


## Bağlantısı kopanın yerini bot alır, maç bozulmaz.
func player_left(slot: int) -> void:
	var f: Fighter = by_slot.get(slot)
	# yeniden doğulan modlarda ölüyken ayrılanın yerini de bot alır, yoksa boş karakter doğar
	if f == null or over or f.is_bot or not f.alive and tk == null:
		return
	Net.to_all("s_bot", [slot])
	f.local = true
	if f.alive:
		f.guns = [null, null]
		f.add_items(_inv.get(slot, []))
	_add_bot(f)


func s_bot(slot: int) -> void:
	var f: Fighter = by_slot[slot]
	f.is_bot = true
	hud.msg("%s ayrıldı, yerini bot aldı." % f.ad, Ayar.C_DIM)
	if log_on:
		print("%.1f AYRILDI %s" % [t, f.ad])


func c_fall(slot: int, dmg: float) -> void:
	var f: Fighter = by_slot[slot]
	if f.alive:
		_hurt(f, clampf(dmg, 0.0, 200.0), -1, "dusme", false, true)


func c_heal(slot: int, k: String) -> void:
	var f: Fighter = by_slot[slot]
	if f.alive and Db.HEALS.has(k):
		f.hp = minf(f.hp + Db.HEALS[k].can, f.max_hp)
		Net.to_all("s_hp", [slot, f.hp, f.armor, -1, 0.0, false, k])


# --------------------------------------------------------------------- ateş ---

func c_fire(slot: int, wi: int, from: Vector3, dirs: PackedVector3Array) -> void:
	var f: Fighter = by_slot[slot]
	if not f.alive or wi < 0 or wi >= Db.WEAPON_ORDER.size() or dirs.size() > 9 or (phase == 0 and wi != 0):
		return
	if not f.local and from.distance_to(f.global_position) > 8.0:
		return
	if tk:
		tk.ates_etti(slot)
	var w: String = Db.WEAPON_ORDER[wi]
	var key := "%d:%d" % [slot, wi]
	_credit[key] = mini(_credit.get(key, 0) + maxi(dirs.size(), 1), 45)
	for e in ["gorunmez", "sifa"]:
		if f.has_eff(e) and w != "bicak":
			Net.to_all("s_uneff", [slot, e])
	for r in fighters:
		if r.slot != slot and not r.is_bot and r != me:
			Net.to_slot(r.slot, "s_fire", [slot, wi, from, dirs])
	if slot != me.slot and not f.local:
		s_fire(slot, wi, from, dirs)


## İsabeti ateş eden bilgisayar bildirir; sunucu merminin atıldığını ve hasarın sınırını denetler.
func c_hit(slot: int, wi: int, victim: int, dmg: float, head: bool) -> void:
	var f: Fighter = by_slot[slot]
	var v: Fighter = by_slot.get(victim)
	if v == null or v == f or not v.alive or wi < 0 or wi >= Db.WEAPON_ORDER.size():
		return
	var key := "%d:%d" % [slot, wi]
	if _credit.get(key, 0) <= 0:
		return
	_credit[key] -= 1
	var w: String = Db.WEAPON_ORDER[wi]
	var W: Dictionary = Db.WEAPONS[w]
	if kova:
		kova.on_hit(f, v, w)
		return
	if phase == 0:
		if v.picked or t < _push_safe.get(victim, 0.0) or f.global_position.distance_to(v.global_position) > 4.0:
			return
		_push_safe[victim] = t + 2.0
		var d := v.global_position - f.global_position
		d.y = 0
		for b in bags.values():
			b.progress.erase(victim)
		Net.to_all("s_push", [victim, slot, d.normalized()])
		return
	_hurt(v, clampf(dmg, 0.0, W.hasar * W.kafa * W.get("sacma", 1) * 1.05), slot, w, head)


func s_push(victim: int, by: int, dir: Vector3) -> void:
	var f: Fighter = by_slot[victim]
	f.rig.flash()
	fx.burst(f.chest(), Color("f3ead2"), {n = 10, hiz = 5.0, omur = 0.4, boy = 0.07, yon = dir})
	Sfx.at("tahta", f.chest(), 0.0, 0.8)
	if f.local:
		f.push(dir)
		if kova and kova.is_chaser(f):
			f._stagger = Db.KOVA.it_sersem
	if f == me:
		cancel_bag()
		cam_ctl.add_trauma(0.4)
	if by == me.slot:
		hud.hit(false, false)


func s_fire(slot: int, wi: int, from: Vector3, dirs: PackedVector3Array) -> void:
	show_shot(by_slot[slot], Db.WEAPON_ORDER[wi], from, dirs)


## Ateşin görüntüsü, sesi ve mermileri. Atan bilgisayarda hemen, diğerlerinde mesaj gelince.
func show_shot(f: Fighter, w: String, from: Vector3, dirs: PackedVector3Array) -> void:
	var W: Dictionary = Db.WEAPONS[w]
	var quiet: bool = f.silent()
	if w == "bicak":
		f.rig.swing()
		Sfx.at("s_bicak", f.eye(), -14.0 if quiet else 0.0)
		return
	f.hot = 1.2
	f.rig.kick(0.5 + W.sarsinti * 2.0)
	if w == "sakiz":
		Sfx.at("s_yay", f.eye(), -4.0, 1.7)
	elif w == "yay":
		Sfx.at("s_yay", f.eye(), -18.0 if quiet else 0.0)
	else:
		Sfx.at("s_" + w, f.eye(), -22.0 if quiet else (-5.0 if f == me else 0.0))
	if not quiet and not W.get("sessiz", false):
		shots.append([f.global_position, Time.get_ticks_msec()])
		if shots.size() > 24:
			shots.pop_front()
	var scoped: bool = f == me and cam_ctl.scoped
	var m: Vector3 = from + dirs[0] * 0.6 - Vector3(0, 0.12, 0) if scoped else f.rig.muzzle_pos()
	if not scoped and w != "yay" and w != "sakiz":
		fx.muzzle(m, dirs[0], w in ["pompali", "sniper", "altipatlar"])
	if w == "yay" or w == "sakiz":
		if w == "sakiz":
			m = from + dirs[0] * 0.5
		for d in dirs:
			bullets.append({p = from, v = d * W.v, g = Db.ARROW_G, w = w, f = f, own = f.local, d = 0.0, off = m - from, m = fx.bullet(w), from = m, near = false})
		_move_bullets(0.0)
		return
	# yakın mesafe: mermi anında gider, parlak iz namludan hedefe akar
	var space := get_world_3d().direct_space_state
	var hits := {}
	var reach := minf(Db.INSTANT, W.menzil)
	var gecer := _gecer(f)
	for d in dirs:
		var end := from + d * reach
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, end, 11, gecer))
		var b := {p = end, v = d * W.v, g = Db.BULLET_G, w = w, f = f, own = f.local, d = reach, off = Vector3.ZERO, m = null, from = m, near = false}
		if not h.is_empty():
			end = h.position
			b.p = end
			b.d = from.distance_to(end)
			_bullet_hit(b, h, hits)
		elif W.menzil > reach:
			b.m = fx.bullet(w)
			bullets.append(b)
		fx.tracer(m, end, w == "sniper")
		if f != me and me.alive and Geometry3D.get_closest_point_to_segment(me.eye(), from, end).distance_to(me.eye()) < 1.8:
			Sfx.at("viz", me.eye() + Vector3(randf() - 0.5, 0, randf() - 0.5), 0.0)
		if w == "sniper" and not h.is_empty():
			fx.trail(m, end)
	_send_hits(hits)
	_move_bullets(0.0)


func _send_hits(hits: Dictionary) -> void:
	for k in hits:
		var q: Array = hits[k]
		up(q[4], "c_hit", [q[0], q[1], q[2], q[3]])


func _move_bullets(dt: float) -> void:
	if bullets.is_empty():
		return
	var space := get_world_3d().direct_space_state
	var hits := {}
	for i in range(bullets.size() - 1, -1, -1):
		var b: Dictionary = bullets[i]
		var gone := false
		if dt > 0.0:
			b.v.y -= b.g * dt
			var n: Vector3 = b.p + b.v * dt
			var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(b.p, n, 11, _gecer(b.f)))
			if not h.is_empty():
				gone = true
				n = h.position
			b.d += b.p.distance_to(n)
			if not b.near and b.f != me and me.alive and Geometry3D.get_closest_point_to_segment(me.eye(), b.p, n).distance_to(me.eye()) < 1.8:
				b.near = true
				Sfx.at("viz", me.eye() + Vector3(randf() - 0.5, 0, randf() - 0.5), 0.0)
			b.p = n
			if gone:
				_bullet_hit(b, h, hits)
			elif b.d > Db.WEAPONS[b.w].menzil:
				gone = true
		if gone:
			if b.w == "sniper":
				fx.trail(b.from, b.p)
			b.m.queue_free()
			bullets.remove_at(i)
			continue
		# mermi gözden çıkar, görüntüsü namludan; fark ilk 15 metrede kapanır
		b.m.position = b.p + b.off * maxf(1.0 - b.d / 15.0, 0.0)
		var dir: Vector3 = b.v.normalized()
		b.m.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT) * Basis.from_scale(b.m.get_meta("s"))
	_send_hits(hits)


func _bullet_hit(b: Dictionary, h: Dictionary, hits: Dictionary) -> void:
	var c: Object = h.collider
	if c is CharacterBody3D:
		if not b.own or not c.alive:
			return
		var W: Dictionary = Db.WEAPONS[b.w]
		var head: bool = h.position.y - c.global_position.y > (0.78 if c.crouched() else Db.HEAD_Y)
		var fall := 1.0
		if not W.get("durbun", false) and b.w != "yay" and b.w != "sakiz":
			fall = lerpf(1.0, 0.55, clampf((b.d / W.menzil - 0.3) / 0.7, 0.0, 1.0))
		var k := "%d:%d:%s" % [b.f.slot, c.slot, b.w]
		if not hits.has(k):
			hits[k] = [Db.WEAPON_ORDER.find(b.w), c.slot, 0.0, false, b.f]
		hits[k][2] += W.hasar * fall * (W.kafa if head else 1.0)
		hits[k][3] = hits[k][3] or head
		return
	if b.w == "yay":
		fx.stuck_arrow(h.position, b.v.normalized())
		Sfx.at("tahta", h.position, -8.0, 1.6)
	elif b.w == "sakiz":
		fx.burst(h.position, Color("ff7fc8"), {n = 10, hiz = 2.5, omur = 0.6, boy = 0.08})
		return
	var col := Color("a98a5f")
	if c.collision_layer == 1 and h.position.y < Db.ISLE_Y - 40.0:
		var g: Color = world._w(h.position.x, h.position.z)
		col = Color("8a6242") if g.r > 0.4 else (Color("8b857c") if g.g > 0.5 else Color("5f9440"))
	if b.f == me or h.position.distance_to(cam_ctl.cam.global_position) < 60.0:
		fx.impact(h.position, h.normal, col)
	if b.own and c.has_meta("siper"):
		up(b.f, "c_wall", [c.get_meta("siper"), Db.WEAPONS[b.w].hasar])


# -------------------------------------------------------------------- bomba ---

func c_throw(slot: int, k: String, from: Vector3, vel: Vector3) -> void:
	if by_slot[slot].alive and Db.GRENADES.has(k) and phase == 1:
		Net.to_all("s_throw", [_new_id(), slot, k, from, vel.limit_length(28.0)])


func s_throw(id: int, slot: int, k: String, from: Vector3, vel: Vector3) -> void:
	var m := A.inst("w_" + k)
	m.scale = Vector3.ONE * 1.5
	add_child(m)
	m.position = from
	if by_slot[slot] != me:
		by_slot[slot].rig.swing()
	Sfx.at("s_bicak", from, -4.0, 0.7)
	_throws.append({id = id, slot = slot, k = k, m = m, v = vel, t = Db.GRENADES[k].fitil})


func _move_throws(dt: float) -> void:
	var space := get_world_3d().direct_space_state
	for i in range(_throws.size() - 1, -1, -1):
		var g: Dictionary = _throws[i]
		g.t -= dt
		if g.get("dur", false):
			if server and g.t <= 0.0:
				Net.to_all("s_boom", [g.id, g.slot, g.k, g.m.position])
			continue
		g.v.y -= 13.0 * dt
		var p: Vector3 = g.m.position
		var n: Vector3 = p + g.v * dt
		var hit := false
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, n + g.v.normalized() * 0.1, 5))
		if not h.is_empty():
			hit = true
			n = h.position + h.normal * 0.1
			var sp: float = g.v.length()
			g.v = g.v.bounce(h.normal) * Vector3(0.55, 0.36, 0.55)
			if sp > 3.0:
				Sfx.at("tahta", n, -10.0, 1.5)
			# yavaşlayan bomba yamaçtan aşağı kaymaz, olduğu yerde kalır
			elif h.normal.y > 0.6:
				g.dur = true
		g.m.position = n
		g.m.rotate_x(g.v.length() * dt * 0.8)
		if server and (g.t <= 0.0 or (hit and g.k == "molotof")):
			var id: int = g.id
			Net.to_all("s_boom", [id, g.slot, g.k, n])


func s_boom(id: int, slot: int, k: String, p: Vector3) -> void:
	for i in _throws.size():
		if _throws[i].id == id:
			_throws[i].m.queue_free()
			_throws.remove_at(i)
			break
	match k:
		"el":
			fx.boom(p)
			Sfx.at("patlama", p)
			shots.append([p, Time.get_ticks_msec()])
			var d := me.global_position.distance_to(p)
			cam_ctl.add_trauma(clampf(1.1 - d / 32.0, 0.0, 0.9))
			if server:
				var G: Dictionary = Db.GRENADES.el
				for f in fighters:
					var r: float = f.chest().distance_to(p)
					if f.alive and r < G.yaricap:
						var cover := 1.0 if (clear_line(p + Vector3(0, 0.3, 0), f.chest()) or clear_line(p + Vector3(0, 0.3, 0), f.eye())) else 0.2
						_hurt(f, G.hasar * (1.0 - pow(r / G.yaricap, 1.4)) * cover, slot, "el", false)
				for w in walls.keys():
					if walls[w].b.position.distance_to(p) < 5.0:
						c_wall(slot, w, 120.0)
		"molotof":
			fx.fire(p, Db.GRENADES.molotof.yaricap, Db.GRENADES.molotof.sure)
			Sfx.at("cam", p)
			if server:
				fires.append([p, t + Db.GRENADES.molotof.sure, slot, 0.3])
		"sisb":
			_smoke(p, Db.GRENADES.sisb.yaricap, Db.GRENADES.sisb.sure, Color("d5dad6"))


func _smoke(p: Vector3, r: float, dur: float, c: Color) -> void:
	fx.smoke(p, r, dur, c)
	Sfx.at("sis", p)
	smokes.append([p, r, t + dur - 1.0])


## Sis bombası ya da sisli bataklık bakışı kesiyor mu?
func smoke_blocks(a: Vector3, b: Vector3) -> bool:
	for s in smokes:
		if Geometry3D.get_closest_point_to_segment(s[0] + Vector3(0, 1, 0), a, b).distance_to(s[0] + Vector3(0, 1, 0)) < s[1] * 0.85:
			return true
	return a.distance_to(b) > 15.0 and (world.in_fog(a) or world.in_fog(b))


func clear_line(a: Vector3, b: Vector3) -> bool:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 9)).is_empty()


# ----------------------------------------------------------------- yetenek ---

func c_ability(slot: int, k: String, pos: Vector3, yaw: float) -> void:
	var f: Fighter = by_slot[slot]
	if f.alive and Db.ABILITIES.has(k) and phase == 1:
		Net.to_all("s_ability", [slot, k, pos, yaw, _new_id()])


func s_uneff(slot: int, k: String) -> void:
	var f: Fighter = by_slot[slot]
	if f.has_eff(k):
		f.eff[k] = 0.0


func s_ability(slot: int, k: String, pos: Vector3, yaw: float, id: int = 0) -> void:
	var f: Fighter = by_slot[slot]
	var C: Color = Db.CHARS[f.ch].renk
	var mid := pos + Vector3(0, 0.8, 0)
	var D: Dictionary = Db.ABILITIES[k]
	match k:
		"sifa", "gorunmez", "sessiz", "kabuk", "ofke":
			f.start_eff(k, D.sure)
			Sfx.at({sifa = "sifa", gorunmez = "buyu", sessiz = "buyu", kabuk = "kabuk", ofke = "ofke"}[k], pos, -8.0 if k in ["sessiz", "gorunmez"] else 0.0)
			fx.burst(mid, C.lightened(0.3), {n = 18, hiz = 3.0, omur = 0.7, boy = 0.08, yer = 2.0, alan = 0.4, emit = 1.3})
		"atilma":
			Sfx.at("atilma", pos)
			fx.dust(pos, 1.6)
			fx.burst(mid, C, {n = 14, hiz = 2.0, omur = 0.5, boy = 0.14, yer = 0.0, alan = 0.4})
		"zipla":
			Sfx.at("atilma", pos, 0.0, 0.7)
			fx.dust(pos, 2.0)
		"goru":
			Sfx.at("buyu", pos, -4.0, 1.3)
			fx.burst(mid, Color("ffd35a"), {n = 24, hiz = 9.0, omur = 0.5, boy = 0.07, yayilma = 180.0, yer = 0.0, emit = 1.6})
			if f == me:
				for o in fighters:
					if not dost(o, me) and o.alive and o.global_position.distance_to(pos) < D.menzil:
						o.eff.isaret = D.sure
						o.rig.mark(true)
		"siper":
			_wall(pos + Basis(Vector3.UP, yaw) * Vector3(0, 0, -Db.DUVAR_ILERI), yaw, id)
			if walls.has(id):
				walls[id].takim = f.takim
		"sis":
			_smoke(pos, D.yaricap, D.sure, Color("b9d873"))


## Kovalamaca modlarına giden genel mesajlar: s_md herkese, c_md oda sahibine.
func s_md(k: String, a: Array) -> void:
	if md and k.begins_with("s_") and md.has_method(k):
		md.callv(k, a)


func c_md(slot: int, k: String, a: Array) -> void:
	if md and k.begins_with("c_") and md.has_method(k):
		md.callv(k, [slot] + a)


func _wall(p: Vector3, yaw: float, id: int, hp: float = Db.ABILITIES.siper.can, dur: float = Db.ABILITIES.siper.sure) -> void:
	p.y = _floor_y(p + Vector3(0, 0.6, 0)) - 0.1
	var b := StaticBody3D.new()
	b.collision_layer = 12
	b.collision_mask = 0
	b.set_meta("siper", id)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.7, 1.8, 0.34)
	cs.shape = bs
	cs.position.y = 0.9
	b.add_child(cs)
	var m := A.inst("tsiper")
	b.add_child(m)
	add_child(b)
	b.position = p
	b.rotation.y = yaw
	walls[id] = {b = b, hp = hp}
	m.scale.y = 0.05
	var tw := b.create_tween()
	tw.tween_property(m, "scale:y", 1.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(dur - 0.5)
	tw.tween_property(m, "scale:y", 0.02, 0.3)
	tw.tween_callback(func() -> void:
		walls.erase(id)
		b.queue_free())
	Sfx.at("tahta", p)
	fx.dust(p, 1.4)


func c_wall(_slot: int, id: int, dmg: float) -> void:
	if not walls.has(id):
		return
	walls[id].hp -= clampf(dmg, 0.0, 130.0)
	if walls[id].hp <= 0.0:
		Net.to_all("s_wall_gone", [id])


func s_wall_gone(id: int) -> void:
	if walls.has(id):
		var b: Node3D = walls[id].b
		walls.erase(id)
		fx.burst(b.position + Vector3(0, 0.9, 0), Color("8f6033"), {n = 30, hiz = 5.0, omur = 0.8, boy = 0.16, alan = 0.8})
		Sfx.at("tahta", b.position, 4.0, 0.7)
		b.queue_free()


# ------------------------------------------------------------------ çantalar ---

func _add_bag(p: Vector3, kind: int, items: Array, hint: String = "", falling: bool = false) -> void:
	var id := _new_id()
	Net.to_all("s_bag", [id, p, kind, hint, falling])
	bags[id].items = items


func s_bag(id: int, p: Vector3, kind: int, hint: String, falling: bool) -> void:
	var b := Bag.new()
	add_child(b)
	b.setup(fx, id, p, kind, hint, falling)
	bags[id] = b
	if falling:
		hud.msg("Altın çanta iniyor! Işığa koş.", Ayar.C_GOLD)
		Sfx.ui("uyari", -5.0)
		Sfx.at("dusus", p + Vector3(0, 30, 0))


func _airdrop() -> void:
	var z := zone_next()
	for i in 40:
		var a := rng.randf() * TAU
		var r: float = sqrt(rng.randf()) * z[1] * 0.75
		var p := Vector3(z[0].x + cos(a) * r, 0, z[0].y + sin(a) * r)
		p.y = world.height(p.x, p.z)
		if world.free_at(p.x, p.z, 1.6) and world.slope(p.x, p.z) < 0.45 and p.y > world.water_y and (nav == null or nav.reachable(p, 1.5)):
			_add_bag(p, 1, Db.roll_bag(rng, true), "", true)
			return


## Oyuncu çantaya el attı ya da bıraktı.
func c_bag(slot: int, id: int, on: bool) -> void:
	var f: Fighter = by_slot[slot]
	var b: Bag = bags.get(id)
	if b == null:
		return
	if not on:
		if b.progress.erase(slot) and b.kind == 1:
			_push_race(b)
		return
	if not f.alive or not b.ready_to_open() or f.global_position.distance_to(b.ground) > Db.BAG_RANGE + 0.8 or b.progress.has(slot):
		return
	if (b.kind == 4) != (phase == 0) or (phase == 0 and f.picked):
		return
	if b.kind == 3:
		_take(b, f)
		return
	b.progress[slot] = 0.0
	Sfx.at("fermuar", b.ground)
	if b.kind == 1:
		_push_race(b)


func c_race(slot: int, id: int, good: bool) -> void:
	var b: Bag = bags.get(id)
	if b == null or b.kind != 1 or not b.progress.has(slot):
		return
	b.progress[slot] = clampf(b.progress[slot] + (Db.RACE_GOOD if good else -Db.RACE_BAD), 0.0, 1.0)
	_push_race(b)


func _push_race(b: Bag) -> void:
	var l: Array = []
	for s in b.progress:
		l.append([s, b.progress[s]])
	Net.to_all("s_race", [b.id, l])


func s_race(id: int, l: Array) -> void:
	var b: Bag = bags.get(id)
	if b == null:
		return
	if not server:
		b.progress = {}
		for e in l:
			b.progress[e[0]] = e[1]
	hud.race(id, l)


func _server_bags(dt: float) -> void:
	_race_t += dt
	var push := _race_t > 0.12
	if push:
		_race_t = 0.0
	for b in bags.values():
		if b.progress.is_empty():
			continue
		var win := -1
		for s in b.progress.keys():
			var f: Fighter = by_slot[s]
			if not f.alive or f.global_position.distance_to(b.ground) > Db.BAG_RANGE + 1.0 or (b.kind == 4 and f.picked):
				b.progress.erase(s)
				continue
			b.progress[s] += dt * (Db.RACE_PASSIVE if b.kind == 1 else 1.0 / (Db.PICK_HOLD if b.kind == 4 else Db.BAG_HOLD))
			if b.progress[s] >= 1.0:
				win = s
				break
		if win >= 0:
			if b.kind == 4:
				_pick(b, by_slot[win])
			else:
				_take(b, by_slot[win])
		elif push and b.kind == 1:
			_push_race(b)


func _take(b: Bag, f: Fighter) -> void:
	var its: Array = b.items.duplicate()
	var kind := b.kind
	Net.to_all("s_taken", [b.id, f.slot])
	_give(f, its, kind)


func _give(f: Fighter, its: Array, kind: int) -> void:
	if "yelek" in its:
		f.armor = minf(f.armor + 50.0 * its.count("yelek"), Db.MAX_ARMOR)
		Net.to_all("s_hp", [f.slot, f.hp, f.armor, -1, 0.0, false, "sifa"])
	if f.local:
		s_loot(f.slot, its, kind)
	else:
		Net.to_slot(f.slot, "s_loot", [f.slot, its, kind])


func s_taken(id: int, slot: int) -> void:
	var b: Bag = bags.get(id)
	if b == null:
		return
	bags.erase(id)
	hud.race_end(id)
	if _my_bag == id:
		_my_bag = -1
	fx.burst(b.ground + Vector3(0, 0.5, 0), Color("ffd978") if b.kind == 1 else Color("d8c79a"), {n = 26 if b.kind == 1 else 12, hiz = 5.0, omur = 0.7, boy = 0.09, emit = 1.3 if b.kind == 1 else 0.0})
	Sfx.at("al", b.ground, 0.0, 1.0 if b.kind == 1 else 1.2)
	if b.kind == 1:
		hud.msg("%s altın çantayı kaptı!" % by_slot[slot].ad, Ayar.C_GOLD)
	b.queue_free()


## Kazananın bilgisayarında çalışır: eşyaları envantere koyar.
func s_loot(slot: int, items: Array, kind: int) -> void:
	var f: Fighter = by_slot[slot]
	var left: Array = []
	if kind == 3 and f.guns[0] != null and f.guns[1] != null:
		var old := f.swap_gun(items[0])
		if old != "":
			left.append(old)
	else:
		left = f.add_items(items)
	if f == me:
		hud.loot(items)
	for g in left:
		up(f, "c_drop", [g])


func c_drop(slot: int, g: String) -> void:
	var f: Fighter = by_slot[slot]
	var q := g.split(":")
	if q.size() != 4 or not Db.WEAPONS.has(q[1]) or phase == 0:
		return
	var p := f.global_position + Basis(Vector3.UP, f.yaw) * Vector3(randf_range(-0.6, 0.6), 0, -1.1)
	if not clear_line(f.chest(), p + Vector3(0, 0.5, 0)):
		p = f.global_position
	p.y = _floor_y(p)
	_add_bag(p, 3, [g], g)


func inv_changed(f: Fighter) -> void:
	up(f, "c_inv", [f.inv_list()])


func c_inv(slot: int, l: Array) -> void:
	if l.size() < 60:
		_inv[slot] = l


# ---------------------------------------------------- benim çanta etkileşimim ---

func near_bag() -> Bag:
	var best: Bag = null
	var bd := Db.BAG_RANGE
	if phase == 0 and me.picked:
		return null
	for b in bags.values():
		var d: float = me.global_position.distance_to(b.ground)
		if d < bd and b.ready_to_open():
			bd = d
			best = b
	return best


func interact(pressed: bool, held: bool) -> void:
	if md and md.interact(pressed):
		return
	if _my_bag >= 0:
		var b: Bag = bags.get(_my_bag)
		if b == null or me.global_position.distance_to(b.ground) > Db.BAG_RANGE:
			cancel_bag()
		elif b.kind == 1:
			if pressed:
				var good := hud.race_press()
				Sfx.ui("yaris_iyi" if good else "yaris_kotu", -3.0)
				up(me, "c_race", [_my_bag, good])
		elif not held:
			cancel_bag()
		return
	if pressed:
		var b := near_bag()
		if b:
			if b.kind != 3:
				_my_bag = b.id
				hud.open_start(b)
			up(me, "c_bag", [b.id, true])


func cancel_bag() -> void:
	if _my_bag >= 0:
		hud.race_end(_my_bag)
		if bags.has(_my_bag):
			up(me, "c_bag", [_my_bag, false])
	_my_bag = -1


# ---------------------------------------------------------------------- alan ---

func _next_zone() -> void:
	var i: int = zone.i + 1
	var Z: Array = Db.ZONES[i]
	var c0: Vector2 = zone.c1
	var r0: float = zone.r1
	var r1: float = Db.MAP_R * Z[2]
	# yeni merkez eski alanın içinde rastgele, kenara kadar kayabilir
	var c1 := c0 + Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * (r0 - r1) * 0.92
	Net.to_all("s_zone", [i, c0, r0, c1, r1, t + Z[0], t + Z[0] + Z[1], Z[3]])


func s_zone(i: int, c0: Vector2, r0: float, c1: Vector2, r1: float, t0: float, t1: float, dmg: float) -> void:
	zone = {i = i, c0 = c0, r0 = r0, c1 = c1, r1 = r1, t0 = t0, t1 = t1, dmg = dmg}
	if i > 0:
		hud.msg("Yeni güvenli alan belirlendi.", Color("c9a2f2"))
		Sfx.ui("uyari", -8.0)


## [merkez, yarıçap] şu anki sınır
func zone_now() -> Array:
	var k := clampf((t - zone.t0) / maxf(zone.t1 - zone.t0, 0.01), 0.0, 1.0)
	return [zone.c0.lerp(zone.c1, k), lerpf(zone.r0, zone.r1, k)]


func zone_next() -> Array:
	return [zone.c1, zone.r1]


func _make_zone_mesh() -> void:
	var c := CylinderMesh.new()
	c.top_radius = 1.0
	c.bottom_radius = 1.0
	c.height = 60.0
	c.radial_segments = 96
	c.rings = 1
	c.cap_top = false
	c.cap_bottom = false
	_zone_mesh = MeshInstance3D.new()
	_zone_mesh.mesh = c
	_zone_mesh.material_override = A.mat("alan")
	_zone_mesh.position.y = 24.0
	_zone_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_zone_mesh)


func _process(dt: float) -> void:
	var z := zone_now()
	_zone_mesh.visible = phase == 1
	_zone_mesh.position.x = z[0].x
	_zone_mesh.position.z = z[0].y
	_zone_mesh.scale = Vector3(maxf(z[1], 0.05), 1, maxf(z[1], 0.05))
	(_zone_mesh.material_override as ShaderMaterial).set_shader_parameter("yaricap", z[1])
	var falling := me.alive and not me.frozen and me.mode != Rig.Mode.GROUND
	Sfx.set_wind((0.7 if me.mode == Rig.Mode.FREEFALL else 0.3) if falling else (0.12 if phase == 0 else 0.035), dt)


func alive_count() -> int:
	var n := 0
	for f in fighters:
		if f.alive:
			n += 1
	return n
