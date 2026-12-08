# Roguequarium — Roadmap to the first playable build

The first build is small but complete: every core loop element appears at least once.

## Milestone 0 · Foundations (this commit)
- [x] Godot 4.5 project, folder layout, autoloads, conventions (CLAUDE.md)
- [x] Design docs (GDD, this roadmap)
- [x] Content as data: 4 ally breeds, 2 enemies, 1 boss, starter chest cards
- [x] Headless lane-based combat simulation, with an event log and a batch runner for balancing

## Milestone 1 · The tank comes alive
- [ ] Port the look-test water to Godot: fluid simulation, refraction, blood and ink, surface springs, bubbles, caustics
- [ ] Procedural fish meshes: friendly ally variants of the 4 slice breeds, plus piranha and jelly
- [ ] Wound stages, blood bursts, scars, limp swim
- [ ] Floating health bars and the bottom roster panel

## Milestone 2 · A night
- [ ] Dusk placement in 3 lanes × 2 slots, with wave 1 scouting
- [ ] The combat simulation drives the 3D fish (events → animation and effects)
- [ ] Tank Powers ×3, coin rain and collection, kill bounties
- [ ] Death → sinking → skeleton; XP from damage dealt, tanked and healed

## Milestone 3 · A day
- [ ] Storybook day lighting and UI
- [ ] Shop: stock, buy, reroll, lock; merge duplicates to Evo I; bench
- [ ] Healing, burying or keeping skeletons, Water Change
- [ ] Grime meter, visuals and a basic ailment

## Milestone 4 · The run
- [ ] Dawn chest: pick 1 of 3 cards (about 10 cards)
- [ ] Act I: 3 nights, then Inkwell
- [ ] Start screen with the camera push to the glass, then win and lose screens
- [ ] Save at dawn; seeded runs

## Milestone 5 · Polish pass
- [ ] Narrator lines, synthesised sound effects, balancing with the batch simulation, performance
