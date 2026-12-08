# Roguequarium

A roguelike autobattler set in a living fish tank. By day, tend your fish in a calm storybook tank: buy, merge, heal, clean. By night, things climb in, and your fish fight on their own in water that reacts to every bite.

Built in **Godot 4.5**.

## Status
Milestone 0 (foundations) is done:
- data-driven content
- a headless lane combat sim
- tests
- a debug replay scene

See [`docs/ROADMAP.md`](docs/ROADMAP.md) for what comes next and [`docs/GDD.md`](docs/GDD.md) for the design.

## Running
1. Install [Godot 4.5](https://godotengine.org/download).
2. Open `project.godot` and press Play. The current scene replays a simulated night with placeholder fish.
   - **1 / 2 / 3:** pick a night
   - **B:** boss night
   - **R:** reseed
   - **Space:** pause

## Headless tools
```sh
godot --headless -s res://tests/run_tests.gd
godot --headless -s res://tools/run_sim.gd -- --night=boss --runs=300 --cards=thick_scales
```
