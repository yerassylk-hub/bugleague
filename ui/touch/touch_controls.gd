extends CanvasLayer
## Autoload «TouchControls»: управление пальцами на телефоне и планшете.
##
## Слева — плавающий джойстик (появляется там, где коснулся палец, и тянется за ним),
## справа — большая кнопка удара и кнопка суперсилы с кольцом перезарядки.
## Кнопки нажимают обычные действия Input Map (pN_up, pN_attack...), поэтому жуки, сеть и меню
## ничего не знают о сенсорном экране: и на одном устройстве, и в онлайне код один.
##
## На одном телефоне вдвоём экран делится пополам: игрок 1 слева, игрок 2 справа (зеркально).
## Показывается только в бою и только на сенсорном экране. Тест на ПК: аргумент --touch
## (мышь тогда работает как палец).

const BASE_SIZE := Vector2(1920, 1080)

@export_group("Джойстик")
## Насколько можно оттянуть ручку от центра, пиксели (в базовом разрешении 1920×1080).
@export var stick_radius: float = 120.0
## Мёртвая зона: доля радиуса, в которой жук стоит.
@export_range(0.0, 0.5) var stick_deadzone: float = 0.12
## Если палец ушёл дальше радиуса, центр джойстика едет за ним.
@export var stick_follow: bool = true

@export_group("Кнопки")
@export var attack_radius: float = 108.0
@export var ability_radius: float = 78.0
## Зона касания кнопки больше нарисованного круга — по ней легче попасть не глядя.
@export var hit_slop: float = 1.3
## Отступ кнопок от краёв экрана.
@export var button_margin: Vector2 = Vector2(70, 60)

@export_group("Телефон")
## Масштаб 3D-картинки на телефоне и в браузере: экраны там очень плотные, а видеокарты
## слабые. 0.75 — почти не видно на глаз, но заметно быстрее. Интерфейс остаётся чётким.
@export_range(0.4, 1.0) var mobile_3d_scale: float = 0.75
## В браузере телефона по первому касанию раскрыть игру на весь экран (без адресной строки)
## и закрепить альбомную ориентацию, где браузер это умеет (Android). iPhone это игнорирует.
@export var web_fullscreen_on_touch: bool = true

var enabled: bool = false
## Сейчас идёт бой и кнопки на экране.
var active: bool = false
var _forced: bool = false
var _view: TouchView
var _menu_btn: Button
var _menu_armed_until: int = 0
var _rotate_hint: CanvasLayer
var _zones: Array[TouchZone] = []
var _layout_key: String = ""
var _asked_fullscreen: bool = false


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	_forced = "--touch" in OS.get_cmdline_user_args()
	enabled = _forced or DisplayServer.is_touchscreen_available()
	if _forced:
		Input.emulate_touch_from_mouse = true
	if enabled:
		_apply_mobile_quality()
	_view = TouchView.new()
	_view.owner_controls = self
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	_build_menu_button()
	_build_rotate_hint()
	get_viewport().size_changed.connect(_relayout)
	_set_active(false)


func _process(delta: float) -> void:
	var want := enabled and GameManager.in_game and not GameManager.demo_mode
	if want != active:
		_set_active(want)
	_rotate_hint.visible = enabled and _is_portrait()
	if not active:
		return
	var key := _wanted_layout_key()
	if key != _layout_key:
		_rebuild_zones(key)
	if _menu_armed_until > 0 and Time.get_ticks_msec() > _menu_armed_until:
		_disarm_menu()
	for z in _zones:
		z.tick(delta, self)
	_view.queue_redraw()


func _input(event: InputEvent) -> void:
	# Первое касание включает кнопки, даже если браузер не сказал, что экран сенсорный.
	if not enabled and event is InputEventScreenTouch:
		enabled = true
		_apply_mobile_quality()
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		_web_fullscreen()
	if not active:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			for z in _zones:
				if z.touch_down(t.index, t.position):
					break
		else:
			for z in _zones:
				z.touch_up(t.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		for z in _zones:
			z.touch_move(d.index, d.position)


# --- Раскладка -----------------------------------------------------------------------

## Кем управляют пальцы: в онлайне — своим жуком (ввод читается с p1), на одном устройстве —
## первыми двумя игроками (3-й и 4-й — геймпады).
func _touch_players() -> Array[int]:
	var out: Array[int] = []
	if GameManager.online:
		out.append(1)
		return out
	var pids: Array = GameManager.players.keys()
	pids.sort()
	for pid: int in pids:
		if out.size() < 2:
			out.append(pid)
	if out.is_empty():
		out.append(1)
	return out


func _wanted_layout_key() -> String:
	var s := _view_size()
	var my_pid := GameManager.my_player_id() if GameManager.online else 0
	return "%s|%d|%dx%d" % [str(_touch_players()), my_pid, int(s.x), int(s.y)]


func _relayout() -> void:
	_layout_key = ""


func _rebuild_zones(key: String) -> void:
	_release_all()
	_zones.clear()
	_layout_key = key
	var s := _view_size()
	var pids := _touch_players()
	if pids.size() == 1:
		_zones.append(_make_zone(pids[0], Rect2(Vector2.ZERO, s), false))
	else:
		var half := s.x / 2.0
		_zones.append(_make_zone(pids[0], Rect2(0, 0, half, s.y), false))
		_zones.append(_make_zone(pids[1], Rect2(half, 0, half, s.y), true))


## Зона одного игрока. mirrored = false: джойстик слева, кнопки справа; true — наоборот.
func _make_zone(pid: int, rect: Rect2, mirrored: bool) -> TouchZone:
	var z := TouchZone.new()
	z.pid = pid
	z.rect = rect
	z.mirrored = mirrored
	var shared := _zones.size() > 0 or _touch_players().size() > 1
	# На половине экрана всё чуть меньше, чтобы джойстику оставалось место.
	var k := 0.85 if shared else 1.0
	z.stick_radius = stick_radius * k
	z.attack_radius = attack_radius * k
	z.ability_radius = ability_radius * k
	var side := -1.0 if mirrored else 1.0
	var edge_x := rect.position.x if mirrored else rect.end.x
	var bottom := rect.end.y
	z.attack_pos = Vector2(edge_x - side * (button_margin.x + z.attack_radius), bottom - button_margin.y - z.attack_radius)
	z.ability_pos = z.attack_pos + Vector2(-side * (z.attack_radius + z.ability_radius + 18.0), z.attack_radius * 0.25)
	z.ability_pos.y -= z.attack_radius * 0.9
	var stick_x := rect.end.x - 230.0 * k if mirrored else rect.position.x + 230.0 * k
	z.stick_home = Vector2(stick_x, bottom - 230.0 * k)
	z.stick_center = z.stick_home
	z.color = GameManager.player_color(GameManager.my_player_id() if GameManager.online and GameManager.my_player_id() > 0 else pid)
	return z


func _view_size() -> Vector2:
	return _view.size if _view.size.x > 0.0 else BASE_SIZE


func _is_portrait() -> bool:
	var s := DisplayServer.window_get_size()
	return s.y > s.x


func _web_fullscreen() -> void:
	if _asked_fullscreen or _forced or not web_fullscreen_on_touch or not OS.has_feature("web"):
		return
	_asked_fullscreen = true
	# Браузер разрешает это только в ответ на касание — поэтому здесь, а не в _ready.
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	JavaScriptBridge.eval("try { screen.orientation.lock('landscape').catch(function(){}); } catch (e) {}", true)


func _apply_mobile_quality() -> void:
	if OS.has_feature("web") or OS.has_feature("mobile"):
		get_viewport().scaling_3d_scale = mobile_3d_scale


func _set_active(on: bool) -> void:
	active = on
	_view.visible = on
	_menu_btn.visible = on
	if not on:
		_release_all()
		_disarm_menu()


func _release_all() -> void:
	for z in _zones:
		z.release_all()


# --- Кнопка выхода в меню и подсказка «поверни телефон» --------------------------------

func _build_menu_button() -> void:
	_menu_btn = UiStyle.round_button("II", UiStyle.STONE, 26)
	_menu_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_menu_btn.offset_left = -96
	_menu_btn.offset_top = 22
	_menu_btn.offset_right = -24
	_menu_btn.offset_bottom = 94
	_menu_btn.focus_mode = Control.FOCUS_NONE
	_menu_btn.pressed.connect(_on_menu_pressed)
	add_child(_menu_btn)


## Выход в меню — двойным нажатием, чтобы не вылететь из боя случайным касанием.
func _on_menu_pressed() -> void:
	if _menu_armed_until > 0:
		_disarm_menu()
		GameManager.leave_to_menu()
		return
	_menu_armed_until = Time.get_ticks_msec() + 2200
	_menu_btn.text = "MENU?"
	_menu_btn.offset_left = -200


func _disarm_menu() -> void:
	_menu_armed_until = 0
	_menu_btn.text = "II"
	_menu_btn.offset_left = -96


func _build_rotate_hint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0.06, 0.08, 0.07, 0.94)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 24)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(box)
	var icon := PhoneIcon.new()
	icon.custom_minimum_size = Vector2(260, 260)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(icon)
	var t := UiStyle.title("ROTATE YOUR PHONE", 64, UiStyle.ACCENT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(t)
	var sub := UiStyle.label("The bug arena is wide — play in landscape.", 34, UiStyle.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(sub)
	_rotate_hint = layer


# --- Зона одного игрока: джойстик и две кнопки -----------------------------------------

class TouchZone:
	var pid: int = 1
	var rect: Rect2
	var mirrored: bool = false
	var color: Color = Color.WHITE
	var stick_radius: float = 120.0
	var attack_radius: float = 108.0
	var ability_radius: float = 78.0
	var attack_pos: Vector2
	var ability_pos: Vector2
	var stick_home: Vector2
	var stick_center: Vector2
	var stick_knob: Vector2 = Vector2.ZERO  ## смещение ручки от центра
	var stick_finger: int = -1
	var attack_finger: int = -1
	var ability_finger: int = -1
	var dir: Vector2 = Vector2.ZERO
	## Анимация нажатия кнопок 0..1 и вспышка готовности суперсилы.
	var attack_anim: float = 0.0
	var ability_anim: float = 0.0
	var ready_flash: float = 0.0
	## Перезарядка суперсилы: сколько осталось и сколько всего.
	var cd_left: float = 0.0
	var cd_total: float = 1.0
	var stick_alpha: float = 0.45
	var _bug: Node
	var _hooked: bool = false
	var _slop: float = 1.3
	var _deadzone: float = 0.12
	var _follow: bool = true

	func touch_down(finger: int, pos: Vector2) -> bool:
		if not rect.has_point(pos):
			return false
		if attack_finger < 0 and pos.distance_to(attack_pos) <= attack_radius * _slop:
			attack_finger = finger
			Input.action_press(_act("attack"))
			return true
		if ability_finger < 0 and pos.distance_to(ability_pos) <= ability_radius * _slop:
			ability_finger = finger
			Input.action_press(_act("ability"))
			return true
		if stick_finger < 0:
			stick_finger = finger
			stick_center = _clamp_center(pos)
			stick_knob = pos - stick_center
			_apply_stick()
			return true
		return false

	func touch_move(finger: int, pos: Vector2) -> void:
		if finger != stick_finger:
			return
		var off := pos - stick_center
		if _follow and off.length() > stick_radius:
			stick_center += off - off.limit_length(stick_radius)
			stick_center = _clamp_center(stick_center)
			off = pos - stick_center
		stick_knob = off.limit_length(stick_radius)
		_apply_stick()

	func touch_up(finger: int) -> void:
		if finger == stick_finger:
			stick_finger = -1
			stick_knob = Vector2.ZERO
			dir = Vector2.ZERO
			_apply_stick()
		if finger == attack_finger:
			attack_finger = -1
			Input.action_release(_act("attack"))
		if finger == ability_finger:
			ability_finger = -1
			Input.action_release(_act("ability"))

	func release_all() -> void:
		for f in [stick_finger, attack_finger, ability_finger]:
			if f >= 0:
				touch_up(f)
		for a in ["up", "down", "left", "right", "attack", "ability"]:
			Input.action_release(_act(a))

	func tick(delta: float, owner: Node) -> void:
		var c := owner as Object
		_slop = float(c.get("hit_slop"))
		_deadzone = float(c.get("stick_deadzone"))
		_follow = bool(c.get("stick_follow"))
		attack_anim = move_toward(attack_anim, 1.0 if attack_finger >= 0 else 0.0, delta * 12.0)
		ability_anim = move_toward(ability_anim, 1.0 if ability_finger >= 0 else 0.0, delta * 12.0)
		stick_alpha = move_toward(stick_alpha, 1.0 if stick_finger >= 0 else 0.45, delta * 6.0)
		if stick_finger < 0:
			stick_center = stick_center.lerp(stick_home, minf(delta * 10.0, 1.0))
		ready_flash = maxf(ready_flash - delta * 2.5, 0.0)
		_tick_cooldown(delta, owner)

	## Кольцо перезарядки. На хосте берём точное время из сигнала жука, на клиенте —
	## отсчитываем от собственного нажатия.
	func _tick_cooldown(delta: float, owner: Node) -> void:
		var bug := _bug_ref()
		if bug == null:
			bug = _find_bug(owner)
		var was := cd_left
		cd_left = maxf(cd_left - delta, 0.0)
		if was > 0.0 and cd_left <= 0.0:
			ready_flash = 1.0
		if bug == null:
			return
		if owner.multiplayer.is_server():
			if not _hooked:
				_hooked = true
				bug.connect("ability_used", func(_p: int) -> void:
					cd_total = maxf(float(bug.get("ability_cooldown")), 0.1)
					cd_left = cd_total)
		elif ability_finger >= 0 and cd_left <= 0.0 and ability_anim < 0.2:
			cd_total = maxf(float(bug.get("ability_cooldown")), 0.1)
			cd_left = cd_total

	func _bug_ref() -> Node:
		if _bug != null and is_instance_valid(_bug) and _bug.is_inside_tree():
			return _bug
		_bug = null
		_hooked = false
		return null

	func _find_bug(owner: Node) -> Node:
		var want := pid
		if GameManager.online:
			want = GameManager.my_player_id()
		for b in owner.get_tree().get_nodes_in_group("bugs"):
			if int(b.get("player_id")) == want:
				_bug = b
				return b
		return null

	func _apply_stick() -> void:
		var v := stick_knob / stick_radius
		var len := v.length()
		if len < _deadzone:
			v = Vector2.ZERO
		else:
			# Плавно от края мёртвой зоны, чтобы на малых наклонах жук полз, а не дёргался.
			v = v.normalized() * clampf((len - _deadzone) / (1.0 - _deadzone), 0.0, 1.0)
		dir = v
		_set_axis("left", maxf(-v.x, 0.0))
		_set_axis("right", maxf(v.x, 0.0))
		_set_axis("up", maxf(-v.y, 0.0))
		_set_axis("down", maxf(v.y, 0.0))

	func _set_axis(a: String, strength: float) -> void:
		if strength > 0.0:
			Input.action_press(_act(a), strength)
		else:
			Input.action_release(_act(a))

	func _clamp_center(p: Vector2) -> Vector2:
		var m := stick_radius * 0.9
		return Vector2(clampf(p.x, rect.position.x + m, rect.end.x - m), clampf(p.y, rect.position.y + m, rect.end.y - m))

	func _act(a: String) -> String:
		return "p%d_%s" % [pid, a]


# --- Рисование ---------------------------------------------------------------------------

class TouchView extends Control:
	var owner_controls: Node

	func _draw() -> void:
		if owner_controls == null:
			return
		var font := UiStyle.title_font()
		for z: TouchZone in owner_controls.get("_zones"):
			_draw_stick(z)
			_draw_button(z.attack_pos, z.attack_radius, z.attack_anim, UiStyle.ACCENT, z.color, "HIT", font, 1.0, 0.0)
			var cd := z.cd_left / z.cd_total if z.cd_total > 0.0 else 0.0
			_draw_button(z.ability_pos, z.ability_radius, z.ability_anim, UiStyle.SLATE.lightened(0.15), z.color, "SUPER", font, 1.0 - cd, z.ready_flash)
		if owner_controls.get("_zones").size() > 1:
			var x := size.x / 2.0
			draw_line(Vector2(x, size.y * 0.3), Vector2(x, size.y), Color(1, 1, 1, 0.12), 4.0)

	func _draw_stick(z: TouchZone) -> void:
		var a := z.stick_alpha
		var c := z.stick_center
		draw_circle(c, z.stick_radius + 10.0, Color(0, 0, 0, 0.22 * a))
		draw_circle(c, z.stick_radius, Color(UiStyle.INK, 0.35 * a))
		draw_arc(c, z.stick_radius, 0.0, TAU, 64, Color(z.color, 0.75 * a), 6.0, true)
		# Направление — светлая дуга со стороны наклона.
		if z.dir.length() > 0.05:
			var ang := z.dir.angle()
			draw_arc(c, z.stick_radius - 12.0, ang - 0.5, ang + 0.5, 24, Color(UiStyle.CREAM, 0.7 * a), 8.0, true)
		var k := c + z.stick_knob
		var kr := z.stick_radius * 0.46
		draw_circle(k + Vector2(0, 6), kr, Color(0, 0, 0, 0.3 * a))
		draw_circle(k, kr, Color(z.color.darkened(0.1), 0.95 * a))
		draw_circle(k - Vector2(kr * 0.25, kr * 0.3), kr * 0.45, Color(1, 1, 1, 0.22 * a))
		draw_arc(k, kr, 0.0, TAU, 48, Color(UiStyle.OUTLINE, a), 5.0, true)

	func _draw_button(p: Vector2, r: float, pressed: float, fill: Color, ring: Color, text: String,
			font: Font, charge: float, flash: float) -> void:
		var ready := charge >= 0.999
		var depth := 8.0 * (1.0 - pressed)
		var rr := r * (1.0 - 0.06 * pressed)
		var col := fill if ready else fill.darkened(0.45)
		col = col.lerp(Color.WHITE, pressed * 0.25 + flash * 0.5)
		if flash > 0.0:
			draw_circle(p, r * (1.0 + 0.5 * (1.0 - flash)), Color(fill, 0.35 * flash))
		draw_circle(p + Vector2(0, 8), rr, Color(0, 0, 0, 0.3))
		draw_circle(p + Vector2(0, 8 - depth), rr, col.darkened(0.35))
		var top := p - Vector2(0, depth * 0.5)
		draw_circle(top, rr, Color(col, 0.92))
		draw_circle(top - Vector2(rr * 0.3, rr * 0.35), rr * 0.4, Color(1, 1, 1, 0.18))
		draw_arc(top, rr, 0.0, TAU, 64, UiStyle.OUTLINE, 6.0, true)
		if not ready:
			draw_arc(top, rr + 10.0, -PI / 2.0, -PI / 2.0 + TAU * charge, 64, Color(UiStyle.CREAM, 0.9), 8.0, true)
		else:
			draw_arc(top, rr + 9.0, 0.0, TAU, 64, Color(ring, 0.85), 5.0, true)
		var fs := int(r * (0.36 if text.length() > 3 else 0.5))
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var tp := top + Vector2(-tw.x / 2.0, fs * 0.36)
		draw_string_outline(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, UiStyle.OUTLINE)
		draw_string(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiStyle.CREAM if ready else UiStyle.MUTED)


## Значок телефона со стрелкой поворота.
class PhoneIcon extends Control:
	var _t: float = 0.0

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var c := size / 2.0
		var ang := -PI / 2.0 * clampf(sin(_t * 2.0) * 1.2 + 0.5, 0.0, 1.0)
		draw_set_transform(c, ang, Vector2.ONE)
		var r := Rect2(Vector2(-55, -95), Vector2(110, 190))
		draw_rect(r, UiStyle.ACCENT, true)
		draw_rect(r.grow(-12), UiStyle.INK, true)
		draw_circle(Vector2(0, 80), 6, UiStyle.INK)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_arc(c, 125, -PI * 0.15, PI * 0.35, 32, UiStyle.CREAM, 8.0, true)
