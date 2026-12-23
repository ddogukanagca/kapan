extends CanvasLayer
## Oyun içi arayüz. Tek bir Control üzerine her karede çizilir; menüler ayrı düğümlerdir.

const Db := preload("res://scripts/db.gd")
const Rig := preload("res://scripts/rig.gd")

const RACE_W := 380.0
const C_GRASS := Color("6c9a4c")
const C_ROAD := Color("b08a5e")
const C_SAND := Color("dcc692")
const C_WATER := Color("3f8d9c")
const C_ROCK := Color("8b857c")

var game: Node
var root: Control
var draw: Control
var map: Control
var vig: ColorRect
var pause: Control
var end: Control

var _map_tex: ImageTexture
var _feed: Array = []            # [metin parçaları, zaman]
var _msgs: Array = []            # [metin, renk, zaman]
var _big := ["", 0.0, 0.0]
var _hit := 0.0
var _hit_head := false
var _hit_kill := false
var _hurt := 0.0
var _dirs: Array = []            # [saldıran, zaman]
var _hp_lag := 100.0
var _loot: Array = []            # [metin, zaman]
var _dead := {}
var _race := {}                  # id, list
var _race_x := 0.0
var _race_dir := 1.0
var _race_zone := 0.5
var _race_flash := 0.0
var _race_good := false
var _open := {}                  # sıradan çanta: {id, t}
var _hints := 16.0
var _warp := 0.0
var _durbun := false
var _maske: ArrayMesh
var _maske_boy := Vector2.ZERO
var _dr := 0.0
var _mr := 0.0
var _became := {}
var _was_locked := false


func setup(g: Node) -> void:
	game = g
	layer = 5
	root = Control.new()
	root.theme = Ayar.theme
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	vig = ColorRect.new()
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/hasar.gdshader")
	vig.material = sm
	root.add_child(vig)
	draw = Control.new()
	draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	draw.draw.connect(_draw_all)
	root.add_child(draw)
	map = Control.new()
	map.position = Vector2(24, 24)
	map.size = Vector2(216, 216)
	map.clip_contents = true
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map.draw.connect(_draw_map)
	root.add_child(map)
	_bake_map()


func _bake_map() -> void:
	var w: Node3D = game.world
	var im := Image.create(192, 192, false, Image.FORMAT_RGB8)
	var H: PackedFloat32Array = w.H
	var W: PackedByteArray = w.W
	var n: int = w.N
	for y in 192:
		for x in 192:
			var id := (maxi(y, 1) * n + maxi(x, 1)) * 2
			var h := H[id]
			var gx := h - H[id - 2]
			var gz := h - H[id - 2 * n]
			var col := C_GRASS
			if W[id * 2] > 115:
				col = C_ROAD
			if W[id * 2 + 1] > 128:
				col = C_SAND if h >= w.water_y else C_WATER
			if gx * gx + gz * gz > 2.4 or (x - 96) * (x - 96) + (y - 96) * (y - 96) > 5900:
				col = C_ROCK
			# ışık sol üstten: yükselti okunur
			var s := 1.0 + clampf((gx + gz) * 0.2, -0.3, 0.3)
			im.set_pixel(x, y, Color(col.r * s, col.g * s, col.b * s))
	for h in w.houses:
		var hf: Vector2 = h.half
		var r := Rect2i(Vector2i(((h.pos - hf) * 0.5).round()) + Vector2i(96, 96), Vector2i(hf.ceil()))
		im.fill_rect(r.grow(1), Color("3a2a22"))
		im.fill_rect(r, Color("c0543f") if h.kind in ["ev", "kulube", "konak", "ahir"] else Color("e5dccb"))
	if game.tk and game.tk.sade():
		im = _duvarlar(im)
	_map_tex = ImageTexture.create_from_image(im)


## Sniper haritaları: metre başına iki nokta, siperler ve setler tek tek okunur.
func _duvarlar(im: Image) -> Image:
	var w: Node3D = game.world
	im.resize(768, 768, Image.INTERPOLATE_NEAREST)
	var kar: bool = w.harita == "karkale"
	var kutu := func(c: Vector2, y: Vector2, col: Color) -> void:
		var a := ((c - y) * 2.0).round() + Vector2(384, 384)
		im.fill_rect(Rect2i(Vector2i(a), Vector2i((y * 4.0).round().max(Vector2(2, 2)))), col)
	kutu.call(Vector2.ZERO, w.yer.alan, Color("c3d0dd") if kar else Color("d9bf88"))
	for p in w._plat:
		kutu.call(p[0], p[1] + Vector2.ONE, Color("e9f0f6") if kar else Color("ecd9ab"))
	for s in w.solids:
		var b: AABB = s[0] * AABB(-s[1] * 0.5, s[1])
		if b.size.y > 0.6 and minf(b.size.x, b.size.z) < 20.0:
			kutu.call(Vector2(b.get_center().x, b.get_center().z), Vector2(b.size.x, b.size.z) * 0.5, Color("35556e") if kar else Color("7a4f33"))
	return im


# ------------------------------------------------------------------ olaylar ---

func big(s: String, t: float) -> void:
	_big = [s, t, t]


func msg(s: String, c: Color) -> void:
	_msgs.append([s, c, 4.0])
	if _msgs.size() > 3:
		_msgs.pop_front()


func hit(head: bool, kill: bool) -> void:
	_hit = 1.0
	_hit_head = head
	_hit_kill = kill


func hurt(dmg: float, by: int) -> void:
	_hurt = minf(_hurt + dmg / 35.0, 1.4)
	if by >= 0:
		_dirs.append([by, 1.3])


func feed(o: Node, v: Node, how: String) -> void:
	_feed.append([o, v, {alan = "fırtına", dusme = "düştü", ayrildi = "ayrıldı"}.get(how, how), 8.0])
	if _feed.size() > 6:
		_feed.pop_front()


func killed(v: Node) -> void:
	msg("%s elendi  •  toplam %d" % [v.ad, game.me.kills], Ayar.C_GOLD)


func loot(items: Array) -> void:
	for it in items:
		var s := str(it)
		_loot.append([Db.item_name(s), 4.0, Db.icon_of(s)])
	while _loot.size() > 7:
		_loot.pop_front()


func dead(o: Node, place: int) -> void:
	_dead = {by = o, place = place, t = 0.0}


func open_start(b: Node) -> void:
	if b.kind == 4:
		_open = {id = b.id, t = 0.0}
	elif b.kind == 1:
		_race = {id = b.id, list = []}
		_race_x = 0.0
		_race_dir = 1.0
		_race_zone = randf_range(0.35, 0.65)
	else:
		_open = {id = b.id, t = 0.0}


func race(id: int, l: Array) -> void:
	if _race.get("id", -1) == id:
		_race.list = l


func race_end(id: int) -> void:
	if _race.get("id", -1) == id:
		_race = {}
	if _open.get("id", -1) == id:
		_open = {}


func race_press() -> bool:
	var ok := absf(_race_x - _race_zone) < 0.105
	_race_flash = 1.0
	_race_good = ok
	if ok:
		var n := randf_range(0.14, 0.86)
		while absf(n - _race_zone) < 0.2:
			n = randf_range(0.14, 0.86)
		_race_zone = n
	return ok


# -------------------------------------------------------------------- döngü ---

func _process(dt: float) -> void:
	_big[1] -= dt
	_hit = maxf(_hit - dt * 4.5, 0.0)
	_hurt = maxf(_hurt - dt * 1.6, 0.0)
	_hints -= dt if game.phase == 1 else 0.0
	_warp = maxf(_warp - dt * 1.1, 0.0)
	if not _became.is_empty():
		_became.t += dt
		if _became.t > 4.2:
			_became = {}
	for i in range(_msgs.size() - 1, -1, -1):
		_msgs[i][2] -= dt
		if _msgs[i][2] <= 0.0:
			_msgs.remove_at(i)
	for i in range(_loot.size() - 1, -1, -1):
		_loot[i][1] -= dt
		if _loot[i][1] <= 0.0:
			_loot.remove_at(i)
	for a in [_feed, _dirs]:
		for i in range(a.size() - 1, -1, -1):
			a[i][-1] -= dt
			if a[i][-1] <= 0.0:
				a.remove_at(i)
	var me: Node = game.me
	_hp_lag = maxf(move_toward(_hp_lag, me.hp, dt * 45.0), me.hp)
	if not _race.is_empty():
		_race_x += _race_dir * dt * 1.15
		if _race_x > 1.0 or _race_x < 0.0:
			_race_dir = -_race_dir
			_race_x = clampf(_race_x, 0.0, 1.0)
	_race_flash = maxf(_race_flash - dt * 5.0, 0.0)
	if not _open.is_empty():
		_open.t += dt
	if not _dead.is_empty():
		_dead.t += dt
	# ekran kenarı: hasar, düşük can, alan dışı
	var z: Array = game.zone_now()
	var p := Vector2(me.global_position.x, me.global_position.z)
	var out: bool = me.alive and game.phase == 1 and p.distance_to(z[0]) > z[1]
	var low := clampf((38.0 - me.hp * 100.0 / me.max_hp) / 38.0, 0.0, 1.0) if me.alive else 0.0
	var m: ShaderMaterial = vig.material
	if out:
		m.set_shader_parameter("renk", Color("8a4fd0"))
		m.set_shader_parameter("guc", 0.9 + 0.15 * sin(Time.get_ticks_msec() * 0.005))
	else:
		m.set_shader_parameter("renk", Color("d92a2a"))
		m.set_shader_parameter("guc", _hurt + low * (0.55 + 0.12 * sin(Time.get_ticks_msec() * 0.007)))
	# zayıf bilgisayarda yazılar 15, küçük harita 10 kez yenilenir; isabet ve çanta oyunu hemen görünür
	_dr += dt
	_mr += dt
	var hafif: bool = Ayar.kalite == 0 or Ayar.zayif
	if not hafif or _dr > 0.06 or _hit > 0.8 or _warp > 0.0 or not _race.is_empty() or game.cam_ctl.scoped != _durbun:
		_dr = 0.0
		_durbun = game.cam_ctl.scoped
		draw.queue_redraw()
	if _mr > (0.095 if hafif else 0.033):
		_mr = 0.0
		map.queue_redraw()
	# tarayıcıda Esc önce fareyi bırakır, tuş oyuna ulaşmaz: fare bırakılınca menüyü aç
	var locked := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if OS.has_feature("web") and _was_locked and not locked and pause == null and end == null:
		toggle_pause()
	elif Input.is_action_just_pressed("menu") and end == null:
		toggle_pause()
	_was_locked = locked


# ------------------------------------------------------------------- çizim ---

func _t(p: Vector2, s: String, size: int, c: Color, al: int = 0, px: bool = false, w: float = -1.0) -> void:
	var f: Font = Ayar.font_px if px else Ayar.font
	if al != 0 and w < 0.0:
		var tw := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		p.x -= tw * (0.5 if al == 1 else 1.0)
	p = p.round()
	draw.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, w, size, 7, Color(0.05, 0.09, 0.07, 0.85 * c.a))
	draw.draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, w, size, c)


func _box(r: Rect2, bg: Color, line: Color, lw: float = 2.0) -> void:
	draw.draw_rect(r, bg)
	draw.draw_rect(Rect2(r.position, Vector2(r.size.x, lw)), line)
	draw.draw_rect(Rect2(r.position + Vector2(0, r.size.y - lw), Vector2(r.size.x, lw)), line)
	draw.draw_rect(Rect2(r.position, Vector2(lw, r.size.y)), line)
	draw.draw_rect(Rect2(r.position + Vector2(r.size.x - lw, 0), Vector2(lw, r.size.y)), line)


func _key(p: Vector2, s: String, c: Color = Ayar.C_TEXT) -> float:
	var w := maxf(Ayar.font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 14.0, 26.0)
	draw.draw_rect(Rect2(p, Vector2(w, 26)), c)
	draw.draw_rect(Rect2(p + Vector2(0, 22), Vector2(w, 4)), c.darkened(0.35))
	draw.draw_string(Ayar.font, (p + Vector2(0, 17)).round(), s, HORIZONTAL_ALIGNMENT_CENTER, w, 16, Ayar.C_BG)
	return w


func _draw_all() -> void:
	var S := draw.size
	var me: Node = game.me
	var c := S * 0.5
	if game.cam_ctl.scoped:
		_scope(S)
	_top(S)
	if game.md:
		game.md.hud_draw(self, S)
	if me.alive:
		if me.mode == Rig.Mode.GROUND and not me.frozen and not game.over:
			_cross(c)
			if not game.kova:
				_prompt(S)
			if game.cam_ctl.kur != "":
				_t(Vector2(c.x, S.y * 0.5 + 150), "Tekrar bas ya da sol tık: kur   •   Sağ tık: vazgeç" if game.cam_ctl.kur_ok else "Buraya sığmıyor", 19, Color(0.7, 1.0, 0.75) if game.cam_ctl.kur_ok else Ayar.C_RED.lightened(0.3), 1)
			elif game.cam_ctl.atlanir:
				_t(Vector2(c.x, S.y * 0.5 + 150), "%s  atla" % Ayar.key_name("zipla"), 19, Color(1, 1, 1, 0.8), 1)
		if game.phase == 1 and not game.kova:
			_vitals(S)
			_abilities(S)
		if not game.kova:
			_weapons(S)
		if me.mode != Rig.Mode.GROUND and not me.frozen:
			var alt: float = me.global_position.y - game.ground(me.global_position)
			_t(Vector2(c.x, S.y - 190), "%d m" % maxf(minf(alt, me.global_position.y - Db.ISLE_Y), 0.0), 34, Ayar.C_TEXT, 1, true)
			_t(Vector2(c.x, S.y - 156), "%s%s%s%s ile yönlen, ortadaki çantalara süzül" % [Ayar.key_name("ileri"), Ayar.key_name("sol"), Ayar.key_name("geri"), Ayar.key_name("sag")], 20, Ayar.C_TEXT, 1)
	elif not game.over:
		if game.tk:
			game.tk.dead_draw(self, S)
		else:
			_spectate(S)
	if game.phase == 0 and game.started:
		_isle_info(S)
	_dirs_draw(c)
	if not _race.is_empty():
		_race_draw(S)
	var y := S.y * 0.2
	for m in _msgs:
		_t(Vector2(c.x, y), m[0], 26, Color(m[1], clampf(m[2], 0.0, 1.0)), 1)
		y += 34
	if _big[1] > 0.0:
		var k: float = _big[1] / _big[2]
		# yazı boyu değil çizim büyütülür: her ayrı boy bellekte 2 MB'lık yeni bir yazı resmi bırakır
		draw.draw_set_transform(Vector2(c.x, S.y * 0.38), 0.0, Vector2.ONE * (1.0 + 0.45 * pow(k, 4.0)))
		_t(Vector2.ZERO, _big[0], 110, Color(Ayar.C_GOLD, minf(k * 3.0, 1.0)), 1, true)
		draw.draw_set_transform(Vector2.ZERO)
	y = S.y * 0.56
	for l in _loot:
		var a := clampf(l[1], 0.0, 1.0)
		_icon(l[2], Rect2(c.x + 350, y - 24, 54, 32), a)
		_t(Vector2(c.x + 412, y), l[0], 20, Color(Ayar.C_TEXT, a))
		y += 36
	if not game.started:
		_t(Vector2(c.x, S.y * 0.42), "Diğer oyuncular bekleniyor...", 30, Ayar.C_TEXT, 1)
	elif not Net.is_server() and Net.last_heard > 0 and Time.get_ticks_msec() - Net.last_heard > 2500 and not game.over:
		_t(Vector2(c.x, S.y * 0.3), "Bağlantı yavaş: oda sahibinden yanıt bekleniyor", 24, Ayar.C_RED.lightened(0.3), 1)
	if Input.is_action_pressed("tablo") and end == null:
		_table(S)
	elif _hints > 0.0 and me.alive and me.mode == Rig.Mode.GROUND and game.phase == 1:
		_help(S, clampf(_hints, 0.0, 1.0))
	if not _became.is_empty():
		_became_draw(S)
	if _warp > 0.0:
		_warp_draw(S)


func _top(S: Vector2) -> void:
	var n: int = game.alive_count()
	if not game.md:
		_box(Rect2(S.x - 176, 24, 152, 50), Color(Ayar.C_BG, 0.5), Color(Ayar.C_LINE, 0.6))
		_t(Vector2(S.x - 130, 60), str(n), 32, Ayar.C_TEXT, 1, true)
		_t(Vector2(S.x - 104, 57), "KALDI", 20, Ayar.C_TEXT)
	if game.phase == 1 and not game.md:
		_t(Vector2(S.x - 196, 58), "%d" % game.me.kills, 26, Ayar.C_GOLD, 2, true)
		_t(Vector2(S.x - 226, 56), "Eleme", 17, Ayar.C_DIM, 2)
	if Net.ping > 0:
		_t(Vector2(S.x - 24, 94), "%d ms%s" % [Net.ping, "  doğrudan" if Net.dogrudan() else ""], 14, Ayar.C_DIM if Net.ping < 160 else Ayar.C_RED.lightened(0.3), 2)
	# kim kimi neyle: silahın resmi
	var y := 124.0
	for f in _feed:
		var a := clampf(f[3], 0.0, 1.0)
		var x := S.x - 24.0
		var vn: String = f[1].ad
		var o: Node = f[0]
		var icon := "w_" + str(f[2])
		var has: bool = Ayar.icons.has(icon)
		var vw := Ayar.font.get_string_size(vn, 0, -1, 19).x
		var ow := Ayar.font.get_string_size(o.ad, 0, -1, 19).x if o and o != f[1] else 0.0
		var mid := 66.0 if has else Ayar.font.get_string_size(f[2], 0, -1, 16).x
		var w := vw + ow + mid + 34.0
		var mine: bool = o == game.me or f[1] == game.me
		draw.draw_rect(Rect2(x - w, y - 20, w, 30), Color(Ayar.C_BG, 0.45 * a))
		if mine:
			draw.draw_rect(Rect2(x - w, y - 20, 4, 30), Color(Ayar.C_GOLD, a))
		_t(Vector2(x - 8, y + 2), vn, 19, Color(Db.CHARS[f[1].ch].renk.lightened(0.4), a), 2)
		if has:
			_icon(icon, Rect2(x - 14 - vw - mid, y - 19, mid - 4, 28), a)
		else:
			_t(Vector2(x - 18 - vw, y + 1), f[2], 16, Color(Ayar.C_DIM, a), 2)
		if ow > 0.0:
			_t(Vector2(x - 22 - vw - mid, y + 2), o.ad, 19, Color(Db.CHARS[o.ch].renk.lightened(0.4), a), 2)
		y += 35
	var z: Dictionary = game.zone
	if z.i >= 0 and game.phase == 1 and not (game.md and game.md.kind != "salgin") and game.started:
		var r := Rect2(24, 246, 216, 32)
		var left: float = z.t0 - game.t
		var s := "Daralmaya"
		var col := Ayar.C_TEXT
		if z.t0 > 1e8:
			left = 0.0
		elif left < 0.0:
			left = z.t1 - game.t
			s = "Daralıyor"
			col = Color("d5b4f7")
		_box(r, Color(Ayar.C_BG, 0.5), Color(Ayar.C_LINE, 0.6))
		if left > 0.0:
			_t(r.position + Vector2(12, 23), s, 17, col)
			_t(r.position + Vector2(204, 24), "%d:%02d" % [int(left) / 60, int(left) % 60], 20, col, 2, true)
		else:
			_t(r.position + Vector2(12, 23), "Son alan", 17, col)


func _vitals(S: Vector2) -> void:
	var me: Node = game.me
	var w := 340.0
	var x := S.x * 0.5 - w * 0.5
	var y := S.y - 52.0
	_box(Rect2(x - 3, y - 3, w + 6, 30), Color(Ayar.C_BG, 0.5), Color(Ayar.C_LINE, 0.6))
	draw.draw_rect(Rect2(x, y, w * clampf(_hp_lag / me.max_hp, 0.0, 1.0), 24), Color("ffd9c4"))
	var hc := Color("f3ead2") if me.hp > me.max_hp * 0.38 else Ayar.C_RED
	draw.draw_rect(Rect2(x, y, w * clampf(me.hp / me.max_hp, 0.0, 1.0), 24), hc)
	for i in range(1, 10):
		draw.draw_rect(Rect2(x + w * i / 10.0 - 1, y, 2, 24), Color(0, 0, 0, 0.18))
	draw.draw_string(Ayar.font_px, Vector2(x + 10, y + 19).round(), str(ceili(me.hp)), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Ayar.C_BG if me.hp > me.max_hp * 0.14 else Color.WHITE)
	if me.armor > 0.5:
		draw.draw_rect(Rect2(x - 3, y - 14, w + 6, 9), Color(Ayar.C_BG, 0.5))
		draw.draw_rect(Rect2(x, y - 12, w * me.armor / Db.MAX_ARMOR, 5), Color("7fd0ff"))
	var bar := func(k: float, s: String, c: Color) -> void:
		var bx := S.x * 0.5 - 110
		var by := S.y * 0.5 + 92
		_box(Rect2(bx - 3, by - 3, 226, 14), Color(Ayar.C_BG, 0.6), Color(Ayar.C_LINE, 0.6))
		draw.draw_rect(Rect2(bx, by, 220 * clampf(k, 0, 1), 8), c)
		_t(Vector2(S.x * 0.5, by - 12), s, 18, Ayar.C_TEXT, 1)
	if me.heal_t > 0.0:
		bar.call(1.0 - me.heal_t / me.heal_max, Db.HEALS[me.heal_kind].ad + " kullanılıyor", Color("7fd06a"))
	elif me.reload_t > 0.0:
		bar.call(1.0 - me.reload_t / me.reload_max, "Ok takılıyor" if me.weapon() == "yay" else "Dolduruluyor", Ayar.C_GOLD)
	elif not _open.is_empty():
		bar.call(_open.t / Db.BAG_HOLD, "Çanta açılıyor", Ayar.C_TEAL)


func _weapons(S: Vector2) -> void:
	var me: Node = game.me
	var x1 := S.x - 24.0
	var y := S.y - 24.0
	# altta küçük kutular: bıçak ve bomba
	var tot: int = me.gren.el + me.gren.molotof + me.gren.sisb
	var sade: bool = game.tk != null and game.tk.sade()
	var small := [[2, "w_bicak", "", "silah3"]] if sade else [[3, "w_" + me.gren_sel if tot > 0 else "", str(me.gren[me.gren_sel]) if tot > 0 else "", "bomba"], [2, "w_bicak", "", "silah3"]]
	var x := x1
	for q in small:
		if q[0] == 3 and game.phase == 0:
			continue
		var sel: bool = me.cur == q[0] or game.phase == 0
		var r := Rect2(x - 96, y - 62, 96, 62)
		_box(r, Color(Ayar.C_BG, 0.55 if sel else 0.32), Color(Ayar.C_GOLD, 0.95) if sel else Color(Ayar.C_LINE, 0.55), 3.0 if sel else 2.0)
		if q[1] != "":
			_icon(q[1], r.grow(-9), 1.0 if sel else 0.8)
		_small_key(r.position + Vector2(5, 5), Ayar.key_name(q[3]), sel)
		if q[2] != "":
			_t(r.end - Vector2(8, 8), q[2], 18, Ayar.C_TEXT, 2, true)
		x -= 104
	y -= 72
	if game.phase == 0:
		return
	for i in [0] if sade else [1, 0]:
		var g: Variant = me.guns[i]
		var sel: bool = me.cur == i
		var w := 250.0 if sel else 200.0
		var h := 78.0 if sel else 56.0
		var r := Rect2(x1 - w, y - h, w, h)
		_box(r, Color(Ayar.C_BG, 0.55 if sel else 0.32), Color(Ayar.C_GOLD, 0.95) if sel else Color(Ayar.C_LINE, 0.55), 3.0 if sel else 2.0)
		_small_key(r.position + Vector2(5, 5), Ayar.key_name("silah%d" % (i + 1)), sel)
		if g != null:
			_icon("w_" + g.id, Rect2(r.position + Vector2(22, 5), Vector2(w - 98, h - 10)), 1.0 if sel else 0.8)
			_t(Vector2(x1 - 12, r.position.y + h * 0.5 + 6), str(g.mag), 32 if sel else 22, Ayar.C_TEXT if g.mag > 0 else Ayar.C_RED.lightened(0.2), 2, true)
			_t(Vector2(x1 - 12, r.end.y - 7), str(g.res), 16, Ayar.C_DIM, 2, true)
			if sel and not sade:
				_small_key(Vector2(r.position.x + 5, r.end.y - 25), Ayar.key_name("at"), false)
				_t(Vector2(r.position.x + 32, r.end.y - 10), "at", 13, Ayar.C_DIM)
		y -= h + 8


## Sol altta üç sade simge: kendi yeteneğin, bulduğun yetenek, can. Kutu ve yazı yok, göz yormaz.
func _abilities(S: Vector2) -> void:
	var me: Node = game.me
	if game.tk and game.tk.sade():
		return
	if game.tk and game.tk.kral_mi(me):
		game.tk.kral_ekran(self, S)
		return
	var own: String = Db.CHARS[me.ch].yetenek
	var heal_n: int = me.heals.sargi + me.heals.ilkyardim
	var big: bool = me.heals.ilkyardim > 0 and (me.hp < 55.0 or me.heals.sargi <= 0)
	var w := 46.0
	var x := 28.0
	var y := S.y - 88.0
	# eylem, simge, var mı, bekleme, bekleme süresi, sayı, etkin yetenek
	for q in [
		["yetenek", "s_y_" + own, true, me.ab_cd, Db.ABILITIES[own].bekleme, 0, own],
		["yetenek2", "s_y_" + me.ab2, me.ab2 != "", 0.0, 1.0, me.ab2_n if me.ab2_n > 1 else 0, me.ab2],
		["iyiles", "s_e_ilkyardim" if big else "s_e_sargi", heal_n > 0, 0.0, 1.0, heal_n, ""],
	]:
		var ready: bool = q[2] and q[3] <= 0.0 and (me.ab_gap <= 0.0 or q[0] == "iyiles")
		var a := 0.92 if ready else (0.35 if q[2] else 0.0)
		if q[2]:
			# ince koyu gölge: parlak çimende de seçilir
			for o in [Vector2(2, 2), Vector2(-1, 1), Vector2(0, -1)]:
				_icon(q[1], Rect2(Vector2(x, y) + o, Vector2(w, w)), a * 0.4, Color(0.03, 0.07, 0.05))
			_icon(q[1], Rect2(x, y, w, w), a)
		if q[3] > 0.0:
			_t(Vector2(x + w * 0.5, y + 32), str(ceili(q[3])), 22, Color(1, 1, 1, 0.85), 1, true)
			draw.draw_rect(Rect2(x, y + w + 3, w * (1.0 - q[3] / q[4]), 2), Color(1, 1, 1, 0.6))
		if q[6] != "" and me.has_eff(q[6]):
			draw.draw_rect(Rect2(x, y + w + 3, w * me.eff[q[6]] / Db.ABILITIES[q[6]].sure, 3), Ayar.C_GOLD)
		if q[5] > 0:
			_t(Vector2(x + w + 2, y + 14), str(q[5]), 14, Color(1, 1, 1, 0.8), 2, true)
		_t(Vector2(x + w * 0.5, y + w + 24), Ayar.key_name(q[0]), 15, Color(1, 1, 1, 0.75 if ready else 0.32), 1)
		x += w + 20.0


func _cross(c: Vector2) -> void:
	var me: Node = game.me
	if game.cam_ctl.scoped:
		return
	var bl: Vector3 = game.cam_ctl.blok
	if bl != Vector3.INF and not game.cam_ctl.cam.is_position_behind(bl):
		var q: Vector2 = game.cam_ctl.cam.unproject_position(bl) * draw.size / Vector2(draw.get_viewport_rect().size)
		for sg in [1.0, -1.0]:
			draw.draw_line(q + Vector2(-7, -7 * sg), q + Vector2(7, 7 * sg), Color(0, 0, 0, 0.6), 5.0)
			draw.draw_line(q + Vector2(-7, -7 * sg), q + Vector2(7, 7 * sg), Ayar.C_RED, 2.5)
	var col := Ayar.C_RED.lightened(0.15) if game.cam_ctl.aim_enemy else Color(Ayar.IMLEC[Ayar.imlec_renk], 0.95)
	var k: float = Ayar.imlec_boy
	var fv: float = game.cam_ctl.cam.fov
	var g: float = maxf(tan(deg_to_rad(me.spread_deg())) / tan(deg_to_rad(fv * 0.5)) * draw.size.y * 0.5, 3.0)
	if me.weapon() == "bicak" or me.cur == 3:
		draw.draw_rect(Rect2(c - Vector2(3, 3) * k, Vector2(6, 6) * k), Color(0, 0, 0, 0.6))
		draw.draw_rect(Rect2(c - Vector2(2, 2) * k, Vector2(4, 4) * k), col)
	else:
		for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			var r := Rect2(c + d * g, Vector2.ZERO).expand(c + d * (g + 10.0 * k)).grow(1.25 * k)
			draw.draw_rect(r.grow(1.0), Color(0, 0, 0, 0.5))
			draw.draw_rect(r, col)
		draw.draw_rect(Rect2(c - Vector2(1.5, 1.5) * k, Vector2(3, 3) * k), col)
	if _hit > 0.0:
		var hc := Ayar.C_RED if _hit_kill else (Ayar.C_GOLD if _hit_head else Color.WHITE)
		hc.a = minf(_hit * 1.6, 1.0)
		var o := 9.0 + (1.0 - _hit) * 4.0 + (5.0 if _hit_kill else 0.0)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			for q in 4:
				draw.draw_rect(Rect2(c + d * (o + q * 3.0) - Vector2(2, 2), Vector2(4, 4)), hc)


func _scope(S: Vector2) -> void:
	var c := S * 0.5
	var R := S.y * 0.44
	if _maske == null or _maske_boy != S:
		_maske = _maske_kur(S, c, R)
		_maske_boy = S
	draw.draw_mesh(_maske, null, Transform2D.IDENTITY, Color(0.02, 0.03, 0.03, 1.0))
	var l := Color(0.02, 0.03, 0.03, 0.85)
	draw.draw_rect(Rect2(c.x - R, c.y - 1, R - 14, 2), l)
	draw.draw_rect(Rect2(c.x + 14, c.y - 1, R - 14, 2), l)
	draw.draw_rect(Rect2(c.x - 1, c.y + 14, 2, R - 14), l)
	draw.draw_rect(Rect2(c - Vector2(2, 2), Vector2(4, 4)), Ayar.C_RED)
	if _hit > 0.0:
		draw.draw_rect(Rect2(c - Vector2(10, 10), Vector2(20, 20)), Color(Ayar.C_GOLD, _hit * 0.8), false, 3.0)


## Dürbünün karanlık çevresi: basamaklı daire. Ekran boyu değişmedikçe bir kez kurulur.
func _maske_kur(S: Vector2, c: Vector2, R: float) -> ArrayMesh:
	var st := 8.0
	var l: Array[Rect2] = [Rect2(0, 0, S.x, c.y - R), Rect2(0, c.y + R, S.x, S.y)]
	var y := c.y - R
	while y < c.y + R:
		var dy := y + st * 0.5 - c.y
		var hw := floorf(sqrt(maxf(R * R - dy * dy, 0.0)) / st) * st
		l.append(Rect2(0, y, c.x - hw, st + 0.5))
		l.append(Rect2(c.x + hw, y, S.x - c.x - hw, st + 0.5))
		y += st
	var V := PackedVector2Array()
	for r in l:
		var a := r.position
		var b := r.end
		V.append_array([a, Vector2(b.x, a.y), b, a, b, Vector2(a.x, b.y)])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _prompt(S: Vector2) -> void:
	var b: Node = game.near_bag()
	if b and b.kind == 4:
		_kit_card(S, b)
		return
	if not _race.is_empty() or not _open.is_empty() or game._my_bag >= 0 or b == null:
		return
	var s := "Çantayı aç (basılı tut)"
	if b.kind == 1:
		s = "Altın çanta: yarışa gir"
	elif b.kind == 2:
		s = "Düşen oyuncuyu yağmala (basılı tut)"
	elif b.kind == 3:
		s = "Al"
	var kn := Ayar.key_name("al")
	var iw := 84.0 if b.kind == 3 else 0.0
	var w := Ayar.font.get_string_size(s, 0, -1, 21).x + 38 + iw
	var x := S.x * 0.5 - w * 0.5
	var y := S.y * 0.62
	_key(Vector2(x, y), kn, Ayar.C_GOLD)
	_t(Vector2(x + 38, y + 20), s, 21, Ayar.C_TEXT)
	if b.kind == 3:
		_icon("w_" + b.item_hint.split(":")[1], Rect2(x + w - iw + 4, y - 8, 78, 42))


func _race_draw(S: Vector2) -> void:
	var l: Array = _race.list
	var h := 118.0 + maxi(l.size(), 1) * 30.0
	var x := S.x * 0.5 - RACE_W * 0.5
	var y := S.y * 0.60
	var r := Rect2(x - 22, y, RACE_W + 44, h)
	_box(r, Color(Ayar.C_BG, 0.93), Ayar.C_GOLD, 3.0)
	_t(Vector2(S.x * 0.5, y + 30), "ÇANTA YARIŞI", 21, Ayar.C_GOLD, 1)
	# zamanlama çubuğu
	var by := y + 46
	draw.draw_rect(Rect2(x, by, RACE_W, 26), Ayar.C_LINE.darkened(0.3))
	draw.draw_rect(Rect2(x + (_race_zone - 0.1) * RACE_W, by, 0.2 * RACE_W, 26), Color("7fd06a"))
	draw.draw_rect(Rect2(x + (_race_zone - 0.03) * RACE_W, by, 0.06 * RACE_W, 26), Color("b6f09a"))
	draw.draw_rect(Rect2(x + _race_x * RACE_W - 4, by - 6, 8, 38), Color.WHITE)
	if _race_flash > 0.0:
		draw.draw_rect(Rect2(x, by, RACE_W, 26), Color(Color("b6f09a") if _race_good else Ayar.C_RED, _race_flash * 0.6))
	_key(Vector2(x, by + 38), Ayar.key_name("al"), Ayar.C_GOLD)
	_t(Vector2(x + 36, by + 57), "Çizgi yeşildeyken bas, ilk dolduran alır", 16, Ayar.C_DIM)
	var yy := by + 74
	l = l.duplicate()
	l.sort_custom(func(a, b): return a[1] > b[1])
	for e in l:
		var f: Node = game.by_slot[e[0]]
		var c: Color = Db.CHARS[f.ch].renk.lightened(0.1)
		draw.draw_rect(Rect2(x + 120, yy + 4, RACE_W - 120, 18), Ayar.C_LINE.darkened(0.3))
		draw.draw_rect(Rect2(x + 120, yy + 4, (RACE_W - 120) * e[1], 18), c)
		_t(Vector2(x, yy + 20), "SEN" if f == game.me else f.ad, 18, Ayar.C_GOLD if f == game.me else Ayar.C_TEXT, 0, false, 114)
		yy += 30


func _dirs_draw(c: Vector2) -> void:
	for d in _dirs:
		var o: Node = game.by_slot.get(d[0])
		if o == null:
			continue
		var v: Vector3 = o.global_position - game.me.global_position
		var a: float = atan2(v.x, v.z) - game.cam_ctl.yaw + PI
		var dir := Vector2(-sin(a), -cos(a))
		var side := Vector2(-dir.y, dir.x)
		for i in range(-3, 4):
			var p := c + dir * (150.0 - absf(i) * 5.0) + side * i * 13.0
			draw.draw_rect(Rect2((p / 4.0).round() * 4.0 - Vector2(6, 6), Vector2(12, 12)), Color(Ayar.C_RED, minf(d[1], 0.9)))


func _spectate(S: Vector2) -> void:
	if _dead.is_empty():
		return
	var y := S.y * 0.30
	var a := clampf(_dead.t * 2.0, 0.0, 1.0)
	if _dead.t < 5.0:
		_t(Vector2(S.x * 0.5, y), "ELENDİN", 60, Color(Ayar.C_RED, a), 1)
		_t(Vector2(S.x * 0.5, y + 44), "%d. oldun" % _dead.place + ("  •  " + _dead.by.ad + (" verdi" if game.kova else " vurdu") if _dead.by else ""), 26, Color(Ayar.C_TEXT, a), 1)
	var tg: Node = game.cam_ctl.target
	if is_instance_valid(tg) and tg != game.me:
		_t(Vector2(S.x * 0.5, S.y - 78), "İzleniyor: " + tg.ad, 26, Ayar.C_TEXT, 1)
		_t(Vector2(S.x * 0.5, S.y - 48), "Sol tık: sonraki oyuncu   •   Esc: menü", 18, Ayar.C_DIM, 1)


func _help(S: Vector2, a: float) -> void:
	var y := 300.0
	var lines: Array = game.md.help_lines() if game.md else [["al", "Çanta aç, silah al"], ["yetenek", "Kendi yeteneğin"], ["yetenek2", "Bulduğun yetenek"], ["iyiles", "Can yenile"], ["at", "Silahı at"], ["doldur", "Doldur"], ["bomba", "Bomba"], ["comel", "Çömel (sessiz)"]]
	for e in lines:
		var w := _key(Vector2(24, y), Ayar.key_name(e[0]), Color(Ayar.C_TEXT, a))
		_t(Vector2(24 + w + 10, y + 20), e[1], 18, Color(Ayar.C_TEXT, a))
		y += 33


func _table(S: Vector2) -> void:
	var l: Array = game.fighters.duplicate()
	l.sort_custom(func(a, b): return a.kills > b.kills if a.alive == b.alive else a.alive)
	var rh := minf(34.0, (S.y - 140.0) / l.size())
	var r := Rect2(S.x * 0.5 - 290, S.y * 0.5 - (56 + l.size() * rh) * 0.5, 580, 62 + l.size() * rh)
	_box(r, Color(Ayar.C_BG, 0.85), Ayar.C_LINE)
	_t(r.position + Vector2(24, 34), "Oyuncu", 17, Ayar.C_DIM)
	_t(r.position + Vector2(330, 34), "Karakter", 17, Ayar.C_DIM)
	_t(r.position + Vector2(556, 34), "Eleme", 17, Ayar.C_DIM, 2)
	var y := r.position.y + 40 + rh * 0.7
	for f in l:
		var c := Ayar.C_TEXT if f.alive else Ayar.C_DIM.darkened(0.45)
		_t(Vector2(r.position.x + 24, y), f.ad + ("  (bot)" if f.is_bot else ""), 19, Ayar.C_GOLD if f == game.me and f.alive else c)
		_t(Vector2(r.position.x + 330, y), Db.CHARS[f.ch].tur, 18, c)
		_t(Vector2(r.position.x + 556, y), str(f.kills), 19, c, 2, true)
		y += rh


# ----------------------------------------------------------------- küçük harita ---

func _draw_map() -> void:
	var s := map.size
	var tg: Node = game.cam_ctl.target if is_instance_valid(game.cam_ctl.target) else game.me
	var p: Vector3 = tg.view_pos()
	var isle: bool = game.phase == 0 and not game.me.placed
	var span := 100.0 if isle else 130.0      # görünen metre
	var k := s.x / span
	var cen := Vector2(0, 0) if isle else Vector2(p.x, p.z)
	var to := func(w: Vector2) -> Vector2: return (w - cen) * k + s * 0.5
	if isle:
		map.draw_rect(Rect2(Vector2.ZERO, s), Color("86b7c9"))
		map.draw_circle(s * 0.5, Db.ISLE_R * k, Color("7d776f"))
		map.draw_circle(s * 0.5, (Db.ISLE_R - 2.0) * k, Color("6c9a4c"))
		for b in game.bags.values():
			var q: Vector2 = to.call(Vector2(b.ground.x, b.ground.z))
			map.draw_rect(Rect2(q - Vector2(6, 6), Vector2(12, 12)), Color("14211c"))
			map.draw_rect(Rect2(q - Vector2(4, 4), Vector2(8, 8)), Db.CHARS[b.ch].renk.lightened(0.1) if b.ch >= 0 else Color.WHITE)
	else:
		map.draw_rect(Rect2(Vector2.ZERO, s), Color("7d776f"))
		map.draw_texture_rect(_map_tex, Rect2(to.call(Vector2(-192, -192)), Vector2(384, 384) * k), false)
		map.draw_circle(to.call(game.world.fog_c), game.world.fog_r * k, Color(0.85, 0.9, 0.88, 0.45))
		var z: Array = game.zone_now()
		if game.zone.i >= 0:
			var nz: Array = game.zone_next()
			map.draw_arc(to.call(z[0]), maxf(z[1] * k, 1.0), 0, TAU, 96, Color("b07cf0"), 4.0)
			if nz[1] > 0.5:
				map.draw_arc(to.call(nz[0]), nz[1] * k, 0, TAU, 96, Color(1, 1, 1, 0.9), 2.0)
				# güvenli alan ekranda değilse yönünü göster
				var v: Vector2 = nz[0] - Vector2(p.x, p.z)
				if v.length() > nz[1]:
					var e := s * 0.5 + v.normalized() * (s.x * 0.5 - 16.0)
					map.draw_line(s * 0.5, e, Color(1, 1, 1, 0.55), 2.0)
		for b in game.bags.values():
			var q: Vector2 = to.call(Vector2(b.ground.x, b.ground.z))
			if b.kind == 1:
				q = q.clamp(Vector2(8, 8), s - Vector2(8, 8))
				map.draw_rect(Rect2(q - Vector2(6, 6), Vector2(12, 12)), Color("2a1a08"))
				map.draw_rect(Rect2(q - Vector2(4, 4), Vector2(8, 8)), Ayar.C_GOLD)
			elif Vector2(b.ground.x - p.x, b.ground.z - p.z).length() < 26.0:
				map.draw_rect(Rect2(q - Vector2(3, 3), Vector2(6, 6)), Color("2a1a08"))
				map.draw_rect(Rect2(q - Vector2(2, 2), Vector2(4, 4)), Color("f3ead2"))
		for sh in game.shots:
			var age: float = (Time.get_ticks_msec() - sh[1]) * 0.001
			if age < 1.6 and sh[0].distance_to(p) > 3.0:
				var q: Vector2 = to.call(Vector2(sh[0].x, sh[0].z)).clamp(Vector2(6, 6), s - Vector2(6, 6))
				map.draw_rect(Rect2(q - Vector2(4, 4), Vector2(8, 8)), Color(Ayar.C_RED, 1.0 - age / 1.6))
		for f in game.fighters:
			if f != tg and f.alive and f.has_eff("isaret"):
				var q: Vector2 = to.call(Vector2(f.global_position.x, f.global_position.z))
				map.draw_rect(Rect2(q - Vector2(5, 5), Vector2(10, 10)), Ayar.C_RED)
		if game.md:
			game.md.map_draw(map, to, p, s)
	var a: float = game.cam_ctl.yaw if tg == game.me else tg.yaw
	var d := Vector2(-sin(a), -cos(a))
	var n := Vector2(-d.y, d.x)
	var m: Vector2 = to.call(Vector2(p.x, p.z))
	map.draw_colored_polygon(PackedVector2Array([m + d * 12, m - d * 7 + n * 8, m - d * 7 - n * 8]), Color("14211c"))
	map.draw_colored_polygon(PackedVector2Array([m + d * 9, m - d * 5 + n * 5.5, m - d * 5 - n * 5.5]), Color.WHITE)
	map.draw_rect(Rect2(Vector2.ZERO, s), Color(Ayar.C_LINE, 0.8), false, 4.0)


# ------------------------------------------------------------------- menüler ---

func toggle_pause() -> void:
	if pause:
		pause.queue_free()
		pause = null
		game.cam_ctl.paused = false
		Ayar.save()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	game.cam_ctl.paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause = _center()
	var v := _panel(pause, 620)
	var go := Ayar.gold_button(Button.new())
	go.text = "Oyuna dön"
	go.pressed.connect(toggle_pause)
	v.add_child(go)
	v.add_child(preload("res://scripts/settings_box.gd").new())
	var ex := Button.new()
	ex.text = "Odadan çık"
	ex.pressed.connect(func() -> void: get_tree().root.get_node("Main").quit_to_menu())
	v.add_child(ex)
	go.grab_focus()


func _center() -> CenterContainer:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(c)
	return c


func _panel(par: Control, w: float) -> VBoxContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size.x = w
	par.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	return v


func _label(par: Control, s: String, size: int, c: Color = Ayar.C_TEXT) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	par.add_child(l)
	return l


func over(w: int) -> void:
	if pause:
		toggle_pause()
	_race = {}
	_open = {}
	await get_tree().create_timer(1.6).timeout
	if not is_inside_tree():
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	draw.visible = false
	map.visible = false
	end = _center()
	var v := _panel(end, 1080)
	if game.md:
		game.md.over_panel(self, v)
		_over_buttons(v)
		return
	var won: bool = w == game.me.slot
	var wf: Node = game.by_slot.get(w)
	_label(v, "KAZANDIN!" if won else ("%s kazandı" % wf.ad if wf else "Kazanan yok"), 42, Ayar.C_GOLD)
	var by_v := {}
	var of := {}
	for k in game.klog:
		by_v[k[0]] = k
		if k[1] >= 0 and k[1] != k[0]:
			if not of.has(k[1]):
				of[k[1]] = []
			of[k[1]].append(game.by_slot[k[0]].ad)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = minf(46.0 + game.fighters.size() * 41.0, 560.0)
	v.add_child(sc)
	var g := GridContainer.new()
	g.columns = 6
	g.add_theme_constant_override("h_separation", 26)
	g.add_theme_constant_override("v_separation", 3)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(g)
	for h in ["Sıra", "Oyuncu", "Kill", "Hasar", "Öldürdükleri", "Onu öldüren"]:
		_label(g, h, 16, Ayar.C_DIM)
	var l: Array = game.fighters.duplicate()
	l.sort_custom(func(a, b): return a.place < b.place)
	for f in l:
		var c := Ayar.C_GOLD if f == game.me else Ayar.C_TEXT
		_label(g, str(f.place), 19, c)
		var h := HBoxContainer.new()
		g.add_child(h)
		_pic(h, "k_%d" % f.ch, Vector2(38, 38))
		_label(h, f.ad + (" (bot)" if f.is_bot else ""), 19, c)
		_label(g, str(f.kills), 19, c)
		_label(g, str(roundi(f.dmg_done)), 19, c)
		var kl := _label(g, ", ".join(of.get(f.slot, ["-"])), 17, Ayar.C_TEXT if of.has(f.slot) else Ayar.C_DIM.darkened(0.4))
		kl.custom_minimum_size.x = 300
		kl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		kl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var d := HBoxContainer.new()
		g.add_child(d)
		if by_v.has(f.slot):
			var k: Array = by_v[f.slot]
			if Ayar.icons.has("w_" + k[2]):
				_pic(d, "w_" + k[2], Vector2(64, 32))
			else:
				_label(d, {alan = "Fırtına", dusme = "Düştü"}.get(k[2], k[2]), 17, Ayar.C_DIM)
			if k[1] >= 0 and k[1] != k[0]:
				_label(d, game.by_slot[k[1]].ad, 17, Ayar.C_TEXT)
		else:
			_label(d, "Hayatta kaldı" if f.slot == w else "-", 17, Color("7fd06a"))
	_over_buttons(v)


func _over_buttons(v: Control) -> void:
	if Net.is_server():
		var b := Ayar.gold_button(Button.new())
		b.text = "Odaya dön"
		b.pressed.connect(func() -> void: Net.end_match())
		v.add_child(b)
	else:
		_label(v, "Birazdan odaya dönülecek.", 17, Ayar.C_DIM)


## Işınlanma: ekran beyaz piksellerle dolar, yeni yerde açılır.
func warp() -> void:
	_warp = 1.0


func became(c: int) -> void:
	_became = {ch = c, t = 0.0}


func _icon(n: String, r: Rect2, a: float = 1.0, c: Color = Color.WHITE) -> void:
	if Ayar.icons.has(n):
		var tx: Texture2D = Ayar.icons[n]
		var s := tx.get_size()
		var k := minf(r.size.x / s.x, r.size.y / s.y)
		draw.draw_texture_rect(tx, Rect2(r.position + (r.size - s * k) * 0.5, s * k), false, Color(c, a))


func _isle_info(S: Vector2) -> void:
	var me: Node = game.me
	var left := maxf(3.0 + Db.PICK_TIME - game.t, 0.0)
	var picked := 0
	for f in game.fighters:
		picked += 1 if f.picked else 0
	var r := Rect2(S.x * 0.5 - 190, 22, 380, 74)
	_box(r, Color(Ayar.C_BG, 0.55), Color(Ayar.C_GOLD, 0.7))
	var s := "Karakter çantanı seç"
	if me.picked:
		s = "Başlangıç yerine gidiyorsun" if not me.placed else "Diğerleri seçiyor"
	_t(Vector2(S.x * 0.5, 52), s, 23, Ayar.C_TEXT, 1)
	_t(Vector2(S.x * 0.5 - 60, 84), "%d sn" % ceili(left), 22, Ayar.C_GOLD if left > 8.0 else Ayar.C_RED, 1, true)
	_t(Vector2(S.x * 0.5 + 66, 83), "%d / %d seçti" % [picked, game.fighters.size()], 18, Ayar.C_DIM, 1)


func _became_draw(S: Vector2) -> void:
	var a := clampf(_became.t * 4.0, 0.0, 1.0) * clampf(4.2 - _became.t, 0.0, 1.0)
	var C: Dictionary = Db.CHARS[_became.ch]
	var A2: Dictionary = Db.ABILITIES[C.yetenek]
	var y := S.y * 0.66
	_t(Vector2(S.x * 0.5, y), "%s oldun" % C.tur, 48, Color(C.renk.lightened(0.35), a), 1)
	_icon("y_" + C.yetenek, Rect2(S.x * 0.5 - 250, y + 14, 60, 60), a)
	_t(Vector2(S.x * 0.5 - 180, y + 40), A2.ad, 22, Color(Ayar.C_TEXT, a))
	_t(Vector2(S.x * 0.5 - 180, y + 66), A2.aciklama, 17, Color(Ayar.C_DIM, a))


func _warp_draw(S: Vector2) -> void:
	# 1 -> 0: beyaz kareler ortadan kenara doğru çözülür
	var q := 48.0
	var c := S * 0.5
	var m := c.length()
	for y in int(S.y / q) + 1:
		for x in int(S.x / q) + 1:
			var p := Vector2(x + 0.5, y + 0.5) * q
			var h := fposmod(sin(x * 12.9898 + y * 78.233) * 43758.5453, 1.0)
			var k := clampf((_warp * 1.7 - 0.5) + p.distance_to(c) / m * 0.45 - h * 0.35, 0.0, 1.0)
			if k > 0.02:
				var s := q * minf(k * 1.6, 1.0) + 1.0
				draw.draw_rect(Rect2(p - Vector2(s, s) * 0.5, Vector2(s, s)), Color(1.0, 0.99, 0.95, minf(k * 1.8, 1.0)))


func _small_key(p: Vector2, s: String, on: bool) -> void:
	var w := maxf(Ayar.font.get_string_size(s, 0, -1, 14).x + 10.0, 21.0)
	draw.draw_rect(Rect2(p, Vector2(w, 20)), Color(Ayar.C_GOLD if on else Ayar.C_TEXT, 0.92 if on else 0.6))
	draw.draw_string(Ayar.font, (p + Vector2(0, 15)).round(), s, HORIZONTAL_ALIGNMENT_CENTER, w, 14, Ayar.C_BG)


## Seçim adası: çantaya bakınca karakteri, gücünü ve içindekileri gösterir. Beğenmezsen yürü geç.
func _kit_card(S: Vector2, b: Node) -> void:
	var C: Dictionary = Db.CHARS[b.ch]
	var A2: Dictionary = Db.ABILITIES[C.yetenek]
	var w := 430.0
	var h := 232.0
	var x := S.x * 0.5 + 130.0
	var y := S.y * 0.5 - h * 0.5
	var col: Color = C.renk
	_box(Rect2(x, y, w, h), Color(Ayar.C_BG, 0.72), Color(col.lightened(0.2), 0.95), 3.0)
	draw.draw_rect(Rect2(x + 3, y + 3, w - 6, 92), Color(col.darkened(0.35), 0.55))
	_icon("k_%d" % b.ch, Rect2(x + 10, y + 4, 92, 92))
	_t(Vector2(x + 112, y + 44), C.ad, 32, Ayar.C_TEXT)
	_t(Vector2(x + 112, y + 74), C.tur, 19, col.lightened(0.5))
	_icon("y_" + C.yetenek, Rect2(x + 16, y + 106, 58, 58))
	_t(Vector2(x + 86, y + 126), "%s   %d sn" % [A2.ad, int(A2.bekleme)], 19, Ayar.C_TEXT)
	draw.draw_multiline_string(Ayar.font, Vector2(x + 86, y + 148).round(), A2.aciklama, HORIZONTAL_ALIGNMENT_LEFT, w - 100, 15, 3, Ayar.C_DIM)
	var k: float = clampf(_open.t / Db.PICK_HOLD, 0.0, 1.0) if not _open.is_empty() else 0.0
	draw.draw_rect(Rect2(x + 3, y + h - 45, (w - 6) * k, 42), Color(Ayar.C_GOLD, 0.4))
	_key(Vector2(x + 14, y + h - 37), Ayar.key_name("al"), Ayar.C_GOLD)
	_t(Vector2(x + 52, y + h - 17), "Basılı tut: bu karakteri al", 18, Ayar.C_TEXT)


func _pic(par: Control, n: String, s: Vector2) -> void:
	var t := TextureRect.new()
	t.texture = Ayar.icons.get(n)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = s
	par.add_child(t)
