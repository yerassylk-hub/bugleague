extends SceneTree
## QA-бот: прогон раундов без окна; боты жмут те же кнопки (Input Map), что игроки.
## Запуск: godot --headless --fixed-fps 60 --path . -s tools/qa/sim.gd -- bugs=rhino_beetle,mantis map=stump
## Обычно через tools/qa/balance.sh. Не часть игры.
## Аргументы после --: bugs=a,b,c map=stump mode=classic rounds=3 [o=bug:prop:val] [trace=1] [skill=0.8]

var rounds_target: int = 3
var loads: int = 0
var last_scene: Node = null
var frames: int = 0
var gm: Node
var round_frames: int = 0
var round_lengths: Array = []
var results: Array = []
var prev_scores: Dictionary = {}
var recorded: bool = false
var overrides: Array = []
var trace: bool = false
var skill: float = 0.85
var rng := RandomNumberGenerator.new()
var _mem: Dictionary = {}  # pid -> {press_attack, press_ability, think, dir}
var errors_seen: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	gm = root.get_node("GameManager")
	var bugs: PackedStringArray = ["rhino_beetle", "mantis"]
	for a in OS.get_cmdline_user_args():
		var k := a.get_slice("=", 0)
		var v := a.get_slice("=", 1)
		match k:
			"bugs": bugs = v.split(",")
			"map": gm.forced_arena = v
			"mode": gm.mode = v
			"rounds": rounds_target = v.to_int()
			"trace": trace = true
			"skill": skill = v.to_float()
			"seed": rng.seed = v.to_int()
			"o":
				var parts := v.split(":")
				overrides.append([parts[0], parts[1], str_to_var(parts[2])])
	if not " ".join(OS.get_cmdline_user_args()).contains("seed="):
		rng.randomize()
	node_added.connect(_on_node_added)
	gm.setup_local(bugs.size())
	for i in bugs.size():
		gm.players[i + 1]["bug"] = bugs[i]
	gm.start_game()


func _on_node_added(n: Node) -> void:
	if n is RigidBody3D and n.has_signal("knocked_out"):
		for o in overrides:
			if (o[0] == "*" or o[0] in n.scene_file_path) and o[1] in n:
				n.set(o[1], o[2])
		if trace:
			n.flipped.connect(func(_p): print("  t=%.1f FLIP %s v=%.1f r=%.1f" % [round_frames/60.0, n.name, n.linear_velocity.length(), Vector2(n.position.x, n.position.z).length()]))
			n.knocked_out.connect(func(_p): print("  t=%.1f KO %s v=%.1f pos=%s" % [round_frames/60.0, n.name, n.linear_velocity.length(), n.position]))
			n.ability_used.connect(func(_p): print("  t=%.1f ABIL %s" % [round_frames/60.0, n.name]))


func _check_round() -> void:
	if current_scene == null or not ("_round_done" in current_scene):
		return
	if current_scene._round_done and not recorded:
		recorded = true
		var s: Dictionary = gm.scores
		var winner := 0
		for k in s:
			if int(s[k]) != int(prev_scores.get(k, 0)):
				winner = k
		var who: String = "DRAW" if winner == 0 else String(gm.players[winner]["bug"]) + "#" + str(winner)
		results.append(who)
		round_lengths.append(snappedf(round_frames / 60.0, 0.1))
		prev_scores = s.duplicate()


func _process(_delta: float) -> bool:
	frames += 1
	_check_round()
	round_frames += 1
	if current_scene != last_scene and current_scene != null:
		last_scene = current_scene
		loads += 1
		round_frames = 0
		recorded = false
		_mem.clear()
		if loads > rounds_target:
			print("RESULT ", " ".join(PackedStringArray(results.map(func(x): return str(x)))), " | len ", round_lengths)
			quit()
	if frames > 60 * 100 * (rounds_target + 1):
		print("RESULT TIMEOUT ", results)
		quit()
	return false


func _physics_process(delta: float) -> bool:
	var arena := current_scene
	if arena == null or not arena.has_node("Bugs"):
		return false
	var bugs: Array = []
	for c in arena.get_node("Bugs").get_children():
		if c.has_signal("knocked_out") and not c.is_out:
			bugs.append(c)
	for b in bugs:
		_drive(arena, b, bugs, delta)
	return false


func _set_dir(pid: int, d: Vector2) -> void:
	var p := "p%d_" % pid
	for a in ["left", "right", "up", "down"]:
		Input.action_release(p + a)
	if d.x < 0: Input.action_press(p + "left", -d.x)
	if d.x > 0: Input.action_press(p + "right", d.x)
	if d.y < 0: Input.action_press(p + "up", -d.y)
	if d.y > 0: Input.action_press(p + "down", d.y)


func _btn(pid: int, act: String, on: bool) -> void:
	var a := "p%d_%s" % [pid, act]
	if on: Input.action_press(a)
	else: Input.action_release(a)


func _drive(arena: Node, b: Node, bugs: Array, delta: float) -> void:
	var pid: int = b.player_id
	if not _mem.has(pid):
		_mem[pid] = {"think": 0.0, "dir": Vector2.ZERO, "atk": false, "ab": false, "ab_wait": rng.randf_range(0.3, 1.5)}
	var m: Dictionary = _mem[pid]
	# отпускаем кнопки каждый второй кадр, чтобы получались нажатия
	if m["atk"]:
		_btn(pid, "attack", false); m["atk"] = false
	if m["ab"]:
		_btn(pid, "ability", false); m["ab"] = false
	if b.is_flipped:
		_set_dir(pid, Vector2.ZERO)
		if rng.randf() < 0.25 * skill:
			_btn(pid, "attack", true); m["atk"] = true
		return
	m["think"] -= delta
	m["ab_wait"] -= delta
	var target: Node = null
	var best := INF
	for o in bugs:
		if o == b: continue
		var d: float = b.global_position.distance_to(o.global_position)
		if d < best:
			best = d; target = o
	if target == null:
		_set_dir(pid, Vector2.ZERO)
		return
	var pos: Vector3 = b.global_position
	var to: Vector3 = target.global_position - pos
	to.y = 0
	if m["think"] <= 0.0:
		m["think"] = lerpf(0.35, 0.08, skill) * rng.randf_range(0.7, 1.3)
		var want := Vector2(to.x, to.z).normalized()
		# KING: стремимся в круг
		if gm.mode == "king" and "_hill_pos" in arena:
			var h: Vector3 = arena._hill_pos - pos
			if Vector2(h.x, h.z).length() > 1.0 and best > 2.5:
				want = Vector2(h.x, h.z).normalized()
		# держимся подальше от края: если впереди пустота — к центру
		var bad: bool = not arena.is_on_floor(pos + b.linear_velocity * 0.35)
		for dd in [0.4, 0.8, 1.2, 1.6]:
			if not arena.is_on_floor(pos + Vector3(want.x, 0, want.y) * dd):
				bad = true
		if bad:
			var c := Vector2(-pos.x, -pos.z).normalized()
			want = (c * 1.5 + want * 0.3).normalized()
		# немного шума — ИИ не идеален
		want = want.rotated(rng.randf_range(-0.6, 0.6) * (1.0 - skill))
		m["dir"] = want
	# каждый кадр: если через миг окажемся над пустотой — тормозим к центру
	for tt in [0.1, 0.2, 0.3]:
		if not arena.is_on_floor(pos + b.linear_velocity * tt + Vector3(m["dir"].x, 0, m["dir"].y) * 0.3):
			m["dir"] = Vector2(-pos.x, -pos.z).normalized()
			m["think"] = 0.25
			break
	_set_dir(pid, m["dir"])
	var facing: Vector3 = b.get_facing()
	var ang: float = facing.angle_to(to) if to.length() > 0.01 else 0.0
	var reach: float = b.body_radius + b.attack_range + target.body_radius
	if best <= reach and ang < deg_to_rad(b.attack_arc_deg) * 0.5 and rng.randf() < 0.5 * skill:
		_btn(pid, "attack", true); m["atk"] = true
	# суперсила: когда есть смысл
	if m["ab_wait"] <= 0.0 and b._ability_timer <= 0.0:
		var use := false
		var id: String = b.scene_file_path.get_file().get_basename()
		match id:
			"rhino_beetle": use = best < 3.2 and ang < 0.35
			"dragonfly": use = best < 3.5 and ang < 0.5
			"ant": use = best < 3.0 and ang < 0.5
			"firefly": use = best < b.flash_radius
			"mantis": use = best < 2.6 and rng.randf() < 0.15
			"ladybug": use = best < 2.2
			"stag_beetle": use = best < b.body_radius + b.grab_reach + target.body_radius and ang < 0.6
			"bumblebee": use = best < 3.5 and bugs.size() > 1
			"bombardier": use = best < 2.5
		if use and rng.randf() < skill:
			_btn(pid, "ability", true); m["ab"] = true
			m["ab_wait"] = rng.randf_range(0.2, 0.8)
