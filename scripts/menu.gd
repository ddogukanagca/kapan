extends Node3D
## Ana menü ve oda ekranı. Arkada gerçek oyun haritası, önde seçilen karakter durur.

const Db := preload("res://scripts/db.gd")
const World := preload("res://scripts/world.gd")
const Island := preload("res://scripts/island.gd")
const Bag := preload("res://scripts/bag.gd")
const Fx := preload("res://scripts/fx.gd")
const Rig := preload("res://scripts/rig.gd")
const A := preload("res://scripts/assets.gd")

var world: World
var isle: Island
var cam: Camera3D
var rig: Rig
var ui: Control
var left: VBoxContainer
var box: PanelContainer
var note: Label
var screen := ""
var invite := ""
var _t := 0.0
var _spot := Vector3.ZERO
var _rooms_box: VBoxContainer
var _rooms_key := ""


func _ready() -> void:
	# arka plan seçim adası: hızlı kurulur, oyunun ilk sahnesiyle aynıdır
	world = World.new()
	add_child(world)
	world._environment()
	if Ayar.kalite == 0:
		world.sun.shadow_enabled = false
	isle = Island.new()
	add_child(isle)
	isle.build(11, 10)
	var fx := Fx.new()
	add_child(fx)
	cam = Camera3D.new()
	cam.fov = 46
	cam.far = 600
	add_child(cam)
	# en açık yer: karakter önde, çantalar arkasında
	var best := -INF
	for k in 36:
		var d2 := Vector2.from_angle(k * TAU / 36.0)
		var q := d2 * 30.0
		if not isle._free(q, 2.6) or not isle._free(q + d2 * 4.5, 1.6):
			continue
		var sc := 0.0
		for b in isle.bag_spots:
			var v := Vector2(b.x, b.z) - q
			var f := v.normalized().dot(-d2)
			if f > 0.8 and v.length() < 30.0:
				sc += f
		if sc > best:
			best = sc
			_spot = Vector3(q.x, Db.ISLE_Y + isle.h(q.x, q.y), q.y)
	for i in isle.bag_spots.size():
		var bg := Bag.new()
		add_child(bg)
		bg.setup(fx, i, isle.bag_spots[i], 4, "", false)
		bg.set_kit(i % 10, [])
	var dir := Vector3(-_spot.x, 0, -_spot.z).normalized()
	var side := dir.cross(Vector3.UP)
	cam.look_at_from_position(_spot - dir * 4.6 - side * 0.9 + Vector3(0, 1.55, 0), _spot - side * 0.8 + Vector3(0, 1.3, 0))
	cam.current = true
	var logo := A.inst("logo")
	cam.add_child(logo)
	logo.position = Vector3(-1.36, 0.86, -3.0)
	logo.scale = Vector3.ONE * 0.25
	logo.rotation = Vector3(0.1, 0.16, 0)
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.theme = Ayar.theme
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	box = PanelContainer.new()
	box.position = Vector2(56, 200)
	box.custom_minimum_size.x = 440
	ui.add_child(box)
	left = VBoxContainer.new()
	left.add_theme_constant_override("separation", 11)
	box.add_child(left)
	note = Label.new()
	note.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	note.offset_left = -400
	note.offset_right = 400
	note.offset_top = 30
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Ayar.C_GOLD)
	note.add_theme_color_override("font_outline_color", Ayar.C_BG)
	note.add_theme_constant_override("outline_size", 10)
	note.add_theme_font_size_override("font_size", 24)
	ui.add_child(note)
	# vitrinde henüz karakteri olmayan çaylak durur; karakter maçta çantadan seçilir
	rig = Rig.new()
	add_child(rig)
	rig.build(Db.ROOKIE)
	rig.position = _spot
	rig.set_weapon("yay")
	Net.roster_changed.connect(_on_roster)
	Net.joined.connect(func() -> void: open("oda"))
	Net.failed.connect(_on_failed)
	Net.code_changed.connect(_on_roster)


func _on_failed(m: String) -> void:
	show_message(m)
	if screen in ["bekle", "oda"]:
		open("ana" if invite == "" else "davet")


func show_message(m: String) -> void:
	note.text = m


func _process(dt: float) -> void:
	_t += dt
	# kutu uzunsa yukarı kayar, alttaki düğmeler ekranda kalır
	box.position.y = clampf(ui.size.y - box.size.y - 14.0, 10.0, 200.0)
	box.reset_size()
	if rig:
		var to := cam.global_position - rig.position
		rig.rotation.y = atan2(-to.x, -to.z) + 0.45 + sin(_t * 0.5) * 0.22
		rig.animate(dt, Vector3.ZERO, true, false, 0.0, sin(_t * 0.7) * 0.06, 0)
	if screen == "katil" and _rooms_box:
		_refresh_rooms()


# ------------------------------------------------------------------ ekranlar ---

func _label(par: Control, s: String, size: int, c: Color = Ayar.C_TEXT) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	par.add_child(l)
	return l


func _btn(s: String, f: Callable, gold: bool = false) -> Button:
	var b := Button.new()
	b.text = s
	b.add_theme_font_size_override("font_size", 23)
	if gold:
		Ayar.gold_button(b)
	b.pressed.connect(func() -> void: Sfx.ui("tik"))
	b.pressed.connect(f)
	left.add_child(b)
	return b


func open(s: String) -> void:
	if s != "katil":
		Net.stop_search()
	screen = s
	_rooms_box = null
	for c in left.get_children():
		left.remove_child(c)
		c.queue_free()
	var web := OS.has_feature("web")
	match s:
		"ana":
			_name_row()
			var b := _btn("Oda kur", _host, true)
			_btn("Odaya katıl", func() -> void:
				show_message("")
				open("katil"))
			_btn("Botlarla oyna", func() -> void:
				Net.bot_sifirla(true)
				Net.solo()
				show_message("")
				open("oda"))
			_btn("Ayarlar", open.bind("ayar"))
			if not web:
				_btn("Çık", func() -> void: get_tree().quit())
			b.grab_focus()
		"davet":
			_label(left, "Odaya davet edildin", 30)
			_label(left, "Oda kodu: " + invite, 20, Ayar.C_GOLD)
			_name_row()
			_btn("Odaya gir", func() -> void: _join(invite), true).grab_focus()
			_btn("Ana menü", open.bind("ana"))
		"ayar":
			left.add_child(preload("res://scripts/settings_box.gd").new())
			_btn("Geri", func() -> void:
				Ayar.save()
				Ayar.apply()
				open("ana")).grab_focus()
		"katil":
			_label(left, "Odaya katıl", 30)
			if not web:
				Net.start_search()
				_label(left, "Aynı ağdaki odalar", 18, Ayar.C_DIM)
				_rooms_box = VBoxContainer.new()
				_rooms_key = "?"
				left.add_child(_rooms_box)
			_label(left, "Oda kodu" if web else "Oda kodu ya da IP adresi", 18, Ayar.C_DIM)
			var e := LineEdit.new()
			e.placeholder_text = "KODU YAZ" if web else "ABCDE ya da ABCD-EFGH"
			e.max_length = 80
			e.add_theme_font_size_override("font_size", 26)
			left.add_child(e)
			e.text_submitted.connect(_join)
			_btn("Katıl", func() -> void: _join(e.text), true)
			_btn("Geri", open.bind("ana"))
			e.grab_focus()
		"bekle":
			_label(left, "Bağlanılıyor...", 28)
			_btn("Vazgeç", func() -> void:
				Net.leave()
				open("ana"))
		"oda":
			_room()


func _name_row() -> void:
	_label(left, "Adın", 18, Ayar.C_DIM)
	var e := LineEdit.new()
	e.text = Net.my_name
	e.max_length = 14
	e.text_changed.connect(func(s: String) -> void:
		Net.my_name = s.strip_edges() if s.strip_edges() != "" else "Oyuncu"
		Ayar.ad = Net.my_name)
	e.focus_exited.connect(Ayar.save)
	left.add_child(e)


func _join(code: String) -> void:
	show_message("")
	open("bekle")
	Net.join(code)


func _refresh_rooms() -> void:
	var k := str(Net.rooms.keys()) + str(Net.rooms.values().map(func(r): return [r.sayi, r.mac]))
	if k == _rooms_key:
		return
	_rooms_key = k
	for c in _rooms_box.get_children():
		c.queue_free()
	if Net.rooms.is_empty():
		_label(_rooms_box, "Aranıyor... Oda kurulunca burada çıkar.", 17, Ayar.C_DIM.darkened(0.2))
	for ip in Net.rooms:
		var r: Dictionary = Net.rooms[ip]
		var b := Button.new()
		b.text = "%s adlı oda   %d/20%s" % [r.ad, r.sayi, "   (maçta)" if r.mac else ""]
		b.disabled = r.mac
		b.pressed.connect(_join.bind("%s:%d" % [ip, r.port]))
		_rooms_box.add_child(b)


func _on_roster() -> void:
	if screen == "oda" and Net.online:
		open("oda")


func _room() -> void:
	var solo := Net.local_code == "" and Net.room_code == "" and Net.is_server()
	_label(left, "Botlarla oyun" if solo else "Oda", 28)
	if Net.room_code != "":
		var link := Net.room_link()
		var h := HBoxContainer.new()
		left.add_child(h)
		var l := _label(h, Net.room_code, 40, Ayar.C_GOLD)
		l.add_theme_font_override("font", Ayar.font_px)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_copy(h, "Bağlantıyı kopyala", link)
		var u := _label(left, link, 15, Ayar.C_DIM)
		u.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	elif Net.is_server() and not solo:
		var pub := Net.public_code != ""
		_label(left, "İnternet kodu" if pub else "Aynı ağ için oda kodu", 18, Ayar.C_DIM)
		var h := HBoxContainer.new()
		left.add_child(h)
		var code := Net.public_code if pub else Net.local_code
		var l := _label(h, code, 36, Ayar.C_GOLD)
		l.add_theme_font_override("font", Ayar.font_px)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_copy(h, "Kopyala", code)
		if Net.upnp_state != "":
			var u := _label(left, Net.upnp_state, 16, Ayar.C_DIM)
			u.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if not pub and Net.upnp_state == "":
			var ib := _btn("İnternetten arkadaş çağır", Net._open_internet)
			ib.add_theme_font_size_override("font_size", 17)
			ib.tooltip_text = "Modemden oyun için geçici bir kapı açmasını ister. Oda kapanınca kapanır."
	if Net.is_server():
		var mo := OptionButton.new()
		for m in Db.MODES:
			mo.add_item("Mod: " + Db.MODE_NAMES[m])
		mo.selected = Db.MODES.find(Net.game_mode)
		mo.item_selected.connect(func(i: int) -> void:
			Net.set_mode(Db.MODES[i])
			open("oda"))
		left.add_child(mo)
		if Net.game_mode in Db.HARITALAR:
			var hs: Dictionary = Db.HARITALAR[Net.game_mode]
			var ho := OptionButton.new()
			var hl: Array = [""] + hs.keys()
			for k in hl:
				ho.add_item("Harita: " + (hs[k].ad if k != "" else "Rastgele"))
			ho.selected = maxi(hl.find(Net.kral_harita), 0)
			ho.item_selected.connect(func(i: int) -> void: Net.set_harita(hl[i]))
			left.add_child(ho)
	else:
		_label(left, "Mod: " + Db.MODE_NAMES.get(Net.game_mode, "") + (" (%s)" % Db.HARITALAR[Net.game_mode][Net.kral_harita].ad if Net.kral_harita in Db.HARITALAR.get(Net.game_mode, {}) else ""), 20, Ayar.C_GOLD)
	var info := _label(left, Db.MODE_INFO.get(Net.game_mode, ""), 15, Ayar.C_DIM)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if Net.takimli():
		_takim_kutusu()
	else:
		_label(left, "Oyuncular: %d" % Net.roster.size() + ("  +  %d bot" % Net.bot_ek if Net.bot_ek > 0 else ""), 18, Ayar.C_DIM)
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.custom_minimum_size.y = clampf(ceilf(Net.roster.size() / 2.0) * 30.0, 30.0, 150.0)
		left.add_child(sc)
		var g := GridContainer.new()
		g.columns = 2
		g.add_theme_constant_override("h_separation", 18)
		sc.add_child(g)
		for r in Net.roster:
			var me: bool = r == Net.me()
			var l := _label(g, r.ad + (" (sen)" if me else ""), 19, Ayar.C_GOLD if me else Ayar.C_TEXT)
			l.custom_minimum_size.x = 188
		if Net.is_server():
			_bot_satiri(left, -1, "Yardımcı bot ekle" if Net.game_mode == "botlar" else "Bot ekle", Net.bot_ek)
	if Net.is_server():
		var o := OptionButton.new()
		for t in ["Botlar kolay", "Botlar orta", "Botlar zor"]:
			o.add_item(t)
		o.selected = Net.bot_level
		o.item_selected.connect(func(i: int) -> void: Net.bot_level = i)
		left.add_child(o)
		_btn("Maçı başlat", func() -> void: Net.start_match(), true).grab_focus()
		if Net.room_code != "" and OS.has_feature("web"):
			var w := _label(left, "Maç senin sekmende yürür: oynarken sekmeyi arkaya atma.", 15, Ayar.C_DIM)
			w.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		_label(left, "Oda sahibinin başlatması bekleniyor.", 19, Ayar.C_DIM)
	_btn("Odadan çık", func() -> void:
		Net.leave()
		open("ana"))


## İki sütun: Mavi ve Kırmızı. Herkes kendi takımına geçer, oda sahibi takıma bot ekler.
func _takim_kutusu() -> void:
	var renk := [Color("7fb2ff"), Color("ff8a78")]
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	left.add_child(h)
	var benim: int = Net.me().get("takim", -1)
	for tm in 2:
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_stretch_ratio = 1.0
		v.custom_minimum_size.x = 188
		v.add_theme_constant_override("separation", 4)
		h.add_child(v)
		var uye: Array = Net.roster.filter(func(r): return r.get("takim", -1) == tm)
		var b := Button.new()
		b.text = "%s (%d)" % [["Mavi", "Kırmızı"][tm], uye.size() + Net.bot_takim[tm]] + ("" if benim != tm else "  ✓")
		b.tooltip_text = "Bu takıma geç"
		b.add_theme_font_size_override("font_size", 20)
		b.add_theme_color_override("font_color", renk[tm])
		b.pressed.connect(func() -> void:
			Sfx.ui("tik")
			Net.takim_sec(tm))
		v.add_child(b)
		for r in uye:
			_label(v, r.ad + (" (sen)" if r == Net.me() else ""), 18, renk[tm])
		if Net.bot_takim[tm] > 0:
			_label(v, "%d bot" % Net.bot_takim[tm], 18, Ayar.C_DIM)
		if Net.is_server():
			_bot_satiri(v, tm, ["Mavi takıma bot ekle", "Kırmızı takıma bot ekle"][tm], Net.bot_takim[tm])
	var bos: Array = Net.roster.filter(func(r): return r.get("takim", -1) < 0).map(func(r): return r.ad + (" (sen)" if r == Net.me() else ""))
	if not bos.is_empty():
		var l := _label(left, "Takım seçmedi: " + ", ".join(bos), 16, Ayar.C_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if Net.is_server() and Net.roster.size() > 1:
		var k := _btn("Takımları karıştır", Net.karistir)
		k.add_theme_font_size_override("font_size", 17)


## Bot ekle ve çıkar düğmeleri. tm: -1 takımsız.
func _bot_satiri(par: Control, tm: int, yazi: String, n: int) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	par.add_child(h)
	for e in [[yazi, 1], ["-", -1]]:
		var b := Button.new()
		b.text = e[0]
		b.add_theme_font_size_override("font_size", 14 if tm >= 0 else 18)
		for k in ["normal", "hover", "pressed", "disabled"]:
			var st: StyleBoxFlat = Ayar.theme.get_stylebox(k, "Button").duplicate()
			st.content_margin_left = 7
			st.content_margin_right = 7
			b.add_theme_stylebox_override(k, st)
		b.disabled = (n <= 0) if e[1] < 0 else Net.bos_yer() <= 0
		if e[1] > 0:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			b.custom_minimum_size.x = 34
		b.pressed.connect(func() -> void:
			Sfx.ui("tik")
			Net.bot_ekle(tm, e[1]))
		h.add_child(b)


## Site varsa oda oradan kurulur (her yerden girilir); yoksa aynı ağ odası açılır.
func _host() -> void:
	show_message("")
	Net.bot_sifirla(false)   # arkadaş odası botsuz açılır, oda sahibi isterse ekler
	if Net.site() != "":
		open("bekle")
		Net.host_site()
	elif Net.host():
		open("oda")


func _copy(par: Control, t: String, what: String) -> void:
	var cp := Button.new()
	cp.text = t
	cp.add_theme_font_size_override("font_size", 17)
	cp.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(what)
		cp.text = "Kopyalandı")
	par.add_child(cp)
