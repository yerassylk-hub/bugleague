extends BaseBug
## Жук-носорог: тяжёлый, медленно встаёт, но его трудно перевернуть.
## Суперсила — «таран»: рывок вперёд, первый задетый жук гарантированно переворачивается.

@export_group("Таран")
@export var charge_impulse: float = 900.0
@export var charge_duration: float = 0.35
@export var charge_hit_impulse: float = 700.0
@export var charge_reach: float = 25.0

var _charge_timer: float = 0.0


func use_ability() -> void:
	_charge_timer = charge_duration
	apply_central_impulse(get_facing() * charge_impulse)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _charge_timer <= 0.0 or is_flipped or is_out:
		_charge_timer = 0.0
		return
	_charge_timer -= delta
	var hit := hit_bugs_in_front(charge_reach, 90.0, charge_hit_impulse)
	if not hit.is_empty():
		for other: BaseBug in hit:
			other.flip_over()
		_charge_timer = 0.0


func _draw_extra(r: float) -> void:
	# Рог на голове.
	var tip := Vector2(r * 1.9, 0)
	if _charge_timer > 0.0:
		tip.x += r * 0.25
	draw_colored_polygon(PackedVector2Array([
		Vector2(r * 1.2, -r * 0.16), tip, Vector2(r * 1.2, r * 0.16),
	]), Color(0.13, 0.1, 0.08))
