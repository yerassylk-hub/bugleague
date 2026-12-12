extends ArenaBase
## Арена «Замёрзшая лужа»: утренний лёд в саду. Трения почти нет — жуки скользят по инерции,
## разогнаться легко, а остановиться трудно. Тяжёлого жука на льду почти не остановить.

## Какую долю обычного торможения «съедает» лёд (0 — как обычный пол, 1 — совсем без трения).
@export var slipperiness: float = 0.78

var _flakes: Array[Node3D] = []


func _init() -> void:
	map_title = "FROZEN PUDDLE"
	floor_radius = 7.6


func arena_physics(bug: BaseBug, _delta: float) -> void:
	if bug.is_flipped:
		return
	bug.apply_central_force(bug.linear_velocity * bug.linear_damp * bug.mass * slipperiness)


func animate_world(delta: float) -> void:
	for f in _flakes:
		f.position.y -= delta * float(f.get_meta("speed"))
		f.position.x += sin(_t + float(f.get_meta("phase"))) * delta * 0.4
		if f.position.y < -1.0:
			f.position.y = 14.0


func build_world() -> void:
	make_environment(Color(0.55, 0.68, 0.86), Color(0.9, 0.93, 0.97), Color(0.75, 0.82, 0.88), Color(0.7, 0.76, 0.88), 0.8)
	sun.rotation_degrees = Vector3(-35, -45, 0)
	sun.light_color = Color(1.0, 0.92, 0.85)

	# Снег вокруг.
	var ground := PlaneMesh.new()
	ground.size = Vector2(200, 200)
	Decor.mesh(self, ground, Color(0.84, 0.88, 0.94), Vector3(0, -0.6, 0), Vector3.ONE, Vector3.ZERO, 0.1, false)

	# Лёд: голубой диск с бликами и трещинами, снежный бортик-сугроб снаружи (за ним — вылет).
	var ice := Node3D.new()
	ice.name = "Ice"
	add_child(ice)
	floor_node = ice
	var im := StandardMaterial3D.new()
	im.albedo_color = Color(0.36, 0.64, 0.86)
	im.roughness = 0.05
	im.metallic_specular = 1.0
	im.rim_enabled = true
	im.rim = 0.6
	var ice_mesh := MeshInstance3D.new()
	ice_mesh.mesh = disc(floor_radius, 0.3, 64)
	ice_mesh.material_override = im
	ice_mesh.position.y = -0.15
	ice.add_child(ice_mesh)
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	for i in 9:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.5, floor_radius - 2.0)
		var crack := BoxMesh.new()
		crack.size = Vector3(0.05, 0.02, rng.randf_range(1.2, 3.0))
		Decor.mesh(ice, crack, Color(0.92, 0.97, 1.0), Vector3(cos(a) * r, 0.01, sin(a) * r), Vector3.ONE,
			Vector3(0, rng.randf() * 180.0, 0), 0.0, false)
	for i in 5:
		var a := rng.randf() * TAU
		var r := rng.randf_range(1.0, floor_radius - 1.5)
		Decor.mesh(ice, disc(rng.randf_range(0.4, 0.9), 0.02, 24), Color(0.9, 0.97, 1.0), Vector3(cos(a) * r, 0.01, sin(a) * r),
			Vector3(1.6, 1, 0.5), Vector3(0, rng.randf() * 180.0, 0), 0.0, false)
	# Сугробы по краю (декор, ниже уровня пола — не мешают вылету).
	for i in 22:
		var a := TAU * i / 22.0 + rng.randf_range(-0.1, 0.1)
		var r := floor_radius + rng.randf_range(1.0, 2.2)
		Decor.mesh(self, BugModel.ball(rng.randf_range(1.0, 1.8)), Color(0.97, 0.98, 1.0), Vector3(cos(a) * r, -0.9, sin(a) * r),
			Vector3(1.4, 0.5, 1.2), Vector3.ZERO, 0.1)

	# Препятствия: вмёрзшие камешки.
	Decor.pebble(self, Vector3(-3.6, 0, 2.6), 0.65, Color(0.55, 0.57, 0.62))
	Decor.pebble(self, Vector3(3.9, 0, -2.0), 0.55, Color(0.62, 0.58, 0.55))

	# Вокруг: заснеженные кустики и падающий снег.
	for i in 9:
		var a := rng.randf_range(PI * 1.05, PI * 1.95)
		var d := rng.randf_range(floor_radius + 5.0, floor_radius + 14.0)
		var bush := Node3D.new()
		bush.position = Vector3(cos(a) * d * 1.4, -0.6, sin(a) * d)
		add_child(bush)
		var s := rng.randf_range(1.8, 3.2)
		Decor.mesh(bush, BugModel.ball(s), Color(0.3, 0.48, 0.38), Vector3(0, s * 0.8, 0), Vector3(1, 0.85, 1))
		Decor.mesh(bush, BugModel.ball(s * 0.9), Color(0.97, 0.98, 1.0), Vector3(0, s * 1.35, 0), Vector3(1, 0.45, 1), Vector3.ZERO, 0.1)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1, 1, 1, 0.9)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for i in 60:
		var f := MeshInstance3D.new()
		f.mesh = BugModel.ball(rng.randf_range(0.05, 0.11))
		f.material_override = fm
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		f.position = Vector3(rng.randf_range(-20, 20), rng.randf_range(0, 14), rng.randf_range(-18, 10))
		f.set_meta("speed", rng.randf_range(0.6, 1.4))
		f.set_meta("phase", rng.randf() * TAU)
		add_child(f)
		_flakes.append(f)
