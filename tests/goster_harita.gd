extends SceneTree
## Haritadan ekran görüntüsü: --script res://tests/goster_harita.gd -- <klasör> [tohum]


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var t := Time.get_ticks_msec()
	var w: Node3D = load("res://scripts/world.gd").new()
	root.add_child(w)
	w.build(int(a[1]) if a.size() > 1 else 7)
	print("harita ms: ", Time.get_ticks_msec() - t, " canta: ", w.bag_spots.size(), " ev: ", w.houses.size())
	var cam := Camera3D.new()
	cam.far = 600
	root.add_child(cam)
	cam.current = true
	var v: Vector2 = w.villages[0]
	var g := func(x: float, z: float, up: float) -> Vector3: return Vector3(x, w.height(x, z) + up, z)
	var shots := [
		[Vector3(-160, 150, 160), Vector3(0, 0, 0)],
		[g.call(v.x + 26, v.y + 20, 8.0), g.call(v.x, v.y, 1.0)],
		[g.call(v.x + 1, v.y + 3, 1.9), g.call(v.x - 9, v.y - 7, 1.4)],
		[g.call(w.plaza.x + 20, w.plaza.y + 20, 4), g.call(w.plaza.x, w.plaza.y, 2)],
		[g.call(w.lakes[0][0].x + 24, w.lakes[0][0].y + 18, 7), g.call(w.lakes[0][0].x, w.lakes[0][0].y, 0)],
		[g.call(w.fog_c.x + 38, w.fog_c.y + 8, 6), g.call(w.fog_c.x, w.fog_c.y, 1)]]
	for i in shots.size():
		cam.look_at_from_position(shots[i][0], shots[i][1])
		for k in 25:
			await process_frame
		root.get_texture().get_image().save_png("%s/harita%d.png" % [a[0], i])
	print("fps ", Engine.get_frames_per_second(), " ucgen ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	quit()
