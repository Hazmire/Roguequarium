extends SceneTree
## Minimal headless test suite.   godot --headless -s res://tests/run_tests.gd
## Exits non-zero on failure so it can gate CI.

const ContentDB := preload("res://scripts/core/content_db.gd")
const CombatSim := preload("res://scripts/sim/combat_sim.gd")
const RunState := preload("res://scripts/game/run_state.gd")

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
	test_shop_buy_merge()
	test_powers_and_manual_coins()
	test_bot_runs()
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


func test_shop_buy_merge() -> void:
	var rs := RunState.new(db, 99)
	rs.new_run()
	rs.coins = 500
	rs.shop = ["pufferguard", "pufferguard", "goldie", "", ""]
	var biscuit = rs.fish[0]
	var r := rs.buy(0, biscuit["id"])
	check(r["ok"] and biscuit["evo"] == 1, "buying a twin and dropping it on the fish evolves it")
	var r2 := rs.buy(1, biscuit["id"])
	check(not r2["ok"], "Evo II is gated by level (%s)" % r2.get("reason", ""))
	var r3 := rs.buy(1)
	check(r3["ok"] and rs.fish.size() == 2, "or keep the twin as a separate fish")
	var r4 := rs.buy(2, biscuit["id"])
	check(not r4["ok"], "only twins merge")
	check(rs.fish[1]["lane"] == "front" and rs.fish[1]["slot"] == 1, "new fish auto-place in their preferred lane")


func test_powers_and_manual_coins() -> void:
	var rs := RunState.new(db, 5)
	rs.new_run()
	var sim := rs.make_sim()
	sim.auto_collect = false
	var got := 0
	var fired := false
	var shielded := false
	while not sim.finished:
		sim.step()
		for id in sim.drifting_coins.keys():
			got += sim.collect_coin(id)
		if sim.t > 3.0 and not fired:
			fired = sim.use_power("tap_glass")
		if sim.t > 4.0 and not shielded:
			var ally = sim.units.filter(func(u): return u["side"] == "ally")[0]
			shielded = sim.use_power("bubble_ward", ally["id"])
	check(got > 0, "clicking drifting coins collects them (%d)" % got)
	check(fired and shielded and not sim.use_power("tap_glass"), "powers fire, then go on cooldown")


## A simple bot: buys what it can afford, heals, takes the first card. Reports its win rate.
func test_bot_runs() -> void:
	var wins := 0
	var runs := 30
	var reached := [0, 0, 0, 0, 0]
	for seed_i in runs:
		var rs := RunState.new(db, 1000 + seed_i)
		rs.new_run()
		var won := false
		while true:
			# day: heal hurt fish, buy, merge
			for f in rs.fish:
				if f["hp"] < rs.max_hp(f) * 0.6:
					rs.heal(f["id"])
			for i in 5:
				if rs.shop[i] == "":
					continue
				var twin = null
				for f in rs.fish:
					if f["breed"] == rs.shop[i] and rs.can_evolve(f):
						twin = f
				rs.buy(i, twin["id"] if twin != null else -1)
			if rs.grime >= 40.0:
				rs.water_change()
			for sk in rs.skeletons.duplicate():
				rs.bury(sk["id"])
			if rs.team().is_empty():
				break
			reached[rs.night] += 1
			var sim := rs.make_sim()
			sim.run()
			var rep := rs.apply_night(sim)
			if rep["outcome"] != "won":
				break
			if rs.is_boss_night():
				won = true
				break
			rs.dawn(rep)
			var opts := rs.chest_options(rs.chest_tier(rep))
			if not opts.is_empty():
				rs.choose_card(opts[0])
			rs.advance_night()
		if won:
			wins += 1
	print("     bot: won %d/%d runs; reached nights 1-3, boss: %s" % [wins, runs, str(reached.slice(0, 4))])
	check(wins > 0 and wins < runs, "the act is winnable but not trivial for a naive bot")
