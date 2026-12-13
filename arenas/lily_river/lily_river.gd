extends ArenaBase
## Арена режима LILY RAFT (кооператив): все жуки — одна команда на одной кувшинке, которую несёт река.
## Жуки стоят по краю кувшинки и ходят только по кругу (BaseBug.rim_radius), драться нельзя.
## Атака = «ПУК» назад, в воду: кувшинку толкает в противоположную сторону. Встал слева и пукнул —
## кувшинка уехала вправо; встал сзади — она плывёт быстрее. Так все вместе рулят мимо камней, веток и брёвен.
## Две опасности: 1) колючки (репейники, ежевика, бревна с шипами) — каждое касание минус сердечко,
## у кувшинки 5 сердечек; 2) равновесие — если жуки столпились с одной стороны, кувшинка кренится,
## шкала опрокидывания растёт, и при полной шкале кувшинка переворачивается. Доплыли (таймер) — победа всем.
##
## Кувшинка всегда в центре мира (0, 0, 0), а река едет навстречу. `_rx` — где кувшинка поперёк реки,
## `_dist` — сколько проплыли. Препятствия строятся из общего зерна (seed) одинаково на всех компьютерах.

## Радиус кувшинки и окружность, по которой ходят жуки.
@export var pad_radius: float = 5.0
@export var rim_radius: float = 4.2
## Полуширина реки (от центра до берега).
@export var river_half: float = 10.5
## Скорость течения в начале и в конце раунда (м/с).
@export var flow_start: float = 3.0
@export var flow_end: float = 5.2
## Насколько один «пук» толкает кувшинку вбок и вперёд/назад.
@export var toot_side: float = 2.6
@export var toot_forward: float = 0.9
## Сердечки кувшинки.
@export var pad_hearts: int = 5
## Перекос (0 — ровно, 1 — все жуки на одном краю), с которого кувшинка начинает опрокидываться.
@export var tip_threshold: float = 0.42
## Как быстро наполняется шкала опрокидывания при сильном перекосе (за секунду) и как быстро спадает.
@export var tip_rate: float = 0.75
@export var tip_recover: float = 0.35

const WATER_CODE := """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform float flow = 0.0;
uniform float shift = 0.0;
uniform vec3 deep : source_color = vec3(0.13, 0.42, 0.52);
uniform vec3 light : source_color = vec3(0.32, 0.7, 0.76);
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 p = vec2(wp.x + shift, wp.z - flow);
	float w = n(p * vec2(0.3, 0.1) + vec2(TIME * 0.03, 0.0));
	float streak = smoothstep(0.74, 0.8, n(p * vec2(0.8, 0.12) + vec2(0.0, TIME * 0.2)));
	float foam = smoothstep(0.82, 0.9, n(p * vec2(2.2, 0.7)));
	ALBEDO = mix(deep, light, w * 0.7) + vec3(streak * 0.3 + foam * 0.25);
	ROUGHNESS = 0.15;
	SPECULAR = 0.6;
}
"""

## Поперечное положение кувшинки в реке и скорость.
var _rx: float = 0.0
var _rvx: float = 0.0
## Добавка к течению от пуков сзади/спереди.
var _boost: float = 0.0
var _dist: float = 0.0
var _flowing: bool = false
var _clock: float = 0.0
var _sync_t: float = 0.0
var _seed: int = 0
var _hearts: int = 5
var _hurt_t: float = 0.0
## Перекос кувшинки (вектор в XZ, длина 0..1) и шкала опрокидывания 0..1.
var _balance: Vector2 = Vector2.ZERO
var _tip: float = 0.0
var _tip_bar: ProgressBar
var _capsized: bool = false
## Препятствия: {"d": дистанция, "kind": "rock"|"branch"|"log", "x", "r"|"len", "node", "hit"}
var _obstacles: Array[Dictionary] = []

var _world: Node3D
var _water_mat: ShaderMaterial
var _pad_look: Node3D
var _scenery: Array[Node3D] = []
var _tilt: Vector2 = Vector2.ZERO
var _hearts_label: Label
var _trip_bar: ProgressBar


func _init() -> void:
	arena_scale = 1.0  # у режима свои размеры, общее растяжение арен не нужно
	edge_grip = 0.0  # своя физика края у режима
	map_title = "LILY RAFT"
	floor_radius = 5.0
	round_duration = 75.0
	camera_offset = Vector3(0, 15.0, 10.5)


func is_on_floor(pos: Vector3) -> bool:
	return Vector2(pos.x, pos.z).length() <= pad_radius + 0.6


func uses_pickups() -> bool:
	return false


func camera_focus(_center: Vector3, _alive_bugs: Array[BaseBug]) -> Vector3:
	return Vector3(0, 0, -2.2)


func camera_zoom(_spread: float) -> float:
	return 1.22


func _flow_speed() -> float:
	var k := clampf(1.0 - _time_left / round_duration, 0.0, 1.0) if _flowing else 0.0
	return maxf(lerpf(flow_start, flow_end, k) + _boost, 1.2)


# --- Правила (сервер) -------------------------------------------------------------

## Каждый жук стоит на краю кувшинки и ходит только по кругу.
func arena_physics(bug: BaseBug, _delta: float) -> void:
	if bug.rim_radius <= 0.0:
		bug.rim_radius = rim_radius
		bug.rim_center = Vector3.ZERO


func on_round_start() -> void:
	_hearts = pad_hearts
	_tip = 0.0
	_begin.rpc(randi() % 100000)
	_sync_hearts.rpc(_hearts)


@rpc("authority", "call_local", "reliable")
func _begin(s: int) -> void:
	_seed = s
	_flowing = true
	_build_course()


## «Пук»: струя уходит наружу, в воду, а кувшинку толкает к противоположному краю.
func on_bug_attacked(bug: BaseBug) -> void:
	var out := bug.global_position
	out.y = 0.0
	out = out.normalized() if out.length() > 0.1 else -bug.get_facing()
	_rvx = clampf(_rvx - out.x * toot_side, -7.0, 7.0)
	_boost = clampf(_boost + out.z * toot_forward, -1.8, 3.0)
	_toot_fx.rpc(bug.global_position, -out)


func rules_tick(delta: float) -> void:
	_hurt_t = maxf(_hurt_t - delta, 0.0)
	var lean := _balance.length()
	if lean > tip_threshold:
		_tip = minf(_tip + (lean - tip_threshold) / (1.0 - tip_threshold) * tip_rate * delta * 2.0, 1.0)
	else:
		_tip = maxf(_tip - tip_recover * delta, 0.0)
	if _tip >= 1.0:
		_capsize.rpc(_balance)
		end_round_team([], "SPLASH!\nTHE PAD TIPPED OVER", UiStyle.BRICK)
		return
	if _time_left <= 0.0:
		var all: Array = GameManager.players.keys()
		end_round_team(all, "YOU MADE IT!\nEVERYONE WINS", UiStyle.ACCENT)


## Кувшинка обо что-то ударилась: минус сердечко, отскок, тряска.
func _crash(away: float) -> void:
	_rvx = clampf(_rvx + away * 3.5, -7.0, 7.0)
	_boost = minf(_boost, 0.0) - 0.8
	if _hurt_t > 0.0:
		return
	_hurt_t = 0.8
	_hearts -= 1
	_sync_hearts.rpc(_hearts)
	_bump_fx.rpc(4.0)
	if _hearts <= 0 and _fighting:
		for c in bugs_root.get_children():
			var b := c as BaseBug
			if b != null:
				b.stun(3.0)
		end_round_team([], "OUCH!\nTHE PAD IS POPPED", UiStyle.BRICK)


@rpc("authority", "call_local", "reliable")
func _sync_hearts(h: int) -> void:
	_hearts = h
	if _hearts_label == null:
		var root := _objective_root()
		# Внизу слева, чтобы не закрывать кувшинку.
		root.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		root.grow_horizontal = Control.GROW_DIRECTION_END
		root.grow_vertical = Control.GROW_DIRECTION_BEGIN
		root.offset_left = 36
		root.offset_right = 36
		root.offset_top = -36
		root.offset_bottom = -36
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", UiStyle.panel())
		root.add_child(panel)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 8)
		panel.add_child(v)
		_hearts_label = UiStyle.title("", 44, Color(1.0, 0.45, 0.5))
		v.add_child(_hearts_label)
		_trip_bar = ProgressBar.new()
		_trip_bar.custom_minimum_size = Vector2(380, 16)
		_trip_bar.show_percentage = false
		_trip_bar.max_value = 1.0
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0, 0, 0, 0.35)
		bg.set_corner_radius_all(8)
		var fg := StyleBoxFlat.new()
		fg.bg_color = Color(0.45, 0.85, 1.0)
		fg.set_corner_radius_all(8)
		_trip_bar.add_theme_stylebox_override("background", bg)
		_trip_bar.add_theme_stylebox_override("fill", fg)
		v.add_child(_trip_bar)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		v.add_child(row)
		row.add_child(UiStyle.label("TILT", 18, UiStyle.MUTED))
		_tip_bar = ProgressBar.new()
		_tip_bar.custom_minimum_size = Vector2(320, 14)
		_tip_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_tip_bar.show_percentage = false
		_tip_bar.max_value = 1.0
		var bg2 := StyleBoxFlat.new()
		bg2.bg_color = Color(0, 0, 0, 0.35)
		bg2.set_corner_radius_all(7)
		var fg2 := StyleBoxFlat.new()
		fg2.bg_color = Color(1.0, 0.8, 0.3)
		fg2.set_corner_radius_all(7)
		_tip_bar.add_theme_stylebox_override("background", bg2)
		_tip_bar.add_theme_stylebox_override("fill", fg2)
		row.add_child(_tip_bar)
	_hearts_label.text = "♥".repeat(maxi(_hearts, 0)) + "♡".repeat(maxi(pad_hearts - _hearts, 0))
	_hearts_label.pivot_offset = _hearts_label.size * 0.5
	_hearts_label.scale = Vector2.ONE * 1.3
	_hearts_label.create_tween().tween_property(_hearts_label, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# --- Течение и препятствия (на всех компьютерах; столкновения — на сервере) ---------

func _physics_process(delta: float) -> void:
	super(delta)
	_clock += delta
	var server := multiplayer.is_server()
	if _flowing and (_fighting or not server):
		_dist += _flow_speed() * delta
		# Река сама виляет: кувшинку тянет то к одному берегу, то к другому.
		_rvx += sin(_clock * 0.45 + float(_seed % 7)) * 1.0 * delta
		_rvx *= exp(-0.6 * delta)
		_boost = move_toward(_boost, 0.0, 0.35 * delta)
		_rx += _rvx * delta
		var limit := river_half - pad_radius - 0.2
		if absf(_rx) > limit:
			var side := signf(_rx)
			_rx = side * limit
			_rvx = -side * maxf(absf(_rvx) * 0.5, 1.5)
			if server:
				_bump_fx.rpc(1.5)
	_update_balance()
	_update_obstacles(server)
	if _tip_bar != null:
		_tip_bar.value = _tip
		var fill := _tip_bar.get_theme_stylebox("fill") as StyleBoxFlat
		fill.bg_color = Color(1.0, 0.8, 0.3).lerp(Color(1.0, 0.3, 0.3), _tip)
		_tip_bar.modulate.a = 1.0 if _tip < 0.6 else 0.6 + 0.4 * absf(sin(_clock * 12.0))
	if _trip_bar != null:
		_trip_bar.value = clampf(1.0 - _time_left / round_duration, 0.0, 1.0)
	if server and GameManager.online:
		_sync_t -= delta
		if _sync_t <= 0.0:
			_sync_t = 0.1
			_sync_river.rpc(_rx, _rvx, _dist, _tip)


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_river(rx: float, rvx: float, dist: float, tip: float) -> void:
	_tip = tip
	_rx = lerpf(_rx, rx, 0.5)
	_rvx = rvx
	_dist = lerpf(_dist, dist, 0.5)


## Перекос: средняя точка жуков (с учётом веса) относительно центра кувшинки.
func _update_balance() -> void:
	var sum := Vector2.ZERO
	var total := 0.0
	var count := 0
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b == null or b.is_out:
			continue
		sum += Vector2(b.global_position.x, b.global_position.z) * b.mass
		total += b.mass
		count += 1
	if count < 2 or total <= 0.0:
		_balance = Vector2.ZERO
		return
	_balance = sum / (total * rim_radius)


@rpc("authority", "call_local", "reliable")
func _capsize(dir: Vector2) -> void:
	shake(1.0)
	_capsized = true
	if _pad_look == null:
		return
	var axis := Vector3(dir.y, 0, -dir.x).normalized() if dir.length() > 0.01 else Vector3.RIGHT
	var tw := _pad_look.create_tween()
	tw.tween_property(_pad_look, "basis", Basis(axis, 1.3), 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(_pad_look, "position:y", -1.2, 0.8)
	for c in bugs_root.get_children():
		var b := c as BaseBug
		if b != null:
			Fx.burst(self, b.global_position + Vector3(0, 0.3, 0), Color(0.85, 0.95, 1.0), 14, 5.0, 0.35, false, -9.0, 0.6)


## Все препятствия трассы — из одного зерна, чтобы у всех была одна и та же река.
func _build_course() -> void:
	for o in _obstacles:
		if o.get("node") != null:
			(o["node"] as Node).queue_free()
	_obstacles.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var d := 24.0
	while d < 600.0:
		var k := clampf(d / 330.0, 0.0, 1.0)
		var roll := rng.randf()
		if roll < 0.5:
			var r := rng.randf_range(0.9, 1.4) + k * 0.5
			_obstacles.append({"d": d, "kind": "rock", "x": rng.randf_range(-river_half + 1.5, river_half - 1.5), "r": r, "hit": false})
			if k > 0.4 and rng.randf() < 0.45:
				_obstacles.append({"d": d + rng.randf_range(4.0, 7.0), "kind": "rock",
					"x": rng.randf_range(-river_half + 1.5, river_half - 1.5), "r": rng.randf_range(0.8, 1.2), "hit": false})
		elif roll < 0.8:
			# Ветка с берега: перекрывает реку со своей стороны.
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			_obstacles.append({"d": d, "kind": "branch", "x": side, "len": rng.randf_range(5.5, 8.0) + k * 2.0, "hit": false})
		else:
			# Бревно поперёк течения.
			_obstacles.append({"d": d, "kind": "log", "x": rng.randf_range(-4.0, 4.0), "len": rng.randf_range(3.5, 5.0), "hit": false})
		d += rng.randf_range(13.0, 18.0) - k * 5.0


## Поперечный отрезок препятствия [x0, x1] и его полутолщина вдоль течения (в координатах мира).
func _extent(o: Dictionary) -> Vector3:
	match o["kind"]:
		"rock":
			var x := float(o["x"]) - _rx
			return Vector3(x - float(o["r"]), x + float(o["r"]), float(o["r"]))
		"branch":
			var side := float(o["x"])
			var edge := side * river_half - _rx
			var tip := edge - side * float(o["len"])
			return Vector3(minf(edge, tip), maxf(edge, tip), 0.4)
		_:
			var x := float(o["x"]) - _rx
			return Vector3(x - float(o["len"]) * 0.5, x + float(o["len"]) * 0.5, 0.55)


func _update_obstacles(server: bool) -> void:
	for o in _obstacles:
		var z: float = _dist - float(o["d"])
		var node := o.get("node") as Node3D
		if z < -48.0 or z > 16.0:
			if node != null:
				node.queue_free()
				o.erase("node")
			continue
		if node == null:
			node = _make_obstacle(o)
			o["node"] = node
		var e := _extent(o)
		node.position = Vector3((e.x + e.y) * 0.5, 0.0, z)
		if not server or o["hit"] or not _fighting:
			continue
		# Касается ли кувшинка (круг) препятствия (прямоугольник/круг)?
		var hit := false
		if o["kind"] == "rock":
			hit = Vector2((e.x + e.y) * 0.5, z).length() < pad_radius + float(o["r"]) - 0.3
		else:
			var cx := clampf(0.0, e.x, e.y)
			var cz := clampf(0.0, z - e.z, z + e.z)
			hit = Vector2(cx, cz).length() < pad_radius - 0.2
		if hit:
			o["hit"] = true
			var mid := (e.x + e.y) * 0.5
			_crash(-signf(mid) if absf(mid) > 0.05 else (1.0 if randf() < 0.5 else -1.0))
			_splash_fx.rpc(Vector3(clampf(mid, -pad_radius, pad_radius), 0.0, z))


func _make_obstacle(o: Dictionary) -> Node3D:
	var body := Node3D.new()
	add_child(body)
	match o["kind"]:
		"rock":
			var r: float = o["r"]
			# Колючий репейник-каштан, плавающий в воде.
			var shell := Color(0.45, 0.62, 0.25)
			Decor.mesh(body, BugModel.ball(r * 0.8), shell, Vector3(0, 0.1, 0), Vector3(1, 0.8, 1), Vector3.ZERO, 0.3)
			var n := 14
			for i in n:
				var a := TAU * i / float(n)
				var up := 0.15 + 0.55 * float(i % 3) / 2.0
				var dir := Vector3(cos(a), up, sin(a)).normalized()
				_spike(body, dir * r * 0.65 + Vector3(0, 0.1, 0), dir, r * 0.6, shell.darkened(0.2))
			_spike(body, Vector3(0, r * 0.7, 0), Vector3.UP, r * 0.55, shell.darkened(0.2))
			_foam_ring(body, r + 0.35)
		"branch":
			var l: float = o["len"]
			var side := float(o["x"])
			Decor.mesh(body, BugModel.capsule(0.32, l + 1.0), Color(0.42, 0.28, 0.3), Vector3(side * 0.5, 0.35, 0), Vector3.ONE, Vector3(0, 0, 90), 0.15)
			# Ежевика: колючки торчат во все стороны.
			for i in int(l * 1.6):
				var px := (float(i) / (l * 1.6) - 0.5) * l
				var a := i * 2.4
				var dir := Vector3(0.2 * side, cos(a), sin(a)).normalized()
				_spike(body, Vector3(px, 0.35, 0) + dir * 0.28, dir, 0.45, Color(0.85, 0.8, 0.7))
			for i in 2:
				Decor.mesh(body, BugModel.ball(0.17), Color(0.3, 0.12, 0.35), Vector3((0.2 - i * 0.45) * l, 0.75, 0.25), Vector3.ONE, Vector3.ZERO, 0.6)
			for i in 4:
				var lx := (0.4 - i * 0.28) * l * side
				Decor.mesh(body, BugModel.ball(0.5), Color(0.36, 0.66, 0.3), Vector3(lx, 0.7, 0.4 * (1 if i % 2 == 0 else -1)),
					Vector3(1.4, 0.3, 0.8), Vector3(0, 30.0 * side, 0), 0.2)
			var t := BoxMesh.new()
			t.size = Vector3(l, 0.05, 0.9)
			var foam := Decor.mesh(body, t, Color(0.9, 0.97, 1.0), Vector3(0, -0.27, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)
			foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		"log":
			var l: float = o["len"]
			var c := CylinderMesh.new()
			c.top_radius = 0.55
			c.bottom_radius = 0.55
			c.height = l
			Decor.mesh(body, c, Color(0.55, 0.38, 0.24), Vector3(0, 0.1, 0), Vector3.ONE, Vector3(0, 0, 90), 0.15)
			for side in [-1.0, 1.0]:
				var cap := CylinderMesh.new()
				cap.top_radius = 0.45
				cap.bottom_radius = 0.45
				cap.height = 0.04
				Decor.mesh(body, cap, Color(0.85, 0.7, 0.45), Vector3(side * l * 0.5, 0.1, 0), Vector3.ONE, Vector3(0, 0, 90), 0.1, false)
			for i in int(l * 2.0):
				var px := (float(i) / (l * 2.0) - 0.5) * l * 0.9
				var a := i * 2.1
				var dir := Vector3(0, absf(cos(a)) + 0.3, sin(a)).normalized()
				_spike(body, Vector3(px, 0.1, 0) + dir * 0.5, dir, 0.5, Color(0.85, 0.8, 0.7))
			_foam_ring(body, l * 0.5)
	return body


## Шип-конус, смотрящий в сторону dir.
func _spike(parent: Node3D, pos: Vector3, dir: Vector3, length: float, color: Color) -> void:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = length * 0.22
	c.height = length
	c.radial_segments = 8
	var mi := Decor.mesh(parent, c, color, pos + dir * length * 0.5, Vector3.ONE, Vector3.ZERO, 0.4)
	var up := Vector3.UP
	if absf(dir.dot(up)) > 0.99:
		up = Vector3.RIGHT
	var y := dir.normalized()
	var x := up.cross(y).normalized()
	mi.basis = Basis(x, y, x.cross(y) * -1.0)


func _foam_ring(parent: Node3D, r: float) -> void:
	var t := TorusMesh.new()
	t.inner_radius = r
	t.outer_radius = r + 0.25
	t.rings = 32
	var m := MeshInstance3D.new()
	m.mesh = t
	m.scale = Vector3(1, 0.08, 1)
	m.position.y = -0.28
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.9, 0.97, 1.0, 0.75)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)


@rpc("authority", "call_local", "reliable")
func _splash_fx(pos: Vector3) -> void:
	Fx.burst(self, pos + Vector3(0, 0.4, 0), Color(0.85, 0.95, 1.0), 18, 5.0, 0.35, false, -9.0, 0.6)
	Fx.ripples(self, Vector3(pos.x, -0.3, pos.z), 2, 2.5)
	_pad_flash()


func _pad_flash() -> void:
	if _pad_look == null:
		return
	var tw := _pad_look.create_tween()
	tw.tween_property(_pad_look, "scale", Vector3(1.06, 1, 0.94), 0.08)
	tw.tween_property(_pad_look, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


# --- Эффекты ---------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _toot_fx(pos: Vector3, facing: Vector3) -> void:
	var back := -facing
	for i in 5:
		var puff := MeshInstance3D.new()
		puff.mesh = BugModel.ball(0.35)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.72, 0.88, 0.35, 0.75).lerp(Color(0.95, 0.9, 0.55, 0.75), randf())
		puff.material_override = m
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var side := Vector3(-back.z, 0, back.x) * randf_range(-0.6, 0.6)
		puff.position = pos + back * 0.7 + Vector3(0, 0.5, 0)
		add_child(puff)
		var target := pos + back * randf_range(1.6, 2.8) + side + Vector3(0, randf_range(0.4, 1.2), 0)
		var tw := puff.create_tween().set_parallel(true)
		tw.tween_property(puff, "position", target, 0.55).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD).set_delay(i * 0.03)
		tw.tween_property(puff, "scale", Vector3.ONE * randf_range(2.2, 3.2), 0.6).set_delay(i * 0.03)
		tw.tween_property(m, "albedo_color:a", 0.0, 0.6).set_delay(0.15 + i * 0.03)
		tw.chain().tween_callback(puff.queue_free)
	var word := Label3D.new()
	word.text = ["TOOT!", "PFFT!", "BRRT!", "POOT!"].pick_random()
	word.font = UiStyle.title_font()
	word.font_size = 72
	word.outline_size = 18
	word.outline_modulate = UiStyle.OUTLINE
	word.modulate = Color(0.85, 1.0, 0.45)
	word.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	word.no_depth_test = true
	word.pixel_size = 0.008
	word.position = pos + back * 1.2 + Vector3(0, 1.4, 0)
	add_child(word)
	var tw2 := word.create_tween().set_parallel(true)
	tw2.tween_property(word, "position:y", word.position.y + 1.0, 0.7)
	tw2.tween_property(word, "modulate:a", 0.0, 0.7).set_delay(0.2)
	tw2.chain().tween_callback(word.queue_free)
	Fx.ripples(self, Vector3(pos.x, -0.3, pos.z) + back * 1.5, 2, 2.0)


@rpc("authority", "call_local", "reliable")
func _bump_fx(amount: float) -> void:
	shake(0.25 + amount * 0.06)
	Fx.ripples(self, Vector3(0, -0.3, 0), 2, pad_radius + 1.5)
	_tilt += Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized() * 0.08


# --- Мир -----------------------------------------------------------------------------

func build_world() -> void:
	make_environment(Color(0.42, 0.68, 0.92), Color(0.86, 0.92, 0.88), Color(0.3, 0.45, 0.3), Color(0.72, 0.8, 0.88))
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.2
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242

	_world = Node3D.new()
	add_child(_world)

	# Вода — один большой лист, узор течёт в шейдере.
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
	water.mesh = plane
	var sh := Shader.new()
	sh.code = WATER_CODE
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = sh
	water.material_override = _water_mat
	water.position = Vector3(0, -0.32, -20)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)

	# Берега: травяные валы по обе стороны (двигаются поперёк вместе с рекой).
	for side in [-1.0, 1.0]:
		var bank := BoxMesh.new()
		bank.size = Vector3(30, 1.6, 140)
		Decor.mesh(_world, bank, Color(0.42, 0.62, 0.3), Vector3(side * (river_half + 15.0), 0.2, -20), Vector3.ONE, Vector3.ZERO, 0.0, false)
		var mud := BoxMesh.new()
		mud.size = Vector3(1.6, 1.3, 140)
		Decor.mesh(_world, mud, Color(0.55, 0.42, 0.28), Vector3(side * (river_half + 0.4), -0.1, -20), Vector3.ONE, Vector3.ZERO, 0.0, false)
		# Камыши, цветы и грибы вдоль берега: едут вместе с течением и «по кругу» возвращаются.
		for i in 22:
			var x: float = side * (river_half + rng.randf_range(1.2, 7.0))
			var z := rng.randf_range(-60.0, 20.0)
			var n: Node3D
			var roll := rng.randf()
			if roll < 0.5:
				n = Decor.reed(_world, Vector3(x, 0.9, z), rng.randf_range(3.0, 5.5), rng)
			elif roll < 0.8:
				n = Decor.flower(_world, Vector3(x, 1.1, z), rng.randf_range(1.0, 1.6),
					[Color(1, 0.55, 0.7), Color(1, 0.85, 0.3), Color(0.75, 0.6, 1.0)].pick_random())
			else:
				n = Decor.mushroom(_world, Vector3(x, 0.9, z), rng.randf_range(0.6, 1.0), Color(0.9, 0.3, 0.25))
			n.set_meta("z0", z)
			_scenery.append(n)

	# Кувшинка — пол. Сама стоит на месте, только качается.
	floor_node = Node3D.new()
	add_child(floor_node)
	_pad_look = Node3D.new()
	floor_node.add_child(_pad_look)
	var pad := disc(pad_radius, 0.3, 48, 0.94)
	Decor.mesh(_pad_look, pad, Color(0.36, 0.62, 0.3), Vector3(0, -0.15, 0), Vector3.ONE, Vector3.ZERO, 0.25)
	var top := disc(pad_radius - 0.35, 0.04, 48)
	Decor.mesh(_pad_look, top, Color(0.45, 0.72, 0.36), Vector3(0, 0.01, 0), Vector3.ONE, Vector3.ZERO, 0.1, false)
	# Прожилки от центра.
	for i in 9:
		var a := TAU * i / 9.0 + 0.2
		var vein := BoxMesh.new()
		vein.size = Vector3(0.09, 0.02, pad_radius - 0.6)
		Decor.mesh(_pad_look, vein, Color(0.58, 0.8, 0.45), Vector3(cos(a), 0, sin(a)) * (pad_radius - 0.6) * 0.5 + Vector3(0, 0.04, 0),
			Vector3.ONE, Vector3(0, -rad_to_deg(a) + 90.0, 0), 0.0, false)
	# Цветок кувшинки сбоку — для красоты.
	Decor.flower(_pad_look, Vector3(pad_radius * 0.62, 0.1, pad_radius * 0.55), 0.9, Color(1.0, 0.75, 0.85))
	_foam_ring(_pad_look, pad_radius + 0.1)


func animate_world(delta: float) -> void:
	if _world == null:
		return
	_world.position.x = -_rx
	_water_mat.set_shader_parameter("flow", _dist)
	_water_mat.set_shader_parameter("shift", _rx)
	for n in _scenery:
		n.position.z = wrapf(float(n.get_meta("z0")) + _dist, -60.0, 20.0)
	if _capsized:
		return
	# Кувшинка наклоняется туда, где больше жуков, и покачивается на волнах; перед опрокидыванием — дрожит.
	var lean := _balance * (0.06 + 0.1 * _tip) + Vector2(sin(_t * 31.0), cos(_t * 27.0)) * 0.012 * maxf(_tip - 0.5, 0.0)
	_tilt = _tilt.lerp(lean, 1.0 - exp(-3.0 * delta))
	_pad_look.rotation = Vector3(_tilt.y + sin(_t * 1.7) * 0.015, 0.0, -_tilt.x + sin(_t * 1.3) * 0.015)
	_pad_look.position.y = sin(_t * 2.1) * 0.04


## Угрозы (дождь, кроссовок) только для CLASSIC/PVP.
func uses_hazards() -> bool:
	return false
