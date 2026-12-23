extends SceneTree
## Oyundaki bütün model, doku ve sesleri koddan üretir.
## Çalıştırma: Godot --headless --path kapan --script res://tools/build_assets.gd
## Yön: modeller -Z'ye bakar. Birim metre.

const OUT := "res://assets/"
const EL := 0
const BOX := 1
const CYL := 2
const CONE := 3

var _only := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.substr(7)
	var t := Time.get_ticks_msec()
	if _want("char"):
		_characters()
	if _want("gun"):
		_guns()
	if _want("icon"):
		_ability_icons()
	if _want("prop"):
		_props()
	if _want("cit"):
		_cit()
	if _want("prop") or _want("govde"):
		# kayaların gövde şekli: oyunda hesaplamak yavaş tarayıcıda saniyeler alıyor
		for k in 3:
			var m: ArrayMesh = ResourceLoader.load("res://assets/models/kaya%d_u.res" % k, "", ResourceLoader.CACHE_MODE_IGNORE)
			ResourceSaver.save(m.create_convex_shape(true, true), "res://assets/models/kaya%d_g.res" % k, ResourceSaver.FLAG_COMPRESS)
	if _want("tex"):
		_textures()
	if _want("snd"):
		_sounds()
	if _only == "sik":
		_sik_hepsi()
	print("Varliklar hazir: ", Time.get_ticks_msec() - t, " ms")
	quit()


func _want(k: String) -> bool:
	return _only == "" or _only == k


# ------------------------------------------------------------------ voksel ---

func p(t: int, c: Vector3, s: Vector3, col: String, o: Dictionary = {}) -> Dictionary:
	var d := {t = t, c = c, s = s, col = Color(col), r = 0.0}
	d.merge(o, true)
	return d


func mir(d: Dictionary) -> Array:
	var m: Dictionary = d.duplicate()
	m.c = Vector3(-d.c.x, d.c.y, d.c.z)
	if d.has("rot"):
		m.rot = Vector3(d.rot.x, -d.rot.y, -d.rot.z)
	return [d, m]


func mir_y(d: Dictionary) -> Array:
	var m: Dictionary = d.duplicate()
	m.c = Vector3(d.c.x, -d.c.y, d.c.z)
	if d.has("rot"):
		m.rot = Vector3(-d.rot.x, d.rot.y, -d.rot.z)
	return [d, m]


func _h(x: int, y: int, z: int, s: int = 0) -> float:
	var n := (x * 73856093) ^ (y * 19349663) ^ (z * 83492791) ^ (s * 2654435761)
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0xffff) / 65535.0


func _inside(d: Dictionary, q: Vector3) -> float:
	# içeride ise 0..1 (1 = yüzeye yakın), dışarıda ise 2
	match int(d.t):
		EL:
			var k := (q / d.s) as Vector3
			var l := k.length_squared()
			return l if l <= 1.0 else 2.0
		BOX:
			var r: float = d.r
			var a: Vector3 = q.abs() - ((d.s as Vector3) - Vector3(r, r, r))
			if r <= 0.0:
				return 0.5 if a.x <= 0.0 and a.y <= 0.0 and a.z <= 0.0 else 2.0
			return 0.5 if a.max(Vector3.ZERO).length() <= r else 2.0
		CYL:
			if absf(q.y) > d.s.y:
				return 2.0
			var l2: float = (q.x / d.s.x) ** 2 + (q.z / d.s.z) ** 2
			return l2 if l2 <= 1.0 else 2.0
		CONE:
			var t: float = (q.y + d.s.y) / (2.0 * d.s.y)
			if t < 0.0 or t > 1.0:
				return 2.0
			var f: float = maxf(1.0 - t, 0.02)
			var l3: float = (q.x / (d.s.x * f)) ** 2 + (q.z / (d.s.z * f)) ** 2
			return l3 if l3 <= 1.0 else 2.0
	return 2.0


## prims sırayla işlenir, sonra gelen öncekinin üstüne yazar.
func vox(prims: Array, v: float, o: Dictionary = {}) -> ArrayMesh:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for d in prims:
		var ext: Vector3 = d.s
		if d.has("rot"):
			ext = Vector3.ONE * (d.s as Vector3).length()
		lo = lo.min(d.c - ext)
		hi = hi.max(d.c + ext)
	var i0 := Vector3i((lo / v).floor()) - Vector3i(3, 3, 3)
	var i1 := Vector3i((hi / v).ceil()) + Vector3i(3, 3, 3)
	var n := i1 - i0
	var sy := n.x
	var sz := n.x * n.y
	var g := PackedInt32Array()
	g.resize(n.x * n.y * n.z)
	var jit: float = o.get("jit", 0.05)
	for d in prims:
		var ext: Vector3 = d.s
		var inv := Basis.IDENTITY
		var has_rot: bool = d.has("rot")
		if has_rot:
			ext = Vector3.ONE * (d.s as Vector3).length()
			inv = Basis.from_euler(d.rot * PI / 180.0).inverse()
		var a := Vector3i(((d.c - ext) / v).floor()) - i0
		var b := Vector3i(((d.c + ext) / v).ceil()) - i0
		var cut: bool = d.get("cut", false)
		var pal: Array = d.get("pal", [])
		var rag: float = d.get("rag", 0.0)
		var pat: String = d.get("pat", "")
		var over: bool = d.get("over", false)     # yalnızca dolu voksel boyanır
		for z in range(a.z, b.z + 1):
			for y in range(a.y, b.y + 1):
				for x in range(a.x, b.x + 1):
					var w: Vector3 = (Vector3(x + i0.x, y + i0.y, z + i0.z) + Vector3(0.5, 0.5, 0.5)) * v - (d.c as Vector3)
					if has_rot:
						w = inv * w
					var k := _inside(d, w)
					if k > 1.5:
						continue
					var id := x + y * sy + z * sz
					if cut:
						g[id] = 0
						continue
					if over and g[id] == 0:
						continue
					if rag > 0.0 and k > 1.0 - rag and _h(x, y, z, 7) < 0.45:
						continue
					var col: Color = d.col
					if not pal.is_empty():
						col = Color(pal[int(_h(x / 2, y / 2, z / 2, 3) * pal.size()) % pal.size()])
					if pat == "ekose" and ((x + 200) % 5 == 0) != ((y + 200) % 5 == 0):
						col = col.darkened(0.35)
					elif pat == "cizgi" and (y + 200) % 6 < 2:
						col = col.lightened(0.55)
					elif pat == "kabuk" and ((x + 200) % 7 == 0 or (y + 200) % 7 == 0):
						col = col.darkened(0.4)
					elif pat == "damar" and (y + 200 + int(_h(x, 0, z) * 3.0)) % 5 == 0:
						col = col.darkened(0.22)
					var j := 1.0 + (_h(x, y, z) - 0.5) * 2.0 * jit
					col = Color(minf(col.r * j, 1.0), minf(col.g * j, 1.0), minf(col.b * j, 1.0))
					g[id] = col.to_abgr32() | (255 << 24)
	if o.has("top"):
		var tc: Array = o.top
		var tp: float = o.get("top_p", 0.8)
		var from := int((o.get("top_min", -99.0) / v) - i0.y)
		for i in g.size() - sy:
			if g[i] != 0 and g[i + sy] == 0 and (i / sy) % n.y > from and _h(i, 1, 1) < tp:
				g[i] = Color(tc[int(_h(i, 2, 5) * tc.size()) % tc.size()]).to_abgr32() | (255 << 24)
	return _mesh(g, n, i0, v, o.get("soft", 0.62))


const DIRS := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const TU := [Vector3i(0, 0, -1), Vector3i(0, 0, 1), Vector3i(1, 0, 0), Vector3i(1, 0, 0), Vector3i(1, 0, 0), Vector3i(-1, 0, 0)]
const TV := [Vector3i(0, 1, 0), Vector3i(0, 1, 0), Vector3i(0, 0, -1), Vector3i(0, 0, 1), Vector3i(0, 1, 0), Vector3i(0, 1, 0)]


func _mesh(g: PackedInt32Array, n: Vector3i, i0: Vector3i, v: float, soft: float) -> ArrayMesh:
	var sy := n.x
	var sz := n.x * n.y
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var C := PackedColorArray()
	var I := PackedInt32Array()
	var stride := [1, -1, sy, -sy, sz, -sz]
	# yumuşak normal için yarıçap 2 komşuluk
	var off := PackedInt32Array()
	var offv := PackedVector3Array()
	for z in range(-2, 3):
		for y in range(-2, 3):
			for x in range(-2, 3):
				if x == 0 and y == 0 and z == 0:
					continue
				off.append(x + y * sy + z * sz)
				offv.append(Vector3(x, y, z) / Vector3(x, y, z).length_squared())
	for z in range(2, n.z - 2):
		for y in range(2, n.y - 2):
			for x in range(2, n.x - 2):
				var id := x + y * sy + z * sz
				var c := g[id]
				if c == 0:
					continue
				var exposed := false
				for k in 6:
					if g[id + stride[k]] == 0:
						exposed = true
						break
				if not exposed:
					continue
				var sn := Vector3.ZERO
				for k in off.size():
					if g[id + off[k]] == 0:
						sn += offv[k]
				sn = sn.normalized() if sn.length() > 0.01 else Vector3.ZERO
				var col := Color(float(c & 255) / 255.0, float((c >> 8) & 255) / 255.0, float((c >> 16) & 255) / 255.0)
				var center := (Vector3(x + i0.x, y + i0.y, z + i0.z) + Vector3(0.5, 0.5, 0.5)) * v
				for k in 6:
					if g[id + stride[k]] != 0:
						continue
					var d: Vector3i = DIRS[k]
					var u: Vector3i = TU[k]
					var w: Vector3i = TV[k]
					var su := u.x + u.y * sy + u.z * sz
					var sw := w.x + w.y * sy + w.z * sz
					var f := id + int(stride[k])
					var nn := (Vector3(d).lerp(sn, soft)).normalized()
					var base := V.size()
					var ao := [0.0, 0.0, 0.0, 0.0]
					for q in 4:
						var a := 1 if (q == 1 or q == 2) else -1
						var b := 1 if q >= 2 else -1
						var s1 := 1 if g[f + su * a] != 0 else 0
						var s2 := 1 if g[f + sw * b] != 0 else 0
						var cr := 1 if g[f + su * a + sw * b] != 0 else 0
						var lvl := 0 if (s1 == 1 and s2 == 1) else 3 - (s1 + s2 + cr)
						ao[q] = lvl / 3.0
						V.append(center + (Vector3(d) + Vector3(u) * a + Vector3(w) * b) * v * 0.5)
						N.append(nn)
						C.append(Color(col.r, col.g, col.b, ao[q]))
					if ao[0] + ao[2] > ao[1] + ao[3]:
						I.append_array([base, base + 2, base + 1, base, base + 3, base + 2])
					else:
						I.append_array([base + 1, base, base + 3, base + 1, base + 3, base + 2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V
	arr[Mesh.ARRAY_NORMAL] = N
	arr[Mesh.ARRAY_COLOR] = C
	arr[Mesh.ARRAY_INDEX] = I
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func save(name: String, m: ArrayMesh) -> void:
	var f := m.surface_get_array_index_len(0) / 6
	print("  ", name, "  yuz: ", f, "  boyut: ", m.get_aabb().size.snappedf(0.01))
	ResourceSaver.save(sik(m), OUT + "models/" + name + ".res", ResourceSaver.FLAG_COMPRESS)


## Köşe başına 24 yerine 12 bayt: ekran kartında ve tarayıcıda yarı yer kaplar.
func sik(m: ArrayMesh) -> ArrayMesh:
	var y := ArrayMesh.new()
	for i in m.get_surface_count():
		y.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, m.surface_get_arrays(i), [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	return y


## Yalnız --only=sik ile: var olan modelleri yeniden üretmeden sıkıştırır.
func _sik_hepsi() -> void:
	for f in DirAccess.get_files_at(OUT + "models"):
		var r := ResourceLoader.load(OUT + "models/" + f, "", ResourceLoader.CACHE_MODE_IGNORE)
		if r is ArrayMesh and not (r.surface_get_format(0) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES):
			ResourceSaver.save(sik(r), OUT + "models/" + f, ResourceSaver.FLAG_COMPRESS)


## Modeli ve uzaktan görülen kaba sürümünü (_u) kaydeder.
func sv(name: String, prims: Array, v: float, o: Dictionary = {}) -> void:
	save(name, vox(prims, v, o))
	for q in ["e_", "w_", "agac", "cam", "logo", "y_", "parasut", "ct_"]:
		if name.begins_with(q):
			return
	if name == "cit":
		# ince tahtalar iri vokselde kayboluyordu: uzaktan görünen çit düz kutulardan kurulur
		save(name + "_u", kutular(prims))
		save(name + "_c", kutular(prims))
		return
	save(name + "_u", vox(prims, v * 2.3, o))
	if not name.begins_with("c_"):
		save(name + "_c", vox(prims, v * 4.2, o))


## Kutu parçaları vokselleştirmeden, olduğu gibi örer (en ucuz hâl).
func kutular(prims: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 0
	for q in prims:
		for ax in 3:
			for sg in [-1.0, 1.0]:
				var u := (ax + 1) % 3
				var w := (ax + 2) % 3
				var nor := Vector3.ZERO
				nor[ax] = sg
				for e in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
					var k: Vector3 = q.c
					k[ax] += q.s[ax] * sg
					k[u] += q.s[u] * e[0]
					k[w] += q.s[w] * e[1]
					st.set_normal(nor)
					st.set_color(q.col)
					st.add_vertex(k)
				for i in ([0, 2, 1, 0, 3, 2] if sg > 0.0 else [0, 1, 2, 0, 2, 3]):
					st.add_index(n + i)
				n += 4
	return st.commit()


# -------------------------------------------------------------- karakterler ---

const HV := 0.022

func _eyes(x: float, y: float, z: float, s: float, col: String = "1c1a1f") -> Array:
	var a := []
	a += mir(p(BOX, Vector3(x, y, z), Vector3(s, s * 1.25, s), col))
	a += mir(p(BOX, Vector3(x - 0.012, y + s * 0.7, z - s * 0.6), Vector3(0.016, 0.016, 0.02), "ffffff"))
	return a


func _characters() -> void:
	var K := {
		ayi = {fur="8a5a3b", li="d0a277", top="c8433a", tr="33415c", bt="3a2a22", ac="e8d6b0", pat="ekose"},
		tilki = {fur="e8792b", li="fff1dd", top="4c6b45", tr="5b4636", bt="2f2622", ac="f2c14e", pat=""},
		bukalemun = {fur="86c43a", li="d6ec8a", top="6c4aa0", tr="3b3358", bt="29243d", ac="ff9a3d", pat=""},
		kedi = {fur="3b4157", li="8f97b0", top="23283a", tr="1d2130", bt="14161f", ac="3fd0c0", pat=""},
		tavsan = {fur="efe6da", li="ffffff", top="4f8fcf", tr="3a6ea8", bt="7a5236", ac="f6b6c0", pat=""},
		kaplumbaga = {fur="6db56b", li="e9d9a0", top="d8c48a", tr="5f7a4a", bt="4a3a2a", ac="d9483b", pat=""},
		baykus = {fur="8d7253", li="f4ead6", top="2f4468", tr="54443a", bt="e09a2f", ac="d8b25a", pat=""},
		kunduz = {fur="7d5031", li="c79a6d", top="ef7d22", tr="42506b", bt="2f2a28", ac="f5e04a", pat=""},
		kokarca = {fur="26242c", li="f7f5f0", top="7d55a8", tr="35313f", bt="1d1b22", ac="c6f04e", pat=""},
		caylak = {fur="e2c9a6", li="f3e3c8", top="8f9a94", tr="5e6a66", bt="3a3f3d", ac="d9ddd6", pat=""},
		boga = {fur="5c3528", li="b98b72", top="8b2f28", tr="2d2b33", bt="1f1a19", ac="f0c24b", pat=""},
	}
	for id in K:
		var c: Dictionary = K[id]
		# gövde
		var torso := [
			p(BOX, Vector3(0, .28, 0), Vector3(.235, .285, .155), c.top, {r=.09, pat=c.pat}),
			p(BOX, Vector3(0, .035, 0), Vector3(.225, .035, .15), "2a2320", {r=.03}),
			p(BOX, Vector3(0, .035, -.15), Vector3(.035, .03, .02), c.ac),
			p(BOX, Vector3(0, .3, -.155), Vector3(.012, .2, .015), Color(c.top).darkened(.45).to_html(false), {over=true}),
			p(EL, Vector3(0, .555, 0), Vector3(.17, .055, .15), c.ac),
		]
		torso += mir(p(BOX, Vector3(.13, .2, -.15), Vector3(.05, .04, .018), Color(c.top).darkened(.25).to_html(false)))
		var tail := [p(BOX, Vector3(0, .12, .17), Vector3(.09, .07, .05), c.ac, {r=.02})]
		match id:
			"ayi":
				tail = [p(EL, Vector3(0, .06, .19), Vector3(.07, .07, .06), c.fur)]
			"tilki":
				torso += [p(BOX, Vector3(0, .52, -.12), Vector3(.13, .05, .07), c.ac, {r=.03}), p(BOX, Vector3(.09, .4, -.17), Vector3(.04, .12, .02), c.ac)]
				tail = [p(EL, Vector3(0, .02, .22), Vector3(.07, .07, .12), c.fur), p(EL, Vector3(0, .12, .38), Vector3(.12, .13, .16), c.fur), p(EL, Vector3(0, .27, .48), Vector3(.1, .13, .1), c.fur), p(EL, Vector3(0, .38, .49), Vector3(.075, .1, .075), c.li)]
			"bukalemun":
				tail = [p(EL, Vector3(0, .02, .24), Vector3(.055, .055, .13), c.fur), p(EL, Vector3(0, .1, .38), Vector3(.05, .1, .06), c.fur), p(EL, Vector3(0, .22, .36), Vector3(.045, .06, .09), c.li), p(EL, Vector3(0, .2, .28), Vector3(.04, .05, .05), c.fur)]
			"kedi":
				torso += [p(BOX, Vector3(0, .46, .16), Vector3(.13, .09, .05), "2f3650", {r=.04}), p(BOX, Vector3(0, .36, -.155), Vector3(.06, .02, .02), c.ac), p(BOX, Vector3(0, .32, -.155), Vector3(.02, .05, .02), c.ac)]
				tail = [p(EL, Vector3(0, .03, .24), Vector3(.04, .04, .13), c.fur), p(EL, Vector3(0, .16, .37), Vector3(.04, .16, .045), c.fur), p(EL, Vector3(0, .33, .34), Vector3(.04, .06, .06), c.li)]
			"tavsan":
				torso += [p(BOX, Vector3(0, .5, -.09), Vector3(.2, .08, .1), "f7f1e6", {r=.05, over=true}), p(BOX, Vector3(0, .5, .09), Vector3(.2, .08, .1), "f7f1e6", {r=.05, over=true})]
				torso += mir(p(BOX, Vector3(.11, .5, -.15), Vector3(.03, .1, .02), c.top))
				tail = [p(EL, Vector3(0, .08, .2), Vector3(.09, .09, .08), "ffffff")]
			"kaplumbaga":
				torso += [p(EL, Vector3(0, .3, .16), Vector3(.31, .34, .19), "7a5a36", {pat="kabuk"}), p(EL, Vector3(0, .3, .2), Vector3(.24, .27, .18), "5c7d3c", {pat="kabuk"})]
				tail = [p(CONE, Vector3(0, -.02, .22), Vector3(.05, .08, .05), c.fur, {rot=Vector3(80, 0, 0)})]
			"baykus":
				torso += [p(EL, Vector3(0, .25, -.13), Vector3(.13, .2, .05), c.li, {pat="cizgi"})]
				tail = [p(BOX, Vector3(0, -.05, .19), Vector3(.12, .12, .025), c.fur, {rot=Vector3(-25, 0, 0), pat="cizgi"})]
			"kunduz":
				torso += mir(p(BOX, Vector3(.12, .3, 0), Vector3(.025, .26, .165), "fff27a", {over=true}))
				torso += [p(BOX, Vector3(0, .2, 0), Vector3(.24, .025, .165), "fff27a", {over=true})]
				tail = [p(EL, Vector3(0, -.05, .34), Vector3(.13, .035, .22), "4a3024", {pat="kabuk"})]
			"kokarca":
				torso += [p(BOX, Vector3(0, .53, -.05), Vector3(.17, .06, .13), c.ac, {r=.04})]
				tail = [p(EL, Vector3(0, .05, .24), Vector3(.07, .08, .1), c.fur), p(EL, Vector3(0, .25, .36), Vector3(.15, .22, .13), c.fur), p(EL, Vector3(0, .5, .32), Vector3(.13, .15, .13), c.fur), p(BOX, Vector3(0, .35, .36), Vector3(.045, .4, .2), c.li, {over=true})]
			"boga":
				torso += [p(BOX, Vector3(0, .32, -.15), Vector3(.1, .2, .02), c.li, {over=true})]
				tail = [p(EL, Vector3(0, -.05, .2), Vector3(.03, .15, .03), c.fur), p(EL, Vector3(0, -.2, .21), Vector3(.05, .06, .05), "241814")]
		sv("c_%s_govde" % id, torso, HV)
		sv("c_%s_kuyruk" % id, tail, HV)
		var pants := [
			p(BOX, Vector3(0, -.19, 0), Vector3(.1, .23, .105), c.tr, {r=.05}),
			p(BOX, Vector3(0, -.46, -.025), Vector3(.105, .065, .145), c.bt, {r=.04}),
			p(BOX, Vector3(0, -.505, -.025), Vector3(.11, .02, .15), "171415", {r=.0}),
		]
		sv("c_%s_bacak" % id, pants, HV)
		var arm := [
			p(BOX, Vector3(0, -.17, 0), Vector3(.085, .21, .085), c.top, {r=.06, pat=c.pat}),
			p(BOX, Vector3(0, -.335, 0), Vector3(.088, .025, .088), c.ac, {r=.02}),
			p(EL, Vector3(0, -.41, 0), Vector3(.085, .085, .085), c.fur),
		]
		sv("c_%s_kol" % id, arm, HV)
		sv("c_%s_kafa" % id, _head(id, c), HV)
		if id != "caylak":
			_char_bag(id, c)


## Karaktere özel sırt çantası: gövde karakterin kıyafetinden, üstü yüzünden yapılır.
func _char_bag(id: String, c: Dictionary) -> void:
	var dark := Color(c.top).darkened(.42).to_html(false)
	var b := [
		p(BOX, Vector3(0, .34, 0), Vector3(.37, .33, .23), c.top, {r=.13, pat=c.pat}),
		p(BOX, Vector3(0, .2, -.235), Vector3(.23, .13, .075), Color(c.top).lightened(.12).to_html(false), {r=.05}),
		p(BOX, Vector3(0, .3, -.29), Vector3(.2, .02, .03), c.ac),
		p(BOX, Vector3(0, .035, 0), Vector3(.33, .035, .2), dark, {r=.03}),
		p(CYL, Vector3(0, .1, .27), Vector3(.1, .36, .1), c.tr, {rot=Vector3(0, 0, 90)}),
	]
	b += mir(p(BOX, Vector3(.24, .36, 0), Vector3(.035, .345, .245), dark, {r=.1}))
	b += mir(p(BOX, Vector3(.24, .33, -.24), Vector3(.05, .04, .03), c.ac))
	b += mir(p(EL, Vector3(.39, .26, 0), Vector3(.07, .17, .14), Color(c.top).darkened(.15).to_html(false)))
	for q in _head(id, c):
		var k: Dictionary = q.duplicate()
		k.c = (q.c as Vector3) * .92 + Vector3(0, .5, .0)
		k.s = (q.s as Vector3) * .92
		k.r = q.r * .92
		b.append(k)
	sv("ct_" + id, b, .026)


func _head(id: String, c: Dictionary) -> Array:
	var h := []
	var m := Vector3(0, .3, 0)
	match id:
		"caylak":
			h = [p(EL, m, Vector3(.27, .27, .26), "7f8a84"), p(EL, Vector3(0, .28, -.07), Vector3(.21, .215, .22), c.fur), p(EL, Vector3(0, .5, .08), Vector3(.13, .12, .16), "7f8a84")]
			h += _eyes(.09, .31, -.27, .028)
			h += [p(BOX, Vector3(0, .19, -.265), Vector3(.05, .012, .03), "a8795a", {over=true})]
		"ayi":
			h = [p(EL, m, Vector3(.31, .29, .28), c.fur)]
			h += mir(p(EL, Vector3(.23, .55, .02), Vector3(.1, .1, .06), c.fur))
			h += mir(p(EL, Vector3(.23, .55, -.04), Vector3(.055, .055, .03), c.li))
			h += [p(EL, Vector3(0, .22, -.25), Vector3(.14, .11, .11), c.li), p(EL, Vector3(0, .27, -.35), Vector3(.055, .04, .04), "1c1614"), p(BOX, Vector3(0, .17, -.35), Vector3(.012, .045, .03), "5a3a2a", {over=true})]
			h += _eyes(.125, .36, -.245, .032)
			# bere
			h += [p(EL, Vector3(0, .52, .03), Vector3(.25, .13, .23), "2f5f8a"), p(CYL, Vector3(0, .46, .02), Vector3(.275, .035, .255), "e9e2d0"), p(EL, Vector3(0, .66, .03), Vector3(.06, .06, .06), "e9e2d0")]
		"tilki":
			h = [p(EL, m, Vector3(.3, .26, .26), c.fur)]
			h += mir(p(EL, Vector3(.15, .2, -.12), Vector3(.16, .13, .16), c.li))
			h += [p(EL, Vector3(0, .24, -.28), Vector3(.09, .075, .15), c.fur), p(EL, Vector3(0, .2, -.28), Vector3(.085, .055, .145), c.li), p(EL, Vector3(0, .26, -.42), Vector3(.04, .035, .035), "1c1614")]
			h += mir(p(CONE, Vector3(.19, .62, .02), Vector3(.12, .16, .07), c.fur, {rot=Vector3(0, 0, -12)}))
			h += mir(p(CONE, Vector3(.19, .59, -.03), Vector3(.07, .11, .04), "3a2420", {rot=Vector3(0, 0, -12)}))
			h += mir(p(CONE, Vector3(.215, .73, .02), Vector3(.05, .06, .045), "2a1c1a", {rot=Vector3(0, 0, -12)}))
			h += _eyes(.13, .34, -.225, .03)
		"bukalemun":
			h = [p(EL, m, Vector3(.24, .24, .29), c.fur), p(EL, Vector3(0, .22, -.2), Vector3(.17, .11, .17), c.fur), p(EL, Vector3(0, .15, -.16), Vector3(.16, .06, .18), c.li)]
			h += [p(CONE, Vector3(0, .58, .12), Vector3(.07, .16, .22), c.fur, {rot=Vector3(-25, 0, 0)}), p(BOX, Vector3(0, .6, .12), Vector3(.02, .15, .2), c.ac, {over=true})]
			h += mir(p(EL, Vector3(.22, .38, -.1), Vector3(.115, .12, .115), c.li))
			h += mir(p(EL, Vector3(.28, .38, -.15), Vector3(.065, .07, .07), "ff9a3d"))
			h += mir(p(EL, Vector3(.31, .385, -.18), Vector3(.04, .04, .045), "17151c"))
			h += [p(BOX, Vector3(0, .19, -.36), Vector3(.12, .012, .03), "4f7a20", {over=true})]
			h += mir(p(EL, Vector3(.14, .44, .16), Vector3(.05, .05, .07), "4fb3a5", {over=true}))
		"kedi":
			h = [p(EL, m, Vector3(.29, .255, .25), c.fur)]
			h += mir(p(EL, Vector3(.07, .21, -.22), Vector3(.085, .065, .06), c.li))
			h += [p(EL, Vector3(0, .255, -.27), Vector3(.03, .022, .025), "f08fa0")]
			h += mir(p(CONE, Vector3(.18, .58, 0), Vector3(.12, .13, .07), c.fur, {rot=Vector3(0, 0, -14)}))
			h += mir(p(CONE, Vector3(.18, .56, -.045), Vector3(.07, .085, .04), "f08fa0", {rot=Vector3(0, 0, -14)}))
			h += mir(p(BOX, Vector3(.125, .335, -.225), Vector3(.05, .045, .03), "f6d743", {r=.02}))
			h += mir(p(BOX, Vector3(.125, .335, -.25), Vector3(.015, .045, .02), "17151c"))
			h += [p(CYL, Vector3(0, .1, 0), Vector3(.2, .06, .18), "23283a")]
		"tavsan":
			h = [p(EL, m, Vector3(.27, .26, .25), c.fur)]
			h += mir(p(EL, Vector3(.07, .2, -.21), Vector3(.08, .07, .07), c.li))
			h += [p(EL, Vector3(0, .26, -.27), Vector3(.035, .025, .025), "ee8fa0"), p(BOX, Vector3(0, .13, -.24), Vector3(.035, .035, .02), "ffffff")]
			h += mir(p(EL, Vector3(.12, .75, .03), Vector3(.075, .26, .05), c.fur, {rot=Vector3(0, 0, -8)}))
			h += mir(p(EL, Vector3(.12, .75, -.015), Vector3(.04, .2, .03), "f6b6c0", {rot=Vector3(0, 0, -8)}))
			h += _eyes(.13, .34, -.215, .034, "4a2030")
			# havacı gözlüğü
			h += [p(CYL, Vector3(0, .47, 0), Vector3(.255, .03, .24), "5a3a28")]
			h += mir(p(EL, Vector3(.09, .49, -.21), Vector3(.075, .06, .045), "5a3a28"))
			h += mir(p(EL, Vector3(.09, .49, -.24), Vector3(.05, .04, .035), "9fe0f0"))
		"kaplumbaga":
			h = [p(EL, m, Vector3(.24, .26, .25), c.fur), p(EL, Vector3(0, .2, -.14), Vector3(.19, .12, .17), c.fur), p(EL, Vector3(0, .13, -.12), Vector3(.17, .06, .16), c.li)]
			h += _eyes(.12, .34, -.215, .034)
			h += [p(BOX, Vector3(0, .185, -.3), Vector3(.1, .012, .04), "3f7a40", {over=true})]
			h += [p(CYL, Vector3(0, .45, 0), Vector3(.235, .045, .24), c.ac), p(EL, Vector3(0, .47, 0), Vector3(.225, .11, .23), c.ac), p(EL, Vector3(.05, .44, .25), Vector3(.06, .045, .04), c.ac), p(EL, Vector3(.1, .36, .28), Vector3(.035, .08, .025), c.ac)]
			h += mir(p(BOX, Vector3(.1, .5, -.16), Vector3(.025, .025, .06), "fff3da", {over=true}))
		"baykus":
			h = [p(EL, m, Vector3(.31, .29, .26), c.fur, {pal=["8d7253", "806648", "9a8062"]})]
			h += mir(p(EL, Vector3(.125, .32, -.19), Vector3(.15, .16, .09), c.li))
			h += mir(p(EL, Vector3(.125, .33, -.265), Vector3(.085, .085, .035), "f59a23"))
			h += mir(p(EL, Vector3(.12, .33, -.29), Vector3(.05, .05, .03), "17151c"))
			h += mir(p(BOX, Vector3(.105, .355, -.315), Vector3(.016, .016, .016), "ffffff"))
			h += [p(CONE, Vector3(0, .24, -.3), Vector3(.045, .07, .05), "e0a030", {rot=Vector3(180, 0, 0)})]
			h += mir(p(CONE, Vector3(.21, .6, -.02), Vector3(.075, .13, .06), "5f4a34", {rot=Vector3(0, 0, -28)}))
			h += [p(BOX, Vector3(0, .5, -.17), Vector3(.05, .06, .06), "5f4a34", {over=true})]
		"kunduz":
			h = [p(EL, m, Vector3(.28, .26, .26), c.fur)]
			h += mir(p(EL, Vector3(.09, .2, -.2), Vector3(.12, .095, .09), c.li))
			h += [p(EL, Vector3(0, .28, -.29), Vector3(.06, .045, .04), "241814")]
			h += mir(p(BOX, Vector3(.026, .1, -.265), Vector3(.022, .055, .02), "fffbe8"))
			h += mir(p(EL, Vector3(.27, .42, .03), Vector3(.05, .065, .05), c.fur))
			h += _eyes(.13, .35, -.225, .03)
			# baret
			h += [p(EL, Vector3(0, .46, .01), Vector3(.275, .2, .265), c.ac), p(CYL, Vector3(0, .45, -.03), Vector3(.29, .02, .32), c.ac), p(BOX, Vector3(0, .6, .01), Vector3(.035, .08, .25), "fff27a", {over=true})]
			h += [p(BOX, Vector3(0, .53, -.25), Vector3(.05, .045, .03), "e9e2d0")]
		"kokarca":
			h = [p(EL, m, Vector3(.27, .25, .25), c.fur), p(BOX, Vector3(0, .5, .02), Vector3(.05, .2, .28), c.li, {over=true}), p(EL, Vector3(0, .57, -.02), Vector3(.06, .09, .1), c.li)]
			h += mir(p(EL, Vector3(.21, .5, .02), Vector3(.075, .075, .05), c.fur))
			h += _eyes(.13, .36, -.215, .032, "e9f7a0")
			h += mir(p(BOX, Vector3(.125, .36, -.25), Vector3(.016, .03, .02), "17151c"))
			# gaz maskesi
			h += [p(EL, Vector3(0, .2, -.24), Vector3(.14, .11, .1), "4a4f58"), p(EL, Vector3(0, .2, -.34), Vector3(.05, .05, .04), c.ac)]
			h += mir(p(CYL, Vector3(.14, .16, -.27), Vector3(.05, .045, .05), "7b828e", {rot=Vector3(90, 0, 0)}))
			h += [p(CYL, Vector3(0, .24, .02), Vector3(.275, .02, .255), "35313f", {over=true})]
		"boga":
			h = [p(EL, m, Vector3(.28, .27, .26), c.fur), p(EL, Vector3(0, .18, -.24), Vector3(.17, .13, .13), c.li)]
			h += mir(p(EL, Vector3(.065, .2, -.36), Vector3(.026, .022, .03), "3a1f1a"))
			h += [p(BOX, Vector3(0, .1, -.37), Vector3(.05, .045, .015), c.ac), p(BOX, Vector3(0, .12, -.37), Vector3(.02, .03, .03), c.li)]
			h += mir(p(EL, Vector3(.33, .4, .03), Vector3(.1, .045, .05), c.fur, {rot=Vector3(0, 0, -12)}))
			h += mir(p(EL, Vector3(.28, .54, 0), Vector3(.12, .05, .05), "efe4cc", {rot=Vector3(0, 0, 15)}))
			h += mir(p(CONE, Vector3(.37, .66, 0), Vector3(.05, .12, .05), "fffaf0"))
			h += [p(EL, Vector3(0, .55, -.05), Vector3(.13, .08, .14), "2f1a14", {rag=.4})]
			h += _eyes(.135, .36, -.22, .032)
			h += mir(p(BOX, Vector3(.135, .415, -.23), Vector3(.055, .016, .03), "2f1a14", {rot=Vector3(0, 0, 14)}))
	return h


# ------------------------------------------------------------------ silahlar ---

func _guns() -> void:
	var D := "424a56"
	var M := "66707f"
	var L := "9aa6b4"
	var W := "8a5630"
	var W2 := "6b4224"
	var G := "f2a633"
	var v := 0.017
	sv("w_bicak", ([
		p(BOX, Vector3(0, 0, .03), Vector3(.02, .025, .06), W2), p(BOX, Vector3(0, .0, -.04), Vector3(.026, .045, .014), M),
		p(BOX, Vector3(0, .008, -.17), Vector3(.01, .035, .12), "cfd8e0"), p(BOX, Vector3(0, -.012, -.17), Vector3(.01, .015, .12), "f4f8fb"), p(CONE, Vector3(0, .0, -.31), Vector3(.012, .035, .035), "f4f8fb", {rot=Vector3(-90, 0, 0)})]), v)
	sv("w_tabanca", ([
		p(BOX, Vector3(0, .055, -.1), Vector3(.028, .034, .15), D), p(BOX, Vector3(0, .02, -.09), Vector3(.024, .02, .13), M),
		p(BOX, Vector3(0, -.05, .015), Vector3(.026, .075, .038), W2, {rot=Vector3(-12, 0, 0)}), p(BOX, Vector3(0, -.02, -.07), Vector3(.012, .012, .035), D),
		p(BOX, Vector3(0, .097, -.23), Vector3(.01, .012, .01), G), p(BOX, Vector3(0, .097, .02), Vector3(.02, .01, .012), D)]), v)
	sv("w_altipatlar", ([
		p(BOX, Vector3(0, .065, -.18), Vector3(.022, .024, .16), L), p(BOX, Vector3(0, .03, -.17), Vector3(.014, .014, .12), M),
		p(CYL, Vector3(0, .05, -.035), Vector3(.05, .055, .05), M, {rot=Vector3(90, 0, 0)}), p(BOX, Vector3(0, .09, .03), Vector3(.018, .025, .05), L),
		p(BOX, Vector3(0, -.05, .06), Vector3(.027, .08, .038), W, {rot=Vector3(-22, 0, 0)}), p(BOX, Vector3(0, .1, -.32), Vector3(.01, .016, .012), G)]), v)
	sv("w_makineli", ([
		p(BOX, Vector3(0, .05, -.08), Vector3(.034, .045, .2), D), p(BOX, Vector3(0, .055, -.34), Vector3(.016, .016, .08), M),
		p(BOX, Vector3(0, -.1, -.13), Vector3(.022, .12, .034), M), p(BOX, Vector3(0, -.055, .04), Vector3(.026, .07, .034), D, {rot=Vector3(-12, 0, 0)}),
		p(BOX, Vector3(0, .05, .19), Vector3(.012, .014, .09), L), p(BOX, Vector3(0, .02, .27), Vector3(.02, .06, .014), D),
		p(BOX, Vector3(0, .105, -.1), Vector3(.012, .016, .05), G), p(BOX, Vector3(0, .04, -.22), Vector3(.038, .035, .05), "3f6f6a")]), v)
	sv("w_pompali", ([
		p(BOX, Vector3(0, .06, -.36), Vector3(.022, .022, .3), D), p(BOX, Vector3(0, .018, -.32), Vector3(.018, .018, .24), M),
		p(BOX, Vector3(0, .02, -.3), Vector3(.036, .034, .1), W), p(BOX, Vector3(0, .045, -.02), Vector3(.034, .05, .11), M),
		p(BOX, Vector3(0, -.035, .1), Vector3(.026, .05, .05), W, {rot=Vector3(-25, 0, 0)}), p(BOX, Vector3(0, -.02, .26), Vector3(.03, .06, .13), W, {rot=Vector3(8, 0, 0)}),
		p(BOX, Vector3(0, .092, -.64), Vector3(.01, .012, .012), G), p(BOX, Vector3(0, -.02, .39), Vector3(.032, .065, .012), D)]), v)
	sv("w_tufek", ([
		p(BOX, Vector3(0, .05, -.08), Vector3(.034, .046, .19), M), p(BOX, Vector3(0, .05, -.34), Vector3(.036, .036, .13), "55704a"),
		p(BOX, Vector3(0, .055, -.54), Vector3(.015, .015, .1), D), p(BOX, Vector3(0, .055, -.64), Vector3(.022, .022, .03), D),
		p(BOX, Vector3(0, -.08, -.13), Vector3(.024, .1, .042), D, {rot=Vector3(14, 0, 0)}), p(BOX, Vector3(0, -.055, .05), Vector3(.026, .07, .034), D, {rot=Vector3(-14, 0, 0)}),
		p(BOX, Vector3(0, .02, .22), Vector3(.03, .055, .12), "55704a"), p(BOX, Vector3(0, .02, .345), Vector3(.032, .062, .012), D),
		p(BOX, Vector3(0, .112, -.06), Vector3(.024, .024, .06), D), p(BOX, Vector3(0, .115, -.125), Vector3(.016, .016, .012), "e5484d")]), v)
	sv("w_sniper", ([
		p(BOX, Vector3(0, .055, -.6), Vector3(.016, .016, .34), D), p(BOX, Vector3(0, .055, -.95), Vector3(.027, .024, .045), M),
		p(BOX, Vector3(0, .035, -.1), Vector3(.034, .045, .2), W), p(BOX, Vector3(0, .02, -.36), Vector3(.03, .03, .12), W), p(BOX, Vector3(0, .07, -.05), Vector3(.026, .026, .13), M),
		p(BOX, Vector3(0, -.05, .08), Vector3(.026, .06, .034), W2, {rot=Vector3(-16, 0, 0)}), p(BOX, Vector3(0, .01, .25), Vector3(.03, .06, .14), W), p(BOX, Vector3(0, .075, .24), Vector3(.026, .018, .07), W2),
		p(BOX, Vector3(0, -.045, -.08), Vector3(.022, .045, .045), D),
		p(CYL, Vector3(0, .15, -.06), Vector3(.03, .13, .03), D, {rot=Vector3(90, 0, 0)}), p(CYL, Vector3(0, .15, -.2), Vector3(.042, .035, .042), D, {rot=Vector3(90, 0, 0)}), p(CYL, Vector3(0, .15, -.237), Vector3(.03, .008, .03), "7fd8e8", {rot=Vector3(90, 0, 0)}),
		p(CYL, Vector3(0, .15, .08), Vector3(.038, .03, .038), D, {rot=Vector3(90, 0, 0)}), p(BOX, Vector3(0, .11, -.06), Vector3(.012, .02, .06), M), p(BOX, Vector3(.05, .07, .06), Vector3(.03, .012, .012), L)]), v)
	var yy := [p(BOX, Vector3(0, 0, 0), Vector3(.02, .09, .028), W2), p(BOX, Vector3(0, .03, -.03), Vector3(.014, .012, .04), G)]
	for i in 9:
		var t := i / 8.0
		yy += mir_y(p(BOX, Vector3(0, .09 + t * .42, .14 * t * t), Vector3(.017 - t * .005, .032, .022), W if i % 3 else "f2a633", {rot=Vector3(-18 * t, 0, 0)}))
	yy += [p(BOX, Vector3(0, 0, .15), Vector3(.006, .5, .006), "f3ead2")]
	sv("w_yay", yy, .015)
	sv("w_ok", [p(BOX, Vector3(0, 0, 0), Vector3(.012, .012, .36), "c9995c"), p(CONE, Vector3(0, 0, -.41), Vector3(.03, .06, .03), "dfe6ea", {rot=Vector3(-90, 0, 0)}), p(BOX, Vector3(0, 0, .3), Vector3(.045, .008, .07), "e5484d"), p(BOX, Vector3(0, 0, .3), Vector3(.008, .045, .07), "f3ead2")], .012)
	sv("e_mermi", [p(BOX, Vector3(0, -.05, 0), Vector3(.2, .14, .12), "6b7a45"), p(BOX, Vector3(0, .02, -.02), Vector3(.17, .08, .1), "2b2f36")] + _mermiler(), .017)
	sv("e_sargi", [p(CYL, Vector3(0, 0, 0), Vector3(.16, .15, .16), "f7f1e6", {rot=Vector3(90, 0, 0)}), p(BOX, Vector3(.1, -.13, 0), Vector3(.14, .03, .14), "f7f1e6"), p(BOX, Vector3(0, 0, -.15), Vector3(.03, .09, .02), "e5484d"), p(BOX, Vector3(0, 0, -.15), Vector3(.09, .03, .02), "e5484d")], .017)
	sv("e_ilkyardim", [p(BOX, Vector3(0, -.01, 0), Vector3(.22, .15, .09), "e5484d", {r=.03}), p(BOX, Vector3(0, .17, 0), Vector3(.08, .03, .03), "f3ead2"), p(BOX, Vector3(0, -.01, -.09), Vector3(.035, .1, .02), "ffffff"), p(BOX, Vector3(0, -.01, -.09), Vector3(.1, .035, .02), "ffffff")], .017)
	sv("e_yelek", [p(BOX, Vector3(0, -.02, 0), Vector3(.18, .19, .08), "4f7a86", {r=.04}), p(BOX, Vector3(-.12, .19, 0), Vector3(.04, .06, .06), "3a5c66"), p(BOX, Vector3(.12, .19, 0), Vector3(.04, .06, .06), "3a5c66"), p(BOX, Vector3(-.09, -.08, -.08), Vector3(.06, .06, .03), "3a5c66"), p(BOX, Vector3(.09, -.08, -.08), Vector3(.06, .06, .03), "3a5c66")], .017)
	sv("w_el", [p(EL, Vector3(0, 0, 0), Vector3(.075, .09, .075), "4f7038", {pat="kabuk"}), p(CYL, Vector3(0, .1, 0), Vector3(.03, .025, .03), L), p(BOX, Vector3(.04, .08, 0), Vector3(.012, .05, .02), L)], .015)
	sv("w_molotof", [p(CYL, Vector3(0, 0, 0), Vector3(.05, .08, .05), "c96f2a"), p(EL, Vector3(0, .08, 0), Vector3(.05, .04, .05), "7fa65a"), p(CYL, Vector3(0, .13, 0), Vector3(.02, .05, .02), "7fa65a"), p(BOX, Vector3(.01, .2, 0), Vector3(.025, .035, .02), "f3ead2"), p(EL, Vector3(.01, .25, 0), Vector3(.025, .035, .025), "ffb52e")], .015)
	# kovalamaca eşyaları
	sv("w_sakiz", [
		p(BOX, Vector3(0, .05, -.06), Vector3(.032, .042, .12), "ff7fc8", {r=.015}), p(CYL, Vector3(0, .055, -.22), Vector3(.024, .06, .024), "ffd1ea", {rot=Vector3(90, 0, 0)}),
		p(BOX, Vector3(0, -.04, .03), Vector3(.026, .06, .034), "c94f96", {rot=Vector3(-12, 0, 0)}), p(EL, Vector3(0, .055, -.31), Vector3(.045, .045, .045), "ffb3dd"),
		p(EL, Vector3(0, .12, -.04), Vector3(.045, .035, .06), "8fe0ff"), p(BOX, Vector3(0, -.005, -.05), Vector3(.012, .014, .03), "c94f96")], .015)
	sv("e_barikat", [
		p(BOX, Vector3(0, -.085, 0), Vector3(.21, .036, .024), W), p(BOX, Vector3(0, 0, 0), Vector3(.21, .036, .024), "9a6338"), p(BOX, Vector3(0, .085, 0), Vector3(.21, .036, .024), W),
		p(BOX, Vector3(-.15, 0, .035), Vector3(.026, .13, .016), W2), p(BOX, Vector3(.15, 0, .035), Vector3(.026, .13, .016), W2),
		p(BOX, Vector3(-.1, .085, -.026), Vector3(.008, .008, .004), M), p(BOX, Vector3(.1, -.085, -.026), Vector3(.008, .008, .004), M)], .012)
	sv("e_muz", [
		p(EL, Vector3(0, -.015, 0), Vector3(.05, .03, .05), "f2d64b"), p(CYL, Vector3(0, .035, 0), Vector3(.014, .03, .014), "6b4a1f"),
		p(BOX, Vector3(.085, -.03, 0), Vector3(.06, .012, .028), "f2d64b", {rot=Vector3(0, 0, -12)}), p(BOX, Vector3(-.08, -.03, .02), Vector3(.06, .012, .028), "e9c93e", {rot=Vector3(0, 20, 12)}),
		p(BOX, Vector3(.01, -.03, .085), Vector3(.028, .012, .06), "f2d64b", {rot=Vector3(12, 0, 0)}), p(BOX, Vector3(-.01, -.03, -.08), Vector3(.028, .012, .06), "e9c93e", {rot=Vector3(-12, 15, 0)}),
		p(BOX, Vector3(.14, -.035, 0), Vector3(.012, .012, .02), "8a6a2a"), p(BOX, Vector3(0, -.035, .14), Vector3(.02, .012, .012), "8a6a2a")], .01)
	sv("e_yastik", [
		p(CYL, Vector3(0, -.06, 0), Vector3(.18, .022, .18), "4a5560"), p(CYL, Vector3(0, -.02, 0), Vector3(.075, .03, .075), "b0b8c0"),
		p(CYL, Vector3(0, .02, 0), Vector3(.095, .012, .095), "8a949e"), p(CYL, Vector3(0, .06, 0), Vector3(.17, .028, .17), "e5484d"),
		p(CYL, Vector3(0, .09, 0), Vector3(.1, .006, .1), "f3ead2")], .012)
	sv("w_sisb", [p(CYL, Vector3(0, 0, 0), Vector3(.05, .1, .05), "9aa4ad"), p(CYL, Vector3(0, .02, 0), Vector3(.052, .02, .052), "4fb3a5"), p(CYL, Vector3(0, .12, 0), Vector3(.025, .025, .025), D)], .015)


func _mermiler() -> Array:
	var a := []
	for i in 5:
		a += [p(CYL, Vector3(-.13 + i * .065, .08, -.02), Vector3(.022, .08, .022), "d8a23a"), p(CONE, Vector3(-.13 + i * .065, .19, -.02), Vector3(.022, .04, .022), "c96f2a")]
	return a


## Yetenek simgeleri: önden (-Z) çizilen küçük voksel kabartmalar.
func _ability_icons() -> void:
	var z := .07
	var I := {
		sifa = mir(p(EL, Vector3(.17, .14, 0), Vector3(.21, .2, z), "57c25f")) + [p(CONE, Vector3(0, -.18, 0), Vector3(.37, .28, z), "57c25f", {rot=Vector3(180, 0, 0)}), p(BOX, Vector3(0, .02, -.05), Vector3(.055, .16, .06), "ffffff"), p(BOX, Vector3(0, .02, -.05), Vector3(.16, .055, .06), "ffffff")],
		atilma = [],
		gorunmez = [p(EL, Vector3(0, .12, 0), Vector3(.27, .28, z), "dff3ee"), p(BOX, Vector3(0, -.12, 0), Vector3(.27, .22, z), "dff3ee"), p(EL, Vector3(-.18, -.35, 0), Vector3(.09, .1, z), "dff3ee"), p(EL, Vector3(0, -.35, 0), Vector3(.09, .1, z), "dff3ee"), p(EL, Vector3(.18, -.35, 0), Vector3(.09, .1, z), "dff3ee")] + mir(p(EL, Vector3(.1, .12, -.05), Vector3(.055, .085, .06), "2b4a48")),
		sessiz = [p(EL, Vector3(0, -.13, 0), Vector3(.24, .2, z), "8fa2e8")] + mir(p(EL, Vector3(.29, .06, 0), Vector3(.085, .12, z), "8fa2e8")) + mir(p(EL, Vector3(.11, .22, 0), Vector3(.09, .13, z), "8fa2e8")),
		zipla = [p(CONE, Vector3(0, .2, 0), Vector3(.32, .2, z), "7fc4ff"), p(BOX, Vector3(0, -.04, 0), Vector3(.12, .12, z), "7fc4ff"), p(BOX, Vector3(0, -.25, 0), Vector3(.2, .035, z), "cfe9ff"), p(BOX, Vector3(0, -.36, 0), Vector3(.28, .035, z), "cfe9ff")],
		kabuk = [p(EL, Vector3(0, .1, 0), Vector3(.33, .27, z), "4fae6a"), p(CONE, Vector3(0, -.2, 0), Vector3(.33, .26, z), "4fae6a", {rot=Vector3(180, 0, 0)}), p(BOX, Vector3(0, -.02, -.05), Vector3(.03, .33, .05), "c9f2b8", {over=true}), p(BOX, Vector3(0, .08, -.05), Vector3(.3, .03, .05), "c9f2b8", {over=true})],
		goru = [p(EL, Vector3(0, 0, 0), Vector3(.42, .23, z), "fff3d0"), p(EL, Vector3(0, 0, -.05), Vector3(.17, .17, .06), "f2a633"), p(EL, Vector3(0, 0, -.09), Vector3(.08, .08, .06), "1c1a1f"), p(BOX, Vector3(.05, .06, -.14), Vector3(.025, .025, .03), "ffffff")],
		siper = [p(BOX, Vector3(0, .1, -.05), Vector3(.4, .045, .05), "e8c98a"), p(BOX, Vector3(0, -.18, -.05), Vector3(.4, .045, .05), "e8c98a")],
		sis = [p(EL, Vector3(-.2, -.06, 0), Vector3(.2, .17, z), "cfe08a"), p(EL, Vector3(.21, -.08, 0), Vector3(.19, .15, z), "cfe08a"), p(EL, Vector3(0, .08, 0), Vector3(.24, .22, z), "dcec9c"), p(BOX, Vector3(0, -.17, 0), Vector3(.3, .06, z), "cfe08a")],
		ofke = [p(EL, Vector3(0, -.13, 0), Vector3(.26, .25, z), "e5562a"), p(CONE, Vector3(.02, .2, 0), Vector3(.2, .26, z), "e5562a"), p(CONE, Vector3(-.19, .06, 0), Vector3(.09, .2, z), "e5562a"), p(EL, Vector3(.0, -.2, -.05), Vector3(.14, .15, .06), "ffc94a"), p(CONE, Vector3(.0, -.03, -.05), Vector3(.1, .15, .06), "ffc94a")],
	}
	for i in 3:
		I.atilma += [p(BOX, Vector3(-.24 + i * .24, .13, 0), Vector3(.055, .2, z), ["c96a22", "e8842b", "ffb45a"][i], {rot=Vector3(0, 0, 45)}), p(BOX, Vector3(-.24 + i * .24, -.13, 0), Vector3(.055, .2, z), ["c96a22", "e8842b", "ffb45a"][i], {rot=Vector3(0, 0, -45)})]
	for i in 5:
		var pr := [p(BOX, Vector3(-.32 + i * .16, -.05, 0), Vector3(.068, .3, .05), "9a6636", {pat="damar"}), p(CONE, Vector3(-.32 + i * .16, .3, 0), Vector3(.07, .07, .05), "d2a870")]
		I.siper = pr + I.siper
	for k in I:
		sv("y_" + k, I[k], .032, {soft=.35})


# --------------------------------------------------------------- dünya eşyası ---

func _props() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var greens := ["5f9a3c", "4f8a36", "72ad46", "3f7a34"]
	var autumn := ["d9822b", "c9631f", "e8a53a", "b84f22"]
	var pine := ["2f6b4a", "275c42", "3a7a52", "346f45"]
	for lod in 3:
		var s: String = ["", "_u", "_c"][lod]
		var v: float = [0.15, 0.32, 0.5][lod]
		for k in 3:
			rng.seed = 100 + k
			var pal: Array = greens if k < 2 else autumn
			var pr := [p(CYL, Vector3(0, 1.3, 0), Vector3(.24, 1.5, .24), "6b4a30", {pat="damar"}), p(EL, Vector3(0, .1, 0), Vector3(.45, .3, .45), "5f4229")]
			pr += [p(BOX, Vector3(.35, 2.5, 0), Vector3(.1, .6, .1), "6b4a30", {rot=Vector3(0, 0, -40)})]
			pr += [p(EL, Vector3(0, 4.0, 0), Vector3(1.6, 1.35, 1.6), pal[0], {pal=pal, rag=.22})]
			for i in 6:
				var a := TAU * i / 6.0 + rng.randf() * .6
				var r := rng.randf_range(.9, 1.35)
				pr += [p(EL, Vector3(cos(a) * r, 3.3 + rng.randf() * 1.5, sin(a) * r), Vector3.ONE * rng.randf_range(.75, 1.1), pal[1], {pal=pal, rag=.25})]
			sv("agac%d%s" % [k, s], pr, v, {jit=.09, soft=.72, top=[pal[2], pal[2], pal[0]], top_p=.6, top_min=2.2})
		for k in 2:
			rng.seed = 300 + k
			var H := 6.6 + k * 1.6
			var pr := [p(CYL, Vector3(0, .9, 0), Vector3(.2, 1.0, .2), "5a4030", {pat="damar"})]
			for i in 5:
				var t := i / 4.0
				pr += [p(CONE, Vector3(0, lerpf(1.9, H - .7, t), 0), Vector3(lerpf(1.75, .6, t), lerpf(1.1, .8, t), lerpf(1.75, .6, t)), pine[0], {pal=pine, rag=.3})]
			sv("cam%d%s" % [k, s], pr, v, {jit=.08, soft=.55, top=["4f9466", "459060"], top_p=.45})
	for k in 3:
		rng.seed = 500 + k
		var R := [1.0, 1.5, 2.3][k] as float
		var pr := []
		for i in 5 + k:
			pr += [p(BOX, Vector3(rng.randf_range(-.45, .45) * R, rng.randf_range(.1, .5) * R, rng.randf_range(-.45, .45) * R), Vector3(rng.randf_range(.35, .6), rng.randf_range(.35, .62), rng.randf_range(.35, .6)) * R, "8b9096", {r=.18 * R, rot=Vector3(rng.randf_range(-20, 20), rng.randf_range(0, 90), rng.randf_range(-20, 20)), pal=["8b9096", "7d838b", "979ca0"]})]
		sv("kaya%d" % k, pr, .09 if k < 2 else .13, {jit=.06, soft=.35, top=["6f9a4a", "86a85a", "8b9096"], top_p=.7})
	for k in 2:
		rng.seed = 600 + k
		var pr := []
		for i in 5:
			pr += [p(EL, Vector3(rng.randf_range(-.6, .6), .35 + rng.randf() * .25, rng.randf_range(-.6, .6)), Vector3.ONE * rng.randf_range(.4, .6), "5f9a3c", {pal=greens if k == 0 else ["6d9a3c", "8aae45", "c9a23a"], rag=.3})]
		sv("cali%d" % k, pr, .1, {jit=.1, soft=.7})
	# sandık
	var w := "a8743f"
	var wd := "7d5229"
	var cr := [p(BOX, Vector3(0, .55, 0), Vector3(.5, .5, .5), w, {pat="damar"})]
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			cr += [p(BOX, Vector3(.5 * sx, .55, .5 * sz), Vector3(.07, .55, .07), wd)]
			cr += [p(BOX, Vector3(0, .55 + .49 * sz, .5 * sx), Vector3(.55, .07, .07), wd), p(BOX, Vector3(.5 * sx, .55 + .49 * sz, 0), Vector3(.07, .07, .55), wd)]
		cr += [p(BOX, Vector3(0, .55, .51 * sx), Vector3(.62, .06, .035), wd, {rot=Vector3(0, 0, 45)}), p(BOX, Vector3(.51 * sx, .55, 0), Vector3(.035, .06, .62), wd, {rot=Vector3(45, 0, 0)})]
	sv("sandik", cr, .045, {soft=.2})
	sv("varil", [p(CYL, Vector3(0, .5, 0), Vector3(.34, .5, .34), "3f7d8a"), p(CYL, Vector3(0, .5, 0), Vector3(.37, .035, .37), "2f5f6a"), p(CYL, Vector3(0, .97, 0), Vector3(.37, .035, .37), "2f5f6a"), p(CYL, Vector3(0, .05, 0), Vector3(.37, .035, .37), "2f5f6a"), p(CYL, Vector3(0, .75, 0), Vector3(.345, .09, .345), "e8c23a"), p(CYL, Vector3(0, 1.0, 0), Vector3(.29, .03, .29), "2a5058", {cut=true})], .045, {soft=.5})
	sv("saman", [p(CYL, Vector3(0, .75, 0), Vector3(.75, .75, .75), "e0b84a", {rot=Vector3(0, 0, 90), pal=["e0b84a", "d2a63c", "ecc968"], rag=.06}), p(CYL, Vector3(-.35, .75, 0), Vector3(.77, .04, .77), "a8743f", {rot=Vector3(0, 0, 90)}), p(CYL, Vector3(.35, .75, 0), Vector3(.77, .04, .77), "a8743f", {rot=Vector3(0, 0, 90)})], .07, {soft=.6, jit=.1})
	var sb := []
	for row in 3:
		var cnt := 4 if row % 2 == 0 else 3
		for i in cnt:
			sb += [p(EL, Vector3((i - (cnt - 1) * .5) * .58, .17 + row * .29, 0), Vector3(.32, .18, .26), "c7b185", {pal=["c7b185", "bda678", "d2bd92"]})]
	sv("kumtorba", sb, .05, {soft=.65})
	sv("kutuk", [p(CYL, Vector3(0, .42, 0), Vector3(.42, 1.7, .42), "6b4a30", {rot=Vector3(0, 0, 90), pat="damar"}), p(CYL, Vector3(-1.68, .42, 0), Vector3(.36, .05, .36), "d2a870", {rot=Vector3(0, 0, 90)}), p(CYL, Vector3(1.68, .42, 0), Vector3(.36, .05, .36), "d2a870", {rot=Vector3(0, 0, 90)}), p(BOX, Vector3(.5, .85, .1), Vector3(.1, .25, .1), "6b4a30")], .07, {top=["6f9a4a", "7fa652", "6b4a30"], top_p=.5})
	# çantalar
	var B := "7a6a42"
	sv("canta", ([
		p(BOX, Vector3(0, .3, 0), Vector3(.3, .3, .2), B, {r=.12}), p(BOX, Vector3(0, .52, -.02), Vector3(.31, .1, .22), "8d7b4e", {r=.08}),
		p(BOX, Vector3(0, .2, -.21), Vector3(.19, .13, .07), "8d7b4e", {r=.05}), p(BOX, Vector3(0, .29, -.27), Vector3(.17, .02, .03), "4f4429"),
		p(CYL, Vector3(0, .68, .02), Vector3(.09, .3, .09), "4f7a86", {rot=Vector3(0, 0, 90)})]
		+ mir(p(BOX, Vector3(.17, .4, -.2), Vector3(.03, .2, .05), "4f4429")) + mir(p(BOX, Vector3(.17, .33, -.25), Vector3(.035, .025, .03), "d8b25a"))), .035)
	sv("canta_altin", ([
		p(BOX, Vector3(0, .42, 0), Vector3(.55, .4, .36), "f2a633", {r=.16}), p(BOX, Vector3(0, .8, 0), Vector3(.52, .05, .05), "8a4a1a"),
		p(BOX, Vector3(0, .4, -.37), Vector3(.26, .19, .06), "ffc75a", {r=.05}), p(BOX, Vector3(0, .42, -.44), Vector3(.1, .1, .03), "fff3da"), p(BOX, Vector3(0, .42, -.46), Vector3(.03, .08, .02), "e5484d"), p(BOX, Vector3(0, .42, -.46), Vector3(.08, .03, .02), "e5484d")]
		+ mir(p(BOX, Vector3(.36, .42, 0), Vector3(.05, .42, .38), "8a4a1a", {r=.1})) + mir(p(BOX, Vector3(.36, .55, -.38), Vector3(.06, .05, .03), "fff3da"))
		+ mir(p(EL, Vector3(.56, .42, 0), Vector3(.05, .25, .25), "c97f1f"))), .04)
	# eşya
	sv("masa", [p(BOX, Vector3(0, .78, 0), Vector3(.75, .05, .42), "a8743f", {pat="damar"})] + mir(p(BOX, Vector3(.64, .38, -.32), Vector3(.05, .38, .05), "7d5229")) + mir(p(BOX, Vector3(.64, .38, .32), Vector3(.05, .38, .05), "7d5229")) + [p(CYL, Vector3(.3, .9, .1), Vector3(.07, .08, .07), "e5e0d0"), p(BOX, Vector3(-.3, .85, 0), Vector3(.16, .03, .12), "c8433a")], .04)
	var raf := [p(BOX, Vector3(0, .95, .17), Vector3(.6, .95, .03), "7d5229", {pat="damar"})] + mir(p(BOX, Vector3(.58, .95, 0), Vector3(.035, .95, .2), "8f6033"))
	var bc := ["c8433a", "4f8fcf", "f2a633", "4f9a5b", "9b6fc4", "e9e2d0"]
	for r in 4:
		raf += [p(BOX, Vector3(0, .08 + r * .58, 0), Vector3(.58, .03, .2), "a8743f")]
		if r < 3:
			for i in 7:
				if _h(i, r, 3) < .8:
					raf += [p(BOX, Vector3(-.45 + i * .15, .08 + r * .58 + .2, .03), Vector3(.05, .13 + _h(i, r, 9) * .07, .11), bc[int(_h(i, r, 1) * 6) % 6])]
	sv("raf", raf, .04)
	sv("yatak", [p(BOX, Vector3(0, .25, 0), Vector3(.5, .12, 1.0), "7d5229"), p(BOX, Vector3(0, .42, 0), Vector3(.47, .1, .95), "e9e2d0", {r=.05}), p(BOX, Vector3(0, .45, .25), Vector3(.49, .1, .68), "4f8fcf", {r=.05, pat="ekose"}), p(BOX, Vector3(0, .57, -.7), Vector3(.32, .07, .17), "ffffff", {r=.05}), p(BOX, Vector3(0, .5, -.98), Vector3(.5, .45, .05), "7d5229")], .045)
	_cit()
	# kunduzun siperi
	var ts := []
	for i in 9:
		ts += [p(CYL, Vector3(-1.2 + i * .3, .72 + _h(i, 1, 1) * .12, 0), Vector3(.16, .8 + _h(i, 1, 1) * .12, .16), "8f6033", {pat="damar"}), p(CONE, Vector3(-1.2 + i * .3, 1.66 + _h(i, 1, 1) * .24, 0), Vector3(.16, .14, .16), "d2a870")]
	ts += [p(BOX, Vector3(0, 1.05, .17), Vector3(1.35, .06, .05), "d8c48a"), p(BOX, Vector3(0, .45, .17), Vector3(1.35, .06, .05), "d8c48a")]
	sv("tsiper", ts, .055, {soft=.5})
	# paraşüt: beyaz ve gri dilimler, oyunda karakter rengiyle boyanır
	var par := [p(EL, Vector3(0, 0, 0), Vector3(1.9, 1.0, 1.35), "ffffff"), p(EL, Vector3(0, -.13, 0), Vector3(1.82, .97, 1.27), "ffffff", {cut=true}), p(BOX, Vector3(0, -.75, 0), Vector3(2.0, .7, 1.5), "ffffff", {cut=true})]
	for i in 5:
		par += [p(BOX, Vector3(-1.52 + i * .76, .5, 0), Vector3(.19, .6, 1.5), "8c8c8c", {over=true})]
	sv("parasut", par, .085, {soft=.7, jit=.03})
	# menü yazısı
	var F := {K=["#..#", "#.#.", "##..", "#.#.", "#..#"], A=[".##.", "#..#", "####", "#..#", "#..#"], P=["###.", "#..#", "###.", "#...", "#..."], N=["#..#", "##.#", "#.##", "#..#", "#..#"]}
	var tx := []
	var ox := 0.0
	for ch in "KAPAN":
		for r in 5:
			for c in 4:
				if F[ch][r][c] == "#":
					tx += [p(BOX, Vector3(ox + c * .2, (4 - r) * .2, 0), Vector3(.105, .105, .13), "f2a633" if ch != "P" else "e5484d")]
		ox += 1.0
	for q in tx:
		q.c.x -= 2.3
	sv("logo", tx, .035, {soft=.25, top=["ffd98a", "fff0c8"], top_p=.9})


# -------------------------------------------------------------------- dokular ---

const TS := 128

func _tn(x: float, y: float, cells: int, s: int) -> float:
	var fx := x / TS * cells
	var fy := y / TS * cells
	var ix := int(floor(fx))
	var iy := int(floor(fy))
	var tx := smoothstep(0.0, 1.0, fx - ix)
	var ty := smoothstep(0.0, 1.0, fy - iy)
	var a := _h(posmod(ix, cells), posmod(iy, cells), s)
	var b := _h(posmod(ix + 1, cells), posmod(iy, cells), s)
	var c := _h(posmod(ix, cells), posmod(iy + 1, cells), s)
	var d := _h(posmod(ix + 1, cells), posmod(iy + 1, cells), s)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)


func _pal(cols: Array, t: float) -> Color:
	return Color(cols[clampi(int(t * cols.size()), 0, cols.size() - 1)])


func _tex(name: String, f: Callable) -> void:
	var im := Image.create(TS, TS, false, Image.FORMAT_RGB8)
	for y in TS:
		for x in TS:
			im.set_pixel(x, y, f.call(x, y))
	im.generate_mipmaps()
	ResourceSaver.save(im, OUT + "textures/" + name + ".res", ResourceSaver.FLAG_COMPRESS)
	print("  doku ", name)


func _textures() -> void:
	_tex("cimen", func(x: int, y: int) -> Color:
		var n := _tn(x, y, 6, 1) * .45 + _tn(x, y, 18, 2) * .35 + _h(x, y, 3) * .2
		# ot sapları: birkaç piksellik dik çizgiler
		var b := _h(x, (y + int(_h(x, 0, 8) * 40)) / 5, 4)
		if b > .86:
			n += .22
		elif b < .1:
			n -= .18
		if _h(x / 2, y / 2, 11) > .9985:
			return Color("f3ead2")
		return _pal(["48753a", "517f3f", "5b8a45", "65954b", "71a154", "80ac60"], n))
	_tex("toprak", func(x: int, y: int) -> Color:
		var n := _tn(x, y, 5, 21) * .5 + _tn(x, y, 20, 22) * .3 + _h(x, y, 23) * .2
		var tas := _h(x / 3, y / 2, 24)
		if tas > .985:
			return _pal(["a08a6c", "b09a7a"], _h(x, y, 5))
		return _pal(["86603f", "936b47", "a0774f", "ac8359", "b88f64"], n))
	_tex("kum", func(x: int, y: int) -> Color:
		var n := (_tn(x, y, 4, 31) * .4 + _tn(x, y, 22, 32) * .3 + _h(x, y, 33) * .3) + sin((y + _tn(x, y, 5, 34) * 26.0) * TAU / 16.0) * .1
		return _pal(["cdb27c", "d6bc86", "dfc692", "e6cf9d", "eed9ab"], n))
	_tex("kaya", func(x: int, y: int) -> Color:
		var n := _tn(x, y, 4, 41) * .5 + _tn(x, y, 12, 42) * .3 + _h(x / 2, y / 2, 43) * .2
		var cr := absf(_tn(x, y, 7, 44) - .5)
		if cr < .012 and _tn(x, y, 9, 45) > .5:
			n -= .28
		return _pal(["655f5a", "746d66", "827b73", "908880", "9d958c", "aaa298"], n))
	_tex("siva", func(x: int, y: int) -> Color:
		var n := _tn(x, y, 5, 51) * .5 + _tn(x, y, 24, 52) * .2 + _h(x, y, 53) * .3
		if _h(x / 4, y / 3, 54) > .985:
			return Color("cfc6b3")
		return _pal(["ddd5c4", "e5decf", "ece6d8", "f2ede1"], n))
	_tex("tas", func(x: int, y: int) -> Color:
		var row := y / 16
		var xx := (x + (row % 2) * 16) % TS
		var bx := xx / 32
		var lx := xx % 32
		var ly := y % 16
		if lx < 2 or ly < 2:
			return _pal(["5c5348", "675e52"], _h(x, y, 1))
		var t := _h(bx, row, 61) * .55 + _h(x, y, 62) * .2 + .12
		if ly == 2 or lx == 2:
			t += .22
		if ly == 15 or lx == 31:
			t -= .2
		return _pal(["8d7f6c", "9b8c77", "a89983", "b5a68f", "c3b59e"], t))
	_tex("tahta", func(x: int, y: int) -> Color:
		var b := y / 16
		var ly := y % 16
		if ly == 0:
			return Color("4a3120")
		var seam := int(_h(b, 7, 71) * 8.0) * 16
		if x == seam:
			return Color("56391f")
		var t := _h(b, 1, 72) * .4 + _tn(x, y * 6 % TS, 5, 73) * .35 + _h(x / 6, y, 74) * .25
		if ly == 1:
			t += .25
		if (x - seam + TS) % TS in [3, 4] and ly in [4, 11]:
			return Color("3d2a1c")
		return _pal(["7d5530", "8b6038", "996b40", "a7784a", "b58656"], t))
	_tex("kiremit", func(x: int, y: int) -> Color:
		var row := y / 16
		var xx := (x + (row % 2) * 8) % TS
		var lx := xx % 16
		var ly := y % 16
		var t := _h(xx / 16, row, 81) * .5 + _h(x, y, 82) * .16 + .15
		var edge := absf(lx - 7.5) / 8.0
		if ly > 11 and edge > .5 + (15 - ly) * .12:
			return Color("5a231c")
		if ly == 0:
			return Color("5f261e")
		t += (.3 if lx in [5, 6, 7] else 0.0) - (.25 if lx in [0, 15] else 0.0) + (.12 if ly > 9 else 0.0)
		return _pal(["8a3428", "9c3d2e", "ae4836", "c0543f", "d0654c"], t))
	_tex("zemin", func(x: int, y: int) -> Color:
		var b := x / 16
		if x % 16 == 0:
			return Color("3d2919")
		if (y + int(_h(b, 2, 91) * 8.0) * 16) % 64 == 0:
			return Color("452e1c")
		var t := _h(b, (y + int(_h(b, 2, 91) * 8.0) * 16) / 64, 92) * .4 + _h(x, y / 7, 93) * .35 + _h(x, y, 94) * .15
		return _pal(["6b472a", "775031", "845a38", "916540"], t))


# --------------------------------------------------------------------- sesler ---

const SR := 22050
var _lp := 0.0
var _lp2 := 0.0


func _snd(name: String, dur: float, f: Callable, gain: float = 0.8, loop: bool = false) -> void:
	seed(hash(name))
	var n := int(dur * SR)
	var s := PackedFloat32Array()
	s.resize(n)
	_lp = 0.0
	_lp2 = 0.0
	var peak := 0.001
	for i in n:
		s[i] = f.call(float(i) / SR)
		peak = maxf(peak, absf(s[i]))
	var by := PackedByteArray()
	by.resize(n * 2)
	for i in n:
		var x := s[i] / peak * gain
		if not loop:
			x *= minf(1.0, float(n - i) / 200.0)
		by.encode_s16(i * 2, int(clampf(x, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SR
	w.data = by
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = n
	ResourceSaver.save(w, OUT + "sounds/" + name + ".res", ResourceSaver.FLAG_COMPRESS)
	print("  ses ", name)


func _n() -> float:
	return randf() * 2.0 - 1.0


func _low(x: float, k: float) -> float:
	_lp += (x - _lp) * k
	return _lp


func _low2(x: float, k: float) -> float:
	_lp2 += (x - _lp2) * k
	return _lp2


func _shot(t: float, crack: float, body: float, f0: float, f1: float, bright: float) -> float:
	var a := _n() * exp(-t * crack) * 1.0
	var b := _low(_n(), bright) * exp(-t * body) * 2.2
	var ph := TAU * (f1 * t + (f0 - f1) * (1.0 - exp(-t * 30.0)) / 30.0)
	var c := sin(ph) * exp(-t * body * 1.2) * 1.5
	var x := a + b + c
	return x / (1.0 + absf(x) * .6)


func _sounds() -> void:
	_snd("s_tabanca", .32, func(t: float) -> float: return _shot(t, 60, 17, 420, 110, .45))
	_snd("s_altipatlar", .6, func(t: float) -> float: return _shot(t, 40, 9, 360, 70, .35))
	_snd("s_makineli", .2, func(t: float) -> float: return _shot(t, 80, 26, 500, 150, .55))
	_snd("s_pompali", .75, func(t: float) -> float: return _shot(t, 28, 8, 300, 55, .28) + (_n() * .5 if t > .42 and t < .445 or t > .53 and t < .55 else 0.0))
	_snd("s_tufek", .34, func(t: float) -> float: return _shot(t, 55, 15, 380, 90, .5))
	_snd("s_sniper", 1.3, func(t: float) -> float: return _shot(t, 30, 4.5, 460, 48, .3) + (_n() * .3 if t > .7 and t < .72 or t > .84 and t < .86 else 0.0))
	_snd("s_bicak", .22, func(t: float) -> float: return _low(_n(), .15 + t * 2.0) * sin(PI * minf(t / .2, 1.0)), .5)
	_snd("patlama", 1.6, func(t: float) -> float: return _shot(t, 12, 3.2, 180, 32, .12) + _low2(_n(), .05) * exp(-t * 2.5) * 3.0, .95)
	_snd("cam", .5, func(t: float) -> float: return (_n() * .4 + sin(TAU * 3100 * t) * .4 + sin(TAU * 4370 * t) * .3) * exp(-t * 13.0), .6)
	_snd("alev", 1.6, func(t: float) -> float: return _low(_n(), .08) * 1.5 + (_n() * .7 if randf() < .012 else 0.0), .5, true)
	_snd("sis", 1.4, func(t: float) -> float: return (_n() - _low(_n(), .4)) * minf(t * 12.0, 1.0) * exp(-t * 2.4), .35)
	for k in 3:
		_snd("adim%d" % k, .13, func(t: float) -> float: return _low(_n(), .16 + k * .05) * exp(-t * 34.0) + sin(TAU * (85 + k * 14) * t) * exp(-t * 45.0) * .5, .6)
	_snd("zipla", .16, func(t: float) -> float: return _low(_n(), .2) * exp(-t * 20.0) + sin(TAU * (160 + t * 900) * t) * exp(-t * 18.0) * .4, .4)
	_snd("inis", .25, func(t: float) -> float: return _low(_n(), .12) * exp(-t * 17.0) * 1.5 + sin(TAU * 62 * t) * exp(-t * 16.0), .7)
	_snd("isabet", .08, func(t: float) -> float: return (sin(TAU * 1250 * t) + _n() * .4) * exp(-t * 55.0), .55)
	_snd("kafa", .24, func(t: float) -> float: return (sin(TAU * 1760 * t) + sin(TAU * 2637 * t) * .6) * exp(-t * 18.0), .55)
	_snd("oldurme", .4, func(t: float) -> float: return (sin(TAU * (660 if t < .1 else 990) * t) + sin(TAU * (1320 if t < .1 else 1980) * t) * .3) * exp(-fmod(t, .1) * 6.0) * exp(-maxf(t - .1, 0.0) * 9.0), .5)
	_snd("can_yandi", .25, func(t: float) -> float: return _low(_n(), .1) * exp(-t * 15.0) * 1.6 + sin(TAU * (190 - t * 330) * t) * exp(-t * 13.0), .75)
	_snd("doldur", .5, func(t: float) -> float: return (_n() * exp(-t * 90.0) + (_n() * exp(-(t - .28) * 70.0) if t > .28 else 0.0) + (sin(TAU * 700 * t) * exp(-(t - .28) * 60.0) * .5 if t > .28 else 0.0)), .45)
	_snd("s_yay", .3, func(t: float) -> float: return sin(TAU * (190 + 60 * exp(-t * 30.0)) * t) * exp(-t * 16.0) + _low(_n(), .3) * exp(-t * 22.0), .55)
	_snd("viz", .16, func(t: float) -> float: return _low(_n(), .5) * sin(PI * t / .16) + sin(TAU * (2300 - 7000 * t) * t) * .25 * sin(PI * t / .16), .4)
	_snd("bos", .06, func(t: float) -> float: return (_n() * .5 + sin(TAU * 1900 * t)) * exp(-t * 95.0), .35)
	_snd("fermuar", .55, func(t: float) -> float: return _n() * (.4 + .6 * absf(sin(TAU * 38.0 * t))) * sin(PI * t / .55) * .6, .4)
	_snd("al", .3, func(t: float) -> float: return (sin(TAU * (523 if t < .07 else (784 if t < .14 else 1046)) * t)) * exp(-fmod(t, .07) * 5.0) * exp(-maxf(t - .14, 0.0) * 14.0), .4)
	_snd("yaris_iyi", .14, func(t: float) -> float: return (sin(TAU * 880 * t) + sin(TAU * 1320 * t) * .5) * exp(-t * 22.0), .45)
	_snd("yaris_kotu", .2, func(t: float) -> float: return signf(sin(TAU * 130 * t)) * exp(-t * 16.0), .3)
	_snd("dusus", 1.4, func(t: float) -> float: return sin(TAU * (900 - 330 * t) * t) * .5 * sin(PI * t / 1.4), .35)
	_snd("uyari", .8, func(t: float) -> float: return (sin(TAU * 392 * t) + sin(TAU * 523 * t) * .6) * (1.0 if fmod(t, .4) < .28 else 0.0) * exp(-fmod(t, .4) * 5.0), .4)
	_snd("parasut", .6, func(t: float) -> float: return _low(_n(), .1 + .25 * exp(-t * 8.0)) * exp(-t * 6.0) * 2.0, .7)
	_snd("atilma", .4, func(t: float) -> float: return _low(_n(), .08 + .5 * sin(PI * t / .4)) * sin(PI * t / .4), .6)
	_snd("sifa", .9, func(t: float) -> float: return (sin(TAU * 523 * t) + sin(TAU * 659 * t) * step_(t, .12) + sin(TAU * 784 * t) * step_(t, .24)) * exp(-t * 3.5) * .4, .45)
	_snd("buyu", .7, func(t: float) -> float: return sin(TAU * (500 + 600 * sin(t * 26.0) * .1 + t * 700) * t) * sin(PI * t / .7), .35)
	_snd("kabuk", .35, func(t: float) -> float: return (sin(TAU * 220 * t) + sin(TAU * 331 * t) * .7 + _n() * .3) * exp(-t * 13.0), .6)
	_snd("tahta", .3, func(t: float) -> float: return (_low(_n(), .3) + sin(TAU * 240 * t) * .8) * exp(-t * 20.0) + (_low2(_n(), .3) * exp(-(t - .13) * 28.0) if t > .13 else 0.0), .7)
	_snd("ofke", .8, func(t: float) -> float: return _low(signf(sin(TAU * (75 + 25 * sin(t * 22.0)) * t)), .12) * sin(PI * t / .8), .7)
	_snd("tik", .05, func(t: float) -> float: return sin(TAU * 1050 * t) * exp(-t * 80.0), .3)
	_snd("kazandin", 1.9, func(t: float) -> float:
		var i := mini(int(t / .16), 5)
		var fr: float = [523.0, 659.0, 784.0, 659.0, 784.0, 1046.0][i]
		var lt := t - i * .16
		return (sin(TAU * fr * t) + signf(sin(TAU * fr * .5 * t)) * .25) * exp(-lt * (6.0 if i < 5 else 2.4)), .5)
	_snd("ruzgar", 3.0, func(t: float) -> float:
		var x := _low(_n(), .06)
		return _low2(x, .3) * (1.0 + .35 * sin(TAU * t / 3.0)), .55, true)


func step_(t: float, a: float) -> float:
	return 1.0 if t > a else 0.0


func _cit() -> void:
	sv("cit", [p(BOX, Vector3(-.9, .55, 0), Vector3(.07, .55, .07), "8f6033", {pat="damar"}), p(BOX, Vector3(.9, .55, 0), Vector3(.07, .55, .07), "8f6033", {pat="damar"}), p(BOX, Vector3(0, .85, 0), Vector3(1.0, .07, .04), "a8743f"), p(BOX, Vector3(0, .45, 0), Vector3(1.0, .07, .04), "a8743f")], .05, {soft=.2})
