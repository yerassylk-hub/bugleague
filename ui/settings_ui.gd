class_name SettingsUI
## Общие строки настроек (ползунок, переключатель) — для меню и для паузы в бою.


static func slider_row(parent: Control, text: String, value: float, setter: Callable) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	parent.add_child(h)
	var l := UiStyle.label(text, 19, UiStyle.CREAM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.custom_minimum_size.x = 190
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.y = 30
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.14)
	track.set_corner_radius_all(6)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = UiStyle.ACCENT
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	var knob := circle_texture(26, UiStyle.CREAM)
	s.add_theme_icon_override("grabber", knob)
	s.add_theme_icon_override("grabber_highlight", circle_texture(30, Color(1, 1, 1)))
	h.add_child(s)
	var pct := UiStyle.label("%d%%" % roundi(value * 100), 17, UiStyle.MUTED)
	pct.custom_minimum_size.x = 56
	h.add_child(pct)
	s.value_changed.connect(func(x: float) -> void:
		setter.call(x)
		pct.text = "%d%%" % roundi(x * 100)
		Settings.apply()
		Settings.save())


static func toggle_row(parent: Control, text: String, on: bool, setter: Callable) -> void:
	var h := HBoxContainer.new()
	parent.add_child(h)
	var l := UiStyle.label(text, 19, UiStyle.CREAM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var b := UiStyle.button("ON" if on else "OFF", UiStyle.SAGE if on else UiStyle.STONE, 20)
	b.custom_minimum_size.x = 110
	b.toggle_mode = true
	b.button_pressed = on
	h.add_child(b)
	b.toggled.connect(func(pressed: bool) -> void:
		setter.call(pressed)
		b.text = "ON" if pressed else "OFF"
		var c := UiStyle.SAGE if pressed else UiStyle.STONE
		b.add_theme_stylebox_override("normal", UiStyle.box(c))
		b.add_theme_stylebox_override("hover", UiStyle.box(c.lightened(0.12)))
		b.add_theme_stylebox_override("pressed", UiStyle.box(c.darkened(0.06), 18, 2))
		Settings.apply()
		Settings.save())


static func circle_texture(d: int, color: Color) -> ImageTexture:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var c := (d - 1) / 2.0
	for y in d:
		for x in d:
			var dist := Vector2(x - c, y - c).length()
			var a := clampf(c - dist + 0.5, 0.0, 1.0)
			var edge := clampf(c - 2.5 - dist + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(UiStyle.OUTLINE.lerp(color, edge), a))
	return ImageTexture.create_from_image(img)
