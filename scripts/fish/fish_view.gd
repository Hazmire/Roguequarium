extends Node3D
## Visual representation of one creature. Follows a target position (from the sim or the day
## wander logic), swims, stirs the water, shows wounds / scars / death. No gameplay rules.

const FishBuilder := preload("res://scripts/fish/fish_builder.gd")
const FISH_SHADER := preload("res://shaders/fish.gdshader")
const BASE_SCALE := {"inkwell": 1.15, "bloom_jelly": 1.25, "skeleton": 1.4}

signal died_visual(view)

var species := ""
var side := "ally"
var display_name := ""
var unit_id := -1
var fish_id := -1           # run-state id for allies
var tank: Node3D            # for bleed / stir (tank.gd)

var hp := 1.0
var max_hp := 1.0
var ghost_hp := 1.0         # lagging HP for the bar
var mana := 0.0
var max_mana := 0.0
var level := 1
var evo := 0
var lane := ""
var is_boss := false
var grabbed := false

var target := Vector2.ZERO
var vel := Vector2.ZERO
var facing := 1.0
var dead := false
var is_skeleton := false
var wander := false         # day mode: drift around a home point
var home := Vector2.ZERO
var speed := 2.0
var extra_scale := 1.0
var in_bag := false         # shown inside a shop bag: tiny wiggle room
var track := false          # night: follow the sim body exactly
var sim_vel := Vector2.ZERO

var pivot: Node3D
var mesh: MeshInstance3D
var mat: ShaderMaterial
var _phase := 0.0
var _hurt := 0.0
var _knock := Vector2.ZERO
var _wounds: Array = []     # [Vector3, severity]; negative severity = scar
var _bleed_t := 0.0
var _dead_t := 0.0
var _wander_t := 0.0
var _jaw := 0.0
var _inflate := 0.0
var _glow := 0.0
var _rng := RandomNumberGenerator.new()


func setup(p_species: String, p_side: String, p_tank: Node3D, scale := 1.0) -> void:
	species = p_species
	side = p_side
	tank = p_tank
	extra_scale = scale
	_rng.randomize()
	pivot = Node3D.new()
	add_child(pivot)
	mesh = MeshInstance3D.new()
	mesh.mesh = FishBuilder.mesh_for(species)
	mat = ShaderMaterial.new()
	mat.shader = FISH_SHADER
	mat.set_shader_parameter("mode", _mode())
	mat.set_shader_parameter("grotesque", 1.0 if side == "enemy" and species == "piranha" else (0.4 if side == "enemy" else 0.0))
	mat.set_shader_parameter("swim_amp", 0.16 if species == "bettafly" else 0.12)
	mesh.material_override = mat
	pivot.add_child(mesh)
	set_extra_scale(scale)
	facing = 1.0 if side == "ally" else -1.0
	_apply_wounds()


func _mode() -> int:
	match species:
		"bloom_jelly": return 1
		"inkwell": return 2
	return 0


func base_scale() -> float:
	return BASE_SCALE.get(species, 1.4)


func set_extra_scale(s: float) -> void:
	extra_scale = s
	pivot.scale = Vector3.ONE * s * base_scale()


func dims() -> Vector2:
	return FishBuilder.DIMS.get(species, Vector2(1.2, 0.7)) * extra_scale * base_scale()


func place(p: Vector2) -> void:
	target = p
	home = p
	position = Vector3(p.x, p.y, 0.0)


func set_daylight(v: float) -> void:
	mat.set_shader_parameter("daylight", v)


func set_ghost(v: float) -> void:
	mat.set_shader_parameter("ghost", v)


# ── per-frame ──────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	_hurt = maxf(_hurt - delta * 4.0, 0.0)
	_glow = maxf(_glow - delta * 2.0, 0.0)
	_jaw = maxf(_jaw - delta * 3.0, 0.0)
	ghost_hp = move_toward(ghost_hp, hp, maxf(max_hp * 0.35, 1.0) * delta) if ghost_hp > hp else hp
	mat.set_shader_parameter("hurt", _hurt)
	mat.set_shader_parameter("glow", _glow)
	mat.set_shader_parameter("jaw_open", _jaw)
	var wl := 1.0 - clampf(hp / max_hp, 0.0, 1.0) if not is_skeleton else 0.0
	mat.set_shader_parameter("wound_level", wl)
	mat.set_shader_parameter("limp", smoothstep(0.7, 0.9, wl))

	if species == "pufferguard":
		var want := 1.0 if hp < max_hp * 0.5 and not dead else 0.0
		_inflate = move_toward(_inflate, maxf(want, _inflate * 0.0), delta * 2.0) if _inflate > want else move_toward(_inflate, want, delta * 3.0)
		mat.set_shader_parameter("inflate", _inflate)

	if dead:
		_process_dead(delta)
		return

	if in_bag:
		_wander_t -= delta
		if _wander_t <= 0.0:
			_wander_t = _rng.randf_range(0.8, 2.0)
			target = Vector2(_rng.randf_range(-0.25, 0.25), _rng.randf_range(-0.2, 0.15))
	elif wander:
		_wander_t -= delta
		if _wander_t <= 0.0:
			_wander_t = _rng.randf_range(1.5, 4.0)
			target = home + Vector2(_rng.randf_range(-1.6, 1.6), _rng.randf_range(-0.8, 0.8))
			target.x = clampf(target.x, -7.0, 7.0)
			target.y = clampf(target.y, -3.6, 3.8)

	var pos := Vector2(position.x, position.y)
	_knock = _knock.lerp(Vector2.ZERO, clampf(delta * 8.0, 0.0, 1.0))
	if track:
		# the sim already integrates real steering; follow it tightly and read its velocity
		vel = vel.lerp(sim_vel, clampf(delta * 10.0, 0.0, 1.0))
		pos = pos.lerp(target, clampf(delta * 14.0, 0.0, 1.0)) + _knock * delta
	else:
		var to := target - pos
		var desired := to * 4.0
		if wander or in_bag:
			desired = desired.limit_length(speed * (0.15 if in_bag else 0.45))
		vel = vel.lerp(desired, clampf(delta * 6.0, 0.0, 1.0))
		pos += vel * delta + _knock * delta
	if grabbed:
		pos += Vector2(sin(Time.get_ticks_msec() * 0.03), cos(Time.get_ticks_msec() * 0.027)) * 0.02
	position = Vector3(pos.x, pos.y, 0.0 if in_bag else sin(_phase * 0.13 + fish_id) * 0.25)

	if absf(vel.x) > (0.05 if in_bag else 0.25):
		facing = signf(vel.x)
	if _mode() == 0:
		var yaw := -0.32 if facing > 0 else PI + 0.32
		rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 6.0, 0.0, 1.0))
		pivot.rotation.z = lerp_angle(pivot.rotation.z, clampf(vel.y * 0.12, -0.5, 0.5) * facing, clampf(delta * 5.0, 0.0, 1.0))
	elif _mode() == 2:
		rotation.y = lerp_angle(rotation.y, 0.0 if facing > 0 else PI, clampf(delta * 2.0, 0.0, 1.0))

	var spd := vel.length()
	_phase += delta * (4.0 + spd * 3.5) * (1.5 if species == "cleaner_shrimp" else 1.0)
	mat.set_shader_parameter("phase", _phase)
	mat.set_shader_parameter("swim_amp", (0.08 + minf(spd, 4.0) * 0.03) * (1.4 if species == "bettafly" else 1.0))
	if tank and spd > 0.4:
		tank.stir(pos - vel.normalized() * dims().x * 0.4, vel * 0.35, 0.35 * dims().y + 0.1)

	# critical wounds leave a blood trail
	if tank and hp < max_hp * 0.25:
		_bleed_t -= delta
		if _bleed_t <= 0.0:
			_bleed_t = 0.35
			tank.fluid.blood(pos - Vector2(facing * dims().x * 0.2, 0), 0.12)


func _process_dead(delta: float) -> void:
	_dead_t += delta
	var floor_y := -4.05 + dims().y * 0.15
	position.y = move_toward(position.y, floor_y, delta * (0.6 + _dead_t * 0.4))
	position.z = move_toward(position.z, 0.3, delta)
	if not is_skeleton:
		pivot.rotation.x = lerp_angle(pivot.rotation.x, PI, clampf(delta * 1.5, 0.0, 1.0))
		pivot.rotation.z = lerp_angle(pivot.rotation.z, 0.25, delta)
		mat.set_shader_parameter("dead", minf(_dead_t * 0.5, 1.0))
		_phase += delta * maxf(2.0 - _dead_t, 0.0)
		mat.set_shader_parameter("phase", _phase)
		if side == "ally" and _dead_t > 3.0 and position.y <= floor_y + 0.01:
			_become_skeleton()
		elif side == "enemy" and _dead_t > 2.5:
			var tw := create_tween()
			tw.tween_property(pivot, "scale", Vector3.ONE * 0.01, 0.8)
			tw.tween_callback(queue_free)
			set_process(false)


func _become_skeleton() -> void:
	is_skeleton = true
	mesh.mesh = FishBuilder.mesh_for("skeleton_big" if species == "pufferguard" or species == "goldie" else "skeleton")
	mat.set_shader_parameter("mode", 3)
	mat.set_shader_parameter("dead", 0.0)
	mat.set_shader_parameter("hurt", 0.0)
	mat.set_shader_parameter("grotesque", 0.0)
	_wounds.clear()
	_apply_wounds()
	pivot.rotation = Vector3(0, 0, 0.12)
	_hurt = 1.0
	mat.set_shader_parameter("hurt_color", Color(0.9, 0.85, 0.7))
	if tank:
		tank.fluid.silt(Vector2(position.x, position.y), 1.2)
		tank.bubbles_at(Vector2(position.x, position.y), 6)
	died_visual.emit(self)


## Instantly show as a skeleton lying on the gravel (used when loading the day tank).
func lie_as_skeleton(x: float) -> void:
	dead = true
	_dead_t = 10.0
	position = Vector3(x, -4.05 + dims().y * 0.15, 0.3)
	_become_skeleton()


# ── reactions ──────────────────────────────────────────────────────────────────

func on_hit(amount: float, crit: bool, from: Vector2) -> void:
	var pos := Vector2(position.x, position.y)
	var dir := (pos - from).normalized() if from.distance_to(pos) > 0.01 else Vector2(-facing, 0)
	_hurt = 1.0 if crit else 0.7
	mat.set_shader_parameter("hurt_color", Color(1.0, 0.85, 0.8) if side == "ally" else Color(1.0, 0.5, 0.4))
	_knock += dir * (2.5 if crit else 1.4)
	var frac := amount / max_hp
	if tank:
		tank.bleed(pos + dir * -0.1, clampf(0.35 + frac * 3.0 + (0.4 if crit else 0.0), 0.3, 1.6), dir)
		tank.stir(pos, dir * (6.0 + frac * 20.0), 0.6)
	# bites leave marks; heavier hits open gashes
	if _wounds.filter(func(w): return w[1] > 0.0).size() < 6 or frac > 0.12:
		_add_wound(clampf(0.25 + frac * 3.0, 0.25, 1.0))


func on_heal(amount: float) -> void:
	_glow = 1.0
	mat.set_shader_parameter("glow_color", Color(0.4, 1.0, 0.6))
	# light wounds close as health returns
	if hp > max_hp * 0.75:
		_wounds = _wounds.filter(func(w): return w[1] < 0.0 or w[1] > 0.6)
		_apply_wounds()


func on_cast(col := Color(1.0, 0.8, 0.3)) -> void:
	_glow = 1.5 if side == "ally" else 0.8
	mat.set_shader_parameter("glow_color", col)
	_jaw = 1.0


func bite() -> void:
	_jaw = 1.0


func die() -> void:
	dead = true
	_dead_t = 0.0
	_hurt = 1.0
	if tank:
		var pos := Vector2(position.x, position.y)
		tank.bleed(pos, 1.6, Vector2(0, 0.3))
		tank.bubbles_at(pos, 10)
		tank.splash_surface(position.x, 0.4)


## Dawn: open wounds heal into scars that stay for the run.
func heal_to_scars() -> Array:
	var scars := []
	for w in _wounds:
		if w[1] > 0.45:
			scars.append([w[0].x, w[0].y])
	return scars


func set_scars(scars: Array) -> void:
	_wounds = _wounds.filter(func(w): return w[1] > 0.0)
	for sc in scars.slice(0, 4):
		_wounds.append([Vector3(sc[0], sc[1], 0.0), -0.7])
	_apply_wounds()


func clear_wounds() -> void:
	_wounds = _wounds.filter(func(w): return w[1] < 0.0)
	_apply_wounds()


func set_tatter(v: float) -> void:
	mat.set_shader_parameter("tatter", v)


func _add_wound(severity: float) -> void:
	var d := dims() / (extra_scale * base_scale())
	var p := Vector3(_rng.randf_range(-d.x * 0.3, d.x * 0.32), _rng.randf_range(-d.y * 0.22, d.y * 0.22), 0.0)
	if species == "inkwell":
		p = Vector3(_rng.randf_range(-0.8, 0.4), _rng.randf_range(-0.2, 1.6), 0.0)
	elif species == "bloom_jelly":
		p = Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(0.0, 0.35), 0.0)
	var open := _wounds.filter(func(w): return w[1] > 0.0)
	if open.size() >= 6:
		# deepen an existing wound instead
		var w = open[_rng.randi() % open.size()]
		w[1] = minf(w[1] + severity * 0.5, 1.0)
	else:
		_wounds.append([p, severity])
	mat.set_shader_parameter("tatter", clampf(1.0 - hp / max_hp, 0.0, 1.0) * 0.9)
	_apply_wounds()


func _apply_wounds() -> void:
	var arr := []
	var scars := _wounds.filter(func(w): return w[1] < 0.0)
	var open := _wounds.filter(func(w): return w[1] > 0.0)
	for w in open.slice(maxi(open.size() - 6, 0)) + scars.slice(0, 2):
		arr.append(Vector4(w[0].x, w[0].y, w[0].z, w[1]))
	while arr.size() < 8:
		arr.append(Vector4.ZERO)
	mat.set_shader_parameter("wounds", arr)
