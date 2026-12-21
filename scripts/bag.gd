extends Node3D
## Yerdeki çanta. Tür: 0 sıradan, 1 altın (yarışlı), 2 düşen oyuncunun çantası, 3 yere bırakılan silah.

const A := preload("res://scripts/assets.gd")
const Db := preload("res://scripts/db.gd")

var id := 0
var kind := 0
var items: Array = []            # yalnızca sunucuda dolu
var item_hint := ""              # tür 3: silahın kaydı
var ch := -1                     # tür 4: hangi karakterin çantası
var ground := Vector3.ZERO
var fall_t := 0.0                # gökten iniş için kalan süre
var progress := {}               # sunucu: oyuncu -> 0..1
var _m: MeshInstance3D
var _beam: MeshInstance3D
var _chute: MeshInstance3D
var _t := randf() * 5.0
var _spark := 0.0
var fx: Node3D


func setup(fx_: Node3D, id_: int, pos: Vector3, kind_: int, hint: String, falling: bool) -> void:
	fx = fx_
	id = id_
	kind = kind_
	item_hint = hint
	ground = pos
	position = pos
	if kind == 3:
		_m = A.inst("w_" + hint.split(":")[1])
		_m.position.y = 0.55
		_m.scale = Vector3.ONE * 1.35
	else:
		_m = A.inst("canta_altin" if kind == 1 else "canta", "karakter")
		if kind == 2:
			_m.set_instance_shader_parameter("boya", Color("ff9d8c"))
		_m.rotation.y = randf() * TAU
	add_child(_m)
	var col := Ayar.C_GOLD if kind == 1 else (Color("ff7a6a") if kind == 2 else Color("bfe6d8"))
	_beam = fx.beam(col, 70.0 if kind == 1 else 3.2, 0.55 if kind == 1 else 0.3)
	add_child(_beam)
	if falling:
		fall_t = 8.0
		_chute = A.inst("parasut", "karakter")
		_chute.position.y = 3.4
		_chute.scale = Vector3.ONE * 0.9
		_chute.set_instance_shader_parameter("boya", Ayar.C_GOLD)
		add_child(_chute)


## Seçim adasındaki karakter çantası.
func set_kit(c: int, its: Array) -> void:
	ch = c
	items = its
	if _m:
		_m.queue_free()
	_m = A.inst("ct_" + Db.CHARS[c].id, "karakter")
	_m.scale = Vector3.ONE * 1.25
	add_child(_m)
	_beam.queue_free()
	_beam = fx.beam(Db.CHARS[c].renk.lightened(0.2), 26.0, 0.45)
	add_child(_beam)


func ready_to_open() -> bool:
	return fall_t <= 0.0


func _process(dt: float) -> void:
	_t += dt
	if fall_t > 0.0:
		fall_t -= dt
		position.y = ground.y + maxf(fall_t, 0.0) * 8.0
		_beam.position.y = 35.0 - (position.y - ground.y)
		if fall_t <= 0.0:
			_chute.queue_free()
			fx.dust(ground, 2.0)
			Sfx.at("inis", ground, 4.0, 0.7)
		return
	if kind == 4:
		_m.rotation.y = _t * 0.7
		_m.position.y = 0.12 + sin(_t * 2.0) * 0.06
	elif kind == 3:
		_m.rotation.y = _t * 1.4
		_m.position.y = 0.55 + sin(_t * 2.2) * 0.07
	elif kind == 1:
		_m.position.y = absf(sin(_t * 2.6)) * 0.07
		_spark -= dt
		if _spark <= 0.0:
			_spark = 0.5
			fx.burst(position + Vector3(0, 0.5, 0), Color("ffd978"), {n = 4, hiz = 1.6, omur = 0.9, boy = 0.05, emit = 1.6, yer = -0.5, alan = 0.55, yayilma = 40.0})
