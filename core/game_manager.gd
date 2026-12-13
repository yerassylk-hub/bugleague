extends Node
## Autoload «GameManager»: кто играет и каким жуком, режим (один ПК / онлайн), счёт, смена сцен.
##
## Онлайн: один компьютер создаёт игру (хост = сервер, считает всю физику),
## остальные подключаются к нему по IP (порт 7777). Раундами управляет арена на хосте.

signal lobby_changed
signal network_error(message: String)
signal scores_changed
## Игрок отключился во время игры.
signal peer_left(player_id: int)
## Изменился статус открытия порта на роутере (UPnP) — см. upnp_state.
signal upnp_changed

const PORT: int = 7777
## Сервер-посредник для игры по коду комнаты (server/relay.js, размещён на Render).
## Если Render выдал другой адрес — поменяйте здесь (https://... -> wss://...).
const RELAY_URL: String = "wss://bugleague-relay.onrender.com"
const MAX_PLAYERS: int = 4
const MENU_SCENE: String = "res://ui/main_menu.tscn"
## Все арены. Каждый раунд выпадает случайная (не та же, что в прошлом раунде).
const ARENAS: Array[String] = [
	"res://arenas/leaf_pond/leaf_pond.tscn",
	"res://arenas/stump/stump.tscn",
	"res://arenas/picnic_plate/picnic_plate.tscn",
	"res://arenas/frozen_puddle/frozen_puddle.tscn",
]
## Названия арен для выбора карты в меню.
const ARENA_NAMES: Dictionary = {
	"res://arenas/leaf_pond/leaf_pond.tscn": "LEAF POND",
	"res://arenas/stump/stump.tscn": "OLD STUMP",
	"res://arenas/picnic_plate/picnic_plate.tscn": "PICNIC PLATE",
	"res://arenas/frozen_puddle/frozen_puddle.tscn": "FROZEN PUDDLE",
}
## Режимы игры: id -> название и подсказка (показываются в меню и в HUD).
const MODE_IDS: Array[String] = ["classic", "pvp", "soccer"]
## У режима может быть свой список арен ("arenas"), иначе — случайная из ARENAS.
## "art" — картинка для экрана выбора режима, "desc" — описание там же.
const MODES: Dictionary = {
	"classic": {"name": "CLASSIC", "hint": "Knock everyone off. The last bug on the arena wins.",
		"desc": "Push, ram and flip your friends off the arena. The last bug standing wins the round.",
		"art": "res://art/modes/classic.png"},
	"pvp": {"name": "PVP BRAWL", "hint": "Health bars on. Drain HP or knock them off.",
		"desc": "Bugs get health bars and two special moves each. Drain their HP or throw them off the edge.",
		"art": "res://art/modes/pvp.png"},
	"soccer": {"name": "BUG BALL", "hint": "P1 + P3 vs P2 + P4. Push the ball into the goal. First to 3.",
		"desc": "Team football on the lawn. Shove the ball with your body or kick it with attack. First team to 3 goals wins.",
		"art": "res://art/modes/soccer.png", "arenas": ["res://arenas/pitch/pitch.tscn"]},
}

## Матч идёт до стольких побед в раундах.
var wins_to_win: int = 3
## Страховка от бесконечного матча (много ничьих): после стольких раундов побеждает лидер по очкам.
var max_rounds: int = 9
## Сколько раундов сыграно в текущем матче (считает хост).
var rounds_played: int = 0
## Итог последнего матча — главное меню показывает его экран результатов.
## {"winner": pid (0 — ничья), "scores": {pid: побед}, "players": копия players}
var last_match: Dictionary = {}

var online: bool = false
var in_game: bool = false
## Жуки дерутся сами (запуск с аргументом --demo).
var demo_mode: bool = false
## Выбранная в меню карта ("" — случайная каждый раунд). Только для режимов без своих арен.
var map_choice: String = ""
## player_id (1–4) -> {"peer": id компьютера, "bug": id жука из BugCatalog}
var players: Dictionary = {}
## player_id -> количество побед
var scores: Dictionary = {}
var last_error: String = ""
## Режим текущего матча (см. MODES).
var mode: String = "classic"
## Арена текущего раунда.
var current_arena: String = ""
## Для тестов: всегда эта арена (--map=путь_или_имя).
var forced_arena: String = ""

var _ready_peers: Array[int] = []
## На хосте: последний ввод каждого клиента (peer -> {dir, attack, ability}).
var _remote_inputs: Dictionary = {}
var _autostart_at: int = 0
## Для тестов: жуки игроков по порядку (--bugs=ladybug,bumblebee).
var _cmd_bugs: Array[String] = []
## Код комнаты, когда играем через сервер-посредник.
var room_code: String = ""
var _relay_url: String = RELAY_URL
var _wanted_room: String = ""

## Открытие порта на роутере хоста (UPnP), чтобы подключались не только из той же Wi‑Fi.
## "" — не пробовали, "working" — ищем роутер, "ok" — открыто, "failed" — не вышло, "cgnat" — провайдер не даёт.
var upnp_state: String = ""
## Внешний IP хоста — его вводят друзья из другого интернета.
var public_ip: String = ""
var _upnp: UPNP
var _upnp_thread: Thread


func _ready() -> void:
	Settings.load_and_apply()
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed.bind("Couldn't connect. Check the IP and make sure your friend pressed HOST ONLINE."))
	multiplayer.server_disconnected.connect(_on_failed.bind("The host left the game."))
	_handle_cmdline.call_deferred()


# --- Игра на одном компьютере ---------------------------------------------------

func setup_local(count: int) -> void:
	leave_game()
	set_local_count(count)


func set_local_count(count: int) -> void:
	for pid in range(1, MAX_PLAYERS + 1):
		if pid <= count and not players.has(pid):
			var bug: String = _cmd_bugs[pid - 1] if pid <= _cmd_bugs.size() else BugCatalog.IDS[(pid - 1) % BugCatalog.IDS.size()]
			players[pid] = {"peer": 1, "bug": bug}
		elif pid > count:
			players.erase(pid)
	lobby_changed.emit()


# --- Онлайн ---------------------------------------------------------------------

func host_game() -> Error:
	leave_game()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	players[1] = {"peer": 1, "bug": BugCatalog.IDS[0], "name": Settings.nickname}
	lobby_changed.emit()
	_open_router_port()
	return OK


## Онлайн по коду комнаты: создать комнату на сервере-посреднике.
func host_room() -> Error:
	leave_game()
	var peer := RelayPeer.new()
	var err := peer.host(_relay_url, _wanted_room)
	if err != OK:
		return err
	peer.room_ready.connect(_on_room_ready)
	multiplayer.multiplayer_peer = peer
	online = true
	players[1] = {"peer": 1, "bug": BugCatalog.IDS[0], "name": Settings.nickname}
	lobby_changed.emit()
	return OK


## Онлайн по коду комнаты: войти в комнату друга.
func join_room(code: String) -> Error:
	leave_game()
	var peer := RelayPeer.new()
	var err := peer.join(_relay_url, code)
	if err != OK:
		return err
	room_code = code.strip_edges().to_upper()
	multiplayer.multiplayer_peer = peer
	online = true
	lobby_changed.emit()
	return OK


func _on_room_ready(code: String) -> void:
	room_code = code
	lobby_changed.emit()
	if _autostart_at == 1:
		start_game()


func is_relay() -> bool:
	return multiplayer.multiplayer_peer is RelayPeer


## Хост теряет связь с сервером-посредником — Godot сам об этом не сообщает, следим здесь.
func _process(_delta: float) -> void:
	var rp := multiplayer.multiplayer_peer as RelayPeer
	if rp != null and multiplayer.is_server() and rp.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_on_failed(rp.error_text if rp.error_text != "" else "Lost connection to the game server.")


func join_game(address: String) -> Error:
	leave_game()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, PORT)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	lobby_changed.emit()
	return OK


## Закрыть соединение и забыть игроков.
func leave_game() -> void:
	var old := multiplayer.multiplayer_peer
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if old != null and not (old is OfflineMultiplayerPeer):
		old.close()
	online = false
	in_game = false
	room_code = ""
	players.clear()
	scores.clear()
	_ready_peers.clear()
	_remote_inputs.clear()
	_close_router_port()


# --- Порт на роутере (UPnP) ------------------------------------------------------------

func _open_router_port() -> void:
	if _upnp_thread != null:
		return
	upnp_state = "working"
	public_ip = ""
	upnp_changed.emit()
	_upnp_thread = Thread.new()
	# Объект создаём в основном потоке: Godot ругается, если класс впервые создаётся в фоновом.
	_upnp_thread.start(_upnp_worker.bind(UPNP.new()))


## В отдельном потоке: поиск роутера занимает пару секунд, игра не должна замирать.
func _upnp_worker(upnp: UPNP) -> void:
	var ip := ""
	var err := upnp.discover(2000, 2, "InternetGatewayDevice")
	# get_gateway() без найденных устройств печатает ошибку в консоль — спрашиваем только после успеха.
	var gw: UPNPDevice = upnp.get_gateway() if err == UPNP.UPNP_RESULT_SUCCESS and upnp.get_device_count() > 0 else null
	if gw != null and gw.is_valid_gateway():
		if upnp.add_port_mapping(PORT, PORT, "Bug League", "UDP", 0) == UPNP.UPNP_RESULT_SUCCESS:
			ip = upnp.query_external_address()
		else:
			upnp = null
	else:
		upnp = null
	_upnp_done.call_deferred(upnp, ip)


func _upnp_done(upnp: UPNP, ip: String) -> void:
	_upnp_thread.wait_to_finish()
	_upnp_thread = null
	if not online or not multiplayer.is_server():
		# Пока искали роутер, хост уже вышел — закрываем порт обратно.
		if upnp != null:
			upnp.delete_port_mapping(PORT, "UDP")
		return
	_upnp = upnp
	public_ip = ip
	if upnp == null or ip == "":
		upnp_state = "failed"
	elif _is_private(ip):
		upnp_state = "cgnat"  # роутер сам за чужим роутером провайдера
	else:
		upnp_state = "ok"
	upnp_changed.emit()


func _close_router_port() -> void:
	if _upnp != null:
		_upnp.delete_port_mapping(PORT, "UDP")
		_upnp = null
	upnp_state = ""
	public_ip = ""


static func _is_private(ip: String) -> bool:
	var p := ip.split(".")
	if p.size() != 4:
		return true
	var a := p[0].to_int()
	var b := p[1].to_int()
	return a == 10 or a == 127 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168) \
		or (a == 100 and b >= 64 and b <= 127)


func _exit_tree() -> void:
	if _upnp_thread != null:
		_upnp_thread.wait_to_finish()
	_close_router_port()


func leave_to_menu() -> void:
	leave_game()
	get_tree().change_scene_to_file(MENU_SCENE)


## Какого игрока я контролирую в онлайне (0 — пока никакого).
func my_player_id() -> int:
	var me := multiplayer.get_unique_id()
	for pid: int in players:
		if int(players[pid]["peer"]) == me:
			return pid
	return 0


func is_host() -> bool:
	return not online or multiplayer.is_server()


func set_bug(pid: int, bug_id: String) -> void:
	if online and not multiplayer.is_server():
		_request_bug.rpc_id(1, bug_id)
		return
	if players.has(pid):
		players[pid]["bug"] = bug_id
		_broadcast_lobby()


func player_color(pid: int) -> Color:
	return BaseBug.PLAYER_COLORS[(pid - 1) % BaseBug.PLAYER_COLORS.size()]


## Ввод этого компьютера в онлайне: подходят и WASD, и стрелки, и геймпад.
func read_local_input() -> Dictionary:
	var dir := Vector2.ZERO
	var attack := false
	var ability := false
	for n in [1, 2, 3]:
		dir += Input.get_vector("p%d_left" % n, "p%d_right" % n, "p%d_up" % n, "p%d_down" % n)
		attack = attack or Input.is_action_pressed("p%d_attack" % n)
		ability = ability or Input.is_action_pressed("p%d_ability" % n)
	return {"dir": dir.limit_length(1.0), "attack": attack, "ability": ability}


## Клиент каждый физический кадр шлёт хосту свой ввод.
func _physics_process(_delta: float) -> void:
	if online and in_game and not multiplayer.is_server() and my_player_id() > 0:
		var inp := read_local_input()
		_submit_input.rpc_id(1, inp["dir"], inp["attack"], inp["ability"])


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _submit_input(dir: Vector2, attack: bool, ability: bool) -> void:
	if multiplayer.is_server():
		_remote_inputs[multiplayer.get_remote_sender_id()] = {"dir": dir.limit_length(1.0), "attack": attack, "ability": ability}


## На хосте: ввод игрока с компьютера peer.
func remote_input(peer: int) -> Dictionary:
	return _remote_inputs.get(peer, {"dir": Vector2.ZERO, "attack": false, "ability": false})


func _broadcast_lobby() -> void:
	lobby_changed.emit()
	if online:
		_sync_lobby.rpc(players)
		_sync_mode.rpc(mode, map_choice)


func _on_connected() -> void:
	_request_join.rpc_id(1, Settings.nickname)


func _on_peer_disconnected(id: int) -> void:
	_ready_peers.erase(id)
	if not multiplayer.is_server():
		return
	for pid: int in players.keys():
		if int(players[pid]["peer"]) == id:
			players.erase(pid)
			peer_left.emit(pid)
	_broadcast_lobby()


func _on_failed(message: String) -> void:
	var rp := multiplayer.multiplayer_peer as RelayPeer
	if rp != null and rp.error_text != "":
		message = rp.error_text
	last_error = message
	leave_game()
	network_error.emit(message)
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path != MENU_SCENE:
		get_tree().change_scene_to_file(MENU_SCENE)


@rpc("any_peer", "call_remote", "reliable")
func _request_join(nick: String = "") -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if in_game:
		_kick.rpc_id(sender, "A match is already running. Wait until the host is back in the menu.")
		return
	for pid in range(1, MAX_PLAYERS + 1):
		if not players.has(pid):
			players[pid] = {"peer": sender, "bug": BugCatalog.IDS[(pid - 1) % BugCatalog.IDS.size()], "name": clean_name(nick)}
			_broadcast_lobby()
			if _autostart_at > 0 and players.size() >= _autostart_at:
				start_game()
			return
	_kick.rpc_id(sender, "The lobby is full (4/4).")


@rpc("authority", "call_remote", "reliable")
func _kick(message: String) -> void:
	_on_failed(message)


@rpc("authority", "call_remote", "reliable")
func _sync_lobby(p: Dictionary) -> void:
	players = p
	lobby_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func _request_bug(bug_id: String) -> void:
	if not multiplayer.is_server() or not BugCatalog.INFO.has(bug_id):
		return
	var sender := multiplayer.get_remote_sender_id()
	for pid: int in players:
		if int(players[pid]["peer"]) == sender:
			players[pid]["bug"] = bug_id
	_broadcast_lobby()


# --- Матч -------------------------------------------------------------------------

## Начать матч (на хосте или на одном ПК): все переходят на арену.
func start_game() -> void:
	if not is_host():
		return
	scores.clear()
	rounds_played = 0
	last_match = {}
	for pid: int in players:
		scores[pid] = 0
	if online:
		_sync_scores.rpc(scores)
	_go_to_arena(_pick_arena())


## Следующий раунд: новая случайная арена. Вызывает арена на хосте.
## Если матч решён (кто-то набрал wins_to_win) — все возвращаются в меню на экран итогов.
func next_round() -> void:
	if not is_host():
		return
	if is_match_over():
		var w := match_winner()
		if w == 0:
			w = _score_leader()
		if online:
			_end_match.rpc(w, scores)
		else:
			_end_match(w, scores)
	else:
		_go_to_arena(_pick_arena())


## Кто уже набрал нужное число побед (0 — пока никто).
func match_winner() -> int:
	for pid: int in scores:
		if int(scores[pid]) >= wins_to_win:
			return pid
	return 0


func is_match_over() -> bool:
	return match_winner() > 0 or rounds_played >= max_rounds


## Единоличный лидер по очкам (0 — ничья).
func _score_leader() -> int:
	var best := -1
	var leader := 0
	for pid: int in scores:
		var s := int(scores[pid])
		if s > best:
			best = s
			leader = pid
		elif s == best:
			leader = 0
	return leader


@rpc("authority", "call_remote", "reliable")
func _end_match(winner: int, final_scores: Dictionary) -> void:
	scores = final_scores
	last_match = {"winner": winner, "scores": final_scores.duplicate(), "players": players.duplicate(true)}
	in_game = false
	_ready_peers.clear()
	get_tree().change_scene_to_file(MENU_SCENE)


func set_mode(id: String) -> void:
	if MODES.has(id):
		mode = id
		lobby_changed.emit()
		if online and multiplayer.is_server():
			_sync_mode.rpc(mode, map_choice)


## Выбрать карту ("" — случайная). Только хост / один ПК.
func set_map(path: String) -> void:
	if not is_host() or (path != "" and not ARENA_NAMES.has(path)):
		return
	map_choice = path
	lobby_changed.emit()
	if online:
		_sync_mode.rpc(mode, map_choice)


func map_title() -> String:
	return ARENA_NAMES.get(map_choice, "RANDOM")


## Можно ли выбрать карту в этом режиме (у футбола, гонки и плота свои арены).
func map_selectable() -> bool:
	return mode_arenas().is_empty()


## Ник без лишнего: до 12 символов, только буквы, цифры, пробел, _ и -.
static func clean_name(s: String) -> String:
	var out := ""
	for ch in s.strip_edges():
		if ch.is_valid_identifier() or ch.is_valid_int() or ch in " _-" or ch.unicode_at(0) > 127:
			out += ch
		if out.length() >= 12:
			break
	return out.strip_edges().to_upper()


## Как подписать игрока: ник, BOT или PLAYER N.
func display_name(pid: int) -> String:
	if not players.has(pid):
		return "PLAYER %d" % pid
	var p: Dictionary = players[pid]
	if bool(p.get("bot", false)):
		return "BOT %d" % pid
	var n: String = p.get("name", "")
	return n if n != "" else "PLAYER %d" % pid


func is_bot(pid: int) -> bool:
	return players.has(pid) and bool(players[pid].get("bot", false))


## Один ПК: слот игрока — человек ("human"), бот ("bot") или пусто ("off").
func set_local_slot(pid: int, kind: String) -> void:
	if online:
		return
	if kind == "off":
		players.erase(pid)
	else:
		if not players.has(pid):
			players[pid] = {"peer": 1, "bug": BugCatalog.IDS[(pid - 1) % BugCatalog.IDS.size()]}
		players[pid]["bot"] = kind == "bot"
		if kind == "bot":
			players[pid]["bug"] = BugCatalog.IDS.pick_random()
	lobby_changed.emit()


func local_slot(pid: int) -> String:
	if not players.has(pid):
		return "off"
	return "bot" if is_bot(pid) else "human"


## В режиме PVP у жуков есть здоровье и удары отнимают HP.
func uses_hp() -> bool:
	return mode == "pvp"


## Свои арены режима (пусто — общие ARENAS).
func mode_arenas() -> Array[String]:
	var out: Array[String] = []
	out.assign(MODES[mode].get("arenas", []))
	return out


func mode_title() -> String:
	return MODES[mode]["name"]


func mode_hint() -> String:
	return MODES[mode]["hint"]


func _pick_arena() -> String:
	if forced_arena != "":
		for a in ARENAS + mode_arenas():
			if forced_arena in a:
				return a
	var pool := mode_arenas()
	if pool.is_empty() and map_choice != "":
		return map_choice
	if pool.is_empty():
		pool = ARENAS.duplicate()
	if pool.size() > 1:
		pool.erase(current_arena)
	return pool.pick_random()


func _go_to_arena(path: String) -> void:
	if online:
		_load_arena.rpc(path, mode)
	else:
		_load_arena(path, mode)


@rpc("authority", "call_local", "reliable")
func _load_arena(path: String, mode_id: String) -> void:
	in_game = true
	current_arena = path
	mode = mode_id if MODES.has(mode_id) else "classic"
	_ready_peers.clear()
	scores_changed.emit()
	get_tree().change_scene_to_file(path)


@rpc("authority", "call_remote", "reliable")
func _sync_mode(id: String, map: String = "") -> void:
	mode = id
	map_choice = map
	lobby_changed.emit()


## Клиент загрузил арену — сообщаем хосту, чтобы тот не начинал раунд раньше времени.
func notify_arena_ready() -> void:
	if online and not multiplayer.is_server():
		_arena_ready.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _arena_ready() -> void:
	_ready_peers.append(multiplayer.get_remote_sender_id())


func all_peers_ready() -> bool:
	for pid: int in players:
		var peer := int(players[pid]["peer"])
		if peer != 1 and not _ready_peers.has(peer):
			return false
	return true


## Засчитать победу (winner = 0 — ничья). Вызывает арена на хосте.
func add_win(winner: int) -> void:
	rounds_played += 1
	if winner > 0:
		scores[winner] = int(scores.get(winner, 0)) + 1
	scores_changed.emit()
	if online:
		_sync_scores.rpc(scores)


@rpc("authority", "call_remote", "reliable")
func _sync_scores(s: Dictionary) -> void:
	scores = s
	scores_changed.emit()


# --- Запуск из командной строки (для тестов) --------------------------------------
# Godot --path . -- --local[=N] | --host | --join=IP | --host-room[=КОД] | --join-room=КОД
#   [--relay=ws://...] [--demo] [--autostart=N] [--shot=файл.png@сек]
#   [--bots=2,3] [--mode=classic|pvp|soccer] [--map=stump] [--bugs=ladybug,bumblebee,...] [--wins=N]

func _handle_cmdline() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--demo":
			demo_mode = true
		elif a.begins_with("--autostart="):
			_autostart_at = a.get_slice("=", 1).to_int()
		elif a.begins_with("--shot="):
			_take_screenshot(a.get_slice("=", 1))
		elif a.begins_with("--relay="):
			_relay_url = a.get_slice("=", 1)
		elif a.begins_with("--mode="):
			if MODES.has(a.get_slice("=", 1)):
				mode = a.get_slice("=", 1)
		elif a.begins_with("--map="):
			forced_arena = a.get_slice("=", 1)
		elif a.begins_with("--wins="):
			wins_to_win = maxi(a.get_slice("=", 1).to_int(), 1)
		elif a.begins_with("--bugs="):
			_cmd_bugs.assign(a.get_slice("=", 1).split(","))
	for a in args:
		if a.begins_with("--local"):
			setup_local(a.get_slice("=", 1).to_int() if "=" in a else 2)
			for b: String in args:
				if b.begins_with("--bots="):  # --bots=2,3 — эти игроки боты
					for n in b.get_slice("=", 1).split(","):
						if players.has(n.to_int()):
							players[n.to_int()]["bot"] = true
			start_game()
		elif a == "--host":
			host_game()
			if _autostart_at == 1:
				start_game()
		elif a.begins_with("--join="):
			join_game(a.get_slice("=", 1))
		elif a.begins_with("--host-room"):
			_wanted_room = a.get_slice("=", 1) if "=" in a else ""
			host_room()
		elif a.begins_with("--join-room="):
			join_room(a.get_slice("=", 1))


func _take_screenshot(spec: String) -> void:
	var parts := spec.split("@")
	var delay := 4.0 if parts.size() < 2 else parts[1].to_float()
	await get_tree().create_timer(delay).timeout
	get_viewport().get_texture().get_image().save_png(parts[0])
	get_tree().quit()
