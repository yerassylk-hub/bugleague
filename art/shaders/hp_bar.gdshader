shader_type spatial;
// Полоска здоровья над жуком в стиле мультяшных арен: тёмная рамка, заливка цветом игрока,
// белый «след» недавнего урона и деления по 25 HP. Всегда повёрнута к камере, рисуется поверх всего.
render_mode unshaded, cull_disabled, depth_test_disabled, shadows_disabled;

uniform float ratio : hint_range(0.0, 1.0) = 1.0;
uniform float ghost : hint_range(0.0, 1.0) = 1.0;
uniform vec4 fill_color : source_color = vec4(0.35, 0.9, 0.35, 1.0);
uniform float segments = 4.0;
uniform float aspect = 6.0;

void vertex() {
	// Билборд с сохранением масштаба.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0] * length(MODEL_MATRIX[0].xyz),
		INV_VIEW_MATRIX[1] * length(MODEL_MATRIX[1].xyz),
		INV_VIEW_MATRIX[2] * length(MODEL_MATRIX[2].xyz),
		MODEL_MATRIX[3]);
}

float rounded(vec2 uv, float r) {
	vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
	vec2 half_size = vec2(aspect, 1.0) * 0.5 - r;
	vec2 d = abs(p) - half_size;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
}

void fragment() {
	float outer = rounded(UV, 0.5);
	if (outer > 0.0) discard;
	vec3 col = vec3(0.07, 0.08, 0.1);
	// Внутренняя часть с отступом под рамку.
	vec2 inner_uv = (UV - 0.5) * vec2(1.0 + 0.36 / aspect, 1.36) + 0.5;
	float inner = rounded(inner_uv, 0.5);
	if (inner < 0.0) {
		col = vec3(0.2, 0.2, 0.24);
		float x = inner_uv.x;
		if (x < ghost) col = vec3(1.0, 0.95, 0.85);
		if (x < ratio) {
			col = fill_color.rgb;
			// Блик сверху — объём.
			col = mix(col, vec3(1.0), (1.0 - smoothstep(0.15, 0.5, inner_uv.y)) * 0.25);
		}
		float seg = fract(x * segments);
		if (seg < 0.02 * segments && x > 0.02 && x < 0.98) col *= 0.55;
	}
	ALBEDO = col;
}
