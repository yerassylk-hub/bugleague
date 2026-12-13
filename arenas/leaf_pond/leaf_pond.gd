extends ArenaBase
## Арена «Листок над лужей»: лист с зубчатым краем на воде, капли росы — препятствия.
## Раунды, режимы и камера — в ArenaBase (arenas/arena_base.gd).

const WATER_SHADER: Shader = preload("res://art/shaders/water.gdshader")
const LEAF_SHADER: Shader = preload("res://art/shaders/leaf.gdshader")

@export var leaf_radius: float = 8.0

var _floaters: Array[Node3D] = []
var _reeds: Array[Node3D] = []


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
	for f in _floaters:
		f.position.y = -0.3 + sin(_t * 1.2 + float(f.get_meta("phase"))) * 0.06
		f.rotation.y += delta * 0.05
	for r in _reeds:
		r.rotation.z = sin(_t * 0.9 + float(r.get_meta("phase"))) * 0.05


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
	Decor.dew_drop(self, Vector3(-4.6, 0, 1.2), 0.7)
	Decor.dew_drop(self, Vector3(4.4, 0, -1.0), 0.6)
	Decor.dew_drop(self, Vector3(0.6, 0, -5.4), 0.5)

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
