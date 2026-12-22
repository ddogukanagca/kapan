extends Node
## Bot beyni. Oyuncuyla aynı girişleri doldurur, hile yapmaz: görmediğini bilmez,
## tepki süresi ve nişan hatası vardır. Durumlar: IN, YAGMA, SAVAS, ALAN, IYILES.

const Db := preload("res://scripts/db.gd")
const Rig := preload("res://scripts/rig.gd")
const Fighter := preload("res://scripts/fighter.gd")

var f: Fighter
var game: Node
var level := 1
var state := "IN"

var _think := 0.0
var _path := PackedVector2Array()
var _pi := 0
var _goal := Vector3.ZERO
var _has_goal := false
var _repath := 0.0
var _stuck_p := Vector3.ZERO
var _stuck_t := 0.0
var _stuck_n := 0
var _side := 0.0
var _side_t := 0.0

var _bag: Node3D = null
var _ban := {}                     # açılamayan çantalar
var _race_t := 0.0
var _side_t2 := 0.0                # adada engelden kaçış süresi
var _side_a := 0.0

var _enemy: Fighter = null
var _seen_t := 0.0                 # ne kadardır görüyor
var _lost_t := 0.0
var _last_pos := Vector3.ZERO
var _can_see := false
var _err := Vector3.ZERO
var _err_t := 0.0
var _burst := 0.0
var _cover_t := 0.0
var _hurt_from: Fighter = null
var _crouch_t := 0.0
var _rest := 0.0
var _bag_ms := 0
var _flee_t := -9.0

const REACT := [1.0, 0.65, 0.32]
const ERR := [5.4, 3.6, 1.6]        # derece
const SIGHT := [40.0, 55.0, 90.0]


func setup(g: Node, fighter: Fighter, lvl: int) -> void:
	game = g
	f = fighter
	level = lvl
	_think = randf() * 0.2


## Yeniden doğunca eski hedefler unutulur.
func sifirla() -> void:
	state = "GEZ"
	_enemy = null
	_hurt_from = null
	_has_goal = false
	_rest = 0.0
	_stuck_n = 0
	_flee_t = -9.0
	_bag = null


## p: 1/60 saniyelik adımdaki olasılık. Adım süresi değişse de saniyedeki olasılık aynı kalır.
func _sans(p: float, dt: float) -> bool:
	return randf() < 1.0 - pow(1.0 - minf(p, 1.0), dt * 60.0)


func hurt_by(o: Fighter) -> void:
	_hurt_from = o
	if _enemy == null:
		_think = 0.0


func _physics_process(dt: float) -> void:
	if not f.alive or f.frozen or game.over:
		f.in_move = Vector2.ZERO
		f.in_fire = false
		return
	if game.kova:
		_kova(dt)
		return
	if game.phase == 0:
		_isle(dt)
		return
	_think -= dt
	_err_t -= dt
	_side_t -= dt
	_repath -= dt
	_cover_t -= dt
	_crouch_t -= dt
	_rest -= dt
	if _think <= 0.0:
		_think = (0.14 if Ayar.kalite > 0 else 0.24) + randf() * 0.08
		_perceive()
		_decide()
	f.in_fire = false
	f.in_aim = false
	f.in_crouch = _crouch_t > 0.0
	f.in_sprint = false
	if state != "YAGMA" and _bag != null:
		_release()
	match state:
		"SAVAS":
			_fight(dt)
		"YAGMA":
			_loot(dt)
		"IYILES":
			f.in_move = Vector2.ZERO
			f.in_crouch = true
			if f.heal_t <= 0.0:
				f.use_heal()
		_:
			if not _has_goal and _rest > 0.0:
				f.in_move = Vector2.ZERO
				f.in_crouch = true
				f.yaw += sin(_rest * 1.3) * dt * 0.9
			else:
				_walk(dt, state in ["ALAN", "KAC", "GOREV"])
				if game.tk and state == "GOREV" and not game.walls.is_empty():
					_siper_kir()


# ------------------------------------------------------- kovalamaca modları ---

var _prey: Fighter = null
var _threat: Fighter = null
var _drop_go := -1
var _item_t := 0.0


## Kovalayan en yakın kaçanı kovalar; kaçan kovalayandan uzaklaşır, iter, eşya kullanır.
func _kova(dt: float) -> void:
	var md: Node = game.kova
	_think -= dt
	_repath -= dt
	_rest -= dt
	_item_t -= dt
	f.in_fire = false
	f.in_aim = false
	f.in_crouch = false
	f.in_sprint = false
	var hunter: bool = md.is_chaser(f)
	if _think <= 0.0:
		_think = 0.12 + randf() * 0.08
		if hunter:
			_hunt_think()
		else:
			_flee_think()
	var z: Array = game.zone_now()
	if hunter and _prey != null and _prey.alive and not md.is_chaser(_prey):
		var d: Vector3 = _prey.global_position - f.global_position
		var flat := Vector2(d.x, d.z).length()
		# yakındaysa doğrudan üstüne, uzaktaysa yol bularak
		if flat < 8.0 and absf(d.y) < 1.5 and game.clear_line(f.eye(), _prey.chest()):
			var lead: Vector3 = _prey.global_position + _prey.hiz() * clampf(flat / 7.0, 0.0, 0.5)
			_steer(Vector2(lead.x, lead.z), true)
			_check_stuck(dt)
		else:
			_walk(dt, true)
		# nefesi az olan yakına kadar idareli koşar
		f.in_sprint = flat < 14.0 or f.stamina > md.nefes() * 0.9
		# çatıya kaçanın peşinden sıçrar, ama arada dinlenir
		if d.y > 2.2 and flat < 7.0 and f.is_on_floor() and _item_t <= 0.0:
			_item_t = 7.0
			f.velocity = Vector3(d.x, 0, d.z) * 0.75 + Vector3(0, 14.0, 0)
			f.position.y += 0.05
			f._was_floor = false
			f._dash = 0.0
		if flat < Db.KOVA.dokun - 0.2 and absf(d.y) < 1.4 and f.fire_cd <= 0.0 and _sans(0.5 + level * 0.2, dt):
			f.aim_dir = Vector3(d.x, 0, d.z).normalized()
			f.yaw = atan2(-d.x, -d.z)
			f.in_fire_new = true
		return
	if _threat != null and _threat.alive:
		var d: Vector3 = _threat.global_position - f.global_position
		var flat := Vector2(d.x, d.z).length()
		_walk(dt, true)
		f.in_sprint = true
		if md.kind == "salgin":
			# itme: çok yaklaşan kovalayanı it
			if flat < Db.KOVA.it - 0.2 and absf(d.y) < 1.4 and f.fire_cd <= 0.0 and _sans(0.3 + level * 0.25, dt):
				f.aim_dir = Vector3(d.x, 0, d.z).normalized()
				f.yaw = atan2(-d.x, -d.z)
				f.in_fire_new = true
			elif f.item != "" and _item_t <= 0.0:
				_use_item(d, flat)
		return
	_rest = minf(_rest, 1.5)
	_walk(dt, hunter)
	if not _has_goal:
		f.in_move = Vector2.ZERO


func _hunt_think() -> void:
	var md: Node = game.kova
	var best: Fighter = null
	var bs := INF
	var nb: Array = md._noback.get(f.slot, [-1, 0.0])
	for o in game.fighters:
		if o == f or not o.alive or md.is_chaser(o):
			continue
		if o.slot == nb[0] and game.t < nb[1]:
			continue
		var l: float = o.global_position.distance_to(f.global_position)
		# insan gibi: uzaktakini ancak görürse ya da sona doğru haritadan bilir
		if md.kind == "salgin" and l > 22.0 and not md.reveal() and (l > 60.0 or not game.clear_line(f.eye(), o.chest())):
			continue
		# yakındakine yapışır, sık sık hedef değiştirmez
		var s: float = l * (0.8 if o == _prey else 1.0)
		if s < bs:
			bs = s
			best = o
	_prey = best
	if _prey:
		var p := _prey.global_position
		if not _has_goal or _goal.distance_to(p) > 3.0:
			_go(p)
			_repath = minf(_repath, 0.5)
	elif not _has_goal:
		# kimseyi görmüyor: alanda dolaşıp arar
		var z: Array = game.zone_now()
		var q: Vector2 = z[0] + Vector2.from_angle(randf() * TAU) * sqrt(randf()) * z[1] * 0.85
		_go(Vector3(q.x, 0, q.y))


func _flee_think() -> void:
	var md: Node = game.kova
	var z: Array = game.zone_now()
	var me2 := Vector2(f.position.x, f.position.z)
	var near: Fighter = null
	var nd := INF
	for o in game.fighters:
		if o == f or not o.alive or not md.is_chaser(o):
			continue
		var l: float = o.global_position.distance_to(f.global_position)
		if l < nd:
			nd = l
			near = o
	var scared := 20.0 + level * 5.0
	if near != null and nd < scared:
		_threat = near
		# kovalayandan uzak, alanın içinde bir yer seç
		if not _has_goal or _repath < 1.2 or randf() < 0.25:
			var away := me2 - Vector2(near.position.x, near.position.z)
			var bp := me2
			var bv := -INF
			var hepsi: Array = game.fighters.filter(func(o): return o.alive and md.is_chaser(o) and o.global_position.distance_to(f.global_position) < 45.0)
			for i in 12:
				var a := away.angle() + randf_range(-1.9, 1.9)
				var q := me2 + Vector2.from_angle(a) * randf_range(14.0, 26.0)
				# bütün kovalayanlardan uzak dur, birinden kaçarken ötekine koşma
				var v := 40.0
				for o in hepsi:
					var op := Vector2(o.position.x, o.position.z)
					v = minf(v, minf(q.distance_to(op), ((me2 + q) * 0.5).distance_to(op) * 1.4))
				if not game.nav.reachable(Vector3(q.x, 0, q.y), 2.0):
					v -= 15.0
				var dz := q.distance_to(z[0])
				if dz > z[1] - 4.0:
					v -= (dz - z[1] + 4.0) * 4.0
				if game.world.height(q.x, q.y) < game.world.water_y:
					v -= 20.0
				if v > bv:
					bv = v
					bp = q
			_go(Vector3(bp.x, 0, bp.y))
		return
	_threat = null
	# alanın dışındaysa içeri
	if me2.distance_to(z[0]) > z[1] - 3.0:
		var c: Vector2 = game.zone_next()[0]
		var dir := (c - me2).normalized()
		_go(Vector3(me2.x, 0, me2.y) + Vector3(dir.x, 0, dir.y) * minf(me2.distance_to(c), 30.0))
		return
	# eşyasız sağlam yakındaki eşyaya gider
	if md.kind == "salgin" and f.item == "":
		var bd := 40.0
		var bp := Vector3.ZERO
		for d in md.drops.values():
			var l: float = d.p.distance_to(f.global_position)
			if l < bd:
				bd = l
				bp = d.p
		if bd < 40.0:
			_go(bp)
			return
	if not _has_goal and _rest <= 0.0:
		var nz: Array = game.zone_next()
		var r: float = sqrt(randf()) * maxf(nz[1] * 0.6, 4.0)
		var a := randf() * TAU
		_go(Vector3(nz[0].x + cos(a) * r, 0, nz[0].y + sin(a) * r))


func _use_item(d: Vector3, flat: float) -> void:
	var md: Node = game.kova
	match f.item:
		"sakiz":
			if flat > 4.0 and flat < 22.0 and game.clear_line(f.eye(), _threat.chest()):
				var tp := _threat.chest() + _threat.hiz() * (flat / Db.WEAPONS.sakiz.v)
				tp.y += flat * flat * Db.ARROW_G / (2.0 * Db.WEAPONS.sakiz.v * Db.WEAPONS.sakiz.v)
				f.aim_dir = (tp - f.eye()).normalized()
				f.yaw = atan2(-f.aim_dir.x, -f.aim_dir.z)
				md.use_item(f)
				_item_t = 0.6
		"barikat":
			# arkasında kovalayan varken
			if flat < 7.0 and Vector3(d.x, 0, d.z).normalized().dot(Basis(Vector3.UP, f.yaw) * Vector3(0, 0, 1)) > 0.3:
				md.use_item(f)
				_item_t = 2.0
		"muz":
			if flat < 9.0:
				md.use_item(f)
				_item_t = 2.0
		"yastik":
			if flat < 4.0:
				md.use_item(f)
				_item_t = 2.0


## Seçim adası: bir çantaya koş, başkası kaparsa yenisini seç.
func _isle(dt: float) -> void:
	f.in_aim = false
	f.in_fire = false
	if f.picked:
		f.in_move = Vector2.ZERO
		return
	_think -= dt
	if _bag == null or not is_instance_valid(_bag) or not game.bags.has(_bag.id):
		_bag = null
		if _think > 0.0:
			f.in_move = Vector2.ZERO
			return
		_think = 0.3 + randf() * 0.5
		var best := INF
		for b in game.bags.values():
			if b.kind == 4:
				# en yakın değil, biraz da zevke göre
				var d: float = b.ground.distance_to(Vector3(f.position.x, b.ground.y, f.position.z)) * randf_range(0.5, 1.6)
				if d < best:
					best = d
					_bag = b
		return
	var to: Vector3 = _bag.ground - f.position
	to.y = 0
	var l := to.length()
	if f.mode == Rig.Mode.GROUND and l < 1.7:
		f.in_move = Vector2.ZERO
		f.yaw = atan2(-to.x, -to.z)
		if not _bag.progress.has(f.slot):
			game.up(f, "c_bag", [_bag.id, true])
		return
	_side_t2 -= dt
	if _side_t2 <= 0.0 and f.mode == Rig.Mode.GROUND and _blocked():
		_side_t2 = 0.8
		_side_a = [-1.2, 1.2][randi() % 2]
		f.in_jump = true
	var a := atan2(-to.x, -to.z) + (_side_a if _side_t2 > 0.0 else 0.0)
	f.yaw = lerp_angle(f.yaw, a, 1.0 - exp(-dt * 9.8))
	f.in_move = Vector2(0, 1.0 if f.mode == Rig.Mode.GROUND else clampf(l / 8.0, 0.0, 1.0))
	f.in_sprint = true
	# aynı çantaya koşanı bıçakla iter
	for o in game.fighters:
		if o != f and not o.picked and o.mode == Rig.Mode.GROUND and o.position.distance_to(f.position) < 1.9 and _sans(0.03, dt):
			f.aim_dir = (o.position - f.position).normalized()
			f.in_fire_new = true


# ------------------------------------------------------------------- algı ---

func _perceive() -> void:
	var best: Fighter = null
	var bs := INF
	var fwd := Basis(Vector3.UP, f.yaw) * Vector3.FORWARD
	for o in game.fighters:
		if o == f or not o.alive or o.mode != Rig.Mode.GROUND or game.dost(f, o):
			continue
		var d: Vector3 = o.global_position - f.global_position
		var l := d.length()
		if l > SIGHT[level] * (0.65 if o.crouched() else 1.0):
			continue
		if o.hidden_from_bots() and l > 3.0:
			continue
		var known: bool = o == _enemy or o == _hurt_from
		if not known and l > 9.0 and fwd.dot(d / l) < 0.2:
			continue
		if game.smoke_blocks(f.eye(), o.chest()):
			continue
		if not (game.clear_line(f.eye(), o.chest()) or game.clear_line(f.eye(), o.eye())):
			continue
		var s: float = l * (0.6 if known else 1.0) + o.hp * 0.08
		if s < bs:
			bs = s
			best = o
	_hurt_from = null if randf() < 0.05 else _hurt_from
	if best != null:
		if best != _enemy:
			_enemy = best
			_seen_t = 0.0
		_can_see = true
		_lost_t = 0.0
		_last_pos = best.global_position
	else:
		_can_see = false
		if _enemy != null and not _enemy.alive:
			_enemy = null


func _armed() -> bool:
	for g in f.guns:
		if g != null and g.mag + g.res > 0:
			return true
	return false


func _decide() -> void:
	var z: Array = game.zone_now()
	var p := Vector2(f.position.x, f.position.z)
	var out: bool = p.distance_to(z[0]) > z[1] - 3.0
	var dist := f.position.distance_to(_enemy.global_position) if _enemy != null else INF
	_flee_t -= 0.18
	if game.tk and _gorev(dist):
		return
	if _enemy != null and _can_see and f.hp < 38.0 and dist > 7.0 and _flee_t < -6.0 and randf() < 0.35:
		_flee_t = 4.5
	if _flee_t > 0.0 and _enemy != null and not out:
		# canı azalan kaçar, sonra iyileşir
		var away := f.position - _enemy.global_position
		away.y = 0
		if not _has_goal or state != "KAC":
			_go(f.position + away.normalized().rotated(Vector3.UP, randf_range(-0.6, 0.6)) * 32.0)
		_use_power(dist)
		_state("KAC")
		return
	if _enemy != null and _can_see and (_armed() or dist < 5.0) and not (out and dist > 25.0) and (dist < _reach() or _hurt_from == _enemy):
		_use_power(dist)
		_state("SAVAS")
		return
	if out:
		var c: Vector2 = game.zone_next()[0]
		var dir := (c - p).normalized()
		_go(Vector3(p.x, 0, p.y) + Vector3(dir.x, 0, dir.y) * minf(p.distance_to(c), 45.0))
		_state("ALAN")
		return
	if _enemy != null and not _can_see:
		_lost_t += 0.18
		if f.hp < 60.0 and f.heals.sargi + f.heals.ilkyardim > 0:
			_state("IYILES")
			return
		if _lost_t < 5.0 and _armed():
			_go(_last_pos)
			_state("ARA")
			return
		_enemy = null
	if f.hp < 70.0 and f.heals.sargi + f.heals.ilkyardim > 0:
		_state("IYILES")
		return
	if game.tk:
		var g: Variant = game.tk.bot_hedef(f)
		if g != null:
			_go(g)
			_state("GOREV")
			return
	if _find_bag():
		_state("YAGMA")
		return
	if state == "GEZ" and not _has_goal and _rest > 0.0:
		return
	if not _has_goal or state != "GEZ":
		# yakındaki silah sesine bakmaya git; büyük haritada çatışma böyle başlar
		if not game.shots.is_empty() and _armed() and randf() < 0.3:
			var sh: Array = game.shots.back()
			if Time.get_ticks_msec() - sh[1] < 9000 and sh[0].distance_to(f.position) < 90.0 and sh[0].distance_to(f.position) > 12.0:
				_go(sh[0])
				_state("GEZ")
				return
		var a := randf() * TAU
		var nz: Array = game.zone_next()
		var r: float = sqrt(randf()) * maxf(nz[1] * 0.7, 4.0)
		_go(Vector3(nz[0].x + cos(a) * r, 0, nz[0].y + sin(a) * r))
	_state("GEZ")


## Takım görevi çatışmadan önemliyse (bayrağı taşımak) koşar; önünü kapatan barikatı kırar.
func _gorev(dist: float) -> bool:
	if dist > game.tk.bot_kos(f):
		var g: Variant = game.tk.bot_hedef(f)
		if g != null:
			_use_power(dist)
			_go(g)
			_state("GOREV")
			return true
	return false


## Göreve ateş ederek yürür: yüzü düşmanda, ayağı yolda.
func _ilerle(dt: float) -> bool:
	var g: Variant = game.tk.bot_hedef(f)
	if g == null:
		return false
	_go(g)
	if _repath <= 0.0:
		if not game.take_path_budget():
			return f.in_move.length() > 0.1
		_repath = 2.0 + randf()
		_path = game.nav.path(f.position, _goal)
		_pi = 1 if _path.size() > 1 else 0
	var p := Vector2(f.position.x, f.position.z)
	while _pi < _path.size() and p.distance_to(_path[_pi]) < 0.75:
		_pi += 1
	if _pi >= _path.size():
		return false
	var d := _path[_pi] - p
	var l := Basis(Vector3.UP, -f.yaw) * Vector3(d.x, 0, d.y).normalized()
	f.in_move = Vector2(l.x, -l.z)
	_check_stuck(dt)
	return true


## Önündeki siperi bulur: karşı takımın barikatına ateş eder.
func _siper_kir() -> bool:
	var fwd := Basis(Vector3.UP, f.yaw) * Vector3.FORWARD
	var h := f.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(f.chest(), f.chest() + fwd * 3.0, 4))
	if h.is_empty() or not h.collider.has_meta("siper"):
		return false
	var w: Dictionary = game.walls.get(h.collider.get_meta("siper"), {})
	if w.get("takim", -1) == f.takim:
		return false
	if f.weapon() == "bicak" and f.guns[0] != null:
		f.select(0)
	f.in_move = Vector2.ZERO
	f.aim_dir = (h.position - f.eye()).normalized()
	f.in_fire = true
	f.in_fire_new = f.fire_cd <= 0.0
	return true


## Elindeki silahla sonuç alabileceği uzaklık; ötesindekine boşuna ateş edip yerini belli etmez.
func _reach() -> float:
	var r := 8.0
	for g in f.guns:
		if g != null and g.mag + g.res > 0:
			r = maxf(r, {tabanca = 28.0, altipatlar = 34.0, makineli = 30.0, pompali = 16.0, tufek = 60.0, sniper = 95.0, yay = 32.0}[g.id])
	return r


func _state(s: String) -> void:
	if s != state:
		state = s
		if s == "YAGMA" or s == "GEZ":
			_has_goal = false if s == "YAGMA" else _has_goal


func _use_power(dist: float) -> void:
	if f.ab_gap > 0.0 or (f.ab_cd > 0.0 and f.ab2 == ""):
		return
	var k: String = Db.CHARS[f.ch].yetenek
	var second := f.ab_cd > 0.0
	if second:
		k = f.ab2
	var ok := false
	match k:
		"sifa":
			ok = f.hp < 55.0
		"kabuk", "siper":
			ok = f.hp < 70.0
		"sis", "gorunmez":
			ok = f.hp < 45.0
		"atilma":
			ok = dist < 10.0 or f.hp < 40.0
		"ofke":
			ok = dist < 30.0
		"zipla":
			ok = f.hp < 35.0
		_:
			ok = dist > 12.0
	if ok and randf() < 0.35:
		f.use_ability(second)


# ------------------------------------------------------------------- savaş ---

func _fight(dt: float) -> void:
	if _enemy == null or not _enemy.alive:
		_decide()
		return
	_seen_t += dt
	var from := f.eye()
	var to: Vector3 = _enemy.chest()
	var dist := from.distance_to(to)
	_pick_weapon(dist)
	var W: Dictionary = Db.WEAPONS.get(f.weapon(), Db.WEAPONS.bicak)
	if W.v > 0.0:
		# önleme: mermi varana kadar hedefin gideceği yer ve merminin düşüşü
		var ft: float = Db.flight(f.weapon(), dist)
		var ev := _enemy.hiz()
		to += Vector3(ev.x, 0, ev.z) * ft * [0.5, 0.8, 1.0][level]
		to.y += 0.5 * (Db.ARROW_G if f.weapon() == "yay" else Db.BULLET_G) * ft * ft - tan(Db.zero_angle(f.weapon())) * dist
	# nişan hatası zamanla azalır, hedef hızlıysa artar
	if _err_t <= 0.0:
		_err_t = 0.28
		var e := deg_to_rad(ERR[level]) * (1.0 + 1.6 * exp(-_seen_t * 1.2)) * (1.0 + _enemy.hiz().length() * 0.05)
		_err = Vector3(randfn(0, 1), randfn(0, 0.6), randfn(0, 1)) * tan(e) * dist * 0.55
	var d := (to + _err - from).normalized()
	f.aim_dir = f.aim_dir.slerp(d, 1.0 - exp(-dt * (9.0 + level * 3.0))).normalized() if f.aim_dir.dot(d) > -0.95 else d
	f.yaw = atan2(-f.aim_dir.x, -f.aim_dir.z)
	f.pitch = asin(clampf(f.aim_dir.y, -1.0, 1.0))
	# hareket: menzile göre yaklaş, uzaklaş, yana kay
	if _side_t <= 0.0:
		_side_t = randf_range(0.5, 1.4)
		_side = [-1.0, 1.0, 0.0][randi() % 3]
		if randf() < 0.12:
			f.in_jump = true
		if randf() < 0.25:
			_crouch_t = randf_range(0.6, 1.4)
	var gun: String = f.weapon()
	var ideal: float = {bicak = 1.0, pompali = 7.0, makineli = 13.0, tabanca = 16.0, altipatlar = 20.0, tufek = 28.0, sniper = 60.0, yay = 18.0}.get(gun, 18.0)
	var fb := clampf((dist - ideal) / 6.0, -1.0, 1.0)
	if gun == "bicak" and dist > 14.0:
		_go(_enemy.global_position)
		_walk(dt, true)
	elif game.tk and dist > 6.0 and game.tk.bot_ilerle(f) and _ilerle(dt):
		pass
	else:
		f.in_move = Vector2(_side, fb).limit_length(1.0)
		f.in_sprint = gun == "bicak"
		if _blocked():
			f.in_jump = true
	f.in_aim = dist > (24.0 if game.tk and game.tk.bot_ilerle(f) else 9.0) and gun != "bicak"
	# ateş
	if _seen_t > REACT[level] and f.aim_dir.dot(d) > cos(deg_to_rad(5.0 if dist > 10.0 else 14.0)):
		if f.cur == 3:
			f.in_fire_new = true
			return
		if W.oto:
			_burst -= dt
			if _burst < -0.35:
				_burst = randf_range(0.35, 0.9) if dist > 14.0 else 1.6
			f.in_fire = _burst > 0.0
		elif f.fire_cd <= 0.0 and _sans([0.05, 0.12, 0.3][level], dt):
			f.in_fire_new = true


func _pick_weapon(dist: float) -> void:
	if f.reload_t > 0.0 or f.fire_cd > 0.3:
		return
	var best := 2
	var bs := 0.0 if dist < 3.0 else -1.0
	for i in 2:
		var g: Variant = f.guns[i]
		if g == null or g.mag + g.res <= 0:
			continue
		var s: float = {pompali = 10.0 if dist < 12.0 else 1.0, makineli = 8.0 if dist < 28.0 else 3.0, tufek = 7.5, sniper = 9.0 if dist > 32.0 else 2.0, altipatlar = 5.0, tabanca = 4.0, yay = 5.5 if dist < 35.0 else 2.0}[g.id]
		if g.mag == 0:
			s *= 0.4
		if s > bs:
			bs = s
			best = i
	# arada bir bomba
	if dist > 9.0 and dist < 24.0 and f.gren.el + f.gren.molotof > 0 and _sans(0.004, get_physics_process_delta_time()):
		f.gren_sel = "el" if f.gren.el > 0 else "molotof"
		best = 3
	if f.cur != best:
		f.select(best)


# ------------------------------------------------------------------- yağma ---

func _find_bag() -> bool:
	if _bag != null and is_instance_valid(_bag) and _bag.is_inside_tree():
		return true
	_bag = null
	# çanta araması pahalı: saniyede bir
	if Time.get_ticks_msec() < _bag_ms:
		return false
	_bag_ms = Time.get_ticks_msec() + (900 if not game.cfg.get("test", false) else 0)
	var best := INF
	var nz: Array = game.zone_next()
	var full: bool = f.guns[0] != null and f.guns[1] != null
	# yalnız yayı olan bot önce ev arar
	var poor: bool = f.guns.all(func(q): return q == null or q.id == "yay")
	for b in game.bags.values():
		if _ban.has(b.id) or b.kind == 3 and (full or not _has_free(b)):
			continue
		var d := f.position.distance_to(b.ground)
		if d > (110.0 if poor else (60.0 if not full else 30.0)) or absf(b.ground.y - game.world.height(b.ground.x, b.ground.z)) > 1.0:
			continue
		if Vector2(b.ground.x, b.ground.z).distance_to(nz[0]) > nz[1] + 25.0:
			continue
		if b.kind == 1:
			d *= 0.6
		if d < best and game.nav.reachable(b.ground, 2.0):
			best = d
			_bag = b
	if _bag != null:
		_go(_bag.ground)
		return true
	return false


func _has_free(b: Node3D) -> bool:
	return b.item_hint != ""


func _release() -> void:
	if is_instance_valid(_bag):
		game.up(f, "c_bag", [_bag.id, false])
	_bag = null


func _loot(dt: float) -> void:
	if not is_instance_valid(_bag) or not game.bags.has(_bag.id):
		_bag = null
		_has_goal = false
		_think = 0.0
		return
	var d := Vector2(_bag.ground.x - f.position.x, _bag.ground.z - f.position.z).length()
	if d < 1.7 and _bag.ready_to_open():
		f.in_move = Vector2.ZERO
		f.yaw = atan2(f.position.x - _bag.ground.x, f.position.z - _bag.ground.z)
		if not _bag.progress.has(f.slot):
			game.up(f, "c_bag", [_bag.id, true])
		elif _bag.kind == 1:
			_race_t -= dt
			if _race_t <= 0.0:
				_race_t = randf_range(0.75, 1.25)
				game.up(f, "c_race", [_bag.id, randf() < [0.45, 0.6, 0.75][level]])
		return
	if d < 2.2:
		# son adımlar düz yürünür
		_steer(Vector2(_bag.ground.x, _bag.ground.z), false)
		_check_stuck(dt)
	else:
		if not _has_goal:
			_go(_bag.ground)
		_walk(dt, true)
	if _stuck_n > 3:
		_ban[_bag.id] = true
		_bag = null
		_stuck_n = 0


# ------------------------------------------------------------------ yürüme ---

func _go(p: Vector3) -> void:
	if _has_goal and _goal.distance_to(p) < 2.0:
		return
	_goal = p
	_has_goal = true
	_repath = 0.0


func _walk(dt: float, sprint: bool) -> void:
	if not _has_goal:
		f.in_move = Vector2.ZERO
		return
	if _repath <= 0.0:
		if not game.take_path_budget():
			return
		_repath = 2.5 + randf()
		_path = game.nav.path(f.position, _goal)
		_pi = 1 if _path.size() > 1 else 0
	var p := Vector2(f.position.x, f.position.z)
	while _pi < _path.size() and p.distance_to(_path[_pi]) < 0.75:
		_pi += 1
	if _pi >= _path.size():
		# uzun yol parça parça aranır; hedefe varmadıysa devamını iste
		if Vector2(_goal.x, _goal.z).distance_to(p) > 4.0 and _path.size() > 3:
			_repath = 0.0
			return
		_has_goal = false
		# vardığı yerde bir süre bekler ve çevreye bakar
		_rest = randf_range(4.0, 11.0)
		f.in_move = Vector2.ZERO
		return
	_steer(_path[_pi], sprint)
	_check_stuck(dt)


func _steer(to: Vector2, sprint: bool) -> void:
	var d := to - Vector2(f.position.x, f.position.z)
	var dt := get_physics_process_delta_time()
	f.yaw = lerp_angle(f.yaw, atan2(-d.x, -d.y), 1.0 - exp(-dt * 10.5))
	f.pitch = lerpf(f.pitch, 0.0, 1.0 - exp(-dt * 6.3))
	var l := Basis(Vector3.UP, -f.yaw) * Vector3(d.x, 0, d.y).normalized()
	f.in_move = Vector2(l.x, -l.z)
	f.in_sprint = sprint


func _blocked() -> bool:
	return f.in_move.length() > 0.5 and Vector2(f.velocity.x, f.velocity.z).length() < 0.6 and f.is_on_wall()


func _check_stuck(dt: float) -> void:
	_stuck_t += dt
	if _stuck_t > 0.8:
		if f.position.distance_to(_stuck_p) < 0.6:
			_stuck_n += 1
			f.in_jump = true
			_repath = 0.0
			if _stuck_n > 2:
				_has_goal = false
				if state != "YAGMA":
					_stuck_n = 0
		else:
			_stuck_n = maxi(_stuck_n - 1, 0)
		_stuck_t = 0.0
		_stuck_p = f.position
