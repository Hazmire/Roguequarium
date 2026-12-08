// Front-of-tank water layer: refracts everything behind it through the fluid velocity,
// tints by blood / ink / silt absorbance, adds caustics, grime, glass and the waterline.
shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D vel_tex : filter_linear, repeat_disable;
uniform sampler2D dye_tex : filter_linear, repeat_disable;
uniform float daylight : hint_range(0.0, 1.0) = 0.0;
uniform float grime : hint_range(0.0, 1.0) = 0.0;
uniform float flash = 0.0;           // white/red flash on big hits
uniform vec3 flash_color = vec3(1.0, 0.25, 0.2);
uniform float boss_dread = 0.0;
uniform float surface[48];
uniform float surface_y = 4.5;
uniform vec4 tank_rect = vec4(-8.0, -4.5, 16.0, 9.0);

varying vec2 world_xy;

void vertex() {
	world_xy = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xy;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}
float caustic(vec2 p, float t) {
	float c = 0.0;
	vec2 q = p;
	for (int i = 0; i < 3; i++) {
		q += vec2(sin(q.y * 1.7 + t * 0.9 + float(i)), cos(q.x * 1.3 - t * 0.7));
		c += 1.0 / (1.0 + 18.0 * abs(sin(q.x * 1.1) * sin(q.y * 1.1)));
	}
	return c / 3.0;
}

float surface_at(float x) {
	float u = clamp((x - tank_rect.x) / tank_rect.z, 0.0, 1.0) * 47.0;
	int i = int(floor(u));
	return surface_y + mix(surface[i], surface[min(i + 1, 47)], fract(u));
}

void fragment() {
	vec2 fuv = (world_xy - tank_rect.xy) / tank_rect.zw;
	float t = TIME;
	float surf = surface_at(world_xy.x);
	float below = smoothstep(surf + 0.02, surf - 0.02, world_xy.y);

	vec2 vel = texture(vel_tex, fuv).xy;
	vec4 dye = texture(dye_tex, fuv);
	// refraction: fluid motion + a slow ambient wobble
	vec2 wob = vec2(noise(world_xy * 1.3 + t * 0.4), noise(world_xy * 1.3 - t * 0.35)) - 0.5;
	vec2 off = (vel * 0.00018 + wob * 0.004) * below;
	off.y = -off.y;
	vec2 suv = SCREEN_UV + off;
	// a touch of chromatic aberration where the water moves hard
	float ca = clamp(length(vel) * 0.00004, 0.0, 0.004) * below;
	vec3 scene = vec3(texture(screen_tex, suv + vec2(ca, 0.0)).r,
	                  texture(screen_tex, suv).g,
	                  texture(screen_tex, suv - vec2(ca, 0.0)).b);

	// Beer–Lambert absorbance: blood stains red, ink goes near-black, silt browns.
	vec3 absorb = dye.r * vec3(0.18, 1.9, 1.7) + dye.g * vec3(1.9, 1.8, 1.5) + dye.b * vec3(0.45, 0.55, 0.8);
	vec3 col = scene * exp(-absorb * below);
	col += dye.r * vec3(0.06, 0.0, 0.0) * below;   // a little back-scatter keeps blood reading as red

	// water body tint
	vec3 night_tint = vec3(0.82, 0.95, 1.0);
	vec3 day_tint = vec3(0.92, 1.02, 1.0);
	col *= mix(vec3(1.0), mix(night_tint, day_tint, daylight), below);

	// caustic shimmer, strongest near the top
	float depth = clamp((surf - world_xy.y) / 9.0, 0.0, 1.0);
	float c = caustic(world_xy * 0.9 + vel * 0.002, t);
	col += below * pow(c, 3.0) * mix(0.05, 0.12, daylight) * (1.0 - depth * 0.7) * mix(vec3(0.5, 0.9, 0.85), vec3(1.0, 0.95, 0.8), daylight);

	// grime: green murk, floating gunk, algae on the glass
	float g = grime * below;
	col = mix(col, col * vec3(0.55, 0.78, 0.38) + vec3(0.03, 0.06, 0.0), g * 0.85);
	float algae = smoothstep(0.62 - grime * 0.25, 0.68 - grime * 0.25, fbm(world_xy * 0.8 + 3.0)) * grime;
	algae *= 0.4 + 0.6 * smoothstep(0.0, 1.0, abs(fuv.x - 0.5) * 2.0 + (1.0 - fuv.y) * 0.5);
	col = mix(col, vec3(0.16, 0.24, 0.07) * (0.6 + 0.6 * fbm(world_xy * 6.0)), algae * 0.75 * below);

	// the waterline: bright meniscus and a darker underside
	float line = exp(-abs(world_xy.y - surf) * 40.0);
	col += line * mix(vec3(0.45, 0.65, 0.6), vec3(1.0, 0.95, 0.85), daylight) * 0.8;
	col *= 1.0 - 0.25 * exp(-abs(world_xy.y - (surf - 0.12)) * 18.0) * below;

	// glass: soft vertical sheen and edge darkening
	float sheen = smoothstep(0.05, 0.0, abs(fuv.x - 0.18 - 0.03 * fuv.y)) * 0.025 + smoothstep(0.012, 0.0, abs(fuv.x - 0.215 - 0.03 * fuv.y)) * 0.03;
	col += sheen * mix(0.6, 1.0, daylight);
	vec2 e = abs(fuv - 0.5) * 2.0;
	col *= 1.0 - 0.35 * pow(max(e.x, e.y * 1.05), 6.0);

	// boss dread darkens the edges further
	col *= 1.0 - boss_dread * 0.5 * smoothstep(0.3, 1.2, length((fuv - 0.5) * vec2(1.6, 1.0)));

	col = mix(col, flash_color, flash);
	// film grain
	col += (hash(FRAGCOORD.xy + fract(t) * 91.0) - 0.5) * 0.025;
	ALBEDO = col;
	ALPHA = 1.0;   // keeps this in the transparent pass so the screen texture is captured
}
