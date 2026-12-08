extends RefCounted
## Night combat as pure logic — no nodes, no rendering, deterministic per seed.
##
## Space: x runs −8 (back glass, ally side) … +8 (enemy entry), y −4.5 (floor) … +4.5 (surface).
## Every creature is a steered body with velocity: fish fly "dogfights" according to a style
## (dogfighter, interceptor, medic, kiter for allies; pack, drifter, boss for invaders).
## Lanes are patrol zones: allies start in their lane and are softly pulled back toward it.
##
## The player acts through: click damage, Tank Powers, drag-to-command, food pellets, flicks,
## and clicking drifting coins. All of it is resolved here so headless runs match live play.
##
## `events` is an append-only log the presentation replays (spawn, attack, hit, miss, heal, cast,
## death, coin, coin_drop, coin_rot, wave, power, command, pellet, pellet_eaten, flick, slam, shot, end).

const LANE_X := {"back": -5.5, "mid": -3.5, "front": -1.5}
const SLOT_Y := [1.7, -1.7, 0.0]
const BOUNDS := Rect2(-7.6, -4.1, 15.2, 8.3)
const DT := 0.05
const MAX_TIME := 240.0
const CRIT_CHANCE := 0.1
const CRIT_MULT := 1.75
const PASSIVE_MANA := 4.0
const MANA_ON_ATTACK := 10.0
const MANA_PER_DAMAGE_TAKEN := 0.5
const COIN_RAIN_EVERY := 6.0
const COIN_COLLECT_RATE := 0.75
const SEPARATION := 1.3
const BODY_BLOCK := 1.6
const ACCEL := {"dogfighter": 14.0, "interceptor": 7.0, "medic": 16.0, "kiter": 10.0, "pack": 12.0, "drifter": 2.5, "boss": 3.0}

const POWERS := {
	"tap_glass": {"name": "Tap the Glass", "cooldown": 14.0, "text": "Stun every invader for 1.5s."},
	"bubble_ward": {"name": "Bubble Ward", "cooldown": 16.0, "text": "Shield one fish for 50 damage.", "targeted": true},
	"flake_storm": {"name": "Flake Storm", "cooldown": 24.0, "text": "Heal every fish for 25."},
}
const PELLET_COOLDOWN := 6.0
const COMMAND_COOLDOWN := 3.0
const FLICK_COOLDOWN := 5.0
const CLICK_INTERVAL := 0.15

var rng := RandomNumberGenerator.new()
var units: Array = []
var events: Array = []
var frames: Array = []
var record_frames := false
var t := 0.0
var coins := 0
var finished := false
var outcome := ""
var mods: Dictionary = {}

var auto_collect := true
var drifting_coins: Dictionary = {}     # id -> {pos, value, age}
var pellets: Dictionary = {}            # id -> {pos}
var power_cd: Dictionary = {"tap_glass": 0.0, "bubble_ward": 0.0, "flake_storm": 0.0}
var action_cd: Dictionary = {"pellet": 0.0, "command": 0.0, "flick": 0.0, "click": 0.0}

var _content
var _waves: Array = []
var _next_wave := 0
var _next_id := 1
var _next_coin_id := 1
var _next_pellet_id := 1
var _ink_until := -1.0
var _ink_miss := 0.0
var _next_rain := COIN_RAIN_EVERY
var _frame_clock := 0.0
var _clicks := 0
var _player := {"id": -2, "side": "player", "kind": "player", "kills": 0, "innate": "", "xp": {}, "pos": Vector2.ZERO}


# ── setup ──────────────────────────────────────────────────────────────────────

## team: Array of { breed, lane, slot, name, fish_id, hp, level, evo, ailments, items(effects dict), stat_mult }
func setup(content_db, team: Array, night_def: Dictionary, seed_value: int, card_mods: Dictionary = {}, start_coins: int = 0) -> void:
	_content = content_db
	rng.seed = seed_value
	mods = card_mods
	coins = start_coins
	_waves = night_def.get("waves", []).duplicate(true)
	_waves.sort_custom(func(a, b): return float(a["at"]) < float(b["at"]))
	for member in team:
		var def: Dictionary = _content.breeds.get(member["breed"], {})
		if def.is_empty():
			push_error("CombatSim: unknown breed %s" % member["breed"])
			continue
		var lane: String = member.get("lane", def.get("preferred_lane", "mid"))
		var pos := Vector2(LANE_X.get(lane, -3.5), SLOT_Y[int(member.get("slot", 0)) % SLOT_Y.size()])
		var u := _make_unit("ally", member["breed"], def, pos, member)
		u["lane"] = lane
		u["fish_id"] = int(member.get("fish_id", -1))
		if member.has("name"):
			u["name"] = member["name"]
		u["mana"] = u["max_mana"] * float(mods.get("start_mana", 0.0))
		if member.get("ailments", []).has("lethargy"):
			u["mana"] = 0.0
		if member.has("hp"):
			u["hp"] = clampf(float(member["hp"]), 1.0, u["max_hp"])
		units.append(u)
		_emit("spawn", {"id": u["id"], "side": "ally", "kind": u["kind"], "pos": pos, "lane": lane, "fish_id": u["fish_id"]})
	if mods.has("champion_mult"):
		var best = null
		for u in units:
			if best == null or u["level"] > best["level"]:
				best = u
		if best != null:
			best["champion"] = true
			best["max_hp"] *= float(mods["champion_mult"])
			best["hp"] *= float(mods["champion_mult"])
			best["atk"] *= float(mods["champion_mult"])
	if mods.get("extra_wave", false) and not _waves.is_empty():
		var last: Dictionary = _waves[-1].duplicate(true)
		last["at"] = float(last["at"]) + 22.0
		_waves.append(last)


## Ally stats at a level / evolution / ailments / items (shared with RunState for display).
static func ally_stats(def: Dictionary, level: int, evo: int, ailments: Array, card_mods: Dictionary, item_fx: Dictionary = {}) -> Dictionary:
	var s: Dictionary = def.get("stats", {})
	var grow := (1.0 + 0.06 * (level - 1)) * (1.0 + 0.35 * evo)
	var hp := float(s["hp"]) * grow * float(card_mods.get("hp_mult", 1.0)) * float(item_fx.get("hp_mult", 1.0))
	if ailments.has("fin_rot"):
		hp *= 0.85
	var interval := float(s["interval"]) * (1.15 if ailments.has("ich") else 1.0) * float(card_mods.get("interval_mult", 1.0)) * float(item_fx.get("interval_mult", 1.0))
	var atk := float(s["atk"]) * grow * float(card_mods.get("atk_mult", 1.0)) * float(card_mods.get("decor_mult", 1.0)) * float(item_fx.get("atk_mult", 1.0))
	return {"hp": hp, "atk": atk, "interval": interval, "miss": 0.2 if ailments.has("cloudy_eye") else 0.0,
		"speed": float(s["speed"]) * float(item_fx.get("speed_mult", 1.0)), "armor": float(s.get("armor", 0.0)) + float(item_fx.get("armor_add", 0.0))}


func _make_unit(side: String, kind: String, def: Dictionary, pos: Vector2, member: Dictionary = {}) -> Dictionary:
	var s: Dictionary = def.get("stats", {})
	var max_hp := float(s["hp"])
	var atk := float(s["atk"])
	var interval := float(s["interval"])
	var speed := float(s["speed"])
	var armor := float(s.get("armor", 0.0))
	var miss := 0.0
	var level := int(member.get("level", 1))
	var evo := int(member.get("evo", 0))
	var fx: Dictionary = member.get("items", {})
	if side == "ally":
		var st := ally_stats(def, level, evo, member.get("ailments", []), mods, fx)
		max_hp = st["hp"]
		atk = st["atk"]
		interval = st["interval"]
		miss = st["miss"]
		speed = st["speed"]
		armor = st["armor"]
		if member.has("stat_mult"):
			max_hp *= float(member["stat_mult"])
			atk *= float(member["stat_mult"])
	elif mods.has("enemy_hp_mult") and not def.get("boss", false):
		max_hp *= float(mods["enemy_hp_mult"])
	var style: String = def.get("style", def.get("ai", "dogfighter"))
	if style == "rusher":
		style = "pack"
	if style == "boss_inkwell":
		style = "boss"
	var u := {
		"id": _next_id, "side": side, "kind": kind, "name": def.get("name", kind),
		"hp": max_hp, "max_hp": max_hp, "atk": atk, "miss": miss, "level": level, "evo": evo,
		"interval": interval, "range": float(s["range"]), "speed": speed,
		"leash": float(s.get("leash", 99.0)), "armor": armor,
		"aoe": float(s.get("aoe", 0.0)), "mana": 0.0, "max_mana": float(s.get("mana", 0.0)),
		"pos": pos, "home": pos, "vel": Vector2.ZERO, "cd": rng.randf() * interval, "alive": true, "lane": "",
		"style": style, "state": "approach", "state_t": rng.randf_range(0.5, 1.5), "orbit": 1.0 if rng.randf() < 0.5 else -1.0,
		"innate": def.get("innate", ""), "ability": def.get("ability", ""), "role": def.get("role", ""),
		"bounty": int(def.get("bounty", 0)), "boss": bool(def.get("boss", false)),
		"abilities": def.get("abilities", {}), "timers": {},
		"xp": {"dealt": 0.0, "tanked": 0.0, "healed": 0.0}, "kills": 0,
		"grabbed_until": -1.0, "grabbed_by": -1, "grab_tick": 0.0, "coin_cd": 0.0,
		"stunned_until": -1.0, "shield": 0.0, "shield_until": -1.0, "champion": false, "fish_id": -1,
		"forced_target": -1, "forced_until": -1.0, "boost_until": -1.0, "frenzy_until": -1.0,
		"bleed_until": -1.0, "bleed_dps": 0.0, "flung_until": -1.0, "flung_hits": [],
		"mana_mult": float(fx.get("mana_mult", 1.0)), "lifesteal": float(fx.get("lifesteal", 0.0)),
		"coin_on_hit": float(fx.get("coin_on_hit", 0.0)), "thorns": float(fx.get("thorns", 0.0)),
	}
	_next_id += 1
	for ab in u["abilities"]:
		u["timers"][ab] = float(u["abilities"][ab].get("every", 10.0))
	return u


# ── main loop ──────────────────────────────────────────────────────────────────

func run() -> Dictionary:
	while not finished:
		step()
	return result()


func step() -> void:
	if finished:
		return
	t += DT
	_spawn_due()
	_coin_rain()
	_drift_coins()
	_drift_pellets()
	for k in power_cd:
		power_cd[k] = maxf(power_cd[k] - DT, 0.0)
	for k in action_cd:
		action_cd[k] = maxf(action_cd[k] - DT, 0.0)
	for u in units.duplicate():
		if u["alive"]:
			_tick(u)
	if record_frames:
		_frame_clock += DT
		if _frame_clock >= 0.1 - 0.0001:
			_frame_clock = 0.0
			_snapshot()
	_check_end()


func result() -> Dictionary:
	var allies := units.filter(func(u): return u["side"] == "ally" and u["kind"] != "skeleton")
	var survivors := allies.filter(func(u): return u["alive"])
	var fish := []
	for u in allies:
		fish.append({
			"id": u["id"], "fish_id": u["fish_id"], "kind": u["kind"], "name": u["name"], "lane": u["lane"], "pos": u["pos"],
			"alive": u["alive"], "hp": u["hp"], "max_hp": u["max_hp"],
			"xp": _xp_total(u), "xp_parts": u["xp"].duplicate(), "kills": u["kills"],
		})
	return {
		"outcome": outcome, "time": snappedf(t, 0.01), "coins": coins,
		"survivors": survivors.size(), "team_size": allies.size(), "fish": fish,
		"events": events.size(),
	}


# ── per-unit behaviour ─────────────────────────────────────────────────────────

func _tick(u: Dictionary) -> void:
	var ally: bool = u["side"] == "ally"
	if ally and u["max_mana"] > 0.0:
		u["mana"] = minf(u["mana"] + PASSIVE_MANA * u["mana_mult"] * DT, u["max_mana"])
	if ally and mods.get("thermal_vent", false) and u["hp"] < u["max_hp"]:
		u["hp"] = minf(u["hp"] + 1.0 * DT, u["max_hp"])
	if not ally and mods.get("boil", false) and u["pos"].x < LANE_X["front"] + 1.5:
		_tick_damage(u, 3.0, "boil")
	if t < u["bleed_until"]:
		_tick_damage(u, u["bleed_dps"], "bleed")
	if not u["alive"]:
		return

	# Flung by the player: ballistic until it slows or hits the glass.
	if t < u["flung_until"]:
		_fly_flung(u)
		return

	# Held by a tentacle: takes damage over time, cannot act.
	if t < u["grabbed_until"]:
		u["grab_tick"] += DT
		var holder = _unit(u["grabbed_by"])
		if holder != null and holder["alive"]:
			u["pos"] = u["pos"].lerp(holder["pos"] + Vector2(-1.2, -0.4), 0.08)
			if u["grab_tick"] >= 0.5:
				u["grab_tick"] = 0.0
				_damage(holder, u, float(holder["abilities"]["grab"].get("dps", 6.0)) * 0.5, false, "grab")
		else:
			u["grabbed_until"] = -1.0
		u["vel"] = Vector2.ZERO
		return

	if t < u["stunned_until"]:
		u["vel"] *= 0.9
		_integrate(u, Vector2.ZERO, 4.0)
		return

	if u["boss"]:
		_boss_abilities(u)

	if u["ability"] == "mend" and u["mana"] >= u["max_mana"]:
		_cast(u, null)

	var target = _current_target(u)
	var desired := _desired_velocity(u, target)
	_integrate(u, desired, ACCEL.get(u["style"], 10.0))

	if target == null:
		return
	var dist: float = u["pos"].distance_to(target["pos"])
	if u["max_mana"] > 0.0 and u["mana"] >= u["max_mana"]:
		if _cast(u, target):
			return
	u["cd"] -= DT
	if u["cd"] <= 0.0 and dist <= u["range"] + 0.2:
		u["cd"] = u["interval"] * (0.7 if t < u["frenzy_until"] else 1.0)
		_attack(u, target)
		if u["style"] == "dogfighter" or u["style"] == "pack":
			u["state"] = "peel" if u["style"] == "dogfighter" else "circle"
			u["state_t"] = rng.randf_range(0.5, 0.9) if u["style"] == "dogfighter" else rng.randf_range(0.8, 1.6)
			u["orbit"] = 1.0 if rng.randf() < 0.5 else -1.0


## Where this creature wants to go, by flight style.
func _desired_velocity(u: Dictionary, target) -> Vector2:
	var pos: Vector2 = u["pos"]
	var spd: float = u["speed"] * (1.3 if t < u["boost_until"] else 1.0)
	var d := Vector2.ZERO
	u["state_t"] -= DT
	var lure = _pellet_lure(u)
	if lure != null:
		d = (lure - pos).normalized() * spd
	elif target == null:
		# patrol: lazy figure-eights around the lane (allies) or swim toward the fish (invaders)
		if u["side"] == "ally":
			var wob := Vector2(cos(t * 0.9 + u["id"]) * 1.2, sin(t * 1.7 + u["id"]) * 0.8)
			d = (u["home"] + wob - pos) * 1.5
			d = d.limit_length(spd * 0.5)
		else:
			d = Vector2(-spd * 0.6, sin(t + u["id"]) * 0.5)
	else:
		var tp: Vector2 = target["pos"]
		var to := tp - pos
		var dist := to.length()
		var dir := to / maxf(dist, 0.001)
		var side_dir: Vector2 = Vector2(-dir.y, dir.x) * float(u["orbit"])
		match u["style"]:
			"dogfighter":
				if u["state"] == "peel":
					# break away on a curve, then loop back for another pass
					d = (side_dir * 0.85 - dir * 0.5).normalized() * spd
					if u["state_t"] <= 0.0:
						u["state"] = "approach"
				else:
					var lead: Vector2 = tp + target["vel"] * 0.25
					d = (lead - pos).normalized() * spd
			"interceptor":
				# put the body between invaders and the back line, ram whoever comes close
				if dist < 3.5:
					d = dir * spd
				else:
					var guard: Vector2 = u["home"].lerp(tp, 0.35)
					d = (guard - pos).limit_length(spd)
			"medic":
				var patient = _most_hurt_ally(u)
				var anchor: Vector2 = patient["pos"] + Vector2(-0.7, 0.5) if patient != null else u["home"]
				d = (anchor - pos) * 2.0
				var threat = _nearest(_foes(u), pos)
				if threat != null and threat["pos"].distance_to(pos) < 1.8:
					d += (pos - threat["pos"]).normalized() * spd * 1.2
				d = d.limit_length(spd)
			"kiter":
				var keep: float = u["range"] * 0.85
				if dist < keep * 0.7:
					d = (-dir + side_dir * 0.6).normalized() * spd
				elif dist > u["range"]:
					d = dir * spd * 0.8
				else:
					d = side_dir * spd * 0.7
			"pack":
				if u["state"] == "circle":
					var radial := (dist - 1.8) * dir
					d = (side_dir * spd + radial * 2.0).limit_length(spd)
					if u["state_t"] <= 0.0:
						u["state"] = "approach"
				else:
					d = dir * spd * 1.15
			"drifter":
				d = dir * spd + Vector2(0, sin(t * 1.3 + u["id"]) * 0.6)
			"boss":
				d = dir * spd if dist > u["range"] * 0.8 else side_dir * spd * 0.3
			_:
				d = dir * spd
	# soft leash to the lane for allies
	if u["side"] == "ally":
		var off: Vector2 = pos - u["home"]
		var over: float = off.length() - u["leash"]
		if over > 0.0:
			d = d.lerp(-off.normalized() * spd, clampf(over / 1.5, 0.0, 1.0))
	# separation from everyone nearby
	for o in units:
		if o == u or not o["alive"]:
			continue
		var away: Vector2 = pos - o["pos"]
		var l := away.length()
		if l < SEPARATION and l > 0.001:
			d += away / l * (SEPARATION - l) * 9.0
	# keep off the glass
	if pos.x < BOUNDS.position.x + 0.6: d.x += 3.0
	if pos.x > BOUNDS.end.x - 0.6: d.x -= 3.0
	if pos.y < BOUNDS.position.y + 0.5: d.y += 3.0
	if pos.y > BOUNDS.end.y - 0.5: d.y -= 3.0
	return d


func _integrate(u: Dictionary, desired: Vector2, accel: float) -> void:
	var v: Vector2 = u["vel"].move_toward(desired, accel * DT)
	var max_spd: float = u["speed"] * 1.4 * (1.3 if t < u["boost_until"] else 1.0)
	v = v.limit_length(max_spd)
	u["vel"] = v
	u["pos"] = _clamp_to_tank(u["pos"] + v * DT)


func _fly_flung(u: Dictionary) -> void:
	var p: Vector2 = u["pos"] + u["vel"] * DT
	var spd: float = u["vel"].length()
	var hit_wall := p.x < BOUNDS.position.x or p.x > BOUNDS.end.x or p.y < BOUNDS.position.y or p.y > BOUNDS.end.y
	if mods.get("bowling", false):
		for o in _friends(u):
			if o != u and not u["flung_hits"].has(o["id"]) and o["pos"].distance_to(p) < 0.9:
				u["flung_hits"].append(o["id"])
				_damage(_player, o, 12.0, false, "bowling")
				o["vel"] += u["vel"] * 0.5
	if hit_wall and spd > 4.0:
		var dmg := float(mods.get("flick_damage", 10.0)) * clampf(spd / 10.0, 0.6, 1.6)
		u["flung_until"] = -1.0
		u["stunned_until"] = t + 1.2 * (2.0 if mods.get("concussion", false) else 1.0)
		_emit("slam", {"id": u["id"], "pos": _clamp_to_tank(p), "speed": snappedf(spd, 0.1)})
		_damage(_player, u, dmg, spd > 12.0, "flick")
		u["vel"] = -u["vel"] * 0.2
	u["pos"] = _clamp_to_tank(p)
	u["vel"] *= 0.97
	if spd < 2.0:
		u["flung_until"] = -1.0


func _clamp_to_tank(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, BOUNDS.position.x, BOUNDS.end.x), clampf(p.y, BOUNDS.position.y, BOUNDS.end.y))


# ── targeting ──────────────────────────────────────────────────────────────────

func _foes(u: Dictionary) -> Array:
	var other := "enemy" if u["side"] == "ally" else "ally"
	return units.filter(func(x): return x["alive"] and x["side"] == other)


func _friends(u: Dictionary) -> Array:
	return units.filter(func(x): return x["alive"] and x["side"] == u["side"])


func _nearest(list: Array, p: Vector2):
	var best = null
	var bd := INF
	for x in list:
		var d: float = x["pos"].distance_to(p)
		if d < bd:
			bd = d
			best = x
	return best


func _most_hurt_ally(u: Dictionary):
	var best = null
	var bf := 0.98
	for a in _friends(u):
		if a == u:
			continue
		var f: float = a["hp"] / a["max_hp"]
		if f < bf:
			bf = f
			best = a
	return best


func _current_target(u: Dictionary):
	if u["forced_target"] >= 0 and t < u["forced_until"]:
		var f = _unit(u["forced_target"])
		if f != null and f["alive"]:
			return f
		u["forced_target"] = -1
	return _pick_target(u)


func _pick_target(u: Dictionary):
	var foes := _foes(u)
	if foes.is_empty():
		return null
	var best = null
	var best_score := INF
	for f in foes:
		var d: float = u["pos"].distance_to(f["pos"])
		var score := d
		match u["style"]:
			"pack":
				score = f["hp"] / 10.0 + d * 0.8
			"interceptor":
				score = f["pos"].x * 0.6 + d          # whoever is deepest into our side
			"dogfighter":
				score = d - (2.0 if u["innate"] == "rival" and f["max_hp"] >= 100.0 else 0.0)
		if u["side"] == "enemy" and f["role"] == "tank" and d <= BODY_BLOCK:
			score -= 100.0
		if score < best_score:
			best_score = score
			best = f
	return best


# ── combat ─────────────────────────────────────────────────────────────────────

func _attack(u: Dictionary, target: Dictionary) -> void:
	if u["side"] == "ally" and ((t < _ink_until and rng.randf() < _ink_miss) or rng.randf() < u["miss"]):
		_emit("miss", {"src": u["id"], "dst": target["id"], "pos": target["pos"]})
		return
	var dmg: float = u["atk"] * (1.4 if t < u["frenzy_until"] else 1.0)
	if u["innate"] == "rival":
		var top = _foes(u).reduce(func(a, b): return a if a["max_hp"] >= b["max_hp"] else b)
		if top == target:
			dmg *= 1.3
	var crit := rng.randf() < CRIT_CHANCE
	if crit:
		dmg *= CRIT_MULT
	_emit("attack", {"src": u["id"], "dst": target["id"], "ranged": u["range"] > 2.0})
	if u["range"] > 2.0:
		_emit("shot", {"src": u["id"], "from": u["pos"], "to": target["pos"]})
	if u["aoe"] > 0.0:
		for f in _foes(u):
			if f["pos"].distance_to(u["pos"]) <= u["aoe"]:
				_damage(u, f, dmg, crit, "attack")
	else:
		_damage(u, target, dmg, crit, "attack")
		if target["alive"]:
			target["vel"] += (target["pos"] - u["pos"]).normalized() * (2.5 if crit else 1.2)
	if u["side"] == "ally":
		u["mana"] = minf(u["mana"] + MANA_ON_ATTACK * u["mana_mult"], u["max_mana"])


func _damage(src: Dictionary, dst: Dictionary, amount: float, crit: bool, source: String) -> void:
	if not dst["alive"]:
		return
	var armor: float = dst["armor"]
	if dst["innate"] == "inflate" and dst["hp"] < dst["max_hp"] * 0.5:
		armor += 0.4
	var raw := amount * (1.0 - clampf(armor, 0.0, 0.9))
	if dst["shield"] > 0.0 and t < dst["shield_until"]:
		var absorbed := minf(raw, dst["shield"])
		dst["shield"] -= absorbed
		raw -= absorbed
		_emit("shield_hit", {"dst": dst["id"], "absorbed": snappedf(absorbed, 0.1), "left": snappedf(dst["shield"], 0.1), "pos": dst["pos"]})
		if raw <= 0.0:
			return
	var dealt := minf(raw, dst["hp"])
	dst["hp"] -= dealt
	if src["side"] == "ally":
		src["xp"]["dealt"] += dealt
		if src["lifesteal"] > 0.0 and src["alive"]:
			var heal := minf(dealt * src["lifesteal"], src["max_hp"] - src["hp"])
			if heal > 0.0:
				src["hp"] += heal
				src["xp"]["healed"] += heal
				_emit("heal", {"src": src["id"], "dst": src["id"], "amount": snappedf(heal, 0.1), "hp": snappedf(src["hp"], 0.1), "pos": src["pos"]})
		if src["coin_on_hit"] > 0.0 and rng.randf() < src["coin_on_hit"]:
			_drop_coin(dst["pos"], 1)
	if dst["side"] == "ally":
		dst["xp"]["tanked"] += dealt
		dst["mana"] = minf(dst["mana"] + dealt * MANA_PER_DAMAGE_TAKEN * dst["mana_mult"], dst["max_mana"])
	_emit("hit", {"src": src["id"], "dst": dst["id"], "amount": snappedf(dealt, 0.1), "crit": crit,
		"source": source, "hp": snappedf(dst["hp"], 0.1), "max_hp": dst["max_hp"], "pos": dst["pos"]})
	if dst["innate"] == "lucky_scales" and t >= dst["coin_cd"]:
		dst["coin_cd"] = t + 0.6
		_gain_coins(1, dst["pos"], "lucky_scales")
	if dst["thorns"] > 0.0 and src["side"] == "enemy" and source == "attack":
		_damage(dst, src, dst["thorns"], false, "thorns")
	if dst["hp"] <= 0.001:
		_die(dst, src)


func _tick_damage(u: Dictionary, dps: float, source: String) -> void:
	u["hp"] -= dps * DT
	if fmod(t, 0.5) < DT:
		_emit("hit", {"src": -1, "dst": u["id"], "amount": snappedf(dps * 0.5, 0.1), "crit": false, "source": source,
			"hp": snappedf(u["hp"], 0.1), "max_hp": u["max_hp"], "pos": u["pos"]})
	if u["hp"] <= 0.001:
		_die(u, _player)


func _heal(src: Dictionary, dst: Dictionary, amount: float) -> void:
	var healed := minf(amount, dst["max_hp"] - dst["hp"])
	if healed <= 0.0:
		return
	dst["hp"] += healed
	if src["side"] == "ally":
		src["xp"]["healed"] += healed
	_emit("heal", {"src": src["id"], "dst": dst["id"], "amount": snappedf(healed, 0.1), "hp": snappedf(dst["hp"], 0.1), "pos": dst["pos"]})


func _die(u: Dictionary, killer: Dictionary) -> void:
	if not u["alive"]:
		return
	u["alive"] = false
	u["hp"] = 0.0
	killer["kills"] = killer.get("kills", 0) + 1
	_emit("death", {"id": u["id"], "side": u["side"], "kind": u["kind"], "killer": killer["id"], "pos": u["pos"],
		"skeleton": u["side"] == "ally"})
	for other in units:
		if other["grabbed_by"] == u["id"]:
			other["grabbed_until"] = -1.0
	if u["side"] == "enemy" and u["bounty"] > 0:
		_gain_coins(int(round(u["bounty"] * float(mods.get("bounty_mult", 1.0)))) + int(mods.get("bounty_add", 0)), u["pos"], "bounty")
	if u["side"] == "ally" and u["champion"]:
		for other in units:
			if other["side"] == "ally" and other["alive"]:
				_damage(u, other, other["max_hp"] * float(mods.get("champion_death_damage", 0.3)), false, "glass_heart")
	if u["side"] == "ally" and mods.has("skeleton_fighters") and u["kind"] != "skeleton":
		_raise_skeleton(u)


func _gain_coins(n: int, pos: Vector2, source: String) -> void:
	coins += n
	_emit("coin", {"amount": n, "pos": pos, "source": source, "total": coins})


# ── abilities ──────────────────────────────────────────────────────────────────

func _cast(u: Dictionary, target) -> bool:
	match u["ability"]:
		"spine_burst":
			var hit := false
			for f in _foes(u):
				if f["pos"].distance_to(u["pos"]) <= 2.2:
					hit = true
					_damage(u, f, u["atk"] * 2.5, false, "spine_burst")
					f["vel"] += (f["pos"] - u["pos"]).normalized() * 9.0
			if not hit:
				return false
		"silk_lash":
			var near := _foes(u).filter(func(f): return f["pos"].distance_to(u["pos"]) <= 3.0)
			if near.is_empty():
				return false
			near.sort_custom(func(a, b): return a["pos"].distance_to(u["pos"]) < b["pos"].distance_to(u["pos"]))
			for f in near.slice(0, 3):
				_damage(u, f, u["atk"] * 1.6, false, "silk_lash")
		"mend":
			var hurt := _friends(u).filter(func(f): return f["hp"] < f["max_hp"] - 5.0)
			if hurt.is_empty():
				return false
			hurt.sort_custom(func(a, b): return a["hp"] / a["max_hp"] < b["hp"] / b["max_hp"])
			_heal(u, hurt[0], 40.0)
		"jackpot":
			if target == null:
				return false
			_damage(u, target, u["atk"] * (2.0 + coins / 40.0), true, "jackpot")
		_:
			return false
	u["mana"] = 0.0
	_emit("cast", {"id": u["id"], "ability": u["ability"], "pos": u["pos"]})
	return true


func _boss_abilities(u: Dictionary) -> void:
	for ab in u["abilities"]:
		var spec: Dictionary = u["abilities"][ab]
		u["timers"][ab] -= DT
		if u["timers"][ab] > 0.0:
			continue
		u["timers"][ab] = float(spec.get("every", 10.0))
		match ab:
			"grab":
				var prey := _foes(u).filter(func(f): return t >= f["grabbed_until"])
				if prey.is_empty():
					continue
				prey.sort_custom(func(a, b): return a["hp"] < b["hp"])
				prey[0]["grabbed_until"] = t + float(spec.get("duration", 4.0))
				prey[0]["grabbed_by"] = u["id"]
				_emit("cast", {"id": u["id"], "ability": "grab", "target": prey[0]["id"], "pos": prey[0]["pos"]})
			"ink":
				_ink_until = t + float(spec.get("duration", 5.0))
				_ink_miss = float(spec.get("miss", 0.4))
				_emit("cast", {"id": u["id"], "ability": "ink", "pos": u["pos"]})


func _raise_skeleton(u: Dictionary) -> void:
	var def := {"name": u["name"] + "'s bones", "style": "dogfighter", "stats": {"hp": u["max_hp"] * float(mods["skeleton_fighters"]),
		"atk": u["atk"] * float(mods["skeleton_fighters"]), "interval": 1.0, "range": 1.0, "speed": 3.2, "leash": 5.0, "mana": 0}}
	var sk := _make_unit("ally", "skeleton", def, u["pos"])
	sk["max_hp"] = def["stats"]["hp"]
	sk["hp"] = sk["max_hp"]
	sk["atk"] = def["stats"]["atk"]
	sk["home"] = u["home"]
	sk["lane"] = u["lane"]
	units.append(sk)
	_emit("spawn", {"id": sk["id"], "side": "ally", "kind": "skeleton", "pos": u["pos"], "lane": u["lane"], "from": u["id"]})


# ── player actions ─────────────────────────────────────────────────────────────

## Clicked an invader. Returns true if the click landed.
func player_click(enemy_id: int) -> bool:
	var e = _unit(enemy_id)
	if e == null or not e["alive"] or e["side"] != "enemy" or action_cd["click"] > 0.0 or finished:
		return false
	action_cd["click"] = CLICK_INTERVAL
	_clicks += 1
	_damage(_player, e, float(mods.get("click_damage", 2.0)), false, "click")
	if e["alive"]:
		e["vel"] += Vector2(1.5, 0.0)
		if mods.get("nail_tap", false) and _clicks % 4 == 0:
			e["stunned_until"] = t + 1.0
			_emit("stun", {"id": e["id"], "pos": e["pos"]})
		if mods.get("glass_shard", false):
			e["bleed_until"] = t + 3.0
			e["bleed_dps"] = 2.0
	if mods.get("gold_rush", false) and _clicks % 6 == 0:
		_drop_coin(e["pos"], 2)
	return true


## Drag from an ally to an invader: that fish hunts it for 6 seconds.
func command(ally_id: int, enemy_id: int) -> bool:
	var a = _unit(ally_id)
	var e = _unit(enemy_id)
	if a == null or e == null or not a["alive"] or not e["alive"] or a["side"] != "ally" or e["side"] != "enemy":
		return false
	if action_cd["command"] > 0.0:
		return false
	action_cd["command"] = COMMAND_COOLDOWN
	a["forced_target"] = enemy_id
	a["forced_until"] = t + 6.0
	a["leash"] = maxf(a["leash"], 6.0)
	a["state"] = "approach"
	_emit("command", {"id": ally_id, "target": enemy_id})
	return true


func pellet_cooldown() -> float:
	return maxf(PELLET_COOLDOWN - float(mods.get("feeder_level", 0)), 2.5)


## Drop a food pellet into open water.
func drop_pellet(pos: Vector2) -> bool:
	if action_cd["pellet"] > 0.0 or finished:
		return false
	action_cd["pellet"] = pellet_cooldown()
	var id := _next_pellet_id
	_next_pellet_id += 1
	pellets[id] = {"pos": _clamp_to_tank(pos)}
	_emit("pellet", {"pellet": id, "pos": pellets[id]["pos"]})
	return true


## Fling an invader: impulse in world units/second.
func flick(enemy_id: int, impulse: Vector2) -> bool:
	var e = _unit(enemy_id)
	if e == null or not e["alive"] or e["side"] != "enemy" or action_cd["flick"] > 0.0 or finished:
		return false
	action_cd["flick"] = FLICK_COOLDOWN
	e["vel"] = impulse.limit_length(18.0 if not e["boss"] else 6.0)
	e["flung_until"] = t + 1.5
	e["flung_hits"] = []
	e["grabbed_until"] = -1.0
	_emit("flick", {"id": enemy_id, "pos": e["pos"], "vel": e["vel"]})
	return true


func _pellet_lure(u: Dictionary):
	if u["side"] != "ally" or pellets.is_empty() or u["forced_target"] >= 0:
		return null
	for id in pellets:
		var p: Vector2 = pellets[id]["pos"]
		if p.distance_to(u["pos"]) < 4.0:
			return p
	return null


func _drift_pellets() -> void:
	for id in pellets.keys():
		var p: Dictionary = pellets[id]
		p["pos"].y -= 0.55 * DT
		p["pos"].x += sin(t * 2.0 + id) * 0.1 * DT
		var eater = null
		for a in units:
			if a["alive"] and a["side"] == "ally" and a["pos"].distance_to(p["pos"]) < 0.55:
				eater = a
				break
		if eater != null:
			pellets.erase(id)
			var amount := 12.0 + 6.0 * float(mods.get("feeder_level", 0)) + (20.0 if mods.get("hearty_flakes", false) else 0.0)
			var healed := minf(amount, eater["max_hp"] - eater["hp"])
			eater["hp"] += healed
			eater["boost_until"] = t + 3.0
			if mods.get("frenzy_food", false):
				eater["frenzy_until"] = t + 5.0
			_emit("pellet_eaten", {"pellet": id, "id": eater["id"], "pos": p["pos"]})
			_emit("heal", {"src": -1, "dst": eater["id"], "amount": snappedf(healed, 0.1), "hp": snappedf(eater["hp"], 0.1), "pos": eater["pos"]})
		elif p["pos"].y <= BOUNDS.position.y:
			pellets.erase(id)
			_emit("pellet_gone", {"pellet": id, "pos": p["pos"]})


# ── coins & powers ─────────────────────────────────────────────────────────────

func _coin_rain() -> void:
	var every := COIN_RAIN_EVERY / float(mods.get("coin_rain_mult", 1.0))
	if t < _next_rain:
		return
	_next_rain += every
	var pos := Vector2(rng.randf_range(-6.0, 6.0), BOUNDS.end.y)
	var value := 3 + int(mods.get("coin_value_add", 0))
	if not auto_collect:
		_drop_coin(pos, value)
		return
	if rng.randf() < COIN_COLLECT_RATE:
		_gain_coins(value, pos, "rain")
	else:
		_emit("coin_rot", {"pos": pos})


func _drop_coin(pos: Vector2, value: int) -> void:
	if auto_collect:
		_gain_coins(value, pos, "drop")
		return
	var id := _next_coin_id
	_next_coin_id += 1
	drifting_coins[id] = {"pos": pos, "value": value, "age": 0.0}
	_emit("coin_drop", {"coin": id, "pos": pos, "value": value})


func _drift_coins() -> void:
	for id in drifting_coins.keys():
		var c: Dictionary = drifting_coins[id]
		c["age"] += DT
		c["pos"].y -= 0.85 * DT
		c["pos"].x += sin(t * 1.7 + id) * 0.25 * DT
		if mods.get("magnet", false) and c["age"] >= 3.0:
			collect_coin(id)
		elif c["pos"].y <= BOUNDS.position.y:
			drifting_coins.erase(id)
			_emit("coin_rot", {"coin": id, "pos": c["pos"]})


func collect_coin(id: int) -> int:
	if not drifting_coins.has(id):
		return 0
	var c: Dictionary = drifting_coins[id]
	drifting_coins.erase(id)
	coins += int(c["value"])
	_emit("coin", {"amount": c["value"], "pos": c["pos"], "source": "rain", "total": coins, "coin": id})
	return int(c["value"])


func use_power(power: String, target_id: int = -1) -> bool:
	if not POWERS.has(power) or power_cd[power] > 0.0 or finished:
		return false
	match power:
		"tap_glass":
			for e in units:
				if e["side"] == "enemy" and e["alive"]:
					e["stunned_until"] = t + (0.75 if e["boss"] else 1.5)
					if mods.get("overcharge", false):
						_damage(_player, e, 20.0, false, "tap_glass")
		"bubble_ward":
			var target = _unit(target_id)
			if target == null or not target["alive"] or target["side"] != "ally":
				return false
			_ward(target)
			if mods.get("deep_ward", false):
				var others := _friends(target).filter(func(a): return a != target)
				var near = _nearest(others, target["pos"])
				if near != null:
					_ward(near)
		"flake_storm":
			for a in units:
				if a["side"] == "ally" and a["alive"]:
					var healed := minf(25.0, a["max_hp"] - a["hp"])
					a["hp"] += healed
					_emit("heal", {"src": -1, "dst": a["id"], "amount": snappedf(healed, 0.1), "hp": snappedf(a["hp"], 0.1), "pos": a["pos"]})
	power_cd[power] = POWERS[power]["cooldown"] * float(mods.get("power_cooldown_mult", 1.0))
	_emit("power", {"power": power, "target": target_id})
	return true


func _ward(a: Dictionary) -> void:
	a["shield"] = 50.0
	a["shield_until"] = t + 6.0
	_emit("ward", {"id": a["id"]})


# ── flow ───────────────────────────────────────────────────────────────────────

func _spawn_due() -> void:
	while _next_wave < _waves.size() and t >= float(_waves[_next_wave]["at"]):
		var w: Dictionary = _waves[_next_wave]
		_emit("wave", {"index": _next_wave, "count": w["spawn"].size()})
		for s in w["spawn"]:
			var def: Dictionary = _content.enemies.get(s[0], {})
			if def.is_empty():
				continue
			var pos := Vector2(float(s[1]), float(s[2]))
			var e := _make_unit("enemy", s[0], def, pos)
			e["vel"] = Vector2(-e["speed"], 0.0)
			units.append(e)
			_emit("spawn", {"id": e["id"], "side": "enemy", "kind": s[0], "pos": pos, "boss": e["boss"]})
		_next_wave += 1


func _check_end() -> void:
	var allies_alive := units.any(func(u): return u["side"] == "ally" and u["alive"] and u["kind"] != "skeleton")
	var enemies_alive := units.any(func(u): return u["side"] == "enemy" and u["alive"])
	if not allies_alive:
		outcome = "lost"
	elif _next_wave >= _waves.size() and not enemies_alive:
		outcome = "won"
	elif t >= MAX_TIME:
		outcome = "timeout"
	if outcome != "":
		finished = true
		_emit("end", {"outcome": outcome, "coins": coins})


# ── helpers ────────────────────────────────────────────────────────────────────

func _emit(type: String, data: Dictionary) -> void:
	data["type"] = type
	data["t"] = snappedf(t, 0.01)
	events.append(data)


func _unit(id: int):
	for u in units:
		if u["id"] == id:
			return u
	return null


func _xp_total(u: Dictionary) -> int:
	# XP comes only from damage dealt, damage tanked and healing done (GDD §6).
	var x: Dictionary = u["xp"]
	return int(round(x["dealt"] + x["tanked"] * 0.75 + x["healed"] * 1.25))


func _snapshot() -> void:
	var f := []
	for u in units:
		f.append({"id": u["id"], "pos": u["pos"], "hp": u["hp"], "alive": u["alive"]})
	frames.append({"t": t, "units": f})
