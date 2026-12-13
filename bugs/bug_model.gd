class_name BugModel
extends Node3D
## 3D-моделька жука из гладких фигур + все её анимации:
## ходьба лапками, покачивание, наклоны, моргание, удар, получение удара,
## переворот на спину, оглушение, вылет со звёздочками, появление, победный танец.
## Только визуал: физику не трогает. Форму задаёт каждый жук в build_model().

const TOON: Shader = preload("res://art/shaders/toon.gdshader")
const OUTLINE: Shader = preload("res://art/shaders/outline.gdshader")
const OUTLINE_COLOR := Color(0.1, 0.07, 0.16)
const HP_BAR: Shader = preload("res://art/shaders/hp_bar.gdshader")
const POWERUP_TEXT: Dictionary = {
	"powerup_heal": ["+35 HP", Color(0.45, 1.0, 0.5)],
	"powerup_speed": ["SPEED!", Color(0.4, 0.9, 1.0)],
	"powerup_power": ["POWER!", Color(1.0, 0.45, 0.35)],
	"powerup_super": ["SUPER READY!", Color(1.0, 0.85, 0.3)],
}

var bug: BaseBug
## Высота центра тела над землёй (задаёт жук до add_legs).
var center_y: float = 0.45
## Подпрыгивание над землёй (анимируется твинами).
var hop: float = 0.0

var pivot: Node3D  ## переворот и подскоки
var body: Node3D  ## покачивание, наклоны, сжатие
var head: Node3D
var legs: Array[Node3D] = []
var antennae: Array[Node3D] = []
var eyes: Array[Node3D] = []
var wings: Array[Node3D] = []
## Именованные части для анимаций суперсил («horn», «arm_l», ...).
var parts: Dictionary = {}

var _materials: Array[ShaderMaterial] = []
var _mat_cache: Dictionary = {}
var _outline_mat: ShaderMaterial
var _t: float = 0.0
var _phase: float = 0.0
var _blink: float = 2.0
var _flip: float = 0.0
var _was_flipped: bool = false
var _squash: Vector3 = Vector3.ONE
var _flash: float = 0.0
var _flash_shown: float = 0.0
var _roll: float = 0.0
var _prev_yaw: float = 0.0
var _dizzy_time: float = 0.0
var _ko: bool = false
var _hop_tween: Tween
var _dizzy: Node3D
var _dust: CPUParticles3D
var _trail: CPUParticles3D
var _hp_bar: MeshInstance3D
var _hp_mat: ShaderMaterial
var _hp_ghost: float = 1.0
var _hp_hold: float = 0.0
var _hp_shown: float = 1.0


func _init() -> void:
	name = "Model"
	pivot = Node3D.new()
	pivot.name = "Pivot"
	add_child(pivot)
	body = Node3D.new()
	body.name = "Body"
	pivot.add_child(body)
	head = Node3D.new()
	head.name = "Head"
	body.add_child(head)
	_outline_mat = ShaderMaterial.new()
	_outline_mat.shader = OUTLINE
	_outline_mat.set_shader_parameter("color", OUTLINE_COLOR)


# --- Конструктор модельки ----------------------------------------------------

static func ball(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 24
	m.rings = 12
	return m


static func capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = maxf(h, r * 2.0)
	m.radial_segments = 16
	m.rings = 6
	return m


static func cone(r_bottom: float, h: float, r_top: float = 0.0) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.bottom_radius = r_bottom
	m.top_radius = r_top
	m.height = h
	m.radial_segments = 16
	return m


## Мультяшный материал. Используется и для декора арен.
static func toon_material(color: Color, gloss: float = 0.3, glow: float = 0.0, outline: Material = null) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("gloss", gloss)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("glow_color", color)
	m.next_pass = outline
	return m


func mat(color: Color, gloss: float = 0.3, glow: float = 0.0, outline: bool = true) -> ShaderMaterial:
	var key := "%s|%.2f|%.2f|%s" % [color.to_html(), gloss, glow, outline]
	if not _mat_cache.has(key):
		var m := toon_material(color, gloss, glow, _outline_mat if outline else null)
		_mat_cache[key] = m
		_materials.append(m)
	return _mat_cache[key]


## Добавить кусочек модели. parent по умолчанию — тело.
func part(mesh: Mesh, color: Color, pos: Vector3, scl: Vector3 = Vector3.ONE, rot_deg: Vector3 = Vector3.ZERO,
		parent: Node3D = null, gloss: float = 0.3, glow: float = 0.0, outline: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat(color, gloss, glow, outline)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	(parent if parent != null else body).add_child(mi)
	return mi


## Пара больших мультяшных глаз с бликами.
func add_eyes(center: Vector3, spacing: float, r: float, parent: Node3D = null, iris: Color = Color(0.08, 0.06, 0.12)) -> void:
	var p := parent if parent != null else head
	for side: float in [-1.0, 1.0]:
		var eye := Node3D.new()
		eye.position = center + Vector3(side * spacing * 0.5, 0, 0)
		eye.rotation_degrees.y = side * 18.0
		p.add_child(eye)
		part(ball(r), Color(1, 1, 1), Vector3.ZERO, Vector3.ONE, Vector3.ZERO, eye, 0.6)
		# Зрачок на отдельном шарнире: глаза следят за соперником (см. _update_eyes).
		var look := Node3D.new()
		eye.add_child(look)
		part(ball(r * 0.62), iris, Vector3(0, 0, r * 0.5), Vector3.ONE, Vector3.ZERO, look, 0.9, 0.0, false)
		eye.set_meta("look", look)
		part(ball(r * 0.2), Color(1, 1, 1), Vector3(r * 0.22, r * 0.3, r * 0.95), Vector3.ONE, Vector3.ZERO, eye, 0.0, 1.5, false)
		eyes.append(eye)


## Пары лапок от z_front до z_back. Голень подбирается так, чтобы лапка доставала до земли.
func add_legs(pairs: int, color: Color, reach: float, z_front: float, z_back: float,
		y: float = -0.1, x: float = 0.3, thick: float = 0.05) -> void:
	var dir1 := Vector3(0.94, 0.34, 0)
	var dir2 := Vector3(0.35, -0.94, 0)
	var l2 := (center_y + y + 0.34 * reach) / 0.94
	for i in pairs:
		var t := float(i) / maxf(pairs - 1, 1)
		for side: float in [-1.0, 1.0]:
			var leg := Node3D.new()
			leg.position = Vector3(side * x, y, lerpf(z_front, z_back, t))
			var yaw0 := deg_to_rad(-side * lerpf(35.0, -35.0, t))
			leg.rotation.y = yaw0
			leg.set_meta("side", side)
			leg.set_meta("yaw0", yaw0)
			leg.set_meta("offset", PI * float((i + (1 if side > 0 else 0)) % 2))
			body.add_child(leg)
			var d1 := Vector3(dir1.x * side, dir1.y, 0)
			var d2 := Vector3(dir2.x * side, dir2.y, 0)
			var knee := d1 * reach
			part(capsule(thick, reach), color, d1 * reach * 0.5, Vector3.ONE, Vector3(0, 0, -70.0 * side), leg)
			part(ball(thick * 1.3), color, knee, Vector3.ONE, Vector3.ZERO, leg)
			part(capsule(thick * 0.85, l2), color, knee + d2 * l2 * 0.5, Vector3.ONE, Vector3(0, 0, -160.0 * side), leg)
			part(ball(thick * 1.3), color, knee + d2 * l2, Vector3.ONE, Vector3.ZERO, leg)
			legs.append(leg)


## Пара усиков. tip — цвет шарика на кончике.
func add_antennae(base: Vector3, color: Color, length: float = 0.4, spread: float = 0.1,
		parent: Node3D = null, tip: Color = Color(0, 0, 0, 0), tip_glow: float = 0.0) -> void:
	var p := parent if parent != null else head
	for side: float in [-1.0, 1.0]:
		var a := Node3D.new()
		a.position = base + Vector3(side * spread, 0, 0)
		a.rotation_degrees = Vector3(35, 0, -20.0 * side)
		a.set_meta("base", a.rotation)
		a.set_meta("side", side)
		p.add_child(a)
		part(capsule(0.025, length), color, Vector3(0, length * 0.5, 0), Vector3.ONE, Vector3.ZERO, a)
		part(ball(0.055), tip if tip.a > 0.0 else color, Vector3(0, length, 0), Vector3.ONE, Vector3.ZERO, a, 0.5, tip_glow)
		antennae.append(a)


## Прозрачное крылышко. Анимацию взмахов делает сам жук (см. flutter).
func add_wing(pos: Vector3, side: float, size: Vector3, color: Color, parent: Node3D = null) -> Node3D:
	var w := Node3D.new()
	w.position = pos
	w.set_meta("side", side)
	(parent if parent != null else body).add_child(w)
	var mi := MeshInstance3D.new()
	mi.mesh = ball(0.5)
	mi.scale = size
	mi.position = Vector3(side * size.x * 0.45, 0, -size.z * 0.3)
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.rim_enabled = true
	m.rim = 1.0
	m.roughness = 0.1
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.add_child(mi)
	wings.append(w)
	return w


## Взмахи крыльями: amount — размах в радианах.
func flutter(speed: float, amount: float, rest: float = 0.15) -> void:
	for w in wings:
		var side: float = w.get_meta("side")
		w.rotation.z = side * (rest + (sin(_t * speed) * 0.5 + 0.5) * amount)


## Вызывается жуком после build_model(): тень, кольцо игрока, звёздочки, пыль.
func finish() -> void:
	var r := bug.body_radius if bug != null else 0.6
	# Мелкие детали (зрачки, блики, кончики усов и лапок) тень не отбрасывают: на полу её не видно,
	# а каждая тень — лишние проходы отрисовки (4 жука × ~40 деталей).
	for n: Node in pivot.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var size := mi.get_aabb().size * mi.global_transform.basis.get_scale()
		if maxf(size.x, maxf(size.y, size.z)) < 0.22:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.position.y = center_y
	# Мягкая тень-пятно.
	var sh := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(r * 2.8, r * 2.8)
	sh.mesh = pm
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_texture = Fx.dot_texture()
	sm.albedo_color = Color(0, 0, 0, 0.35)
	sh.material_override = sm
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sh.position.y = 0.02
	add_child(sh)
	# Контактная тень: плотное тёмное ядро прямо под телом — жук «стоит», а не парит.
	var core := MeshInstance3D.new()
	var cm := PlaneMesh.new()
	cm.size = Vector2(r * 1.5, r * 1.5)
	core.mesh = cm
	var csm := StandardMaterial3D.new()
	csm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	csm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	csm.albedo_texture = Fx.dot_texture()
	csm.albedo_color = Color(0.05, 0.03, 0.1, 0.4)
	core.material_override = csm
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.position.y = 0.025
	add_child(core)
	parts["contact_shadow"] = core
	if bug != null and not bug.showcase:
		_add_player_marker(r)
	# Звёздочки над головой (оглушение / на спине).
	_dizzy = Node3D.new()
	_dizzy.position.y = center_y * 2.0 + 0.45
	_dizzy.visible = false
	add_child(_dizzy)
	for i in 3:
		var s := Sprite3D.new()
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.texture = Fx.star_texture()
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.pixel_size = 0.0045
		s.modulate = Color(1, 0.9, 0.3)
		s.shaded = false
		var a := TAU * i / 3.0
		s.position = Vector3(cos(a), 0, sin(a)) * 0.35
		_dizzy.add_child(s)
	# Пыль из-под лапок на бегу.
	_dust = CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.35, 0.35)
	_dust.mesh = q
	_dust.material_override = Fx.particle_material(false)
	_dust.amount = 14
	_dust.lifetime = 0.5
	_dust.emitting = false
	_dust.local_coords = false
	_dust.direction = Vector3.UP
	_dust.spread = 50.0
	_dust.initial_velocity_min = 0.4
	_dust.initial_velocity_max = 1.2
	_dust.gravity = Vector3(0, 0.8, 0)
	_dust.scale_amount_min = 0.5
	_dust.scale_amount_max = 1.2
	var g := Gradient.new()
	g.set_color(0, Color(0.95, 0.92, 0.8, 0.7))
	g.set_color(1, Color(0.95, 0.92, 0.8, 0.0))
	_dust.color_ramp = g
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust.position = Vector3(0, 0.1, -r * 0.8)
	add_child(_dust)
	# След-«шлейф», когда жука отбросило быстрее, чем он бегает сам.
	_trail = CPUParticles3D.new()
	var tq := QuadMesh.new()
	tq.size = Vector2(0.5, 0.5)
	_trail.mesh = tq
	_trail.material_override = Fx.particle_material(false)
	_trail.amount = 24
	_trail.lifetime = 0.35
	_trail.emitting = false
	_trail.local_coords = false
	_trail.direction = Vector3.UP
	_trail.spread = 10.0
	_trail.initial_velocity_min = 0.0
	_trail.initial_velocity_max = 0.2
	_trail.gravity = Vector3.ZERO
	_trail.scale_amount_min = 0.7
	_trail.scale_amount_max = 1.1
	var tc := Color(1, 1, 1) if bug == null else bug.player_color().lightened(0.35)
	var tg := Gradient.new()
	tg.set_color(0, Color(tc, 0.55))
	tg.set_color(1, Color(tc, 0.0))
	_trail.color_ramp = tg
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0.2))
	_trail.scale_amount_curve = curve
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.position = Vector3(0, center_y, 0)
	add_child(_trail)
	_prev_yaw = rotation.y


func _add_player_marker(r: float) -> void:
	var color := bug.player_color()
	var ring := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = r * 1.05
	t.outer_radius = r * 1.25
	t.rings = 48
	ring.mesh = t
	ring.scale = Vector3(1, 0.1, 1)
	ring.position.y = 0.03
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(color, 0.9)
	ring.material_override = m
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	var tag := Label3D.new()
	tag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mine := GameManager.online and bug.peer_id == multiplayer.get_unique_id()
	tag.text = "YOU" if mine else ("BOT" if GameManager.is_bot(bug.player_id) else
		(GameManager.display_name(bug.player_id) if GameManager.online else "P%d" % bug.player_id))
	tag.font = UiStyle.font()
	tag.font_size = 56
	tag.outline_size = 18
	tag.modulate = color
	tag.outline_modulate = OUTLINE_COLOR
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.pixel_size = 0.006
	tag.position.y = center_y * 2.0 + (1.25 if GameManager.uses_hp() else 0.95)
	add_child(tag)
	if GameManager.uses_hp():
		# Полоска здоровья над головой (art/shaders/hp_bar.gdshader).
		_hp_bar = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1.5, 0.25)
		_hp_bar.mesh = q
		_hp_mat = ShaderMaterial.new()
		_hp_mat.shader = HP_BAR
		_hp_mat.set_shader_parameter("fill_color", color)
		_hp_mat.set_shader_parameter("segments", bug.max_hp / 25.0)
		_hp_bar.material_override = _hp_mat
		_hp_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_hp_bar.position.y = center_y * 2.0 + 0.8
		_hp_bar.sorting_offset = 10.0
		add_child(_hp_bar)


func _update_hp_bar(delta: float) -> void:
	if _hp_bar == null or bug == null:
		return
	var r := clampf(bug.hp / maxf(bug.max_hp, 1.0), 0.0, 1.0)
	_hp_shown = lerpf(_hp_shown, r, 1.0 - exp(-18.0 * delta))
	_hp_hold = maxf(_hp_hold - delta, 0.0)
	if _hp_hold <= 0.0:
		_hp_ghost = move_toward(_hp_ghost, r, delta * 0.8)
	_hp_ghost = maxf(_hp_ghost, r)
	_hp_mat.set_shader_parameter("ratio", _hp_shown)
	_hp_mat.set_shader_parameter("ghost", _hp_ghost)
	_hp_bar.visible = not _ko


## Всплывающая надпись над жуком (урон, бонус).
func _float_text(text: String, color: Color, size: int, outline: Color) -> void:
	var root := fx_root()
	if root == null:
		return
	var l := Label3D.new()
	l.text = text
	l.font = UiStyle.title_font()
	l.font_size = size
	l.outline_size = 14
	l.modulate = color
	l.outline_modulate = outline
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.006
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(l)
	var start := global_position + Vector3(randf_range(-0.3, 0.3), center_y * 2.0 + 1.0, 0)
	l.global_position = start
	l.scale = Vector3.ONE * 0.4
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector3.ONE, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "global_position", start + Vector3.UP * 1.1, 0.8).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.3).set_delay(0.5)
	tw.parallel().tween_property(l, "outline_modulate:a", 0.0, 0.3).set_delay(0.5)
	tw.tween_callback(l.queue_free)


func fx_root() -> Node:
	return get_tree().current_scene if is_inside_tree() else null


func squash(s: Vector3) -> void:
	_squash = s


func hop_to(height: float, up_time: float, down_time: float) -> void:
	if _hop_tween != null:
		_hop_tween.kill()
	_hop_tween = create_tween()
	_hop_tween.tween_property(self, "hop", height, up_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hop_tween.tween_property(self, "hop", 0.0, down_time).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


# --- Разовые анимации -----------------------------------------------------------

func play(kind: String, v: Vector3 = Vector3.ZERO) -> void:
	if _ko or not is_inside_tree():
		return
	Sound.bug_fx(bug, kind)
	match kind:
		"attack":
			_anim_attack()
		"hit":
			_anim_hit(v)
		"ability":
			_flash = 0.5
			_squash = Vector3(1.2, 0.8, 1.2)
			if bug != null:
				Fx.ring(fx_root(), global_position, Color(bug.player_color(), 0.8), 1.8, 0.35)
		"ko":
			_anim_ko(v)
		"spawn":
			_anim_spawn()
		"victory":
			_anim_victory()
		"tossed":
			hop_to(1.4, 0.18, 0.32)
		"dmg":
			_hp_hold = 0.45
			_float_text("-%d" % roundi(v.x), Color(1, 1, 1), 44 + mini(roundi(v.x), 30), Color(0.85, 0.15, 0.2))
		"powerup_heal", "powerup_speed", "powerup_power", "powerup_super":
			var info: Array = POWERUP_TEXT[kind]
			_float_text(info[0], info[1], 52, OUTLINE_COLOR)
			_squash = Vector3(1.25, 0.8, 1.25)
			Fx.ring(fx_root(), global_position, Color(info[1], 0.9), 1.6, 0.4)
			Fx.burst(fx_root(), global_position + Vector3.UP * 0.6, info[1], 14, 4.0, 0.4, true, -2.0, 0.6)
		"stun":
			_dizzy_time = v.x
			_squash = Vector3(1.25, 0.75, 1.25)
	if bug != null:
		bug.on_model_fx(self, kind)


func _anim_attack() -> void:
	var tw := create_tween()
	tw.tween_property(body, "position:z", 0.35, 0.06).set_ease(Tween.EASE_OUT)
	tw.tween_property(body, "position:z", 0.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_squash = Vector3(0.85, 1.1, 1.3)
	var front := global_position + global_basis.z * 0.9 + Vector3.UP * 0.4
	Fx.burst(fx_root(), front, Color(1, 1, 1, 0.9), 6, 3.0, 0.25, false, 0.0, 0.3)
	if bug != null and bug.attack_swoosh:
		var reach := bug.body_radius + bug.attack_range * 0.8
		Fx.swoosh(fx_root(), global_position, rotation.y, Color(1, 1, 1, 0.95), reach, bug.attack_arc_deg)


func _anim_hit(v: Vector3 = Vector3.ZERO) -> void:
	# Звезда-вспышка на стороне, откуда прилетел удар.
	var from := Vector3(-v.x, 0, -v.z)
	var r := bug.body_radius if bug != null else 0.5
	var contact := global_position + (from.normalized() * r * 0.9 if from.length() > 0.01 else Vector3.ZERO)
	Fx.impact(fx_root(), contact + Vector3.UP * (center_y + 0.15), Color(1, 0.95, 0.6), 1.5)
	_squash = Vector3(1.35, 0.7, 1.35)
	_flash = 1.0
	hop_to(0.3, 0.08, 0.25)
	Fx.burst(fx_root(), global_position + Vector3.UP * (center_y + 0.3), Color(1, 0.9, 0.3), 6, 4.0, 0.35)
	Fx.ring(fx_root(), global_position, Color(1, 1, 1, 0.8), 1.4, 0.3)
	Fx.shake(self, 0.25)


func _anim_spawn() -> void:
	scale = Vector3.ONE * 0.05
	hop = 4.0
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "scale", Vector3.ONE, 0.7).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "hop", 0.0, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(func() -> void:
		Fx.ring(fx_root(), global_position, Color(1, 1, 1, 0.7), 1.8, 0.4)
		Fx.burst(fx_root(), global_position + Vector3.UP * 0.1, Color(0.95, 0.9, 0.75, 0.8), 10, 2.5, 0.45, false, 1.0, 0.6))


func _anim_ko(v: Vector3) -> void:
	_ko = true
	_dust.emitting = false
	_trail.emitting = false
	_dizzy.visible = false
	var dir := Vector3(v.x, 0, v.z)
	dir = dir.normalized() if dir.length() > 0.1 else -global_basis.z
	var start := global_position
	top_level = true
	global_position = start
	var root := fx_root()
	# Плюх в воду, потом улетаем вверх со звёздочками.
	Fx.burst(root, start, Color(0.6, 0.85, 1.0, 0.9), 18, 7.0, 0.35, false, -14.0, 0.8)
	Fx.ring(root, start + Vector3.DOWN * 0.3, Color(0.85, 0.95, 1.0, 0.9), 3.0, 0.6)
	Fx.ripples(root, start + Vector3.DOWN * 0.3, 3, 2.5)
	Fx.burst(root, start, Color(0.85, 0.95, 1.0, 0.95), 10, 11.0, 0.45, false, -22.0, 0.7)
	Fx.hitstop(root, 0.12, 0.1)
	Fx.shake(self, 0.5)
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "global_position", start + dir * 6.0 + Vector3.UP * 8.0, 1.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale", Vector3.ONE * 0.05, 1.2).set_ease(Tween.EASE_IN)
	var trail := create_tween()
	for i in 5:
		trail.tween_interval(0.2)
		trail.tween_callback(func() -> void:
			Fx.burst(root, global_position, Color(1, 0.9, 0.3), 3, 1.5, 0.4, true, 0.0, 0.5))
	trail.tween_callback(func() -> void:
		Fx.burst(root, global_position, Color(1, 0.95, 0.5), 16, 5.0, 0.6, true, -2.0, 0.9))


func _anim_victory() -> void:
	var tw := create_tween()
	for i in 4:
		tw.tween_property(self, "hop", 1.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(body, "rotation:y", body.rotation.y + TAU * (i + 1), 0.44)
		tw.tween_property(self, "hop", 0.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func() -> void:
			_squash = Vector3(1.3, 0.7, 1.3)
			var c := Color.from_hsv(randf(), 0.7, 1.0)
			Fx.burst(fx_root(), global_position + Vector3.UP * 1.2, c, 10, 5.0, 0.4, true, -6.0, 1.0))


# --- Постоянные анимации --------------------------------------------------------

## Куда смотрят зрачки: на ближайшего соперника, иначе по ходу движения, иначе озираются.
## На спине — крутятся от головокружения.
func _update_eyes(delta: float, dizzy: bool) -> void:
	if eyes.is_empty():
		return
	var target_dir := Vector3.ZERO
	if bug != null and not bug.showcase and is_inside_tree():
		var best := 7.0
		for n: Node in get_tree().get_nodes_in_group("bugs"):
			var other := n as BaseBug
			if other == null or other == bug or other.is_out:
				continue
			var d := other.global_position.distance_to(global_position)
			if d < best:
				best = d
				target_dir = other.global_position - global_position
		if target_dir == Vector3.ZERO:
			var v := bug.get_visual_velocity()
			if Vector2(v.x, v.z).length() > 0.5:
				target_dir = Vector3(v.x, 0, v.z)
	elif get_viewport() != null and get_viewport().get_camera_3d() != null:
		# Витрина в меню: смотрим в камеру.
		target_dir = get_viewport().get_camera_3d().global_position - global_position
	for e in eyes:
		var look: Node3D = e.get_meta("look", null)
		if look == null:
			continue
		var yaw := 0.0
		var pitch := 0.0
		if dizzy:
			yaw = sin(_t * 9.0) * 0.45
			pitch = cos(_t * 9.0) * 0.35
		elif target_dir != Vector3.ZERO:
			var local := (e.global_basis.inverse() * target_dir.normalized()).normalized()
			yaw = clampf(atan2(local.x, local.z), -0.55, 0.55)
			pitch = clampf(-atan2(local.y, Vector2(local.x, local.z).length()), -0.4, 0.4)
		else:
			yaw = sin(_t * 0.7 + float(get_instance_id() % 7)) * 0.35
		look.rotation.y = lerp_angle(look.rotation.y, yaw, 1.0 - exp(-12.0 * delta))
		look.rotation.x = lerp_angle(look.rotation.x, pitch, 1.0 - exp(-12.0 * delta))


func _on_flip(flipped: bool) -> void:
	_was_flipped = flipped
	Sound.bug_fx(bug, "flip" if flipped else "get_up")
	_squash = Vector3(1.25, 0.75, 1.25)
	if flipped:
		hop_to(1.1, 0.2, 0.4)
		Fx.burst(fx_root(), global_position + Vector3.UP * 0.8, Color(1, 0.9, 0.3), 8, 4.0, 0.4)
		if bug != null and not bug.showcase:
			Fx.flip_burst(fx_root(), global_position, bug.player_color())
	else:
		hop_to(0.7, 0.15, 0.3)
		Fx.burst(fx_root(), global_position + Vector3.UP * 0.1, Color(0.95, 0.9, 0.75, 0.8), 8, 2.0, 0.4, false, 1.0, 0.5)


func _process(delta: float) -> void:
	_t += delta
	if _ko:
		pivot.rotation.x += delta * 14.0
		return
	var vel := Vector3.ZERO
	var flipped := false
	var yaw := rotation.y
	var max_spd := 6.0
	if bug != null:
		vel = bug.get_visual_velocity()
		flipped = bug.is_flipped
		yaw = bug.facing_yaw
		max_spd = bug.max_speed
	var spd := Vector2(vel.x, vel.z).length()
	var k := clampf(spd / max_spd, 0.0, 1.3)
	var k1 := minf(k, 1.0)

	# Поворот и крен в повороте.
	rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-16.0 * delta))
	var turn := angle_difference(_prev_yaw, rotation.y) / maxf(delta, 0.0001)
	_prev_yaw = rotation.y
	_roll = lerpf(_roll, clampf(-turn * 0.05, -0.4, 0.4) * k1, 1.0 - exp(-8.0 * delta))
	_phase += delta * (3.0 + spd * 3.2)

	# Переворот на спину.
	if flipped != _was_flipped:
		_on_flip(flipped)
	_flip = move_toward(_flip, 1.0 if flipped else 0.0, delta * 4.0)
	var fe := _flip * _flip * (3.0 - 2.0 * _flip)
	pivot.rotation.z = fe * PI
	pivot.rotation.y = sin(_t * 10.0) * 0.3 * fe
	pivot.position.y = center_y + hop + fe * 0.1
	# В прыжке контактная тень сжимается и бледнеет.
	var cs: Node3D = parts.get("contact_shadow")
	if cs != null:
		cs.scale = Vector3.ONE / (1.0 + hop * 0.8)

	# Тело: подпрыгивает при беге, дышит, наклоняется вперёд, сжимается от ударов.
	body.position.y = absf(sin(_phase)) * 0.08 * k1 + sin(_t * 2.5) * 0.015
	body.rotation.x = lerpf(body.rotation.x, k1 * 0.16, 1.0 - exp(-8.0 * delta))
	body.rotation.z = _roll
	_squash = _squash.lerp(Vector3.ONE, 1.0 - exp(-9.0 * delta))
	var breathe := sin(_t * 2.5) * 0.025
	body.scale = _squash * Vector3(1.0 - breathe * 0.5, 1.0 + breathe, 1.0)

	# Лапки: шаг «треногой»; на спине — беспомощно болтаются.
	for i in legs.size():
		var leg := legs[i]
		var side: float = leg.get_meta("side")
		var yaw0: float = leg.get_meta("yaw0")
		var off: float = leg.get_meta("offset")
		if fe > 0.5:
			leg.rotation.y = yaw0 + sin(_t * 22.0 + i * 1.3) * 0.5
			leg.rotation.z = side * (0.3 + sin(_t * 18.0 + i) * 0.35)
		else:
			leg.rotation.y = yaw0 + sin(_phase + off) * 0.45 * k1
			leg.rotation.z = side * maxf(0.0, cos(_phase + off)) * 0.35 * k1

	# Усики покачиваются и откидываются назад на бегу.
	for a in antennae:
		var base: Vector3 = a.get_meta("base")
		var s: float = a.get_meta("side")
		a.rotation.x = base.x - k1 * 0.5 + sin(_t * 3.0 + s) * 0.12
		a.rotation.z = base.z + sin(_t * 2.3 + s * 2.0) * 0.08

	# Моргание (на спине — испуганный прищур).
	_blink -= delta
	var open := 1.0
	if _blink < 0.0:
		open = 0.1
		if _blink < -0.12:
			_blink = randf_range(1.8, 4.5)
	if fe > 0.5:
		open = 0.55
	for e in eyes:
		e.scale.y = lerpf(e.scale.y, open, 1.0 - exp(-30.0 * delta))
	_update_eyes(delta, fe > 0.5)

	# Белая вспышка при ударе.
	_flash = move_toward(_flash, 0.0, delta * 5.0)
	if absf(_flash - _flash_shown) > 0.02 or (_flash == 0.0 and _flash_shown != 0.0):
		_flash_shown = _flash
		for m in _materials:
			m.set_shader_parameter("flash", _flash)

	# Звёздочки над головой.
	_dizzy_time = maxf(_dizzy_time - delta, 0.0)
	var dizzy := flipped or _dizzy_time > 0.0
	_dizzy.visible = dizzy
	if dizzy:
		_dizzy.rotation.y += delta * 5.0

	_dust.emitting = k > 0.55 and not flipped and bug != null and not bug.showcase
	_trail.emitting = (k > 1.15 or (bug != null and bug.speed_boost > 0.0 and k > 0.3)) and bug != null and not bug.showcase
	if bug != null and bug.power_boost > 0.0 and Engine.get_process_frames() % 5 == 0:
		Fx.burst(fx_root(), global_position + Vector3.UP * 0.3, Color(1.0, 0.45, 0.3, 0.8), 2, 1.5, 0.25, false, -2.0, 0.4)
	_update_hp_bar(delta)
	if bug != null:
		bug.animate_model(self, delta)
