class_name PauseMenu
extends CanvasLayer
## Пауза в бою: кнопка «II» справа сверху и Esc. CONTINUE, SETTINGS (звук, тряска, экран),
## CONTROLS (кнопки каждого игрока) и выход в меню. На одном ПК игра встаёт на паузу,
## онлайн бой идёт дальше (остальные игроки ждать не будут).
## Здесь же — карточка управления перед первым раундом матча (show_controls).

var _overlay: Control
var _main: VBoxContainer
var _settings: VBoxContainer
var _controls: VBoxContainer
var _intro: Control


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	var btn := UiStyle.round_button("II", UiStyle.STONE, 26)
	btn.custom_minimum_size = Vector2(72, 72)
	btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btn.offset_left = -100
	btn.offset_right = -28
	btn.offset_top = 26
	btn.offset_bottom = 98
	btn.tooltip_text = "Pause (Esc)"
	btn.pressed.connect(toggle)
	add_child(btn)
	_build_overlay()
	if "--pauseshot" in OS.get_cmdline_user_args():  # для скриншотов: сразу открыть паузу
		toggle.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _overlay.visible and not _main.visible:
			_show_page(_main)
		else:
			toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	_overlay.visible = not _overlay.visible
	_show_page(_main)
	if not GameManager.online:
		get_tree().paused = _overlay.visible
	Sound.play("ui_click")


func _exit_tree() -> void:
	if get_tree() != null:
		get_tree().paused = false


func _show_page(page: Control) -> void:
	for p: Control in [_main, _settings, _controls]:
		p.visible = p == page


func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.06, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)
	var panel := PanelContainer.new()
	var ps := UiStyle.panel(28)
	ps.content_margin_left = 40
	ps.content_margin_right = 40
	ps.content_margin_top = 30
	ps.content_margin_bottom = 30
	panel.add_theme_stylebox_override("panel", ps)
	panel.custom_minimum_size.x = 620
	center.add_child(panel)
	var stack := VBoxContainer.new()
	panel.add_child(stack)

	_main = _page(stack, "PAUSED" if not GameManager.online else "MENU")
	if GameManager.online:
		_main.add_child(UiStyle.label("Online the match keeps going.", 18, UiStyle.MUTED))
	_button(_main, "CONTINUE", UiStyle.ACCENT, 34, toggle)
	# Страницы ещё не созданы: берём их в момент нажатия, а не сейчас (иначе bind(null) прячет всё).
	_button(_main, "SETTINGS", UiStyle.SLATE, 28, func() -> void: _show_page(_settings))
	_button(_main, "CONTROLS", UiStyle.SLATE, 28, func() -> void: _show_page(_controls))
	_button(_main, "EXIT TO MENU", UiStyle.STONE, 26, func() -> void:
		get_tree().paused = false
		GameManager.leave_to_menu())

	_settings = _page(stack, "SETTINGS")
	SettingsUI.slider_row(_settings, "VOLUME", Settings.master_volume, func(x: float) -> void: Settings.master_volume = x)
	SettingsUI.slider_row(_settings, "MUSIC", Settings.music_volume, func(x: float) -> void: Settings.music_volume = x)
	SettingsUI.slider_row(_settings, "SOUND EFFECTS", Settings.sfx_volume, func(x: float) -> void: Settings.sfx_volume = x)
	SettingsUI.slider_row(_settings, "SCREEN SHAKE", Settings.screen_shake, func(x: float) -> void: Settings.screen_shake = x)
	SettingsUI.toggle_row(_settings, "FULLSCREEN", Settings.fullscreen, func(on: bool) -> void: Settings.fullscreen = on)
	_button(_settings, "BACK", UiStyle.ACCENT, 28, _show_page.bind(_main))

	_controls = _page(stack, "CONTROLS")
	_controls.add_child(controls_list())
	_button(_controls, "BACK", UiStyle.ACCENT, 28, _show_page.bind(_main))
	_show_page(_main)


func _page(parent: Control, title: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	parent.add_child(v)
	var head := UiStyle.title(title, 52, UiStyle.CREAM)
	v.add_child(head)
	return v


func _button(parent: Control, text: String, color: Color, size: int, action: Callable) -> void:
	var b := UiStyle.button(text, color, size)
	b.custom_minimum_size.y = 72
	b.pressed.connect(action)
	parent.add_child(b)


# --- Управление ------------------------------------------------------------------------

const KEYS: Dictionary = {
	1: ["WASD", "SPACE", "LEFT SHIFT"],
	2: ["ARROWS", "ENTER", "RIGHT SHIFT"],
	3: ["LEFT STICK", "A", "X"],
	4: ["LEFT STICK", "A", "X"],
}


## Таблица: кто чем ходит, бьёт и включает суперсилу. Онлайн и на телефоне — свои подсказки.
static func controls_list() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	for t: Array in [["", 70], ["MOVE", 170], ["HIT", 150], ["SUPER", 170]]:
		var l := UiStyle.label(t[0], 17, UiStyle.MUTED)
		l.custom_minimum_size.x = t[1]
		head.add_child(l)
	var rows: Array = []
	if TouchControls.enabled:
		rows.append([0, ["LEFT THUMB", "HIT BUTTON", "SUPER BUTTON"]])
	elif GameManager.online:
		rows.append([GameManager.my_player_id(), ["WASD / ARROWS", "SPACE / ENTER", "SHIFT"]])
	else:
		var ids: Array = GameManager.players.keys()
		ids.sort()
		for pid: int in ids:
			if not GameManager.is_bot(pid):
				rows.append([pid, KEYS[pid]])
	for r: Array in rows:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		v.add_child(h)
		var pid: int = r[0]
		var tag := UiStyle.pill(GameManager.player_color(maxi(pid, 1)), "P%d" % pid if pid > 0 else "YOU", 20)
		tag.custom_minimum_size.x = 70
		h.add_child(tag)
		var widths := [170, 150, 170]
		for i in 3:
			var k := UiStyle.pill(Color(UiStyle.CREAM, 0.92), r[1][i], 19, UiStyle.INK)
			k.custom_minimum_size.x = widths[i]
			h.add_child(k)
	v.add_child(UiStyle.label("On your back? Press HIT to get up.", 18, UiStyle.MUTED))
	return v


## Перед первым раундом матча: большая карточка с управлением и целью режима (на всех компьютерах).
func show_controls(seconds: float) -> void:
	if _intro != null:
		_intro.queue_free()
	_intro = CenterContainer.new()
	_intro.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_intro)
	var panel := PanelContainer.new()
	var ps := UiStyle.panel(28)
	ps.content_margin_left = 40
	ps.content_margin_right = 40
	ps.content_margin_top = 26
	ps.content_margin_bottom = 26
	panel.add_theme_stylebox_override("panel", ps)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	v.add_child(UiStyle.title(GameManager.mode_title(), 54, UiStyle.ACCENT))
	var goal := UiStyle.label(GameManager.mode_hint(), 22, UiStyle.CREAM)
	goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	goal.custom_minimum_size.x = 620
	v.add_child(goal)
	v.add_child(controls_list())
	panel.pivot_offset = Vector2(330, 200)
	panel.scale = Vector2(0.85, 0.85)
	panel.modulate.a = 0.0
	var tw := panel.create_tween()
	tw.set_parallel()
	tw.tween_property(panel, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "modulate:a", 1.0, 0.2)
	tw.chain().tween_interval(maxf(seconds - 0.6, 0.5))
	tw.chain().tween_property(panel, "modulate:a", 0.0, 0.3)
	tw.chain().tween_callback(_intro.queue_free)
