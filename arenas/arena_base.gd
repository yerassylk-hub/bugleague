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
## Угрозы из мира людей (капли, кроссовок) — HazardDirector (hazards/), арена может
## отреагировать на удар в `on_hazard_impact(pos, strength)`.
## Раунд, закончившийся вылетом, показывает замедленный повтор последних секунд.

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

@export_group("Повтор")
## Показывать замедленный повтор последнего удара в конце раунда.
@export var replay_enabled: bool = true
## Сколько последних секунд боя показывать.
@export var replay_length: float = 1.8
## Скорость повтора (0.4 — в 2,5 раза медленнее).
@export var replay_speed: float = 0.4
## Пауза между «PLAYER N WINS» и началом повтора.
@export var replay_delay: float = 1.1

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
var _cam_zoom: float = 1.18
var _shake: float = 0.0
var _t: float = 0.0
var _hill: Node3D
var _hill_pos: Vector3 = Vector3.ZERO
var _hill_timer: float = 0.0
var _hill_points: Dictionary = {}
var _hill_sync: float = 0.0
var _shrink_ring: MeshInstance3D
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
var _replay_ui: CanvasLayer


func _ready() -> void:
	spawner.spawn_function = _spawn_bug
	bounds.body_exited.connect(_on_body_exited)
	GameManager.peer_left.connect(_on_peer_left)
	build_world()
	hazards = HazardDirector.new()
	add_child(hazards)
	hazards.floor_radius = floor_radius
	hazards.hazard_impact.connect(on_hazard_impact)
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
		if GameManager.mode == "king":
			_update_hill(delta)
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
		arena_physics(b, delta)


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
	_set_controls(false)
	_time_left = round_duration
	_last_second = ceili(_time_left)
	_show_timer.rpc(_last_second)
	if GameManager.mode == "king":
		_move_hill()
	_announce.rpc(map_title, UiStyle.CREAM, false)
	await get_tree().create_timer(1.3).timeout
	for n in range(countdown_from, 0, -1):
		if not is_inside_tree():
			return
		_announce.rpc(str(n), UiStyle.CREAM, false)
		await get_tree().create_timer(0.75).timeout
	if not is_inside_tree():
		return
	_announce.rpc("FIGHT!", UiStyle.ACCENT, false)
	_set_controls(true)
	_fighting = true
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
	if GameManager.mode == "king":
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
	var best: Node3D = null
	var best_d := -1.0
	for p: Node in get_tree().get_nodes_in_group("spawn_points"):
		var m := p as Node3D
		var d := m.global_position.distance_to(_hill_pos)
		if d > best_d:
			best_d = d
			best = m
	_spawn_player(pid, best.global_position)


func _on_time_up() -> void:
	if GameManager.mode != "king":
		_end_round(0, true)
		return
	var winner := 0
	var best := 0.0
	var tie := false
	for pid: int in _hill_points:
		var p: float = _hill_points[pid]
		if p > best + 0.01:
			best = p
			winner = pid
			tie = false
		elif absf(p - best) <= 0.01 and p > 0.0:
			tie = true
	_end_round(0 if tie else winner, true)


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
	var wait := restart_delay
	if replay:
		wait = replay_delay + replay_length / replay_speed + 1.2
	await get_tree().create_timer(wait).timeout
	if is_inside_tree():
		GameManager.next_round()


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
	_recording = false
	if _wants_replay(timed_out):
		_start_replay_later()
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
	var zoom := clampf(1.18 + spread / 26.0, 1.18, 1.4)
	var goal := center * 0.35
	if _replay_t >= 0.0:
		# Повтор: камера наезжает на место решающего удара.
		goal = _replay_focus
		zoom = 0.72
	_cam_target = _cam_target.lerp(goal, 1.0 - exp(-2.0 * delta))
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


func _started_visual() -> bool:
	return bugs_root.get_child_count() > 0


func _start_replay_later() -> void:
	if _rec.size() < 10:
		return
	await get_tree().create_timer(replay_delay).timeout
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
	_replay_focus = Vector3(_replay_focus.x, 0, _replay_focus.z) * 0.8
	bugs_root.visible = false
	_replay_t = 0.0
	_show_replay_ui(true)
	hud.show_banner("REPLAY", UiStyle.CREAM, false)


func _update_replay(delta: float) -> void:
	if _replay_t < 0.0:
		return
	_replay_t += delta * replay_speed
	var f := _replay_t * Engine.physics_ticks_per_second
	var i := int(f)
	if i >= _rec.size() - 1:
		_end_replay()
		return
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
		if pid == _replay_ko_pid:
			# Камера ведёт того, кто сейчас вылетит.
			_replay_focus = Vector3(g.position.x, 0, g.position.z) * 0.8
		# Резкая смена скорости = по жуку попали: та же вспышка, что и в бою.
		var dv: Vector3 = (fb["vel"] as Vector3) - (fa["vel"] as Vector3)
		if dv.length() > 5.0 and g.model != null and not g.has_meta("hit_%d" % i):
			g.set_meta("hit_%d" % i, true)
			g.model.play("hit", dv)
			Fx.flash_light(g, g.global_position + Vector3.UP, Color(1, 0.95, 0.7), 3.0, 5.0, 0.25)


func _end_replay() -> void:
	_replay_t = -1.0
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
		tag.text = "● REPLAY  ×%.1f" % replay_speed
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
