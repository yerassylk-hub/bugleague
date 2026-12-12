class_name UiStyle
## Общий стиль интерфейса: приглушённая «садовая» палитра, тёмные полупрозрачные панели,
## кремовый текст, один тёплый акцент. Яркими остаются только жуки и цвета игроков.

const OUTLINE := Color(0.08, 0.1, 0.09)
const INK := Color(0.11, 0.15, 0.14)  ## фон панелей
const CREAM := Color(0.96, 0.92, 0.84)  ## основной текст
const MUTED := Color(0.96, 0.92, 0.84, 0.65)  ## второстепенный текст
const ACCENT := Color(0.9, 0.64, 0.27)  ## главная кнопка, акценты
const SAGE := Color(0.42, 0.6, 0.46)
const SLATE := Color(0.33, 0.47, 0.6)
const BRICK := Color(0.68, 0.36, 0.3)
const STONE := Color(0.3, 0.34, 0.33)

static var _font: Font
static var _title_font: Font


static func font() -> Font:
	if _font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Avenir Next", "Nunito", "Helvetica Neue", "Arial"])
		f.font_weight = 700
		_font = f
	return _font


## Шрифт логотипа: плотный, с разрядкой.
static func title_font() -> Font:
	if _title_font == null:
		var base := SystemFont.new()
		base.font_names = PackedStringArray(["Futura", "Avenir Next", "Arial Black", "Arial"])
		base.font_weight = 800
		var v := FontVariation.new()
		v.base_font = base
		v.spacing_glyph = 4
		_title_font = v
	return _title_font


static func label(text: String, size: int, color: Color = CREAM, outline: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	var s := LabelSettings.new()
	s.font = font()
	s.font_size = size
	s.font_color = color
	s.outline_size = outline
	s.outline_color = OUTLINE
	s.shadow_size = 0
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_offset = Vector2(0, maxf(size * 0.05, 2.0))
	l.label_settings = s
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Панель: тёмная полупрозрачная или цветная, со скруглением и мягкой «ступенькой» снизу.
static func box(color: Color, radius: int = 14, depth: int = 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.border_width_bottom = depth
	sb.border_color = color.darkened(0.35)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	sb.anti_aliasing = true
	return sb


static func panel() -> StyleBoxFlat:
	var sb := box(Color(INK, 0.82), 18, 0)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	return sb


static func button(text: String, color: Color, size: int = 28) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", font())
	b.add_theme_font_size_override("font_size", size)
	var text_color := INK if color.get_luminance() > 0.55 else CREAM
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, text_color)
	b.add_theme_color_override("font_disabled_color", Color(CREAM, 0.4))
	b.add_theme_stylebox_override("normal", box(color))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.1)))
	var pressed := box(color.darkened(0.1), 14, 1)
	pressed.content_margin_top = 13
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", box(Color(STONE, 0.6)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.resized.connect(func() -> void: b.pivot_offset = b.size / 2.0)
	b.mouse_entered.connect(func() -> void:
		b.create_tween().tween_property(b, "scale", Vector2(1.04, 1.04), 0.12))
	b.mouse_exited.connect(func() -> void:
		b.create_tween().tween_property(b, "scale", Vector2.ONE, 0.12))
	return b
