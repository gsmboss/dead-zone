class_name XpBar
extends Control
## Полоска опыта в окне итогов миссии: «УР. N», заполнение до следующего уровня и «+XP».
## play(from_xp, to_xp) — заполняется от старого опыта к новому, на новом уровне полоска
## начинается заново, значок уровня вспыхивает. Рисуется сама (без ProgressBar и тем).

const BAR_HEIGHT: float = 22.0
const BADGE_SIZE: float = 54.0
const FILL_TIME: float = 1.3
const BACK_COLOR: Color = Color(0.0, 0.0, 0.0, 0.55)
const FILL_COLOR: Color = Color(0.45, 0.8, 1.0)
const FILL_TOP: Color = Color(0.75, 0.93, 1.0)
const LEVEL_UP_COLOR: Color = Color(1.0, 0.85, 0.3)

var _from_xp: int = 0
var _to_xp: int = 0
var _shown_xp: float = 0.0
var _flash: float = 0.0
var _tween: Tween


func _ready() -> void:
	custom_minimum_size = Vector2(460.0, BADGE_SIZE + 8.0)
	mouse_filter = MOUSE_FILTER_IGNORE


func play(from_xp: int, to_xp: int) -> void:
	_from_xp = maxi(from_xp, 0)
	_to_xp = maxi(to_xp, _from_xp)
	_shown_xp = float(_from_xp)
	_flash = 0.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_shown, float(_from_xp), float(_to_xp), FILL_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	queue_redraw()


func _set_shown(value: float) -> void:
	var old_level: int = PlayerLevel.level_for_xp(int(_shown_xp))
	_shown_xp = value
	if PlayerLevel.level_for_xp(int(value)) > old_level:
		_flash = 1.0
		Sfx.click()
	queue_redraw()


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(_flash - delta * 1.5, 0.0)
		queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var xp: int = int(_shown_xp)
	var level: int = PlayerLevel.level_for_xp(xp)
	var progress: float = PlayerLevel.progress(xp)
	var center := Vector2(BADGE_SIZE * 0.5, size.y * 0.5)
	# Значок уровня
	var badge_color: Color = FILL_COLOR.lerp(LEVEL_UP_COLOR, _flash)
	draw_circle(center, BADGE_SIZE * 0.5 + _flash * 6.0, Color(badge_color, 0.35 * _flash))
	draw_circle(center, BADGE_SIZE * 0.5, Color(0.06, 0.09, 0.13, 0.95))
	draw_arc(center, BADGE_SIZE * 0.5 - 3.0, 0.0, TAU, 40, badge_color, 4.0, true)
	_draw_centered(font, str(level), center, 26, Color.WHITE)
	# Полоса
	var left: float = BADGE_SIZE + 14.0
	var bar := Rect2(left, center.y - BAR_HEIGHT * 0.5 + 8.0, size.x - left, BAR_HEIGHT)
	draw_rect(bar, BACK_COLOR)
	var filled := Rect2(bar.position, Vector2(bar.size.x * progress, bar.size.y))
	if filled.size.x > 0.5:
		draw_rect(filled, FILL_COLOR.lerp(LEVEL_UP_COLOR, _flash))
		draw_rect(Rect2(filled.position, Vector2(filled.size.x, bar.size.y * 0.35)), Color(FILL_TOP, 0.5))
	draw_rect(bar, Color(1.0, 1.0, 1.0, 0.25), false, 2.0)
	# Подписи над полосой
	var gained: int = int(_shown_xp) - _from_xp
	var title: String = UIKit.t("УРОВЕНЬ %d") % level
	if level >= PlayerLevel.MAX_LEVEL:
		title += "  •  MAX"
	draw_string(font, Vector2(left, bar.position.y - 8.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20,
		Color(1.0, 1.0, 1.0, 0.85))
	draw_string(font, Vector2(left, bar.position.y - 8.0), "+%d XP" % gained, HORIZONTAL_ALIGNMENT_RIGHT,
		bar.size.x, 22, LEVEL_UP_COLOR)


func _draw_centered(font: Font, text: String, at: Vector2, font_size: int, color: Color) -> void:
	var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var pos := Vector2(at.x - text_size.x * 0.5, at.y + font.get_ascent(font_size) * 0.5 - 2.0)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color(0.0, 0.0, 0.0, 0.8))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
