extends Node
## Mermi imlecin gösterdiği yere gidiyor mu? Siperlerin dibinden binlerce atış dener (dağılma hariç).
## Godot --headless --fixed-fps 60 --path kapan res://tests/nisan.tscn -- <mod> [silah]

const Db := preload("res://scripts/db.gd")
const Game := preload("res://scripts/game.gd")

var g: Node
var silah := "tufek"


func _ready() -> void:
	seed(11)
	var a := OS.get_cmdline_user_args()
	Net.solo()
	Net.game_mode = a[0]
	if a.size() > 1:
		silah = a[1]
	Net.bot_ek = 1
	Net.bot_takim = [1, 1]
	Net.match_started.connect(_go)
	Net.start_match(7)


func _ray(p: Vector3, q: Vector3) -> Dictionary:
	return g.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p, q, 9))


func _go(cfg: Dictionary) -> void:
	g = Game.new()
	Net.game = g
	g.setup(cfg)
	add_child(g)
	await g.ready_to_play
	for f in g.fighters:
		if f.has_meta("bot"):
			f.get_meta("bot").set_physics_process(false)
	var c: Node = g.cam_ctl
	var me: Node = g.me
	c.set_process(false)
	me.set_physics_process(false)
	me.guns[0] = {id = silah, mag = 5, res = 50}
	me.cur = 0
	me.in_aim = true
	me.mode = 0 if me.mode == 0 else me.mode
	var W: Dictionary = Db.WEAPONS[silah]
	var ds := g.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
	var n := 0
	var sapan := 0
	var takilan := 0
	var uyari := 0
	var uz := 0.0
	var kapsul := CapsuleShape3D.new()
	kapsul.radius = 0.36
	kapsul.height = 1.6
	for tr in 60000:
		if n >= 3000:
			break
		var s: Array = g.world.solids[randi() % g.world.solids.size()]
		var o: Vector3 = s[0].origin
		var p := Vector3(o.x, 0, o.z) + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
		p.y = g.world.height(p.x, p.z) + 0.05
		if Vector2(p.x, p.z).length() > g.world.limit:
			continue
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = kapsul
		q.collision_mask = 13
		q.transform = Transform3D(Basis(), p + Vector3(0, 0.95, 0))
		if not ds.intersect_shape(q, 1).is_empty():
			continue
		me.global_position = p
		me._prev = p
		me.rig.position = p
		me.in_crouch = randf() < 0.3
		c.yaw = randf() * TAU
		c.pitch = randf_range(-0.12, 0.12)
		me.yaw = c.yaw
		c._rec = 0.0
		c._rec_y = 0.0
		c.trauma = 0.0
		for k in 3:
			c._camera(1.0)
		c._aim()
		# imlecin gösterdiği yer: oyuncunun omuz hizasından sonra ilk çarpılan nokta
		var fwd: Vector3 = -c.cam.global_basis.z
		var bas: Vector3 = c.cam.global_position + fwd * maxf((me.eye() - c.cam.global_position).dot(fwd), 0.0)
		var h := _ray(bas, bas + fwd * 120.0)
		if h.is_empty():
			continue
		var hd: Vector3 = h.position
		var l := bas.distance_to(hd)
		if l < 4.0:
			continue
		n += 1
		var v := _uc(me, W)
		var e := v.distance_to(hd)
		uz += minf(e, 50.0)
		if e > 0.35 + l * 0.01:
			sapan += 1
			if me.eye().distance_to(v) < l * 0.7:
				takilan += 1
			if c.blok != Vector3.INF:
				uyari += 1
	print("NISAN %s %s: %d atis, imlecten sapan %%%.1f (araya takilan %%%.1f, uyarili %%%.1f), ort fark %.2f m" % [Net.game_mode, silah, n, 100.0 * sapan / n, 100.0 * takilan / n, 100.0 * uyari / n, uz / n])
	get_tree().quit()


## Dağılmasız tek atışın vardığı yer.
func _uc(f: Node, W: Dictionary) -> Vector3:
	var from: Vector3 = f.fire_from() if f.has_method("fire_from") else f.eye()
	var side: Vector3 = f.aim_dir.cross(Vector3.UP).normalized()
	var up: Vector3 = side.cross(f.aim_dir)
	var za: float = f.zero(silah) if f.has_method("zero") else Db.zero_angle(silah)
	var d: Vector3 = (f.aim_dir + up * tan(za)).normalized()
	var ok_: bool = silah in ["yay", "sakiz"]
	var p := from
	if not ok_:
		var h := _ray(p, p + d * Db.INSTANT)
		if not h.is_empty():
			return h.position
		p += d * Db.INSTANT
	var v: Vector3 = d * W.v
	for i in 400:
		v.y -= (Db.ARROW_G if ok_ else Db.BULLET_G) / 60.0
		var h := _ray(p, p + v / 60.0)
		if not h.is_empty():
			return h.position
		p += v / 60.0
	return p
