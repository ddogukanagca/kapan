extends SceneTree
## Sniper haritaları: görüntü ve ölçüm. --script res://tests/goster_awp.gd -- <klasör> <harita> [tek] [olc]
## olc: doğma yerleri birbirini görüyor mu, hangi nokta alanın ne kadarını görüyor, herkes tek için doğma önerisi.

const GOZ := {
	sandik = [Vector3(-40, 1.7, 6), Vector3(0, 1.2, 9)], kumtapinak = [Vector3(-34, 1.8, 7.8), Vector3(0, 0.5, 4)],
	karkale = [Vector3(-36, 1.9, -3), Vector3(0, 0.6, 2)], gar = [Vector3(-32, 2.0, 5), Vector3(0, 1.4, -6)],
	liman = [Vector3(-24, 3.6, 12), Vector3(4, 0.6, -2)],
	iskele = [Vector3(-21, 4.6, 17), Vector3(6, 1.0, -4)], teras = [Vector3(-19, 3.4, 2.6), Vector3(6, 1.2, -3)],
}


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var w: Node3D = load("res://scripts/world_awp.gd").new()
	w.harita = a[1]
	w.tek = a.has("tek")
	var ad: String = a[1] + ("_tek" if w.tek else "_takim")
	root.add_child(w)
	w.build(7)
	for i in 3:
		await physics_frame
	if a.has("olc"):
		_olc(w, ad)
	if DisplayServer.get_name() == "headless":
		quit()
		return
	var cam := Camera3D.new()
	cam.far = 700
	root.add_child(cam)
	cam.current = true
	var L: Vector2 = w.yer.alan
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = L.x * 1.16
	w.env.fog_enabled = false
	cam.position = Vector3(0, 200, 0)
	cam.rotation = Vector3(-PI * 0.5, 0, 0)
	await _al("%s/%s_plan.png" % [a[0], ad])
	w.env.fog_enabled = true
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 50
	var y0: float = w.height(30, 0)
	cam.look_at_from_position(Vector3(-L.x * 0.62, y0 + 40, L.y * 2.5), Vector3(-2, y0, 1))
	await _al("%s/%s_genel.png" % [a[0], ad])
	cam.fov = 70
	var g: Array = GOZ.get(a[1], [Vector3(-L.x + 6, 1.8, 3), Vector3(0, 1, 0)])
	var f := func(p: Vector3) -> Vector3: return Vector3(p.x, w.height(p.x, p.z) + p.y, p.z)
	cam.look_at_from_position(f.call(g[0]), f.call(g[0]) + Vector3(g[1].x - g[0].x, g[1].y - g[0].y, g[1].z - g[0].z))
	await _al("%s/%s_goz.png" % [a[0], ad])
	quit()


func _al(p: String) -> void:
	for k in 14:
		await process_frame
	root.get_texture().get_image().save_png(p)


func _olc(w: Node3D, ad: String) -> void:
	var sp: PhysicsDirectSpaceState3D = w.get_world_3d().direct_space_state
	var L: Vector2 = w.yer.alan
	var nav: Object = load("res://scripts/nav.gd").new()
	nav.build(w)
	var goz := func(p: Vector2) -> Vector3: return Vector3(p.x, w.height(p.x, p.y) + 1.5, p.y)
	var gorur := func(p: Vector2, q: Vector2) -> bool:
		return sp.intersect_ray(PhysicsRayQueryParameters3D.create(goz.call(p), goz.call(q), 9)).is_empty()
	var g := 0
	var yol := true
	for p in w.yer.dogma[0]:
		yol = yol and nav.reachable(Vector3(p.x, 0, p.y), 1.2)
		for q in w.yer.dogma[1]:
			if gorur.call(p, q):
				g += 1
	# ızgara: her noktanın gördüğü alan payı
	var l: Array[Vector2] = []
	for x in range(-int(L.x) + 2, int(L.x) - 1, 3):
		for z in range(-int(L.y) + 2, int(L.y) - 1, 3):
			if nav.reachable(Vector3(x, 0, z), 0.8):
				l.append(Vector2(x, z))
	var say: Array[int] = []
	say.resize(l.size())
	say.fill(0)
	var gr: Array = []
	for i in l.size():
		gr.append({})
	var uzun := 0.0
	for i in l.size():
		for j in range(i + 1, l.size()):
			if gorur.call(l[i], l[j]):
				say[i] += 1
				say[j] += 1
				gr[i][j] = true
				gr[j][i] = true
				uzun = maxf(uzun, l[i].distance_to(l[j]))
	var top := 0
	var en := 0
	for i in l.size():
		top += say[i]
		if say[i] > say[en]:
			en = i
	var tk := 0
	for p in w.yer.tekli:
		yol = yol and (not w.tek or nav.reachable(Vector3(p.x, 0, p.y), 1.2))
		for q in w.yer.tekli:
			if p != q and gorur.call(p, q):
				tk += 1
				print("   gören çift: ", p, " ", q)
	if w.tek:
		print("   herkes tek doğma yerleri arası görüş: ", tk)
	print("%s: nokta %d, yol %s, takım doğma yerleri arası görüş %d, ortalama görülen %.0f%%, en geniş gören nokta %.0f%% %s, en uzun atış %.0f m" % [ad, l.size(), yol, g, 100.0 * top / l.size() / l.size(), 100.0 * say[en] / l.size(), l[en], uzun])
	# 20 kişiye tamamlayan ek yerler: en az 6 m aralık, en az görüş
	var ek: Array = []
	var tum: Array = w.yer.tekli.duplicate()
	while tum.size() < 20:
		var eb := Vector2.ZERO
		var ev := INF
		for i in l.size():
			var v := say[i] / float(l.size())
			for p in tum:
				if l[i].distance_to(p) < 6.0:
					v += 100.0
				if gorur.call(p, l[i]):
					v += 2.0
			if v < ev:
				ev = v
				eb = l[i]
		tum.append(eb)
		ek.append([int(eb.x), int(eb.y), snappedf(ev, 0.1)])
	print("   ek doğma: ", ek)
	# birbirini görmeyen, dağınık doğma yerleri
	var iyi: Array = []
	for b in 60:
		var r := RandomNumberGenerator.new()
		r.seed = b
		var sira := range(l.size())
		for i in range(sira.size() - 1, 0, -1):
			var k := r.randi() % (i + 1)
			var t: int = sira[i]
			sira[i] = sira[k]
			sira[k] = t
		var sec: Array = []
		for i in sira:
			if say[i] > l.size() * 0.22:
				continue
			var ok := true
			for s in sec:
				if gr[i].has(s) or l[i].distance_to(l[s]) < 11.0:
					ok = false
					break
			if ok:
				sec.append(i)
		if sec.size() > iyi.size():
			iyi = sec
	print("   herkes tek doğma: %d yer %s" % [iyi.size(), iyi.map(func(i): return [int(l[i].x), int(l[i].y)])])
