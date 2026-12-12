shader_type canvas_item;
// Мягкая виньетка по краям экрана: взгляд держится на арене.

uniform float strength : hint_range(0.0, 1.0) = 0.38;
uniform float inner : hint_range(0.0, 1.0) = 0.55;
uniform vec4 tint : source_color = vec4(0.06, 0.1, 0.16, 1.0);

void fragment() {
	vec2 uv = UV - 0.5;
	uv.x *= 1.25;
	float v = smoothstep(inner, 1.05, length(uv) * 1.4);
	COLOR = vec4(tint.rgb, v * strength);
}
