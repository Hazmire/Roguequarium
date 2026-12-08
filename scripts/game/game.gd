extends Node3D
## Main scene: owns the tank, creature views, run state and the phase flow
## MENU → DAY → DUSK → NIGHT → DAWN (chest) → DAY … → boss → VICTORY / DEFEAT.
## Screens (UI) live in game_ui.gd; rules live in RunState / CombatSim.

const ContentDB := preload("res://scripts/core/content_db.gd")
const RunState := preload("res://scripts/game/run_state.gd")
const CombatSim := preload("res://scripts/sim/combat_sim.gd")
const Tank := preload("res://scripts/tank/tank.gd")
const FishView := preload("res://scripts/fish/fish_view.gd")
const Audio := preload("res://scripts/game/audio.gd")
const BarsLayer := preload("res://scripts/ui/bars_layer.gd")
const Narrator := preload("res://scripts/ui/narrator.gd")
const GameUI := preload("res://scripts/game/game_ui.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const Room := preload("res://scripts/tank/room.gd")

## Day camera stations around the room.
const VIEWS := {
	"tank": [Vector3(0, 1.2, 37.0), Vector3(0, -1.2, 0)],
	"rack": [Vector3(17.5, 0.4, 27.0), Vector3(17.5, -0.6, 0)],
	"desk": [Vector3(-21.0, 1.2, 17.0), Vector3(-21.0, -3.4, -0.5)],
}

enum Phase { MENU, DAY, DUSK, NIGHT, DAWN, END }

var phase := Phase.MENU
var db: ContentDB
var run: RunState
var tank: Tank
var audio: Audio
var bars: BarsLayer
var narrator: Narrator
var ui: GameUI
var fx_layer: Control

var views := {}          # fish_id -> FishView (living allies)
var bone_views := {}     # skeleton id -> FishView
var unit_views := {}     # sim unit id -> FishView (night)
var coin_nodes := {}     # coin id -> Node3D
var menu_fish: Array = []
var chest: Node3D
var room: Room
var day_view := "tank"
var pellet_nodes := {}
var _drag := {}             # active drag (bag at day, ally/enemy at night)
var drag_line: Line2D
var _busy := false          # a bag is splashing in

var sim: CombatSim
var sim_speed := 1.0
var _acc := 0.0
var _cursor := 0
var _night_over := false
var _first_blood := false
var pending_power := ""
var report := {}
var dawn_info := {}
var _daylight := 0.0
var _hitstop_t := 0.0


func _ready() -> void:
	db = ContentDB.new()
	tank = Tank.new()
	add_child(tank)
	room = Room.new()
	room.tank = tank
	add_child(room)
	audio = Audio.new()
	add_child(audio)

	var fx := CanvasLayer.new()
	fx.layer = 1
	add_child(fx)
	bars = BarsLayer.new()
	bars.tank = tank
	fx.add_child(bars)
	fx_layer = Control.new()
	fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx.add_child(fx_layer)
	drag_line = Line2D.new()
	drag_line.width = 4.0
	drag_line.default_color = Color(UIKit.BONE, 0.8)
	drag_line.visible = false
	fx_layer.add_child(drag_line)

	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 2
	add_child(ui_layer)
	ui = GameUI.new()
	ui.game = self
	ui_layer.add_child(ui)
	narrator = Narrator.new()
	ui_layer.add_child(narrator)

	enter_menu()


# ── phases ─────────────────────────────────────────────────────────────────────

func enter_menu() -> void:
	phase = Phase.MENU
	get_tree().paused = false
	Engine.time_scale = 1.0
	_clear_all_views()
	_remove_chest()
	tank.fluid.clear()
	tank.set_grime(0.0)
	tank.set_dread(0.0)
	_set_daylight(0.25, 0.1)
	tank.cam_base = Tank.CAM_MENU
	tank.cam_look = Vector3(0, -0.5, 0)
	audio.set_mood(0.3)
	for spec in [["goldie", Vector2(-3.0, 1.0)], ["bettafly", Vector2(1.5, 2.0)], ["cleaner_shrimp", Vector2(-1.0, -2.5)],
			["pufferguard", Vector2(3.5, -0.5)]]:
		var v := _new_view(spec[0], "ally")
		v.place(spec[1])
		v.wander = true
		menu_fish.append(v)
	bars.views = []
	ui.show_menu()


func start_run() -> void:
	audio.play("splash")
	ui.clear()
	tank.splash_surface(0.0, 2.0)
	var tw := tank.move_camera(Tank.CAM_HOME, Vector3(0, 0.35, 0), 2.6)
	await tw.finished
	for v in menu_fish:
		v.queue_free()
	menu_fish.clear()
	run = RunState.new(db, 0)
	run.new_run()
	enter_day()


func enter_day() -> void:
	phase = Phase.DAY
	_remove_chest()
	_set_daylight(1.0, 2.0)
	tank.set_dread(0.0)
	audio.set_mood(1.0)
	tank.set_grime(run.grime / 100.0)
	_sync_views(true)
	bars.show_names = true
	bars.day = true
	_refresh_room()
	day_view = "tank"
	tank.move_camera(VIEWS["tank"][0], VIEWS["tank"][1], 1.6)
	narrator.say("day_start", {}, true)
	ui.show_day()


func go_view(v: String) -> void:
	if phase != Phase.DAY or v == day_view:
		return
	day_view = v
	audio.play("click")
	tank.move_camera(VIEWS[v][0], VIEWS[v][1], 0.9)
	bars.visible = v != "desk"
	ui.show_day()


func _refresh_room() -> void:
	room.set_stock(run.shop, run.price, func(b): return db.breeds[b]["name"])
	var menace := mini(run.night, 3) + (1 if run.stats["deaths"] >= 3 else 0)
	room.set_menace(menace, run.stats["deaths"], run.seed_value)


func enter_dusk() -> void:
	if run.fish.is_empty():
		ui.toast("You need at least one fish.")
		return
	phase = Phase.DUSK
	_busy = false
	_drag = {}
	bars.visible = true
	tank.move_camera(Tank.CAM_HOME, Vector3(0, 0.35, 0), 1.2)
	_set_daylight(0.35, 1.2)
	audio.set_mood(0.4)
	_sync_views(false)
	_park_for_placement()
	bars.show_names = false
	bars.day = false
	narrator.say("dusk")
	ui.show_dusk()


func enter_night() -> void:
	if run.team().is_empty():
		ui.toast("Place at least one fish in a lane.")
		return
	phase = Phase.NIGHT
	_set_daylight(0.0, 1.0)
	audio.set_mood(0.0)
	tank.set_dread(0.6 if run.is_boss_night() else 0.0)
	sim = run.make_sim()
	sim.auto_collect = false
	_acc = 0.0
	_cursor = 0
	_night_over = false
	_first_blood = false
	pending_power = ""
	unit_views.clear()
	for v in views.values():
		v.wander = false
		v.set_ghost(0.0)
		v.visible = v.fish_id in run.team().map(func(m): return m["fish_id"])
	bars.show_names = false
	bars.boss_view = null
	bars.views = []
	_process_events()      # spawns at t = 0
	narrator.say("boss" if run.is_boss_night() else "night_start")
	ui.show_night()


func _end_night() -> void:
	_night_over = true
	report = run.apply_night(sim)
	_clear_coins()
	await get_tree().create_timer(2.0).timeout
	if phase != Phase.NIGHT:
		return
	if report["outcome"] != "won":
		if run.fish.is_empty() or report["outcome"] == "lost":
			enter_end(false)
			return
	if run.is_boss_night():
		enter_end(true)
		return
	enter_dawn()


func enter_dawn() -> void:
	phase = Phase.DAWN
	tank.set_dread(0.0)
	_set_daylight(0.6, 2.0)
	audio.set_mood(0.6)
	dawn_info = run.dawn(report)
	tank.set_grime(run.grime / 100.0)
	# wounds close into scars; skeletons stay on the gravel
	for f in run.fish:
		var v = views.get(f["id"])
		if v == null:
			continue
		for sc in v.heal_to_scars():
			if f["scars"].size() < 4:
				f["scars"].append(sc)
		v.clear_wounds()
		v.set_scars(f["scars"])
		_refresh_view_stats(v, f)
	narrator.say("won")
	ui.show_dawn()


func open_chest() -> void:
	audio.play("splash")
	narrator.say("chest")
	chest = _build_chest()
	add_child(chest)
	chest.position = Vector3(0.0, 6.5, 0.2)
	var tw := create_tween()
	tw.tween_property(chest, "position:y", -3.85, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tw.finished
	audio.play("thud")
	tank.shake(0.35)
	tank.fluid.silt(Vector2(0, -4.2), 2.0)
	tank.bubbles_at(Vector2(0, -3.8), 14)
	await get_tree().create_timer(0.5).timeout
	audio.play("chest")
	var lid: Node3D = chest.get_node("Lid")
	var tw2 := create_tween().set_parallel(true)
	tw2.tween_property(lid, "rotation:x", -1.9, 0.8).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw2.tween_property(chest.get_node("Glow"), "light_energy", 6.0, 0.8)
	await tw2.finished
	ui.show_chest(run.chest_options(run.chest_tier(report)), run.chest_tier(report))


func choose_card(id: String) -> void:
	run.choose_card(id)
	audio.play("evolve")
	run.advance_night()
	for f in run.fish:
		if views.has(f["id"]):
			_refresh_view_stats(views[f["id"]], f)
	enter_day()


func enter_end(victory: bool) -> void:
	phase = Phase.END
	sim = null
	if victory:
		_set_daylight(1.0, 3.0)
		tank.set_dread(0.0)
		audio.play("victory")
		narrator.say("victory")
		for i in 8:
			tank.bubbles_at(Vector2(randf_range(-6, 6), -3.5), 8)
	else:
		_set_daylight(0.0, 2.0)
		audio.play("defeat")
		narrator.say("lost")
	audio.set_mood(1.0 if victory else 0.0)
	ui.show_end(victory)


# ── night loop ─────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if _hitstop_t > 0.0:
		_hitstop_t -= delta / maxf(Engine.time_scale, 0.01)
		if _hitstop_t <= 0.0:
			Engine.time_scale = 1.0
	if phase != Phase.NIGHT or sim == null:
		return
	if not _night_over:
		_acc = minf(_acc + delta * sim_speed, 0.5)
		while _acc >= CombatSim.DT and not sim.finished:
			_acc -= CombatSim.DT
			sim.step()
			_process_events()
		if sim.finished and not _night_over:
			_end_night()
	_sync_units()
	_sync_coins()
	for id in pellet_nodes:
		if sim.pellets.has(id):
			var pp: Vector2 = sim.pellets[id]["pos"]
			pellet_nodes[id].position = pellet_nodes[id].position.lerp(Vector3(pp.x, pp.y, 0.6), 0.4)


func _process_events() -> void:
	while _cursor < sim.events.size():
		_on_event(sim.events[_cursor])
		_cursor += 1


func _on_event(e: Dictionary) -> void:
	match e["type"]:
		"spawn":
			_on_spawn(e)
		"attack":
			var sv = unit_views.get(e["src"])
			var dv = unit_views.get(e["dst"])
			if sv != null and dv != null:
				sv.bite()
				var dir: Vector2 = (dv.target - sv.target).normalized()
				sv._knock += dir * 2.2
		"hit":
			var dv = unit_views.get(e["dst"])
			if dv == null:
				return
			var u := _unit(e["dst"])
			var src_pos: Vector2 = _unit(e["src"]).get("pos", dv.target) if e["src"] >= 0 else dv.target
			dv.hp = e["hp"]
			if e["src"] == -2 and e["source"] == "click":
				dv.on_hit(e["amount"] * 0.5, false, src_pos)
				audio.play("click", 0.0, 0.7)
				tank.shake(0.04)
				_popup(Vector2(dv.position.x, dv.position.y + 0.3), str(int(round(e["amount"]))), UIKit.BONE, 18)
				return
			if e["src"] == -1 and e["source"] in ["bleed", "boil"]:
				dv._hurt = 0.4
				if randf() < 0.3:
					tank.fluid.blood(dv.target, 0.15)
				return
			dv.on_hit(e["amount"], e["crit"], src_pos)
			audio.play("crit" if e["crit"] else "bite", -4.0 if e["amount"] < 8 else 0.0)
			tank.shake(0.08 + minf(e["amount"] / 120.0, 0.25) + (0.2 if e["crit"] else 0.0))
			if e["crit"] or e["amount"] > 20.0:
				_hitstop(0.07, 0.12)
				tank.flash(0.25 if u.get("side", "") == "ally" else 0.15)
			if e["amount"] >= 6.0:
				_popup(Vector2(dv.position.x, dv.position.y + 0.4), str(int(round(e["amount"]))),
					Color("#ff5a4a") if e["crit"] else (UIKit.BONE if u.get("side", "") == "enemy" else Color("#ffb0a0")), 30 if e["crit"] else 22)
			if not _first_blood:
				_first_blood = true
				narrator.say("first_blood")
		"miss":
			var dv = unit_views.get(e["dst"])
			if dv != null:
				_popup(Vector2(dv.position.x, dv.position.y + 0.5), "miss", Color(0.7, 0.7, 0.7), 18)
		"shield_hit":
			var dv = unit_views.get(e["dst"])
			if dv != null:
				dv.on_cast(Color(0.5, 0.9, 1.0))
				_popup(Vector2(dv.position.x, dv.position.y + 0.5), "blocked", UIKit.LAGOON, 20)
		"heal":
			var dv = unit_views.get(e["dst"])
			if dv != null:
				dv.hp = e["hp"]
				dv.on_heal(e["amount"])
				audio.play("heal", -6.0)
				if e["amount"] >= 1.0:
					_popup(Vector2(dv.position.x, dv.position.y + 0.5), "+%d" % int(e["amount"]), Color("#8fe08a"), 22)
		"cast":
			_on_cast(e)
		"death":
			var dv = unit_views.get(e["id"])
			if dv != null:
				dv.hp = 0.0
				dv.die()
				dv.grabbed = false
			audio.play("death", 0.0 if e["side"] == "ally" else -6.0)
			_hitstop(0.18 if e["side"] == "ally" else 0.06, 0.08)
			tank.shake(0.3 if e["side"] == "ally" else 0.15)
			if e["side"] == "ally" and dv != null and e["kind"] != "skeleton":
				narrator.say("ally_death", {"name": dv.display_name})
				tank.flash(0.4, Color(0.6, 0.0, 0.0))
				views.erase(dv.fish_id)
				bone_views[dv.fish_id] = dv
		"coin_drop":
			_spawn_coin(e["coin"], e["pos"])
		"coin":
			if e.has("coin") and coin_nodes.has(e["coin"]):
				var n: Node3D = coin_nodes[e["coin"]]
				coin_nodes.erase(e["coin"])
				var tw := create_tween()
				tw.tween_property(n, "scale", Vector3.ONE * 0.01, 0.2)
				tw.tween_callback(n.queue_free)
			audio.play("coin", -4.0)
			_popup(e["pos"] + Vector2(0, 0.3), "+%d" % e["amount"], UIKit.SUNBEAM, 22)
		"coin_rot":
			if e.has("coin") and coin_nodes.has(e["coin"]):
				var n: Node3D = coin_nodes[e["coin"]]
				coin_nodes.erase(e["coin"])
				tank.fluid.silt(e["pos"] + Vector2(0, 0.3), 0.4)
				n.queue_free()
		"wave":
			if e["index"] > 0:
				narrator.say("wave")
				audio.play("splash", -6.0)
				tank.splash_surface(5.5, 1.5)
		"power":
			_on_power(e)
		"pellet":
			_spawn_pellet(e["pellet"], e["pos"])
			audio.play("bubble", -2.0)
			tank.splash_surface(e["pos"].x, 0.3)
		"pellet_eaten", "pellet_gone":
			if pellet_nodes.has(e["pellet"]):
				pellet_nodes[e["pellet"]].queue_free()
				pellet_nodes.erase(e["pellet"])
			if e["type"] == "pellet_eaten":
				var ev = unit_views.get(e["id"])
				if ev:
					ev.on_cast(Color(0.6, 1.0, 0.5))
					ev.bite()
				audio.play("coin", -10.0, 0.6)
				tank.fluid.silt(e["pos"], 0.15)
		"command":
			var cv = unit_views.get(e["id"])
			var tv = unit_views.get(e["target"])
			if cv and tv:
				cv.on_cast(Color(0.4, 1.0, 0.9))
				_popup(cv.target + Vector2(0, 0.6), "Sic 'em!", UIKit.GHOST, 22)
			audio.play("click")
		"flick":
			audio.play("power", -4.0, 1.6)
			tank.stir(e["pos"], e["vel"] * 0.8, 0.9)
		"slam":
			audio.play("thud")
			audio.play("crit", -4.0)
			tank.shake(0.45)
			tank.flash(0.2, Color(0.9, 0.95, 1.0))
			_hitstop(0.08, 0.1)
			_popup(e["pos"] + Vector2(0, 0.6), "SLAM!", UIKit.BONE, 30)
		"stun":
			_popup(e["pos"] + Vector2(0, 0.7), "stunned", UIKit.SUNBEAM, 18)
		"ward":
			var wv = unit_views.get(e["id"])
			if wv:
				wv.on_cast(Color(0.5, 0.9, 1.0))
				tank.bubbles_at(wv.target, 14)
		"shot":
			_pebble(e["from"], e["to"])
		"end":
			pass


func _on_spawn(e: Dictionary) -> void:
	var u := _unit(e["id"])
	if e["side"] == "ally":
		var v = null
		if e["kind"] == "skeleton":
			v = _new_view("skeleton", "ally")
			v.place(e["pos"])
			v.display_name = u["name"]
			v.mat.set_shader_parameter("mode", 3)
		else:
			v = views.get(e.get("fish_id", -1))
			if v == null:
				v = _new_view(e["kind"], "ally")
				v.place(e["pos"])
		v.unit_id = e["id"]
		v.max_hp = u["max_hp"]
		v.hp = u["hp"]
		v.ghost_hp = u["hp"]
		v.max_mana = u["max_mana"]
		v.mana = u["mana"]
		v.lane = u["lane"]
		v.speed = u["speed"]
		unit_views[e["id"]] = v
		bars.views.append(v)
	else:
		var v := _new_view(e["kind"], "enemy")
		v.place(e["pos"] + Vector2(2.0, 0.0))     # swim in from beyond the glass edge
		v.target = e["pos"]
		v.track = true
		v.unit_id = e["id"]
		v.max_hp = u["max_hp"]
		v.hp = u["hp"]
		v.ghost_hp = u["hp"]
		v.display_name = u["name"]
		v.is_boss = e.get("boss", false)
		unit_views[e["id"]] = v
		bars.views.append(v)
		if v.is_boss:
			bars.boss_view = v
			tank.fluid.ink(e["pos"], 1.5)
			tank.shake(0.6)
		tank.splash_surface(e["pos"].x, 0.8)
		tank.bubbles_at(e["pos"], 6)


func _on_cast(e: Dictionary) -> void:
	var v = unit_views.get(e["id"])
	var pos: Vector2 = e["pos"]
	audio.play("cast", -3.0)
	match e["ability"]:
		"spine_burst":
			if v: v.on_cast(Color(1.0, 0.85, 0.3))
			for i in 8:
				var a := TAU * i / 8.0
				tank.stir(pos, Vector2(cos(a), sin(a)) * 14.0, 0.6)
			tank.shake(0.35)
			_popup(pos + Vector2(0, 0.8), "Spine Burst!", UIKit.SUNBEAM, 26)
		"silk_lash":
			if v: v.on_cast(Color(1.0, 0.5, 0.8))
			tank.stir(pos, Vector2(v.facing if v else 1.0, 0.0) * 18.0, 1.0)
			_popup(pos + Vector2(0, 0.8), "Silk Lash!", Color("#ff9ec0"), 24)
		"mend":
			if v: v.on_cast(Color(0.5, 1.0, 0.6))
			tank.bubbles_at(pos, 8)
		"jackpot":
			if v: v.on_cast(Color(1.0, 0.9, 0.3))
			audio.play("coin")
			_popup(pos + Vector2(0, 0.8), "Jackpot!", UIKit.SUNBEAM, 26)
		"grab":
			var t = unit_views.get(e.get("target", -1))
			if t: t.grabbed = true
			if v: v.on_cast(Color(0.35, 0.02, 0.06))
			_popup(pos + Vector2(0, 0.6), "Grabbed!", UIKit.BLOOD.lightened(0.3), 26)
			tank.shake(0.3)
		"ink":
			tank.fluid.ink(pos, 2.2)
			tank.fluid.ink(pos + Vector2(-2.5, -0.5), 1.6)
			for i in 6:
				tank.stir(pos, Vector2(-1.0, randf_range(-0.6, 0.6)) * 12.0, 1.2)
			narrator.speak("Ink floods the water. They cannot see.")
			audio.play("splash")


func _on_power(e: Dictionary) -> void:
	audio.play("power")
	match e["power"]:
		"tap_glass":
			tank.shake(0.7)
			tank.flash(0.3, Color(0.9, 0.95, 1.0))
			for v in unit_views.values():
				if v.side == "enemy" and not v.dead:
					v._knock += Vector2(1.5, 0)
			tank.splash_surface(0.0, 2.5)
		"bubble_ward":
			var v = unit_views.get(e["target"])
			if v:
				v.on_cast(Color(0.5, 0.9, 1.0))
				tank.bubbles_at(v.target, 18)
		"flake_storm":
			for i in 30:
				tank.bubbles_at(Vector2(randf_range(-7, 2), 4.2), 1)
			audio.play("heal")


func _sync_units() -> void:
	var t := sim.t
	for u in sim.units:
		var v = unit_views.get(u["id"])
		if v == null or not is_instance_valid(v):
			continue
		if u["alive"]:
			v.track = true
			v.sim_vel = u["vel"]
			v.target = u["pos"]
			v.hp = u["hp"]
			v.mana = u["mana"]
			v.grabbed = t < u["grabbed_until"]


func use_power(p: String) -> void:
	if sim == null or _night_over:
		return
	if CombatSim.POWERS[p].get("targeted", false):
		if sim.power_cd[p] > 0.0:
			return
		pending_power = p
		ui.toast("Click a fish to shield it.")
		return
	sim.use_power(p)


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.keycode == KEY_F11:
			var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
			return
		if ev.keycode == KEY_ESCAPE and phase != Phase.MENU:
			ui.toggle_pause()
			return
		if phase == Phase.NIGHT:
			match ev.keycode:
				KEY_Q: use_power("tap_glass")
				KEY_W: use_power("bubble_ward")
				KEY_E: use_power("flake_storm")
				KEY_SPACE: toggle_speed()
		if phase == Phase.DAY:
			match ev.keycode:
				KEY_A, KEY_LEFT: go_view("desk" if day_view == "tank" else "tank")
				KEY_D, KEY_RIGHT: go_view("rack" if day_view == "tank" else "tank")
	if phase == Phase.NIGHT:
		_night_input(ev)
	elif phase == Phase.DAY:
		_day_input(ev)
	if ev is InputEventMouseMotion and (phase == Phase.DAY or phase == Phase.DUSK):
		bars.hover_view = view_at(ev.position, 90.0)


func toggle_speed() -> void:
	sim_speed = 2.0 if sim_speed == 1.0 else 1.0


# ── day: walking the room, dragging bags ───────────────────────────────────────

func _day_input(ev: InputEvent) -> void:
	if _busy:
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			if day_view == "tank":
				var left := tank.screen_from_world(Vector3(-8.4, 0, 1.6)).x
				var right := tank.screen_from_world(Vector3(8.4, 0, 1.6)).x
				if ev.position.x < left:
					go_view("desk")
				elif ev.position.x > right:
					go_view("rack")
			elif day_view == "rack":
				var bag = room.bag_at_screen(tank.camera, ev.position)
				if bag != null:
					var breed: String = bag["breed"]
					if run.coins < run.price(breed):
						ui.toast("Not enough coins for a %s." % db.breeds[breed]["name"])
						audio.play("click")
						return
					_drag = {"kind": "bag", "bag": bag}
					audio.play("bubble")
					ui.set_rack_hint("Drop it into the tank. Drop it on a twin to evolve it.")
		elif _drag.get("kind", "") == "bag":
			_release_bag(ev.position)
	if ev is InputEventMouseMotion:
		if _drag.get("kind", "") == "bag":
			var b: Dictionary = _drag["bag"]
			var w := tank.world_from_screen(ev.position, 2.2)
			var n: Node3D = b["node"]
			n.global_position = n.global_position.lerp(w, 0.6)
			n.rotation.z = clampf(-ev.relative.x * 0.02, -0.5, 0.5)
		elif day_view == "rack":
			var hov = room.bag_at_screen(tank.camera, ev.position)
			for b in room.bags:
				b["mat"].set_shader_parameter("highlight", 1.0 if b == hov else 0.0)
			ui.show_bag_info(hov)


func _release_bag(screen: Vector2) -> void:
	var bag: Dictionary = _drag["bag"]
	_drag = {}
	var w := tank.world_from_screen(screen, 0.0)
	var inside := w.x > -7.8 and w.x < 7.8 and w.y > -4.0 and w.y < 9.0
	var node: Node3D = bag["node"]
	if not inside:
		var tw := create_tween()
		tw.tween_property(node, "position", bag["home"], 0.35).set_trans(Tween.TRANS_BACK)
		tw.parallel().tween_property(node, "rotation:z", 0.0, 0.35)
		ui.set_rack_hint("")
		return
	# a twin under the drop point? evolve instead of adding
	var twin = null
	for v in views.values():
		if v.species == bag["breed"] and not v.dead and tank.screen_from_world(v.position).distance_to(screen) < 150.0:
			twin = v
	var r: Dictionary = run.buy(bag["index"], twin.fish_id if twin != null else -1)
	if not r["ok"]:
		ui.toast(r["reason"])
		var tw2 := create_tween()
		tw2.tween_property(node, "position", bag["home"], 0.35)
		return
	room.bags.erase(bag)
	_drop_bag(node, bag["view"], clampf(w.x, -6.8, 6.8), r)


func _drop_bag(node: Node3D, bag_fish, x: float, r: Dictionary) -> void:
	_busy = true
	ui.set_rack_hint("")
	var top := Tank.TANK.end.y
	node.reparent(self)
	# carry it over the water, then let go
	var lift := create_tween()
	lift.tween_property(node, "global_position", Vector3(x, top + 1.6, 0.3), 0.25 if node.global_position.distance_to(Vector3(x, top + 1.6, 0.3)) < 4.0 else 0.6)
	lift.parallel().tween_property(node, "rotation:z", 0.0, 0.25)
	await lift.finished
	var fall := create_tween()
	fall.tween_property(node, "global_position", Vector3(x, top - 0.3, 0.3), 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await fall.finished
	audio.play("splash")
	audio.play("thud", -8.0)
	tank.splash(x, 1.3)
	var mats: Array = []
	for c in node.get_children():
		if c is MeshInstance3D and c.material_override is ShaderMaterial:
			mats.append(c.material_override)
		if c is Label3D:
			c.visible = false
	var set_dissolve := func(d: float):
		for m in mats:
			m.set_shader_parameter("dissolve", d)
	var sink := create_tween().set_parallel(true)
	sink.tween_property(node, "global_position:y", -2.6, 2.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	sink.tween_property(node, "rotation:z", 0.35, 1.3).set_trans(Tween.TRANS_SINE)
	sink.tween_method(set_dissolve, 0.0, 1.0, 2.6)
	var f: Dictionary = r["fish"]
	# the fish wriggles free after a beat
	await get_tree().create_timer(0.7).timeout
	var p := Vector2(clampf(node.global_position.x, -7.0, 7.0), clampf(node.global_position.y, -3.5, 3.8))
	if is_instance_valid(bag_fish):
		bag_fish.queue_free()
	if r["merged"]:
		var tv = views.get(f["id"])
		if tv:
			tv.on_cast(Color(1.0, 0.9, 0.5))
			tank.bubbles_at(tv.target, 24)
		audio.play("evolve")
		narrator.say("evolve", {"name": f["name"]}, true)
	else:
		var v := _new_view(f["breed"], "ally")
		v.fish_id = f["id"]
		v.place(p)
		v.wander = true
		views[f["id"]] = v
		v.target = p + Vector2(randf_range(-2.0, 2.0), 1.2)
		audio.play("buy")
	for i in 8:
		tank.bubbles_at(Vector2(node.global_position.x, node.global_position.y + 0.6), 3)
		tank.stir(Vector2(node.global_position.x, node.global_position.y), Vector2(0, 3.0), 0.8)
		await get_tree().create_timer(0.22).timeout
	await sink.finished
	node.queue_free()
	_sync_views(true)
	_busy = false
	if phase == Phase.DAY:
		ui.show_day()


# ── night: click, flick, command, feed ─────────────────────────────────────────

func _night_input(ev: InputEvent) -> void:
	if sim == null or _night_over:
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_RIGHT and ev.pressed:
		var w := tank.world_from_screen(ev.position, 0.0)
		if sim.drop_pellet(Vector2(w.x, w.y)):
			_process_events()
		else:
			ui.toast("Food is not ready yet.")
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			if pending_power != "":
				var tv = view_at(ev.position, 110.0, "ally")
				if tv != null and sim.use_power(pending_power, tv.unit_id):
					pending_power = ""
					_process_events()
				return
			if _click_coin(ev.position):
				return
			var e = view_at(ev.position, 80.0, "enemy")
			if e != null:
				sim.player_click(e.unit_id)
				_process_events()
				_drag = {"kind": "enemy", "id": e.unit_id, "from": ev.position, "t": Time.get_ticks_msec()}
				return
			var a = view_at(ev.position, 80.0, "ally")
			if a != null:
				_drag = {"kind": "ally", "id": a.unit_id, "from": ev.position}
				drag_line.points = PackedVector2Array([ev.position, ev.position])
				drag_line.default_color = Color(UIKit.GHOST, 0.9)
				drag_line.visible = true
		else:
			_end_night_drag(ev.position)
	if ev is InputEventMouseMotion and not _drag.is_empty():
		drag_line.visible = true
		drag_line.default_color = Color(UIKit.GHOST, 0.9) if _drag["kind"] == "ally" else Color(UIKit.BLOOD.lightened(0.3), 0.9)
		drag_line.points = PackedVector2Array([_drag["from"], ev.position])


func _end_night_drag(p: Vector2) -> void:
	drag_line.visible = false
	if _drag.is_empty():
		return
	var d: Dictionary = _drag
	_drag = {}
	if d["kind"] == "ally":
		var e = view_at(p, 110.0, "enemy")
		if e != null:
			if not sim.command(d["id"], e.unit_id):
				ui.toast("Your fish can't take another order yet.")
			_process_events()
	elif d["kind"] == "enemy" and p.distance_to(d["from"]) > 40.0:
		var w0 := tank.world_from_screen(d["from"], 0.0)
		var w1 := tank.world_from_screen(p, 0.0)
		var secs := maxf((Time.get_ticks_msec() - d["t"]) / 1000.0, 0.08)
		var impulse := Vector2(w1.x - w0.x, w1.y - w0.y) / secs * 0.6
		if impulse.length() < 8.0:
			impulse = impulse.normalized() * 8.0
		if not sim.flick(d["id"], impulse):
			ui.toast("Your flick is recharging.")
		_process_events()


func _click_coin(p: Vector2) -> bool:
	var best := -1
	var best_d := 70.0
	for id in coin_nodes:
		var dd := tank.screen_from_world(coin_nodes[id].position).distance_to(p)
		if dd < best_d:
			best_d = dd
			best = id
	if best >= 0:
		sim.collect_coin(best)
		_process_events()
		return true
	return false


func view_at(p: Vector2, radius: float, side := "ally"):
	var best = null
	var best_d := radius
	var pool: Array = unit_views.values() if phase == Phase.NIGHT else views.values()
	for v in pool:
		if not is_instance_valid(v) or v.dead or v.side != side or not v.visible:
			continue
		var d := tank.screen_from_world(v.position).distance_to(p)
		if d < best_d:
			best_d = d
			best = v
	return best


# ── coins ──────────────────────────────────────────────────────────────────────

func _spawn_coin(id: int, pos: Vector2) -> void:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.18
	c.bottom_radius = 0.18
	c.height = 0.05
	c.radial_segments = 16
	m.mesh = c
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#e8b44a")
	mat.metallic = 0.9
	mat.roughness = 0.25
	mat.emission_enabled = true
	mat.emission = Color("#a87a20")
	mat.emission_energy_multiplier = 0.6
	m.material_override = mat
	m.rotation.x = PI / 2.0
	add_child(m)
	m.position = Vector3(pos.x, pos.y, 1.0)
	coin_nodes[id] = m
	audio.play("bubble", -8.0)


func _sync_coins() -> void:
	for id in coin_nodes:
		if sim.drifting_coins.has(id):
			var p: Vector2 = sim.drifting_coins[id]["pos"]
			var n: Node3D = coin_nodes[id]
			n.position = n.position.lerp(Vector3(p.x, p.y, 1.0), 0.3)
			n.rotation.y += 0.05


func _clear_coins() -> void:
	for n in coin_nodes.values() + pellet_nodes.values():
		n.queue_free()
	coin_nodes.clear()
	pellet_nodes.clear()


func _spawn_pellet(id: int, pos: Vector2) -> void:
	var m := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.2
	m.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#a8642a")
	mat.roughness = 0.8
	mat.emission_enabled = true
	mat.emission = Color("#3a1a05")
	m.material_override = mat
	add_child(m)
	m.position = Vector3(pos.x, pos.y, 0.6)
	pellet_nodes[id] = m


func _pebble(from: Vector2, to: Vector2) -> void:
	var m := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.08
	sm.height = 0.16
	m.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = UIKit.SUNBEAM
	mat.emission_enabled = true
	mat.emission = UIKit.SUNBEAM
	m.material_override = mat
	add_child(m)
	m.position = Vector3(from.x, from.y, 0.4)
	var tw := create_tween()
	tw.tween_property(m, "position", Vector3(to.x, to.y, 0.4), 0.18)
	tw.tween_callback(m.queue_free)
	audio.play("bubble", -6.0, 1.4)


# ── views ──────────────────────────────────────────────────────────────────────

func _new_view(species: String, side: String) -> FishView:
	var v := FishView.new()
	add_child(v)
	v.setup(species, side, tank)
	v.set_daylight(_daylight)
	return v


func _sync_views(day_wander: bool) -> void:
	# living allies
	var ids := run.fish.map(func(f): return f["id"])
	for id in views.keys():
		if not ids.has(id):
			views[id].queue_free()
			views.erase(id)
	var i := 0
	for f in run.fish:
		var v = views.get(f["id"])
		if v == null:
			v = _new_view(f["breed"], "ally")
			v.fish_id = f["id"]
			v.place(_day_home(i))
			v.position.y = 5.0     # drop in from the surface
			tank.splash_surface(v.home.x, 1.2)
			v.set_scars(f["scars"])
			views[f["id"]] = v
		v.visible = true
		v.track = false
		v.set_ghost(0.0)
		v.wander = day_wander
		v.home = _day_home(i)
		_refresh_view_stats(v, f)
		i += 1
	# skeletons on the gravel
	var sk_ids := run.skeletons.map(func(s): return s["id"])
	for id in bone_views.keys():
		if not sk_ids.has(id):
			var bv = bone_views[id]
			bone_views.erase(id)
			if is_instance_valid(bv):
				var tw := create_tween()
				tw.tween_property(bv, "position:y", -6.0, 0.8)
				tw.tween_callback(bv.queue_free)
	for s in run.skeletons:
		if not bone_views.has(s["id"]):
			var bv := _new_view(s["breed"], "ally")
			bv.lie_as_skeleton(s["x"])
			bone_views[s["id"]] = bv
	# drop enemy leftovers from the night
	for v in unit_views.values():
		if is_instance_valid(v) and v.side == "enemy":
			v.queue_free()
	unit_views.clear()
	bars.views = views.values()
	bars.boss_view = null


func _refresh_view_stats(v: FishView, f: Dictionary) -> void:
	v.display_name = f["name"]
	v.level = f["level"]
	v.evo = f["evo"]
	v.max_hp = run.max_hp(f)
	v.hp = f["hp"]
	v.ghost_hp = f["hp"]
	v.max_mana = 0.0
	v.lane = f["lane"]
	v.speed = float(run.breed_def(f["breed"])["stats"]["speed"])
	v.set_extra_scale(1.0 + 0.12 * f["evo"])
	v.set_tatter(0.15 * f["scars"].size() + (1.0 - f["hp"] / v.max_hp) * 0.6)


func _day_home(i: int) -> Vector2:
	var spots := [Vector2(-4.5, 1.8), Vector2(-1.5, 2.4), Vector2(1.5, 1.4), Vector2(-5.5, -0.6), Vector2(-2.5, -0.2), Vector2(0.8, -0.9), Vector2(3.0, 2.6)]
	return spots[i % spots.size()]


func _park_for_placement() -> void:
	var bench := 0
	for f in run.fish:
		var v = views.get(f["id"])
		if v == null:
			continue
		v.wander = false
		if f["lane"] != "":
			v.target = slot_pos(f["lane"], f["slot"])
			v.set_ghost(0.0)
		else:
			v.target = Vector2(-7.0 + bench * 1.3, 3.7)
			v.set_ghost(0.6)
			bench += 1


func slot_pos(lane: String, slot: int) -> Vector2:
	return Vector2(CombatSim.LANE_X[lane], CombatSim.SLOT_Y[slot])


func _clear_all_views() -> void:
	for v in views.values() + bone_views.values() + unit_views.values() + menu_fish:
		if is_instance_valid(v):
			v.queue_free()
	views.clear()
	bone_views.clear()
	unit_views.clear()
	menu_fish.clear()
	_clear_coins()


# ── helpers ────────────────────────────────────────────────────────────────────

func _unit(id: int) -> Dictionary:
	if sim == null:
		return {}
	for u in sim.units:
		if u["id"] == id:
			return u
	return {}


func _set_daylight(v: float, time: float) -> void:
	var tw := create_tween()
	tw.tween_method(_apply_daylight, _daylight, v, time)


func _apply_daylight(x: float) -> void:
	_daylight = x
	tank.set_daylight(x)
	for fv in get_children():
		if fv is FishView:
			fv.set_daylight(x)


func _hitstop(duration: float, scale: float) -> void:
	Engine.time_scale = scale
	_hitstop_t = duration


func _popup(world: Vector2, text: String, col: Color, size: int) -> void:
	var l := UIKit.label(text, size, UIKit.title_font, col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	var p := tank.screen_from_world(Vector3(world.x, world.y, 0.5))
	l.position = p - Vector2(40, 20) + Vector2(randf_range(-12, 12), 0)
	l.size = Vector2(80, 30)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fx_layer.add_child(l)
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 50.0, 0.9)
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)


func _build_chest() -> Node3D:
	var root := Node3D.new()
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("#5a3a22")
	wood.roughness = 0.8
	var brass := StandardMaterial3D.new()
	brass.albedo_color = UIKit.BRASS
	brass.metallic = 0.85
	brass.roughness = 0.3
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.4, 0.7, 0.9)
	base.mesh = bm
	base.material_override = wood
	root.add_child(base)
	for x in [-0.55, 0.55]:
		var band := MeshInstance3D.new()
		var b2 := BoxMesh.new()
		b2.size = Vector3(0.1, 0.72, 0.92)
		band.mesh = b2
		band.material_override = brass
		band.position.x = x
		root.add_child(band)
	var lid := Node3D.new()
	lid.name = "Lid"
	lid.position = Vector3(0, 0.35, -0.45)
	root.add_child(lid)
	var lm := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.45
	cm.bottom_radius = 0.45
	cm.height = 1.4
	lm.mesh = cm
	lm.material_override = wood
	lm.rotation.z = PI / 2.0
	lm.scale = Vector3(1, 1, 1)
	lm.position = Vector3(0, 0.0, 0.45)
	lid.add_child(lm)
	var glow := OmniLight3D.new()
	glow.name = "Glow"
	glow.light_color = Color("#ffd27a")
	glow.light_energy = 0.0
	glow.omni_range = 5.0
	glow.position = Vector3(0, 0.6, 0.3)
	root.add_child(glow)
	return root


func _remove_chest() -> void:
	if chest != null and is_instance_valid(chest):
		chest.queue_free()
	chest = null
