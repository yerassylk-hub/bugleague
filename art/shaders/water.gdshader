shader_type spatial;
// Лужа: лёгкие волны, блики-каустики и круги, расходящиеся от листа.

uniform vec4 shallow : source_color = vec4(0.22, 0.68, 0.9, 1.0);
uniform vec4 deep : source_color = vec4(0.08, 0.34, 0.66, 1.0);
uniform float leaf_radius = 8.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(wpos.x * 0.6 + TIME * 1.3) * 0.06 + cos(wpos.z * 0.5 + TIME * 1.1) * 0.06;
}

void fragment() {
	float d = length(wpos.xz);
	vec3 col = mix(shallow.rgb, deep.rgb, clamp((d - leaf_radius) / 30.0, 0.0, 1.0));
	float c = sin(wpos.x * 1.7 + TIME * 1.6 + sin(wpos.z * 1.3 + TIME)) * sin(wpos.z * 1.9 - TIME * 1.2 + sin(wpos.x * 0.9));
	col += smoothstep(0.55, 0.9, c) * 0.18;
	float k = (d - leaf_radius) * 0.45 - TIME * 0.6;
	float ring = smoothstep(0.42, 0.5, abs(fract(k) - 0.5)) * exp(-max(d - leaf_radius, 0.0) * 0.18);
	col += ring * 0.35;
	ALBEDO = col;
	ROUGHNESS = 0.25;
	SPECULAR = 0.4;
}
