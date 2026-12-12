class_name Hud
extends CanvasLayer
## HUD: карточки игроков со счётом и таймер сверху, большие надписи по центру
## (3-2-1, БОЙ!, победа), подсказка снизу. Esc — выход в меню.

## С какого остатка секунд таймер краснеет.
@export var warning_seconds: int = 10

var _cards: HBoxContainer
var _timer: Label
var _banner: Label
var _banner_tween: Tween


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_cards = HBoxContainer.new()
	_cards.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_cards.offset_top = 16
	_cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards.add_theme_constant_override("separation", 22)
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_cards)

	_timer = UiStyle.label("", 50, UiStyle.CREAM, 12)
	_timer.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_timer.offset_top = 150
	_timer.offset_bottom = 220
	root.add_child(_timer)

	_banner = UiStyle.label("", 150, UiStyle.CREAM, 24)
	_banner.label_settings.font = UiStyle.title_font()
	_banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner.pivot_offset = Vector2(960, 540)
	_banner.modulate.a = 0.0
	root.add_child(_banner)

	var hint := UiStyle.label("Flipped on your back? Mash ATTACK to get up faster   ·   Esc — menu", 22, UiStyle.MUTED, 6)
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -56
	hint.offset_bottom = -16
	root.add_child(hint)

	GameManager.scores_changed.connect(_rebuild)
	GameManager.lobby_changed.connect(_rebuild)
	_rebuild()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameManager.leave_to_menu()


func show_banner(text: String, color: Color, long: bool = false) -> void:
	_banner.text = text
	_banner.label_settings.font_color = color
	_banner.label_settings.font_size = 120 if "\n" in text else 160
	if _banner_tween != null:
		_banner_tween.kill()
	_banner.modulate.a = 1.0
	_banner.scale = Vector2(0.3, 0.3)
	_banner.rotation = randf_range(-0.08, 0.08)
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_banner_tween.parallel().tween_property(_banner, "rotation", 0.0, 0.3)
	_banner_tween.tween_interval(2.4 if long else 0.25)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.25)


func set_timer(seconds: int) -> void:
	_timer.text = "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	var warn := seconds <= warning_seconds
	_timer.label_settings.font_color = Color(0.95, 0.45, 0.38) if warn else UiStyle.CREAM
	if warn and seconds > 0:
		_timer.pivot_offset = _timer.size / 2.0
		_timer.scale = Vector2(1.3, 1.3)
		create_tween().tween_property(_timer, "scale", Vector2.ONE, 0.3)


func _rebuild() -> void:
	for c in _cards.get_children():
		c.queue_free()
	var ids: Array = GameManager.players.keys()
	ids.sort()
	var me := GameManager.my_player_id() if GameManager.online else 0
	for pid: int in ids:
		var info: Dictionary = GameManager.players[pid]
		var panel := PanelContainer.new()
		var card := UiStyle.panel()
		card.border_width_top = 6
		card.border_color = GameManager.player_color(pid)
		card.content_margin_top = 12
		card.content_margin_bottom = 12
		panel.add_theme_stylebox_override("panel", card)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", -2)
		panel.add_child(v)
		v.add_child(UiStyle.label("PLAYER %d%s" % [pid, " · YOU" if pid == me else ""], 22, GameManager.player_color(pid)))
		v.add_child(UiStyle.label(BugCatalog.display_name(info["bug"]), 20, UiStyle.MUTED))
		v.add_child(UiStyle.label("★ %d" % int(GameManager.scores.get(pid, 0)), 32, UiStyle.ACCENT))
		_cards.add_child(panel)
