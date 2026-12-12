extends ArenaBase
## Арена «Тарелка на пикнике»: большая тарелка на вращающейся подставке посреди скатерти.
## Тарелка медленно крутится: пол уносит жуков по кругу, а центробежная сила тянет к краю.
## Чем дальше от центра, тем сильнее сносит. В центре — помидорка-черри, за неё можно спрятаться.

## Угловая скорость вращения, рад/с.
@export var spin_speed: float = 0.32
## Насколько пол «тащит» жука за собой (1 — как будто жук приклеен).
@export var spin_grip: float = 0.8
## Множитель центробежной силы.
@export var centrifugal: float = 1.6

var _plate: Node3D
var _angle: float = 0.0


func _init() -> void:
	map_title = "PICNIC PLATE"
	floor_radius = 7.3


func arena_physics(bug: BaseBug, _delta: float) -> void:
	var p := bug.global_position
	p.y = 0.0
	var floor_v := Vector3(p.z, 0.0, -p.x) * spin_speed
	var damp := maxf(bug.linear_damp, 1.0)
	bug.apply_central_force(floor_v * damp * bug.mass * spin_grip)
	bug.apply_central_force(p * spin_speed * spin_speed * bug.mass * centrifugal)


func animate_world(delta: float) -> void:
	_angle += delta * spin_speed
	_plate.rotation.y = _angle


func build_world() -> void:
	make_environment(Color(0.38, 0.62, 0.95), Color(0.92, 0.92, 0.86), Color(0.4, 0.55, 0.3), Color(0.62, 0.62, 0.68), 0.82)
	sun.rotation_degrees = Vector3(-58, -40, 0)

	# Скатерть в клетку.
	var cloth := Node3D.new()
	add_child(cloth)
	var tile := 3.0
	for x in range(-12, 12):
		for z in range(-12, 8):
			if (x + z) % 2 == 0:
				continue
			var b := BoxMesh.new()
			b.size = Vector3(tile, 0.02, tile)
			Decor.mesh(cloth, b, Color(0.86, 0.3, 0.3), Vector3(x * tile + tile * 0.5, -0.89, z * tile + tile * 0.5), Vector3.ONE, Vector3.ZERO, 0.0, false)
	var base := PlaneMesh.new()
	base.size = Vector2(72, 60)
	Decor.mesh(cloth, base, Color(0.97, 0.94, 0.88), Vector3(0, -0.9, -6.0), Vector3.ONE, Vector3.ZERO, 0.0, false)

	# Подставка и тарелка.
	Decor.mesh(self, disc(2.5, 0.5, 40), Color(0.6, 0.42, 0.28), Vector3(0, -0.62, 0))
	_plate = Node3D.new()
	_plate.name = "Plate"
	add_child(_plate)
	floor_node = _plate
	Decor.mesh(_plate, disc(floor_radius + 0.7, 0.3, 64, 0.9), Color(0.93, 0.95, 0.97), Vector3(0, -0.25, 0), Vector3.ONE, Vector3.ZERO, 0.6)
	var rim := TorusMesh.new()
	rim.inner_radius = floor_radius + 0.1
	rim.outer_radius = floor_radius + 0.75
	rim.rings = 64
	Decor.mesh(_plate, rim, Color(0.95, 0.96, 0.98), Vector3(0, -0.05, 0), Vector3(1, 0.35, 1), Vector3.ZERO, 0.6)
	var stripe := TorusMesh.new()
	stripe.inner_radius = floor_radius - 0.55
	stripe.outer_radius = floor_radius - 0.35
	stripe.rings = 64
	Decor.mesh(_plate, stripe, Color(0.35, 0.55, 0.85), Vector3(0, -0.09, 0), Vector3(1, 0.1, 1), Vector3.ZERO, 0.3, false)
	# Крошки (только для красоты — видно, что тарелка крутится).
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for i in 14:
		var a := rng.randf() * TAU
		var r := rng.randf_range(2.0, floor_radius - 1.0)
		Decor.mesh(_plate, BugModel.ball(rng.randf_range(0.08, 0.16)), Color(0.88, 0.7, 0.42), Vector3(cos(a) * r, -0.07, sin(a) * r), Vector3(1, 0.5, 1), Vector3.ZERO, 0.1, false)

	# Помидорка в центре — препятствие.
	var tomato := Decor.pebble(self, Vector3.ZERO, 0.85, Color(0.92, 0.22, 0.18), 0.85, 0.8)
	Decor.mesh(tomato, BugModel.ball(0.3), Color(0.3, 0.6, 0.25), Vector3(0, 1.25, 0), Vector3(1, 0.3, 1))

	# Еда вокруг: яблоко, кружка, клубника.
	var apple := Node3D.new()
	apple.position = Vector3(-15, -0.9, -9)
	add_child(apple)
	Decor.mesh(apple, BugModel.ball(4.0), Color(0.86, 0.18, 0.16), Vector3(0, 3.6, 0), Vector3(1, 0.9, 1), Vector3.ZERO, 0.6)
	Decor.mesh(apple, BugModel.capsule(0.25, 2.0), Color(0.42, 0.28, 0.16), Vector3(0, 7.6, 0))
	Decor.mesh(apple, BugModel.ball(1.0), Color(0.35, 0.65, 0.28), Vector3(1.0, 7.8, 0), Vector3(1.4, 0.2, 0.7), Vector3(0, 0, -25))
	var cup := Node3D.new()
	cup.position = Vector3(16, -0.9, -7)
	add_child(cup)
	Decor.mesh(cup, disc(3.2, 7.0, 40, 0.85), Color(0.4, 0.66, 0.86), Vector3(0, 3.5, 0), Vector3.ONE, Vector3.ZERO, 0.5)
	Decor.mesh(cup, disc(2.9, 0.1, 40), Color(0.45, 0.25, 0.12), Vector3(0, 6.9, 0), Vector3.ONE, Vector3.ZERO, 0.8, false)
	for p: Vector3 in [Vector3(-10, -0.9, 7), Vector3(11, -0.9, 6)]:
		Decor.mesh(self, BugModel.ball(1.4), Color(0.9, 0.2, 0.25), p + Vector3(0, 1.2, 0), Vector3(1, 1.2, 1), Vector3(0, 0, 180), 0.6)
		Decor.mesh(self, BugModel.ball(0.8), Color(0.3, 0.6, 0.25), p + Vector3(0, 2.7, 0), Vector3(1.2, 0.3, 1.2))
