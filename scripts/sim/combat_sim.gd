extends RefCounted
## Lane-based night combat as pure logic — no nodes, no rendering, deterministic per seed.
##
## Space: x runs −8 (back glass, ally side) … +8 (enemy entry), y runs −4.5 (floor) … +4.5 (surface).
## Allies start in a lane (back / mid / front) and are leashed to it; enemies enter from the right
## and may swim anywhere, including straight to the backline.
##
## Usage:
##   var sim = CombatSim.new()
##   sim.setup(content_db, team, night_def, seed)
##   var result = sim.run()        # or call step() each physics frame and read `events`
##
## `events` is an append-only log the presentation layer replays: spawn, hit, miss, heal, cast,
## death, coin, wave, end. Every event carries `t` (seconds) and positions where relevant.

const LANE_X := {"back": -5.5, "mid": -3.5, "front": -1.5}
const SLOT_Y := [1.4, -1.4]
const BOUNDS := Rect2(-7.6, -4.2, 15.2, 8.4)
const DT := 0.05
const MAX_TIME := 240.0
const CRIT_CHANCE := 0.1
const CRIT_MULT := 1.75
const PASSIVE_MANA := 4.0          # per second, allies only
const MANA_ON_ATTACK := 10.0
const MANA_PER_DAMAGE_TAKEN := 0.5
const COIN_RAIN_EVERY := 6.0
const COIN_COLLECT_RATE := 0.75    # assumed share of rain coins the player clicks
const SEPARATION := 1.0
const BODY_BLOCK := 1.6           # enemies this close to a tank switch onto it

var rng := RandomNumberGenerator.new()
var units: Array = []
var events: Array = []
var frames: Array = []             # optional position snapshots for debug replay
var record_frames := false
var t := 0.0
var coins := 0
var finished := false
var outcome := ""
var mods: Dictionary = {}

var _content
var _waves: Array = []
var _next_wave := 0
var _next_id := 1
var _ink_until := -1.0
var _ink_miss := 0.0
var _next_rain := COIN_RAIN_EVERY
var _frame_clock := 0.0

## Live play: rain coins drift down and must be clicked (collect_coin). Headless: auto-collected.
var auto_collect := true
var drifting_coins: Dictionary = {}   # id -> {pos, value}
var _next_coin_id := 1

## Tank Powers (player actions). Cooldowns in seconds; multiplied by the power_cooldown_mult card.
const POWERS := {
	"tap_glass": {"name": "Tap the Glass", "cooldown": 14.0, "text": "Stun every enemy for 1.5s."},
	"bubble_ward": {"name": "Bubble Ward", "cooldown": 16.0, "text": "Shield one fish for 50 damage.", "targeted": true},
	"flake_storm": {"name": "Flake Storm", "cooldown": 24.0, "text": "Heal every fish for 25."},
}
var power_cd: Dictionary = {"tap_glass": 0.0, "bubble_ward": 0.0, "flake_storm": 0.0}


## team: Array of { "breed": id, "lane": "front"|"mid"|"back", "slot": 0|1, "name": optional }
## card_mods: merged "effects" dictionaries from chosen chest cards.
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
	# Glass Heart: the highest-level fish becomes a champion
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
	for k in power_cd:
		power_cd[k] = maxf(power_cd[k] - DT, 0.0)
	for u in units:
		if u["alive"]:
			_tick(u)
	_separate()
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


# ── units ───────────────────────────────────────────────────────────────────────

## Stats for an ally at a given level / evolution / ailments (shared with RunState).
static func ally_stats(def: Dictionary, level: int, evo: int, ailments: Array, card_mods: Dictionary) -> Dictionary:
	var s: Dictionary = def.get("stats", {})
	var grow := (1.0 + 0.06 * (level - 1)) * (1.0 + 0.35 * evo)
	var hp := float(s["hp"]) * grow * float(card_mods.get("hp_mult", 1.0))
	if ailments.has("fin_rot"):
		hp *= 0.85
	var interval := float(s["interval"]) * (1.15 if ailments.has("ich") else 1.0)
	return {"hp": hp, "atk": float(s["atk"]) * grow * float(card_mods.get("atk_mult", 1.0)), "interval": interval,
		"miss": 0.2 if ailments.has("cloudy_eye") else 0.0}


func _make_unit(side: String, kind: String, def: Dictionary, pos: Vector2, member: Dictionary = {}) -> Dictionary:
	var s: Dictionary = def.get("stats", {})
	var max_hp := float(s["hp"])
	var atk := float(s["atk"])
	var interval := float(s["interval"])
	var miss := 0.0
	var level := int(member.get("level", 1))
	var evo := int(member.get("evo", 0))
	if side == "ally":
		var st := ally_stats(def, level, evo, member.get("ailments", []), mods)
		max_hp = st["hp"]
		atk = st["atk"]
		interval = st["interval"]
		miss = st["miss"]
		if member.has("stat_mult"):
			max_hp *= float(member["stat_mult"])
			atk *= float(member["stat_mult"])
	var u := {
		"id": _next_id, "side": side, "kind": kind, "name": def.get("name", kind),
		"hp": max_hp, "max_hp": max_hp, "atk": atk, "miss": miss, "level": level, "evo": evo,
		"stunned_until": -1.0, "shield": 0.0, "shield_until": -1.0, "champion": false, "fish_id": -1,
		"interval": interval, "range": float(s["range"]), "speed": float(s["speed"]),
		"leash": float(s.get("leash", 99.0)), "armor": float(s.get("armor", 0.0)),
		"aoe": float(s.get("aoe", 0.0)), "mana": 0.0, "max_mana": float(s.get("mana", 0.0)),
		"pos": pos, "home": pos, "cd": rng.randf() * interval, "alive": true, "lane": "",
		"ai": def.get("ai", "ally"), "innate": def.get("innate", ""), "ability": def.get("ability", ""),
		"bounty": int(def.get("bounty", 0)), "boss": bool(def.get("boss", false)), "role": def.get("role", ""),
		"abilities": def.get("abilities", {}), "timers": {},
		"xp": {"dealt": 0.0, "tanked": 0.0, "healed": 0.0}, "kills": 0,
		"grabbed_until": -1.0, "grabbed_by": -1, "grab_tick": 0.0, "coin_cd": 0.0,
	}
	_next_id += 1
	for ab in u["abilities"]:
		u["timers"][ab] = float(u["abilities"][ab].get("every", 10.0))
	return u


func _tick(u: Dictionary) -> void:
	var ally: bool = u["side"] == "ally"
	if ally and u["max_mana"] > 0.0:
		u["mana"] = minf(u["mana"] + PASSIVE_MANA * DT, u["max_mana"])

	# Held by a tentacle: takes damage over time, cannot act.
	if t < u["grabbed_until"]:
		u["grab_tick"] += DT
		if u["grab_tick"] >= 0.5:
			u["grab_tick"] = 0.0
			var holder = _unit(u["grabbed_by"])
			if holder != null and holder["alive"]:
				_damage(holder, u, float(holder["abilities"]["grab"].get("dps", 6.0)) * 0.5, false, "grab")
			else:
				u["grabbed_until"] = -1.0
		return

	if t < u["stunned_until"]:
		return

	if u["boss"]:
		_boss_abilities(u)

	# Support abilities that don't need an enemy target.
	if u["ability"] == "mend" and u["mana"] >= u["max_mana"]:
		if _cast(u, null):
			return

	var target = _pick_target(u)
	if target == null:
		var rest: Vector2 = u["home"] if ally else Vector2(BOUNDS.position.x, u["pos"].y)
		_move_toward(u, rest)
		return

	var dist: float = u["pos"].distance_to(target["pos"])
	if dist > u["range"]:
		_move_toward(u, target["pos"])
		dist = u["pos"].distance_to(target["pos"])

	if u["max_mana"] > 0.0 and u["mana"] >= u["max_mana"]:
		if _cast(u, target):
			return

	u["cd"] -= DT
	if u["cd"] <= 0.0 and dist <= u["range"] + 0.05:
		u["cd"] = u["interval"]
		_attack(u, target)


func _move_toward(u: Dictionary, dest: Vector2) -> void:
	var pos: Vector2 = u["pos"]
	pos = pos.move_toward(dest, u["speed"] * DT)
	if u["side"] == "ally":
		var off: Vector2 = pos - u["home"]
		if off.length() > u["leash"]:
			pos = u["home"] + off.limit_length(u["leash"])
	u["pos"] = _clamp_to_tank(pos)


func _separate() -> void:
	var live := units.filter(func(x): return x["alive"])
	for i in live.size():
		for j in range(i + 1, live.size()):
			var a: Dictionary = live[i]
			var b: Dictionary = live[j]
			var d: Vector2 = b["pos"] - a["pos"]
			var len := d.length()
			if len < SEPARATION:
				var push := (d.normalized() if len > 0.001 else Vector2(0, 1)) * (SEPARATION - len) * 0.5
				a["pos"] = _clamp_to_tank(a["pos"] - push)
				b["pos"] = _clamp_to_tank(b["pos"] + push)


func _clamp_to_tank(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, BOUNDS.position.x, BOUNDS.end.x), clampf(p.y, BOUNDS.position.y, BOUNDS.end.y))


# ── targeting ──────────────────────────────────────────────────────────────────

func _foes(u: Dictionary) -> Array:
	var other := "enemy" if u["side"] == "ally" else "ally"
	return units.filter(func(x): return x["alive"] and x["side"] == other)


func _friends(u: Dictionary) -> Array:
	return units.filter(func(x): return x["alive"] and x["side"] == u["side"])


func _pick_target(u: Dictionary):
	var foes := _foes(u)
	if foes.is_empty():
		return null
	var best = null
	var best_score := INF
	for f in foes:
		var d: float = u["pos"].distance_to(f["pos"])
		var score := d
		match u["ai"]:
			"rusher":
				# Piranhas smell weakness: low HP pulls harder than distance.
				score = f["hp"] / 10.0 + d * 0.8
			"ally":
				# Allies prefer whatever is threatening their own lane.
				score = f["pos"].distance_to(u["home"])
		# Body block: an enemy swimming close past a tank gets drawn into it.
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
	var dmg: float = u["atk"]
	if u["innate"] == "rival":
		var foes := _foes(u)
		var top = foes.reduce(func(a, b): return a if a["max_hp"] >= b["max_hp"] else b)
		if top == target:
			dmg *= 1.3
	var crit := rng.randf() < CRIT_CHANCE
	if crit:
		dmg *= CRIT_MULT
	_emit("attack", {"src": u["id"], "dst": target["id"]})
	if u["aoe"] > 0.0:
		for f in _foes(u):
			if f["pos"].distance_to(u["pos"]) <= u["aoe"]:
				_damage(u, f, dmg, crit, "attack")
	else:
		_damage(u, target, dmg, crit, "attack")
	if u["side"] == "ally":
		u["mana"] = minf(u["mana"] + MANA_ON_ATTACK, u["max_mana"])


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
	if dst["side"] == "ally":
		dst["xp"]["tanked"] += dealt
		dst["mana"] = minf(dst["mana"] + dealt * MANA_PER_DAMAGE_TAKEN, dst["max_mana"])
	_emit("hit", {"src": src["id"], "dst": dst["id"], "amount": snappedf(dealt, 0.1), "crit": crit,
		"source": source, "hp": snappedf(dst["hp"], 0.1), "max_hp": dst["max_hp"], "pos": dst["pos"]})
	if dst["innate"] == "lucky_scales" and t >= dst["coin_cd"]:
		dst["coin_cd"] = t + 0.6
		_gain_coins(1, dst["pos"], "lucky_scales")
	if dst["hp"] <= 0.001:
		_die(dst, src)


func _heal(src: Dictionary, dst: Dictionary, amount: float) -> void:
	var healed := minf(amount, dst["max_hp"] - dst["hp"])
	if healed <= 0.0:
		return
	dst["hp"] += healed
	src["xp"]["healed"] += healed
	_emit("heal", {"src": src["id"], "dst": dst["id"], "amount": snappedf(healed, 0.1), "hp": snappedf(dst["hp"], 0.1), "pos": dst["pos"]})


func _die(u: Dictionary, killer: Dictionary) -> void:
	u["alive"] = false
	u["hp"] = 0.0
	killer["kills"] += 1
	# Allies leave a skeleton on the floor; it feeds grime after the night.
	_emit("death", {"id": u["id"], "side": u["side"], "kind": u["kind"], "killer": killer["id"], "pos": u["pos"],
		"skeleton": u["side"] == "ally"})
	for other in units:
		if other["grabbed_by"] == u["id"]:
			other["grabbed_until"] = -1.0
	if u["side"] == "enemy" and u["bounty"] > 0:
		_gain_coins(int(round(u["bounty"] * float(mods.get("bounty_mult", 1.0)))), u["pos"], "bounty")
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

## Returns true if the cast happened (and consumed mana).
func _cast(u: Dictionary, target) -> bool:
	match u["ability"]:
		"spine_burst":
			var hit := false
			for f in _foes(u):
				if f["pos"].distance_to(u["pos"]) <= 2.2:
					hit = true
					_damage(u, f, u["atk"] * 2.5, false, "spine_burst")
					var dir: Vector2 = (f["pos"] - u["pos"]).normalized()
					f["pos"] = _clamp_to_tank(f["pos"] + dir * 1.5)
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
			units.append(e)
			_emit("spawn", {"id": e["id"], "side": "enemy", "kind": s[0], "pos": pos, "boss": e["boss"]})
		_next_wave += 1


func _coin_rain() -> void:
	var every := COIN_RAIN_EVERY / float(mods.get("coin_rain_mult", 1.0))
	if t < _next_rain:
		return
	_next_rain += every
	var pos := Vector2(rng.randf_range(-6.0, 6.0), BOUNDS.end.y)
	if not auto_collect:
		var id := _next_coin_id
		_next_coin_id += 1
		drifting_coins[id] = {"pos": pos, "value": 3}
		_emit("coin_drop", {"coin": id, "pos": pos, "value": 3})
		return
	if rng.randf() < COIN_COLLECT_RATE:
		_gain_coins(3, pos, "rain")
	else:
		_emit("coin_rot", {"pos": pos})   # an uncollected coin sinks and adds grime


func _drift_coins() -> void:
	for id in drifting_coins.keys():
		var c: Dictionary = drifting_coins[id]
		c["pos"].y -= 0.85 * DT
		c["pos"].x += sin(t * 1.7 + id) * 0.25 * DT
		if c["pos"].y <= BOUNDS.position.y:
			drifting_coins.erase(id)
			_emit("coin_rot", {"coin": id, "pos": c["pos"]})


## Player clicked a drifting coin. Returns its value (0 if gone).
func collect_coin(id: int) -> int:
	if not drifting_coins.has(id):
		return 0
	var c: Dictionary = drifting_coins[id]
	drifting_coins.erase(id)
	coins += int(c["value"])
	_emit("coin", {"amount": c["value"], "pos": c["pos"], "source": "rain", "total": coins, "coin": id})
	return int(c["value"])


## Player Tank Power. Returns true if it fired.
func use_power(power: String, target_id: int = -1) -> bool:
	if not POWERS.has(power) or power_cd[power] > 0.0 or finished:
		return false
	match power:
		"tap_glass":
			for e in units:
				if e["side"] == "enemy" and e["alive"]:
					e["stunned_until"] = t + (0.75 if e["boss"] else 1.5)
		"bubble_ward":
			var target = _unit(target_id)
			if target == null or not target["alive"] or target["side"] != "ally":
				return false
			target["shield"] = 50.0
			target["shield_until"] = t + 6.0
		"flake_storm":
			for a in units:
				if a["side"] == "ally" and a["alive"]:
					var healed := minf(25.0, a["max_hp"] - a["hp"])
					a["hp"] += healed
					_emit("heal", {"src": -1, "dst": a["id"], "amount": snappedf(healed, 0.1), "hp": snappedf(a["hp"], 0.1), "pos": a["pos"]})
	power_cd[power] = POWERS[power]["cooldown"] * float(mods.get("power_cooldown_mult", 1.0))
	_emit("power", {"power": power, "target": target_id})
	return true


func _raise_skeleton(u: Dictionary) -> void:
	var def := {"name": u["name"] + "'s bones", "stats": {"hp": u["max_hp"] * float(mods["skeleton_fighters"]),
		"atk": u["atk"] * float(mods["skeleton_fighters"]), "interval": 1.0, "range": 1.0, "speed": 2.2, "leash": 3.0, "mana": 0}}
	var sk := _make_unit("ally", "skeleton", def, u["pos"])
	sk["max_hp"] = def["stats"]["hp"]
	sk["hp"] = sk["max_hp"]
	sk["atk"] = def["stats"]["atk"]
	sk["home"] = u["home"]
	sk["lane"] = u["lane"]
	units.append(sk)
	_emit("spawn", {"id": sk["id"], "side": "ally", "kind": "skeleton", "pos": u["pos"], "lane": u["lane"], "from": u["id"]})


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
