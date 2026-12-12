class_name Fx
## Одноразовые эффекты: звёздочки, пыль, брызги, ударные кольца, вспышки.
## Всё создаётся кодом и само удаляется, когда доиграет.

static var _star_tex: ImageTexture
static var _dot_tex: ImageTexture
static var _burst_tex: ImageTexture
static var _mats: Dictionary = {}


static func star_texture() -> Texture2D:
	if _star_tex == null:
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		var pts := PackedVector2Array()
		for i in 10:
			var a := -PI / 2.0 + i * PI / 5.0
			var r := 30.0 if i % 2 == 0 else 13.0
			pts.append(Vector2(32, 33) + Vector2(cos(a), sin(a)) * r)
		for y in 64:
			for x in 64:
				var inside := Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), pts)
				img.set_pixel(x, y, Color.WHITE if inside else Color(1, 1, 1, 0))
		_star_tex = ImageTexture.create_from_image(img)
	return _star_tex


## Комикс-«взрыв» удара: рваная звезда с толстой чернильной обводкой и растром точек.
static func burst_texture() -> Texture2D:
	if _burst_tex == null:
		var n := 160
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var spikes := 13
		var radii: Array[float] = []
		for i in spikes * 2:
			radii.append(rng.randf_range(0.86, 1.0) if i % 2 == 0 else rng.randf_range(0.46, 0.6))
		for y in n:
			for x in n:
				var u := (x + 0.5) / n * 2.0 - 1.0
				var v := (y + 0.5) / n * 2.0 - 1.0
				var d := sqrt(u * u + v * v)
				var a := fposmod(atan2(v, u), TAU) / TAU * spikes * 2.0
				var i0 := int(floor(a)) % (spikes * 2)
				var i1 := (i0 + 1) % (spikes * 2)
				var edge := lerpf(radii[i0], radii[i1], a - floor(a)) * 0.96
				var c := Color(0, 0, 0, 0)
				if d < edge:
					var ink := edge - d < 0.11
					if ink:
						c = Color(0.1, 0.07, 0.16, 1.0)
					else:
						# Растр: точки крупнее к краю взрыва.
						var gx := fposmod((u + v) * 9.0, 1.0) - 0.5
						var gy := fposmod((u - v) * 9.0, 1.0) - 0.5
						var dot_r := clampf((d / edge - 0.45) * 0.7, 0.0, 0.38)
						var in_dot := sqrt(gx * gx + gy * gy) < dot_r
						c = Color(1.0, 0.62, 0.2, 1.0) if in_dot else Color(1.0, 0.95, 0.55, 1.0)
				img.set_pixel(x, y, c)
		_burst_tex = ImageTexture.create_from_image(img)
	return _burst_tex


static func dot_texture() -> Texture2D:
	if _dot_tex == null:
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var d := Vector2(x - 31.5, y - 31.5).length() / 31.5
				img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d * d, 0.0, 1.0)))
		_dot_tex = ImageTexture.create_from_image(img)
	return _dot_tex


static func particle_material(star: bool) -> StandardMaterial3D:
	var key := "star" if star else "dot"
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = star_texture() if star else dot_texture()
		_mats[key] = m
	return _mats[key]


## Разлёт частиц. star = звёздочки, иначе мягкие кружки (пыль, брызги).
static func burst(where: Node, pos: Vector3, color: Color, amount: int = 12, speed: float = 4.0,
		size: float = 0.3, star: bool = true, gravity: float = -6.0, lifetime: float = 0.8) -> void:
	if where == null or not where.is_inside_tree():
		return
	var p := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	p.mesh = quad
	p.material_override = particle_material(star)
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, gravity, 0)
	p.angular_velocity_min = -300.0
	p.angular_velocity_max = 300.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var g := Gradient.new()
	g.set_color(0, color)
	g.set_color(1, Color(color, 0.0))
	p.color_ramp = g
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	where.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)


## Плоское кольцо, которое расходится по земле (ударная волна, приземление).
static func ring(where: Node, pos: Vector3, color: Color, radius: float = 2.0, time: float = 0.45) -> void:
	if where == null or not where.is_inside_tree():
		return
	var mi := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.82
	t.outer_radius = 1.0
	t.rings = 40
	mi.mesh = t
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = color
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	where.add_child(mi)
	mi.global_position = pos + Vector3(0, 0.06, 0)
	mi.scale = Vector3(0.2, 0.15, 0.2)
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3(radius, 0.15, radius), time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, time).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


## Короткая вспышка света.
static func flash_light(where: Node, pos: Vector3, color: Color, energy: float = 6.0, light_range: float = 6.0, time: float = 0.5) -> void:
	if where == null or not where.is_inside_tree():
		return
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	where.add_child(l)
	l.global_position = pos + Vector3(0, 1.0, 0)
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, time).set_ease(Tween.EASE_IN)
	tw.tween_callback(l.queue_free)


## Тряска камеры на арене (если арена её поддерживает).
static func shake(where: Node, amount: float) -> void:
	if where != null and where.is_inside_tree():
		where.get_tree().call_group("arena", "shake", amount)


# --- Сочность ударов ------------------------------------------------------------

static var _hitstop_token: int = 0
static var _arc_mesh: ArrayMesh


## Стоп-кадр: на мгновение почти замораживает время, чтобы удар «чувствовался».
static func hitstop(where: Node, duration: float = 0.07, time_scale: float = 0.08) -> void:
	if where == null or not where.is_inside_tree():
		return
	_hitstop_token += 1
	var token := _hitstop_token
	Engine.time_scale = time_scale
	var t := where.get_tree().create_timer(duration, true, false, true)
	t.timeout.connect(func() -> void:
		if token == _hitstop_token:
			Engine.time_scale = 1.0)


## Вспышка-звезда в точке удара: раскрывается, крутится и гаснет.
static func impact(where: Node, pos: Vector3, color: Color = Color(1, 0.95, 0.6), size: float = 1.0) -> void:
	if where == null or not where.is_inside_tree():
		return
	# Комикс-вспышка позади звезды (стиль «удар в комиксе»).
	var b := Sprite3D.new()
	b.texture = burst_texture()
	b.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	b.shaded = false
	b.no_depth_test = true
	b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.pixel_size = 0.011 * size
	b.render_priority = 0
	b.rotation.z = randf() * TAU
	where.add_child(b)
	b.global_position = pos
	b.scale = Vector3.ONE * 0.4
	var bt := b.create_tween().set_parallel()
	bt.tween_property(b, "scale", Vector3.ONE, 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	bt.tween_property(b, "rotation:z", b.rotation.z + randf_range(-0.3, 0.3), 0.22)
	bt.tween_property(b, "scale", Vector3.ONE * 1.15, 0.14).set_delay(0.08)
	bt.tween_property(b, "modulate:a", 0.0, 0.12).set_delay(0.12)
	bt.chain().tween_callback(b.queue_free)
	for layer in 2:
		var s := Sprite3D.new()
		s.texture = star_texture() if layer == 0 else dot_texture()
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.shaded = false
		s.no_depth_test = true
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.pixel_size = 0.012 * size
		s.modulate = color if layer == 0 else Color(1, 1, 1, 0.9)
		s.render_priority = 2 - layer
		where.add_child(s)
		s.global_position = pos
		s.scale = Vector3.ONE * 0.3
		var big := 1.0 if layer == 0 else 0.7
		var tw := s.create_tween().set_parallel()
		tw.tween_property(s, "scale", Vector3.ONE * big, 0.09).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "rotation:z", randf_range(-0.6, 0.6), 0.2)
		tw.tween_property(s, "modulate:a", 0.0, 0.16).set_delay(0.07)
		tw.chain().tween_callback(s.queue_free)


## Дуга-взмах перед жуком при атаке (полумесяц по земле).
static func swoosh(where: Node, pos: Vector3, yaw: float, color: Color, radius: float = 1.2, arc_deg: float = 110.0) -> void:
	if where == null or not where.is_inside_tree():
		return
	var mi := MeshInstance3D.new()
	mi.mesh = _arc(arc_deg)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	where.add_child(mi)
	mi.global_position = pos + Vector3.UP * 0.35
	mi.rotation.y = yaw
	mi.scale = Vector3.ONE * radius * 0.6
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3.ONE * radius, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(mi, "rotation:y", yaw + 0.35, 0.16)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.18).set_delay(0.04)
	tw.chain().tween_callback(mi.queue_free)


## Круги на воде, расходящиеся один за другим (плюх при вылете).
static func ripples(where: Node, pos: Vector3, count: int = 3, radius: float = 3.5) -> void:
	if where == null or not where.is_inside_tree():
		return
	var tw := where.create_tween()
	for i in count:
		var c := Color(0.9, 0.97, 1.0, 0.75 - i * 0.18)
		var r := radius * (1.0 + i * 0.35)
		var time := 0.9 + i * 0.2
		tw.tween_callback(func() -> void: ring(where, pos, c, r, time))
		tw.tween_interval(0.18)


## Ударная волна при перевороте: кольцо пыли + вспышка + стоп-кадр.
static func flip_burst(where: Node, pos: Vector3, color: Color) -> void:
	if where == null or not where.is_inside_tree():
		return
	ring(where, pos, Color(1, 1, 1, 0.9), 2.2, 0.35)
	ring(where, pos, Color(color, 0.7), 3.0, 0.5)
	burst(where, pos + Vector3.UP * 0.15, Color(0.95, 0.92, 0.8, 0.85), 16, 4.5, 0.5, false, 1.5, 0.6)
	impact(where, pos + Vector3.UP * 0.9, Color(1, 0.9, 0.35), 1.4)
	hitstop(where, 0.09)
	shake(where, 0.45)


static func _arc(arc_deg: float) -> ArrayMesh:
	if _arc_mesh != null:
		return _arc_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var steps := 20
	var half := deg_to_rad(arc_deg) * 0.5
	for i in steps + 1:
		var t := float(i) / steps
		var a := lerpf(-half, half, t)
		# Полумесяц: толще в середине, тонкий к концам, ярче спереди.
		var w := sin(t * PI) * 0.35
		var alpha := sin(t * PI)
		st.set_color(Color(1, 1, 1, alpha))
		st.add_vertex(Vector3(sin(a), 0, cos(a)) * (1.0 + w))
		st.set_color(Color(1, 1, 1, 0.0))
		st.add_vertex(Vector3(sin(a), 0, cos(a)) * (1.0 - w * 0.4))
	_arc_mesh = st.commit()
	return _arc_mesh
