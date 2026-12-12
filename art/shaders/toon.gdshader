shader_type spatial;
// Комикс-тун (cel shading): одна чёткая граница света и тени, тень цветная (холодная, не серая),
// точки-растр в тени как в комиксе, жёсткий блик и светлый «контровой» ободок по краю силуэта.

uniform vec4 albedo : source_color = vec4(1.0);
uniform float gloss : hint_range(0.0, 1.0) = 0.3;
uniform vec4 glow_color : source_color = vec4(1.0);
uniform float glow : hint_range(0.0, 8.0) = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float rim : hint_range(0.0, 1.0) = 0.35;

// Цвет, в который «окрашивается» тень (умножается на цвет предмета).
uniform vec4 shadow_tint : source_color = vec4(0.56, 0.5, 0.82, 1.0);
// Сила растровых точек в тени (0 — без точек).
uniform float halftone : hint_range(0.0, 1.0) = 0.35;
// Размер ячейки растра в пикселях экрана.
uniform float halftone_cell = 7.0;

varying vec3 world_normal;

void vertex() {
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 base = mix(albedo.rgb, vec3(1.0), flash);
	ALBEDO = base;
	// Ободок: только у кромки и сильнее сверху (как подсветка неба), с жёстким краем.
	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim_band = smoothstep(0.62, 0.68, fres) * (0.55 + 0.45 * clamp(world_normal.y + 0.4, 0.0, 1.0));
	EMISSION = glow_color.rgb * glow + mix(base, vec3(1.0), 0.35) * rim_band * rim * 0.9 + vec3(flash * 0.5);
	ROUGHNESS = 1.0 - gloss * 0.8;
}

float halftone_mask(vec2 frag, float amount) {
	// Повёрнутая на 45° решётка точек; радиус точки растёт с «темнотой».
	vec2 p = mat2(vec2(0.7071, -0.7071), vec2(0.7071, 0.7071)) * frag / halftone_cell;
	vec2 cell = fract(p) - 0.5;
	float r = sqrt(clamp(amount, 0.0, 1.0)) * 0.5;
	return 1.0 - smoothstep(r - 0.08, r + 0.08, length(cell));
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// Одна чёткая граница: свет/тень. Тень от других предметов (ATTENUATION) — тоже чёткая.
	float lit = smoothstep(0.0, 0.04, ndl) * smoothstep(0.35, 0.55, ATTENUATION);
	// Чуть темнее в глубине тени — растровыми точками, а не градиентом.
	float deep = (1.0 - smoothstep(-0.55, -0.15, ndl)) * (1.0 - lit);
	float dots = halftone_mask(FRAGCOORD.xy, deep) * halftone;
	vec3 shade = shadow_tint.rgb * (1.0 - dots * 0.45);
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += mix(shade * 0.55, vec3(1.0), lit) * LIGHT_COLOR / PI;
	} else {
		// Точечные лампы (подсветка, вспышки): тоже ступенькой, но без «тени» вне радиуса.
		DIFFUSE_LIGHT += smoothstep(0.0, 0.04, ndl) * ATTENUATION * LIGHT_COLOR / PI;
	}
	vec3 h = normalize(LIGHT + VIEW);
	float spec = smoothstep(0.95, 0.965, dot(NORMAL, h)) * gloss * (LIGHT_IS_DIRECTIONAL ? lit : ATTENUATION);
	SPECULAR_LIGHT += spec * LIGHT_COLOR * 0.75;
}
