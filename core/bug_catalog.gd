class_name BugCatalog
## Список жуков. Новый жук = новая строка здесь + папка в bugs/.

const IDS: Array[String] = ["rhino_beetle", "mantis", "ant", "firefly", "dragonfly"]

const INFO: Dictionary = {
	"rhino_beetle": {
		"name": "Rhino Beetle",
		"desc": "Heavy and hard to flip. CHARGE: a horn dash that flips anyone it hits.",
		"scene": "res://bugs/rhino_beetle/rhino_beetle.tscn",
	},
	"mantis": {
		"name": "Mantis",
		"desc": "Light, long reach. PARRY: catches a hit and sends it back stronger.",
		"scene": "res://bugs/mantis/mantis.tscn",
	},
	"ant": {
		"name": "Ant",
		"desc": "The fastest bug. LEAP: jumps over rivals and lands with a shockwave.",
		"scene": "res://bugs/ant/ant.tscn",
	},
	"firefly": {
		"name": "Firefly",
		"desc": "Tricky. FLASH: blinds everyone nearby and knocks them back.",
		"scene": "res://bugs/firefly/firefly.tscn",
	},
	"dragonfly": {
		"name": "Dragonfly",
		"desc": "Light and hovering. GUST: a wing blast that blows away everyone in front.",
		"scene": "res://bugs/dragonfly/dragonfly.tscn",
	},
}


static func scene(id: String) -> PackedScene:
	return load(INFO[id]["scene"])


static func display_name(id: String) -> String:
	return INFO[id]["name"] if INFO.has(id) else ""


static func description(id: String) -> String:
	return INFO[id]["desc"] if INFO.has(id) else ""


static func next(id: String, step: int) -> String:
	return IDS[posmod(IDS.find(id) + step, IDS.size())]
