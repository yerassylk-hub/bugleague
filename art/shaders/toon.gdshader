shader_type spatial;
// Мультяшный свет: две ступеньки тени, яркий блик, светлая кромка по краю.

uniform vec4 albedo : source_color = vec4(1.0);
uniform float gloss : hint_range(0.0, 1.0) = 0.3;
uniform vec4 glow_color : source_color = vec4(1.0);
uniform float glow : hint_range(0.0, 8.0) = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float rim : hint_range(0.0, 1.0) = 0.35;

void fragment() {
	vec3 base = mix(albedo.rgb, vec3(1.0), flash);
	ALBEDO = base;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = glow_color.rgb * glow + base * fres * rim + vec3(flash * 0.5);
	ROUGHNESS = 1.0 - gloss * 0.8;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = smoothstep(-0.05, 0.05, ndl) * 0.55 + smoothstep(0.45, 0.55, ndl) * 0.45;
	DIFFUSE_LIGHT += lit * ATTENUATION * LIGHT_COLOR / PI;
	vec3 h = normalize(LIGHT + VIEW);
	float spec = smoothstep(0.93, 0.96, dot(NORMAL, h)) * gloss;
	SPECULAR_LIGHT += spec * ATTENUATION * LIGHT_COLOR * 0.6;
}
