extends Node3D
## Klavye ve fareyi oyuncuya aktarır, omuz üstü kamerayı yönetir. Ölünce izleyici olur.

const Rig := preload("res://scripts/rig.gd")
const Fighter := preload("res://scripts/fighter.gd")
const Db := preload("res://scripts/db.gd")
const A := preload("res://scripts/assets.gd")

var game: Node
var f: Fighter          # benim oyuncum
var target: Fighter     # kameranın baktığı
var cam: Camera3D
var yaw := 0.0
var pitch := -0.25
var paused := false
var auto := false               # testlerde oyuncuyu bot yönetir
var scoped := false
var trauma := 0.0
var _env_fog := 0.0

var _dist := 6.5
var _side := 0.0
var _rec := 0.0
var _rec_y := 0.0
var _t := 0.0
var _pivot := Vector3.ZERO
var _pivot_h := 1.5
var aim_enemy := false
var blok := Vector3.INF         # merminin takılacağı yakın engel (yoksa INF)
var kur := ""                   # kurulacak duvar: "siper", "barikat", "kale" (yoksa boş)
var kur_ok := false
var _kur_n: Node3D
var _kur_t := 0.0
var _kur_basili := false
var atlanir := false            # önünde atlanacak pencere ya da engel var
var _atla_t := 0.0
var _fare_ms := 0
var _fare_son := Vector2.ZERO
var _atildi := false
var _kilit_ms := 0
var _aim_on := false


func setup(g: Node, me: Fighter) -> void:
	game = g
	f = me
	target = me
	yaw = me.yaw
	cam = Camera3D.new()
	cam.far = 700.0
	cam.near = 0.06
	add_child(cam)
	cam.current = true
	_pivot = me.position


func jump_to(y: float) -> void:
	yaw = y
	pitch = -0.08
	_pivot = f.position
	_rec = 0.0


func recoil(deg: float, shake: float) -> void:
	_rec += deg_to_rad(deg)
	_rec_y += deg_to_rad(deg) * randf_range(-0.35, 0.35)
	add_trauma(shake)


func add_trauma(k: float) -> void:
	trauma = minf(trauma + k, 1.0)


func _unhandled_input(e: InputEvent) -> void:
	if paused:
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		# tarayıcı fareyi yalnızca tıklayınca kilitler
		if e is InputEventMouseButton and e.pressed and game.hud.end == null and not auto:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if e is InputEventMouseMotion:
		if _sahte(e.screen_relative):
			return
		var s: float = 0.0024 * Ayar.fare
		if scoped:
			s *= Ayar.fare_durbun * 0.3
		elif f.aiming():
			s *= Ayar.fare_nisan * 0.75
		yaw = wrapf(yaw - e.screen_relative.x * s, -PI, PI)
		pitch = clampf(pitch - e.screen_relative.y * s * (-1.0 if Ayar.ters_y else 1.0), -1.45, 1.35)


# ------------------------------------------------------------- duvar kurma ---

## Duvar kuran yetenek ve eşyalar önce yerini gösterir, ötekiler hemen çalışır.
func _yetenek(second: bool) -> void:
	var ne := ""
	if game.tk and game.tk.sade():
		return
	if game.kova:
		if not second and f.item == "barikat" and not game.kova.is_chaser(f):
			ne = "barikat"
	elif not (game.tk and game.tk.kral_mi(f)) and f.ab_gap <= 0.0:
		if second and f.ab2 == "siper":
			ne = "siper2"
		elif not second and Db.CHARS[f.ch].yetenek == "siper" and f.ab_cd <= 0.0:
			ne = "siper"
	if ne != "" and game.phase == 1:
		kur_tikla(ne)
	else:
		f.use_ability(second)


## İlk basış duvarın yerini gösterir, ikincisi (ya da sol tık) kurar.
func kur_tikla(ne: String) -> void:
	if kur != ne:
		kur_birak()
		kur = ne
		_kur_t = 12.0
		_kur_n = Node3D.new()
		var m := MeshInstance3D.new()
		m.mesh = A.mesh("tsiper")
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_kur_n.add_child(m)
		game.add_child(_kur_n)
		_kur_yurut(0.0)
		Sfx.ui("tik", -4.0)
		return
	if not kur_ok:
		Sfx.ui("bos", -4.0, 0.6)
		return
	kur_birak()
	_kur_basili = true
	match ne:
		"siper":
			f.use_ability(false)
		"siper2":
			f.use_ability(true)
		"barikat":
			game.kova.use_item(f)
		"kale":
			game.up(f, "c_md", ["c_barikat", [f.global_position, f.yaw]])


func kur_birak() -> void:
	kur = ""
	if _kur_n:
		_kur_n.queue_free()
		_kur_n = null


## Hayalet duvar: yeşilse konur, kırmızıysa yer uygun değil. Konum game.gd'deki _wall ile aynıdır.
func _kur_yurut(dt: float) -> void:
	if kur == "":
		return
	_kur_t -= dt
	if not f.alive or f.mode != Rig.Mode.GROUND or _kur_t < 0.0 or game.over:
		kur_birak()
		return
	var p: Vector3 = f.global_position + Basis(Vector3.UP, f.yaw) * Vector3(0, 0, -Db.DUVAR_ILERI)
	p.y = game._floor_y(p + Vector3(0, 0.6, 0)) - 0.1
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(2.3, 1.2, 0.3)
	q.shape = b
	q.collision_mask = 6
	q.exclude = [f.get_rid()]
	q.transform = Transform3D(Basis(Vector3.UP, f.yaw), p + Vector3(0, 1.0, 0))
	kur_ok = get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty() and absf(p.y - f.global_position.y) < 1.4
	_kur_n.position = p
	_kur_n.rotation.y = f.yaw
	(_kur_n.get_child(0) as MeshInstance3D).material_override = A.color(Color(0.35, 1.0, 0.5, 0.45) if kur_ok else Color(1.0, 0.3, 0.25, 0.45))


## Tarayıcı fare kilitliyken arada bir yüzlerce piksellik sahte hareket yollar; kamera kendi kendine
## dönmesin diye elle yapılamayacak kadar hızlı tek sıçramalar atılır.
func _sahte(r: Vector2) -> bool:
	var ms := Time.get_ticks_msec()
	var dt := clampi(ms - _fare_ms, 4, 40)
	_fare_ms = ms
	if ms - _kilit_ms < 120:
		return true
	var u := r.length()
	var once := _fare_son if dt < 40 else Vector2.ZERO
	_fare_son = r
	if u < 110.0 or u / dt < 13.0:
		_atildi = false
		return false
	# gerçek hızlı çevirme art arda büyüyerek gelir; tarayıcının sıçraması tek başınadır, bazen tersi de peşinden gelir
	var tek := u > once.length() * 5.0 + 60.0 or (_atildi and r.dot(once) < 0.0)
	_atildi = tek
	return tek


func _process(dt: float) -> void:
	# kilit yeni alındıysa ilk hareketler imlecin ortaya çekilmesidir
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_kilit_ms = Time.get_ticks_msec()
	if f.alive:
		target = f
		if auto:
			yaw = lerp_angle(yaw, f.yaw, 1.0 - exp(-dt * 8.0))
			pitch = lerpf(pitch, f.pitch if f.mode == Rig.Mode.GROUND else -0.5, 1.0 - exp(-dt * 8.0))
		else:
			_read(dt)
	elif not is_instance_valid(target) or not target.alive or Input.is_action_just_pressed("ates"):
		_next_target()
	_camera(dt)
	_kur_yurut(dt)
	_atla_t -= dt
	if _atla_t <= 0.0:
		_atla_t = 0.15
		atlanir = f.alive and not auto and f.is_on_floor() and not f.atlama_bul().is_empty()
	if f.alive and not auto:
		_aim()


func _next_target() -> void:
	if target == f and Time.get_ticks_msec() < game.died_at + 2600:
		return
	var i: int = target.slot if is_instance_valid(target) else 0
	for k in range(1, Db.MAX_PLAYERS + 1):
		for x in game.fighters:
			if x.slot == (i + k) % Db.MAX_PLAYERS and x.alive and (game.tk == null or x.takim == f.takim or game.tk.tekli()):
				target = x
				return


func _read(_dt: float) -> void:
	if paused or game.over:
		f.in_move = Vector2.ZERO
		f.in_fire = false
		f.in_aim = false
		f.in_sprint = false
		return
	f.in_move = Input.get_vector("sol", "sag", "geri", "ileri")
	f.in_sprint = Input.is_action_pressed("kos")
	f.in_crouch = Input.is_action_pressed("comel") and f.mode == Rig.Mode.GROUND
	var can: bool = f.mode == Rig.Mode.GROUND and f.weapon() != "bicak" and not f.frozen
	if Ayar.nisan_bas:
		if Input.is_action_just_pressed("nisan"):
			_aim_on = not _aim_on
		_aim_on = _aim_on and can and f.reload_t <= 0.0
		f.in_aim = _aim_on
	else:
		f.in_aim = Input.is_action_pressed("nisan") and can
	var locked := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name() == "headless"
	f.in_fire = Input.is_action_pressed("ates") and locked
	if kur != "" or _kur_basili:
		# duvar yerleştirirken sol tık kurar, sağ tık vazgeçer
		_kur_basili = Input.is_action_pressed("ates")
		f.in_fire = false
		f.in_aim = false
		if kur != "" and Input.is_action_just_pressed("ates") and locked:
			kur_tikla(kur)
		elif Input.is_action_just_pressed("nisan"):
			kur_birak()
	elif Input.is_action_just_pressed("ates") and locked:
		f.in_fire_new = true
	if Input.is_action_just_pressed("zipla"):
		f.in_jump = true
	f.yaw = yaw
	f.pitch = pitch
	if f.frozen or f.mode != Rig.Mode.GROUND:
		return
	if Input.is_action_just_pressed("doldur"):
		f.reload()
	if Input.is_action_just_pressed("iyiles"):
		f.use_heal()
	if Input.is_action_just_pressed("yetenek"):
		_yetenek(false)
	if Input.is_action_just_pressed("yetenek2"):
		_yetenek(true)
	for i in 3:
		if Input.is_action_just_pressed("silah%d" % (i + 1)):
			f.select(i)
	if Input.is_action_just_pressed("bomba"):
		f.select(3)
	if Input.is_action_just_pressed("at"):
		f.drop_gun()
	if Input.is_action_just_pressed("sonraki"):
		f.cycle(1)
	if Input.is_action_just_pressed("onceki"):
		f.cycle(-1)
	game.interact(Input.is_action_just_pressed("al"), Input.is_action_pressed("al"))


func _camera(dt: float) -> void:
	var t := target
	var sky: bool = t.mode == Rig.Mode.FREEFALL or t.mode == Rig.Mode.CHUTE
	var mine: bool = t == f and f.alive
	var ads: bool = mine and f.aiming()
	var W: Dictionary = Db.WEAPONS.get(t.weapon(), {})
	scoped = ads and W.get("durbun", false)
	# tepme: hızlı kalkar, yavaş iner
	var up := _rec * (1.0 - exp(-dt * 22.0))
	_rec -= up
	pitch = clampf(pitch + up * 0.8, -1.45, 1.35)
	var ry := _rec_y * (1.0 - exp(-dt * 22.0))
	_rec_y -= ry
	yaw += ry
	var want_d := 7.5 if sky else (2.05 if ads else 3.3)
	var want_s := 0.0 if sky else (0.64 if ads else 0.66)
	if not f.alive:
		want_d = 5.0
		want_s = 0.0
	var k := 1.0 - exp(-dt * 11.0)
	_dist = lerpf(_dist, want_d, k)
	_side = lerpf(_side, want_s, k)
	_pivot_h = lerpf(_pivot_h, 1.18 if t.crouched() else 1.55, k)
	var fov: float = Ayar.fov
	var want_fov := fov
	if scoped:
		want_fov = 13.0
	elif ads:
		want_fov = fov * 0.68
	elif mine and f.in_sprint and f.velocity.length() > 5.5:
		want_fov = fov + 6.0
	elif t.mode == Rig.Mode.FREEFALL:
		want_fov = fov + 10.0
	cam.fov = lerpf(cam.fov, want_fov, 1.0 - exp(-dt * 14.0))
	cam.far = 700.0 if Ayar.kalite > 0 else (450.0 if game.phase == 0 else 260.0)
	var vp: Vector3 = t.view_pos()
	_pivot = vp if (mine or _pivot.distance_to(vp) > 8.0) else _pivot.lerp(vp, 1.0 - exp(-dt * 14.0))
	# dürbünde nefes salınımı: çömelince azalır, koşarken artar
	var sw := Vector2.ZERO
	if scoped:
		var ts := Time.get_ticks_msec() * 0.001
		var am: float = 0.0016 * (0.4 if f.in_crouch else 1.0) * (1.0 + f.velocity.length() * 0.9)
		sw = Vector2(sin(ts * 0.9) + sin(ts * 1.7) * 0.4, cos(ts * 1.2)) * am
	var b := Basis.from_euler(Vector3(pitch + sw.y, yaw + sw.x, 0))
	var head := _pivot + Vector3(0, _pivot_h, 0)
	if scoped:
		cam.transform = Transform3D(b, f.eye() - f.global_position + vp + b * Vector3(0, 0, -0.25))
	else:
		var p1 := _sweep(head, head + b.x * _side)
		cam.transform = Transform3D(b, _sweep(p1, p1 + b.z * _dist))
	t.rig.visible = not scoped and (not mine or cam.position.distance_to(head) > 0.75)
	# sisli bataklıkta görüş kısalır
	var fogged: bool = game.world.in_fog(cam.position)
	_env_fog = lerpf(_env_fog, 1.0 if fogged else 0.0, 1.0 - exp(-dt * 1.6))
	game.world.env.fog_density = lerpf(game.world.FOG_D, 0.055, _env_fog)
	game.world.env.fog_light_color = (game.world.FOG_COL as Color).lerp(Color("c3ceca"), _env_fog)
	game.world.env.fog_sky_affect = _env_fog * 0.9
	# sarsıntı
	if trauma > 0.0:
		trauma = maxf(trauma - dt * 1.7, 0.0)
		_t += dt * 34.0
		var s := trauma * trauma * Ayar.sarsinti * (0.35 if scoped else 1.0)
		cam.position += b.x * sin(_t * 1.7) * 0.16 * s + b.y * sin(_t * 2.3) * 0.13 * s
		cam.rotate_object_local(Vector3.BACK, sin(_t * 1.1) * 0.035 * s)


func _sweep(a: Vector3, b: Vector3) -> Vector3:
	var d := b - a
	var l := d.length()
	if l < 0.01:
		return a
	d /= l
	var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b + d * 0.22, 5))
	return b if h.is_empty() else a + d * maxf(a.distance_to(h.position) - 0.22, 0.0)


func _aim() -> void:
	var fwd := -cam.global_basis.z
	var eye := f.eye()
	# mermi imleç çizgisinin üstünden, omuz hizasından çıkar: neye bakıyorsan ona gider
	var from := cam.global_position + fwd * maxf((eye - cam.global_position).dot(fwd), 0.0)
	var sp := get_world_3d().direct_space_state
	# omuz duvarın içindeyse gövdeye doğru çekilir, duvarın arkasından ateş edilemez
	var omuz := sp.intersect_ray(PhysicsRayQueryParameters3D.create(eye, from + (from - eye).normalized() * 0.08, 9))
	var acik := omuz.is_empty()
	var gecer: Array[RID] = game._gecer(f)
	var h := sp.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + fwd * 400.0, 11, gecer))
	var p := from + fwd * 400.0
	aim_enemy = false
	f.aim_uzak = 0.0
	if not h.is_empty():
		p = h.position
		f.aim_uzak = from.distance_to(p)
		aim_enemy = h.collider is CharacterBody3D and not game.dost(h.collider, f)
	blok = Vector3.INF
	if acik:
		f.aim_from = from
		f.aim_dir = fwd
		return
	from = eye.lerp(omuz.position, 0.6)
	f.aim_from = from
	var d := p - from
	f.aim_dir = d.normalized() if d.length() > 1.2 and d.normalized().dot(fwd) > 0.5 else fwd
	# omuz kapalıyken mermi imlece varamıyorsa takılacağı yer gösterilir
	if d.length() > 1.5 and Db.WEAPONS.get(f.weapon(), {}).get("v", 0.0) > 0.0:
		var b := sp.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + f.aim_dir * (d.length() - 0.6), 9))
		if not b.is_empty():
			blok = b.position
			aim_enemy = false
