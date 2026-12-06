class_name ImpactPool
extends Node3D
## Автозагрузка "Impacts": переиспользуемые искры попаданий и пятна крови,
## трассеры пуль, гильзы и следы пуль на стенах (всё пулами, без аллокаций в бою).

const POOL_SIZE: int = 24
const WORLD_COLOR: Color = Color(1.0, 0.85, 0.5)
const FLESH_COLOR: Color = Color(0.65, 0.05, 0.05)
## Пятна крови (модели Quaternius), одновременно не больше BLOOD_POOL_SIZE
const BLOOD_PATHS: Array[String] = [
	"res://models/environment/Blood_1.gltf",
	"res://models/environment/Blood_2.gltf",
	"res://models/environment/Blood_3.gltf",
]
const BLOOD_POOL_SIZE: int = 10
const BLOOD_SCALE_MIN: float = 0.35
const BLOOD_SCALE_MAX: float = 0.6
## Над полом, чтобы не мерцало (и над дорогой: она на 0.01 выше пола)
const BLOOD_HEIGHT: float = 0.02

var _pool: Array[CPUParticles3D] = []
var _next: int = 0
var _blood_scenes: Array[PackedScene] = []
var _blood_pool: Array[Node3D] = []
var _blood_next: int = 0
## Контейнер пятен внутри текущей сцены: при смене сцены удаляется вместе с ней
var _blood_root: Node3D
var _rng := RandomNumberGenerator.new()

## Трассер: светящийся отрезок летит от ствола к точке попадания
const TRACER_POOL_SIZE: int = 12
const TRACER_SPEED: float = 260.0
const TRACER_LENGTH: float = 2.2
const TRACER_WIDTH: float = 0.012
const TRACER_COLOR: Color = Color(1.0, 0.82, 0.45, 0.85)
## Гильза: летит вправо-вверх от затвора, крутится и исчезает. Вью-модель уменьшена
## (WeaponManager.VIEW_MODEL_SHRINK) и стоит у самой камеры — гильза, скорость и тяжесть в том же масштабе
const SHELL_POOL_SIZE: int = 16
const SHELL_LIFETIME: float = 0.5
const SHELL_SIZE: Vector3 = Vector3(0.0032, 0.0032, 0.011)
const SHELL_GRAVITY: float = 3.4
## След пули на стене (в текущей сцене, самые старые переиспользуются)
const HOLE_POOL_SIZE: int = 40
const HOLE_SIZE: float = 0.09
const HOLE_OFFSET: float = 0.012

var _tracers: Array[MeshInstance3D] = []
var _tracer_from: Array[Vector3] = []
var _tracer_to: Array[Vector3] = []
var _tracer_time: PackedFloat32Array = PackedFloat32Array()
var _tracer_next: int = 0
var _shells: Array[MeshInstance3D] = []
var _shell_velocity: Array[Vector3] = []
var _shell_spin: Array[Vector3] = []
var _shell_life: PackedFloat32Array = PackedFloat32Array()
var _shell_next: int = 0
var _hole_mesh: QuadMesh
var _hole_pool: Array[MeshInstance3D] = []
var _hole_next: int = 0
## Сколько трассеров и гильз сейчас в полёте (0 — _process выключен)
var _active_count: int = 0


func _ready() -> void:
	_rng.randomize()
	for path: String in BLOOD_PATHS:
		var scene: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path) else null
		if scene != null:
			_blood_scenes.append(scene)
	if _blood_scenes.is_empty():
		push_warning("Impacts: модели крови не найдены, пятен не будет")

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true

	var mesh := SphereMesh.new()
	mesh.radius = 0.02
	mesh.height = 0.04
	mesh.radial_segments = 6
	mesh.rings = 3
	mesh.material = material

	for i in POOL_SIZE:
		var particles := CPUParticles3D.new()
		particles.emitting = false
		particles.one_shot = true
		particles.amount = 8
		particles.lifetime = 0.35
		particles.explosiveness = 1.0
		particles.local_coords = false
		particles.mesh = mesh
		particles.spread = 35.0
		particles.initial_velocity_min = 1.5
		particles.initial_velocity_max = 4.0
		particles.gravity = Vector3(0.0, -9.8, 0.0)
		particles.scale_amount_min = 0.6
		particles.scale_amount_max = 1.2
		add_child(particles)
		_pool.append(particles)
	_build_tracers()
	_build_shells()
	_build_hole_mesh()
	set_process(false)


func spawn(hit_position: Vector3, normal: Vector3, is_flesh: bool = false) -> void:
	if _pool.is_empty():
		return
	var particles: CPUParticles3D = _pool[_next]
	_next = (_next + 1) % _pool.size()

	var dir: Vector3 = normal if normal.length_squared() > 0.0001 else Vector3.UP
	particles.global_position = hit_position + dir * 0.02
	particles.direction = dir
	particles.color = FLESH_COLOR if is_flesh else WORLD_COLOR
	particles.restart()


## Пятно крови на полу (смерть зомби). Пул живёт в текущей сцене
func spawn_blood(at: Vector3) -> void:
	if _blood_scenes.is_empty():
		return
	if not _ensure_blood_root():
		return
	var blood: Node3D
	if _blood_pool.size() < BLOOD_POOL_SIZE:
		blood = _blood_scenes[_blood_pool.size() % _blood_scenes.size()].instantiate() as Node3D
		if blood == null:
			return
		_blood_root.add_child(blood)
		_disable_shadows(blood)
		_blood_pool.append(blood)
	else:
		blood = _blood_pool[_blood_next]
		_blood_next = (_blood_next + 1) % BLOOD_POOL_SIZE
	blood.global_position = Vector3(at.x, at.y + BLOOD_HEIGHT, at.z)
	blood.rotation = Vector3(0.0, _rng.randf() * TAU, 0.0)
	blood.scale = Vector3.ONE * _rng.randf_range(BLOOD_SCALE_MIN, BLOOD_SCALE_MAX)
	blood.visible = true


func _ensure_blood_root() -> bool:
	if is_instance_valid(_blood_root) and _blood_root.is_inside_tree():
		return true
	var scene: Node = get_tree().current_scene
	if scene == null:
		return false
	_blood_pool.clear()
	_blood_next = 0
	_hole_pool.clear()
	_hole_next = 0
	_blood_root = Node3D.new()
	_blood_root.name = "BloodDecals"
	scene.add_child(_blood_root)
	return true


func _disable_shadows(root: Node) -> void:
	for node: Node in root.find_children("*", "GeometryInstance3D", true, false):
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ---------- Трассеры, гильзы, следы пуль ----------

func _build_tracers() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.albedo_color = TRACER_COLOR
	var mesh := BoxMesh.new()
	mesh.size = Vector3(TRACER_WIDTH, TRACER_WIDTH, 1.0)
	mesh.material = material
	for i in TRACER_POOL_SIZE:
		var tracer := MeshInstance3D.new()
		tracer.mesh = mesh
		tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tracer.visible = false
		add_child(tracer)
		_tracers.append(tracer)
		_tracer_from.append(Vector3.ZERO)
		_tracer_to.append(Vector3.ZERO)
	_tracer_time.resize(TRACER_POOL_SIZE)
	_tracer_time.fill(-1.0)


func _build_shells() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.85, 0.62, 0.22)
	material.metallic = 0.85
	material.roughness = 0.35
	var mesh := BoxMesh.new()
	mesh.size = SHELL_SIZE
	mesh.material = material
	for i in SHELL_POOL_SIZE:
		var shell := MeshInstance3D.new()
		shell.mesh = mesh
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.visible = false
		add_child(shell)
		_shells.append(shell)
		_shell_velocity.append(Vector3.ZERO)
		_shell_spin.append(Vector3.ZERO)
	_shell_life.resize(SHELL_POOL_SIZE)
	_shell_life.fill(-1.0)


func _build_hole_mesh() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.02, 0.02, 0.02, 0.95))
	gradient.set_color(1, Color(0.05, 0.04, 0.03, 0.0))
	gradient.add_point(0.3, Color(0.04, 0.035, 0.03, 0.85))
	gradient.add_point(0.55, Color(0.1, 0.09, 0.08, 0.35))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 32
	texture.height = 32
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = texture
	material.roughness = 1.0
	_hole_mesh = QuadMesh.new()
	_hole_mesh.size = Vector2.ONE * HOLE_SIZE
	_hole_mesh.material = material


## Трассер от ствола (from) к точке попадания или концу дальности (to)
func spawn_tracer(from: Vector3, to: Vector3) -> void:
	if _tracers.is_empty() or from.distance_squared_to(to) < 4.0:
		return
	var i: int = _tracer_next
	_tracer_next = (_tracer_next + 1) % TRACER_POOL_SIZE
	if _tracer_time[i] < 0.0:
		_active_count += 1
	_tracer_from[i] = from
	_tracer_to[i] = to
	_tracer_time[i] = 0.0
	_tracers[i].visible = false  # покажется в первом кадре полёта, уже повёрнутым
	set_process(true)


## Гильза: from — у затвора, right/up — оси камеры (летит вправо-вверх и чуть назад)
func spawn_shell(from: Vector3, right: Vector3, up: Vector3, back: Vector3) -> void:
	if _shells.is_empty():
		return
	var i: int = _shell_next
	_shell_next = (_shell_next + 1) % SHELL_POOL_SIZE
	if _shell_life[i] < 0.0:
		_active_count += 1
	var shell: MeshInstance3D = _shells[i]
	shell.global_position = from
	shell.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, 0.0)
	shell.visible = true
	_shell_velocity[i] = right * _rng.randf_range(0.45, 0.65) + up * _rng.randf_range(0.3, 0.5) \
		+ back * _rng.randf_range(0.0, 0.15)
	_shell_spin[i] = Vector3(_rng.randf_range(-25.0, 25.0), _rng.randf_range(-25.0, 25.0), 0.0)
	_shell_life[i] = SHELL_LIFETIME
	set_process(true)


## След пули на неподвижной поверхности (точка и нормаль попадания)
func spawn_hole(at: Vector3, normal: Vector3) -> void:
	if _hole_mesh == null or normal.length_squared() < 0.0001 or not _ensure_blood_root():
		return
	var hole: MeshInstance3D
	if _hole_pool.size() < HOLE_POOL_SIZE:
		hole = MeshInstance3D.new()
		hole.mesh = _hole_mesh
		hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_blood_root.add_child(hole)
		_hole_pool.append(hole)
	else:
		hole = _hole_pool[_hole_next]
		_hole_next = (_hole_next + 1) % HOLE_POOL_SIZE
	var n: Vector3 = normal.normalized()
	var up: Vector3 = Vector3.FORWARD if absf(n.y) > 0.99 else Vector3.UP
	hole.global_position = at + n * HOLE_OFFSET
	# Лицевая сторона квадрата (+Z) смотрит по нормали
	hole.look_at(hole.global_position - n, up)
	hole.rotate_object_local(Vector3.BACK, _rng.randf() * TAU)
	hole.scale = Vector3.ONE * _rng.randf_range(0.7, 1.15)
	hole.visible = true


func _process(delta: float) -> void:
	for i in TRACER_POOL_SIZE:
		if _tracer_time[i] >= 0.0:
			_update_tracer(i, delta)
	for i in SHELL_POOL_SIZE:
		if _shell_life[i] >= 0.0:
			_update_shell(i, delta)
	if _active_count <= 0:
		_active_count = 0
		set_process(false)


func _update_tracer(i: int, delta: float) -> void:
	_tracer_time[i] += delta
	var from: Vector3 = _tracer_from[i]
	var to: Vector3 = _tracer_to[i]
	var distance: float = from.distance_to(to)
	var head: float = _tracer_time[i] * TRACER_SPEED
	var tracer: MeshInstance3D = _tracers[i]
	if head - TRACER_LENGTH >= distance:
		tracer.visible = false
		_tracer_time[i] = -1.0
		_active_count -= 1
		return
	var direction: Vector3 = (to - from) / distance
	var tail: float = maxf(head - TRACER_LENGTH, 0.0)
	head = minf(head, distance)
	var length: float = maxf(head - tail, 0.01)
	var center: Vector3 = from + direction * (tail + length * 0.5)
	var up: Vector3 = Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP
	var basis: Basis = Basis.looking_at(direction, up)
	basis.z *= length  # сетка — 1 м вдоль Z, растягиваем до длины отрезка
	tracer.global_transform = Transform3D(basis, center)
	tracer.visible = true


func _update_shell(i: int, delta: float) -> void:
	_shell_life[i] -= delta
	var shell: MeshInstance3D = _shells[i]
	if _shell_life[i] < 0.0:
		shell.visible = false
		_active_count -= 1
		return
	_shell_velocity[i] += Vector3.DOWN * SHELL_GRAVITY * delta
	shell.global_position += _shell_velocity[i] * delta
	shell.rotation += _shell_spin[i] * delta
