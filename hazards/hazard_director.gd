class_name HazardDirector
extends Node3D
## Расписание угроз в раунде: капли дождя и кроссовок.
##
## Создаётся ареной (ArenaBase) на всех компьютерах под одним именем «Hazards».
## Решает, когда и куда бить, только сервер, а саму угрозу создаёт RPC на всех сразу:
## визуал у всех свой, толчки жуков — только на сервере (см. Hazard.blast).

## Удар угрозы (арена может отреагировать: качнуть лист, треснуть лёд...).
signal hazard_impact(pos: Vector3, strength: float)

## Первая угроза через столько секунд после «FIGHT!».
@export var first_delay: float = 9.0
## Пауза между угрозами (случайно в этих пределах).
@export var min_gap: float = 7.0
@export var max_gap: float = 11.0
## Кроссовок — не раньше этой секунды раунда и не чаще раза за раунд.
@export var sneaker_after: float = 22.0
@export_range(0.0, 1.0) var sneaker_chance: float = 0.45
## Сколько капель в одной «туче».
@export var drops_min: int = 2
@export var drops_max: int = 3
## Какие угрозы разрешены на этой арене.
@export var allow_rain: bool = true
@export var allow_sneaker: bool = true

## Радиус пола (задаёт арена), чтобы не бить в пустоту.
var floor_radius: float = 7.7
var _active: bool = false
var _timer: float = 0.0
var _elapsed: float = 0.0
var _sneaker_used: bool = false


func _ready() -> void:
	name = "Hazards"


## Начать раунд (сервер).
func start() -> void:
	_active = true
	_elapsed = 0.0
	_timer = first_delay
	_sneaker_used = false


## Остановить (конец раунда).
func stop() -> void:
	_active = false


func _process(delta: float) -> void:
	if not _active or not multiplayer.is_server():
		return
	_elapsed += delta
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = randf_range(min_gap, max_gap)
	var targets := _alive_bugs()
	if targets.is_empty():
		return
	if allow_sneaker and not _sneaker_used and _elapsed >= sneaker_after and (randf() < sneaker_chance or not allow_rain):
		_sneaker_used = true
		var t := targets.pick_random() as BaseBug
		_spawn.rpc("sneaker", _clamp_to_floor(t.global_position + _jitter(1.2), 0.75), randf() * TAU)
		_timer += 2.5
		return
	if not allow_rain:
		return
	var n := randi_range(drops_min, drops_max)
	for i in n:
		var t := targets[i % targets.size()] as BaseBug
		var pos := _clamp_to_floor(t.global_position + _jitter(1.6), 0.85)
		_spawn_later(pos, i * 0.45)


func _spawn_later(pos: Vector3, delay: float) -> void:
	if delay > 0.0:
		await get_tree().create_timer(delay, false).timeout
	if _active and is_inside_tree():
		_spawn.rpc("rain", pos, 0.0)


@rpc("authority", "call_local", "reliable")
func _spawn(kind: String, pos: Vector3, yaw: float) -> void:
	var h: Hazard
	match kind:
		"rain":
			h = Raindrop.new()
		"sneaker":
			h = Sneaker.new()
		_:
			return
	h.position = Vector3(pos.x, 0.0, pos.z)
	h.rotation.y = yaw
	h.impacted.connect(func(p: Vector3, s: float) -> void: hazard_impact.emit(p, s))
	add_child(h)
	h.activate()


func _alive_bugs() -> Array[BaseBug]:
	var out: Array[BaseBug] = []
	for node: Node in get_tree().get_nodes_in_group("bugs"):
		var b := node as BaseBug
		if b != null and not b.is_out:
			out.append(b)
	out.shuffle()
	return out


func _jitter(r: float) -> Vector3:
	var a := randf() * TAU
	var d := sqrt(randf()) * r
	return Vector3(cos(a) * d, 0, sin(a) * d)


func _clamp_to_floor(p: Vector3, frac: float) -> Vector3:
	var v := Vector2(p.x, p.z)
	var lim := floor_radius * frac
	if v.length() > lim:
		v = v.normalized() * lim
	return Vector3(v.x, 0, v.y)
