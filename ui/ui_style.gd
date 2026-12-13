class_name UiStyle
## Общий стиль интерфейса в духе мультяшных игр: округлый жирный шрифт, «стеклянные» тёмные
## плашки с мягкой тенью и светлой кромкой, объёмные кнопки, которые проседают при нажатии,
## крупные заголовки-«наклейки» с толстой обводкой. Яркими остаются только жуки и цвета игроков.

const OUTLINE := Color(0.07, 0.09, 0.08)
const INK := Color(0.1, 0.13, 0.12)  ## фон панелей
const CREAM := Color(0.98, 0.95, 0.88)  ## основной текст
const MUTED := Color(0.98, 0.95, 0.88, 0.68)  ## второстепенный текст
const ACCENT := Color(1.0, 0.7, 0.26)  ## главная кнопка, акценты
const SAGE := Color(0.4, 0.68, 0.46)
const SLATE := Color(0.33, 0.52, 0.78)
const BRICK := Color(0.85, 0.38, 0.32)
const STONE := Color(0.32, 0.37, 0.36)

## Округлые жирные шрифты по порядку: первый найденный в системе. Свой шрифт можно положить
## в res://art/fonts/ui.ttf — тогда он главнее всех (одинаково у всей команды).
const FONT_NAMES: Array[String] = ["Fredoka", "Nunito", "Baloo 2", "Arial Rounded MT Bold", "Avenir Next", "Segoe UI", "Arial"]
const TITLE_FONT_NAMES: Array[String] = ["Fredoka", "Lilita One", "Arial Rounded MT Bold", "Futura", "Arial Black", "Arial"]
const CUSTOM_FONT: String = "res://art/fonts/ui.ttf"
const SYMBOL_FONT_NAMES: Array[String] = ["Segoe UI Symbol", "Segoe UI", "Apple Symbols", "Noto Sans Symbols 2", "DejaVu Sans", "Arial Unicode MS", "Arial"]
const CUSTOM_TITLE_FONT: String = "res://art/fonts/title.ttf"
## Значки ★ ✓ ◀ ▶ ♛ ‹ › — кусочек DejaVu Sans Bold (лицензия в art/fonts/LICENSE-DejaVu.txt).
const SYMBOL_FONT: String = "res://art/fonts/symbols.ttf"

static var _font: Font
static var _title_font: Font


static func font() -> Font:
	if _font == null:
		_font = _make_font(CUSTOM_FONT, FONT_NAMES, 700, 0)
	return _font


## Шрифт заголовков и баннеров: плотный, с небольшой разрядкой.
static func title_font() -> Font:
	if _title_font == null:
		_title_font = _make_font(CUSTOM_TITLE_FONT if ResourceLoader.exists(CUSTOM_TITLE_FONT) else CUSTOM_FONT,
			TITLE_FONT_NAMES, 800, 2)
	return _title_font


static func _make_font(custom: String, names: Array[String], weight: int, spacing: int) -> Font:
	var base: Font
	if ResourceLoader.exists(custom):
		base = load(custom)
		# В своём шрифте нет значков (★ ✓ ◀ ▶ ♛ ‹ ›): берём их из системного.
		# Сначала свой файл со значками (в браузере системных шрифтов нет), потом системный.
		var symbols := SystemFont.new()
		symbols.font_names = PackedStringArray(SYMBOL_FONT_NAMES)
		symbols.font_weight = weight
		var fb: Array[Font] = []
		if ResourceLoader.exists(SYMBOL_FONT):
			fb.append(load(SYMBOL_FONT))
		fb.append(symbols)
		base.fallbacks = fb
	else:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(names)
		sf.font_weight = weight
		sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		sf.hinting = TextServer.HINTING_LIGHT
		sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		base = sf
	var v := FontVariation.new()
	v.base_font = base
	v.spacing_glyph = spacing
	return v


## Обычный текст: без жёсткой обводки, с мягкой тенью — читается на любом фоне.
## outline > 0 — текст-«наклейка» с обводкой (для крупных надписей поверх 3D).
static func label(text: String, size: int, color: Color = CREAM, outline: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	var s := LabelSettings.new()
	s.font = font()
	s.font_size = size
	s.font_color = color
	s.outline_size = outline
	s.outline_color = OUTLINE
	s.shadow_size = 2 if outline == 0 else 1
	s.shadow_color = Color(0, 0, 0, 0.35 if outline == 0 else 0.45)
	s.shadow_offset = Vector2(0, maxf(roundf(size * 0.06), 2.0))
	l.label_settings = s
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Заголовок-«наклейка»: шрифт заголовков, толстая обводка и тень со сдвигом вниз.
static func title(text: String, size: int, color: Color = CREAM) -> Label:
	var l := label(text, size, color, maxi(roundi(size * 0.16), 6))
	l.label_settings.font = title_font()
	l.label_settings.shadow_size = 0
	l.label_settings.shadow_color = Color(OUTLINE, 0.55)
	l.label_settings.shadow_offset = Vector2(0, roundf(size * 0.08))
	return l


## Цветная плашка с объёмной «ступенькой» снизу и мягкой тенью.
static func box(color: Color, radius: int = 18, depth: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.border_width_bottom = depth
	sb.border_width_top = 2 if depth > 0 else 0
	sb.border_color = color.darkened(0.38)
	sb.border_blend = false
	sb.shadow_color = Color(0, 0, 0, 0.22)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 4)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.2
	sb.corner_detail = 12
	return sb


## Стеклянная тёмная панель со светлой кромкой сверху и мягкой тенью.
static func panel(radius: int = 24) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(INK, 0.8)
	sb.set_corner_radius_all(radius)
	sb.border_width_top = 2
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(1, 1, 1, 0.12)
	sb.shadow_color = Color(0, 0, 0, 0.28)
	sb.shadow_size = 18
	sb.shadow_offset = Vector2(0, 8)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	sb.anti_aliasing = true
	sb.corner_detail = 12
	return sb


## Маленькая плашка-«таблетка» (роль жука, режим, подсказки).
static func pill(color: Color, text: String, size: int = 16, text_color: Color = Color(0, 0, 0, 0)) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(100)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 3
	sb.content_margin_bottom = 4
	sb.anti_aliasing = true
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	if text_color.a == 0.0:
		text_color = INK if color.get_luminance() > 0.55 else CREAM
	var l := label(text, size, text_color)
	l.label_settings.shadow_color = Color(0, 0, 0, 0)
	l.name = "Text"
	p.add_child(l)
	return p


static func button(text: String, color: Color, size: int = 28) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", font())
	b.add_theme_font_size_override("font_size", size)
	var text_color := INK if color.get_luminance() > 0.55 else CREAM
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, text_color)
	b.add_theme_color_override("font_disabled_color", Color(CREAM, 0.4))
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0))
	b.add_theme_stylebox_override("normal", box(color))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.12)))
	var pressed := box(color.darkened(0.06), 18, 2)
	pressed.content_margin_top = 14
	pressed.shadow_size = 3
	pressed.shadow_offset = Vector2(0, 1)
	b.add_theme_stylebox_override("pressed", pressed)
	var disabled := box(Color(STONE, 0.55))
	disabled.shadow_size = 0
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.resized.connect(func() -> void: b.pivot_offset = b.size / 2.0)
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			b.create_tween().tween_property(b, "scale", Vector2(1.05, 1.05), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))
	b.mouse_exited.connect(func() -> void:
		b.create_tween().tween_property(b, "scale", Vector2.ONE, 0.14))
	b.button_down.connect(func() -> void:
		b.create_tween().tween_property(b, "scale", Vector2(0.96, 0.96), 0.06))
	b.button_up.connect(func() -> void:
		b.create_tween().tween_property(b, "scale", Vector2(1.05, 1.05), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))
	return b


## Перекрасить кнопку из button() (например, слот игрока: PLAYER / BOT / пусто).
static func recolor(b: Button, color: Color) -> void:
	var text_color := INK if color.get_luminance() > 0.55 else CREAM
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, text_color)
	b.add_theme_stylebox_override("normal", box(color))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.12)))
	var pressed := box(color.darkened(0.06), 18, 2)
	pressed.content_margin_top = 14
	b.add_theme_stylebox_override("pressed", pressed)


## Круглая кнопка со стрелкой (выбор жука, режима).
static func round_button(text: String, color: Color, size: int = 26) -> Button:
	var b := button(text, color, size)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := b.get_theme_stylebox(st).duplicate() as StyleBoxFlat
		sb.set_corner_radius_all(100)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 4 if st != "pressed" else 8
		sb.content_margin_bottom = 6
		b.add_theme_stylebox_override(st, sb)
	b.custom_minimum_size = Vector2(52, 52)
	return b
