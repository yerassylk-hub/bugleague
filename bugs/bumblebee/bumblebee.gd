extends BaseBug
## Шмель: пушистый и плотный, гудит крыльями.
## Суперсила — «водоворот»: крылья гудят так, что затягивают всех вокруг к шмелю,
## а в конце — хлопок, который отбрасывает тех, кто оказался рядом. Затянуть и вытолкнуть за край!

@export_group("Водоворот")
@export var pull_time: float = 0.7
@export var pull_radius: float = 4.5
## Сила притяжения (на ближнем краю, к дальнему слабеет).
@export var pull_force: float = 55.0
@export var pop_radius: float = 1.6
@export var pop_impulse: float = 9.0

var _pull_timer: float = 0.0
var _fx_pull: float = 0.0
var _t: float = 0.0


func use_ability() -> void:
	_pull_timer = pull_time


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _pull_timer <= 0.0:
		return
	_pull_timer -= delta
	if is_out or is_flipped:
		_pull_timer = 0.0
		return
	for other in _other_bugs():
		var to_me := global_position - other.global_position
		to_me.y = 0.0
		var d := to_me.length()
		if d > pull_radius or d < 0.01:
			continue
		other.apply_central_force(to_me / d * pull_force * (1.0 - 0.6 * d / pull_radius))
	if _pull_timer <= 0.0:
		hit_bugs_in_radius(pop_radius, pop_impulse)
		_fx.rpc("pop", Vector3.ZERO)


# --- Моделька и анимации ---------------------------------------------------------

func build_model(m: BugModel) -> void:
	var yellow := Color(1.0, 0.8, 0.2)
	var black := Color(0.16, 0.13, 0.2)
	var fluff := Color(1.0, 0.93, 0.7)
	m.center_y = 0.52
	# Пушистое брюшко в полоску.
	var stripes: Array[Color] = [yellow, black, yellow, black]
	for i in 4:
		var s := 1.0 - i * 0.14
		m.part(BugModel.ball(0.3), stripes[i], Vector3(0, 0.05 - i * 0.02, -0.18 - i * 0.16), Vector3(s, s * 0.95, 0.75), Vector3.ZERO, null, 0.25)
	m.part(BugModel.cone(0.04, 0.12, 0.0), black, Vector3(0, 0.0, -0.78), Vector3.ONE, Vector3(-90, 0, 0), null, 0.4)
	# Пушистый «воротник».
	m.part(BugModel.ball(0.3), fluff, Vector3(0, 0.08, 0.18), Vector3(1.05, 0.95, 0.8), Vector3.ZERO, null, 0.1)
	m.head.position = Vector3(0, 0.04, 0.44)
	m.part(BugModel.ball(0.2), black, Vector3.ZERO, Vector3(1.1, 1.0, 0.9), Vector3.ZERO, m.head, 0.4)
	m.add_eyes(Vector3(0, 0.07, 0.12), 0.27, 0.11)
	m.add_antennae(Vector3(0, 0.14, 0.08), black, 0.3, 0.08)
	for side: float in [-1.0, 1.0]:
		m.add_wing(Vector3(side * 0.14, 0.34, 0.1), side, Vector3(0.55, 0.04, 0.34), Color(0.85, 0.95, 1.0, 0.45))
	m.add_legs(3, black, 0.28, 0.22, -0.15, -0.12, 0.2, 0.045)


func animate_model(m: BugModel, delta: float) -> void:
	_t += delta
	_fx_pull = maxf(_fx_pull - delta, 0.0)
	if _fx_pull > 0.0:
		m.flutter(80.0, 1.0, 0.0)
		m.body.position.y += sin(_t * 60.0) * 0.02
		if Engine.get_process_frames() % 6 == 0:
			Fx.ring(m.fx_root(), global_position, Color(1, 0.85, 0.3, 0.45), pull_radius * 0.6, 0.25)
	elif get_visual_velocity().length() > 1.0:
		m.flutter(50.0, 0.6, 0.2)
	else:
		m.flutter(36.0, 0.3, 0.25)


func on_model_fx(m: BugModel, kind: String) -> void:
	if kind.begins_with("move"):
		_move_fx(m, kind)
		return
	match kind:
		"ability":
			_fx_pull = pull_time
			m.squash(Vector3(1.2, 0.85, 1.2))
			# Пыль, которую затягивает к шмелю.
			for i in 8:
				var a := TAU * i / 8.0
				var p := global_position + Vector3(cos(a), 0.15, sin(a)) * pull_radius * 0.8
				Fx.burst(m.fx_root(), p, Color(1, 0.95, 0.75, 0.7), 3, 1.5, 0.4, false, 0.0, 0.4)
		"pop":
			m.squash(Vector3(1.45, 0.65, 1.45))
			Fx.ring(m.fx_root(), global_position, Color(1, 0.85, 0.3, 0.9), pop_radius + 0.6, 0.35)
			Fx.burst(m.fx_root(), global_position + Vector3.UP * 0.4, Color(1, 0.9, 0.4), 16, 5.0, 0.4, true, -2.0, 0.6)
			Fx.shake(m, 0.3)


# --- Основной удар: «жало» -----------------------------------------------------------
# Длинный узкий выпад: достаёт дальше всех ближних ударов.

func _init() -> void:
	attack_range = 1.6
	attack_arc_deg = 55.0
	attack_impulse = 8.5
	attack_cooldown = 0.5


func primary_attack() -> void:
	apply_central_impulse(get_facing() * 1.5)
	if not hit_bugs_in_front(attack_range, attack_arc_deg, attack_impulse).is_empty():
		_fx.rpc("move_sting", Vector3.ZERO)


func _move_fx(m: BugModel, _kind: String) -> void:
	m.squash(Vector3(0.8, 0.9, 1.4))
	Fx.impact(m.fx_root(), global_position + get_facing() * 1.8 + Vector3.UP * 0.4, Color(1, 0.85, 0.3), 0.8)
