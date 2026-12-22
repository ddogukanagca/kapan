extends Node3D
## Seçim adası: haritanın üstünde yüzen küçük ada. Karakter çantaları burada durur.
## Aynı tohum aynı adayı verir.

const A := preload("res://scripts/assets.gd")
const Db := preload("res://scripts/db.gd")
const MB := preload("res://scripts/mesh_builder.gd")

const S := 60                    # yarı ızgara (metre)
const N := S * 2 + 1

var H := PackedFloat32Array()
var bag_spots: Array[Vector3] = []
var _taken: Array = []
var _core := 8.0                 # çantaların toplandığı orta alanın yarıçapı


func build(seed_: int, count: int) -> void:
	position = Vector3(0, Db.ISLE_Y, 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_ + 4242
	var noise := FastNoiseLite.new()
	noise.seed = (seed_ + 77) & 0x7fffffff
	noise.frequency = 0.035
	H.resize(N * N)
	for j in N:
		for i in N:
			var x := i - S
			var z := j - S
			var r := Vector2(x, z).length()
			H[j * N + i] = noise.get_noise_2d(x, z) * 4.5 * smoothstep(Db.ISLE_R, Db.ISLE_R * 0.7, r) - smoothstep(Db.ISLE_R - 3.0, Db.ISLE_R, r) * 0.8
	_core = 2.1 * sqrt(float(count)) + 1.0
	_ground()
	_props(rng)
	# çantalar adanın tam ortasında toplanır, aralarında birer kişilik boşluk kalır
	for k in count:
		var best := Vector2.ZERO
		var bd := -INF
		for t in 60:
			var p := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * _core
			var d := 99.0
			for b in bag_spots:
				d = minf(d, Vector2(b.x, b.z).distance_to(p))
			if d > bd:
				bd = d
				best = p
		bag_spots.append(Vector3(best.x, Db.ISLE_Y + h(best.x, best.y), best.y))
		_taken.append([best, 1.6])


func h(x: float, z: float) -> float:
	var fx := clampf(x + S, 0.0, N - 1.001)
	var fz := clampf(z + S, 0.0, N - 1.001)
	var i := int(fx)
	var j := int(fz)
	var id := j * N + i
	return lerpf(lerpf(H[id], H[id + 1], fx - i), lerpf(H[id + N], H[id + N + 1], fx - i), fz - j)


func _free(p: Vector2, r: float) -> bool:
	for t in _taken:
		if p.distance_to(t[0]) < r + t[1]:
			return false
	return true


func _ground() -> void:
	var V := PackedVector3Array()
	var NN := PackedVector3Array()
	var C := PackedColorArray()
	var I := PackedInt32Array()
	var rings := 24
	var seg := 72
	# üst yüz
	for q in rings + 1:
		var r := Db.ISLE_R * q / rings
		for s in seg:
			var a := TAU * s / seg
			var x := cos(a) * r
			var z := sin(a) * r
			V.append(Vector3(x, h(x, z), z))
			NN.append(Vector3(h(x - 1, z) - h(x + 1, z), 2.0, h(x, z - 1) - h(x, z + 1)).normalized())
			C.append(Color(0.9 if r < _core + 2.5 else 0.0, 0.0, 0.0))
	for q in rings:
		for s in seg:
			var a0 := q * seg + s
			var a1 := q * seg + (s + 1) % seg
			I.append_array([a0, a0 + seg, a1, a1, a0 + seg, a1 + seg])
	# alt kaya: aşağı doğru daralan basamaklar
	var base := V.size()
	var lay := [[1.0, 0.0], [0.97, -3.0], [0.8, -8.0], [0.62, -12.0], [0.4, -19.0], [0.2, -26.0], [0.02, -33.0]]
	for q in lay.size():
		for s in seg:
			var a := TAU * s / seg
			var wob := 1.0 + 0.08 * sin(a * 5.0 + q * 2.0) + 0.05 * sin(a * 11.0 + q)
			var r: float = Db.ISLE_R * lay[q][0] * (wob if q > 0 else 1.0)
			var x := cos(a) * r
			var z := sin(a) * r
			V.append(Vector3(x, h(x, z) if q == 0 else lay[q][1], z))
			NN.append(Vector3(cos(a), -0.35, sin(a)).normalized())
			C.append(Color(0, 1, 0))
	for q in lay.size() - 1:
		for s in seg:
			var a0 := base + q * seg + s
			var a1 := base + q * seg + (s + 1) % seg
			I.append_array([a0, a0 + seg, a1, a1, a0 + seg, a1 + seg])
	if DisplayServer.get_name() != "headless":
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = V
		a[Mesh.ARRAY_NORMAL] = NN
		a[Mesh.ARRAY_COLOR] = C
		a[Mesh.ARRAY_INDEX] = I
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var mi := MeshInstance3D.new()
		mi.mesh = am
		mi.material_override = A.mat("arazi")
		add_child(mi)
	# çarpışma: dairenin dışı boş, kenardan düşülür
	var map := H.duplicate()
	for j in N:
		for i in N:
			if Vector2(i - S, j - S).length() > Db.ISLE_R + 0.8:
				map[j * N + i] = NAN
	var hs := HeightMapShape3D.new()
	hs.map_width = N
	hs.map_depth = N
	hs.map_data = map
	var cs := CollisionShape3D.new()
	cs.shape = hs
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	sb.add_child(cs)
	add_child(sb)


func _solid(n: String, p: Vector2, yaw: float, size: Vector3, cy: float, r: float, s: float = 1.0) -> void:
	var y := h(p.x, p.y) - 0.1
	if DisplayServer.get_name() != "headless":
		var mi := A.inst(n, "agac" if n.begins_with("agac") or n.begins_with("cam") else "voksel")
		mi.position = Vector3(p.x, y, p.y)
		mi.rotation.y = yaw
		mi.scale = Vector3.ONE * s
		add_child(mi)
	var b := StaticBody3D.new()
	b.collision_layer = 12
	b.collision_mask = 0
	var bs := BoxShape3D.new()
	bs.size = size * s
	var cs := CollisionShape3D.new()
	cs.shape = bs
	b.add_child(cs)
	add_child(b)
	b.position = Vector3(p.x, y + cy * s, p.y)
	b.rotation.y = yaw
	_taken.append([p, r])


func _props(rng: RandomNumberGenerator) -> void:
	# ortada taş çember
	var mb := MB.new()
	for i in 7:
		var a := TAU * i / 7.0
		var p := Vector2.from_angle(a) * (_core + 5.0)
		var hh: float = [2.6, 1.0, 3.2, 1.4, 2.2, 0.8, 1.8][i]
		var t := Transform3D(Basis(Vector3.UP, -a), Vector3(p.x, h(p.x, p.y), p.y))
		mb.box(t, Vector3(0, hh * 0.5 - 0.2, 0), Vector3(0.9, hh + 0.4, 1.3), "tas", Color("e8dcc4"))
		var b := StaticBody3D.new()
		b.collision_layer = 12
		b.collision_mask = 0
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.9, hh + 0.4, 1.3)
		var cs := CollisionShape3D.new()
		cs.shape = bs
		b.add_child(cs)
		b.transform = Transform3D(t.basis, t * Vector3(0, hh * 0.5 - 0.2, 0))
		add_child(b)
		_taken.append([p, 1.2])
	add_child(mb.build())
	for i in 30:
		var p := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * (Db.ISLE_R - 3.0)
		if p.length() < _core + 6.0 or not _free(p, 2.6):
			continue
		var yaw := rng.randf() * TAU
		match i % 5:
			0, 1:
				_solid("agac%d" % (rng.randi() % 3), p, yaw, Vector3(0.55, 4, 0.55), 2.0, 1.0)
			2:
				_solid("kaya1", p, yaw, Vector3(2.6, 2.1, 2.6), 0.9, 2.0)
			3:
				_solid("cam%d" % (rng.randi() % 2), p, yaw, Vector3(0.5, 4, 0.5), 2.0, 1.0)
			4:
				_solid("kutuk", p, yaw, Vector3(3.4, 0.82, 0.8), 0.42, 1.8)
