extends Node3D
## The tank stage: camera rig, lighting, water layers, decor, bubbles, the surrounding room,
## and presentation helpers (shake, flash, splash, blood). Holds no gameplay rules.

const FluidSim := preload("res://scripts/tank/fluid_sim.gd")

const TANK := Rect2(-8.0, -4.5, 16.0, 9.0)
const DEPTH := 3.2
const CAM_HOME := Vector3(0, 0.55, 17.4)
const CAM_MENU := Vector3(0.6, 2.4, 46.0)

var fluid: FluidSim
var camera: Camera3D
var env: Environment
var sun: DirectionalLight3D
var rim_light: OmniLight3D
var lamp: OmniLight3D
var overlay_mat: ShaderMaterial
var backdrop_mat: ShaderMaterial
var gravel_mat: ShaderMaterial
var kelp_mats: Array[ShaderMaterial] = []
var bubbles: GPUParticles3D
var burst: GPUParticles3D
var droplets: GPUParticles3D
var spray: GPUParticles3D

var daylight := 0.0
var grime := 0.0
var dread := 0.0
var cam_base := CAM_HOME
var cam_look := Vector3(0, 0.35, 0)
var _trauma := 0.0
var _flash := 0.0
var _flash_color := Color(1, 0.25, 0.2)
var _surf_h := PackedFloat32Array()
var _surf_v := PackedFloat32Array()
var _surf_acc := 0.0


func _ready() -> void:
	fluid = FluidSim.new()
	add_child(fluid)
	_surf_h.resize(48)
	_surf_v.resize(48)
	_build_environment()
	_build_room()
	_build_tank()
	_build_particles()
	set_daylight(0.0)


func _process(delta: float) -> void:
	# camera shake (trauma²) around the current base position
	_trauma = maxf(_trauma - delta * 1.6, 0.0)
	var s := _trauma * _trauma
	var t := Time.get_ticks_msec() * 0.001
	camera.position = cam_base + Vector3(sin(t * 37.0), cos(t * 31.0), 0) * 0.35 * s
	camera.look_at(cam_look + Vector3(sin(t * 23.0), 0, 0) * 0.05 * s)
	camera.rotation.z += sin(t * 29.0) * 0.012 * s

	_flash = maxf(_flash - delta * 5.0, 0.0)
	overlay_mat.set_shader_parameter("flash", _flash * 0.35)
	overlay_mat.set_shader_parameter("flash_color", _flash_color)

	# waterline springs, fixed substeps so slow frames can't blow them up
	_surf_acc = minf(_surf_acc + delta, 0.1)
	while _surf_acc >= 1.0 / 120.0:
		_surf_acc -= 1.0 / 120.0
		var h := 1.0 / 120.0
		for i in 48:
			var left := _surf_h[maxi(i - 1, 0)]
			var right := _surf_h[mini(i + 1, 47)]
			_surf_v[i] += (-_surf_h[i] * 40.0 + (left + right - 2.0 * _surf_h[i]) * 160.0) * h
			_surf_v[i] *= 0.988
		for i in 48:
			_surf_h[i] = clampf(_surf_h[i] + _surf_v[i] * h, -0.4, 0.4)
	overlay_mat.set_shader_parameter("surface", _surf_h)


# ── presentation helpers ───────────────────────────────────────────────────────

func _exit_tree() -> void:
	# release fluid textures before the fluid node frees its GPU images
	overlay_mat.set_shader_parameter("vel_tex", null)
	overlay_mat.set_shader_parameter("dye_tex", null)


func shake(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func flash(amount: float, col := Color(1, 0.25, 0.2)) -> void:
	_flash = maxf(_flash, amount)
	_flash_color = col


func splash_surface(x: float, amount: float) -> void:
	var i := clampi(int((x - TANK.position.x) / TANK.size.x * 47.0), 0, 47)
	_surf_v[i] -= clampf(amount, 0.0, 3.0)


func stir(pos: Vector2, vel: Vector2, radius := 0.6) -> void:
	fluid.splat(pos, vel, radius)


## A wound: a cloud of blood into the water, droplets, bubbles.
func bleed(pos: Vector2, amount: float, dir := Vector2.ZERO) -> void:
	fluid.blood(pos, amount, dir)
	var n := int(4 + amount * 10)
	for i in n:
		var v := Vector3(dir.x * 1.5 + randf_range(-1.2, 1.2), dir.y * 1.5 + randf_range(-0.6, 1.4), randf_range(-0.6, 0.6))
		_emit(droplets, Vector3(pos.x, pos.y, 0.4), v * (0.8 + amount))
	for i in int(2 + amount * 4):
		_emit(burst, Vector3(pos.x + randf_range(-0.2, 0.2), pos.y, 0.3), Vector3(randf_range(-0.4, 0.4), randf_range(0.6, 1.6), 0))


## Something lands in the water: spray above, a wave on the surface, a downward push, bubbles.
func splash(x: float, strength: float) -> void:
	var top := TANK.end.y
	splash_surface(x, 2.5 * strength)
	for i in int(24 * strength):
		var v := Vector3(randf_range(-2.0, 2.0), randf_range(3.0, 7.0) * strength, randf_range(-1.0, 1.5))
		_emit(spray, Vector3(x + randf_range(-0.4, 0.4), top + 0.05, randf_range(-0.3, 0.6)), v)
	for k in 5:
		fluid.splat(Vector2(x + randf_range(-0.6, 0.6), top - 0.4), Vector2(randf_range(-3.0, 3.0), -18.0 * strength), 0.9)
	bubbles_at(Vector2(x, top - 0.8), int(16 * strength))
	shake(0.15 * strength)


func bubbles_at(pos: Vector2, n: int) -> void:
	for i in n:
		_emit(burst, Vector3(pos.x + randf_range(-0.3, 0.3), pos.y + randf_range(-0.2, 0.2), randf_range(-0.3, 0.6)),
			Vector3(randf_range(-0.3, 0.3), randf_range(0.8, 2.0), 0))


func _emit(p: GPUParticles3D, pos: Vector3, vel: Vector3) -> void:
	p.emit_particle(Transform3D(Basis(), pos), vel, Color.WHITE, Color.WHITE,
		GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)


func set_daylight(v: float) -> void:
	daylight = v
	for m in [overlay_mat, backdrop_mat, gravel_mat]:
		m.set_shader_parameter("daylight", v)
	for m in kelp_mats:
		m.set_shader_parameter("daylight", v)
	sun.light_color = Color("#7fb8b0").lerp(Color("#fff1d0"), v)
	sun.light_energy = lerpf(0.9, 2.2, v)
	rim_light.light_energy = lerpf(2.2, 0.0, v)
	env.ambient_light_color = Color("#2a5c56").lerp(Color("#bfe3dc"), v)
	env.ambient_light_energy = lerpf(0.55, 0.9, v)
	env.adjustment_saturation = lerpf(0.85, 1.12, v)
	env.adjustment_contrast = lerpf(1.12, 1.0, v)


func set_grime(v: float) -> void:
	grime = clampf(v, 0.0, 1.0)
	for m in [overlay_mat, backdrop_mat, gravel_mat]:
		m.set_shader_parameter("grime", grime)
	for m in kelp_mats:
		m.set_shader_parameter("grime", grime)


func set_dread(v: float) -> void:
	dread = v
	overlay_mat.set_shader_parameter("boss_dread", v)
	backdrop_mat.set_shader_parameter("dread", v)


## Smoothly move the camera (used by the menu zoom-to-glass).
func move_camera(to: Vector3, look: Vector3, time: float, trans := Tween.TRANS_CUBIC) -> Tween:
	var tw := create_tween().set_parallel(true).set_trans(trans).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(self, "cam_base", to, time)
	tw.tween_property(self, "cam_look", look, time)
	return tw


func world_from_screen(screen: Vector2, z := 0.0) -> Vector3:
	var from := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	var t := (z - from.z) / dir.z
	return from + dir * t


func screen_from_world(p: Vector3) -> Vector2:
	return camera.unproject_position(p)


# ── construction ───────────────────────────────────────────────────────────────

func _build_environment() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#050404")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.ssao_enabled = true
	env.ssao_radius = 0.8
	we.environment = env
	add_child(we)

	camera = Camera3D.new()
	camera.fov = 34.0
	camera.position = CAM_HOME
	camera.far = 200.0
	add_child(camera)
	camera.current = true

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-72, -18, 0)
	sun.shadow_enabled = true
	sun.light_cull_mask = 1
	sun.shadow_blur = 2.0
	add_child(sun)

	rim_light = OmniLight3D.new()
	rim_light.position = Vector3(5.5, 3.0, -1.0)
	rim_light.omni_range = 12.0
	rim_light.light_color = Color("#5fb3a1")
	add_child(rim_light)
	var red := OmniLight3D.new()
	red.position = Vector3(-6.0, -3.5, 2.5)
	red.omni_range = 8.0
	red.light_color = Color("#a3201b")
	red.light_energy = 0.6
	add_child(red)


func _build_room() -> void:
	# A dark room: wall, table, lamp. Seen from the menu camera; mostly off-screen in play.
	var wall := _box(Vector3(90, 50, 1), Color("#141010"), Vector3(0, 8, -9))
	(wall.material_override as StandardMaterial3D).roughness = 1.0
	_box(Vector3(30, 0.8, 9), Color("#3a2618"), Vector3(0, -5.6, -1.0))   # table top
	_box(Vector3(1.0, 14, 1.0), Color("#24170f"), Vector3(-13, -12.6, 2.0))
	_box(Vector3(1.0, 14, 1.0), Color("#24170f"), Vector3(13, -12.6, 2.0))
	_box(Vector3(90, 1, 40), Color("#0d0a09"), Vector3(0, -19.5, 5.0))   # floor
	# iron frame around the glass
	var iron := Color("#2b2622")
	_box(Vector3(16.8, 0.35, DEPTH + 0.4), iron, Vector3(0, -4.75, 0))
	_box(Vector3(16.8, 0.25, DEPTH + 0.4), iron, Vector3(0, 5.35, 0))
	for x in [-8.25, 8.25]:
		_box(Vector3(0.35, 10.3, 0.35), iron, Vector3(x, 0.3, DEPTH * 0.5))
		_box(Vector3(0.35, 10.3, 0.35), iron, Vector3(x, 0.3, -DEPTH * 0.5))
	var brass := _box(Vector3(16.9, 0.08, 0.1), Color("#b08a4a"), Vector3(0, 5.2, DEPTH * 0.5 + 0.2))
	(brass.material_override as StandardMaterial3D).metallic = 0.9
	# a lamp hanging over the tank
	lamp = OmniLight3D.new()
	lamp.position = Vector3(0, 9.5, 3.0)
	lamp.omni_range = 22.0
	lamp.light_color = Color("#ffcf8a")
	lamp.light_energy = 1.2
	add_child(lamp)


func _build_tank() -> void:
	backdrop_mat = _shader_mat("res://shaders/backdrop.gdshader")
	var back := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(16.5, 10.2)
	back.mesh = q
	back.material_override = backdrop_mat
	back.position = Vector3(0, 0.45, -DEPTH * 0.5)
	add_child(back)
	# side walls of water so close-up views never see past the glass
	for sx in [-1.0, 1.0]:
		var side := MeshInstance3D.new()
		var sq := QuadMesh.new()
		sq.size = Vector2(DEPTH, 10.2)
		side.mesh = sq
		side.material_override = backdrop_mat
		side.position = Vector3(8.2 * sx, 0.45, 0.0)
		side.rotation.y = PI / 2.0
		add_child(side)

	gravel_mat = _shader_mat("res://shaders/gravel.gdshader")
	var gravel := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(17.0, DEPTH)
	pm.subdivide_width = 160
	pm.subdivide_depth = 32
	gravel.mesh = pm
	gravel.material_override = gravel_mat
	gravel.position = Vector3(0, -4.45, 0)
	add_child(gravel)

	# decor: rocks and kelp
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for spec in [[-7.0, 1.3, -0.9], [-5.6, 0.8, -1.1], [6.6, 1.5, -0.8], [5.0, 0.7, -1.2], [1.5, 0.6, -1.2]]:
		_rock(Vector3(spec[0], -4.4, spec[2]), spec[1], rng)
	for x in [-7.4, -6.9, -6.4, 6.0, 6.5, 7.2, 2.4, -1.6]:
		_kelp(Vector3(x + rng.randf_range(-0.2, 0.2), -4.4, rng.randf_range(-1.3, -0.6)), rng.randf_range(4.0, 7.5), rng)

	overlay_mat = _shader_mat("res://shaders/water_overlay.gdshader")
	overlay_mat.set_shader_parameter("vel_tex", fluid.vel_texture)
	overlay_mat.set_shader_parameter("dye_tex", fluid.dye_texture)
	var ov := MeshInstance3D.new()
	var oq := QuadMesh.new()
	oq.size = Vector2(16.0, 10.1)
	ov.mesh = oq
	ov.material_override = overlay_mat
	ov.position = Vector3(0, 0.55, DEPTH * 0.5 + 0.05)
	ov.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ov)


func _build_particles() -> void:
	var bubble_mat := StandardMaterial3D.new()
	bubble_mat.albedo_color = Color(0.85, 0.95, 1.0, 0.35)
	bubble_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bubble_mat.emission_enabled = true
	bubble_mat.emission = Color(0.4, 0.6, 0.6)
	bubble_mat.emission_energy_multiplier = 0.4
	bubble_mat.metallic_specular = 1.0
	bubble_mat.roughness = 0.05
	bubble_mat.rim_enabled = true
	var bmesh := SphereMesh.new()
	bmesh.radius = 0.05
	bmesh.height = 0.1
	bmesh.radial_segments = 8
	bmesh.rings = 4
	bmesh.material = bubble_mat

	bubbles = GPUParticles3D.new()
	bubbles.amount = 60
	bubbles.lifetime = 5.0
	bubbles.position = Vector3(6.9, -4.2, -0.4)
	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 0.15
	pmat.direction = Vector3(0, 1, 0)
	pmat.spread = 8.0
	pmat.initial_velocity_min = 1.2
	pmat.initial_velocity_max = 2.0
	pmat.gravity = Vector3(0, 0.3, 0)
	pmat.turbulence_enabled = true
	pmat.turbulence_noise_strength = 0.6
	pmat.scale_min = 0.6
	pmat.scale_max = 1.8
	bubbles.process_material = pmat
	bubbles.draw_pass_1 = bmesh
	bubbles.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 12, 4))
	add_child(bubbles)

	burst = bubbles.duplicate()
	burst.position = Vector3.ZERO
	burst.amount = 160
	burst.lifetime = 3.0
	burst.emitting = true
	burst.amount_ratio = 0.0     # only emit_particle() spawns
	var bm2 := pmat.duplicate() as ParticleProcessMaterial
	bm2.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	bm2.initial_velocity_min = 0.0
	bm2.initial_velocity_max = 0.0
	burst.process_material = bm2
	burst.visibility_aabb = AABB(Vector3(-9, -5, -2), Vector3(18, 11, 4))
	add_child(burst)

	droplets = GPUParticles3D.new()
	droplets.amount = 300
	droplets.lifetime = 1.4
	droplets.emitting = true
	droplets.amount_ratio = 0.0
	var dmat := ParticleProcessMaterial.new()
	dmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	dmat.gravity = Vector3(0, -1.2, 0)
	dmat.damping_min = 2.0
	dmat.damping_max = 3.0
	dmat.scale_min = 0.5
	dmat.scale_max = 1.4
	var curve := CurveTexture.new()
	var c := Curve.new()
	c.add_point(Vector2(0, 1))
	c.add_point(Vector2(1, 0))
	curve.curve = c
	dmat.scale_curve = curve
	droplets.process_material = dmat
	var dm := SphereMesh.new()
	dm.radius = 0.045
	dm.height = 0.09
	dm.radial_segments = 6
	dm.rings = 3
	var dsm := StandardMaterial3D.new()
	dsm.albedo_color = Color("#7a0d0a")
	dsm.roughness = 0.25
	dsm.emission_enabled = true
	dsm.emission = Color("#3a0000")
	dm.material = dsm
	droplets.draw_pass_1 = dm
	droplets.visibility_aabb = AABB(Vector3(-9, -5, -2), Vector3(18, 11, 4))
	add_child(droplets)

	spray = GPUParticles3D.new()
	spray.amount = 200
	spray.lifetime = 1.2
	spray.emitting = true
	spray.amount_ratio = 0.0
	var smat := ParticleProcessMaterial.new()
	smat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	smat.gravity = Vector3(0, -14.0, 0)
	smat.scale_min = 0.6
	smat.scale_max = 1.6
	smat.scale_curve = curve
	spray.process_material = smat
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	sm.radial_segments = 6
	sm.rings = 3
	var ssm := StandardMaterial3D.new()
	ssm.albedo_color = Color(0.85, 0.95, 1.0)
	ssm.roughness = 0.05
	ssm.metallic_specular = 1.0
	ssm.emission_enabled = true
	ssm.emission = Color(0.5, 0.65, 0.7)
	ssm.emission_energy_multiplier = 0.5
	sm.material = ssm
	spray.draw_pass_1 = sm
	spray.visibility_aabb = AABB(Vector3(-10, -6, -3), Vector3(20, 18, 6))
	add_child(spray)


func _rock(pos: Vector3, size: float, rng: RandomNumberGenerator) -> void:
	var m := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = size
	sm.height = size * 1.3
	sm.radial_segments = 14
	sm.rings = 8
	var st := SurfaceTool.new()
	st.create_from(sm, 0)
	var mdt := MeshDataTool.new()
	var am := st.commit()
	mdt.create_from_surface(am, 0)
	for i in mdt.get_vertex_count():
		var v := mdt.get_vertex(i)
		var n := sin(v.x * 3.1 + rng.randf() * 0.3) * 0.12 + cos(v.y * 4.0 + v.z * 2.0) * 0.1
		mdt.set_vertex(i, v * (1.0 + n))
	am.clear_surfaces()
	mdt.commit_to_surface(am)
	st.create_from(am, 0)
	st.generate_normals()
	m.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#3b3530").lerp(Color("#55493c"), rng.randf())
	mat.roughness = 0.95
	m.material_override = mat
	m.position = pos
	m.rotation = Vector3(rng.randf() * 0.4, rng.randf() * TAU, rng.randf() * 0.3)
	add_child(m)


func _kelp(pos: Vector3, height: float, rng: RandomNumberGenerator) -> void:
	var m := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.orientation = PlaneMesh.FACE_Z
	pm.size = Vector2(rng.randf_range(0.25, 0.45), height)
	pm.subdivide_depth = 24
	m.mesh = pm
	var mat := _shader_mat("res://shaders/kelp.gdshader")
	mat.set_shader_parameter("sway", rng.randf_range(0.25, 0.45))
	kelp_mats.append(mat)
	m.material_override = mat
	m.position = pos + Vector3(0, height * 0.5, 0)
	m.rotation.y = rng.randf_range(-0.6, 0.6)
	add_child(m)


func _box(size: Vector3, col: Color, pos: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.7
	m.material_override = mat
	m.position = pos
	if absf(pos.x) > 8.6 or pos.y < -5.0 or pos.z < -5.0:
		m.layers = 2          # room furniture: lamp-lit, not sun-lit
	add_child(m)
	return m


func _shader_mat(path: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(path)
	return mat
