class_name BaseBug
extends RigidBody2D
## Общий класс всех жуков: движение, атака-толчок, переворот на спину, вылет.
## Конкретный жук наследуется (extends BaseBug) и переопределяет use_ability().
## Жук смотрит вдоль локальной оси +X.

signal knocked_out(player_id: int)
signal flipped(player_id: int)
signal got_up(player_id: int)
signal ability_used(player_id: int)

const PLAYER_COLORS: Array[Color] = [
	Color(0.35, 0.65, 1.0),  # игрок 1 — голубой
	Color(1.0, 0.45, 0.4),   # игрок 2 — красный
	Color(0.5, 0.9, 0.4),    # игрок 3 — зелёный
	Color(1.0, 0.85, 0.3),   # игрок 4 — жёлтый
]

## Номер игрока 1–4, по нему читается ввод (действия pN_*).
@export_range(1, 4) var player_id: int = 1
@export var shell_color: Color = Color(0.85, 0.25, 0.2)
## Радиус для отрисовки и дальности атаки. Сделайте равным радиусу CollisionShape2D.
@export var body_radius: float = 32.0

@export_group("Движение")
@export var move_force: float = 3000.0
@export var max_speed: float = 380.0
@export var turn_speed: float = 12.0

@export_group("Атака")
## Базовый импульс удара (стоя на месте).
@export var attack_impulse: float = 400.0
## Какая доля собственного импульса жука (масса × скорость) добавляется к удару на бегу.
@export var momentum_transfer: float = 0.5
@export var attack_range: float = 50.0
@export_range(10.0, 360.0) var attack_arc_deg: float = 110.0
@export var attack_cooldown: float = 0.45
## Отдача: доля удара, которая толкает самого атакующего назад.
@export var attack_recoil: float = 0.25

@export_group("Переворот")
## Насколько резко (импульс / масса, px/s) нужно толкнуть жука, чтобы он перевернулся.
## Тяжёлый жук от того же удара получает меньше скорости, поэтому переворачивается реже.
@export var flip_speed_threshold: float = 520.0
## Время подъёма для жука массой reference_mass. Тяжёлые встают дольше.
@export var get_up_time: float = 1.6
@export var reference_mass: float = 1.0
## На сколько секунд ускоряет подъём каждое нажатие атаки, пока жук на спине.
@export var mash_bonus: float = 0.12
## Затухание скорости на спине: панцирь скользит, жук беспомощен.
@export var flipped_linear_damp: float = 1.0

@export_group("Суперсила")
@export var ability_cooldown: float = 4.0

var is_flipped: bool = false
var is_out: bool = false

var _attack_timer: float = 0.0
var _ability_timer: float = 0.0
var _flip_timer: float = 0.0
var _flip_duration: float = 1.0
var _normal_linear_damp: float = 0.0
var _anim_time: float = 0.0
var _attack_flash: float = 0.0
var _ko_scale: float = 1.0


func _ready() -> void:
	add_to_group("bugs")
	_normal_linear_damp = linear_damp


func _physics_process(delta: float) -> void:
	_attack_timer = maxf(_attack_timer - delta, 0.0)
	_ability_timer = maxf(_ability_timer - delta, 0.0)
	_attack_flash = maxf(_attack_flash - delta, 0.0)
	if is_out:
		return

	if is_flipped:
		_flip_timer -= delta
		if Input.is_action_just_pressed(_act("attack")) or Input.is_action_just_pressed(_act("ability")):
			_flip_timer -= mash_bonus
		if _flip_timer <= 0.0:
			_get_up()
		return

	var dir := Input.get_vector(_act("left"), _act("right"), _act("up"), _act("down"))
	if dir != Vector2.ZERO:
		# Ограничиваем только разгон своими силами; от ударов жук может лететь быстрее.
		if linear_velocity.dot(dir.normalized()) < max_speed:
			apply_central_force(dir * move_force)
		angular_velocity = angle_difference(rotation, dir.angle()) * turn_speed
	else:
		angular_velocity = 0.0

	if Input.is_action_just_pressed(_act("attack")):
		_try_attack()
	if Input.is_action_just_pressed(_act("ability")) and _ability_timer <= 0.0:
		_ability_timer = ability_cooldown
		use_ability()
		ability_used.emit(player_id)


func _process(delta: float) -> void:
	_anim_time += delta
	queue_redraw()


# --- Контракт ---------------------------------------------------------------

## Получить толчок. force — импульс; сильный толчок переворачивает жука.
func push(direction: Vector2, force: float) -> void:
	if is_out or direction == Vector2.ZERO:
		return
	apply_central_impulse(direction.normalized() * force)
	if not is_flipped and force / mass >= flip_speed_threshold:
		flip_over()


## Перевернуть на спину. Встаёт сам через get_up_time × (масса / reference_mass).
func flip_over() -> void:
	if is_flipped or is_out:
		return
	is_flipped = true
	_flip_duration = get_up_time * mass / reference_mass
	_flip_timer = _flip_duration
	linear_damp = flipped_linear_damp
	angular_velocity = randf_range(-8.0, 8.0)  # крутится на панцире
	flipped.emit(player_id)


## Суперсила. Переопределяется в каждом жуке.
func use_ability() -> void:
	pass


## Жук вылетел за арену: улетает со звёздочками и исчезает. Вызывает арена.
func knock_out() -> void:
	if is_out:
		return
	is_out = true
	is_flipped = false
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	linear_damp = 0.0
	angular_velocity = 14.0
	knocked_out.emit(player_id)
	var tween := create_tween()
	tween.tween_property(self, "_ko_scale", 0.0, 1.0).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)


# --- Помощники для наследников ---------------------------------------------

## Куда смотрит жук (единичный вектор).
func get_facing() -> Vector2:
	return Vector2.RIGHT.rotated(rotation)


## Толкнуть всех жуков в секторе перед собой. Возвращает задетых жуков.
func hit_bugs_in_front(reach: float, arc_deg: float, impulse: float) -> Array[BaseBug]:
	var hit: Array[BaseBug] = []
	var facing := get_facing()
	for node: Node in get_tree().get_nodes_in_group("bugs"):
		var other := node as BaseBug
		if other == null or other == self or other.is_out:
			continue
		var to_other := other.global_position - global_position
		if to_other.length() > body_radius + reach + other.body_radius:
			continue
		if absf(facing.angle_to(to_other)) > deg_to_rad(arc_deg) * 0.5:
			continue
		other.push(to_other, impulse)
		hit.append(other)
	return hit


# --- Внутреннее -------------------------------------------------------------

func _act(action: String) -> String:
	return "p%d_%s" % [player_id, action]


func _try_attack() -> void:
	if _attack_timer > 0.0:
		return
	_attack_timer = attack_cooldown
	_attack_flash = 0.12
	var facing := get_facing()
	# Удар на бегу сильнее: добавляется часть собственного импульса жука.
	var run_bonus := maxf(linear_velocity.dot(facing), 0.0) * mass * momentum_transfer
	var impulse := attack_impulse + run_bonus
	var hit := hit_bugs_in_front(attack_range, attack_arc_deg, impulse)
	if not hit.is_empty():
		apply_central_impulse(-facing * impulse * attack_recoil)


func _get_up() -> void:
	is_flipped = false
	linear_damp = _normal_linear_damp
	got_up.emit(player_id)


# --- Временная графика (заменим спрайтами) ---------------------------------

func _draw() -> void:
	var r := body_radius * _ko_scale
	if r < 0.5:
		return
	var team := PLAYER_COLORS[clampi(player_id - 1, 0, 3)]
	var dark := Color(0.13, 0.1, 0.08)

	# Кольцо игрока под жуком.
	draw_arc(Vector2.ZERO, r * 1.45, 0.0, TAU, 40, Color(team, 0.8), 4.0)

	# Лапки: шевелятся при ходьбе, дрыгаются на спине.
	var moving := linear_velocity.length() > 20.0 or is_flipped
	var wiggle_speed := 30.0 if is_flipped else 18.0
	for side: int in [-1, 1]:
		for i: int in 3:
			var x := (-0.55 + 0.55 * i) * r
			var w := sin(_anim_time * wiggle_speed + i * 2.0 + side) * r * 0.18 if moving else 0.0
			draw_line(Vector2(x, side * r * 0.5), Vector2(x + w, side * r * 1.2), dark, maxf(r * 0.12, 1.0))

	# Панцирь (эллипс), на спине — светлое брюшко.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.15, 0.85))
	if is_flipped:
		draw_circle(Vector2.ZERO, r, shell_color.lightened(0.45))
		draw_circle(Vector2.ZERO, r * 0.6, shell_color.lightened(0.6))
	else:
		draw_circle(Vector2.ZERO, r, shell_color)
		draw_circle(Vector2(-r * 0.25, -r * 0.35), r * 0.3, Color(1, 1, 1, 0.25))  # блик
	draw_set_transform(Vector2.ZERO)
	if not is_flipped:
		draw_line(Vector2(-r * 1.1, 0), Vector2(r * 0.4, 0), shell_color.darkened(0.4), maxf(r * 0.08, 1.0))

	# Голова и большие глаза.
	var head := Vector2(r * 1.0, 0)
	draw_circle(head, r * 0.45, dark)
	for side: int in [-1, 1]:
		var eye := head + Vector2(r * 0.12, side * r * 0.24)
		draw_circle(eye, r * 0.2, Color.WHITE)
		if is_flipped:
			draw_line(eye - Vector2(r * 0.1, r * 0.1), eye + Vector2(r * 0.1, r * 0.1), dark, 2.0)
			draw_line(eye - Vector2(r * 0.1, -r * 0.1), eye + Vector2(r * 0.1, -r * 0.1), dark, 2.0)
		else:
			draw_circle(eye + Vector2(r * 0.06, 0), r * 0.1, Color.BLACK)

	_draw_extra(r)

	# Вспышка удара.
	if _attack_flash > 0.0:
		var reach := body_radius + attack_range
		var half := deg_to_rad(attack_arc_deg) * 0.5
		draw_arc(Vector2.ZERO, reach, -half, half, 16, Color(1, 1, 1, _attack_flash / 0.12), 6.0)

	# На спине: полоска «встаю» и кружащиеся звёздочки.
	if is_flipped:
		var progress := 1.0 - clampf(_flip_timer / _flip_duration, 0.0, 1.0)
		draw_arc(Vector2.ZERO, r * 1.45, -PI / 2.0, -PI / 2.0 + TAU * progress, 40, Color.WHITE, 6.0)
		_draw_stars(r * 0.9, 3)

	if is_out:
		_draw_stars(r * 1.6, 5)


## Наследник может дорисовать своё (рог, крылья...) поверх тела. r — текущий радиус.
func _draw_extra(_r: float) -> void:
	pass


func _draw_stars(radius: float, count: int) -> void:
	for i: int in count:
		var a := _anim_time * 4.0 + TAU * i / count
		_draw_star(Vector2(cos(a), sin(a)) * radius, radius * 0.22, Color(1.0, 0.9, 0.3))


func _draw_star(center: Vector2, size: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for k: int in 10:
		var rr := size if k % 2 == 0 else size * 0.45
		var a := -PI / 2.0 + PI * k / 5.0
		pts.append(center + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, color)
