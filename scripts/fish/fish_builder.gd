extends RefCounted
## Procedural meshes for every creature. Models face +X (head), centred on the origin.
## CUSTOM0 per vertex = (s, v, part, extra):
##   s     0 at the head → 1 at the tail (or along a tentacle)
##   v     0 at a fin's base → 1 at its edge (tatter), or 0 for body
##   part  0 body, 1 fin, 2 eye, 3 spine/teeth, 4 tentacle, 5 jaw, 6 bell, 7 sucker/glow
##   extra tentacle index / misc
## Meshes are cached per species.

const PART_BODY := 0.0
const PART_FIN := 1.0
const PART_EYE := 2.0
const PART_SPINE := 3.0
const PART_TENTACLE := 4.0
const PART_JAW := 5.0
const PART_BELL := 6.0
const PART_GLOW := 7.0

static var _cache := {}

## Info about each species' body used for wound placement and bars: length, height.
const DIMS := {
	"pufferguard": Vector2(1.3, 1.1), "bettafly": Vector2(1.3, 0.6), "cleaner_shrimp": Vector2(1.25, 0.45),
	"goldie": Vector2(1.35, 0.85), "piranha": Vector2(1.15, 0.9), "bloom_jelly": Vector2(1.2, 1.1),
	"inkwell": Vector2(2.6, 2.2), "skeleton": Vector2(1.2, 0.7),
}


static func mesh_for(species: String) -> ArrayMesh:
	if _cache.has(species):
		return _cache[species]
	var b := new()
	var m: ArrayMesh
	match species:
		"pufferguard": m = b._puffer()
		"bettafly": m = b._betta()
		"cleaner_shrimp": m = b._shrimp()
		"goldie": m = b._goldie()
		"piranha": m = b._piranha()
		"bloom_jelly": m = b._jelly()
		"inkwell": m = b._octopus()
		"skeleton": m = b._skeleton(1.2, 0.35)
		"skeleton_big": m = b._skeleton(1.4, 0.5)
		_: m = b._goldie()
	_cache[species] = m
	return m


# ── primitives ──────────────────────────────────────────────────────────────────

var st := SurfaceTool.new()


func _begin() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)


func _finish() -> ArrayMesh:
	st.generate_normals()
	return st.commit()


func _v(p: Vector3, c: Color, custom: Color) -> void:
	st.set_color(c)
	st.set_custom(0, custom)
	st.set_uv(Vector2(custom.r, custom.g))
	st.add_vertex(p)


func _tri(a: Array, b: Array, c: Array) -> void:
	_v(a[0], a[1], a[2]); _v(b[0], b[1], b[2]); _v(c[0], c[1], c[2])


func _quad(a: Array, b: Array, c: Array, d: Array) -> void:
	# a-b top edge, d-c bottom edge (a above d)
	_tri(a, b, c); _tri(a, c, d)


## Lathe a body along a spine.
## spine(s) -> Vector2 centre in xy; profile(s) -> Vector3(h, w, yc); color(s, ang) -> Color
func _lathe(spine: Callable, profile: Callable, color: Callable, rings := 30, segs := 22, part := PART_BODY, extra := 0.0) -> void:
	var grid := []
	for i in rings + 1:
		var s := float(i) / rings
		var c: Vector2 = spine.call(s)
		var c2: Vector2 = spine.call(minf(s + 0.01, 1.0))
		var c1: Vector2 = spine.call(maxf(s - 0.01, 0.0))
		var tan := (c2 - c1).normalized()
		var n := Vector2(-tan.y, tan.x)
		if n.y < 0.0:
			n = -n
		var pr: Vector3 = profile.call(s)
		var row := []
		for j in segs + 1:
			var a := TAU * float(j) / segs
			var off := n * (pr.z + pr.x * cos(a))
			var p := Vector3(c.x + off.x, c.y + off.y, pr.y * sin(a))
			row.append([p, color.call(s, a), Color(s, 0.0, part, extra)])
		grid.append(row)
	for i in rings:
		for j in segs:
			_quad(grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j])


## A fin as a ribbon between base points and tip points, subdivided for flutter.
func _fin(base: Array, tips: Array, col_base: Color, col_tip: Color, s_of: Callable, rows := 4) -> void:
	for k in base.size() - 1:
		for r in rows:
			var v0 := float(r) / rows
			var v1 := float(r + 1) / rows
			var p00: Vector3 = base[k].lerp(tips[k], v0)
			var p10: Vector3 = base[k + 1].lerp(tips[k + 1], v0)
			var p01: Vector3 = base[k].lerp(tips[k], v1)
			var p11: Vector3 = base[k + 1].lerp(tips[k + 1], v1)
			var u0 := float(k) / (base.size() - 1)
			var u1 := float(k + 1) / (base.size() - 1)
			_quad(
				[p00, col_base.lerp(col_tip, v0), Color(s_of.call(p00), v0, PART_FIN, u0)],
				[p10, col_base.lerp(col_tip, v0), Color(s_of.call(p10), v0, PART_FIN, u1)],
				[p11, col_base.lerp(col_tip, v1), Color(s_of.call(p11), v1, PART_FIN, u1)],
				[p01, col_base.lerp(col_tip, v1), Color(s_of.call(p01), v1, PART_FIN, u0)])


func _sphere(center: Vector3, r: float, color: Callable, part: float, s: float, segs := 14, rings := 10, scale := Vector3.ONE) -> void:
	var grid := []
	for i in rings + 1:
		var th := PI * float(i) / rings
		var row := []
		for j in segs + 1:
			var ph := TAU * float(j) / segs
			var d := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
			row.append([center + d * r * scale, color.call(d), Color(s, 0.0, part, 0.0)])
		grid.append(row)
	for i in rings:
		for j in segs:
			_quad(grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j])


## Big friendly eyes (both sides). Iris faces outward along ±z.
func _eyes(pos: Vector3, r: float, iris: Color, friendly := true, milky := false) -> void:
	for side in [1.0, -1.0]:
		var c := Vector3(pos.x, pos.y, pos.z * side)
		var ecol := func(d: Vector3) -> Color:
			var toward: float = d.x * 0.25 + d.z * side     # look a little forward
			if milky:
				if toward > 0.86: return Color(0.62, 0.66, 0.6)
				return Color(0.86, 0.88, 0.8)
			if toward > 0.93: return Color(0.02, 0.02, 0.03)
			if toward > (0.72 if friendly else 0.8): return iris
			return Color(0.98, 0.97, 0.94) if friendly else Color(0.85, 0.8, 0.6)
		_sphere(c, r, ecol, PART_EYE, clampf(0.5 - pos.x / 1.4, 0.0, 1.0))


func _cone(base: Vector3, dir: Vector3, length: float, radius: float, col: Color, part: float, s: float, segs := 6) -> void:
	var up := Vector3.UP if absf(dir.normalized().dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var t1 := dir.normalized().cross(up).normalized()
	var t2 := dir.normalized().cross(t1).normalized()
	var tip := base + dir.normalized() * length
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var p0 := base + (t1 * cos(a0) + t2 * sin(a0)) * radius
		var p1 := base + (t1 * cos(a1) + t2 * sin(a1)) * radius
		_tri([p0, col, Color(s, 0, part, 0)], [p1, col, Color(s, 0, part, 0)], [tip, col.lightened(0.3), Color(s, 1, part, 0)])


## A tapered tube along a curve: used for tentacles, legs, antennae, bones.
func _tube(points: Array, r0: float, r1: float, color: Callable, part: float, extra: float, segs := 8) -> void:
	var n := points.size()
	var grid := []
	for i in n:
		var t := float(i) / (n - 1)
		var p: Vector3 = points[i]
		var nxt: Vector3 = points[mini(i + 1, n - 1)]
		var prv: Vector3 = points[maxi(i - 1, 0)]
		var tan := (nxt - prv).normalized()
		var up := Vector3.FORWARD if absf(tan.dot(Vector3.FORWARD)) < 0.9 else Vector3.UP
		var b1 := tan.cross(up).normalized()
		var b2 := tan.cross(b1).normalized()
		var r := lerpf(r0, r1, t)
		var row := []
		for j in segs + 1:
			var a := TAU * j / segs
			var d := b1 * cos(a) + b2 * sin(a)
			row.append([p + d * r, color.call(t, d), Color(t, 0.0, part, extra)])
		grid.append(row)
	for i in n - 1:
		for j in segs:
			_quad(grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j])


static func _straight(L: float) -> Callable:
	return func(s: float) -> Vector2: return Vector2(L * (0.5 - s), 0.0)


static func _s_of(L: float) -> Callable:
	return func(p: Vector3) -> float: return clampf(0.5 - p.x / L, 0.0, 1.0)


# ── species ─────────────────────────────────────────────────────────────────────

func _puffer() -> ArrayMesh:
	_begin()
	var L := 1.3
	var body := Color("#F5C84A")
	var belly := Color("#FFF1C2")
	var spot := Color("#B97A2A")
	var blush := Color("#FF9A8A")
	var prof := func(s: float) -> Vector3:
		var r := 0.52 * pow(sin(PI * clampf(s * 0.92 + 0.04, 0.0, 1.0)), 0.62)
		r *= 1.0 - smoothstep(0.82, 1.0, s) * 0.55
		return Vector3(r, r * 0.94, 0.03)
	var colf := func(s: float, a: float) -> Color:
		var c := body.lerp(belly, smoothstep(-0.1, -0.6, cos(a)))
		var dots := sin(s * 41.0) * sin(a * 9.0)
		if dots > 0.82 and cos(a) > -0.2: c = c.lerp(spot, 0.75)
		if s < 0.3 and absf(sin(a)) > 0.7 and cos(a) < 0.1 and cos(a) > -0.55: c = c.lerp(blush, 0.55 * (1.0 - s / 0.3))
		return c
	_lathe(_straight(L), prof, colf, 34, 24)
	# soft spines (grow when inflated)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 46:
		var s := rng.randf_range(0.18, 0.8)
		var a := rng.randf_range(0.0, TAU)
		var r := 0.52 * pow(sin(PI * s), 0.62)
		var dir := Vector3(0, cos(a), sin(a))
		var base := Vector3(L * (0.5 - s), 0.03 + cos(a) * r * 0.97, sin(a) * r * 0.92)
		_cone(base, dir + Vector3(-0.3, 0, 0), 0.11, 0.035, Color("#E0A63A"), PART_SPINE, s)
	_eyes(Vector3(0.42, 0.17, 0.25), 0.15, Color("#2a6a8a"))
	var so := _s_of(L)
	# tail fan
	_fin([Vector3(-0.58, 0.1, 0), Vector3(-0.6, 0.0, 0), Vector3(-0.58, -0.08, 0)],
		[Vector3(-0.95, 0.32, 0), Vector3(-1.0, 0.0, 0), Vector3(-0.92, -0.28, 0)], Color("#F0A93A"), Color("#FFD88A"), so)
	# dorsal + anal nubs
	_fin([Vector3(-0.2, 0.45, 0), Vector3(-0.38, 0.36, 0)], [Vector3(-0.38, 0.68, 0), Vector3(-0.52, 0.5, 0)], Color("#F0A93A"), Color("#FFE2A0"), so)
	_fin([Vector3(-0.2, -0.4, 0), Vector3(-0.38, -0.32, 0)], [Vector3(-0.38, -0.6, 0), Vector3(-0.52, -0.45, 0)], Color("#F0A93A"), Color("#FFE2A0"), so)
	# pectorals
	for side in [1.0, -1.0]:
		_fin([Vector3(0.12, 0.0, 0.42 * side), Vector3(0.0, -0.06, 0.44 * side)],
			[Vector3(-0.1, 0.12, 0.7 * side), Vector3(-0.22, -0.1, 0.66 * side)], Color("#F0A93A"), Color("#FFE2A0"), so, 3)
	return _finish()


func _betta() -> ArrayMesh:
	_begin()
	var L := 1.2
	var body := Color("#FF6F7D")
	var belly := Color("#FFD3D8")
	var fin_a := Color("#FF7FA8")
	var fin_b := Color("#7ED6E0")
	var prof := func(s: float) -> Vector3:
		var h := 0.2 * pow(sin(PI * clampf(s * 0.95 + 0.03, 0.0, 1.0)), 0.7)
		return Vector3(h, h * 0.62, 0.0)
	var colf := func(s: float, a: float) -> Color:
		var c := body.lerp(belly, smoothstep(-0.2, -0.8, cos(a)))
		c = c.lerp(Color("#C93A70"), 0.25 * smoothstep(0.4, 1.0, s))
		if sin(s * 60.0 + a * 3.0) > 0.85: c = c.lightened(0.18)    # scale glints
		return c
	_lathe(_straight(L), prof, colf)
	_eyes(Vector3(0.44, 0.05, 0.1), 0.08, Color("#1c3a4a"))
	var so := _s_of(L)
	# huge veil tail
	var base := []
	var tips := []
	for i in 9:
		var t := float(i) / 8.0
		base.append(Vector3(-0.58, lerpf(0.08, -0.08, t), 0))
		var ang := lerpf(1.05, -1.15, t)
		var len := 0.95 + 0.15 * sin(t * PI)
		tips.append(Vector3(-0.58 - cos(ang) * len, sin(ang) * len - 0.1, 0))
	_fin(base, tips, fin_a, fin_b, so, 6)
	# tall dorsal veil
	_fin([Vector3(0.05, 0.18, 0), Vector3(-0.15, 0.17, 0), Vector3(-0.35, 0.13, 0), Vector3(-0.55, 0.07, 0)],
		[Vector3(-0.15, 0.62, 0), Vector3(-0.42, 0.72, 0), Vector3(-0.68, 0.62, 0), Vector3(-0.85, 0.38, 0)], fin_a, fin_b, so, 5)
	# long anal veil
	_fin([Vector3(0.15, -0.17, 0), Vector3(-0.1, -0.17, 0), Vector3(-0.35, -0.13, 0), Vector3(-0.55, -0.07, 0)],
		[Vector3(0.0, -0.62, 0), Vector3(-0.35, -0.8, 0), Vector3(-0.65, -0.72, 0), Vector3(-0.85, -0.45, 0)], fin_a, fin_b, so, 5)
	for side in [1.0, -1.0]:
		_fin([Vector3(0.28, -0.05, 0.12 * side), Vector3(0.24, -0.1, 0.12 * side)],
			[Vector3(0.12, -0.22, 0.32 * side), Vector3(0.05, -0.3, 0.26 * side)], fin_a, fin_b, so, 3)
	return _finish()


func _shrimp() -> ArrayMesh:
	_begin()
	var red := Color("#E8473C")
	var white := Color("#FFF8F0")
	# curled spine: head at +x, tail curling down
	var spine := func(s: float) -> Vector2:
		var a := lerpf(0.15, -1.35, pow(s, 1.4))
		return Vector2(0.55 - s * 1.05 + 0.0, 0.0) + Vector2(0, -pow(s, 2.2) * 0.45) + Vector2(sin(a) * 0.02, 0)
	var prof := func(s: float) -> Vector3:
		var h := 0.16 * pow(sin(PI * clampf(s * 0.85 + 0.12, 0.0, 1.0)), 0.6)
		h *= 1.0 + 0.08 * sin(s * 60.0)   # segment ridges
		return Vector3(h, h * 0.75, 0.0)
	var colf := func(s: float, a: float) -> Color:
		var stripe := absf(sin(s * PI * 6.0)) > 0.86
		var c := white if stripe else red
		if cos(a) < -0.6: c = c.lerp(Color("#FFD0C0"), 0.5)
		if cos(a) > 0.75 and s < 0.95: c = white   # the cleaner's white back stripe
		return c
	_lathe(spine, prof, colf, 36, 16)
	var so := func(p: Vector3) -> float: return clampf(0.5 - p.x / 1.1, 0.0, 1.0)
	# tail fan
	var tail: Vector2 = spine.call(1.0)
	_fin([Vector3(tail.x, tail.y + 0.03, 0), Vector3(tail.x, tail.y - 0.03, 0)],
		[Vector3(tail.x - 0.32, tail.y - 0.25, 0), Vector3(tail.x - 0.05, tail.y - 0.38, 0)], red, white, so, 3)
	# legs (swimmerets) flutter as fins
	for i in 6:
		var s := 0.2 + i * 0.1
		var c: Vector2 = spine.call(s)
		for side in [1.0, -1.0]:
			var lc := func(t: float, d: Vector3) -> Color: return red.lerp(white, t)
			_tube([Vector3(c.x, c.y - 0.1, 0.06 * side), Vector3(c.x + 0.04, c.y - 0.26, 0.1 * side), Vector3(c.x + 0.1, c.y - 0.36, 0.12 * side)],
				0.014, 0.006, lc, PART_FIN, 0.0, 4)
	# long white antennae
	for side in [1.0, -1.0]:
		var pts := []
		for k in 9:
			var t := k / 8.0
			pts.append(Vector3(0.6 + t * 1.0, 0.06 + t * 0.55 + sin(t * 3.0) * 0.1, (0.04 + t * 0.25) * side))
		var ac := func(t: float, d: Vector3) -> Color: return white
		_tube(pts, 0.012, 0.004, ac, PART_FIN, 0.0, 4)
	# rostrum and eyes on stalks
	_cone(Vector3(0.6, 0.06, 0), Vector3(1, 0.25, 0), 0.25, 0.03, red, PART_BODY, 0.0)
	for side in [1.0, -1.0]:
		var sc := func(t: float, d: Vector3) -> Color: return red
		_tube([Vector3(0.52, 0.08, 0.05 * side), Vector3(0.56, 0.14, 0.12 * side)], 0.02, 0.018, sc, PART_BODY, 0.0, 4)
	_eyes(Vector3(0.57, 0.16, 0.14), 0.055, Color("#101010"))
	return _finish()


func _goldie() -> ArrayMesh:
	_begin()
	var L := 1.15
	var body := Color("#FF8C1A")
	var belly := Color("#FFE0A0")
	var prof := func(s: float) -> Vector3:
		var h := 0.4 * pow(sin(PI * clampf(s * 0.9 + 0.06, 0.0, 1.0)), 0.55)
		h *= 1.0 - smoothstep(0.75, 1.0, s) * 0.45
		return Vector3(h, h * 0.72, 0.02)
	var colf := func(s: float, a: float) -> Color:
		var c := body.lerp(belly, smoothstep(0.0, -0.75, cos(a)))
		var sc := sin(s * 34.0 + cos(a) * 6.0) * sin(a * 11.0)
		if sc > 0.6: c = c.lightened(0.15)
		if s > 0.15 and s < 0.25: c = c.lerp(Color("#FF8A2A"), 0.3)
		return c
	_lathe(_straight(L), prof, colf)
	_eyes(Vector3(0.38, 0.12, 0.2), 0.1, Color("#3a2a10"))
	var so := _s_of(L)
	var fin_a := Color("#FF9A30")
	var fin_b := Color("#FFE6B8")
	# double fan tail
	for zoff in [0.1, -0.1]:
		var base := []
		var tips := []
		for i in 7:
			var t := float(i) / 6.0
			base.append(Vector3(-0.52, lerpf(0.08, -0.06, t), zoff * 0.3))
			var ang := lerpf(0.9, -0.95, t)
			var len := 0.7 + 0.18 * sin(t * PI * 2.0)
			tips.append(Vector3(-0.52 - cos(ang) * len, sin(ang) * len, zoff * 2.2))
		_fin(base, tips, fin_a, fin_b, so, 5)
	_fin([Vector3(0.15, 0.37, 0), Vector3(-0.1, 0.36, 0), Vector3(-0.35, 0.22, 0)],
		[Vector3(-0.05, 0.68, 0), Vector3(-0.32, 0.62, 0), Vector3(-0.55, 0.35, 0)], fin_a, fin_b, so)
	for side in [1.0, -1.0]:
		_fin([Vector3(0.2, -0.12, 0.26 * side), Vector3(0.1, -0.18, 0.26 * side)],
			[Vector3(0.0, -0.3, 0.5 * side), Vector3(-0.1, -0.36, 0.42 * side)], fin_a, fin_b, so, 3)
	return _finish()


func _piranha() -> ArrayMesh:
	_begin()
	var L := 1.15
	var top := Color("#2f3438")
	var side := Color("#8a8f88")
	var belly := Color("#9b2a2a")
	var prof := func(s: float) -> Vector3:
		var h := 0.42 * pow(sin(PI * clampf(s * 0.92 + 0.05, 0.0, 1.0)), 0.5)
		h *= 1.0 - smoothstep(0.72, 1.0, s) * 0.62
		var yc := 0.06 * (1.0 - s) - 0.02
		return Vector3(h, h * 0.5, yc)
	var colf := func(s: float, a: float) -> Color:
		var c := top.lerp(side, smoothstep(0.7, 0.0, cos(a)))
		c = c.lerp(belly, smoothstep(-0.25, -0.75, cos(a)) * smoothstep(0.75, 0.2, s))
		if sin(s * 50.0 + a * 4.0) > 0.92: c = c.lightened(0.25)  # sparkle scales
		return c
	_lathe(_straight(L), prof, colf, 30, 22)
	# underbite jaw with needle teeth
	var jaw_col := Color("#3a2e2c")
	var jspine := func(s: float) -> Vector2: return Vector2(0.62 - s * 0.32, -0.16 - s * 0.03)
	var jprof := func(s: float) -> Vector3: return Vector3(0.07 * sin(PI * clampf(s + 0.15, 0.0, 1.0)), 0.13, 0.0)
	var jcol := func(s: float, a: float) -> Color: return jaw_col.lerp(belly, 0.3)
	_lathe(jspine, jprof, jcol, 8, 12, PART_JAW)
	for i in 7:
		var x := 0.6 - i * 0.045
		for zs in [1.0, -1.0]:
			_cone(Vector3(x, -0.1, 0.1 * zs * (1.0 - i * 0.08)), Vector3(0.1, 1.0, 0), 0.09 - i * 0.004, 0.018, Color("#eee8d8"), PART_JAW, 0.0, 4)
			_cone(Vector3(x - 0.02, 0.0, 0.1 * zs * (1.0 - i * 0.08)), Vector3(0.1, -1.0, 0), 0.06, 0.015, Color("#e4dcc8"), PART_SPINE, 0.0, 4)
	_eyes(Vector3(0.38, 0.12, 0.16), 0.085, Color("#7a1a10"), false, true)
	var so := _s_of(L)
	var fin_a := Color("#2a2624")
	var fin_b := Color("#5a1810")
	_fin([Vector3(-0.5, 0.06, 0), Vector3(-0.52, 0.0, 0), Vector3(-0.5, -0.06, 0)],
		[Vector3(-0.85, 0.38, 0), Vector3(-0.72, 0.0, 0), Vector3(-0.85, -0.36, 0)], fin_a, fin_b, so)
	_fin([Vector3(0.0, 0.42, 0), Vector3(-0.2, 0.36, 0), Vector3(-0.35, 0.2, 0)],
		[Vector3(-0.15, 0.66, 0), Vector3(-0.36, 0.55, 0), Vector3(-0.48, 0.3, 0)], fin_a, fin_b, so)
	_fin([Vector3(-0.05, -0.36, 0), Vector3(-0.35, -0.2, 0)], [Vector3(-0.22, -0.55, 0), Vector3(-0.5, -0.32, 0)], fin_a, fin_b, so)
	return _finish()


func _jelly() -> ArrayMesh:
	_begin()
	var bell := Color("#C9A3D9")
	var inner := Color("#FF8FB8")
	# dome bell: lathe around the vertical axis, expressed via _sphere-like rings
	var rings := 12
	var segs := 24
	var grid := []
	for i in rings + 1:
		var t := float(i) / rings
		var th := t * PI * 0.55
		var row := []
		for j in segs + 1:
			var ph := TAU * j / segs
			var ruff := 1.0 + 0.06 * sin(ph * 8.0) * t * t
			var r := sin(th) * 0.6 * ruff
			var p := Vector3(cos(ph) * r, cos(th) * 0.5 - 0.1, sin(ph) * r)
			var c := bell.lerp(inner, smoothstep(0.3, 0.0, t) * 0.6)
			if absf(sin(ph * 4.0)) > 0.96: c = c.lightened(0.25)   # radial canals
			row.append([p, c, Color(t, 0.0, PART_BELL, 0.0)])
		grid.append(row)
	for i in rings:
		for j in segs:
			_quad(grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j])
	# glowing gonads
	for k in 4:
		var a := TAU * k / 4.0 + 0.4
		var gcol := func(d: Vector3) -> Color: return Color("#FF6FAF")
		_sphere(Vector3(cos(a) * 0.2, 0.15, sin(a) * 0.2), 0.08, gcol, PART_GLOW, 0.2, 8, 6)
	# frilly oral arms and long tentacles
	for k in 12:
		var a := TAU * k / 12.0
		var long := k % 3 != 0
		var length := 2.0 if long else 1.1
		var pts := []
		for i in 12:
			var t := i / 11.0
			var rr := (0.5 if long else 0.18) * (1.0 - t * 0.3)
			pts.append(Vector3(cos(a) * rr, -0.15 - t * length, sin(a) * rr))
		var tc := func(t: float, d: Vector3) -> Color: return bell.lerp(Color("#F0D0FF"), t)
		_tube(pts, 0.03 if long else 0.07, 0.008, tc, PART_TENTACLE, float(k), 5)
	return _finish()


func _octopus() -> ArrayMesh:
	_begin()
	var skin := Color("#5a2a4a")
	var light := Color("#a85a6a")
	var mottle := Color("#2e1226")
	# mantle tilted up and back
	var mspine := func(s: float) -> Vector2: return Vector2(-0.2 - s * 0.9, 0.5 + s * 1.1)
	var mprof := func(s: float) -> Vector3:
		var r := 0.85 * pow(sin(PI * clampf(s * 0.9 + 0.1, 0.0, 1.0)), 0.6)
		return Vector3(r, r * 0.9, 0.0)
	var mcol := func(s: float, a: float) -> Color:
		var n := sin(s * 23.0 + a * 5.0) * cos(a * 7.0 - s * 11.0)
		var c := skin.lerp(light, smoothstep(-0.2, -0.8, cos(a)) * 0.6)
		if n > 0.55: c = c.lerp(mottle, 0.7)
		return c
	_lathe(mspine, mprof, mcol, 26, 22)
	# head/bulb where tentacles meet
	var bulb := func(d: Vector3) -> Color: return skin.lerp(light, smoothstep(0.0, -0.7, d.y) * 0.5)
	_sphere(Vector3(0.1, -0.05, 0), 0.62, bulb, PART_BODY, 0.0, 18, 12, Vector3(1.1, 0.8, 0.95))
	# eyes: goat-like slit, yellow
	for side in [1.0, -1.0]:
		var c := Vector3(0.45, 0.22, 0.42 * side)
		var ecol := func(d: Vector3) -> Color:
			var f: float = d.z * side
			if f > 0.88 and absf(d.y) < 0.18: return Color(0.02, 0.0, 0.0)
			if f > 0.6: return Color("#d9a441")
			return light
		_sphere(c, 0.2, ecol, PART_EYE, 0.0, 14, 10)
	# eight tentacles, sucker-dotted underside; animated in the shader by index
	for k in 8:
		var a := TAU * k / 8.0
		var pts := []
		for i in 18:
			var t := i / 17.0
			var spread := 0.35 + t * 1.8
			var x := 0.15 + cos(a) * spread * 0.6 + t * 0.9
			var y := -0.35 - t * 1.6 + sin(t * 3.0 + k) * 0.25
			var z := sin(a) * spread * 0.55
			pts.append(Vector3(x, y, z))
		var tcol := func(t: float, d: Vector3) -> Color:
			var under := d.y < -0.3
			var c := skin.lerp(light, 0.3 if under else 0.0)
			if under and sin(t * 70.0) > 0.4: c = Color("#e8c8c0")
			return c
		_tube(pts, 0.2, 0.02, tcol, PART_TENTACLE, float(k), 10)
	return _finish()


func _skeleton(L: float, H: float) -> ArrayMesh:
	_begin()
	var bone := Color("#E8DCC0")
	var dark := Color("#9a8a70")
	var bcol := func(t: float, d: Vector3) -> Color: return bone.lerp(dark, 0.3 * (1.0 - d.y))
	# skull
	var skull := func(d: Vector3) -> Color:
		if absf(d.z) > 0.55 and d.y > 0.0 and d.x > 0.0: return Color(0.05, 0.04, 0.03)    # eye socket
		return bone
	_sphere(Vector3(L * 0.38, 0.0, 0), H * 0.55, skull, PART_BODY, 0.0, 12, 8, Vector3(1.25, 0.9, 0.75))
	# jaw
	_tube([Vector3(L * 0.5, -0.12, 0), Vector3(L * 0.62, -0.08, 0)], 0.04, 0.02, bcol, PART_BODY, 0.0, 6)
	# spine
	var pts := []
	for i in 12:
		var t := i / 11.0
		pts.append(Vector3(L * (0.25 - t * 0.75), sin(t * 3.0) * 0.03, 0))
	_tube(pts, 0.035, 0.015, bcol, PART_BODY, 0.0, 6)
	# ribs
	for i in 7:
		var x := L * (0.15 - i * 0.075)
		var h := H * (1.0 - i * 0.09)
		for side in [1.0, -1.0]:
			_tube([Vector3(x, 0, 0), Vector3(x - 0.04, -h * 0.5, 0.18 * side * h / H), Vector3(x - 0.09, -h, 0.08 * side)], 0.018, 0.008, bcol, PART_BODY, 0.0, 4)
		_tube([Vector3(x, 0, 0), Vector3(x - 0.06, h * 0.45, 0)], 0.014, 0.006, bcol, PART_BODY, 0.0, 4)
	# tail bones
	for k in 5:
		var a := lerpf(0.7, -0.7, k / 4.0)
		var b := Vector3(-L * 0.5, 0, 0)
		_tube([b, b + Vector3(-cos(a), sin(a), 0) * 0.32], 0.012, 0.004, bcol, PART_BODY, 0.0, 4)
	return _finish()
