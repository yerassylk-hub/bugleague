extends ArenaBase
## Арена режима BUG BALL: футбольное поле на газоне, бортики из щепок, двое ворот.
## Команды: нечётные игроки (P1, P3) — красные, защищают левые ворота; чётные (P2, P4) — синие.
## Мяч толкается телом (настоящие столкновения) или пинается атакой. Кто первым забьёт goals_to_win — победил.

@export var half_length: float = 8.5
@export var half_width: float = 5.0
@export var goal_half: float = 1.8
@export var goal_depth: float = 1.6
@export var goals_to_win: int = 3
@export var kick_power: float = 2.4
## Насколько далеко (от края тела) жук достаёт до мяча ногой.
@export var kick_reach: float = 0.9

const BALL_SCRIPT: Script = preload("res://arenas/pitch/soccer_ball.gd")

var ball: RigidBody3D
var _goals: Array[int] = [0, 0]
var _scoring: bool = false


func _init() -> void:
	arena_scale = 1.0  # у режима свои размеры, общее растяжение арен не нужно
	edge_grip = 0.0  # своя физика края у режима
	map_title = "BACKYARD CUP"
	floor_radius = 30.0
	round_duration = 120.0
	camera_offset = Vector3(0, 15.5, 10.8)


static func team_of(pid: int) -> int:
	return (pid - 1) % 2


static func team_color(team: int) -> Color:
	return GameManager.player_color(team + 1)


static func team_name(team: int) -> String:
	return "RED" if team == 0 else "BLUE"


func uses_respawn() -> bool:
	return true


func is_on_floor(_pos: Vector3) -> bool:
	return true


func camera_focus(center: Vector3, _alive_bugs: Array[BaseBug]) -> Vector3:
	var b := ball.global_position if ball != null else Vector3.ZERO
	return center * 0.2 + b * 0.3


## Бонусы — только внутри поля, а не на газоне за бортиками.
func random_pickup_spot() -> Vector3:
	return Vector3(randf_range(-half_length + 1.5, half_length - 1.5), 0, randf_range(-half_width + 1.0, half_width - 1.0))


func pickup_spot_ok(p: Vector3) -> bool:
	return absf(p.x) < half_length - 1.0 and absf(p.z) < half_width - 0.8 and absf(p.x) > 1.0


func camera_zoom(_spread: float) -> float:
	return 1.18


func respawn_point(pid: int) -> Vector3:
	var side := -1.0 if team_of(pid) == 0 else 1.0
	return Vector3(side * (half_length - 2.0), 0, 0)


func on_round_start() -> void:
	_goals = [0, 0]
	_scoring = false
	ball.reset(Vector3(0, 0, 0))
	_sync_goals.rpc(_goals)


func on_bug_attacked(bug: BaseBug) -> void:
	var to_ball := ball.global_position - bug.global_position
	to_ball.y = 0.0
	if to_ball.length() > bug.body_radius + 0.5 + kick_reach:
		return
	var facing := bug.get_facing()
	if to_ball.length() > 0.01 and facing.angle_to(to_ball) > deg_to_rad(80.0):
		return
	var dir := (to_ball.normalized() * 0.6 + facing * 0.4).normalized()
	var run := maxf(bug.linear_velocity.dot(facing), 0.0)
	ball.apply_central_impulse(dir * (kick_power + run * 0.12))


func rules_tick(_delta: float) -> void:
	if _scoring:
		return
	var x := ball.global_position.x
	if absf(x) > half_length + 0.55:
		_on_goal(0 if x > 0.0 else 1)
		return
	if _time_left <= 0.0:
		if _goals[0] == _goals[1]:
			end_round_team([], "TIME'S UP!\nDRAW", UiStyle.CREAM)
		else:
			_team_wins(0 if _goals[0] > _goals[1] else 1)


func _on_goal(team: int) -> void:
	_scoring = true
	_goals[team] += 1
	_sync_goals.rpc(_goals)
	announce("GOAL!", team_color(team), false)
	shake(0.8)
	if _goals[team] >= goals_to_win:
		await get_tree().create_timer(1.0, false).timeout
		if is_inside_tree():
			_team_wins(team)
		return
	await get_tree().create_timer(1.4, false).timeout
	if not is_inside_tree():
		return
	_kickoff()


## После гола: мяч в центр, все жуки на свои места, отсчёт 3-2-1 и разводка. Таймер стоит.
func _kickoff() -> void:
	var time_keep := _time_left
	_set_controls(false)
	ball.reset(Vector3.ZERO)
	for pid: int in GameManager.players:
		var b := bugs_root.get_node_or_null("Bug%d" % pid) as BaseBug
		var p := kickoff_point(pid)
		if b != null and not b.is_out:
			b.teleport(p)
		elif b == null:
			_spawn_player(pid, p)
	await get_tree().create_timer(0.6, false).timeout
	for n in range(countdown_from, 0, -1):
		if not is_inside_tree():
			return
		_time_left = time_keep
		announce(str(n), UiStyle.CREAM, false)
		await get_tree().create_timer(0.75, false).timeout
	if not is_inside_tree():
		return
	_time_left = time_keep
	ball.reset(Vector3.ZERO)
	announce("GO!", UiStyle.ACCENT, false)
	_set_controls(true)
	_scoring = false


## Исходное место игрока: та же точка появления, что и в начале раунда.
func kickoff_point(pid: int) -> Vector3:
	var points := get_tree().get_nodes_in_group("spawn_points")
	var ids: Array = GameManager.players.keys()
	ids.sort()
	var i := ids.find(pid)
	if points.is_empty() or i < 0:
		return respawn_point(pid)
	return (points[i % points.size()] as Node3D).global_position


func _team_wins(team: int) -> void:
	var pids: Array = []
	for pid: int in GameManager.players:
		if team_of(pid) == team:
			pids.append(pid)
	end_round_team(pids, "%s TEAM\nWINS!" % team_name(team), team_color(team))


@rpc("authority", "call_local", "reliable")
func _sync_goals(goals: Array) -> void:
	_goals = [int(goals[0]), int(goals[1])]
	show_scoreline(_goals[0], _goals[1], team_color(0), team_color(1))


# --- Мир -----------------------------------------------------------------------------

func build_world() -> void:
	make_environment(Color(0.36, 0.6, 0.95), Color(0.86, 0.92, 0.9), Color(0.3, 0.48, 0.26), Color(0.6, 0.64, 0.72))
	sun.rotation_degrees = Vector3(-55, -30, 0)

	var ground := PlaneMesh.new()
	ground.size = Vector2(160, 160)
	Decor.mesh(self, ground, Color(0.36, 0.56, 0.3), Vector3(0, -0.05, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)

	# Поле: полосатый газон и меловая разметка.
	var field := Node3D.new()
	field.name = "Field"
	add_child(field)
	floor_node = field
	var stripes := 8
	var sw := half_length * 2.0 / stripes
	for i in stripes:
		var b := BoxMesh.new()
		b.size = Vector3(sw, 0.04, half_width * 2.0)
		var c := Color(0.42, 0.68, 0.34) if i % 2 == 0 else Color(0.38, 0.63, 0.31)
		Decor.mesh(field, b, c, Vector3(-half_length + sw * (i + 0.5), -0.02, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)
	var chalk := Color(0.96, 0.97, 0.93)
	var mid := BoxMesh.new()
	mid.size = Vector3(0.12, 0.02, half_width * 2.0)
	Decor.mesh(field, mid, chalk, Vector3(0, 0.01, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)
	var circle := TorusMesh.new()
	circle.inner_radius = 1.9
	circle.outer_radius = 2.02
	circle.rings = 48
	Decor.mesh(field, circle, chalk, Vector3(0, 0.0, 0), Vector3(1, 0.1, 1), Vector3.ZERO, 0.0, false)
	for side: float in [-1.0, 1.0]:
		var box_line := BoxMesh.new()
		box_line.size = Vector3(0.12, 0.02, goal_half * 2.0 + 2.0)
		Decor.mesh(field, box_line, chalk, Vector3(side * (half_length - 2.2), 0.01, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)
		for zs: float in [-1.0, 1.0]:
			var edge := BoxMesh.new()
			edge.size = Vector3(2.2, 0.02, 0.12)
			Decor.mesh(field, edge, chalk, Vector3(side * (half_length - 1.1), 0.01, zs * (goal_half + 1.0)), Vector3.ONE, Vector3.ZERO, 0.0, false)

	# Бортики — щепки: длинные стороны целиком, торцы с проёмом под ворота.
	var wood := Color(0.62, 0.44, 0.28)
	var t := 0.6
	_wall(Vector3(0, 0, -half_width - t * 0.5), Vector3(half_length * 2.0 + t * 2.0, 1.0, t), wood)
	_wall(Vector3(0, 0, half_width + t * 0.5), Vector3(half_length * 2.0 + t * 2.0, 1.0, t), wood)
	var seg := half_width - goal_half
	for side: float in [-1.0, 1.0]:
		for zs: float in [-1.0, 1.0]:
			_wall(Vector3(side * (half_length + t * 0.5), 0, zs * (goal_half + seg * 0.5)), Vector3(t, 1.0, seg), wood)
		# Ворота: задняя стенка, боковины, белые штанги и сетка.
		var back_x := side * (half_length + goal_depth + 0.15)
		_wall(Vector3(back_x, 0, 0), Vector3(0.3, 1.0, goal_half * 2.0 + 0.6), Color(0.9, 0.9, 0.92))
		for zs: float in [-1.0, 1.0]:
			_wall(Vector3(side * (half_length + goal_depth * 0.5), 0, zs * (goal_half + 0.15)), Vector3(goal_depth, 1.0, 0.3), Color(0.9, 0.9, 0.92))
			Decor.mesh(self, BugModel.capsule(0.14, 1.8), Color(1, 1, 1), Vector3(side * half_length, 0.9, zs * goal_half))
		var bar := BugModel.capsule(0.12, goal_half * 2.0 + 0.2)
		Decor.mesh(self, bar, Color(1, 1, 1), Vector3(side * half_length, 1.75, 0), Vector3.ONE, Vector3(90, 0, 0))
		var net := MeshInstance3D.new()
		var nb := BoxMesh.new()
		nb.size = Vector3(goal_depth, 1.6, goal_half * 2.0)
		net.mesh = nb
		var nm := StandardMaterial3D.new()
		nm.albedo_color = Color(1, 1, 1, 0.22)
		nm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		nm.cull_mode = BaseMaterial3D.CULL_DISABLED
		net.material_override = nm
		net.position = Vector3(side * (half_length + goal_depth * 0.5), 0.8, 0)
		net.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(net)
		var tint := BoxMesh.new()
		tint.size = Vector3(goal_depth, 0.03, goal_half * 2.0)
		Decor.mesh(self, tint, team_color(0 if side < 0.0 else 1).lerp(Color.WHITE, 0.45), Vector3(side * (half_length + goal_depth * 0.5), 0.0, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)

	# Мяч (есть на всех компьютерах с одним именем — позицию синхронизирует хост).
	ball = BALL_SCRIPT.new()
	ball.name = "Ball"
	add_child(ball)

	# Зрители: цветы и камыши вокруг.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for i in 10:
		var x := rng.randf_range(-16, 16)
		Decor.flower(self, Vector3(x, rng.randf_range(0.2, 1.2), rng.randf_range(-14, -8)), rng.randf_range(1.6, 2.4),
			Color.from_hsv(rng.randf_range(0.0, 1.0), 0.4, 1.0))
	for i in 24:
		Decor.reed(self, Vector3(rng.randf_range(-26, 26), 0.0, rng.randf_range(-22, -9)), rng.randf_range(4.0, 8.0), rng)


func _wall(pos: Vector3, size: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = pos + Vector3(0, size.y * 0.5 - 0.1, 0)
	add_child(body)
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	body.add_child(shape)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.6
	body.physics_material_override = pm
	var mesh := BoxMesh.new()
	mesh.size = size
	Decor.mesh(body, mesh, color, Vector3.ZERO, Vector3.ONE, Vector3.ZERO, 0.15)


## Угрозы (дождь, кроссовок) только для CLASSIC/PVP.
func uses_hazards() -> bool:
	return false
