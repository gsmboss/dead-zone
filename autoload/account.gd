extends Node
## Автозагрузка "Account": аккаунт для онлайна. Вход по почте: игрок вводит почту → приходит код →
## вводит код → придумывает ник → получает ID игрока (число от 100000, выдаёт сервер).
## Сервер — Supabase (бесплатный план): Auth (код из письма), таблица profiles (ник, player_id),
## настройки — online/online_config.tres, схема — online/supabase_schema.sql, инструкция — docs/ONLINE_SETUP.md.
## Сессия (refresh token) хранится в user://account.cfg — повторно входить не нужно.
## Облачное сохранение: таблица saves (код сохранения GameState.export_save_code), авто — при входе
## в убежище не чаще AUTO_BACKUP_INTERVAL. Отчёты о сбоях — CrashReporter (таблица crash_reports).

signal changed
## Ошибка или подсказка для окна (уже переведённый текст)
signal message(text: String)

enum State { SIGNED_OUT, CODE_SENT, NEED_NICKNAME, READY }

const CONFIG_PATH: String = "res://online/online_config.tres"
const SAVE_PATH: String = "user://account.cfg"
const REQUEST_TIMEOUT: float = 15.0
## Обновлять токен заранее, за столько секунд до конца
const REFRESH_MARGIN: int = 120
const NICK_MIN: int = 3
const NICK_MAX: int = 16
const CODE_MIN: int = 6
const CODE_MAX: int = 10
## Повторная отправка кода — не чаще (у Supabase лимит писем)
const RESEND_COOLDOWN: float = 60.0
## Автокопия прогресса в облако — не чаще, секунд
const AUTO_BACKUP_INTERVAL: int = 15 * 60
## «Я в сети» + уровень + комната на сервер — раз в столько секунд (друзья видят «В СЕТИ» 3 минуты)
const PRESENCE_INTERVAL: float = 60.0
## Сколько игроков показывать в поиске
const SEARCH_LIMIT: int = 20
const PROFILE_FIELDS: String = "select=nickname,player_id"

var config: OnlineConfig
var state: State = State.SIGNED_OUT
var email: String = ""
var user_id: String = ""
var nickname: String = ""
var player_id: int = 0
## Идёт запрос к серверу — кнопки окна неактивны
var busy: bool = false

var _access_token: String = ""
var _refresh_token: String = ""
var _expires_at: int = 0
var _code_sent_at: float = -1000.0
var _nick_regex: RegEx
var _email_regex: RegEx
var _last_backup: int = 0
var _presence_left: float = 5.0
var _presence_busy: bool = false
## На сервере нет друзей/уровня (не выполнен docs/supabase_friends.sql) — не спамим запросами
var friends_unavailable: bool = false
## Гостевой аккаунт (анонимный вход Supabase): ник и ID без почты. Почту можно привязать позже
var is_guest: bool = false
## Создавать гостя самому, пока игрок не вошёл (после ручного «ВЫЙТИ» — нет)
var auto_guest: bool = true
## Привязка почты к гостю: почта, на которую ушёл код (пусто — не ждём кода)
var link_email: String = ""
## Почта уже принадлежит другому аккаунту — можно войти в него
var link_conflict_email: String = ""
var _guest_attempted: bool = false
## Префикс ника гостя: Survivor12345 (игрок сменит его в любой момент)
const GUEST_NICK_PREFIX: String = "Survivor"
const GUEST_NICK_TRIES: int = 4


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if ResourceLoader.exists(CONFIG_PATH):
		config = load(CONFIG_PATH) as OnlineConfig
	if config == null:
		push_warning("Account: нет %s — онлайн выключен" % CONFIG_PATH)
	_nick_regex = RegEx.create_from_string("^[A-Za-z0-9_]+$")
	_email_regex = RegEx.create_from_string("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")
	_load()
	var reporter: Node = (load("res://online/crash_reporter.gd") as GDScript).new()
	reporter.name = "CrashReporter"
	add_child(reporter)
	GameState.level_changed.connect(func(_level: int) -> void: _presence_left = minf(_presence_left, 1.0))
	_connect_net.call_deferred()  # Net — следующая автозагрузка, к этому моменту её ещё нет
	ensure_guest.call_deferred()  # первый запуск — сразу свой аккаунт, без почты


func _connect_net() -> void:
	Net.lobby_changed.connect(func() -> void: _presence_left = minf(_presence_left, 0.5))


func _process(delta: float) -> void:
	if state != State.READY or friends_unavailable or not is_configured():
		return
	_presence_left -= delta
	if _presence_left <= 0.0 and not _presence_busy and not busy:
		_presence_left = PRESENCE_INTERVAL
		_send_presence()


func _notification(what: int) -> void:
	# Вернулись в игру — сразу «в сети»
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_presence_left = minf(_presence_left, 1.0)


# ---------- Состояние ----------

func is_configured() -> bool:
	return config != null and config.is_configured()


func is_signed_in() -> bool:
	return state == State.READY


## Ник с номером для списков: «Вася #100123»
func get_display_name() -> String:
	if not is_signed_in():
		return ""
	return "%s #%d" % [nickname, player_id]


func get_access_token() -> String:
	return _access_token


func seconds_until_resend() -> int:
	return maxi(0, ceili(RESEND_COOLDOWN - (Time.get_ticks_msec() / 1000.0 - _code_sent_at)))


# ---------- Вход ----------

## Шаг 1: отправить код на почту (пользователь создаётся сам, если его ещё нет)
func request_code(new_email: String) -> void:
	# В поле почты вставили ссылку из письма или адрес после «Sign in» — входим без нового письма
	if new_email.contains("token=") and new_email.contains("://"):
		await verify_code(new_email)
		return
	new_email = new_email.strip_edges().to_lower()
	if busy or not _check_configured():
		return
	if _email_regex.search(new_email) == null:
		message.emit(UIKit.t("НЕВЕРНАЯ ПОЧТА"))
		return
	if new_email == email and state == State.CODE_SENT and seconds_until_resend() > 0:
		message.emit(UIKit.t("ПОДОЖДИ %d С И ОТПРАВЬ ЕЩЁ РАЗ") % seconds_until_resend())
		return
	busy = true
	changed.emit()
	var reply: Dictionary = await _call(HTTPClient.METHOD_POST, "/auth/v1/otp",
		{"email": new_email, "create_user": true}, false)
	busy = false
	if int(reply["code"]) in [200, 201, 204]:
		email = new_email
		state = State.CODE_SENT
		_code_sent_at = Time.get_ticks_msec() / 1000.0
		_save()
		message.emit(UIKit.t("КОД ОТПРАВЛЕН НА %s") % email)
	else:
		message.emit(reply["error"])
	changed.emit()


## Шаг 2: код из письма — или вся ссылка «Sign in» из письма (стандартный шаблон Supabase без своей
## почты SMTP присылает ссылку вида …/auth/v1/verify?token=<хэш>&type=magiclink)
func verify_code(code: String) -> void:
	code = code.strip_edges()
	if busy or not _check_configured():
		return
	# Нажали «Sign in» — браузер открыл адрес сайта (localhost:3000) с токенами после # — вход уже готов
	var tokens: Dictionary = _link_session(code)
	if not tokens.is_empty():
		await _sign_in_with_tokens(tokens)
		return
	var body: Dictionary = _link_verify_body(code)
	if body.is_empty():
		code = code.replace(" ", "")
		if code.length() < CODE_MIN or code.length() > CODE_MAX or not code.is_valid_int():
			message.emit(UIKit.t("КОД — ЭТО %d ЦИФР ИЗ ПИСЬМА (ИЛИ ВСТАВЬ ССЫЛКУ ИЗ ПИСЬМА)") % CODE_MIN)
			return
		body = {"type": "email", "email": email, "token": code}
	busy = true
	changed.emit()
	var reply: Dictionary = await _call(HTTPClient.METHOD_POST, "/auth/v1/verify", body, false)
	if int(reply["code"]) != 200 or not reply["data"] is Dictionary:
		busy = false
		message.emit(reply["error"])
		changed.emit()
		return
	_apply_session(reply["data"])
	await _load_profile()
	busy = false
	changed.emit()


## Адрес после перехода по ссылке: …#access_token=…&refresh_token=…&expires_in=… → токены. Пусто — не он
func _link_session(text: String) -> Dictionary:
	if not text.contains("access_token=") or not text.contains("refresh_token="):
		return {}
	var start: int = text.find("#")
	if start < 0:
		start = text.find("?")
	var params: Dictionary = {}
	for pair: String in text.substr(start + 1).split("&", false):
		var parts: PackedStringArray = pair.split("=", true, 1)
		if parts.size() == 2:
			params[parts[0]] = parts[1].strip_edges().uri_decode()
	var access: String = str(params.get("access_token", ""))
	var refresh: String = str(params.get("refresh_token", ""))
	if access.is_empty() or refresh.is_empty():
		return {}
	var result: Dictionary = {"access_token": access, "refresh_token": refresh}
	if str(params.get("expires_in", "")).is_valid_int():
		result["expires_in"] = int(params["expires_in"])
	if str(params.get("expires_at", "")).is_valid_int():
		result["expires_at"] = int(params["expires_at"])
	return result


## Вход по готовым токенам: свежая сессия через refresh_token (заодно проверка), затем профиль
func _sign_in_with_tokens(tokens: Dictionary) -> void:
	busy = true
	changed.emit()
	var reply: Dictionary = await _call(HTTPClient.METHOD_POST, "/auth/v1/token?grant_type=refresh_token",
		{"refresh_token": str(tokens["refresh_token"])}, false)
	if int(reply["code"]) != 200 or not reply["data"] is Dictionary:
		busy = false
		message.emit(UIKit.t("ССЫЛКА УСТАРЕЛА — ЗАПРОСИ НОВЫЙ КОД"))
		changed.emit()
		return
	_apply_session(reply["data"])
	if user_id.is_empty():
		busy = false
		message.emit(UIKit.t("ССЫЛКА УСТАРЕЛА — ЗАПРОСИ НОВЫЙ КОД"))
		changed.emit()
		return
	await _load_profile()
	busy = false
	changed.emit()


## Ссылка из письма → тело запроса /auth/v1/verify с token_hash. Пусто — это не ссылка
func _link_verify_body(text: String) -> Dictionary:
	var query_start: int = text.find("?")
	if query_start < 0 or not text.contains("token=") or text.contains("access_token="):
		return {}
	var params: Dictionary = {}
	for pair: String in text.substr(query_start + 1).split("&", false):
		var parts: PackedStringArray = pair.split("=", true, 1)
		if parts.size() == 2:
			params[parts[0]] = parts[1].uri_decode()
	var token_hash: String = str(params.get("token", params.get("token_hash", "")))
	if token_hash.is_empty():
		return {}
	var link_type: String = str(params.get("type", "magiclink"))
	if not link_type in ["magiclink", "signup", "email", "invite", "recovery", "email_change"]:
		link_type = "magiclink"
	return {"type": link_type, "token_hash": token_hash}


## Шаг 3: ник (первый вход) или смена ника
func set_nickname(new_nickname: String) -> void:
	new_nickname = new_nickname.strip_edges()
	if busy or not _check_configured():
		return
	var problem: String = check_nickname(new_nickname)
	if not problem.is_empty():
		message.emit(problem)
		return
	busy = true
	changed.emit()
	if not await ensure_session():
		busy = false
		changed.emit()
		return
	var reply: Dictionary
	if not nickname.is_empty():  # профиль уже есть (смена ника или старый ник не латиницей)
		reply = await _call(HTTPClient.METHOD_PATCH,
			"/rest/v1/profiles?%s&id=eq.%s" % [PROFILE_FIELDS, user_id.uri_encode()],
			{"nickname": new_nickname}, true, ["Prefer: return=representation"])
	else:
		reply = await _call(HTTPClient.METHOD_POST, "/rest/v1/profiles?" + PROFILE_FIELDS,
			{"id": user_id, "nickname": new_nickname}, true, ["Prefer: return=representation"])
	busy = false
	if int(reply["code"]) in [200, 201] and reply["data"] is Array and not (reply["data"] as Array).is_empty():
		_apply_profile((reply["data"] as Array)[0])
		message.emit(UIKit.t("ГОТОВО! ТВОЙ ID: %d") % player_id)
	elif int(reply["code"]) == 409:
		message.emit(UIKit.t("НИК ЗАНЯТ — ПРИДУМАЙ ДРУГОЙ"))
	else:
		message.emit(reply["error"])
	changed.emit()


## Пустая строка — ник подходит, иначе — почему нет
func check_nickname(value: String) -> String:
	if value.length() < NICK_MIN or value.length() > NICK_MAX:
		return UIKit.t("НИК — ОТ %d ДО %d СИМВОЛОВ") % [NICK_MIN, NICK_MAX]
	if _nick_regex.search(value) == null:
		return UIKit.t("НИК — ТОЛЬКО ЛАТИНИЦА (A–Z), ЦИФРЫ И _")
	return ""


## Ник подходит по правилам (латиница, цифры, _, длина)
func is_valid_nickname(value: String) -> bool:
	return check_nickname(value).is_empty()


## Убрать из ника всё, кроме A–Z, a–z, 0–9 и _ (поле ввода ника)
static func filter_nickname(value: String) -> String:
	var result: String = ""
	for character: String in value:
		var code: int = character.unicode_at(0)
		if (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or (code >= 48 and code <= 57) or code == 95:
			result += character
	return result.left(NICK_MAX)


# ---------- Гостевой аккаунт ----------

## Создать гостя, если игрок ещё не вошёл (раз за запуск; молча — без сети просто позже).
## retry — попробовать снова (окно онлайна открыли после неудачи при запуске)
func ensure_guest(retry: bool = false) -> void:
	if (_guest_attempted and not retry) or not auto_guest or state != State.SIGNED_OUT or busy or not is_configured():
		return
	_guest_attempted = true
	await sign_in_guest(true)


## Гостевой вход: анонимный пользователь Supabase + профиль с ником Survivor<число>.
## silent — без сообщений игроку (автоматически при запуске)
func sign_in_guest(silent: bool = false) -> void:
	if busy or not is_configured():
		if not silent:
			_check_configured()
		return
	busy = true
	changed.emit()
	var reply: Dictionary = await _call(HTTPClient.METHOD_POST, "/auth/v1/signup", {"data": {}}, false)
	if int(reply["code"]) != 200 or not reply["data"] is Dictionary \
			or str((reply["data"] as Dictionary).get("access_token", "")).is_empty():
		busy = false
		if silent:
			push_warning("Account: гостевой вход не удался: %s" % reply["error"])
		else:
			message.emit(reply["error"])
		changed.emit()
		return
	auto_guest = true
	_apply_session(reply["data"])
	await _load_profile(silent)
	if state == State.NEED_NICKNAME and nickname.is_empty():
		await _create_guest_profile()
	busy = false
	if state == State.READY and not silent:
		message.emit(UIKit.t("ГОТОВО! ТВОЙ ID: %d") % player_id)
	changed.emit()


## Профиль гостя: ник со случайным числом, занят — другое число
func _create_guest_profile() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in GUEST_NICK_TRIES:
		var guest_nick: String = "%s%d" % [GUEST_NICK_PREFIX, rng.randi_range(1000, 99999)]
		var reply: Dictionary = await _call(HTTPClient.METHOD_POST, "/rest/v1/profiles?" + PROFILE_FIELDS,
			{"id": user_id, "nickname": guest_nick}, true, ["Prefer: return=representation"])
		if int(reply["code"]) in [200, 201] and reply["data"] is Array and not (reply["data"] as Array).is_empty():
			_apply_profile((reply["data"] as Array)[0])
			return
		if int(reply["code"]) != 409:
			push_warning("Account: профиль гостя не создан: %s" % reply["error"])
			return


## Привязать почту к гостю, шаг 1: код на почту (письмо «смена почты» Supabase)
func request_link_code(new_email: String) -> void:
	new_email = new_email.strip_edges().to_lower()
	if busy or not _check_configured() or not is_guest or state != State.READY:
		return
	if _email_regex.search(new_email) == null:
		message.emit(UIKit.t("НЕВЕРНАЯ ПОЧТА"))
		return
	if new_email == link_email and seconds_until_resend() > 0:
		message.emit(UIKit.t("ПОДОЖДИ %d С И ОТПРАВЬ ЕЩЁ РАЗ") % seconds_until_resend())
		return
	busy = true
	link_conflict_email = ""
	changed.emit()
	if not await ensure_session():
		busy = false
		changed.emit()
		return
	var reply: Dictionary = await _call(HTTPClient.METHOD_PUT, "/auth/v1/user", {"email": new_email}, true)
	busy = false
	if int(reply["code"]) == 200:
		link_email = new_email
		_code_sent_at = Time.get_ticks_msec() / 1000.0
		_save()
		message.emit(UIKit.t("КОД ОТПРАВЛЕН НА %s") % new_email)
	elif _auth_error_code(reply) in ["email_exists", "user_already_exists"] or int(reply["code"]) == 422 \
			and str(reply["data"]).to_lower().contains("already"):
		link_conflict_email = new_email
		message.emit(UIKit.t("ЭТА ПОЧТА УЖЕ ЕСТЬ В ДРУГОМ АККАУНТЕ"))
	else:
		message.emit(reply["error"])
	changed.emit()


## Привязать почту, шаг 2: код из письма. Гость становится обычным аккаунтом (ник и ID те же)
func verify_link_code(code: String) -> void:
	code = code.strip_edges().replace(" ", "")
	if busy or not _check_configured() or link_email.is_empty():
		return
	if code.length() < CODE_MIN or code.length() > CODE_MAX or not code.is_valid_int():
		message.emit(UIKit.t("КОД — ЭТО %d ЦИФР ИЗ ПИСЬМА (ИЛИ ВСТАВЬ ССЫЛКУ ИЗ ПИСЬМА)") % CODE_MIN)
		return
	busy = true
	changed.emit()
	var reply: Dictionary = await _call(HTTPClient.METHOD_POST, "/auth/v1/verify",
		{"type": "email_change", "email": link_email, "token": code}, false)
	busy = false
	if int(reply["code"]) == 200:
		if reply["data"] is Dictionary and not str((reply["data"] as Dictionary).get("access_token", "")).is_empty():
			_apply_session(reply["data"])
		email = link_email
		link_email = ""
		is_guest = false
		_save()
		message.emit(UIKit.t("ПОЧТА ПРИВЯЗАНА — ПРОГРЕСС И ДРУЗЬЯ НЕ ПОТЕРЯЮТСЯ"))
	else:
		message.emit(reply["error"])
	changed.emit()


func cancel_link() -> void:
	link_email = ""
	link_conflict_email = ""
	_save()
	changed.emit()


## Почта занята другим аккаунтом — выйти из гостя и войти в тот (код придёт на почту)
func switch_to_email(target_email: String) -> void:
	if busy:
		return
	sign_out()
	await request_code(target_email)


## Ввести другую почту (после отправки кода)
func change_email() -> void:
	if state == State.CODE_SENT:
		state = State.SIGNED_OUT
		_save()
		changed.emit()


func sign_out() -> void:
	if is_configured() and not _access_token.is_empty():
		_call(HTTPClient.METHOD_POST, "/auth/v1/logout", {}, true)  # без ожидания: выход и без сети
	_clear_session()
	state = State.SIGNED_OUT
	nickname = ""
	player_id = 0
	is_guest = false
	auto_guest = false  # вышел сам — гостя заново не создаём (есть кнопка «ИГРАТЬ БЕЗ ПОЧТЫ»)
	link_email = ""
	link_conflict_email = ""
	_save()
	changed.emit()


## Живой токен перед онлайн-действием (обновляет, если истекает). false — нужно войти заново
func ensure_session() -> bool:
	if _refresh_token.is_empty():
		return false
	if int(Time.get_unix_time_from_system()) < _expires_at - REFRESH_MARGIN:
		return true
	var reply: Dictionary = await _call(HTTPClient.METHOD_POST, "/auth/v1/token?grant_type=refresh_token",
		{"refresh_token": _refresh_token}, false)
	if int(reply["code"]) == 200 and reply["data"] is Dictionary:
		_apply_session(reply["data"])
		return true
	if int(reply["code"]) in [400, 401, 403]:
		_clear_session()
		state = State.SIGNED_OUT
		_save()
		message.emit(UIKit.t("ВХОД УСТАРЕЛ — ВОЙДИ СНОВА"))
		changed.emit()
	else:
		message.emit(reply["error"])
	return false


## Обновить ник и ID с сервера (после входа и при открытии онлайна)
func refresh_profile() -> void:
	if busy or _refresh_token.is_empty() or not is_configured():
		return
	busy = true
	changed.emit()
	if await ensure_session():
		await _load_profile()
	busy = false
	changed.emit()


# ---------- Друзья ----------

## Поиск игроков: число — по ID, иначе — ник начинается с текста. {rows: Array[Dictionary]} или {error}
func search_players(query: String) -> Dictionary:
	query = query.strip_edges().trim_prefix("#")
	if not is_signed_in():
		return {"error": UIKit.t("СНАЧАЛА ВОЙДИ ПО ПОЧТЕ")}
	var filter: String = ""
	if query.is_valid_int() and query.length() <= 12:
		filter = "player_id=eq.%d" % int(query)
	else:
		var clean: String = filter_nickname(query)
		if clean.length() < 2:
			return {"error": UIKit.t("ВВЕДИ ID ИЛИ НИК (ОТ 2 БУКВ)")}
		filter = "nickname=ilike.%s*" % clean
	if not await ensure_session():
		return {"error": UIKit.t("СНАЧАЛА ВОЙДИ ПО ПОЧТЕ")}
	var reply: Dictionary = await _call(HTTPClient.METHOD_GET,
		"/rest/v1/profiles?select=player_id,nickname,level&%s&player_id=neq.%d&order=nickname&limit=%d" \
			% [filter, player_id, SEARCH_LIMIT], null, true)
	if int(reply["code"]) == 400 and _is_missing_column(reply):
		friends_unavailable = true
		return {"error": UIKit.t("НА СЕРВЕРЕ НЕТ ДРУЗЕЙ (ВЫПОЛНИ docs/supabase_friends.sql)")}
	if int(reply["code"]) != 200 or not reply["data"] is Array:
		return {"error": reply["error"]}
	return {"rows": reply["data"]}


## Друзья и заявки: {rows: [{player_id, nickname, level, online, room_code, accepted, incoming}]} или {error}
func get_friends() -> Dictionary:
	var reply: Dictionary = await _rpc("get_friends", {})
	if reply.has("error"):
		return reply
	return {"rows": reply["data"] if reply["data"] is Array else []}


## Заявка в друзья по ID. Пустая строка — ошибка уже в message; иначе текст результата
func add_friend(target_id: int) -> String:
	var reply: Dictionary = await _rpc("add_friend", {"target": target_id})
	if reply.has("error"):
		return str(reply["error"])
	match str(reply["data"]):
		"sent":
			return UIKit.t("ЗАЯВКА ОТПРАВЛЕНА")
		"accepted":
			return UIKit.t("ВЫ ТЕПЕРЬ ДРУЗЬЯ!")
		"already":
			return UIKit.t("ЗАЯВКА УЖЕ ОТПРАВЛЕНА")
		"not_found":
			return UIKit.t("ИГРОК НЕ НАЙДЕН")
		"self":
			return UIKit.t("ЭТО ТЫ :)")
		"limit":
			return UIKit.t("СЛИШКОМ МНОГО ДРУЗЕЙ")
	return UIKit.t("СНАЧАЛА ВОЙДИ ПО ПОЧТЕ")


func accept_friend(target_id: int) -> String:
	var reply: Dictionary = await _rpc("accept_friend", {"target": target_id})
	return str(reply.get("error", ""))


## Удалить из друзей, отклонить или отменить заявку
func remove_friend(target_id: int) -> String:
	var reply: Dictionary = await _rpc("remove_friend", {"target": target_id})
	return str(reply.get("error", ""))


## Вызов функции сервера (docs/supabase_friends.sql): {data} или {error}
func _rpc(function_name: String, args: Dictionary) -> Dictionary:
	if not is_signed_in():
		return {"error": UIKit.t("СНАЧАЛА ВОЙДИ ПО ПОЧТЕ")}
	if not await ensure_session():
		return {"error": UIKit.t("СНАЧАЛА ВОЙДИ ПО ПОЧТЕ")}
	var reply: Dictionary = await _call(HTTPClient.METHOD_POST, "/rest/v1/rpc/" + function_name, args, true)
	if int(reply["code"]) == 404 or _is_missing_function(reply):
		friends_unavailable = true
		return {"error": UIKit.t("НА СЕРВЕРЕ НЕТ ДРУЗЕЙ (ВЫПОЛНИ docs/supabase_friends.sql)")}
	if int(reply["code"]) != 200:
		return {"error": reply["error"]}
	return {"data": reply["data"]}


## «Я в сети»: уровень и комната (код — только если я хост онлайн-комнаты; видят только друзья)
func _send_presence() -> void:
	_presence_busy = true
	var room: String = ""
	if Net.is_online_room() and Net.is_host() and not Net.in_match:
		room = Net.room_code
	var body: Dictionary = {"level": GameState.get_level(), "room_code": null if room.is_empty() else room}
	if await ensure_session():
		var reply: Dictionary = await _call(HTTPClient.METHOD_PATCH, "/rest/v1/profiles?id=eq." + user_id.uri_encode(),
			body, true, ["Prefer: return=minimal"])
		if int(reply["code"]) == 400 and _is_missing_column(reply):
			friends_unavailable = true
			push_warning("Account: на сервере нет столбцов level/room_code — выполни docs/supabase_friends.sql")
		elif int(reply["code"]) == 400 and _reply_code(reply) == "23514":
			# Старый ник не по правилам — сервер не даёт менять строку, пока ник не сменят
			state = State.NEED_NICKNAME
			changed.emit()
	_presence_busy = false


## Код ошибки PostgREST/Postgres из ответа ("" — нет)
## Код ошибки входа (GoTrue отвечает error_code, старые версии — code)
func _auth_error_code(reply: Dictionary) -> String:
	var data: Variant = reply.get("data")
	if not data is Dictionary:
		return ""
	return str((data as Dictionary).get("error_code", (data as Dictionary).get("code", "")))


func _reply_code(reply: Dictionary) -> String:
	var data: Variant = reply.get("data")
	return str((data as Dictionary).get("code", "")) if data is Dictionary else ""


func _is_missing_column(reply: Dictionary) -> bool:
	return _reply_code(reply) in ["PGRST204", "42703"]


func _is_missing_function(reply: Dictionary) -> bool:
	return _reply_code(reply) in ["PGRST202", "42883"]


# ---------- Облачное сохранение ----------

## Сохранить прогресс в облако. Пустая строка — успех, иначе текст ошибки
func upload_save() -> String:
	if not is_signed_in():
		return UIKit.t("СНАЧАЛА ВОЙДИ ПО ПОЧТЕ")
	var code: String = GameState.export_save_code()
	if code.is_empty():
		return UIKit.t("НЕ УДАЛОСЬ СОБРАТЬ КОД")
	if not await ensure_session():
		return UIKit.t("СНАЧАЛА ВОЙДИ ПО ПОЧТЕ")
	var reply: Dictionary = await _call(HTTPClient.METHOD_POST, "/rest/v1/saves?on_conflict=user_id",
		{"user_id": user_id, "code": code, "coins": GameState.coins,
			"updated_at": Time.get_datetime_string_from_system(true) + "Z"},
		true, ["Prefer: resolution=merge-duplicates,return=minimal"])
	if int(reply["code"]) in [200, 201, 204]:
		_last_backup = int(Time.get_unix_time_from_system())
		_save()
		return ""
	return reply["error"]


## Прочитать облачное сохранение: {code, coins, updated_at} или {error}
func fetch_save() -> Dictionary:
	if not is_signed_in():
		return {"error": UIKit.t("СНАЧАЛА ВОЙДИ ПО ПОЧТЕ")}
	if not await ensure_session():
		return {"error": UIKit.t("СНАЧАЛА ВОЙДИ ПО ПОЧТЕ")}
	var reply: Dictionary = await _call(HTTPClient.METHOD_GET,
		"/rest/v1/saves?select=code,coins,updated_at&user_id=eq." + user_id.uri_encode(), null, true)
	if int(reply["code"]) != 200 or not reply["data"] is Array:
		return {"error": reply["error"]}
	var rows: Array = reply["data"]
	if rows.is_empty() or not rows[0] is Dictionary:
		return {"error": UIKit.t("В ОБЛАКЕ ПОКА ПУСТО")}
	return rows[0]


## Тихая автокопия (убежище): только с аккаунтом, не чаще AUTO_BACKUP_INTERVAL
func auto_backup() -> void:
	if not is_signed_in() or busy or not is_configured() or not Settings.cloud_backup:
		return
	if int(Time.get_unix_time_from_system()) - _last_backup < AUTO_BACKUP_INTERVAL:
		return
	_last_backup = int(Time.get_unix_time_from_system())  # не повторять при ошибке сети сразу же
	var error: String = await upload_save()
	if not error.is_empty():
		push_warning("Account: автокопия в облако не удалась: %s" % error)


## Запрос к серверу для своих (CrashReporter): тот же ключ и токен
func call_api(method: HTTPClient.Method, path: String, body: Variant, auth: bool,
		extra_headers: PackedStringArray = PackedStringArray()) -> Dictionary:
	return await _call(method, path, body, auth, extra_headers)


# ---------- Внутреннее ----------

func _check_configured() -> bool:
	if is_configured():
		return true
	message.emit(UIKit.t("ОНЛАЙН НЕ НАСТРОЕН"))
	return false


func _load_profile(silent: bool = false) -> void:
	var reply: Dictionary = await _call(HTTPClient.METHOD_GET,
		"/rest/v1/profiles?select=nickname,player_id&id=eq." + user_id.uri_encode(), null, true)
	if int(reply["code"]) != 200 or not reply["data"] is Array:
		if not silent:
			message.emit(reply["error"])
		return
	var rows: Array = reply["data"]
	if rows.is_empty():
		state = State.NEED_NICKNAME
		if not is_guest and not silent:
			message.emit(UIKit.t("ПРИДУМАЙ НИК"))
	else:
		_apply_profile(rows[0])
	_save()


func _apply_profile(row: Variant) -> void:
	if not row is Dictionary:
		return
	nickname = str((row as Dictionary).get("nickname", ""))
	player_id = int((row as Dictionary).get("player_id", 0))
	if nickname.is_empty():
		state = State.NEED_NICKNAME
	elif not is_valid_nickname(nickname):
		state = State.NEED_NICKNAME  # старый ник с кириллицей: друзья ищут по латинице
		message.emit(UIKit.t("НИК ТЕПЕРЬ ТОЛЬКО ЛАТИНИЦЕЙ — ПРИДУМАЙ НОВЫЙ"))
	else:
		state = State.READY
		_presence_left = minf(_presence_left, 1.0)
	_save()


func _apply_session(data: Dictionary) -> void:
	_access_token = str(data.get("access_token", ""))
	_refresh_token = str(data.get("refresh_token", _refresh_token))
	var expires_in: int = int(data.get("expires_in", 3600))
	_expires_at = int(data.get("expires_at", int(Time.get_unix_time_from_system()) + expires_in))
	var user: Variant = data.get("user")
	if user is Dictionary:
		user_id = str((user as Dictionary).get("id", user_id))
		is_guest = bool((user as Dictionary).get("is_anonymous", false))
		var user_email: String = str((user as Dictionary).get("email", ""))
		if not user_email.is_empty():
			email = user_email
	if state == State.SIGNED_OUT or state == State.CODE_SENT:
		state = State.NEED_NICKNAME if nickname.is_empty() else State.READY
	_save()


func _clear_session() -> void:
	_access_token = ""
	_refresh_token = ""
	_expires_at = 0
	user_id = ""


## Запрос к Supabase: {code (0 — нет сети), data (JSON), error (текст для игрока)}
func _call(method: HTTPClient.Method, path: String, body: Variant, auth: bool,
		extra_headers: PackedStringArray = PackedStringArray()) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT
	add_child(http)
	# Ключ (publishable или legacy anon) — в apikey; Authorization — только токен вошедшего игрока
	# (новые ключи sb_publishable_ в Authorization сервер не принимает)
	var headers := PackedStringArray(["apikey: " + config.anon_key,
		"Content-Type: application/json", "Accept: application/json"])
	if auth and not _access_token.is_empty():
		headers.append("Authorization: Bearer " + _access_token)
	headers.append_array(extra_headers)
	var text: String = "" if body == null else JSON.stringify(body)
	var err: Error = http.request(config.get_base_url() + path, headers, method, text)
	if err != OK:
		http.queue_free()
		push_warning("Account: запрос %s не отправлен (%s)" % [path, error_string(err)])
		return {"code": 0, "data": null, "error": UIKit.t("НЕТ СЕТИ")}
	var result: Array = await http.request_completed
	http.queue_free()
	if int(result[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"code": 0, "data": null, "error": UIKit.t("НЕТ СЕТИ — ПРОВЕРЬ ИНТЕРНЕТ")}
	var code: int = int(result[1])
	var raw: PackedByteArray = result[3]
	var data: Variant = JSON.parse_string(raw.get_string_from_utf8()) if raw.size() > 0 else null
	return {"code": code, "data": data, "error": _error_text(code, data)}


func _error_text(code: int, data: Variant) -> String:
	if code >= 200 and code < 300:
		return ""
	var error_code: String = ""
	var details: String = ""
	if data is Dictionary:
		error_code = str((data as Dictionary).get("error_code", (data as Dictionary).get("code", "")))
		details = str((data as Dictionary).get("msg", (data as Dictionary).get("message", "")))
	if error_code == "anonymous_provider_disabled":
		return UIKit.t("ГОСТЕВОЙ ВХОД ВЫКЛЮЧЕН НА СЕРВЕРЕ (СМ. docs/ONLINE_SETUP.md)")
	if error_code == "email_exists" or error_code == "user_already_exists":
		return UIKit.t("ЭТА ПОЧТА УЖЕ ЕСТЬ В ДРУГОМ АККАУНТЕ")
	if error_code == "over_email_send_rate_limit":
		return UIKit.t("СЕРВЕР ИСЧЕРПАЛ ЛИМИТ ПИСЕМ — ПОПРОБУЙ ЧЕРЕЗ ЧАС")
	if code == 429 or error_code == "over_request_rate_limit":
		return UIKit.t("СЛИШКОМ ЧАСТО — ПОДОЖДИ МИНУТУ")
	if error_code == "otp_expired" or details.to_lower().contains("expired") or details.to_lower().contains("invalid"):
		return UIKit.t("КОД НЕВЕРНЫЙ ИЛИ УСТАРЕЛ")
	if code == 409 or error_code == "23505":
		return UIKit.t("НИК ЗАНЯТ — ПРИДУМАЙ ДРУГОЙ")
	if code == 404 or error_code == "42P01" or error_code == "PGRST205":
		return UIKit.t("НА СЕРВЕРЕ НЕТ ТАБЛИЦЫ PROFILES (СМ. docs/ONLINE_SETUP.md)")
	push_warning("Account: ошибка сервера %d %s %s" % [code, error_code, details])
	return UIKit.t("ОШИБКА СЕРВЕРА (%d)") % code


func _save() -> void:
	var file := ConfigFile.new()
	file.set_value("account", "state", state)
	file.set_value("account", "email", email)
	file.set_value("account", "user_id", user_id)
	file.set_value("account", "nickname", nickname)
	file.set_value("account", "player_id", player_id)
	file.set_value("session", "refresh_token", _refresh_token)
	file.set_value("session", "access_token", _access_token)
	file.set_value("session", "expires_at", _expires_at)
	file.set_value("cloud", "last_backup", _last_backup)
	file.set_value("account", "is_guest", is_guest)
	file.set_value("account", "auto_guest", auto_guest)
	file.set_value("account", "link_email", link_email)
	var err: Error = file.save(SAVE_PATH)
	if err != OK:
		push_warning("Account: не удалось сохранить %s (%s)" % [SAVE_PATH, error_string(err)])


func _load() -> void:
	var file := ConfigFile.new()
	if file.load(SAVE_PATH) != OK:
		return
	email = str(file.get_value("account", "email", ""))
	user_id = str(file.get_value("account", "user_id", ""))
	nickname = str(file.get_value("account", "nickname", ""))
	player_id = int(file.get_value("account", "player_id", 0))
	_refresh_token = str(file.get_value("session", "refresh_token", ""))
	_access_token = str(file.get_value("session", "access_token", ""))
	_expires_at = int(file.get_value("session", "expires_at", 0))
	_last_backup = int(file.get_value("cloud", "last_backup", 0))
	is_guest = bool(file.get_value("account", "is_guest", false))
	auto_guest = bool(file.get_value("account", "auto_guest", true))
	link_email = str(file.get_value("account", "link_email", ""))
	var saved: int = int(file.get_value("account", "state", State.SIGNED_OUT))
	if not _refresh_token.is_empty() and not user_id.is_empty():
		state = State.READY if is_valid_nickname(nickname) else State.NEED_NICKNAME
	elif saved == State.CODE_SENT and not email.is_empty():
		state = State.CODE_SENT
	else:
		state = State.SIGNED_OUT
