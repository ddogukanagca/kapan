extends VBoxContainer
## Ayar kutusu: ana menüde ve oyun içi menüde aynısı kullanılır. Dört sekme: grafik, nişan, klavye, ses.

var _body: VBoxContainer
var _tabs: Array[Button] = []
var _wait := ""               # yeni tuşu beklenen eylem
var _wait_btn: Button


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	var h := HBoxContainer.new()
	add_child(h)
	for i in 4:
		var b := Button.new()
		b.text = ["Grafik", "Nişan", "Klavye", "Ses"][i]
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_open.bind(i))
		h.add_child(b)
		_tabs.append(b)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(500, 372)
	add_child(sc)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 9)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_body)
	_open(0)


func _open(i: int) -> void:
	_wait = ""
	for k in 4:
		_tabs[k].set_pressed_no_signal(k == i)
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	match i:
		0:
			_grafik()
		1:
			_slider("Fare hassasiyeti", "fare", 0.1, 3.0)
			_slider("Nişan alırken", "fare_nisan", 0.2, 2.0)
			_slider("Dürbünde", "fare_durbun", 0.2, 2.0)
			_slider("Görüş açısı", "fov", 60.0, 95.0, 1.0)
			_choice("Sağ tık nişan", "nisan_bas", ["Basılı tut", "Aç / kapa"])
			_choice("Dikey eksen", "ters_y", ["Normal", "Ters"])
			_choice("İmleç rengi", "imlec_renk", ["Beyaz", "Yeşil", "Mavi", "Sarı", "Pembe"])
			_slider("İmleç boyu", "imlec_boy", 0.5, 2.0)
		2:
			var info := Label.new()
			info.text = "Değiştirmek istediğine tıkla, sonra yeni tuşa ya da fare düğmesine bas."
			info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_theme_font_size_override("font_size", 16)
			info.add_theme_color_override("font_color", Ayar.C_DIM)
			_body.add_child(info)
			for q in Ayar.TUSLAR:
				var h := _row(q[1])
				var b := Button.new()
				b.text = Ayar.key_name(q[0])
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				b.pressed.connect(func() -> void:
					if _wait_btn and is_instance_valid(_wait_btn):
						_wait_btn.text = Ayar.key_name(_wait)
					_wait = q[0]
					_wait_btn = b
					b.text = "Tuşa bas...")
				h.add_child(b)
			var r := Button.new()
			r.text = "Tuşları sıfırla"
			r.pressed.connect(func() -> void:
				Ayar.tuslar = {}
				for q in Ayar.TUSLAR:
					Ayar._bind(q[0], q[2])
				Ayar.save()
				_open(2))
			_body.add_child(r)
		3:
			_slider("Ses", "ses", 0.0, 1.0)
			_slider("Ekran sarsıntısı", "sarsinti", 0.0, 1.0)
			if not OS.has_feature("web"):
				var h := _row("Site adresi")
				var e := LineEdit.new()
				e.text = Ayar.sunucu
				e.placeholder_text = "ornek.onrender.com"
				e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				e.text_changed.connect(func(s: String) -> void: Ayar.sunucu = s)
				h.add_child(e)


func _input(e: InputEvent) -> void:
	if _wait == "" or not (e is InputEventKey or e is InputEventMouseButton) or not e.pressed:
		return
	if e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		return      # tekerlek listeyi kaydırır ve silah değiştirir
	get_viewport().set_input_as_handled()
	var a := _wait
	_wait = ""
	if e is InputEventMouseButton:
		Ayar.rebind(a, -e.button_index)
	elif e.physical_keycode != KEY_ESCAPE:
		Ayar.rebind(a, e.physical_keycode)
	# liste kaydığı yerde kalsın
	var sc := _body.get_parent() as ScrollContainer
	var y := sc.scroll_vertical
	_open(2)
	await get_tree().process_frame
	sc.scroll_vertical = y


## Üç hazır düzey: tek tıkla seçilir. Elle seçilince oyun kendiliğinden değiştirmez.
func _grafik() -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	_body.add_child(h)
	for i in 3:
		var b := Button.new()
		b.text = ["Düşük", "Normal", "Yüksek"][i]
		b.custom_minimum_size.y = 58
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if Ayar.kalite == i:
			Ayar.gold_button(b)
		b.pressed.connect(func() -> void:
			Ayar.kalite = i
			Ayar.otomatik = false
			Ayar.apply()
			Ayar.save()
			_open(0))
		h.add_child(b)
	var l := Label.new()
	l.text = ["En akıcısı. Gölge, çimen ve çalı yok, uzak görüş kısa.", "Gölge, çimen ve parlama açık. Çoğu bilgisayar için.", "Uzak ve keskin gölgeler, sık çimen, pürüzsüz kenarlar."][Ayar.kalite]
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Ayar.C_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(l)
	_slider("Çözünürlük", "olcek", 0.5, 1.0)
	_choice("Kasınca düşür", "otomatik", ["Kapalı", "Açık"])
	_choice("Kare sınırı", "kare", ["Yok", "30", "60"])
	_choice("Piksel", "piksel", ["Net", "İnce piksel", "İri piksel"])
	_choice("Ekran", "tam_ekran", ["Pencere", "Tam ekran"])


func _row(name_: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	_body.add_child(h)
	var l := Label.new()
	l.text = name_
	l.custom_minimum_size.x = 190
	h.add_child(l)
	return h


func _slider(name_: String, key: String, lo: float, hi: float, step: float = 0.05) -> void:
	var h := _row(name_)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = Ayar.get(key)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(s)
	var v := Label.new()
	v.custom_minimum_size.x = 58
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var f := "%.0f" if step >= 1.0 else "%.2f"
	v.text = f % s.value
	h.add_child(v)
	s.value_changed.connect(func(x: float) -> void:
		Ayar.set(key, x)
		v.text = f % x
		if key in ["ses", "olcek"]:
			Ayar.apply())


func _choice(name_: String, key: String, opts: Array) -> void:
	var h := _row(name_)
	var o := OptionButton.new()
	for t in opts:
		o.add_item(t)
	o.selected = int(Ayar.get(key))
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(o)
	o.item_selected.connect(func(i: int) -> void:
		Ayar.set(key, i == 1 if Ayar.get(key) is bool else i)
		Ayar.apply())
