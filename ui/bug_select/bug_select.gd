extends Control
## Экран выбора жука (игра на одном ПК): большая 3D-карточка выбранного жука, досье с настоящими
## характеристиками, пятиугольная диаграмма и ряд портретов внизу.
## Каждый игрок листает своими клавишами (влево/вправо), фиксирует выбор атакой, отменяет суперсилой.
## Когда все выбрали — бой начинается сам. Esc — назад в меню.
## Открывается из главного меню: get_tree().change_scene_to_file("res://ui/bug_select/bug_select.tscn").

const MENU_SCENE: String = "res://ui/main_menu.tscn"
const BG_SHADER: Shader = preload("res://ui/bug_select/select_bg.gdshader")
const AXES: Array[String] = ["WEIGHT", "SPEED", "POWER", "STABILITY", "REACH"]

## Через сколько секунд после выбора всех игроков начинается бой.
@export var start_delay: float = 1.1
## Скорость вращения жука на большой карточке (рад/с).
@export var hero_spin: float = 0.55

## bug_id -> {"mass", "speed", "power", "stability", "reach", "get_up"} — сырые значения из сцен жуков.
var _stats: Dictionary = {}
## bug_id -> Array[float] — нормированные 0..1 значения для диаграммы.
var _norm: Dictionary = {}
var _roles: Dictionary = {}

var _pids: Array[int] = []
var _cursor: Dictionary = {}  # pid -> индекс жука
var _locked: Dictionary = {}  # pid -> bool
var _focus_pid: int = 1
var _starting: bool = false

var _hero_world: Node3D
var _hero_stand: Node3D
var _drag_pause: float = 0.0  ## после ручного поворота жук пару секунд не крутится сам
var _hero_bug: BaseBug
var _hero_id: String = ""
var _hero_key: OmniLight3D
var _hero_rim: OmniLight3D
var _name_label: Label
var _role_box: HBoxContainer
var _desc_label: Label
var _facts: VBoxContainer
var _radar: RadarChart
var _cards: Array[Control] = []
var _card_badges: Array[HBoxContainer] = []
var _player_chips: Dictionary = {}  # pid -> PanelContainer в шапке
var _banner: Label
var _bg_mat: ShaderMaterial
var _select_btn: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_roles = _load_roles()
	_collect_stats()
	_pids.assign(GameManager.players.keys())
	_pids.sort()
	if _pids.is_empty():
		GameManager.setup_local(2)
		_pids.assign(GameManager.players.keys())
		_pids.sort()
	for pid in _pids:
		var bug_id: String = GameManager.players[pid]["bug"]
		_cursor[pid] = maxi(BugCatalog.IDS.find(bug_id), 0)
		_locked[pid] = GameManager.is_bot(pid)  # боты уже выбрали (случайного жука)
	_focus_pid = _pids[0]
	for pid in _pids:
		if not GameManager.is_bot(pid):
			_focus_pid = pid
			break
	_build_ui()
	_refresh(true)
	# Плавное появление экрана.
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.35)


func _process(delta: float) -> void:
	if _hero_stand != null:
		_drag_pause = maxf(_drag_pause - delta, 0.0)
		if _drag_pause <= 0.0:
			_hero_stand.rotation.y += hero_spin * delta
	if _starting:
		return
	if Input.is_action_just_pressed("ui_cancel"):
		get_tree().change_scene_to_file(MENU_SCENE)
		return
	var changed := false
	for pid in _pids:
		if GameManager.is_bot(pid):
			continue
		var act := "p%d_" % pid
		if not _locked[pid]:
			var step := 0
			if Input.is_action_just_pressed(act + "left") or Input.is_action_just_pressed(act + "up"):
				step = -1
			elif Input.is_action_just_pressed(act + "right") or Input.is_action_just_pressed(act + "down"):
				step = 1
			if step != 0:
				_cursor[pid] = posmod(int(_cursor[pid]) + step, BugCatalog.IDS.size())
				_focus_pid = pid
				changed = true
			if Input.is_action_just_pressed(act + "attack"):
				_lock(pid, true)
				changed = true
		elif Input.is_action_just_pressed(act + "ability"):
			_lock(pid, false)
			changed = true
	if changed:
		_refresh(false)


func _on_hero_input(e: InputEvent) -> void:
	var dx := 0.0
	if e is InputEventMouseMotion and (e as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
		dx = (e as InputEventMouseMotion).relative.x
	elif e is InputEventScreenDrag:
		dx = (e as InputEventScreenDrag).relative.x
	if dx != 0.0 and _hero_stand != null:
		_hero_stand.rotation.y += dx * 0.012
		_drag_pause = 2.5


func _lock(pid: int, on: bool) -> void:
	_locked[pid] = on
	_focus_pid = pid
	var bug_id: String = BugCatalog.IDS[int(_cursor[pid])]
	GameManager.set_bug(pid, bug_id)
	if on and _hero_bug != null and _hero_id == bug_id:
		_hero_bug.model.play("victory")
	var chip: Control = _player_chips.get(pid)
	if chip != null:
		chip.pivot_offset = chip.size / 2.0
		var tw := chip.create_tween()
		tw.tween_property(chip, "scale", Vector2(1.15, 1.15), 0.08)
		tw.tween_property(chip, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for p in _pids:
		if not _locked[p]:
			return
	_begin_fight()


func _begin_fight() -> void:
	_starting = true
	for pid in _pids:
		GameManager.set_bug(pid, BugCatalog.IDS[int(_cursor[pid])])
	_banner.text = "FIGHT!"
	_banner.visible = true
	_banner.pivot_offset = _banner.size / 2.0
	_banner.scale = Vector2(2.2, 2.2)
	_banner.modulate.a = 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(_banner, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_banner, "modulate:a", 1.0, 0.15)
	tw.chain().tween_interval(maxf(start_delay - 0.35, 0.1))
	tw.chain().tween_property(self, "modulate:a", 0.0, 0.25)
	tw.chain().tween_callback(GameManager.start_game)


## Клик по карточке только показывает жука (можно спокойно посмотреть всех).
## Выбор — кнопкой SELECT, повторным кликом по той же карточке или клавишей атаки.
func _on_card_clicked(index: int) -> void:
	if _starting:
		return
	for pid in _pids:
		if not _locked[pid]:
			if int(_cursor[pid]) == index and _focus_pid == pid:
				_lock(pid, true)
			else:
				_cursor[pid] = index
				_focus_pid = pid
			_refresh(false)
			return


func _on_select_pressed() -> void:
	if _starting:
		return
	var pid := _first_unlocked()
	if pid > 0:
		_lock(pid, true)
		_refresh(false)


func _first_unlocked() -> int:
	if not _locked.get(_focus_pid, true):
		return _focus_pid
	for pid in _pids:
		if not _locked[pid]:
			return pid
	return 0


# --- Данные ------------------------------------------------------------------------

func _load_roles() -> Dictionary:
	var roles := {}
	for id: String in BugCatalog.IDS:
		roles[id] = BugCatalog.role(id)
	return roles


## Считываем настоящие параметры из сцен жуков, чтобы диаграмма всегда совпадала с балансом.
func _collect_stats() -> void:
	var lo: Array[float] = [INF, INF, INF, INF, INF]
	var hi: Array[float] = [-INF, -INF, -INF, -INF, -INF]
	for id: String in BugCatalog.IDS:
		var bug: BaseBug = BugCatalog.scene(id).instantiate()
		var s := {
			"mass": bug.mass,
			"speed": bug.max_speed,
			"power": bug.attack_impulse + bug.max_speed * bug.mass * bug.momentum_transfer,
			"stability": bug.flip_speed_threshold * bug.mass,
			"reach": bug.body_radius + bug.attack_range,
			"get_up": bug.get_up_time * bug.mass / maxf(bug.reference_mass, 0.01),
		}
		bug.free()
		_stats[id] = s
		var raw: Array[float] = [s["mass"], s["speed"], s["power"], s["stability"], s["reach"]]
		for i in raw.size():
			lo[i] = minf(lo[i], raw[i])
			hi[i] = maxf(hi[i], raw[i])
	for id: String in BugCatalog.IDS:
		var s: Dictionary = _stats[id]
		var raw: Array[float] = [s["mass"], s["speed"], s["power"], s["stability"], s["reach"]]
		var n: Array[float] = []
		for i in raw.size():
			var span := hi[i] - lo[i]
			n.append(0.3 + 0.7 * ((raw[i] - lo[i]) / span if span > 0.0001 else 0.5))
		_norm[id] = n


# --- Обновление ---------------------------------------------------------------------

func _refresh(instant: bool) -> void:
	if _select_btn != null:
		var next := _first_unlocked()
		_select_btn.visible = next > 0 and not _starting
		_select_btn.text = "SELECT  P%d" % next if _pids.size() > 1 else "SELECT"
	var bug_id: String = BugCatalog.IDS[int(_cursor[_focus_pid])]
	var color := GameManager.player_color(_focus_pid)
	_show_hero(bug_id, color, instant)
	_name_label.text = BugCatalog.display_name(bug_id).to_upper()
	_desc_label.text = BugCatalog.description(bug_id)
	for c in _role_box.get_children():
		c.queue_free()
	var role: String = _roles.get(bug_id, "")
	if role != "":
		_role_box.add_child(UiStyle.pill(UiStyle.ACCENT, role, 18))
	_role_box.add_child(UiStyle.pill(Color(color, 0.9), "P%d" % _focus_pid, 18))
	_fill_facts(bug_id)
	var compare: Array = []
	for pid in _pids:
		if pid == _focus_pid:
			continue
		var other_id: String = BugCatalog.IDS[int(_cursor[pid])]
		compare.append({"values": _norm[other_id], "color": GameManager.player_color(pid)})
	_radar.set_data(AXES, _norm[bug_id], color, compare)
	if _bg_mat != null:
		_bg_mat.set_shader_parameter("accent", color)
	# Портреты: рамка и метки игроков.
	for i in _cards.size():
		var on_card: Array[int] = []
		for pid in _pids:
			if int(_cursor[pid]) == i:
				on_card.append(pid)
		var badges := _card_badges[i]
		for c in badges.get_children():
			c.queue_free()
		for pid in on_card:
			var txt := ("✓ P%d" if _locked[pid] else "P%d") % pid
			badges.add_child(UiStyle.pill(GameManager.player_color(pid), txt, 16))
		var card := _cards[i]
		var focused := int(_cursor[_focus_pid]) == i
		var sb := _card_style(GameManager.player_color(on_card[0]) if not on_card.is_empty() else Color(1, 1, 1, 0.15), not on_card.is_empty())
		card.add_theme_stylebox_override("panel", sb)
		card.pivot_offset = card.size / 2.0
		var target := Vector2(1.08, 1.08) if focused else Vector2.ONE
		if instant:
			card.scale = target
		else:
			card.create_tween().tween_property(card, "scale", target, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for pid in _pids:
		var chip: PanelContainer = _player_chips[pid]
		var lbl: Label = chip.get_node("Text")
		var bug_name := BugCatalog.display_name(BugCatalog.IDS[int(_cursor[pid])])
		var who := "BOT" if GameManager.is_bot(pid) else "P%d" % pid
		lbl.text = ("%s  ✓ %s" if _locked[pid] else "%s  %s") % [who, bug_name]


func _fill_facts(bug_id: String) -> void:
	for c in _facts.get_children():
		c.queue_free()
	var s: Dictionary = _stats[bug_id]
	var rows := [
		["WEIGHT", "%.2f" % s["mass"]],
		["TOP SPEED", "%.1f" % s["speed"]],
		["HIT POWER", "%.1f" % s["power"]],
		["FLIP RESIST", "%.1f" % s["stability"]],
		["REACH", "%.2f" % s["reach"]],
		["GETS UP IN", "%.1f s" % s["get_up"]],
	]
	for r in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var k := UiStyle.label(r[0], 20, UiStyle.MUTED)
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := UiStyle.label(r[1], 24, UiStyle.CREAM)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(k)
		row.add_child(v)
		_facts.add_child(row)
		var line := ColorRect.new()
		line.color = Color(1, 1, 1, 0.07)
		line.custom_minimum_size = Vector2(0, 1)
		_facts.add_child(line)


func _show_hero(bug_id: String, color: Color, instant: bool) -> void:
	_hero_rim.light_color = color
	if bug_id == _hero_id:
		return
	_hero_id = bug_id
	if _hero_bug != null:
		_hero_bug.queue_free()
	_hero_bug = BugCatalog.scene(bug_id).instantiate()
	_hero_bug.showcase = true
	_hero_bug.player_id = _focus_pid
	_hero_stand.add_child(_hero_bug)
	_hero_bug.position.y = 0.15
	_hero_bug.model.scale = Vector3.ONE * 2.0
	if not instant:
		_hero_bug.model.play("spawn")


# --- Построение интерфейса ----------------------------------------------------------

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = BG_SHADER
	bg.material = _bg_mat
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# Шапка: заголовок, режим и метки игроков.
	var title := UiStyle.title("CHOOSE YOUR BUG", 64, UiStyle.CREAM)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.position = Vector2(64, 28)
	title.size = Vector2(900, 80)
	add_child(title)
	var bar := ColorRect.new()
	bar.color = UiStyle.ACCENT
	bar.position = Vector2(68, 110)
	bar.size = Vector2(140, 6)
	add_child(bar)
	var mode := UiStyle.pill(Color(1, 1, 1, 0.12), GameManager.mode_title(), 18, UiStyle.CREAM)
	mode.position = Vector2(230, 98)
	add_child(mode)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 12)
	chips.alignment = BoxContainer.ALIGNMENT_END
	chips.position = Vector2(960, 44)
	chips.size = Vector2(896, 50)
	add_child(chips)
	for pid in _pids:
		var chip := UiStyle.pill(GameManager.player_color(pid), "P%d" % pid, 20)
		chips.add_child(chip)
		_player_chips[pid] = chip

	# Большая карточка с 3D-жуком.
	var hero := PanelContainer.new()
	hero.add_theme_stylebox_override("panel", _hero_style())
	hero.position = Vector2(60, 140)
	hero.size = Vector2(900, 600)
	add_child(hero)
	# Жука на подставке можно крутить: тянуть мышью или пальцем.
	hero.mouse_default_cursor_shape = Control.CURSOR_DRAG
	hero.gui_input.connect(_on_hero_input)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.transparent_bg = true
	sv.msaa_3d = Viewport.MSAA_4X
	svc.add_child(sv)
	_build_hero_world(sv)
	var name_box := VBoxContainer.new()
	name_box.position = Vector2(100, 600)
	name_box.size = Vector2(840, 130)
	name_box.add_theme_constant_override("separation", 6)
	name_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(name_box)
	_name_label = UiStyle.title("", 72, UiStyle.CREAM)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_box.add_child(_name_label)
	_role_box = HBoxContainer.new()
	_role_box.add_theme_constant_override("separation", 10)
	name_box.add_child(_role_box)

	# Досье.
	var dossier := PanelContainer.new()
	dossier.add_theme_stylebox_override("panel", UiStyle.panel(22))
	dossier.position = Vector2(990, 140)
	dossier.size = Vector2(400, 600)
	add_child(dossier)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 10)
	dossier.add_child(dv)
	var dh := UiStyle.label("FIELD NOTES", 22, UiStyle.ACCENT)
	dh.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	dv.add_child(dh)
	_desc_label = UiStyle.label("", 22, UiStyle.CREAM)
	_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_desc_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.custom_minimum_size = Vector2(340, 130)
	dv.add_child(_desc_label)
	_facts = VBoxContainer.new()
	_facts.add_theme_constant_override("separation", 8)
	dv.add_child(_facts)

	# Диаграмма.
	var radar_panel := PanelContainer.new()
	radar_panel.add_theme_stylebox_override("panel", UiStyle.panel(22))
	radar_panel.position = Vector2(1420, 140)
	radar_panel.size = Vector2(440, 600)
	add_child(radar_panel)
	var rv := VBoxContainer.new()
	radar_panel.add_child(rv)
	var rh := UiStyle.label("STATS", 22, UiStyle.ACCENT)
	rh.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rv.add_child(rh)
	_radar = RadarChart.new()
	_radar.custom_minimum_size = Vector2(384, 480)
	_radar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(_radar)
	var rl := UiStyle.label("outlines: other players' picks", 16, UiStyle.MUTED)
	rv.add_child(rl)

	# Ряд портретов.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.position = Vector2(60, 770)
	row.size = Vector2(1800, 230)
	add_child(row)
	for i in BugCatalog.IDS.size():
		row.add_child(_make_card(i))

	# Подсказка по управлению.
	_select_btn = UiStyle.button("SELECT", UiStyle.ACCENT, 34)
	_select_btn.position = Vector2(660, 630)
	_select_btn.custom_minimum_size = Vector2(270, 84)
	_select_btn.pressed.connect(_on_select_pressed)
	add_child(_select_btn)

	var hint := UiStyle.label("◀ ▶ or click  look      ATTACK / SELECT  lock in      ABILITY  change      ESC  back", 20, UiStyle.MUTED)
	hint.position = Vector2(0, 1022)
	hint.size = Vector2(1920, 40)
	add_child(hint)

	_banner = UiStyle.title("", 180, UiStyle.ACCENT)
	_banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner.visible = false
	add_child(_banner)


func _make_card(index: int) -> Control:
	var bug_id: String = BugCatalog.IDS[index]
	var card := PanelContainer.new()
	# Ширина карточки подстраивается, чтобы все жуки влезли в один ряд.
	var n := BugCatalog.IDS.size()
	card.custom_minimum_size = Vector2(minf(250.0, (1800.0 - 22.0 * (n - 1)) / n), 220)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_on_card_clicked(index))
	var stack := Control.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(stack)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.transparent_bg = true
	sv.msaa_3d = Viewport.MSAA_2X
	svc.add_child(sv)
	_build_portrait_world(sv, bug_id)
	var nm := UiStyle.label(BugCatalog.display_name(bug_id), 22, UiStyle.CREAM)
	nm.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	nm.offset_top = -34
	nm.offset_bottom = -4
	stack.add_child(nm)
	var badges := HBoxContainer.new()
	badges.add_theme_constant_override("separation", 4)
	badges.alignment = BoxContainer.ALIGNMENT_CENTER
	badges.set_anchors_preset(Control.PRESET_TOP_WIDE)
	badges.offset_top = 2
	badges.offset_bottom = 30
	badges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(badges)
	_cards.append(card)
	_card_badges.append(badges)
	return card


func _build_hero_world(sv: SubViewport) -> void:
	_hero_world = Node3D.new()
	sv.add_child(_hero_world)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.55, 0.65)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_hdr_threshold = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	_hero_world.add_child(we)
	var cam := Camera3D.new()
	cam.fov = 32.0
	_hero_world.add_child(cam)
	cam.look_at_from_position(Vector3(0, 2.6, 8.4), Vector3(0.0, 0.7, 0))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0)
	sun.light_energy = 0.85
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.shadow_enabled = true
	_hero_world.add_child(sun)
	_hero_key = OmniLight3D.new()
	_hero_key.position = Vector3(-2.4, 2.2, 2.0)
	_hero_key.light_energy = 0.8
	_hero_key.omni_range = 8.0
	_hero_key.light_color = Color(0.75, 0.85, 1.0)
	_hero_world.add_child(_hero_key)
	# Контровой свет цвета игрока сзади-сбоку: обводит силуэт.
	_hero_rim = OmniLight3D.new()
	_hero_rim.position = Vector3(2.2, 1.6, -2.4)
	_hero_rim.light_energy = 2.4
	_hero_rim.omni_range = 7.0
	_hero_world.add_child(_hero_rim)
	# Подставка-пенёк.
	_hero_stand = Node3D.new()
	_hero_stand.position = Vector3(0.9, 0, 0)
	_hero_world.add_child(_hero_stand)
	var top := CylinderMesh.new()
	top.top_radius = 1.6
	top.bottom_radius = 1.7
	top.height = 0.3
	top.radial_segments = 48
	Decor.mesh(_hero_stand, top, Color(0.55, 0.42, 0.3), Vector3(0, 0, 0), Vector3.ONE, Vector3.ZERO, 0.2)
	var ring := CylinderMesh.new()
	ring.top_radius = 1.1
	ring.bottom_radius = 1.1
	ring.height = 0.02
	ring.radial_segments = 48
	Decor.mesh(_hero_stand, ring, Color(0.46, 0.34, 0.24), Vector3(0, 0.155, 0), Vector3.ONE, Vector3.ZERO, 0.1, false)
	var bark := CylinderMesh.new()
	bark.top_radius = 1.72
	bark.bottom_radius = 1.85
	bark.height = 0.6
	bark.radial_segments = 48
	Decor.mesh(_hero_stand, bark, Color(0.5, 0.33, 0.22), Vector3(0, -0.45, 0), Vector3.ONE, Vector3.ZERO, 0.1)


func _build_portrait_world(sv: SubViewport, bug_id: String) -> void:
	var w := Node3D.new()
	sv.add_child(w)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.7)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	w.add_child(we)
	var cam := Camera3D.new()
	cam.fov = 30.0
	w.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.5, 3.6), Vector3(0, 0.45, 0))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -30, 0)
	sun.light_energy = 1.1
	w.add_child(sun)
	var bug: BaseBug = BugCatalog.scene(bug_id).instantiate()
	bug.showcase = true
	w.add_child(bug)
	bug.rotation.y = 0.35


func _hero_style() -> StyleBoxFlat:
	var sb := UiStyle.panel(26)
	sb.bg_color = Color(0.06, 0.08, 0.08, 0.55)
	sb.border_color = Color(1, 1, 1, 0.16)
	sb.set_border_width_all(2)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	return sb


func _card_style(color: Color, active: bool) -> StyleBoxFlat:
	var sb := UiStyle.panel(20)
	sb.bg_color = Color(0.08, 0.1, 0.1, 0.85) if not active else Color(color.darkened(0.65), 0.9)
	sb.border_color = color if active else Color(1, 1, 1, 0.12)
	sb.set_border_width_all(4 if active else 2)
	sb.shadow_color = Color(color, 0.45) if active else Color(0, 0, 0, 0.3)
	sb.shadow_size = 22 if active else 10
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb
