class_name LobbyPanel
extends HubWindow
## Окно «ИГРА ПО СЕТИ»: вкладки ПО WI-FI (имя, создать игру, найденные игры в сети, точка доступа, IP)
## и ОНЛАЙН (вход по почте: код из письма → ник → ID игрока; комната по коду через интернет).
## В лобби — игроки, режим, карта и СТАРТ (у хоста).

## Подсказка кусками — каждый кусок отдельный ключ перевода (в константе вызывать UIKit.t нельзя)
const HELP_PARTS: PackedStringArray = [
	"КАК ИГРАТЬ ВМЕСТЕ: ОДИН ТЕЛЕФОН ВКЛЮЧАЕТ ТОЧКУ ДОСТУПА (ИЛИ ВСЕ В ОДНОЙ WI-FI СЕТИ) ",
	"И НАЖИМАЕТ «СОЗДАТЬ ИГРУ». ДРУЗЬЯ ПОДКЛЮЧАЮТСЯ К ЕГО СЕТИ И ВЫБИРАЮТ ИГРУ ИЗ СПИСКА, ",
	"«К ТОЧКЕ ДОСТУПА» ИЛИ ВВОДЯТ IP ХОСТА. ДО 4 ИГРОКОВ.",
]

const ONLINE_HELP_PARTS: PackedStringArray = [
	"КАК ИГРАТЬ ПО ИНТЕРНЕТУ: ОДИН НАЖИМАЕТ «СОЗДАТЬ КОМНАТУ» И ГОВОРИТ ДРУЗЬЯМ КОД. ",
	"ДРУЗЬЯ ВВОДЯТ КОД И ЖМУТ «ВОЙТИ». ДО 4 ИГРОКОВ. ЛУЧШЕ ЧЕРЕЗ WI-FI: МОБИЛЬНЫЙ ИНТЕРНЕТ ИНОГДА НЕ ПУСКАЕТ ПРЯМОЕ СОЕДИНЕНИЕ.",
]
const TAB_NAMES: PackedStringArray = ["ПО WI-FI", "ОНЛАЙН"]
const TAB_LAN: int = 0
const TAB_ONLINE: int = 1

## Открытая вкладка — запоминается между открытиями окна
static var _tab: int = TAB_LAN


## Следующее открытие окна — сразу на вкладке «ОНЛАЙН» (из окна «ДРУЗЬЯ»)
static func show_online_tab() -> void:
	_tab = TAB_ONLINE

var _status: String = ""
var _ip_text: String = ""
var _email_text: String = ""
var _code_text: String = ""
var _nick_text: String = ""
var _room_text: String = ""
var _renaming: bool = false
var _link_email_text: String = ""
var _link_code_text: String = ""
## Выход из гостя — второе нажатие (гостевой аккаунт без почты потом не вернуть)
var _confirm_guest_exit: bool = false


const RUST: Color = Color(0.85, 0.42, 0.12)
const PANEL_BG: Color = Color(0.06, 0.055, 0.05, 0.88)
const PANEL_WIDTH: float = 560.0
const ROW_POP_DELAY: float = 0.035

var _stage: LobbyStage3D
var _panel: PanelContainer


func _ready() -> void:
	window_title = "ИГРА ПО СЕТИ"
	# Своя разметка: 3D-лагерь на весь экран, панель слева, полоса сверху (как карта миссий)
	mouse_filter = MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_theme_stylebox_override(&"panel", StyleBoxEmpty.new())
	_build_layout()
	Net.lobby_changed.connect(_refresh_soon)
	Net.hosts_changed.connect(_refresh_soon)
	Net.status_changed.connect(_on_status)
	Net.disconnected.connect(_on_status)
	Account.changed.connect(_refresh_soon)
	Account.message.connect(_on_status)
	_email_text = Account.email
	if _tab == TAB_ONLINE:
		Account.refresh_profile()
		Account.ensure_guest(true)
	if not Net.is_online() and _tab == TAB_LAN:
		Net.start_discovery()
	refresh()
	_play_intro()


func _build_layout() -> void:
	var root := Control.new()
	root.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(root)
	_stage = LobbyStage3D.new()
	root.add_child(_stage)
	_stage.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	var top := VBoxContainer.new()
	top.add_theme_constant_override(&"separation", 0)
	root.add_child(top)
	top.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	top.offset_bottom = 100.0
	var stripe := HazardStripe.new()
	stripe.custom_minimum_size = Vector2(0.0, 12.0)
	top.add_child(stripe)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override(&"panel", UIKit.panel_style(Color(0.04, 0.035, 0.03, 0.85), 0, 12.0))
	top.add_child(bar)
	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 20)
	bar.add_child(header)
	var title := UIKit.label("ИГРА ПО СЕТИ", 36, header)
	title.modulate = RUST
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	var close := UIKit.button("ЗАКРЫТЬ", 24, 200.0)
	close.pressed.connect(close_window)
	header.add_child(close)

	_panel = PanelContainer.new()
	var style := UIKit.panel_style(PANEL_BG, 6, 18.0)
	style.border_color = RUST.darkened(0.3)
	style.set_border_width_all(3)
	_panel.add_theme_stylebox_override(&"panel", style)
	root.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
	_panel.offset_left = 20.0
	_panel.offset_top = 112.0
	_panel.offset_right = 20.0 + PANEL_WIDTH
	_panel.offset_bottom = -20.0
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(_scroll)
	TouchScroll.attach(_scroll)
	content = VBoxContainer.new()
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	content.add_theme_constant_override(&"separation", 12)
	_scroll.add_child(content)


## Появление окна: панель выезжает слева, полоса сверху
func _play_intro() -> void:
	_panel.modulate.a = 0.0
	var target: float = _panel.offset_left
	_panel.offset_left = target - 120.0
	_panel.offset_right = _panel.offset_left + PANEL_WIDTH
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_panel, "modulate:a", 1.0, 0.3)
	tween.tween_property(_panel, "offset_left", target, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(_panel, "offset_right", target + PANEL_WIDTH, 0.4) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Персонажи в 3D: игроки лобби или только свой (пока не в игре)
func _update_stage() -> void:
	if _stage == null:
		return
	var entries: Array = []
	if Net.is_online() or Net.is_host():
		var ids: Array = Net.players.keys()
		ids.sort()
		for peer_id: int in ids:
			var info: Dictionary = Net.players[peer_id]
			entries.append({"id": peer_id, "name": str(info.get("name", "?")), "skin": str(info.get("skin", "")),
				"color": _player_color(peer_id)})
	else:
		var skin: PlayerSkin = GameState.get_selected_skin()
		var my_name: String = Settings.player_name if not Settings.player_name.is_empty() else "ВЫЖИВШИЙ"
		entries.append({"id": 0, "name": my_name, "skin": skin.id if skin != null else "", "color": UIKit.GOOD})
	_stage.set_players(entries)


func _player_color(peer_id: int) -> Color:
	if Net.mode == Net.Mode.TEAMS:
		return MatchManager.TEAM_COLORS[int(Net.players[peer_id].get("team", 0)) % 2]
	return UIKit.GOOD if peer_id == Net.my_id() else MatchManager.FFA_COLOR


## Строки панели появляются по очереди
func _pop_rows() -> void:
	var index: int = 0
	for child: Node in content.get_children():
		var row := child as CanvasItem
		if row == null or row.is_queued_for_deletion():
			continue
		row.modulate.a = 0.0
		var tween := create_tween()
		tween.tween_interval(index * ROW_POP_DELAY)
		tween.tween_property(row, "modulate:a", 1.0, 0.2)
		index += 1


func _exit_tree() -> void:
	Net.stop_discovery()
	if Account.changed.is_connected(_refresh_soon):
		Account.changed.disconnect(_refresh_soon)
	if Account.message.is_connected(_on_status):
		Account.message.disconnect(_on_status)


func _build_content() -> void:
	if not _status.is_empty():
		UIKit.label(_status, 24, content).modulate = UIKit.ACCENT
	if Net.is_online() or Net.is_host():
		_build_lobby()
	else:
		_build_menu()
	_update_stage()
	_pop_rows()


# ---------- Не подключены ----------

func _build_menu() -> void:
	content.add_child(UIKit.tab_bar(TAB_NAMES, _tab, func(index: int) -> void:
		_tab = index
		_status = ""
		if _tab == TAB_ONLINE:
			Net.stop_discovery()
			Account.refresh_profile()
			Account.ensure_guest(true)
		else:
			Net.start_discovery()
		refresh()))
	if _tab == TAB_ONLINE:
		_build_online()
		return
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override(&"separation", 12)
	content.add_child(name_row)
	UIKit.label("ИМЯ:", 26, name_row)
	var name_edit := _line_edit(Settings.player_name, "ВВЕДИ ИМЯ")
	name_edit.max_length = 16
	# Пока печатают — только значение (без записи на диск и пересчёта кнопок), сохранение по выходу из поля
	name_edit.text_changed.connect(func(text: String) -> void:
		Settings.player_name = text
		_update_stage())
	name_edit.text_submitted.connect(func(_text: String) -> void: Settings.save_settings())
	name_edit.focus_exited.connect(Settings.save_settings)
	name_row.add_child(name_edit)

	var host := UIKit.button("СОЗДАТЬ ИГРУ", 30)
	host.custom_minimum_size.y = 92.0
	host.pressed.connect(func() -> void:
		Net.stop_discovery()
		Net.host_game())
	content.add_child(host)

	UIKit.label("НАЙДЕННЫЕ ИГРЫ", 28, content).modulate = UIKit.ACCENT
	if Net.hosts.is_empty():
		UIKit.label("ИЩЕМ ИГРЫ В СЕТИ…", 22, content).modulate = UIKit.DIM
	for address: String in Net.hosts:
		var info: Dictionary = Net.hosts[address]
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 12)
		content.add_child(row)
		var mode_index: int = clampi(int(info["mode"]), 0, Net.MODE_NAMES.size() - 1)
		var label := UIKit.label("%s  •  %d/%d  •  %s" % [info["name"], int(info["players"]), Net.MAX_PLAYERS,
			Net.MODE_NAMES[mode_index]], 24, row)
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		var join := UIKit.button("ВОЙТИ", 24, 200.0)
		join.pressed.connect(func() -> void: Net.join_game(address))
		row.add_child(join)

	var hotspot := UIKit.button("К ТОЧКЕ ДОСТУПА ДРУГА", 24)
	hotspot.pressed.connect(Net.join_hotspot)
	content.add_child(hotspot)

	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override(&"separation", 12)
	content.add_child(ip_row)
	UIKit.label("IP:", 26, ip_row)
	var ip_edit := _line_edit(_ip_text, "192.168.43.1")
	ip_edit.text_changed.connect(func(text: String) -> void: _ip_text = text)
	ip_row.add_child(ip_edit)
	var join_ip := UIKit.button("ВОЙТИ", 24, 200.0)
	join_ip.pressed.connect(func() -> void: Net.join_game(_ip_text))
	ip_row.add_child(join_ip)

	var help: String = ""
	for part: String in HELP_PARTS:
		help += UIKit.t(part)
	UIKit.label(help, 20, content).modulate = UIKit.DIM


# ---------- Лобби ----------

func _build_lobby() -> void:
	var host: bool = Net.is_host()
	if Net.is_online_room():
		var code_row := HBoxContainer.new()
		code_row.add_theme_constant_override(&"separation", 12)
		content.add_child(code_row)
		var code_label := UIKit.label(UIKit.t("КОД КОМНАТЫ: %s") % Net.room_code, 34, code_row)
		code_label.modulate = UIKit.GOOD
		code_label.size_flags_horizontal = SIZE_EXPAND_FILL
		var copy := UIKit.button("КОПИРОВАТЬ", 22, 190.0)
		copy.pressed.connect(func() -> void:
			DisplayServer.clipboard_set(Net.room_code)
			_on_status(UIKit.t("КОД СКОПИРОВАН")))
		code_row.add_child(copy)
	elif host:
		var addresses: PackedStringArray = Net.get_local_addresses()
		var ip_line: String = ", ".join(addresses) if not addresses.is_empty() else "НЕТ СЕТИ"
		UIKit.label(UIKit.t("IP ХОСТА: %s") % ip_line, 26, content).modulate = UIKit.GOOD

	UIKit.label(UIKit.t("ИГРОКИ (%d/%d)") % [Net.players.size(), Net.MAX_PLAYERS], 28, content).modulate = UIKit.ACCENT
	var ids: Array = Net.players.keys()
	ids.sort()
	for peer_id: int in ids:
		var info: Dictionary = Net.players[peer_id]
		var text: String = str(info.get("name", "?"))
		if int(info.get("pid", 0)) > 0:
			text += "  #%d" % int(info.get("pid", 0))
		if peer_id == 1:
			text += "  (ХОСТ)"
		if peer_id == Net.my_id():
			text += "  — ТЫ"
		if Net.mode == Net.Mode.TEAMS:
			text += "  • %s" % ("СИНИЕ" if int(info.get("team", 0)) == 0 else "КРАСНЫЕ")
		UIKit.label(text, 24, content)

	if host:
		_choice_row("РЕЖИМ", Net.MODE_NAMES, Net.mode, func(index: int) -> void:
			Net.set_lobby_options(index, Net.map_index))
		UIKit.label(Net.MODE_HINTS[Net.mode], 20, content).modulate = UIKit.DIM
		_choice_row("КАРТА", Net.MAP_NAMES, Net.map_index, func(index: int) -> void:
			Net.set_lobby_options(Net.mode, index))
		var start := UIKit.button("СТАРТ", 34)
		start.custom_minimum_size.y = 92.0
		start.modulate = UIKit.GOOD
		start.pressed.connect(Net.start_match)
		content.add_child(start)
	else:
		UIKit.label(UIKit.t("РЕЖИМ: %s  •  КАРТА: %s") % [UIKit.t(Net.MODE_NAMES[Net.mode]), UIKit.t(Net.MAP_NAMES[Net.map_index])], 24, content)
		UIKit.label("ЖДЁМ, КОГДА ХОСТ НАЖМЁТ СТАРТ…", 24, content).modulate = UIKit.DIM

	var leave := UIKit.button("ВЫЙТИ ИЗ ЛОББИ", 24)
	leave.pressed.connect(func() -> void:
		Net.leave()
		if _tab == TAB_LAN:
			Net.start_discovery()
		refresh())
	content.add_child(leave)


# ---------- Онлайн: вход и комнаты ----------

func _build_online() -> void:
	var problem: String = ""
	if not Account.is_configured():
		problem = "ОНЛАЙН ЕЩЁ НЕ НАСТРОЕН: НУЖЕН СЕРВЕР (online/online_config.tres)"
	elif not OnlineRoom.is_supported():
		problem = "НЕТ ПЛАГИНА WEBRTC (addons/webrtc)"
	if not problem.is_empty():
		UIKit.label(problem, 24, content).modulate = Color(1.0, 0.5, 0.42)
		return
	if Account.busy:
		UIKit.label("ПОДОЖДИ…", 24, content).modulate = UIKit.DIM
	match Account.state:
		Account.State.SIGNED_OUT:
			_build_sign_in()
		Account.State.CODE_SENT:
			_build_code_entry()
		Account.State.NEED_NICKNAME:
			_build_nickname("ПРИДУМАЙ НИК", "ГОТОВО")
		Account.State.READY:
			if _renaming:
				_build_nickname("НОВЫЙ НИК", "СОХРАНИТЬ")
			else:
				_build_rooms()


func _build_sign_in() -> void:
	UIKit.label("ВХОД ПО ПОЧТЕ", 28, content).modulate = UIKit.ACCENT
	UIKit.label("ВВЕДИ ПОЧТУ — ПРИДЁТ ПИСЬМО С КОДОМ", 22, content).modulate = UIKit.DIM
	var mail_edit := _line_edit(_email_text, "mail@example.com")
	mail_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	mail_edit.max_length = 2000  # можно вставить и ссылку из письма (вход без нового письма)
	mail_edit.text_changed.connect(func(text: String) -> void: _email_text = text)
	mail_edit.text_submitted.connect(func(text: String) -> void: Account.request_code(text))
	content.add_child(mail_edit)
	var send := UIKit.button("ПОЛУЧИТЬ КОД", 30)
	send.custom_minimum_size.y = 92.0
	send.disabled = Account.busy
	send.pressed.connect(func() -> void: Account.request_code(_email_text))
	content.add_child(send)
	UIKit.label("ИЛИ БЕЗ ПОЧТЫ: НИК И ID СРАЗУ, ПОЧТУ МОЖНО ПРИВЯЗАТЬ ПОТОМ", 20, content).modulate = UIKit.DIM
	var guest := UIKit.button("ИГРАТЬ БЕЗ ПОЧТЫ", 26)
	guest.disabled = Account.busy
	guest.pressed.connect(func() -> void: Account.sign_in_guest())
	content.add_child(guest)


func _build_code_entry() -> void:
	UIKit.label("КОД ИЗ ПИСЬМА", 28, content).modulate = UIKit.ACCENT
	UIKit.label(UIKit.t("ПИСЬМО ОТПРАВЛЕНО НА %s (ПРОВЕРЬ И «СПАМ»)") % Account.email, 22, content).modulate = UIKit.DIM
	UIKit.label("ВВЕДИ КОД ИЗ ПИСЬМА", 20, content) \
		.modulate = UIKit.DIM
	var code_edit := _line_edit(_code_text, "123456")
	code_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	code_edit.max_length = 2000  # можно вставить и всю ссылку из письма
	code_edit.text_changed.connect(func(text: String) -> void: _code_text = text)
	code_edit.text_submitted.connect(func(text: String) -> void: Account.verify_code(text))
	content.add_child(code_edit)
	var enter := UIKit.button("ВОЙТИ", 30)
	enter.custom_minimum_size.y = 92.0
	enter.disabled = Account.busy
	enter.pressed.connect(func() -> void: Account.verify_code(_code_text))
	content.add_child(enter)
	var row := HFlowContainer.new()
	row.add_theme_constant_override(&"h_separation", 10)
	row.add_theme_constant_override(&"v_separation", 10)
	content.add_child(row)
	var wait: int = Account.seconds_until_resend()
	var resend := UIKit.button(UIKit.t("ОТПРАВИТЬ ЕЩЁ РАЗ") if wait <= 0
		else UIKit.t("ЕЩЁ РАЗ ЧЕРЕЗ %d С") % wait, 22, 230.0)
	resend.disabled = Account.busy or wait > 0
	resend.pressed.connect(func() -> void: Account.request_code(Account.email))
	row.add_child(resend)
	var other := UIKit.button("ДРУГАЯ ПОЧТА", 22, 230.0)
	other.pressed.connect(func() -> void:
		_code_text = ""
		Account.change_email())
	row.add_child(other)


func _build_nickname(title: String, action: String) -> void:
	UIKit.label(title, 28, content).modulate = UIKit.ACCENT
	UIKit.label(UIKit.t("%d–%d СИМВОЛОВ: ЛАТИНИЦА (A–Z), ЦИФРЫ, _") % [Account.NICK_MIN, Account.NICK_MAX], 22,
		content).modulate = UIKit.DIM
	if _nick_text.is_empty():
		_nick_text = Account.nickname if not Account.nickname.is_empty() else Settings.player_name
	_nick_text = Account.filter_nickname(_nick_text)
	var nick_edit := _line_edit(_nick_text, "NICKNAME")
	nick_edit.max_length = Account.NICK_MAX
	nick_edit.text_changed.connect(func(text: String) -> void:
		# Кириллица, пробелы и знаки не вводятся: оставляем только A–Z, 0–9 и _
		var clean: String = Account.filter_nickname(text)
		if clean != text:
			var caret: int = nick_edit.caret_column - (text.length() - clean.length())
			nick_edit.text = clean
			nick_edit.caret_column = clampi(caret, 0, clean.length())
		_nick_text = clean)
	nick_edit.text_submitted.connect(func(text: String) -> void: _submit_nickname(text))
	content.add_child(nick_edit)
	var done := UIKit.button(action, 30)
	done.custom_minimum_size.y = 92.0
	done.disabled = Account.busy
	done.pressed.connect(func() -> void: _submit_nickname(_nick_text))
	content.add_child(done)
	if _renaming:
		var cancel := UIKit.button("ОТМЕНА", 22)
		cancel.pressed.connect(func() -> void:
			_renaming = false
			refresh())
		content.add_child(cancel)


func _submit_nickname(text: String) -> void:
	await Account.set_nickname(text)
	if Account.is_signed_in() and Account.nickname == text.strip_edges():
		_renaming = false
		refresh()


func _build_rooms() -> void:
	var me := UIKit.label(UIKit.t("ТЫ: %s  •  ID %d  •  УР. %d") % [Account.nickname, Account.player_id,
		GameState.get_level()], 28, content)
	me.modulate = UIKit.GOOD
	var create := UIKit.button("СОЗДАТЬ КОМНАТУ", 30)
	create.custom_minimum_size.y = 92.0
	create.disabled = Account.busy
	create.pressed.connect(Net.host_online)
	content.add_child(create)

	UIKit.label("ВОЙТИ ПО КОДУ", 28, content).modulate = UIKit.ACCENT
	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override(&"separation", 12)
	content.add_child(code_row)
	var code_edit := _line_edit(_room_text, "ABCDE")
	code_edit.max_length = OnlineRoom.CODE_LENGTH + 2
	code_edit.text_changed.connect(func(text: String) -> void: _room_text = text)
	code_edit.text_submitted.connect(func(text: String) -> void: Net.join_online(text))
	code_row.add_child(code_edit)
	var join := UIKit.button("ВОЙТИ", 24, 200.0)
	join.disabled = Account.busy
	join.pressed.connect(func() -> void: Net.join_online(_room_text))
	code_row.add_child(join)

	var help: String = ""
	for part: String in ONLINE_HELP_PARTS:
		help += UIKit.t(part)
	UIKit.label(help, 20, content).modulate = UIKit.DIM
	if Account.is_guest:
		_build_link_email()

	var account_row := HFlowContainer.new()
	account_row.add_theme_constant_override(&"h_separation", 10)
	account_row.add_theme_constant_override(&"v_separation", 10)
	content.add_child(account_row)
	var friends := UIKit.button("ДРУЗЬЯ", 22, 230.0)
	friends.modulate = Color(0.7, 0.95, 1.0)
	friends.pressed.connect(func() -> void:
		var hud: Node = get_parent()
		close_window()
		if hud != null and hud.has_method(&"_choose"):
			hud.call_deferred(&"_choose", &"friends"))
	account_row.add_child(friends)
	var rename := UIKit.button("СМЕНИТЬ НИК", 22, 230.0)
	rename.pressed.connect(func() -> void:
		_renaming = true
		_nick_text = Account.nickname
		refresh())
	account_row.add_child(rename)
	var exit_text: String = "ВЫЙТИ ИЗ АККАУНТА"
	if Account.is_guest:
		exit_text = "ТОЧНО? ГОСТЬ ПРОПАДЁТ" if _confirm_guest_exit else "ВОЙТИ ПО ПОЧТЕ"
	var sign_out := UIKit.button(exit_text, 22, 230.0)
	if _confirm_guest_exit:
		sign_out.modulate = Color(1.0, 0.55, 0.45)
	sign_out.pressed.connect(func() -> void:
		if Account.is_guest and not _confirm_guest_exit:
			_confirm_guest_exit = true
			refresh()
			return
		_confirm_guest_exit = false
		_code_text = ""
		_nick_text = ""
		Account.sign_out())
	account_row.add_child(sign_out)


## Гостевой аккаунт: привязать почту (код из письма) — ник, ID, друзья и облако останутся
func _build_link_email() -> void:
	var card := UIKit.card()
	content.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 10)
	card.add_child(box)
	UIKit.label("ГОСТЕВОЙ АККАУНТ", 26, box).modulate = UIKit.ACCENT
	UIKit.label("ПРИВЯЖИ ПОЧТУ, ЧТОБЫ НЕ ПОТЕРЯТЬ ID, ДРУЗЕЙ И ОБЛАЧНОЕ СОХРАНЕНИЕ", 20, box).modulate = UIKit.DIM
	if not Account.link_email.is_empty():
		UIKit.label(UIKit.t("ПИСЬМО ОТПРАВЛЕНО НА %s (ПРОВЕРЬ И «СПАМ»)") % Account.link_email, 20, box) \
			.modulate = UIKit.DIM
		var code_edit := _line_edit(_link_code_text, "123456")
		code_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		code_edit.max_length = Account.CODE_MAX
		code_edit.text_changed.connect(func(text: String) -> void: _link_code_text = text)
		code_edit.text_submitted.connect(func(text: String) -> void: Account.verify_link_code(text))
		box.add_child(code_edit)
		var row := HFlowContainer.new()
		row.add_theme_constant_override(&"h_separation", 10)
		row.add_theme_constant_override(&"v_separation", 10)
		box.add_child(row)
		var confirm := UIKit.button("ПРИВЯЗАТЬ", 24, 230.0)
		confirm.disabled = Account.busy
		confirm.pressed.connect(func() -> void: Account.verify_link_code(_link_code_text))
		row.add_child(confirm)
		var wait: int = Account.seconds_until_resend()
		var resend := UIKit.button(UIKit.t("ОТПРАВИТЬ ЕЩЁ РАЗ") if wait <= 0
			else UIKit.t("ЕЩЁ РАЗ ЧЕРЕЗ %d С") % wait, 22, 230.0)
		resend.disabled = Account.busy or wait > 0
		resend.pressed.connect(func() -> void: Account.request_link_code(Account.link_email))
		row.add_child(resend)
		var other := UIKit.button("ДРУГАЯ ПОЧТА", 22, 230.0)
		other.pressed.connect(func() -> void:
			_link_code_text = ""
			Account.cancel_link())
		row.add_child(other)
		return
	var mail_edit := _line_edit(_link_email_text, "mail@example.com")
	mail_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	mail_edit.text_changed.connect(func(text: String) -> void: _link_email_text = text)
	mail_edit.text_submitted.connect(func(text: String) -> void: Account.request_link_code(text))
	box.add_child(mail_edit)
	var send := UIKit.button("ПРИВЯЗАТЬ ПОЧТУ", 24)
	send.disabled = Account.busy
	send.pressed.connect(func() -> void: Account.request_link_code(_link_email_text))
	box.add_child(send)
	if not Account.link_conflict_email.is_empty():
		var conflict: String = Account.link_conflict_email
		var switch := UIKit.button(UIKit.t("ВОЙТИ В АККАУНТ %s") % conflict, 22)
		switch.modulate = UIKit.ACCENT
		switch.disabled = Account.busy
		switch.pressed.connect(func() -> void: Account.switch_to_email(conflict))
		box.add_child(switch)


func _choice_row(title: String, names: PackedStringArray, current: int, on_pick: Callable) -> void:
	UIKit.label(title, 24, content)
	var row := HFlowContainer.new()
	row.add_theme_constant_override(&"h_separation", 10)
	row.add_theme_constant_override(&"v_separation", 10)
	content.add_child(row)
	for i in names.size():
		var button := UIKit.button(names[i], 22, 160.0)
		button.modulate = UIKit.ACCENT if i == current else Color(1.0, 1.0, 1.0, 0.75)
		button.pressed.connect(func() -> void: on_pick.call(i))
		row.add_child(button)


func _line_edit(text: String, placeholder: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.text = text
	edit.placeholder_text = placeholder
	edit.custom_minimum_size = Vector2(200.0, UIKit.BUTTON_HEIGHT)
	edit.size_flags_horizontal = SIZE_EXPAND_FILL
	edit.add_theme_font_size_override(&"font_size", 26)
	return edit


func _on_status(text: String) -> void:
	_status = text
	_refresh_soon()


## Перестроить окно один раз за кадр (сигналы сети приходят пачками)
func _refresh_soon() -> void:
	if not is_inside_tree() or has_meta(&"refresh_queued"):
		return
	set_meta(&"refresh_queued", true)
	await get_tree().process_frame
	if not is_inside_tree():
		return
	remove_meta(&"refresh_queued")
	refresh()
