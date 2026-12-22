extends Node
## Oda ve ağ. Odayı kuran bilgisayar sunucudur; can, çanta ve alan kararlarını o verir.
## Oyun içi mesajlar buradan geçer: istemciden "c_" ile, sunucudan "s_" ile başlayan
## fonksiyonlar çağrılır. Gönderenin kim olduğunu sunucu belirler, istemci söyleyemez.

const Db := preload("res://scripts/db.gd")
const PORT := 24680
const FIND_PORT := 24690
const B32 := "ABCDEFGHJKMNPQRSTVWXYZ0123456789"

signal roster_changed
signal joined
signal failed(msg: String)
signal closed(msg: String)
signal match_started(cfg: Dictionary)
signal match_ended
signal code_changed

var roster: Array = []          # {slot, peer, ad, ch, bot}
var my_name := "Oyuncu"

var bot_level := 1              # 0 kolay, 1 orta, 2 zor
var game_mode := "klasik"       # Db.MODES
var bot_ek := 0                 # eklenen bot sayısı (takımsız modlar)
var bot_takim := [0, 0]         # takım modlarında takım başına eklenen bot
var kral_harita := ""             # Kral modunun haritası, boşsa rastgele
var online := false
var in_match := false
var game: Node = null
var local_only := false         # testler: yalnızca bu bilgisayar
var port := PORT
var local_code := ""
var public_code := ""
var upnp_state := ""
var rooms := {}                 # bulunan odalar: adres -> {ad, sayi, port, t}
var room_code := ""             # site odasının kodu (5 harf)
var room_ready_print := false   # testler: kodu yazdır
var hat := Hat.new()            # oda sahibinden bana gelen konumların düzeni
var ping := 0
var last_heard := 0

var _cfg := {}
var _loaded := {}
var _udp_out: PacketPeerUDP
var _udp_in: PacketPeerUDP
var _tick := 0.0
var _upnp: UPNP
var _thread: Thread

var _ping_t := 0.0


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_left)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void:
		leave()
		failed.emit("Odaya bağlanılamadı. Kodu ve bağlantıyı denetle."))
	multiplayer.server_disconnected.connect(_on_closed)


func _on_closed() -> void:
	if online:
		leave()
		closed.emit("Odayla bağlantı koptu ya da oda kapandı.")


## Oda sunucusunun adresi. Sitede: oda-sunucusu.js ne derse, yoksa sayfanın geldiği yer.
## Masaüstünde: ayarlardaki adres.
func site() -> String:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("window.KAPAN_SUNUCU || location.origin", true))
	var s: String = Ayar.sunucu.strip_edges().trim_suffix("/")
	if s != "" and not s.contains("://"):
		s = ("http://" if s.contains(":") or s.begins_with("192.") or s.begins_with("10.") or s == "localhost" else "https://") + s
	return s


func room_link() -> String:
	var page := str(JavaScriptBridge.eval("location.origin", true)) if OS.has_feature("web") else site()
	return page + "/?oda=" + room_code


## Site üzerinden oda kurar ya da odaya girer. Aynı ağ, farklı ev, tarayıcı, masaüstü fark etmez.
func _relay(want: Dictionary) -> void:
	leave()
	var p: MultiplayerPeerExtension = preload("res://scripts/relay_peer.gd").new()
	var url := site().replace("http://", "ws://").replace("https://", "wss://") + "/oda"
	p.refused.connect(func(m: String) -> void:
		leave()
		failed.emit(m))
	p.room_ready.connect(func(c: String) -> void:
		room_code = c
		if room_ready_print:
			print("ODA KODU ", c)
		if want.t == "kur":
			online = true
			roster = [{slot = 0, peer = 1, ad = my_name, bot = false}]
			joined.emit()
			roster_changed.emit())
	if p.open(url, want) != OK:
		failed.emit("Oda sunucusuna bağlanılamadı.")
		return
	multiplayer.multiplayer_peer = p
	online = true


## Oda sahibiyle arada sunucu olmadan mı konuşuyoruz?
func dogrudan() -> bool:
	return online and multiplayer.multiplayer_peer.has_method("dogrudan_sayi") and multiplayer.multiplayer_peer.dogrudan_sayi() > 0


## Herkesle arada sunucu yoksa konumlar saniyede 30 kez yollanır (sunucudan 20).
func sik() -> bool:
	var p := multiplayer.multiplayer_peer
	return not p.has_method("hepsi_dogrudan") or p.hepsi_dogrudan()


func host_site() -> void:
	_relay({t = "kur", ad = my_name})


func is_server() -> bool:
	return online and multiplayer.is_server()


func me() -> Dictionary:
	var id := multiplayer.get_unique_id() if online else 1
	for r in roster:
		if r.peer == id and not r.bot:
			return r
	return {}


# --------------------------------------------------------------------- oda ---

func host(internet: bool = false) -> bool:
	leave()
	var p := ENetMultiplayerPeer.new()
	if local_only:
		p.set_bind_ip("127.0.0.1")
	var err := FAILED
	for i in 8:
		port = PORT + i
		err = p.create_server(port, Db.MAX_PLAYERS - 1)
		if err == OK:
			break
	if err != OK:
		failed.emit("Oda kurulamadı (kapı meşgul).")
		return false
	multiplayer.multiplayer_peer = p
	online = true
	roster = [{slot = 0, peer = 1, ad = my_name, bot = false}]
	local_code = encode(lan_ip(), port)
	public_code = ""
	upnp_state = ""
	_udp_out = PacketPeerUDP.new()
	_udp_out.set_broadcast_enabled(not local_only)
	if internet:
		_open_internet()
	roster_changed.emit()
	return true


## Tek kişilik: ağ açılmaz, geri kalan her şey aynıdır.
func solo() -> void:
	leave()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = true
	roster = [{slot = 0, peer = 1, ad = my_name, bot = false}]
	local_code = ""
	public_code = ""
	upnp_state = ""
	roster_changed.emit()


func join(text: String) -> void:
	leave()
	var k := text.strip_edges()
	if k.contains("oda="):
		k = k.get_slice("oda=", 1)
	if k.length() == 5 and not k.contains("."):
		if site() == "":
			failed.emit("Bu bir site kodu. Ayarlar'a sitenin adresini yaz ya da tarayıcıdan gir.")
			return
		_relay({t = "gir", kod = k.to_upper()})
		return
	if OS.has_feature("web"):
		failed.emit("Oda kodu 5 harften oluşur.")
		return
	var a := decode(text)
	if a.is_empty():
		failed.emit("Kod geçersiz. Örnek: ABCD-EFGH veya 192.168.1.20")
		return
	var p := ENetMultiplayerPeer.new()
	if p.create_client(a[0], a[1]) != OK:
		failed.emit("Bağlantı açılamadı.")
		return
	multiplayer.multiplayer_peer = p
	online = true
	# ENet uzun süre dener; 7 saniyede vazgeç
	await get_tree().create_timer(7.0).timeout
	if online and multiplayer.multiplayer_peer == p and p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
		leave()
		failed.emit("Oda yanıt vermedi. Kod doğru mu, oda açık mı?")


func leave() -> void:
	if online:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	in_match = false
	roster = []
	room_code = ""
	local_code = ""
	hat = Hat.new()
	last_heard = 0
	ping = 0
	_udp_out = null
	if _upnp:
		var u := _upnp
		_upnp = null
		WorkerThreadPool.add_task(func() -> void: u.delete_port_mapping(port, "UDP"))


func _on_connected() -> void:
	_reg.rpc_id(1, my_name, ProjectSettings.get_setting("application/config/version"))


@rpc("any_peer", "call_remote", "reliable")
func _reg(ad: String, ver: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var why := ""
	if ver != ProjectSettings.get_setting("application/config/version"):
		why = "Oyun sürümleri farklı. Herkes aynı sürümü kullanmalı."
	elif in_match:
		why = "Bu odada maç sürüyor. Maç bitince tekrar dene."
	elif roster.size() >= kapasite():
		why = "Oda dolu (%d kişi)." % kapasite()
	if why != "":
		_deny.rpc_id(id, why)
		return
	var used := roster.map(func(r): return r.slot)
	var s := 0
	while s in used:
		s += 1
	roster.append({slot = s, peer = id, ad = _clean(ad), bot = false})
	roster.sort_custom(func(a, b): return a.slot < b.slot)
	_push_roster()


func _clean(s: String) -> String:
	s = s.strip_edges().replace("[", "(").replace("]", ")").substr(0, 14)
	return s if s != "" else "Oyuncu"


@rpc("authority", "call_remote", "reliable")
func _deny(msg: String) -> void:
	leave()
	failed.emit(msg)


func _push_roster() -> void:
	# yeni gelene yer açmak için fazla bot çıkar
	while bos_yer() < 0 and bot_sayisi() > 0:
		if takimli():
			bot_takim[0 if bot_takim[0] >= bot_takim[1] else 1] -= 1
		else:
			bot_ek -= 1
	_set_roster.rpc(roster, game_mode, [bot_ek, bot_takim, kral_harita])
	roster_changed.emit()


func bot_sayisi() -> int:
	return bot_takim[0] + bot_takim[1] if takimli() else bot_ek


## Odaya daha kaç bot sığar? Botlara karşı modunda haydutlara yer kalmalı.
func bos_yer() -> int:
	return (8 if game_mode == "botlar" else Db.MAX_PLAYERS) - roster.size() - bot_sayisi() if bot_sayisi() > 0 or roster.size() < Db.MAX_PLAYERS else 0


func bot_ekle(tm: int, n: int) -> void:
	if n > 0 and bos_yer() <= 0:
		return
	if tm >= 0:
		bot_takim[tm] = maxi(bot_takim[tm] + n, 0)
	else:
		bot_ek = maxi(bot_ek + n, 0)
	_push_roster()


## Tek başına oyunda hazır botlar gelir; arkadaş odası botsuz açılır.
func bot_sifirla(tek: bool) -> void:
	bot_ek = (3 if game_mode == "botlar" else 9) if tek else 0
	bot_takim = [4, 5] if tek else [0, 0]


func set_harita(h: String) -> void:
	kral_harita = h
	_push_roster()


## Oda sahibi modu değiştirir; odadakiler de görür.
func set_mode(m: String) -> void:
	if not m in Db.MODES or not is_server():
		return
	var eski := game_mode
	game_mode = m
	if not kral_harita in Db.HARITALAR.get(m, {}):
		kral_harita = ""
	if m != eski and room_code + local_code == "":
		bot_sifirla(true)
	_push_roster()


## Odaya en çok kaç kişi girebilir?
func kapasite() -> int:
	return Db.MAX_PLAYERS


func takimli() -> bool:
	return game_mode in ["bayrak", "kral", "kale", "awp"]


## Lobide takım seçimi (0 mavi, 1 kırmızı).
func takim_sec(t: int) -> void:
	if is_server():
		_takim_yaz(1, t)
	else:
		_takim_iste.rpc_id(1, t)


@rpc("any_peer", "call_remote", "reliable")
func _takim_iste(t: int) -> void:
	if multiplayer.is_server() and not in_match:
		_takim_yaz(multiplayer.get_remote_sender_id(), t)


func _takim_yaz(peer: int, t: int) -> void:
	for r in roster:
		if r.peer == peer and t in [0, 1]:
			r.takim = t
	_push_roster()


## Oda sahibi: insanları iki takıma rastgele ve eşit dağıt.
func karistir() -> void:
	var l := roster.duplicate()
	l.shuffle()
	for i in l.size():
		l[i].takim = i % 2
	_push_roster()


## Takım seçmeyenler küçük takıma gider. Eksik varsa neden başlayamadığını döndürür.
func _takimlar(list: Array) -> String:
	var n := [0, 0]
	if game_mode == "botlar":
		for r in list:
			r.takim = 0
		return ""
	for r in list:
		if r.get("takim", -1) >= 0:
			n[r.takim] += 1
	for r in list:
		if r.get("takim", -1) < 0:
			r.takim = 0 if n[0] <= n[1] else 1
			n[r.takim] += 1
	if n[0] == 0 or n[1] == 0:
		return "Bir takım boş: takım değiştirin ya da bot ekleyin."
	return ""


@rpc("authority", "call_remote", "reliable")
func _set_roster(r: Array, m: String = "klasik", b: Array = [0, [0, 0], ""]) -> void:
	var first := roster.is_empty()
	roster = r
	game_mode = m
	bot_ek = b[0]
	bot_takim = b[1]
	kral_harita = b[2]
	if first:
		joined.emit()
	roster_changed.emit()



func _on_left(id: int) -> void:
	if not is_server():
		return
	for r in roster:
		if r.peer == id:
			if in_match and is_instance_valid(game):
				game.player_left(r.slot)
			roster.erase(r)
			break
	_loaded.erase(id)
	_push_roster()


# --------------------------------------------------------------------- maç ---

func start_match(seed_: int = 0) -> void:
	if not is_server() or in_match:
		return
	var list := roster.duplicate(true)
	var used := list.map(func(r): return r.slot)
	var names := Db.BOT_NAMES.duplicate()
	names.shuffle()

	for r in list:
		if not takimli():
			r.erase("takim")
	var botlar: Array = []
	for tm in 2:
		for i in (bot_takim[tm] if takimli() else 0):
			botlar.append(tm)
	if not takimli():
		botlar.resize(bot_ek)
		botlar.fill(-1)
	for s in Db.MAX_PLAYERS:
		if botlar.is_empty():
			break
		if s in used:
			continue
		used.append(s)
		var b := {slot = s, peer = 1, ad = names.pop_back(), bot = true}
		var tm: int = botlar.pop_front()
		if tm >= 0:
			b.takim = tm
		list.append(b)
	if game_mode in Db.TAKIM_MODLARI and game_mode != "awptek":
		var neden := _takimlar(list)
		if neden != "":
			failed.emit(neden)
			return
	elif list.size() < 2:
		failed.emit("En az iki kişi gerekli: arkadaşını çağır ya da bot ekle.")
		return
	if game_mode == "botlar":
		# haydutlar: takım büyüdükçe sahaya daha çoğu sığar
		var azami := mini(Db.MAX_PLAYERS - list.size(), 5 + list.size() * 2)
		var no := 1
		for s in Db.MAX_PLAYERS:
			if azami <= 0:
				break
			if s in used:
				continue
			azami -= 1
			list.append({slot = s, peer = 1, ad = "Haydut %d" % no, bot = true, takim = 1})
			no += 1
	list.sort_custom(func(a, b): return a.slot < b.slot)
	_cfg = {seed = seed_ if seed_ != 0 else randi() & 0x7fffffff, list = list, level = bot_level, test = seed_ != 0, mode = game_mode}
	if game_mode == "awptek":
		for r in list:
			r.takim = r.slot
	if game_mode in Db.HARITALAR:
		var l: Array = Db.HARITALAR[game_mode].keys()
		_cfg.harita = kral_harita if kral_harita in l else l[(_cfg.seed / 7) % l.size()]
	if room_code != "":
		multiplayer.multiplayer_peer.tell({t = "durum", macta = true})
	_loaded = {}
	_begin.rpc(_cfg)


@rpc("authority", "call_local", "reliable")
func _begin(cfg: Dictionary) -> void:
	in_match = true
	match_started.emit(cfg)


## Her bilgisayar haritayı kurunca bunu çağırır.
func report_loaded() -> void:
	if multiplayer.is_server():
		_loaded[1] = true
	else:
		_im_loaded.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _im_loaded() -> void:
	_loaded[multiplayer.get_remote_sender_id()] = true


func all_loaded() -> bool:
	for r in roster:
		if not _loaded.has(r.peer):
			return false
	return true


func end_match() -> void:
	if is_server():
		_finish.rpc()


@rpc("authority", "call_local", "reliable")
func _finish() -> void:
	in_match = false
	if room_code != "" and multiplayer.is_server():
		multiplayer.multiplayer_peer.tell({t = "durum", macta = false})
	match_ended.emit()


# ------------------------------------------------------------ oyun mesajları ---

func _slot_of(peer: int) -> int:
	for r in roster:
		if r.peer == peer:
			return r.slot
	return -1


func to_server(m: String, a: Array = [], fast: bool = false) -> void:
	if multiplayer.is_server():
		game.callv(m, [_slot_of(1)] + a)
	elif fast:
		_up_fast.rpc_id(1, m, a)
	else:
		_up.rpc_id(1, m, a)


func to_all(m: String, a: Array = [], fast: bool = false) -> void:
	if fast:
		_down_fast.rpc(m, a)
	else:
		_down.rpc(m, a)
	game.callv(m, a)


func to_slot(slot: int, m: String, a: Array = []) -> void:
	for r in roster:
		if r.slot == slot:
			if r.peer == 1:
				game.callv(m, a)
			else:
				_down.rpc_id(r.peer, m, a)


func _up_any(m: String, a: Array) -> void:
	if not multiplayer.is_server() or not is_instance_valid(game) or not m.begins_with("c_") or not game.has_method(m):
		return
	var s := _slot_of(multiplayer.get_remote_sender_id())
	if s >= 0:
		game.callv(m, [s] + a)


@rpc("any_peer", "call_remote", "reliable", 1)
func _up(m: String, a: Array) -> void:
	_up_any(m, a)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _up_fast(m: String, a: Array) -> void:
	_up_any(m, a)


@rpc("authority", "call_remote", "reliable", 1)
func _down(m: String, a: Array) -> void:
	if is_instance_valid(game) and m.begins_with("s_"):
		game.callv(m, a)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _down_fast(m: String, a: Array) -> void:
	last_heard = Time.get_ticks_msec()
	hat.geldi()
	if is_instance_valid(game) and m.begins_with("s_"):
		game.callv(m, a)


# ---------------------------------------------------------------- oda kodu ---

func encode(ip: String, prt: int) -> String:
	var v := 0
	for x in ip.split("."):
		v = v * 256 + int(x)
	v = v * 256 + clampi(prt - PORT, 0, 255)
	var s := ""
	for i in 8:
		s = B32[v & 31] + s
		v >>= 5
	return s.substr(0, 4) + "-" + s.substr(4)


func decode(t: String) -> Array:
	t = t.strip_edges()
	if t.count(".") == 3:
		var q := t.split(":")
		if q[0].is_valid_ip_address():
			return [q[0], int(q[1]) if q.size() > 1 else PORT]
		return []
	if t == "localhost":
		return ["127.0.0.1", PORT]
	t = t.to_upper().replace("-", "").replace(" ", "").replace("O", "0").replace("I", "1").replace("L", "1").replace("U", "V")
	if t.length() != 8:
		return []
	var v := 0
	for c in t:
		var i := B32.find(c)
		if i < 0:
			return []
		v = v * 32 + i
	var prt := PORT + (v & 255)
	v >>= 8
	return ["%d.%d.%d.%d" % [(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255], prt]


func lan_ip() -> String:
	if local_only:
		return "127.0.0.1"
	var best := "127.0.0.1"
	var score := -1
	for f in IP.get_local_interfaces():
		var nm: String = (str(f.friendly) + str(f.name)).to_lower()
		for a in f.addresses:
			if a.count(".") != 3 or a.begins_with("127.") or a.begins_with("169.254."):
				continue
			var s := 1
			if a.begins_with("192.168."):
				s = 3
			elif a.begins_with("10."):
				s = 2
			# sanal bağdaştırıcılar arkadaşların göremediği adres verir
			for bad in ["virtual", "vethernet", "wsl", "vmware", "docker", "wiresock", "loopback"]:
				if nm.contains(bad):
					s = 0
			if s > score:
				score = s
				best = a
	return best


# ------------------------------------------------------- aynı ağdaki odalar ---

func start_search() -> void:
	rooms = {}
	if _udp_in:
		return
	_udp_in = PacketPeerUDP.new()
	if _udp_in.bind(FIND_PORT, "127.0.0.1" if local_only else "*") != OK:
		_udp_in = null


func stop_search() -> void:
	if _udp_in:
		_udp_in.close()
	_udp_in = null


## Tek bir hattan gelen konumların düzeni. Geliş aralığı ne kadar oynaksa görüntü o kadar
## geriden gelir; takılma yerine akıcılık.
class Hat:
	var pay := 0.12             # konumlar bu kadar geriden gösterilir (sn)
	var _ara := 0.05
	var _oynak := 0.02
	var _son := 0

	func geldi() -> void:
		var an := Time.get_ticks_msec()
		if _son > 0:
			var g := minf((an - _son) * 0.001, 0.5)
			_ara = lerpf(_ara, g, 0.05)
			_oynak = lerpf(_oynak, absf(g - _ara), 0.06)
			pay = move_toward(pay, clampf(_ara * 1.2 + _oynak * 2.2 + 0.01, 0.045, 0.4), 0.004)
		_son = an


@rpc("any_peer", "call_remote", "unreliable", 2)
func _ping(ms: int) -> void:
	_pong.rpc_id(multiplayer.get_remote_sender_id(), ms)


@rpc("authority", "call_remote", "unreliable", 2)
func _pong(ms: int) -> void:
	ping = int(lerpf(float(ping), float(Time.get_ticks_msec() - ms), 0.4)) if ping > 0 else Time.get_ticks_msec() - ms
	if room_ready_print or (is_instance_valid(game) and game.log_on):
		print("BAG %d ms, dogrudan %s, goruntu payi %d ms" % [Time.get_ticks_msec() - ms, dogrudan(), hat.pay * 1000.0])


func _process(dt: float) -> void:
	_ping_t += dt
	if _ping_t > 1.5:
		_ping_t = 0.0
		if online and not multiplayer.is_server() and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_ping.rpc_id(1, Time.get_ticks_msec())
	_tick += dt
	if _udp_out and online and multiplayer.is_server() and _tick > 1.0:
		var msg := JSON.stringify({oyun = "KAPAN", ad = my_name, sayi = roster.size(), port = port, mac = in_match}).to_utf8_buffer()
		for ip in _broadcasts():
			_udp_out.set_dest_address(ip, FIND_PORT)
			_udp_out.put_packet(msg)
	if _tick > 1.0:
		_tick = 0.0
	if _udp_in:
		while _udp_in.get_available_packet_count() > 0:
			var d := _udp_in.get_packet()
			var ip := _udp_in.get_packet_ip()
			var j: Variant = JSON.parse_string(d.get_string_from_utf8())
			if j is Dictionary and j.get("oyun") == "KAPAN":
				rooms[ip] = {ad = _clean(str(j.get("ad", "?"))), sayi = int(j.get("sayi", 1)), port = int(j.get("port", PORT)), mac = bool(j.get("mac", false)), t = Time.get_ticks_msec()}
		for ip in rooms.keys():
			if Time.get_ticks_msec() - rooms[ip].t > 4000:
				rooms.erase(ip)


func _broadcasts() -> Array:
	if local_only:
		return ["127.0.0.1"]
	var out := ["255.255.255.255"]
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a.substr(0, a.rfind(".")) + ".255")
	return out


# ---------------------------------------------------------------- internet ---

## Yönlendiriciden (UPnP) geçici bir kapı açmasını ister. Oda kapanınca kapı kaldırılır.
func _open_internet() -> void:
	upnp_state = "İnternet için kapı açılıyor..."
	code_changed.emit()
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
	_thread = Thread.new()
	_thread.start(_upnp_work.bind(port))


func _upnp_work(prt: int) -> void:
	var u := UPNP.new()
	var ok := u.discover(2500, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS and u.get_gateway() and u.get_gateway().is_valid_gateway()
	var ip := ""
	if ok:
		ok = u.add_port_mapping(prt, prt, "KAPAN", "UDP", 0) == UPNP.UPNP_RESULT_SUCCESS
		if ok:
			ip = u.query_external_address()
	_upnp_done.call_deferred(u if ok else null, ip)


func _upnp_done(u: UPNP, ip: String) -> void:
	if not online:
		return
	_upnp = u
	var p := ip.split(".")
	var shared := p.size() == 4 and (p[0] == "10" or ip.begins_with("192.168.") or (p[0] == "100" and int(p[1]) >= 64 and int(p[1]) < 128) or (p[0] == "172" and int(p[1]) >= 16 and int(p[1]) < 32))
	if u == null or p.size() != 4:
		upnp_state = "Modem kapı açmadı. Aynı Wi-Fi'da veya Radmin VPN gibi bir ağda oynayın."
	elif shared:
		upnp_state = "İnternet sağlayıcın ortak IP kullanıyor, dışarıdan bağlanılamaz. Radmin VPN deneyin."
	else:
		public_code = encode(ip, port)
		upnp_state = "İnternet kodu hazır."
	code_changed.emit()


func _exit_tree() -> void:
	if _upnp:
		_upnp.delete_port_mapping(port, "UDP")
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
