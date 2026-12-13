extends BaseBug
## Жук-носорог: тяжёлый и медленный, переворачивается с трудом.
## Суперсила — «таран»: рывок вперёд, кого задел рогом — переворачивает.

@export_group("Таран")
@export var charge_impulse: float = 16.0
@export var charge_duration: float = 0.35
@export var charge_hit_impulse: float = 12.0
@export var charge_reach: float = 0.45

var _charge_timer: float = 0.0
var _fx_charge: float = 0.0


func use_ability() -> void:
	_charge_timer = charge_duration
	apply_central_impulse(get_facing() * charge_impulse)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _charge_timer <= 0.0 or is_flipped or is_out:
		_charge_timer = 0.0
		return
	_charge_timer -= delta
	var hit := hit_bugs_in_front(charge_reach, 90.0, charge_hit_impulse)
	if not hit.is_empty():
		for other: BaseBug in hit:
			other.flip_over()
		_charge_timer = 0.0


func build_model(m: BugModel) -> void:
	var shell := Color(0.32, 0.34, 0.88)
	var dark := Color(0.17, 0.15, 0.32)
	var gold := Color(1.0, 0.78, 0.3)
	m.center_y = 0.5
	# Надкрылья — две блестящие половинки панциря.
	for side: float in [-1.0, 1.0]:
		m.part(BugModel.ball(0.42), shell, Vector3(side * 0.2, 0.06, -0.18), Vector3(0.9, 0.85, 1.45), Vector3(0, side * -4.0, 0), null, 0.9)
	m.part(BugModel.ball(0.36), dark, Vector3(0, 0.02, 0.38), Vector3(1.2, 0.85, 0.9), Vector3.ZERO, null, 0.7)
	m.head.position = Vector3(0, 0.0, 0.68)
	m.part(BugModel.ball(0.26), dark, Vector3.ZERO, Vector3(1.1, 0.9, 1.0), Vector3.ZERO, m.head, 0.6)
	# Рог из двух сегментов.
	var horn := Node3D.new()
	horn.position = Vector3(0, 0.08, 0.18)
	m.head.add_child(horn)
	m.part(BugModel.cone(0.11, 0.45, 0.07), gold, Vector3(0, 0.13, 0.18), Vector3.ONE, Vector3(55, 0, 0), horn, 0.7)
	m.part(BugModel.cone(0.07, 0.3, 0.0), gold, Vector3(0, 0.4, 0.42), Vector3.ONE, Vector3(20, 0, 0), horn, 0.7)
	m.parts["horn"] = horn
	m.add_eyes(Vector3(0, 0.1, 0.16), 0.36, 0.12)
	m.add_antennae(Vector3(0, 0.12, 0.12), dark, 0.25, 0.2)
	m.add_legs(3, dark, 0.38, 0.45, -0.35, -0.1, 0.32, 0.06)


func on_model_fx(m: BugModel, kind: String) -> void:
	if kind.begins_with("move"):
		_move_fx(m, kind)
		return
	if kind != "ability":
		return
	_fx_charge = charge_duration + 0.1
	m.squash(Vector3(0.8, 0.85, 1.45))
	var horn: Node3D = m.parts["horn"]
	var tw := m.create_tween()
	tw.tween_property(horn, "scale", Vector3.ONE * 1.5, 0.08)
	tw.tween_property(horn, "scale", Vector3.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	Fx.burst(m.fx_root(), global_position + Vector3.UP * 0.3 - get_facing() * 0.5, Color(0.95, 0.9, 0.7, 0.8), 10, 3.0, 0.45, false, 1.0, 0.5)


func animate_model(m: BugModel, delta: float) -> void:
	if _fx_charge <= 0.0:
		return
	_fx_charge -= delta
	if Engine.get_process_frames() % 3 == 0:
		Fx.burst(m.fx_root(), global_position + Vector3.UP * 0.2 - get_facing() * 0.6, Color(1, 1, 1, 0.7), 2, 1.0, 0.4, false, 0.5, 0.35)


# --- Основной удар: «укол рогом» ---------------------------------------------------
# Узкий, но очень сильный тычок рогом с выпадом вперёд. Медленнее обычного удара.

func _init() -> void:
	attack_range = 1.1
	attack_arc_deg = 60.0
	attack_impulse = 9.0
	attack_cooldown = 0.6


func primary_attack() -> void:
	var facing := get_facing()
	apply_central_impulse(facing * 2.5)
	var run_bonus := maxf(linear_velocity.dot(facing), 0.0) * mass * momentum_transfer
	if not hit_bugs_in_front(attack_range, attack_arc_deg, attack_impulse + run_bonus).is_empty():
		_fx.rpc("move_jab", Vector3.ZERO)


func _move_fx(m: BugModel, _kind: String) -> void:
	var horn: Node3D = m.parts["horn"]
	var tw := m.create_tween()
	tw.tween_property(horn, "scale", Vector3.ONE * 1.35, 0.05)
	tw.tween_property(horn, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	Fx.impact(m.fx_root(), global_position + get_facing() * 1.3 + Vector3.UP * 0.5, Color(1, 0.85, 0.4), 0.9)
