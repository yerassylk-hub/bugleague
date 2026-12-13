extends ArenaBase
## Арена «Листок над лужей»: лист с зубчатым краем на воде, капли росы — препятствия.
## Лист плавает: под весом жуков он кренится (тяжёлый носорог на краю топит его заметно
## сильнее муравья), и все начинают съезжать вниз по склону. Капли дождя и кроссовок качают лист.
## Раунды, режимы и камера — в ArenaBase (arenas/arena_base.gd).

const WATER_SHADER: Shader = preload("res://art/shaders/water.gdshader")
const LEAF_SHADER: Shader = preload("res://art/shaders/leaf.gdshader")

@export var leaf_radius: float = 8.0

@export_group("Плавучесть листа")
## Насколько сильно вес жука (масса × расстояние от центра) кренит лист.
@export var weight_tilt: float = 0.028
## Насколько вода выравнивает лист обратно (пружина).
@export var buoyancy: float = 9.0
## Гашение качки.
@export var water_damping: float = 2.6
## Максимальный наклон (тангенс угла; 0.04 ≈ 2,3°: край листа ещё не уходит под воду).
@export var max_slope: float = 0.04
## Ускорение, с которым жуки съезжают по наклонному листу.
@export var slide_accel: float = 95.0
## Жук на спине скользит на панцире лучше.
@export var flipped_slide_mult: float = 1.6
## Насколько удар угрозы раскачивает лист.
@export var impact_rock: float = 0.003

var _floaters: Array[Node3D] = []
var _reeds: Array[Node3D] = []
## Наклон листа: вектор «куда вниз» в плоскости XZ (x, z). Высота точки = −(tilt · p).
var _tilt: Vector2 = Vector2.ZERO
var _tilt_vel: Vector2 = Vector2.ZERO
var _tilt_net: Vector2 = Vector2.ZERO
var _sync_tick: int = 0
var _leaf: Node3D
var _drop_meshes: Array[Node3D] = []


func _init() -> void:
	map_title = "LEAF POND"
	floor_radius = 7.7


func scale_arena(s: float) -> void:
	leaf_radius *= s


## Пол — настоящая форма листа (с кончиком), а не круг: жук на кончике не должен «тонуть».
func is_on_floor(pos: Vector3) -> bool:
	var p := Vector2(pos.x, pos.z) / maxf(shrink, 0.01)
	return p.length() <= LeafMesh.radius_at(leaf_radius, atan2(p.x, -p.y)) - 0.3


func animate_world(delta: float) -> void:
	if not multiplayer.is_server():
		_tilt = _tilt.lerp(_tilt_net, 1.0 - exp(-12.0 * delta))
	# Лист кренится; жуки и капли росы поднимаются и опускаются вместе с ним.
	_leaf.rotation = Vector3(_tilt.y, 0.0, -_tilt.x)
	for b in visible_bugs():
		if b.model != null and not b.model.top_level:
			b.model.position.y = leaf_height(b.global_position)
	for m in _drop_meshes:
		m.position.y = float(m.get_meta("y0")) + leaf_height(m.get_parent().global_position)
	for f in _floaters:
		f.position.y = -0.3 + sin(_t * 1.2 + float(f.get_meta("phase"))) * 0.06
		f.rotation.y += delta * 0.05
	for r in _reeds:
		r.rotation.z = sin(_t * 0.9 + float(r.get_meta("phase"))) * 0.05


## Высота поверхности листа в точке (из-за крена).
func leaf_height(p: Vector3) -> float:
	return -(_tilt.x * p.x + _tilt.y * p.z)


# --- Плавучесть (считает сервер) ----------------------------------------------------

func _physics_process(delta: float) -> void:
	super(delta)
	if not multiplayer.is_server():
		return
	# Момент от веса: каждый жук тянет свой край листа вниз пропорционально массе и плечу.
	var torque := Vector2.ZERO
	for b in visible_bugs():
		torque += Vector2(b.global_position.x, b.global_position.z) * b.mass
	var acc := torque * weight_tilt - _tilt * buoyancy - _tilt_vel * water_damping
	_tilt_vel += acc * delta
	_tilt += _tilt_vel * delta
	if _tilt.length() > max_slope:
		_tilt = _tilt.normalized() * max_slope
		_tilt_vel *= 0.5
	_sync_tick += 1
	if _sync_tick % 3 == 0:
		_sync_tilt.rpc(_tilt)


## Жуки съезжают вниз по склону листа (сила ∝ массе — как настоящая гравитация).
func arena_physics(bug: BaseBug, _delta: float) -> void:
	if not _fighting:
		return
	var k := flipped_slide_mult if bug.is_flipped else 1.0
	bug.apply_central_force(Vector3(_tilt.x, 0.0, _tilt.y) * slide_accel * bug.mass * k)


## Капля или кроссовок ударили: край листа под ударом уходит вниз, лист качается.
func on_hazard_impact(pos: Vector3, strength: float) -> void:
	if multiplayer.is_server():
		_tilt_vel += Vector2(pos.x, pos.z) * strength * impact_rock


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_tilt(t: Vector2) -> void:
	_tilt_net = t


# --- Мир -------------------------------------------------------------------------

func build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.35, 0.62, 0.95)
	sm.sky_horizon_color = Color(0.78, 0.9, 0.98)
	sm.ground_horizon_color = Color(0.5, 0.75, 0.85)
	sm.ground_bottom_color = Color(0.2, 0.45, 0.6)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.68, 0.8)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.88
	env.tonemap_white = 1.2
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	# Лёгкая дымка вдали: камыши и кувшинки уходят в воздух, арена — в фокусе.
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.72, 0.84, 0.9)
	env.fog_depth_begin = 24.0
	env.fog_depth_end = 70.0
	env.fog_density = 0.5
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# Тёплое послеполуденное солнце сбоку: длинные мягкие тени подчёркивают объём жуков.
	sun.rotation_degrees = Vector3(-50, -40, 0)
	sun.light_color = Color(1.0, 0.93, 0.8)
	sun.light_energy = 1.15
	sun.shadow_blur = 1.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 40.0
	add_vignette()
	# Зона вылета шире листа вместе с кончиком: вылет решает is_on_floor().
	var bounds_shape := (bounds.get_node("CollisionShape3D") as CollisionShape3D).shape as CylinderShape3D
	bounds_shape.radius = leaf_radius + LeafMesh.TIP + 0.6

	# Вода.
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(160, 160)
	plane.subdivide_width = 80
	plane.subdivide_depth = 80
	water.mesh = plane
	var wm := ShaderMaterial.new()
	wm.shader = WATER_SHADER
	wm.set_shader_parameter("leaf_radius", leaf_radius)
	wm.set_shader_parameter("tip", LeafMesh.TIP)
	wm.set_shader_parameter("serration", LeafMesh.SERRATION)
	wm.set_shader_parameter("teeth", LeafMesh.TEETH)
	water.material_override = wm
	water.position.y = -0.35
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)

	# Лист: круглая площадка, кончик, черешок, прожилки.
	var leaf := Node3D.new()
	leaf.name = "Leaf"
	add_child(leaf)
	floor_node = leaf
	_leaf = leaf
	# Верх листа — свой меш с зубчатым краем и кончиком, раскраска и прожилки — в leaf.gdshader.
	var leaf_mi := MeshInstance3D.new()
	leaf_mi.mesh = LeafMesh.build(leaf_radius, 0.32)
	var lm := ShaderMaterial.new()
	lm.shader = LEAF_SHADER
	lm.set_shader_parameter("radius", leaf_radius)
	leaf_mi.material_override = lm
	leaf_mi.position.y = 0.0
	leaf.add_child(leaf_mi)
	# Черешок.
	Decor.mesh(leaf, BugModel.capsule(0.28, 5.0), Color(0.5, 0.68, 0.26), Vector3(0, -0.2, leaf_radius + 2.2), Vector3.ONE, Vector3(90, 0, 0))

	# Капли росы — препятствия.
	# Двигаем вверх-вниз с листом только картинку капли, коллизия остаётся на уровне жуков.
	for d in [Decor.dew_drop(self, Vector3(-4.6, 0, 1.2), 0.7), Decor.dew_drop(self, Vector3(4.4, 0, -1.0), 0.6),
			Decor.dew_drop(self, Vector3(0.6, 0, -5.4), 0.5)]:
		for c: Node in (d as Node3D).get_children():
			if c is MeshInstance3D:
				c.set_meta("y0", (c as Node3D).position.y)
				_drop_meshes.append(c)

	# Кувшинки, цветы и камыши вокруг (одинаковые на всех компьютерах).
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 10:
		var a := TAU * i / 10.0 + rng.randf_range(-0.2, 0.2)
		var dist := rng.randf_range(leaf_radius + 4.0, leaf_radius + 13.0)
		var pad := Decor.lily_pad(self, Vector3(cos(a) * dist, -0.3, sin(a) * dist), rng.randf_range(1.4, 2.8))
		pad.set_meta("phase", rng.randf() * TAU)
		if i % 3 == 0:
			Decor.flower(pad, Vector3(0.3, 0.1, 0.2), rng.randf_range(0.9, 1.3), Color.from_hsv(rng.randf_range(0.85, 1.0), 0.45, 1.0))
		_floaters.append(pad)
	for i in 26:
		var a := rng.randf_range(PI * 1.05, PI * 1.95)
		var dist := rng.randf_range(leaf_radius + 7.0, leaf_radius + 16.0)
		_reeds.append(Decor.reed(self, Vector3(cos(a) * dist * 1.5, -0.4, sin(a) * dist), rng.randf_range(4.0, 8.0), rng))
