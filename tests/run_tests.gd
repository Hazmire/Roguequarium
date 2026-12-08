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
	test_upgrades_and_items()
	test_player_actions()
	test_fish_keep_moving()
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
	check(worst < 2.5, "backline fish stay near their lane zone (overshoot %.2f)" % worst)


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
			for tr in ["decor", "filtration", "capacity", "heater", "finger"]:
				var c := rs.upgrade_cost(tr)
				if c > 0 and rs.coins - c >= 20:
					var opts: Dictionary = rs.track_def(tr).get("branch", {}).get("options", {})
					rs.buy_upgrade(tr, opts.keys()[0] if rs.level_of(tr) >= 3 else "")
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


func test_upgrades_and_items() -> void:
	var rs := RunState.new(db, 7)
	rs.new_run()
	rs.coins = 2000
	for i in 3:
		rs.buy_upgrade("capacity")
	check(rs.max_slots() == 9 and rs.lane_slots("front") == 3, "three capacity levels open a third slot in every lane")
	var r := rs.buy_upgrade("capacity")
	check(not r["ok"], "the branch needs a choice")
	r = rs.buy_upgrade("capacity", "nursery")
	check(r["ok"] and rs.upgrade_cost("capacity") == -1, "choosing a specialist path maxes the track")
	rs.shop = ["goldie", "", "", "", ""]
	var g: Dictionary = rs.buy(0)["fish"]
	check(g["level"] == 2, "Nursery: new fish arrive at level 2")
	rs.buy_upgrade("finger")
	check(rs.sim_mods()["click_damage"] == 4.0, "Sharp Finger raises click damage")
	rs.shop_items = ["shell_plate", "shark_tooth", "", ""]
	var before := rs.max_hp(g)
	rs.buy_item(0, g["id"])
	check(rs.max_hp(g) > before * 1.19, "items change a fish's stats")
	rs.buy_item(1, g["id"])
	rs.shop_items = ["swift_fin", "", "", ""]
	check(not rs.buy_item(0, g["id"])["ok"], "a fish carries at most two items")


func test_player_actions() -> void:
	var rs := RunState.new(db, 3)
	rs.new_run()
	var sim := rs.make_sim()
	sim.auto_collect = false
	var clicked := false
	var commanded := false
	var fed := false
	var flung := false
	var slammed := false
	while not sim.finished and sim.t < 60.0:
		sim.step()
		var enemies := sim.units.filter(func(u): return u["side"] == "enemy" and u["alive"])
		if enemies.is_empty():
			continue
		var e: Dictionary = enemies[0]
		clicked = sim.player_click(e["id"]) or clicked
		if not commanded:
			commanded = sim.command(sim.units[0]["id"], e["id"])
		if not fed and sim.t > 5.0:
			fed = sim.drop_pellet(sim.units[0]["pos"] + Vector2(0, 0.3))
		if not flung and sim.t > 4.0:
			flung = sim.flick(e["id"], Vector2(16, 0))
	for ev in sim.events:
		if ev["type"] == "slam":
			slammed = true
	var player_hits := sim.events.filter(func(ev): return ev["type"] == "hit" and ev["src"] == -2).size()
	var eaten := sim.events.filter(func(ev): return ev["type"] == "pellet_eaten").size()
	check(clicked and player_hits > 10, "clicking invaders damages them (%d hits)" % player_hits)
	check(commanded, "dragging a fish onto an invader commands it")
	check(fed and eaten == 1, "a fish swims to a dropped pellet and eats it")
	check(flung and slammed, "flicked invaders slam into the glass")


func test_fish_keep_moving() -> void:
	var s := sim_for(1, 9)
	var travelled := {}
	var last := {}
	while not s.finished and s.t < 40.0:
		s.step()
		for u in s.units:
			if u["side"] == "ally" and u["alive"]:
				if last.has(u["id"]):
					travelled[u["id"]] = travelled.get(u["id"], 0.0) + last[u["id"]].distance_to(u["pos"])
				last[u["id"]] = u["pos"]
	var least := INF
	for k in travelled:
		least = minf(least, travelled[k] / 40.0)
	check(least > 0.6, "every fish keeps swimming during the fight (slowest %.2f u/s)" % least)
