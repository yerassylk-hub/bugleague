extends Node
## Autoload «GameManager»: кто в раунде, кто выбыл, счёт, таймер раунда.
## Остальные системы общаются с ним через сигналы.

signal round_started(player_ids: Array[int])
signal player_knocked_out(player_id: int)
## winner_id = 0 означает ничью (вылетели одновременно или вышло время).
signal round_won(winner_id: int)
## Оставшееся время раунда в целых секундах (округление вверх). Шлётся при старте и раз в секунду.
signal round_time_changed(seconds_left: int)
## Время вышло, а на арене осталось больше одного жука. Сразу за ним приходит round_won(0).
signal round_timed_out()

## Длительность раунда в секундах (по дизайну 60–90).
@export var round_duration: float = 75.0
## Через сколько секунд после победы перезапускается раунд.
@export var restart_delay: float = 3.0

var alive_players: Array[int] = []
var scores: Dictionary = {}  # player_id -> количество побед
var round_over: bool = false
## Сколько секунд осталось до конца раунда.
var time_left: float = 0.0

var _round_active: bool = false
var _last_whole_second: int = -1


func start_round(player_ids: Array[int]) -> void:
	alive_players = player_ids.duplicate()
	round_over = false
	_round_active = true
	time_left = round_duration
	_last_whole_second = ceili(time_left)
	for id: int in player_ids:
		if not scores.has(id):
			scores[id] = 0
	round_started.emit(player_ids)
	round_time_changed.emit(_last_whole_second)


func report_knockout(player_id: int) -> void:
	if round_over or not alive_players.has(player_id):
		return
	alive_players.erase(player_id)
	player_knocked_out.emit(player_id)
	if alive_players.size() <= 1:
		_finish_round()


func _process(delta: float) -> void:
	if not _round_active or round_over:
		return
	time_left = maxf(time_left - delta, 0.0)
	var whole := ceili(time_left)
	if whole != _last_whole_second:
		_last_whole_second = whole
		round_time_changed.emit(whole)
	if time_left <= 0.0:
		_on_time_out()


func _on_time_out() -> void:
	if alive_players.size() > 1:
		round_timed_out.emit()
		alive_players.clear()  # ничья: очки никому
	_finish_round()


func _finish_round() -> void:
	round_over = true
	_round_active = false
	var winner: int = alive_players[0] if alive_players.size() == 1 else 0
	if winner != 0:
		scores[winner] = int(scores.get(winner, 0)) + 1
	round_won.emit(winner)
	await get_tree().create_timer(restart_delay).timeout
	get_tree().reload_current_scene()
