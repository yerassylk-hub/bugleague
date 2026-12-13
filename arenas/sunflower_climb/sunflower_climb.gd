extends ArenaBase
## Арена режима SUNFLOWER CLIMB: гонка вверх по стеблю подсолнуха (камера сверху, «вверх» = −Z).
## Препятствия — настоящие физические тела: вращающиеся листья сметают жуков, семечки ездят поперёк,
## в стебле дырки, ближе к цветку — узкий мостик. Упал — появляешься на последней пройденной отметке.
## Кто первым добежит до серединки цветка — победил. Время вышло — побеждает самый высокий.

@export var half_width: float = 3.0
@export var start_z: float = 4.0
@export var finish_z: float = -61.5
@export var finish_radius: float = 3.4
@export var bridge_from: float = -51.5
@export var bridge_to: float = -58.5
@export var bridge_half: float = 0.95

## Отметки (чекпоинты) по Z.
const CHECKPOINTS: Array[float] = [3.0, -13.5, -26.0, -38.5, -50.0]
## Дырки в стебле: [x0, x1, z_near, z_far] (z_near > z_far).
const HOLES: Array[Array] = [[-0.8, 3.2, -17.0, -19.0], [-3.2, 0.8, -21.4, -23.4]]

var _clock: float = 0.0
var _sync_t: float = 0.0
var _progress_t: float = 0.0
## Обычные «дворники»-листья: [тело, центр, длина, скорость].
var _sweepers: Array[Array] = []
## Семечки-ползунки: [тело, z, амплитуда, скорость, фаза].
var _sliders: Array[Array] = []
var _best_cp: Dictionary = {}


func _init() -> void:
	arena_scale = 1.0  # у режима свои размеры, общее растяжение арен не нужно
	edge_grip = 0.0  # своя физика края у режима
	map_title = "SUNFLOWER CLIMB"
	floor_radius = 100.0
	round_duration = 100.0
	camera_offset = Vector3(0, 13.5, 9.5)


func is_on_floor(pos: Vector3) -> bool:
	var p := Vector2(pos.x, pos.z)
	if p.distance_to(Vector2(0, finish_z - finish_radius + 0.6)) <= finish_radius:
		return true
	if pos.z > start_z + 1.6 or pos.z < finish_z:
		return false
	var hw := bridge_half if (pos.z < bridge_from and pos.z > bridge_to) else half_width
	if absf(pos.x) > hw:
		return false
	for h in HOLES:
		if pos.x > float(h[0]) and pos.x < float(h[1]) and pos.z < float(h[2]) and pos.z > float(h[3]):
			return false
	return true


func uses_respawn() -> bool:
	return true


func uses_pickups() -> bool:
	return false


func respawn_point(pid: int) -> Vector3:
	var cp := int(_best_cp.get(pid, 0))
	return Vector3((pid - 2.5) * 1.1, 0, CHECKPOINTS[cp])


func camera_focus(center: Vector3, alive_bugs: Array[BaseBug]) -> Vector3:
	var lead := center.z
	for b in alive_bugs:
		lead = minf(lead, b.global_position.z)
	return Vector3(0, 0, lerpf(center.z, lead, 0.55) - 1.0)


func camera_zoom(spread: float) -> float:
	return clampf(1.15 + spread / 28.0, 1.15, 1.55)


func on_round_start() -> void:
	_best_cp.clear()
	for pid: int in GameManager.players:
		_best_cp[pid] = 0


func rules_tick(delta: float) -> void:
	var progress: Dictionary = {}
	var best_pid := 0
	var best_z := INF
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b == null or b.is_out:
			continue
		var z := b.global_position.z
		var pid := b.player_id
		for i in range(CHECKPOINTS.size() - 1, 0, -1):
			if z < CHECKPOINTS[i] and i > int(_best_cp.get(pid, 0)):
				_best_cp[pid] = i
				_cp_reached.rpc(pid, i)
				break
		if z < finish_z + 1.2 and Vector2(b.global_position.x, z).distance_to(Vector2(0, finish_z - finish_radius + 0.6)) < finish_radius - 0.6:
			finish_round(pid)
			return
		progress[pid] = clampf((start_z - z) / (start_z - finish_z), 0.0, 1.0)
		if z < best_z:
			best_z = z
			best_pid = pid
	_progress_t -= delta
	if _progress_t <= 0.0:
		_progress_t = 0.2
		_sync_progress.rpc(progress)
	if _time_left <= 0.0:
		finish_round(best_pid)


func time_up_winner() -> int:
	return 0


@rpc("authority", "call_local", "reliable")
func _cp_reached(pid: int, _index: int) -> void:
	var b := bugs_root.get_node_or_null("Bug%d" % pid) as BaseBug
	if b != null:
		Fx.ring(self, b.global_position + Vector3(0, 0.1, 0), GameManager.player_color(pid), 1.6)
		Fx.burst(self, b.global_position + Vector3(0, 0.6, 0), UiStyle.ACCENT, 10, 3.0)


@rpc("authority", "call_local", "unreliable_ordered")
func _sync_progress(progress: Dictionary) -> void:
	show_progress(progress)


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_clock(t: float) -> void:
	_clock = t


# --- Препятствия (двигаются на всех компьютерах; толкают жуков — на сервере) --------

func _physics_process(delta: float) -> void:
	super(delta)
	_clock += delta
	for s in _sweepers:
		var body := s[0] as AnimatableBody3D
		body.rotation.y = _clock * float(s[3])
	for s in _sliders:
		var body := s[0] as AnimatableBody3D
		body.position.x = sin(_clock * float(s[3]) + float(s[4])) * float(s[2])
	if multiplayer.is_server() and GameManager.online:
		_sync_t -= delta
		if _sync_t <= 0.0:
			_sync_t = 1.0
			_sync_clock.rpc(_clock)


func _sweeper(center: Vector3, length: float, speed: float) -> void:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = true
	body.position = center
	add_child(body)
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(length, 1.0, 0.45)
	shape.shape = bs
	shape.position.y = 0.4
	body.add_child(shape)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.9
	body.physics_material_override = pm
	# Лист: вытянутый эллипс с прожилкой, в центре — узелок стебля.
	Decor.mesh(body, BugModel.ball(0.5), Color(0.38, 0.66, 0.28), Vector3(0, 0.4, 0), Vector3(length, 0.6, 0.8), Vector3.ZERO, 0.3)
	var vein := BoxMesh.new()
	vein.size = Vector3(length * 0.9, 0.05, 0.06)
	Decor.mesh(body, vein, Color(0.55, 0.8, 0.42), Vector3(0, 0.72, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)
	Decor.mesh(body, BugModel.ball(0.42), Color(0.3, 0.52, 0.22), Vector3(0, 0.5, 0), Vector3(1, 1.1, 1))
	_sweepers.append([body, center, length, speed])


func _slider(z: float, amp: float, speed: float, phase: float) -> void:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = true
	body.position = Vector3(0, 0, z)
	add_child(body)
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.5, 1.0, 1.0)
	shape.shape = bs
	shape.position.y = 0.4
	body.add_child(shape)
	# Семечка подсолнуха: тёмная, с белыми полосками.
	Decor.mesh(body, BugModel.ball(0.5), Color(0.18, 0.16, 0.16), Vector3(0, 0.45, 0), Vector3(1.6, 0.9, 1.05), Vector3.ZERO, 0.5)
	for i in 3:
		var stripe := BoxMesh.new()
		stripe.size = Vector3(1.3, 0.04, 0.08)
		Decor.mesh(body, stripe, Color(0.92, 0.9, 0.85), Vector3(0, 0.86, (i - 1) * 0.25), Vector3.ONE, Vector3.ZERO, 0.0, false)
	_sliders.append([body, z, amp, speed, phase])


# --- Мир -----------------------------------------------------------------------------

func build_world() -> void:
	make_environment(Color(0.32, 0.6, 0.96), Color(0.88, 0.93, 0.95), Color(0.36, 0.56, 0.3), Color(0.6, 0.64, 0.72), 0.84)
	sun.rotation_degrees = Vector3(-58, -25, 0)
	sun.directional_shadow_max_distance = 60.0

	# Сад далеко внизу.
	var ground := PlaneMesh.new()
	ground.size = Vector2(260, 260)
	Decor.mesh(self, ground, Color(0.38, 0.58, 0.3), Vector3(0, -16.0, -30.0), Vector3.ONE, Vector3.ZERO, 0.0, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for i in 14:
		Decor.flower(self, Vector3(rng.randf_range(-30, 30), -15.5, rng.randf_range(-80, 10)), rng.randf_range(3.0, 5.0),
			Color.from_hsv(rng.randf_range(0.0, 1.0), 0.4, 1.0))

	# Стебель: полосы поперёк, с вырезами под дырки и узким мостиком.
	var stem := Node3D.new()
	stem.name = "Stem"
	add_child(stem)
	floor_node = stem
	var step := 0.5
	var z := start_z + 1.6
	var i := 0
	while z > finish_z:
		var zc := z - step * 0.5
		var hw := bridge_half if (zc < bridge_from and zc > bridge_to) else half_width
		var cuts: Array[Vector2] = [Vector2(-hw, hw)]
		for h in HOLES:
			if zc < float(h[2]) and zc > float(h[3]):
				var nxt: Array[Vector2] = []
				for seg in cuts:
					if float(h[0]) > seg.x:
						nxt.append(Vector2(seg.x, minf(float(h[0]), seg.y)))
					if float(h[1]) < seg.y:
						nxt.append(Vector2(maxf(float(h[1]), seg.x), seg.y))
				cuts = nxt
		var col := Color(0.45, 0.72, 0.32) if i % 2 == 0 else Color(0.42, 0.68, 0.3)
		for seg in cuts:
			if seg.y - seg.x < 0.05:
				continue
			var b := BoxMesh.new()
			b.size = Vector3(seg.y - seg.x, 0.7, step)
			Decor.mesh(stem, b, col, Vector3((seg.x + seg.y) * 0.5, -0.36, zc), Vector3.ONE, Vector3.ZERO, 0.15, false)
		z -= step
		i += 1
	# Бороздка по центру стебля и края-«рёбра».
	for side: float in [-1.0, 1.0]:
		var rib := BoxMesh.new()
		rib.size = Vector3(0.12, 0.04, start_z - bridge_from)
		Decor.mesh(stem, rib, Color(0.55, 0.82, 0.42), Vector3(side * 1.6, 0.0, (start_z + bridge_from) * 0.5), Vector3.ONE, Vector3.ZERO, 0.0, false)

	# Цветок на финише: серединка с семечками и жёлтые лепестки вокруг.
	var head := Node3D.new()
	head.position = Vector3(0, 0, finish_z - finish_radius + 0.6)
	add_child(head)
	for k in 16:
		var a := TAU * k / 16.0
		Decor.mesh(head, BugModel.ball(1.0), Color(1.0, 0.8, 0.15), Vector3(cos(a), 0, sin(a)) * (finish_radius + 1.4) + Vector3(0, -0.4, 0),
			Vector3(1.9, 0.18, 0.75), Vector3(0, -rad_to_deg(a), 0), 0.3)
	Decor.mesh(head, disc(finish_radius, 0.7, 48), Color(0.42, 0.26, 0.14), Vector3(0, -0.36, 0), Vector3.ONE, Vector3.ZERO, 0.2)
	for k in 40:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * (finish_radius - 0.4)
		Decor.mesh(head, BugModel.ball(0.14), Color(0.25, 0.15, 0.08), Vector3(cos(a) * r, 0.02, sin(a) * r), Vector3(1, 0.4, 1.4), Vector3(0, rad_to_deg(a), 0), 0.2, false)
	# Финишная клетчатая полоса.
	for k in 12:
		for row in 2:
			var sq := BoxMesh.new()
			sq.size = Vector3(0.5, 0.03, 0.5)
			var white := (k + row) % 2 == 0
			Decor.mesh(self, sq, Color(0.97, 0.97, 0.95) if white else Color(0.12, 0.12, 0.14),
				Vector3(-2.75 + k * 0.5, 0.01, finish_z + 1.2 - row * 0.5), Vector3.ONE, Vector3.ZERO, 0.0, false)

	# Отметки-флажки на чекпоинтах.
	for k in range(1, CHECKPOINTS.size()):
		for side: float in [-1.0, 1.0]:
			var x := side * ((bridge_half if (CHECKPOINTS[k] < bridge_from and CHECKPOINTS[k] > bridge_to) else half_width) + 0.25)
			Decor.mesh(self, BugModel.capsule(0.07, 1.8), Color(0.95, 0.95, 0.9), Vector3(x, 0.9, CHECKPOINTS[k]))
			Decor.mesh(self, BugModel.ball(0.35), UiStyle.ACCENT, Vector3(x + side * -0.3, 1.55, CHECKPOINTS[k]), Vector3(1.4, 0.8, 0.2), Vector3.ZERO, 0.3)
		var line := BoxMesh.new()
		line.size = Vector3(half_width * 2.0, 0.02, 0.15)
		Decor.mesh(self, line, Color(UiStyle.ACCENT, 1.0), Vector3(0, 0.01, CHECKPOINTS[k]), Vector3.ONE, Vector3.ZERO, 0.0, false)

	# Препятствия.
	_sweeper(Vector3(0, 0, -9.5), 5.4, 1.3)
	_slider(-29.0, 2.0, 1.6, 0.0)
	_slider(-32.5, 2.0, 1.9, 2.0)
	_slider(-35.5, 2.0, 1.4, 4.0)
	_sweeper(Vector3(-1.5, 0, -42.0), 3.4, 1.9)
	_sweeper(Vector3(1.5, 0, -46.0), 3.4, -1.7)


## Угрозы (дождь, кроссовок) только для CLASSIC/PVP.
func uses_hazards() -> bool:
	return false
