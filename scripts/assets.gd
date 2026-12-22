extends RefCounted
## Model, doku ve malzemeleri bir kez yükler, sonra önbellekten verir.

## Doku dizisindeki sıra. İlk beşi yapı, son dördü zemin (ana.gdshader bu sırayı bilir).
const BLOK := ["siva", "tas", "tahta", "kiremit", "zemin", "cimen", "toprak", "kum", "kaya"]
const KATI := {voksel = 0, agac = 0, karakter = 1, blok_dizi = 2, arazi = 3, arazi_harita = 4, cim = 5, uzak = 0}
const SAYDAM := {su = 0, alan = 1, pus = 2, halka = 3}

static var _m := {}
static var _mat := {}
static var _dizi: Texture2DArray


static func mesh(n: String) -> ArrayMesh:
	if not _m.has(n):
		_m[n] = load("res://assets/models/%s.res" % n)
	return _m[n]


static func _textures() -> Texture2DArray:
	if _dizi == null:
		var ims: Array[Image] = []
		for t in BLOK:
			ims.append(load("res://assets/textures/%s.res" % t))
		_dizi = Texture2DArray.new()
		_dizi.create_from_images(ims)
	return _dizi


static func mat(n: String) -> ShaderMaterial:
	if _mat.has(n):
		return _mat[n]
	var m := ShaderMaterial.new()
	if KATI.has(n):
		m.shader = load("res://shaders/ana.gdshader")
		m.set_shader_parameter("tur", KATI[n])
		m.set_shader_parameter("dokular", _textures())
		if n == "agac":
			m.set_shader_parameter("ruzgar", 0.022)
		elif n == "uzak":
			# uzaktaki birleşik model: rüzgâr yok denecek kadar az, yaprak tonu yakındakiyle aynı
			m.set_shader_parameter("ruzgar", 0.00001)
	elif SAYDAM.has(n):
		m.shader = load("res://shaders/saydam.gdshader")
		m.set_shader_parameter("tur", SAYDAM[n])
	else:
		m.shader = load("res://shaders/%s.gdshader" % n)
	_mat[n] = m
	return m


## Parçacık ve efekt rengi. emit: kendi ışığı. saydam/topla: saydam gölgelendiriciye gider.
static func color(c: Color, emit: float = 0.0, topla: bool = false) -> ShaderMaterial:
	var k := "%s %.2f %s" % [c.to_html(), emit, topla]
	if not _mat.has(k):
		_mat[k] = color_new(c, emit, topla)
	return _mat[k]


static func color_new(c: Color, emit: float = 0.0, topla: bool = false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	if c.a < 1.0 or topla:
		m.shader = load("res://shaders/saydam.gdshader")
		m.set_shader_parameter("tur", 5 if topla else 4)
		m.set_shader_parameter("renk", Color(c * maxf(emit, 1.0), c.a))
	else:
		m.shader = load("res://shaders/ana.gdshader")
		m.set_shader_parameter("tur", 6)
		m.set_shader_parameter("dokular", _textures())
		m.set_shader_parameter("renk", c)
		m.set_shader_parameter("isik", emit)
	return m


static func inst(n: String, material: String = "voksel") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh(n)
	mi.material_override = mat(material)
	return mi
