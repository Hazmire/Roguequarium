extends SceneTree
## Automated playtest: drives a real run through every phase and saves screenshots.
##   xvfb-run godot --resolution 1280x720 -s res://tools/playtest.gd -- --out=/tmp/shots
var out := "/tmp/shots"
var game


func shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("shot ", name)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func wait(s: float) -> void:
	await create_timer(s).timeout
	await frames(3)


func step_sim(seconds: float, interact := true) -> void:
	var steps := int(seconds / 0.05)
	for i in steps:
		if game.sim == null or game.sim.finished:
			return
		game.sim.step()
		if interact:
			for id in game.sim.drifting_coins.keys():
				if game.sim.drifting_coins[id]["pos"].y < 0.0:
					game.sim.collect_coin(id)
			var enemies: Array = game.sim.units.filter(func(u): return u["side"] == "enemy" and u["alive"])
			if not enemies.is_empty() and i % 3 == 0:
				game.sim.player_click(enemies[0]["id"])
		game._process_events()
		if i % 6 == 0:
			await process_frame


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(30)
	await shot("01_menu")
	game.start_run()
	await wait(4.0)
	await shot("02_day_room")
	game.run.coins = 400
	game.run.shop = ["pufferguard", "cleaner_shrimp", "bettafly", "goldie", "pufferguard"]
	game._refresh_room()
	game.go_view("rack")
	await wait(1.5)
	await shot("03_rack")
	# drag a bag into the tank
	var bag = game.room.bags[2]
	game._drag = {"kind": "bag", "bag": bag}
	var drop: Vector2 = game.tank.screen_from_world(Vector3(3.0, 2.0, 0.0))
	game._release_bag(drop)
	await wait(1.0)
	await shot("04_bag_splash")
	await wait(4.5)
	# a twin onto Biscuit
	game._drag = {"kind": "bag", "bag": game.room.bags[0]}
	game._release_bag(game.tank.screen_from_world(game.views.values()[0].position))
	await wait(5.0)
	game._drag = {"kind": "bag", "bag": game.room.bags[0]}
	game._release_bag(drop)
	await wait(5.0)
	await shot("05_rack_after")
	game.go_view("tank")
	await wait(1.0)
	game.go_view("desk")
	await wait(1.5)
	await shot("06_desk_tank_tab")
	game.run.buy_upgrade("decor")
	game.run.buy_upgrade("finger")
	game.ui.desk_tab = "items"
	game.ui.show_day()
	await frames(5)
	await shot("07_desk_items")
	game.go_view("tank")
	await wait(1.0)
	game.enter_dusk()
	await wait(1.5)
	await shot("08_dusk")
	game.enter_night()
	await frames(10)
	await step_sim(3.5)
	await frames(6)
	await shot("09_night_arrival")
	var ally: Dictionary = game.sim.units[0]
	game.sim.drop_pellet(ally["pos"] + Vector2(0.5, 1.0))
	var es: Array = game.sim.units.filter(func(u): return u["side"] == "enemy" and u["alive"])
	if not es.is_empty():
		game.sim.flick(es[0]["id"], Vector2(14, 4))
	game._process_events()
	await step_sim(0.6)
	await frames(6)
	await shot("10_night_flick")
	await step_sim(24.0)
	await frames(6)
	await shot("11_night_wave2")
	while game.sim != null and not game.sim.finished:
		await step_sim(10.0)
	await wait(2.5)
	await shot("12_dawn")
	game.open_chest()
	await wait(3.0)
	var opts: Array = game.run.chest_options("iron")
	game.choose_card(opts[0])
	await wait(2.0)
	# later in the run the workbench gets grim
	game.run.night = 3
	game.run.stats["deaths"] = 3
	game._refresh_room()
	game.go_view("desk")
	await wait(1.5)
	await shot("13_desk_grim")
	game.go_view("tank")
	await wait(1.0)
	game.run.coins = 400
	game.enter_dusk()
	await wait(1.0)
	game.enter_night()
	await frames(10)
	await step_sim(5.0)
	await shot("14_boss")
	while game.sim != null and not game.sim.finished:
		await step_sim(10.0)
	await wait(2.5)
	await shot("15_end")
	print("outcome ", game.report.get("outcome"), " phase ", game.phase)
	quit()
