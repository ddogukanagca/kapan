extends Node3D
## Çimeni yalnızca kameranın çevresinde üretir. Büyük haritada bellek ve açılış süresi kazandırır.

const A := preload("res://scripts/assets.gd")
const CELL := 14.0
## Çimenin rengi zeminden gelir (ana.gdshader); bunlar yalnız küçük sapmalardır, 0.5 değiştirmez.
const TONS := [Vector3(0.42, 0.46, 0.44), Vector3(0.48, 0.50, 0.46), Vector3(0.54, 0.53, 0.46), Vector3(0.66, 0.56, 0.42)]
const CICEK := ["fff6e4", "ffd84a", "f08aa8", "9aa6f0"]

var world: Node3D
var _cells := {}                 # Vector2i -> MultiMeshInstance3D (ot çıkmayan yerde null)
var _yer := Vector2i(9999, 0)    # kameranın bulunduğu parça
var _tamam := false              # çevredeki bütün parçalar hazır
var _mesh: ArrayMesh
var _radius := 48.0
var _count := 340


func _ready() -> void:
	add_to_group("cimen")
	var V := PackedVector3Array()
	var NN := PackedVector3Array()
	for i in 5:
		var a := TAU * i / 5.0 + i * 0.7
		var o := Vector3(cos(a * 2.3) * 0.13, 0, sin(a * 1.7) * 0.13)
		var s := Vector3(cos(a), 0, sin(a)) * 0.028
		var hh := 0.24 + (i % 3) * 0.07
		var l := Vector3(cos(a + 1.0), 0, sin(a + 1.0)) * 0.07 + Vector3(0, hh, 0)
		# uca doğru incelir
		var u := s * 0.45
		V.append_array([o - s, o + s, o + u + l, o - s, o + u + l, o - u + l])
		V.append_array([o - s, o + u + l, o + s, o - s, o - u + l, o + u + l])
		for q in 12:
			NN.append(Vector3.UP)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V
	arr[Mesh.ARRAY_NORMAL] = NN
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


func set_quality(k: int) -> void:
	visible = k > 0
	_radius = [0.0, 40.0, 60.0][k]
	_count = [0, 300, 460][k]
	A.mat("cim").set_shader_parameter("cim_uzak", maxf(_radius, 1.0))
	for c in _cells.values():
		if c:
			c.queue_free()
	_cells.clear()
	_tamam = false


func _process(_dt: float) -> void:
	if not visible or _radius <= 0.0:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.y > 90.0:
		return
	var p := cam.global_position
	var c0 := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if c0 != _yer:
		_yer = c0
		_tamam = false
	if _tamam:
		return
	var r := ceili(_radius / CELL)
	var best := Vector2i.ZERO
	var bd := INF
	for z in range(-r, r + 1):
		for x in range(-r, r + 1):
			var k := c0 + Vector2i(x, z)
			if _cells.has(k):
				continue
			var d := Vector2(x, z).length() * CELL
			if d < bd and d <= _radius:
				bd = d
				best = k
	# karede bir parça: takılma yapmaz
	if bd < INF:
		_make(best)
	for k in _cells.keys():
		if Vector2(k - c0).length() * CELL > _radius + CELL * 1.6:
			if _cells[k]:
				_cells[k].queue_free()
			_cells.erase(k)
			return
	_tamam = bd == INF


func _make(k: Vector2i) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(k)
	var c := Vector3((k.x + 0.5) * CELL, 0, (k.y + 0.5) * CELL)
	var near: Array = world.houses.filter(func(h): return h.pos.distance_to(Vector2(c.x, c.z)) < 20.0)
	var ts: Array[Transform3D] = []
	if Vector2(c.x, c.z).length() < 154.0:
		for i in _count:
			var x := c.x + rng.randf_range(-0.5, 0.5) * CELL
			var z := c.z + rng.randf_range(-0.5, 0.5) * CELL
			var w: Color = world._w(x, z)
			if w.r > 0.3 or w.g > 0.4 or w.b > 0.2:
				continue
			var inside := false
			for h in near:
				var d: Vector2 = (Vector2(x, z) - h.pos).abs()
				if d.x < h.half.x + 0.4 and d.y < h.half.y + 0.4:
					inside = true
					break
			if not inside:
				ts.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.5)), Vector3(x, world.height(x, z) - 0.02, z) - c))
	if ts.is_empty():
		_cells[k] = null
		return
	var mi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _mesh
	mm.instance_count = ts.size()
	for i in ts.size():
		mm.set_instance_transform(i, ts[i])
		# çiçekler öbek öbek çıkar
		var g := ts[i].origin + c
		if rng.randf() < 0.5 and world.noise.get_noise_2d(g.x * 5.0 + 300.0, g.z * 5.0) > 0.3:
			var f := Color(CICEK[posmod(int(world.noise.get_noise_2d(g.x * 2.0, g.z * 2.0 + 700.0) * 14.0), CICEK.size())])
			mm.set_instance_custom_data(i, Color(f.r, f.g, f.b, 1.0))
		else:
			var tn: Vector3 = TONS[rng.randi() % TONS.size()]
			mm.set_instance_custom_data(i, Color(tn.x, tn.y, tn.z, 0.0))
	mi.multimesh = mm
	mi.position = c
	mi.material_override = A.mat("cim")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_cells[k] = mi
