extends Node
## Снимок уровня для сравнения графики (нужен рендер: xvfb-run … --rendering-driver opengl3).
## godot --path . res://tools/validate/look_shot.tscn -- <сцена уровня> <реализм 0..2> <файл.png> [поворот°] [x z]
## Игрок стоит на месте (ввод выключен), миссия не мешает: зомби не появляются первые секунды.

const WAIT_FRAMES: int = 90


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() < 3:
		push_error("look_shot: <сцена> <реализм> <png> [поворот] [x z]")
		get_tree().quit(1)
		return
	Settings.graphics_quality = Settings.Quality.CUSTOM
	Settings.shadows = true
	Settings.render_scale = 1.0
	Settings.realism = int(args[1])
	Settings.apply()
	var scene: PackedScene = load(args[0]) as PackedScene
	if scene == null:
		push_error("look_shot: нет сцены %s" % args[0])
		get_tree().quit(1)
		return
	var level: Node = scene.instantiate()
	get_tree().root.add_child.call_deferred(level)
	(func() -> void: get_tree().current_scene = level).call_deferred()
	for i in WAIT_FRAMES:
		await get_tree().process_frame
	var player: Player = get_tree().get_first_node_in_group(&"player") as Player
	if player != null:
		player.input_enabled = false
		if args.size() > 3:
			player.rotation_degrees.y = float(args[3])
		if args.size() > 5:
			player.global_position = Vector3(float(args[4]), player.global_position.y, float(args[5]))
	for node: Node in get_tree().get_nodes_in_group(&"zombies"):
		node.queue_free()
	for i in 20:
		await get_tree().process_frame
	var image: Image = get_viewport().get_texture().get_image()
	image.save_png(args[2])
	print("look_shot: сохранено ", args[2])
	get_tree().quit()
