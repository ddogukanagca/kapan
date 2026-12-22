extends RefCounted
## Botların yol ağı: 1 metrelik ızgara. Fizik sorgusu yerine haritanın katı kutularından
## çizilir; tarayıcıda da hızlı kurulur.

const R := 142

var g := AStarGrid2D.new()
var world: Node3D
var open_cells := 0


func build(w: Node3D) -> void:
	world = w
	g.region = Rect2i(-R, -R, R * 2 + 1, R * 2 + 1)
	g.cell_size = Vector2.ONE
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.update()
	var n := R * 2 + 1
	var bad := PackedByteArray()
	bad.resize(n * n)
	var H: PackedFloat32Array = w.H
	var N: int = w.N
	var off: int = w.HALF - R
	for z in n:
		for x in n:
			var i := (z + off) * N + x + off
			var id := z * n + x
			var dx := x - R
			var dz := z - R
			if dx * dx + dz * dz > R * R or H[i] < w.water_y - 0.9:
				bad[id] = 1
				continue
			var s := Vector2(H[i + 1] - H[i - 1], H[i + N] - H[i - N]).length() * 0.5
			if s > 1.05:
				bad[id] = 1
			elif s > 0.6:
				g.set_point_weight_scale(Vector2i(dx, dz), 1.8)
	# katı kutular: gövde yüksekliğine giren her kutu 0,38 m şişirilip zemine basılır
	for so in w.solids:
		var t: Transform3D = so[0]
		var h: Vector3 = so[1] * 0.5
		var e := Vector3(
			absf(t.basis.x.x) * h.x + absf(t.basis.y.x) * h.y + absf(t.basis.z.x) * h.z,
			absf(t.basis.x.y) * h.x + absf(t.basis.y.y) * h.y + absf(t.basis.z.y) * h.z,
			absf(t.basis.x.z) * h.x + absf(t.basis.y.z) * h.y + absf(t.basis.z.z) * h.z)
		var c := t.origin
		var gy: float = w.height(c.x, c.z)
		if c.y - e.y > gy + 1.65 or c.y + e.y < gy + 0.42:
			continue
		var inv := t.affine_inverse()
		for z in range(floori(c.z - e.z - 0.4), ceili(c.z + e.z + 0.4) + 1):
			for x in range(floori(c.x - e.x - 0.4), ceili(c.x + e.x + 0.4) + 1):
				if absi(x) > R or absi(z) > R:
					continue
				var l := (inv * Vector3(x, c.y, z)).abs() - h
				if Vector2(maxf(l.x, 0.0), maxf(l.z, 0.0)).length() < 0.38:
					bad[(z + R) * n + x + R] = 1
	# ana bölgeye bağlı olmayan cepleri kapat; ulaşılmaz hedef bütün haritayı arattırmasın
	var st := PackedInt32Array()
	var seen := PackedByteArray()
	seen.resize(n * n)
	var start := _near_open(bad, n, w.villages[0])
	st.append(start)
	seen[start] = 1
	while not st.is_empty():
		var p := st[st.size() - 1]
		st.resize(st.size() - 1)
		open_cells += 1
		for d in [1, -1, n, -n]:
			var q: int = p + d
			if q >= 0 and q < n * n and seen[q] == 0 and bad[q] == 0:
				seen[q] = 1
				st.append(q)
	for i in n * n:
		if seen[i] == 0:
			g.set_point_solid(Vector2i(i % n - R, i / n - R))


func _near_open(bad: PackedByteArray, n: int, p: Vector2) -> int:
	for r in 20:
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var i := (int(p.y) + R + dz) * n + int(p.x) + R + dx
				if i >= 0 and i < n * n and bad[i] == 0:
					return i
	return 0


func nearest(p: Vector2, en: int = 13) -> Vector2i:
	var c := Vector2i(clampi(roundi(p.x), -R, R), clampi(roundi(p.y), -R, R))
	if not g.is_point_solid(c):
		return c
	for r in range(1, en + 1):
		var best := Vector2i(9999, 0)
		var bd := INF
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var n := c + Vector2i(dx, dz)
				if g.is_in_boundsv(n) and not g.is_point_solid(n):
					var d := Vector2(n).distance_squared_to(p)
					if d < bd:
						bd = d
						best = n
		if bd < INF:
			return best
	return Vector2i.ZERO


func path(a: Vector3, b: Vector3) -> PackedVector2Array:
	# uzun yollar parça parça aranır: tarayıcıda karede tek arama kısa kalır
	var d := Vector2(b.x - a.x, b.z - a.z)
	if d.length() > 70.0:
		d = d.normalized() * 70.0
	return g.get_point_path(nearest(Vector2(a.x, a.z)), nearest(Vector2(a.x, a.z) + d), true)


func reachable(p: Vector3, r: float) -> bool:
	# r'den uzaktaki halkalar sonucu değiştirmez, aranmaz
	var q := nearest(Vector2(p.x, p.z), ceili(r) + 1)
	return not g.is_point_solid(q) and Vector2(q).distance_to(Vector2(p.x, p.z)) < r
