extends SceneTree
## Headless batch runner for night combat. Used for balancing.
##
##   godot --headless -s res://tools/run_sim.gd -- [options]
##
## Options (all optional):
##   --act=act1             act id from data/waves.json
##   --night=0|1|2|boss     which night
##   --runs=200             how many seeded runs
##   --seed=1               first seed
##   --team=pufferguard@front,bettafly@front,cleaner_shrimp@back,goldie@back
##   --cards=thick_scales,blood_pact
##   --log                  print the event log of the first run

const ContentDB := preload("res://scripts/core/content_db.gd")
const CombatSim := preload("res://scripts/sim/combat_sim.gd")

const DEFAULT_TEAM := "pufferguard@front,bettafly@front,cleaner_shrimp@back,goldie@back"


func _init() -> void:
	var opts := _parse(OS.get_cmdline_user_args())
	var db := ContentDB.new()
	var errors := db.validate()
	if not errors.is_empty():
		for e in errors:
			printerr("content: ", e)
		quit(1)
		return

	var act: String = opts.get("act", "act1")
	var which = opts.get("night", "0")
	var night_def := db.night(act, which)
	if night_def.is_empty():
		printerr("no such night: %s/%s" % [act, which])
		quit(1)
		return

	var team := _parse_team(opts.get("team", DEFAULT_TEAM))
	var card_mods := _merge_cards(db, opts.get("cards", ""))
	var runs := int(opts.get("runs", "200"))
	var seed0 := int(opts.get("seed", "1"))

	var wins := 0
	var survivors := 0.0
	var time := 0.0
	var coins := 0.0
	var per_breed := {}   # kind -> {deaths, xp, n}
	for i in runs:
		var sim := CombatSim.new()
		sim.setup(db, team, night_def, seed0 + i, card_mods)
		var r := sim.run()
		if i == 0 and opts.has("log"):
			for ev in sim.events:
				print(JSON.stringify(ev))
		if r["outcome"] == "won":
			wins += 1
		survivors += r["survivors"]
		time += r["time"]
		coins += r["coins"]
		for f in r["fish"]:
			var b: Dictionary = per_breed.get_or_add(f["kind"], {"deaths": 0, "xp": 0.0, "n": 0})
			b["n"] += 1
			b["xp"] += f["xp"]
			if not f["alive"]:
				b["deaths"] += 1

	print("Night: %s / %s  \"%s\"   team: %s   cards: %s" % [act, which, night_def.get("name", "?"),
		opts.get("team", DEFAULT_TEAM), opts.get("cards", "-")])
	print("runs %d   win %.0f%%   survivors %.2f/%d   time %.1fs   coins %.1f" % [runs, 100.0 * wins / runs,
		survivors / runs, team.size(), time / runs, coins / runs])
	for k in per_breed:
		var b: Dictionary = per_breed[k]
		print("  %-16s death %5.1f%%   avg xp %6.1f" % [k, 100.0 * b["deaths"] / b["n"], b["xp"] / b["n"]])
	quit(0)


func _parse(args: PackedStringArray) -> Dictionary:
	var out := {}
	for a in args:
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			out[kv[0]] = kv[1] if kv.size() > 1 else "true"
	return out


func _parse_team(spec: String) -> Array:
	var team := []
	var slots := {}
	for part in spec.split(",", false):
		var bits := part.split("@")
		var lane := bits[1] if bits.size() > 1 else "mid"
		var slot: int = slots.get(lane, 0)
		slots[lane] = slot + 1
		team.append({"breed": bits[0], "lane": lane, "slot": slot})
	return team


func _merge_cards(db: ContentDB, spec: String) -> Dictionary:
	var m := {}
	for id in spec.split(",", false):
		var card: Dictionary = db.cards.get(id, {})
		if card.is_empty():
			printerr("unknown card ", id)
			continue
		for k in card["effects"]:
			var v = card["effects"][k]
			if k.ends_with("_mult") and m.has(k):
				m[k] *= v
			else:
				m[k] = v
	return m
