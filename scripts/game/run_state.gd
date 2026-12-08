extends RefCounted
## The whole run as pure data + rules: fish, coins, shop, grime, cards, progression.
## No nodes; deterministic per seed; the game scene calls into this and renders the result.

const CombatSim := preload("res://scripts/sim/combat_sim.gd")

const ACT := "act1"
const NIGHTS := 3                       # then the boss
const BASE_SLOTS := 6
const LANES := ["back", "mid", "front"]
const REROLL_COST := 5
const HEAL_COST := 8                    # Healing Flakes: +50% max HP
const WATER_CHANGE_COST := 20           # −40 grime
const CURE_COST := 12                   # Medicated Flakes: remove ailments
const XP_PER_LEVEL := 70                # level n → n+1 costs XP_PER_LEVEL * n
const EVO_GATES := [0, 4, 8]            # level needed for Evo I / II / III
const AILMENTS := {
	"fin_rot": "Fin Rot: −15% max HP",
	"ich": "Ich: attacks 15% slower",
	"cloudy_eye": "Cloudy Eye: 20% of attacks miss",
	"lethargy": "Lethargy: starts every wave with no mana",
}
const GRIME_STAGES := [[0, "Clear"], [20, "Cloudy"], [40, "Green"], [60, "Foul"], [80, "Rancid"]]
const NAMES := ["Biscuit", "Rosa", "Pip", "Nugget", "Bubbles", "Marigold", "Sprout", "Pebble", "Clementine", "Mochi",
	"Waffles", "Tilly", "Pudding", "Sunny", "Button", "Dot", "Kipper", "Fig", "Honey", "Maple", "Squish", "Bean",
	"Pickle", "Toffee", "Wobble", "Peach", "Juniper", "Scout", "Puddle", "Noodle"]

var content
var rng := RandomNumberGenerator.new()
var seed_value := 0

var coins := 0
var night := 0                          # 0..NIGHTS-1, NIGHTS = boss
var fish: Array = []                    # see _new_fish()
var skeletons: Array = []               # {id, breed, name, x}
var grime := 0.0
var cards: Array = []
var mods: Dictionary = {}
var shop: Array = []                    # breed ids ("" = sold)
var shop_locked := false
var stats := {"kills": 0, "coins_earned": 0, "deaths": 0, "nights": 0}
var last_report: Dictionary = {}
var _next_id := 1
var _used_names: Array = []


func _init(content_db, p_seed: int = 0) -> void:
	content = content_db
	seed_value = p_seed if p_seed != 0 else randi()
	rng.seed = seed_value


func new_run() -> void:
	coins = 90
	night = 0
	fish.clear()
	skeletons.clear()
	grime = 0.0
	cards.clear()
	mods.clear()
	_add_fish("pufferguard", "Biscuit")
	roll_shop()


# ── fish ───────────────────────────────────────────────────────────────────────

func _new_name() -> String:
	var pool := NAMES.filter(func(n): return not _used_names.has(n))
	if pool.is_empty():
		pool = NAMES
	var n: String = pool[rng.randi() % pool.size()]
	_used_names.append(n)
	return n


func _add_fish(breed: String, p_name := "") -> Dictionary:
	var f := {
		"id": _next_id, "breed": breed, "name": p_name if p_name != "" else _new_name(),
		"level": 1, "xp": 0, "evo": 0, "hp": 0.0, "lane": "", "slot": -1,
		"scars": [], "ailments": [], "kills": 0, "nights": 0,
	}
	_next_id += 1
	if p_name != "":
		_used_names.append(p_name)
	f["hp"] = max_hp(f)
	fish.append(f)
	_auto_place(f)
	return f


func get_fish(id: int) -> Variant:
	for f in fish:
		if f["id"] == id:
			return f
	return null


func breed_def(breed: String) -> Dictionary:
	return content.breeds.get(breed, {})


func stats_of(f: Dictionary) -> Dictionary:
	return CombatSim.ally_stats(breed_def(f["breed"]), f["level"], f["evo"], f["ailments"], mods)


func max_hp(f: Dictionary) -> float:
	return stats_of(f)["hp"]


func max_slots() -> int:
	return BASE_SLOTS + int(mods.get("slot_delta", 0))


func xp_to_next(f: Dictionary) -> int:
	return XP_PER_LEVEL * int(f["level"])


func evo_name(f: Dictionary) -> String:
	return ["", "Evo I", "Evo II", "Evo III"][clampi(f["evo"], 0, 3)]


func can_evolve(f: Dictionary) -> bool:
	return f["evo"] < 3 and f["level"] >= EVO_GATES[f["evo"]]


# ── shop ───────────────────────────────────────────────────────────────────────

func roll_shop() -> void:
	if shop_locked:
		shop_locked = false
		return
	shop.clear()
	var ids: Array = content.breeds.keys()
	for i in 5:
		var tier := 1 if rng.randf() < 0.65 else 2
		var pool := ids.filter(func(b): return int(content.breeds[b]["tier"]) == tier)
		if pool.is_empty():
			pool = ids
		shop.append(pool[rng.randi() % pool.size()])


func reroll() -> bool:
	if coins < REROLL_COST:
		return false
	coins -= REROLL_COST
	shop_locked = false
	roll_shop()
	return true


func price(breed: String) -> int:
	return int(breed_def(breed).get("cost", 30))


func alive_fish() -> Array:
	return fish.filter(func(f): return true)


## Buy shop slot i. If merge_into is a fish of the same breed, evolve it instead of adding.
## Returns {ok, reason, fish, merged}
func buy(i: int, merge_into: int = -1) -> Dictionary:
	if i < 0 or i >= shop.size() or shop[i] == "":
		return {"ok": false, "reason": "Nothing there."}
	var breed: String = shop[i]
	if coins < price(breed):
		return {"ok": false, "reason": "Not enough coins."}
	if merge_into >= 0:
		var f = get_fish(merge_into)
		if f == null or f["breed"] != breed:
			return {"ok": false, "reason": "Only twins can merge."}
		if not can_evolve(f):
			if f["evo"] >= 3:
				return {"ok": false, "reason": "%s is fully evolved." % f["name"]}
			return {"ok": false, "reason": "%s needs level %d to evolve again." % [f["name"], EVO_GATES[f["evo"]]]}
		coins -= price(breed)
		shop[i] = ""
		var old_max := max_hp(f)
		f["evo"] += 1
		f["hp"] = minf(f["hp"] + (max_hp(f) - old_max) + max_hp(f) * 0.25, max_hp(f))
		return {"ok": true, "fish": f, "merged": true}
	if fish.size() >= max_slots():
		return {"ok": false, "reason": "The tank is full (%d fish)." % max_slots()}
	coins -= price(breed)
	shop[i] = ""
	var nf := _add_fish(breed)
	return {"ok": true, "fish": nf, "merged": false}


func release(id: int) -> int:
	var f = get_fish(id)
	if f == null:
		return 0
	var refund := price(f["breed"]) / 2
	coins += refund
	fish.erase(f)
	return refund


# ── care ───────────────────────────────────────────────────────────────────────

func heal(id: int) -> Dictionary:
	if mods.get("no_item_heal", false):
		return {"ok": false, "reason": "Blood Pact: items cannot heal."}
	var f = get_fish(id)
	if f == null:
		return {"ok": false, "reason": "?"}
	if f["hp"] >= max_hp(f) - 0.5:
		return {"ok": false, "reason": "%s is already healthy." % f["name"]}
	if coins < HEAL_COST:
		return {"ok": false, "reason": "Not enough coins."}
	coins -= HEAL_COST
	f["hp"] = minf(f["hp"] + max_hp(f) * 0.5, max_hp(f))
	return {"ok": true}


func cure(id: int) -> Dictionary:
	var f = get_fish(id)
	if f == null or f["ailments"].is_empty():
		return {"ok": false, "reason": "Nothing to cure."}
	if coins < CURE_COST:
		return {"ok": false, "reason": "Not enough coins."}
	coins -= CURE_COST
	var had_rot: bool = f["ailments"].has("fin_rot")
	f["ailments"].clear()
	if had_rot:
		f["hp"] = minf(f["hp"], max_hp(f))
	return {"ok": true}


func water_change() -> Dictionary:
	if coins < WATER_CHANGE_COST:
		return {"ok": false, "reason": "Not enough coins."}
	if grime <= 0.5:
		return {"ok": false, "reason": "The water is already clear."}
	coins -= WATER_CHANGE_COST
	grime = maxf(grime - 40.0, 0.0)
	return {"ok": true}


func bury(skeleton_id: int) -> Dictionary:
	for sk in skeletons:
		if sk["id"] == skeleton_id:
			skeletons.erase(sk)
			grime = maxf(grime - 12.0, 0.0)
			return {"ok": true, "name": sk["name"]}
	return {"ok": false, "reason": "?"}


func grime_stage() -> String:
	var name := "Clear"
	for st in GRIME_STAGES:
		if grime >= st[0]:
			name = st[1]
	return name


# ── placement ──────────────────────────────────────────────────────────────────

func occupant(lane: String, slot: int) -> Variant:
	for f in fish:
		if f["lane"] == lane and f["slot"] == slot:
			return f
	return null


func _auto_place(f: Dictionary) -> void:
	var pref: String = breed_def(f["breed"]).get("preferred_lane", "mid")
	var order := [pref] + LANES.filter(func(l): return l != pref)
	for lane in order:
		for slot in 2:
			if occupant(lane, slot) == null:
				f["lane"] = lane
				f["slot"] = slot
				return
	f["lane"] = ""
	f["slot"] = -1


## Move a fish to a lane slot; swaps with whoever is there.
func place(id: int, lane: String, slot: int) -> void:
	var f = get_fish(id)
	if f == null:
		return
	var other = occupant(lane, slot)
	if other != null and other != f:
		other["lane"] = f["lane"]
		other["slot"] = f["slot"]
	f["lane"] = lane
	f["slot"] = slot


# ── night ──────────────────────────────────────────────────────────────────────

func is_boss_night() -> bool:
	return night >= NIGHTS


func night_def() -> Dictionary:
	return content.night(ACT, "boss" if is_boss_night() else night)


func team() -> Array:
	var t := []
	for f in fish:
		if f["lane"] == "":
			continue
		t.append({"breed": f["breed"], "lane": f["lane"], "slot": f["slot"], "name": f["name"], "fish_id": f["id"],
			"hp": f["hp"], "level": f["level"], "evo": f["evo"], "ailments": f["ailments"]})
	return t


func make_sim(seed_offset := 0) -> CombatSim:
	var sim := CombatSim.new()
	sim.setup(content, team(), night_def(), seed_value * 31 + night * 7 + seed_offset, mods, coins)
	return sim


## Apply a finished night. Returns a report for the dawn screen.
func apply_night(sim: CombatSim) -> Dictionary:
	var r := sim.result()
	var report := {"outcome": r["outcome"], "deaths": [], "levels": [], "coins": sim.coins - coins, "xp": {}, "rot": 0}
	stats["coins_earned"] += maxi(sim.coins - coins, 0)
	coins = sim.coins
	for e in sim.events:
		if e["type"] == "coin_rot":
			report["rot"] += 1
		if e["type"] == "death" and e["side"] == "enemy":
			stats["kills"] += 1
	for res in r["fish"]:
		var f = get_fish(res["fish_id"])
		if f == null:
			continue
		f["kills"] += res["kills"]
		f["nights"] += 1
		var gained: int = res["xp"]
		report["xp"][f["id"]] = gained
		f["xp"] += gained
		if res["alive"]:
			f["hp"] = res["hp"]
		else:
			report["deaths"].append(f["name"])
			stats["deaths"] += 1
			skeletons.append({"id": f["id"], "breed": f["breed"], "name": f["name"], "x": clampf(res["pos"].x, -7.0, 7.0)})
			fish.erase(f)
	# level ups
	for f in fish:
		while f["xp"] >= xp_to_next(f):
			f["xp"] -= xp_to_next(f)
			var old_max := max_hp(f)
			f["level"] += 1
			f["hp"] += max_hp(f) - old_max
			report["levels"].append([f["name"], f["level"]])
	stats["nights"] += 1
	last_report = report
	return report


## Dawn bookkeeping after a survived night. Returns {grime_delta, ailments: [[name, ailment]], tidy, interest, regen}
func dawn(report: Dictionary) -> Dictionary:
	var d := {"grime_before": grime, "ailments": [], "tidy": 0.0, "interest": 0}
	var gm := float(mods.get("grime_mult", 1.0))
	grime += (skeletons.size() * 12.0 + report.get("rot", 0) * 2.0) * gm
	for f in fish:
		if breed_def(f["breed"]).get("innate", "") == "tidy":
			d["tidy"] += 10.0 + 2.0 * f["evo"]
	grime = clampf(grime - d["tidy"], 0.0, 100.0)
	d["grime_after"] = grime
	# ailments from dirty water
	var rolls := 0
	if grime >= 40.0: rolls = 1
	if grime >= 60.0: rolls = 2
	if grime >= 80.0: rolls = 3
	for i in rolls:
		if fish.is_empty():
			break
		var f: Dictionary = fish[rng.randi() % fish.size()]
		var keys := AILMENTS.keys().filter(func(a): return not f["ailments"].has(a))
		if keys.is_empty():
			continue
		var a: String = keys[rng.randi() % keys.size()]
		f["ailments"].append(a)
		f["hp"] = minf(f["hp"], max_hp(f))
		d["ailments"].append([f["name"], a])
	# rest: regain a quarter of max HP
	for f in fish:
		f["hp"] = minf(f["hp"] + max_hp(f) * 0.25, max_hp(f))
	# interest: +1 per 10 coins held, up to 5
	d["interest"] = int(mini(coins / 10, 5) * float(mods.get("interest_mult", 1.0)))
	coins += d["interest"]
	return d


func advance_night() -> void:
	night += 1
	roll_shop()


# ── chest ──────────────────────────────────────────────────────────────────────

func chest_tier(report: Dictionary) -> String:
	if is_boss_night():
		return "bone"
	return "driftwood" if not report.get("deaths", []).is_empty() else "iron"


func chest_options(tier: String) -> Array:
	var pool: Array = content.cards.keys().filter(func(c): return not cards.has(c))
	var picks := []
	if tier == "iron":
		var special := pool.filter(func(c): return content.cards[c]["rarity"] != "boon")
		if not special.is_empty():
			var c = special[rng.randi() % special.size()]
			picks.append(c)
			pool.erase(c)
	while picks.size() < 3 and not pool.is_empty():
		var c = pool[rng.randi() % pool.size()]
		picks.append(c)
		pool.erase(c)
	return picks


func choose_card(id: String) -> void:
	if cards.has(id) or not content.cards.has(id):
		return
	var before := {}
	for f in fish:
		before[f["id"]] = max_hp(f)
	cards.append(id)
	for k in content.cards[id]["effects"]:
		var v = content.cards[id]["effects"][k]
		if k.ends_with("_mult") and mods.has(k):
			mods[k] *= v
		elif k == "slot_delta" and mods.has(k):
			mods[k] += v
		else:
			mods[k] = v
	# keep HP proportional when max HP changes
	for f in fish:
		f["hp"] = f["hp"] * max_hp(f) / maxf(before[f["id"]], 1.0)
	# Gilded Cage may leave the tank over capacity: unplace the extras
	var placed := fish.filter(func(f): return f["lane"] != "")
	while placed.size() > max_slots():
		var f = placed.pop_back()
		f["lane"] = ""
		f["slot"] = -1


func is_defeated() -> bool:
	return fish.is_empty() and coins < 30
