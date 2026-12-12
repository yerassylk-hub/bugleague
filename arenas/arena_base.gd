class_name ArenaBase
extends Node3D
## Общая логика всех арен: раунды, режимы игры, камера, проверка «стоит ли жук на полу».
##
## Конкретная арена: `extends ArenaBase`, строит мир в `build_world()`, кладёт пол в `floor_node`
## (его сжимает режим SHRINK), задаёт `floor_radius` и при желании переопределяет:
## - `is_on_floor(pos)` — для арен не круглой формы (ромашка с дырками между лепестками);
## - `arena_physics(bug, delta)` — особая физика пола (лёд, смола, вращение тарелки). Только на сервере.
## Раундами управляет только хост (или единственный компьютер), остальным шлёт события по сети.
## После каждого раунда GameManager загружает следующую случайную арену.

## Название карты — показывается перед раундом.
@export var map_title: String = "ARENA"
## Радиус пола: за его краем жук вылетает.
@export var floor_radius: float = 7.7
## Длительность раунда в секундах.
@export var round_duration: float = 75.0
@export var countdown_from: int = 3
@export var restart_delay: float = 3.5
@export var camera_offset: Vector3 = Vector3(0, 14.0, 9.5)

@export_group("Режим SHRINK")
## До какой доли сжимается пол к концу раунда.
@export var shrink_min: float = 0.38
## Через сколько секунд после «FIGHT!» пол начинает сжиматься.
@export var shrink_delay: float = 8.0
## За сколько секунд пол сжимается до минимума.
@export var shrink_time: float = 45.0

@export_group("Режим KING")
@export var hill_radius: float = 1.9
## Сколько секунд надо простоять в круге одному, чтобы выиграть раунд.
@export var hill_goal: float = 12.0
## Круг переезжает на новое место каждые N секунд.
@export var hill_move_every: float = 15.0
@export var respawn_delay: float = 2.2

@export_group("Режим BRAWL")
@export var max_hp: float = 100.0
## Урон от толчка: сила толчка × этот множитель (не меньше 4).
@export var push_damage: float = 2.0
@export var shot_damage: float = 10.0
@export var shot_speed: float = 17.0
@export var shot_range: float = 13.0
@export var shot_impulse: float = 2.5

@onready var bugs_root: Node3D = $Bugs
@onready var spawner: MultiplayerSpawner = $BugSpawner
@onready var bounds: Area3D = $Bounds
@onready var camera: Camera3D = $Camera3D
@onready var sun: DirectionalLight3D = $Sun
@onready var hud: Hud = $HUD

## Пол арены: в режиме SHRINK масштабируется по XZ.
var floor_node: Node3D
## Текущая доля размера пола (1 — полный).
var shrink: float = 1.0

var _alive: Array[int] = []
var _fighting: bool = false
var _started: bool = false
var _wait: float = 0.0
var _time_left: float = 0.0
var _last_second: int = -1
var _cam_target: Vector3 = Vector3.ZERO
var _shake: float = 0.0
var _t: float = 0.0
var _hill: Node3D
var _hill_pos: Vector3 = Vector3.ZERO
var _hill_timer: float = 0.0
var _hill_points: Dictionary = {}
var _hill_sync: float = 0.0
var _shrink_ring: MeshInstance3D
var _round_done: bool = false
## BRAWL: здоровье игроков и летящие семечки.
var _hp: Dictionary = {}
var _shots: Array[Dictionary] = []
var _shot_id: int = 0
var _shot_views: Dictionary = {}


func _ready() -> void:
	spawner.spawn_function = _spawn_bug
	bounds.body_exited.connect(_on_body_exited)
	GameManager.peer_left.connect(_on_peer_left)
	build_world()
	_build_mode_props()
	hud.set_mode(GameManager.mode_title(), GameManager.mode_hint())
	if not multiplayer.is_server():
		GameManager.notify_arena_ready()


# --- Для конкретных арен (переопределяются) ---------------------------------------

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


## Свои правила раунда (футбол, гонка) — вызывается каждый кадр боя на сервере.
func rules_tick(_delta: float) -> void:
	pass


## Начало раунда на сервере (сразу после появления жуков).
func on_round_start() -> void:
	pass


## Жук нажал атаку (сервер), если режим не BRAWL. Футбол бьёт по мячу.
func on_bug_attacked(_bug: BaseBug) -> void:
	pass


## Где появляется выбывший жук в режимах с респауном.
func respawn_point(_pid: int) -> Vector3:
	var best: Node3D = null
	var best_d := -1.0
	for p: Node in get_tree().get_nodes_in_group("spawn_points"):
		var m := p as Node3D
		var d := m.global_position.distance_to(_hill_pos)
		if d > best_d:
			best_d = d
			best = m
	return best.global_position


## Кто победил, когда время вышло (0 — ничья). По умолчанию для KING и BRAWL.
func time_up_winner() -> int:
	var table: Dictionary = _hill_points if GameManager.mode == "king" else _hp
	var winner := 0
	var best := 0.0
	var tie := false
	for pid: int in table:
		if GameManager.mode == "brawl" and not _alive.has(pid):
			continue
		var p: float = table[pid]
		if p > best + 0.01:
			best = p
			winner = pid
			tie = false
		elif absf(p - best) <= 0.01 and p > 0.0:
			tie = true
	return 0 if tie else winner


## Куда смотрит камера и насколько отъезжает (переопределяет гонка).
func camera_focus(center: Vector3, _alive_bugs: Array[BaseBug]) -> Vector3:
	return center * 0.35


func camera_zoom(spread: float) -> float:
	return clampf(1.18 + spread / 26.0, 1.18, 1.4)


## В каких режимах выбывший жук возвращается в бой.
func uses_respawn() -> bool:
	return GameManager.mode in ["king", "soccer", "race"]


# --- Цикл -----------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	_update_camera(delta)
	_update_mode_visuals(delta)
	animate_world(delta)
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
		if GameManager.mode == "king":
			_update_hill(delta)
		if _fighting:
			rules_tick(delta)
		if _fighting and _time_left <= 0.0:
			_on_time_up()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b == null or b.is_out:
			continue
		if _fighting and not is_on_floor(b.global_position):
			b.knock_out()
			continue
		arena_physics(b, delta)
	if not _shots.is_empty():
		_update_shots(delta)


## Тряска камеры (вызывается эффектами через группу «arena»).
func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


# --- Раунды (только на хосте) ------------------------------------------------------

func _start_round() -> void:
	_fighting = false
	var points := get_tree().get_nodes_in_group("spawn_points")
	var ids: Array = GameManager.players.keys()
	ids.sort()
	_alive.clear()
	_hill_points.clear()
	for i in ids.size():
		var pid: int = ids[i]
		_spawn_player(pid, (points[i % points.size()] as Node3D).global_position)
		_alive.append(pid)
		_hill_points[pid] = 0.0
		_hp[pid] = max_hp
	_set_controls(false)
	_time_left = round_duration
	_last_second = ceili(_time_left)
	_show_timer.rpc(_last_second)
	if GameManager.mode == "king":
		_move_hill()
	if GameManager.mode == "brawl":
		_sync_hp.rpc(_hp)
	on_round_start()
	_announce.rpc(map_title, UiStyle.CREAM, false)
	await get_tree().create_timer(1.3).timeout
	for n in range(countdown_from, 0, -1):
		if not is_inside_tree():
			return
		_announce.rpc(str(n), UiStyle.CREAM, false)
		await get_tree().create_timer(0.75).timeout
	if not is_inside_tree():
		return
	_announce.rpc("GO!" if GameManager.mode == "race" else "FIGHT!", UiStyle.ACCENT, false)
	_set_controls(true)
	_fighting = true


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
	bug.pushed.connect(_on_bug_pushed)
	return bug


func _set_controls(on: bool) -> void:
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b != null:
			b.controls_enabled = on


func _on_body_exited(body: Node3D) -> void:
	if is_inside_tree() and multiplayer.is_server() and body is BaseBug:
		(body as BaseBug).knock_out()


func _on_peer_left(pid: int) -> void:
	_hill_points.erase(pid)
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


## KING: выбывший жук через пару секунд появляется снова в самой дальней от круга точке.
func _respawn_later(pid: int) -> void:
	await get_tree().create_timer(respawn_delay).timeout
	if not is_inside_tree() or not _fighting or not GameManager.players.has(pid):
		return
	while bugs_root.has_node("Bug%d" % pid):
		await get_tree().process_frame
		if not is_inside_tree() or not _fighting:
			return
	_spawn_player(pid, respawn_point(pid))


func _on_time_up() -> void:
	_end_round(0 if GameManager.mode in ["classic", "shrink"] else time_up_winner(), true)


func _end_round(winner: int, timed_out: bool) -> void:
	if _round_done:
		return
	_round_done = true
	_fighting = false
	_set_controls(false)
	GameManager.add_win(winner)
	_round_over.rpc(winner, timed_out)
	await get_tree().create_timer(restart_delay).timeout
	if is_inside_tree():
		GameManager.next_round()


## Победа команды (футбол): звезда каждому игроку команды и свой баннер.
func end_round_team(pids: Array, banner: String, color: Color) -> void:
	if _round_done:
		return
	_round_done = true
	_fighting = false
	_set_controls(false)
	for pid: int in pids:
		GameManager.add_win(pid)
	if pids.is_empty():
		GameManager.add_win(0)
	_team_over.rpc(pids, banner, color)
	await get_tree().create_timer(restart_delay).timeout
	if is_inside_tree():
		GameManager.next_round()


@rpc("authority", "call_local", "reliable")
func _team_over(pids: Array, banner: String, color: Color) -> void:
	hud.show_banner(banner, color, true)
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


@rpc("authority", "call_local", "reliable")
func _announce(text: String, color: Color, long: bool) -> void:
	hud.show_banner(text, color, long)


@rpc("authority", "call_local", "reliable")
func _show_timer(seconds: int) -> void:
	if not multiplayer.is_server():
		_time_left = float(seconds)
	hud.set_timer(seconds)


@rpc("authority", "call_local", "reliable")
func _round_over(winner: int, timed_out: bool) -> void:
	if winner == 0:
		hud.show_banner("TIME'S UP!\nDRAW" if timed_out else "DRAW!", UiStyle.CREAM, true)
		return
	var who := "PLAYER %d" % winner
	if GameManager.online and winner == GameManager.my_player_id():
		who = "YOU"
	hud.show_banner("%s\nWIN%s!" % [who, "" if who == "YOU" else "S"], GameManager.player_color(winner), true)
	var b := bugs_root.get_node_or_null("Bug%d" % winner) as BaseBug
	if b != null:
		b.model.play("victory")


# --- Режимы ----------------------------------------------------------------------

func _build_mode_props() -> void:
	if GameManager.mode == "king":
		_hill = Node3D.new()
		_hill.name = "Hill"
		add_child(_hill)
		var disc := CylinderMesh.new()
		disc.top_radius = hill_radius
		disc.bottom_radius = hill_radius
		disc.height = 0.02
		disc.radial_segments = 48
		var dm := StandardMaterial3D.new()
		dm.albedo_color = Color(UiStyle.ACCENT, 0.28)
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var dmi := MeshInstance3D.new()
		dmi.mesh = disc
		dmi.material_override = dm
		dmi.position.y = 0.04
		dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_hill.add_child(dmi)
		var ring := TorusMesh.new()
		ring.inner_radius = hill_radius - 0.12
		ring.outer_radius = hill_radius
		ring.rings = 48
		var rm := StandardMaterial3D.new()
		rm.albedo_color = UiStyle.ACCENT
		rm.emission_enabled = true
		rm.emission = UiStyle.ACCENT
		rm.emission_energy_multiplier = 0.6
		var rmi := MeshInstance3D.new()
		rmi.name = "Ring"
		rmi.mesh = ring
		rmi.material_override = rm
		rmi.scale = Vector3(1, 0.3, 1)
		rmi.position.y = 0.06
		_hill.add_child(rmi)
		var crown := Label3D.new()
		crown.text = "♛"
		crown.font_size = 160
		crown.pixel_size = 0.006
		crown.modulate = UiStyle.ACCENT
		crown.outline_size = 18
		crown.outline_modulate = UiStyle.OUTLINE
		crown.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		crown.position.y = 1.9
		crown.name = "Crown"
		_hill.add_child(crown)
	elif GameManager.mode == "shrink":
		var ring := TorusMesh.new()
		ring.inner_radius = 0.94
		ring.outer_radius = 1.0
		ring.rings = 96
		var rm := StandardMaterial3D.new()
		rm.albedo_color = Color(1.0, 0.42, 0.32, 0.85)
		rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shrink_ring = MeshInstance3D.new()
		_shrink_ring.mesh = ring
		_shrink_ring.material_override = rm
		_shrink_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shrink_ring.position.y = 0.05
		add_child(_shrink_ring)


func _update_mode_visuals(delta: float) -> void:
	match GameManager.mode:
		"shrink":
			var elapsed := round_duration - _time_left - shrink_delay
			var target := lerpf(1.0, shrink_min, clampf(elapsed / shrink_time, 0.0, 1.0))
			# На сервере — точно, на клиентах — плавно догоняем.
			shrink = target if multiplayer.is_server() else lerpf(shrink, target, 1.0 - exp(-3.0 * delta))
			if floor_node != null:
				floor_node.scale = Vector3(shrink, 1.0, shrink)
			if _shrink_ring != null:
				var s := floor_radius * shrink
				_shrink_ring.scale = Vector3(s, 0.3 / maxf(s, 0.01), s)
				_shrink_ring.visible = elapsed > -3.0 and shrink > shrink_min + 0.001
				var pulse := 0.55 + 0.45 * absf(sin(_t * 4.0))
				(_shrink_ring.material_override as StandardMaterial3D).albedo_color.a = pulse
		"brawl":
			_update_brawl_visuals(delta)
		"king":
			if _hill != null:
				_hill.position = _hill.position.lerp(_hill_pos, 1.0 - exp(-4.0 * delta))
				_hill.get_node("Ring").rotation.y += delta * 0.8
				var crown := _hill.get_node("Crown") as Label3D
				crown.position.y = 1.9 + sin(_t * 2.5) * 0.15


## KING, на сервере: кто один стоит в круге — копит очки.
func _update_hill(delta: float) -> void:
	_hill_timer -= delta
	if _hill_timer <= 0.0:
		_move_hill()
	var inside: Array[int] = []
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b == null or b.is_out or b.is_flipped:
			continue
		var d := b.global_position - _hill_pos
		if Vector2(d.x, d.z).length() <= hill_radius + b.body_radius * 0.3:
			inside.append(b.player_id)
	if inside.size() == 1:
		var pid := inside[0]
		_hill_points[pid] = float(_hill_points.get(pid, 0.0)) + delta
		if _hill_points[pid] >= hill_goal:
			_sync_hill.rpc(_hill_points, _hill_pos)
			_end_round(pid, false)
			return
	_hill_sync -= delta
	if _hill_sync <= 0.0:
		_hill_sync = 0.2
		_sync_hill.rpc(_hill_points, _hill_pos)


func _move_hill() -> void:
	_hill_timer = hill_move_every
	var best := Vector3.ZERO
	for i in 20:
		var a := randf() * TAU
		var r := randf_range(0.0, floor_radius * 0.55)
		var p := Vector3(cos(a) * r, 0, sin(a) * r)
		if is_on_floor(p) and p.distance_to(_hill_pos) > 2.5:
			best = p
			break
	_hill_pos = best
	_sync_hill.rpc(_hill_points, _hill_pos)


@rpc("authority", "call_local", "unreliable_ordered")
func _sync_hill(points: Dictionary, pos: Vector3) -> void:
	_hill_pos = pos
	if _hill != null and _hill.position == Vector3.ZERO and pos != Vector3.ZERO and _t < 1.0:
		_hill.position = pos
	var shown: Dictionary = {}
	for pid: int in points:
		shown[pid] = clampf(float(points[pid]) / hill_goal, 0.0, 1.0)
	hud.set_progress(shown)


# --- BRAWL: здоровье и выстрелы ---------------------------------------------------

func _on_bug_attacked(bug: BaseBug) -> void:
	if not _fighting:
		return
	if GameManager.mode != "brawl":
		on_bug_attacked(bug)
		return
	# Атака стреляет семечком вперёд (и всё ещё толкает вблизи).
	_shot_id += 1
	var dir := bug.get_facing()
	var pos := bug.global_position + dir * (bug.body_radius + 0.3) + Vector3(0, 0.45, 0)
	_shots.append({"id": _shot_id, "pos": pos, "dir": dir, "owner": bug.player_id, "left": shot_range})
	_shot_fx.rpc(_shot_id, pos, dir, GameManager.player_color(bug.player_id))


func _on_bug_pushed(bug: BaseBug, force: float) -> void:
	if GameManager.mode == "brawl" and _fighting:
		_damage(bug, maxf(force * push_damage, 4.0))


func _damage(bug: BaseBug, amount: float) -> void:
	if bug.is_out or not _hp.has(bug.player_id):
		return
	_hp[bug.player_id] = maxf(float(_hp[bug.player_id]) - amount, 0.0)
	_sync_hp.rpc(_hp)
	if float(_hp[bug.player_id]) <= 0.0:
		bug.knock_out()


func _update_shots(delta: float) -> void:
	for i in range(_shots.size() - 1, -1, -1):
		var sh := _shots[i]
		var step: float = shot_speed * delta
		var dir: Vector3 = sh["dir"]
		var pos: Vector3 = sh["pos"] + dir * step
		sh["pos"] = pos
		sh["left"] = float(sh["left"]) - step
		var hit := false
		for c in bugs_root.get_children():
			var b := c as BaseBug
			if b == null or b.is_out or b.player_id == int(sh["owner"]):
				continue
			var d := b.global_position - pos
			d.y = 0.0
			if d.length() <= b.body_radius + 0.3:
				b.push(dir, shot_impulse)
				_damage(b, shot_damage)
				hit = true
				break
		if hit or float(sh["left"]) <= 0.0:
			_shot_end.rpc(int(sh["id"]))
			_shots.remove_at(i)


@rpc("authority", "call_local", "reliable")
func _shot_fx(id: int, pos: Vector3, dir: Vector3, color: Color) -> void:
	var seed_node := Node3D.new()
	add_child(seed_node)
	seed_node.global_position = pos
	var m := MeshInstance3D.new()
	m.mesh = BugModel.ball(0.17)
	m.scale = Vector3(0.8, 0.8, 1.5)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color.lightened(0.3)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.6
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	seed_node.add_child(m)
	seed_node.look_at(pos + dir, Vector3.UP)
	seed_node.set_meta("dir", dir)
	_shot_views[id] = seed_node


@rpc("authority", "call_local", "reliable")
func _shot_end(id: int) -> void:
	var n := _shot_views.get(id) as Node3D
	_shot_views.erase(id)
	if n != null:
		n.queue_free()


@rpc("authority", "call_local", "reliable")
func _sync_hp(hp: Dictionary) -> void:
	_hp = hp
	var shown: Dictionary = {}
	for pid: int in hp:
		shown[pid] = clampf(float(hp[pid]) / max_hp, 0.0, 1.0)
	hud.set_progress(shown)


## На всех компьютерах: семечки летят, над жуками — сердечки.
func _update_brawl_visuals(delta: float) -> void:
	for id: int in _shot_views:
		var n := _shot_views[id] as Node3D
		if n != null:
			n.global_position += (n.get_meta("dir") as Vector3) * shot_speed * delta
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b == null:
			continue
		var tag := b.get_node_or_null("Hearts") as Label3D
		if tag == null:
			tag = Label3D.new()
			tag.name = "Hearts"
			tag.font = UiStyle.font()
			tag.font_size = 44
			tag.outline_size = 10
			tag.outline_modulate = UiStyle.OUTLINE
			tag.pixel_size = 0.005
			tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			tag.no_depth_test = true
			tag.position = Vector3(0, 1.75, 0)
			tag.modulate = Color(1.0, 0.38, 0.42)
			b.add_child(tag)
		var hearts := ceili(float(_hp.get(b.player_id, max_hp)) / max_hp * 5.0)
		tag.text = "♥".repeat(hearts) + "♡".repeat(5 - hearts)
		tag.visible = not b.is_out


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
	_cam_target = _cam_target.lerp(camera_focus(center, alive), 1.0 - exp(-2.0 * delta))
	var zoom := camera_zoom(spread)
	_shake = move_toward(_shake, 0.0, delta * 2.5)
	var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * 0.4
	camera.position = _cam_target + camera_offset * zoom + jitter
	# Точка взгляда чуть ниже центра: сверху остаётся место под карточки игроков.
	camera.look_at(_cam_target + Vector3(0, 0, 0.35) + jitter * 0.5)


# --- Помощники для арен -----------------------------------------------------------

const VIGNETTE_SHADER: Shader = preload("res://art/shaders/vignette.gdshader")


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
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = top
	sm.sky_horizon_color = horizon
	sm.ground_horizon_color = horizon.lerp(ground, 0.5)
	sm.ground_bottom_color = ground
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
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 40.0
	add_vignette()


## Плоский цилиндр (диск) — основа для полов.
static func disc(radius: float, height: float, segments: int = 64, bottom_scale: float = 1.0) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius * bottom_scale
	c.height = height
	c.radial_segments = segments
	return c
