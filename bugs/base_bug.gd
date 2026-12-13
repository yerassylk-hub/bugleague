class_name BaseBug
extends RigidBody3D
## Общий класс жука: движение силами, удар импульсом, переворот на спину, оглушение, вылет.
##
## Физику считает только сервер (в игре на одном ПК — этот же компьютер).
## В онлайне клиенты получают позицию и состояние через MultiplayerSynchronizer,
## шлют серверу свой ввод, а анимации моделек проигрывают сами.
## Жук стоит в плоскости XZ (Y — вверх), вид сверху. Вперёд — +Z модели (facing_yaw).

signal knocked_out(player_id: int)
signal flipped(player_id: int)
signal got_up(player_id: int)
signal ability_used(player_id: int)
## Здоровье изменилось (режим PVP). Только на сервере.
signal damaged(player_id: int, hp: float)
## Жук нажал атаку (только сервер) — арены со своими правилами (футбол, плот) ловят это.
signal attacked(bug: BaseBug)

const PLAYER_COLORS: Array[Color] = [
	Color(1.0, 0.33, 0.3), Color(0.25, 0.6, 1.0), Color(0.35, 0.9, 0.35), Color(1.0, 0.78, 0.15),
]

@export_range(1, 4) var player_id: int = 1
@export var body_radius: float = 0.6

@export_group("Движение")
@export var move_force: float = 30.0
@export var max_speed: float = 6.0
@export var turn_speed: float = 14.0

@export_group("Атака")
## Базовый импульс удара.
@export var attack_impulse: float = 7.0
## Удар на бегу сильнее: добавляется эта доля собственного импульса жука.
@export var momentum_transfer: float = 0.5
## Дальность удара (от края до края тел).
@export var attack_range: float = 0.9
@export_range(10.0, 360.0) var attack_arc_deg: float = 110.0
@export var attack_cooldown: float = 0.45
## Отдача при попадании (доля от импульса удара).
@export var attack_recoil: float = 0.25

@export_group("Переворот")
## Если импульс / масса больше этого — жук переворачивается на спину.
@export var flip_speed_threshold: float = 9.0
## Сколько лежит на спине при массе reference_mass. Тяжёлые лежат дольше.
@export var get_up_time: float = 1.6
@export var reference_mass: float = 1.0
## На сколько секунд быстрее встаёт за каждое нажатие атаки.
@export var mash_bonus: float = 0.12
## Торможение на спине: жук скользит по панцирю, но не улетает через всю арену от одного удара.
@export var flipped_linear_damp: float = 2.5
## Сколько секунд после того, как встал, жука нельзя снова перевернуть
## (иначе соперник переворачивает его раз за разом, и он не успевает ничего сделать).
@export var get_up_grace: float = 0.6

@export_group("Суперсила")
@export var ability_cooldown: float = 4.0

@export_group("Здоровье (режим PVP)")
## 0 — считается от массы: 80 + 40 × масса (тяжёлые живучее).
@export var max_hp: float = 0.0
## Сколько HP отнимает единица импульса толчка.
@export var damage_per_impulse: float = 0.75
## Во сколько раз сильнее отлетают от ударов в PVP (там бой быстрее, чем в CLASSIC).
@export var pvp_knockback: float = 1.2
## Удар по перевёрнутому жуку больнее.
@export var flipped_damage_mult: float = 1.4

@export_group("Снаряд (если жук стреляет)")
@export var shot_color: Color = Color(1, 0.95, 0.5)
@export var shot_radius: float = 0.25

# Синхронизируются по сети:
var is_flipped: bool = false
var facing_yaw: float = 0.0
var sync_velocity: Vector3 = Vector3.ZERO
var hp: float = 100.0
## Сколько силы ударов жук получил за раунд (только сервер). В CLASSIC по таймеру побеждает тот, кого били меньше.
var hits_taken: float = 0.0
## Усиления от бонусов на арене (секунд осталось). Синхронизируются для эффектов.
var speed_boost: float = 0.0
var power_boost: float = 0.0

var is_out: bool = false
## Какой компьютер управляет жуком (в онлайне). 1 — хост.
var peer_id: int = 1
var controls_enabled: bool = true
## Режим «по краю» (плот на кувшинке): >0 — жук ходит только по окружности этого радиуса вокруг rim_center,
## смотрит в центр, атака — только сигнал attacked (без ударов), суперсилы нет. Ставит арена (сервер).
var rim_radius: float = 0.0
var rim_center: Vector3 = Vector3.ZERO
## Витрина в меню: без физики, ввода и сети.
var showcase: bool = false
## Скорость для анимации лапок у «призрака» в повторе (там физики нет).
var replay_velocity: Vector3 = Vector3.ZERO
var _teleport_to: Variant = null
var model: BugModel
## Рисовать ли стандартный «взмах» при атаке (стрелкам и рывкам он не нужен).
var attack_swoosh: bool = true

var _prev_attack: bool = false
var _prev_ability: bool = false
var _attack_timer: float = 0.0
var _ability_timer: float = 0.0
var _flip_timer: float = 0.0
var _stun_timer: float = 0.0
var _grace_timer: float = 0.0
var _normal_linear_damp: float = 0.0
## Летящие снаряды (на сервере): {pos, dir, left, speed, impulse, stun}
var _shots: Array[Dictionary] = []
## Визуал снарядов (на всех компьютерах).
var _shot_fx: Array[Node3D] = []


func _enter_tree() -> void:
	if showcase or has_node("Sync"):
		return
	var sync := MultiplayerSynchronizer.new()
	sync.name = "Sync"
	var cfg := SceneReplicationConfig.new()
	for prop: String in [":position", ":facing_yaw", ":is_flipped", ":sync_velocity", ":hp", ":speed_boost", ":power_boost"]:
		var path := NodePath(prop)
		cfg.add_property(path)
		cfg.property_set_spawn(path, true)
		cfg.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	sync.replication_config = cfg
	add_child(sync)


func _ready() -> void:
	gravity_scale = 0.0
	axis_lock_linear_y = true
	axis_lock_angular_x = true
	axis_lock_angular_y = true
	axis_lock_angular_z = true
	_normal_linear_damp = linear_damp
	if max_hp <= 0.0:
		max_hp = roundf(80.0 + 40.0 * mass)
	hp = max_hp
	model = BugModel.new()
	model.bug = self
	add_child(model)
	build_model(model)
	model.finish()
	if showcase or not multiplayer.is_server():
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
	if not showcase:
		add_to_group("bugs")
		model.play("spawn")


func _physics_process(delta: float) -> void:
	if showcase:
		return
	if not multiplayer.is_server():
		return  # клиент: ввод отправляет GameManager, позицию присылает сервер

	sync_velocity = linear_velocity
	speed_boost = maxf(speed_boost - delta, 0.0)
	power_boost = maxf(power_boost - delta, 0.0)
	_update_shots(delta)
	_attack_timer = maxf(_attack_timer - delta, 0.0)
	_ability_timer = maxf(_ability_timer - delta, 0.0)
	_stun_timer = maxf(_stun_timer - delta, 0.0)
	_grace_timer = maxf(_grace_timer - delta, 0.0)
	if is_out:
		return

	var inp := _gather_input()
	var dir: Vector2 = inp["dir"]
	var attack: bool = inp["attack"]
	var ability: bool = inp["ability"]
	var attack_pressed := attack and not _prev_attack
	var ability_pressed := ability and not _prev_ability
	_prev_attack = attack
	_prev_ability = ability

	if is_flipped:
		_flip_timer -= delta
		if attack_pressed or ability_pressed:
			_flip_timer -= mash_bonus
		if _flip_timer <= 0.0:
			_get_up()
		return
	if _stun_timer > 0.0:
		return
	if rim_radius > 0.0:
		_rim_move(dir, attack_pressed, delta)
		return

	if dir != Vector2.ZERO:
		var d3 := Vector3(dir.x, 0.0, dir.y)
		# Ограничиваем только разгон своими силами; от ударов жук может лететь быстрее.
		var boost := 1.45 if speed_boost > 0.0 else 1.0
		if linear_velocity.dot(d3.normalized()) < max_speed * boost:
			apply_central_force(d3 * move_force * boost)
		facing_yaw = lerp_angle(facing_yaw, atan2(d3.x, d3.z), 1.0 - exp(-turn_speed * delta))

	if attack_pressed:
		_try_attack()
	if ability_pressed and _ability_timer <= 0.0:
		_ability_timer = ability_cooldown
		_fx.rpc("ability", Vector3.ZERO)
		use_ability()
		ability_used.emit(player_id)


# --- Контракт ---------------------------------------------------------------

## Получить толчок. force — импульс; сильный толчок переворачивает жука. Только на сервере.
func push(direction: Vector3, force: float) -> void:
	direction.y = 0.0
	if is_out or direction.length_squared() < 0.0001:
		return
	var was_flipped := is_flipped
	var dmg_force := force
	if GameManager.uses_hp():
		force *= pvp_knockback
	apply_central_impulse(direction.normalized() * force)
	_fx.rpc("hit", direction)
	if not is_flipped and force / mass >= flip_speed_threshold:
		flip_over()
	hits_taken += force
	if GameManager.uses_hp():
		take_damage(dmg_force * damage_per_impulse * (flipped_damage_mult if was_flipped else 1.0))


## Мгновенно перенести жука (только сервер): разводка после гола и т. п. Скорость обнуляется.
func teleport(pos: Vector3) -> void:
	_teleport_to = pos


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _teleport_to != null:
		var t := state.transform
		t.origin = _teleport_to
		state.transform = t
		state.linear_velocity = Vector3.ZERO
		facing_yaw = atan2(-t.origin.x, -t.origin.z)
		_teleport_to = null


## Отнять здоровье (режим PVP, только на сервере). На нуле — жук вылетает со звёздочками.
func take_damage(amount: float) -> void:
	if is_out or amount <= 0.0 or not GameManager.uses_hp():
		return
	hp = maxf(hp - amount, 0.0)
	_fx.rpc("dmg", Vector3(amount, 0, 0))
	damaged.emit(player_id, hp)
	if hp <= 0.0:
		knock_out()


func heal(amount: float) -> void:
	if is_out:
		return
	hp = minf(hp + amount, max_hp)
	damaged.emit(player_id, hp)


## Бонус с арены (только на сервере): "heal", "speed", "power", "super".
func apply_powerup(kind: String) -> void:
	match kind:
		"heal":
			heal(35.0)
		"speed":
			speed_boost = 6.0
		"power":
			power_boost = 6.0
		"super":
			_ability_timer = 0.0
	_fx.rpc("powerup_" + kind, Vector3.ZERO)


## Сила своих ударов (бонус POWER — в полтора раза сильнее).
func power_mult() -> float:
	return 1.5 if power_boost > 0.0 else 1.0


## Перевернуть на спину. Встаёт сам через get_up_time × (масса / reference_mass).
func flip_over() -> void:
	if is_flipped or is_out or _grace_timer > 0.0:
		return
	is_flipped = true
	_flip_timer = get_up_time * mass / reference_mass
	linear_damp = flipped_linear_damp
	flipped.emit(player_id)


## Оглушить: несколько секунд жук не слушается управления.
func stun(time: float) -> void:
	if is_out:
		return
	_stun_timer = maxf(_stun_timer, time)
	_fx.rpc("stun", Vector3(time, 0, 0))


## Суперсила (логика на сервере). Переопределяется в каждом жуке.
func use_ability() -> void:
	pass


## Жук вылетел за арену: плюх в воду и улетает со звёздочками. Вызывает арена (на сервере).
func knock_out() -> void:
	if is_out or is_queued_for_deletion() or model == null or not model.is_inside_tree():
		return
	is_out = true
	is_flipped = false
	_fx.rpc("ko", linear_velocity)
	set_deferred("freeze", true)
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	knocked_out.emit(player_id)
	get_tree().create_timer(1.5, false).timeout.connect(queue_free)


## Основной удар (кнопка атаки). У каждого жука свой — переопределите. Только на сервере.
## По умолчанию — взмах перед собой.
func primary_attack() -> void:
	var facing := get_facing()
	var run_bonus := maxf(linear_velocity.dot(facing), 0.0) * mass * momentum_transfer
	var impulse := attack_impulse + run_bonus
	var hit := hit_bugs_in_front(attack_range, attack_arc_deg, impulse)
	if not hit.is_empty():
		apply_central_impulse(-facing * impulse * attack_recoil)


## Выстрелить снарядом вперёд (только на сервере). Визуал рисуется у всех.
func shoot(speed: float, max_range: float, impulse: float, stun_time: float = 0.0) -> void:
	var dir := get_facing()
	_shots.append({"pos": global_position + dir * (body_radius + 0.1), "dir": dir, "left": max_range,
		"speed": speed, "impulse": impulse * power_mult(), "stun": stun_time})
	_fx.rpc("shot", dir * speed)


func _update_shots(delta: float) -> void:
	var i := 0
	while i < _shots.size():
		var s := _shots[i]
		var step: float = s["speed"] * delta
		s["pos"] += s["dir"] * step
		s["left"] -= step
		var done: bool = s["left"] <= 0.0
		if not done:
			for other in _other_bugs():
				var p: Vector3 = s["pos"]
				if Vector2(other.global_position.x - p.x, other.global_position.z - p.z).length() < other.body_radius + shot_radius:
					other.push(s["dir"], s["impulse"])
					if s["stun"] > 0.0:
						other.stun(s["stun"])
					done = true
					break
		if done:
			_shots.remove_at(i)
			_fx.rpc("shot_end", s["pos"])
		else:
			i += 1


## Визуал снаряда (на всех компьютерах): светящийся шарик летит вперёд.
func _spawn_shot_fx(velocity: Vector3) -> void:
	var root := model.fx_root() if model != null else null
	if root == null:
		return
	var orb := MeshInstance3D.new()
	orb.mesh = BugModel.ball(shot_radius)
	orb.material_override = BugModel.toon_material(shot_color, 0.3, 2.0)
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(orb)
	orb.global_position = global_position + velocity.normalized() * (body_radius + 0.1) + Vector3.UP * 0.45
	_shot_fx.append(orb)
	var life := 8.0 / maxf(velocity.length(), 0.1)
	var tw := orb.create_tween()
	tw.tween_property(orb, "global_position", orb.global_position + velocity * life, life)
	tw.tween_callback(func() -> void:
		_shot_fx.erase(orb)
		orb.queue_free())


func _end_shot_fx(pos: Vector3) -> void:
	if _shot_fx.is_empty():
		return
	var orb: Node3D = _shot_fx.pop_front()
	if is_instance_valid(orb):
		Fx.burst(orb.get_parent(), Vector3(pos.x, orb.global_position.y, pos.z), shot_color, 10, 4.0, 0.3, true, 0.0, 0.4)
		orb.queue_free()


# --- Для моделек (переопределяются в жуках) ---------------------------------

## Собрать 3D-модельку из фигур (см. BugModel.part, add_eyes, add_legs...).
func build_model(_m: BugModel) -> void:
	pass


## Каждый кадр, на всех компьютерах: свои анимации (крылья, свечение...).
func animate_model(_m: BugModel, _delta: float) -> void:
	pass


## Разовое событие на всех компьютерах: "attack", "hit", "ability", "stun", "ko", "land"...
func on_model_fx(_m: BugModel, _kind: String) -> void:
	pass


# --- Помощники ----------------------------------------------------------------

func player_color() -> Color:
	return PLAYER_COLORS[(player_id - 1) % PLAYER_COLORS.size()]


func get_visual_velocity() -> Vector3:
	return replay_velocity if showcase else sync_velocity


## Куда смотрит жук (единичный вектор в плоскости XZ).
func get_facing() -> Vector3:
	return Vector3(sin(facing_yaw), 0.0, cos(facing_yaw))


## Толкнуть всех жуков в секторе перед собой. Возвращает задетых жуков.
func hit_bugs_in_front(reach: float, arc_deg: float, impulse: float) -> Array[BaseBug]:
	var hit: Array[BaseBug] = []
	var facing := get_facing()
	for other in _other_bugs():
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		if to_other.length() > body_radius + reach + other.body_radius:
			continue
		if facing.angle_to(to_other) > deg_to_rad(arc_deg) * 0.5:
			continue
		other.push(to_other, impulse * power_mult())
		hit.append(other)
	return hit


## Толкнуть всех жуков вокруг (от себя). Возвращает задетых.
func hit_bugs_in_radius(radius: float, impulse: float) -> Array[BaseBug]:
	var hit: Array[BaseBug] = []
	for other in _other_bugs():
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		if to_other.length() > radius + other.body_radius:
			continue
		other.push(to_other if to_other.length() > 0.01 else get_facing(), impulse * power_mult())
		hit.append(other)
	return hit


func _other_bugs() -> Array[BaseBug]:
	var result: Array[BaseBug] = []
	for node: Node in get_tree().get_nodes_in_group("bugs"):
		var other := node as BaseBug
		if other != null and other != self and not other.is_out:
			result.append(other)
	return result


# --- Внутреннее -------------------------------------------------------------

func _act(action: String) -> String:
	return "p%d_%s" % [player_id, action]


func _gather_input() -> Dictionary:
	var none := {"dir": Vector2.ZERO, "attack": false, "ability": false}
	if not controls_enabled:
		return none
	if GameManager.demo_mode:
		return _demo_input()
	if not GameManager.online and GameManager.is_bot(player_id):
		return _bot_input()
	if GameManager.online:
		if peer_id == multiplayer.get_unique_id():
			return GameManager.read_local_input()
		return GameManager.remote_input(peer_id)
	return {
		"dir": Input.get_vector(_act("left"), _act("right"), _act("up"), _act("down")),
		"attack": Input.is_action_pressed(_act("attack")),
		"ability": Input.is_action_pressed(_act("ability")),
	}


## Демо-режим (--demo): жуки сами бегут к ближайшему сопернику и дерутся.
func _demo_input() -> Dictionary:
	var target: BaseBug = null
	var best := INF
	for other in _other_bugs():
		var d := global_position.distance_to(other.global_position)
		if d < best:
			best = d
			target = other
	if rim_radius > 0.0:
		var tt := Time.get_ticks_msec() / 1000.0 + player_id * 1.7
		return {"dir": Vector2(sin(tt * 0.6), cos(tt * 0.45)), "attack": fmod(tt, 0.9) < 0.1, "ability": false}
	if target == null:
		return {"dir": Vector2.ZERO, "attack": false, "ability": false}
	var to := target.global_position - global_position
	var t := Time.get_ticks_msec() / 1000.0 + player_id * 0.37
	return {
		"dir": Vector2(to.x, to.z).normalized(),
		"attack": best < 2.2 and fmod(t, 0.5) < 0.1,
		"ability": fmod(t, 3.0) < 0.05,
	}


## Бот (игра на одном ПК, слот BOT): гонится за ближайшим, бережётся края, суперсилу жмёт к месту.
## В BUG BALL бот идёт за мяч и толкает его к чужим воротам.
var _bot_think: float = 0.0
var _bot_dir: Vector2 = Vector2.ZERO
var _bot_ab_wait: float = 1.0
var _bot_rng: RandomNumberGenerator


func _bot_input() -> Dictionary:
	if _bot_rng == null:
		_bot_rng = RandomNumberGenerator.new()
		_bot_rng.randomize()
	var none := {"dir": Vector2.ZERO, "attack": false, "ability": false}
	var dt := get_physics_process_delta_time()
	if is_flipped:
		return {"dir": Vector2.ZERO, "attack": _bot_rng.randf() < 0.2, "ability": false}
	if rim_radius > 0.0:
		return _demo_input()
	var arena := get_tree().get_first_node_in_group("arena")
	if arena == null:
		return none
	var pos := global_position
	var target: BaseBug = null
	var best := INF
	for other in _other_bugs():
		var d := pos.distance_to(other.global_position)
		if d < best:
			best = d
			target = other
	var to := (target.global_position - pos) if target != null else Vector3.ZERO
	to.y = 0.0
	_bot_think -= dt
	_bot_ab_wait -= dt
	if _bot_think <= 0.0:
		_bot_think = _bot_rng.randf_range(0.12, 0.3)
		var want := Vector2(to.x, to.z).normalized()
		var ball = arena.get("ball")
		if GameManager.mode == "soccer" and ball is Node3D:
			# Встать за мячом со стороны своих ворот и толкать его к чужим.
			var goal_x := 9.0 if (player_id - 1) % 2 == 0 else -9.0
			var bp: Vector3 = (ball as Node3D).global_position
			var behind := bp + Vector3(-signf(goal_x) * 0.9, 0, 0)
			var aim := behind if (pos.x - bp.x) * signf(goal_x) > -0.3 else bp
			want = Vector2(aim.x - pos.x, aim.z - pos.z).normalized()
		# Впереди пустота — сворачиваем к центру (на гонке — вбок, где есть пол).
		var bad: bool = not arena.is_on_floor(pos + linear_velocity * 0.35)
		for dd: float in [0.5, 1.0, 1.5]:
			if not arena.is_on_floor(pos + Vector3(want.x, 0, want.y) * dd):
				bad = true
		if bad:
			want = (Vector2(-pos.x, -pos.z).normalized() * 1.5 + want * 0.3).normalized()
		_bot_dir = want.rotated(_bot_rng.randf_range(-0.35, 0.35))
	for tt: float in [0.1, 0.25]:
		if not arena.is_on_floor(pos + linear_velocity * tt + Vector3(_bot_dir.x, 0, _bot_dir.y) * 0.3):
			_bot_dir = Vector2(-pos.x, -pos.z).normalized()
			_bot_think = 0.25
			break
	var attack := false
	var ability := false
	if target != null:
		var ang := get_facing().angle_to(to) if to.length() > 0.01 else 0.0
		var reach := body_radius + attack_range + target.body_radius
		attack = best <= reach and ang < deg_to_rad(attack_arc_deg) * 0.5 and _bot_rng.randf() < 0.35
		if _bot_ab_wait <= 0.0 and _ability_timer <= 0.0:
			ability = best < 3.0 and ang < 0.6
			if ability:
				_bot_ab_wait = _bot_rng.randf_range(0.8, 2.5)
	return {"dir": _bot_dir, "attack": attack, "ability": ability}


## Беспомощен ли жук (на спине или оглушён) — такого легче столкнуть с арены.
func is_helpless() -> bool:
	return is_flipped or _stun_timer > 0.0


## Движение только по окружности: касательная часть ввода двигает, радиальная гасится пружиной.
func _rim_move(dir: Vector2, attack_pressed: bool, delta: float) -> void:
	var rel := global_position - rim_center
	rel.y = 0.0
	var out := rel.normalized() if rel.length() > 0.01 else Vector3.FORWARD
	var tangent := Vector3(-out.z, 0.0, out.x)
	var d3 := Vector3(dir.x, 0.0, dir.y)
	var along := d3.dot(tangent)
	var v_along := linear_velocity.dot(tangent)
	if absf(along) > 0.1 and v_along * signf(along) < max_speed * 0.8:
		apply_central_force(tangent * signf(along) * move_force)
	var radial_err := rel.length() - rim_radius
	var v_rad := linear_velocity.dot(out)
	apply_central_force(-out * (radial_err * 60.0 + v_rad * 12.0) * mass)
	facing_yaw = lerp_angle(facing_yaw, atan2(-out.x, -out.z), 1.0 - exp(-12.0 * delta))
	if attack_pressed and _attack_timer <= 0.0:
		_attack_timer = attack_cooldown
		attacked.emit(self)


func _try_attack() -> void:
	if _attack_timer > 0.0:
		return
	_attack_timer = attack_cooldown
	_fx.rpc("attack", Vector3.ZERO)
	primary_attack()
	attacked.emit(self)


func _get_up() -> void:
	is_flipped = false
	linear_damp = _normal_linear_damp
	_grace_timer = get_up_grace
	got_up.emit(player_id)


## Сервер → все: проиграть анимацию события.
@rpc("authority", "call_local", "reliable")
func _fx(kind: String, v: Vector3) -> void:
	match kind:
		"shot":
			_spawn_shot_fx(v)
			Sound.bug_fx(self, "shot")
			return
		"shot_end":
			_end_shot_fx(v)
			return
	if model != null:
		model.play(kind, v)
