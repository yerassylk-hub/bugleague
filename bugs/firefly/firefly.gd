extends BaseBug
## Светлячок: средний вес, светится в темноте брюшком.
## Суперсила — «вспышка»: ослепляет всех вокруг (оглушение) и расталкивает их.

@export_group("Вспышка")
@export var flash_radius: float = 3.2
@export var flash_impulse: float = 6.5
@export var stun_time: float = 0.9

var _light: OmniLight3D
var _lantern_mat: ShaderMaterial
var _glow_boost: float = 0.0
var _t: float = 0.0


func use_ability() -> void:
	for other in hit_bugs_in_radius(flash_radius, flash_impulse):
		other.stun(stun_time)


func build_model(m: BugModel) -> void:
	var body_c := Color(0.26, 0.28, 0.48)
	var shield := Color(1.0, 0.55, 0.35)
	var glow_c := Color(1.0, 0.95, 0.35)
	m.center_y = 0.48
	m.part(BugModel.ball(0.3), glow_c, Vector3(0, -0.02, -0.42), Vector3(0.95, 0.85, 1.25), Vector3.ZERO, null, 0.3, 1.5)
	_lantern_mat = m.mat(glow_c, 0.3, 1.5)
	for side: float in [-1.0, 1.0]:
		m.part(BugModel.ball(0.3), body_c, Vector3(side * 0.15, 0.12, -0.12), Vector3(0.7, 0.55, 1.5), Vector3(0, side * -8.0, 0), null, 0.7)
	m.part(BugModel.ball(0.26), shield, Vector3(0, 0.08, 0.25), Vector3(1.2, 0.6, 1.0), Vector3.ZERO, null, 0.5)
	m.head.position = Vector3(0, 0.0, 0.42)
	m.part(BugModel.ball(0.2), body_c, Vector3.ZERO, Vector3.ONE, Vector3.ZERO, m.head, 0.5)
	m.add_eyes(Vector3(0, 0.05, 0.12), 0.3, 0.12)
	m.add_antennae(Vector3(0, 0.12, 0.1), body_c, 0.4, 0.08, null, glow_c, 1.5)
	for side: float in [-1.0, 1.0]:
		m.add_wing(Vector3(side * 0.1, 0.28, 0.0), side, Vector3(0.45, 0.05, 0.85), Color(0.85, 0.95, 1.0, 0.35))
	m.add_legs(3, body_c, 0.3, 0.25, -0.05, -0.06, 0.18, 0.04)
	_light = OmniLight3D.new()
	_light.light_color = glow_c
	_light.light_energy = 1.2
	_light.omni_range = 2.5
	_light.position = Vector3(0, 0.1, -0.5)
	m.body.add_child(_light)


func animate_model(m: BugModel, delta: float) -> void:
	_t += delta
	_glow_boost = move_toward(_glow_boost, 0.0, delta * 3.0)
	var pulse := 1.5 + sin(_t * 3.0) * 0.6 + _glow_boost * 4.0
	_lantern_mat.set_shader_parameter("glow", pulse)
	_light.light_energy = 0.8 + pulse * 0.4
	var spd := get_visual_velocity().length()
	if spd > 1.5 or _glow_boost > 0.0:
		m.flutter(45.0, 0.7, 0.3)
	else:
		m.flutter(3.0, 0.08, 0.1)


func on_model_fx(m: BugModel, kind: String) -> void:
	if kind.begins_with("move"):
		_move_fx(m, kind)
		return
	if kind != "ability":
		return
	_glow_boost = 1.0
	m.squash(Vector3(1.3, 0.75, 1.3))
	Fx.flash_light(m.fx_root(), global_position, Color(1, 0.95, 0.5), 10.0, flash_radius * 2.5, 0.6)
	Fx.ring(m.fx_root(), global_position, Color(1, 0.95, 0.4, 0.9), flash_radius + 0.6, 0.45)
	Fx.burst(m.fx_root(), global_position + Vector3.UP * 0.6, Color(1, 0.95, 0.5), 20, 7.0, 0.45, true, -3.0, 0.7)


# --- Основной удар: «искра» ----------------------------------------------------------
# Стреляет светящимся шариком: издалека, слабее ближнего удара, слегка оглушает.

@export_group("Искра")
@export var spark_speed: float = 13.0
@export var spark_range: float = 7.0
@export var spark_impulse: float = 6.0
@export var spark_stun: float = 0.25


func _init() -> void:
	attack_cooldown = 0.7
	attack_swoosh = false
	shot_color = Color(1.0, 0.95, 0.4)


func primary_attack() -> void:
	shoot(spark_speed, spark_range, spark_impulse, spark_stun)


func _move_fx(_m: BugModel, _kind: String) -> void:
	pass
