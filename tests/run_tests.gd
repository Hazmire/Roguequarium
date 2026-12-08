extends SceneTree
## Minimal headless test suite.   godot --headless -s res://tests/run_tests.gd
## Exits non-zero on failure so it can gate CI.

const ContentDB := preload("res://scripts/core/content_db.gd")
const CombatSim := preload("res://scripts/sim/combat_sim.gd")

var _failed := 0
var _passed := 0
var db


func _init() -> void:
	db = ContentDB.new()
	test_content_valid()
	test_deterministic()
	test_xp_only_from_combat_actions()
	test_leash_keeps_backline_home()
	test_dead_allies_leave_skeletons()
	test_every_night_terminates()
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  ok   ", label)
	else:
		_failed += 1
		printerr("  FAIL ", label)


func team() -> Array:
	return [
		{"breed": "pufferguard", "lane": "front", "slot": 0},
		{"breed": "bettafly", "lane": "front", "slot": 1},
		{"breed": "cleaner_shrimp", "lane": "back", "slot": 0},
		{"breed": "goldie", "lane": "back", "slot": 1},
	]


func sim_for(night, seed_value: int) -> CombatSim:
	var s := CombatSim.new()
	s.setup(db, team(), db.night("act1", night), seed_value)
	return s


func test_content_valid() -> void:
	var errs: Array[String] = db.validate()
	check(errs.is_empty(), "content validates (%s)" % ", ".join(errs))
	check(db.breeds.size() >= 4 and db.enemies.has("inkwell") and db.cards.size() >= 10, "first-build content present")


func test_deterministic() -> void:
	var a := sim_for(0, 42).run()
	var b := sim_for(0, 42).run()
	check(JSON.stringify(a) == JSON.stringify(b), "same seed gives the same night")


func test_xp_only_from_combat_actions() -> void:
	var s := sim_for(1, 7)
	s.run()
	var ok := true
	for u in s.units:
		if u["side"] != "ally":
			continue
		var x: Dictionary = u["xp"]
		var dealt := 0.0
		var tanked := 0.0
		var healed := 0.0
		for ev in s.events:
			if ev["type"] == "hit" and ev["src"] == u["id"]:
				dealt += ev["amount"]
			if ev["type"] == "hit" and ev["dst"] == u["id"]:
				tanked += ev["amount"]
			if ev["type"] == "heal" and ev["src"] == u["id"]:
				healed += ev["amount"]
		ok = ok and absf(x["dealt"] - dealt) < 1.0 and absf(x["tanked"] - tanked) < 1.0 and absf(x["healed"] - healed) < 1.0
	check(ok, "XP sources match the event log (dealt / tanked / healed only)")


func test_leash_keeps_backline_home() -> void:
	var s := sim_for(0, 3)
	var worst := 0.0
	while not s.finished:
		s.step()
		for u in s.units:
			if u["side"] == "ally" and u["lane"] == "back" and u["alive"]:
				# separation can nudge slightly past the leash
				worst = maxf(worst, u["pos"].distance_to(u["home"]) - u["leash"])
	check(worst < 0.8, "backline fish stay near their lane (overshoot %.2f)" % worst)


func test_dead_allies_leave_skeletons() -> void:
	var s := CombatSim.new()
	s.setup(db, [{"breed": "cleaner_shrimp", "lane": "front", "slot": 0}], db.night("act1", 2), 11)
	var r := s.run()
	var bones := s.events.filter(func(e): return e["type"] == "death" and e["side"] == "ally" and e["skeleton"])
	check(r["outcome"] == "lost" and bones.size() == 1, "a lone shrimp dies and leaves a skeleton")


func test_every_night_terminates() -> void:
	var ok := true
	for n in [0, 1, 2, "boss"]:
		var r := sim_for(n, 5).run()
		ok = ok and r["outcome"] in ["won", "lost", "timeout"] and r["time"] <= CombatSim.MAX_TIME + 0.1
	check(ok, "every act-1 night ends")
