class_name OnlineConfig
extends Resource
## Настройки онлайна: сервер Supabase (вход по почте, профили, сигналинг комнат через Realtime)
## и серверы STUN/TURN для прямого соединения WebRTC. Как заполнить — docs/ONLINE_SETUP.md.
## anon key — публичный ключ (его видно в любом клиенте), секретный service_role сюда НЕ класть.

## Адрес проекта Supabase, например https://abcdefgh.supabase.co
@export var supabase_url: String = ""
## Project Settings → API Keys → Publishable key (sb_publishable_…) или legacy anon public
@export var anon_key: String = ""
## Префикс каналов комнат в Realtime
@export var room_prefix: String = "dz-room-"

@export_group("ICE")
## STUN: узнать свой внешний адрес (бесплатные публичные)
@export var stun_urls: PackedStringArray = ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"]
## TURN: ретранслятор, если прямое соединение не прошло (мобильный интернет). Пусто — без него
@export var turn_urls: PackedStringArray = []
@export var turn_username: String = ""
@export var turn_credential: String = ""


func is_configured() -> bool:
	return supabase_url.begins_with("http") and not anon_key.strip_edges().is_empty()


func get_base_url() -> String:
	return supabase_url.strip_edges().trim_suffix("/")


## Список iceServers для WebRTCPeerConnection.initialize
func get_ice_servers() -> Array:
	var servers: Array = []
	if not stun_urls.is_empty():
		servers.append({"urls": stun_urls})
	if not turn_urls.is_empty():
		servers.append({"urls": turn_urls, "username": turn_username, "credential": turn_credential})
	return servers
