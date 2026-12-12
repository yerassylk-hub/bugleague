extends Node3D
## Главное меню: жуки на пеньках-подставках (3D) + выбор режима (на одном ПК / онлайн) и жуков.
## Весь текст интерфейса — на английском.

const SLOT_X: Array[float] = [-4.85, -1.62, 1.62, 4.85]
const ROLES: Dictionary = {
	"rhino_beetle": "TANK",
	"mantis": "COUNTER",
	"ant": "SPEED",
	"firefly": "CONTROL",
	"dragonfly": "AIR",
}

var _state: String = "home"  # home | local | lobby
var _join_ip: String = ""
var _stands: Array[Node3D] = []
var _shown: Array[String] = ["", "", "", ""]
var _tags: Array[Label3D] = []
var _t: float = 0.0
var _poke: float = 3.0

var _status: Label
var _status_panel: PanelContainer
var _home_bar: HBoxContainer
var _setup_bar: HBoxContainer
var _ip: LineEdit
var _pickers: Array[VBoxContainer] = []
var _picker_roles: Array[PanelContainer] = []
var _picker_cards: Array[PanelContainer] = []
var _picker_names: Array[Label] = []
var _picker_descs: Array[Label] = []
var _picker_arrows: Array[Array] = []
var _count_box: HBoxContainer
var _start_btn: Button
var _mode_box: HBoxContainer
var _mode_label: Label
var _mode_arrows: Array[Button] = []


func _ready() -> void:
	_build_world()
	_build_ui()
	GameManager.lobby_changed.connect(_refresh)
	GameManager.network_error.connect(_on_network_error)
	GameManager.upnp_changed.connect(_refresh)
	_set_status(GameManager.last_error)
	GameManager.last_error = ""
	if GameManager.online:
		_state = "lobby"
	_refresh()
	if not GameManager.online:
		HowToPlay.show_if_first(self)  # короткое обучение при первом запуске (ui/how_to_play)


func _process(delta: float) -> void:
	_t += delta
	var bugs: Array[BaseBug] = []
	for i in _stands.size():
		for c in _stands[i].get_children():
			var b := c as BaseBug
			if b != null:
				b.facing_yaw = sin(_t * 0.6 + i * 1.7) * 0.5
				bugs.append(b)
	# Время от времени кто-нибудь из жуков «красуется».
	_poke -= delta
	if _poke <= 0.0 and not bugs.is_empty():
		_poke = randf_range(2.5, 4.5)
		bugs.pick_random().model.play(["attack", "ability"].pick_random())


# --- Действия -------------------------------------------------------------------

func _on_local() -> void:
	GameManager.setup_local(2)
	_state = "local"
	_refresh()


func _on_host_room() -> void:
	if GameManager.host_room() != OK:
		_set_status("Couldn't start an online room.")
		return
	_state = "lobby"
	_refresh()


func _on_host() -> void:
	if GameManager.host_game() != OK:
		_set_status("Couldn't host a game. Is port %d already in use?" % GameManager.PORT)
		return
	_state = "lobby"
	_refresh()


func _on_join() -> void:
	_join_ip = _ip.text.strip_edges()
	if _join_ip == "":
		_set_status("Type the room code your friend sees on their screen.")
		return
	# Код комнаты — буквы; IP (для игры в одной Wi‑Fi) — с точками.
	var is_ip := "." in _join_ip or ":" in _join_ip
	var err := GameManager.join_game(_join_ip) if is_ip else GameManager.join_room(_join_ip)
	if err != OK:
		_set_status("Invalid address: %s" % _join_ip)
		return
	_state = "lobby"
	_refresh()


func _on_back() -> void:
	GameManager.leave_game()
	_state = "home"
	_set_status("")
	_refresh()


func _on_count(step: int) -> void:
	GameManager.set_local_count(clampi(GameManager.players.size() + step, 2, 4))


func _on_start() -> void:
	if GameManager.players.size() >= (1 if GameManager.online else 2):
		if GameManager.online:
			GameManager.start_game()
		else:
			# На одном ПК — сначала экран выбора жуков (ui/bug_select), бой стартует оттуда.
			get_tree().change_scene_to_file("res://ui/bug_select/bug_select.tscn")


func _on_mode(step: int) -> void:
	var ids := GameManager.MODE_IDS
	GameManager.set_mode(ids[posmod(ids.find(GameManager.mode) + step, ids.size())])
	_refresh()


func _on_arrow(pid: int, step: int) -> void:
	if GameManager.players.has(pid):
		GameManager.set_bug(pid, BugCatalog.next(GameManager.players[pid]["bug"], step))


func _on_network_error(message: String) -> void:
	_state = "home"
	_set_status(message)
	_refresh()


# --- Обновление экрана -------------------------------------------------------------

func _set_status(text: String) -> void:
	_status.text = text
	_status_panel.visible = text != ""


func _refresh() -> void:
	if GameManager.online and _state == "home":
		_state = "lobby"
	var home := _state == "home"
	_home_bar.get_parent().visible = home
	_setup_bar.get_parent().visible = not home
	var me := GameManager.my_player_id()
	for i in 4:
		var pid := i + 1
		var has := not home and GameManager.players.has(pid)
		var bug_id := ""
		if home:
			bug_id = BugCatalog.IDS[i % BugCatalog.IDS.size()]
		elif has:
			bug_id = GameManager.players[pid]["bug"]
		_show_bug(i, bug_id)
		var tag := _tags[i]
		if home:
			tag.text = ""
		elif has:
			tag.text = "YOU" if GameManager.online and pid == me else "P%d" % pid
			tag.modulate = GameManager.player_color(pid)
		else:
			tag.text = "OPEN SLOT" if GameManager.online else ""
			tag.modulate = Color(UiStyle.CREAM, 0.5)
		_picker_cards[i].modulate.a = 1.0 if (home or has) else 0.0
		var role: String = ROLES.get(bug_id, "")
		(_picker_roles[i].get_node("Text") as Label).text = role
		_picker_roles[i].visible = role != ""
		_picker_names[i].text = BugCatalog.display_name(bug_id)
		_picker_descs[i].text = BugCatalog.description(bug_id)
		var mine := has and (not GameManager.online or pid == me)
		for b: Button in _picker_arrows[i]:
			b.modulate.a = 1.0 if mine else 0.0
			b.disabled = not mine
	_count_box.visible = _state == "local"
	var can_mode := _state == "local" or (GameManager.online and multiplayer.is_server())
	_mode_box.visible = not home
	_mode_label.text = GameManager.mode_title()
	for b in _mode_arrows:
		b.visible = can_mode
	if _state == "local":
		var keys := "Touch: left thumb moves, right buttons HIT and SUPER" if TouchControls.enabled \
			else "P1: WASD · Space · L-Shift      P2: Arrows · Enter · R-Shift"
		_set_status("%s — %s\n%s" % [GameManager.mode_title(), GameManager.mode_hint(), keys])
	_start_btn.visible = _state == "local" or (GameManager.online and multiplayer.is_server())
	if _state == "lobby":
		if GameManager.is_relay() and multiplayer.is_server():
			if GameManager.room_code == "":
				_set_status("Creating a room...\n(the first time the server wakes up, it can take up to a minute)")
			else:
				_set_status("ROOM CODE:  %s\nFriends type it and press JOIN  ·  %d/4 players" % [GameManager.room_code, GameManager.players.size()])
		elif multiplayer.is_server():
			_set_status(_host_status())
		elif me == 0:
			_set_status("Joining %s ...\n(the first time the server wakes up, it can take up to a minute)" % _join_ip)
		else:
			_set_status("Connected! Pick your bug — the host starts the match.\nMode: %s" % GameManager.mode_title())


func _show_bug(slot: int, bug_id: String) -> void:
	if _shown[slot] == bug_id:
		return
	_shown[slot] = bug_id
	for c in _stands[slot].get_children():
		if c is BaseBug:
			c.queue_free()
	if bug_id == "":
		return
	var bug: BaseBug = BugCatalog.scene(bug_id).instantiate()
	bug.showcase = true
	bug.player_id = slot + 1
	_stands[slot].add_child(bug)
	bug.position.y = 0.12
	bug.model.scale = Vector3.ONE * 1.15
	bug.model.play("spawn")


func _host_status() -> String:
	var lines: Array[String] = ["You're hosting  ·  %d/4 players" % GameManager.players.size()]
	match GameManager.upnp_state:
		"working":
			lines.append("Opening your router for online play...")
		"ok":
			lines.append("Friends anywhere join with:  %s" % GameManager.public_ip)
		"cgnat":
			lines.append("Your internet provider blocks direct joins from outside — only same Wi‑Fi or VPN.")
		"failed":
			lines.append("Router didn't open the port (UPnP off?) — only same Wi‑Fi or VPN can join.")
	lines.append("Same Wi‑Fi:  %s" % _local_ip())
	var vpn := _vpn_ip()
	if vpn != "":
		lines.append("Tailscale / VPN:  %s" % vpn)
	return "\n".join(lines)


func _local_ip() -> String:
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			return a
	return "127.0.0.1"


## Адрес Tailscale (100.64–100.127.x.x), если он есть.
func _vpn_ip() -> String:
	for a in IP.get_local_addresses():
		var p := a.split(".")
		if p.size() == 4 and p[0] == "100" and p[1].to_int() >= 64 and p[1].to_int() <= 127:
			return a
	return ""


# --- 3D-сцена ---------------------------------------------------------------------

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	# Рисованное небо с облаками (art/shaders/painted_sky.gdshader).
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://art/shaders/painted_sky.gdshader")
	sm.set_shader_parameter("top_color", Color(0.17, 0.43, 0.85))
	sm.set_shader_parameter("horizon_color", Color(0.7, 0.88, 0.97))
	sm.set_shader_parameter("ground_color", Color(0.3, 0.45, 0.3))
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.6, 0.78)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.95
	env.fog_enabled = true
	env.fog_light_color = Color(0.66, 0.82, 0.95)  # голубая дымка вдали
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 16.0
	env.fog_depth_end = 60.0
	env.fog_density = 0.6
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -40, 0)
	sun.light_energy = 1.15
	sun.light_color = Color(1.0, 0.88, 0.72)
	sun.shadow_enabled = true
	add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	cam.position = Vector3(0, 2.4, 10.0)
	cam.look_at(Vector3(0, 0.75, 0))
	WindFx.add_to(self, Vector3(30.0, 4.0, 16.0), Vector3(0, 2.2, -4.0))  # лепестки на ветру

	var ground := PlaneMesh.new()
	ground.size = Vector2(140, 140)
	Decor.mesh(self, ground, Color(0.36, 0.6, 0.28), Vector3(0, -0.3, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 34:
		var x := rng.randf_range(-24, 24)
		Decor.reed(self, Vector3(x, -0.3, rng.randf_range(-24, -8)), rng.randf_range(3.0, 9.0), rng)
	for i in 5:
		Decor.flower(self, Vector3(rng.randf_range(-12, 12), rng.randf_range(0.0, 1.0), rng.randf_range(-14, -7)),
			rng.randf_range(1.5, 2.3), Color.from_hsv(rng.randf_range(0.05, 0.12), 0.25, 0.95))

	# Подставки — срезы пеньков.
	for i in 4:
		var stand := Node3D.new()
		stand.position = Vector3(SLOT_X[i], 0, 0)
		add_child(stand)
		var stump := CylinderMesh.new()
		stump.top_radius = 1.2
		stump.bottom_radius = 1.3
		stump.height = 0.5
		stump.radial_segments = 40
		Decor.mesh(stand, stump, Color(0.45, 0.32, 0.22), Vector3(0, -0.15, 0))
		var top := CylinderMesh.new()
		top.top_radius = 1.12
		top.bottom_radius = 1.12
		top.height = 0.02
		top.radial_segments = 40
		Decor.mesh(stand, top, Color(0.78, 0.64, 0.45), Vector3(0, 0.11, 0), Vector3.ONE, Vector3.ZERO, 0.1, false)
		for r: float in [0.75, 0.42]:
			var ring := TorusMesh.new()
			ring.inner_radius = r - 0.025
			ring.outer_radius = r
			Decor.mesh(stand, ring, Color(0.62, 0.48, 0.32), Vector3(0, 0.12, 0), Vector3(1, 0.2, 1), Vector3.ZERO, 0.0, false)
		var tag := Label3D.new()
		tag.font = UiStyle.font()
		tag.font_size = 48
		tag.outline_size = 12
		tag.outline_modulate = UiStyle.OUTLINE
		tag.pixel_size = 0.005
		tag.position = Vector3(0, 2.15, 0)
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		stand.add_child(tag)
		_stands.append(stand)
		_tags.append(tag)


# --- Интерфейс --------------------------------------------------------------------

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	# Логотип слева сверху.
	var logo := VBoxContainer.new()
	logo.position = Vector2(84, 56)
	logo.add_theme_constant_override("separation", 6)
	root.add_child(logo)
	var title := UiStyle.title("BUG LEAGUE", 96, UiStyle.CREAM)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	logo.add_child(title)
	var line := ColorRect.new()
	line.color = UiStyle.ACCENT
	line.custom_minimum_size = Vector2(140, 5)
	line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	logo.add_child(line)
	var sub := UiStyle.pill(Color(UiStyle.INK, 0.7), "BACKYARD ARENA BRAWL", 18, UiStyle.CREAM)
	sub.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	logo.add_child(sub)

	# Подсказки и статус сети — справа сверху.
	_status_panel = PanelContainer.new()
	_status_panel.add_theme_stylebox_override("panel", UiStyle.panel())
	_status_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_status_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_status_panel.offset_top = 64
	_status_panel.offset_right = -84
	root.add_child(_status_panel)
	_status = UiStyle.label("", 22, UiStyle.CREAM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 620
	_status_panel.add_child(_status)

	# Под каждым жуком — карточка: роль, имя со стрелками, описание суперсилы.
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_top = -360
	row.offset_bottom = -160
	row.offset_left = 30
	row.offset_right = -30
	row.add_theme_constant_override("separation", 24)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(row)
	for i in 4:
		var pid := i + 1
		var card := PanelContainer.new()
		var cs := UiStyle.panel(22)
		cs.bg_color = Color(UiStyle.INK, 0.66)
		cs.content_margin_top = 12
		cs.content_margin_bottom = 14
		cs.content_margin_left = 16
		cs.content_margin_right = 16
		card.add_theme_stylebox_override("panel", cs)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_SHRINK_END
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(card)
		var col := VBoxContainer.new()
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_theme_constant_override("separation", 6)
		card.add_child(col)
		var role := UiStyle.pill(UiStyle.ACCENT, "", 15)
		(role.get_node("Text") as Label).label_settings.font = UiStyle.title_font()
		col.add_child(role)
		var name_line := HBoxContainer.new()
		name_line.alignment = BoxContainer.ALIGNMENT_CENTER
		name_line.add_theme_constant_override("separation", 10)
		col.add_child(name_line)
		var left := UiStyle.round_button("‹", UiStyle.STONE, 28)
		left.pressed.connect(_on_arrow.bind(pid, -1))
		var name_label := UiStyle.label("", 34, UiStyle.CREAM)
		name_label.label_settings.font = UiStyle.title_font()
		name_label.custom_minimum_size.x = 230
		var right := UiStyle.round_button("›", UiStyle.STONE, 28)
		right.pressed.connect(_on_arrow.bind(pid, 1))
		name_line.add_child(left)
		name_line.add_child(name_label)
		name_line.add_child(right)
		var desc := UiStyle.label("", 18, UiStyle.MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(340, 56)
		desc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(desc)
		_pickers.append(col)
		_picker_cards.append(card)
		_picker_roles.append(role)
		_picker_names.append(name_label)
		_picker_descs.append(desc)
		_picker_arrows.append([left, right])

	# Нижняя панель главного экрана.
	_home_bar = _bottom_bar(root)
	var local_btn := UiStyle.button("PLAY LOCAL", UiStyle.ACCENT, 30)
	local_btn.pressed.connect(_on_local)
	_home_bar.add_child(local_btn)
	var host_btn := UiStyle.button("CREATE ROOM", UiStyle.SLATE, 30)
	host_btn.pressed.connect(_on_host_room)
	_home_bar.add_child(host_btn)
	_ip = LineEdit.new()
	_ip.placeholder_text = "Room code"
	_ip.custom_minimum_size.x = 240
	_ip.add_theme_font_override("font", UiStyle.font())
	_ip.add_theme_font_size_override("font_size", 24)
	_ip.add_theme_stylebox_override("normal", UiStyle.box(Color(UiStyle.CREAM, 0.95), 14, 0))
	_ip.add_theme_stylebox_override("focus", UiStyle.box(Color(UiStyle.CREAM, 1.0), 14, 0))
	_ip.add_theme_color_override("font_color", UiStyle.INK)
	_ip.add_theme_color_override("font_placeholder_color", Color(UiStyle.INK, 0.45))
	_ip.add_theme_color_override("caret_color", UiStyle.INK)
	_ip.text_submitted.connect(func(_t: String) -> void: _on_join())
	_home_bar.add_child(_ip)
	var join_btn := UiStyle.button("JOIN", UiStyle.SAGE, 30)
	join_btn.pressed.connect(_on_join)
	_home_bar.add_child(join_btn)
	var lan_btn := UiStyle.button("LAN", UiStyle.STONE, 24)
	lan_btn.tooltip_text = "Host by IP: for the same Wi‑Fi (friends type your IP in the code box)"
	lan_btn.pressed.connect(_on_host)
	_home_bar.add_child(lan_btn)
	# В браузере нет прямых соединений по IP: только комнаты по коду.
	lan_btn.visible = not OS.has_feature("web")
	var help_btn := UiStyle.button("HOW TO PLAY", UiStyle.STONE, 24)
	help_btn.pressed.connect(func() -> void: HowToPlay.open(self))
	_home_bar.add_child(help_btn)
	var quit_btn := UiStyle.button("QUIT", UiStyle.STONE, 24)
	quit_btn.pressed.connect(func() -> void: get_tree().quit())
	_home_bar.add_child(quit_btn)
	quit_btn.visible = not OS.has_feature("web")

	# Нижняя панель выбора жуков.
	_setup_bar = _bottom_bar(root)
	var back := UiStyle.button("BACK", UiStyle.STONE, 26)
	back.pressed.connect(_on_back)
	_setup_bar.add_child(back)
	_count_box = HBoxContainer.new()
	_count_box.add_theme_constant_override("separation", 10)
	_setup_bar.add_child(_count_box)
	var minus := UiStyle.button("−  PLAYER", UiStyle.STONE, 24)
	minus.pressed.connect(_on_count.bind(-1))
	var plus := UiStyle.button("+  PLAYER", UiStyle.STONE, 24)
	plus.pressed.connect(_on_count.bind(1))
	_count_box.add_child(minus)
	_count_box.add_child(plus)
	_mode_box = HBoxContainer.new()
	_mode_box.add_theme_constant_override("separation", 8)
	_setup_bar.add_child(_mode_box)
	var mode_prev := UiStyle.round_button("‹", UiStyle.SLATE, 26)
	mode_prev.pressed.connect(_on_mode.bind(-1))
	var mode_next := UiStyle.round_button("›", UiStyle.SLATE, 26)
	mode_next.pressed.connect(_on_mode.bind(1))
	var mode_col := VBoxContainer.new()
	mode_col.add_theme_constant_override("separation", -4)
	var mode_cap := UiStyle.label("MODE", 13, UiStyle.MUTED)
	_mode_label = UiStyle.label("", 22, UiStyle.CREAM)
	_mode_label.label_settings.font = UiStyle.title_font()
	_mode_label.custom_minimum_size.x = 250
	mode_col.add_child(mode_cap)
	mode_col.add_child(_mode_label)
	_mode_box.add_child(mode_prev)
	_mode_box.add_child(mode_col)
	_mode_box.add_child(mode_next)
	_mode_arrows = [mode_prev, mode_next]
	_start_btn = UiStyle.button("FIGHT!", UiStyle.ACCENT, 36)
	_start_btn.custom_minimum_size.x = 260
	_start_btn.pressed.connect(_on_start)
	_setup_bar.add_child(_start_btn)


func _bottom_bar(root: Control) -> HBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel())
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_bottom = -40
	root.add_child(panel)
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 14)
	panel.add_child(bar)
	return bar
