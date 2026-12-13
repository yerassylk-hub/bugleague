class_name BugCatalog
## Список жуков. Новый жук = новая строка здесь + папка в bugs/.

const IDS: Array[String] = [
	"rhino_beetle", "mantis", "ant", "firefly", "dragonfly",
	"ladybug", "stag_beetle", "bumblebee", "bombardier",
]

const INFO: Dictionary = {
	"rhino_beetle": {
		"role": "TANK",
		"name": "Rhino Beetle",
		"desc": "Heavy and hard to flip.\nHIT — HORN JAB: a narrow, very strong poke.\nSUPER — CHARGE: a horn dash that flips anyone it hits.",
		"scene": "res://bugs/rhino_beetle/rhino_beetle.tscn",
	},
	"mantis": {
		"role": "COUNTER",
		"name": "Mantis",
		"desc": "Light, long reach.\nHIT — DOUBLE SLASH: two wide scythe swings in a row.\nSUPER — PARRY: catches a hit and sends it back stronger.",
		"scene": "res://bugs/mantis/mantis.tscn",
	},
	"ant": {
		"role": "SPEED",
		"name": "Ant",
		"desc": "The fastest bug.\nHIT — BITE COMBO: rapid bites, every third one is huge.\nSUPER — LEAP: jumps over rivals and lands with a shockwave.",
		"scene": "res://bugs/ant/ant.tscn",
	},
	"firefly": {
		"role": "CONTROL",
		"name": "Firefly",
		"desc": "Tricky, fights from afar.\nHIT — SPARK: shoots a glowing orb that dazes for a moment.\nSUPER — FLASH: blinds everyone nearby and knocks them back.",
		"scene": "res://bugs/firefly/firefly.tscn",
	},
	"dragonfly": {
		"role": "AIR",
		"name": "Dragonfly",
		"desc": "Light and hovering.\nHIT — DASH SLICE: darts through rivals, cutting them aside.\nSUPER — GUST: a wing blast that blows away everyone in front.",
		"scene": "res://bugs/dragonfly/dragonfly.tscn",
	},
	"ladybug": {
		"role": "BRAWLER",
		"name": "Ladybug",
		"desc": "Round and bouncy.\nHIT — SHELL BUMP: puffs her shell and pushes everyone close.\nSUPER — SHELL SPIN: spins, can't be flipped, bounces bugs away.",
		"scene": "res://bugs/ladybug/ladybug.tscn",
	},
	"stag_beetle": {
		"role": "GRAPPLER",
		"name": "Stag Beetle",
		"desc": "Huge jaws.\nHIT — PINCH: a short nip that dazes and hurts more.\nSUPER — TOSS: throws the bug in front over his back, flipping it.",
		"scene": "res://bugs/stag_beetle/stag_beetle.tscn",
	},
	"bumblebee": {
		"role": "PULLER",
		"name": "Bumblebee",
		"desc": "Fluffy and sturdy.\nHIT — STING: the longest poke of all close hits.\nSUPER — VORTEX: pulls everyone in, then a pop blasts them away.",
		"scene": "res://bugs/bumblebee/bumblebee.tscn",
	},
	"bombardier": {
		"role": "ROCKET",
		"name": "Bombardier",
		"desc": "Quick and sneaky.\nHIT — HOT SPRAY: a short cone of steam that burns.\nSUPER — STEAM: a blast behind him that stuns and rockets him forward.",
		"scene": "res://bugs/bombardier/bombardier.tscn",
	},
}


static func scene(id: String) -> PackedScene:
	return load(INFO[id]["scene"])


static func display_name(id: String) -> String:
	return INFO[id]["name"] if INFO.has(id) else ""


static func description(id: String) -> String:
	return INFO[id]["desc"] if INFO.has(id) else ""


static func role(id: String) -> String:
	return INFO[id].get("role", "") if INFO.has(id) else ""


## Характеристики жуков прямо из их сцен (чтобы цифры всегда совпадали с балансом).
## id -> {"mass", "speed", "power", "stability", "reach", "get_up", "cooldown"}.
static var _stats: Dictionary = {}
## id -> {то же, но 0..1 относительно остальных жуков} — для полосок и диаграмм.
static var _norm: Dictionary = {}
const STAT_KEYS: Array[String] = ["mass", "speed", "power", "stability", "reach"]


static func stats(id: String) -> Dictionary:
	_collect()
	return _stats.get(id, {})


static func stats_norm(id: String) -> Dictionary:
	_collect()
	return _norm.get(id, {})


static func _collect() -> void:
	if not _stats.is_empty():
		return
	for id: String in IDS:
		var bug: BaseBug = scene(id).instantiate()
		_stats[id] = {
			"mass": bug.mass,
			"speed": bug.max_speed,
			"power": bug.attack_impulse + bug.max_speed * bug.mass * bug.momentum_transfer,
			"stability": bug.flip_speed_threshold * bug.mass,
			"reach": bug.body_radius + bug.attack_range,
			"get_up": bug.get_up_time * bug.mass / maxf(bug.reference_mass, 0.01),
			"cooldown": bug.ability_cooldown,
		}
		bug.free()
	for key: String in STAT_KEYS:
		var lo := INF
		var hi := -INF
		for id: String in IDS:
			lo = minf(lo, _stats[id][key])
			hi = maxf(hi, _stats[id][key])
		for id: String in IDS:
			if not _norm.has(id):
				_norm[id] = {}
			var span := hi - lo
			_norm[id][key] = 0.25 + 0.75 * ((_stats[id][key] - lo) / span if span > 0.0001 else 0.5)


static func next(id: String, step: int) -> String:
	return IDS[posmod(IDS.find(id) + step, IDS.size())]
