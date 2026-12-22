extends SceneTree
## Aynı açılardan görsel karşılaştırma (tarayıcıdaki çizim yoluyla):
## G --path . --rendering-method gl_compatibility --resolution 1280x720 --script res://tests/goster_gorsel.gd -- <klasör> [kalite 0..2]


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	await process_frame
	var ayar: Node = root.get_node("Ayar")
	ayar.kalite = int(a[1]) if a.size() > 1 else 1
	ayar.piksel = 0
	ayar.otomatik = false
	ayar.tam_ekran = false
	var kok := Node3D.new()
	kok.set_script(load("res://tests/goster_kok.gd"))
	root.add_child(kok)
	var w: Node3D = load("res://scripts/world.gd").new()
	kok.world = w
	kok.add_child(w)
	w.build(7)
	var isle: Node3D = load("res://scripts/island.gd").new()
	kok.add_child(isle)
	isle.build(7, 20)
	kok.add_child(load("res://scripts/quality.gd").new())
	ayar.apply()
	var cam := Camera3D.new()
	cam.far = 700
	cam.fov = 74
	kok.add_child(cam)
	cam.current = true
	var v: Vector2 = w.villages[0]
	var g := func(x: float, z: float, up: float) -> Vector3: return Vector3(x, w.height(x, z) + up, z)
	# köyün yakınında, açık ve düz bir yerde duran karakterler
	var rigs := []
	var o := v
	for q in 400:
		var c := v + Vector2.from_angle(q * 2.4) * (12.0 + q * 0.1)
		if w.free_at(c.x, c.y, 6.0) and w.slope(c.x, c.y) < 0.2 and w._w(c.x, c.y).r < 0.1:
			o = c
			break
	for i in 5:
		var r: Node3D = load("res://scripts/rig.gd").new()
		kok.add_child(r)
		r.build(i * 2)
		r.set_weapon(["tabanca", "makineli", "tufek", "pompali", "yay"][i])
		r.position = g.call(o.x + (i - 2) * 1.3, o.y, 0.0)
		r.rotation.y = PI - 0.35
		rigs.append(r)
	var l: Vector2 = w.lakes[0][0]
	var lr: float = w.lakes[0][1] * 1.75
	var shots := {
		genel = [Vector3(-150, 95, 150), Vector3(0, 0, 0)],
		koy = [g.call(v.x + 26, v.y + 20, 6.0), g.call(v.x, v.y, 1.0)],
		oyuncu = [g.call(v.x + 20, v.y - 16, 2.2), g.call(v.x - 40, v.y + 20, 2.0)],
		karakter = [g.call(o.x + 1.0, o.y + 3.6, 1.6), g.call(o.x, o.y, 0.9)],
		meydan = [g.call(w.plaza.x + 20, w.plaza.y + 20, 4), g.call(w.plaza.x, w.plaza.y, 2)],
		gol = [g.call(l.x + lr * 0.95, l.y + lr * 0.5, 2.6), Vector3(l.x, w.water_y, l.y)],
		bataklik = [g.call(w.fog_c.x + 38, w.fog_c.y + 8, 6), g.call(w.fog_c.x, w.fog_c.y, 1)],
		gunes = [g.call(v.x + 10, v.y + 24, 3.0), g.call(v.x + 10, v.y + 24, 3.0) + w.sun.global_basis.z * 30.0 - Vector3(0, 12, 0)],
		ada = [Vector3(0, isle.position.y + 9, 34), Vector3(0, isle.position.y + 1, 0)]}
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var top := 0.0
	for n in shots:
		cam.look_at_from_position(shots[n][0], shots[n][1])
		var gpu := 0.0
		for k in 160:
			for r in rigs:
				r.animate(0.016, Vector3.ZERO, true, false, 1.0, 0.0, 0)
			await process_frame
			if k >= 100:
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()) / 60.0
		top += gpu
		root.get_texture().get_image().save_png("%s/%s.png" % [a[0], n])
		print(n, " gpu ms %.2f" % gpu, " cizim ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " ucgen ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	print("TOPLAM gpu ms %.2f" % top)
	quit()
