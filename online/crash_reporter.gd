class_name CrashReporter
extends Node
## Отчёты о сбоях: пока игра на экране, лежит флаг user://running.flag. Свернули или закрыли —
## флаг убирается (Android выгружает свёрнутые игры — это не сбой). Если при запуске флаг остался,
## прошлый запуск упал: хвост лога прошлого запуска (user://logs, project.godot
## debug/file_logging/enable_file_logging) уходит в таблицу Supabase crash_reports.
## Без настроенного сервера или с выключенной настройкой Settings.crash_reports — ничего не шлёт.
## В отчёте нет личных данных: версия игры, система, модель телефона, строки лога.

const FLAG_PATH: String = "user://running.flag"
const LOG_DIR: String = "user://logs"
## Сколько последних знаков лога отправлять
const LOG_TAIL: int = 6000
## Сколько строк с ошибками собрать из всего лога
const MAX_ERROR_LINES: int = 40


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var crashed: bool = FileAccess.file_exists(FLAG_PATH)
	_set_flag(true)
	if crashed:
		_send_report.call_deferred()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST:
			_set_flag(false)
		NOTIFICATION_APPLICATION_RESUMED:
			_set_flag(true)
		NOTIFICATION_PREDELETE:
			_set_flag(false)


func _set_flag(running: bool) -> void:
	if running:
		var file := FileAccess.open(FLAG_PATH, FileAccess.WRITE)
		if file != null:
			file.store_string(Time.get_datetime_string_from_system(true))
			file.close()
	elif FileAccess.file_exists(FLAG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(FLAG_PATH))


func _send_report() -> void:
	var account: Node = get_parent()
	if account == null or not account.has_method(&"call_api") or not bool(account.call(&"is_configured")):
		return
	if not Settings.crash_reports:
		return
	var log_text: String = _previous_log()
	if log_text.is_empty():
		return
	var report: Dictionary = {
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"platform": "%s %s" % [OS.get_name(), OS.get_version()],
		"device": OS.get_model_name(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"errors": _error_lines(log_text),
		"log_tail": log_text.right(LOG_TAIL),
	}
	var reply: Dictionary = await account.call(&"call_api", HTTPClient.METHOD_POST, "/rest/v1/crash_reports",
		report, false, PackedStringArray(["Prefer: return=minimal"]))
	if not int(reply.get("code", 0)) in [200, 201, 204]:
		push_warning("CrashReporter: отчёт не отправлен (%s)" % str(reply.get("error", "")))


## Лог прошлого запуска: при старте движок переименовывает godot.log в godot<время>.log
func _previous_log() -> String:
	var dir := DirAccess.open(LOG_DIR)
	if dir == null:
		return ""
	var newest: String = ""
	for file_name: String in dir.get_files():
		if file_name.begins_with("godot") and file_name.ends_with(".log") and file_name != "godot.log":
			if file_name > newest:
				newest = file_name
	if newest.is_empty():
		return ""
	return FileAccess.get_file_as_string(LOG_DIR.path_join(newest))


func _error_lines(text: String) -> String:
	var result := PackedStringArray()
	for line: String in text.split("\n", false):
		if line.contains("ERROR") or line.contains("Error") or line.contains("at: "):
			result.append(line.strip_edges().left(300))
			if result.size() >= MAX_ERROR_LINES:
				break
	return "\n".join(result)
