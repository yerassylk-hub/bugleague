class_name Settings
## Настройки игрока (звук, тряска камеры, экран). Хранятся в user://settings.cfg.
## Загружаются при старте (GameManager._ready), меняются в меню (шестерёнка справа сверху).
## Звук: шины Music и SFX создаются здесь, если их нет, — новые звуки кладите в них.

const PATH: String = "user://settings.cfg"

static var master_volume: float = 0.8
static var music_volume: float = 0.7
static var sfx_volume: float = 0.9
## Множитель тряски камеры: 0 — без тряски.
static var screen_shake: float = 1.0
static var fullscreen: bool = false
static var vsync: bool = true
## Ник в онлайн-игре.
static var nickname: String = ""


static func load_and_apply() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		master_volume = cfg.get_value("audio", "master", master_volume)
		music_volume = cfg.get_value("audio", "music", music_volume)
		sfx_volume = cfg.get_value("audio", "sfx", sfx_volume)
		screen_shake = cfg.get_value("game", "screen_shake", screen_shake)
		fullscreen = cfg.get_value("video", "fullscreen", fullscreen)
		vsync = cfg.get_value("video", "vsync", vsync)
		nickname = cfg.get_value("game", "nickname", nickname)
	apply()


static func save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)  # в этом же файле хранятся и другие отметки (например, что обучение уже показано)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("game", "screen_shake", screen_shake)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "vsync", vsync)
	cfg.set_value("game", "nickname", nickname)
	cfg.save(PATH)


static func apply() -> void:
	_set_bus("Master", master_volume)
	_set_bus("Music", music_volume)
	_set_bus("SFX", sfx_volume)
	if DisplayServer.get_name() == "headless":
		return
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != mode and not (not fullscreen and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MAXIMIZED):
		DisplayServer.window_set_mode(mode)
	var vs := DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
	if DisplayServer.window_get_vsync_mode() != vs:
		DisplayServer.window_set_vsync_mode(vs)


static func _set_bus(bus_name: String, volume: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(idx, volume <= 0.001)
