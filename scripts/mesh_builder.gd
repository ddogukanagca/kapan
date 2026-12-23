extends RefCounted
## Kutu ve yüzeylerden dokulu mesh toplar. UV metre cinsindendir.

const A := preload("res://scripts/assets.gd")

var V := PackedVector3Array()
var N := PackedVector3Array()
var U := PackedVector2Array()
var U2 := PackedVector2Array()
var C := PackedColorArray()
var I := PackedInt32Array()


func poly(m: String, col: Color, pts: PackedVector3Array, n: Vector3, uvs: PackedVector2Array) -> void:
	var b := V.size()
	var layer := Vector2(A.BLOK.find(m), 0)
	var flip := n.dot((pts[0] - pts[2]).cross(pts[0] - pts[1])) < 0.0
	V.append_array(pts)
	U.append_array(uvs)
	for k in pts.size():
		N.append(n)
		U2.append(layer)
		C.append(col)
	for k in range(1, pts.size() - 1):
		if flip:
			I.append_array([b, b + k + 1, b + k])
		else:
			I.append_array([b, b + k, b + k + 1])


func box(xf: Transform3D, c: Vector3, size: Vector3, m: String, col: Color = Color.WHITE) -> void:
	var h := size * 0.5
	for ax in 3:
		var u := (ax + 1) % 3
		var w := (ax + 2) % 3
		for sg in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[ax] = sg
			var pts := PackedVector3Array()
			var uvs := PackedVector2Array()
			for q in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				var o := Vector3.ZERO
				o[ax] = h[ax] * sg
				o[u] = h[u] * q[0]
				o[w] = h[w] * q[1]
				var l: Vector3 = c + o
				pts.append(xf * l)
				match ax:
					0: uvs.append(Vector2(l.z, -l.y))
					1: uvs.append(Vector2(l.x, l.z))
					2: uvs.append(Vector2(l.x, -l.y))
			poly(m, col, pts, (xf.basis * n).normalized(), uvs)


func build() -> MeshInstance3D:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = V
	a[Mesh.ARRAY_NORMAL] = N
	a[Mesh.ARRAY_TEX_UV] = U
	a[Mesh.ARRAY_TEX_UV2] = U2
	a[Mesh.ARRAY_COLOR] = C
	a[Mesh.ARRAY_INDEX] = I
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = A.mat("blok_dizi")
	return mi
