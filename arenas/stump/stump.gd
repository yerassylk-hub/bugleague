extends ArenaBase
## Арена «Пенёк»: спил старого пня высоко над мхом. На спиле — лужицы липкой смолы:
## в них жук вязнет и тормозит (реальное вязкое трение: сила против скорости).

## Насколько сильно смола тормозит (доля скорости в секунду).
@export var sap_drag: float = 7.0

const SAP: Array[Vector3] = [Vector3(-3.4, 0, -1.6), Vector3(3.0, 0, 2.2), Vector3(0.4, 0, -4.6)]
const SAP_R: Array[float] = [1.3, 1.1, 0.9]

var _grass: Array[Node3D] = []


func _init() -> void:
	map_title = "OLD STUMP"
	floor_radius = 7.4


func arena_physics(bug: BaseBug, _delta: float) -> void:
	for i in SAP.size():
		if bug.global_position.distance_to(SAP[i] * shrink) < SAP_R[i] * shrink:
			bug.apply_central_force(-bug.linear_velocity * bug.mass * sap_drag)
			return


func animate_world(_delta: float) -> void:
	for g in _grass:
		g.rotation.z = sin(_t * 0.8 + float(g.get_meta("phase"))) * 0.06


func build_world() -> void:
	make_environment(Color(0.36, 0.6, 0.92), Color(0.86, 0.9, 0.86), Color(0.25, 0.38, 0.22), Color(0.58, 0.62, 0.7))
	sun.rotation_degrees = Vector3(-52, -30, 0)

	# Мох далеко внизу.
	var ground := PlaneMesh.new()
	ground.size = Vector2(200, 200)
	Decor.mesh(self, ground, Color(0.33, 0.5, 0.26), Vector3(0, -5.0, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)

	# Пень: кора, спил с годовыми кольцами.
	var top := Node3D.new()
	top.name = "StumpTop"
	add_child(top)
	floor_node = top
	Decor.mesh(top, disc(floor_radius + 0.35, 5.0, 48, 1.12), Color(0.42, 0.29, 0.2), Vector3(0, -2.65, 0))
	Decor.mesh(top, disc(floor_radius, 0.12, 64), Color(0.86, 0.7, 0.48), Vector3(0, -0.08, 0), Vector3.ONE, Vector3.ZERO, 0.1, false)
	for i in 6:
		var r := floor_radius * (0.15 + i * 0.15)
		var ring := TorusMesh.new()
		ring.inner_radius = r - 0.05
		ring.outer_radius = r
		ring.rings = 64
		Decor.mesh(top, ring, Color(0.72, 0.55, 0.36), Vector3(0, -0.01, 0), Vector3(1, 0.15, 1), Vector3.ZERO, 0.0, false)
	# Трещина от центра к краю.
	var crack := BoxMesh.new()
	crack.size = Vector3(0.12, 0.03, floor_radius * 0.8)
	Decor.mesh(top, crack, Color(0.4, 0.27, 0.17), Vector3(1.6, 0.0, 1.8), Vector3.ONE, Vector3(0, 40, 0), 0.0, false)
	# Смола — блестящие янтарные лужицы.
	for i in SAP.size():
		var sap := Decor.mesh(top, disc(SAP_R[i], 0.05, 32), Color(0.78, 0.38, 0.06), SAP[i] + Vector3(0, 0.0, 0), Vector3(1, 1, 0.85), Vector3.ZERO, 0.9, false)
		sap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Decor.mesh(top, BugModel.ball(SAP_R[i] * 0.18), Color(1.0, 0.85, 0.5), SAP[i] + Vector3(-SAP_R[i] * 0.35, 0.03, -SAP_R[i] * 0.25), Vector3(1, 0.3, 1), Vector3.ZERO, 1.0, false)

	# Препятствие: жёлудь.
	var acorn := Decor.pebble(self, Vector3(-1.2, 0, 3.4), 0.6, Color(0.62, 0.4, 0.2), 0.9, 0.5)
	Decor.mesh(acorn, BugModel.ball(0.62), Color(0.45, 0.32, 0.2), Vector3(0, 0.75, 0), Vector3(1, 0.5, 1))

	# Вокруг: грибы, трава, цветы.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 7:
		var a := rng.randf_range(PI * 1.0, PI * 2.0)
		var d := rng.randf_range(floor_radius + 3.0, floor_radius + 9.0)
		Decor.mushroom(self, Vector3(cos(a) * d * 1.3, -5.0, sin(a) * d), rng.randf_range(1.6, 3.0),
			Color.from_hsv(rng.randf_range(0.0, 0.06), 0.65, 0.9))
	for i in 30:
		var a := rng.randf_range(PI * 1.02, PI * 1.98)
		var d := rng.randf_range(floor_radius + 4.0, floor_radius + 16.0)
		_grass.append(Decor.reed(self, Vector3(cos(a) * d * 1.5, -5.0, sin(a) * d), rng.randf_range(6.0, 11.0), rng))
	for i in 4:
		var a := rng.randf_range(PI * 1.1, PI * 1.9)
		var d := rng.randf_range(floor_radius + 5.0, floor_radius + 10.0)
		Decor.flower(self, Vector3(cos(a) * d * 1.4, rng.randf_range(-1.0, 1.5), sin(a) * d), rng.randf_range(1.8, 2.6),
			Color.from_hsv(rng.randf_range(0.55, 0.75), 0.35, 1.0))
