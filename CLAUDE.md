# Roguequarium — working notes for Claude

A roguelike autobattler in a 3D fish tank. Read `docs/GDD.md` (design, what's decided) and `docs/ROADMAP.md` (what's next) before changing anything substantial.

## Engine & commands
- Godot **4.5**, Forward+ (Vulkan/D3D12), GDScript. Everything is text; scenes are built in code.
- Godot binary (in the cloud workspace): `/home/claude/godot/Godot_v4.5.1-stable_linux.x86_64`, called `$G` below.
- First run in a fresh clone: `$G --headless --import`
- Tests: `$G --headless -s res://tests/run_tests.gd` (must exit 0). This includes a bot that plays 30 whole runs and reports its win rate.
- Balance sim: `$G --headless -s res://tools/run_sim.gd -- --night=0|1|2|boss --runs=300 [--team=breed@lane,...] [--cards=id,...] [--log]`
- Visual checks need a GPU. In the cloud workspace, use Mesa lavapipe under Xvfb:
  - `xvfb-run -a -s "-screen 0 1280x720x24" $G --resolution 1280x720 -s res://tools/playtest.gd -- --out=/tmp/shots`
    - This drives a whole run (menu, day, dusk, night, dawn, chest, boss, end) and saves PNGs.
  - `-s res://tools/screenshot.gd -- --scene=res://tools/fish_demo.gd --out=/tmp/x.png` renders the creature lineup.
  - Rendering is slow (about 1 fps), so run long jobs in the background with output going to a file (not a pipe).
  - If a render hangs at 0% CPU after a killed run, the shader caches are corrupt. Delete `~/.local/share/godot/app_userdata/Roguequarium/{vulkan,shader_cache}`, `.godot/shader_cache` and `~/.cache/mesa_shader_cache`.
- Export the Windows build: `$G --headless --export-release "Windows Desktop" builds/windows/Roguequarium.exe`
  - The export templates must be in `~/.local/share/godot/export_templates/4.5.1.stable/`.

## Architecture
- `data/*.json`: all content (breeds, enemies, waves, cards). Add content here, not in code.
- `scripts/core/`: `content_db.gd` (loads and validates content), plus the `Events` and `Content` autoloads.
- `scripts/sim/combat_sim.gd`: night combat as **pure logic**. It has no nodes, is deterministic per seed, and emits an event log. It handles Tank Powers and drifting coins too. Presentation replays the events; never put gameplay rules in visual scripts.
- `scripts/game/run_state.gd`: the run as pure logic: shop, merging and evolution, care, placement, grime and ailments, dawn, chest, cards.
- `scripts/game/game.gd`: the main scene and phase flow. It maps sim events to visuals (hit-stop, shake, blood, popups).
- `scripts/game/game_ui.gd`: every screen, plus drag & drop (shop card onto a twin, lane slots).
- `scripts/tank/`:
  - `tank.gd`: stage, camera, lights, decor, particles, waterline springs.
  - `fluid_sim.gd` and `fluid_shader.gd`: the GPU stable-fluids compute sim.
- `scripts/fish/`:
  - `fish_builder.gd`: procedural meshes for every species and the skeleton.
  - `fish_view.gd`: swimming, wounds, scars, death and skeletons.
- `shaders/`: water overlay (refraction, dye, caustics, grime), backdrop, gravel, kelp, and fish (one shader for every creature).
- `scripts/ui/`: UI kit (fonts, themes), floating health bars, narrator.
- `scripts/game/audio.gd`: all sound is synthesised at startup; there are no audio files.

## Rules
- Use `preload()` consts for scripts (don't rely on the global class cache).
- Keep the sim deterministic: only `rng` for randomness, fixed `DT`.
- XP only comes from damage dealt, damage tanked and healing (GDD §6); the test suite checks this.
- Gore is always on; there's no gore toggle.
- Materials that must be refracted by the water must stay in the opaque pass: never write `ALPHA`; use `discard` or dithering instead.
- In GDScript, don't pass a multi-line lambda followed by more arguments. Assign the lambda to a variable first.
- After balance-affecting changes, run the tests (bot win rate) and the sim for all act-1 nights, and note the results in the commit.
- Commit to a branch and open a PR; don't push to `main` directly.
