class_name FriendsPanel
extends HubWindow
## Окно «ДРУЗЬЯ»: поиск игроков по ID или нику, заявки (принять / отклонить), список друзей —
## «В СЕТИ», уровень, «ИГРАЕТ — ВОЙТИ» (друг создал онлайн-комнату). Сервер — Account (Supabase,
## docs/supabase_friends.sql). Без аккаунта — кнопка входа (открывает «ПО СЕТИ» → «ОНЛАЙН»).

## Войти в комнату друга (HubHUD открывает лобби и подключается)
signal join_requested(code: String)
## Нужно войти в аккаунт
signal sign_in_requested

## Обновлять список друзей, пока окно открыто
const AUTO_REFRESH: float = 20.0
const ONLINE_COLOR: Color = Color(0.45, 1.0, 0.5)
const OFFLINE_COLOR: Color = Color(0.55, 0.55, 0.55)
const REQUEST_COLOR: Color = Color(1.0, 0.8, 0.35)

var _query: String = ""
var _status: String = ""
var _results: Array = []
var _friends: Array = []
var _loaded: bool = false
var _loading: bool = false
var _searching: bool = false
## ID игрока, которого спросили «точно удалить?» (второе нажатие удаляет)
var _confirm_remove: int = 0
var _refresh_left: float = AUTO_REFRESH


func _ready() -> void:
	window_title = "ДРУЗЬЯ"
	Account.changed.connect(refresh)
	super._ready()
	_load_friends()


func _process(delta: float) -> void:
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = AUTO_REFRESH
		_load_friends()


func _build_content() -> void:
	if not Account.is_configured():
		UIKit.label("ОНЛАЙН ЕЩЁ НЕ НАСТРОЕН", 26, content).modulate = Color(1.0, 0.5, 0.42)
		return
	if not Account.is_signed_in():
		UIKit.label("ВОЙДИ В АККАУНТ, ЧТОБЫ ДОБАВЛЯТЬ ДРУЗЕЙ И ИГРАТЬ ВМЕСТЕ", 28, content).modulate = UIKit.ACCENT
		UIKit.label("ПОЧТА → КОД ИЗ ПИСЬМА → НИК. ЗАЙМЁТ МИНУТУ", 22, content).modulate = UIKit.DIM
		var sign_in := UIKit.button("ВОЙТИ", 30)
		sign_in.custom_minimum_size.y = 92.0
		sign_in.pressed.connect(func() -> void: sign_in_requested.emit())
		content.add_child(sign_in)
		return
	_build_me()
	_build_search()
	if not _status.is_empty():
		UIKit.label(_status, 24, content).modulate = UIKit.ACCENT
	_build_results()
	_build_friends()


func _build_me() -> void:
	var card := UIKit.card()
	content.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	card.add_child(row)
	var badge := LevelBadge.new()
	badge.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(badge)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(texts)
	UIKit.label(Account.nickname, 30, texts).modulate = UIKit.GOOD
	UIKit.label(UIKit.t("ТВОЙ ID: %d — СКАЖИ ЕГО ДРУЗЬЯМ") % Account.player_id, 22, texts).modulate = UIKit.DIM
	var copy := UIKit.button("КОПИРОВАТЬ ID", 22, 230.0)
	copy.size_flags_vertical = SIZE_SHRINK_CENTER
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(str(Account.player_id))
		_set_status(UIKit.t("ID СКОПИРОВАН")))
	row.add_child(copy)


func _build_search() -> void:
	UIKit.label("НАЙТИ ИГРОКА", 28, content).modulate = UIKit.ACCENT
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	content.add_child(row)
	var edit := LineEdit.new()
	edit.text = _query
	edit.placeholder_text = UIKit.t("ID ИЛИ НИК")
	edit.custom_minimum_size = Vector2(200.0, UIKit.BUTTON_HEIGHT)
	edit.size_flags_horizontal = SIZE_EXPAND_FILL
	edit.add_theme_font_size_override(&"font_size", 26)
	edit.max_length = 20
	edit.text_changed.connect(func(text: String) -> void: _query = text)
	edit.text_submitted.connect(func(text: String) -> void:
		_query = text
		_search())
	row.add_child(edit)
	var find := UIKit.button("НАЙТИ", 24, 200.0)
	find.disabled = _searching
	find.pressed.connect(_search)
	row.add_child(find)


func _build_results() -> void:
	if _results.is_empty():
		return
	for entry: Variant in _results:
		if not entry is Dictionary:
			continue
		var player: Dictionary = entry
		var target: int = int(player.get("player_id", 0))
		var row := _player_row(player, UIKit.t("УР. %d") % int(player.get("level", 1)), UIKit.DIM)
		var relation: Dictionary = _find_friend(target)
		if relation.is_empty():
			var add := UIKit.button("ДОБАВИТЬ", 22, 200.0)
			add.pressed.connect(_add.bind(target))
			row.add_child(add)
		else:
			var note := UIKit.label("В ДРУЗЬЯХ" if bool(relation.get("accepted", false)) else "ЗАЯВКА", 22, row)
			note.modulate = UIKit.GOOD
			note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


func _build_friends() -> void:
	var incoming: Array = []
	var friends: Array = []
	var outgoing: Array = []
	for entry: Variant in _friends:
		if not entry is Dictionary:
			continue
		var friend: Dictionary = entry
		if bool(friend.get("accepted", false)):
			friends.append(friend)
		elif bool(friend.get("incoming", false)):
			incoming.append(friend)
		else:
			outgoing.append(friend)

	if not incoming.is_empty():
		UIKit.label(UIKit.t("ЗАЯВКИ В ДРУЗЬЯ (%d)") % incoming.size(), 28, content).modulate = REQUEST_COLOR
		for friend: Dictionary in incoming:
			var target: int = int(friend.get("player_id", 0))
			var row := _player_row(friend, UIKit.t("УР. %d • ХОЧЕТ ДРУЖИТЬ") % int(friend.get("level", 1)),
				REQUEST_COLOR)
			var accept := UIKit.button("ПРИНЯТЬ", 22, 180.0)
			accept.modulate = UIKit.GOOD
			accept.pressed.connect(_accept.bind(target))
			row.add_child(accept)
			var decline := UIKit.button("НЕТ", 22, 120.0)
			decline.pressed.connect(_remove.bind(target, true))
			row.add_child(decline)

	var online: int = 0
	for friend: Dictionary in friends:
		if bool(friend.get("online", false)):
			online += 1
	UIKit.label(UIKit.t("ДРУЗЬЯ (%d) • В СЕТИ: %d") % [friends.size(), online], 28, content).modulate = UIKit.ACCENT
	if not _loaded:
		UIKit.label("ЗАГРУЗКА…", 22, content).modulate = UIKit.DIM
	elif friends.is_empty():
		UIKit.label("ПОКА НИКОГО. НАЙДИ ДРУГА ПО ID ИЛИ НИКУ ВЫШЕ", 22, content).modulate = UIKit.DIM
	for friend: Dictionary in friends:
		var target: int = int(friend.get("player_id", 0))
		var is_online: bool = bool(friend.get("online", false))
		var room: String = str(friend.get("room_code", "")) if friend.get("room_code") != null else ""
		var info: String = UIKit.t("УР. %d • ") % int(friend.get("level", 1))
		if not room.is_empty():
			info += UIKit.t("ЖДЁТ В КОМНАТЕ %s") % room
		else:
			info += UIKit.t("В СЕТИ") if is_online else UIKit.t("НЕ В СЕТИ")
		var row := _player_row(friend, info, ONLINE_COLOR if is_online else OFFLINE_COLOR, is_online)
		if not room.is_empty():
			var join := UIKit.button("ИГРАТЬ ВМЕСТЕ", 22, 230.0)
			join.modulate = UIKit.GOOD
			join.pressed.connect(func() -> void: join_requested.emit(room))
			row.add_child(join)
		var remove := UIKit.button("ТОЧНО?" if _confirm_remove == target else "УДАЛИТЬ", 22, 160.0)
		if _confirm_remove == target:
			remove.modulate = Color(1.0, 0.45, 0.4)
		remove.pressed.connect(_remove.bind(target, false))
		row.add_child(remove)

	if not outgoing.is_empty():
		UIKit.label("ЖДУТ ОТВЕТА", 24, content).modulate = UIKit.DIM
		for friend: Dictionary in outgoing:
			var target: int = int(friend.get("player_id", 0))
			var row := _player_row(friend, UIKit.t("УР. %d • ЗАЯВКА ОТПРАВЛЕНА") % int(friend.get("level", 1)),
				OFFLINE_COLOR)
			var cancel := UIKit.button("ОТМЕНИТЬ", 22, 180.0)
			cancel.pressed.connect(_remove.bind(target, true))
			row.add_child(cancel)

	var update := UIKit.button("ОБНОВИТЬ", 22, 200.0)
	update.disabled = _loading
	update.pressed.connect(_load_friends)
	content.add_child(update)


## Строка игрока: точка «в сети», ник #ID, подпись; кнопки добавляет вызывающий
func _player_row(player: Dictionary, info: String, info_color: Color, online: bool = false) -> HBoxContainer:
	var card := UIKit.card()
	content.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 14)
	card.add_child(row)
	var dot := UIKit.label("●", 26, row)
	dot.modulate = ONLINE_COLOR if online else OFFLINE_COLOR
	dot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(texts)
	var name_label := UIKit.label("%s  #%d" % [str(player.get("nickname", "?")), int(player.get("player_id", 0))], 26,
		texts)
	name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # ник не переводится
	UIKit.label(info, 20, texts).modulate = info_color
	return row


func _find_friend(target: int) -> Dictionary:
	for entry: Variant in _friends:
		if entry is Dictionary and int((entry as Dictionary).get("player_id", 0)) == target:
			return entry
	return {}


func _set_status(text: String) -> void:
	_status = text
	refresh()


# ---------- Запросы ----------

func _load_friends() -> void:
	if _loading or not Account.is_signed_in() or Account.friends_unavailable:
		if Account.friends_unavailable and not _loaded:
			_loaded = true
			_set_status(UIKit.t("НА СЕРВЕРЕ НЕТ ДРУЗЕЙ (ВЫПОЛНИ docs/supabase_friends.sql)"))
		return
	_loading = true
	var reply: Dictionary = await Account.get_friends()
	if not is_instance_valid(self):
		return
	_loading = false
	_loaded = true
	if reply.has("error"):
		_status = str(reply["error"])
	else:
		_friends = reply["rows"]
	refresh()


func _search() -> void:
	if _searching:
		return
	_searching = true
	_status = UIKit.t("ИЩЕМ…")
	refresh()
	var reply: Dictionary = await Account.search_players(_query)
	if not is_instance_valid(self):
		return
	_searching = false
	if reply.has("error"):
		_results = []
		_status = str(reply["error"])
	else:
		_results = reply["rows"]
		_status = UIKit.t("НИКОГО НЕ НАШЛИ") if _results.is_empty() else ""
	refresh()


func _add(target: int) -> void:
	_set_status(UIKit.t("ОТПРАВЛЯЕМ…"))
	var text: String = await Account.add_friend(target)
	if not is_instance_valid(self):
		return
	_status = text
	_load_friends()


func _accept(target: int) -> void:
	var error: String = await Account.accept_friend(target)
	if not is_instance_valid(self):
		return
	_status = error if not error.is_empty() else UIKit.t("ВЫ ТЕПЕРЬ ДРУЗЬЯ!")
	_load_friends()


## Удалить друга (с подтверждением вторым нажатием) или отклонить / отменить заявку (сразу)
func _remove(target: int, no_confirm: bool) -> void:
	if not no_confirm and _confirm_remove != target:
		_confirm_remove = target
		refresh()
		return
	_confirm_remove = 0
	var error: String = await Account.remove_friend(target)
	if not is_instance_valid(self):
		return
	_status = error
	_load_friends()
