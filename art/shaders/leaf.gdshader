shader_type spatial;
render_mode cull_disabled;
// Живой лист: светлее к центру, темнее к краю, прожилки, восковой блеск, пятнистая текстура.
// COLOR.r = 1 — верхняя грань, 0 — боковая кромка.

uniform vec4 center_color : source_color = vec4(0.56, 0.78, 0.36, 1.0);
uniform vec4 edge_color : source_color = vec4(0.3, 0.55, 0.24, 1.0);
uniform vec4 vein_color : source_color = vec4(0.78, 0.9, 0.5, 1.0);
uniform vec4 side_color : source_color = vec4(0.22, 0.4, 0.18, 1.0);
uniform float radius = 8.0;
uniform float vein_spacing = 1.9;

varying vec3 lpos;
varying float top;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	lpos = VERTEX;
	top = COLOR.r;
}

void fragment() {
	vec2 p = lpos.xz;
	float d = length(p) / radius;
	if (top < 0.5) {
		ALBEDO = side_color.rgb * (0.85 + 0.15 * noise(p * 3.0));
		ROUGHNESS = 0.8;
	} else {
		vec3 col = mix(center_color.rgb, edge_color.rgb, smoothstep(0.1, 1.05, d));
		// Пятнистость клеток листа.
		float n = noise(p * 2.2) * 0.6 + noise(p * 7.0) * 0.4;
		col *= 0.92 + n * 0.14;
		// Центральная жилка (вдоль Z) и боковые, изогнутые к кончику (−Z).
		float ax = abs(p.x);
		float mid = 1.0 - smoothstep(0.06, 0.16 + d * 0.05, ax);
		float k = (p.y + ax * 0.75 - ax * ax * 0.025) / vein_spacing;
		float side = 1.0 - smoothstep(0.03, 0.07, abs(fract(k) - 0.5) * vein_spacing * 0.5 / (1.0 + ax * 0.15));
		side *= smoothstep(0.15, 0.6, ax) * (1.0 - smoothstep(0.75, 0.98, d));
		float veins = max(mid * (1.0 - smoothstep(0.92, 1.1, d)), side * 0.75);
		col = mix(col, vein_color.rgb, veins * 0.45);
		// Лёгкий тёмный бортик у самого края.
		col *= 1.0 - smoothstep(0.93, 1.05, d) * 0.25;
		ALBEDO = col;
		ROUGHNESS = 0.45 - veins * 0.1;
		SPECULAR = 0.45;
		RIM = 0.25;
		RIM_TINT = 0.6;
	}
}
