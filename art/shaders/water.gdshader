shader_type spatial;
// Лужа: волны, каустики (световая рябь), пена у кромки листа, круги от листа, глубина к краям.
// Форма кромки повторяет LeafMesh.radius_at().

uniform vec4 shallow : source_color = vec4(0.32, 0.62, 0.66, 1.0);
uniform vec4 deep : source_color = vec4(0.1, 0.27, 0.38, 1.0);
uniform vec4 foam_color : source_color = vec4(0.94, 0.98, 1.0, 1.0);
uniform float leaf_radius = 8.0;
uniform float tip = 1.8;
uniform float serration = 0.12;
uniform float teeth = 34.0;

varying vec3 wpos;

float leaf_r(float a) {
	float t = tip * pow(max(cos(a), 0.0), 14.0);
	float wave = sin(a * 5.0) * 0.12;
	float tooth = (1.0 - abs(fract(a * teeth / 6.2831853 + 100.0) * 2.0 - 1.0)) * serration;
	return leaf_radius + t + wave + tooth;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Каустика: сетка светлых линий, как от солнца сквозь рябь.
float caustic(vec2 p, float t) {
	vec2 q = p;
	float c = 0.0;
	for (int i = 0; i < 3; i++) {
		q += vec2(sin(q.y * 1.3 + t * 0.9), cos(q.x * 1.1 - t * 0.7)) * 0.45;
		c += abs(sin(q.x * 1.6) * sin(q.y * 1.6));
	}
	return pow(1.0 - clamp(c / 3.0, 0.0, 1.0), 6.0);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(wpos.x * 0.6 + TIME * 1.3) * 0.05 + cos(wpos.z * 0.5 + TIME * 1.1) * 0.05;
}

void fragment() {
	float d = length(wpos.xz);
	float a = atan(wpos.x, -wpos.z);
	float edge = d - leaf_r(a);
	vec3 col = mix(shallow.rgb, deep.rgb, clamp(edge / 26.0, 0.0, 1.0));
	// Каустики, сильнее на мелководье у листа.
	float c = caustic(wpos.xz * 0.9, TIME);
	col += c * 0.22 * (1.0 - clamp(edge / 18.0, 0.0, 1.0)) + c * 0.06;
	// Тень листа на воде.
	col *= 1.0 - (1.0 - smoothstep(0.0, 1.6, edge)) * 0.35;
	// Круги, расходящиеся от листа.
	float k = edge * 0.45 - TIME * 0.6;
	float ring = smoothstep(0.42, 0.5, abs(fract(k) - 0.5)) * exp(-max(edge, 0.0) * 0.16);
	col += ring * 0.14;
	// Пена у самой кромки: рваная полоска.
	float fn = noise(vec2(a * 18.0, TIME * 0.8)) * 0.5 + noise(wpos.xz * 3.0 + TIME * 0.3) * 0.5;
	float foam = (1.0 - smoothstep(0.0, 0.35 + fn * 0.45, edge)) * step(-0.2, edge);
	col = mix(col, foam_color.rgb, foam * 0.85);
	ALBEDO = col;
	ROUGHNESS = mix(0.12, 0.6, foam);
	SPECULAR = 0.55;
	RIM = 0.15;
}
