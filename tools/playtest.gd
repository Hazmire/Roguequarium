extends SceneTree
## Automated playtest: drives a real run through every phase and saves screenshots.
##   xvfb-run godot -s res://tools/playtest.gd -- --out=/tmp/shots [--fast]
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

func step_sim(seconds: float, collect := true) -> void:
	var steps := int(seconds / 0.05)
	for i in steps:
		if game.sim == null or game.sim.finished:
			return
		game.sim.step()
		game._process_events()
		if collect:
			for id in game.sim.drifting_coins.keys():
				if game.sim.drifting_coins[id]["pos"].y < 0.0:
					game.sim.collect_coin(id)
					game._process_events()
		if i % 8 == 0:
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
	await frames(40)
	await create_timer(3.0).timeout
	await frames(10)
	await shot("02_day")
	game.run.coins = 200
	game.run.shop = ["pufferguard", "cleaner_shrimp", "bettafly", "goldie", "pufferguard"]
	game.ui.show_day()
	game.ui.buy(1)
	game.ui.buy(2)
	game.ui.buy(3)
	game.ui.buy(0, game.run.fish[0]["id"])
	await frames(30)
	await shot("03_day_bought")
	game.enter_dusk()
	await frames(30)
	await shot("04_dusk")
	game.enter_night()
	await frames(10)
	await step_sim(3.0)
	await frames(6)
	await shot("05_night_fight")
	game.use_power("tap_glass")
	await step_sim(23.0)
	game.use_power("flake_storm")
	await step_sim(2.5)
	await frames(6)
	await shot("06_night_wave2")
	while game.sim != null and not game.sim.finished:
		await step_sim(10.0)
	await frames(5)
	await create_timer(2.5).timeout
	await frames(20)
	await shot("07_dawn")
	game.open_chest()
	await create_timer(3.0).timeout
	await frames(20)
	await shot("08_chest")
	var opts: Array = game.run.chest_options("iron")
	game.choose_card(opts[0])
	await frames(30)
	await shot("09_day2")
	# jump to the boss
	game.run.night = 3
	game.run.coins = 400
	game.enter_dusk()
	await frames(10)
	game.enter_night()
	await frames(10)
	await step_sim(4.0)
	await frames(6)
	await shot("10_boss")
	while game.sim != null and not game.sim.finished:
		await step_sim(10.0)
	await create_timer(2.5).timeout
	await frames(20)
	await shot("11_end")
	print("outcome ", game.report.get("outcome"), " phase ", game.phase)
	quit()
