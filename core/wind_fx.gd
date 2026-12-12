class_name WindFx
extends Node3D
## Ветер над сценой: летящие лепестки/листочки и тонкие белые «штрихи» ветра.
## Только визуал (на всех клиентах), на физику не влияет.
## Использование: WindFx.add_to(self, Vector3(30, 6, 24)) — размеры области вокруг центра сцены.

@export var area: Vector3 = Vector3(30.0, 6.0, 24.0)
@export var wind_dir: Vector3 = Vector3(1.0, 0.0, -0.35)
@export var leaf_amount: int = 26
@export var streak_amount: int = 10
@export var leaf_colors: Array[Color] = [
	Color(1.0, 0.82, 0.88), Color(1.0, 0.95, 0.75), Color(0.62, 0.86, 0.42), Color(1.0, 0.7, 0.45),
]


static func add_to(parent: Node3D, size: Vector3, center: Vector3 = Vector3(0, 1.5, 0)) -> WindFx:
	var w := WindFx.new()
	w.area = size
	w.position = center
	parent.add_child(w)
	return w


func _ready() -> void:
	var dir := wind_dir.normalized()
	# Частицы рождаются с наветренной стороны и пролетают через всю область.
	var upwind := -dir * area.x * 0.5
	_add_leaves(dir, upwind)
	_add_streaks(dir, upwind)


func _add_leaves(dir: Vector3, upwind: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.amount = leaf_amount
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.position = upwind
	p.visibility_aabb = AABB(-area * 1.5, area * 3.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(1.0, area.y * 0.5, area.z * 0.5)
	pm.direction = dir
	pm.spread = 12.0
	pm.initial_velocity_min = area.x / 9.0 * 0.8
	pm.initial_velocity_max = area.x / 9.0 * 1.3
	pm.gravity = Vector3(0, -0.15, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.6
	pm.turbulence_noise_scale = 3.0
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.12
	pm.angular_velocity_min = -220.0
	pm.angular_velocity_max = 220.0
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	var grad := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in leaf_colors.size():
		offs.append(float(i) / maxf(leaf_colors.size() - 1, 1))
		cols.append(leaf_colors[i])
	grad.offsets = offs
	grad.colors = cols
	grad.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_initial_ramp = gt
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.1, 0.88, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	pm.color_ramp = ft
	p.process_material = pm
	# Лепесток: сплюснутая «капля» с мультяшным освещением спереди и сзади.
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.34, 0.2)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = _petal_texture()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mesh.material = m
	p.draw_pass_1 = mesh
	add_child(p)


func _add_streaks(dir: Vector3, upwind: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.amount = streak_amount
	p.lifetime = 2.2
	p.preprocess = 2.2
	p.position = upwind
	p.visibility_aabb = AABB(-area * 1.5, area * 3.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(area.x * 0.4, area.y * 0.5, area.z * 0.5)
	pm.direction = dir
	pm.spread = 3.0
	pm.initial_velocity_min = area.x / 2.2 * 0.9
	pm.initial_velocity_max = area.x / 2.2 * 1.2
	pm.gravity = Vector3.ZERO
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.35, 0.6, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)])
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	pm.color_ramp = ft
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	p.process_material = pm
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.05, 2.6)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = _streak_texture()
	mesh.material = m
	p.draw_pass_1 = mesh
	add_child(p)


static var _petal_tex: ImageTexture
static var _streak_tex: ImageTexture


static func _petal_texture() -> ImageTexture:
	if _petal_tex != null:
		return _petal_tex
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var u := (x + 0.5) / s * 2.0 - 1.0
			var v := (y + 0.5) / s * 2.0 - 1.0
			# Лепесток: эллипс, заострённый с одного конца.
			var w := 1.0 - (u + 1.0) * 0.18
			var d := sqrt(u * u + (v / w) * (v / w))
			var a := clampf((1.0 - d) * 12.0, 0.0, 1.0)
			# Светлая середина + чуть темнее край (мультяшный объём).
			var shade := 0.82 + 0.18 * clampf(1.0 - d * 1.2, 0.0, 1.0)
			img.set_pixel(x, y, Color(shade, shade, shade, a))
	_petal_tex = ImageTexture.create_from_image(img)
	return _petal_tex


static func _streak_texture() -> ImageTexture:
	if _streak_tex != null:
		return _streak_tex
	var w := 8
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var u := absf((x + 0.5) / w * 2.0 - 1.0)
			var v := (y + 0.5) / h
			var a := clampf(1.0 - u, 0.0, 1.0) * sin(v * PI)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_streak_tex = ImageTexture.create_from_image(img)
	return _streak_tex
