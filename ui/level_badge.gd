class_name LevelBadge
extends Control
## Значок уровня игрока: круг с номером уровня и кольцом опыта до следующего уровня.
## Сам следит за GameState (xp_changed); на новом уровне «подпрыгивает».

const RING_WIDTH: float = 6.0
const FONT_SIZE: int = 28
const RING_COLOR: Color = Color(0.45, 0.8, 1.0)
const BACK_COLOR: Color = Color(0.06, 0.09, 0.13, 0.92)
const TRACK_COLOR: Color = Color(1.0, 1.0, 1.0, 0.15)
const POINTS: int = 48

var _level: int = 1
var _progress: float = 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(68.0, 68.0)
	mouse_filter = MOUSE_FILTER_IGNORE
	GameState.xp_changed.connect(_on_xp_changed)
	GameState.level_changed.connect(_on_level_changed)
	_on_xp_changed(GameState.xp)


func _on_xp_changed(total_xp: int) -> void:
	_level = PlayerLevel.level_for_xp(total_xp)
	_progress = PlayerLevel.progress(total_xp)
	queue_redraw()


func _on_level_changed(_new_level: int) -> void:
	pivot_offset = size * 0.5
	scale = Vector2.ONE * 1.35
	create_tween().tween_property(self, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK) \
		.set_ease(Tween.EASE_OUT)


func _draw() -> void:
	var center: Vector2 = size * 0.5
	var radius: float = minf(size.x, size.y) * 0.5 - RING_WIDTH * 0.5
	draw_circle(center, radius, BACK_COLOR)
	draw_arc(center, radius, 0.0, TAU, POINTS, TRACK_COLOR, RING_WIDTH, true)
	if _progress > 0.0:
		draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * _progress, POINTS, RING_COLOR, RING_WIDTH, true)
	var font: Font = ThemeDB.fallback_font
	var text: String = str(_level)
	var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
	var pos: Vector2 = center + Vector2(-text_size.x * 0.5, font.get_ascent(FONT_SIZE) * 0.5 - 2.0)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, Color(0.0, 0.0, 0.0, 0.8))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color.WHITE)
