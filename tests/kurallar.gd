extends Node
## Oyun kurallarını beyinsiz rakiplerle tek tek dener.
## Godot --headless --path kapan res://tests/kurallar.tscn

const Db := preload("res://scripts/db.gd")
const Game := preload("res://scripts/game.gd")
const Rig := preload("res://scripts/rig.gd")

var g: Node
var a: Node
var b: Node
var bad := 0
var n := 0


func ok(name_: String, cond: bool, extra: Variant = "") -> void:
	n += 1
	if not cond:
		bad += 1
	print("%s  %s  %s" % ["TAMAM" if cond else "HATA ", name_, extra])


## Fizik karesiyle bekler; testler makine hızından etkilenmez.
func sec(t: float) -> void:
	for i in ceili(t * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _ready() -> void:
	seed(5)
	# zaman ölçeği 1 kalır, yalnızca saniyedeki kare sayısı artar
	Engine.physics_ticks_per_second = int(OS.get_environment("KAPAN_TIK")) if OS.has_environment("KAPAN_TIK") else 60
	_code_tests()
	_table_tests()
	Net.solo()
	Net.bot_ek = 3
	Net.match_started.connect(_go)
	Net.start_match(7)


func _code_tests() -> void:
	var fine := true
	for ip in ["192.168.1.20", "10.0.0.5", "85.105.33.250", "255.255.255.255"]:
		fine = fine and Net.decode(Net.encode(ip, Net.PORT + 3).to_lower()) == [ip, Net.PORT + 3]
	ok("aynı ağ kodu gidip geliyor", fine)
	ok("bozuk kod reddediliyor", Net.decode("ABC").is_empty() and Net.decode("AB!D-EFGH").is_empty())


func _table_tests() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var guns := {}
	var with_gun := 0
	for i in 400:
		var bg := Db.roll_bag(rng, false, true)
		for it in bg:
			if Db.WEAPONS.has(it):
				guns[it] = true
		with_gun += 1 if Db.WEAPONS.has(bg[0]) else 0
	ok("ev çantalarının çoğunda silah var", with_gun > 280 and with_gun < 350, with_gun)
	ok("evlerden yay dışında her silah çıkıyor", guns.size() == 6 and not guns.has("yay"), guns.keys())
	# zırhlı rakibe öldürme süresi
	for w in ["makineli", "tufek", "pompali"]:
		var W: Dictionary = Db.WEAPONS[w]
		var hp := 100.0
		var ar := 50.0
		var shots := 0
		while hp > 0.0:
			var d: float = W.hasar * W.get("sacma", 1)
			var ab := minf(d * Db.ARMOR_ABSORB, ar)
			ar -= ab
			hp -= d - ab
			shots += 1
		var t: float = (shots - 1) / W.hiz
		ok("%s öldürme süresi 0,55-1,2 sn" % w, t > 0.55 and t < 1.2, "%.2f sn" % t)


func _go(cfg: Dictionary) -> void:
	g = Game.new()
	Net.game = g
	g.setup(cfg)
	add_child(g)
	await g.ready_to_play
	for f in g.fighters:
		if f.has_meta("bot"):
			f.get_meta("bot").set_physics_process(false)
	a = g.me
	b = g.fighters[1]
	g.cam_ctl.set_process(false)     # klavye test girişlerini silmesin
	await _isle()
	await _move()
	await _shoot()
	await _bags()
	await _grenades()
	await _abilities()
	await _heal()
	await _stairs()
	await _leave()
	await _zone_and_end()
	print("KURALLAR: %d denetim, %d hata" % [n, bad])
	get_tree().quit(1 if bad > 0 else 0)


func _place(f: Node, p: Vector3) -> void:
	f.global_position = Vector3(p.x, g.world.height(p.x, p.z) + 0.05 + p.y, p.z)
	f.velocity = Vector3.ZERO
	f._prev = f.global_position


func _heal_all() -> void:
	for f in g.fighters:
		f.hp = 100.0
		f.armor = 0.0


## Etrafı r metre boş, düz bir nokta.
func _open(r: float) -> Vector3:
	for i in 3000:
		var p := Vector3(randf_range(-100, 100), 0, randf_range(-100, 100))
		if g.world.free_at(p.x, p.z, r) and g.world.slope(p.x, p.z) < 0.18 and g.world.height(p.x, p.z) > 5.0:
			return p
	return Vector3.ZERO


func _isle() -> void:
	await sec(0.3)
	ok("herkes adanın üstünde, yalnız bıçakla", a.global_position.y > Db.ISLE_Y + 50.0 and a.weapon() == "bicak" and a.ch == Db.ROOKIE)
	var kits: Array = g.bags.values().filter(func(x): return x.kind == 4)
	ok("oyuncu kadar karakter çantası var", kits.size() == 4)
	ok("karakter çantasında yalnız yay var", kits.all(func(x): return x.items == ["yay"] and x.ch >= 0 and x.ch < 10))
	for i in 40:
		await sec(0.5)
		if g.fighters.all(func(f): return f.mode == Rig.Mode.GROUND):
			break
	ok("adaya iniliyor", a.mode == Rig.Mode.GROUND and a.global_position.y > Db.ISLE_Y - 12.0, "%.1f sn" % g.t)
	# bıçak öldürmez, iter ve açmayı böler
	var k0: Node = kits[0]
	b.global_position = k0.ground + Vector3(1.2, 0.2, 0)
	a.global_position = k0.ground + Vector3(2.4, 0.2, 0)
	await sec(0.3)
	g.c_bag(b.slot, k0.id, true)
	await sec(0.1)
	a.aim_dir = Vector3(-1, 0, 0)
	a.in_fire_new = true
	await sec(0.2)
	ok("bıçak iter, can götürmez, açmayı böler", b.hp == 100.0 and not k0.progress.has(b.slot) and g.bags.has(k0.id), b.velocity)
	await sec(1.0)
	# adadan düşen geri gelir
	a.global_position = Vector3(Db.ISLE_R + 8.0, Db.ISLE_Y, 0)
	await sec(2.2)
	ok("adadan düşen yeniden süzülüyor", a.global_position.y > Db.ISLE_Y - 5.0 and a.alive, a.global_position.y)
	# çanta alma
	var want: int = k0.ch
	var kid: int = k0.id
	var its: Array = k0.items.duplicate()
	a.mode = Rig.Mode.GROUND
	a.global_position = k0.ground + Vector3(1.0, 0.2, 0)
	a.velocity = Vector3.ZERO
	await sec(0.3)
	g.interact(true, true)
	for i in 60:
		await get_tree().physics_frame
		g.interact(false, true)
	ok("çanta alınca karaktere dönüşüyor", a.picked and a.ch == want, Db.CHARS[a.ch].tur)
	ok("herkes yayla başlıyor", a.guns[0] != null and a.guns[0].id == "yay" and a.guns[1] == null and a.ab2 == "", its)
	ok("alınan çanta kalkıyor", not g.bags.has(kid))
	ok("halkada hareketsiz", a.frozen and not a.placed)
	await sec(Db.RING_TIME + 0.3)
	ok("haritaya ışınlanıyor", a.placed and a.global_position.y < 80.0 and a.frozen, a.global_position)
	# süre dolunca kalanlar dağıtılır
	g.t = 3.0 + Db.PICK_TIME + 0.1
	await sec(0.3)
	ok("süre bitince seçmeyene çanta veriliyor", g.fighters.all(func(f): return f.picked))
	await sec(Db.RING_TIME + 2.0)
	ok("herkes gelince maç başlıyor", g.phase == 1)
	var dmin := INF
	for i in 4:
		for j in i:
			dmin = minf(dmin, g.fighters[i].global_position.distance_to(g.fighters[j].global_position))
	ok("başlangıç yerleri birbirinden uzak", dmin > 45.0, dmin)
	await sec(3.3)
	ok("geri sayımdan sonra hareket serbest", not a.frozen)
	var inn := 0
	for x in g.bags.values():
		for h in g.world.house_spots:
			if x.ground.distance_to(h) < 0.1:
				inn += 1
	ok("ganimet evlerde, açıkta en çok 6", inn >= 18 and g.bags.size() - inn <= 6, [g.bags.size(), inn])


func _move() -> void:
	a.guns = [null, null]
	a.gren = {el = 0, molotof = 0, sisb = 0}
	a.heals = {sargi = 0, ilkyardim = 0}
	a.ab2 = ""
	a.cur = 2
	var p := _open(9.0)
	for sp in [[true, Db.SPRINT * 1.05], [false, Db.WALK * 1.05]]:
		_place(a, p)
		a.yaw = 0.0
		a.in_move = Vector2(0, 1)
		a.in_sprint = sp[0]
		await sec(0.5)
		var p0: Vector3 = a.global_position
		await sec(1.0)
		var d := Vector2(a.global_position.x - p0.x, a.global_position.z - p0.z).length()
		ok("%s hızı" % ("koşma" if sp[0] else "yürüme"), absf(d - sp[1]) < 0.8, "%.2f m/sn" % d)
	a.in_move = Vector2.ZERO
	a.in_sprint = false
	await sec(0.6)
	ok("duruyor ve yerde sayılıyor", a.is_on_floor() and a.velocity.length() < 0.2)


func _aim_at(dist: float, up: float) -> void:
	a.aim_dir = (Vector3(b.global_position.x, b.global_position.y + up, b.global_position.z) - a.eye()).normalized()


func _shoot() -> void:
	var p := _open(8.0)
	_place(a, p)
	_place(b, p + Vector3(0, 0, -12))
	await sec(0.3)
	a.add_items(["tufek"])
	ok("silah alınınca ele geliyor", a.weapon() == "tufek")
	a.in_aim = true
	_aim_at(12, 0.95)
	a.in_fire = true
	await sec(0.5)
	a.in_fire = false
	ok("tüfek yakında anında vuruyor", b.hp < 80.0, b.hp)
	await sec(0.2)
	ok("mermi azalıyor", a.guns[0].mag < 29, a.guns[0].mag)
	a.reload()
	await sec(2.6)
	ok("doldurma", a.guns[0].mag == 30, a.guns[0])
	_heal_all()
	# mermi fiziği: gökyüzünde ölç
	var W: Dictionary = Db.WEAPONS.tufek
	a.bloom = 0.0
	g.bullets.clear()
	var from := Vector3(0, 150, 0)
	g.show_shot(a, "tufek", from, PackedVector3Array([Vector3(0, 0, -1)]))
	var bl: Dictionary = g.bullets.back()
	var t0 := Engine.get_physics_frames()
	while bl.d < 200.0 and g.bullets.has(bl):
		await get_tree().physics_frame
	var tt := (Engine.get_physics_frames() - t0) / float(Engine.physics_ticks_per_second)
	ok("tüfek mermisi 80 m düz, 200 metrede düşüyor", from.y - bl.p.y > 0.25 and from.y - bl.p.y < 1.5, "%.2f m düşüş, %.2f sn uçuş" % [from.y - bl.p.y, tt])
	g.show_shot(a, "yay", from, PackedVector3Array([Vector3(0, 0, -1)]))
	bl = g.bullets.back()
	while bl.d < 60.0 and g.bullets.has(bl):
		await get_tree().physics_frame
	ok("ok 60 metrede belirgin düşüyor", from.y - bl.p.y > 1.8, "%.2f m" % (from.y - bl.p.y))
	for q in g.bullets:
		q.m.queue_free()
	g.bullets.clear()
	# koşarken isabet
	a.bloom = 0.0
	a.in_aim = false
	a.velocity = Vector3(0, 0, -5)
	var run: float = a.spread_deg()
	a.velocity = Vector3.ZERO
	a.in_aim = true
	a.in_crouch = true
	ok("koşarken dağılma, çömelip nişan alınca isabet", run > a.spread_deg() * 4.0, [run, a.spread_deg()])
	a.in_crouch = false
	# sunucu: atılmamış mermi hasar veremez
	g._credit.clear()
	g.c_hit(a.slot, 6, b.slot, 150.0, true)
	ok("ateş etmeden bildirilen isabet sayılmıyor", b.hp == 100.0)
	# keskin nişancı kafa
	a.add_items(["sniper"])
	a.select(1)
	await sec(0.6)
	a.bloom = 0.0
	_aim_at(12, 1.34)
	var kills: int = a.kills
	a.in_fire_new = true
	await sec(0.4)
	ok("keskin nişancı kafadan tek atıyor", not b.alive and a.kills == kills + 1, b.hp)
	ok("ölen 4. oluyor, kim öldürdü yazılıyor", b.place == 4 and g.klog.back() == [b.slot, a.slot, "sniper"], g.klog)
	b = g.fighters[2]
	_place(b, p + Vector3(0, 0, -1.5))
	a.select(2)
	await sec(0.4)
	a.aim_dir = Vector3.FORWARD
	a.in_fire_new = true
	await sec(0.2)
	ok("bıçak 40 hasar", absf(b.hp - 60.0) < 0.5, b.hp)
	a.in_aim = false
	# silah atma
	a.select(0)
	await sec(0.1)
	var bc: int = g.bags.size()
	a.drop_gun()
	await sec(0.1)
	var dr: Array = g.bags.values().filter(func(x): return x.kind == 3)
	ok("G silahı yere atıyor", a.guns[0] == null and dr.size() == 1 and g.bags.size() == bc + 1)
	var did: int = dr[0].id
	a.global_position = dr[0].ground + Vector3(0.4, 0.1, 0)
	await sec(0.1)
	g.interact(true, false)
	await sec(0.1)
	ok("yerdeki silah geri alınıyor", a.guns[0] != null and a.guns[0].id == "tufek" and not g.bags.has(did))
	_heal_all()


func _bags() -> void:
	var normal: Node = null
	for x in g.bags.values():
		if x.kind == 0 and absf(x.ground.y - g.world.height(x.ground.x, x.ground.z)) < 0.2:
			normal = x
	a.global_position = normal.ground + Vector3(0.8, 0.1, 0)
	var nid: int = normal.id
	await sec(0.1)
	g.interact(true, true)
	for i in 60:
		await get_tree().physics_frame
		g.interact(false, true)
	ok("haritadaki çanta açılıyor", not g.bags.has(nid))
	g._airdrop()
	var gold: Node = null
	for x in g.bags.values():
		if x.kind == 1:
			gold = x
	ok("altın çanta gökten iniyor", gold != null and gold.fall_t > 0.0)
	gold.fall_t = 0.01
	await sec(0.2)
	a.global_position = gold.ground + Vector3(1.2, 0.1, 0)
	b.global_position = gold.ground + Vector3(-1.2, 0.1, 0)
	var gid: int = gold.id
	await sec(0.1)
	g.c_bag(b.slot, gid, true)
	g.interact(true, true)
	await sec(0.1)
	ok("iki kişi altın çantada yarışıyor", gold.progress.size() == 2)
	g.c_race(b.slot, gid, true)
	g.c_race(b.slot, gid, false)
	ok("yanlış basınca geri gidiyor", gold.progress[b.slot] < Db.RACE_GOOD + 0.05)
	for i in 7:
		g.c_race(a.slot, gid, true)
	await sec(0.3)
	ok("önce dolduran alıyor, yelek takılıyor", not g.bags.has(gid) and a.armor == 50.0, a.armor)
	ok("altın çantadan yetenek çıkıyor", a.ab2 != "", a.ab2)


func _grenades() -> void:
	_heal_all()
	var p := _open(7.0)
	_place(a, p + Vector3(0, 0, 14))
	_place(b, p)
	await sec(0.2)
	g.c_throw(a.slot, "el", b.global_position + Vector3(1.0, 0.6, 0), Vector3.ZERO)
	await sec(3.0)
	ok("el bombası", b.hp < 75.0, b.hp)
	_heal_all()
	g.c_throw(a.slot, "molotof", b.global_position + Vector3(0.3, 2.0, 0), Vector3(0, -2, 0))
	await sec(2.5)
	ok("yangın şişesi yakıyor", b.hp < 90.0 and b.hp > 20.0, b.hp)
	_place(b, p + Vector3(0, 0, 6))
	await sec(5.5)
	_heal_all()
	g.c_throw(a.slot, "sisb", b.global_position + Vector3(0.3, 2.0, 0), Vector3(0, -2, 0))
	await sec(2.0)
	ok("sis görüşü kesiyor", g.smoke_blocks(a.eye(), b.chest()))
	var c: Vector2 = g.world.fog_c
	ok("sisli bataklık uzak görüşü kesiyor", g.smoke_blocks(Vector3(c.x, 5, c.y), Vector3(c.x + 25.0, 5, c.y)) and not g.smoke_blocks(Vector3(c.x, 5, c.y), Vector3(c.x + 8.0, 5, c.y)))
	a.gren = {el = 1, molotof = 0, sisb = 0}
	a.cur = 3
	a.gren_sel = "el"
	a.aim_dir = Vector3.FORWARD
	a.fire_cd = 0.0
	a.in_fire_new = true
	await sec(0.2)
	ok("elden bomba atılıyor", a.gren.el == 0)
	await sec(3.0)
	_heal_all()


func _use(k: String) -> void:
	a.ab2 = k
	a.ab2_n = 1
	a.ab_gap = 0.0
	a.use_ability(true)


func _abilities() -> void:
	a.cur = 2
	var p := _open(9.0)
	_place(a, p)
	a.yaw = 0.0
	a.in_move = Vector2(0, 1)
	await sec(0.3)
	var p0: Vector3 = a.global_position
	_use("atilma")
	a.in_move = Vector2.ZERO
	await sec(0.5)
	var d: float = Vector2(a.global_position.x - p0.x, a.global_position.z - p0.z).length()
	ok("atılma yaklaşık 6 metre", d > 5.0 and d < 7.6, d)
	var y0: float = a.global_position.y
	_use("zipla")
	var top := 0.0
	for i in 80:
		await get_tree().physics_frame
		top = maxf(top, a.global_position.y - y0)
	ok("dev sıçrayış terasa yetiyor (4,2-5,4 m)", top > 4.2 and top < 5.4, top)
	await sec(1.2)
	ok("kendi sıçrayışından can kaybetmiyor", a.hp == 100.0, a.hp)
	a.hp = 40.0
	_use("sifa")
	await sec(3.8)
	ok("şifa 35 can", absf(a.hp - 75.0) < 2.0, a.hp)
	_heal_all()
	_use("kabuk")
	g._hurt(a, 30.0, b.slot, "tufek", false)
	ok("kabuk yüzde 40 kesiyor", absf(a.hp - 82.0) < 0.3, a.hp)
	await sec(3.2)
	ok("kabuk bitiyor", not a.has_eff("kabuk"))
	_use("gorunmez")
	ok("görünmezlik", a.hidden_from_bots())
	a.guns = [null, null]
	a.add_items(["tabanca"])
	a.select(0)
	await sec(0.4)
	a.aim_dir = Vector3.UP
	a.in_fire_new = true
	await sec(0.2)
	ok("ateş edince görünmezlik bozuluyor", not a.hidden_from_bots())
	_use("sessiz")
	ok("sessizlik", a.silent())
	_place(b, a.global_position * Vector3(1, 0, 1) + Vector3(0, 0, 30))
	_use("goru")
	ok("gece gözü 45 m içini işaretliyor", b.has_eff("isaret"))
	b.eff.erase("isaret")
	_place(b, a.global_position * Vector3(1, 0, 1) * 0.0 + Vector3(a.global_position.x * 0.5, 0, a.global_position.z * 0.5))
	_use("ofke")
	ok("öfke", a.has_eff("ofke"))
	_use("sis")
	ok("koku bulutu", g.smokes.size() > 0)
	a.aim_dir = Vector3.FORWARD
	_use("siper")
	await sec(0.4)
	var f: Vector3 = a.global_position + Vector3(0, 0.9, 0)
	ok("siper mermiyi kesiyor", g.walls.size() == 1 and not g.clear_line(f, f + Vector3(0, 0, -4)))
	var id: int = g.walls.keys()[0]
	g.c_wall(b.slot, id, 100.0)
	ok("siper dayanıyor", g.walls.has(id))
	g.c_wall(b.slot, id, 100.0)
	ok("siper kırılıyor", not g.walls.has(id))
	a.ab_cd = 0.0
	a.ab_gap = 0.0
	a.use_ability(false)
	ok("kendi yeteneği beklemeye giriyor", a.ab_cd > 14.0, a.ab_cd)
	a.ab2 = "kabuk"
	a.ab2_n = 1
	a.use_ability(true)
	ok("iki yetenek üst üste basılamıyor", a.ab2 == "kabuk" and a.ab_gap > 2.5)
	await sec(1.0)


func _heal() -> void:
	_heal_all()
	a.eff.clear()
	a.hp = 50.0
	a.heals = {sargi = 1, ilkyardim = 0}
	a.use_heal()
	await sec(2.7)
	ok("sargı 25 can", absf(a.hp - 75.0) < 0.5 and a.heals.sargi == 0, a.hp)
	a.armor = 50.0
	a.hp = 100.0
	g._hurt(a, 50.0, b.slot, "tufek", false)
	ok("yelek hasarın yüzde 40'ını alıyor", absf(a.hp - 70.0) < 0.1 and absf(a.armor - 30.0) < 0.1, [a.hp, a.armor])
	_heal_all()
	_place(a, _open(3.0) + Vector3(0, 14, 0))
	await sec(2.4)
	ok("yüksekten düşünce can gidiyor", a.hp < 95.0 and a.alive, a.hp)
	_heal_all()


## Teras ve iki katlı evde kapıdan girip merdivenle yukarı çıkılabiliyor mu?
func _stairs() -> void:
	a.cur = 2
	for kind in ["teras", "konak"]:
		for h in g.world.houses:
			if h.kind != kind:
				continue
			var xf: Transform3D = h.xf
			var hz: float = -h.d * 0.5 + 0.24 + 1.45 - 0.72
			var x0: float = -h.w * 0.5 + 1.5
			var pts := [Vector3(1.0, 0, h.d * 0.5 + 1.6), Vector3(1.0, 0, 1.0), Vector3(-3.6, 0, 0.4), Vector3(x0 - 0.55, 0, hz), Vector3(x0 + 5.6, 0, hz)]
			a.global_position = xf * (pts[0] + Vector3(0, 0.4, 0))
			var reached := 0
			for i in range(1, pts.size()):
				var to: Vector3 = xf * pts[i]
				for k in 260:
					await get_tree().physics_frame
					var d := Vector2(to.x - a.global_position.x, to.z - a.global_position.z)
					if d.length() < 0.35:
						reached += 1
						break
					a.yaw = atan2(-d.x, -d.y)
					a.in_move = Vector2(0, 1)
			a.in_move = Vector2.ZERO
			var up: float = a.global_position.y - xf.origin.y
			ok("%s: kapıdan girip üste çıkılıyor" % kind, reached == 4 and up > 2.8, [reached, up])
			break


func _leave() -> void:
	var f: Node = g.fighters[3]
	f.is_bot = false
	f.local = false
	g._inv[f.slot] = ["g:tufek:12:30", "sargi"]
	g.player_left(f.slot)
	await sec(0.1)
	ok("ayrılanın yerini bot alıyor, eşyası kalıyor", f.is_bot and f.alive and f.guns.any(func(q): return q != null and q.id == "tufek"))
	f.get_meta("bot").set_physics_process(false)


func _zone_and_end() -> void:
	_heal_all()
	ok("alan kuruldu", g.zone.i >= 0, g.zone.i)
	g.zone.c0 = Vector2(500, 500)
	g.zone.c1 = Vector2(500, 500)
	g.zone.r0 = 5.0
	g.zone.r1 = 5.0
	await sec(2.4)
	ok("alan dışı can götürüyor", a.hp < 100.0, a.hp)
	_heal_all()
	b.add_items(["tufek", "sargi"])
	g._hurt(b, 500.0, a.slot, "tufek", true)
	ok("ölen yağmalanıyor", g.bags.values().any(func(x): return x.kind == 2 and x.items.size() >= 2))
	g._hurt(g.fighters[3], 500.0, b.slot, "el", false)
	ok("son kalan kazanıyor", g.over and g.winner == a.slot)
	ok("sonuç kaydı tam", g.klog.size() == 3 and a.kills == 2 and a.dmg_done > 150.0, [g.klog, a.kills, a.dmg_done])
	await sec(2.0)
