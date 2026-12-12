shader_type canvas_item;
// Финальная обработка кадра арены (рисуется поверх 3D, под HUD):
//  1) тилт-шифт: верх и низ экрана мягко размыты — «макросъёмка» мира глазами жука;
//  2) цветокор: тёплые света, прохладные тени, мягкая S-кривая, сочность;
//  3) виньетка по краям — взгляд держится на арене.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;

uniform float strength : hint_range(0.0, 1.0) = 0.45;
uniform float inner : hint_range(0.0, 1.0) = 0.55;
uniform vec4 tint : source_color = vec4(0.06, 0.1, 0.16, 1.0);

uniform float blur_amount : hint_range(0.0, 1.0) = 1.0;
uniform float focus_center : hint_range(0.0, 1.0) = 0.52;
uniform float focus_width : hint_range(0.05, 0.8) = 0.42;
uniform float blur_radius : hint_range(0.0, 20.0) = 7.0;
uniform float gain : hint_range(0.7, 1.2) = 0.94;

uniform float grade_amount : hint_range(0.0, 1.0) = 1.0;
uniform vec4 shadow_tint : source_color = vec4(0.32, 0.42, 0.62, 1.0);
uniform vec4 light_tint : source_color = vec4(1.0, 0.98, 0.95, 1.0);
uniform float contrast : hint_range(0.0, 1.0) = 0.3;
uniform float saturation : hint_range(0.5, 1.6) = 1.18;

const int TAPS = 12;

vec3 sample_blur(vec2 uv, vec2 px, float r) {
	// Поворачивающийся «диск» из 12 точек + мип-уровень: дёшево и без полос.
	vec3 sum = textureLod(screen_tex, uv, 0.0).rgb;
	float lod = log2(max(r * 0.5, 1.0));
	for (int i = 0; i < TAPS; i++) {
		float a = float(i) * 2.39996;
		float d = sqrt((float(i) + 0.5) / float(TAPS));
		vec2 o = vec2(cos(a), sin(a)) * d * r * px;
		sum += textureLod(screen_tex, uv + o, lod).rgb;
	}
	return sum / float(TAPS + 1);
}

vec3 grade(vec3 c) {
	c *= gain;
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	// Сплит-тонинг: тени уходят в синеву, света — в тёплое.
	vec3 toned = c * mix(shadow_tint.rgb * 1.35, vec3(1.0), smoothstep(0.0, 0.45, l));
	toned *= mix(vec3(1.0), light_tint.rgb * 1.04, smoothstep(0.5, 1.0, l));
	// Мягкая S-кривая контраста.
	vec3 s = toned * toned * (3.0 - 2.0 * toned);
	toned = mix(toned, s, contrast);
	// Сочность.
	float l2 = dot(toned, vec3(0.2126, 0.7152, 0.0722));
	toned = mix(vec3(l2), toned, saturation);
	return mix(c / gain, clamp(toned, 0.0, 1.0), grade_amount);
}

void fragment() {
	vec2 suv = SCREEN_UV;
	float dist = abs(suv.y - focus_center);
	float b = smoothstep(focus_width * 0.5, focus_width * 0.5 + 0.32, dist) * blur_amount;
	vec3 col = b > 0.01 ? sample_blur(suv, SCREEN_PIXEL_SIZE, blur_radius * b) : textureLod(screen_tex, suv, 0.0).rgb;
	col = grade(col);

	vec2 uv = UV - 0.5;
	uv.x *= 1.25;
	float v = smoothstep(inner, 1.05, length(uv) * 1.4);
	col = mix(col, tint.rgb, v * strength);
	COLOR = vec4(col, 1.0);
}
