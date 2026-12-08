extends RefCounted
## GLSL source for the tank's fluid simulation (stable fluids, Stam/Dobryakov style).
## Kept in a .gd so it ships inside exported builds without import rules.
## Velocity is in cells/second; y grows upwards (row 0 = tank floor).
## Dye channels: r = blood, g = ink, b = silt (all absorbance).

const SOURCE := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0, rgba16f) uniform image2D velA;
layout(set = 0, binding = 1, rgba16f) uniform image2D velB;
layout(set = 0, binding = 2, rgba16f) uniform image2D dyeA;
layout(set = 0, binding = 3, rgba16f) uniform image2D dyeB;
layout(set = 0, binding = 4, rgba16f) uniform image2D pA;   // r = pressure, g = divergence
layout(set = 0, binding = 5, rgba16f) uniform image2D pB;

struct Splat { vec4 a; vec4 b; vec4 c; };   // a = (x, y, radius, _) in cells; b = force; c = dye
layout(set = 0, binding = 6, std430) restrict readonly buffer Splats { Splat s[]; } splats;

layout(push_constant, std430) uniform Params {
	int mode; int nsplat; float dt; float vel_keep;
	float vort; float time; float blood_keep; float ink_keep;
} pc;

ivec2 SIZE;

#define LOAD(img, q) imageLoad(img, clamp(q, ivec2(0), SIZE - 1))
#define BILERP_FN(NAME, IMG) vec4 NAME(vec2 q) { \\
	q = clamp(q, vec2(0.0), vec2(SIZE) - 1.0); \\
	ivec2 i = ivec2(floor(q)); vec2 f = q - vec2(i); \\
	vec4 a = LOAD(IMG, i), b = LOAD(IMG, i + ivec2(1, 0)); \\
	vec4 c = LOAD(IMG, i + ivec2(0, 1)), d = LOAD(IMG, i + ivec2(1, 1)); \\
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y); }
BILERP_FN(bilerp_vel, velA)
BILERP_FN(bilerp_dye, dyeA)

float curl_at(ivec2 q) {
	return 0.5 * ((LOAD(velA, q + ivec2(1, 0)).y - LOAD(velA, q - ivec2(1, 0)).y)
	            - (LOAD(velA, q + ivec2(0, 1)).x - LOAD(velA, q - ivec2(0, 1)).x));
}

void main() {
	SIZE = imageSize(velA);
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (p.x >= SIZE.x || p.y >= SIZE.y) return;
	vec2 pf = vec2(p);

	if (pc.mode == 0) {
		// advect velocity, add forces and vorticity confinement
		vec2 v = LOAD(velA, p).xy;
		vec2 nv = bilerp_vel( pf - pc.dt * v).xy * pc.vel_keep;
		float cl = curl_at(p - ivec2(0, 1)), cr = curl_at(p + ivec2(0, 1));
		float cd = curl_at(p - ivec2(1, 0)), cu = curl_at(p + ivec2(1, 0));
		float cc = curl_at(p);
		vec2 g = vec2(abs(cu) - abs(cd), abs(cr) - abs(cl));
		g /= (length(g) + 1e-4);
		nv += pc.vort * vec2(g.y, -g.x) * cc * pc.dt;
		for (int i = 0; i < pc.nsplat; i++) {
			Splat s = splats.s[i];
			vec2 d = pf - s.a.xy;
			float w = exp(-dot(d, d) / (s.a.z * s.a.z));
			nv += s.b.xy * w;
		}
		// gentle ambient current so the water never sits dead still
		nv += vec2(sin(pf.y * 0.11 + pc.time * 0.3), cos(pf.x * 0.07 - pc.time * 0.21)) * 0.6 * pc.dt;
		imageStore(velB, p, vec4(clamp(nv, vec2(-120.0), vec2(120.0)), 0.0, 1.0));
	} else if (pc.mode == 1) {
		// advect dye with the fresh velocity, add dye splats, fade
		vec2 v = LOAD(velB, p).xy;
		vec4 d = bilerp_dye( pf - pc.dt * v);
		for (int i = 0; i < pc.nsplat; i++) {
			Splat s = splats.s[i];
			vec2 dd = pf - s.a.xy;
			d += s.c * exp(-dot(dd, dd) / (s.a.z * s.a.z * 0.6));
		}
		d.r *= pc.blood_keep; d.g *= pc.ink_keep; d.b *= 0.996; d.a = 1.0;
		imageStore(dyeB, p, clamp(d, vec4(0.0), vec4(2.2)));
	} else if (pc.mode == 2) {
		float div = 0.5 * (LOAD(velB, p + ivec2(1, 0)).x - LOAD(velB, p - ivec2(1, 0)).x
		                 + LOAD(velB, p + ivec2(0, 1)).y - LOAD(velB, p - ivec2(0, 1)).y);
		float pr = LOAD(pA, p).r * 0.8;
		imageStore(pA, p, vec4(pr, div, 0.0, 1.0));
		imageStore(pB, p, vec4(pr, div, 0.0, 1.0));
	} else if (pc.mode == 3 || pc.mode == 4) {
		// Jacobi pressure solve, ping-ponged between pA and pB
		float l, r, b, t, div;
		if (pc.mode == 3) {
			l = LOAD(pA, p - ivec2(1, 0)).r; r = LOAD(pA, p + ivec2(1, 0)).r;
			b = LOAD(pA, p - ivec2(0, 1)).r; t = LOAD(pA, p + ivec2(0, 1)).r; div = LOAD(pA, p).g;
			imageStore(pB, p, vec4((l + r + b + t - div) * 0.25, div, 0.0, 1.0));
		} else {
			l = LOAD(pB, p - ivec2(1, 0)).r; r = LOAD(pB, p + ivec2(1, 0)).r;
			b = LOAD(pB, p - ivec2(0, 1)).r; t = LOAD(pB, p + ivec2(0, 1)).r; div = LOAD(pB, p).g;
			imageStore(pA, p, vec4((l + r + b + t - div) * 0.25, div, 0.0, 1.0));
		}
	} else if (pc.mode == 5) {
		float l = LOAD(pA, p - ivec2(1, 0)).r, r = LOAD(pA, p + ivec2(1, 0)).r;
		float b = LOAD(pA, p - ivec2(0, 1)).r, t = LOAD(pA, p + ivec2(0, 1)).r;
		vec2 v = LOAD(velB, p).xy - 0.5 * vec2(r - l, t - b);
		if (p.x == 0 || p.x == SIZE.x - 1) v.x = 0.0;
		if (p.y == 0 || p.y == SIZE.y - 1) v.y = 0.0;
		imageStore(velA, p, vec4(v, 0.0, 1.0));
	} else if (pc.mode == 6) {
		imageStore(dyeA, p, LOAD(dyeB, p));
	} else if (pc.mode == 7) {
		// clear everything
		imageStore(velA, p, vec4(0.0, 0.0, 0.0, 1.0));
		imageStore(dyeA, p, vec4(0.0, 0.0, 0.0, 1.0));
		imageStore(pA, p, vec4(0.0, 0.0, 0.0, 1.0));
	}
}
"""
