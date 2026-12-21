extends Node3D
## Karakterin görüntüsü: voksel parçalar ve koddan yürüyen animasyon. Çarpışmayı etkilemez.

const A := preload("res://scripts/assets.gd")
const Db := preload("res://scripts/db.gd")

enum Mode { GROUND, FREEFALL, CHUTE, DEAD }

const HIP := 0.52
const TWO_HAND := ["makineli", "pompali", "tufek", "sniper", "yay"]

var body: Node3D            # ezilme/uzama burada
var hips: Node3D
var torso: Node3D
var head: Node3D
var aimp: Node3D            # silah ve kolların döndüğü eksen
var gun: Node3D
var arm_l: MeshInstance3D
var arm_r: MeshInstance3D
var leg_l: MeshInstance3D
var leg_r: MeshInstance3D
var tail: MeshInstance3D
var chute: Node3D
var parts: Array[MeshInstance3D] = []
var muzzle := Vector3.ZERO

var weapon := ""
var _ph := 0.0
var _aim := 0.0
var _crouch := 0.0
var _kick := 0.0
var _swing := 0.0
var _legyaw := 0.0
var _air := 0.0
var _flash := 0.0
var _squash := 0.0
var _hide := 0.0
var _hide_to := 0.0
var _chute := 0.0
var _dead := 0.0
var step_cb := Callable()
var _step_side := 1.0
var _overlay := false
var _far := false
var _names := {}              # parça -> model adı (uzakta kaba model için)


func build(char_idx: int) -> void:
	var id: String = Db.CHARS[char_idx].id
	body = Node3D.new()
	add_child(body)
	hips = _n(body, Vector3(0, HIP, 0))
	leg_l = _p("c_%s_bacak" % id, hips, Vector3(-0.125, 0, 0))
	leg_r = _p("c_%s_bacak" % id, hips, Vector3(0.125, 0, 0))
	torso = _n(body, Vector3(0, HIP - 0.02, 0))
	_p("c_%s_govde" % id, torso, Vector3.ZERO)
	tail = _p("c_%s_kuyruk" % id, torso, Vector3.ZERO)
	head = _n(torso, Vector3(0, 0.56, 0))
	_p("c_%s_kafa" % id, head, Vector3.ZERO)
	aimp = _n(torso, Vector3(0, 0.47, 0))
	arm_l = _p("c_%s_kol" % id, aimp, Vector3(-0.29, 0, 0))
	arm_r = _p("c_%s_kol" % id, aimp, Vector3(0.29, 0, 0))
	gun = _n(aimp, Vector3(0.1, -0.05, -0.36))
	chute = _n(body, Vector3(0, 3.9, 0))
	var pm := _p("parasut", chute, Vector3.ZERO)
	pm.set_instance_shader_parameter("boya", Db.CHARS[char_idx].renk)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var rope := MeshInstance3D.new()
			var bm := BoxMesh.new()
			var a := Vector3(sx * 1.5, 0.1, sz * 0.8)
			var b := Vector3(sx * 0.2, -2.85, 0)
			bm.size = Vector3(0.025, a.distance_to(b), 0.025)
			rope.mesh = bm
			rope.material_override = A.color(Color("efe6da"))
			rope.position = (a + b) * 0.5
			rope.quaternion = Quaternion(Vector3.UP, (a - b).normalized())
			chute.add_child(rope)
	chute.visible = false


func _n(par: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	par.add_child(n)
	return n


func _p(m: String, par: Node3D, pos: Vector3) -> MeshInstance3D:
	var mi := A.inst(m, "karakter")
	mi.position = pos
	par.add_child(mi)
	parts.append(mi)
	if m.begins_with("c_"):
		_names[mi] = m
	return mi


## Uzaktaki karakter kaba modelle çizilir ve gölge bırakmaz.
func set_far(on: bool) -> void:
	if on == _far:
		return
	_far = on
	for mi in _names:
		mi.mesh = A.mesh(_names[mi] + ("_u" if on else ""))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func set_weapon(w: String) -> void:
	if w == weapon:
		return
	weapon = w
	for c in gun.get_children():
		parts.erase(c)
		c.queue_free()
	if w == "":
		return
	var mi := _p("w_" + w, gun, Vector3.ZERO)
	mi.set_instance_shader_parameter("gizli", _hide)
	var bb := mi.mesh.get_aabb()
	muzzle = Vector3(0, 0.055, bb.position.z) if w != "yay" else Vector3(0, 0.03, -0.1)
	if _overlay:
		mi.material_overlay = A.mat("isaretli")
	_kick = 0.5


func muzzle_pos() -> Vector3:
	return gun.global_transform * muzzle


func kick(k: float) -> void:
	_kick = minf(_kick + k, 1.4)


func swing() -> void:
	_swing = 1.0


func flash() -> void:
	_flash = 1.0


func squash(k: float) -> void:
	_squash = k


func hide_to(v: float) -> void:
	_hide_to = v


func glow(c: Color) -> void:
	for p in parts:
		p.set_instance_shader_parameter("hale", c)


func mark(on: bool) -> void:
	if on == _overlay:
		return
	_overlay = on
	for p in parts:
		p.material_overlay = A.mat("isaretli") if on else null


func _point(arm: MeshInstance3D, target: Vector3, k: float, free: Basis) -> void:
	var d := target - arm.position
	var b := Basis(Quaternion(Vector3.DOWN, d.normalized()))
	var q := free.get_rotation_quaternion().slerp(b.get_rotation_quaternion(), k)
	arm.basis = Basis(q).scaled_local(Vector3(1, lerpf(1.0, clampf(d.length() / 0.42, 0.9, 1.35), k), 1))


## lv: yerel hız (x sağ, z arka). aim: 0..1 nişan. pitch: bakış açısı.
func animate(dt: float, lv: Vector3, grounded: bool, crouch: bool, aim: float, pitch: float, mode: int) -> void:
	var sp := Vector2(lv.x, lv.z).length()
	_aim = move_toward(_aim, aim, dt * 7.0)
	_crouch = move_toward(_crouch, 1.0 if crouch else 0.0, dt * 6.0)
	_air = move_toward(_air, 0.0 if grounded else 1.0, dt * 7.0)
	_kick = maxf(_kick - dt * 7.0, 0.0)
	_swing = maxf(_swing - dt * 4.0, 0.0)
	_squash = lerpf(_squash, 0.0, 1.0 - exp(-dt * 13.0))
	if _flash > 0.0 or _hide != _hide_to:
		_flash = maxf(_flash - dt * 9.0, 0.0)
		_hide = move_toward(_hide, _hide_to, dt * 3.0)
		for p in parts:
			p.set_instance_shader_parameter("parlama", _flash)
			p.set_instance_shader_parameter("gizli", _hide)
	_chute = move_toward(_chute, 1.0 if mode == Mode.CHUTE else 0.0, dt * 4.0)
	chute.visible = _chute > 0.01
	chute.scale = Vector3.ONE * maxf(_chute, 0.01)

	if mode == Mode.DEAD:
		_dead = minf(_dead + dt * 3.2, 1.0)
		var e := 1.0 - pow(1.0 - _dead, 3.0)
		body.rotation = Vector3(e * PI * 0.48, 0, 0)
		body.position.y = e * 0.16
		_point(arm_l, Vector3.ZERO, 0.0, Basis.from_euler(Vector3(0, 0, -1.4 * e)))
		_point(arm_r, Vector3.ZERO, 0.0, Basis.from_euler(Vector3(0, 0, 1.4 * e)))
		return

	# yürüme döngüsü: adım uzunluğu hıza göre
	var stride := 2.1 if not crouch else 1.3
	var prev := sin(_ph)
	if grounded and sp > 0.3:
		_ph += dt * sp / stride * PI * 1.25
		if signf(sin(_ph)) != signf(prev) and step_cb.is_valid():
			step_cb.call()
	else:
		_ph = lerpf(_ph, roundf(_ph / PI) * PI, 1.0 - exp(-dt * 12.0))
	var run := clampf(sp / 5.0, 0.0, 1.25) * (1.0 - _air)
	var s := sin(_ph)
	var c := cos(_ph)

	# bacaklar gidilen yöne döner, geri giderken ters çevrilir
	var want := 0.0
	var back := 1.0
	if sp > 0.5:
		var ang := atan2(-lv.x, -lv.z)
		if absf(ang) > PI * 0.62:
			ang = wrapf(ang + PI, -PI, PI)
			back = -1.0
		want = clampf(ang, -1.1, 1.1)
	_legyaw = lerp_angle(_legyaw, want, 1.0 - exp(-dt * 12.0))
	hips.rotation.y = _legyaw

	if mode != Mode.GROUND:
		_sky(dt, mode, lv)
		return
	body.rotation = Vector3.ZERO
	var amp := 0.85 * run
	leg_l.rotation = Vector3(s * amp * back + _crouch * 0.75 + _air * 0.55, 0, 0)
	leg_r.rotation = Vector3(-s * amp * back - _crouch * 0.55 - _air * 0.4, 0, 0)
	leg_l.position.y = maxf(0.0, c) * 0.07 * run
	leg_r.position.y = maxf(0.0, -c) * 0.07 * run
	var bob := absf(c) * 0.055 * run
	hips.position.y = HIP - _crouch * 0.13 + bob
	torso.position.y = HIP - 0.02 - _crouch * 0.15 + bob
	torso.rotation = Vector3(-(run * 0.13 * back * (1.0 - _aim) + _crouch * 0.22), _legyaw * 0.25 * (1.0 - _aim), s * 0.035 * run)
	body.scale = Vector3(1.0 + _squash * 0.6, 1.0 - _squash, 1.0 + _squash * 0.6)
	var t := Time.get_ticks_msec() * 0.001
	torso.scale.y = 1.0 + sin(t * 2.4) * 0.008
	tail.rotation = Vector3(sin(_ph * 1.0) * 0.12 * run + _air * 0.4, sin(t * 2.1) * 0.12 + s * 0.3 * run, 0)
	head.rotation = Vector3(clampf(pitch * 0.75, -0.7, 0.7) + _crouch * 0.2 + run * 0.1 * (1.0 - _aim), -torso.rotation.y, 0)

	# kollar ve silah
	var two: bool = weapon in TWO_HAND
	var armed := weapon != ""
	var low := 1.0 - _aim
	var kz := _kick * 0.09
	aimp.rotation = Vector3(pitch * lerpf(0.35, 1.0, _aim) - low * (0.55 if two else 0.35) - torso.rotation.x * _aim, low * (0.5 if two else 0.1), 0)
	aimp.rotation.x += _kick * 0.16 * _aim
	aimp.rotation.y -= torso.rotation.y * _aim
	var hold := Vector3(0.1, -0.05, -0.34) if two else Vector3(0.14, -0.02, -0.4)
	if weapon == "yay":
		hold = Vector3(0.02, 0.0, -0.46)
	if weapon == "bicak":
		hold = Vector3(0.2, -0.05, -0.36)
		if _swing > 0.0:
			var w := 1.0 - _swing
			var sw := sin(w * PI)
			hold += Vector3(-0.32 * sw, 0.05 * sw, -0.12 * sw)
			gun.rotation = Vector3(0, 1.3 * sw, -0.6 * sw)
		else:
			gun.rotation = Vector3(0.35, 0.15, 0)
	else:
		gun.rotation = Vector3(_kick * 0.12, 0, 0)
	gun.position = hold + Vector3(0, 0, kz)
	var fr := Basis.from_euler(Vector3(s * amp * 0.9, 0, 0.1))
	var fl := Basis.from_euler(Vector3(-s * amp * 0.9, 0, -0.1))
	_point(arm_r, gun.position + Vector3(0, -0.03, 0.02), 1.0 if armed else 0.0, fr)
	if two:
		_point(arm_l, gun.position + Vector3(-0.02, -0.0, -0.14), 1.0, fl)
	else:
		_point(arm_l, gun.position + Vector3(-0.03, -0.04, 0.03), _aim if weapon in ["tabanca", "altipatlar"] else 0.0, fl)


func _sky(dt: float, mode: int, lv: Vector3) -> void:
	var t := Time.get_ticks_msec() * 0.001
	hips.rotation.y = 0.0
	torso.rotation = Vector3.ZERO
	hips.position.y = HIP
	torso.position.y = HIP - 0.02
	if mode == Mode.FREEFALL:
		body.rotation.x = lerpf(body.rotation.x, -1.15 + lv.z * 0.012, 1.0 - exp(-dt * 6.0))
		body.rotation.z = lerpf(body.rotation.z, -lv.x * 0.03, 1.0 - exp(-dt * 6.0))
		leg_l.rotation = Vector3(-0.5 + sin(t * 9.0) * 0.12, 0, -0.35)
		leg_r.rotation = Vector3(-0.5 - sin(t * 9.0) * 0.12, 0, 0.35)
		head.rotation.x = 0.7
		aimp.rotation = Vector3.ZERO
		arm_l.basis = Basis.from_euler(Vector3(-0.3 + sin(t * 11.0) * 0.1, 0, -1.7))
		arm_r.basis = Basis.from_euler(Vector3(-0.3 - sin(t * 11.0) * 0.1, 0, 1.7))
	else:
		var sw := sin(t * 1.7) * 0.07
		body.rotation.x = lerpf(body.rotation.x, lv.z * 0.02, 1.0 - exp(-dt * 5.0))
		body.rotation.z = lerpf(body.rotation.z, -lv.x * 0.025 + sw, 1.0 - exp(-dt * 5.0))
		leg_l.rotation = Vector3(0.25 + sw, 0, 0)
		leg_r.rotation = Vector3(0.05 - sw, 0, 0)
		head.rotation.x = -0.15
		aimp.rotation = Vector3.ZERO
		arm_l.basis = Basis.from_euler(Vector3(0.1, 0, -2.75))
		arm_r.basis = Basis.from_euler(Vector3(0.1, 0, 2.75))
	gun.position = Vector3(0.0, -0.2, 0.22)
	gun.rotation = Vector3(-1.2, 0.0, 0.0)
	tail.rotation.x = 0.5
