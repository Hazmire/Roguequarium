extends Node3D
## Milestone 0 entry scene: a debug replay of a simulated night.
## Placeholder shapes stand in for fish until Milestone 1 brings the real 3D fish and water.
## Keys: 1/2/3 = nights, B = boss, R = new seed, Space = pause.

const ContentDB := preload("res://scripts/core/content_db.gd")
const CombatSim := preload("res://scripts/sim/combat_sim.gd")

var db: ContentDB
var sim: CombatSim
var night_key = 0
var seed_value := 1
var play_t := 0.0
var frame_i := 0
var paused := false
var event_i := 0

var bodies := {}   # unit id -> Node3D
var bars := {}     # unit id -> {fill, ghost, ghost_w}
var hud: Label
var log_label: Label
var log_lines: Array[String] = []


func _ready() -> void:
	db = ContentDB.new()
	_build_stage()
	_build_hud()
	_start()


func _start() -> void:
	for n in bodies.values():
		n.queue_free()
	bodies.clear()
	bars.clear()
	log_lines.clear()
	sim = CombatSim.new()
	sim.record_frames = true
	sim.setup(db, [
		{"breed": "pufferguard", "lane": "front", "slot": 0, "name": "Biscuit"},
		{"breed": "bettafly", "lane": "front", "slot": 1, "name": "Rosa"},
		{"breed": "cleaner_shrimp", "lane": "back", "slot": 0, "name": "Pip"},
		{"breed": "goldie", "lane": "back", "slot": 1, "name": "Nugget"},
	], db.night("act1", night_key), seed_value)
	sim.run()
	play_t = 0.0
	frame_i = 0
	event_i = 0


func _process(delta: float) -> void:
	if paused or sim == null or sim.frames.is_empty():
		return
	play_t += delta
	while frame_i < sim.frames.size() - 1 and sim.frames[frame_i + 1]["t"] <= play_t:
		frame_i += 1
	_apply_frame(sim.frames[frame_i])
	while event_i < sim.events.size() and sim.events[event_i]["t"] <= play_t:
		_on_event(sim.events[event_i])
		event_i += 1
	var r := sim.result()
	hud.text = "ROGUEQUARIUM · debug replay   night: %s \"%s\"   seed %d   t %.1fs   coins %d\n1/2/3 nights · B boss · R reseed · Space pause      result: %s, %d/%d survive" % [
		str(night_key), db.night("act1", night_key).get("name", ""), seed_value, play_t,
		_coins_at(play_t), r["outcome"], r["survivors"], r["team_size"]]
	if frame_i >= sim.frames.size() - 1 and play_t > sim.frames[-1]["t"] + 3.0:
		seed_value += 1
		_start()


func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed):
		return
	match e.keycode:
		KEY_1: night_key = 0; _start()
		KEY_2: night_key = 1; _start()
		KEY_3: night_key = 2; _start()
		KEY_B: night_key = "boss"; _start()
		KEY_R: seed_value += 1; _start()
		KEY_SPACE: paused = not paused


# ── replay ─────────────────────────────────────────────────────────────────────

func _apply_frame(f: Dictionary) -> void:
	for u in f["units"]:
		var id: int = u["id"]
		if not bodies.has(id):
			_spawn_body(id)
		var n: Node3D = bodies[id]
		var p: Vector2 = u["pos"]
		if u["alive"]:
			n.position = n.position.lerp(Vector3(p.x, p.y, 0), 0.5)
			n.rotation.z = 0.0
		else:
			# Dead fish roll belly-up and sink to the floor as skeletons.
			n.position.y = move_toward(n.position.y, -4.1, 0.04)
			n.rotation.z = lerp_angle(n.rotation.z, PI, 0.08)
		var b: Dictionary = bars[id]
		var frac := clampf(u["hp"] / _unit_def(id)["max_hp"], 0.0, 1.0)
		b["fill"].scale.x = maxf(frac, 0.001)
		b["fill"].position.x = -0.5 * (1.0 - frac) * 1.2
		b["ghost_w"] = maxf(frac, b["ghost_w"] - 0.01)   # lagging "recent damage" trail
		b["ghost"].scale.x = maxf(b["ghost_w"], 0.001)
		b["ghost"].position.x = -0.5 * (1.0 - b["ghost_w"]) * 1.2
		b["root"].visible = u["alive"]


func _on_event(ev: Dictionary) -> void:
	match ev["type"]:
		"hit":
			if bodies.has(ev["dst"]):
				var n: Node3D = bodies[ev["dst"]]
				var tw := create_tween()
				n.scale = Vector3.ONE * (1.25 if ev["crit"] else 1.12)
				tw.tween_property(n, "scale", Vector3.ONE, 0.15)
		"cast":
			_log("%s casts %s" % [_name(ev["id"]), ev["ability"]])
		"death":
			_log("%s dies%s" % [_name(ev["id"]), " — skeleton left" if ev["skeleton"] else ""])
		"wave":
			_log("— wave %d (%d) —" % [ev["index"] + 1, ev["count"]])
		"end":
			_log("NIGHT %s" % ev["outcome"].to_upper())


func _coins_at(time: float) -> int:
	var c := 0
	for ev in sim.events:
		if ev["t"] > time:
			break
		if ev["type"] == "coin":
			c = ev["total"]
	return c


func _unit_def(id: int) -> Dictionary:
	for u in sim.units:
		if u["id"] == id:
			return u
	return {}


func _name(id: int) -> String:
	return str(_unit_def(id).get("name", "?"))


func _log(s: String) -> void:
	log_lines.append(s)
	if log_lines.size() > 12:
		log_lines.pop_front()
	log_label.text = "\n".join(log_lines)


# ── placeholder art ────────────────────────────────────────────────────────────

func _spawn_body(id: int) -> void:
	var u := _unit_def(id)
	var root := Node3D.new()
	add_child(root)
	var mesh := MeshInstance3D.new()
	var col := Color("#9b2a2a")
	var size := 0.32
	if u["side"] == "ally":
		col = Color(db.breeds[u["kind"]]["colors"]["body"])
		size = 0.38
	elif u["boss"]:
		col = Color("#5a2a4a")
		size = 0.9
	elif u["kind"] == "bloom_jelly":
		col = Color("#c9a3d9")
		size = 0.45
	var sphere := SphereMesh.new()
	sphere.radius = size
	sphere.height = size * 1.4
	mesh.mesh = sphere
	mesh.scale = Vector3(1.4, 1.0, 0.8)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.4
	mesh.material_override = mat
	root.add_child(mesh)

	var label := Label3D.new()
	label.text = u["name"]
	label.font_size = 28
	label.pixel_size = 0.006
	label.position = Vector3(0, size + 0.35, 0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	root.add_child(label)

	# Floating health bar under the fish: frame, red "ghost" of recent damage, fill.
	var bar_root := Node3D.new()
	bar_root.position = Vector3(0, -size - 0.3, 0.3)
	root.add_child(bar_root)
	var frame := _quad(Vector2(1.3, 0.2), Color("#1e1814"))
	bar_root.add_child(frame)
	var ghost := _quad(Vector2(1.2, 0.12), Color("#e8dcc0"), 0.01)
	bar_root.add_child(ghost)
	var fill := _quad(Vector2(1.2, 0.12), Color("#a3201b") if u["side"] == "enemy" else Color("#6fa36a"), 0.02)
	bar_root.add_child(fill)
	bodies[id] = root
	bars[id] = {"root": bar_root, "fill": fill, "ghost": ghost, "ghost_w": 1.0}
	var p: Vector2 = u["home"] if u["side"] == "ally" else u["pos"]
	root.position = Vector3(p.x, p.y, 0)


func _quad(size: Vector2, col: Color, z := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	m.mesh = q
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material_override = mat
	m.position.z = z
	return m


func _build_stage() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#0a0807")
	e.ambient_light_color = Color("#5fb3a1")
	e.ambient_light_energy = 0.5
	e.fog_enabled = true
	e.fog_light_color = Color("#10302c")
	e.fog_density = 0.02
	e.glow_enabled = true
	env.environment = e
	add_child(env)

	var cam := Camera3D.new()
	cam.position = Vector3(0, -0.6, 15.5)
	cam.fov = 34
	add_child(cam)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60, -20, 0)
	sun.light_color = Color("#cfe8e0")
	add_child(sun)

	# Back wall of the tank, and lane markers.
	var back := _quad(Vector2(16, 9), Color("#0f2a28"), -1.6)
	add_child(back)
	for lane in CombatSim.LANE_X:
		var x: float = CombatSim.LANE_X[lane]
		var strip := _quad(Vector2(1.6, 8.6), Color(0.69, 0.54, 0.29, 0.12), -1.5)
		strip.position.x = x
		(strip.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		add_child(strip)
		var tag := Label3D.new()
		tag.text = lane.to_upper()
		tag.modulate = Color("#b08a4a")
		tag.pixel_size = 0.008
		tag.position = Vector3(x, -4.1, -1.4)
		add_child(tag)
	var floor_q := _quad(Vector2(16, 3), Color("#2a2018"))
	floor_q.rotation_degrees.x = -90
	floor_q.position = Vector3(0, -4.5, 0)
	add_child(floor_q)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(24, 16)
	hud.add_theme_color_override("font_color", Color("#e8dcc0"))
	hud.add_theme_font_size_override("font_size", 20)
	layer.add_child(hud)
	log_label = Label.new()
	log_label.position = Vector2(24, 760)
	log_label.add_theme_color_override("font_color", Color("#b08a4a"))
	log_label.add_theme_font_size_override("font_size", 18)
	layer.add_child(log_label)
