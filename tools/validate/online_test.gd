extends Node
## Проверка онлайна без сервера: плагин WebRTC (два соединения в одном процессе), коды комнат,
## ники, разбор сообщений Realtime, форма вью-моделей (кончик ствола для обвесов).
## Запуск: godot --headless --path . tools/validate/online_test.tscn

var _problems: int = 0


func _ready() -> void:
	_check_codes()
	_check_nicknames()
	_check_levels()
	_check_magic_link()
	_check_guest()
	_check_realtime_parsing()
	_check_gun_geometry()
	_check_save_signature()
	await _check_webrtc()
	print("\nИТОГ: %s" % ("проблем нет" if _problems == 0 else "проблем: %d" % _problems))
	get_tree().quit(1 if _problems > 0 else 0)


func _fail(text: String) -> void:
	_problems += 1
	print("  ОШИБКА: " + text)


func _check_codes() -> void:
	print("=== Коды комнат ===")
	var code: String = OnlineRoom.make_code()
	if code.length() != OnlineRoom.CODE_LENGTH or OnlineRoom.normalize_code(code) != code:
		_fail("make_code: %s" % code)
	var normalized: String = OnlineRoom.normalize_code(" ab-cde ")
	if normalized != "ABCDE":
		_fail("normalize_code(' ab-cde ') = %s" % normalized)
	print("  код: %s, ввод 'xy o1z' → %s" % [code, OnlineRoom.normalize_code("xy o1z")])


func _check_nicknames() -> void:
	print("=== Ники ===")
	var cases: Dictionary = {"Вася_99": false, "ab": false, "Player One": false, "Ёжик": false,
		"x".repeat(17): false, "Zombie_Killer": true, "Vasya_99": true, "abc": true}
	for nick: String in cases:
		var ok: bool = Account.check_nickname(nick).is_empty()
		if ok != bool(cases[nick]):
			_fail("ник '%s': ожидалось %s" % [nick, cases[nick]])
	var filtered: Dictionary = {"Вася Pro_1!": "Pro_1", "Zombie Killer": "ZombieKiller", "ёжик": "",
		"a".repeat(30): "a".repeat(Account.NICK_MAX)}
	for raw: String in filtered:
		if Account.filter_nickname(raw) != str(filtered[raw]):
			_fail("фильтр ника '%s' → '%s'" % [raw, Account.filter_nickname(raw)])


func _check_levels() -> void:
	print("=== Уровни ===")
	if PlayerLevel.level_for_xp(0) != 1 or PlayerLevel.level_for_xp(PlayerLevel.xp_to_next(1) - 1) != 1:
		_fail("уровень 1 в начале")
	if PlayerLevel.level_for_xp(PlayerLevel.xp_to_next(1)) != 2:
		_fail("уровень 2 после первой планки опыта")
	if PlayerLevel.level_for_xp(2000000000) != PlayerLevel.MAX_LEVEL:
		_fail("потолок уровня")
	var half: int = PlayerLevel.xp_to_next(1) / 2
	if absf(PlayerLevel.progress(half) - 0.5) > 0.01:
		_fail("полоска опыта: %f" % PlayerLevel.progress(half))
	if PlayerLevel.xp_for_event(&"kill", 3) != 30 or PlayerLevel.xp_for_event(&"unknown", 5) != 0:
		_fail("опыт за события")
	if PlayerLevel.xp_from_stats({"kill": 10, "mission_win": 1}) != 250:
		_fail("опыт по старой статистике")
	# Новый уровень даёт монеты (без записи на диск: сохранение откладывается и тест его не ждёт)
	var saved_xp: int = GameState.xp
	var saved_coins: int = GameState.coins
	GameState.xp = 0
	var levels: Array[int] = []
	var on_level := func(level: int) -> void: levels.append(level)
	GameState.level_changed.connect(on_level)
	GameState.add_xp(PlayerLevel.xp_to_next(1) + PlayerLevel.xp_to_next(2))
	GameState.level_changed.disconnect(on_level)
	var expected: int = saved_coins + PlayerLevel.reward_for(2) + PlayerLevel.reward_for(3)
	if levels != [3] or GameState.get_level() != 3 or GameState.coins != expected:
		_fail("награда за уровни: %s, монет %d вместо %d" % [str(levels), GameState.coins, expected])
	GameState.xp = saved_xp
	GameState.coins = saved_coins


## Гость: флаг из ответа сервера и ник гостя по правилам
func _check_guest() -> void:
	var saved: Array = [Account.state, Account.user_id, Account.is_guest, Account._access_token,
		Account._refresh_token, Account._expires_at, Account.nickname]
	Account._apply_session({"access_token": "a", "refresh_token": "r", "expires_in": 3600,
		"user": {"id": "u1", "is_anonymous": true}})
	if not Account.is_guest or Account.user_id != "u1":
		_fail("гость: is_anonymous не распознан")
	Account._apply_session({"access_token": "a", "refresh_token": "r", "user": {"id": "u1", "is_anonymous": false,
		"email": "x@y.zz"}})
	if Account.is_guest:
		_fail("гость: после привязки почты остался гостем")
	for number: int in [1000, 99999]:
		if not Account.is_valid_nickname("%s%d" % [Account.GUEST_NICK_PREFIX, number]):
			_fail("гость: ник %s%d не проходит правила" % [Account.GUEST_NICK_PREFIX, number])
	Account.state = saved[0]
	Account.user_id = saved[1]
	Account.is_guest = saved[2]
	Account._access_token = saved[3]
	Account._refresh_token = saved[4]
	Account._expires_at = saved[5]
	Account.nickname = saved[6]
	Account._save()
	print("ok: гостевой аккаунт")


func _check_magic_link() -> void:
	print("=== Ссылка из письма ===")
	var body: Dictionary = Account._link_verify_body(
		"https://x.supabase.co/auth/v1/verify?token=abc123def&type=magiclink&redirect_to=http://localhost:3000")
	if str(body.get("token_hash", "")) != "abc123def" or str(body.get("type", "")) != "magiclink":
		_fail("ссылка не разобрана: %s" % str(body))
	if not Account._link_verify_body("123456").is_empty():
		_fail("цифровой код принят за ссылку")
	var page: String = "http://localhost:3000/#access_token=eyJ.a.b&expires_at=1800000000&expires_in=3600" \
		+ "&refresh_token=r3fr35h&token_type=bearer&type=magiclink"
	var tokens: Dictionary = Account._link_session(page)
	if str(tokens.get("access_token", "")) != "eyJ.a.b" or str(tokens.get("refresh_token", "")) != "r3fr35h" \
			or int(tokens.get("expires_at", 0)) != 1800000000:
		_fail("адрес после входа не разобран: %s" % str(tokens))
	if not Account._link_verify_body(page).is_empty():
		_fail("адрес после входа принят за ссылку из письма")
	if not Account._link_session("https://x.supabase.co/auth/v1/verify?token=abc&type=magiclink").is_empty():
		_fail("ссылка из письма принята за адрес после входа")


func _check_realtime_parsing() -> void:
	print("=== Разбор Realtime ===")
	var channel := RealtimeChannel.new()
	add_child(channel)
	channel._topic = "realtime:dz-room-ABCDE"
	channel._join_ref = "1"
	channel.phase = RealtimeChannel.Phase.JOINING
	var got: Array = []
	channel.joined.connect(func() -> void: got.append("joined"))
	channel.message.connect(func(event: String, payload: Dictionary) -> void: got.append([event, payload]))
	channel._handle('{"topic":"realtime:dz-room-ABCDE","event":"phx_reply","ref":"1","payload":{"status":"ok","response":{}}}')
	channel._handle('{"topic":"realtime:dz-room-ABCDE","event":"broadcast","ref":null,"payload":{"type":"broadcast","event":"join","payload":{"id":42,"protocol":7}}}')
	channel._handle('{"topic":"realtime:other","event":"broadcast","payload":{"event":"x","payload":{}}}')
	if got.size() != 2 or got[0] != "joined" or str(got[1][0]) != "join" or int(got[1][1]["id"]) != 42:
		_fail("Realtime: %s" % str(got))
	channel.phase = RealtimeChannel.Phase.CLOSED
	channel.queue_free()


func _check_save_signature() -> void:
	print("=== Подпись сохранения ===")
	var body: String = JSON.stringify({"coins": 150, "version": 1}, "\t")
	var signed: String = GameState._sign_save_text(body)
	if GameState._check_save_signature(signed) != 1:
		_fail("подпись не проходит проверку")
	if GameState._check_save_signature(signed.replace("150", "999999")) != -1:
		_fail("правка монет не замечена")
	if GameState._check_save_signature(body) != 0:
		_fail("старое сохранение без подписи должно приниматься")
	var parsed: Variant = JSON.parse_string(signed)
	if not parsed is Dictionary or int((parsed as Dictionary).get("coins", 0)) != 150:
		_fail("подписанный текст не читается как JSON")


func _check_gun_geometry() -> void:
	print("=== Форма вью-моделей (обвесы) ===")
	for path: String in ["pistol", "smg", "rifle", "shotgun", "awm"]:
		var weapon := load("res://weapons/data/%s.tres" % path) as WeaponData
		if weapon == null or weapon.view_model == null:
			_fail("нет вью-модели у %s" % path)
			continue
		var manager := WeaponManager.new()
		var instance := weapon.view_model.instantiate() as Node3D
		manager.add_child(instance)
		instance.position = weapon.model_position * WeaponManager.VIEW_MODEL_SHRINK
		instance.rotation_degrees = weapon.model_rotation_degrees
		instance.scale = Vector3.ONE * weapon.model_scale * WeaponManager.VIEW_MODEL_SHRINK
		manager._view_instance = instance
		var gun: Dictionary = manager._get_gun_geometry(weapon)
		var muzzle: Vector3 = instance.transform * weapon.muzzle_position
		if gun.is_empty():
			_fail("%s: форма не посчитана" % path)
		else:
			var tip: Vector3 = gun["tip"]
			print("  %-8s кончик %s  длина %.3f  верх %.3f низ %.3f  muzzle_position → %s (%.0f%% длины)" % [path,
				tip, gun["length"], gun["top_y"], gun["under_y"], muzzle,
				muzzle.distance_to(tip) / float(gun["length"]) * 100.0])
			if tip.z > -0.05:
				_fail("%s: кончик ствола не впереди камеры" % path)
		manager.free()


func _check_webrtc() -> void:
	print("=== WebRTC ===")
	if not OnlineRoom.is_supported():
		_fail("плагин WebRTC не загрузился")
		return
	var a := WebRTCPeerConnection.new()
	var b := WebRTCPeerConnection.new()
	a.initialize({"iceServers": []})
	b.initialize({"iceServers": []})
	a.session_description_created.connect(func(type: String, sdp: String) -> void:
		a.set_local_description(type, sdp)
		b.set_remote_description(type, sdp))
	b.session_description_created.connect(func(type: String, sdp: String) -> void:
		b.set_local_description(type, sdp)
		a.set_remote_description(type, sdp))
	a.ice_candidate_created.connect(func(media: String, index: int, name: String) -> void:
		b.add_ice_candidate(media, index, name))
	b.ice_candidate_created.connect(func(media: String, index: int, name: String) -> void:
		a.add_ice_candidate(media, index, name))
	var channel_a: WebRTCDataChannel = a.create_data_channel("game", {"id": 1, "negotiated": true})
	var channel_b: WebRTCDataChannel = b.create_data_channel("game", {"id": 1, "negotiated": true})
	a.create_offer()
	var left: float = 8.0
	var received: String = ""
	var sent: bool = false
	while left > 0.0 and received.is_empty():
		await get_tree().process_frame
		left -= get_process_delta_time()
		a.poll()
		b.poll()
		if channel_a.get_ready_state() == WebRTCDataChannel.STATE_OPEN and not sent:
			channel_a.put_packet("привет".to_utf8_buffer())
			sent = true
		if channel_b.get_available_packet_count() > 0:
			received = channel_b.get_packet().get_string_from_utf8()
	print("  состояние: %d, получено: '%s'" % [a.get_connection_state(), received])
	if received != "привет":
		_fail("WebRTC: данные не дошли за 8 с")
	a.close()
	b.close()
