shader_type spatial;
// Тёмная обводка (метод «вывернутой оболочки»): ставится вторым проходом материала.
render_mode unshaded, cull_front, shadows_disabled;

uniform vec4 color : source_color = vec4(0.1, 0.07, 0.16, 1.0);
uniform float width = 0.026;

void vertex() {
	float s = (length(MODEL_MATRIX[0].xyz) + length(MODEL_MATRIX[1].xyz) + length(MODEL_MATRIX[2].xyz)) / 3.0;
	VERTEX += NORMAL * width / max(s, 0.001);
}

void fragment() {
	ALBEDO = color.rgb;
}
