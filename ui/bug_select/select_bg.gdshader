shader_type canvas_item;
// Фон экрана выбора: тёмный градиент, медленно ползущие диагональные полосы и мягкое пятно света.

uniform vec4 top_color : source_color = vec4(0.09, 0.13, 0.12, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.04, 0.06, 0.06, 1.0);
uniform vec4 accent : source_color = vec4(1.0, 0.7, 0.26, 1.0);
uniform vec2 spot = vec2(0.3, 0.38);

void fragment() {
	vec2 uv = UV;
	vec3 col = mix(top_color.rgb, bottom_color.rgb, uv.y);
	// Диагональные полосы.
	float s = fract((uv.x * 1.78 + uv.y) * 14.0 - TIME * 0.15);
	col += smoothstep(0.0, 0.04, s) * (1.0 - smoothstep(0.46, 0.5, s)) * 0.018;
	// Тёплое пятно света за героем.
	float d = length((uv - spot) * vec2(1.78, 1.0));
	col += accent.rgb * exp(-d * d * 5.0) * 0.16;
	// Виньетка.
	float v = length((uv - 0.5) * vec2(1.2, 1.0));
	col *= 1.0 - smoothstep(0.45, 0.95, v) * 0.55;
	COLOR = vec4(col, 1.0);
}
