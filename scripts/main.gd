extends Node
## Giriş noktası: menü ile maç arasında geçer, test seçeneklerini okur.
##
## Test seçenekleri (-- işaretinden sonra):
##   --solo | --host | --join=IP | --find    --bots=10  --level=1  --start-at=2 (oda bu sayıya ulaşınca başlat)
##   --auto (oyuncuyu bot yönetir)  --yerel (yalnızca bu bilgisayar)  --seed=7  --fast=4
##   --olc (akıcılık ve bellek ölçümü yazar)
##   --shots=klasör  --every=4 (saniye)  --quit-after=60  --ad=İsim  --kar=3  --once (tek maçtan sonra kapan)

const Menu := preload("res://scripts/menu.gd")
const Game := preload("res://scripts/game.gd")
const Db := preload("res://scripts/db.gd")
const A := preload("res://scripts/assets.gd")
const Rig := preload("res://scripts/rig.gd")

var menu: Node
var game: Node
var opt := {}
var _shot_t := 0.0
var _shot_n := 0
var _life := 0.0
var _olc := 0.0
var _kareler: Array[float] = []   # olc: son karelerin süresi
var _son_kare := 0
var _adim_t := 0.0
var _adim_n := 0
var _iyi := 0
var _donus := 0
var _fps_t := -4.0
var _fps_n := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var q := a.substr(2).split("=", true, 1)
			opt[q[0]] = q[1] if q.size() > 1 else "1"
	if OS.has_feature("web"):
		_web_options()
	Net.my_name = opt.get("ad", Ayar.ad)
	Net.local_only = opt.has("yerel")
	if opt.has("site"):
		Ayar.sunucu = opt.site
	if opt.has("tik"):
		Engine.physics_ticks_per_second = int(opt.tik)
		Ayar.zayif = int(opt.tik) < 60
	if opt.has("kalite"):
		Ayar.kalite = int(opt.kalite)
		Ayar.otomatik = false
		Ayar.apply()
	Net.bot_level = int(opt.get("level", 1))
	Net.game_mode = str(opt.get("mode", "klasik"))
	Net.kral_harita = str(opt.get("harita", ""))
	var bn := int(opt.get("bots", 10))
	Net.bot_ek = bn - 1
	Net.bot_takim = [(bn + 1) / 2 - 1, bn / 2]
	Engine.time_scale = float(opt.get("fast", 1.0))
	if Engine.time_scale > 1.0:
		Engine.max_physics_steps_per_frame = 32
	Net.match_started.connect(_on_start)
	Net.match_ended.connect(_on_end)
	Net.closed.connect(func(m: String) -> void:
		if opt.has("log"):
			print("MENUYE DONULDU: ", m)
		_to_menu(m))
	if DisplayServer.get_name() != "headless":
		await _icons()
	_to_menu("")
	if opt.has("solo"):
		Net.solo()
		Net.start_match(int(opt.get("seed", 0)))
		if opt.has("dongu"):
			_dongu()
	elif opt.has("oda"):
		menu.invite = str(opt.oda).to_upper().substr(0, 5)
		menu.open("davet")
		if opt.has("auto"):
			Net.join(menu.invite)
	elif opt.has("site-host"):
		Net.roster_changed.connect(_try_auto)
		Net.room_ready_print = true
		Net.host_site()
	elif opt.has("host"):
		Net.host()
		Net.roster_changed.connect(_try_auto)
		_try_auto()
	elif opt.has("find"):
		Net.start_search()
		await get_tree().create_timer(2.5).timeout
		print("BULUNAN ODALAR ", Net.rooms.values().map(func(r): return [r.ad, r.sayi, r.port]))
		if not Net.rooms.is_empty():
			var ip: String = Net.rooms.keys()[0]
			Net.join(Net.encode(ip, Net.rooms[ip].port))
	elif opt.has("join"):
		Net.failed.connect(func(m: String) -> void: print("BAGLANAMADI ", m))
		Net.join(opt.join)


## Tarayıcıda seçenekler adresten gelir: ?oda=KOD. Test seçenekleri yalnız localhost'ta geçer.
func _web_options() -> void:
	var host := str(JavaScriptBridge.eval("location.hostname", true))
	var q := str(JavaScriptBridge.eval("location.search", true)).trim_prefix("?")
	for a in q.split("&", false):
		var k := a.split("=", true, 1)
		if k[0] == "oda" or host in ["localhost", "127.0.0.1"]:
			opt[k[0]] = k[1].uri_decode() if k.size() > 1 else "1"


func _try_auto() -> void:
	if opt.has("start-at") and Net.roster.size() >= int(opt["start-at"]) and not Net.in_match:
		Net.start_match.call_deferred(int(opt.get("seed", 0)))


func _to_menu(message: String) -> void:
	if game:
		Net.game = null
		game.queue_free()
		game = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if menu:
		menu.show_message(message)
		if not Net.online:
			menu.open("ana")
		return
	menu = Menu.new()
	add_child(menu)
	menu.open("oda" if Net.online else "ana")
	menu.show_message(message)


func quit_to_menu() -> void:
	Net.leave()
	_to_menu("")


func _on_start(cfg: Dictionary) -> void:
	if menu:
		menu.queue_free()
		menu = null
	# harita kurulurken ekran donar; önce yazıyı göster
	var cover := _cover("Harita kuruluyor...")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	if not Net.in_match:
		cover.queue_free()
		return
	game = Game.new()
	game.name = "Game"
	game.auto = opt.has("auto")
	game.log_on = opt.has("log")
	Net.game = game
	game.setup(cfg)
	game.ready_to_play.connect(cover.queue_free)
	if opt.has("log"):
		game.loading.connect(func(k: float) -> void: print("YUKLEME %d ms  %.2f" % [Time.get_ticks_msec(), k]))
	game.loading.connect(func(k: float) -> void:
		(cover.get_child(1) as Label).text = "Harita kuruluyor  %%%d" % int(k * 100.0))
	add_child(game)
	_donus = 0
	_fps_t = 0.0
	_fps_n = 0


func _cover(s: String) -> CanvasLayer:
	var l := CanvasLayer.new()
	l.layer = 50
	add_child(l)
	var c := ColorRect.new()
	c.color = Ayar.C_BG
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.add_child(c)
	var t := Label.new()
	t.theme = Ayar.theme
	t.text = s
	if OS.has_feature("web"):
		var n := Label.new()
		n.theme = Ayar.theme
		n.text = "İlk açılışta tarayıcı hazırlık yapar, biraz uzun sürebilir."
		n.add_theme_color_override("font_color", Ayar.C_DIM)
		n.set_anchors_preset(Control.PRESET_FULL_RECT)
		n.offset_top = 90
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.add_child.call_deferred(n)
	t.add_theme_font_size_override("font_size", 34)
	t.set_anchors_preset(Control.PRESET_FULL_RECT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_child(t)
	return l


## Hareket hesabı saniyede 60 adımdır. Kare hızı 45'in altında kalırsa 30'a iner: yoksa her karede
## iki üç adım birden hesaplanır ve oyun daha da yavaşlar. Görüntü arada yumuşatılır.
func _adim_ayari(dt: float) -> void:
	if game == null or not game.started or opt.has("tik"):
		return
	_adim_t += dt
	_adim_n += 1
	if _adim_t < 2.0:
		return
	var fps := _adim_n / _adim_t
	_adim_t = 0.0
	_adim_n = 0
	if not Ayar.zayif:
		if fps < 45.0:
			_zayif(true)
	else:
		# düzelirse geri döner, ama sürekli gidip gelmesin
		_iyi = _iyi + 1 if fps > 55.0 else 0
		if _iyi >= 5 and _donus < 2:
			_donus += 1
			_zayif(false)


func _zayif(z: bool) -> void:
	Ayar.zayif = z
	_iyi = 0
	Engine.physics_ticks_per_second = 30 if z else 60
	if opt.has("log") or opt.has("olc"):
		print("ADIM ", Engine.physics_ticks_per_second)


## Zayıf bilgisayar: maç sırasında kare hızı düşük kalırsa grafiği kendisi hafifletir.
func _auto_quality(dt: float) -> void:
	if opt.has("olc") or not Ayar.otomatik or game == null or not game.started or Ayar.kalite == 0 or opt.has("shots"):
		return
	_fps_t += dt
	_fps_n += 1
	if _fps_t > 6.0:
		var fps := _fps_n / _fps_t
		_fps_t = 0.0
		_fps_n = 0
		# kareyi kendisi 30'a sınırlayan oyuncunun grafiği düşürülmez
		if fps < (38.0 if Engine.max_fps == 0 else minf(38.0, Engine.max_fps * 0.75)):
			Ayar.kalite -= 1
			Ayar.apply()
			game.hud.msg("Akıcılık için grafik hafifletildi.", Ayar.C_DIM)


func _on_end() -> void:
	if opt.has("once"):
		get_tree().quit()
		return
	_to_menu("")
	if opt.has("log"):
		print("ODAYA DONULDU oyuncu=", Net.roster.size())
	if opt.has("start-at"):
		get_tree().create_timer(2.0).timeout.connect(_try_auto)


# ------------------------------------------------------------ küçük resimler ---

func _icons() -> void:
	var wait: Array = []
	for w in Db.WEAPON_ORDER + Db.GRENADE_ORDER:
		wait.append(_icon("w_" + w, Vector2i(256, 128)))
	for k in Db.ABILITIES:
		wait.append(_icon("y_" + k, Vector2i(128, 128)))
	for k in ["mermi", "sargi", "ilkyardim", "yelek", "barikat", "muz", "yastik"]:
		wait.append(_icon("e_" + k, Vector2i(128, 128)))
	for i in Db.CHARS.size():
		wait.append(_icon("k_%d" % i, Vector2i(160, 160)))
	for i in 3:
		await get_tree().process_frame
	for v in wait:
		var im: Image = v.get_texture().get_image()
		Ayar.icons[v.name] = ImageTexture.create_from_image(im)
		if v.name.begins_with("y_") or v.name.begins_with("e_"):
			Ayar.icons["s_" + v.name] = _plain(im)
		v.queue_free()


## Simgenin tek renk, sade hali: beyaz siluet, koyu ayrıntılar yarı saydam.
func _plain(src: Image) -> ImageTexture:
	var im := src.duplicate() as Image
	im.convert(Image.FORMAT_RGBA8)
	im.resize(64, 64, Image.INTERPOLATE_LANCZOS)
	for y in 64:
		for x in 64:
			var c := im.get_pixel(x, y)
			im.set_pixel(x, y, Color(1, 1, 1, c.a * (0.3 if c.v < 0.35 else (0.55 if c.s > 0.38 else 1.0))))
	return ImageTexture.create_from_image(im)


func _icon(n: String, size: Vector2i) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = n
	vp.size = size
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	# yalnız 3B çizilir: tarayıcıda her 2B çizim 2 MB ayırıyor ve hiç bırakmıyordu (toplam 175 MB)
	RenderingServer.viewport_set_disable_2d(vp.get_viewport_rid(), true)
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color("dfe8f0")
	we.environment.ambient_light_energy = 1.1
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, 2.6, 0)
	sun.light_energy = 1.3
	vp.add_child(sun)
	var cam := Camera3D.new()
	vp.add_child(cam)
	if n.begins_with("y_") or n.begins_with("e_"):
		var m := A.inst(n)
		vp.add_child(m)
		var bb := m.mesh.get_aabb()
		var c := bb.get_center()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = maxf(bb.size.y, bb.size.x) * 1.1
		cam.look_at_from_position(c + Vector3(0, 0, -2), c)
		sun.rotation = Vector3(-0.6, PI - 0.5, 0)
	elif n.begins_with("w_"):
		var m := A.inst(n)
		vp.add_child(m)
		var bb := m.mesh.get_aabb()
		var c := bb.get_center()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = maxf(maxf(bb.size.y, bb.size.z * 0.5) * 1.12, 0.17)
		cam.look_at_from_position(c + Vector3(2, 0.0, 0), c)
		sun.rotation = Vector3(-0.8, 1.2, 0)
	else:
		var r := Rig.new()
		vp.add_child(r)
		r.build(int(n.substr(2)))
		cam.fov = 24
		cam.look_at_from_position(Vector3(-0.75, 1.55, -2.25), Vector3(0.0, 1.36, 0))
		sun.rotation = Vector3(-0.6, PI + 0.5, 0)
	return vp


# --------------------------------------------------------------------- test ---

func _process(dt: float) -> void:
	var real := dt / maxf(Engine.time_scale, 0.001)
	_life += real
	# gerçek saat: Godot uzun karelerin süresini kısaltıp bildirir
	var an := Time.get_ticks_msec()
	var bosluk := an - _son_kare
	_son_kare = an
	if bosluk > 500:
		# sekme arkada kaldı: bu boşluk düşük kare hızı sayılmaz
		_adim_t = 0.0
		_adim_n = 0
		_fps_t = 0.0
		_fps_n = 0
	else:
		_adim_ayari(real)
		_auto_quality(real)
	if opt.has("olc"):
		_kareler.append(real * 1000.0)
		_olc += real
		if _olc > 3.0:
			_olc = 0.0
			_kareler.sort()
			var n := _kareler.size()
			var top := 0.0
			for k in _kareler:
				top += k
			# yavas: karelerin en kötü %5'i bu süreden uzun
			print("OLCUM fps %.0f ort %.1f ms yavas %.1f ms en %.0f ms islem %.1f fizik %.1f cizim %d nesne %d kalite %d evre %d" % [n * 1000.0 / top, top / n, _kareler[int(n * 0.95)], _kareler[-1], Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Ayar.kalite, game.phase if game else -1])
			_kareler.clear()
			var mb := 1.0 / 1048576.0
			print("BELLEK oyun %.0f enb %.0f ekran %.0f doku %.0f model %.0f MB nesne %d kaynak %d sahipsiz %d" % [OS.get_static_memory_usage() * mb, OS.get_static_memory_peak_usage() * mb, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) * mb, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) * mb, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) * mb, Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
	if opt.has("quit-after") and _life > float(opt["quit-after"]):
		print("SURE DOLDU")
		get_tree().quit()
	if opt.has("shots"):
		_shot_t += real
		if _shot_t > float(opt.get("every", 4)):
			_shot_t = 0.0
			get_viewport().get_texture().get_image().save_png("%s/o%02d.png" % [opt.shots, _shot_n])
			_shot_n += 1
			print("GECIKME payi %.3f ping %d" % [Net.hat.pay, Net.ping])
			print("FPS ", Engine.get_frames_per_second(), " ucgen ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))


## Bellek denemesi: --dongu=salgin,kral,klasik  --sure=12 : modları sırayla açar, aradaki artış sızıntıyı gösterir.
func _dongu() -> void:
	for m in str(opt.dongu).split(",", false):
		await get_tree().create_timer(float(opt.get("sure", 12))).timeout
		print("DONGU bitti ", Net.game_mode)
		quit_to_menu()
		await get_tree().create_timer(3.0).timeout
		print("DONGU ", m)
		Net.game_mode = m
		Net.kral_harita = ""
		Net.solo()
		Net.start_match(int(opt.get("seed", 0)))


func _exit_tree() -> void:
	Net.leave()
