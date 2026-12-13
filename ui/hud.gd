class_name Hud
extends CanvasLayer
## HUD: карточки игроков со счётом сверху, таймер-«таблетка», плашка режима слева,
## большие надписи-наклейки по центру (название карты, 3-2-1, FIGHT!, победа), подсказка снизу.
## Счёт — три жучка у каждого игрока: с каждой победой в раунде один закрашивается (матч до 3).
## Игроки 1 и 3 — слева от таймера, 2 и 4 — справа, как в файтинге.
## В режиме PVP в карточке — большая полоска здоровья. Esc — выход в меню.

## С какого остатка секунд таймер краснеет.
@export var warning_seconds: int = 10

var _cards: HBoxContainer
var _left: HBoxContainer
var _right: HBoxContainer
var _bars: Dictionary = {}  ## player_id -> ProgressBar (здоровье в PVP)
var _hp_labels: Dictionary = {}  ## player_id -> Label
var _shown_scores: Dictionary = {}
var _timer_panel: PanelContainer
var _timer: Label
var _banner: Label
var _banner_tween: Tween
var _mode_panel: PanelContainer
var _mode_title: Label
var _mode_hint: Label


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = 20
	top.add_theme_constant_override("separation", 14)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)

	_cards = HBoxContainer.new()
	_cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards.add_theme_constant_override("separation", 24)
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_cards)
	_left = HBoxContainer.new()
	_left.alignment = BoxContainer.ALIGNMENT_END
	_left.add_theme_constant_override("separation", 14)
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cards.add_child(_left)

	_timer_panel = PanelContainer.new()
	var tp := UiStyle.panel(100)
	tp.content_margin_left = 30
	tp.content_margin_right = 30
	tp.content_margin_top = 2
	tp.content_margin_bottom = 4
	_timer_panel.add_theme_stylebox_override("panel", tp)
	_timer_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_timer_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_timer_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cards.add_child(_timer_panel)
	_right = HBoxContainer.new()
	_right.add_theme_constant_override("separation", 14)
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cards.add_child(_right)
	_timer = UiStyle.label("0:00", 40, UiStyle.CREAM)
	_timer.label_settings.font = UiStyle.title_font()
	_timer.custom_minimum_size.x = 110
	_timer_panel.add_child(_timer)

	# Плашка режима — слева сверху.
	_mode_panel = PanelContainer.new()
	var mp := UiStyle.panel(20)
	mp.content_margin_top = 12
	mp.content_margin_bottom = 14
	mp.border_width_left = 6
	mp.border_color = UiStyle.ACCENT
	_mode_panel.add_theme_stylebox_override("panel", mp)
	_mode_panel.position = Vector2(32, 132)  # под карточками игроков, чтобы не закрывать их
	_mode_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_mode_panel)
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 2)
	_mode_panel.add_child(mv)
	_mode_title = UiStyle.label("", 22, UiStyle.ACCENT)
	_mode_title.label_settings.font = UiStyle.title_font()
	_mode_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	mv.add_child(_mode_title)
	_mode_hint = UiStyle.label("", 18, UiStyle.MUTED)
	_mode_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_mode_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mode_hint.custom_minimum_size.x = 300
	mv.add_child(_mode_hint)

	_banner = UiStyle.title("", 150, UiStyle.CREAM)
	_banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner.pivot_offset = Vector2(960, 540)
	_banner.modulate.a = 0.0
	root.add_child(_banner)

	# Подсказка снизу — в тонкой таблетке.
	var hint_box := CenterContainer.new()
	hint_box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint_box.offset_top = -70
	hint_box.offset_bottom = -22
	hint_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hint_box)
	var hint := UiStyle.pill(Color(UiStyle.INK, 0.6), "On your back? Press ATTACK to get up        Esc: menu", 19, UiStyle.MUTED)
	hint_box.add_child(hint)

	GameManager.scores_changed.connect(_rebuild)
	GameManager.lobby_changed.connect(_rebuild)
	_rebuild()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameManager.leave_to_menu()


## Название и подсказка режима. Подсказка прячется через несколько секунд.
func set_mode(title: String, hint: String) -> void:
	_mode_title.text = title
	_mode_hint.text = hint
	_mode_hint.visible = true
	_mode_panel.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_mode_panel, "modulate:a", 1.0, 0.4)
	tw.tween_interval(7.0)
	tw.tween_callback(func() -> void: _mode_hint.visible = false)
	_rebuild()


## Каждый кадр: полоски здоровья в карточках (PVP).
func _process(_delta: float) -> void:
	if _bars.is_empty():
		return
	for node: Node in get_tree().get_nodes_in_group("bugs"):
		var b := node as BaseBug
		if b == null or not _bars.has(b.player_id):
			continue
		var bar: ProgressBar = _bars[b.player_id]
		var target := 0.0 if b.is_out else b.hp / maxf(b.max_hp, 1.0)
		bar.value = lerpf(bar.value, target, 0.25)
		(_hp_labels[b.player_id] as Label).text = "%d" % ceili(0.0 if b.is_out else b.hp)


func show_banner(text: String, color: Color, long: bool = false) -> void:
	_banner.text = text
	_banner.label_settings.font_color = color
	var size := 160
	if "\n" in text:
		size = 120
	elif text.length() > 6:
		size = 110
	_banner.label_settings.font_size = size
	_banner.label_settings.outline_size = roundi(size * 0.16)
	_banner.label_settings.shadow_offset = Vector2(0, roundf(size * 0.08))
	if _banner_tween != null:
		_banner_tween.kill()
	_banner.modulate.a = 1.0
	_banner.scale = Vector2(0.3, 0.3)
	_banner.rotation = randf_range(-0.06, 0.06)
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_banner_tween.parallel().tween_property(_banner, "rotation", 0.0, 0.3)
	_banner_tween.tween_interval(2.4 if long else (0.6 if text.length() > 6 else 0.25))
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.25)


func set_timer(seconds: int) -> void:
	_timer.text = "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	var warn := seconds <= warning_seconds
	_timer.label_settings.font_color = Color(1.0, 0.5, 0.42) if warn else UiStyle.CREAM
	if warn and seconds > 0:
		_timer_panel.pivot_offset = _timer_panel.size / 2.0
		_timer_panel.scale = Vector2(1.18, 1.18)
		create_tween().tween_property(_timer_panel, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _rebuild() -> void:
	for side in [_left, _right]:
		for c in side.get_children():
			c.queue_free()
	_bars.clear()
	_hp_labels.clear()
	var ids: Array = GameManager.players.keys()
	ids.sort()
	var me := GameManager.my_player_id() if GameManager.online else 0
	var pvp := GameManager.uses_hp()
	for pid: int in ids:
		var info: Dictionary = GameManager.players[pid]
		var color := GameManager.player_color(pid)
		var panel := PanelContainer.new()
		var card := UiStyle.panel(20)
		card.content_margin_left = 12
		card.content_margin_right = 16
		card.content_margin_top = 10
		card.content_margin_bottom = 10
		card.border_width_bottom = 5
		card.border_color = color.darkened(0.15)
		panel.add_theme_stylebox_override("panel", card)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		panel.add_child(v)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		v.add_child(h)

		# Круглый значок игрока.
		var badge := PanelContainer.new()
		var bs := StyleBoxFlat.new()
		bs.bg_color = color
		bs.set_corner_radius_all(100)
		bs.border_width_bottom = 3
		bs.border_color = color.darkened(0.35)
		bs.anti_aliasing = true
		badge.add_theme_stylebox_override("panel", bs)
		badge.custom_minimum_size = Vector2(46, 46)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bl := UiStyle.label("P%d" % pid, 19, UiStyle.INK if color.get_luminance() > 0.55 else UiStyle.CREAM)
		bl.label_settings.shadow_color = Color(0, 0, 0, 0)
		badge.add_child(bl)
		h.add_child(badge)

		var names := VBoxContainer.new()
		names.add_theme_constant_override("separation", -4)
		names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(names)
		var who := UiStyle.label("YOU" if pid == me else GameManager.display_name(pid), 14, color.lightened(0.25))
		who.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		names.add_child(who)
		var bug := UiStyle.label(BugCatalog.display_name(info["bug"]), 22, UiStyle.CREAM)
		bug.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		bug.custom_minimum_size.x = 130
		names.add_child(bug)

		# Счёт: три жучка, победы закрашены.
		var wins := int(GameManager.scores.get(pid, 0))
		var prev := int(_shown_scores.get(pid, wins))
		var icons := HBoxContainer.new()
		icons.add_theme_constant_override("separation", 2)
		icons.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(icons)
		for i in GameManager.wins_to_win:
			var won := i < wins
			var icon := MenuIcon.new("bug", UiStyle.ACCENT if won else Color(1, 1, 1, 0.16))
			icon.custom_minimum_size = Vector2(34, 34)
			icons.add_child(icon)
			if won and i >= prev:
				# Только что выигранный раунд: жучок «впрыгивает».
				icon.resized.connect(func() -> void: icon.pivot_offset = icon.size / 2.0)
				icon.scale = Vector2(2.4, 2.4)
				icon.create_tween().tween_property(icon, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.3)
		_shown_scores[pid] = wins

		if pvp:
			var bar_box := Control.new()
			bar_box.custom_minimum_size = Vector2(0, 22)
			bar_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(bar_box)
			var bar := ProgressBar.new()
			bar.set_anchors_preset(Control.PRESET_FULL_RECT)
			bar.min_value = 0.0
			bar.max_value = 1.0
			bar.step = 0.0
			bar.value = 1.0
			bar.show_percentage = false
			var bg := StyleBoxFlat.new()
			bg.bg_color = Color(0, 0, 0, 0.45)
			bg.set_corner_radius_all(8)
			bg.border_width_bottom = 2
			bg.border_color = Color(0, 0, 0, 0.5)
			var fill := StyleBoxFlat.new()
			fill.bg_color = color
			fill.set_corner_radius_all(8)
			fill.border_width_top = 4
			fill.border_color = color.lightened(0.35)
			bar.add_theme_stylebox_override("background", bg)
			bar.add_theme_stylebox_override("fill", fill)
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar_box.add_child(bar)
			var hp_l := UiStyle.label("", 16, UiStyle.CREAM, 5)
			hp_l.set_anchors_preset(Control.PRESET_FULL_RECT)
			bar_box.add_child(hp_l)
			_bars[pid] = bar
			_hp_labels[pid] = hp_l
		(_left if pid % 2 == 1 else _right).add_child(panel)
