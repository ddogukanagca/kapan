extends MultiplayerPeerExtension
## Oyuncuları WebSocket üzerinden oda sunucusuyla (web/sunucu.js) bağlar.
## Tarayıcı ve masaüstü aynı odada oynayabilir. Oda sahibinin kimliği hep 1'dir.

signal room_ready(code: String)
signal refused(msg: String)

const MAX := 60000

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
		ws.send_text(JSON.stringify(_want))
	while ws.get_available_packet_count() > 0:
		var p := ws.get_packet()
		if ws.was_string_packet():
			var j: Variant = JSON.parse_string(p.get_string_from_utf8())
			if j is Dictionary:
				_command(j)
		elif p.size() > 5:
			_in.append([p.decode_s32(0), p[4], p.slice(5)])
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
		"geldi":
			peer_connected.emit(int(j.id))
		"gitti":
			peer_disconnected.emit(int(j.id))
		"hata":
			_close()
			refused.emit(str(j.get("m", "Bağlanılamadı.")))


func _put_packet_script(b: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	# konumlar kayıpsız hatta birikmesin: tıkanınca yenisi gelir
	var fast := _mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE
	if fast and ws.get_current_outbound_buffered_amount() > 32768:
		return OK
	var h := PackedByteArray()
	h.resize(5)
	h.encode_s32(0, _target)
	h[4] = 2 if fast else 1
	h.append_array(b)
	return ws.send(h, WebSocketPeer.WRITE_MODE_BINARY)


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
	ws.close()
