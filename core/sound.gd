extends Node
## Звук и музыка (autoload `Sound`).
##
## Эффекты лежат в `audio/sfx/<имя>.wav`, музыка — в `audio/music/` (всё сгенерировано
## скриптом `audio/_src/generate.py`, лицензия в `audio/CREDITS.md`).
## - События жуков приходят из `BugModel.play()` и переворота — на всех компьютерах, как и анимации.
## - Кнопки интерфейса щёлкают сами: автолоад подписывается на каждую новую `BaseButton`.
## - Музыка меняется сама: на арене (`ArenaBase`) — боевая, в остальных сценах — меню.
## Новый звук: функция в generate.py + строка в SFX_NAMES; проиграть — `Sound.play("имя")`.

const SFX_DIR := "res://audio/sfx/"
const SFX_NAMES: Array[String] = [
	"attack", "hit_1", "hit_2", "hit_3", "flip", "get_up", "stun", "spawn", "knock_out", "land",
	"ability", "ability_rhino_beetle", "ability_mantis", "parried", "ability_ant", "ability_firefly",
	"ability_dragonfly", "ability_ladybug", "ability_stag_beetle", "ability_bumblebee",
	"ability_bombardier", "pickup", "shot", "ui_hover", "ui_click", "ui_lock", "count", "go", "title", "tick", "victory", "draw",
]
const HITS: Array[String] = ["hit_1", "hit_2", "hit_3"]
const MUSIC: Dictionary = {
	"menu": "res://audio/music/menu.ogg",
	"battle": "res://audio/music/battle.ogg",
}

## Громкость шины Music (дБ).
@export var music_volume_db: float = -10.0
## Громкость шины SFX (дБ).
@export var sfx_volume_db: float = -3.0
## Сколько звуков может звучать одновременно.
@export var voices: int = 24
## Один и тот же звук не чаще, чем раз в N секунд (чтобы в свалке не было каши).
@export var same_sound_gap: float = 0.045
@export var music_fade_time: float = 1.2
## На сколько ускоряется музыка в последние 10 секунд раунда.
@export var hurry_pitch: float = 1.07
## Насколько тише музыка во время фанфар победы (дБ).
@export var victory_duck_db: float = -12.0

var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _next_voice: int = 0
var _last_played: Dictionary = {}
var _music: Array[AudioStreamPlayer] = []
var _music_active: int = 0
var _track: String = ""
var _scene_id: int = 0
var _scene_time: float = 0.0
var _music_pitch: float = 1.0
var _duck: float = 0.0
var _duck_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus("Music", music_volume_db)
	_ensure_bus("SFX", sfx_volume_db)
	for n in SFX_NAMES:
		var path := SFX_DIR + n + ".wav"
		if ResourceLoader.exists(path):
			_streams[n] = load(path)
	for i in voices:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Music"
		m.volume_db = -80.0
		add_child(m)
		_music.append(m)
	get_tree().node_added.connect(_on_node_added)


func _process(delta: float) -> void:
	_scene_time += delta
	var scene := get_tree().current_scene
	if scene != null and scene.get_instance_id() != _scene_id:
		_scene_id = scene.get_instance_id()
		_scene_time = 0.0
		play_music("battle" if scene is ArenaBase else "menu")
	_update_music(delta)


# --- Эффекты ---------------------------------------------------------------------------

## Проиграть звук по имени. pitch_jitter — случайный разброс высоты (0.05 = ±5 %).
func play(sound: String, volume_db: float = 0.0, pitch: float = 1.0, pitch_jitter: float = 0.04) -> void:
	var stream: AudioStream = _streams.get(sound)
	if stream == null:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_played.get(sound, -100000)) < int(same_sound_gap * 1000.0):
		return
	_last_played[sound] = now
	var p := _free_voice()
	p.stream = stream
	p.volume_db = volume_db + sfx_volume_db
	p.pitch_scale = maxf(pitch * (1.0 + randf_range(-pitch_jitter, pitch_jitter)), 0.05)
	p.play()


## Событие жука (зовёт BugModel на всех компьютерах): "attack", "hit", "ability", "ko", "flip"...
func bug_fx(bug: BaseBug, kind: String) -> void:
	if bug == null:
		return
	# Витрины в меню: только появление и выбор, без драки.
	if bug.showcase:
		match kind:
			"spawn":
				play("spawn", -6.0, 1.1)
			"victory":
				play("ui_lock")
		return
	# Тяжёлые жуки звучат ниже, лёгкие — звонче.
	var pitch := clampf(pow(bug.reference_mass / maxf(bug.mass, 0.05), 0.3), 0.75, 1.3)
	match kind:
		"attack":
			play("attack", -2.0, pitch, 0.1)
		"hit":
			play(HITS.pick_random(), 0.0, pitch, 0.06)
		"ability":
			var own := "ability_" + _bug_id(bug)
			play(own if _streams.has(own) else "ability")
		"parried":
			play("parried")
		"land":
			play("land", 0.0, pitch)
		"stun":
			play("stun", -2.0)
		"ko":
			play("knock_out", 0.0, 1.0, 0.03)
		"spawn":
			play("spawn", -3.0, randf_range(0.9, 1.15), 0.0)
		"flip":
			play("flip", 0.0, pitch)
		"get_up":
			play("get_up", -2.0, pitch)
		"tossed":
			play("flip", 0.0, pitch * 0.9)
		"powerup_heal", "powerup_speed", "powerup_power", "powerup_super":
			play("pickup")
		"shot":
			play("shot", -3.0, 1.0, 0.1)


# --- Раунд (зовёт арена на всех компьютерах) ----------------------------------------------

## Надпись по центру экрана: название карты, отсчёт «3, 2, 1», «FIGHT!».
func announce(text: String) -> void:
	if text == "FIGHT!":
		play("go", 0.0, 1.0, 0.0)
	elif text.is_valid_int():
		play("count", 0.0, 1.0 + (3 - clampi(text.to_int(), 1, 3)) * 0.06, 0.0)
	else:
		play("title", -3.0, 1.0, 0.0)


## Таймер раунда: тиканье в последние 5 секунд, музыка торопится в последние 10.
func round_timer(seconds: int) -> void:
	_music_pitch = hurry_pitch if seconds > 0 and seconds <= 10 else 1.0
	if seconds > 0 and seconds <= 5:
		play("tick", -4.0 + (5 - seconds) * 1.0, 1.0 + (5 - seconds) * 0.05, 0.0)


## Конец раунда: фанфары победителю или грустный тромбон при ничьей.
func round_over(winner: int) -> void:
	_music_pitch = 1.0
	_duck_timer = 3.0
	play("victory" if winner > 0 else "draw", 0.0, 1.0, 0.0)


# --- Музыка ----------------------------------------------------------------------------

## Сменить музыку с плавным переходом. Та же дорожка не перезапускается.
func play_music(track: String) -> void:
	if track == _track or not MUSIC.has(track) or not ResourceLoader.exists(MUSIC[track]):
		return
	_track = track
	var stream := load(MUSIC[track]) as AudioStream
	var ogg := stream as AudioStreamOggVorbis
	if ogg != null:
		ogg.loop = true
	_music_active = 1 - _music_active
	var p := _music[_music_active]
	p.stream = stream
	p.volume_db = -40.0
	p.play()


func _update_music(delta: float) -> void:
	_duck_timer = maxf(_duck_timer - delta, 0.0)
	var duck_target := victory_duck_db if _duck_timer > 0.0 else 0.0
	_duck = move_toward(_duck, duck_target, delta * 30.0)
	var fade_speed := 40.0 / maxf(music_fade_time, 0.05)
	for i in _music.size():
		var p := _music[i]
		if i == _music_active:
			p.volume_db = move_toward(p.volume_db, _duck + music_volume_db, delta * fade_speed)
			p.pitch_scale = move_toward(p.pitch_scale, _music_pitch, delta * 0.15)
		elif p.playing:
			p.volume_db = move_toward(p.volume_db, -40.0, delta * fade_speed)
			if p.volume_db <= -39.9:
				p.stop()


# --- Внутреннее ----------------------------------------------------------------------------

func _ensure_bus(bus_name: String, _volume_db: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, 0.0)
	# Громкость шины задаёт Settings (ползунки в меню); volume_db — базовый уровень плееров.


func _free_voice() -> AudioStreamPlayer:
	for i in _pool.size():
		var p := _pool[(_next_voice + i) % _pool.size()]
		if not p.playing:
			_next_voice = (_next_voice + i + 1) % _pool.size()
			return p
	# Все заняты — забираем самый старый по кругу.
	var oldest := _pool[_next_voice]
	_next_voice = (_next_voice + 1) % _pool.size()
	return oldest


## Папка жука = его id в каталоге (bugs/mantis/mantis.tscn → "mantis").
func _bug_id(bug: BaseBug) -> String:
	return bug.scene_file_path.get_base_dir().get_file()


func _on_node_added(node: Node) -> void:
	var button := node as BaseButton
	if button == null:
		return
	button.pressed.connect(func() -> void: play("ui_click", 0.0, 1.0, 0.03))
	button.mouse_entered.connect(func() -> void:
		if not button.disabled and _scene_time > 0.3:
			play("ui_hover", -4.0, 1.0, 0.08))


func _exit_tree() -> void:
	# Отпускаем звуки при выходе, иначе Godot пишет «resources still in use at exit».
	_streams.clear()
	for p: AudioStreamPlayer in _pool + _music:
		p.stop()
		p.stream = null
