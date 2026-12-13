extends BaseBug
## Жук-бомбардир: лёгкий и юркий, с «реактивным» брюшком.
## Суперсила — «пар»: выпускает назад горячее облако пара. Всех позади сдувает и ненадолго
## оглушает, а сам бомбардир, как ракета, летит вперёд — и удар носом получается сильнее.

@export_group("Пар")
@export var blast_range: float = 3.0
@export_range(10.0, 360.0) var blast_arc_deg: float = 360.0
@export var blast_impulse: float = 9.0
@export var blast_stun: float = 0.5
## Рывок вперёд от выхлопа.
@export var rocket_impulse: float = 10.0

var _rocket: float = 0.0


func use_ability() -> void:
	var back := -get_facing()
	for other in _other_bugs():
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		var dist := to_other.length() - body_radius - other.body_radius
		if dist > blast_range or (to_other.length() > 0.01 and back.angle_to(to_other) > deg_to_rad(blast_arc_deg) * 0.5):
			continue
		var k := 1.0 - 0.5 * clampf(dist / blast_range, 0.0, 1.0)
		other.push(to_other.normalized() if to_other.length() > 0.01 else back, blast_impulse * k)
		other.stun(blast_stun)
	apply_central_impulse(-back * rocket_impulse)


# --- Моделька и анимации ---------------------------------------------------------

func build_model(m: BugModel) -> void:
	var shell := Color(0.14, 0.36, 0.55)
	var orange := Color(1.0, 0.55, 0.2)
	var dark := Color(0.12, 0.14, 0.22)
	m.center_y = 0.45
	for side: float in [-1.0, 1.0]:
		m.part(BugModel.ball(0.3), shell, Vector3(side * 0.14, 0.06, -0.22), Vector3(0.85, 0.75, 1.45), Vector3(0, side * -4.0, 0), null, 1.0)
		# Светлая полоска-блик вдоль надкрылья.
		m.part(BugModel.capsule(0.03, 0.5), Color(0.45, 0.85, 0.95), Vector3(side * 0.17, 0.28, -0.2), Vector3.ONE, Vector3(90, 0, 0), null, 0.6, 0.3, false)
	# «Сопло» на кончике брюшка.
	var nozzle := Node3D.new()
	nozzle.position = Vector3(0, 0.02, -0.66)
	m.body.add_child(nozzle)
	m.part(BugModel.cone(0.1, 0.16, 0.13), orange, Vector3.ZERO, Vector3.ONE, Vector3(-90, 0, 0), nozzle, 0.6)
	m.part(BugModel.ball(0.08), Color(1, 0.85, 0.5), Vector3(0, 0, -0.07), Vector3(1, 1, 0.4), Vector3.ZERO, nozzle, 0.2, 0.6, false)
	m.parts["nozzle"] = nozzle
	m.part(BugModel.ball(0.2), orange, Vector3(0, 0.02, 0.2), Vector3(1.2, 0.8, 0.8), Vector3.ZERO, null, 0.7)
	m.head.position = Vector3(0, 0.0, 0.4)
	m.part(BugModel.ball(0.19), orange, Vector3.ZERO, Vector3(1.05, 0.9, 1.0), Vector3.ZERO, m.head, 0.7)
	m.add_eyes(Vector3(0, 0.07, 0.12), 0.26, 0.1)
	m.add_antennae(Vector3(0, 0.12, 0.08), dark, 0.36, 0.08, null, orange)
	m.add_legs(3, dark, 0.3, 0.2, -0.25, -0.08, 0.2, 0.04)


func animate_model(m: BugModel, delta: float) -> void:
	_rocket = maxf(_rocket - delta, 0.0)
	var nozzle: Node3D = m.parts["nozzle"]
	nozzle.scale = Vector3.ONE * (1.0 + _rocket * 1.2)
	if _rocket > 0.15 and Engine.get_process_frames() % 2 == 0:
		var tail := global_position - get_facing() * 0.7 + Vector3.UP * 0.35
		Fx.burst(m.fx_root(), tail, Color(1, 0.75, 0.4, 0.8), 2, 1.5, 0.3, false, -0.5, 0.35)


func on_model_fx(m: BugModel, kind: String) -> void:
	if kind.begins_with("move"):
		_move_fx(m, kind)
		return
	if kind != "ability":
		return
	_rocket = 0.5
	m.squash(Vector3(0.8, 0.9, 1.4))
	var back := -get_facing()
	var root := m.fx_root()
	# Облако пара, расходящееся кольцом (или конусом назад, если blast_arc_deg меньше).
	for i in 8:
		var spread := deg_to_rad(blast_arc_deg) * (float(i) / 8.0 - 0.5 + 0.0625)
		var dir := back.rotated(Vector3.UP, spread)
		Fx.burst(root, global_position + dir * (0.9 + i % 2 * 0.5) + Vector3.UP * 0.4, Color(1, 0.97, 0.92, 0.85), 8, 3.0, 0.5, false, -1.0, 0.9)
	Fx.burst(root, global_position + back * 0.7 + Vector3.UP * 0.4, Color(1, 0.6, 0.25), 10, 5.0, 0.3, true, 0.0, 0.5)
	Fx.shake(m, 0.25)


# --- Основной удар: «горячие брызги» -------------------------------------------------
# Короткий конус горячего пара вперёд: слабо толкает, но обжигает (доп. урон в PVP).

@export_group("Горячие брызги")
@export var spray_range: float = 2.3
@export_range(10.0, 180.0) var spray_arc_deg: float = 70.0
@export var spray_impulse: float = 5.5
@export var spray_extra_damage: float = 1.0


func _init() -> void:
	attack_cooldown = 0.6
	attack_range = 1.6
	attack_swoosh = false


func primary_attack() -> void:
	_fx.rpc("move_spray", Vector3.ZERO)
	for other in hit_bugs_in_front(spray_range, spray_arc_deg, spray_impulse):
		other.take_damage(spray_extra_damage * power_mult())


func _move_fx(m: BugModel, _kind: String) -> void:
	var f := get_facing()
	for i in 3:
		var dir := f.rotated(Vector3.UP, deg_to_rad((i - 1) * spray_arc_deg * 0.3))
		Fx.burst(m.fx_root(), global_position + dir * (0.9 + i % 2 * 0.5) + Vector3.UP * 0.4, Color(1, 0.95, 0.88, 0.8), 6, 2.5, 0.35, false, -1.0, 0.6)
