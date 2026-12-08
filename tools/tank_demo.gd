extends Node3D
## Visual test bed for the tank (used with tools/screenshot.gd).
const Tank := preload("res://scripts/tank/tank.gd")
var tank
var t := 0.0
func _ready() -> void:
	tank = Tank.new()
	add_child(tank)
func _process(delta: float) -> void:
	t += delta
	if fmod(t, 0.25) < delta:
		var p := Vector2(randf_range(-4, 4), randf_range(-2, 2))
		tank.bleed(p, randf_range(0.4, 1.0), Vector2(randf_range(-1, 1), randf_range(-1, 1)))
		tank.stir(p, Vector2(randf_range(-8, 8), randf_range(-4, 4)))
	if fmod(t, 1.0) < delta:
		tank.fluid.ink(Vector2(4, 1), 0.6)
