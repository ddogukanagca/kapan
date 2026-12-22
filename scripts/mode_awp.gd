extends "res://scripts/mode_takim.gd"
## Yalnız keskin nişancı, tur tur (kurallar BENIOKU.md'de). Ölen turun sonunu bekler, tur bitince herkes doğar.
## "awp": Mavi - Kırmızı. "awptek": herkes tek başına; her oyuncunun takımı kendi numarasıdır.

var tekp := {}                   # herkes tek: slot -> kazandığı tur
var son := {}                    # biten turun sonucu {w, yazi}
var _acik := false               # son saniyeler: herkes haritada


func tekli() -> bool:
	return kind == "awptek"


## Yetenek, bomba, sargı ve silah atma yok: yalnız nişan.
func sade() -> bool:
	return true


func eksik(_tm: int) -> bool:
	return false


func hazirla() -> void:
	for f in game.fighters:
		_isaretle(f)
		_donat(f)


# ------------------------------------------------------------------ doğma ---

func spots(n: int, seed_: int) -> Array:
	var c := [0, 0]
	var out: Array = []
	var l := _tek_sira(n, seed_)
	for i in n:
		if tekli():
			out.append(_yer3(l[i]))
			continue
		var tm: int = game.cfg.list[i].get("takim", i % 2)
		out.append(_yer3(_baslangic(tm, c[tm])))
		c[tm] += 1
	return out


## Herkes tek: birbirini görmeyen noktalar, her tur başka sırayla dağıtılır.
func _tek_sira(n: int, sd: int) -> Array:
	var h: Array = yer.tekli
	var l := h.slice(0, maxi(n, 12))
	var r := RandomNumberGenerator.new()
	r.seed = sd
	for i in range(l.size() - 1, 0, -1):
		var j := r.randi() % (i + 1)
		var t: Vector2 = l[i]
		l[i] = l[j]
		l[j] = t
	return l


func _isaretle(f: Node) -> void:
	if tekli():
		if f.tag:
			f.tag.visible = false
		return
	super(f)


func _donat(f: Node) -> void:
	f.armor = 0.0
	if f.local:
		f.guns = [{id = "sniper", mag = Db.WEAPONS.sniper.sarjor, res = K.mermi}, null]
		f.gren = {el = 0, molotof = 0, sisb = 0}
		f.heals = {sargi = 0, ilkyardim = 0}
		f.reload_t = 0.0
		f.cur = 2
		f.select(0)


func c_set(_slot: int, _i: int) -> void:
	pass


func interact(_pressed: bool) -> bool:
	return true


# ------------------------------------------------------------------- turlar ---

func s_go() -> void:
	game.started = true
	game.t = 0.0
	if game.server:
		_tur_baslat(0, GO)


func _tur_baslat(i: int, t0: float) -> void:
	if i > 0 and _mac_bitti():
		_bitir(_onde())
		return
	Net.to_all("s_md", ["s_tur", [i, [-1, -1], t0, 0, _rng.randi()]])


func _puanlar() -> Array:
	return tekp.values() if tekli() else puan


func _mac_bitti() -> bool:
	return tur + 1 >= K.azami or _puanlar().any(func(p): return p >= K.hedef)


## Önde olan takım (herkes tek: oyuncu). Eşitlikte önce vuruşa bakılır, o da eşitse -1.
func _onde() -> int:
	if tekli():
		var l: Array = game.fighters.duplicate()
		l.sort_custom(func(a, b): return _sira(a) > _sira(b))
		return l[0].slot if l.size() < 2 or _sira(l[0]) > _sira(l[1]) else -1
	if puan[0] != puan[1]:
		return 0 if puan[0] > puan[1] else 1
	return -1


func _sira(f: Node) -> int:
	return tekp.get(f.slot, 0) * 1000 + f.kills


func s_tur(i: int, kr: Array, t0: float, _h: int, sd: int) -> void:
	tur = i
	bas = t0
	krallar = kr
	bitti = false
	son = {}
	_acik = false
	dogus = {}
	_bot = {}
	var l := _tek_sira(game.fighters.size(), sd)
	var c := [sd % 5, sd % 5]
	var no := 0
	for f in game.fighters:
		var p: Vector3
		if tekli():
			p = _yer3(l[no])
			no += 1
		else:
			p = _yer3(_baslangic(f.takim, c[f.takim]))
			c[f.takim] += 1
		f.revive(f.ch, p, 0.0)
		f.rig.visible = true
		f.yaw = bakis(f, p)
		f.frozen = true
		_isaretle(f)
		_donat(f)
		if f.has_meta("bot"):
			f.get_meta("bot").sifirla()
	_coz = true
	game.hud._dead = {}
	game.cam_ctl.target = game.me
	game.cam_ctl.jump_to(game.me.yaw)
	game.hud.big("TUR %d" % (i + 1), 1.6)
	if i == 0:
		game.hud.msg("Yalnız sniper. Ölen tur bitince döner. %d tur kazanan maçı alır." % K.hedef, Ayar.C_TEXT)
	if game.log_on:
		print("%.1f TUR %d" % [game.t, i])


func oldu(f: Node, _o: Node, _how: String) -> void:
	Net.to_all("s_md", ["s_oldu", [f.slot, -1.0, 0]])


func hasar(f: Node, dmg: float, by: int, how: String) -> float:
	dmg = super(f, dmg, by, how)
	# tek atış: neresine değerse değsin düşürür
	return maxf(dmg, f.hp) if dmg > 0.0 and how == "sniper" and K.tek_atis else dmg


func _srv_awp(t: float, _step: float) -> void:
	if bitti or t < bas + 0.3:
		return
	var can := {}
	for f in game.fighters:
		if f.alive:
			can[f.takim] = can.get(f.takim, 0) + 1
	if can.size() <= 1:
		_tur_bitir(can.keys()[0] if can.size() == 1 else -1, "")
	elif t > bas + K.sure:
		# süre doldu: çok kişisi kalan alır, eşitse kimse almaz
		var w := -1
		if not tekli() and can[0] != can[1]:
			w = 0 if can[0] > can[1] else 1
		_tur_bitir(w, "Süre doldu")


func _srv_awptek(t: float, step: float) -> void:
	_srv_awp(t, step)


func _tur_bitir(w: int, neden: String) -> void:
	_next = game.t + K.goster
	Net.to_all("s_md", ["s_tur_sonu", [w, neden]])


func s_tur_sonu(w: int, neden: String) -> void:
	bitti = true
	var me: Node = game.me
	var yazi := "BERABERE"
	var renk := Ayar.C_TEXT
	if w >= 0 and tekli():
		tekp[w] = tekp.get(w, 0) + 1
		yazi = "TURU ALDIN!" if w == me.slot else "TURU ALAN: %s" % game.by_slot[w].ad
	elif w >= 0:
		puan[w] += 1
		yazi = "%s TURU ALDI" % ["MAVİ", "KIRMIZI"][w]
		renk = RENK[w].lightened(0.2)
	if w >= 0 and w == me.takim:
		renk = Ayar.C_GOLD
	son = {w = w, yazi = yazi, neden = neden, renk = renk}
	Sfx.ui("kazandin", -6.0 if w == me.takim else -12.0, 1.1 if w == me.takim else 0.8)
	if game.log_on:
		print("%.1f TUR SONU %d süre %.0f %s puan %s" % [game.t, w, game.t - bas, neden, str(tekp if tekli() else puan)])


func _physics_process(dt: float) -> void:
	super(dt)
	if game.started and not _acik and not bitti and game.t > bas + K.sure - K.acik:
		_acik = true
		game.hud.msg("Son %d saniye: herkes haritada görünüyor." % int(K.acik), Ayar.C_GOLD)
		Sfx.ui("uyari", -8.0, 1.2)


func _process(_dt: float) -> void:
	if not game.started or game.hud == null:
		return
	var me: Node = game.me
	for f in game.fighters:
		if f.tag:
			f.tag.visible = f.alive and f != me and (not me.alive or (not tekli() and f.takim == me.takim))


# ------------------------------------------------------------------- botlar ---

## Siperden sipere dolaşır; süre ilerledikçe ortaya, sonra karşıya sokulur.
func _bot_awp(f: Node, B: Dictionary) -> Variant:
	var p := Vector2(f.position.x, f.position.z)
	if B.has("h") and game.t < B.t and p.distance_to(B.h) > 2.5:
		return Vector3(B.h.x, 0, B.h.y)
	var L: Vector2 = yer.alan
	var ileri := clampf((game.t - bas) / (K.sure * 0.7), 0.0, 1.0)
	for i in 12:
		var q := Vector2(_rng.randf_range(-L.x + 3.0, L.x - 3.0), _rng.randf_range(-L.y + 3.0, L.y - 3.0))
		if tekli():
			q *= 1.0 - ileri * 0.5
			if q.distance_to(p) > 34.0:
				continue
		else:
			var yon := -1.0 if f.takim == 0 else 1.0
			q.x = yon * lerpf(L.x - 8.0, -L.x * 0.6, ileri) + _rng.randf_range(-13.0, 13.0)
		if absf(q.x) < L.x - 2.0 and game.nav.reachable(Vector3(q.x, 0, q.y), 1.5):
			B.h = q
			break
	B.t = game.t + _rng.randf_range(5.0, 11.0)
	return Vector3(B.h.x, 0, B.h.y) if B.has("h") else null


func _bot_awptek(f: Node, B: Dictionary) -> Variant:
	return _bot_awp(f, B)


# -------------------------------------------------------------------- ekran ---

func hud_draw(h: Node, S: Vector2) -> void:
	var me: Node = game.me
	var cx := S.x * 0.5
	var t: float = game.t
	var ayakta: int = game.fighters.filter(func(f): return f.alive).size()
	if tekli():
		var en: Node = null
		for f in game.fighters:
			if f != me and (en == null or _sira(f) > _sira(en)):
				en = f
		for i in 2:
			var r := Rect2(cx - 158 + i * 236, 20, 80, 52)
			h._box(r, Color(Ayar.C_BG, 0.6), Color(Ayar.C_GOLD if i == 0 else Ayar.C_LINE, 0.8), 2.0)
			h._t(r.position + Vector2(40, 38), str(tekp.get((me if i == 0 else en).slot, 0)), 34, Ayar.C_GOLD if i == 0 else Color.WHITE, 1, true)
		h._t(Vector2(cx - 118, 92), "Sen", 15, Ayar.C_DIM, 1)
		h._t(Vector2(cx + 118, 92), en.ad, 15, Ayar.C_DIM, 1)
	else:
		for tm in 2:
			var r := Rect2(cx - 158 + tm * 236, 20, 80, 52)
			h._box(r, Color(RENK[tm].darkened(0.45), 0.72), Color(RENK[tm], 0.9), 3.0 if tm == me.takim else 1.0)
			h._t(r.position + Vector2(40, 38), str(puan[tm]), 34, Color.WHITE, 1, true)
			# ayakta kalanlar: takım renginde kareler
			var uye := takim(tm)
			var x0 := cx - 118 + tm * 236 - uye.size() * 6.0
			for i in uye.size():
				h.draw.draw_rect(Rect2(x0 + i * 12.0, 78, 9, 9), RENK[tm] if uye[i].alive else Color(Ayar.C_BG, 0.55))
	h._box(Rect2(cx - 74, 20, 148, 52), Color(Ayar.C_BG, 0.55), Color(Ayar.C_LINE, 0.6))
	h._t(Vector2(cx, 58), _dk(minf(bas + K.sure - t, K.sure)), 32, Ayar.C_GOLD if _acik else Ayar.C_TEXT, 1, true)
	h._t(Vector2(cx, 94), "%d kişi kaldı" % ayakta if tekli() else "Tur %d" % (tur + 1), 17, Ayar.C_TEXT, 1)
	if not son.is_empty() and not game.over:
		h._t(Vector2(cx, S.y * 0.3), son.yazi, 54, son.renk, 1)
		h._t(Vector2(cx, S.y * 0.3 + 36), (son.neden + "  •  " if son.neden != "" else "") + "Herkes geri doğuyor", 20, Ayar.C_TEXT, 1)


func dead_draw(h: Node, S: Vector2) -> void:
	if not son.is_empty():
		return
	var o: Node = h._dead.get("by")
	if h._dead.get("t", 0.0) < 3.5:
		h._t(Vector2(S.x * 0.5, S.y * 0.24), "VURULDUN", 46, Ayar.C_RED, 1)
		if o and o != game.me:
			if not h._dead.has("m"):
				h._dead.m = int(o.global_position.distance_to(game.me.global_position))
			h._t(Vector2(S.x * 0.5, S.y * 0.24 + 34), "%s vurdu, %d metreden" % [o.ad, h._dead.m], 20, Ayar.C_TEXT, 1)
	h._t(Vector2(S.x * 0.5, S.y - 70), "Tur bitince döneceksin", 22, Ayar.C_GOLD, 1)
	var tg: Node = game.cam_ctl.target
	if is_instance_valid(tg) and tg != game.me:
		h._t(Vector2(S.x * 0.5, S.y - 40), "İzleniyor: %s   •   Sol tık: sonraki" % tg.ad, 18, Ayar.C_DIM, 1)


func help_lines() -> Array:
	return [["nisan", "Dürbün"], ["doldur", "Doldur"], ["comel", "Çömel: dürbün az sallanır"], ["zipla", "Zıpla, engelden atla"], ["tablo", "Skor tablosu"]]


func map_draw(map: Control, to: Callable, _p: Vector3, s: Vector2) -> void:
	var me: Node = game.me
	for f in game.fighters:
		var bizden: bool = f.takim == me.takim
		if not f.alive or f == me or not (bizden or _acik):
			continue
		var q: Vector2 = to.call(Vector2(f.global_position.x, f.global_position.z))
		q = q.clamp(Vector2(8, 8), s - Vector2(8, 8))
		map.draw_rect(Rect2(q - Vector2(4, 4), Vector2(8, 8)), Color("14211c"))
		map.draw_rect(Rect2(q - Vector2(3, 3), Vector2(6, 6)), Ayar.C_RED if tekli() else RENK[f.takim])


func over_panel(h: Node, v: Control) -> void:
	var me: Node = game.me
	var w: int = sonuc.get("w", -1)
	var yazi := "BERABERE"
	if w >= 0:
		yazi = ("KAZANDIN!" if w == me.slot else "%s kazandı" % game.by_slot[w].ad) if tekli() else ("KAZANDINIZ!  " if w == me.takim else "") + "%s takım kazandı" % AD[w]
	h._label(v, yazi, 42, Ayar.C_GOLD if w == me.takim else Ayar.C_TEXT)
	h._label(v, "%d tur oynandı" % (tur + 1) if tekli() else "%s %d  -  %d %s" % [AD[0], puan[0], puan[1], AD[1]], 24)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = minf(46.0 + game.fighters.size() * 41.0, 520.0)
	v.add_child(sc)
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 40)
	g.add_theme_constant_override("v_separation", 3)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(g)
	for b in ["Oyuncu", "Tur" if tekli() else "Takım", "Kill", "Ölüm"]:
		h._label(g, b, 16, Ayar.C_DIM)
	var l: Array = game.fighters.duplicate()
	l.sort_custom(func(a, b): return _sira(a) > _sira(b) if tekli() or a.takim == b.takim else a.takim < b.takim)
	for f in l:
		var c := Ayar.C_GOLD if f == me else Ayar.C_TEXT
		var hb := HBoxContainer.new()
		g.add_child(hb)
		h._pic(hb, "k_%d" % f.ch, Vector2(38, 38))
		h._label(hb, f.ad + (" (bot)" if f.is_bot else ""), 19, c)
		if tekli():
			h._label(g, str(tekp.get(f.slot, 0)), 19, c)
		else:
			h._label(g, AD[f.takim], 18, RENK[f.takim].lightened(0.2))
		h._label(g, str(f.kills), 19, c)
		h._label(g, str(olum.get(f.slot, 0)), 19, c)
