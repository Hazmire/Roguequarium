// One shader for every creature: swimming, flutter, tentacles, inflation, jaw,
// wounds and scars, tattered fins, hurt flash, death pallor, grotesque skin for enemies.
shader_type spatial;
render_mode cull_disabled;

uniform int mode = 0;                 // 0 fish, 1 jelly, 2 octopus, 3 skeleton
uniform float phase = 0.0;            // swim phase, advanced by script
uniform float swim_amp = 0.12;
uniform float limp = 0.0;             // 0..1, critical wounds make the swim uneven
uniform float inflate = 0.0;          // puffer
uniform float jaw_open = 0.0;         // piranha
uniform float hurt = 0.0;             // 0..1 flash on hit
uniform vec3 hurt_color : source_color = vec3(1.0, 0.85, 0.8);
uniform float wound_level = 0.0;      // 0..1 (1 - hp fraction)
uniform vec4 wounds[8];               // object-space centre + severity (negative = scar)
uniform float tatter = 0.0;           // fin damage 0..1
uniform float dead = 0.0;
uniform float grotesque = 0.0;        // enemies: translucent veined skin
uniform float glow = 0.0;             // extra emission (casting)
uniform vec3 glow_color : source_color = vec3(1.0, 0.8, 0.3);
uniform float ghost = 0.0;            // placement preview
uniform float daylight = 0.0;

varying vec3 obj;
varying vec4 cust;

float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
	           mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}

void vertex() {
	cust = CUSTOM0;
	obj = VERTEX;
	float s = CUSTOM0.x;
	float v = CUSTOM0.y;
	float part = CUSTOM0.z;
	float alive = 1.0 - dead;

	if (mode == 0) {
		// lateral swim wave, growing toward the tail
		float uneven = 1.0 + limp * 0.8 * sin(phase * 0.37 + 1.3);
		float w = swim_amp * pow(0.15 + s, 2.0) * sin(phase - s * 5.0) * uneven * alive;
		VERTEX.z += w;
		VERTEX.x -= abs(w) * 0.15;
		if (part == 1.0) {
			// fins ripple at their edges
			VERTEX.z += sin(TIME * 7.0 + cust.w * 6.0 + s * 4.0) * 0.05 * v * (0.4 + alive);
			VERTEX.y += sin(TIME * 5.0 + cust.w * 4.0) * 0.025 * v * alive;
		}
		if (part == 0.0 || part == 3.0) {
			// puffer inflation pushes the body out from its axis
			float k = inflate * 0.32 * smoothstep(0.0, 0.25, s) * smoothstep(1.0, 0.7, s);
			VERTEX.yz *= 1.0 + k;
			if (part == 3.0) VERTEX.yz *= 1.0 + inflate * 0.35 * v;
		}
		if (part == 5.0) {
			// jaw hinge near the cheek
			vec2 hinge = vec2(0.3, -0.12);
			float a = -jaw_open * 0.55;
			vec2 d = VERTEX.xy - hinge;
			VERTEX.xy = hinge + vec2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a));
		}
	} else if (mode == 1) {
		// jellyfish: bell pulses, tentacles trail and sway
		float pulse = sin(phase) * 0.5 + 0.5;
		if (part == 6.0 || part == 7.0) {
			VERTEX.xz *= 1.0 - pulse * 0.16 * s;
			VERTEX.y += pulse * 0.05 * s;
		}
		if (part == 4.0) {
			VERTEX.x += sin(phase * 0.8 - s * 4.0 + cust.w) * 0.18 * s;
			VERTEX.z += cos(phase * 0.6 - s * 3.0 + cust.w * 1.7) * 0.12 * s;
			VERTEX.y += pulse * 0.08 * s;
		}
	} else if (mode == 2) {
		// octopus: each tentacle curls on its own rhythm
		if (part == 4.0) {
			float k = cust.w;
			float c = sin(phase * 0.7 + k * 1.3 - s * 3.0);
			VERTEX.x += c * 0.45 * s * s;
			VERTEX.y += cos(phase * 0.5 + k) * 0.3 * s * s + jaw_open * 0.6 * s;
			VERTEX.z += sin(phase * 0.6 + k * 2.1) * 0.25 * s;
		}
		if (part == 0.0 && VERTEX.y > 0.4) {
			VERTEX.xz *= 1.0 + sin(phase * 0.5) * 0.04;   // breathing mantle
		}
	}
}

void fragment() {
	vec3 col = COLOR.rgb;
	float part = cust.z;
	float s = cust.x;
	float v = cust.y;

	// tattered fins: ragged holes and missing edges
	if (part == 1.0 || (mode == 1 && part == 4.0)) {
		float n = noise(vec3(s * 9.0, v * 6.0, cust.w * 7.0)) * 0.7 + noise(obj * 23.0) * 0.3;
		if (v > 1.0 - tatter * 0.75 * n) discard;
		if (tatter > 0.3 && noise(obj * 14.0) > 1.08 - tatter * 0.35 && v > 0.25) discard;
		// translucent-looking fins: lighter toward the edge
		col = mix(col, col * 1.15 + 0.05, v * 0.5);
	}

	// grotesque enemy skin: veins and ribs showing through
	if (grotesque > 0.0 && part == 0.0) {
		float veins = abs(noise(obj * 7.0) - 0.5);
		col = mix(col, vec3(0.35, 0.02, 0.04), grotesque * 0.5 * smoothstep(0.04, 0.0, veins));
		float ribs = smoothstep(0.75, 1.0, sin(s * 48.0)) * smoothstep(0.2, 0.45, s) * smoothstep(0.75, 0.55, s);
		col = mix(col, col * 0.55, grotesque * ribs * 0.6);
		col = mix(col, col + vec3(0.12, 0.08, 0.06), grotesque * noise(obj * 31.0) * 0.4);
	}

	// wounds and scars
	float flesh = 0.0;
	float scar = 0.0;
	float rim = 0.0;
	for (int i = 0; i < 8; i++) {
		vec4 w = wounds[i];
		if (w.w == 0.0) continue;
		vec3 d = obj - w.xyz;
		d.z = 0.0;                       // wounds show on both flanks
		d.x *= 0.55;                     // gashes run along the body
		float sev = abs(w.w);
		float r = 0.05 + sev * 0.11;
		float jag = noise(obj * 26.0 + float(i)) * 0.06;
		float m = smoothstep(r, r * 0.45, length(d) + jag);
		float edge = smoothstep(r * 1.6, r, length(d) + jag) - m;
		if (w.w > 0.0) { flesh = max(flesh, m); rim = max(rim, edge); }
		else scar = max(scar, m * 0.9);
	}
	if (part == 0.0 || part == 6.0) {
		vec3 meat = mix(vec3(0.42, 0.03, 0.03), vec3(0.75, 0.15, 0.12), noise(obj * 40.0));
		col = mix(col, col * vec3(0.55, 0.35, 0.33), rim * 0.8);           // bruised edge, missing scales
		col = mix(col, meat, flesh);
		col = mix(col, vec3(0.92, 0.7, 0.68), scar * 0.65);                // pale pink scar tissue
		// general wear: fading colour and blotches as health drops
		col = mix(col, vec3(dot(col, vec3(0.3, 0.55, 0.15))), wound_level * 0.35);
		col *= 1.0 - wound_level * 0.15 * noise(obj * 9.0);
	}
	// clouded eye at critical health
	if (part == 2.0) {
		col = mix(col, vec3(0.8, 0.82, 0.78), smoothstep(0.7, 0.95, wound_level) * 0.75);
	}

	// death: pale and grey
	col = mix(col, vec3(dot(col, vec3(0.33))) * vec3(0.9, 0.92, 0.85), dead * 0.7);

	ALBEDO = col;
	float friendly_gloss = (part == 2.0) ? 0.05 : 0.38;
	ROUGHNESS = mix(friendly_gloss, 0.6, flesh * 0.5 + dead * 0.5);
	SPECULAR = part == 2.0 ? 0.9 : 0.5;
	SSS_STRENGTH = (part == 1.0 || mode == 1) ? 0.8 : 0.35;
	BACKLIGHT = col * ((part == 1.0) ? 0.6 : 0.2);
	RIM = mix(0.35, 0.6, grotesque);
	RIM_TINT = 0.4;

	vec3 em = vec3(0.0);
	em += hurt * hurt_color * 1.2;
	em += flesh * vec3(0.12, 0.0, 0.0);
	if (part == 7.0) em += COLOR.rgb * 0.9;                                // jelly glow
	if (mode == 1) em += col * 0.18 * (0.5 + 0.5 * sin(TIME * 2.0 + s * 4.0));
	if (part == 2.0 && mode != 3) em += vec3(0.02) * (1.0 - daylight);    // eyes catch the light
	em += glow * glow_color;
	EMISSION = em;
	// placement preview: dithered, stays in the opaque pass so the water can refract it
	if (ghost > 0.0 && hash(vec3(FRAGCOORD.xy, 0.0)) < ghost * 0.55) discard;
}
