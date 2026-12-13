extends Node3D
## Главное меню. Фон — огромный задний двор на закате глазами жука (настил, горшки, карандаш,
## крышки, гирлянда, светлячки), по бокам на пеньках красуются жуки.
## По центру — карточка с кнопками: PLAY ONLINE / PLAY ON ONE DEVICE, ввод PIN, создание комнаты.
## Справа сверху — шестерёнка настроек. В онлайн-лобби слева — твой жук со всеми характеристиками
## и кнопка выбора жука. После матча (до 3 побед) — экран итогов.
## Весь текст интерфейса — на английском.

const LOGO_FONT: String = "res://art/fonts/logo.ttf"
const STAND_POS: Array[Vector3] = [Vector3(-5.1, 0.0, 0.6), Vector3(5.1, 0.0, 0.6)]
const STAT_LABELS: Dictionary = {
	"mass": "WEIGHT", "speed": "SPEED", "power": "POWER", "stability": "FLIP RESIST", "reach": "REACH",
}

var _page: String = "home"  # home | online | local | lobby
var _join_code: String = ""
var _t: float = 0.0
var _cam: Camera3D
var _cam_base: Vector3
var _cam_target: Vector3 = Vector3(0, 0.95, 0)

# 3D
var _stands: Array[Node3D] = []
var _stand_bug: Array[String] = ["", ""]
var _stand_slot: Array[int] = [1, 2]
var _cycle: Array[float] = [5.0, 7.5]
var _cycle_index: int = 0
var _sparring: Array[BaseBug] = []
var _spar_timer: float = 1.0
var _bulbs: Array[MeshInstance3D] = []
var _emblem: MenuIcon
var _gear: MenuIcon

# Интерфейс
var _pages: Dictionary = {}
var _status: Label
var _status_box: PanelContainer
var _code_edit: LineEdit
var _players_label: Label
var _mode_labels: Array[Label] = []
var _mode_hints: Array[Label] = []
var _mode_arrows: Array[Button] = []
var _room_caption: Label
var _room_code: Label
var _lobby_info: Label
var _lobby_rows: VBoxContainer
var _fight_btn: Button
var _wait_label: Label
var _card: PanelContainer
var _card_name: Label
var _card_role: PanelContainer
var _card_desc: Label
var _card_bars: Dictionary = {}
var _card_cooldown: Label
var _preview_id: String = ""
var _tiles: Dictionary = {}  ## bug_id -> Button в окне выбора
var _pick_btn: Button
var _picker: Control
var _settings: Control
var _results: Control
var _modes: Control  ## экран выбора режима
var _mode_cards: Dictionary = {}  ## mode_id -> Button
var _center: Control


func _ready() -> void:
	_build_world()
	_build_ui()
	GameManager.lobby_changed.connect(_refresh)
	GameManager.network_error.connect(_on_network_error)
	GameManager.upnp_changed.connect(_refresh)
	if GameManager.last_error != "":
		_set_status(GameManager.last_error, true)
		GameManager.last_error = ""
	if GameManager.online:
		_page = "lobby"
	_refresh()
	_debug_cmdline()
	if not GameManager.last_match.is_empty():
		_show_results()
	elif not GameManager.online:
		HowToPlay.show_if_first(self)  # короткое обучение при первом запуске (ui/how_to_play)


func _process(delta: float) -> void:
	_t += delta
	_cam.position = _cam_base + Vector3(sin(_t * 0.13) * 0.3, sin(_t * 0.21) * 0.08, 0)
	_cam.look_at(_cam_target)
	_emblem.rotation = sin(_t * 1.3) * 0.05
	_emblem.spin = _t
	_emblem.queue_redraw()
	_gear.queue_redraw()
	for i in _bulbs.size():
		var k := 0.75 + 0.25 * sin(_t * 2.0 + i * 1.7)
		_bulbs[i].scale = Vector3.ONE * k
	_animate_stands(delta)
	_animate_sparring(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _modes.visible:
		_modes.visible = false
	elif _picker.visible:
		_close_picker()
	elif _settings.visible:
		_settings.visible = false
	elif _page == "online" or _page == "local":
		_go("home")
	else:
		return
	get_viewport().set_input_as_handled()


## Для скриншотов и тестов: --menu=online|local|settings|picker
func _debug_cmdline() -> void:
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--menu="):
			continue
		match a.get_slice("=", 1):
			"online", "local":
				_go(a.get_slice("=", 1))
			"settings":
				_settings.visible = true
			"picker":
				_open_picker()
			"modes":
				_open_modes()


# --- Действия ------------------------------------------------------------------------

func _go(page: String) -> void:
	_page = page
	_set_status("")
	if page == "local" and GameManager.players.size() < 2:
		GameManager.setup_local(2)
	_refresh()


func _on_create_room() -> void:
	if GameManager.host_room() != OK:
		_set_status("Couldn't start an online room.", true)
		return
	_go("lobby")


func _on_lan() -> void:
	if GameManager.host_game() != OK:
		_set_status("Couldn't host a game. Is port %d already in use?" % GameManager.PORT, true)
		return
	_go("lobby")


func _on_join() -> void:
	_join_code = _code_edit.text.strip_edges()
	if _join_code == "":
		_set_status("Type the PIN your friend sees on their screen.", true)
		return
	# PIN комнаты — буквы; IP (для игры в одной Wi‑Fi) — с точками.
	var is_ip := "." in _join_code or ":" in _join_code
	var err := GameManager.join_game(_join_code) if is_ip else GameManager.join_room(_join_code)
	if err != OK:
		_set_status("Invalid PIN or address: %s" % _join_code, true)
		return
	_go("lobby")


func _on_leave() -> void:
	GameManager.leave_game()
	_go("home")


func _on_players(step: int) -> void:
	GameManager.set_local_count(clampi(GameManager.players.size() + step, 2, 4))


func _on_mode(step: int) -> void:
	var ids := GameManager.MODE_IDS
	GameManager.set_mode(ids[posmod(ids.find(GameManager.mode) + step, ids.size())])
	_refresh()


func _on_choose_bugs() -> void:
	get_tree().change_scene_to_file("res://ui/bug_select/bug_select.tscn")


func _on_fight() -> void:
	if GameManager.online and multiplayer.is_server():
		GameManager.start_game()


func _on_network_error(message: String) -> void:
	_page = "home"
	_close_picker()
	_set_status(message, true)
	_refresh()


# --- Обновление экрана ------------------------------------------------------------------

func _set_status(text: String, is_error: bool = false) -> void:
	_status.text = text
	_status_box.visible = text != ""
	(_status_box.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = Color(UiStyle.BRICK, 0.9) if is_error else Color(1, 1, 1, 0.08)


func _refresh() -> void:
	if GameManager.online and _page != "lobby":
		_page = "lobby"
	for p: String in _pages:
		(_pages[p] as Control).visible = p == _page
	var host := GameManager.online and multiplayer.is_server()
	var me := GameManager.my_player_id()
	_players_label.text = str(maxi(GameManager.players.size(), 2))
	for l in _mode_labels:
		l.text = GameManager.mode_title()
	for l in _mode_hints:
		l.text = GameManager.mode_hint()
	for b in _mode_arrows:
		b.visible = _page == "local" or host
	_card.visible = _page == "lobby" and me > 0 and not _results.visible
	# В лобби левый пенёк приподнимается, чтобы жук стоял над карточкой характеристик.
	var lift := _page == "lobby" and me > 0
	_stands[0].create_tween().tween_property(_stands[0], "position", STAND_POS[0] + (Vector3(0.2, 1.75, -1.2) if lift else Vector3.ZERO), 0.4).set_trans(Tween.TRANS_CUBIC)
	if _page == "lobby":
		_refresh_lobby(host, me)
	_update_stands()


func _refresh_lobby(host: bool, me: int) -> void:
	_room_caption.visible = true
	if GameManager.is_relay():
		_room_caption.text = "ROOM PIN"
		_room_code.text = GameManager.room_code if GameManager.room_code != "" else "· · · ·"
		if host and GameManager.room_code == "":
			_lobby_info.text = "Creating a room... the first time the server wakes up, it can take up to a minute."
		elif host:
			_lobby_info.text = "Send this PIN to friends: they type it and press JOIN."
		elif me == 0:
			_lobby_info.text = "Joining room %s... (can take up to a minute the first time)" % _join_code.to_upper()
		else:
			_lobby_info.text = "You're in! Pick your bug on the left. The host starts the match."
	else:
		_room_caption.text = "SAME WI‑FI GAME"
		_room_code.text = _local_ip() if host else _join_code
		_lobby_info.text = _host_status() if host else ("Connecting..." if me == 0 else "Connected! The host starts the match.")
	for c in _lobby_rows.get_children():
		c.queue_free()
	for pid in range(1, GameManager.MAX_PLAYERS + 1):
		_lobby_rows.add_child(_player_row(pid, me))
	_fight_btn.visible = host
	_fight_btn.disabled = GameManager.players.size() < 2
	_fight_btn.text = "FIGHT!" if GameManager.players.size() >= 2 else "WAITING FOR PLAYERS"
	_wait_label.visible = not host
	if me > 0:
		var mine: String = GameManager.players[me]["bug"]
		_fill_card(_preview_id if _preview_id != "" else mine, GameManager.player_color(me))


func _player_row(pid: int, me: int) -> Control:
	var has := GameManager.players.has(pid)
	var row := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(GameManager.player_color(pid), 0.22) if has else Color(1, 1, 1, 0.05)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	row.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	row.add_child(h)
	h.add_child(UiStyle.pill(GameManager.player_color(pid) if has else Color(UiStyle.STONE, 0.7), "P%d" % pid, 18))
	var who := "OPEN SLOT"
	if has:
		who = "YOU" if pid == me else ("HOST" if int(GameManager.players[pid]["peer"]) == 1 else "PLAYER %d" % pid)
	var name_l := UiStyle.label(who, 22, UiStyle.CREAM if has else UiStyle.MUTED)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(name_l)
	if has:
		var bug_l := UiStyle.label(BugCatalog.display_name(GameManager.players[pid]["bug"]), 22, UiStyle.ACCENT)
		bug_l.label_settings.font = UiStyle.title_font()
		h.add_child(bug_l)
	return row


func _fill_card(bug_id: String, color: Color) -> void:
	_card_name.text = BugCatalog.display_name(bug_id).to_upper()
	(_card_role.get_node("Text") as Label).text = BugCatalog.role(bug_id)
	(_card_role.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = color
	_card_desc.text = BugCatalog.description(bug_id)
	var raw := BugCatalog.stats(bug_id)
	var norm := BugCatalog.stats_norm(bug_id)
	for key: String in _card_bars:
		var bar: ProgressBar = _card_bars[key]
		bar.create_tween().tween_property(bar, "value", float(norm.get(key, 0.0)), 0.25).set_trans(Tween.TRANS_CUBIC)
		(bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = color
		(bar.get_node("Value") as Label).text = "%.1f" % float(raw.get(key, 0.0))
	_card_cooldown.text = "SUPER COOLDOWN  %.1f s      GETS UP IN  %.1f s" % [float(raw.get("cooldown", 0.0)), float(raw.get("get_up", 0.0))]


func _host_status() -> String:
	var lines: Array[String] = ["Friends on the same Wi‑Fi type this address."]
	match GameManager.upnp_state:
		"working":
			lines.append("Opening your router for online play...")
		"ok":
			lines.append("From anywhere:  %s" % GameManager.public_ip)
		"cgnat", "failed":
			lines.append("Only the same Wi‑Fi can join. For friends far away use CREATE ROOM.")
	return "\n".join(lines)


func _local_ip() -> String:
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			return a
	return "127.0.0.1"


# --- Жуки на пеньках ----------------------------------------------------------------

## Что стоит на пеньках: в лобби слева — твой жук, после матча — победитель, иначе жуки по очереди.
func _update_stands() -> void:
	var me := GameManager.my_player_id()
	if _results.visible:
		var w := int(GameManager.last_match.get("winner", 0))
		var players: Dictionary = GameManager.last_match.get("players", {})
		if w > 0 and players.has(w):
			_put_bug(0, players[w]["bug"], w)
	elif _page == "lobby" and me > 0:
		_put_bug(0, _preview_id if _preview_id != "" else GameManager.players[me]["bug"], me)


func _animate_stands(delta: float) -> void:
	var fixed_left := _results.visible or (_page == "lobby" and GameManager.my_player_id() > 0)
	for i in 2:
		_cycle[i] -= delta
		if _cycle[i] <= 0.0 and not (i == 0 and fixed_left):
			_cycle[i] = 6.0
			_cycle_index += 1
			var id: String = BugCatalog.IDS[(_cycle_index * 4 + i * 5) % BugCatalog.IDS.size()]
			if id == _stand_bug[1 - i]:
				id = BugCatalog.next(id, 1)
			_put_bug(i, id, 1 + (_cycle_index + i) % 4)
		for c in _stands[i].get_children():
			var b := c as BaseBug
			if b != null:
				b.facing_yaw = (-0.5 if i == 0 else 0.5) + sin(_t * 0.7 + i * 1.7) * 0.45
				if fmod(_t + i * 1.6, 3.2) < delta:
					b.model.play("victory" if fixed_left and i == 0 and _results.visible else ["attack", "ability"].pick_random())


func _put_bug(stand: int, bug_id: String, slot: int) -> void:
	if _stand_bug[stand] == bug_id and _stand_slot[stand] == slot:
		return
	_stand_bug[stand] = bug_id
	_stand_slot[stand] = slot
	for c in _stands[stand].get_children():
		if c is BaseBug:
			c.queue_free()
	var bug: BaseBug = BugCatalog.scene(bug_id).instantiate()
	bug.showcase = true
	bug.player_id = slot
	_stands[stand].add_child(bug)
	bug.position.y = 0.12
	bug.model.scale = Vector3.ONE * 1.3
	bug.model.play("spawn")


func _animate_sparring(delta: float) -> void:
	if _sparring.size() < 2:
		return
	_spar_timer -= delta
	var a := _sparring[0]
	var b := _sparring[1]
	var dir := b.position - a.position
	a.facing_yaw = atan2(dir.x, dir.z)
	b.facing_yaw = atan2(-dir.x, -dir.z)
	var mid := Vector3(0, 0, 0)
	a.position = a.position.lerp(mid + Vector3(-0.75 + sin(_t * 1.3) * 0.25, 0, sin(_t * 0.9) * 0.4), delta * 2.0)
	b.position = b.position.lerp(mid + Vector3(0.75 + sin(_t * 1.1) * 0.25, 0, -sin(_t * 0.9) * 0.4), delta * 2.0)
	if _spar_timer <= 0.0:
		_spar_timer = randf_range(0.8, 1.6)
		var attacker := a if randf() < 0.5 else b
		var victim := b if attacker == a else a
		attacker.model.play("attack")
		victim.model.play("hit", victim.position - attacker.position)


# --- Окна: выбор жука, настройки, итоги ----------------------------------------------------

func _open_picker() -> void:
	_picker.visible = true
	var me := GameManager.my_player_id()
	if me > 0:
		_preview(GameManager.players[me]["bug"])
	_picker.modulate.a = 0.0
	_picker.create_tween().tween_property(_picker, "modulate:a", 1.0, 0.18)


func _close_picker() -> void:
	if _picker == null:
		return
	_picker.visible = false
	_preview_id = ""
	_refresh()


func _preview(bug_id: String) -> void:
	_preview_id = bug_id
	for id: String in _tiles:
		var t: Button = _tiles[id]
		var on := id == bug_id
		t.add_theme_stylebox_override("normal", UiStyle.box(Color(UiStyle.ACCENT, 0.45) if on else Color(1, 1, 1, 0.07), 18, 4))
	_pick_btn.text = "SELECT  %s" % BugCatalog.display_name(bug_id).to_upper()
	_refresh()


func _pick(bug_id: String) -> void:
	var me := GameManager.my_player_id()
	if me > 0:
		GameManager.set_bug(me, bug_id)
	_close_picker()


func _show_results() -> void:
	_results.visible = true
	_center.visible = false
	var box: VBoxContainer = _results.get_node("Panel/Box")
	for c in box.get_children():
		c.queue_free()
	var res := GameManager.last_match
	var winner := int(res.get("winner", 0))
	var scores: Dictionary = res.get("scores", {})
	var players: Dictionary = res.get("players", {})
	box.add_child(UiStyle.label("MATCH OVER", 22, UiStyle.MUTED))
	var me := GameManager.my_player_id()
	var title_text := "DRAW!"
	var title_color := UiStyle.CREAM
	if winner > 0:
		title_text = "YOU WIN!" if GameManager.online and winner == me else "PLAYER %d WINS!" % winner
		title_color = GameManager.player_color(winner)
	var title := UiStyle.title(title_text, 76, title_color)
	title.label_settings.font = _logo_font()
	box.add_child(title)
	if winner > 0 and players.has(winner):
		box.add_child(UiStyle.label("%s is the champion of the backyard" % BugCatalog.display_name(players[winner]["bug"]), 22, UiStyle.CREAM))
	var order: Array = scores.keys()
	order.sort_custom(func(x: int, y: int) -> bool: return int(scores[x]) > int(scores[y]))
	for pid: int in order:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		row.add_child(UiStyle.pill(GameManager.player_color(pid), "P%d" % pid, 20))
		var bug_name := BugCatalog.display_name(players[pid]["bug"]) if players.has(pid) else ""
		var nl := UiStyle.label(bug_name, 26, UiStyle.CREAM)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)
		var stars := ""
		for i in GameManager.wins_to_win:
			stars += "★" if i < int(scores[pid]) else "☆"
		row.add_child(UiStyle.label(stars, 30, UiStyle.ACCENT))
		box.add_child(row)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 16)
	box.add_child(btns)
	var can_restart := not GameManager.online or multiplayer.is_server()
	var menu_btn := UiStyle.button("MENU" if not GameManager.online else "BACK TO LOBBY", UiStyle.STONE, 28)
	menu_btn.pressed.connect(func() -> void:
		_results.visible = false
		_center.visible = true
		GameManager.last_match = {}
		if not GameManager.online:
			GameManager.leave_game()
			_go("home")
		else:
			_refresh())
	btns.add_child(menu_btn)
	if can_restart:
		var again := UiStyle.button("PLAY AGAIN", UiStyle.ACCENT, 32)
		again.pressed.connect(func() -> void:
			if GameManager.players.size() >= (2 if GameManager.online else 1):
				GameManager.start_game()
			else:
				_set_status("Not enough players for a rematch.", true))
		btns.add_child(again)
	else:
		btns.add_child(UiStyle.label("Waiting for the host...", 22, UiStyle.MUTED))
	_results.modulate.a = 0.0
	_results.create_tween().tween_property(_results, "modulate:a", 1.0, 0.3)
	_update_stands()


# --- 3D-сцена: двор на закате -------------------------------------------------------------

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://art/shaders/painted_sky.gdshader")
	sm.set_shader_parameter("top_color", Color(0.24, 0.27, 0.58))
	sm.set_shader_parameter("horizon_color", Color(1.0, 0.68, 0.45))
	sm.set_shader_parameter("ground_color", Color(0.35, 0.22, 0.2))
	sm.set_shader_parameter("cloud_color", Color(1.0, 0.82, 0.7))
	sm.set_shader_parameter("cloud_shadow", Color(0.62, 0.45, 0.6))
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.52, 0.72)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.82
	env.fog_enabled = true
	env.fog_light_color = Color(1.0, 0.72, 0.55)
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 18.0
	env.fog_depth_end = 75.0
	env.fog_density = 0.7
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_hdr_threshold = 1.3
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-24, -52, 0)
	sun.light_energy = 1.05
	sun.light_color = Color(1.0, 0.78, 0.56)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = 40.0
	add_child(_cam)
	_cam_base = Vector3(0, 2.5, 10.0)
	_cam.position = _cam_base
	_cam.look_at(_cam_target)

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# Деревянный настил с щелями между досками.
	var under := PlaneMesh.new()
	under.size = Vector2(160, 160)
	Decor.mesh(self, under, Color(0.2, 0.12, 0.1), Vector3(0, -0.62, -30), Vector3.ONE, Vector3.ZERO, 0.0, false)
	for i in range(-16, 17):
		var plank := BoxMesh.new()
		plank.size = Vector3(1.88, 0.3, 140)
		var tone := 0.92 + rng.randf() * 0.12
		Decor.mesh(self, plank, Color(0.56 * tone, 0.36 * tone, 0.24 * tone), Vector3(i * 2.0, -0.45, -40), Vector3.ONE, Vector3.ZERO, 0.15, false)
		for k in 3:
			var nail := Vector3(i * 2.0 + rng.randf_range(-0.6, 0.6), -0.29, rng.randf_range(-40, 4))
			Decor.mesh(self, BugModel.ball(0.06), Color(0.42, 0.4, 0.42), nail, Vector3(1, 0.3, 1), Vector3.ZERO, 0.6, false)
	# Забор вдали.
	for i in range(-22, 23):
		var picket := Node3D.new()
		picket.position = Vector3(i * 2.4, -0.3, -46)
		add_child(picket)
		var board := BoxMesh.new()
		board.size = Vector3(2.0, 15.0, 0.4)
		Decor.mesh(picket, board, Color(0.93, 0.86, 0.78), Vector3(0, 7.5, 0), Vector3.ONE, Vector3.ZERO, 0.1, false)
		var tip := CylinderMesh.new()
		tip.top_radius = 0.0
		tip.bottom_radius = 1.42
		tip.height = 1.0
		tip.radial_segments = 4
		Decor.mesh(picket, tip, Color(0.93, 0.86, 0.78), Vector3(0, 15.5, 0), Vector3(1, 1, 0.2), Vector3(0, 45, 0), 0.1, false)
	var rail := BoxMesh.new()
	rail.size = Vector3(110, 0.9, 0.3)
	Decor.mesh(self, rail, Color(0.82, 0.74, 0.66), Vector3(0, 11, -45.6), Vector3.ONE, Vector3.ZERO, 0.1, false)

	_flower_pot(Vector3(-16.5, -0.3, -18), 3.4, [Color(1.0, 0.45, 0.55), Color(1.0, 0.8, 0.35)])
	_flower_pot(Vector3(16.5, -0.3, -21), 4.0, [Color(0.75, 0.55, 1.0), Color(1.0, 0.95, 0.9), Color(1.0, 0.55, 0.35)])
	_pencil(Vector3(7.5, 0.05, -10.0), -28.0)
	_bottle_cap(Vector3(-10.5, -0.3, -7.5), 1.4, Color(0.92, 0.27, 0.27), 0.0)
	_bottle_cap(Vector3(12.5, 1.0, -16.0), 1.2, Color(0.28, 0.55, 0.95), 70.0)
	Decor.mushroom(self, Vector3(-22, -0.3, -28), 2.6, Color(0.95, 0.35, 0.3))
	Decor.mushroom(self, Vector3(-9, -0.3, -24), 1.6, Color(1.0, 0.6, 0.3))
	Decor.mushroom(self, Vector3(24, -0.3, -30), 3.2, Color(0.85, 0.4, 0.75))
	for i in 6:
		Decor.pebble(self, Vector3(rng.randf_range(-16, 16), -0.3, rng.randf_range(-20, -7)), rng.randf_range(0.35, 0.8),
			Color.from_hsv(rng.randf_range(0.05, 0.12), 0.15, rng.randf_range(0.6, 0.85)))
	_jar_lid_arena(Vector3(-6.2, -0.3, -12.5))
	_fairy_lights(Vector3(-20, 8.0, -15), Vector3(20, 8.0, -15), 3.0, 34)
	_fireflies()
	WindFx.add_to(self, Vector3(34.0, 5.0, 18.0), Vector3(0, 2.6, -5.0))

	# Пеньки-подставки для жуков.
	for i in 2:
		var stand := Node3D.new()
		stand.position = STAND_POS[i]
		add_child(stand)
		var stump := CylinderMesh.new()
		stump.top_radius = 1.25
		stump.bottom_radius = 1.4
		stump.height = 0.7
		stump.radial_segments = 40
		Decor.mesh(stand, stump, Color(0.5, 0.34, 0.24), Vector3(0, -0.25, 0))
		var top := CylinderMesh.new()
		top.top_radius = 1.17
		top.bottom_radius = 1.17
		top.height = 0.02
		top.radial_segments = 40
		Decor.mesh(stand, top, Color(0.86, 0.7, 0.5), Vector3(0, 0.11, 0), Vector3.ONE, Vector3.ZERO, 0.1, false)
		for r: float in [0.8, 0.45]:
			var ring := TorusMesh.new()
			ring.inner_radius = r - 0.025
			ring.outer_radius = r
			Decor.mesh(stand, ring, Color(0.68, 0.52, 0.36), Vector3(0, 0.12, 0), Vector3(1, 0.2, 1), Vector3.ZERO, 0.0, false)
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.8, 0.55)
		glow.light_energy = 0.9
		glow.omni_range = 3.5
		glow.position = Vector3(0, 2.2, 1.2)
		stand.add_child(glow)
		_stands.append(stand)
	_put_bug(0, BugCatalog.IDS[0], 1)
	_put_bug(1, BugCatalog.IDS[5], 2)


func _flower_pot(pos: Vector3, s: float, petals: Array) -> void:
	var pot := Node3D.new()
	pot.position = pos
	add_child(pot)
	var body := CylinderMesh.new()
	body.top_radius = 1.0 * s
	body.bottom_radius = 0.75 * s
	body.height = 1.5 * s
	body.radial_segments = 32
	Decor.mesh(pot, body, Color(0.82, 0.42, 0.28), Vector3(0, 0.75 * s, 0), Vector3.ONE, Vector3.ZERO, 0.15)
	var rim := CylinderMesh.new()
	rim.top_radius = 1.1 * s
	rim.bottom_radius = 1.1 * s
	rim.height = 0.32 * s
	rim.radial_segments = 32
	Decor.mesh(pot, rim, Color(0.88, 0.48, 0.32), Vector3(0, 1.45 * s, 0), Vector3.ONE, Vector3.ZERO, 0.15)
	var soil := CylinderMesh.new()
	soil.top_radius = 0.98 * s
	soil.bottom_radius = 0.98 * s
	soil.height = 0.05
	Decor.mesh(pot, soil, Color(0.3, 0.2, 0.15), Vector3(0, 1.55 * s, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)
	for i in petals.size():
		var a := TAU * i / petals.size() + 0.6
		var p := Vector3(cos(a) * 0.45 * s, 1.55 * s + (i % 2) * 0.8 * s, sin(a) * 0.45 * s)
		Decor.flower(pot, p, 1.1 * s, petals[i])


func _pencil(pos: Vector3, yaw: float) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation_degrees.y = yaw
	add_child(n)
	var body := CylinderMesh.new()
	body.top_radius = 0.42
	body.bottom_radius = 0.42
	body.height = 8.0
	body.radial_segments = 6
	Decor.mesh(n, body, Color(1.0, 0.76, 0.2), Vector3.ZERO, Vector3.ONE, Vector3(0, 0, 90), 0.35)
	var wood := CylinderMesh.new()
	wood.top_radius = 0.42
	wood.bottom_radius = 0.0
	wood.height = 1.1
	wood.radial_segments = 6
	Decor.mesh(n, wood, Color(0.98, 0.82, 0.62), Vector3(4.55, 0, 0), Vector3.ONE, Vector3(0, 0, 90), 0.1)
	Decor.mesh(n, BugModel.cone(0.13, 0.36, 0.0), Color(0.25, 0.25, 0.3), Vector3(4.95, 0, 0), Vector3.ONE, Vector3(0, 0, -90), 0.6)
	var band := CylinderMesh.new()
	band.top_radius = 0.45
	band.bottom_radius = 0.45
	band.height = 0.6
	Decor.mesh(n, band, Color(0.78, 0.8, 0.86), Vector3(-4.3, 0, 0), Vector3.ONE, Vector3(0, 0, 90), 0.8)
	Decor.mesh(n, BugModel.capsule(0.42, 1.0), Color(1.0, 0.55, 0.62), Vector3(-4.85, 0, 0), Vector3.ONE, Vector3(0, 0, 90), 0.2)


func _bottle_cap(pos: Vector3, r: float, color: Color, tilt: float) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation_degrees = Vector3(tilt, 20, 0)
	add_child(n)
	var top := CylinderMesh.new()
	top.top_radius = r
	top.bottom_radius = r * 1.02
	top.height = r * 0.4
	top.radial_segments = 36
	Decor.mesh(n, top, color, Vector3(0, r * 0.2, 0), Vector3.ONE, Vector3.ZERO, 0.6)
	for i in 21:
		var a := TAU * i / 21.0
		var ridge := BoxMesh.new()
		ridge.size = Vector3(0.16 * r, r * 0.38, 0.12 * r)
		var m := Decor.mesh(n, ridge, color.darkened(0.12), Vector3(cos(a) * r * 1.02, r * 0.19, sin(a) * r * 1.02), Vector3.ONE, Vector3.ZERO, 0.5, false)
		m.rotation.y = -a
	var disc := CylinderMesh.new()
	disc.top_radius = r * 0.7
	disc.bottom_radius = r * 0.7
	disc.height = 0.02
	Decor.mesh(n, disc, Color(1, 0.97, 0.9), Vector3(0, r * 0.41, 0), Vector3.ONE, Vector3.ZERO, 0.2, false)


## Мини-арена на заднем плане: крышка от банки, на которой два жука устраивают спарринг.
func _jar_lid_arena(pos: Vector3) -> void:
	var lid := Node3D.new()
	lid.position = pos
	add_child(lid)
	var disc := CylinderMesh.new()
	disc.top_radius = 2.6
	disc.bottom_radius = 2.7
	disc.height = 0.35
	disc.radial_segments = 48
	Decor.mesh(lid, disc, Color(0.95, 0.75, 0.35), Vector3(0, 0.17, 0), Vector3.ONE, Vector3.ZERO, 0.9)
	var inner := CylinderMesh.new()
	inner.top_radius = 2.3
	inner.bottom_radius = 2.3
	inner.height = 0.02
	inner.radial_segments = 48
	Decor.mesh(lid, inner, Color(0.98, 0.85, 0.5), Vector3(0, 0.36, 0), Vector3.ONE, Vector3.ZERO, 0.9, false)
	for i in 2:
		var bug: BaseBug = BugCatalog.scene(BugCatalog.IDS[[7, 2][i]]).instantiate()
		bug.showcase = true
		bug.player_id = 3 + i
		lid.add_child(bug)
		bug.position = Vector3(-0.8 if i == 0 else 0.8, 0.36, 0)
		_sparring.append(bug)


func _fairy_lights(from: Vector3, to: Vector3, sag: float, count: int) -> void:
	var colors: Array[Color] = [Color(1.0, 0.85, 0.45), Color(1.0, 0.55, 0.45), Color(0.6, 0.85, 1.0), Color(0.75, 1.0, 0.6)]
	var prev := from
	for i in count + 1:
		var t := float(i) / count
		var p := from.lerp(to, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t)
		if i > 0:
			var seg := p - prev
			var wire := Decor.mesh(self, BugModel.capsule(0.03, seg.length()), Color(0.15, 0.12, 0.12), (p + prev) * 0.5, Vector3.ONE, Vector3.ZERO, 0.0, false)
			wire.look_at_from_position((p + prev) * 0.5, p, Vector3.UP)
			wire.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		prev = p
		if i % 1 == 0 and i < count:
			var c := colors[i % colors.size()]
			var bulb := MeshInstance3D.new()
			bulb.mesh = BugModel.ball(0.2)
			bulb.material_override = BugModel.toon_material(c, 0.3, 2.5)
			bulb.position = p + Vector3.DOWN * 0.25
			bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(bulb)
			_bulbs.append(bulb)
	for i in 4:
		var l := OmniLight3D.new()
		var t := (i + 0.5) / 4.0
		l.position = from.lerp(to, t) + Vector3.DOWN * (sag * 4.0 * t * (1.0 - t) + 1.0)
		l.light_color = Color(1.0, 0.8, 0.5)
		l.light_energy = 1.4
		l.omni_range = 9.0
		add_child(l)


func _fireflies() -> void:
	var p := CPUParticles3D.new()
	p.amount = 48
	p.lifetime = 5.0
	p.preprocess = 5.0
	p.position = Vector3(0, 3.0, -8.0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(18, 3, 9)
	p.gravity = Vector3(0, 0.05, 0)
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 0.4
	p.scale_amount_min = 0.12
	p.scale_amount_max = 0.25
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 0.95, 0.5, 0.0))
	ramp.add_point(0.3, Color(1, 0.95, 0.5, 1.0))
	ramp.add_point(0.7, Color(1, 0.9, 0.4, 0.9))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 0.9, 0.4, 0.0))
	p.color_ramp = ramp
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Fx.dot_texture()
	quad.material = m
	p.mesh = quad
	add_child(p)


# --- Интерфейс ---------------------------------------------------------------------------

func _logo_font() -> Font:
	if ResourceLoader.exists(LOGO_FONT):
		return load(LOGO_FONT)
	return UiStyle.title_font()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	# Мягкое затемнение по краям, чтобы интерфейс читался на любом фоне.
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://art/shaders/vignette.gdshader")
	shade.material = sm
	root.add_child(shade)

	_build_logo(root)
	_build_center(root)
	_build_card(root)
	_build_settings_button(root)
	_picker = _build_picker(root)
	_card.move_to_front()  # карточка видна поверх окна выбора: там показываются характеристики
	_settings = _build_settings(root)
	_results = _build_results(root)
	_modes = _build_modes(root)


func _build_logo(root: Control) -> void:
	var logo := HBoxContainer.new()
	logo.set_anchors_preset(Control.PRESET_CENTER_TOP)
	logo.grow_horizontal = Control.GROW_DIRECTION_BOTH
	logo.offset_top = 34
	logo.alignment = BoxContainer.ALIGNMENT_CENTER
	logo.add_theme_constant_override("separation", 18)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(logo)
	_emblem = MenuIcon.new("emblem")
	_emblem.custom_minimum_size = Vector2(170, 170)
	_emblem.resized.connect(func() -> void: _emblem.pivot_offset = _emblem.size / 2.0)
	logo.add_child(_emblem)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", -18)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.add_child(words)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 22)
	words.add_child(line)
	for part: Array in [["BUG", UiStyle.ACCENT], ["LEAGUE", UiStyle.CREAM]]:
		var l := UiStyle.title(part[0], 124, part[1])
		l.label_settings.font = _logo_font()
		l.label_settings.outline_size = 26
		l.label_settings.shadow_offset = Vector2(0, 12)
		line.add_child(l)
	var sub := UiStyle.pill(Color(UiStyle.INK, 0.85), "★  BACKYARD ARENA BRAWL  ★", 20, UiStyle.CREAM)
	sub.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	words.add_child(sub)


func _build_center(root: Control) -> void:
	var panel := PanelContainer.new()
	var ps := UiStyle.panel(30)
	ps.content_margin_left = 36
	ps.content_margin_right = 36
	ps.content_margin_top = 28
	ps.content_margin_bottom = 28
	panel.add_theme_stylebox_override("panel", ps)
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_left = -340
	panel.offset_right = 340
	panel.offset_top = 300
	root.add_child(panel)
	_center = panel
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	panel.add_child(col)

	# --- Главная.
	var home := _page_box(col, "home")
	var online_btn := _big_button("PLAY ONLINE", "with friends anywhere · room PIN", UiStyle.ACCENT)
	online_btn.pressed.connect(_go.bind("online"))
	home.add_child(online_btn)
	var local_btn := _big_button("PLAY ON ONE DEVICE", "2–4 players · keyboard & gamepads", UiStyle.SLATE)
	local_btn.pressed.connect(_go.bind("local"))
	home.add_child(local_btn)
	var row := _row(home)
	var help := UiStyle.button("HOW TO PLAY", UiStyle.STONE, 24)
	help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help.pressed.connect(func() -> void: HowToPlay.open(self))
	row.add_child(help)
	var quit := UiStyle.button("QUIT", UiStyle.STONE, 24)
	quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit.pressed.connect(func() -> void: get_tree().quit())
	quit.visible = not OS.has_feature("web")  # в браузере выйти нельзя
	row.add_child(quit)
	home.add_child(UiStyle.label("%d BUGS  ·  %d ARENAS  ·  %d MODES  ·  FIRST TO %d WINS" % [
		BugCatalog.IDS.size(), GameManager.ARENAS.size(), GameManager.MODE_IDS.size(), GameManager.wins_to_win], 17, UiStyle.MUTED))

	# --- Онлайн: создать комнату или войти по PIN.
	var online := _page_box(col, "online")
	online.add_child(_header("PLAY ONLINE"))
	var create := _big_button("CREATE ROOM", "get a PIN and send it to friends", UiStyle.ACCENT)
	create.pressed.connect(_on_create_room)
	online.add_child(create)
	online.add_child(UiStyle.label("—  OR JOIN A FRIEND  —", 18, UiStyle.MUTED))
	var join_row := _row(online)
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "ENTER PIN"
	_code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code_edit.max_length = 21
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.custom_minimum_size.y = 76
	_code_edit.add_theme_font_override("font", _logo_font())
	_code_edit.add_theme_font_size_override("font_size", 40)
	_code_edit.add_theme_stylebox_override("normal", UiStyle.box(Color(UiStyle.CREAM, 0.95), 18, 0))
	_code_edit.add_theme_stylebox_override("focus", UiStyle.box(Color(1, 1, 1), 18, 0))
	_code_edit.add_theme_color_override("font_color", UiStyle.INK)
	_code_edit.add_theme_color_override("font_placeholder_color", Color(UiStyle.INK, 0.35))
	_code_edit.add_theme_color_override("caret_color", UiStyle.INK)
	_code_edit.text_changed.connect(func(t: String) -> void:
		if not "." in t:
			var col_pos := _code_edit.caret_column
			_code_edit.text = t.to_upper()
			_code_edit.caret_column = col_pos)
	_code_edit.text_submitted.connect(func(_t: String) -> void: _on_join())
	join_row.add_child(_code_edit)
	var join := UiStyle.button("JOIN", UiStyle.SAGE, 34)
	join.custom_minimum_size = Vector2(170, 76)
	join.pressed.connect(_on_join)
	join_row.add_child(join)
	var orow := _row(online)
	var back := UiStyle.button("BACK", UiStyle.STONE, 24)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(_go.bind("home"))
	orow.add_child(back)
	var lan := UiStyle.button("SAME WI‑FI (LAN)", UiStyle.STONE, 22)
	lan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan.tooltip_text = "Host by IP for friends on the same Wi‑Fi: they type your IP in the PIN box."
	lan.pressed.connect(_on_lan)
	lan.visible = not OS.has_feature("web")  # в браузере нет соединений по IP
	orow.add_child(lan)

	# --- Один компьютер: игроки и режим.
	var local := _page_box(col, "local")
	local.add_child(_header("ONE DEVICE"))
	var prow := _option_row(local, "PLAYERS")
	var minus := UiStyle.round_button("‹", UiStyle.SLATE, 28)
	minus.pressed.connect(_on_players.bind(-1))
	_players_label = UiStyle.label("2", 40, UiStyle.CREAM)
	_players_label.label_settings.font = _logo_font()
	_players_label.custom_minimum_size.x = 260
	var plus := UiStyle.round_button("›", UiStyle.SLATE, 28)
	plus.pressed.connect(_on_players.bind(1))
	prow.add_child(minus)
	prow.add_child(_players_label)
	prow.add_child(plus)
	_mode_selector(local)
	local.add_child(UiStyle.label("TOUCH: LEFT THUMB MOVES · RIGHT BUTTONS HIT AND SUPER" if TouchControls.enabled
		else "P1: WASD · SPACE · L-SHIFT      P2: ARROWS · ENTER · R-SHIFT\nP3–P4: GAMEPADS", 16, UiStyle.MUTED))
	var lrow := _row(local)
	var lback := UiStyle.button("BACK", UiStyle.STONE, 24)
	lback.pressed.connect(_go.bind("home"))
	lrow.add_child(lback)
	var choose := UiStyle.button("CHOOSE BUGS  ›", UiStyle.ACCENT, 32)
	choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choose.pressed.connect(_on_choose_bugs)
	lrow.add_child(choose)

	# --- Лобби онлайн-игры.
	var lobby := _page_box(col, "lobby")
	lobby.add_theme_constant_override("separation", 12)
	_room_caption = UiStyle.label("ROOM PIN", 18, UiStyle.MUTED)
	lobby.add_child(_room_caption)
	_room_code = UiStyle.title("", 84, UiStyle.ACCENT)
	_room_code.label_settings.font = _logo_font()
	lobby.add_child(_room_code)
	_lobby_info = UiStyle.label("", 18, UiStyle.CREAM)
	_lobby_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_info.custom_minimum_size.x = 600
	lobby.add_child(_lobby_info)
	_lobby_rows = VBoxContainer.new()
	_lobby_rows.add_theme_constant_override("separation", 6)
	lobby.add_child(_lobby_rows)
	_mode_selector(lobby)
	var brow := _row(lobby)
	var leave := UiStyle.button("LEAVE", UiStyle.STONE, 24)
	leave.pressed.connect(_on_leave)
	brow.add_child(leave)
	_fight_btn = UiStyle.button("FIGHT!", UiStyle.ACCENT, 34)
	_fight_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fight_btn.pressed.connect(_on_fight)
	brow.add_child(_fight_btn)
	_wait_label = UiStyle.label("Waiting for the host to start...", 20, UiStyle.MUTED)
	_wait_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brow.add_child(_wait_label)

	# Строка статуса / ошибки внизу карточки.
	_status_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_status_box.add_theme_stylebox_override("panel", sb)
	col.add_child(_status_box)
	_status = UiStyle.label("", 18, UiStyle.CREAM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_box.add_child(_status)
	_set_status("")


## Карточка твоего жука в лобби: слева, со всеми характеристиками и кнопкой выбора.
func _build_card(root: Control) -> void:
	_card = PanelContainer.new()
	var cs := UiStyle.panel(26)
	cs.content_margin_left = 28
	cs.content_margin_right = 28
	_card.add_theme_stylebox_override("panel", cs)
	_card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_card.offset_left = 50
	_card.offset_bottom = -40
	_card.custom_minimum_size.x = 500
	root.add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_card.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	v.add_child(top)
	top.add_child(UiStyle.label("YOUR BUG", 18, UiStyle.MUTED))
	_card_role = UiStyle.pill(UiStyle.ACCENT, "", 16)
	top.add_child(_card_role)
	_card_name = UiStyle.title("", 46, UiStyle.CREAM)
	_card_name.label_settings.font = _logo_font()
	_card_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(_card_name)
	_card_desc = UiStyle.label("", 17, UiStyle.MUTED)
	_card_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_card_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_desc.custom_minimum_size = Vector2(444, 48)
	v.add_child(_card_desc)
	for key: String in BugCatalog.STAT_KEYS:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		v.add_child(h)
		var name_l := UiStyle.label(STAT_LABELS[key], 16, UiStyle.CREAM)
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_l.custom_minimum_size.x = 130
		h.add_child(name_l)
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 16)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(1, 1, 1, 0.1)
		bg.set_corner_radius_all(8)
		var fill := StyleBoxFlat.new()
		fill.bg_color = UiStyle.ACCENT
		fill.set_corner_radius_all(8)
		bar.add_theme_stylebox_override("background", bg)
		bar.add_theme_stylebox_override("fill", fill)
		h.add_child(bar)
		var val := UiStyle.label("", 16, UiStyle.MUTED)
		val.name = "Value"
		val.custom_minimum_size.x = 44
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		bar.add_child(val)
		val.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
		val.position.x = -50
		_card_bars[key] = bar
	_card_cooldown = UiStyle.label("", 14, UiStyle.MUTED)
	_card_cooldown.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(_card_cooldown)
	var choose := UiStyle.button("       CHOOSE BUG", UiStyle.ACCENT, 28)
	choose.pressed.connect(_open_picker)
	var icon := MenuIcon.new("bug", UiStyle.INK)
	icon.custom_minimum_size = Vector2(40, 40)
	icon.size = Vector2(40, 40)
	icon.position = Vector2(26, 12)
	choose.add_child(icon)
	v.add_child(choose)


func _build_settings_button(root: Control) -> void:
	var btn := UiStyle.round_button("", UiStyle.STONE, 26)
	btn.custom_minimum_size = Vector2(82, 82)
	btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btn.offset_left = -126
	btn.offset_top = 44
	btn.offset_right = -44
	btn.offset_bottom = 126
	btn.tooltip_text = "Settings"
	root.add_child(btn)
	_gear = MenuIcon.new("gear", UiStyle.CREAM)
	_gear.hole = UiStyle.STONE
	_gear.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gear.offset_left = 18
	_gear.offset_top = 16
	_gear.offset_right = -18
	_gear.offset_bottom = -20
	btn.add_child(_gear)
	btn.mouse_entered.connect(func() -> void: _gear.create_tween().tween_property(_gear, "spin", _gear.spin + PI / 4.0, 0.3).set_trans(Tween.TRANS_BACK))
	btn.pressed.connect(func() -> void:
		_settings.visible = not _settings.visible
		if _settings.visible:
			_settings.position.x = 60.0
			_settings.create_tween().tween_property(_settings, "position:x", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT))


func _build_settings(root: Control) -> Control:
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.visible = false
	root.add_child(holder)
	var panel := PanelContainer.new()
	var ps := UiStyle.panel(26)
	ps.bg_color = Color(UiStyle.INK, 0.94)
	ps.content_margin_left = 34
	ps.content_margin_right = 34
	ps.content_margin_top = 26
	ps.content_margin_bottom = 26
	panel.add_theme_stylebox_override("panel", ps)
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_top = 150
	panel.offset_right = -44
	panel.custom_minimum_size.x = 520
	holder.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	var head := UiStyle.title("SETTINGS", 44, UiStyle.CREAM)
	head.label_settings.font = _logo_font()
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(head)
	_slider_row(v, "VOLUME", Settings.master_volume, func(x: float) -> void: Settings.master_volume = x)
	_slider_row(v, "MUSIC", Settings.music_volume, func(x: float) -> void: Settings.music_volume = x)
	_slider_row(v, "SOUND EFFECTS", Settings.sfx_volume, func(x: float) -> void: Settings.sfx_volume = x)
	_slider_row(v, "SCREEN SHAKE", Settings.screen_shake, func(x: float) -> void: Settings.screen_shake = x)
	_toggle_row(v, "FULLSCREEN", Settings.fullscreen, func(on: bool) -> void: Settings.fullscreen = on)
	_toggle_row(v, "VSYNC", Settings.vsync, func(on: bool) -> void: Settings.vsync = on)
	var row := _row(v)
	var tut := UiStyle.button("HOW TO PLAY", UiStyle.STONE, 22)
	tut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tut.pressed.connect(func() -> void:
		holder.visible = false
		HowToPlay.open(self))
	row.add_child(tut)
	var close := UiStyle.button("DONE", UiStyle.ACCENT, 26)
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(func() -> void: holder.visible = false)
	row.add_child(close)
	return holder


func _slider_row(parent: Control, text: String, value: float, setter: Callable) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	parent.add_child(h)
	var l := UiStyle.label(text, 19, UiStyle.CREAM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.custom_minimum_size.x = 190
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.y = 30
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.14)
	track.set_corner_radius_all(6)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = UiStyle.ACCENT
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	var knob := _circle_texture(26, UiStyle.CREAM)
	s.add_theme_icon_override("grabber", knob)
	s.add_theme_icon_override("grabber_highlight", _circle_texture(30, Color(1, 1, 1)))
	h.add_child(s)
	var pct := UiStyle.label("%d%%" % roundi(value * 100), 17, UiStyle.MUTED)
	pct.custom_minimum_size.x = 56
	h.add_child(pct)
	s.value_changed.connect(func(x: float) -> void:
		setter.call(x)
		pct.text = "%d%%" % roundi(x * 100)
		Settings.apply()
		Settings.save())


func _toggle_row(parent: Control, text: String, on: bool, setter: Callable) -> void:
	var h := HBoxContainer.new()
	parent.add_child(h)
	var l := UiStyle.label(text, 19, UiStyle.CREAM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var b := UiStyle.button("ON" if on else "OFF", UiStyle.SAGE if on else UiStyle.STONE, 20)
	b.custom_minimum_size.x = 110
	b.toggle_mode = true
	b.button_pressed = on
	h.add_child(b)
	b.toggled.connect(func(pressed: bool) -> void:
		setter.call(pressed)
		b.text = "ON" if pressed else "OFF"
		var c := UiStyle.SAGE if pressed else UiStyle.STONE
		b.add_theme_stylebox_override("normal", UiStyle.box(c))
		b.add_theme_stylebox_override("hover", UiStyle.box(c.lightened(0.12)))
		b.add_theme_stylebox_override("pressed", UiStyle.box(c.darkened(0.06), 18, 2))
		Settings.apply()
		Settings.save())


func _build_picker(root: Control) -> Control:
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.visible = false
	root.add_child(holder)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.3)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			_close_picker())
	holder.add_child(dim)
	var panel := PanelContainer.new()
	var ps := UiStyle.panel(30)
	ps.bg_color = Color(UiStyle.INK, 0.95)
	panel.add_theme_stylebox_override("panel", ps)
	panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.offset_right = -70
	holder.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	panel.add_child(v)
	var head := UiStyle.title("CHOOSE YOUR BUG", 50, UiStyle.CREAM)
	head.label_settings.font = _logo_font()
	v.add_child(head)
	v.add_child(UiStyle.label("Click a bug to see its stats on the left, then press SELECT", 17, UiStyle.MUTED))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	v.add_child(grid)
	for id: String in BugCatalog.IDS:
		grid.add_child(_picker_tile(id))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	var close := UiStyle.button("CLOSE", UiStyle.STONE, 24)
	close.pressed.connect(_close_picker)
	row.add_child(close)
	_pick_btn = UiStyle.button("SELECT", UiStyle.ACCENT, 30)
	_pick_btn.custom_minimum_size.x = 260
	_pick_btn.pressed.connect(func() -> void:
		if _preview_id != "":
			_pick(_preview_id))
	row.add_child(_pick_btn)
	return holder


func _picker_tile(id: String) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(300, 124)
	var normal := UiStyle.box(Color(1, 1, 1, 0.07), 18, 4)
	var hover := UiStyle.box(Color(UiStyle.ACCENT, 0.3), 18, 4)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var icon := MenuIcon.new("bug", Color(UiStyle.CREAM, 0.35))
	icon.custom_minimum_size = Vector2(30, 30)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(icon)
	var n := UiStyle.label(BugCatalog.display_name(id).to_upper(), 28, UiStyle.CREAM)
	n.label_settings.font = _logo_font()
	v.add_child(n)
	var role := UiStyle.pill(UiStyle.ACCENT, BugCatalog.role(id), 14)
	v.add_child(role)
	b.pressed.connect(_preview.bind(id))
	_tiles[id] = b
	return b


func _build_results(root: Control) -> Control:
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.visible = false
	root.add_child(holder)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(dim)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	var ps := UiStyle.panel(30)
	ps.bg_color = Color(UiStyle.INK, 0.94)
	ps.content_margin_left = 44
	ps.content_margin_right = 44
	ps.content_margin_top = 30
	ps.content_margin_bottom = 30
	panel.add_theme_stylebox_override("panel", ps)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size.x = 640
	panel.offset_left = 20
	panel.offset_right = 20
	holder.add_child(panel)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	return holder


# --- Мелочи интерфейса -------------------------------------------------------------------

func _page_box(parent: Control, page_name: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	parent.add_child(v)
	_pages[page_name] = v
	return v


func _row(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	parent.add_child(h)
	return h


func _header(text: String) -> Label:
	var l := UiStyle.title(text, 50, UiStyle.CREAM)
	l.label_settings.font = _logo_font()
	return l


## Большая кнопка: крупная надпись и под ней подпись мельче.
func _big_button(text: String, sub: String, color: Color) -> Button:
	var b := UiStyle.button("", color, 40)
	b.custom_minimum_size = Vector2(0, 112)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var text_color := UiStyle.INK if color.get_luminance() > 0.55 else UiStyle.CREAM
	var t := UiStyle.label(text, 42, text_color)
	t.label_settings.font = _logo_font()
	t.label_settings.shadow_color = Color(0, 0, 0, 0.15)
	v.add_child(t)
	var s := UiStyle.label(sub, 17, Color(text_color, 0.75))
	s.label_settings.shadow_color = Color(0, 0, 0, 0)
	v.add_child(s)
	return b


func _option_row(parent: Control, caption: String) -> HBoxContainer:
	parent.add_child(UiStyle.label(caption, 16, UiStyle.MUTED))
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 12)
	parent.add_child(h)
	return h


func _mode_selector(parent: Control) -> void:
	var h := _option_row(parent, "MODE")
	var label := UiStyle.label("", 32, UiStyle.CREAM)
	label.label_settings.font = _logo_font()
	label.custom_minimum_size.x = 300
	var change := UiStyle.button("CHANGE", UiStyle.ACCENT, 22)
	change.pressed.connect(_open_modes)
	h.add_child(label)
	h.add_child(change)
	var hint := UiStyle.label("", 16, UiStyle.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 560
	parent.add_child(hint)
	_mode_labels.append(label)
	_mode_hints.append(hint)
	_mode_arrows.append(change)


# --- Экран выбора режима: карточки с картинкой, названием и описанием ---------------------

func _build_modes(root: Control) -> Control:
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.visible = false
	root.add_child(holder)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			holder.visible = false)
	holder.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(center)
	var panel := PanelContainer.new()
	var ps := UiStyle.panel(30)
	ps.bg_color = Color(UiStyle.INK, 0.95)
	ps.content_margin_left = 36
	ps.content_margin_right = 36
	ps.content_margin_top = 26
	ps.content_margin_bottom = 26
	panel.add_theme_stylebox_override("panel", ps)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	panel.add_child(v)
	var head := UiStyle.title("CHOOSE A MODE", 54, UiStyle.CREAM)
	head.label_settings.font = _logo_font()
	v.add_child(head)
	var grid := HFlowContainer.new()
	grid.alignment = FlowContainer.ALIGNMENT_CENTER
	grid.custom_minimum_size.x = 3 * 380 + 2 * 18
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	v.add_child(grid)
	for id: String in GameManager.MODE_IDS:
		grid.add_child(_mode_card(id, holder))
	var close := UiStyle.button("CLOSE", UiStyle.STONE, 24)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(func() -> void: holder.visible = false)
	v.add_child(close)
	return holder


func _mode_card(id: String, holder: Control) -> Control:
	var info: Dictionary = GameManager.MODES[id]
	var b := Button.new()
	b.custom_minimum_size = Vector2(380, 352)
	var normal := UiStyle.box(Color(1, 1, 1, 0.07), 20, 5)
	var hover := UiStyle.box(Color(UiStyle.ACCENT, 0.28), 20, 5)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 12
	v.offset_right = -12
	v.offset_top = 12
	v.offset_bottom = -12
	v.add_theme_constant_override("separation", 8)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	# Картинка режима со скруглёнными углами.
	var frame := PanelContainer.new()
	var fs := StyleBoxFlat.new()
	fs.bg_color = Color(0.2, 0.3, 0.25)
	fs.set_corner_radius_all(14)
	frame.add_theme_stylebox_override("panel", fs)
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.custom_minimum_size = Vector2(356, 200)
	v.add_child(frame)
	var art: String = info.get("art", "")
	if art != "" and ResourceLoader.exists(art):
		var pic := TextureRect.new()
		pic.texture = load(art)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(pic)
	var n := UiStyle.label(String(info["name"]), 30, UiStyle.CREAM)
	n.label_settings.font = _logo_font()
	v.add_child(n)
	var d := UiStyle.label(String(info.get("desc", info["hint"])), 16, UiStyle.MUTED)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size.x = 340
	v.add_child(d)
	b.pressed.connect(func() -> void:
		GameManager.set_mode(id)
		holder.visible = false
		_refresh())
	_mode_cards[id] = b
	return b


func _open_modes() -> void:
	for id: String in _mode_cards:
		var b := _mode_cards[id] as Button
		var on := id == GameManager.mode
		b.add_theme_stylebox_override("normal", UiStyle.box(Color(UiStyle.ACCENT, 0.32) if on else Color(1, 1, 1, 0.07), 20, 5))
	_modes.visible = true
	_modes.modulate.a = 0.0
	_modes.create_tween().tween_property(_modes, "modulate:a", 1.0, 0.18)


static func _circle_texture(d: int, color: Color) -> ImageTexture:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var c := (d - 1) / 2.0
	for y in d:
		for x in d:
			var dist := Vector2(x - c, y - c).length()
			var a := clampf(c - dist + 0.5, 0.0, 1.0)
			var edge := clampf(c - 2.5 - dist + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(UiStyle.OUTLINE.lerp(color, edge), a))
	return ImageTexture.create_from_image(img)
