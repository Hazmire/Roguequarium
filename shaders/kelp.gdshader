// Swaying kelp ribbons and rocks share this: sway scales with height above the base.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 color_a : source_color = vec3(0.16, 0.42, 0.2);
uniform vec3 color_b : source_color = vec3(0.45, 0.68, 0.26);
uniform float sway = 0.35;
uniform float daylight = 0.0;
uniform float grime = 0.0;
uniform float base_y = -4.5;
uniform float push = 0.0;          // fluid kick, set from script
varying float hgt;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	hgt = max(w.y - base_y, 0.0);
	// taper toward the tip and give the blade a wavy edge
	float up = 1.0 - UV.y;
	VERTEX.x *= (1.0 - up * 0.55) * (0.85 + 0.15 * sin(UV.y * 40.0));
	float s = sin(TIME * 0.9 + w.x * 0.7 + hgt * 0.8) * sway * hgt * 0.25 + push * hgt * 0.2;
	VERTEX.x += s;
	VERTEX.z += cos(TIME * 0.7 + hgt) * sway * 0.08 * hgt;
}

void fragment() {
	vec3 c = mix(color_a, color_b, clamp(hgt / 6.0, 0.0, 1.0));
	// midrib and veins
	c *= 0.8 + 0.25 * smoothstep(0.08, 0.0, abs(UV.x - 0.5)) + 0.08 * sin(UV.y * 90.0 + UV.x * 10.0);
	c = mix(c, vec3(0.1, 0.18, 0.04), grime * 0.4);
	ALBEDO = c * mix(0.8, 1.0, daylight);
	ROUGHNESS = 0.7;
	SSS_STRENGTH = 0.4;
	BACKLIGHT = vec3(0.3, 0.6, 0.15);
	EMISSION = c * 0.06;
}
