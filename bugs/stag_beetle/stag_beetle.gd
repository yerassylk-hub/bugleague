extends BaseBug
## Жук-олень: тяжёлый, с огромными жвалами-рогами.
## Суперсила — «бросок»: хватает жвалами ближайшего жука перед собой и перекидывает
## через себя назад, переворачивая на спину. Кидать стоит спиной к краю арены!

@export_group("Бросок")
@export var grab_reach: float = 1.0
@export_range(10.0, 180.0) var grab_arc_deg: float = 100.0
@export var toss_impulse: float = 9.0
## Сколько секунд брошенный жук пролетает сквозь оленя.
@export var toss_ghost_time: float = 0.35

var _clamp: float = 0.0


func use_ability() -> void:
	var facing := get_facing()
	var target: BaseBug = null
	var best := INF
	for other in _other_bugs():
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		var dist := to_other.length() - body_radius - other.body_radius
		if dist > grab_reach or (to_other.length() > 0.01 and facing.angle_to(to_other) > deg_to_rad(grab_arc_deg) * 0.5):
			continue
		if dist < best:
			best = dist
			target = other
	if target == null:
		return
	# Бросок через себя: жертва пролетает над оленем и падает за спиной.
	add_collision_exception_with(target)
	target.push(-facing, toss_impulse)
	target.flip_over()
	target._fx.rpc("tossed", Vector3.ZERO)
	apply_central_impulse(facing * 2.0)
	get_tree().create_timer(toss_ghost_time, false).timeout.connect(func() -> void:
		if is_instance_valid(target) and is_inside_tree():
			remove_collision_exception_with(target))


# --- Моделька и анимации ---------------------------------------------------------

func build_model(m: BugModel) -> void:
	var shell := Color(0.62, 0.24, 0.2)
	var dark := Color(0.2, 0.1, 0.14)
	var bronze := Color(0.92, 0.6, 0.28)
	m.center_y = 0.5
	for side: float in [-1.0, 1.0]:
		m.part(BugModel.ball(0.38), shell, Vector3(side * 0.18, 0.04, -0.3), Vector3(0.85, 0.75, 1.5), Vector3(0, side * -3.0, 0), null, 0.95)
	m.part(BugModel.ball(0.3), dark, Vector3(0, 0.03, 0.2), Vector3(1.3, 0.8, 0.85), Vector3.ZERO, null, 0.8)
	m.head.position = Vector3(0, 0.02, 0.48)
	m.part(BugModel.ball(0.25), dark, Vector3.ZERO, Vector3(1.35, 0.8, 0.95), Vector3.ZERO, m.head, 0.7)
	# Жвалы: изогнутые «рога», каждый на своём шарнире, чтобы смыкаться при броске.
	for side: float in [-1.0, 1.0]:
		var jaw := Node3D.new()
		jaw.position = Vector3(side * 0.16, 0.04, 0.2)
		m.head.add_child(jaw)
		var a := Node3D.new()
		a.rotation_degrees.y = side * 22.0
		jaw.add_child(a)
		m.part(BugModel.capsule(0.065, 0.4), bronze, Vector3(0, 0, 0.18), Vector3.ONE, Vector3(90, 0, 0), a, 0.9)
		m.part(BugModel.cone(0.035, 0.12, 0.0), bronze, Vector3(-side * 0.07, 0.02, 0.22), Vector3.ONE, Vector3(0, 0, side * 90.0), a, 0.9)
		var b := Node3D.new()
		b.position = Vector3(0, 0, 0.36)
		b.rotation_degrees.y = -side * 60.0
		a.add_child(b)
		m.part(BugModel.capsule(0.055, 0.3), bronze, Vector3(0, 0, 0.13), Vector3.ONE, Vector3(90, 0, 0), b, 0.9)
		m.part(BugModel.cone(0.05, 0.14, 0.0), bronze, Vector3(0, 0, 0.32), Vector3.ONE, Vector3(90, 0, 0), b, 0.9)
		m.parts["jaw%d" % int(side)] = jaw
	m.add_eyes(Vector3(0, 0.1, 0.12), 0.38, 0.11)
	m.add_antennae(Vector3(0, 0.1, 0.1), dark, 0.25, 0.22)
	m.add_legs(3, dark, 0.38, 0.35, -0.35, -0.1, 0.3, 0.055)


func animate_model(m: BugModel, delta: float) -> void:
	_clamp = maxf(_clamp - delta, 0.0)
	var k := sin(clampf(_clamp / 0.45, 0.0, 1.0) * PI)
	for side: int in [-1, 1]:
		var jaw: Node3D = m.parts["jaw%d" % side]
		jaw.rotation.y = deg_to_rad(-side * 30.0 * k)


func on_model_fx(m: BugModel, kind: String) -> void:
	if kind.begins_with("move"):
		_move_fx(m, kind)
		return
	if kind != "ability":
		return
	_clamp = 0.45
	m.squash(Vector3(0.85, 1.2, 1.2))
	var front := global_position + get_facing() * (body_radius + 0.5) + Vector3.UP * 0.4
	Fx.burst(m.fx_root(), front, Color(1, 0.8, 0.45), 10, 4.0, 0.35, true, -2.0, 0.45)
	Fx.shake(m, 0.25)


# --- Основной удар: «щипок» ----------------------------------------------------------
# Короткий щипок жвалами: толкает слабо, зато оглушает и отнимает больше здоровья.

@export_group("Щипок")
@export var pinch_impulse: float = 3.5
@export var pinch_stun: float = 0.12
@export var pinch_extra_damage: float = 3.0


func _init() -> void:
	attack_range = 0.75
	attack_arc_deg = 70.0
	attack_cooldown = 0.6
	attack_swoosh = false
	ability_cooldown = 6.0


func primary_attack() -> void:
	_fx.rpc("move_pinch", Vector3.ZERO)
	for other in hit_bugs_in_front(attack_range, attack_arc_deg, pinch_impulse):
		other.stun(pinch_stun)
		other.take_damage(pinch_extra_damage * power_mult())


func _move_fx(m: BugModel, _kind: String) -> void:
	_clamp = 0.3
	Fx.burst(m.fx_root(), global_position + get_facing() * (body_radius + 0.6) + Vector3.UP * 0.4, Color(1, 0.85, 0.5), 6, 3.0, 0.25, true, 0.0, 0.3)
