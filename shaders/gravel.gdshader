// Tank floor: displaced pebbles with caustics.
shader_type spatial;

uniform float daylight = 0.0;
uniform float grime = 0.0;
varying vec3 wp;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec2 hash2(vec2 p) { return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453); }
// returns (distance to nearest cell centre, cell id)
vec2 voronoi(vec2 p) {
	vec2 n = floor(p), f = fract(p);
	float md = 8.0; float id = 0.0;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 g = vec2(float(i), float(j));
		vec2 o = hash2(n + g);
		float d = length(g + o - f);
		if (d < md) { md = d; id = hash(n + g); }
	}
	return vec2(md, id);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 v = voronoi(wp.xz * 3.0);
	VERTEX.y += (0.12 - v.x * 0.12) + sin(wp.x * 0.7) * 0.08 + cos(wp.x * 1.9 + wp.z) * 0.04;
}

void fragment() {
	vec2 v = voronoi(wp.xz * 3.0);
	vec3 a = vec3(0.32, 0.26, 0.20), b = vec3(0.55, 0.48, 0.38), c = vec3(0.22, 0.24, 0.26);
	vec3 col = mix(mix(a, b, v.y), c, step(0.7, v.y));
	col *= 0.55 + 0.45 * smoothstep(0.75, 0.15, v.x);
	vec2 q = wp.xz * 1.2;
	float caus = 0.0;
	for (int i = 0; i < 3; i++) {
		q += vec2(sin(q.y * 1.7 + TIME * 0.9 + float(i)), cos(q.x * 1.3 - TIME * 0.7));
		caus += 1.0 / (1.0 + 18.0 * abs(sin(q.x) * sin(q.y)));
	}
	col *= mix(0.35, 1.0, daylight);
	col += pow(caus / 3.0, 3.0) * mix(vec3(0.1, 0.25, 0.22), vec3(0.6, 0.55, 0.4), daylight);
	col = mix(col, vec3(0.12, 0.2, 0.05), grime * 0.6);
	ALBEDO = col;
	ROUGHNESS = 0.9;
}
