class_name OnlineRoom
extends Node
## Онлайн-комната по коду: игроки знакомятся через канал Supabase Realtime (RealtimeChannel), а играют
## напрямую по WebRTC (WebRTCMultiplayerPeer, плагин addons/webrtc). Хост — всегда peer 1, как в игре
## по Wi-Fi, поэтому вся логика Net/MatchManager работает без изменений.
## Сигналинг: клиент шлёт join (свой случайный peer id) → хост делает предложение (sdp) → ответ (sdp)
## → обе стороны шлют ICE-кандидаты (ice). Сообщения адресные (поле to), чужие пропускаются.

signal status(text: String)
signal failed(reason: String)

const CODE_CHARS: String = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const CODE_LENGTH: int = 5
## Клиент повторяет join, пока хост не ответит
const JOIN_RETRY: float = 2.0
## Хост не ответил за это время — комнаты нет
const JOIN_GIVE_UP: float = 15.0
const MAX_PEER_ID: int = 2147483647

var code: String = ""
var host: bool = false
var peer: WebRTCMultiplayerPeer
var my_peer_id: int = 0
## Сколько мест в комнате (вместе с хостом)
var max_players: int = 4
## Версия протокола игры: разные версии в одну комнату не пускаются
var protocol: int = 0
## Хост: можно ли сейчас впускать (в матче — нет)
var accepting: bool = true

var _channel: RealtimeChannel
var _connections: Dictionary = {}  # peer_id -> WebRTCPeerConnection
var _ice_servers: Array = []
var _answered: bool = false
var _retry_left: float = 0.0
var _give_up_left: float = 0.0


## Есть ли плагин WebRTC (без него WebRTCPeerConnection не инициализируется)
static func is_supported() -> bool:
	if not ClassDB.class_exists(&"WebRTCPeerConnection"):
		return false
	var test := WebRTCPeerConnection.new()
	var ok: bool = test.initialize({}) == OK
	test.close()
	return ok


static func make_code() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var result: String = ""
	for i: int in CODE_LENGTH:
		result += CODE_CHARS[rng.randi_range(0, CODE_CHARS.length() - 1)]
	return result


## Привести введённый код к виду комнаты (заглавные, без пробелов и похожих букв)
static func normalize_code(text: String) -> String:
	var result: String = ""
	for character: String in text.strip_edges().to_upper():
		match character:
			"O":
				character = "0"
			"I", "L":
				character = "1"
		if character in CODE_CHARS:
			result += character
	return result


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Создать комнату. config — OnlineConfig, token — доступ игрока (Account)
func open_as_host(room_code: String, config: OnlineConfig, token: String) -> Error:
	host = true
	code = room_code
	my_peer_id = 1
	peer = WebRTCMultiplayerPeer.new()
	var err: Error = peer.create_server()
	if err != OK:
		return err
	return _open_channel(config, token)


## Войти в комнату по коду
func open_as_client(room_code: String, config: OnlineConfig, token: String) -> Error:
	host = false
	code = room_code
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	my_peer_id = rng.randi_range(2, MAX_PEER_ID)
	peer = WebRTCMultiplayerPeer.new()
	var err: Error = peer.create_client(my_peer_id)
	if err != OK:
		return err
	if _create_connection(1) == null:
		return ERR_CANT_CREATE
	_give_up_left = JOIN_GIVE_UP
	return _open_channel(config, token)


func close() -> void:
	if _channel != null:
		_channel.close()
	for conn: WebRTCPeerConnection in _connections.values():
		conn.close()
	_connections.clear()
	if peer != null:
		peer.close()


## Хост: игрок отключился — забыть его соединение
func forget(peer_id: int) -> void:
	var conn: WebRTCPeerConnection = _connections.get(peer_id)
	if conn != null:
		conn.close()
	_connections.erase(peer_id)
	if peer != null and peer.has_peer(peer_id):
		peer.remove_peer(peer_id)


## Клиент: соединились — канал знакомства больше не нужен (экономим лимит соединений сервера)
func on_connected() -> void:
	_answered = true
	if not host and _channel != null:
		_channel.close()


func _open_channel(config: OnlineConfig, token: String) -> Error:
	_ice_servers = config.get_ice_servers()
	_channel = RealtimeChannel.new()
	_channel.name = "Signaling"
	add_child(_channel)
	_channel.joined.connect(_on_channel_joined)
	_channel.message.connect(_on_channel_message)
	_channel.failed.connect(_on_channel_failed)
	return _channel.open(config.get_base_url(), config.anon_key, token, config.room_prefix + code)


func _process(delta: float) -> void:
	if host or _answered or _channel == null:
		return
	_give_up_left -= delta
	if _give_up_left <= 0.0:
		_answered = true
		failed.emit(UIKit.t("КОМНАТА %s НЕ НАЙДЕНА") % code)
		return
	if not _channel.is_joined():
		return
	_retry_left -= delta
	if _retry_left <= 0.0:
		_retry_left = JOIN_RETRY
		_channel.send("join", {"id": my_peer_id, "protocol": protocol})


func _on_channel_joined() -> void:
	if host:
		status.emit(UIKit.t("КОМНАТА %s ОТКРЫТА — СКАЖИ КОД ДРУЗЬЯМ") % code)
	else:
		status.emit(UIKit.t("ИЩЕМ КОМНАТУ %s…") % code)
		_retry_left = 0.0


func _on_channel_failed(reason: String) -> void:
	# Клиенту канал уже не нужен после соединения; хосту без него не войдут новые игроки
	if not host and _answered:
		return
	failed.emit(reason)


func _on_channel_message(event: String, payload: Dictionary) -> void:
	var to: int = int(payload.get("to", 0))
	match event:
		"join":
			if host:
				_on_join_request(int(payload.get("id", 0)), int(payload.get("protocol", -1)))
		"reject":
			if not host and to == my_peer_id:
				_answered = true
				failed.emit(str(payload.get("reason", "")))
		"sdp":
			if to == my_peer_id:
				_on_remote_sdp(int(payload.get("from", 0)), str(payload.get("type", "")), str(payload.get("sdp", "")))
		"ice":
			if to == my_peer_id:
				var conn: WebRTCPeerConnection = _connections.get(int(payload.get("from", 0)))
				if conn != null:
					conn.add_ice_candidate(str(payload.get("media", "")), int(payload.get("index", 0)),
						str(payload.get("name", "")))


## Хост: клиент просится в комнату
func _on_join_request(peer_id: int, client_protocol: int) -> void:
	if peer_id < 2 or peer_id > MAX_PEER_ID:
		return
	if _connections.has(peer_id):
		return  # повтор join, пока идёт соединение
	var reason: String = ""
	if client_protocol != protocol:
		reason = "РАЗНЫЕ ВЕРСИИ ИГРЫ — ОБНОВИТЕ ИГРУ"
	elif not accepting:
		reason = "ИГРА УЖЕ ИДЁТ — ДОЖДИСЬ КОНЦА МАТЧА"
	elif _connections.size() >= max_players - 1:
		reason = "ЛОББИ ЗАПОЛНЕНО"
	if not reason.is_empty():
		_channel.send("reject", {"to": peer_id, "reason": UIKit.t(reason)})
		return
	var conn: WebRTCPeerConnection = _create_connection(peer_id)
	if conn == null:
		return
	var err: Error = conn.create_offer()
	if err != OK:
		push_warning("OnlineRoom: не удалось создать предложение для %d (%s)" % [peer_id, error_string(err)])
		forget(peer_id)


func _on_remote_sdp(from_id: int, type: String, sdp: String) -> void:
	var conn: WebRTCPeerConnection = _connections.get(from_id)
	if conn == null or type.is_empty() or sdp.is_empty():
		return
	if not host:
		_answered = true  # хост ответил — комната есть
		status.emit(UIKit.t("СОЕДИНЯЕМСЯ…"))
	var err: Error = conn.set_remote_description(type, sdp)
	if err != OK:
		push_warning("OnlineRoom: чужое описание соединения не принято (%s)" % error_string(err))


func _create_connection(peer_id: int) -> WebRTCPeerConnection:
	var conn := WebRTCPeerConnection.new()
	var err: Error = conn.initialize({"iceServers": _ice_servers})
	if err != OK:
		push_error("OnlineRoom: WebRTC недоступен (%s) — нет плагина addons/webrtc?" % error_string(err))
		failed.emit(UIKit.t("НЕТ ПЛАГИНА WEBRTC"))
		return null
	conn.session_description_created.connect(_on_description_created.bind(peer_id))
	conn.ice_candidate_created.connect(_on_ice_created.bind(peer_id))
	err = peer.add_peer(conn, peer_id)
	if err != OK:
		push_warning("OnlineRoom: add_peer %d — %s" % [peer_id, error_string(err)])
		conn.close()
		return null
	_connections[peer_id] = conn
	return conn


func _on_description_created(type: String, sdp: String, peer_id: int) -> void:
	var conn: WebRTCPeerConnection = _connections.get(peer_id)
	if conn == null:
		return
	conn.set_local_description(type, sdp)
	_send_signal("sdp", {"to": peer_id, "type": type, "sdp": sdp})


func _on_ice_created(media: String, index: int, candidate: String, peer_id: int) -> void:
	_send_signal("ice", {"to": peer_id, "media": media, "index": index, "name": candidate})


func _send_signal(event: String, payload: Dictionary) -> void:
	if _channel == null or not _channel.is_joined():
		return
	payload["from"] = my_peer_id
	_channel.send(event, payload)
