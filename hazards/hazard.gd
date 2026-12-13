class_name Hazard
extends Node3D
## Общий класс угрозы из мира людей (капля дождя, кроссовок...).
##
## Угрозу создаёт HazardDirector на всех компьютерах одновременно (по RPC), поэтому
## визуал у всех свой, а толчки жуков (blast) считаются только на сервере.
## Перед ударом всегда есть предупреждение (тень + мигающее кольцо) не короче 1 секунды.

## Удар пришёл: где и с какой силой (арена может отреагировать — например, качнуть лист).
signal impacted(pos: Vector3, strength: float)

## Сколько секунд видно предупреждение до удара (по контракту — минимум 1).
@export var warning_time: float = 1.6

var _warn_disc: MeshInstance3D
var _warn_ring: MeshInstance3D
var _warn_t: float = 0.0
var _warn_radius: float = 1.0
var _warn_on: bool = false


func _init() -> void:
	add_to_group("hazard")


## Запустить угрозу. Переопределяется в каждой угрозе.
func activate() -> void:
	pass


func _process(delta: float) -> void:
	if not _warn_on:
		return
	_warn_t += delta
	var k := clampf(_warn_t / maxf(warning_time, 0.01), 0.0, 1.0)
	var s := lerpf(0.25, 1.0, k * k * (3.0 - 2.0 * k)) * _warn_radius
	_warn_disc.scale = Vector3(s, 1.0, s)
	(_warn_disc.material_override as StandardMaterial3D).albedo_color.a = 0.18 + 0.32 * k
	_warn_ring.scale = Vector3(_warn_radius, 0.2, _warn_radius)
	# Мигает всё чаще по мере приближения удара.
	var blink := 0.5 + 0.5 * sin(_warn_t * lerpf(8.0, 30.0, k))
	(_warn_ring.material_override as StandardMaterial3D).albedo_color.a = 0.35 + 0.6 * blink


# --- Для угроз -------------------------------------------------------------------

## Показать тень-предупреждение на земле: растёт и темнеет, кольцо мигает всё чаще.
## stretch — вытянуть тень (кроссовок длиннее, чем шире).
func show_warning(radius: float, stretch: Vector2 = Vector2.ONE) -> void:
	Sound.play("tick", -5.0, 0.7, 0.0)
	_warn_radius = radius
	_warn_t = 0.0
	_warn_on = true
	var holder := Node3D.new()
	holder.name = "Warning"
	holder.scale = Vector3(stretch.x, 1.0, stretch.y)
	add_child(holder)
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.01
	disc.radial_segments = 48
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.08, 0.06, 0.16, 0.2)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_warn_disc = MeshInstance3D.new()
	_warn_disc.mesh = disc
	_warn_disc.material_override = dm
	_warn_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_warn_disc.position.y = 0.07
	holder.add_child(_warn_disc)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.93
	ring.outer_radius = 1.0
	ring.rings = 64
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(1.0, 0.35, 0.28, 0.8)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_warn_ring = MeshInstance3D.new()
	_warn_ring.mesh = ring
	_warn_ring.material_override = rm
	_warn_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_warn_ring.position.y = 0.09
	holder.add_child(_warn_ring)
	var mark := Label3D.new()
	mark.text = "!"
	mark.font_size = 140
	mark.pixel_size = 0.008
	mark.modulate = Color(1.0, 0.42, 0.3)
	mark.outline_size = 20
	mark.outline_modulate = BugModel.OUTLINE_COLOR
	mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mark.no_depth_test = true
	mark.position.y = 1.2
	add_child(mark)
	var tw := mark.create_tween().set_loops()
	tw.tween_property(mark, "position:y", 1.5, 0.25).set_trans(Tween.TRANS_SINE)
	tw.tween_property(mark, "position:y", 1.2, 0.25).set_trans(Tween.TRANS_SINE)
	holder.set_meta("mark", mark)


## Убрать предупреждение (в момент удара).
func hide_warning() -> void:
	_warn_on = false
	var holder := get_node_or_null("Warning")
	if holder != null:
		(holder.get_meta("mark") as Node).queue_free()
		holder.queue_free()


## Ударная волна (только на сервере): толкает жуков от центра.
## Сила падает к краю; импульс делится на массу, так что лёгких жуков уносит дальше
## и они переворачиваются (push сам переворачивает, если импульс / масса большой).
## Возвращает задетых жуков.
func blast(center: Vector3, radius: float, impulse: float, stun_time: float = 0.0) -> Array[BaseBug]:
	var hit: Array[BaseBug] = []
	if not multiplayer.is_server():
		return hit
	for node: Node in get_tree().get_nodes_in_group("bugs"):
		var b := node as BaseBug
		if b == null or b.is_out:
			continue
		var to := b.global_position - center
		to.y = 0.0
		var d := to.length()
		if d > radius + b.body_radius:
			continue
		var k := clampf(1.0 - d / radius, 0.0, 1.0)
		var dir := to if d > 0.05 else Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
		b.push(dir, impulse * (0.3 + 0.7 * k))
		if stun_time > 0.0 and k > 0.5:
			b.stun(stun_time)
		hit.append(b)
	return hit


## Корень для эффектов (сцена арены).
func fx_root() -> Node:
	return get_tree().current_scene if is_inside_tree() else null
