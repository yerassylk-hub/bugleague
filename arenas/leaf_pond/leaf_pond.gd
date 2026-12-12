extends ArenaBase
## Арена «Листок над лужей»: круглый лист на воде, капли росы — препятствия.
## Раунды, режимы и камера — в ArenaBase (arenas/arena_base.gd).

const WATER_SHADER: Shader = preload("res://art/shaders/water.gdshader")

@export var leaf_radius: float = 8.0

var _floaters: Array[Node3D] = []
var _reeds: Array[Node3D] = []


func _init() -> void:
	map_title = "LEAF POND"
	floor_radius = 7.7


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
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.62, 0.75)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.8
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.0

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
	water.material_override = wm
	water.position.y = -0.35
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)

	# Лист: круглая площадка, кончик, черешок, прожилки.
	var leaf := Node3D.new()
	leaf.name = "Leaf"
	add_child(leaf)
	floor_node = leaf
	var green := Color(0.4, 0.62, 0.3)
	var vein := Color(0.5, 0.72, 0.38)
	var top := CylinderMesh.new()
	top.top_radius = leaf_radius + 0.25
	top.bottom_radius = leaf_radius
	top.height = 0.3
	top.radial_segments = 64
	Decor.mesh(leaf, top, green, Vector3(0, -0.15, 0))
	var tip := CylinderMesh.new()
	tip.top_radius = 3.6
	tip.bottom_radius = 3.4
	tip.height = 0.28
	tip.radial_segments = 4
	Decor.mesh(leaf, tip, green, Vector3(0, -0.16, -leaf_radius + 0.2), Vector3(0.5, 1, 1))
	Decor.mesh(leaf, BugModel.capsule(0.28, 5.0), Color(0.5, 0.68, 0.26), Vector3(0, -0.2, leaf_radius + 1.8), Vector3.ONE, Vector3(90, 0, 0))
	var mid := BoxMesh.new()
	mid.size = Vector3(0.22, 0.05, leaf_radius * 2.0 + 1.5)
	Decor.mesh(leaf, mid, vein, Vector3(0, 0.01, -0.75), Vector3.ONE, Vector3.ZERO, 0.1, false)
	var r := leaf_radius - 0.6
	for i in 5:
		var s := Vector3(0, 0, lerpf(4.8, -5.2, i / 4.0))
		for side: float in [-1.0, 1.0]:
			var d := Vector3(side * 0.77, 0, -0.64).normalized()
			var sd := s.dot(d)
			var length := -sd + sqrt(sd * sd - s.length_squared() + r * r)
			var box := BoxMesh.new()
			box.size = Vector3(0.14, 0.04, length)
			Decor.mesh(leaf, box, vein, s + d * length * 0.5 + Vector3(0, 0.01, 0), Vector3.ONE,
				Vector3(0, rad_to_deg(atan2(d.x, d.z)), 0), 0.1, false)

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
