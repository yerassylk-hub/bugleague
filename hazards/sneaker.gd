class_name Sneaker
extends Hazard
## Кроссовок: человек наступает на арену.
## Сначала по полу ползёт и темнеет огромная овальная тень, потом подошва с грохотом
## опускается: кто под ней — переворачивается, всех вокруг сносит ударной волной
## (лёгких дальше, тяжёлых меньше). Секунду кроссовок стоит стеной, потом поднимается.

## Ударная волна вокруг подошвы.
@export var wave_radius: float = 5.2
@export var wave_impulse: float = 10.5
## Импульс тем, кто оказался прямо под подошвой (выбивает из-под неё и переворачивает).
@export var stomp_impulse: float = 12.0
@export var stun_time: float = 0.6
## Сколько секунд кроссовок стоит на арене после удара.
@export var stand_time: float = 1.3
## Полуразмеры подошвы (X — ширина, Z — длина).
@export var half_size: Vector2 = Vector2(1.05, 2.35)
## Сила, которой подошва выталкивает жуков, пока стоит.
@export var wall_force: float = 60.0

var _shoe: Node3D
var _standing: bool = false


func activate() -> void:
	warning_time = maxf(warning_time, 2.0)
	show_warning(1.0, half_size * 1.15)
	_shoe = Node3D.new()
	_shoe.visible = false
	add_child(_shoe)
	_build_shoe(_shoe)

	var tw := create_tween()
	tw.tween_interval(warning_time - 0.22)
	tw.tween_callback(func() -> void:
		_shoe.visible = true
		_shoe.position = Vector3(0, 14.0, 0))
	tw.tween_property(_shoe, "position:y", 0.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(_stomp)
	tw.tween_property(_shoe, "scale", Vector3(1.08, 0.86, 1.04), 0.06)
	tw.tween_property(_shoe, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.tween_interval(stand_time)
	tw.tween_callback(func() -> void: _standing = false)
	tw.tween_property(_shoe, "position:y", 16.0, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)


func _physics_process(_delta: float) -> void:
	if not _standing or not multiplayer.is_server():
		return
	# Пока кроссовок стоит, он — стена: выталкиваем жуков из-под подошвы.
	for node: Node in get_tree().get_nodes_in_group("bugs"):
		var b := node as BaseBug
		if b == null or b.is_out:
			continue
		var local := global_transform.affine_inverse() * b.global_position
		if _inside(local, b.body_radius * 0.6):
			var out := Vector3(local.x / half_size.x, 0, local.z / half_size.y)
			if out.length() < 0.05:
				out = Vector3.RIGHT
			b.apply_central_force(global_basis * out.normalized() * wall_force * b.mass)


func _inside(local: Vector3, margin: float) -> bool:
	var ex := local.x / (half_size.x + margin)
	var ez := local.z / (half_size.y + margin)
	return ex * ex + ez * ez <= 1.0


func _stomp() -> void:
	hide_warning()
	_standing = true
	var root := fx_root()
	var p := global_position
	Fx.burst(root, p + Vector3.UP * 0.2, Color(0.95, 0.9, 0.78, 0.9), 30, 8.0, 0.55, false, -6.0, 0.9)
	Fx.ring(root, p, Color(1, 1, 1, 0.95), wave_radius, 0.4)
	Fx.ring(root, p, Color(1.0, 0.85, 0.5, 0.7), wave_radius * 1.4, 0.7)
	Fx.flash_light(root, p + Vector3.UP * 1.5, Color(1, 0.95, 0.8), 2.0, 9.0, 0.25)
	Fx.hitstop(root, 0.1, 0.1)
	Fx.shake(self, 0.9)
	if multiplayer.is_server():
		for node: Node in get_tree().get_nodes_in_group("bugs"):
			var b := node as BaseBug
			if b == null or b.is_out:
				continue
			var local := global_transform.affine_inverse() * b.global_position
			if _inside(local, b.body_radius):
				# Попал под подошву: выбивает вбок и переворачивает.
				var side := global_basis.x * (1.0 if local.x >= 0.0 else -1.0)
				b.push(side, stomp_impulse)
				b.flip_over()
		blast(p, wave_radius, wave_impulse, stun_time)
	impacted.emit(p, wave_impulse * 1.6)


# --- Моделька ----------------------------------------------------------------------

func _build_shoe(root: Node3D) -> void:
	var white := Color(0.97, 0.96, 0.93)
	var main := Color(0.22, 0.5, 0.98)
	var accent := Color(1.0, 0.42, 0.33)
	var L := half_size.y
	var W := half_size.x
	# Подошва: толстая белая «таблетка» с цветной полосой.
	Decor.mesh(root, BugModel.capsule(W, L * 2.0), white, Vector3(0, 0.3, 0), Vector3(1.0, 0.42, 1.0), Vector3(90, 0, 0))
	Decor.mesh(root, BugModel.capsule(W * 1.02, L * 2.02), accent, Vector3(0, 0.52, 0), Vector3(1.0, 0.12, 1.0), Vector3(90, 0, 0), 0.4, false)
	# Верх кроссовка.
	Decor.mesh(root, BugModel.capsule(W * 0.92, L * 1.75), main, Vector3(0, 1.0, -0.15), Vector3(1.0, 0.75, 1.0), Vector3(90, 0, 0), 0.35)
	# Носок.
	Decor.mesh(root, BugModel.ball(W * 0.82), white, Vector3(0, 0.82, L * 0.68), Vector3(1.0, 0.7, 1.0))
	# Пятка и голенище (невысокое, чтобы не загораживать камеру).
	Decor.mesh(root, BugModel.cone(W * 0.85, 1.6, W * 0.78), main, Vector3(0, 1.75, -L * 0.55), Vector3.ONE, Vector3(-8, 0, 0), 0.35)
	Decor.mesh(root, BugModel.cone(W * 0.8, 0.35, W * 0.8), white, Vector3(0, 2.6, -L * 0.62), Vector3.ONE, Vector3(-8, 0, 0))
	# Шнурки.
	for i in 4:
		var z := L * (0.32 - i * 0.24)
		Decor.mesh(root, BugModel.capsule(0.09, W * 1.3), white, Vector3(0, 1.62 + i * 0.05, z), Vector3.ONE, Vector3(0, 0, 90), 0.2)
	# Полоска-логотип на боку (просто изогнутая «галочка» из капсул).
	for s in [-1.0, 1.0]:
		Decor.mesh(root, BugModel.capsule(0.12, L * 0.9), accent, Vector3(s * W * 0.9, 1.0, -0.1), Vector3.ONE, Vector3(90, 0, s * 12.0), 0.4, false)
