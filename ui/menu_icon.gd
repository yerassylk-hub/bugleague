class_name MenuIcon
extends Control
## Иконки меню, нарисованные кодом (без картинок): эмблема лиги, шестерёнка, жук, крестик.

@export_enum("emblem", "gear", "bug", "close") var kind: String = "gear"
@export var color: Color = Color(0.98, 0.95, 0.88)
## Цвет «дырки» в шестерёнке.
@export var hole: Color = Color(0.1, 0.13, 0.12)
## Поворот (для шестерёнки — крутится при наведении).
var spin: float = 0.0


func _init(k: String = "gear", c: Color = Color(0.98, 0.95, 0.88)) -> void:
	kind = k
	color = c
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c := size / 2.0
	var r := minf(size.x, size.y) / 2.0
	match kind:
		"gear":
			_gear(c, r)
		"bug":
			_bug(c, r, color, Color(0, 0, 0, 0))
		"close":
			var d := r * 0.5
			draw_line(c + Vector2(-d, -d), c + Vector2(d, d), color, r * 0.26, true)
			draw_line(c + Vector2(-d, d), c + Vector2(d, -d), color, r * 0.26, true)
		"emblem":
			_emblem(c, r)


func _gear(c: Vector2, r: float) -> void:
	for i in 8:
		var a := TAU * i / 8.0 + spin
		var dir := Vector2.from_angle(a)
		var side := dir.orthogonal() * r * 0.17
		var p1 := c + dir * r * 0.55
		var p2 := c + dir * r * 0.97
		draw_colored_polygon(PackedVector2Array([p1 - side, p2 - side * 0.8, p2 + side * 0.8, p1 + side]), color)
	draw_circle(c, r * 0.68, color)
	draw_circle(c, r * 0.3, hole)


## Жук сверху: панцирь из двух половинок, голова, лапки, усики.
func _bug(c: Vector2, r: float, col: Color, eye: Color) -> void:
	var w := r * 0.13
	for side: float in [-1.0, 1.0]:
		for i in 3:
			var y := c.y + r * (-0.05 + i * 0.28)
			var a := Vector2(c.x + side * r * 0.3, y)
			var b := Vector2(c.x + side * r * 0.78, y + r * (i - 1) * 0.22)
			draw_line(a, b, col, w * 0.7, true)
		draw_line(c + Vector2(side * r * 0.12, -r * 0.62), c + Vector2(side * r * 0.42, -r * 0.95), col, w * 0.6, true)
	draw_colored_polygon(_ellipse(c + Vector2(0, r * 0.18), Vector2(r * 0.46, r * 0.62)), col)
	draw_circle(c + Vector2(0, -r * 0.52), r * 0.27, col)
	if eye.a > 0.0:
		draw_line(c + Vector2(0, -r * 0.3), c + Vector2(0, r * 0.78), eye, w * 0.4, true)


## Эмблема лиги: значок с жуком-носорогом анфас.
func _emblem(c: Vector2, r: float) -> void:
	var outline := Color(0.07, 0.09, 0.08)
	var orange := Color(1.0, 0.66, 0.22)
	var deep := Color(0.13, 0.2, 0.24)
	var shell := Color(0.38, 0.42, 0.98)
	var gold := Color(1.0, 0.82, 0.32)
	# Лучи-звёздочки по кругу.
	for i in 12:
		var a := TAU * i / 12.0 + spin * 0.3
		var dir := Vector2.from_angle(a)
		var side := dir.orthogonal() * r * 0.13
		draw_colored_polygon(PackedVector2Array([c + dir * r * 0.8 - side, c + dir * r * 1.0, c + dir * r * 0.8 + side]), orange.darkened(0.15))
	draw_circle(c, r * 0.86, outline)
	draw_circle(c, r * 0.8, orange)
	draw_circle(c, r * 0.68, outline)
	draw_circle(c, r * 0.64, deep)
	# Блик на кольце.
	draw_arc(c, r * 0.74, PI * 1.1, PI * 1.45, 16, Color(1, 1, 1, 0.45), r * 0.05, true)
	var o := r * 0.045
	# Панцирь за головой.
	draw_colored_polygon(_ellipse(c + Vector2(0, r * 0.2), Vector2(r * 0.46 + o, r * 0.3 + o)), outline)
	draw_colored_polygon(_ellipse(c + Vector2(0, r * 0.2), Vector2(r * 0.46, r * 0.3)), shell)
	draw_colored_polygon(_ellipse(c + Vector2(-r * 0.2, r * 0.1), Vector2(r * 0.12, r * 0.06)), Color(1, 1, 1, 0.55))
	# Рог.
	var horn := PackedVector2Array([
		c + Vector2(-r * 0.1, -r * 0.05), c + Vector2(-r * 0.06, -r * 0.32), c + Vector2(r * 0.06, -r * 0.5),
		c + Vector2(r * 0.12, -r * 0.47), c + Vector2(r * 0.07, -r * 0.28), c + Vector2(r * 0.1, -r * 0.05)])
	draw_polyline(horn + PackedVector2Array([horn[0]]), outline, o * 2.0, true)
	draw_colored_polygon(horn, gold)
	# Голова и глаза.
	draw_circle(c + Vector2(0, r * 0.06), r * 0.25 + o, outline)
	draw_circle(c + Vector2(0, r * 0.06), r * 0.25, deep.lightened(0.15))
	for side: float in [-1.0, 1.0]:
		var e := c + Vector2(side * r * 0.12, r * 0.04)
		draw_circle(e, r * 0.12 + o * 0.7, outline)
		draw_circle(e, r * 0.12, Color.WHITE)
		draw_circle(e + Vector2(side * r * 0.015, r * 0.02), r * 0.065, outline)
		draw_circle(e + Vector2(-r * 0.03, -r * 0.04), r * 0.025, Color.WHITE)


static func _ellipse(center: Vector2, radii: Vector2, n: int = 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return pts
