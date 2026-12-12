class_name RelayPeer
extends MultiplayerPeerExtension
## Онлайн по коду комнаты: все пакеты идут через сервер-посредник (server/relay.js) по WebSocket.
## Для Godot это обычное сетевое соединение, поэтому RPC, MultiplayerSynchronizer
## и MultiplayerSpawner работают так же, как с ENet. Клиенты видят только хоста (id 1),
## друг другу они пишут через хоста (server relay в SceneMultiplayer).

signal room_ready(code: String)

var room_code: String = ""
## Понятная причина, если не получилось (комната не найдена, сервер недоступен...).
var error_text: String = ""

var _ws := WebSocketPeer.new()
var _is_host: bool = false
var _id: int = 0
var _status: MultiplayerPeer.ConnectionStatus = MultiplayerPeer.CONNECTION_DISCONNECTED
var _target: int = 0
var _channel: int = 0
var _mode: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _refuse: bool = false
var _hello: String = ""
var _incoming: Array[Array] = []  # [[от кого, байты], ...]
var _peers: Array[int] = []


## Создать комнату. code — желаемый код (пусто — сервер придумает сам).
func host(url: String, code: String = "") -> Error:
	_is_host = true
	_id = 1
	_hello = JSON.stringify({"op": "host", "code": code})
	return _open(url)


func join(url: String, code: String) -> Error:
	_is_host = false
	_id = randi_range(2, 2147483646)
	_hello = JSON.stringify({"op": "join", "code": code.strip_edges().to_upper(), "id": _id})
	return _open(url)


func _open(url: String) -> Error:
	_ws.inbound_buffer_size = 1 << 21
	_ws.outbound_buffer_size = 1 << 21
	_ws.max_queued_packets = 8192
	var err := _ws.connect_to_url(url)
	if err == OK:
		_status = MultiplayerPeer.CONNECTION_CONNECTING
	return err


func _poll() -> void:
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if _hello != "":
			_ws.send_text(_hello)
			_hello = ""
		while _ws.get_available_packet_count() > 0:
			var pkt := _ws.get_packet()
			if _ws.was_string_packet():
				_on_control(pkt.get_string_from_utf8())
			elif pkt.size() >= 4 and _status == MultiplayerPeer.CONNECTION_CONNECTED:
				_incoming.append([pkt.decode_s32(0), pkt.slice(4)])
	elif state == WebSocketPeer.STATE_CLOSED and _status != MultiplayerPeer.CONNECTION_DISCONNECTED:
		if error_text == "":
			if _status == MultiplayerPeer.CONNECTION_CONNECTING:
				error_text = "Can't reach the game server. Check your internet and try again."
			else:
				error_text = "Lost connection to the game server."
		_drop_all()


func _on_control(text: String) -> void:
	var msg: Variant = JSON.parse_string(text)
	if typeof(msg) != TYPE_DICTIONARY:
		return
	var d: Dictionary = msg
	match str(d.get("op", "")):
		"hosted":
			room_code = str(d["code"])
			_status = MultiplayerPeer.CONNECTION_CONNECTED
			room_ready.emit(room_code)
		"joined":
			room_code = str(d["code"])
			_status = MultiplayerPeer.CONNECTION_CONNECTED
			_peers.append(1)
			peer_connected.emit(1)
		"peer_connected":
			var id := int(d["id"])
			if not _refuse and not _peers.has(id):
				_peers.append(id)
				peer_connected.emit(id)
		"peer_disconnected":
			var id := int(d["id"])
			if id == 1 and not _is_host:
				error_text = "The host left the game."
				_ws.close()
				_drop_all()
			elif _peers.has(id):
				_peers.erase(id)
				peer_disconnected.emit(id)
		"error":
			error_text = str(d.get("msg", "Server error."))
			_ws.close()


func _drop_all() -> void:
	for id in _peers.duplicate():
		peer_disconnected.emit(id)
	_peers.clear()
	_incoming.clear()
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED


# --- MultiplayerPeer ---------------------------------------------------------------

func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	var out := PackedByteArray()
	out.resize(4)
	out.encode_s32(0, _target)
	out.append_array(buffer)
	return _ws.put_packet(out)


func _get_packet_script() -> PackedByteArray:
	if _incoming.is_empty():
		return PackedByteArray()
	return _incoming.pop_front()[1]


func _get_available_packet_count() -> int:
	return _incoming.size()


func _get_packet_peer() -> int:
	return int(_incoming[0][0]) if not _incoming.is_empty() else 0


func _get_packet_channel() -> int:
	return 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _get_max_packet_size() -> int:
	return 1 << 20


func _set_target_peer(peer: int) -> void:
	_target = peer


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _get_unique_id() -> int:
	return _id


func _is_server() -> bool:
	return _is_host


func _is_server_relay_supported() -> bool:
	return true


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _set_refuse_new_connections(enable: bool) -> void:
	_refuse = enable


func _is_refusing_new_connections() -> bool:
	return _refuse


func _disconnect_peer(peer: int, _force: bool) -> void:
	if _is_host and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify({"op": "kick", "id": peer}))


func _close() -> void:
	_ws.close()
	_peers.clear()
	_incoming.clear()
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
