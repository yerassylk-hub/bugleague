class_name RadarChart
extends Control
## Пятиугольная диаграмма характеристик жука: сетка, оси с подписями, заливка выбранного жука
## и тонкие контуры выборов других игроков (для сравнения). Значения 0..1.

@export var grid_color: Color = Color(1, 1, 1, 0.12)
@export var axis_color: Color = Color(1, 1, 1, 0.22)
@export var label_color: Color = Color(0.98, 0.95, 0.88, 0.85)

var axes: Array[String] = []
var values: Array[float] = []
var fill_color: Color = Color(1.0, 0.7, 0.26)
## Контуры для сравнения: [{"values": Array[float], "color": Color}]
var others: Array = []

var _shown: Array[float] = []
var _pulse: float = 0.0


func set_data(new_axes: Array[String], new_values: Array[float], color: Color, compare: Array) -> void:
	axes = new_axes
	values = new_values
	fill_color = color
	others = compare
	if _shown.size() != values.size():
		_shown.resize(values.size())
		_shown.fill(0.0)
	_pulse = 1.0


func _process(delta: float) -> void:
	_pulse = maxf(_pulse - delta * 3.0, 0.0)
	for i in _shown.size():
		_shown[i] = lerpf(_shown[i], values[i], 1.0 - exp(-10.0 * delta))
	queue_redraw()


func _point(i: int, r: float) -> Vector2:
	var a := -PI / 2.0 + TAU * i / maxf(axes.size(), 1.0)
	return size / 2.0 + Vector2(cos(a), sin(a)) * r


func _draw() -> void:
	var n := axes.size()
	if n < 3:
		return
	var radius := minf(size.x, size.y) * 0.36
	# Сетка из вложенных многоугольников.
	for ring in range(1, 5):
		var pts := PackedVector2Array()
		for i in n + 1:
			pts.append(_point(i % n, radius * ring / 4.0))
		draw_polyline(pts, grid_color, 1.5, true)
	for i in n:
		draw_line(size / 2.0, _point(i, radius), axis_color, 1.5, true)
	# Контуры выборов других игроков.
	for o: Dictionary in others:
		var ov: Array = o["values"]
		var op := PackedVector2Array()
		for i in n + 1:
			op.append(_point(i % n, radius * clampf(float(ov[i % n]), 0.05, 1.0)))
		draw_polyline(op, Color(o["color"], 0.55), 2.5, true)
	# Заливка текущего жука.
	var poly := PackedVector2Array()
	for i in n:
		poly.append(_point(i, radius * clampf(_shown[i], 0.05, 1.0)))
	draw_colored_polygon(poly, Color(fill_color, 0.32 + _pulse * 0.2))
	var outline := poly.duplicate()
	outline.append(poly[0])
	draw_polyline(outline, fill_color.lightened(0.2), 3.5, true)
	for p in poly:
		draw_circle(p, 6.0, fill_color.lightened(0.35))
		draw_circle(p, 3.0, Color(0.1, 0.12, 0.12))
	# Подписи осей.
	var font := UiStyle.font()
	for i in n:
		var p := _point(i, radius + 34.0)
		var text := axes[i]
		var fs := 20
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
		draw_string(font, p + Vector2(-w / 2.0, 7), text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs, label_color)
