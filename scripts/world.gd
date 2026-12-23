extends Node3D
## Haritayı tohumdan (seed) üretir. Aynı tohum her bilgisayarda aynı haritayı verir,
## bu yüzden ağ üzerinden yalnızca tohum gönderilir.

const A := preload("res://scripts/assets.gd")
const MB := preload("res://scripts/mesh_builder.gd")

const HALF := 192
const N := HALF * 2 + 1
const L_TERRAIN := 1
const L_PROP := 4
const L_MERMI := 8       # mermi, nişan ve görüş bunu görür: görünen modelin kendisi
## Kutusu görüntüsünden taşan eşyalar: gövde sade şekle, mermi modele çarpar.
const HASSAS := ["cit", "masa", "yatak", "kaya0", "kaya1", "kaya2"]
static var _sekil := {}
const T := 0.24          # duvar kalınlığı
const WALL_H := 3.0

var H := PackedFloat32Array()
var W := PackedByteArray()        # nokta başına iki bayt: yol, kum
var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
var houses: Array = []
var villages: Array[Vector2] = []
var bag_spots: Array[Vector3] = []      # açıkta
var house_spots: Array[Vector3] = []    # evlerin içinde
var lakes: Array = []             # [merkez, yarıçap]
var fog_c := Vector2.ZERO         # sisli bataklık
var fog_r := 25.0
var plaza := Vector2.ZERO         # yıkık meydan: her haritada başka yerde
var water_y := 3.0
var arazi_yakin := 105.0         # bundan uzakta arazi kaba modelle çizilir
var limit := 152.0                # oyuncu bundan öteye geçemez
var merdiven: Array = []          # tırmanma merdivenleri: {p: dip, n: dışa yön, ust: tepenin y'si, yar: yarım genişlik}
var profile := false
var solids: Array = []            # [Transform3D, boyut]: botların yol ağı için
var _taken := {}                  # 8 metrelik kareler -> [x, z, yarıçap] listesi
var _mm := {}                     # model -> Array[Transform3D]
var plaza_y := 11.0
var sun: DirectionalLight3D
var env: Environment

## Olağan sis; bataklığa girince player_ctl koyulaştırır.
const FOG_COL := Color("c3d2dc")
const FOG_D := 0.0015
const HOUSE_TINTS := ["f7efe0", "e9b98a", "b9cfc4", "e6d08a", "c9d6e6", "e2a08c"]
## Çarpışma kutuları: [boyut, merkez yüksekliği]
const COL := {
	sandik = [Vector3(1.12, 1.1, 1.12), 0.55], varil = [Vector3(0.7, 1.0, 0.7), 0.5], saman = [Vector3(1.5, 1.45, 1.4), 0.73],
	kumtorba = [Vector3(2.35, 0.9, 0.5), 0.45], kutuk = [Vector3(3.4, 0.82, 0.8), 0.42], masa = [Vector3(1.5, 0.82, 0.85), 0.41],
	raf = [Vector3(1.2, 1.9, 0.4), 0.95], yatak = [Vector3(1.0, 0.6, 2.0), 0.3], cit = [Vector3(2.0, 1.1, 0.12), 0.55],
	kaya0 = [Vector3(1.5, 1.35, 1.5), 0.55], kaya1 = [Vector3(2.6, 2.1, 2.6), 0.9], kaya2 = [Vector3(3.5, 3.0, 3.6), 1.3],
}


## bildir verilirse adımlar karelere bölünür ve ilerleme 0..1 olarak bildirilir.
func build(seed_: int, bildir: Callable = Callable()) -> void:
	rng.seed = seed_
	noise.seed = seed_ & 0x7fffffff
	noise.frequency = 0.013
	noise.fractal_octaves = 3
	var steps := [_layout, _heights, _environment, _terrain, _houses, _center, _village_props, _covers, _trees, _flush_mm, _water]
	for i in steps.size():
		var f: Callable = steps[i]
		if bildir.is_valid():
			bildir.call(float(i) / steps.size())
			await get_tree().process_frame
		var t := Time.get_ticks_usec()
		f.call()
		if profile:
			print("  ", f.get_method(), " ", (Time.get_ticks_usec() - t) / 1000, " ms")
	if DisplayServer.get_name() != "headless":
		_mist()
		var g := preload("res://scripts/grass.gd").new()
		g.world = self
		add_child(g)


func _houses() -> void:
	for h in houses:
		_house(h)


# ---------------------------------------------------------------- yerleşim ---

func _layout() -> void:
	# her önemli yer, öncekilerden en uzak olan rastgele noktaya konur; ortada yığılma olmaz
	var used: Array = []
	var far := func(tries: int, r0: float, r1: float, clear: float) -> Vector2:
		var best := Vector2.ZERO
		var bd := -INF
		for i in tries:
			var q := Vector2.from_angle(rng.randf() * TAU) * lerpf(r0, r1, sqrt(rng.randf()))
			var d := INF
			for u in used:
				d = minf(d, q.distance_to(u[0]) - u[1])
			if d > bd:
				bd = d
				best = q
		used.append([best.round(), clear])
		return best.round()
	for i in 6:
		villages.append(far.call(24, 24.0, 116.0, 18.0))
	plaza = far.call(30, 14.0, 98.0, 18.0)
	for i in 2:
		var r := rng.randf_range(12.0, 18.0)
		lakes.append([far.call(40, 24.0, 114.0, r), r])
	fog_c = far.call(50, 34.0, 106.0, fog_r)
	for vi in villages.size():
		var spots := [Vector2(-11, -10), Vector2(11, -10), Vector2(-11, 10), Vector2(11, 10)]
		var n := 4 if vi % 3 != 1 else 3
		for k in n:
			var pos: Vector2 = villages[vi] + spots[k] + Vector2(rng.randi_range(-1, 1), rng.randi_range(-1, 1))
			var kind: String = ["ev", "teras", "kulube", "konak", "ahir", "yikik", "teras"][(k * 2 + vi) % 7]
			# kapı köy meydanına baksın
			var rot := (0 if spots[k].y < 0 else 2)
			if rng.randf() < 0.4:
				rot = 1 if spots[k].x < 0 else 3
			houses.append({kind = kind, pos = pos, rot = rot, tint = Color(HOUSE_TINTS[rng.randi() % HOUSE_TINTS.size()])})
	# köylerin arasındaki yalnız kulübeler
	for i in 7:
		houses.append({kind = ["kulube", "teras", "kulube", "yikik", "konak"][i % 5], pos = far.call(18, 20.0, 124.0, 8.0), rot = rng.randi() % 4, tint = Color("d8c49c")})
	for h in houses:
		var s: Vector2 = {kulube = Vector2(6, 6), ev = Vector2(10, 7), teras = Vector2(9, 8), konak = Vector2(9, 8), ahir = Vector2(12, 8), yikik = Vector2(8, 7)}[h.kind]
		h.w = s.x
		h.d = s.y
		h.half = (Vector2(s.y, s.x) if h.rot % 2 == 1 else s) * 0.5


func _raw(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	# geniş tepeler + küçük dalgalar
	var b := noise.get_noise_2d(x * 0.62, z * 0.62)
	var h := 7.0 + b * 17.0 + maxf(b, 0.0) * 9.0 + noise.get_noise_2d(x * 2.6 + 500.0, z * 2.6) * 2.0
	h = maxf(h, water_y + 0.7)
	var p := Vector2(x, z)
	# yüksek meydan
	h = lerpf(plaza_y, h, smoothstep(19.0, 38.0, p.distance_to(plaza)))
	# bataklık: alçak ve düz
	h = lerpf(water_y + 0.5 + noise.get_noise_2d(x * 5.0, z * 5.0) * 1.5, h, smoothstep(fog_r * 0.7, fog_r * 1.5, p.distance_to(fog_c)))
	for l in lakes:
		h = lerpf(1.6, h, smoothstep(l[1] * 0.45, l[1] * 1.6, p.distance_to(l[0])))
	# kenar dağları
	if r > 144.0:
		h += smoothstep(144.0, 176.0, r) * (26.0 + noise.get_noise_2d(x * 1.3 + 77.0, z * 1.3) * 18.0)
	return h


func lake_at(p: Vector2, k: float = 1.75) -> bool:
	for l in lakes:
		if p.distance_to(l[0]) < l[1] * k:
			return true
	return p.distance_to(fog_c) < fog_r


func in_fog(p: Vector3) -> bool:
	return p.y < 60.0 and Vector2(p.x, p.z).distance_to(fog_c) < fog_r


func _heights() -> void:
	var pn := noise.get_noise_2d(plaza.x * 0.62, plaza.y * 0.62)
	plaza_y = maxf(7.0 + pn * 17.0 + 3.0, 9.0)
	W.resize(N * N * 2)
	# 2 metrede bir hesapla, arasını motor doldursun: dört kat daha az iş
	var M := HALF + 1
	var c := PackedFloat32Array()
	c.resize(M * M)
	for j in M:
		for i in M:
			c[j * M + i] = _raw(i * 2 - HALF, j * 2 - HALF)
	H = _upscale(c, M)
	# köy zemini: tepeyi bozmadan yürünecek kadar düzelt
	for v in villages:
		var y := height(v.x, v.y)
		for z in range(int(v.y) - 40, int(v.y) + 41):
			for x in range(int(v.x) - 40, int(v.x) + 41):
				var k := (1.0 - smoothstep(16.0, 39.0, Vector2(x, z).distance_to(v))) * 0.82
				if k > 0.0 and absi(x) < HALF and absi(z) < HALF:
					var id := (z + HALF) * N + x + HALF
					H[id] = lerpf(H[id], maxf(y, water_y + 1.0), k)
	for h in houses:
		_flatten(h.pos, h.half + Vector2(1.5, 1.5), 10.0)
	# yollar
	var seg: Array = []
	for i in villages.size():
		var near: Array = range(villages.size()).filter(func(j): return j != i)
		near.sort_custom(func(a, b): return villages[a].distance_to(villages[i]) < villages[b].distance_to(villages[i]))
		seg.append([villages[i], villages[near[0]]])
		seg.append([villages[i], villages[near[1]]])
	var pv := villages.duplicate()
	pv.sort_custom(func(a, b): return a.distance_to(plaza) < b.distance_to(plaza))
	seg.append([plaza, pv[0]])
	seg.append([plaza, pv[1]])
	for s in seg:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var lo := a.min(b) - Vector2(8, 8)
		var hi := a.max(b) + Vector2(8, 8)
		for z in range(int(lo.y), int(hi.y) + 1):
			for x in range(int(lo.x), int(hi.x) + 1):
				var q := Vector2(x, z) + Vector2(noise.get_noise_2d(x * 2.0, z * 2.0), noise.get_noise_2d(z * 2.0 + 90.0, x * 2.0)) * 7.0
				var d := q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b))
				if d < 3.2:
					_road(x, z, 1.0 - smoothstep(1.0, 3.2, d))
	for v in villages:
		_paint(v, 11.0, 0.85)
	_paint(plaza, 17.0, 0.9)
	# göl kıyıları kum
	for l in lakes + [[fog_c, fog_r / 1.7]]:
		var r := ceili(l[1] * 1.7)
		for z in range(maxi(int(l[0].y) - r, -HALF), mini(int(l[0].y) + r, HALF) + 1):
			for x in range(maxi(int(l[0].x) - r, -HALF), mini(int(l[0].x) + r, HALF) + 1):
				var id := (z + HALF) * N + x + HALF
				if H[id] < water_y + 1.3 and lake_at(Vector2(x, z), 1.7):
					var k := 1.0 - smoothstep(water_y + 0.35, water_y + 1.3, H[id])
					W[id * 2 + 1] = int(k * 255.0)
					W[id * 2] = int(W[id * 2] * (1.0 - k))


## M x M kaba ızgarayı doğrusal olarak N x N'ye büyütür (kenar noktaları aynı kalır).
func _upscale(c: PackedFloat32Array, M: int) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	o.resize(N * N)
	for j in M:
		var a := j * M
		var q := j * 2 * N
		for i in M - 1:
			var h0 := c[a + i]
			o[q + i * 2] = h0
			o[q + i * 2 + 1] = (h0 + c[a + i + 1]) * 0.5
		o[q + N - 1] = c[a + M - 1]
	for j in M - 1:
		var q := (j * 2 + 1) * N
		for i in N:
			o[q + i] = (o[q + i - N] + o[q + i + N]) * 0.5
	return o


func _paint(c: Vector2, r: float, k: float) -> void:
	for z in range(int(c.y - r - 3), int(c.y + r + 3)):
		for x in range(int(c.x - r - 3), int(c.x + r + 3)):
			_road(x, z, (1.0 - smoothstep(r - 4.0, r + 2.0, Vector2(x, z).distance_to(c))) * k)


func _road(x: int, z: int, v: float) -> void:
	var id := ((z + HALF) * N + x + HALF) * 2
	W[id] = maxi(W[id], int(clampf(v, 0.0, 1.0) * 255.0))


func _flatten(c: Vector2, half: Vector2, m: float) -> void:
	var y := maxf(height(c.x, c.y), water_y + 1.2)
	for z in range(int(c.y - half.y - m), int(c.y + half.y + m) + 1):
		for x in range(int(c.x - half.x - m), int(c.x + half.x + m) + 1):
			var d := (Vector2(x, z) - c).abs() - half
			var k := 1.0 - smoothstep(0.0, m, d.max(Vector2.ZERO).length())
			var id := (z + HALF) * N + x + HALF
			H[id] = lerpf(H[id], y, k)


func height(x: float, z: float) -> float:
	var fx := clampf(x + HALF, 0.0, N - 1.001)
	var fz := clampf(z + HALF, 0.0, N - 1.001)
	var i := int(fx)
	var j := int(fz)
	var u := fx - i
	var v := fz - j
	var id := j * N + i
	return lerpf(lerpf(H[id], H[id + 1], u), lerpf(H[id + N], H[id + N + 1], u), v)


func slope(x: float, z: float) -> float:
	return Vector2(height(x + 1, z) - height(x - 1, z), height(x, z + 1) - height(x, z - 1)).length() * 0.5


# ------------------------------------------------------------------- arazi ---

func _terrain() -> void:
	if DisplayServer.get_name() != "headless":
		var m := A.mat("arazi_harita")
		var yt := ImageTexture.create_from_image(Image.create_from_data(N, N, false, Image.FORMAT_RF, H.to_byte_array()))
		m.set_shader_parameter("yukseklik", yt)
		A.mat("su").set_shader_parameter("yukseklik", yt)
		m.set_shader_parameter("zemin", ImageTexture.create_from_image(Image.create_from_data(N, N, false, Image.FORMAT_RG8, W)))
		var near := _grid(64, 1)
		var far := _grid(64, 4)
		for cj in range(0, N - 1, 64):
			for ci in range(0, N - 1, 64):
				if Vector2(ci + 32 - HALF, cj + 32 - HALF).length() > 226.0:
					continue
				for lod in 2:
					var mi := MeshInstance3D.new()
					mi.mesh = near if lod == 0 else far
					mi.position = Vector3(ci - HALF, 0, cj - HALF)
					mi.custom_aabb = AABB(Vector3(0, -4, 0), Vector3(64, 80, 64))
					mi.material_override = m
					if lod == 0:
						mi.visibility_range_end = arazi_yakin
					else:
						mi.visibility_range_begin = arazi_yakin
						mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					add_child(mi)
	var hs := HeightMapShape3D.new()
	hs.map_width = N
	hs.map_depth = N
	hs.map_data = H
	var cs := CollisionShape3D.new()
	cs.shape = hs
	var sb := StaticBody3D.new()
	sb.collision_layer = L_TERRAIN
	sb.collision_mask = 0
	sb.add_child(cs)
	add_child(sb)


## Düz ızgara; yüksekliği gölgelendirici verir. Kaba olanın kenarı aşağı uzar, arada delik görünmez.
func _grid(step: int, k: int) -> ArrayMesh:
	var V := PackedVector3Array()
	var I := PackedInt32Array()
	var n := step / k + 1
	for j in n:
		for i in n:
			V.append(Vector3(i * k, 0, j * k))
	for j in n - 1:
		for i in n - 1:
			var b := j * n + i
			I.append_array([b, b + 1, b + n, b + 1, b + n + 1, b + n])
	if k > 1:
		for side in 4:
			for q in n:
				var s: int = [q, (n - 1) * n + q, q * n, q * n + n - 1][side]
				V.append(V[s] - Vector3(0, 2.5, 0))
				if q > 0:
					var ps: int = [q - 1, (n - 1) * n + q - 1, (q - 1) * n, (q - 1) * n + n - 1][side]
					var e := V.size() - 1
					I.append_array([ps, s, e - 1, s, e, e - 1, s, ps, e - 1, e, s, e - 1])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = V
	a[Mesh.ARRAY_INDEX] = I
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return am


func _water() -> void:
	for l in lakes + [[fog_c, fog_r * 0.62]]:
		var m := CylinderMesh.new()
		m.top_radius = l[1] * 1.75
		m.bottom_radius = m.top_radius
		m.height = 0.02
		m.radial_segments = 40
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = A.mat("su")
		mi.position = Vector3(l[0].x, water_y, l[0].y)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


## Bataklığın üstünde sürüklenen sis kümeleri. İçine girince player_ctl görüşü ayrıca kısar.
func _mist() -> void:
	var q := QuadMesh.new()
	q.size = Vector2(17, 7)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = q
	mm.instance_count = 46
	var r2 := RandomNumberGenerator.new()
	r2.seed = 3
	for i in mm.instance_count:
		var p := Vector2.from_angle(r2.randf() * TAU) * sqrt(r2.randf()) * (fog_r - 3.0)
		var y := height(fog_c.x + p.x, fog_c.y + p.y)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(p.x, y + r2.randf_range(1.2, 5.5), p.y)))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.position = Vector3(fog_c.x, 0, fog_c.y)
	mi.material_override = A.mat("pus")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-50, -5, -50), Vector3(100, 40, 100))
	mi.add_to_group("detay")
	add_child(mi)


# ------------------------------------------------------------------- evler ---

func _shape(body: StaticBody3D, xf: Transform3D, size: Vector3) -> void:
	xf = _duz_eksen(xf)
	var b := BoxShape3D.new()
	b.size = size
	var c := CollisionShape3D.new()
	c.shape = b
	c.transform = xf
	body.add_child(c)
	solids.append([xf, size])


## Aynalı evde eksen ters döner; kutu simetrik olduğu için eksenini geri çevirmek aynı kutuyu verir.
func _duz_eksen(t: Transform3D) -> Transform3D:
	if t.basis.determinant() < 0.0:
		t.basis.x = -t.basis.x
	return t


func _body() -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = L_PROP | L_MERMI
	b.collision_mask = 0
	return b


## Bir evin duvar, döşeme ve kutularını toplar.
class House:
	var world: Node3D
	var mb: MB
	var body: StaticBody3D
	var xf: Transform3D
	var mat := "siva"
	var tint := Color.WHITE

	func bx(c: Vector3, s: Vector3, m: String, col: Color, solid: bool = true) -> void:
		mb.box(xf, c, s, m, col)
		if solid:
			world._shape(body, xf * Transform3D(Basis.IDENTITY, c), s)

	func seg(ax: bool, at: float, a: float, b: float, lo: float, hi: float) -> void:
		if b - a < 0.02 or hi - lo < 0.02:
			return
		var m := (a + b) * 0.5
		var y := (lo + hi) * 0.5
		if ax:
			bx(Vector3(m, y, at), Vector3(b - a, hi - lo, T), mat, tint)
		else:
			bx(Vector3(at, y, m), Vector3(T, hi - lo, b - a), mat, tint)

	func trim(ax: bool, at: float, m: float, y: float, len: float, hh: float, th: float) -> void:
		if ax:
			bx(Vector3(m, y, at), Vector3(len, hh, th), "tahta", Color("b98a5c"), false)
		else:
			bx(Vector3(at, y, m), Vector3(th, hh, len), "tahta", Color("b98a5c"), false)

	## op: boşluklar [orta, genişlik, alt, üst], soldan sağa sıralı
	func wall(ax: bool, at: float, len: float, y0: float, y1: float, op: Array = []) -> void:
		var cur := -len * 0.5
		for o in op:
			var a: float = o[0] - o[1] * 0.5
			var b: float = o[0] + o[1] * 0.5
			seg(ax, at, cur, a, y0, y1)
			seg(ax, at, a, b, y0, o[2])
			seg(ax, at, a, b, o[3], y1)
			cur = b
			var mid: float = (o[2] + o[3]) * 0.5
			var hh: float = o[3] - o[2] + 0.1
			trim(ax, at, a - 0.05, mid, 0.12, hh, T + 0.1)
			trim(ax, at, b + 0.05, mid, 0.12, hh, T + 0.1)
			if o[3] < y1:
				trim(ax, at, o[0], o[3] + 0.05, o[1] + 0.34, 0.14, T + 0.12)
			if o[2] > y0 + 0.2:
				trim(ax, at, o[0], o[2] - 0.04, o[1] + 0.34, 0.1, T + 0.24)
		seg(ax, at, cur, len * 0.5, y0, y1)


func _house(h: Dictionary) -> void:
	var y := height(h.pos.x, h.pos.y)
	var xf := Transform3D(Basis(Vector3.UP, h.rot * PI * 0.5), Vector3(h.pos.x, y + 0.04, h.pos.y))
	if h.get("ayna", false):
		xf.basis.x = -xf.basis.x
	h.xf = xf
	_take(h.pos.x, h.pos.y, maxf(h.w, h.d) * 0.5 + 1.6)
	var k := House.new()
	k.world = self
	k.mb = MB.new()
	k.body = _body()
	k.xf = xf
	k.mat = {kulube = "tahta", ev = "siva", teras = "siva", konak = "siva", ahir = "tahta", yikik = "tas"}[h.kind]
	k.tint = h.tint
	if h.kind == "kulube":
		k.tint = Color("f0dcb8") if h.tint.b > 0.7 else Color("d2b98f")
	elif h.kind == "ahir":
		k.tint = Color("d0705a")
	var w: float = h.w
	var d: float = h.d
	var wood := Color("d8bd94")
	k.bx(Vector3(0, -0.5, 0), Vector3(w + 0.3, 0.94, d + 0.3), "tas", Color("d8cdbb"))
	k.mb.box(xf, Vector3(0, -0.01, 0), Vector3(w - 0.1, 0.06, d - 0.1), "zemin")
	var zf := d * 0.5 - T * 0.5
	var xs := w * 0.5 - T * 0.5
	var di := d - T * 2.0
	var lo := 0.95
	var hi := 2.15
	match h.kind:
		"kulube":
			k.wall(true, zf, w, 0.0, WALL_H, [[0.0, 1.9, 0.0, 2.35]])
			k.wall(true, -zf, w, 0.0, WALL_H, [[0.0, 1.5, lo, hi]])
			k.wall(false, xs, di, 0.0, WALL_H, [[0.0, 1.5, lo, hi]])
			k.wall(false, -xs, di, 0.0, WALL_H)
			_gable(k, w, d, WALL_H, k.mat)
			_put_in(xf, "raf", Vector3(-w * 0.5 + 0.5, 0, -0.4), -PI * 0.5)
			_bag(xf, Vector3(1.4, 0, -1.4))
		"ev":
			k.wall(true, zf, w, 0.0, WALL_H, [[-1.5, 1.9, 0.0, 2.35], [2.6, 1.7, lo, hi]])
			k.wall(true, -zf, w, 0.0, WALL_H, [[-2.8, 1.5, lo, hi], [2.6, 1.9, 0.0, 2.35]])
			k.wall(false, xs, di, 0.0, WALL_H, [[0.0, 1.6, lo, hi]])
			k.wall(false, -xs, di, 0.0, WALL_H, [[0.0, 1.6, lo, hi]])
			k.wall(false, 0.7, di, 0.0, WALL_H, [[0.4, 2.0, 0.0, 2.35]])
			_gable(k, w, d, WALL_H, "tahta")
			_put_in(xf, "yatak", Vector3(4.2, 0, 2.1), PI)
			_put_in(xf, "masa", Vector3(-3.2, 0, -0.2), 0.0)
			_put_in(xf, "raf", Vector3(-0.6, 0, -d * 0.5 + 0.5), PI)
			_bag(xf, Vector3(3.2, 0, 0.0))
			_bag(xf, Vector3(-3.9, 0, 2.2))
		"ahir":
			k.wall(true, zf, w, 0.0, 3.6, [[-3.0, 1.5, lo, hi], [3.0, 1.5, lo, hi]])
			k.wall(true, -zf, w, 0.0, 3.6, [[-3.0, 1.5, lo, hi], [3.0, 1.9, 0.0, 2.35]])
			k.wall(false, xs, di, 0.0, 3.6, [[0.0, 2.9, 0.0, 2.8]])
			k.wall(false, -xs, di, 0.0, 3.6, [[0.0, 2.9, 0.0, 2.8]])
			_gable(k, w, d, 3.6, "tahta")
			_put_in(xf, "saman", Vector3(-3.6, 0, 2.6), 0.0)
			_put_in(xf, "saman", Vector3(-1.9, 0, 2.7), 0.3)
			_put_in(xf, "saman", Vector3(1.0, 0, -2.7), 0.1)
			_put_in(xf, "sandik", Vector3(4.6, 0, 2.9), 0.0)
			_bag(xf, Vector3(3.0, 0, 2.6))
			_bag(xf, Vector3(-4.2, 0, -2.6))
		"teras", "konak":
			var two: bool = h.kind == "konak"
			k.wall(true, zf, w, 0.0, WALL_H, [[-2.4, 1.7, lo, hi], [1.0, 1.9, 0.0, 2.35]])
			k.wall(true, -zf, w, 0.0, WALL_H)
			k.wall(false, xs, di, 0.0, WALL_H, [[0.8, 1.7, lo, hi]])
			k.wall(false, -xs, di, 0.0, WALL_H, [[1.2, 1.9, 0.0, 2.35]])
			# tavan döşemesi, arkada merdiven boşluğu
			var hz := -d * 0.5 + T + 1.45
			var x0 := -w * 0.5 + 1.5
			var x1 := x0 + 4.7
			var cy := WALL_H + 0.12
			k.bx(Vector3(0, cy, (hz + d * 0.5) * 0.5), Vector3(w, 0.24, d * 0.5 - hz), "tahta", wood)
			k.bx(Vector3((-w * 0.5 + x0) * 0.5, cy, (hz - d * 0.5) * 0.5), Vector3(x0 + w * 0.5, 0.24, hz + d * 0.5), "tahta", wood)
			k.bx(Vector3((x1 + w * 0.5) * 0.5, cy, (hz - d * 0.5) * 0.5), Vector3(w * 0.5 - x1, 0.24, hz + d * 0.5), "tahta", wood)
			var top := WALL_H + 0.24
			for i in 13:
				var sh := top * (i + 1) / 13.0
				k.mb.box(xf, Vector3(lerpf(x0, x1, (i + 0.5) / 13.0), sh - 0.14, hz - 0.72), Vector3((x1 - x0) / 13.0 + 0.03, 0.28, 1.36), "tahta", Color("e0c79c"))
			var ang := atan2(top, x1 - x0)
			var rb := Basis(Vector3.BACK, ang)
			var ln := Vector2(x1 - x0, top).length() + 0.3
			_shape(k.body, xf * Transform3D(rb, Vector3((x0 + x1) * 0.5, top * 0.5, hz - 0.72) - rb * Vector3(0.1, 0.06, 0)), Vector3(ln, 0.24, 1.36))
			# mazgallı korkuluk
			for s in [[true, zf, w], [true, -zf, w], [false, xs, di], [false, -xs, di]]:
				if two:
					# üst kat: her yönde pencere
					var lo2 := top + lo
					var hi2 := top + hi
					k.wall(s[0], s[1], s[2], top, top + 2.7, [[-2.2, 1.6, lo2, hi2], [2.2, 1.6, lo2, hi2]] if s[0] else [[0.0, 1.7, lo2, hi2]])
					continue
				k.wall(s[0], s[1], s[2], top, top + 0.95)
				var cnt := int(s[2] / 1.5)
				for i in cnt:
					if i % 2 == 0:
						var m: float = (i + 0.5) * s[2] / cnt - s[2] * 0.5
						k.seg(s[0], s[1], m - 0.42, m + 0.42, top + 0.95, top + 1.5)
			k.bx(Vector3((x0 + x1) * 0.5 - 0.3, top + 0.45, hz + 0.05), Vector3(x1 - x0 - 0.6, 0.9, 0.1), "tahta", Color("b98a5c"))
			_put_in(xf, "masa", Vector3(2.9, 0, 1.0), PI * 0.5)
			if two:
				_gable(k, w, d, top + 2.7, "tahta")
				_put_in(xf, "yatak", Vector3(3.6, top, 2.4), PI)
				_put_in(xf, "raf", Vector3(1.2, top, zf - 0.36), 0.0)
			else:
				_put_in(xf, "sandik", Vector3(2.8, top, 1.6), 0.2)
			_bag(xf, Vector3(-2.6, 0, 2.9))
			_bag(xf, Vector3(-2.4, top, 2.4))
		"yikik":
			k.wall(true, zf, w, 0.0, 1.5, [[0.5, 2.2, 0.0, 1.5]])
			k.wall(true, -zf, w, 0.0, 2.6, [[-1.5, 1.6, lo, 2.1]])
			k.wall(false, xs, di, 0.0, 1.1)
			k.wall(false, -xs, di, 0.0, 2.6, [[0.6, 2.0, 0.0, 2.2]])
			for i in 9:
				var c := Vector3(rng.randf_range(-w, w) * 0.42, 0.1, rng.randf_range(-d, d) * 0.42)
				k.mb.box(xf * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), c), Vector3.ZERO, Vector3(rng.randf_range(0.3, 0.7), 0.2, 0.35), "tas", k.tint)
			_put_in(xf, "varil", Vector3(-2.6, 0, -2.2), 0.0)
			_bag(xf, Vector3(1.6, 0, -1.8))
	if h.kind in ["ev", "teras", "konak"]:
		for sx in [-1, 1]:
			for sz in [-1, 1]:
				k.mb.box(xf, Vector3(sx * (w * 0.5 - 0.06), WALL_H * 0.5, sz * (d * 0.5 - 0.06)), Vector3(0.36, WALL_H, 0.36), "tahta", Color("a87a50"))
	add_child(k.mb.build())
	add_child(k.body)


func _gable(k: House, w: float, d: float, y: float, gm: String) -> void:
	var xf := k.xf
	var rise := d * 0.5 * 0.68
	var ang := atan2(rise, d * 0.5)
	var ln := (d * 0.5 + 0.55) / cos(ang)
	for sg in [-1.0, 1.0]:
		var b := Basis(Vector3.RIGHT, ang * sg)
		var c: Vector3 = Vector3(0, y + rise + 0.08, 0) + b * Vector3(0, 0.0, ln * 0.5 * sg)
		var t := xf * Transform3D(b, c)
		k.mb.box(t, Vector3.ZERO, Vector3(w + 1.0, 0.18, ln), "kiremit")
		k.mb.box(t, Vector3(0, -0.12, 0), Vector3(w + 0.8, 0.08, ln - 0.1), "tahta", Color("b98a5c"))
		_shape(k.body, t, Vector3(w + 1.0, 0.22, ln))
	k.mb.box(xf, Vector3(0, y + rise + 0.2, 0), Vector3(w + 1.1, 0.2, 0.34), "kiremit", Color("d8a89c"))
	for sg in [-1.0, 1.0]:
		var x: float = sg * (w * 0.5)
		var pp := PackedVector3Array()
		for off in [0.0, -T]:
			var xx: float = x + off * sg
			var pts := PackedVector3Array([Vector3(xx, y, -d * 0.5), Vector3(xx, y, d * 0.5), Vector3(xx, y + rise, 0)])
			pp.append_array(pts)
			var nx: float = sg if off == 0.0 else -sg
			k.mb.poly(gm, k.tint, xf * pts, (xf.basis * Vector3(nx, 0, 0)).normalized(), PackedVector2Array([Vector2(-d * 0.5, -y), Vector2(d * 0.5, -y), Vector2(0, -y - rise)]))
		var cp := ConvexPolygonShape3D.new()
		cp.points = xf * pp
		var cs := CollisionShape3D.new()
		cs.shape = cp
		k.body.add_child(cs)


func _bag(xf: Transform3D, p: Vector3) -> void:
	house_spots.append(xf * p)


# ------------------------------------------------------------------- eşya ---

func _add_mm(n: String, t: Transform3D) -> void:
	if not _mm.has(n):
		_mm[n] = []
	_mm[n].append(t)


func _solid(n: String, t: Transform3D) -> void:
	t = _duz_eksen(t)
	_add_mm(n, t)
	var c: Array = COL[n]
	var body := _body()
	var kt := Transform3D(t.basis, t.origin + t.basis * Vector3(0, c[1], 0))
	if not n in HASSAS:
		_shape(body, kt, c[0])
		add_child(body)
		return
	body.collision_layer = L_PROP
	if n.begins_with("kaya"):
		solids.append([kt, c[0]])
		_ekle(body, t, _sekil_al(n, true))
	else:
		_shape(body, kt, c[0])
	add_child(body)
	var mb := _body()
	mb.collision_layer = L_MERMI
	_ekle(mb, t, _sekil_al(n, false))
	add_child(mb)


func _ekle(b: StaticBody3D, t: Transform3D, s: Shape3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = s
	b.transform = t
	b.add_child(cs)


## Modelden çıkarılan şekil bir kez kurulur, bütün eşleri paylaşır.
static func _sekil_al(n: String, govde: bool) -> Shape3D:
	var k := n + ("g" if govde else "m")
	if not _sekil.has(k):
		if govde:
			_sekil[k] = load("res://assets/models/%s_g.res" % n)     # build_assets.gd hazırlar
		else:
			var s: ConcavePolygonShape3D = A.mesh(n).create_trimesh_shape()
			s.backface_collision = true
			_sekil[k] = s
	return _sekil[k]


func _put_in(xf: Transform3D, n: String, p: Vector3, yaw: float) -> void:
	_solid(n, xf * Transform3D(Basis(Vector3.UP, yaw), p))


func _put(n: String, x: float, z: float, yaw: float, dy: float = -0.04, r: float = 1.2) -> void:
	_solid(n, Transform3D(Basis(Vector3.UP, yaw), Vector3(x, height(x, z) + dy, z)))
	_take(x, z, r)


func _take(x: float, z: float, r: float) -> void:
	for j in range(floori((z - r) / 8.0), floori((z + r) / 8.0) + 1):
		for i in range(floori((x - r) / 8.0), floori((x + r) / 8.0) + 1):
			var k := Vector2i(i, j)
			if not _taken.has(k):
				_taken[k] = []
			_taken[k].append(Vector3(x, r, z))


func free_at(x: float, z: float, r: float) -> bool:
	for j in range(floori((z - r) / 8.0), floori((z + r) / 8.0) + 1):
		for i in range(floori((x - r) / 8.0), floori((x + r) / 8.0) + 1):
			var l: Variant = _taken.get(Vector2i(i, j))
			if l == null:
				continue
			for t: Vector3 in l:
				var rr := t.y + r
				if (t.x - x) * (t.x - x) + (t.z - z) * (t.z - z) < rr * rr:
					return false
	return true


## Zemin türü: r yol, g kaya, b kum (0..1).
func _w(x: float, z: float) -> Color:
	var i := clampi(roundi(x), -HALF, HALF) + HALF
	var j := clampi(roundi(z), -HALF, HALF) + HALF
	var id := (j * N + i) * 2
	var g := maxf(smoothstep(0.62, 0.95, slope(x, z)), smoothstep(150.0, 164.0, Vector2(x, z).length()) * 0.9)
	return Color(W[id] / 255.0, g, W[id + 1] / 255.0)


func _center() -> void:
	var mb := MB.new()
	var body := _body()
	var y := height(plaza.x, plaza.y)
	var base := Transform3D(Basis.IDENTITY, Vector3(plaza.x, y, plaza.y))
	var stone := Color("e8dcc4")
	# dikilitaş
	for s in [[0.25, 3.0, 0.5], [0.65, 2.1, 0.5], [2.6, 1.0, 3.6], [4.55, 1.25, 0.35]]:
		mb.box(base, Vector3(0, s[0], 0), Vector3(s[1], s[2], s[1]), "tas", stone)
		_shape(body, base * Transform3D(Basis.IDENTITY, Vector3(0, s[0], 0)), Vector3(s[1], s[2], s[1]))
	mb.box(base * Transform3D(Basis.from_euler(Vector3(0.6, 0.78, 0.6)), Vector3(0, 5.4, 0)), Vector3.ZERO, Vector3(0.8, 0.8, 0.8), "siva", Color("ffc04a"))
	# yıkık halka duvar
	for i in 10:
		if i % 5 == 4:
			continue
		var a := TAU * i / 10.0
		var hh: float = [1.1, 2.4, 1.1, 1.7][i % 4]
		var p := Vector3(cos(a) * 13.0, 0, sin(a) * 13.0)
		p.y = height(plaza.x + p.x, plaza.y + p.z) - y
		var t := base * Transform3D(Basis(Vector3.UP, -a + PI * 0.5), p)
		for q in [[Vector3(0, hh * 0.5 - 0.2, 0), Vector3(4.2, hh + 0.4, 0.5)], [Vector3(1.8, hh * 0.5 + 0.1, 0), Vector3(0.75, hh + 1.0, 0.75)]]:
			mb.box(t, q[0], q[1], "tas", stone)
			_shape(body, t * Transform3D(Basis.IDENTITY, q[0]), q[1])
		_take(plaza.x + p.x, plaza.y + p.z, 2.4)
	_take(plaza.x, plaza.y, 3.0)
	for i in 2:
		var gp := plaza + Vector2.from_angle(i * 2.4 + 0.6) * 6.0
		bag_spots.append(Vector3(gp.x, height(gp.x, gp.y), gp.y))
		_take(gp.x, gp.y, 1.2)
	for i in 6:
		var a := TAU * (i + 0.2) / 6.0
		_put(["sandik", "kumtorba", "varil"][i % 3], plaza.x + cos(a) * 9.3, plaza.y + sin(a) * 9.3, -a + PI * 0.5, -0.04, 1.4)
	add_child(mb.build())
	add_child(body)


func _village_props() -> void:
	for vi in villages.size():
		var v := villages[vi]
		var placed := 0
		for tr in 60:
			if placed >= 13:
				break
			var a := rng.randf() * TAU
			var r := rng.randf_range(3.0, 24.0)
			var x := v.x + cos(a) * r
			var z := v.y + sin(a) * r
			var n: String = ["sandik", "varil", "kumtorba", "saman", "cit", "sandik"][rng.randi() % 6]
			if not free_at(x, z, 1.5) or slope(x, z) > 0.45:
				continue
			_put(n, x, z, snappedf(rng.randf() * TAU, PI / 8.0))
			if n == "sandik" and rng.randf() < 0.5:
				_solid("sandik", Transform3D(Basis(Vector3.UP, rng.randf()), Vector3(x, height(x, z) + 1.06, z)))
			placed += 1
		for k in 2:
			for tr in 20:
				var a := rng.randf() * TAU
				var x := v.x + cos(a) * rng.randf_range(2.0, 16.0)
				var z := v.y + sin(a) * rng.randf_range(2.0, 16.0)
				if free_at(x, z, 1.0):
					bag_spots.append(Vector3(x, height(x, z), z))
					_take(x, z, 1.0)
					break


func _covers() -> void:
	var n := 0
	for tr in 2600:
		if n >= 235:
			break
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 142.0
		var x := cos(a) * r
		var z := sin(a) * r
		if not free_at(x, z, 2.9) or slope(x, z) > 0.6 or height(x, z) < water_y - 0.4:
			continue
		n += 1
		var yaw := rng.randf() * TAU
		match rng.randi() % 10:
			9:
				# alçak yıkık duvar: iki parça, arası açık
				var dir := Vector2.from_angle(yaw)
				_put("cit", x, z, -yaw, -0.05, 1.3)
				_put("cit", x + dir.x * 2.1, z + dir.y * 2.1, -yaw, -0.05, 1.3)
				_put("kaya0", x - dir.x * 1.9, z - dir.y * 1.9, yaw, -0.15, 1.2)
			0, 1:
				_put("kaya2", x, z, yaw, -0.3, 2.4)
			2, 3:
				_put("kaya1", x, z, yaw, -0.2, 1.9)
			4:
				_put("kaya0", x, z, yaw, -0.1, 1.2)
				_put("kaya1", x + 2.2, z + 0.8, yaw + 1.0, -0.2, 1.8)
			5:
				_put("kutuk", x, z, yaw, -0.08, 2.0)
			6:
				_put("kumtorba", x, z, yaw)
				var o := Vector2(cos(-yaw), sin(-yaw)) * 1.7 + Vector2(-sin(-yaw), cos(-yaw)) * 0.9
				_put("kumtorba", x + o.x, z + o.y, yaw + 1.1)
			7:
				_put("saman", x, z, yaw)
				_put("saman", x + 1.7, z + 0.4, yaw + 0.5)
			8:
				_put("sandik", x, z, yaw)
				_put("varil", x + 1.2, z + 0.5, 0.0)
		if n % 5 == 0 and free_at(x + 2.6, z - 2.6, 0.8):
			bag_spots.append(Vector3(x + 2.6, height(x + 2.6, z - 2.6), z - 2.6))
			_take(x + 2.6, z - 2.6, 1.0)


func _trees() -> void:
	var n := 0
	for tr in 6000:
		if n >= 430:
			break
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 172.0
		var x := cos(a) * r
		var z := sin(a) * r
		var f := noise.get_noise_2d(x * 1.6 + 900.0, z * 1.6)
		if f < (-0.03 if r < 144.0 else -0.45) or _w(x, z).r > 0.25 or height(x, z) < water_y + 0.4:
			continue
		if not free_at(x, z, 1.7):
			continue
		n += 1
		_take(x, z, 0.7)
		var high := height(x, z) > 12.0 or r > 142.0 or Vector2(x, z).distance_to(fog_c) < fog_r * 1.4
		var m := ("cam%d" % (rng.randi() % 2)) if (high or rng.randf() < 0.25) else ("agac%d" % (rng.randi() % 3))
		var s := rng.randf_range(0.82, 1.25)
		var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, height(x, z) - 0.12, z))
		_add_mm(m, t)
		if r < 154.0:
			solids.append([Transform3D(Basis.IDENTITY, t.origin + Vector3(0, 2, 0)), Vector3(0.5 * s, 4, 0.5 * s)])
			var c := CylinderShape3D.new()
			c.radius = 0.3 * s
			c.height = 4.0
			var cs := CollisionShape3D.new()
			cs.shape = c
			var b := _body()
			b.position = t.origin + Vector3(0, 2, 0)
			b.add_child(cs)
			add_child(b)
	for i in 260:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 148.0
		var x := cos(a) * r
		var z := sin(a) * r
		if _w(x, z).r > 0.2 or height(x, z) < water_y + 0.3 or not free_at(x, z, 0.4):
			continue
		_add_mm("cali%d" % (rng.randi() % 2), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.15)), Vector3(x, height(x, z) - 0.1, z)))


## Yakındakiler MultiMesh ile, uzaktakiler (70 m ötesi) bölge başına tek birleşik modelle çizilir.
func _flush_mm() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cell := 40.0
	var uzak := {}                # bölge -> [[model, yer], ...]
	for n in _mm:
		var cells := {}
		for t in _mm[n]:
			var k := Vector2i(floori(t.origin.x / cell), floori(t.origin.z / cell))
			if not cells.has(k):
				cells[k] = []
			cells[k].append(t)
		var tree: bool = n.begins_with("agac") or n.begins_with("cam")
		var inner: bool = n in ["masa", "raf", "yatak"]
		var cut := [0.0, 40.0 if tree else 28.0, 70.0]
		var cm := A.mesh(n + "_c")
		for k in cells:
			var c := Vector3((k.x + 0.5) * cell, 8.0, (k.y + 0.5) * cell)
			if not inner and not n.begins_with("cali"):
				if not uzak.has(k):
					uzak[k] = []
				for t in cells[k]:
					uzak[k].append([cm, Transform3D(t.basis, t.origin - c)])
			for lod in 2:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = A.mesh(n + ["", "_u"][lod])
				mm.instance_count = cells[k].size()
				for i in cells[k].size():
					var t: Transform3D = cells[k][i]
					t.origin -= c
					mm.set_instance_transform(i, t)
				var mi := MultiMeshInstance3D.new()
				mi.multimesh = mm
				mi.position = c
				mi.material_override = A.mat("agac" if (tree or n.begins_with("cali")) else "voksel")
				mi.visibility_range_begin = cut[lod]
				mi.add_to_group("lod%d" % lod)
				if n.begins_with("cali"):
					mi.add_to_group("detay")
				mi.visibility_range_end = cut[lod + 1]
				if lod == 1 and not tree:
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mi)
	# bölgeler tek tek birleştirilir: hepsi birden açılınca bellek bir anlığına 160 MB sıçrıyordu
	for k in uzak:
		var st := SurfaceTool.new()
		for q in uzak[k]:
			st.append_from(q[0], 0, q[1])
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit(null, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		mi.position = Vector3((k.x + 0.5) * cell, 8.0, (k.y + 0.5) * cell)
		mi.material_override = A.mat("uzak")
		mi.visibility_range_begin = 70.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


# -------------------------------------------------------------------- ışık ---

func _environment() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-38), deg_to_rad(-52), 0)
	sun.light_color = Color("ffe3b8")
	sun.light_energy = 2.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 130.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 0.8
	add_child(sun)
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/gok.gdshader")
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.5
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# WebGL'de gökten gelen dolaylı ışık zayıf kalıyor
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color("c3d2e8")
		env.ambient_light_energy = 1.3
		sun.light_energy = 1.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.5
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.2
	env.fog_enabled = true
	env.fog_light_color = FOG_COL
	env.fog_density = FOG_D
	env.fog_sun_scatter = 0.12
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.35
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.03
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.06
	env.adjustment_contrast = 1.0
	env.adjustment_brightness = 1.04
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
