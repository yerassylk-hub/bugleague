class_name Decor
## Кусочки декора в мульт-стиле: камыши, цветы, кувшинки, капли росы. Всё из простых фигур.

static var _outline: ShaderMaterial


static func outline() -> ShaderMaterial:
	if _outline == null:
		_outline = ShaderMaterial.new()
		_outline.shader = BugModel.OUTLINE
		_outline.set_shader_parameter("color", BugModel.OUTLINE_COLOR)
		_outline.set_shader_parameter("width", 0.04)
	return _outline


static func mesh(parent: Node3D, m: Mesh, color: Color, pos: Vector3, scl: Vector3 = Vector3.ONE,
		rot_deg: Vector3 = Vector3.ZERO, gloss: float = 0.2, with_outline: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = BugModel.toon_material(color, gloss, 0.0, outline() if with_outline else null)
	mi.position = pos
	mi.scale = scl
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


static func reed(parent: Node3D, pos: Vector3, height: float, rng: RandomNumberGenerator) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.set_meta("phase", rng.randf() * TAU)
	parent.add_child(n)
	var green := Color.from_hsv(rng.randf_range(0.2, 0.28), 0.45, rng.randf_range(0.5, 0.72))
	mesh(n, BugModel.capsule(0.13, height), green, Vector3(0, height * 0.5, 0))
	if rng.randf() < 0.5:
		mesh(n, BugModel.capsule(0.26, 1.1), Color(0.48, 0.32, 0.22), Vector3(0, height - 0.2, 0))
	mesh(n, BugModel.capsule(0.08, height * 0.7), green.darkened(0.1), Vector3(0.3, height * 0.32, 0), Vector3(1.6, 1, 0.4), Vector3(0, 0, -18))
	return n


static func flower(parent: Node3D, pos: Vector3, size: float, petal: Color) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	for i in 6:
		var a := TAU * i / 6.0
		mesh(n, BugModel.ball(0.5 * size), petal, Vector3(cos(a), 0, sin(a)) * 0.55 * size,
			Vector3(0.6, 0.22, 1.0), Vector3(12, -rad_to_deg(a) + 90.0, 0), 0.4)
	mesh(n, BugModel.ball(0.3 * size), Color(1, 0.85, 0.25), Vector3(0, 0.1 * size, 0), Vector3(1, 0.6, 1), Vector3.ZERO, 0.5)
	return n


static func lily_pad(parent: Node3D, pos: Vector3, r: float) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r * 0.95
	c.height = 0.12
	c.radial_segments = 32
	mesh(n, c, Color(0.34, 0.54, 0.34), Vector3.ZERO)
	return n


## Капля росы — круглое препятствие, от которого жуки отскакивают.
static func dew_drop(parent: Node3D, pos: Vector3, r: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	parent.add_child(body)
	var shape := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = r
	shape.shape = s
	body.add_child(shape)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.8
	body.physics_material_override = pm
	var mi := MeshInstance3D.new()
	mi.mesh = BugModel.ball(r)
	mi.scale = Vector3(1, 0.8, 1)
	mi.position.y = r * 0.6
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.75, 0.92, 1.0, 0.45)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.02
	m.metallic_specular = 1.0
	m.rim_enabled = true
	m.rim = 1.0
	mi.material_override = m
	body.add_child(mi)
	var hl := MeshInstance3D.new()
	hl.mesh = BugModel.ball(r * 0.18)
	hl.position = Vector3(-r * 0.35, r * 1.05, r * 0.3)
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hl.material_override = hm
	body.add_child(hl)
	return body


## Твёрдый круглый предмет-препятствие (камешек, ягода, помидорка), от которого жуки отскакивают.
static func pebble(parent: Node3D, pos: Vector3, r: float, color: Color, squash: float = 0.75, gloss: float = 0.3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	parent.add_child(body)
	var shape := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = r
	shape.shape = s
	body.add_child(shape)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.6
	body.physics_material_override = pm
	mesh(body, BugModel.ball(r), color, Vector3(0, r * squash * 0.6, 0), Vector3(1, squash, 1), Vector3.ZERO, gloss)
	return body


## Грибок-декор: ножка + шляпка в точках.
static func mushroom(parent: Node3D, pos: Vector3, size: float, cap: Color) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	mesh(n, BugModel.capsule(0.35 * size, 1.6 * size), Color(0.96, 0.92, 0.82), Vector3(0, 0.7 * size, 0))
	mesh(n, BugModel.ball(1.0 * size), cap, Vector3(0, 1.5 * size, 0), Vector3(1, 0.55, 1), Vector3.ZERO, 0.4)
	for i in 5:
		var a := TAU * i / 5.0 + 0.4
		mesh(n, BugModel.ball(0.17 * size), Color(1, 0.97, 0.9), Vector3(cos(a) * 0.55 * size, 1.88 * size, sin(a) * 0.55 * size), Vector3(1, 0.5, 1), Vector3.ZERO, 0.2, false)
	return n
