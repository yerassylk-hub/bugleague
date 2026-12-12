extends CanvasLayer
## HUD: счёт сверху, объявление победителя по центру. Слушает сигналы GameManager.

@onready var _score_label: Label = $ScoreLabel
@onready var _center_label: Label = $CenterLabel


func _ready() -> void:
	GameManager.round_started.connect(_on_round_started)
	GameManager.round_won.connect(_on_round_won)
	_center_label.text = ""
	_update_score()


func _on_round_started(_ids: Array[int]) -> void:
	_center_label.text = ""
	_update_score()


func _on_round_won(winner_id: int) -> void:
	_center_label.text = "Ничья!" if winner_id == 0 else "Игрок %d победил!" % winner_id
	_update_score()


func _update_score() -> void:
	var parts: PackedStringArray = []
	var ids: Array = GameManager.scores.keys()
	ids.sort()
	for id: int in ids:
		parts.append("Игрок %d: %d" % [id, GameManager.scores[id]])
	_score_label.text = "   ".join(parts)
