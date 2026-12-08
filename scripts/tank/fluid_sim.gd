extends Node
## GPU fluid simulation for the tank water (compute shaders on the main RenderingDevice).
## Gameplay code stirs it with splat(); the water overlay samples vel_texture / dye_texture.
## Falls back to a still, empty field when no RenderingDevice exists (headless, Compatibility).

const FluidShader := preload("res://scripts/tank/fluid_shader.gd")

const W := 160
const H := 90
const TANK := Rect2(-8.0, -4.5, 16.0, 9.0)   # world area the grid covers
const MAX_SPLATS := 64
const JACOBI := 16

var supported := false
var vel_texture: Texture2D
var dye_texture: Texture2D
var vorticity := 18.0
var time_scale := 1.0

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _uset: RID
var _buf: RID
var _imgs := {}
var _splats: Array = []
var _time := 0.0
var _clear := true


func _ready() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		_fallback()
		return
	var src := RDShaderSource.new()
	src.source_compute = FluidShader.SOURCE
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "":
		push_error("Fluid shader: " + spirv.compile_error_compute)
		_fallback()
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	_pipeline = _rd.compute_pipeline_create(_shader)

	var uniforms: Array[RDUniform] = []
	var names := ["velA", "velB", "dyeA", "dyeB", "pA", "pB"]
	for i in names.size():
		var fmt := RDTextureFormat.new()
		fmt.width = W
		fmt.height = H
		fmt.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		var rid := _rd.texture_create(fmt, RDTextureView.new())
		if not rid.is_valid():
			push_error("Fluid: texture %s failed" % names[i])
		_imgs[names[i]] = rid
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u.binding = i
		u.add_id(rid)
		uniforms.append(u)
	_buf = _rd.storage_buffer_create(MAX_SPLATS * 48)
	var ub := RDUniform.new()
	ub.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	ub.binding = 6
	ub.add_id(_buf)
	uniforms.append(ub)
	_uset = _rd.uniform_set_create(uniforms, _shader, 0)

	var vt := Texture2DRD.new()
	vt.texture_rd_rid = _imgs["velA"]
	vel_texture = vt
	var dt := Texture2DRD.new()
	dt.texture_rd_rid = _imgs["dyeA"]
	dye_texture = dt
	supported = true


func _fallback() -> void:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBAF)
	img.fill(Color(0, 0, 0, 1))
	vel_texture = ImageTexture.create_from_image(img)
	dye_texture = ImageTexture.create_from_image(img)


## Push water and/or add dye at a world position.
## force: world units/second (roughly), radius: world units, dye: (blood, ink, silt, 0).
func splat(pos: Vector2, force: Vector2, radius: float, dye := Vector4.ZERO) -> void:
	if _splats.size() >= MAX_SPLATS:
		_splats.pop_front()
	_splats.append([world_to_cell(pos), force * 10.0, maxf(radius * 10.0, 0.8), dye])


func blood(pos: Vector2, amount: float, dir := Vector2.ZERO) -> void:
	splat(pos, dir * 6.0 * amount, 0.22 + 0.14 * amount, Vector4(0.6 * amount, 0.0, 0.0, 0.0))


func ink(pos: Vector2, amount: float) -> void:
	splat(pos, Vector2.ZERO, 0.9 * amount, Vector4(0.0, 1.1 * amount, 0.0, 0.0))


func silt(pos: Vector2, amount: float) -> void:
	splat(pos, Vector2(0, 4.0 * amount), 0.8, Vector4(0.0, 0.0, 1.2 * amount, 0.0))


func clear() -> void:
	_clear = true


func world_to_cell(p: Vector2) -> Vector2:
	return Vector2((p.x - TANK.position.x) / TANK.size.x * W, (p.y - TANK.position.y) / TANK.size.y * H)


func _process(delta: float) -> void:
	if not supported:
		_splats.clear()
		return
	var dt := minf(delta, 1.0 / 30.0) * time_scale
	_time += dt
	var splats := _splats.duplicate()
	_splats.clear()
	var do_clear := _clear
	_clear = false
	RenderingServer.call_on_render_thread(_step.bind(dt, splats, do_clear))


func _step(dt: float, splats: Array, do_clear: bool) -> void:
	var data := PackedFloat32Array()
	data.resize(MAX_SPLATS * 12)
	for i in splats.size():
		var s: Array = splats[i]
		var o := i * 12
		data[o] = s[0].x; data[o + 1] = s[0].y; data[o + 2] = s[2]
		data[o + 4] = s[1].x; data[o + 5] = s[1].y
		data[o + 8] = s[3].x; data[o + 9] = s[3].y; data[o + 10] = s[3].z; data[o + 11] = s[3].w
	var bytes := data.to_byte_array()
	_rd.buffer_update(_buf, 0, bytes.size(), bytes)
	if do_clear:
		_pass(7, 0, dt)
	_pass(0, splats.size(), dt)
	_pass(1, splats.size(), dt)
	_pass(2, 0, dt)
	for i in JACOBI:
		_pass(3 if i % 2 == 0 else 4, 0, dt)
	_pass(5, 0, dt)
	_pass(6, 0, dt)


func _pass(mode: int, nsplat: int, dt: float) -> void:
	var pc := PackedByteArray()
	pc.resize(32)
	pc.encode_s32(0, mode)
	pc.encode_s32(4, nsplat)
	pc.encode_float(8, dt)
	pc.encode_float(12, pow(0.985, dt * 60.0))
	pc.encode_float(16, vorticity)
	pc.encode_float(20, _time)
	pc.encode_float(24, pow(0.9935, dt * 60.0))
	pc.encode_float(28, pow(0.9955, dt * 60.0))
	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipeline)
	_rd.compute_list_bind_uniform_set(cl, _uset, 0)
	_rd.compute_list_set_push_constant(cl, pc, pc.size())
	_rd.compute_list_dispatch(cl, (W + 7) / 8, (H + 7) / 8, 1)
	_rd.compute_list_end()


func _exit_tree() -> void:
	if not supported:
		return
	vel_texture = null
	dye_texture = null
	for rid in [_uset, _buf, _pipeline]:
		if rid.is_valid():
			_rd.free_rid(rid)
	for k in _imgs:
		_rd.free_rid(_imgs[k])
	if _shader.is_valid():
		_rd.free_rid(_shader)
