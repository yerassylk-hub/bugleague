extends BaseBug
## Стрекоза: лёгкая и вёрткая, всё время зависает на крыльях.
## Суперсила — «порыв ветра»: мощный взмах сдувает всех жуков в конусе перед собой.
## Сила порыва падает с расстоянием, и одинаковый порыв разгоняет лёгких жуков сильнее
## тяжёлых (скорость = импульс / масса): муравья и богомола вблизи переворачивает, носорога лишь сдвигает.
## Отдача отбрасывает саму стрекозу назад, поэтому дуть, стоя спиной к краю, опасно.

@export_group("Порыв ветра")
## Импульс порыва вплотную к стрекозе.
@export var gust_impulse: float = 8.0
## Дальность порыва (от края до края тел).
@export var gust_range: float = 3.6
@export_range(10.0, 180.0) var gust_arc_deg: float = 70.0
## Какая доля импульса остаётся на максимальной дальности.
@export_range(0.0, 1.0) var gust_falloff: float = 0.45
## Отдача назад (импульс).
@export var gust_recoil: float = 3.5

var _t: float = 0.0
var _gust_anim: float = 0.0


func use_ability() -> void:
	var facing := get_facing()
	for other in _other_bugs():
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		var dist := to_other.length() - body_radius - other.body_radius
		if dist > gust_range:
			continue
		if to_other.length() > 0.01 and facing.angle_to(to_other) > deg_to_rad(gust_arc_deg) * 0.5:
			continue
		var k := 1.0 - clampf(dist / gust_range, 0.0, 1.0) * (1.0 - gust_falloff)
		# Ветер дует вдоль взгляда стрекозы, с небольшим разлётом в стороны.
		var dir := (facing * 2.0 + to_other.normalized()).normalized() if to_other.length() > 0.01 else facing
		other.push(dir, gust_impulse * k)
	apply_central_impulse(-facing * gust_recoil)


# --- Моделька и анимации ---------------------------------------------------------

func build_model(m: BugModel) -> void:
	var teal := Color(0.15, 0.72, 0.85)
	var deep := Color(0.1, 0.42, 0.7)
	var accent := Color(0.55, 0.95, 0.85)
	m.center_y = 0.5
	# Длинное брюшко из сегментов, сужается к хвосту.
	for i in 5:
		var z := -0.22 - i * 0.2
		var s := 1.0 - i * 0.12
		var c := teal if i % 2 == 0 else deep
		m.part(BugModel.ball(0.13), c, Vector3(0, 0.02 + i * 0.015, z), Vector3(s, s, 1.35), Vector3.ZERO, null, 0.6)
	m.part(BugModel.cone(0.05, 0.14, 0.0), accent, Vector3(0, 0.1, -1.24), Vector3.ONE, Vector3(-90, 0, 0), null, 0.6)
	# Грудь.
	m.part(BugModel.ball(0.22), teal, Vector3(0, 0.05, 0.08), Vector3(1.0, 0.9, 1.25), Vector3.ZERO, null, 0.7)
	m.part(BugModel.ball(0.12), accent, Vector3(0, 0.2, 0.08), Vector3(0.9, 0.4, 1.4), Vector3.ZERO, null, 0.3, 0.3)
	# Голова: огромные фасеточные глаза — главная фишка стрекозы.
	m.head.position = Vector3(0, 0.08, 0.36)
	m.part(BugModel.ball(0.15), deep, Vector3.ZERO, Vector3(1.1, 0.9, 0.9), Vector3.ZERO, m.head, 0.5)
	m.add_eyes(Vector3(0, 0.05, 0.06), 0.3, 0.15, null, Color(0.05, 0.2, 0.35))
	m.part(BugModel.ball(0.05), Color(0.12, 0.1, 0.14), Vector3(0, -0.07, 0.13), Vector3.ONE, Vector3.ZERO, m.head)
	# Две пары длинных прозрачных крыльев.
	var wing_c := Color(0.8, 0.97, 1.0, 0.4)
	for side: float in [-1.0, 1.0]:
		m.add_wing(Vector3(side * 0.12, 0.26, 0.22), side, Vector3(1.15, 0.04, 0.32), wing_c)
		m.add_wing(Vector3(side * 0.12, 0.24, 0.02), side, Vector3(1.05, 0.04, 0.3), wing_c)
	m.add_legs(3, deep, 0.24, 0.16, 0.0, -0.12, 0.1, 0.03)


func animate_model(m: BugModel, delta: float) -> void:
	_t += delta
	_gust_anim = maxf(_gust_anim - delta, 0.0)
	if is_flipped:
		m.flutter(20.0, 0.25, 0.0)
	elif _gust_anim > 0.0:
		m.flutter(70.0, 1.1, -0.2)
	else:
		m.flutter(55.0, 0.45, 0.05)
	# Зависание: стрекоза покачивается в воздухе.
	m.body.position.y += sin(_t * 4.0) * 0.04


func on_model_fx(m: BugModel, kind: String) -> void:
	if kind.begins_with("move"):
		_move_fx(m, kind)
		return
	if kind != "ability":
		return
	_gust_anim = 0.35
	m.squash(Vector3(1.25, 0.8, 0.85))
	var root := m.fx_root()
	var facing := get_facing()
	var start := global_position + Vector3.UP * 0.35
	# Струи ветра, летящие вперёд конусом.
	for i in 9:
		var spread := deg_to_rad(lerpf(-gust_arc_deg * 0.5, gust_arc_deg * 0.5, i / 8.0))
		_wind_streak(root, start, facing.rotated(Vector3.UP, spread), 0.04 * (i % 3))
	# Пыль, сдуваемая с земли.
	for j in 3:
		var p := global_position + facing * (1.0 + j * 1.1)
		Fx.burst(root, p, Color(0.95, 0.95, 0.85, 0.7), 6, 2.5, 0.35, false, 0.5, 0.45)
	Fx.shake(m, 0.15)


func _wind_streak(root: Node, from: Vector3, dir: Vector3, delay: float) -> void:
	if root == null:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = BugModel.capsule(0.035, 0.7)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0.9, 1.0, 1.0, 0.0)
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	mi.global_position = from
	# Капсула вытянута по Y — кладём её вдоль направления ветра.
	mi.look_at(from + dir, Vector3.UP)
	mi.rotate_object_local(Vector3.RIGHT, -PI * 0.5)
	var reach := body_radius + gust_range
	var tw := mi.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(sm, "albedo_color:a", 0.8, 0.05)
	tw.parallel().tween_property(mi, "global_position", from + dir * reach, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(sm, "albedo_color:a", 0.0, 0.35).set_delay(0.12)
	tw.tween_callback(mi.queue_free)


# --- Основной удар: «рывок-разрез» ---------------------------------------------------
# Короткий рывок вперёд сквозь соперников: всех, кого пролетела, режет крыльями вбок.

@export_group("Рывок-разрез")
@export var dash_impulse: float = 7.5
@export var dash_time: float = 0.25
@export var slice_impulse: float = 5.0

var _dash: float = 0.0
var _sliced: Array[BaseBug] = []


func _init() -> void:
	attack_cooldown = 0.8
	attack_swoosh = false


func primary_attack() -> void:
	_dash = dash_time
	_sliced.clear()
	apply_central_impulse(get_facing() * dash_impulse)
	_fx.rpc("move_dash", Vector3.ZERO)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _dash <= 0.0:
		return
	_dash -= delta
	for other in _other_bugs():
		if _sliced.has(other):
			continue
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		if to_other.length() < body_radius + other.body_radius + 0.35:
			_sliced.append(other)
			add_collision_exception_with(other)
			var side := to_other.normalized() if to_other.length() > 0.01 else get_facing()
			other.push(side, slice_impulse * power_mult())
	if _dash <= 0.0:
		for other in _sliced:
			if is_instance_valid(other):
				remove_collision_exception_with(other)


func _move_fx(m: BugModel, _kind: String) -> void:
	_gust_anim = 0.25
	m.squash(Vector3(0.8, 0.9, 1.4))
	var root := m.fx_root()
	for i in 3:
		_wind_streak(root, global_position + Vector3.UP * 0.4 + get_facing().cross(Vector3.UP) * (i - 1) * 0.3, get_facing(), i * 0.03)
