extends BaseBug
## Муравей: самый лёгкий и быстрый. Легко переворачивается, но встаёт мигом.
## Суперсила — «прыжок»: перелетает вперёд над соперниками и при приземлении
## расталкивает всех вокруг ударной волной. В прыжке его нельзя толкнуть.

@export_group("Прыжок")
@export var leap_impulse: float = 9.0
@export var leap_time: float = 0.45
@export var land_radius: float = 1.9
@export var land_impulse: float = 8.0

var _leap_timer: float = 0.0
var _exceptions: Array[BaseBug] = []


func use_ability() -> void:
	_leap_timer = leap_time
	apply_central_impulse(get_facing() * leap_impulse)
	# В воздухе пролетаем сквозь жуков.
	_exceptions = _other_bugs()
	for other in _exceptions:
		add_collision_exception_with(other)


func push(direction: Vector3, force: float) -> void:
	if _leap_timer > 0.0:
		return
	super.push(direction, force)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _leap_timer <= 0.0:
		return
	_leap_timer -= delta
	if _leap_timer > 0.0:
		return
	for other in _exceptions:
		if is_instance_valid(other):
			remove_collision_exception_with(other)
	_exceptions.clear()
	if not is_out:
		hit_bugs_in_radius(land_radius, land_impulse)
		_fx.rpc("land", Vector3.ZERO)


func build_model(m: BugModel) -> void:
	var red := Color(1.0, 0.45, 0.25)
	var dark := Color(0.55, 0.2, 0.16)
	m.center_y = 0.42
	m.part(BugModel.ball(0.3), red, Vector3(0, 0.06, -0.42), Vector3(1.0, 0.9, 1.2), Vector3.ZERO, null, 0.8)
	m.part(BugModel.ball(0.09), dark, Vector3(0, 0.0, -0.15))
	m.part(BugModel.ball(0.16), red, Vector3(0, 0.0, 0.04), Vector3(0.9, 0.85, 1.4), Vector3.ZERO, null, 0.7)
	m.head.position = Vector3(0, 0.08, 0.36)
	m.part(BugModel.ball(0.25), red, Vector3.ZERO, Vector3(1.05, 0.95, 1.0), Vector3.ZERO, m.head, 0.7)
	m.add_eyes(Vector3(0, 0.06, 0.15), 0.3, 0.11)
	for side: float in [-1.0, 1.0]:
		m.part(BugModel.cone(0.05, 0.18, 0.015), dark, Vector3(side * 0.08, -0.1, 0.22), Vector3.ONE, Vector3(80, side * -25.0, 0), m.head)
	m.add_antennae(Vector3(0, 0.18, 0.1), dark, 0.42, 0.1)
	m.add_legs(3, dark, 0.36, 0.12, -0.1, -0.05, 0.1, 0.04)


func on_model_fx(m: BugModel, kind: String) -> void:
	if kind.begins_with("move"):
		_move_fx(m, kind)
		return
	match kind:
		"ability":
			m.squash(Vector3(0.8, 1.3, 0.8))
			m.hop_to(1.8, leap_time * 0.5, leap_time * 0.5)
			Fx.burst(m.fx_root(), global_position, Color(0.95, 0.9, 0.75, 0.8), 8, 2.0, 0.4, false, 1.0, 0.5)
		"land":
			m.squash(Vector3(1.4, 0.6, 1.4))
			Fx.ring(m.fx_root(), global_position, Color(1, 0.8, 0.5, 0.9), land_radius + 0.5, 0.4)
			Fx.burst(m.fx_root(), global_position + Vector3.UP * 0.1, Color(0.95, 0.9, 0.75, 0.8), 14, 4.0, 0.5, false, 2.0, 0.6)
			Fx.shake(m, 0.35)


# --- Основной удар: «серия укусов» ---------------------------------------------------
# Очень быстрые слабые укусы; каждый третий подряд — мощный.

@export_group("Серия укусов")
@export var bite_impulse: float = 3.6
@export var combo_impulse: float = 11.0
## Сколько секунд между укусами, чтобы серия не сбросилась.
@export var combo_window: float = 0.8

var _combo: int = 0
var _last_bite: int = 0


func _init() -> void:
	attack_range = 0.7
	attack_arc_deg = 90.0
	attack_cooldown = 0.28


func primary_attack() -> void:
	var now := Time.get_ticks_msec()
	_combo = _combo + 1 if now - _last_bite < combo_window * 1000.0 else 1
	_last_bite = now
	if _combo >= 3:
		_combo = 0
		hit_bugs_in_front(attack_range + 0.2, attack_arc_deg, combo_impulse)
		_fx.rpc("move_combo", Vector3.ZERO)
	else:
		hit_bugs_in_front(attack_range, attack_arc_deg, bite_impulse)


func _move_fx(m: BugModel, _kind: String) -> void:
	m.squash(Vector3(1.3, 0.75, 1.3))
	Fx.impact(m.fx_root(), global_position + get_facing() * 1.0 + Vector3.UP * 0.4, Color(1, 0.6, 0.4), 1.1)
	Fx.shake(m, 0.2)
