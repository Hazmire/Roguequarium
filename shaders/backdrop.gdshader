// Back wall of the tank: deep gradient, distant silhouettes, light shafts.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform float daylight : hint_range(0.0, 1.0) = 0.0;
uniform float grime = 0.0;
uniform float dread = 0.0;
varying vec2 wp;

void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xy; }

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0, a = 0.5; for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.0; a *= 0.5; } return v; }

void fragment() {
	float h = clamp((wp.y + 4.6) / 9.6, 0.0, 1.0);
	vec3 night_lo = vec3(0.008, 0.02, 0.022), night_hi = vec3(0.028, 0.085, 0.08);
	vec3 day_lo = vec3(0.10, 0.30, 0.32), day_hi = vec3(0.45, 0.76, 0.72);
	vec3 col = mix(mix(night_lo, night_hi, h), mix(day_lo, day_hi, h), daylight);

	// distant reef silhouettes (two parallax layers baked flat)
	float ridge1 = -2.2 + 1.6 * fbm(vec2(wp.x * 0.18, 1.0)) + 0.4 * sin(wp.x * 0.5);
	float ridge2 = -3.2 + 1.2 * fbm(vec2(wp.x * 0.35, 7.0));
	vec3 sil = mix(vec3(0.0, 0.015, 0.02), vec3(0.08, 0.22, 0.24), daylight);
	col = mix(col, mix(col, sil, 0.55), smoothstep(0.05, -0.05, wp.y - ridge1));
	col = mix(col, sil, 0.75 * smoothstep(0.05, -0.05, wp.y - ridge2));
	// kelp-like strands far back
	for (int i = 0; i < 6; i++) {
		float x0 = -7.0 + float(i) * 2.7 + sin(float(i) * 3.1) * 0.8;
		float sway = sin(TIME * 0.6 + float(i) + wp.y * 0.6) * 0.25 * h;
		float strand = smoothstep(0.09, 0.02, abs(wp.x - x0 - sway)) * step(wp.y, -0.5 + float(i % 3) * 1.4);
		col = mix(col, sil * 1.2, strand * 0.5);
	}

	// light shafts from the surface
	float shafts = 0.0;
	for (int i = 0; i < 4; i++) {
		float fi = float(i);
		float x = wp.x + wp.y * (0.35 + fi * 0.05) + sin(TIME * 0.15 + fi * 2.0) * 1.5;
		shafts += smoothstep(0.6, 0.0, abs(fract(x * 0.09 + fi * 0.27) - 0.5) * 4.0) * (0.5 + 0.5 * sin(TIME * 0.4 + fi));
	}
	shafts *= h * h;
	col += shafts * mix(vec3(0.012, 0.035, 0.03), vec3(0.16, 0.16, 0.11), daylight);

	col = mix(col, col * vec3(0.6, 0.85, 0.4) + vec3(0.01, 0.03, 0.0), grime * 0.8);
	col *= 1.0 - dread * 0.6;
	ALBEDO = col;
}
