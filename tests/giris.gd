extends Node
## Gerçek klavye ve fare olaylarıyla baştan sona oynar, ekran görüntüsü alır:
## Godot --path kapan res://tests/giris.tscn -- [klasör]

const Db := preload("res://scripts/db.gd")

var bad := 0
var out := ""
var g: Node
var a: Node


func ok(n: String, c: bool, x: Variant = "") -> void:
	if not c:
		bad += 1
	print("TAMAM  " if c else "HATA   ", n, "  ", x)


func sec(t: float) -> void:
	await get_tree().create_timer(t).timeout


func shot(n: String) -> void:
	if out == "":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/e_%s.png" % [out, n])


func key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)


func btn(b: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	Input.parse_input_event(e)


func tap(k: Key) -> void:
	key(k, true)
	await sec(0.08)
	key(k, false)
	await sec(0.08)


func _ready() -> void:
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	var m: Node = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(m)
	await sec(1.5)
	Ayar.otomatik = false
	await shot("menu")
	Net.solo()
	Net.bot_ek = 5
	m.menu.open("oda")
	await sec(0.2)
	await shot("oda")
	m.menu.open("ayar")
	await sec(0.2)
	await shot("ayar")
	for c in m.menu.left.get_children():
		if c.has_method("_open"):
			c._open(2)
	await sec(0.2)
	await shot("klavye")
	Net.start_match(7)
	while m.game == null:
		await get_tree().process_frame
	g = m.game
	await g.ready_to_play
	for f in g.fighters:
		if f.has_meta("bot"):
			f.get_meta("bot").set_physics_process(false)
	a = g.me
	while a.frozen:
		await get_tree().process_frame
	var p0: Vector3 = a.position
	key(KEY_W, true)
	await sec(1.6)
	key(KEY_W, false)
	ok("havada W ile yönleniyor", Vector2(a.position.x - p0.x, a.position.z - p0.z).length() > 4.0)
	while a.mode != 0:
		await get_tree().process_frame
	var bag: Node = g.bags.values()[2]
	a.position = bag.ground + Vector3(0.0, 0.1, 1.9)
	g.cam_ctl.yaw = 0.35
	g.cam_ctl.pitch = -0.12
	await sec(0.7)
	await shot("kart")
	ok("çantaya bakıp almadan geçilebiliyor", not a.picked)
	key(KEY_T, true)
	await sec(1.2)
	key(KEY_T, false)
	ok("T basılı tutunca karakter alınıyor", a.picked)
	await sec(0.9)
	await shot("halka")
	while not a.placed:
		await get_tree().process_frame
	await sec(0.22)
	await shot("gecis")
	g.t = 100.0
	while g.phase == 0 or a.frozen:
		await get_tree().process_frame
	a.guns = [null, null]
	a.position = Vector3(g.world.plaza.x + 8, 40, g.world.plaza.y + 24)
	a.position.y = g.world.height(a.position.x, a.position.z) + 0.5
	await sec(0.6)
	var y0: float = g.cam_ctl.yaw
	# hızlı çevirme: gerçek farede olduğu gibi art arda büyüyen adımlar
	for px in [40, 150, 260, 200, 60]:
		var mm := InputEventMouseMotion.new()
		mm.screen_relative = Vector2(px, 0)
		mm.relative = Vector2(px, 0)
		Input.parse_input_event(mm)
		await get_tree().process_frame
	await sec(0.1)
	ok("hızlı çevirme yutulmuyor", absf(wrapf(g.cam_ctl.yaw - y0 + 710 * 0.0024 * Ayar.fare, -PI, PI)) < 0.5, wrapf(g.cam_ctl.yaw - y0, -PI, PI))
	g.cam_ctl._fare_son = Vector2.ZERO
	ok("tek sıçrama yutuluyor", g.cam_ctl._sahte(Vector2(900, 0)) and g.cam_ctl._sahte(Vector2(-900, 0)) and not g.cam_ctl._sahte(Vector2(5, 0)))
	print("durum: canli %s evre %d donuk %s duraklatma %s fare %d odak %s" % [a.alive, g.phase, a.frozen, g.cam_ctl.paused, Input.mouse_mode, get_window().has_focus()])
	ok("fare kamerayı çeviriyor", absf(wrapf(g.cam_ctl.yaw - y0, -PI, PI)) > 0.3)
	a.ab_cd = 0.0
	await tap(KEY_Q)
	ok("Q kendi yeteneği", a.ab_cd > 5.0)
	a.ab2 = ""
	a.gren = {el = 0, molotof = 0, sisb = 0}
	a.heals = {sargi = 2, ilkyardim = 0}
	a.add_items(["tufek", "sniper", "y:sessiz", "el"])
	await sec(0.5)
	btn(MOUSE_BUTTON_RIGHT, true)
	btn(MOUSE_BUTTON_LEFT, true)
	await sec(0.4)
	await shot("nisan")
	await sec(0.3)
	ok("sağ tık nişan, sol tık ateş", a.in_aim and a.guns[0].mag < 29, a.guns[0].mag)
	btn(MOUSE_BUTTON_LEFT, false)
	btn(MOUSE_BUTTON_RIGHT, false)
	await tap(KEY_R)
	ok("R dolduruyor", a.reload_t > 0.0)
	await tap(KEY_2)
	ok("2 ikinci silah", a.weapon() == "sniper")
	btn(MOUSE_BUTTON_RIGHT, true)
	await sec(0.6)
	await shot("durbun")
	ok("dürbün", g.cam_ctl.scoped)
	btn(MOUSE_BUTTON_RIGHT, false)
	await tap(KEY_G)
	ok("G silahı atıyor", a.guns[1] == null)
	await tap(KEY_4)
	ok("4 bomba", a.weapon() == "el")
	btn(MOUSE_BUTTON_LEFT, true)
	await sec(0.5)
	btn(MOUSE_BUTTON_LEFT, false)
	ok("bomba atıldı", a.gren.el == 0)
	a.ab_gap = 0.0
	await tap(KEY_E)
	ok("E bulunan yetenek", a.has_eff("sessiz") and a.ab2 == "")
	a.hp = 50
	await tap(KEY_F)
	ok("F can yeniliyor", a.heal_t > 0.0, [a.heal_t, a.hp, a.heals, a.cur, a.reload_t, a._press, a.in_fire, a.mode, a.alive])
	key(KEY_C, true)
	await sec(0.2)
	ok("C çömelme", a.in_crouch)
	key(KEY_C, false)
	Ayar.rebind("comel", KEY_X)
	key(KEY_X, true)
	await sec(0.2)
	ok("tuş değiştirme çalışıyor", a.in_crouch)
	key(KEY_X, false)
	Ayar.rebind("ates", KEY_K)
	a.guns[0].mag = 20
	a.reload_t = 0.0
	a.heal_t = 0.0
	a.select(0)
	await sec(0.5)
	await tap(KEY_K)
	ok("ateş klavyeye alınabiliyor", a.guns[0].mag < 20, a.guns[0].mag)
	Ayar.rebind("ates", -1)
	ok("ateş fareye geri dönüyor", Ayar.key_name("ates") == "Sol tık")
	Ayar.rebind("comel", KEY_C)
	Ayar.tuslar = {}
	await tap(KEY_ESCAPE)
	ok("Esc menüyü açıyor", g.hud.pause != null)
	await tap(KEY_ESCAPE)
	ok("Esc menüyü kapatıyor", g.hud.pause == null and not g.cam_ctl.paused)
	var o: Array = g.fighters.filter(func(f): return f != a)
	g._hurt(o[0], 30.0, o[1].slot, "yay", false)
	g._hurt(o[0], 500.0, o[2].slot, "pompali", true)
	g._hurt(o[1], 500.0, a.slot, "sniper", true)
	g._hurt(o[2], 500.0, a.slot, "el", false)
	g._hurt(o[3], 500.0, -1, "alan", false, true)
	await sec(0.3)
	await shot("bildirim")
	g._hurt(o[4], 500.0, a.slot, "tufek", true)
	await sec(2.4)
	await shot("sonuc")
	ok("sonuç ekranı", g.hud.end != null)
	print("GIRIS hata: ", bad)
	get_tree().quit(bad)
