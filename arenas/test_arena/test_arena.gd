extends Node2D
## Тестовая арена: листок над лужей. Спавнит жуков на spawn_points,
## выбывшим считается жук, целиком покинувший Bounds.

## Сцена жука для каждого игрока по порядку. Если сцен меньше, чем игроков, берётся последняя.
@export var bug_scenes: Array[PackedScene] = []
@export_range(2, 4) var player_count: int = 2
@export var leaf_radius: float = 440.0
@export var leaf_color: Color = Color(0.36, 0.68, 0.3)
@export var water_color: Color = Color(0.25, 0.5, 0.75)

@onready var _bounds: Area2D = $Bounds
@onready var _bugs_root: Node2D = $Bugs


func _ready() -> void:
	_bounds.body_exited.connect(_on_bounds_body_exited)
	_spawn_bugs()


func _spawn_bugs() -> void:
	var spawns := get_tree().get_nodes_in_group("spawn_points")
	var ids: Array[int] = []
	for i: int in mini(player_count, spawns.size()):
		if bug_scenes.is_empty():
			push_error("TestArena: не задан ни один bug_scenes")
			return
		var scene: PackedScene = bug_scenes[mini(i, bug_scenes.size() - 1)]
		var bug := scene.instantiate() as BaseBug
		bug.player_id = i + 1
		var spawn := spawns[i] as Marker2D
		bug.position = spawn.global_position
		bug.rotation = (_bounds.global_position - spawn.global_position).angle()  # лицом к центру
		bug.knocked_out.connect(GameManager.report_knockout)
		_bugs_root.add_child(bug)
		ids.append(i + 1)
	GameManager.start_round(ids)


func _on_bounds_body_exited(body: Node2D) -> void:
	if body is BaseBug:
		(body as BaseBug).knock_out()


func _draw() -> void:
	var c := _bounds.position
	draw_rect(Rect2(Vector2.ZERO, Vector2(1920, 1080)), water_color)
	# Блики на воде.
	for i: int in 14:
		var p := Vector2(fmod(i * 397.0, 1920.0), fmod(i * 233.0, 1080.0))
		draw_arc(p, 30.0 + (i % 3) * 18.0, 0.0, TAU, 24, Color(1, 1, 1, 0.12), 3.0)
	# Черешок и листок.
	draw_line(c + Vector2(leaf_radius * 0.8, leaf_radius * 0.8), c + Vector2(leaf_radius * 1.25, leaf_radius * 1.1), leaf_color.darkened(0.3), 18.0)
	draw_circle(c, leaf_radius + 6.0, leaf_color.darkened(0.25))
	draw_circle(c, leaf_radius, leaf_color)
	# Прожилки.
	var vein := leaf_color.lightened(0.25)
	draw_line(c + Vector2(-leaf_radius, -leaf_radius) * 0.7, c + Vector2(leaf_radius, leaf_radius) * 0.7, vein, 6.0)
	for k: int in range(-2, 3):
		var base := c + Vector2(1, 1) * k * leaf_radius * 0.22
		draw_line(base, base + Vector2(-1, 0.35) * leaf_radius * 0.45, vein, 3.0)
		draw_line(base, base + Vector2(0.35, -1) * leaf_radius * 0.45, vein, 3.0)
