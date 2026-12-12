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
@export var parry_reach: float = 120.0
## Ширина сектора (в градусах), откуда должен прийти удар, чтобы найти атакующего.
@export_range(10.0, 360.0) var parry_arc_deg: float = 180.0
## Сколько секунд после удачного парирования богомол неуязвим: таран бьёт
## и толчком, и переворотом в один момент, второй удар не должен пройти.
@export var parry_immunity: float = 0.15

var _parry_timer: float = 0.0
var _immunity_timer: float = 0.0
var _parry_flash: float = 0.0


func use_ability() -> void:
	_parry_timer = parry_window


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_parry_flash = maxf(_parry_flash - delta, 0.0)
	_immunity_timer = maxf(_immunity_timer - delta, 0.0)
	if is_flipped or is_out:
		_parry_timer = 0.0
	else:
		_parry_timer = maxf(_parry_timer - delta, 0.0)


## Во время парирования удар не толкает богомола, а возвращается атакующему.
func push(direction: Vector2, force: float) -> void:
	if _immunity_timer > 0.0:
		return
	if not is_parrying() or direction == Vector2.ZERO:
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
	var attacker := _find_attacker(Vector2.ZERO)
	_consume_parry()
	if attacker != null:
		attacker.flip_over()


func is_parrying() -> bool:
	return _parry_timer > 0.0 and not is_flipped and not is_out


## Ближайший жук в радиусе парирования. from_dir — откуда пришёл удар (ноль = с любой стороны).
func _find_attacker(from_dir: Vector2) -> BaseBug:
	var best: BaseBug = null
	var best_dist: float = INF
	for node: Node in get_tree().get_nodes_in_group("bugs"):
		var other := node as BaseBug
		if other == null or other == self or other.is_out:
			continue
		var to_other := other.global_position - global_position
		var dist := to_other.length()
		if dist > body_radius + parry_reach + other.body_radius:
			continue
		if from_dir != Vector2.ZERO and absf(from_dir.angle_to(to_other)) > deg_to_rad(parry_arc_deg) * 0.5:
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
	_parry_flash = 0.3
	parried.emit(player_id)


func _draw_extra(r: float) -> void:
	var dark := Color(0.13, 0.1, 0.08)
	var leg_color := shell_color.darkened(0.55)
	var width := maxf(r * 0.18, 2.0)
	var head := Vector2(r * 1.0, 0.0)
	var parrying := is_parrying()

	# Передние лапы-«косы»: в стойке скрещены перед головой, обычно сложены вдоль тела.
	for side: int in [-1, 1]:
		var shoulder := head + Vector2(-r * 0.2, side * r * 0.35)
		var elbow: Vector2
		var claw: Vector2
		if parrying:
			elbow = head + Vector2(r * 0.7, side * r * 0.7)
			claw = head + Vector2(r * 1.2, -side * r * 0.2)
		else:
			elbow = head + Vector2(r * 0.9, side * r * 0.55)
			claw = head + Vector2(r * 0.5, side * r * 0.2)
		draw_line(shoulder, elbow, leg_color, width)
		draw_line(elbow, claw, leg_color, width)
		draw_circle(claw, width * 0.6, dark)

	# Усики.
	for side: int in [-1, 1]:
		var base := head + Vector2(r * 0.35, side * r * 0.12)
		draw_line(base, base + Vector2(r * 0.6, side * r * 0.5), dark, maxf(r * 0.05, 1.0))

	# Щит стойки и вспышка удачного парирования.
	if parrying:
		var alpha := 0.6 + 0.3 * sin(_anim_time * 40.0)
		draw_arc(Vector2.ZERO, r * 1.8, -PI * 0.5, PI * 0.5, 24, Color(0.6, 1.0, 1.0, alpha), 5.0)
	if _parry_flash > 0.0:
		var t := _parry_flash / 0.3
		draw_arc(Vector2.ZERO, r * (2.6 - t), 0.0, TAU, 32, Color(1.0, 1.0, 0.6, t), 6.0)
