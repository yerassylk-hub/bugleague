extends BaseBug
## Божья коровка: средний вес, круглый панцирь-купол.
## Суперсила — «юла»: прячется в панцирь и крутится. Пока крутится, её нельзя перевернуть,
## а каждого, кто коснётся панциря, отбрасывает в сторону. Бегает в юле чуть быстрее.

@export_group("Юла")
@export var spin_time: float = 1.4
## Радиус отскока от края панциря.
@export var spin_reach: float = 0.55
@export var spin_impulse: float = 8.5
## Один и тот же жук отлетает не чаще чем раз в N секунд.
@export var spin_hit_every: float = 0.35
@export var spin_speed_bonus: float = 1.35

var _spin_timer: float = 0.0
var _hit_cd: Dictionary = {}
var _fx_spin: float = 0.0
var _spin_angle: float = 0.0
var _base_speed: float = 0.0


func use_ability() -> void:
	_spin_timer = spin_time
	_hit_cd.clear()
	if _base_speed == 0.0:
		_base_speed = max_speed
	max_speed = _base_speed * spin_speed_bonus


func flip_over() -> void:
	if _spin_timer > 0.0:
		return
	super.flip_over()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _spin_timer <= 0.0:
		return
	_spin_timer -= delta
	for k: BaseBug in _hit_cd.keys():
		_hit_cd[k] = float(_hit_cd[k]) - delta
	if is_out or _spin_timer <= 0.0:
		_spin_timer = 0.0
		max_speed = _base_speed
		return
	for other in _other_bugs():
		if float(_hit_cd.get(other, 0.0)) > 0.0:
			continue
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		if to_other.length() > body_radius + spin_reach + other.body_radius:
			continue
		# Отскок по касательной, как от волчка: от себя и вбок по направлению вращения.
		var away := to_other.normalized() if to_other.length() > 0.01 else get_facing()
		other.push(away + away.cross(Vector3.UP) * 0.6, spin_impulse)
		_hit_cd[other] = spin_hit_every


# --- Моделька и анимации ---------------------------------------------------------

func build_model(m: BugModel) -> void:
	var red := Color(0.95, 0.22, 0.2)
	var black := Color(0.12, 0.1, 0.16)
	var cream := Color(1.0, 0.96, 0.86)
	m.center_y = 0.4
	var shell := Node3D.new()
	shell.position = Vector3(0, 0.02, -0.12)
	m.body.add_child(shell)
	m.parts["shell"] = shell
	var radii := Vector3(0.34, 0.33, 0.52)
	for side: float in [-1.0, 1.0]:
		m.part(BugModel.ball(1.0), red, Vector3(side * 0.17, 0.05, 0), radii, Vector3(0, side * -3.0, 0), shell, 0.95)
		# Чёрные пятнышки лежат прямо на куполе.
		for sp: Vector2 in [Vector2(0.55, 0.45), Vector2(0.85, -0.25), Vector2(0.4, -0.6), Vector2(1.15, 0.3)]:
			var dir := Vector3(cos(sp.x) * side, sin(sp.x), sp.y).normalized()
			var p := Vector3(side * 0.17, 0.05, 0) + dir * radii * 0.97
			m.part(BugModel.ball(0.075), black, p, Vector3(1, 0.55, 1), Vector3.ZERO, shell, 0.4, 0.0, false)
	m.part(BugModel.ball(0.22), black, Vector3(0, -0.02, 0.36), Vector3(1.25, 0.8, 0.7), Vector3.ZERO, null, 0.5)
	m.head.position = Vector3(0, -0.02, 0.5)
	m.part(BugModel.ball(0.2), black, Vector3.ZERO, Vector3(1.1, 0.95, 0.95), Vector3.ZERO, m.head, 0.6)
	for side: float in [-1.0, 1.0]:
		m.part(BugModel.ball(0.07), cream, Vector3(side * 0.15, 0.02, 0.1), Vector3(1, 0.7, 0.6), Vector3.ZERO, m.head, 0.2)
	m.add_eyes(Vector3(0, 0.07, 0.13), 0.24, 0.11)
	m.add_antennae(Vector3(0, 0.12, 0.08), black, 0.28, 0.07)
	m.add_legs(3, black, 0.26, 0.3, -0.25, -0.12, 0.22, 0.045)


func animate_model(m: BugModel, delta: float) -> void:
	_fx_spin = maxf(_fx_spin - delta, 0.0)
	var shell: Node3D = m.parts["shell"]
	if _fx_spin > 0.0:
		_spin_angle += delta * 22.0
		m.body.rotation.y = _spin_angle
		shell.scale = shell.scale.lerp(Vector3(1.15, 0.9, 0.85), 1.0 - exp(-14.0 * delta))
		for leg in m.legs:
			leg.scale = leg.scale.lerp(Vector3.ONE * 0.2, 1.0 - exp(-14.0 * delta))
		if Engine.get_process_frames() % 4 == 0:
			Fx.burst(m.fx_root(), global_position + Vector3.UP * 0.1, Color(1, 0.9, 0.85, 0.6), 2, 2.5, 0.3, false, 0.5, 0.35)
	else:
		_spin_angle = 0.0
		m.body.rotation.y = lerp_angle(m.body.rotation.y, 0.0, 1.0 - exp(-12.0 * delta))
		shell.scale = shell.scale.lerp(Vector3.ONE, 1.0 - exp(-10.0 * delta))
		for leg in m.legs:
			leg.scale = leg.scale.lerp(Vector3.ONE, 1.0 - exp(-10.0 * delta))


func on_model_fx(m: BugModel, kind: String) -> void:
	if kind.begins_with("move"):
		_move_fx(m, kind)
		return
	if kind != "ability":
		return
	_fx_spin = spin_time
	m.squash(Vector3(1.3, 0.7, 1.3))
	Fx.ring(m.fx_root(), global_position, Color(1, 0.4, 0.35, 0.9), body_radius + spin_reach + 0.4, 0.35)


# --- Основной удар: «удар панцирем» --------------------------------------------------
# Резко раздувает панцирь — отталкивает всех вплотную вокруг себя.

@export_group("Удар панцирем")
@export var bump_reach: float = 0.6
@export var bump_impulse: float = 6.0


func _init() -> void:
	attack_cooldown = 0.55
	attack_swoosh = false


func primary_attack() -> void:
	hit_bugs_in_radius(body_radius + bump_reach, bump_impulse)
	_fx.rpc("move_bump", Vector3.ZERO)


func _move_fx(m: BugModel, _kind: String) -> void:
	var shell: Node3D = m.parts["shell"]
	shell.scale = Vector3.ONE * 1.3
	m.squash(Vector3(1.35, 0.75, 1.35))
	Fx.ring(m.fx_root(), global_position, Color(1, 0.45, 0.4, 0.9), body_radius + bump_reach + 0.3, 0.25)
