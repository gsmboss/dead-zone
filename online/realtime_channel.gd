class_name RealtimeChannel
extends Node
## Канал Supabase Realtime (WebSocket, протокол Phoenix v1): широковещательные сообщения между
## игроками одной комнаты — сигналинг WebRTC (предложение, ответ, ICE-кандидаты). Игровой трафик
## сюда не идёт, только знакомство устройств.

signal joined
signal message(event: String, payload: Dictionary)
signal failed(reason: String)

const HEARTBEAT_INTERVAL: float = 25.0
const JOIN_TIMEOUT: float = 12.0

enum Phase { CLOSED, CONNECTING, JOINING, JOINED }

var phase: Phase = Phase.CLOSED

var _socket := WebSocketPeer.new()
var _topic: String = ""
var _access_token: String = ""
var _ref: int = 0
var _join_ref: String = ""
var _heartbeat_left: float = 0.0
var _join_left: float = 0.0


## Подключиться к каналу topic (без префикса "realtime:")
func open(base_url: String, anon_key: String, access_token: String, topic: String) -> Error:
	close()
	_topic = "realtime:" + topic
	_access_token = access_token
	var ws_url: String = base_url.replace("https://", "wss://").replace("http://", "ws://") \
		+ "/realtime/v1/websocket?apikey=%s&vsn=1.0.0" % anon_key.uri_encode()
	_socket = WebSocketPeer.new()
	_socket.inbound_buffer_size = 256 * 1024
	var err: Error = _socket.connect_to_url(ws_url)
	if err != OK:
		push_warning("RealtimeChannel: не удалось открыть WebSocket (%s)" % error_string(err))
		return err
	phase = Phase.CONNECTING
	_join_left = JOIN_TIMEOUT
	return OK


func close() -> void:
	if phase != Phase.CLOSED:
		if phase == Phase.JOINED:
			_push("phx_leave", {})
		_socket.close()
	phase = Phase.CLOSED


func is_joined() -> bool:
	return phase == Phase.JOINED


## Разослать всем в канале (себе — нет)
func send(event: String, payload: Dictionary) -> void:
	if phase != Phase.JOINED:
		return
	_push("broadcast", {"type": "broadcast", "event": event, "payload": payload})


func _process(delta: float) -> void:
	if phase == Phase.CLOSED:
		return
	_socket.poll()
	var socket_state: WebSocketPeer.State = _socket.get_ready_state()
	if socket_state == WebSocketPeer.STATE_CLOSED:
		var reason: String = _socket.get_close_reason()
		phase = Phase.CLOSED
		failed.emit(UIKit.t("СВЯЗЬ С СЕРВЕРОМ ПОТЕРЯНА") if reason.is_empty() else reason)
		return
	if socket_state != WebSocketPeer.STATE_OPEN:
		_tick_join_timeout(delta)
		return
	if phase == Phase.CONNECTING:
		phase = Phase.JOINING
		_ref += 1
		_join_ref = str(_ref)
		_send_raw({"topic": _topic, "event": "phx_join", "ref": _join_ref, "join_ref": _join_ref,
			"payload": {"config": {"broadcast": {"self": false, "ack": false}, "presence": {"key": ""},
				"private": false}, "access_token": _access_token}})
		_heartbeat_left = HEARTBEAT_INTERVAL
	while _socket.get_available_packet_count() > 0:
		_handle(_socket.get_packet().get_string_from_utf8())
		if phase == Phase.CLOSED:
			return
	if phase == Phase.JOINING:
		_tick_join_timeout(delta)
	_heartbeat_left -= delta
	if _heartbeat_left <= 0.0:
		_heartbeat_left = HEARTBEAT_INTERVAL
		_ref += 1
		_send_raw({"topic": "phoenix", "event": "heartbeat", "payload": {}, "ref": str(_ref)})


func _tick_join_timeout(delta: float) -> void:
	_join_left -= delta
	if _join_left <= 0.0:
		close()
		failed.emit(UIKit.t("СЕРВЕР НЕ ОТВЕЧАЕТ"))


func _handle(text: String) -> void:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		return
	var packet: Dictionary = data
	if str(packet.get("topic", "")) != _topic:
		return
	var event: String = str(packet.get("event", ""))
	var payload: Dictionary = packet.get("payload", {}) if packet.get("payload") is Dictionary else {}
	match event:
		"phx_reply":
			if phase == Phase.JOINING and str(packet.get("ref", "")) == _join_ref:
				if str(payload.get("status", "")) == "ok":
					phase = Phase.JOINED
					joined.emit()
				else:
					var response: Variant = payload.get("response", {})
					push_warning("RealtimeChannel: вход в канал отклонён: %s" % str(response))
					close()
					failed.emit(UIKit.t("СЕРВЕР НЕ ПУСТИЛ В КОМНАТУ"))
		"broadcast":
			var inner: Variant = payload.get("payload", {})
			if inner is Dictionary:
				message.emit(str(payload.get("event", "")), inner)
		"phx_error", "phx_close":
			if phase != Phase.CLOSED:
				close()
				failed.emit(UIKit.t("СВЯЗЬ С СЕРВЕРОМ ПОТЕРЯНА"))


func _push(event: String, payload: Dictionary) -> void:
	_ref += 1
	_send_raw({"topic": _topic, "event": event, "payload": payload, "ref": str(_ref), "join_ref": _join_ref})


func _send_raw(packet: Dictionary) -> void:
	if _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_socket.send_text(JSON.stringify(packet))
