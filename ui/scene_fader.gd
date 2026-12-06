class_name SceneFader
extends CanvasLayer
## Плавная смена сцены: экран темнеет, сцена меняется, затем светлеет.
## SceneFader.change_to_file(tree, path) / SceneFader.reload(tree). Слой живёт в корне дерева,
## поэтому переживает смену сцены и убирает себя сам. Повторный вызов во время перехода игнорируется.

const FADE_OUT_TIME: float = 0.22
const FADE_IN_TIME: float = 0.35
const LAYER: int = 120

static var _busy: bool = false

var _rect: ColorRect


static func change_to_file(tree: SceneTree, path: String) -> void:
	if tree == null:
		return
	if not ResourceLoader.exists(path):
		push_error("SceneFader: нет сцены %s" % path)
		return
	_start(tree, func() -> void: tree.change_scene_to_file(path))


static func reload(tree: SceneTree) -> void:
	if tree == null:
		return
	_start(tree, func() -> void: tree.reload_current_scene())


static func _start(tree: SceneTree, change: Callable) -> void:
	if _busy:
		return
	_busy = true
	var fader := SceneFader.new()
	fader.layer = LAYER
	fader.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child(fader)
	fader._run(change)


func _run(change: Callable) -> void:
	_rect = ColorRect.new()
	_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_rect.mouse_filter = Control.MOUSE_FILTER_STOP  # без касаний во время перехода
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)
	var tween: Tween = create_tween()
	tween.tween_property(_rect, "color:a", 1.0, FADE_OUT_TIME)
	await tween.finished
	change.call()
	# Новая сцена строится на следующем кадре — ждём два кадра, потом светлеем
	await get_tree().process_frame
	await get_tree().process_frame
	_busy = false
	var fade_in: Tween = create_tween()
	fade_in.tween_property(_rect, "color:a", 0.0, FADE_IN_TIME)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	await fade_in.finished
	queue_free()
