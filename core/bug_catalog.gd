class_name BugCatalog
## Список жуков. Новый жук = новая строка здесь + папка в bugs/.

const IDS: Array[String] = ["rhino_beetle", "mantis", "ant", "firefly", "dragonfly"]

const INFO: Dictionary = {
	"rhino_beetle": {
		"name": "Носорог",
		"desc": "Тяжёлый танк. «Таран»: рывок рогом, переворачивает.",
		"scene": "res://bugs/rhino_beetle/rhino_beetle.tscn",
	},
	"mantis": {
		"name": "Богомол",
		"desc": "Лёгкий, длинные лапы. «Парирование»: отбивает удар назад.",
		"scene": "res://bugs/mantis/mantis.tscn",
	},
	"ant": {
		"name": "Муравей",
		"desc": "Самый быстрый. «Прыжок»: перелетает и бьёт волной.",
		"scene": "res://bugs/ant/ant.tscn",
	},
	"firefly": {
		"name": "Светлячок",
		"desc": "Хитрый. «Вспышка»: ослепляет и расталкивает всех.",
		"scene": "res://bugs/firefly/firefly.tscn",
	},
	"dragonfly": {
		"name": "Стрекоза",
		"desc": "Лёгкая, парит на крыльях. «Порыв ветра»: сдувает всех впереди.",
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
