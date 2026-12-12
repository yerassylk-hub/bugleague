shader_type sky;
// Рисованное небо: насыщенный градиент, мягкое солнце и плотные облака-«мазки» с чёткой
// светлой верхушкой и холодной тенью снизу. Облака медленно плывут по ветру.

uniform vec4 top_color : source_color = vec4(0.16, 0.42, 0.86, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.72, 0.9, 0.98, 1.0);
uniform vec4 ground_color : source_color = vec4(0.3, 0.45, 0.32, 1.0);
uniform vec4 cloud_color : source_color = vec4(1.0, 0.98, 0.94, 1.0);
uniform vec4 cloud_shadow : source_color = vec4(0.62, 0.7, 0.9, 1.0);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.48;
uniform float cloud_speed = 0.006;
uniform float sun_size : hint_range(0.0, 1.0) = 0.035;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += noise(p) * a;
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	if (h < 0.0) {
		COLOR = mix(horizon_color.rgb * 0.9, ground_color.rgb, smoothstep(0.0, 0.25, -h));
	} else {
		// Градиент чуть «ступенчатый» у горизонта — как акварельная заливка.
		float g = pow(smoothstep(0.0, 0.75, h), 0.7);
		vec3 col = mix(horizon_color.rgb, top_color.rgb, g);
		// Солнце: светлое пятно с мягким ореолом.
		vec3 sun_dir = normalize(LIGHT0_DIRECTION);
		float sd = dot(d, sun_dir);
		col += vec3(1.0, 0.92, 0.75) * (smoothstep(1.0 - sun_size * 0.3, 1.0 - sun_size * 0.25, sd) * 1.6
			+ pow(max(sd, 0.0), 24.0) * 0.35) * float(LIGHT0_ENABLED);
		// Облака на «куполе»: проекция направления на плоскость.
		vec2 uv = d.xz / (h + 0.18) * 0.9 + vec2(TIME * cloud_speed, TIME * cloud_speed * 0.4);
		float n = fbm(uv * 1.6);
		float n_up = fbm(uv * 1.6 + vec2(0.0, -0.08));
		float edge = 1.0 - cloud_cover;
		float c = smoothstep(edge, edge + 0.04, n);
		// Освещённая верхушка vs. тень снизу — две чёткие ступени, как у мультяшных облаков.
		float lit = smoothstep(edge + 0.02, edge + 0.12, n_up);
		vec3 cloud = mix(cloud_shadow.rgb, cloud_color.rgb, lit);
		float fade = smoothstep(0.02, 0.2, h);
		col = mix(col, cloud, c * fade * 0.95);
		COLOR = col;
	}
}
