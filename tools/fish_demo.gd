extends Node3D
## Visual test bed: every species, some hurt. Use with tools/screenshot.gd.
const Tank := preload("res://scripts/tank/tank.gd")
const FishView := preload("res://scripts/fish/fish_view.gd")
var tank
var views := []
func _ready() -> void:
	tank = Tank.new()
	add_child(tank)
	var spec := [
		["pufferguard", "ally", Vector2(-5.5, 2.2), 1.0], ["bettafly", "ally", Vector2(-2.0, 2.4), 1.0],
		["cleaner_shrimp", "ally", Vector2(-5.5, -1.2), 1.0], ["goldie", "ally", Vector2(-2.0, -0.8), 1.0],
		["piranha", "enemy", Vector2(1.8, 2.3), 0.55], ["piranha", "enemy", Vector2(2.2, -2.2), 1.0],
		["bloom_jelly", "enemy", Vector2(1.4, 0.6), 1.0], ["inkwell", "enemy", Vector2(5.4, 0.0), 1.0],
	]
	for s in spec:
		var v = FishView.new()
		add_child(v)
		v.setup(s[0], s[1], tank)
		v.place(s[2])
		v.max_hp = 100.0
		v.hp = 100.0 * s[3]
		v.fish_id = views.size()
		views.append(v)
	views[4].on_hit(20, true, Vector2(0, 2))
	views[4].on_hit(20, false, Vector2(0, 2))
	views[4].on_hit(10, false, Vector2(0, 2))
func _process(_d: float) -> void:
	for v in views:
		v.target = v.home + Vector2(sin(Time.get_ticks_msec() * 0.001 + v.fish_id) * 0.3, 0)
