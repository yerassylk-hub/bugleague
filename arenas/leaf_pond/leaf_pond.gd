extends Node3D
## Арена «Листок над лужей». Строит декор, двигает камеру, ведёт раунды.
## Раундами управляет только хост (или единственный компьютер), остальным шлёт события по сети.

const WATER_SHADER: Shader = preload("res://art/shaders/water.gdshader")

@export var leaf_radius: float = 8.0
## Длительность раунда в секундах; по истечении — ничья.
@export var round_duration: float = 75.0
@export var countdown_from: int = 3
@export var restart_delay: float = 3.5
@export var camera_offset: Vector3 = Vector3(0, 14.0, 9.5)

@onready var bugs_root: Node3D = $Bugs
@onready var spawner: MultiplayerSpawner = $BugSpawner
@onready var bounds: Area3D = $Bounds
@onready var camera: Camera3D = $Camera3D
@onready var sun: DirectionalLight3D = $Sun
@onready var hud: Hud = $HUD

var _alive: Array[int] = []
var _fighting: bool = false
var _started: bool = false
var _wait: float = 0.0
var _time_left: float = 0.0
var _last_second: int = -1
var _cam_target: Vector3 = Vector3.ZERO
var _shake: float = 0.0
var _t: float = 0.0
var _floaters: Array[Node3D] = []
var _reeds: Array[Node3D] = []


func _ready() -> void:
	spawner.spawn_function = _spawn_bug
	bounds.body_exited.connect(_on_body_exited)
	GameManager.peer_left.connect(_on_peer_left)
	_build_world()
	if not multiplayer.is_server():
		GameManager.notify_arena_ready()


func _process(delta: float) -> void:
	_t += delta
	_update_camera(delta)
	for f in _floaters:
		f.position.y = -0.3 + sin(_t * 1.2 + float(f.get_meta("phase"))) * 0.06
		f.rotation.y += delta * 0.05
	for r in _reeds:
		r.rotation.z = sin(_t * 0.9 + float(r.get_meta("phase"))) * 0.05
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
		if _time_left <= 0.0:
			_end_round(0, true)


## Тряска камеры (вызывается эффектами через группу «arena»).
func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


# --- Раунды (только на хосте) ------------------------------------------------------

func _start_round() -> void:
	_fighting = false
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b != null:
			b.is_out = true
		c.queue_free()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var points := get_tree().get_nodes_in_group("spawn_points")
	var ids: Array = GameManager.players.keys()
	ids.sort()
	_alive.clear()
	for i in ids.size():
		var pid: int = ids[i]
		var info: Dictionary = GameManager.players[pid]
		var p := points[i % points.size()] as Node3D
		spawner.spawn({"pid": pid, "bug": info["bug"], "peer": info["peer"], "pos": p.global_position})
		_alive.append(pid)
	_set_controls(false)
	_time_left = round_duration
	_last_second = ceili(_time_left)
	_show_timer.rpc(_last_second)
	await get_tree().create_timer(0.6).timeout
	for n in range(countdown_from, 0, -1):
		if not is_inside_tree():
			return
		_announce.rpc(str(n), Color.WHITE, false)
		await get_tree().create_timer(0.75).timeout
	if not is_inside_tree():
		return
	_announce.rpc("БОЙ!", Color(1, 0.85, 0.2), false)
	_set_controls(true)
	_fighting = true


func _spawn_bug(data: Variant) -> Node:
	var d: Dictionary = data
	var bug: BaseBug = BugCatalog.scene(d["bug"]).instantiate()
	var pos: Vector3 = d["pos"]
	bug.name = "Bug%d" % int(d["pid"])
	bug.player_id = d["pid"]
	bug.peer_id = d["peer"]
	bug.position = pos
	bug.facing_yaw = atan2(-pos.x, -pos.z)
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
	var b := bugs_root.get_node_or_null("Bug%d" % pid) as BaseBug
	if b != null:
		b.knock_out()


func _on_knocked_out(pid: int) -> void:
	if not multiplayer.is_server():
		return
	_alive.erase(pid)
	if not _fighting:
		return
	if _alive.is_empty() or (_alive.size() == 1 and GameManager.players.size() > 1):
		_end_round(_alive[0] if _alive.size() == 1 else 0, false)


func _end_round(winner: int, timed_out: bool) -> void:
	_fighting = false
	_set_controls(false)
	GameManager.add_win(winner)
	_round_over.rpc(winner, timed_out)
	await get_tree().create_timer(restart_delay).timeout
	if is_inside_tree():
		_start_round()


@rpc("authority", "call_local", "reliable")
func _announce(text: String, color: Color, long: bool) -> void:
	hud.show_banner(text, color, long)


@rpc("authority", "call_local", "reliable")
func _show_timer(seconds: int) -> void:
	hud.set_timer(seconds)


@rpc("authority", "call_local", "reliable")
func _round_over(winner: int, timed_out: bool) -> void:
	if winner == 0:
		hud.show_banner("ВРЕМЯ ВЫШЛО!\nНИЧЬЯ" if timed_out else "НИЧЬЯ!", Color(0.85, 0.9, 1.0), true)
		return
	hud.show_banner("ИГРОК %d\nПОБЕДИЛ!" % winner, GameManager.player_color(winner), true)
	var b := bugs_root.get_node_or_null("Bug%d" % winner) as BaseBug
	if b != null:
		b.model.play("victory")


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
	_cam_target = _cam_target.lerp(center * 0.35, 1.0 - exp(-2.0 * delta))
	var zoom := clampf(0.85 + spread / 22.0, 0.85, 1.15)
	_shake = move_toward(_shake, 0.0, delta * 2.5)
	var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * 0.4
	camera.position = _cam_target + camera_offset * zoom + jitter
	camera.look_at(_cam_target + Vector3(0, 0, 0.6) + jitter * 0.5)


# --- Мир -------------------------------------------------------------------------

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.35, 0.62, 0.95)
	sm.sky_horizon_color = Color(0.78, 0.9, 0.98)
	sm.ground_horizon_color = Color(0.5, 0.75, 0.85)
	sm.ground_bottom_color = Color(0.2, 0.45, 0.6)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.62, 0.75)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.9
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.0

	# Вода.
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(160, 160)
	plane.subdivide_width = 80
	plane.subdivide_depth = 80
	water.mesh = plane
	var wm := ShaderMaterial.new()
	wm.shader = WATER_SHADER
	wm.set_shader_parameter("leaf_radius", leaf_radius)
	water.material_override = wm
	water.position.y = -0.35
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)

	# Лист: круглая площадка, кончик, черешок, прожилки.
	var leaf := Node3D.new()
	leaf.name = "Leaf"
	add_child(leaf)
	var green := Color(0.36, 0.72, 0.26)
	var vein := Color(0.5, 0.84, 0.36)
	var top := CylinderMesh.new()
	top.top_radius = leaf_radius + 0.25
	top.bottom_radius = leaf_radius
	top.height = 0.3
	top.radial_segments = 64
	Decor.mesh(leaf, top, green, Vector3(0, -0.15, 0))
	var tip := CylinderMesh.new()
	tip.top_radius = 3.6
	tip.bottom_radius = 3.4
	tip.height = 0.28
	tip.radial_segments = 4
	Decor.mesh(leaf, tip, green, Vector3(0, -0.16, -leaf_radius + 0.2), Vector3(0.5, 1, 1))
	Decor.mesh(leaf, BugModel.capsule(0.28, 5.0), Color(0.5, 0.68, 0.26), Vector3(0, -0.2, leaf_radius + 1.8), Vector3.ONE, Vector3(90, 0, 0))
	var mid := BoxMesh.new()
	mid.size = Vector3(0.22, 0.05, leaf_radius * 2.0 + 1.5)
	Decor.mesh(leaf, mid, vein, Vector3(0, 0.01, -0.75), Vector3.ONE, Vector3.ZERO, 0.1, false)
	var r := leaf_radius - 0.6
	for i in 5:
		var s := Vector3(0, 0, lerpf(4.8, -5.2, i / 4.0))
		for side: float in [-1.0, 1.0]:
			var d := Vector3(side * 0.77, 0, -0.64).normalized()
			var sd := s.dot(d)
			var length := -sd + sqrt(sd * sd - s.length_squared() + r * r)
			var box := BoxMesh.new()
			box.size = Vector3(0.14, 0.04, length)
			Decor.mesh(leaf, box, vein, s + d * length * 0.5 + Vector3(0, 0.01, 0), Vector3.ONE,
				Vector3(0, rad_to_deg(atan2(d.x, d.z)), 0), 0.1, false)

	# Капли росы — препятствия.
	Decor.dew_drop(self, Vector3(-4.6, 0, 1.2), 0.7)
	Decor.dew_drop(self, Vector3(4.4, 0, -1.0), 0.6)
	Decor.dew_drop(self, Vector3(0.6, 0, -5.4), 0.5)

	# Кувшинки, цветы и камыши вокруг (одинаковые на всех компьютерах).
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 10:
		var a := TAU * i / 10.0 + rng.randf_range(-0.2, 0.2)
		var dist := rng.randf_range(leaf_radius + 4.0, leaf_radius + 13.0)
		var pad := Decor.lily_pad(self, Vector3(cos(a) * dist, -0.3, sin(a) * dist), rng.randf_range(1.4, 2.8))
		pad.set_meta("phase", rng.randf() * TAU)
		if i % 3 == 0:
			Decor.flower(pad, Vector3(0.3, 0.1, 0.2), rng.randf_range(0.9, 1.3), Color.from_hsv(rng.randf_range(0.85, 1.0), 0.45, 1.0))
		_floaters.append(pad)
	for i in 26:
		var a := rng.randf_range(PI * 1.05, PI * 1.95)
		var dist := rng.randf_range(leaf_radius + 7.0, leaf_radius + 16.0)
		_reeds.append(Decor.reed(self, Vector3(cos(a) * dist * 1.5, -0.4, sin(a) * dist), rng.randf_range(4.0, 8.0), rng))
