# Roguequarium — working notes for Claude

A roguelike autobattler in a 3D fish tank. Read `docs/GDD.md` (design, what's decided) and `docs/ROADMAP.md` (what's next) before changing anything substantial.

## Engine & commands
- Godot **4.5**, Forward+, GDScript. Everything is text; build code-first (scenes built in code or minimal `.tscn`).
- Godot binary (in the cloud workspace): `/home/claude/godot/Godot_v4.5.1-stable_linux.x86_64` — call it `$G` below.
- First run in a fresh clone: `$G --headless --import`
- Tests: `$G --headless -s res://tests/run_tests.gd` (must exit 0)
- Balance sim: `$G --headless -s res://tools/run_sim.gd -- --night=0|1|2|boss --runs=300 [--team=breed@lane,...] [--cards=id,...] [--log]`
- Run the game: `$G` (main scene = debug replay until Milestone 1)

## Architecture
- `data/*.json` — all content (breeds, enemies, waves, cards). Add content here, not in code.
- `scripts/core/content_db.gd` — loads + validates content; usable headless. Autoload `Content` wraps it.
- `scripts/core/events.gd` — autoload `Events`, the signal bus from logic to presentation.
- `scripts/sim/combat_sim.gd` — night combat as **pure logic**: no nodes, deterministic per seed, emits an event log. Presentation replays events; never put gameplay rules in visual scripts.
- `scripts/main.gd` — current entry scene (debug replay with placeholder shapes).
- `shaders/`, `assets/` — water/fish shaders and generated assets (Milestone 1).

## Rules
- Use `preload()` consts for scripts in tools/tests (no reliance on the global class cache).
- Keep the sim deterministic: only `rng` for randomness, fixed `DT`.
- XP only comes from damage dealt, damage tanked and healing (GDD §6) — the test suite checks this.
- Gore is always on; no gore toggle.
- After balance-affecting changes, run the sim for all act-1 nights and note results in the commit.
- Commit to a branch and open a PR; don't push to `main` directly.
