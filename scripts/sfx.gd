extends Node
## Ses havuzu. Sfx.at("s_tufek", konum) 3B, Sfx.ui("tik") düz çalar.

var _cache := {}
var _p3: Array[AudioStreamPlayer3D] = []
var _p2: Array[AudioStreamPlayer] = []
var _i3 := 0
var _i2 := 0
var wind: AudioStreamPlayer

## ses: [desibel, duyulma mesafesi]
const V := {
	s_tabanca = [3.0, 130.0], s_altipatlar = [6.0, 170.0], s_makineli = [2.0, 120.0], s_pompali = [6.0, 150.0], s_tufek = [4.0, 180.0], s_sniper = [8.0, 260.0],
	s_yay = [-3.0, 40.0], viz = [2.0, 12.0], s_bicak = [-6.0, 18.0], patlama = [10.0, 260.0], adim0 = [-9.0, 26.0], adim1 = [-9.0, 26.0], adim2 = [-9.0, 26.0],
	zipla = [-10.0, 20.0], inis = [-5.0, 28.0], fermuar = [-5.0, 26.0], doldur = [-7.0, 24.0], dusus = [4.0, 200.0], sis = [0.0, 60.0], cam = [0.0, 50.0], parasut = [-2.0, 60.0],
}


func _ready() -> void:
	for b in ["Efekt", "Arayuz"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -0.8
	AudioServer.add_bus_effect(0, lim)
	for i in 40:
		var p := AudioStreamPlayer3D.new()
		p.bus = "Efekt"
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = 9.0
		p.max_db = 3.0
		add_child(p)
		_p3.append(p)
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "Arayuz"
		add_child(p)
		_p2.append(p)
	wind = AudioStreamPlayer.new()
	wind.bus = "Efekt"
	wind.stream = snd("ruzgar")
	wind.volume_db = -60.0
	add_child(wind)
	wind.play()


func snd(n: String) -> AudioStream:
	if not _cache.has(n):
		_cache[n] = load("res://assets/sounds/%s.res" % n)
	return _cache[n]


func at(n: String, pos: Vector3, db: float = 0.0, pitch: float = 0.0) -> void:
	var v: Array = V.get(n, [-2.0, 45.0])
	var p := _p3[_i3]
	for k in _p3.size():
		if not p.playing:
			break
		_i3 = (_i3 + 1) % _p3.size()
		p = _p3[_i3]
	_i3 = (_i3 + 1) % _p3.size()
	p.stream = snd(n)
	p.position = pos
	p.volume_db = v[0] + db
	p.max_distance = v[1]
	p.pitch_scale = pitch if pitch > 0.0 else randf_range(0.93, 1.07)
	p.play()


func ui(n: String, db: float = -4.0, pitch: float = 1.0) -> void:
	var p := _p2[_i2]
	_i2 = (_i2 + 1) % _p2.size()
	p.stream = snd(n)
	p.volume_db = db
	p.pitch_scale = pitch
	p.play()


func step(pos: Vector3, db: float) -> void:
	at("adim%d" % (randi() % 3), pos, db)


func set_wind(k: float, dt: float) -> void:
	wind.volume_db = lerpf(wind.volume_db, linear_to_db(maxf(k, 0.0006)), 1.0 - exp(-dt * 5.0))
	wind.pitch_scale = 0.7 + k * 0.9
