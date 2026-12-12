extends CanvasLayer
## HUD: счёт и таймер сверху, объявление победителя по центру. Слушает сигналы GameManager.

## С какого остатка секунд таймер краснеет.
@export var warning_seconds: int = 10
@export var timer_color: Color = Color.WHITE
@export var timer_warning_color: Color = Color(1.0, 0.35, 0.3)

@onready var _score_label: Label = $ScoreLabel
@onready var _timer_label: Label = $TimerLabel
@onready var _center_label: Label = $CenterLabel

var _timed_out: bool = false


func _ready() -> void:
	GameManager.round_started.connect(_on_round_started)
	GameManager.round_won.connect(_on_round_won)
	GameManager.round_time_changed.connect(_on_round_time_changed)
	GameManager.round_timed_out.connect(_on_round_timed_out)
	_center_label.text = ""
	_timer_label.text = ""
	_update_score()


func _on_round_started(_ids: Array[int]) -> void:
	_timed_out = false
	_center_label.text = ""
	_update_score()


func _on_round_time_changed(seconds_left: int) -> void:
	_timer_label.text = "%d:%02d" % [floori(seconds_left / 60.0), seconds_left % 60]
	var warn := seconds_left <= warning_seconds
	_timer_label.add_theme_color_override("font_color", timer_warning_color if warn else timer_color)


func _on_round_timed_out() -> void:
	_timed_out = true


func _on_round_won(winner_id: int) -> void:
	if winner_id != 0:
		_center_label.text = "Игрок %d победил!" % winner_id
	elif _timed_out:
		_center_label.text = "Время вышло!\nНичья!"
	else:
		_center_label.text = "Ничья!"
	_update_score()


func _update_score() -> void:
	var parts: PackedStringArray = []
	var ids: Array = GameManager.scores.keys()
	ids.sort()
	for id: int in ids:
		parts.append("Игрок %d: %d" % [id, GameManager.scores[id]])
	_score_label.text = "   ".join(parts)
