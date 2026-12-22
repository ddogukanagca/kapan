extends Node3D
## Görsel efektler. Hepsi yereldir; oyun kuralını etkilemez. Parçacıklar minik küplerdir.

const A := preload("res://scripts/assets.gd")

var _cube := BoxMesh.new()

var _tr: Array = []           # izli mermiler
var _light_budget := 0


func _ready() -> void:
	_cube.size = Vector3.ONE


## Nokta ışıklar her malzemenin ikinci bir sürümünü derletir; tarayıcıda açılışı uzatmasın.
func _lights() -> bool:
	return Ayar.kalite > 0 and not OS.has_feature("web")


## Yükleme ekranı arkasında her malzemeyi bir kez çizdirir; ilk atışta, ilk patlamada takılma olmaz.
func warm(cam: Camera3D) -> void:
	var r := Node3D.new()
	add_child(r)
	r.global_transform = cam.global_transform.translated_local(Vector3(0, 0, -6))
	var i := 0
	for q in [["c_ayi_kafa", "karakter"], ["c_ayi_kafa", "isaretli"], ["canta", "voksel"], ["agac0", "agac"], ["canta", "su"], ["canta", "alan"], ["canta", "pus"], ["canta", "halka"], ["canta", "blok_dizi"], ["canta", "arazi"], ["canta", "cim"]]:
		var m := A.inst(q[0], q[1])
		m.position = Vector3((i % 5) - 2, (i / 5) - 1, 0) * 0.7
		m.scale = Vector3.ONE * 0.4
		r.add_child(m)
		i += 1
	for mt in [_mat(Color.WHITE), _mat(Color.WHITE, 1.5), _mat(Color(1, 1, 1, 0.3)), _mat(Color(1, 1, 1, 0.3), 0.0, true)]:
		var m := MeshInstance3D.new()
		m.mesh = _cube
		m.material_override = mt
		m.position = Vector3(i - 17, -1.6, 0) * 0.7
		m.scale = Vector3.ONE * 0.3
		r.add_child(m)
		i += 1
	var l := OmniLight3D.new()
	l.omni_range = 60.0
	l.visible = _lights()
	r.add_child(l)
	var p := r.global_position
	burst(p, Color.WHITE, {n = 4})
	burst(p, Color.WHITE, {n = 4, emit = 2.0})
	number(p, 10.0, true)
	for k in 5:
		await get_tree().process_frame
		if get_parent().log_on:
			print("ISITMA %d ms" % Time.get_ticks_msec())
	r.queue_free()


func _mat(c: Color, emit: float = 0.0, add: bool = false) -> ShaderMaterial:
	return A.color(c, emit, add)


## o: n, hiz, omur, boy, yayilma, yer(çekim), emit, yon
func burst(pos: Vector3, col: Color, o: Dictionary = {}) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _cube
	p.material_override = _mat(col, o.get("emit", 0.0))
	p.one_shot = o.get("tek", true)
	p.explosiveness = 1.0 if p.one_shot else 0.0
	p.amount = maxi(int(o.get("n", 10) * (0.4 if Ayar.kalite == 0 else 1.0)), 2)
	p.lifetime = o.get("omur", 0.5)
	p.direction = o.get("yon", Vector3.UP)
	p.spread = o.get("yayilma", 60.0)
	p.initial_velocity_min = o.get("hiz", 4.0) * 0.4
	p.initial_velocity_max = o.get("hiz", 4.0)
	p.gravity = Vector3(0, o.get("yer", -14.0), 0)
	var b: float = o.get("boy", 0.07)
	p.scale_amount_min = b * 0.5
	p.scale_amount_max = b * 1.3
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = o.get("alan", 0.05)
	p.particle_flag_rotate_y = false
	p.angular_velocity_max = 0.0
	var cv := Curve.new()
	cv.add_point(Vector2(0, 1))
	cv.add_point(Vector2(0.6, 0.85))
	cv.add_point(Vector2(1, 0))
	p.scale_amount_curve = cv
	p.color = Color.WHITE
	var g := Gradient.new()
	g.set_color(0, Color.WHITE)
	g.set_color(1, Color(0.7, 0.7, 0.7))
	p.color_initial_ramp = g
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = pos
	add_child(p)
	p.emitting = true
	if p.one_shot:
		_free_in(p, p.lifetime + 0.3)
	return p


func _free_in(n: Node, t: float) -> void:
	# düğüm önce silinmiş olabilir; kimliğiyle ara
	var id := n.get_instance_id()
	get_tree().create_timer(t).timeout.connect(func() -> void:
		var x := instance_from_id(id) as Node
		if x:
			x.queue_free())


func light(pos: Vector3, col: Color, e: float, r: float, t: float) -> void:
	if _light_budget > 5 or not _lights():
		return
	_light_budget += 1
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = e
	l.omni_range = r
	l.position = pos
	add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, t)
	tw.tween_callback(func() -> void:
		_light_budget -= 1
		l.queue_free())


func muzzle(pos: Vector3, dir: Vector3, big: bool) -> void:
	var m := MeshInstance3D.new()
	m.mesh = _cube
	m.material_override = _mat(Color("ffd35a"), 2.6)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = pos + dir * 0.12
	var s := 0.2 if big else 0.13
	m.scale = Vector3(s, s, s * 2.2)
	add_child(m)
	if absf(dir.y) < 0.99:
		m.look_at(m.global_position + dir)
		m.rotate_object_local(Vector3.BACK, randf() * PI)
	_free_in(m, 0.045)
	burst(pos + dir * 0.2, Color("ffb52e"), {n = 5, hiz = 6.0, omur = 0.14, boy = 0.05, yon = dir, yayilma = 24.0, emit = 2.0, yer = 0.0})
	light(pos, Color("ffc46a"), 2.2, 6.0, 0.07)


## Namludan hedefe akan parlak iz (ilk sürümdeki gibi).
func tracer(a: Vector3, b: Vector3, big: bool) -> void:
	var d := a.distance_to(b)
	if d < 2.0:
		return
	var m := MeshInstance3D.new()
	m.mesh = _cube
	m.material_override = _mat(Color("ffe9a8"), 1.8)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	var dir := (b - a) / d
	m.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)
	_tr.append({m = m, a = a, dir = dir, d = d, t = 0.0, w = 0.045 if big else 0.026, big = big})


func _process(dt: float) -> void:
	for i in range(_tr.size() - 1, -1, -1):
		var t: Dictionary = _tr[i]
		t.t += dt * (520.0 if t.big else 330.0)
		var len: float = 9.0 if t.big else 5.5
		if t.t - len > t.d:
			t.m.queue_free()
			_tr.remove_at(i)
			continue
		var s0: float = clampf(t.t - len, 0.0, t.d)
		var s1: float = clampf(t.t, 0.0, t.d)
		t.m.position = t.a + t.dir * (s0 + s1) * 0.5
		t.m.scale = Vector3(t.w, t.w, maxf(s1 - s0, 0.05))


## Uçan merminin görüntüsü; konumunu game.gd yürütür.
func bullet(w: String) -> MeshInstance3D:
	if w == "yay":
		var a := A.inst("w_ok")
		a.set_meta("s", Vector3.ONE * 1.25)
		add_child(a)
		return a
	var m := MeshInstance3D.new()
	m.mesh = _cube
	if w == "sakiz":
		m.material_override = _mat(Color("ff7fc8"), 1.2)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.set_meta("s", Vector3(0.16, 0.16, 0.16))
		add_child(m)
		return m
	m.material_override = _mat(Color("ffe9a8"), 1.8)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.set_meta("s", Vector3(0.045, 0.045, 5.0) if w == "sniper" else (Vector3(0.022, 0.022, 0.9) if w == "pompali" else Vector3(0.028, 0.028, 2.4)))
	add_child(m)
	return m


func stuck_arrow(p: Vector3, dir: Vector3) -> void:
	var a := A.inst("w_ok")
	add_child(a)
	a.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT).scaled(Vector3.ONE * 1.25)
	a.position = p - dir * 0.38
	_free_in(a, 12.0)


## Keskin nişancı izi havada kalır, atanın yerini ele verir.
func trail(a: Vector3, b: Vector3) -> void:
	var d := a.distance_to(b)
	if d < 3.0:
		return
	var s := MeshInstance3D.new()
	s.mesh = _cube
	var sm := A.color_new(Color(0.87, 0.9, 0.91, 0.35))
	s.material_override = sm
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dir := (b - a) / d
	s.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT) * Basis.from_scale(Vector3(0.03, 0.03, d))
	s.position = (a + b) * 0.5
	add_child(s)
	var tw := s.create_tween()
	tw.tween_method(func(v: float) -> void: s.set_instance_shader_parameter("ac", v), 1.0, 0.0, 0.9)
	tw.tween_callback(s.queue_free)


## Beyaz halka ve ışık huzmesi. up: çanta seçilince (yükselen), değilse varışta (sönen).
func ring(p: Vector3, dur: float, up: bool) -> void:
	var root := Node3D.new()
	add_child(root)
	root.position = p
	var hs := [[1.15, 2.2], [0.8, 30.0]]
	for h in hs:
		var c := CylinderMesh.new()
		c.top_radius = h[0]
		c.bottom_radius = h[0]
		c.height = h[1]
		c.radial_segments = 40
		c.cap_top = false
		c.cap_bottom = false
		var m := MeshInstance3D.new()
		m.mesh = c
		m.material_override = A.mat("halka")
		m.position.y = h[1] * 0.5
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.set_instance_shader_parameter("ac", 0.0)
		root.add_child(m)
		var tall: bool = h[1] > 5.0
		var a := 0.55 if tall else 1.0
		var set_a := func(v: float) -> void: m.set_instance_shader_parameter("ac", v)
		var tw := m.create_tween()
		if up:
			tw.tween_method(set_a, 0.0, a * 0.5, 0.35)
			tw.tween_method(set_a, a * 0.5, a * 1.6, maxf(dur - 0.4, 0.1)).set_ease(Tween.EASE_IN)
		else:
			tw.tween_method(set_a, a * 1.6, 0.0, dur).set_ease(Tween.EASE_OUT)
	# yerdeki kalın halka
	var t := TorusMesh.new()
	t.inner_radius = 1.08
	t.outer_radius = 1.26
	t.rings = 40
	t.ring_segments = 6
	var g := MeshInstance3D.new()
	g.mesh = t
	g.material_override = _mat(Color("ffffff"), 1.8)
	g.position.y = 0.06
	g.scale = Vector3(0.1, 0.4, 0.1) if up else Vector3(1, 0.4, 1)
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(g)
	var tg := g.create_tween()
	if up:
		tg.tween_property(g, "scale", Vector3(1, 0.4, 1), 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tg.tween_property(g, "position:y", 1.9, maxf(dur - 0.5, 0.1)).set_trans(Tween.TRANS_SINE)
	else:
		g.position.y = 1.9
		tg.tween_property(g, "position:y", 0.05, dur * 0.5).set_trans(Tween.TRANS_SINE)
		tg.tween_property(g, "scale", Vector3(1.9, 0.02, 1.9), dur * 0.4)
	burst(p + Vector3(0, 0.3, 0), Color("ffffff"), {n = 36, hiz = 3.2, omur = dur * 0.6, boy = 0.07, emit = 1.6, yer = 1.5, alan = 1.0, yayilma = 25.0})
	light(p + Vector3(0, 1.2, 0), Color("fff6e0"), 4.0, 9.0, dur)
	_free_in(root, dur + 0.1)


## Işınlanan oyuncunun arkasında kalan parıltı.
func beam_out(p: Vector3) -> void:
	burst(p + Vector3(0, 0.9, 0), Color("ffffff"), {n = 44, hiz = 9.0, omur = 0.8, boy = 0.1, emit = 2.0, yer = 4.0, alan = 0.4, yayilma = 20.0})


func impact(pos: Vector3, n: Vector3, col: Color) -> void:
	burst(pos + n * 0.05, col, {n = 7, hiz = 4.0, omur = 0.45, boy = 0.075, yon = n, yayilma = 48.0})


func fluff(pos: Vector3, dir: Vector3, col: Color, head: bool) -> void:
	burst(pos, col, {n = 16 if head else 9, hiz = 5.5, omur = 0.55, boy = 0.085, yon = dir, yayilma = 40.0})
	burst(pos, Color("e5484d"), {n = 6, hiz = 4.0, omur = 0.4, boy = 0.06, yon = dir, yayilma = 50.0})


func dust(pos: Vector3, k: float = 1.0) -> void:
	burst(pos + Vector3(0, 0.08, 0), Color("cdbb98"), {n = int(8 * k), hiz = 2.6 * k, omur = 0.5, boy = 0.12 * k, yayilma = 85.0, yer = 1.0, alan = 0.25 * k})


func boom(pos: Vector3) -> void:
	var s := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radial_segments = 14
	sp.rings = 7
	s.mesh = sp
	var m := A.color_new(Color(1.0, 0.94, 0.72, 0.9), 2.0)
	s.material_override = m
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.position = pos
	s.scale = Vector3.ONE * 0.6
	add_child(s)
	var tw := s.create_tween().set_parallel()
	tw.tween_property(s, "scale", Vector3.ONE * 5.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void: s.set_instance_shader_parameter("ac", v), 1.0, 0.0, 0.2)
	_free_in(s, 0.25)
	burst(pos, Color("ffae2e"), {n = 34, hiz = 15.0, omur = 0.45, boy = 0.34, yayilma = 180.0, emit = 2.2, yer = 2.0})
	burst(pos, Color("e5562a"), {n = 24, hiz = 10.0, omur = 0.7, boy = 0.42, yayilma = 180.0, emit = 1.4, yer = 3.0})
	burst(pos, Color("4a4640"), {n = 34, hiz = 7.0, omur = 1.6, boy = 0.62, yayilma = 180.0, yer = 2.6, alan = 0.8})
	burst(pos, Color("7a5a3a"), {n = 26, hiz = 13.0, omur = 1.1, boy = 0.2, yayilma = 70.0, yer = -20.0})
	light(pos + Vector3.UP, Color("ffb04a"), 9.0, 20.0, 0.35)


## Küplerden oluşan sis kütlesi.
func smoke(pos: Vector3, r: float, dur: float, col: Color) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _cube
	var n := 190 if Ayar.kalite > 0 else 80
	mm.instance_count = n
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pos)
	for i in n:
		var d := Vector3(rng.randfn(), rng.randfn() * 0.7, rng.randfn()).normalized() * r * pow(rng.randf(), 0.45)
		d.y = absf(d.y) * 0.75
		var s := rng.randf_range(0.7, 1.35) * r * 0.26
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, 0).scaled(Vector3.ONE * s), d))
		mm.set_instance_color(i, Color.WHITE.darkened(rng.randf() * 0.36))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = _mat(col)
	mi.position = pos
	mi.scale = Vector3.ONE * 0.05
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(mi, "scale", Vector3(1.08, 1.05, 1.08), dur - 2.4)
	tw.tween_property(mi, "scale", Vector3(1.2, 0.02, 1.2), 1.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(mi.queue_free)


func fire(pos: Vector3, r: float, dur: float) -> void:
	var a := burst(pos, Color("ff9a2e"), {n = 70, hiz = 2.6, omur = 0.7, boy = 0.3, yayilma = 25.0, emit = 1.8, yer = 3.0, tek = false})
	var b := burst(pos, Color("e2452a"), {n = 50, hiz = 1.8, omur = 0.9, boy = 0.34, yayilma = 25.0, emit = 1.3, yer = 2.0, tek = false})
	for p in [a, b]:
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		p.emission_ring_axis = Vector3.UP
		p.emission_ring_radius = r
		p.emission_ring_inner_radius = 0.0
		p.emission_ring_height = 0.1
		var id: int = p.get_instance_id()
		get_tree().create_timer(dur).timeout.connect(func() -> void:
			var x := instance_from_id(id) as CPUParticles3D
			if x:
				x.emitting = false)
		_free_in(p, dur + 1.2)
	var l := OmniLight3D.new()
	l.visible = _lights()
	l.light_color = Color("ff9a3e")
	l.light_energy = 3.0
	l.omni_range = 9.0
	l.position = pos + Vector3.UP
	add_child(l)
	_free_in(l, dur)
	var s := AudioStreamPlayer3D.new()
	s.stream = Sfx.snd("alev")
	s.bus = "Efekt"
	s.unit_size = 6.0
	s.position = pos
	s.max_distance = 40.0
	add_child(s)
	s.play()
	_free_in(s, dur)


func number(pos: Vector3, dmg: float, head: bool) -> void:
	var l := Label3D.new()
	l.text = str(roundi(dmg))
	l.font = Ayar.font_px
	l.font_size = 72 if head else 52
	l.outline_size = 16
	l.modulate = Ayar.C_GOLD if head else Color("fff6e0")
	l.outline_modulate = Color("2a1210")
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0011
	l.position = pos + Vector3(randf_range(-0.25, 0.25), 0.3, 0)
	add_child(l)
	var tw := l.create_tween().set_parallel()
	l.scale = Vector3.ONE * 1.5
	tw.tween_property(l, "scale", Vector3.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y + 0.75, 0.75).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.3).set_delay(0.45)
	tw.tween_property(l, "outline_modulate:a", 0.0, 0.3).set_delay(0.45)
	_free_in(l, 0.8)


func beam(col: Color, h: float = 60.0, r: float = 0.35) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r * 0.4
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 8
	c.cap_top = false
	c.cap_bottom = false
	m.mesh = c
	m.material_override = _mat(Color(col.r, col.g, col.b, 0.20), 0.0, true)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position.y = h * 0.5
	return m
