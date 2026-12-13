class_name Raindrop
extends Hazard
## Капля дождя: для жука это водяной шар размером с него самого.
## Сначала на арене растёт тень, потом капля падает с неба и разлетается брызгами:
## ударная волна раскидывает жуков, лёгких переворачивает, а лист под ними качается.

## Радиус ударной волны.
@export var radius: float = 2.6
## Импульс волны в центре (у края — 30 %). Муравей (масса 0.6) от центра переворачивается, носорог (1.6) — нет.
@export var impulse: float = 7.5
## Время падения капли в последние доли предупреждения.
@export var fall_time: float = 0.4
@export var fall_height: float = 24.0
@export var drop_size: float = 0.9

var _drop: Node3D


func activate() -> void:
	warning_time = maxf(warning_time, 1.0)
	show_warning(radius * 0.75)
	_drop = Node3D.new()
	_drop.visible = false
	add_child(_drop)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.7, 0.9, 1.0, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.03
	m.metallic_specular = 1.0
	m.rim_enabled = true
	m.rim = 1.0
	m.emission_enabled = true
	m.emission = Color(0.55, 0.8, 1.0)
	m.emission_energy_multiplier = 0.25
	var ball := MeshInstance3D.new()
	ball.mesh = BugModel.ball(drop_size)
	ball.material_override = m
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drop.add_child(ball)
	# Блик, чтобы капля читалась как вода, а не как стекло.
	var hl := MeshInstance3D.new()
	hl.mesh = BugModel.ball(drop_size * 0.22)
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(1, 1, 1, 0.9)
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hl.material_override = hm
	hl.position = Vector3(-drop_size * 0.4, drop_size * 0.45, drop_size * 0.3)
	_drop.add_child(hl)

	var tw := create_tween()
	tw.tween_interval(maxf(warning_time - fall_time, 0.0))
	tw.tween_callback(func() -> void:
		_drop.visible = true
		_drop.position = Vector3(0, fall_height, 0)
		_drop.scale = Vector3(0.75, 1.5, 0.75))
	tw.tween_property(_drop, "position:y", drop_size * 0.6, fall_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(_splash)
	# Капля расплющивается в лужицу и исчезает.
	tw.tween_property(_drop, "scale", Vector3(2.4, 0.15, 2.4), 0.12).set_ease(Tween.EASE_OUT)
	tw.tween_property(_drop, "scale", Vector3(3.0, 0.02, 3.0), 0.6)
	tw.tween_callback(_drop.hide)
	tw.tween_interval(1.0)
	tw.tween_callback(queue_free)


func _splash() -> void:
	hide_warning()
	var root := fx_root()
	var p := global_position
	Fx.burst(root, p + Vector3.UP * 0.3, Color(0.75, 0.92, 1.0, 0.95), 26, 9.0, 0.4, false, -20.0, 0.8)
	Fx.burst(root, p + Vector3.UP * 0.2, Color(1, 1, 1, 0.9), 12, 5.0, 0.25, false, -14.0, 0.5)
	Fx.ring(root, p, Color(1, 1, 1, 0.95), radius, 0.35)
	Fx.ring(root, p, Color(0.7, 0.9, 1.0, 0.8), radius * 1.35, 0.6)
	Fx.ripples(root, p, 3, radius * 0.9)
	Fx.shake(self, 0.35)
	blast(p, radius, impulse)
	impacted.emit(p, impulse)
