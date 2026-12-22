extends MultiplayerPeerExtension
## Oyuncuları WebSocket üzerinden oda sunucusuyla (web/sunucu.js) bağlar.
## Tarayıcı ve masaüstü aynı odada oynayabilir. Oda sahibinin kimliği hep 1'dir.
##
## Tarayıcılar odaya girince birbirine doğrudan da bağlanır (WebRTC): yan yana duran iki bilgisayarın
## iletisi uzaktaki sunucuyu dolaşmaz. Doğrudan hat kurulamazsa ya da koparsa her şey sunucudan sürer.
## Kanallar: 1 kayıpsız, 2 konum (atılabilir), 3 bağlantı bilgisi, 4 "artık doğrudan yolluyorum",
## 5 "doğrudan hattı bıraktım, son aldığım şu", 6 doğrudan hatta kaybolmuş olabilecek ileti.

signal room_ready(code: String)
signal refused(msg: String)

const MAX := 60000
const STUN := ["stun:stun.l.google.com:19302", "stun:stun.cloudflare.com:3478"]
const SESSIZ := 5000          # bu kadar ms ses gelmezse doğrudan hat bırakılır

var ws := WebSocketPeer.new()
var code := ""
var _want := {}
var _id := 0
var _status := MultiplayerPeer.CONNECTION_CONNECTING
var _in: Array = []           # [gönderen, kanal, veri]
var _target := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _chan := 0
var _sent := false
var _t0 := 0
var _uyeler: Array[int] = []  # oda sahibinde: odadakilerin kimlikleri
var _deneme := 0
var dogrudan := {}            # eş -> hat (aşağıda _hat)
var yasak := OS.has_feature("web") and str(JavaScriptBridge.eval("String(window.KAPAN_DOGRUDAN)", true)) == "false"


func open(url: String, want: Dictionary) -> Error:
	_want = want
	_t0 = Time.get_ticks_msec()
	ws.inbound_buffer_size = 1 << 20
	ws.outbound_buffer_size = 1 << 20
	ws.max_queued_packets = 4096
	return ws.connect_to_url(url)


func tell(d: Dictionary) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(d))


func _poll() -> void:
	ws.poll()
	var st := ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN and not _sent:
		_sent = true
		if not OS.has_feature("web"):
			ws.set_no_delay(true)     # küçük iletiler birikmeden hemen gitsin
		ws.send_text(JSON.stringify(_want))
	while ws.get_available_packet_count() > 0:
		var p := ws.get_packet()
		if ws.was_string_packet():
			var j: Variant = JSON.parse_string(p.get_string_from_utf8())
			if j is Dictionary:
				_command(j)
		elif p.size() >= 5:
			_geldi(p.decode_s32(0), p[4], p.slice(5))
	_hatlar()
	if st == WebSocketPeer.STATE_CLOSED and _status != MultiplayerPeer.CONNECTION_DISCONNECTED:
		var was := _status
		_status = MultiplayerPeer.CONNECTION_DISCONNECTED
		if was == MultiplayerPeer.CONNECTION_CONNECTING:
			refused.emit("Oda sunucusuna ulaşılamadı.")
		elif _id != 1:
			peer_disconnected.emit(1)
	elif _status == MultiplayerPeer.CONNECTION_CONNECTING and Time.get_ticks_msec() - _t0 > 40000:
		_close()
		refused.emit("Oda sunucusu yanıt vermedi.")


func _command(j: Dictionary) -> void:
	match str(j.get("t", "")):
		"oda", "girdi":
			_id = int(j.id)
			code = str(j.kod)
			_status = MultiplayerPeer.CONNECTION_CONNECTED
			room_ready.emit(code)
			if _id != 1:
				peer_connected.emit(1)
				_hat_ac(1)
		"geldi":
			_uyeler.append(int(j.id))
			peer_connected.emit(int(j.id))
		"gitti":
			_uyeler.erase(int(j.id))
			_hat_kapat(int(j.id))
			dogrudan.erase(int(j.id))
			peer_disconnected.emit(int(j.id))
		"hata":
			_close()
			refused.emit(str(j.get("m", "Bağlanılamadı.")))


func _put_packet_script(b: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	var fast := _mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE
	var hedef := _target if _id == 1 else 1
	if hedef != 0:
		if dogrudan.has(hedef) and _hattan(dogrudan[hedef], b, fast):
			return OK
		return _sunucudan(hedef, 2 if fast else 1, b)
	# herkese: doğrudan bağlı olanlara kendi hattından, ötekilere sunucudan
	if not dogrudan.values().any(func(h: Dictionary) -> bool: return h.acik or h.bekler):
		return _sunucudan(0, 2 if fast else 1, b)
	for p: int in _uyeler:
		if not (dogrudan.has(p) and _hattan(dogrudan[p], b, fast)):
			_sunucudan(p, 2 if fast else 1, b)
	return OK


func _sunucudan(hedef: int, kanal: int, b: PackedByteArray) -> Error:
	if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_UNAVAILABLE
	# konumlar kayıpsız hatta birikmesin: tıkanınca yenisi gelir
	if kanal == 2 and ws.get_current_outbound_buffered_amount() > 12288:
		return OK
	var h := PackedByteArray()
	h.resize(5)
	h.encode_s32(0, hedef)
	h[4] = kanal
	h.append_array(b)
	return ws.send(h, WebSocketPeer.WRITE_MODE_BINARY)


# ---------------------------------------------------------- doğrudan hat ---

## Hattı misafir başlatır, oda sahibi yanıtlar.
func _hat_ac(es: int) -> Dictionary:
	if yasak or not OS.has_feature("web") or dogrudan.has(es):
		return dogrudan.get(es, {})
	var pc := WebRTCPeerConnection.new()
	if pc.initialize({iceServers = [{urls = STUN}]}) != OK:
		return {}
	var h := {pc = pc, es = es,
		kayipsiz = pc.create_data_channel("k", {negotiated = true, id = 1, ordered = true}),
		# sırasız: kaybolan bir konum arkasından gelen tazesini bekletmez, eskiyi sıra sayısı eler
		hizli = pc.create_data_channel("h", {negotiated = true, id = 2, ordered = false, maxRetransmits = 0}),
		hizli_giden = 0, hizli_gelen = -1,
		acik = false,         # kendi iletilerim bu hattan gidiyor
		bekler = false,       # hat bırakıldı, eşin son aldığı sıra bekleniyor
		olu = false, bildirdi = false, acildi = false, olum = 0, gonderilen = 0, alinan = 0, onay = 0, saklanan = [], kuyruk = [],
		isaret = false, erken = [], ses = Time.get_ticks_msec(), nabiz = 0, hizli_ses = -9999}
	dogrudan[es] = h
	pc.session_description_created.connect(func(tur: String, sdp: String) -> void:
		pc.set_local_description(tur, sdp)
		_bilgi(es, {t = tur, s = sdp}))
	pc.ice_candidate_created.connect(func(m: String, i: int, ad: String) -> void:
		_bilgi(es, {t = "ice", m = m, i = i, s = ad}))
	if _id != 1:
		pc.create_offer()
	return h


func _bilgi(es: int, d: Dictionary) -> void:
	_sunucudan(es, 3, JSON.stringify(d).to_utf8_buffer())


func _hatlar() -> void:
	var an := Time.get_ticks_msec()
	for h: Dictionary in dogrudan.values():
		if h.olu:
			# açıkken kopan hat (sekme arka plana alındı, Wi-Fi gitti) yeniden denenir
			if h.acildi and not h.bekler and _id != 1 and _deneme < 6 and an - h.olum > 4000:
				_deneme += 1
				dogrudan.erase(h.es)
				_hat_ac(h.es)
			continue
		var pc: WebRTCPeerConnection = h.pc
		pc.poll()
		var k: WebRTCDataChannel = h.kayipsiz
		var z: WebRTCDataChannel = h.hizli
		while k.get_available_packet_count() > 0:
			var p := k.get_packet()
			h.ses = an
			if p.size() < 5:
				# nabız: karşının aldığı son sıra, saklananlar boşalır
				if p.size() == 4:
					h.onay = p.decode_u32(0)
					while not h.saklanan.is_empty() and h.saklanan[0][0] <= h.onay:
						h.saklanan.pop_front()
				continue
			h.alinan = p.decode_u32(0)
			if h.isaret:
				_in.append([h.es, 1, p.slice(4)])
			else:
				h.erken.append(p.slice(4))
		while z.get_available_packet_count() > 0:
			var p := z.get_packet()
			h.ses = an
			h.hizli_ses = an
			if p.size() < 2:
				continue
			var sira := p.decode_u16(0)
			if h.hizli_gelen >= 0 and ((sira - int(h.hizli_gelen) - 1) & 0xffff) >= 0x7fff:
				continue          # aynısı ya da daha yenisi geldi
			h.hizli_gelen = sira
			_in.append([h.es, 2, p.slice(2)])
		var kopuk: bool = k.get_ready_state() >= WebRTCDataChannel.STATE_CLOSING or pc.get_connection_state() >= WebRTCPeerConnection.STATE_FAILED
		if not h.acik and k.get_ready_state() == WebRTCDataChannel.STATE_OPEN and z.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
			# sunucudan giden son ileti bu işaret; karşı taraf sırayı ona göre korur
			_sunucudan(h.es, 4, PackedByteArray())
			h.acik = true
			h.acildi = true
			h.ses = an
		if h.acik:
			if an - h.nabiz > 1000:
				h.nabiz = an
				var n := PackedByteArray()
				n.resize(4)
				n.encode_u32(0, h.alinan)
				k.put_packet(n)
			if kopuk or an - h.ses > SESSIZ:
				_hat_birak(h)
		elif kopuk or an - h.ses > 25000:
			h.olu = true          # hiç kurulamadı, sunucudan sürer
			pc.close()


## İletiyi doğrudan hattan yollar; hat açık değilse false.
func _hattan(h: Dictionary, b: PackedByteArray, fast: bool) -> bool:
	if h.bekler and not fast:
		h.kuyruk.append(b)
		return true
	if not h.acik:
		return false
	if fast:
		var z: WebRTCDataChannel = h.hizli
		if z.get_ready_state() == WebRTCDataChannel.STATE_OPEN and z.get_buffered_amount() < 8192:
			h.hizli_giden = (h.hizli_giden + 1) & 0xffff
			var q := PackedByteArray()
			q.resize(2)
			q.encode_u16(0, h.hizli_giden)
			q.append_array(b)
			z.put_packet(q)
		return true
	h.gonderilen += 1
	var p := PackedByteArray()
	p.resize(4)
	p.encode_u32(0, h.gonderilen)
	p.append_array(b)
	h.saklanan.append([h.gonderilen, p])
	# hat o anda kapandıysa saklananlar sunucudan yeniden yollanır (_geldi, 5)
	var k: WebRTCDataChannel = h.kayipsiz
	if k.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
		k.put_packet(p)
	return true


## Doğrudan hat koptu: son aldığım sırayı bildirir, karşının yanıtını beklerim.
func _hat_birak(h: Dictionary, yanit: bool = true) -> void:
	h.acik = false
	h.olu = true
	h.bildirdi = true
	h.olum = Time.get_ticks_msec()
	h.bekler = yanit
	h.pc.close()
	var n := PackedByteArray()
	n.resize(4)
	n.encode_u32(0, h.alinan)
	_sunucudan(h.es, 5, n)


func _hat_kapat(es: int) -> void:
	if dogrudan.has(es) and not dogrudan[es].olu:
		dogrudan[es].olu = true
		dogrudan[es].acik = false
		dogrudan[es].pc.close()


## Sunucudan gelen ileti.
func _geldi(es: int, kanal: int, v: PackedByteArray) -> void:
	match kanal:
		1:
			_in.append([es, 1, v])
		2:
			# doğrudan hattan taze konum gelirken sunucudaki eskisi atılır
			if not dogrudan.has(es) or Time.get_ticks_msec() - int(dogrudan[es].hizli_ses) > 1000:
				_in.append([es, 2, v])
		3:
			var d: Variant = JSON.parse_string(v.get_string_from_utf8())
			if d is Dictionary and d.get("t") == "offer" and dogrudan.has(es) and dogrudan[es].olu and not dogrudan[es].bekler:
				dogrudan.erase(es)
			var h := _hat_ac(es)
			if h.is_empty() or h.olu or not d is Dictionary:
				return
			if d.get("t") == "ice":
				h.pc.add_ice_candidate(str(d.m), int(d.i), str(d.s))
			elif d.get("t") in ["offer", "answer"]:
				h.pc.set_remote_description(d.t, str(d.s))
		4:
			if dogrudan.has(es):
				var h: Dictionary = dogrudan[es]
				h.isaret = true
				for p in h.erken:
					_in.append([es, 1, p])
				h.erken = []
		5:
			if dogrudan.has(es) and v.size() == 4:
				var h: Dictionary = dogrudan[es]
				if not h.bildirdi:
					_hat_birak(h, false)
				var son := v.decode_u32(0)
				for q in h.saklanan:
					if q[0] > son:
						_sunucudan(es, 6, q[1])
				h.saklanan = []
				h.bekler = false
				for b in h.kuyruk:
					_sunucudan(es, 1, b)
				h.kuyruk = []
		6:
			if dogrudan.has(es) and v.size() > 4 and v.decode_u32(0) > dogrudan[es].alinan:
				dogrudan[es].alinan = v.decode_u32(0)
				_in.append([es, 1, v.slice(4)])


func hepsi_dogrudan() -> bool:
	return dogrudan_sayi() >= (_uyeler.size() if _id == 1 else 1)


## Kaç kişiyle doğrudan bağlıyız (ekrandaki gecikme yazısı ve testler için).
func dogrudan_sayi() -> int:
	return dogrudan.values().filter(func(h: Dictionary) -> bool: return h.acik).size()


func _get_packet_script() -> PackedByteArray:
	return _in.pop_front()[2] if not _in.is_empty() else PackedByteArray()


func _get_available_packet_count() -> int:
	return _in.size()


func _get_packet_peer() -> int:
	return _in[0][0] if not _in.is_empty() else 0


func _get_packet_channel() -> int:
	return 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _get_max_packet_size() -> int:
	return MAX


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _get_unique_id() -> int:
	return _id


func _is_server() -> bool:
	return _id == 1


func _is_server_relay_supported() -> bool:
	return false


func _set_target_peer(p: int) -> void:
	_target = p


func _set_transfer_channel(c: int) -> void:
	_chan = c


func _get_transfer_channel() -> int:
	return _chan


func _set_transfer_mode(m: MultiplayerPeer.TransferMode) -> void:
	_mode = m


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _is_refusing_new_connections() -> bool:
	return false


func _set_refuse_new_connections(_e: bool) -> void:
	pass


func _disconnect_peer(p: int, _force: bool) -> void:
	tell({t = "at", id = p})


func _close() -> void:
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	for es: int in dogrudan:
		_hat_kapat(es)
	ws.close()
