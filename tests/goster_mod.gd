extends SceneTree
## Mod haritalarından görüntü: --script res://tests/goster_mod.gd -- <klasör> [mod]
## Her harita için: tepeden plan, eğik genel görünüm ve göz hizasından iki kare.

const GOZ := {
	salgin = [[Vector3(-48, 17, 52), Vector3(-14, 2, 8)], [Vector3(-29, 6.6, -21), Vector3(-29, 4.5, 6)]],
	patates = [[Vector3(26, 6, 26), Vector3(0, 1, 0)], [Vector3(16, 1.7, 3), Vector3(-10, 1.4, -3)]],
	bayrak = [[Vector3(-72, 9, 14), Vector3(-40, 0, -2)], [Vector3(-30, 1.8, 1), Vector3(0, 2, 0)]],
	kanyon = [[Vector3(-26, 9, 22), Vector3(0, 0, -4)], [Vector3(-20, 2, -2), Vector3(4, 1.4, 0)], [Vector3(-3, 2.2, 26), Vector3(0, 3.5, 14)]],
	tapinak = [[Vector3(-30, 13, 26), Vector3(0, 2, 0)], [Vector3(-24, 1.8, 3), Vector3(0, 2.2, 0)], [Vector3(-9, 4, -26), Vector3(0, 1.2, -42)]],
	saray = [[Vector3(-28, 15, 24), Vector3(0, 0, 0)], [Vector3(-20, 1.8, 1), Vector3(6, 2, 0)], [Vector3(-12, 9, -18), Vector3(0, 0, -38)], [Vector3(-10, 6, 20), Vector3(1, 0, 38)]],
	kale = [[Vector3(16, 12, 42), Vector3(0, 1, -10)], [Vector3(4, 1.8, 26), Vector3(0, 3, 0)], [Vector3(12, 7, -2), Vector3(0, 0, -24)]],
	botlar = [[Vector3(26, 10, 28), Vector3(0, 1, 0)], [Vector3(2, 1.8, -52), Vector3(0, 2, 0)]],
}


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for m in (GOZ.keys() if a.size() < 2 else [a[1]]):
		var w: Node3D = load("res://scripts/world_mod.gd").new()
		w.harita = m
		root.add_child(w)
		var t := Time.get_ticks_msec()
		w.build(7)
		print(m, " ms ", Time.get_ticks_msec() - t, " ev ", w.houses.size(), " eşya ", w.house_spots.size(), "+", w.bag_spots.size())
		var cam := Camera3D.new()
		cam.far = 700
		root.add_child(cam)
		cam.current = true
		var L: float = w.limit
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = L * 2.0 + 12.0
		w.env.fog_enabled = false
		cam.position = Vector3(0, 200, 0)
		cam.rotation = Vector3(-PI * 0.5, 0, 0)
		await _al("%s/%s_plan.png" % [a[0], m])
		w.env.fog_enabled = true
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.fov = 55
		cam.look_at_from_position(Vector3(L * 0.25, L * 0.95, L * 1.15), Vector3(0, 0, L * 0.08))
		await _al("%s/%s_genel.png" % [a[0], m])
		cam.fov = 70
		for i in GOZ[m].size():
			var g: Array = GOZ[m][i]
			var f := func(p: Vector3) -> Vector3: return Vector3(p.x, w.height(p.x, p.z) + p.y, p.z)
			cam.look_at_from_position(f.call(g[0]), f.call(g[1]))
			await _al("%s/%s_goz%d.png" % [a[0], m, i])
		cam.free()
		w.free()
	quit()


func _al(p: String) -> void:
	for k in 14:
		await process_frame
	root.get_texture().get_image().save_png(p)
