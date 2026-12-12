extends ArenaBase
## Арена «Ромашка»: бой на огромном цветке. Пол — жёлтая серединка и белые лепестки,
## между лепестками — щели: туда легко выбить соперника. Цветок мягко покачивается на ветру.

@export var petal_count: int = 8
@export var center_radius: float = 2.8
@export var petal_length: float = 6.0
@export var petal_width: float = 2.6
## Где начинается лепесток (от центра цветка).
@export var petal_start: float = 1.8

var _sway: Node3D
var _clouds: Array[Node3D] = []


func _init() -> void:
	map_title = "DAISY TOP"
	floor_radius = 7.8


func is_on_floor(pos: Vector3) -> bool:
	var p := Vector2(pos.x, pos.z) / maxf(shrink, 0.01)
	if p.length() <= center_radius:
		return true
	var mid := petal_start + petal_length * 0.5
	for i in petal_count:
		var a := TAU * i / petal_count
		var dir := Vector2(cos(a), sin(a))
		var u := p.dot(dir) - mid
		var v := p.dot(Vector2(-dir.y, dir.x))
		var nu := u / (petal_length * 0.5)
		var nv := v / (petal_width * 0.5)
		if nu * nu + nv * nv <= 1.0:
			return true
	return false


func animate_world(delta: float) -> void:
	_sway.rotation.x = sin(_t * 0.7) * 0.012
	_sway.rotation.z = sin(_t * 0.5 + 1.0) * 0.012
	for c in _clouds:
		c.position.x += delta * 0.4
		if c.position.x > 60.0:
			c.position.x = -60.0


func build_world() -> void:
	make_environment(Color(0.3, 0.58, 0.95), Color(0.85, 0.92, 0.98), Color(0.32, 0.55, 0.3), Color(0.6, 0.64, 0.74), 0.82)
	sun.rotation_degrees = Vector3(-60, -25, 0)

	_sway = Node3D.new()
	add_child(_sway)
	var flower := Node3D.new()
	flower.name = "Daisy"
	_sway.add_child(flower)
	floor_node = flower
	var white := Color(0.97, 0.96, 0.93)
	var mid := petal_start + petal_length * 0.5
	for i in petal_count:
		var a := TAU * i / petal_count
		# Лепесток — сплющенный диск-эллипс, чуть приподнятый к кончику.
		Decor.mesh(flower, disc(1.0, 0.22, 32), white, Vector3(cos(a) * mid, -0.12, sin(a) * mid),
			Vector3(petal_length * 0.5, 1.0, petal_width * 0.5), Vector3(0, -rad_to_deg(a), 0), 0.25)
		var groove := BoxMesh.new()
		groove.size = Vector3(petal_length * 0.7, 0.02, 0.07)
		Decor.mesh(flower, groove, Color(0.88, 0.87, 0.82), Vector3(cos(a) * mid, 0.0, sin(a) * mid), Vector3.ONE,
			Vector3(0, -rad_to_deg(a), 0), 0.0, false)
	Decor.mesh(flower, disc(center_radius, 0.4, 48, 0.85), Color(1.0, 0.78, 0.18), Vector3(0, -0.12, 0), Vector3.ONE, Vector3.ZERO, 0.3)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 26:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * (center_radius - 0.3)
		Decor.mesh(flower, BugModel.ball(0.14), Color(0.92, 0.62, 0.1), Vector3(cos(a) * r, 0.08, sin(a) * r), Vector3(1, 0.5, 1), Vector3.ZERO, 0.2, false)
	# Стебель и листья уходят вниз.
	Decor.mesh(_sway, BugModel.capsule(0.7, 30.0), Color(0.36, 0.6, 0.28), Vector3(0, -15.5, 0))
	Decor.mesh(_sway, BugModel.ball(3.0), Color(0.34, 0.58, 0.3), Vector3(5.0, -9.0, 3.0), Vector3(1.8, 0.15, 0.7), Vector3(0, -30, -20))

	# Внизу — лужайка, вокруг другие цветы, по небу плывут облака.
	var ground := PlaneMesh.new()
	ground.size = Vector2(240, 240)
	Decor.mesh(self, ground, Color(0.4, 0.6, 0.32), Vector3(0, -24.0, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)
	for i in 6:
		var a := rng.randf_range(PI * 1.05, PI * 1.95)
		var d := rng.randf_range(20.0, 34.0)
		var y := rng.randf_range(-12.0, -3.0)
		Decor.flower(self, Vector3(cos(a) * d * 1.4, y, sin(a) * d), rng.randf_range(4.0, 6.5),
			Color.from_hsv(rng.randf_range(0.85, 1.05), 0.4, 1.0))
		Decor.mesh(self, BugModel.capsule(0.4, 20.0), Color(0.36, 0.6, 0.28), Vector3(cos(a) * d * 1.4, y - 10.0, sin(a) * d))
	for i in 5:
		var c := Node3D.new()
		c.position = Vector3(rng.randf_range(-60, 60), rng.randf_range(4, 10), rng.randf_range(-60, -35))
		add_child(c)
		for j in 3:
			Decor.mesh(c, BugModel.ball(rng.randf_range(2.5, 4.0)), Color(1, 1, 1), Vector3(j * 3.2 - 3.2, rng.randf_range(-0.5, 0.8), 0), Vector3(1, 0.6, 0.8), Vector3.ZERO, 0.0, false)
		_clouds.append(c)
