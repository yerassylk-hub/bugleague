extends Node
## Autoload «GameManager»: кто в раунде, кто выбыл, счёт.
## Остальные системы общаются с ним через сигналы.

signal round_started(player_ids: Array[int])
signal player_knocked_out(player_id: int)
## winner_id = 0 означает ничью (вылетели одновременно).
signal round_won(winner_id: int)

## Через сколько секунд после победы перезапускается раунд.
var restart_delay: float = 3.0

var alive_players: Array[int] = []
var scores: Dictionary = {}  # player_id -> количество побед
var round_over: bool = false


func start_round(player_ids: Array[int]) -> void:
	alive_players = player_ids.duplicate()
	round_over = false
	for id: int in player_ids:
		if not scores.has(id):
			scores[id] = 0
	round_started.emit(player_ids)


func report_knockout(player_id: int) -> void:
	if round_over or not alive_players.has(player_id):
		return
	alive_players.erase(player_id)
	player_knocked_out.emit(player_id)
	if alive_players.size() <= 1:
		_finish_round()


func _finish_round() -> void:
	round_over = true
	var winner: int = alive_players[0] if alive_players.size() == 1 else 0
	if winner != 0:
		scores[winner] = int(scores.get(winner, 0)) + 1
	round_won.emit(winner)
	await get_tree().create_timer(restart_delay).timeout
	get_tree().reload_current_scene()
