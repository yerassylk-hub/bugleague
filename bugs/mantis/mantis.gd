extends BaseBug
## Богомол: лёгкий и быстрый, бьёт издалека длинными передними лапами.
## Лёгкого жука легко перевернуть, зато встаёт он быстро.
## Суперсила — «парирование»: короткое окно, в которое пойманный удар
## отлетает обратно в атакующего (усиленным), а таран носорога переворачивает самого носорога.

signal parried(player_id: int)

@export_group("Парирование")
## Сколько секунд после нажатия длится окно парирования.
@export var parry_window: float = 0.4
## Во сколько раз отражённый удар сильнее пойманного.
@export var parry_reflect_multiplier: float = 1.5
## На каком расстоянии (от края до края тел) ищется атакующий для ответного удара.
@export var parry_reach: float = 2.1
## Ширина сектора (в градусах), откуда должен прийти удар, чтобы найти атакующего.
@export_range(10.0, 360.0) var parry_arc_deg: float = 180.0
## Сколько секунд после удачного парирования богомол неуязвим: таран бьёт
## и толчком, и переворотом в один момент, второй удар не должен пройти.
@export var parry_immunity: float = 0.15

var _parry_timer: float = 0.0
var _immunity_timer: float = 0.0
var _fx_guard: float = 0.0
var _shield: MeshInstance3D


func use_ability() -> void:
	_parry_timer = parry_window


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_immunity_timer = maxf(_immunity_timer - delta, 0.0)
	if is_flipped or is_out:
		_parry_timer = 0.0
	else:
		_parry_timer = maxf(_parry_timer - delta, 0.0)


## Во время парирования удар не толкает богомола, а возвращается атакующему.
func push(direction: Vector3, force: float) -> void:
	if _immunity_timer > 0.0:
		return
	direction.y = 0.0
	if not is_parrying() or direction.length_squared() < 0.0001:
		super.push(direction, force)
		return
	var attacker := _find_attacker(-direction)
	_consume_parry()
	if attacker != null:
		attacker.push(attacker.global_position - global_position, force * parry_reflect_multiplier)


## Таран переворачивает жука напрямую, минуя push(). Парирование переворачивает тарана самого.
func flip_over() -> void:
	if _immunity_timer > 0.0:
		return
	if not is_parrying():
		super.flip_over()
		return
	var attacker := _find_attacker(Vector3.ZERO)
	_consume_parry()
	if attacker != null:
		attacker.flip_over()


func is_parrying() -> bool:
	return _parry_timer > 0.0 and not is_flipped and not is_out


## Ближайший жук в радиусе парирования. from_dir — откуда пришёл удар (ноль = с любой стороны).
func _find_attacker(from_dir: Vector3) -> BaseBug:
	var best: BaseBug = null
	var best_dist: float = INF
	for other in _other_bugs():
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		var dist := to_other.length()
		if dist > body_radius + parry_reach + other.body_radius:
			continue
		if from_dir != Vector3.ZERO and from_dir.angle_to(to_other) > deg_to_rad(parry_arc_deg) * 0.5:
			continue
		if dist < best_dist:
			best = other
			best_dist = dist
	return best


## Парирование срабатывает один раз, затем короткая неуязвимость:
## так два богомола не отбивают удар друг другу бесконечно.
func _consume_parry() -> void:
	_parry_timer = 0.0
	_immunity_timer = parry_immunity
	_fx.rpc("parried", Vector3.ZERO)
	parried.emit(player_id)


# --- Моделька и анимации ---------------------------------------------------------

func build_model(m: BugModel) -> void:
	var green := Color(0.36, 0.78, 0.24)
	var light := Color(0.62, 0.9, 0.36)
	var dark := Color(0.22, 0.5, 0.18)
	m.center_y = 0.5
	m.part(BugModel.ball(0.3), green, Vector3(0, 0.0, -0.45), Vector3(0.95, 0.75, 1.7), Vector3(-8, 0, 0), null, 0.4)
	m.part(BugModel.ball(0.3), light, Vector3(0, 0.15, -0.4), Vector3(0.8, 0.28, 1.6), Vector3(-8, 0, 0), null, 0.2)
	m.part(BugModel.capsule(0.1, 0.62), green, Vector3(0, 0.22, 0.12), Vector3.ONE, Vector3(55, 0, 0), null, 0.4)
	m.head.position = Vector3(0, 0.5, 0.36)
	m.part(BugModel.ball(0.2), green, Vector3.ZERO, Vector3(1.5, 0.85, 0.9), Vector3.ZERO, m.head, 0.4)
	m.part(BugModel.ball(0.07), dark, Vector3(0, -0.1, 0.15), Vector3.ONE, Vector3.ZERO, m.head)
	m.add_eyes(Vector3(0, 0.05, 0.03), 0.44, 0.13)
	m.add_antennae(Vector3(0, 0.14, 0.1), dark, 0.45, 0.06)
	# Передние лапы-«косы».
	for side: float in [-1.0, 1.0]:
		var arm := Node3D.new()
		arm.position = Vector3(side * 0.13, 0.32, 0.3)
		m.body.add_child(arm)
		m.part(BugModel.capsule(0.06, 0.4), light, Vector3(0, 0.1, 0.17), Vector3.ONE, Vector3(60, 0, 0), arm)
		var blade := Node3D.new()
		blade.position = Vector3(0, 0.2, 0.34)
		blade.rotation_degrees.x = 160.0
		arm.add_child(blade)
		m.part(BugModel.capsule(0.05, 0.38), light, Vector3(0, 0.17, 0), Vector3.ONE, Vector3.ZERO, blade)
		for j in 2:
			m.part(BugModel.cone(0.025, 0.08), Color(1, 1, 0.85), Vector3(0, 0.1 + j * 0.12, -0.05), Vector3.ONE, Vector3(-90, 0, 0), blade, 0.5, 0.0, false)
		m.parts["arm_%d" % int(side)] = arm
	m.add_legs(2, dark, 0.45, 0.0, -0.4, -0.12, 0.12, 0.04)
	# Щит стойки парирования (виден, пока окно открыто).
	_shield = MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 1.0
	t.outer_radius = 1.08
	_shield.mesh = t
	_shield.scale = Vector3(1, 0.4, 1)
	_shield.position = Vector3(0, 0.45, 0)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0.6, 1.0, 1.0, 0.7)
	_shield.material_override = sm
	_shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shield.visible = false
	m.add_child(_shield)


func on_model_fx(m: BugModel, kind: String) -> void:
	if kind.begins_with("move"):
		_move_fx(m, kind)
		return
	match kind:
		"attack":
			for side: int in [-1, 1]:
				var arm: Node3D = m.parts["arm_%d" % side]
				var tw := m.create_tween()
				tw.tween_property(arm, "rotation:x", -1.0, 0.06)
				tw.tween_property(arm, "rotation:x", 0.0, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		"ability":
			_fx_guard = parry_window
		"parried":
			_fx_guard = 0.0
			m.squash(Vector3(1.2, 0.8, 1.2))
			Fx.ring(m.fx_root(), global_position, Color(1, 1, 0.6, 0.9), 3.0, 0.35)
			Fx.burst(m.fx_root(), global_position + Vector3.UP * 0.6, Color(0.7, 1, 1), 14, 6.0, 0.4)
			Fx.shake(m, 0.3)


func animate_model(m: BugModel, delta: float) -> void:
	_fx_guard = maxf(_fx_guard - delta, 0.0)
	var guarding := _fx_guard > 0.0
	_shield.visible = guarding
	if guarding:
		_shield.rotation.y += delta * 12.0
		_shield.scale = Vector3.ONE * (1.0 + sin(Time.get_ticks_msec() * 0.04) * 0.05) * Vector3(1, 0.4, 1)
	# Косы: в стойке скрещены перед собой, обычно сложены и чуть покачиваются.
	for side: int in [-1, 1]:
		var arm: Node3D = m.parts["arm_%d" % side]
		var target_y: float = -side * 0.5 if guarding else 0.0
		arm.rotation.y = lerpf(arm.rotation.y, target_y, 1.0 - exp(-20.0 * delta))
		if not guarding and absf(arm.rotation.x) < 0.05:
			arm.rotation.z = sin(Time.get_ticks_msec() * 0.003 + side) * 0.08


# --- Основной удар: «двойной взмах» -------------------------------------------------
# Два быстрых взмаха серпами подряд с большой дальностью.

@export_group("Двойной взмах")
@export var slash_first: float = 4.0
@export var slash_second: float = 4.8
@export var slash_delay: float = 0.16


func _init() -> void:
	attack_range = 1.25
	attack_arc_deg = 130.0
	attack_cooldown = 0.6


func primary_attack() -> void:
	hit_bugs_in_front(attack_range, attack_arc_deg, slash_first)
	get_tree().create_timer(slash_delay, false).timeout.connect(func() -> void:
		if is_inside_tree() and not is_out and not is_flipped:
			_fx.rpc("move_slash2", Vector3.ZERO)
			hit_bugs_in_front(attack_range, attack_arc_deg, slash_second))


func _move_fx(m: BugModel, _kind: String) -> void:
	m.play("attack")
	Fx.swoosh(m.fx_root(), global_position, m.rotation.y + PI, Color(0.75, 1.0, 0.6, 0.95), body_radius + attack_range * 0.8, attack_arc_deg)
