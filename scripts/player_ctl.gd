extends Node3D
## Klavye ve fareyi oyuncuya aktarır, omuz üstü kamerayı yönetir. Ölünce izleyici olur.

const Rig := preload("res://scripts/rig.gd")
const Fighter := preload("res://scripts/fighter.gd")
const Db := preload("res://scripts/db.gd")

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
		var s: float = 0.0024 * Ayar.fare
		if scoped:
			s *= Ayar.fare_durbun * 0.3
		elif f.aiming():
			s *= Ayar.fare_nisan * 0.75
		yaw = wrapf(yaw - e.screen_relative.x * s, -PI, PI)
		pitch = clampf(pitch - e.screen_relative.y * s * (-1.0 if Ayar.ters_y else 1.0), -1.45, 1.35)


func _process(dt: float) -> void:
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
	if f.alive and not auto:
		_aim()


func _next_target() -> void:
	if target == f and Time.get_ticks_msec() < game.died_at + 2600:
		return
	var i: int = target.slot if is_instance_valid(target) else 0
	for k in range(1, 11):
		for x in game.fighters:
			if x.slot == (i + k) % 10 and x.alive:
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
	if Input.is_action_just_pressed("ates") and locked:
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
		f.use_ability(false)
	if Input.is_action_just_pressed("yetenek2"):
		f.use_ability(true)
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
	var from := cam.global_position + fwd * (0.4 if scoped else _dist * 0.9)
	var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + fwd * 400.0, 7, [f.get_rid()]))
	var p := from + fwd * 400.0
	aim_enemy = false
	if not h.is_empty():
		p = h.position
		aim_enemy = h.collider is CharacterBody3D
	var d := p - f.eye()
	f.aim_dir = d.normalized() if d.length() > 1.2 and d.normalized().dot(fwd) > 0.5 else fwd
