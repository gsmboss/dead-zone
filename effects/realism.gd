class_name Realism
extends Node
## Графика «реализм» (Settings.realism): пост-обработка кадра, поверхности уровней и свечение.
## Живёт внутри автозагрузки Settings, получает от неё каждую новую ноду (on_node_added).
##  - Пост-обработка: полноэкранный ColorRect с effects/shaders/post_process.gdshader на CanvasLayer
##    ниже интерфейса (цвет, контраст, виньетка; на максимуме — резкость, зерно, цветные края).
##  - Поверхности: простые материалы без текстур у CSG и примитивов (BoxMesh, PlaneMesh, CylinderMesh,
##    PrismMesh) заменяются на effects/shaders/surface_detail.gdshader — бетон, пятна, грязь у земли.
##    Меняется при появлении ноды: переключение настройки действует со следующей загрузки уровня.
##  - Свечение (glow) окружения — только на максимуме, исходные значения возвращаются при выключении.

enum Level { OFF, NORMAL, MAX }
const LEVEL_NAMES: PackedStringArray = ["ВЫКЛ", "ОБЫЧНАЯ", "МАКСИМУМ"]

const POST_SHADER_PATH: String = "res://effects/shaders/post_process.gdshader"
const SURFACE_SHADER_PATH: String = "res://effects/shaders/surface_detail.gdshader"
## Слой пост-обработки: после 3D, но до интерфейса (HUD и меню на слоях ≥ 0)
const POST_LAYER: int = -50
const NOISE_SIZE: int = 256
## Цвет CSG без материала (по умолчанию движок рисует их белыми — заменяем на бетон)
const DEFAULT_SURFACE_COLOR: Color = Color(0.6, 0.6, 0.58)
## Сколько нод переделывать за кадр (город добавляет тысячи нод при сборке)
const NODES_PER_FRAME: int = 400
const META_SHADER: StringName = &"realism_shader"
const META_GLOW: StringName = &"realism_glow"

## Параметры пост-обработки по уровню:
## [экспозиция, контраст, насыщенность, тонирование, виньетка, резкость, зерно, аберрация]
const POST_PARAMS: Dictionary = {
	Level.NORMAL: [0.95, 0.45, 0.95, 0.8, 0.3, 0.0, 0.0, 0.0],
	Level.MAX: [0.93, 0.55, 0.92, 1.0, 0.38, 0.2, 0.022, 0.0012],
}
## Резкость сверх параметров, когда разрешение 3D понижено (возвращает чёткость краёв)
const SHARPEN_LOW_RES: float = 0.35

var level: int = Level.OFF

var _layer: CanvasLayer
var _rect: ColorRect
var _post_material: ShaderMaterial
var _surface_shader: Shader
var _default_surface: ShaderMaterial
var _pending: Array[Node] = []
static var _noise: Texture2D


func _ready() -> void:
	set_process(false)
	var post_shader: Shader = load(POST_SHADER_PATH) as Shader if ResourceLoader.exists(POST_SHADER_PATH) else null
	if post_shader == null:
		push_warning("Realism: нет шейдера %s — пост-обработки не будет" % POST_SHADER_PATH)
	else:
		_post_material = ShaderMaterial.new()
		_post_material.shader = post_shader
		_layer = CanvasLayer.new()
		_layer.name = "RealismPost"
		_layer.layer = POST_LAYER
		_layer.visible = false
		add_child(_layer)
		_rect = ColorRect.new()
		_rect.material = _post_material
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_layer.add_child(_rect)
	_surface_shader = load(SURFACE_SHADER_PATH) as Shader if ResourceLoader.exists(SURFACE_SHADER_PATH) else null
	if _surface_shader == null:
		push_warning("Realism: нет шейдера %s — поверхности останутся простыми" % SURFACE_SHADER_PATH)


## Уровень и разрешение 3D (резкость подстраивается под него). Вызывает Settings.apply
func configure(new_level: int, render_scale: float) -> void:
	level = clampi(new_level, Level.OFF, Level.MAX)
	_update_post(render_scale)
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node: Node in tree.root.find_children("*", "WorldEnvironment", true, false):
		_apply_environment(node as WorldEnvironment)


## Новая нода в дереве: поверхности — в очередь (свойства ещё могут выставляться), окружение — сразу
func on_node_added(node: Node) -> void:
	if node is WorldEnvironment:
		_apply_environment.call_deferred(node)
		return
	if level == Level.OFF or _surface_shader == null:
		return
	if node is CSGPrimitive3D or node is MeshInstance3D:
		_pending.append(node)
		set_process(true)


func _process(_delta: float) -> void:
	var count: int = mini(_pending.size(), NODES_PER_FRAME)
	for i in count:
		var node: Node = _pending[i]
		if is_instance_valid(node) and node.is_inside_tree():
			_convert_node(node)
	_pending = _pending.slice(count)
	if _pending.is_empty():
		set_process(false)


# ---------- Пост-обработка ----------

func _update_post(render_scale: float) -> void:
	if _layer == null:
		return
	_layer.visible = level != Level.OFF
	if level == Level.OFF:
		return
	var params: Array = POST_PARAMS[level]
	var sharpen: float = float(params[5])
	if render_scale < 0.95:
		sharpen += SHARPEN_LOW_RES * (1.0 - render_scale) / 0.5
	_post_material.set_shader_parameter(&"exposure", params[0])
	_post_material.set_shader_parameter(&"contrast", params[1])
	_post_material.set_shader_parameter(&"saturation", params[2])
	_post_material.set_shader_parameter(&"tint_strength", params[3])
	_post_material.set_shader_parameter(&"vignette", params[4])
	_post_material.set_shader_parameter(&"sharpen", clampf(sharpen, 0.0, 0.6))
	_post_material.set_shader_parameter(&"grain", params[6])
	_post_material.set_shader_parameter(&"aberration", params[7])


# ---------- Окружение ----------

## Свечение ярких мест (фары, огонь, вспышки) — только на максимуме; исходные значения в метаданных
func _apply_environment(world: WorldEnvironment) -> void:
	if not is_instance_valid(world) or world.environment == null:
		return
	var environment: Environment = world.environment
	if not environment.has_meta(META_GLOW):
		environment.set_meta(META_GLOW, [environment.glow_enabled, environment.glow_intensity,
			environment.glow_bloom, environment.glow_hdr_threshold, environment.glow_blend_mode])
	var original: Array = environment.get_meta(META_GLOW)
	if level == Level.MAX and not bool(original[0]):
		environment.glow_enabled = true
		environment.glow_intensity = 0.3
		environment.glow_bloom = 0.0
		environment.glow_hdr_threshold = 1.0
		environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	else:
		environment.glow_enabled = bool(original[0])
		environment.glow_intensity = float(original[1])
		environment.glow_bloom = float(original[2])
		environment.glow_hdr_threshold = float(original[3])
		environment.glow_blend_mode = int(original[4]) as Environment.GlowBlendMode


# ---------- Поверхности ----------

func _convert_node(node: Node) -> void:
	if level == Level.OFF or _is_excluded(node):
		return
	if node is CSGPrimitive3D:
		var csg := node as CSGPrimitive3D
		if not csg.is_root_shape():
			return  # материал берётся у корня CSG — дети внутри комбайнера не рисуются сами
		var converted: Material = _convert_material(csg.material, true)
		if converted != null:
			csg.material = converted
		return
	var instance := node as MeshInstance3D
	var mesh: Mesh = instance.mesh
	if mesh == null or mesh is QuadMesh or not (mesh is BoxMesh or mesh is PlaneMesh
			or mesh is CylinderMesh or mesh is PrismMesh):
		return
	var source: Material = instance.material_override
	if source == null:
		source = instance.get_surface_override_material(0)
	if source == null:
		source = (mesh as PrimitiveMesh).material
	var converted_mesh: Material = _convert_material(source, false)
	if converted_mesh != null:
		instance.material_override = converted_mesh


## Не трогаем: вью-модели и тело игрока, окна-превью и кино (свои SubViewport), невидимые слои камер
func _is_excluded(node: Node) -> bool:
	if node.get_viewport() != get_tree().root:
		return true
	var parent: Node = node
	while parent != null:
		if parent is Player:
			return true
		parent = parent.get_parent()
	return false


## Шейдерный материал для простого StandardMaterial3D (один на исходный — общий для всех его нод).
## null — материал не подходит (текстура, прозрачность, свечение, без света, цвета вершин…)
func _convert_material(source: Material, allow_empty: bool) -> Material:
	if source == null:
		return _get_default_surface() if allow_empty else null
	if source is ShaderMaterial:
		return null
	var standard := source as StandardMaterial3D
	if standard == null:
		return null
	if standard.has_meta(META_SHADER):
		return standard.get_meta(META_SHADER) as Material
	if standard.albedo_texture != null or standard.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
			or standard.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL or standard.emission_enabled \
			or standard.vertex_color_use_as_albedo or standard.albedo_color.a < 0.99 \
			or standard.next_pass != null or standard.normal_enabled \
			or standard.cull_mode != BaseMaterial3D.CULL_BACK \
			or standard.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
		return null
	var material: ShaderMaterial = _make_surface(standard.albedo_color, standard.roughness, standard.metallic)
	standard.set_meta(META_SHADER, material)
	return material


func _get_default_surface() -> ShaderMaterial:
	if _default_surface == null:
		_default_surface = _make_surface(DEFAULT_SURFACE_COLOR, 0.92, 0.0)
	return _default_surface


func _make_surface(color: Color, roughness: float, metallic: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = _surface_shader
	material.set_shader_parameter(&"albedo", color)
	material.set_shader_parameter(&"roughness", roughness)
	material.set_shader_parameter(&"metallic", metallic)
	material.set_shader_parameter(&"noise_tex", _get_noise())
	material.set_shader_parameter(&"fine_detail", level == Level.MAX)
	return material


## Бесшовный шум один раз на всю игру (синхронно, ~256×256 — несколько миллисекунд)
static func _get_noise() -> Texture2D:
	if _noise != null:
		return _noise
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.02
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	var image: Image = noise.get_seamless_image(NOISE_SIZE, NOISE_SIZE)
	if image == null:
		return null
	image.generate_mipmaps()
	_noise = ImageTexture.create_from_image(image)
	return _noise
