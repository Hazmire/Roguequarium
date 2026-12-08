# Roguequarium — Roadmap

## First playable build: done
Everything below is in the build. One act: 3 nights, then the Inkwell.

### Milestone 0 · Foundations ✔
- [x] Godot 4.5 project, autoloads, conventions, design docs
- [x] Content as data: 4 ally breeds, 2 enemies, 1 boss, 10 chest cards
- [x] Headless lane combat sim and a balance runner

### Milestone 1 · The tank comes alive ✔
- [x] GPU fluid simulation (compute shaders):
  - [x] refraction, blood, ink and silt carried by the current
  - [x] vorticity, a spring-based waterline, caustics, light shafts, grime and algae
- [x] Procedural 3D creatures:
  - [x] Pufferguard, Bettafly, Cleaner Shrimp, Goldie
  - [x] enemies: Piranha, Bloom Jelly, Inkwell
  - [x] skeletons
- [x] Damage you can see:
  - [x] blood bursts and droplets
  - [x] wounds that deepen, tattered fins, a clouded eye, a limp and a blood trail at low HP
  - [x] death roll, then sinking as a skeleton
  - [x] scars that heal at dawn and persist
- [x] Floating iron-frame health bars with a ghost trail, mana, level and evo stars, plus a boss bar

### Milestone 2 · A night ✔
- [x] Dusk placement: drag fish between 3 lanes × 2 slots, a bench, scouting (wave 1 named, later waves silhouetted)
- [x] The sim drives the 3D fish: bites, knockback, hit-stop, shake, flashes, damage popups
- [x] Tank Powers: Tap the Glass (Q), Bubble Ward (W, then click a fish), Flake Storm (E); 2× speed (Space)
- [x] Clickable coin rain (uncollected coins rot into grime) and kill bounties
- [x] Permadeath with skeletons; XP from damage dealt, tanked and healed; levels

### Milestone 3 · A day ✔
- [x] Storybook day lighting, UI and music
- [x] Fishmonger: 5 stock, buy, reroll, lock; drag a twin onto its fish to evolve (gated by level); release
- [x] Heal, cure ailments, bury skeletons, water change
- [x] Grime meter, visuals and 4 ailments

### Milestone 4 · The run ✔
- [x] Dawn report, interest, 3D chest (Driftwood / Iron / Bone), pick 1 of 3 cards (10 cards, half cursed)
- [x] Act I: 3 nights, then Inkwell (grab and ink)
- [x] Main menu with the camera push to the glass, victory and defeat screens, pause (Esc), fullscreen (F11)

### Milestone 5 · Polish (first pass) ✔
- [x] Narrator lines, synthesised SFX and ambient beds
- [x] Bot-based balance pass
- [x] Windows export

## Second pass: done
- [x] The day room: tank on a table, the Fish Rack with bagged fish (drag a bag into the tank: splash, sinking, dissolving, the fish swims free), and a Workbench that grows grimmer as the run goes on
- [x] Workbench shop: Tank Upgrades and Your Hands (linear tracks that split into specialist paths), plus Items & Care
- [x] Dogfight combat: steered movement with a flight style per breed
- [x] Player actions: click damage, flick, drag-to-command, food pellets

## Next
- [ ] Playtest feedback pass (feel, difficulty, readability)
- [ ] Save at dawn / continue run
- [ ] Settings menu (volume, resolution, quality presets for slower GPUs)
- [ ] More breeds (Neon Tetras, Clownfin, Sunny Starfish, Seahorse) and traits
- [ ] Evo II/III and Ultimate visuals per breed
- [ ] Acts II–V and their bosses
- [ ] Meta progression between runs
- [ ] Composed music (currently synthesised beds)
