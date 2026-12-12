class_name Fx
## Одноразовые эффекты: звёздочки, пыль, брызги, ударные кольца, вспышки.
## Всё создаётся кодом и само удаляется, когда доиграет.

static var _star_tex: ImageTexture
static var _dot_tex: ImageTexture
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
