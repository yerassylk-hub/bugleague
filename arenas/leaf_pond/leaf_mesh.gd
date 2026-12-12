class_name LeafMesh
## Меш листа: верх с волнистым зубчатым краем и острым кончиком + боковая кромка (толщина листа).
## Форма края — radius_at(); тот же расчёт повторён в water.gdshader (пена у кромки) и leaf.gdshader.
## Цвет вершины: r = 1 на верхней грани, 0 на кромке (шейдер красит их по-разному).

const SEGMENTS: int = 160
const RINGS: int = 8
## Глубина зубчиков края и их количество.
const SERRATION: float = 0.12
const TEETH: float = 34.0
## Насколько кончик выступает за круг (к −Z).
const TIP: float = 1.8


## Радиус края листа под углом a (a = atan2(x, -z): 0 — кончик, ±PI — черешок).
static func radius_at(base: float, a: float) -> float:
	var tip := TIP * pow(maxf(cos(a), 0.0), 14.0)
	var wave := sin(a * 5.0) * 0.12
	var teeth := (1.0 - absf(fmod(a * TEETH / TAU + 100.0, 1.0) * 2.0 - 1.0)) * SERRATION
	return base + tip + wave + teeth


static func build(base_radius: float, thickness: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top_y := 0.0
	var bottom_y := -thickness
	# Верхняя грань: кольца от центра к краю.
	var center := Vector3(0, top_y, 0)
	for i in SEGMENTS:
		var a0 := TAU * i / SEGMENTS - PI
		var a1 := TAU * (i + 1) / SEGMENTS - PI
		var r0 := radius_at(base_radius, a0)
		var r1 := radius_at(base_radius, a1)
		for k in RINGS:
			var t0 := float(k) / RINGS
			var t1 := float(k + 1) / RINGS
			var p00 := _pt(a0, r0 * t0, top_y)
			var p01 := _pt(a1, r1 * t0, top_y)
			var p10 := _pt(a0, r0 * t1, top_y)
			var p11 := _pt(a1, r1 * t1, top_y)
			if k == 0:
				_tri(st, center, p11, p10, Vector3.UP, 1.0)
			else:
				_tri(st, p00, p11, p10, Vector3.UP, 1.0)
				_tri(st, p00, p01, p11, Vector3.UP, 1.0)
		# Кромка: от верхнего края вниз, чуть внутрь.
		var e0 := _pt(a0, r0, top_y)
		var e1 := _pt(a1, r1, top_y)
		var b0 := _pt(a0, r0 - 0.15, bottom_y)
		var b1 := _pt(a1, r1 - 0.15, bottom_y)
		var n := Vector3(sin(a0 + PI / SEGMENTS), 0.3, -cos(a0 + PI / SEGMENTS)).normalized()
		_tri(st, e0, b1, b0, n, 0.0)
		_tri(st, e0, e1, b1, n, 0.0)
	return st.commit()


static func _pt(a: float, r: float, y: float) -> Vector3:
	return Vector3(sin(a) * r, y, -cos(a) * r)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, top: float) -> void:
	for p: Vector3 in [a, b, c]:
		st.set_color(Color(top, 0, 0))
		st.set_normal(n)
		st.add_vertex(p)
