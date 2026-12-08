// Clear plastic fish bag. Stays in the opaque pass (so the tank water can refract it):
// the see-through middle is dithered away, the creased rim and highlights remain.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform float dissolve : hint_range(0.0, 1.0) = 0.0;
uniform float highlight = 0.0;          // hover glow
uniform float water_line = 0.25;        // object-space y of the water inside
uniform vec3 tint : source_color = vec3(0.85, 0.95, 1.0);

varying vec3 obj;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n = mix(mix(mix(hash(i.xy + i.z), hash(i.xy + vec2(1, 0) + i.z), f.x), mix(hash(i.xy + vec2(0, 1) + i.z), hash(i.xy + vec2(1, 1) + i.z), f.x), f.y),
	              mix(mix(hash(i.xy + i.z + 1.0), hash(i.xy + vec2(1, 0) + i.z + 1.0), f.x), mix(hash(i.xy + vec2(0, 1) + i.z + 1.0), hash(i.xy + vec2(1, 1) + i.z + 1.0), f.x), f.y), f.z);
	return n;
}

void vertex() {
	obj = VERTEX;
	// plastic crinkle and a gentle sway
	VERTEX += NORMAL * (noise(VERTEX * 6.0) - 0.5) * 0.04;
	VERTEX.x += sin(TIME * 1.3 + VERTEX.y * 2.0) * 0.02 * VERTEX.y;
}

void fragment() {
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	float crease = smoothstep(0.55, 0.8, noise(obj * 9.0));
	float vis = clamp(fres * 1.4 + crease * 0.35 + highlight * 0.3, 0.0, 1.0);
	float d = hash(FRAGCOORD.xy);
	if (d > vis * 0.9 + 0.05) discard;
	if (dissolve > 0.0 && noise(obj * 5.0) < dissolve) discard;
	bool wet = obj.y < water_line;
	vec3 c = wet ? tint * vec3(0.75, 0.9, 1.0) : tint;
	ALBEDO = c * 0.6;
	ROUGHNESS = 0.08;
	SPECULAR = 1.0;
	RIM = 1.0;
	RIM_TINT = 0.2;
	EMISSION = vec3(0.6, 0.8, 0.9) * (fres * 0.12 + highlight * 0.25);
}
