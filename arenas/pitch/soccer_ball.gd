extends RigidBody3D
## Мяч для режима BUG BALL. Физику считает сервер (масса, отскок, затухание),
## клиенты получают позицию по сети. Вращение — только картинка, считается по скорости.

@export var radius: float = 0.5
@export var ball_mass: float = 0.35
@export var damp: float = 0.75
@export var bounce: float = 0.75

var _reset_to: Variant = null
var _look: Node3D
var _last_pos: Vector3


func _enter_tree() -> void:
	if has_node("Sync"):
		return
	var sync := MultiplayerSynchronizer.new()
	sync.name = "Sync"
	var cfg := SceneReplicationConfig.new()
	var path := NodePath(":position")
	cfg.add_property(path)
	cfg.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	sync.replication_config = cfg
	add_child(sync)


func _ready() -> void:
	gravity_scale = 0.0
	mass = ball_mass
	linear_damp = damp
	axis_lock_linear_y = true
	axis_lock_angular_x = true
	axis_lock_angular_y = true
	axis_lock_angular_z = true
	continuous_cd = true
	var pm := PhysicsMaterial.new()
	pm.bounce = bounce
	pm.friction = 0.2
	physics_material_override = pm
	var shape := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = radius
	shape.shape = s
	add_child(shape)

	_look = Node3D.new()
	_look.position.y = radius * 0.9
	add_child(_look)
	Decor.mesh(_look, BugModel.ball(radius), Color(0.98, 0.97, 0.94), Vector3.ZERO, Vector3.ONE, Vector3.ZERO, 0.5)
	# Пятнышки, чтобы было видно, как мяч катится.
	var dirs: Array[Vector3] = [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]
	for d in dirs:
		Decor.mesh(_look, BugModel.ball(radius * 0.3), Color(0.2, 0.22, 0.25), d * radius * 0.86,
			Vector3(1, 1, 1) - d.abs() * 0.7, Vector3.ZERO, 0.3, false)
	if not multiplayer.is_server():
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
	_last_pos = global_position


## Вернуть мяч в точку (на сервере).
func reset(pos: Vector3) -> void:
	_reset_to = pos


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _reset_to != null:
		var t := state.transform
		t.origin = _reset_to
		state.transform = t
		state.linear_velocity = Vector3.ZERO
		_reset_to = null


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	var v := (global_position - _last_pos) / delta
	_last_pos = global_position
	v.y = 0.0
	if v.length() > 0.05:
		var axis := Vector3.UP.cross(v).normalized()
		_look.rotate(axis, v.length() * delta / radius)
