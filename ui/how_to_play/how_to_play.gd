class_name HowToPlay
extends CanvasLayer
## Короткое обучение «Как играть»: одна карточка в три колонки (управление, переворот, победа).
## Само показывается при первом запуске (флаг в user://settings.cfg), потом — по кнопке в меню.
## Закрывается кнопкой GOT IT, Esc, Enter, Space или кликом мимо карточки.

const SETTINGS_PATH: String = "user://settings.cfg"
const SEEN_KEY: String = "how_to_play_seen"

signal closed

var _dim: ColorRect
var _card: PanelContainer
var _closing: bool = false


## Показать, если игрок ещё ни разу не видел обучение.
static func show_if_first(parent: Node) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	if cfg.get_value("tutorial", SEEN_KEY, false):
		return
	open(parent)


## Показать карточку поверх текущего экрана.
static func open(parent: Node) -> HowToPlay:
	var h := HowToPlay.new()
	parent.add_child(h)
	return h


func _ready() -> void:
	layer = 50
	_build()
	_dim.modulate.a = 0.0
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.92, 0.92)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_dim, "modulate:a", 1.0, 0.2)
	tw.tween_property(_card, "modulate:a", 1.0, 0.22)
	tw.tween_property(_card, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _unhandled_input(event: InputEvent) -> void:
	if _closing:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept") \
			or event.is_action_pressed("p1_attack") or event.is_action_pressed("p2_attack"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	if _closing:
		return
	_closing = true
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("tutorial", SEEN_KEY, true)
	cfg.save(SETTINGS_PATH)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_dim, "modulate:a", 0.0, 0.16)
	tw.tween_property(_card, "modulate:a", 0.0, 0.16)
	tw.tween_property(_card, "scale", Vector2(0.95, 0.95), 0.16)
	tw.chain().tween_callback(func() -> void:
		closed.emit()
		queue_free())


# --- Сборка ---------------------------------------------------------------------

func _build() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.03, 0.05, 0.05, 0.62)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.gui_input.connect(func(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close())
	add_child(_dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_card = PanelContainer.new()
	var sb := UiStyle.panel(30)
	sb.bg_color = Color(UiStyle.INK, 0.96)
	sb.content_margin_left = 44
	sb.content_margin_right = 44
	sb.content_margin_top = 30
	sb.content_margin_bottom = 30
	_card.add_theme_stylebox_override("panel", sb)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.resized.connect(func() -> void: _card.pivot_offset = _card.size / 2.0)
	center.add_child(_card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 22)
	_card.add_child(col)

	var head := VBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	col.add_child(head)
	head.add_child(UiStyle.title("HOW TO PLAY", 56, UiStyle.CREAM))
	var line := ColorRect.new()
	line.color = UiStyle.ACCENT
	line.custom_minimum_size = Vector2(120, 5)
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	head.add_child(line)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	col.add_child(row)
	row.add_child(_controls_tile())
	row.add_child(_text_tile("2", "FLIP 'EM", UiStyle.SLATE, [
		"Hit hard to flip a bug on its back.",
		"A flipped bug can't move or attack.",
		"Flipped yourself? Mash ATTACK to get up faster.",
		"Heavy bugs flip less but get up slower.",
	]))
	row.add_child(_text_tile("3", "WIN", UiStyle.SAGE, [
		"Push everyone off the edge.",
		"Last bug standing wins the round.",
		"First to 3 round wins takes the match!",
		"Each bug has a SUPER: try them all!",
	]))

	var ok := UiStyle.button("GOT IT!", UiStyle.ACCENT, 32)
	ok.custom_minimum_size.x = 240
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.pressed.connect(close)
	col.add_child(ok)


## Плитка с номером шага, заголовком и тонкой цветной полосой сверху.
func _tile(num: String, title_text: String, color: Color) -> Array:
	var tile := PanelContainer.new()
	var sb := UiStyle.box(Color(1, 1, 1, 0.05), 22, 0)
	sb.shadow_size = 0
	sb.border_width_top = 5
	sb.border_color = color
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 18
	sb.content_margin_bottom = 20
	tile.add_theme_stylebox_override("panel", sb)
	tile.custom_minimum_size = Vector2(400, 0)
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	tile.add_child(body)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	body.add_child(top)
	var badge := UiStyle.pill(color, num, 22)
	(badge.get_node("Text") as Label).label_settings.font = UiStyle.title_font()
	top.add_child(badge)
	var t := UiStyle.label(title_text, 30, UiStyle.CREAM)
	t.label_settings.font = UiStyle.title_font()
	top.add_child(t)
	return [tile, body]


func _text_tile(num: String, title_text: String, color: Color, lines: Array) -> PanelContainer:
	var parts := _tile(num, title_text, color)
	var body: VBoxContainer = parts[1]
	for s: String in lines:
		var l := UiStyle.label("•  " + s, 21, UiStyle.MUTED)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 350
		body.add_child(l)
	return parts[0]


func _controls_tile() -> PanelContainer:
	var parts := _tile("1", "CONTROLS", UiStyle.ACCENT)
	var body: VBoxContainer = parts[1]
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 12)
	body.add_child(grid)
	for cap: String in ["", "MOVE", "HIT", "SUPER"]:
		var c := UiStyle.label(cap, 15, UiStyle.MUTED)
		grid.add_child(c)
	var note_text := "P3–P4: gamepads"
	if TouchControls.enabled:
		# Телефон: джойстик там, где коснулся пальцем, справа кнопки.
		_controls_row(grid, 1, ["THUMB", "HIT", "SUPER"])
		note_text = "Touch anywhere on the left to move.\nTwo on one phone: P1 left half, P2 right half."
	else:
		_controls_row(grid, 1, ["WASD", "SPACE", "L-SHIFT"])
		_controls_row(grid, 2, ["ARROWS", "ENTER", "R-SHIFT"])
		_controls_row(grid, 3, ["STICK", "A", "X"])
	var note := UiStyle.label(note_text, 17, UiStyle.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	body.add_child(note)
	return parts[0]


func _controls_row(grid: GridContainer, pid: int, keys: Array) -> void:
	var who := "P%d" % pid if pid < 3 else "P3/4"
	grid.add_child(UiStyle.pill(GameManager.player_color(pid), who, 18))
	for k: String in keys:
		grid.add_child(_key(k))


## Клавиша-«кепка»: светлая плашка с тёмной ступенькой снизу.
func _key(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UiStyle.box(UiStyle.CREAM, 10, 4)
	sb.shadow_size = 0
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UiStyle.label(text, 17, UiStyle.INK)
	l.label_settings.shadow_color = Color(0, 0, 0, 0)
	p.add_child(l)
	return p
