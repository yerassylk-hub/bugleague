class_name ArenaBase
extends Node3D
## Общая логика всех арен: раунды, режимы игры, камера, проверка «стоит ли жук на полу».
##
## Конкретная арена: `extends ArenaBase`, строит мир в `build_world()`, кладёт пол в `floor_node`
## задаёт `floor_radius` и при желании переопределяет:
## - `is_on_floor(pos)` — для арен не круглой формы (ромашка с дырками между лепестками);
## - `arena_physics(bug, delta)` — особая физика пола (лёд, смола, вращение тарелки). Только на сервере.
## Раундами управляет только хост (или единственный компьютер), остальным шлёт события по сети.
## После каждого раунда GameManager загружает следующую случайную арену.
## Угрозы из мира людей (капли, кроссовок) — HazardDirector (hazards/), арена может
## отреагировать на удар в `on_hazard_impact(pos, strength)`.
## Раунд, закончившийся вылетом, показывает замедленный повтор последних секунд.

## Название карты — показывается перед раундом.
@export var map_title: String = "ARENA"
## Радиус пола: за его краем жук вылетает.
@export var floor_radius: float = 7.7
## Во сколько раз арена шире, чем задано в её скрипте (пол, зона вылета, точки появления, камера).
@export var arena_scale: float = 1.3

@export_group("Край арены")
## Сила, с которой жук цепляется лапками за край (тормозит движение наружу).
@export var edge_grip: float = 40.0
## За сколько секунд до конца раунда лапки начинают скользить (к концу цепкости нет совсем — чтобы не было ничьих).
@export var edge_grip_fade: float = 25.0
## За сколько метров до края жук начинает цепляться.
@export var edge_zone: float = 1.8
## Доля цепкости у перевёрнутого или оглушённого жука (его легче столкнуть).
@export_range(0.0, 1.0) var edge_grip_helpless: float = 0.4
## Доля цепкости в PVP (там вытолкнуть легче).
@export_range(0.0, 1.0) var edge_grip_pvp: float = 0.55
@export_group("")
## Длительность раунда в секундах.
@export var round_duration: float = 75.0
@export var countdown_from: int = 3
@export var restart_delay: float = 3.5
@export var camera_offset: Vector3 = Vector3(0, 14.0, 9.5)

@export_group("Бонусы на арене")
## Раз в сколько секунд (примерно) на арене появляется бонус.
@export var pickup_every: float = 8.0
@export var max_pickups: int = 2
## Радиус, с которого жук подбирает бонус.
@export var pickup_radius: float = 1.0

@export_group("Повтор")
## Показывать замедленный повтор последнего удара в конце раунда.
@export var replay_enabled: bool = true
## Сколько последних секунд боя показывать.
@export var replay_length: float = 2.4
## Сколько длится сам повтор на экране (с замедлением у удара).
@export var replay_wall: float = 4.4
## Насколько сильнее замедляется момент решающего удара.
@export var replay_slowmo: float = 5.0
## Скорость повтора в среднем (для старых расчётов, см. replay_wall).
@export var replay_speed: float = 0.4
## Пауза между «PLAYER N WINS» и началом повтора.
@export var replay_delay: float = 1.1

@onready var bugs_root: Node3D = $Bugs
@onready var spawner: MultiplayerSpawner = $BugSpawner
@onready var bounds: Area3D = $Bounds
@onready var camera: Camera3D = $Camera3D
@onready var sun: DirectionalLight3D = $Sun
@onready var hud: Hud = $HUD

## Пол арены.
var floor_node: Node3D
## Доля размера пола (1 — полный). Оставлено для арен, которые на неё умножают.
var shrink: float = 1.0

var _alive: Array[int] = []
var _fighting: bool = false
var _started: bool = false
var _wait: float = 0.0
var _time_left: float = 0.0
var _last_second: int = -1
var _cam_target: Vector3 = Vector3.ZERO
var _cam_zoom: float = 1.18
var _shake: float = 0.0
var _t: float = 0.0
var _pickup_timer: float = 6.0
var _pickup_seq: int = 0
## id -> Node3D (визуал на всех компьютерах)
var _pickups: Dictionary = {}
## id -> {kind, pos} (на сервере)
var _pickup_data: Dictionary = {}
var _round_done: bool = false
## Угрозы раунда (капли дождя, кроссовок).
var hazards: HazardDirector

# Повтор: кольцевой буфер кадров боя (на всех компьютерах, из того, что видно на экране).
var _rec: Array[Dictionary] = []
var _recording: bool = true
var _replay_root: Node3D
var _replay_ghosts: Dictionary = {}
var _replay_t: float = -1.0
var _replay_ko: Dictionary = {}
var _replay_ko_pid: int = 0
var _replay_focus: Vector3 = Vector3.ZERO
var _replay_zoom: float = 0.65
var _replay_u: float = 0.0  ## доля показанного повтора (0..1, по времени на экране)
var _replay_f: float = 0.0  ## текущий кадр записи
var _replay_impact: int = 0  ## кадр решающего удара
var _replay_warp: PackedFloat32Array = PackedFloat32Array()
var _replay_punch: float = 0.0
var _replay_flash: ColorRect
## Пауза (кнопка «II» и Esc) и карточка управления перед матчем.
var pause_menu: PauseMenu
## Сколько секунд показывать управление перед первым раундом матча.
@export var controls_intro: float = 5.0
var _replay_ui: CanvasLayer


func _ready() -> void:
	spawner.spawn_function = _spawn_bug
	bounds.body_exited.connect(_on_body_exited)
	GameManager.peer_left.connect(_on_peer_left)
	_apply_arena_scale()
	build_world()
	_optimize_shadows()
	hazards = HazardDirector.new()
	add_child(hazards)
	hazards.floor_radius = floor_radius
	hazards.hazard_impact.connect(on_hazard_impact)
	hazards.hazard_impact.connect(func(_p: Vector3, s: float) -> void: Sound.play("land", clampf(s * 0.2, 0.0, 4.0), 0.55, 0.05))
	_build_mode_props()
	hud.set_mode(GameManager.mode_title(), GameManager.mode_hint())
	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	if "--nohud" in OS.get_cmdline_user_args():
		hud.visible = false  # чистые кадры для картинок режимов
		pause_menu.visible = false
	if not multiplayer.is_server():
		GameManager.notify_arena_ready()


## Растянуть арену в arena_scale раз: пол, зону вылета, точки появления и камеру.
## Арена строит мир по floor_radius уже растянутым.
func _apply_arena_scale() -> void:
	var s := arena_scale
	floor_radius *= s
	scale_arena(s)
	var shape := (bounds.get_node("CollisionShape3D") as CollisionShape3D).shape as CylinderShape3D
	if shape != null:
		shape = shape.duplicate()
		shape.radius *= s
		(bounds.get_node("CollisionShape3D") as CollisionShape3D).shape = shape
	for m in get_tree().get_nodes_in_group("spawn_points"):
		if is_ancestor_of(m):
			(m as Node3D).position *= Vector3(s, 1.0, s)
	camera_offset *= lerpf(1.0, s, 0.5)


# --- Для конкретных арен (переопределяются) ---------------------------------------

## Арена с собственными размерами (не через floor_radius) растягивает их здесь.
func scale_arena(_s: float) -> void:
	pass


## Построить мир арены. Пол положить в floor_node.
func build_world() -> void:
	pass


## Каждый кадр на всех компьютерах: анимация декора.
func animate_world(_delta: float) -> void:
	pass


## Стоит ли точка на полу (с учётом сжатия в режиме SHRINK).
func is_on_floor(pos: Vector3) -> bool:
	return Vector2(pos.x, pos.z).length() <= floor_radius * shrink


## Особая физика пола для одного жука (только на сервере).
func arena_physics(_bug: BaseBug, _delta: float) -> void:
	pass


## Свои правила раунда (футбол, гонка, плот) — каждый кадр боя на сервере, до проверки таймера.
func rules_tick(_delta: float) -> void:
	pass


## Начало раунда на сервере (сразу после появления жуков).
func on_round_start() -> void:
	pass


## Жук нажал атаку (сервер). Футбол бьёт по мячу, плот — пердёж.
func on_bug_attacked(_bug: BaseBug) -> void:
	pass


## В режимах с респауном выбывший жук возвращается в бой (футбол, гонка).
func uses_respawn() -> bool:
	return false


## Падают ли на арену угрозы (дождь, кроссовок).
func uses_hazards() -> bool:
	return true


## Появляются ли на арене бонусы.
func uses_pickups() -> bool:
	return true


## Где появляется выбывший жук в режимах с респауном.
func respawn_point(pid: int) -> Vector3:
	var points := get_tree().get_nodes_in_group("spawn_points")
	return (points[(pid - 1) % points.size()] as Node3D).global_position


## Куда смотрит камера и насколько отъезжает.
func camera_focus(center: Vector3, _alive_bugs: Array[BaseBug]) -> Vector3:
	return center * 0.35


func camera_zoom(spread: float) -> float:
	return clampf(1.18 + spread / 26.0, 1.18, 1.4)


## Угроза ударила по арене (на всех компьютерах). Например, лист качается от капли.
func on_hazard_impact(_pos: Vector3, _strength: float) -> void:
	pass


## Жуки, которых сейчас видно: настоящие или «призраки» повтора.
func visible_bugs() -> Array[BaseBug]:
	var out: Array[BaseBug] = []
	var root: Node3D = _replay_root if _replay_t >= 0.0 else bugs_root
	for c in root.get_children():
		var b := c as BaseBug
		if b != null and not b.is_out:
			out.append(b)
	return out


# --- Цикл -----------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	_update_camera(delta)
	_update_mode_visuals(delta)
	animate_world(delta)
	_update_replay(delta)
	hazards.floor_radius = floor_radius * shrink
	if not multiplayer.is_server():
		return
	if not _started:
		_wait += delta
		if GameManager.all_peers_ready() or _wait > 6.0:
			_started = true
			_start_round()
	elif _fighting:
		_time_left = maxf(_time_left - delta, 0.0)
		var sec := ceili(_time_left)
		if sec != _last_second:
			_last_second = sec
			_show_timer.rpc(sec)
		if uses_pickups():
			_update_pickups(delta)
		rules_tick(delta)
		if _fighting and _time_left <= 0.0:
			_on_time_up()


func _physics_process(delta: float) -> void:
	_record_frame()
	if not multiplayer.is_server():
		return
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b == null or b.is_out:
			continue
		if _fighting and not is_on_floor(b.global_position):
			b.knock_out()
			continue
		if b.rim_radius <= 0.0:
			_edge_grip(b)
		arena_physics(b, delta)


## Тени нужны только на самой арене. Декор вокруг (камыши, грибы, облака, кусты) их не отбрасывает:
## каждая такая тень — ещё несколько проходов отрисовки, на слабых ноутбуках это заметно.
func _optimize_shadows() -> void:
	if sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	var limit := floor_radius + 2.5
	for n: Node in find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if bugs_root.is_ancestor_of(g):
			continue
		var c := g.global_transform * g.get_aabb().get_center()
		if Vector2(c.x, c.z).length() > limit or c.y < -1.5 or c.y > 6.0:
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## У края жук цепляется лапками: движение наружу тормозится. Вылететь можно
## только от сильного удара или когда жук беспомощен (на спине / оглушён).
func _edge_grip(b: BaseBug) -> void:
	var v := Vector3(b.linear_velocity.x, 0.0, b.linear_velocity.z)
	var spd := v.length()
	if spd < 0.2:
		return
	var dir := v / spd
	var pos := b.global_position
	if is_on_floor(pos + dir * edge_zone):
		return
	var k := 1.0 if not is_on_floor(pos + dir * edge_zone * 0.5) else 0.5
	if b.is_helpless():
		k *= edge_grip_helpless
	k *= clampf((_time_left - 5.0) / edge_grip_fade, 0.0, 1.0)
	if GameManager.uses_hp():
		k *= edge_grip_pvp
	b.apply_central_force(-dir * edge_grip * k * b.mass)


## Тряска камеры (вызывается эффектами через группу «arena»).
func shake(amount: float) -> void:
	_shake = maxf(_shake, amount * Settings.screen_shake)


# --- Раунды (только на хосте) ------------------------------------------------------

func _start_round() -> void:
	_fighting = false
	var points := get_tree().get_nodes_in_group("spawn_points")
	var ids: Array = GameManager.players.keys()
	ids.sort()
	_alive.clear()
	for i in ids.size():
		var pid: int = ids[i]
		_spawn_player(pid, (points[i % points.size()] as Node3D).global_position)
		_alive.append(pid)
	_set_controls(false)
	_time_left = round_duration
	_last_second = ceili(_time_left)
	_show_timer.rpc(_last_second)
	# Первый раунд матча: сначала показываем, кто какими кнопками играет.
	if GameManager.rounds_played == 0 and controls_intro > 0.0 and not GameManager.demo_mode:
		_show_controls.rpc(controls_intro)
		await get_tree().create_timer(controls_intro, false).timeout
		if not is_inside_tree():
			return
	_announce.rpc(map_title, UiStyle.CREAM, false)
	await get_tree().create_timer(1.3, false).timeout
	for n in range(countdown_from, 0, -1):
		if not is_inside_tree():
			return
		_announce.rpc(str(n), UiStyle.CREAM, false)
		await get_tree().create_timer(0.75, false).timeout
	if not is_inside_tree():
		return
	_announce.rpc("FIGHT!", UiStyle.ACCENT, false)
	_set_controls(true)
	_fighting = true
	on_round_start()
	if uses_hazards():
		hazards.start()


func _spawn_player(pid: int, pos: Vector3) -> void:
	var info: Dictionary = GameManager.players[pid]
	spawner.spawn({"pid": pid, "bug": info["bug"], "peer": info["peer"], "pos": pos})


func _spawn_bug(data: Variant) -> Node:
	var d: Dictionary = data
	var bug: BaseBug = BugCatalog.scene(d["bug"]).instantiate()
	var pos: Vector3 = d["pos"]
	bug.name = "Bug%d" % int(d["pid"])
	bug.player_id = d["pid"]
	bug.peer_id = d["peer"]
	bug.position = pos
	bug.facing_yaw = atan2(-pos.x, -pos.z)
	bug.controls_enabled = _fighting
	bug.knocked_out.connect(_on_knocked_out)
	bug.attacked.connect(_on_bug_attacked)
	return bug


func _on_bug_attacked(bug: BaseBug) -> void:
	if multiplayer.is_server() and _fighting:
		on_bug_attacked(bug)


func _set_controls(on: bool) -> void:
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b != null:
			b.controls_enabled = on


func _on_body_exited(body: Node3D) -> void:
	if is_inside_tree() and multiplayer.is_server() and body is BaseBug:
		(body as BaseBug).knock_out()


func _on_peer_left(pid: int) -> void:
	var b := bugs_root.get_node_or_null("Bug%d" % pid) as BaseBug
	if b != null:
		b.knock_out()


func _on_knocked_out(pid: int) -> void:
	if not multiplayer.is_server():
		return
	if uses_respawn():
		if _fighting:
			_respawn_later(pid)
		return
	_alive.erase(pid)
	if not _fighting:
		return
	if _alive.is_empty() or (_alive.size() == 1 and GameManager.players.size() > 1):
		_end_round(_alive[0] if _alive.size() == 1 else 0, false)


## Режимы с респауном: выбывший жук через пару секунд появляется снова.
func _respawn_later(pid: int) -> void:
	await get_tree().create_timer(1.6, false).timeout
	if not is_inside_tree() or not _fighting or not GameManager.players.has(pid):
		return
	while bugs_root.has_node("Bug%d" % pid):
		await get_tree().process_frame
		if not is_inside_tree() or not _fighting:
			return
	_spawn_player(pid, respawn_point(pid))


## Время вышло: в CLASSIC — ничья, в PVP побеждает тот, у кого больше всего здоровья (в долях).
func _on_time_up() -> void:
	# PVP: у кого больше доли HP. CLASSIC: кого меньше всего били.
	var winner := 0
	var best := -INF
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b == null or b.is_out:
			continue
		var r := b.hp / maxf(b.max_hp, 1.0) if GameManager.uses_hp() else -b.hits_taken
		if r > best + 0.001:
			best = r
			winner = b.player_id
		elif absf(r - best) <= 0.001:
			winner = 0
	_end_round(winner, true)


func _end_round(winner: int, timed_out: bool) -> void:
	if _round_done:
		return
	_round_done = true
	_fighting = false
	_set_controls(false)
	hazards.stop()
	GameManager.add_win(winner)
	var replay := _wants_replay(timed_out)
	_round_over.rpc(winner, timed_out)
	_next_round_later(replay)


## Победа команды (футбол): победа каждому игроку команды и свой баннер.
func end_round_team(pids: Array, banner: String, color: Color) -> void:
	if _round_done:
		return
	_round_done = true
	_fighting = false
	_set_controls(false)
	if pids.is_empty():
		GameManager.add_win(0)
	else:
		for pid: int in pids:
			GameManager.add_win(pid)
		GameManager.rounds_played -= pids.size() - 1
	hazards.stop()
	_team_over.rpc(pids, banner, color)
	_next_round_later()


@rpc("authority", "call_local", "reliable")
func _team_over(pids: Array, banner: String, color: Color) -> void:
	hud.show_banner(banner, color, true)
	Sound.round_over(1 if not pids.is_empty() else 0)
	for pid: int in pids:
		var b := bugs_root.get_node_or_null("Bug%d" % pid) as BaseBug
		if b != null:
			b.model.play("victory")


## Объявление на всех компьютерах (для арен со своими правилами).
func announce(text: String, color: Color, long: bool = false) -> void:
	_announce.rpc(text, color, long)


## Победитель-игрок (для арен со своими правилами).
func finish_round(winner: int) -> void:
	_end_round(winner, false)


func _next_round_later(replay: bool = false) -> void:
	var wait := restart_delay
	if replay:
		wait = replay_delay + replay_wall + 1.2
	await get_tree().create_timer(wait + (1.5 if GameManager.is_match_over() else 0.0), false).timeout
	if not is_inside_tree():
		return
	# Сначала убираем жуков и даём сети разослать их удаление, потом грузим новую арену.
	# Иначе удаление приходит клиентам уже после смены сцены (ошибка on_despawn_receive).
	for c in bugs_root.get_children():
		c.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	if is_inside_tree():
		GameManager.next_round()


@rpc("authority", "call_local", "reliable")
func _show_controls(seconds: float) -> void:
	pause_menu.show_controls(seconds)


@rpc("authority", "call_local", "reliable")
func _announce(text: String, color: Color, long: bool) -> void:
	hud.show_banner(text, color, long)
	Sound.announce(text)


@rpc("authority", "call_local", "reliable")
func _show_timer(seconds: int) -> void:
	if not multiplayer.is_server():
		_time_left = float(seconds)
	hud.set_timer(seconds)
	Sound.round_timer(seconds)


@rpc("authority", "call_local", "reliable")
func _round_over(winner: int, timed_out: bool) -> void:
	_stop_recording_soon()
	Sound.round_over(winner)
	if _wants_replay(timed_out):
		_start_replay_later()
	if winner == 0:
		hud.show_banner("TIME'S UP!\nDRAW" if timed_out else "DRAW!", UiStyle.CREAM, true)
		return
	var who := GameManager.display_name(winner)
	if GameManager.online and winner == GameManager.my_player_id():
		who = "YOU"
	var s := "" if who == "YOU" else "S"
	if GameManager.match_winner() == winner:
		hud.show_banner("%s\nWIN%s THE MATCH!" % [who, s], GameManager.player_color(winner), true)
	elif int(GameManager.scores.get(winner, 0)) == GameManager.wins_to_win - 1:
		hud.show_banner("%s\nWIN%s!  MATCH POINT" % [who, s], GameManager.player_color(winner), true)
	else:
		hud.show_banner("%s\nWIN%s!" % [who, s], GameManager.player_color(winner), true)
	var b := bugs_root.get_node_or_null("Bug%d" % winner) as BaseBug
	if b != null:
		b.model.play("victory")


# --- Бонусы на арене ---------------------------------------------------------------
# Сервер раз в несколько секунд кладёт бонус в случайную точку пола. Кто первым добежал — тот и взял.
# HEAL (+35 HP, только в PVP), SPEED (быстрее 6 с), POWER (удары в 1.5 раза сильнее 6 с), SUPER (суперсила сразу готова).

const PICKUP_LOOK: Dictionary = {
	"heal": ["+", Color(0.4, 0.95, 0.45)],
	"speed": ["»", Color(0.35, 0.85, 1.0)],
	"power": ["!", Color(1.0, 0.42, 0.32)],
	"super": ["★", Color(1.0, 0.82, 0.25)],
}


func _build_mode_props() -> void:
	pass


## Случайная точка для бонуса. Арена с некруглым полем (футбол) задаёт свою.
func random_pickup_spot() -> Vector3:
	var a := randf() * TAU
	return Vector3(cos(a), 0, sin(a)) * sqrt(randf()) * floor_radius * 0.65


## Бонус должен быть достижим: на полу, не у самого края и не внутри камешка или капли.
func pickup_spot_ok(p: Vector3) -> bool:
	for k in 8:
		var a := TAU * k / 8.0
		if not is_on_floor(p + Vector3(cos(a), 0, sin(a)) * 1.2):
			return false
	var q := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.8
	q.shape = sphere
	q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 0.3)
	q.collide_with_areas = false
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(q, 4):
		if hit["collider"] is StaticBody3D:
			return false
	return true


func _update_pickups(delta: float) -> void:
	_pickup_timer -= delta
	if _pickup_timer <= 0.0:
		_pickup_timer = pickup_every * randf_range(0.7, 1.3)
		if _pickup_data.size() < max_pickups:
			var kinds: Array[String] = ["speed", "power", "super"]
			if GameManager.uses_hp():
				kinds.append_array(["heal", "heal"])
			for attempt in 20:
				var p := random_pickup_spot()
				if pickup_spot_ok(p):
					_pickup_seq += 1
					_pickup_data[_pickup_seq] = {"kind": kinds.pick_random(), "pos": p}
					_spawn_pickup.rpc(_pickup_seq, _pickup_data[_pickup_seq]["kind"], p)
					break
	for id: int in _pickup_data.keys():
		var pos: Vector3 = _pickup_data[id]["pos"]
		for c in bugs_root.get_children():
			var b := c as BaseBug
			if b == null or b.is_out or b.is_flipped:
				continue
			if Vector2(b.global_position.x - pos.x, b.global_position.z - pos.z).length() < pickup_radius + b.body_radius * 0.5:
				b.apply_powerup(_pickup_data[id]["kind"])
				_pickup_data.erase(id)
				_take_pickup.rpc(id)
				break


@rpc("authority", "call_local", "reliable")
func _spawn_pickup(id: int, kind: String, pos: Vector3) -> void:
	var look: Array = PICKUP_LOOK[kind]
	var color: Color = look[1]
	var n := Node3D.new()
	n.position = pos
	add_child(n)
	var orb := Node3D.new()
	orb.name = "Orb"
	n.add_child(orb)
	var ball := MeshInstance3D.new()
	ball.mesh = BugModel.ball(0.42)
	ball.material_override = BugModel.toon_material(color, 0.6, 0.9, Decor.outline())
	orb.add_child(ball)
	var shine := MeshInstance3D.new()
	shine.mesh = BugModel.ball(0.1)
	shine.material_override = BugModel.toon_material(Color.WHITE, 0.0, 2.0)
	shine.position = Vector3(-0.15, 0.18, 0.25)
	orb.add_child(shine)
	var icon := Label3D.new()
	icon.text = look[0]
	icon.font = UiStyle.title_font()
	icon.font_size = 96
	icon.outline_size = 20
	icon.outline_modulate = UiStyle.OUTLINE
	icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	icon.no_depth_test = true
	icon.pixel_size = 0.006
	icon.position.y = 0.05
	orb.add_child(icon)
	var ring := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.55
	t.outer_radius = 0.68
	t.rings = 32
	ring.mesh = t
	ring.scale = Vector3(1, 0.1, 1)
	ring.position.y = 0.05
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(color, 0.7)
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(ring)
	_pickups[id] = n
	n.scale = Vector3.ONE * 0.01
	n.create_tween().tween_property(n, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	Fx.ring(self, pos, Color(color, 0.8), 1.4, 0.4)


@rpc("authority", "call_local", "reliable")
func _take_pickup(id: int) -> void:
	var n := _pickups.get(id) as Node3D
	_pickups.erase(id)
	if n != null:
		Fx.burst(self, n.global_position + Vector3.UP * 0.6, Color(1, 1, 0.9), 12, 5.0, 0.3, true, 0.0, 0.45)
		n.queue_free()


func _update_mode_visuals(_delta: float) -> void:
	for id: int in _pickups:
		var n: Node3D = _pickups[id]
		var orb := n.get_node("Orb") as Node3D
		orb.position.y = 0.75 + sin(_t * 3.0 + id) * 0.15
		orb.rotation.y = _t * 1.5


# --- Камера ---------------------------------------------------------------------

func _update_camera(delta: float) -> void:
	var sum := Vector3.ZERO
	var alive: Array[BaseBug] = []
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b != null and not b.is_out:
			sum += b.global_position
			alive.append(b)
	var center := sum / alive.size() if not alive.is_empty() else Vector3.ZERO
	var spread := 0.0
	for b in alive:
		spread = maxf(spread, b.global_position.distance_to(center))
	var zoom := camera_zoom(spread)
	var goal := camera_focus(center, alive)
	if _replay_t >= 0.0:
		# Повтор: камера ниже и ближе, медленно облетает место удара, в момент удара — наезд.
		_replay_punch = move_toward(_replay_punch, 0.0, delta * 1.6)
		_cam_target = _cam_target.lerp(_replay_focus, 1.0 - exp(-6.0 * delta))
		_cam_zoom = lerpf(_cam_zoom, _replay_zoom * (1.0 - 0.22 * _replay_punch), 1.0 - exp(-6.0 * delta))
		var yaw := lerpf(-0.5, 0.5, _replay_u)
		var off := Vector3(0, camera_offset.y * 0.42, camera_offset.z * 1.15).rotated(Vector3.UP, yaw)
		camera.position = _cam_target + off * _cam_zoom
		camera.look_at(_cam_target + Vector3.UP * 0.5)
		return
	var follow := 5.0 if _replay_t >= 0.0 else 2.0  # в повторе камера держит удар плотно
	_cam_target = _cam_target.lerp(goal, 1.0 - exp(-follow * delta))
	_cam_zoom = lerpf(_cam_zoom, zoom, 1.0 - exp(-3.0 * delta))
	zoom = _cam_zoom
	_shake = move_toward(_shake, 0.0, delta * 2.5)
	var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * 0.4
	camera.position = _cam_target + camera_offset * zoom + jitter
	# Точка взгляда чуть ниже центра: сверху остаётся место под карточки игроков.
	camera.look_at(_cam_target + Vector3(0, 0, 0.35) + jitter * 0.5)


# --- Помощники для арен -----------------------------------------------------------

const VIGNETTE_SHADER: Shader = preload("res://art/shaders/vignette.gdshader")
const PAINTED_SKY: Shader = preload("res://art/shaders/painted_sky.gdshader")


## Мягкое затемнение по краям экрана (фокус на арене).
func add_vignette() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 0
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = VIGNETTE_SHADER
	rect.material = m
	layer.add_child(rect)
	add_child(layer)


## Небо, свет и тонмаппинг в общем мульт-стиле. Цвета неба — у каждой арены свои.
func make_environment(top: Color, horizon: Color, ground: Color, ambient: Color, exposure: float = 0.85) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	# Рисованное небо (art/shaders/painted_sky.gdshader): цвета арены, чуть насыщеннее.
	var sm := ShaderMaterial.new()
	sm.shader = PAINTED_SKY
	sm.set_shader_parameter("top_color", Color.from_hsv(top.h, minf(top.s * 1.25, 1.0), top.v))
	sm.set_shader_parameter("horizon_color", horizon)
	sm.set_shader_parameter("ground_color", ground)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = ambient
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = exposure
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_hdr_threshold = 1.2
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.05
	# Forward+: мягкие тени в щелях и под жуками, отражённый цветной свет.
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_detail = 0.6
	env.ssil_enabled = true
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 40.0
	add_vignette()
	WindFx.add_to(self, Vector3(34.0, 5.0, 28.0), Vector3(0, 2.0, 0))  # лепестки и штрихи ветра


## Плоский цилиндр (диск) — основа для полов.
static func disc(radius: float, height: float, segments: int = 64, bottom_scale: float = 1.0) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius * bottom_scale
	c.height = height
	c.radial_segments = segments
	return c


# --- Табло режима (футбол — счёт, гонка — полоски прогресса) -------------------------

var _objective: Control


func _objective_root() -> Control:
	if _objective == null:
		var layer := CanvasLayer.new()
		layer.layer = 5
		layer.visible = not "--nohud" in OS.get_cmdline_user_args()
		add_child(layer)
		_objective = VBoxContainer.new()
		_objective.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_objective.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_objective.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_objective.position.y -= 28.0
		_objective.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(_objective)
	return _objective


## Счёт двух команд внизу экрана.
func show_scoreline(a: int, b: int, color_a: Color, color_b: Color) -> void:
	var root := _objective_root()
	for c in root.get_children():
		c.queue_free()
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel())
	root.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 26)
	panel.add_child(row)
	for part: Array in [[str(a), color_a], [":", UiStyle.CREAM], [str(b), color_b]]:
		var l := UiStyle.title(part[0], 64, part[1])
		row.add_child(l)
	panel.pivot_offset = panel.size * 0.5
	panel.scale = Vector2.ONE * 1.25
	panel.create_tween().tween_property(panel, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Полоски прогресса игроков (pid -> 0..1) внизу экрана.
func show_progress(progress: Dictionary) -> void:
	var root := _objective_root()
	var bars: Dictionary = root.get_meta("bars", {})
	for pid: int in progress:
		if not bars.has(pid):
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var tag := UiStyle.title("P%d" % pid, 26, GameManager.player_color(pid))
			tag.custom_minimum_size.x = 52
			row.add_child(tag)
			var bar := ProgressBar.new()
			bar.custom_minimum_size = Vector2(380, 18)
			bar.show_percentage = false
			bar.max_value = 1.0
			var bg := StyleBoxFlat.new()
			bg.bg_color = Color(0, 0, 0, 0.35)
			bg.set_corner_radius_all(9)
			var fg := StyleBoxFlat.new()
			fg.bg_color = GameManager.player_color(pid)
			fg.set_corner_radius_all(9)
			bar.add_theme_stylebox_override("background", bg)
			bar.add_theme_stylebox_override("fill", fg)
			row.add_child(bar)
			root.add_child(row)
			bars[pid] = bar
	root.set_meta("bars", bars)
	for pid: int in progress:
		var bar := bars[pid] as ProgressBar
		bar.value = lerpf(bar.value, float(progress[pid]), 0.6)


# --- Повтор последнего удара -------------------------------------------------------

func _wants_replay(timed_out: bool) -> bool:
	return replay_enabled and not timed_out and GameManager.mode != "king"


## Каждый физический кадр (на всех компьютерах): запомнить, где кто стоит.
func _record_frame() -> void:
	if not _recording or not _started_visual():
		return
	var frame: Dictionary = {}
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b == null:
			continue
		frame[b.player_id] = {
			"pos": b.global_position,
			"yaw": b.facing_yaw,
			"flip": b.is_flipped,
			"vel": b.sync_velocity,
			# На клиентах is_out не приходит по сети, зато моделька уже улетает (top_level).
			"out": b.is_out or (b.model != null and b.model.top_level),
			"scene": b.scene_file_path,
		}
	_rec.append(frame)
	var keep := int(replay_length * Engine.physics_ticks_per_second) + 2
	while _rec.size() > keep:
		_rec.pop_front()


## Запись идёт ещё чуть-чуть после конца раунда: жук помечается выбывшим (и улетает)
## на долю секунды позже сигнала, иначе повтор не знает, кто вылетел, и смотрит в пустоту.
func _stop_recording_soon() -> void:
	await get_tree().create_timer(0.2, false).timeout
	_recording = false


func _started_visual() -> bool:
	return bugs_root.get_child_count() > 0


func _start_replay_later() -> void:
	if _rec.size() < 10:
		return
	await get_tree().create_timer(replay_delay, false).timeout
	if is_inside_tree():
		_begin_replay()


func _begin_replay() -> void:
	_replay_root = Node3D.new()
	_replay_root.name = "Replay"
	add_child(_replay_root)
	_replay_ghosts.clear()
	_replay_ko.clear()
	_replay_ko_pid = 0
	# Кто вылетел в записи — туда и смотрит камера.
	var first: Dictionary = _rec[0]
	for frame: Dictionary in _rec:
		for pid: int in frame:
			if not _replay_ghosts.has(pid):
				var path: String = frame[pid]["scene"]
				if path.is_empty():
					continue
				var g := (load(path) as PackedScene).instantiate() as BaseBug
				g.showcase = true
				g.player_id = pid
				g.name = "Ghost%d" % pid
				_replay_root.add_child(g)
				g.visible = first.has(pid)
				_replay_ghosts[pid] = g
			if bool(frame[pid]["out"]) and not _replay_ko.has(pid):
				_replay_ko[pid] = false
				_replay_ko_pid = pid
				_replay_focus = frame[pid]["pos"]
	if _replay_ko_pid == 0 and not _rec.is_empty():
		# Вылета в записи нет — смотрим на середину драки, а не в центр арены.
		var last: Dictionary = _rec[_rec.size() - 1]
		var sum := Vector3.ZERO
		for pid: int in last:
			sum += last[pid]["pos"]
		if not last.is_empty():
			_replay_focus = sum / float(last.size())
	bugs_root.visible = false
	_replay_t = 0.0
	_replay_u = 0.0
	_replay_f = 0.0
	_replay_punch = 0.0
	hud.visible = false
	pause_menu.visible = false
	_find_impact()
	_build_warp()
	_update_replay(0.0)
	# Повтор начинается со склейки: камера сразу на месте драки.
	_cam_target = _replay_focus
	_cam_zoom = _replay_zoom * 1.1
	_debug_replay_shots()
	_show_replay_ui(true)
	hud.show_banner("REPLAY", UiStyle.CREAM, false)


func _update_replay(delta: float) -> void:
	if _replay_t < 0.0:
		return
	_replay_t += delta
	_replay_u += delta / replay_wall
	if _replay_u >= 1.0:
		_end_replay()
		return
	var f := _warp(_replay_u) * float(_rec.size() - 1)
	var i := mini(int(f), _rec.size() - 2)
	if _replay_f < float(_replay_impact) and f >= float(_replay_impact):
		_replay_hit_moment()
	_replay_f = f
	var a: Dictionary = _rec[i]
	var b: Dictionary = _rec[i + 1]
	var w := f - float(i)
	for pid: int in _replay_ghosts:
		var g: BaseBug = _replay_ghosts[pid]
		if not a.has(pid) or not b.has(pid) or g.is_out:
			continue
		var fa: Dictionary = a[pid]
		var fb: Dictionary = b[pid]
		g.visible = true
		if bool(fb["out"]):
			# Тот самый вылет — со звёздочками, как вживую.
			g.is_out = true
			if g.model != null:
				g.model.play("ko", fb["vel"])
			continue
		g.position = (fa["pos"] as Vector3).lerp(fb["pos"], w)
		g.facing_yaw = lerp_angle(float(fa["yaw"]), float(fb["yaw"]), w)
		g.is_flipped = bool(fb["flip"])
		g.replay_velocity = fb["vel"]
		# Резкая смена скорости = по жуку попали: та же вспышка, что и в бою.
		var dv: Vector3 = (fb["vel"] as Vector3) - (fa["vel"] as Vector3)
		if dv.length() > 5.0 and g.model != null and not g.has_meta("hit_%d" % i):
			g.set_meta("hit_%d" % i, true)
			g.model.play("hit", dv)
			Fx.flash_light(g, g.global_position + Vector3.UP, Color(1, 0.95, 0.7), 3.0, 5.0, 0.25)
	_replay_track()


## Для проверки повтора без окна: --replayshots=папка — кадры повтора каждые 0,3 с, потом выход.
func _debug_replay_shots() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--replayshots="):
			var k := 0
			while _replay_t >= 0.0 and is_inside_tree():
				get_viewport().get_texture().get_image().save_png("%s/r%02d.png" % [arg.get_slice("=", 1), k])
				k += 1
				await get_tree().create_timer(0.3, false).timeout
			get_tree().quit()


## Решающий удар — самый резкий рывок скорости у вылетевшего жука до вылета.
func _find_impact() -> void:
	_replay_impact = int(_rec.size() * 0.6)
	var best := 0.0
	for i in range(1, _rec.size()):
		var a: Dictionary = _rec[i - 1]
		var b: Dictionary = _rec[i]
		if not a.has(_replay_ko_pid) or not b.has(_replay_ko_pid):
			continue
		if bool(b[_replay_ko_pid]["out"]):
			break
		var dv := ((b[_replay_ko_pid]["vel"] as Vector3) - (a[_replay_ko_pid]["vel"] as Vector3)).length()
		if dv > best:
			best = dv
			_replay_impact = i


## Время повтора неравномерное: у удара кадры тянутся в replay_slowmo раз дольше.
## Таблица: доля времени на экране -> доля записи.
func _build_warp() -> void:
	var n := 96
	var p := float(_replay_impact) / float(maxi(_rec.size() - 1, 1))
	var cum := PackedFloat32Array()
	cum.resize(n + 1)
	cum[0] = 0.0
	for k in n:
		var x := (k + 0.5) / n
		var w := 1.0 + (replay_slowmo - 1.0) * exp(-pow((x - p) / 0.09, 2.0))
		cum[k + 1] = cum[k] + w
	_replay_warp = cum
	for k in n + 1:
		_replay_warp[k] = cum[k] / cum[n]


func _warp(u: float) -> float:
	var n := _replay_warp.size() - 1
	if n <= 0:
		return u
	for k in n:
		if _replay_warp[k + 1] >= u:
			var span := maxf(_replay_warp[k + 1] - _replay_warp[k], 0.0001)
			return (k + (u - _replay_warp[k]) / span) / n
	return 1.0


## Момент удара в повторе: вспышка, звёздочка удара, звук и «наезд» камеры.
func _replay_hit_moment() -> void:
	_replay_punch = 1.0
	var g: BaseBug = _replay_ghosts.get(_replay_ko_pid)
	if g != null:
		Fx.impact(_replay_root, g.global_position + Vector3.UP * 0.6, Color(1, 0.95, 0.6), 1.6)
		Fx.flash_light(_replay_root, g.global_position + Vector3.UP, Color(1, 0.95, 0.8), 6.0, 7.0, 0.4)
	Sound.play("hit_3", 2.0, 0.7)
	if _replay_flash != null:
		_replay_flash.modulate.a = 0.55
		_replay_flash.create_tween().tween_property(_replay_flash, "modulate:a", 0.0, 0.35)


## Камера повтора: между тем, кто вылетит, и ближайшим к нему (обычно это тот, кто ударил).
## Чем они ближе, тем крупнее план.
func _replay_track() -> void:
	var ko: BaseBug = _replay_ghosts.get(_replay_ko_pid)
	if ko != null and ko.is_out:
		_replay_zoom = 0.95  # вылетел: камера чуть отъезжает, чтобы был виден полёт
		return
	if ko == null or not ko.visible:
		return
	var near: BaseBug = null
	var best := 6.0
	for pid: int in _replay_ghosts:
		var g: BaseBug = _replay_ghosts[pid]
		if g == ko or g.is_out or not g.visible:
			continue
		var d := g.position.distance_to(ko.position)
		if d < best:
			best = d
			near = g
	var p := ko.position
	if near != null:
		p = p.lerp(near.position, 0.4)
	_replay_focus = Vector3(p.x, 0, p.z)
	_replay_zoom = clampf(0.5 + best * 0.06, 0.55, 0.8) if near != null else 0.6


func _end_replay() -> void:
	_replay_t = -1.0
	hud.visible = not "--nohud" in OS.get_cmdline_user_args()
	pause_menu.visible = hud.visible
	_show_replay_ui(false)
	if _replay_root != null:
		_replay_root.queue_free()
		_replay_root = null
	_replay_ghosts.clear()
	bugs_root.visible = true


## Киношные чёрные полосы сверху и снизу + мигающая метка «● REPLAY».
func _show_replay_ui(on: bool) -> void:
	if on:
		_replay_ui = CanvasLayer.new()
		_replay_ui.layer = 5
		add_child(_replay_ui)
		var view := get_viewport().get_visible_rect().size
		for top in [true, false]:
			var bar := ColorRect.new()
			bar.color = Color(0.03, 0.02, 0.06)
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar.position = Vector2(0, 0.0 if top else view.y)
			bar.size = Vector2(view.x, 0)
			_replay_ui.add_child(bar)
			var tw := bar.create_tween().set_parallel()
			tw.tween_property(bar, "size:y", 110.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			if not top:
				tw.tween_property(bar, "position:y", view.y - 110.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		var tag := Label.new()
		tag.text = "● REPLAY"
		_replay_flash = ColorRect.new()
		_replay_flash.color = Color(1, 1, 1)
		_replay_flash.modulate.a = 0.0
		_replay_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
		_replay_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_replay_ui.add_child(_replay_flash)
		tag.add_theme_font_size_override("font_size", 44)
		tag.add_theme_color_override("font_color", Color(1.0, 0.35, 0.3))
		tag.position = Vector2(60, 30)
		_replay_ui.add_child(tag)
		var blink := tag.create_tween().set_loops()
		blink.tween_property(tag, "modulate:a", 0.25, 0.4)
		blink.tween_property(tag, "modulate:a", 1.0, 0.4)
	elif _replay_ui != null:
		_replay_ui.queue_free()
		_replay_ui = null
