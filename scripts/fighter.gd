extends CharacterBody3D
## Bir oyuncu. "local" ise bu bilgisayar yönetir (insan ya da bot),
## değilse ağdan gelen konumlar arasında yumuşak geçiş yapar.

const Db := preload("res://scripts/db.gd")
const Rig := preload("res://scripts/rig.gd")

var game: Node
var slot := 0
var ad := ""
var ch := Db.ROOKIE
var is_bot := false
var picked := false          # karakter çantasını aldı
var placed := false          # başlangıç yerine ışınlandı
var local := false
var mine := false            # ekrandaki oyuncu

var hp := Db.MAX_HP
var armor := 0.0
var alive := true
var mode: int = Rig.Mode.FREEFALL
var frozen := true
var rig: Rig
var tag: Label3D

# --- giriş (insan ya da bot doldurur) ---
var in_move := Vector2.ZERO    # x sağ, y ileri
var yaw := 0.0
var pitch := 0.0
var in_jump := false
var in_sprint := false
var in_crouch := false
var in_aim := false
var in_fire := false
var in_fire_new := false
var aim_dir := Vector3.FORWARD
var aim_from := Vector3.INF           # merminin çıkışı (INF: göz; botlar)
var aim_uzak := 0.0                   # imlecin gösterdiği noktanın uzaklığı (0: bilinmiyor)

# --- envanter (yalnızca yöneten bilgisayarda doğru) ---
var guns: Array = [null, null]        # {id, mag, res}
var cur := 2                          # 0-1 silah, 2 bıçak, 3 bomba
var gren := {el = 0, molotof = 0, sisb = 0}
var gren_sel := "el"
var heals := {sargi = 0, ilkyardim = 0}
var ab_cd := 0.0
var ab2 := ""                         # çantadan çıkan yetenek
var ab2_n := 0
var ab_gap := 0.0                     # iki yetenek arası ortak bekleme

var hat := preload("res://scripts/net.gd").Hat.new()   # oda sahibinde: bu oyuncudan gelen konumların düzeni
var _dur_n := 0
var fire_cd := 0.0
var reload_t := 0.0
var reload_max := 1.0
var heal_t := 0.0
var heal_max := 1.0
var heal_kind := ""
var bloom := 0.0
var hot := 0.0                        # son ateşten beri: silahı kaldırık tutar
var eff := {}                         # yetenek -> kalan süre
var takim := -1                       # takım modlarında 0 mavi, 1 kırmızı
var max_hp := Db.MAX_HP
var item := ""                        # kovalamaca eşyası
var item_n := 0
var stamina := 4.0                    # kovalayanın nefesi (sn)
var winded := false
var slow_t := 0.0

var kills := 0
var dmg_done := 0.0
var place := 0

var _atla := 0.0                      # engelden atlama: kalan süre
var _atla_sure := 0.5
var _atla_yol: Array = []
var _press := 0.0                     # basılan ateş tuşu bu süre boyunca hatırlanır
var _dash := 0.0
var _dash_v := Vector3.ZERO
var _was_floor := false
var _fall_v := 0.0
var _wpn_net := "bicak"
var _crouch_net := false
var _aim_net := false
var _floor_net := true
var _vel_net := Vector3.ZERO
var _buf: Array = []                  # [t, pos, yaw, pitch, vel]
var _prev := Vector3.ZERO
var _cshape: CapsuleShape3D
var _cs: CollisionShape3D
var _step_q := 0.0
var _place_t := 0.0
var _place_p := Vector3.ZERO
var _lod_n := 0
var _lod_dt := 0.0
var _stagger := 0.0


func setup(g: Node, info: Dictionary, spawn: Vector3) -> void:
	game = g
	slot = info.slot
	ad = info.ad
	is_bot = info.bot
	name = "F%d" % slot
	position = spawn
	_prev = spawn
	yaw = atan2(spawn.x, spawn.z)
	collision_layer = 2
	collision_mask = 5
	floor_max_angle = deg_to_rad(50)
	floor_snap_length = 0.45
	safe_margin = 0.02
	_cshape = CapsuleShape3D.new()
	_cshape.radius = 0.34
	_cshape.height = 1.7
	_cs = CollisionShape3D.new()
	_cs.shape = _cshape
	_cs.position.y = 0.85
	add_child(_cs)
	_make_rig()
	if not mine:
		tag = Label3D.new()
		tag.text = ad
		tag.font = Ayar.font
		tag.font_size = 40
		tag.outline_size = 12
		tag.pixel_size = 0.004
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.modulate = Db.CHARS[ch].renk.lightened(0.45)
		tag.visible = false
		tag.top_level = true
		add_child(tag)


func _make_rig() -> void:
	if rig:
		rig.queue_free()
	rig = Rig.new()
	rig.top_level = true
	add_child(rig)
	rig.build(ch)
	rig.position = global_position
	rig.step_cb = _on_step
	rig.set_weapon("bicak")


## Çantayı alan çaylak o karaktere dönüşür.
func become(c: int) -> void:
	ch = c
	picked = true
	frozen = true
	velocity = Vector3.ZERO
	_make_rig()
	rig.squash(-0.3)
	if tag:
		tag.modulate = Db.CHARS[ch].renk.lightened(0.45)


func teleport(p: Vector3, y: float) -> void:
	global_position = p
	_prev = p
	yaw = y
	pitch = 0.0
	velocity = Vector3.ZERO
	mode = Rig.Mode.GROUND
	_was_floor = true
	_buf.clear()
	_place_t = 1.2
	_place_p = p
	rig.position = p


# ------------------------------------------------------------------- durum ---

func weapon() -> String:
	if not local:
		return _wpn_net
	if mode != Rig.Mode.GROUND:
		return "bicak"
	if cur < 2 and guns[cur] != null:
		return guns[cur].id
	if cur == 3:
		return gren_sel
	return "bicak"


func crouched() -> bool:
	if _atla > 0.0:
		return true
	return in_crouch if local else _crouch_net


func aiming() -> bool:
	return (in_aim and reload_t <= 0.0 and heal_t <= 0.0) if local else _aim_net


func eye() -> Vector3:
	return global_position + Vector3(0, 1.08 if crouched() else 1.42, 0)


## Merminin çıktığı yer: oyuncuda kamera çizgisinin omuz hizası, botlarda göz.
func fire_from() -> Vector3:
	return aim_from if aim_from != Vector3.INF and aim_from.distance_to(eye()) < 2.0 else eye()


## Düşüşü karşılayan kaldırma açısı: mermi ve ok, imlecin gösterdiği uzaklıkta tam hedefe varır.
func zero(w: String) -> float:
	return Db.zero_angle(w, aim_uzak if aim_uzak > 0.0 else 25.0)


## Şu anki hız; başka bilgisayardaki oyuncunun hızı ağdan gelir.
func hiz() -> Vector3:
	return velocity if local else _vel_net


func chest() -> Vector3:
	return global_position + Vector3(0, 0.75 if crouched() else 0.95, 0)


func has_eff(k: String) -> bool:
	return eff.get(k, 0.0) > 0.0


func hidden_from_bots() -> bool:
	return has_eff("gorunmez")


func silent() -> bool:
	return has_eff("sessiz")


func view_pos() -> Vector3:
	return rig.position


# ----------------------------------------------------------------- hareket ---

func _physics_process(dt: float) -> void:
	for k in eff.keys():
		eff[k] -= dt
		if eff[k] <= 0.0:
			eff.erase(k)
			_eff_end(k)
	_place_t = maxf(_place_t - dt, 0.0)
	if not alive:
		return
	if local:
		_prev = global_position
		if not frozen:
			_simulate(dt)
			_actions(dt)
		_height()
	else:
		_remote()


func _height() -> void:
	var h := 1.25 if crouched() else 1.7
	if absf(_cshape.height - h) > 0.01:
		_cshape.height = h
		_cs.position.y = h * 0.5


## Önünde atlanabilecek alçak bir engel ya da pencere var mı? {tepe, son, ust} ya da boş.
## Camın altı 0,95 m, boşluğu 1,2 m: karakter çömelik geçer.
func atlama_bul() -> Dictionary:
	if mode != Rig.Mode.GROUND or frozen or _atla > 0.0 or heal_t > 0.0:
		return {}
	var dir := Basis(Vector3.UP, yaw) * Vector3(in_move.x, 0, -in_move.y)
	if dir.length() < 0.2:
		dir = Basis(Vector3.UP, yaw) * Vector3.FORWARD
	dir = dir.normalized()
	var sp := get_world_3d().direct_space_state
	var p := global_position
	var d := INF
	for y in [0.4, 0.8]:
		var h := sp.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, y, 0), p + Vector3(0, y, 0) + dir * 1.25, 4))
		if not h.is_empty():
			d = minf(d, Vector2(h.position.x - p.x, h.position.z - p.z).length())
	if d == INF:
		return {}
	var ust := _yuzey(sp, p + dir * (d + 0.12), p.y + 1.55, p.y + 0.3)
	if ust == -INF or ust - p.y < 0.45:
		return {}
	var tepe := p + dir * (d + 0.12)
	tepe.y = ust + 0.04
	if not _sigar(sp, tepe, 1.05, 0.27):
		return {}
	# arkası: engel bitiyorsa öteye, bitmiyorsa (ya da arkası uçurumsa) üstüne
	var ustte := tepe + dir * 0.3
	var durulur: bool = absf(_yuzey(sp, ustte, ust + 0.4, ust - 0.3) - ust) < 0.2 and _sigar(sp, ustte, 1.22, 0.3)
	for k in range(1, 7):
		var q := p + dir * (d + 0.12 + 0.25 * k)
		var y := _yuzey(sp, q, ust + 0.4, p.y - 3.4)
		if y == -INF:
			break
		if y < ust - 0.35:
			if durulur and y < ust - 1.6:
				break
			var son := q + dir * 0.42
			var yy := _yuzey(sp, son, ust + 0.4, p.y - 3.4)
			if yy > -INF:
				son.y = yy + 0.03
				if _sigar(sp, son, 1.22, 0.32):
					return {tepe = tepe, son = son, ust = ust - p.y}
			break
	if durulur:
		return {tepe = tepe, son = ustte, ust = ust - p.y}
	return {}


func _yuzey(sp: PhysicsDirectSpaceState3D, q: Vector3, y0: float, y1: float) -> float:
	var h := sp.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x, y0, q.z), Vector3(q.x, y1, q.z), 5))
	return -INF if h.is_empty() else h.position.y


func _sigar(sp: PhysicsDirectSpaceState3D, ayak: Vector3, boy: float, r: float) -> bool:
	var c := CapsuleShape3D.new()
	c.radius = r
	c.height = boy
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = c
	q.collision_mask = 5
	q.transform.origin = ayak + Vector3(0, boy * 0.5 + 0.04, 0)
	return sp.intersect_shape(q, 1).is_empty()


func _atlama_basla(a: Dictionary) -> void:
	_atla_yol = [global_position, a.tepe, a.son]
	_atla_sure = (0.36 + a.ust * 0.12) * (game.kova.atlama_k(self) if game.kova else 1.0)
	_atla = _atla_sure
	in_jump = false
	rig.squash(-0.2)
	if not silent():
		Sfx.at("zipla", position)


## Atlayış: engelin tepesinden geçen eğri. Bitince koşusuna devam eder.
func _atlama_yurut(dt: float) -> void:
	_atla -= dt
	var k := clampf(1.0 - _atla / _atla_sure, 0.0, 1.0)
	var a: Vector3 = _atla_yol[0]
	var t: Vector3 = _atla_yol[1]
	var b: Vector3 = _atla_yol[2]
	var once := global_position
	# yarısında tepede, sonra iner
	var q := a.lerp(t, k * 2.0) if k < 0.5 else t.lerp(b, k * 2.0 - 1.0)
	q.y = lerpf(a.y, t.y, sin(minf(k * 2.0, 1.0) * PI * 0.5)) if k < 0.5 else lerpf(t.y, b.y, pow(k * 2.0 - 1.0, 1.8))
	global_position = q
	velocity = (q - once) / maxf(dt, 0.001)
	if _atla <= 0.0:
		global_position = b
		velocity = Vector3(velocity.x, 0, velocity.z).limit_length(Db.WALK)
		_was_floor = false
		_fall_v = 0.0


func _simulate(dt: float) -> void:
	if _atla > 0.0:
		_atlama_yurut(dt)
		in_jump = false
		return
	if in_jump and _dash <= 0.0 and mode == Rig.Mode.GROUND:
		var a := atlama_bul()
		if not a.is_empty():
			_atlama_basla(a)
			return
	var b := Basis(Vector3.UP, yaw)
	var dir := (b * Vector3(in_move.x, 0, -in_move.y)).limit_length(1.0)
	match mode:
		Rig.Mode.FREEFALL, Rig.Mode.CHUTE:
			var ch_open := mode == Rig.Mode.CHUTE
			var h := (dir * (Db.CHUTE_H if ch_open else Db.FREEFALL_H))
			var k := 1.0 - exp(-dt * (2.4 if ch_open else 1.8))
			velocity.x = lerpf(velocity.x, h.x, k)
			velocity.z = lerpf(velocity.z, h.z, k)
			velocity.y = lerpf(velocity.y, -(Db.CHUTE_FALL if ch_open else Db.FREEFALL), 1.0 - exp(-dt * (4.0 if ch_open else 1.5)))
			move_and_slide()
			var g: float = game.ground(position)
			# adanın dışındayken de paraşüt ada yüksekliğine göre açılır
			var alt: float = position.y - (maxf(g, Db.ISLE_Y) if game.phase == 0 else g)
			if not ch_open and (alt < Db.CHUTE_AUTO or (in_jump and alt < Db.DROP_HEIGHT - 12.0)):
				mode = Rig.Mode.CHUTE
				Sfx.at("parasut", position)
			if is_on_floor() or position.y < g + 0.05:
				_touch_down()
			_back_to_isle()
		Rig.Mode.GROUND:
			var sprint := in_sprint and in_move.y > 0.3 and not in_crouch and not in_aim and heal_t <= 0.0 and not has_eff("kabuk") and _stagger <= 0.0
			var sp := Db.SPRINT if sprint else (Db.CROUCH if in_crouch else (Db.AIM_WALK if in_aim else Db.WALK))
			sp *= Db.WEAPONS.get(weapon(), Db.WEAPONS.bicak).agir
			if heal_t > 0.0:
				sp = minf(sp, 2.2)
			if has_eff("ofke"):
				sp *= Db.ABILITIES.ofke.hiz
			if has_eff("sifa"):
				sp *= 0.6
			if has_eff("sessiz") and not sprint:
				sp *= 1.1
			if position.y < game.world.water_y - 0.35:
				sp *= 0.6
			if _stagger > 0.0:
				_stagger -= dt
				sp *= 0.35
			if game.kova:
				sp *= game.kova.speed_k(self, sprint, dt)
			elif game.tk:
				sp *= game.tk.speed_k(self)
			# kalkış ve duruş ağırlıklı: birden tam hıza çıkmaz
			var acc := 13.0 if is_on_floor() else 2.4
			velocity.x = lerpf(velocity.x, dir.x * sp, 1.0 - exp(-dt * acc))
			velocity.z = lerpf(velocity.z, dir.z * sp, 1.0 - exp(-dt * acc))
			if is_on_floor():
				if in_jump and _dash <= 0.0:
					velocity.y = Db.JUMP
					rig.squash(-0.18)
					if not silent():
						Sfx.at("zipla", position)
			else:
				velocity.y -= Db.GRAVITY * dt
			if _dash > 0.0:
				_dash -= dt
				velocity.x = _dash_v.x
				velocity.z = _dash_v.z
				velocity.y = maxf(velocity.y, 0.6)
				if _dash <= 0.0:
					velocity.x *= 0.2
					velocity.z *= 0.2
			if not is_bot:
				_tirman(dir)
			_fall_v = minf(velocity.y, 0.0)
			var pre := _fall_v
			if not _duruyor():
				move_and_slide()
			if is_on_floor() and not _was_floor:
				_land(-pre)
			_was_floor = is_on_floor()
	in_jump = false
	# harita sınırı
	if position.y > Db.ISLE_Y - 60.0:
		_back_to_isle()
		return
	var r := Vector2(position.x, position.z).length()
	var lim: float = game.world.limit
	if r > lim:
		position.x *= lim / r
		position.z *= lim / r
	var gy: float = game.world.height(position.x, position.z)
	if position.y < gy - 1.5:
		position.y = gy + 0.3
		velocity.y = 0.0


## Yerde kıpırdamadan duran için çarpışma hesabı atlanır; altındaki zemin kalkmış olabilir diye
## saniyede birkaç kez yine de bakılır.
func _duruyor() -> bool:
	_dur_n += 1
	return _dur_n % 6 != 0 and _was_floor and velocity.length_squared() < 0.0004 and is_on_floor()


## Duvar merdiveni: üstüne yürüyünce çıkılır, tepede çatıya adım atılır.
func _tirman(dir: Vector3) -> void:
	for m in game.world.merdiven:
		var o: Vector3 = position - m.p
		var uzak: float = o.dot(m.n)
		var yan: Vector3 = (m.n as Vector3).cross(Vector3.UP)
		var s: float = o.dot(yan)
		if uzak < -0.15 or uzak > 0.95 or absf(s) > m.yar or position.y > m.ust + 0.25 or o.y < -0.6:
			continue
		if dir.dot(-m.n) < 0.35:
			continue
		if position.y < m.ust:
			velocity = yan * (-s * 5.0) - m.n * clampf((uzak - 0.42) * 6.0, -1.0, 2.0)
			velocity.y = Db.TIRMAN
		else:
			# tepe: çatıya doğru it
			velocity = -m.n * 4.6 + Vector3(0, 2.4, 0)
		return


## Adadan düşen yukarıdan yeniden süzülür, elenmez.
func _back_to_isle() -> void:
	if game.phase != 0 or position.y > Db.ISLE_Y - 22.0:
		return
	var p := Vector2.from_angle(randf() * TAU) * randf_range(6.0, 22.0)
	position = Vector3(p.x, Db.ISLE_Y + 34.0, p.y)
	_prev = position
	velocity = Vector3.ZERO
	mode = Rig.Mode.CHUTE
	if mine:
		game.hud.msg("Adadan düştün, yeniden süzülüyorsun.", Color("c3e6ff"))


## Seçim adasında bıçak öldürmez, iter.
func push(dir: Vector3) -> void:
	_atla = 0.0
	velocity += dir * 7.0 + Vector3(0, 2.6, 0)
	_was_floor = false
	_stagger = 0.7
	rig.flash()


func _touch_down() -> void:
	mode = Rig.Mode.GROUND
	velocity.y = 0.0
	_was_floor = true
	rig.squash(0.3)
	Sfx.at("inis", position)
	game.fx.dust(position, 1.6)


func _land(v: float) -> void:
	if v < 5.0:
		return
	rig.squash(clampf(v * 0.022, 0.1, 0.35))
	if not silent():
		Sfx.at("inis", position, -6.0 if v < 10.0 else 0.0)
	game.fx.dust(position, clampf(v / 9.0, 0.6, 1.5))
	if v > 14.4 and game.phase == 1:
		game.up(self, "c_fall", [(v - 14.4) * 11.0])


func dash(dir: Vector3) -> void:
	_dash_v = dir * 30.0
	_dash = Db.ABILITIES.atilma.sure


func super_jump() -> void:
	velocity.y = 12.0
	position.y += 0.05
	_was_floor = false
	rig.squash(-0.35)


# ------------------------------------------------------------------- eylem ---

func _actions(dt: float) -> void:
	var rage: float = Db.ABILITIES.ofke.doldur if has_eff("ofke") else 1.0
	# yalnız sürenin dolduğu adımda eksiye iner: artan süre sonraki atıştan düşülür (_atis_arasi)
	fire_cd = fire_cd - dt if fire_cd > 0.0 else 0.0
	if absf(fire_cd) < 0.0001:
		fire_cd = 0.0          # küsurat artığı bir adım geciktirmesin
	ab_cd = maxf(ab_cd - dt, 0.0)
	ab_gap = maxf(ab_gap - dt, 0.0)
	bloom = maxf(bloom - dt * 5.0, 0.0)
	hot = maxf(hot - dt, 0.0)
	if mode != Rig.Mode.GROUND:
		in_fire_new = false
		return
	if reload_t > 0.0:
		reload_t -= dt * rage
		if reload_t <= 0.0:
			_reload_done()
	if heal_t > 0.0:
		heal_t -= dt
		if in_fire_new:
			heal_t = 0.0
		elif heal_t <= 0.0:
			if heals[heal_kind] > 0:
				heals[heal_kind] -= 1
				game.up(self, "c_heal", [heal_kind])
				game.inv_changed(self)
	if cur < 2 and guns[cur] == null:
		select(2)
	_press = 0.25 if in_fire_new else maxf(_press - dt, 0.0)
	in_fire_new = _press > 0.0
	var w := weapon()
	if in_fire or in_fire_new:
		if Db.WEAPONS.has(w):
			_try_fire(w)
		elif in_fire_new and fire_cd <= 0.0:
			_throw(w)
	in_fire_new = false


func select(i: int) -> void:
	if i == 3:
		if cur == 3:
			next_grenade()
			return
		if gren[gren_sel] <= 0:
			next_grenade()
		if gren[gren_sel] <= 0:
			return
	elif i < 2 and guns[i] == null:
		return
	if i == cur:
		return
	# atış beklemesi silaha aittir: tüfekten sonra bıçak hemen kullanılabilir
	if cur < 2 and guns[cur] != null:
		guns[cur].hazir = game.t + fire_cd
	cur = i
	reload_t = 0.0
	heal_t = 0.0
	fire_cd = 0.28
	if cur < 2:
		fire_cd = maxf(fire_cd, guns[cur].get("hazir", 0.0) - game.t)
	if mine:
		Sfx.ui("bos", -12.0, 0.7)


func next_grenade() -> void:
	var k := Db.GRENADE_ORDER.find(gren_sel)
	for i in 3:
		k = (k + 1) % 3
		if gren[Db.GRENADE_ORDER[k]] > 0:
			gren_sel = Db.GRENADE_ORDER[k]
			return
	if cur == 3:
		cur = 2


func cycle(d: int) -> void:
	for i in range(1, 5):
		var k := posmod(cur + d * i, 4)
		if k == 2 or (k == 3 and gren.el + gren.molotof + gren.sisb > 0) or (k < 2 and guns[k] != null):
			if k != cur:
				select(k)
			return


func reload() -> void:
	if cur > 1 or guns[cur] == null or reload_t > 0.0 or heal_t > 0.0:
		return
	var g: Dictionary = guns[cur]
	var W: Dictionary = Db.WEAPONS[g.id]
	if g.mag >= W.sarjor or g.res <= 0:
		return
	reload_max = W.doldur
	reload_t = W.doldur
	if not silent():
		Sfx.at("doldur", position)


func _reload_done() -> void:
	reload_t = 0.0
	if cur > 1 or guns[cur] == null:
		return
	var g: Dictionary = guns[cur]
	var n := mini(Db.WEAPONS[g.id].sarjor - g.mag, g.res)
	g.mag += n
	g.res -= n
	if mine:
		Sfx.ui("bos", -6.0, 0.8)


func use_heal() -> void:
	if heal_t > 0.0 or hp >= max_hp - 0.5 or mode != Rig.Mode.GROUND:
		return
	var k := ""
	if heals.ilkyardim > 0 and (hp < 55.0 or heals.sargi <= 0):
		k = "ilkyardim"
	elif heals.sargi > 0:
		k = "sargi"
	if k == "":
		return
	reload_t = 0.0
	heal_kind = k
	heal_max = Db.HEALS[k].sure
	heal_t = heal_max
	Sfx.at("fermuar", position, -4.0)


## Şu anki dağılma (derece). Durup nişan almak isabetli, koşarken ateş etmek değildir.
func spread_deg() -> float:
	var w := weapon()
	if not Db.WEAPONS.has(w) or w == "bicak":
		return 0.0
	var W: Dictionary = Db.WEAPONS[w]
	var s: float = W.nisanli if in_aim else W.dagilma
	s += Vector2(velocity.x, velocity.z).length() * Db.RUN_SPREAD * (0.5 if in_aim else 1.0)
	if not is_on_floor():
		s += 1.6
	if in_crouch:
		s *= 0.75
	return s + bloom * (0.6 if in_aim else 1.0)


func drop_gun() -> void:
	if cur > 1 or guns[cur] == null or mode != Rig.Mode.GROUND or (game.tk and game.tk.sade()):
		return
	var o: Dictionary = guns[cur]
	guns[cur] = null
	reload_t = 0.0
	game.up(self, "c_drop", ["g:%s:%d:%d" % [o.id, o.mag, o.res]])
	cur = 1 - cur if guns[1 - cur] != null else 2
	game.inv_changed(self)


## İki atış arası. Adım sayısı düşük bilgisayarda da silah aynı hızda atsın diye 1/60'ın katına
## yuvarlanır, artan süre sonraki atıştan düşülür.
func _atis_arasi(W: Dictionary) -> float:
	return ceilf(60.0 / W.hiz - 0.001) / 60.0 + minf(fire_cd, 0.0)


func _try_fire(w: String) -> void:
	var W: Dictionary = Db.WEAPONS[w]
	if fire_cd > 0.0 or reload_t > 0.0 or (not W.oto and not in_fire_new):
		return
	if game.kova and not game.kova.can_swing(self):
		return
	if w == "bicak":
		fire_cd = _atis_arasi(W)
		_press = 0.0
		_melee(W)
		return
	var g: Dictionary = guns[cur]
	if g.mag <= 0:
		_press = 0.0
		if in_fire_new and mine:
			Sfx.ui("bos", -4.0)
		reload()
		return
	g.mag -= 1
	_press = 0.0
	fire_cd = _atis_arasi(W)
	hot = 1.2
	var from := fire_from()
	var dirs := PackedVector3Array()
	var sp := deg_to_rad(spread_deg())
	var side := aim_dir.cross(Vector3.UP).normalized()
	var up := side.cross(aim_dir)
	var base := (aim_dir + up * tan(zero(w))).normalized()
	for i in W.get("sacma", 1):
		var r := sqrt(randf()) * sp
		var a := randf() * TAU
		dirs.append((base + (side * cos(a) + up * sin(a)) * tan(r)).normalized())
	bloom = minf(bloom + W.sekme * 0.45, 3.5)
	if has_eff("gorunmez"):
		eff.gorunmez = 0.0
	# önce atış bildirilir; anında isabet eden mermi ancak ondan sonra sayılır
	game.up(self, "c_fire", [Db.WEAPON_ORDER.find(w), from, dirs])
	game.show_shot(self, w, from, dirs)
	if mine:
		game.cam_ctl.recoil(W.sekme * (0.6 if in_aim else 1.0) * (0.75 if in_crouch else 1.0), W.sarsinti)
	if g.mag == 0:
		reload()


func _melee(W: Dictionary) -> void:
	var hits: Array = []
	var fwd := Vector3(aim_dir.x, 0, aim_dir.z).normalized()
	var md: Node = game.kova
	var reach: float = md.reach(self) if md else W.menzil
	var best: Node = null
	var bd := INF
	for f in game.fighters:
		if f == self or not f.alive:
			continue
		# kovalayan yalnız kaçanlara dokunur
		if (md and md.is_chaser(self) and md.is_chaser(f)) or (game.tk and f.takim == takim):
			continue
		var d: Vector3 = f.global_position - global_position
		if absf(d.y) > 1.6:
			continue
		d.y = 0
		if d.length() < reach and d.length() < bd and (d.length() < 0.8 or fwd.dot(d.normalized()) > 0.55) and game.clear_line(chest(), f.chest()):
			best = f
			bd = d.length()
			if not md:
				break
	if best:
		hits.append([best.slot, W.hasar, false])
	game.show_shot(self, "bicak", chest(), PackedVector3Array())
	game.up(self, "c_fire", [0, chest(), PackedVector3Array()])
	for h in hits:
		game.up(self, "c_hit", [0, h[0], h[1], false])
	if md:
		if md.is_chaser(self):
			fire_cd = 0.45
			# barikata vurmak onu kırar
			if hits.is_empty():
				var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(chest(), chest() + fwd * 2.3, 4))
				if not h.is_empty() and h.collider.has_meta("siper"):
					game.up(self, "c_wall", [h.collider.get_meta("siper"), 1.0])
					Sfx.at("tahta", h.position, 0.0, 1.2)
		else:
			fire_cd = Db.KOVA.it_bekle if not hits.is_empty() else 0.6


func _throw(k: String) -> void:
	if gren[k] <= 0:
		return
	gren[k] -= 1
	_press = 0.0
	fire_cd = 0.7
	hot = 0.8
	rig.swing()
	var d := (aim_dir + Vector3(0, 0.22, 0)).normalized()
	game.up(self, "c_throw", [k, fire_from() + d * 0.2, d * 19.0 + velocity * 0.4])
	game.inv_changed(self)
	if gren[k] <= 0:
		next_grenade()
		if gren[gren_sel] <= 0:
			cur = 0 if guns[0] != null else (1 if guns[1] != null else 2)


func use_ability(second: bool) -> void:
	if game.kova:
		if not second:
			game.kova.use_item(self)
		return
	if game.tk and game.tk.sade():
		return
	if game.tk and game.tk.kral_mi(self):
		game.tk.kral_yetenek(self, second)
		return
	if mode != Rig.Mode.GROUND or not alive or frozen or game.phase == 0:
		return
	var k: String = Db.CHARS[ch].yetenek
	if ab_gap > 0.0:

		if mine:
			Sfx.ui("bos", -6.0, 0.6)
		return
	if second:
		if ab2 == "":
			return
		k = ab2
		ab2_n -= 1
		if ab2_n <= 0:
			ab2 = ""
	else:
		if ab_cd > 0.0:
			if mine:
				Sfx.ui("bos", -6.0, 0.6)
			return
		ab_cd = Db.ABILITIES[k].bekleme
	ab_gap = Db.ABILITY_GAP
	var dir := Basis(Vector3.UP, yaw) * Vector3(in_move.x, 0, -in_move.y)
	if dir.length() < 0.2:
		dir = Basis(Vector3.UP, yaw) * Vector3.FORWARD
	dir = dir.normalized()
	match k:
		"atilma":
			dash(dir)
		"zipla":
			super_jump()
	game.up(self, "c_ability", [k, global_position, yaw])


# ---------------------------------------------------------------- envanter ---

## Çantadan gelenleri ekler, sığmayan silahları geri döndürür.
func add_items(items: Array) -> Array:
	var left: Array = []
	for it in items:
		var s := str(it)
		var mag := -1
		var res := -1
		if s.begins_with("g:"):
			var q := s.split(":")
			s = q[1]
			mag = int(q[2])
			res = int(q[3])
		if Db.WEAPONS.has(s):
			var W: Dictionary = Db.WEAPONS[s]
			if mag < 0:
				mag = W.sarjor
				res = W.sarjor * 2 if s != "yay" else 14
			var had := false
			for g in guns:
				if g != null and g.id == s:
					g.res += mag + res
					had = true
			if had:
				continue
			var i := 0 if guns[0] == null else (1 if guns[1] == null else -1)
			if i < 0:
				left.append("g:%s:%d:%d" % [s, mag, res])
				continue
			guns[i] = {id = s, mag = mag, res = res}
			if cur > 1 and heal_t <= 0.0:
				select(i)
		elif gren.has(s):
			gren[s] += 1
		elif heals.has(s):
			heals[s] += 1
		elif s == "mermi":
			var any := false
			for g in guns:
				if g != null:
					g.res += Db.WEAPONS[g.id].sarjor * 2 if g.id != "yay" else 12
					any = true
			if not any:
				heals.sargi += 1
		elif s.begins_with("y:"):
			var k := s.substr(2)
			if ab2 == k:
				ab2_n += 1
			else:
				ab2 = k
				ab2_n = 1
	game.inv_changed(self)
	return left


## Eldeki silahı yerdekiyle değiştirir; bırakılanın kaydını döndürür.
func swap_gun(item: String) -> String:
	var i := cur if cur < 2 else 0
	var old: Variant = guns[i]
	guns[i] = null
	var rest := add_items([item])
	if not rest.is_empty():
		guns[i] = old
		return item
	cur = i if guns[i] != null else cur
	reload_t = 0.0
	return "" if old == null else "g:%s:%d:%d" % [old.id, old.mag, old.res]


func inv_list() -> Array:
	var o: Array = []
	for g in guns:
		if g != null:
			o.append("g:%s:%d:%d" % [g.id, g.mag, g.res])
	for k in gren:
		for i in gren[k]:
			o.append(k)
	for k in heals:
		for i in heals[k]:
			o.append(k)
	if ab2 != "":
		o.append("y:" + ab2)
	return o


# -------------------------------------------------------------------- olay ---

func start_eff(k: String, t: float) -> void:
	eff[k] = t
	match k:
		"gorunmez":
			rig.hide_to(0.62 if mine else 0.93)
		"kabuk":
			rig.glow(Color(0.35, 0.9, 0.7, 1.0))
		"ofke":
			rig.glow(Color(1.0, 0.25, 0.1, 1.0))
		"sifa":
			rig.glow(Color(0.4, 1.0, 0.45, 1.0))
		"sessiz":
			rig.glow(Color(0.35, 0.45, 0.9, 0.8))


func _eff_end(k: String) -> void:
	if k == "gorunmez":
		rig.hide_to(0.0)
	elif k in ["kabuk", "ofke", "sifa", "sessiz", "zirh"]:
		rig.glow(Color(0, 0, 0, 0))
	elif k == "isaret":
		rig.mark(false)


## Takım modunda yeniden doğma: yeni karakter, dolu can, boş envanter.
func revive(c: int, p: Vector3, y: float) -> void:
	for k in eff.keys():
		eff.erase(k)
	alive = true
	max_hp = Db.MAX_HP
	hp = max_hp
	armor = 0.0
	collision_layer = 2
	guns = [null, null]
	gren = {el = 0, molotof = 0, sisb = 0}
	heals = {sargi = 0, ilkyardim = 0}
	cur = 2
	ab_cd = 0.0
	ab2 = ""
	ab2_n = 0
	ab_gap = 0.0
	heal_t = 0.0
	reload_t = 0.0
	fire_cd = 0.0
	_stagger = 0.0
	_dash = 0.0
	_atla = 0.0
	become(c)
	teleport(p, y)
	placed = true
	frozen = false


func die() -> void:
	alive = false
	hp = 0.0
	mode = Rig.Mode.DEAD
	frozen = false
	collision_layer = 0
	rig.hide_to(0.0)
	rig.glow(Color(0, 0, 0, 0))
	rig.mark(false)
	rig.set_weapon("")
	item = ""
	item_n = 0
	if tag:
		tag.visible = false
	for k in eff.keys():
		eff.erase(k)


func _on_step() -> void:
	if silent() or not alive or crouched():
		return
	var v := velocity if local else _vel_net
	var sp := Vector2(v.x, v.z).length()
	Sfx.step(rig.position, -9.0 if mine else (3.0 if sp > 5.2 else -4.0))


# --------------------------------------------------------------------- ağ ---

## Bir oyuncu 15 bayt tutar; yavaş internette de 20 kişi sığar.
const PACK := 15


func pack(b: PackedByteArray) -> void:
	var w := weapon()
	var wi := Db.WEAPON_ORDER.find(w)
	if wi < 0:
		wi = 8 + Db.GRENADE_ORDER.find(w)
	var v := velocity if local else _vel_net
	var fl := wi | (mode << 4) | (int(crouched()) << 6) | (int(aiming() or hot > 0.0) << 7) | (int(is_on_floor() if local else _floor_net) << 8)
	var o := b.size()
	b.resize(o + PACK)
	var p := global_position
	b[o] = slot
	b.encode_s16(o + 1, clampi(roundi(p.x * 100.0), -32767, 32767))
	b.encode_u16(o + 3, clampi(roundi((p.y + 20.0) * 100.0), 0, 65535))
	b.encode_s16(o + 5, clampi(roundi(p.z * 100.0), -32767, 32767))
	b.encode_u16(o + 7, int(fposmod(yaw, TAU) / TAU * 65535.0))
	b.encode_s8(o + 9, clampi(roundi(pitch * 80.0), -127, 127))
	b.encode_s8(o + 10, clampi(roundi(v.x * 5.0), -127, 127))
	b.encode_s8(o + 11, clampi(roundi(v.y * 5.0), -127, 127))
	b.encode_s8(o + 12, clampi(roundi(v.z * 5.0), -127, 127))
	b.encode_u16(o + 13, fl)


func unpack(b: PackedByteArray, o: int) -> void:
	if not alive:
		return
	var pos := Vector3(b.decode_s16(o + 1) * 0.01, b.decode_u16(o + 3) * 0.01 - 20.0, b.decode_s16(o + 5) * 0.01)
	# ışınlanmadan önce yola çıkmış eski konumları yok say
	if _place_t > 0.0 and pos.distance_to(_place_p) > 25.0:
		return
	var fl := b.decode_u16(o + 13)
	var wi := fl & 15
	_wpn_net = Db.WEAPON_ORDER[wi] if wi < 8 else Db.GRENADE_ORDER[mini(wi - 8, 2)]
	var m := (fl >> 4) & 3
	if m != mode and m != Rig.Mode.DEAD:
		if m == Rig.Mode.GROUND:
			rig.squash(0.3)
			Sfx.at("inis", position)
		elif m == Rig.Mode.CHUTE:
			Sfx.at("parasut", position)
		mode = m
	_crouch_net = (fl >> 6) & 1 == 1
	_aim_net = (fl >> 7) & 1 == 1
	_floor_net = (fl >> 8) & 1 == 1
	_vel_net = Vector3(b.decode_s8(o + 10), b.decode_s8(o + 11), b.decode_s8(o + 12)) * 0.2
	_buf.append([Time.get_ticks_msec() * 0.001, pos, b.decode_u16(o + 7) / 65535.0 * TAU, b.decode_s8(o + 9) / 80.0])
	if _buf.size() > 20:
		_buf.pop_front()


func _remote() -> void:
	if _buf.is_empty():
		return
	# hat dalgalıysa gecikme payı büyür (Hat.pay), takılma yerine küçük bir gecikme olur
	var t: float = Time.get_ticks_msec() * 0.001 - (hat.pay if game.server else Net.hat.pay)
	while _buf.size() > 2 and _buf[1][0] <= t:
		_buf.pop_front()
	var p: Vector3 = _buf[0][1]
	if _buf.size() > 1:
		var a: Array = _buf[0]
		var b: Array = _buf[1]
		var k := clampf((t - a[0]) / maxf(b[0] - a[0], 0.001), 0.0, 1.25)
		p = a[1].lerp(b[1], k)
		yaw = lerp_angle(a[2], b[2], minf(k, 1.0))
		pitch = lerpf(a[3], b[3], minf(k, 1.0))
	if global_position.distance_to(p) > 12.0:
		_prev = p
	else:
		_prev = global_position
	global_position = p
	_height()


# ---------------------------------------------------------------- görüntü ---

func _process(dt: float) -> void:
	var k := Engine.get_physics_interpolation_fraction()
	rig.position = _prev.lerp(global_position, k) if alive else global_position
	rig.rotation.y = yaw
	if not alive:
		rig.animate(dt, Vector3.ZERO, true, false, 0.0, 0.0, Rig.Mode.DEAD)
		return
	# uzaktakiler kaba modelle ve üç karede bir canlanır
	var cam := get_viewport().get_camera_3d()
	if cam:
		var far := cam.global_position.distance_to(rig.position) > (34.0 if cam.fov > 40.0 else 110.0)
		rig.set_far(far or (Ayar.kalite == 0 and not mine))
		# görünmeyen hiç, uzaktaki seyrek canlanır
		var skip := 1
		if not cam.is_position_in_frustum(rig.position + Vector3(0, 0.9, 0)) and cam.global_position.distance_to(rig.position) > 3.0:
			skip = 8
		elif far:
			skip = 3 if Ayar.kalite > 0 else 5
		elif (Ayar.kalite == 0 or Ayar.zayif) and not mine:
			skip = 2
		if skip > 1:
			_lod_n += 1
			_lod_dt += dt
			if (_lod_n + slot) % skip != 0:
				return
			dt = _lod_dt
		_lod_dt = 0.0
	var v := velocity if local else _vel_net
	var lv := Basis(Vector3.UP, -yaw) * v
	var gnd := is_on_floor() if local else _floor_net
	rig.set_weapon("" if game.kova else weapon())
	var up := aiming() or hot > 0.0 or (local and in_fire)
	rig.animate(dt, lv if not frozen else Vector3.ZERO, gnd, crouched(), 1.0 if up else 0.0, pitch, mode)
	if tag and tag.visible:
		tag.position = rig.position + Vector3(0, 2.15, 0)
