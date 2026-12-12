extends Node3D
## Главное меню: жуки на листиках-подставках (3D) + кнопки «на одном ПК» и «онлайн».
## Тут же выбор жуков: стрелки ◀ ▶ под каждым игроком.

const SLOT_X: Array[float] = [-4.85, -1.62, 1.62, 4.85]

var _state: String = "home"  # home | local | lobby
var _join_ip: String = ""
var _stands: Array[Node3D] = []
var _shown: Array[String] = ["", "", "", ""]
var _tags: Array[Label3D] = []
var _t: float = 0.0
var _poke: float = 2.0

var _title: Label
var _status: Label
var _home: VBoxContainer
var _ip: LineEdit
var _setup: Control
var _pickers: Array[VBoxContainer] = []
var _picker_names: Array[Label] = []
var _picker_descs: Array[Label] = []
var _picker_arrows: Array[Array] = []
var _count_box: HBoxContainer
var _start_btn: Button


func _ready() -> void:
	_build_world()
	_build_ui()
	GameManager.lobby_changed.connect(_refresh)
	GameManager.network_error.connect(_on_network_error)
	_status.text = GameManager.last_error
	GameManager.last_error = ""
	_refresh()


func _process(delta: float) -> void:
	_t += delta
	_title.rotation = sin(_t * 1.5) * 0.02
	_title.scale = Vector2.ONE * (1.0 + sin(_t * 3.0) * 0.015)
	var bugs: Array[BaseBug] = []
	for i in _stands.size():
		for c in _stands[i].get_children():
			var b := c as BaseBug
			if b != null:
				b.facing_yaw = sin(_t * 0.7 + i) * 0.6
				bugs.append(b)
	# Жуки иногда «красуются»: машут, подпрыгивают.
	_poke -= delta
	if _poke <= 0.0 and not bugs.is_empty():
		_poke = randf_range(1.2, 2.5)
		bugs.pick_random().model.play(["attack", "ability", "victory"].pick_random())


# --- Действия -------------------------------------------------------------------

func _on_local() -> void:
	GameManager.setup_local(2)
	_state = "local"
	_status.text = "Игрок 1: WASD + Space + Left Shift     Игрок 2: стрелки + Enter + Right Shift"
	_refresh()


func _on_host() -> void:
	var err := GameManager.host_game()
	if err != OK:
		_status.text = "Не получилось создать игру (порт %d занят?)" % GameManager.PORT
		return
	_state = "lobby"
	_refresh()


func _on_join() -> void:
	_join_ip = _ip.text.strip_edges()
	if _join_ip == "":
		_join_ip = "127.0.0.1"
	if GameManager.join_game(_join_ip) != OK:
		_status.text = "Неверный адрес: %s" % _join_ip
		return
	_state = "lobby"
	_refresh()


func _on_back() -> void:
	GameManager.leave_game()
	_state = "home"
	_status.text = ""
	_refresh()


func _on_count(step: int) -> void:
	GameManager.set_local_count(clampi(GameManager.players.size() + step, 2, 4))


func _on_start() -> void:
	if GameManager.players.size() >= (1 if GameManager.online else 2):
		GameManager.start_game()


func _on_arrow(pid: int, step: int) -> void:
	if GameManager.players.has(pid):
		GameManager.set_bug(pid, BugCatalog.next(GameManager.players[pid]["bug"], step))


func _on_network_error(message: String) -> void:
	_state = "home"
	_status.text = message
	_refresh()


# --- Обновление экрана -------------------------------------------------------------

func _refresh() -> void:
	_home.visible = _state == "home"
	_setup.visible = _state != "home"
	var me := GameManager.my_player_id()
	for i in 4:
		var pid := i + 1
		var has := _state != "home" and GameManager.players.has(pid)
		var bug_id := ""
		if _state == "home":
			bug_id = BugCatalog.IDS[i % BugCatalog.IDS.size()]
		elif has:
			bug_id = GameManager.players[pid]["bug"]
		_show_bug(i, bug_id)
		var tag := _tags[i]
		if _state == "home":
			tag.text = BugCatalog.display_name(bug_id)
			tag.modulate = Color.WHITE
		elif has:
			var you := GameManager.online and pid == me
			tag.text = "ИГРОК %d%s" % [pid, "\nэто ты" if you else ""]
			tag.modulate = GameManager.player_color(pid)
		else:
			tag.text = "свободно" if GameManager.online else ""
			tag.modulate = Color(1, 1, 1, 0.6)
		_pickers[i].modulate.a = 1.0 if (_state == "home" or has) else 0.0
		_picker_names[i].text = BugCatalog.display_name(bug_id)
		_picker_descs[i].text = BugCatalog.description(bug_id)
		var mine := has and (not GameManager.online or pid == me)
		for b: Button in _picker_arrows[i]:
			b.modulate.a = 1.0 if mine else 0.0
			b.disabled = not mine
	_count_box.visible = _state == "local"
	_start_btn.visible = _state == "local" or (GameManager.online and multiplayer.is_server())
	if _state == "lobby":
		if multiplayer.is_server():
			_status.text = "Ты хост. Друзья в той же Wi‑Fi вводят IP:  %s\nИгроков: %d из 4" % [_local_ip(), GameManager.players.size()]
		elif me == 0:
			_status.text = "Подключаемся к %s ..." % _join_ip
		else:
			_status.text = "Подключено! Выбери жука и жди, пока хост нажмёт «В БОЙ!»"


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
	bug.model.scale = Vector3.ONE * 1.15
	bug.model.play("spawn")


func _local_ip() -> String:
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			return a
	return "127.0.0.1"


# --- Построение -----------------------------------------------------------------

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.33, 0.6, 0.95)
	sm.sky_horizon_color = Color(0.85, 0.93, 1.0)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 1.3
	sun.light_color = Color(1, 0.96, 0.88)
	sun.shadow_enabled = true
	add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	cam.position = Vector3(0, 2.4, 10.0)
	cam.look_at(Vector3(0, 0.9, 0))

	var ground := PlaneMesh.new()
	ground.size = Vector2(120, 120)
	Decor.mesh(self, ground, Color(0.45, 0.75, 0.35), Vector3(0, -0.3, 0), Vector3.ONE, Vector3.ZERO, 0.0, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 30:
		Decor.reed(self, Vector3(rng.randf_range(-22, 22), -0.3, rng.randf_range(-22, -7)), rng.randf_range(3.0, 9.0), rng)
	for i in 6:
		Decor.flower(self, Vector3(rng.randf_range(-12, 12), rng.randf_range(0.0, 1.5), rng.randf_range(-12, -5)),
			rng.randf_range(1.5, 2.5), Color.from_hsv(rng.randf_range(0.8, 1.05), 0.45, 1.0))

	for i in 4:
		var stand := Node3D.new()
		stand.position = Vector3(SLOT_X[i], 0, 0)
		add_child(stand)
		var disc := CylinderMesh.new()
		disc.top_radius = 1.25
		disc.bottom_radius = 1.15
		disc.height = 0.25
		disc.radial_segments = 40
		Decor.mesh(stand, disc, Color(0.42, 0.78, 0.3), Vector3(0, -0.13, 0))
		var tag := Label3D.new()
		tag.font = UiStyle.font()
		tag.font_size = 60
		tag.outline_size = 16
		tag.outline_modulate = UiStyle.OUTLINE
		tag.pixel_size = 0.005
		tag.position = Vector3(0, 2.1, 0)
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		stand.add_child(tag)
		_stands.append(stand)
		_tags.append(tag)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	_title = UiStyle.label("ЖУЧЬЯ ЛИГА", 130, Color(1, 0.85, 0.2), 30)
	_title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_title.offset_top = 20
	_title.offset_bottom = 190
	_title.pivot_offset = Vector2(960, 85)
	root.add_child(_title)

	_status = UiStyle.label("", 30, Color.WHITE, 10)
	_status.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_status.offset_top = 190
	_status.offset_bottom = 290
	root.add_child(_status)

	# Главный экран: кнопки по центру внизу.
	_home = VBoxContainer.new()
	_home.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_home.offset_left = -330
	_home.offset_right = 330
	_home.offset_top = -330
	_home.offset_bottom = -30
	_home.add_theme_constant_override("separation", 14)
	root.add_child(_home)
	var local_btn := UiStyle.button("ИГРАТЬ НА ОДНОМ ПК", Color(1.0, 0.72, 0.15), 38)
	local_btn.pressed.connect(_on_local)
	_home.add_child(local_btn)
	var host_btn := UiStyle.button("СОЗДАТЬ ОНЛАЙН-ИГРУ", Color(0.25, 0.6, 1.0))
	host_btn.pressed.connect(_on_host)
	_home.add_child(host_btn)
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 10)
	_home.add_child(join_row)
	_ip = LineEdit.new()
	_ip.placeholder_text = "IP друга, напр. 192.168.1.5"
	_ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip.add_theme_font_override("font", UiStyle.font())
	_ip.add_theme_font_size_override("font_size", 26)
	_ip.add_theme_stylebox_override("normal", UiStyle.box(Color(1, 1, 1, 0.92), 18, 4))
	_ip.add_theme_color_override("font_color", UiStyle.OUTLINE)
	join_row.add_child(_ip)
	var join_btn := UiStyle.button("ВОЙТИ", Color(0.3, 0.8, 0.35))
	join_btn.pressed.connect(_on_join)
	join_row.add_child(join_btn)
	var quit_btn := UiStyle.button("ВЫХОД", Color(0.9, 0.35, 0.35), 26)
	quit_btn.pressed.connect(func() -> void: get_tree().quit())
	_home.add_child(quit_btn)

	# Экран выбора: под каждым жуком стрелки, внизу кнопки.
	_setup = Control.new()
	_setup.set_anchors_preset(Control.PRESET_FULL_RECT)
	_setup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_setup)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_top = -330
	row.offset_bottom = -150
	_setup.add_child(row)
	for i in 4:
		var pid := i + 1
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(col)
		var line := HBoxContainer.new()
		line.alignment = BoxContainer.ALIGNMENT_CENTER
		line.add_theme_constant_override("separation", 10)
		col.add_child(line)
		var left := UiStyle.button("◀", Color(0.95, 0.95, 1.0), 30)
		left.pressed.connect(_on_arrow.bind(pid, -1))
		var name_label := UiStyle.label("", 38, Color.WHITE, 12)
		name_label.custom_minimum_size.x = 230
		var right := UiStyle.button("▶", Color(0.95, 0.95, 1.0), 30)
		right.pressed.connect(_on_arrow.bind(pid, 1))
		line.add_child(left)
		line.add_child(name_label)
		line.add_child(right)
		var desc := UiStyle.label("", 22, Color(1, 1, 1, 0.95), 8)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(400, 80)
		col.add_child(desc)
		_pickers.append(col)
		_picker_names.append(name_label)
		_picker_descs.append(desc)
		_picker_arrows.append([left, right])

	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar.offset_left = -600
	bar.offset_right = 600
	bar.offset_top = -130
	bar.offset_bottom = -30
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 18)
	_setup.add_child(bar)
	var back := UiStyle.button("НАЗАД", Color(0.9, 0.35, 0.35), 30)
	back.pressed.connect(_on_back)
	bar.add_child(back)
	_count_box = HBoxContainer.new()
	_count_box.add_theme_constant_override("separation", 10)
	bar.add_child(_count_box)
	var minus := UiStyle.button("− ИГРОК", Color(0.55, 0.5, 0.85), 30)
	minus.pressed.connect(_on_count.bind(-1))
	var plus := UiStyle.button("+ ИГРОК", Color(0.55, 0.5, 0.85), 30)
	plus.pressed.connect(_on_count.bind(1))
	_count_box.add_child(minus)
	_count_box.add_child(plus)
	_start_btn = UiStyle.button("В БОЙ!", Color(1.0, 0.72, 0.15), 44)
	_start_btn.pressed.connect(_on_start)
	bar.add_child(_start_btn)
