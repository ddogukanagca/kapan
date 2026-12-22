extends Node
## Ayarlar, giriş eylemleri ve ortak arayüz teması.

const PATH := "user://ayar2.cfg"
const KEYS := ["ad", "fare", "fare_nisan", "fare_durbun", "fov", "nisan_bas", "ters_y", "imlec_renk", "imlec_boy", "sunucu", "tuslar", "otomatik", "ses", "kalite", "olcek", "kare", "piksel", "sarsinti", "tam_ekran"]
const IMLEC := ["ffffff", "7dff8a", "5fe3ff", "ffe25a", "ff6ad5"]
## Değiştirilebilen tuşlar: eylem, görünen ad, varsayılan. Eksi sayılar fare düğmesidir (-1 sol, -2 sağ).
const TUSLAR := [
	["ates", "Ateş", -1], ["nisan", "Nişan", -2],
	["ileri", "İleri", KEY_W], ["geri", "Geri", KEY_S], ["sol", "Sol", KEY_A], ["sag", "Sağ", KEY_D],
	["kos", "Koş", KEY_SHIFT], ["zipla", "Zıpla", KEY_SPACE], ["comel", "Çömel", KEY_C],
	["yetenek", "Kendi yeteneğin", KEY_Q], ["yetenek2", "Bulunan yetenek", KEY_E], ["iyiles", "Can yenile", KEY_F],
	["at", "Silahı at", KEY_G], ["al", "Çanta aç / al", KEY_T], ["doldur", "Doldur", KEY_R],
	["silah1", "1. silah", KEY_1], ["silah2", "2. silah", KEY_2], ["silah3", "Bıçak", KEY_3], ["bomba", "Bomba", KEY_4],
	["tablo", "Oyuncu listesi", KEY_TAB], ["menu", "Menü", KEY_ESCAPE],
]

var ad := ""
var fare := 1.0
var fare_nisan := 1.0      # nişan alırken çarpan
var fare_durbun := 1.0     # dürbünde çarpan
var fov := 74.0
var nisan_bas := false     # true: sağ tık aç/kapa, false: basılı tut
var ters_y := false
var imlec_renk := 0
var imlec_boy := 1.0
var sunucu := ""           # masaüstünde site adresi
var tuslar := {}           # eylem -> tuş kodu (değiştirilenler)
var otomatik := true       # kare hızı düşükse grafiği kendisi düşürür
var ses := 0.8
var kalite := 1          # 0 düşük, 1 orta, 2 yüksek
var olcek := 1.0         # çizim çözünürlüğü (düzeyin üstüne çarpılır)
var kare := 0            # 0 sınırsız, 1: 30, 2: 60
var piksel := 0          # 0 net, 1 ince piksel, 2 iri piksel
var sarsinti := 1.0
var tam_ekran := false

var zayif := false       # kare hızı düşük (kaydedilmez, main.gd ölçer): görünmeyen işler seyrekleşir

var theme: Theme
var font: Font
var font_px: Font
var icons := {}           # w_silah ve k_karakter küçük resimleri

const C_BG := Color("16241f")
const C_PANEL := Color("1d3029")
const C_LINE := Color("35544a")
const C_TEXT := Color("f3ead2")
const C_DIM := Color("a9bcae")
const C_GOLD := Color("f2a633")
const C_RED := Color("e5484d")
const C_TEAL := Color("5cc4b4")


func _ready() -> void:
	var c := ConfigFile.new()
	if c.load(PATH) == OK:
		for k in KEYS:
			set(k, c.get_value("a", k, get(k)))
	elif OS.has_feature("web"):
		kalite = 1
	if ad == "":
		ad = "Oyuncu%d" % (randi() % 90 + 10)
	_inputs()
	_make_theme()
	apply()


func save() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var c := ConfigFile.new()
	for k in KEYS:
		c.set_value("a", k, get(k))
	c.save(PATH)


func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(ses * ses, 0.0001)))
	if DisplayServer.get_name() == "headless":
		return
	RenderingServer.global_shader_parameter_set(&"ayrinti", 0.0 if kalite == 0 else 1.0)
	var vp := get_viewport()
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][kalite]
	if piksel > 0:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_NEAREST
		vp.scaling_3d_scale = 0.5 if piksel == 1 else 0.3334
	else:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = [0.62, 1.0, 1.0][kalite] * clampf(olcek, 0.5, 1.0)
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096][kalite], true)
	Engine.max_fps = [60 if kalite == 0 else 0, 30, 60][kare]
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if tam_ekran else DisplayServer.WINDOW_MODE_WINDOWED
	var cur := DisplayServer.window_get_mode()
	if tam_ekran and cur != want:
		DisplayServer.window_set_mode(want)
	elif not tam_ekran and cur == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(want)
	get_tree().call_group("cimen", "set_quality", kalite)
	get_tree().call_group("harita", "quality", kalite)


func _inputs() -> void:
	for q in TUSLAR:
		InputMap.add_action(q[0])
		_bind(q[0], int(tuslar.get(q[0], q[2])))
	for b in [["sonraki", MOUSE_BUTTON_WHEEL_DOWN], ["onceki", MOUSE_BUTTON_WHEEL_UP]]:
		InputMap.add_action(b[0])
		var e := InputEventMouseButton.new()
		e.button_index = b[1]
		InputMap.action_add_event(b[0], e)


func _bind(a: String, code: int) -> void:
	InputMap.action_erase_events(a)
	if code < 0:
		var m := InputEventMouseButton.new()
		m.button_index = -code as MouseButton
		InputMap.action_add_event(a, m)
		return
	var e := InputEventKey.new()
	e.physical_keycode = code as Key
	InputMap.action_add_event(a, e)


## Tuş değiştirir; aynı tuş başka eylemdeyse ikisi yer değiştirir.
func rebind(a: String, code: int) -> void:
	var old := _code(a)
	for q in TUSLAR:
		if q[0] != a and _code(q[0]) == code:
			tuslar[q[0]] = old
			_bind(q[0], old)
	tuslar[a] = code
	_bind(a, code)
	save()


func _code(a: String) -> int:
	for e in InputMap.action_get_events(a):
		if e is InputEventKey:
			return e.physical_keycode
		if e is InputEventMouseButton:
			return -e.button_index
	return 0


func key_name(a: String) -> String:
	var c := _code(a)
	if c < 0:
		return {-1: "Sol tık", -2: "Sağ tık", -3: "Orta tık"}.get(c, "Fare %d" % -c)
	return {KEY_SPACE: "Boşluk", KEY_CTRL: "Ctrl", KEY_ESCAPE: "Esc", KEY_TAB: "Tab", KEY_SHIFT: "Shift"}.get(c, OS.get_keycode_string(c as Key))


# -------------------------------------------------------------------- tema ---

## Klavye tuşu gibi duran, alt kenarı kalın köşeli kutu.
func box(bg: Color, line: Color, bottom: int = 3, pad: int = 14, w: int = 2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = line
	s.set_border_width_all(w)
	s.border_width_bottom = bottom
	s.set_corner_radius_all(0)
	s.anti_aliasing = false
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6 + bottom - 2
	return s


func _make_theme() -> void:
	var sf := FontFile.new()
	sf.load_dynamic_font("res://assets/yazi.bin")
	font = sf
	var ff := FontFile.new()
	ff.load_dynamic_font("res://assets/kenpixel.bin")
	ff.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	ff.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	ff.fallbacks = [sf]
	font_px = ff
	theme = Theme.new()
	theme.default_font = font
	theme.default_font_size = 20
	theme.set_color("font_color", "Label", C_TEXT)
	for t in ["Button", "OptionButton", "CheckButton"]:
		theme.set_stylebox("normal", t, box(C_LINE.darkened(0.15), C_LINE.lightened(0.18), 5))
		theme.set_stylebox("hover", t, box(C_LINE.lightened(0.08), C_GOLD, 5))
		theme.set_stylebox("pressed", t, box(C_PANEL, C_GOLD, 2))
		theme.set_stylebox("disabled", t, box(C_PANEL, C_LINE, 3))
		theme.set_stylebox("focus", t, box(Color(0, 0, 0, 0), C_GOLD, 5))
		theme.set_color("font_color", t, C_TEXT)
		theme.set_color("font_hover_color", t, Color.WHITE)
		theme.set_color("font_disabled_color", t, C_DIM.darkened(0.35))
	theme.set_stylebox("normal", "LineEdit", box(C_BG, C_LINE, 2))
	theme.set_stylebox("focus", "LineEdit", box(C_BG, C_GOLD, 2))
	theme.set_color("font_color", "LineEdit", C_TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", C_DIM.darkened(0.25))
	theme.set_stylebox("panel", "PanelContainer", box(Color(C_BG, 0.93), C_LINE, 3, 22))
	theme.set_stylebox("panel", "PopupMenu", box(C_BG, C_LINE, 3, 10))
	theme.set_stylebox("slider", "HSlider", box(C_BG, C_LINE, 2, 4))
	theme.set_stylebox("grabber_area", "HSlider", box(C_GOLD.darkened(0.2), C_GOLD, 2, 4))
	theme.set_stylebox("grabber_area_highlight", "HSlider", box(C_GOLD, C_GOLD, 2, 4))


func gold_button(b: Button) -> Button:
	b.add_theme_stylebox_override("normal", box(C_GOLD, C_GOLD.darkened(0.45), 6))
	b.add_theme_stylebox_override("hover", box(C_GOLD.lightened(0.25), C_GOLD.darkened(0.35), 6))
	b.add_theme_stylebox_override("pressed", box(C_GOLD.darkened(0.15), C_GOLD.darkened(0.5), 2))
	b.add_theme_stylebox_override("focus", box(Color(0, 0, 0, 0), C_TEXT, 6))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, Color("2a1a08"))
	return b
