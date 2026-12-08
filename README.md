# Roguequarium

A roguelike autobattler set in a living fish tank. By day, tend your little fish in a sunny storybook tank: buy, merge, heal, clean. By night, things climb in over the rim, and your fish fight on their own in water that churns, refracts and clouds with blood at every bite.

Built in **Godot 4.5** (Forward+). Everything is made in code, with no imported art or audio:
- procedural 3D fish
- a GPU fluid simulation for the water
- synthesised sound

## Playing
**Windows:** run `Roguequarium.exe`. It needs a GPU with Vulkan or Direct3D 12 support, which covers most GPUs from 2016 onwards.

**From source:** install Godot 4.5, open `project.godot` and press Play.

### How a run goes
1. **Day.** The Fishmonger sells 5 random fish. Click a card to buy it.
   - To **evolve** a fish you already own, drag its twin from the market onto it in the tank.
   - You can also heal and cure your fish, bury the dead, and change dirty water.
2. **Dusk.** Drag your fish between the Back, Mid and Front lanes, and scout the first wave.
3. **Night.** The fish fight on their own. Click falling coins before they rot.
   - **Q** Tap the Glass: stuns the invaders.
   - **W** Bubble Ward: then click a fish to shield it.
   - **E** Flake Storm: heals everyone.
   - **Space** toggles 2× speed.
4. **Dawn.** A chest offers 1 of 3 cards. Cursed pacts are strong, but they cost you.

Dead fish stay dead, and their bones foul the water. Dirty water makes fish sick.

Survive 3 nights, then face the Inkwell.

**Other keys:** Esc pauses, and F11 toggles fullscreen.

## Development
See [`CLAUDE.md`](CLAUDE.md) for commands and architecture, [`docs/GDD.md`](docs/GDD.md) for the design and [`docs/ROADMAP.md`](docs/ROADMAP.md) for what's next.

```sh
godot --headless -s res://tests/run_tests.gd          # tests, including a bot that plays 30 runs
godot --headless -s res://tools/run_sim.gd -- --night=boss --runs=300
godot --headless --export-release "Windows Desktop" builds/windows/Roguequarium.exe
```

Fonts: IM Fell English and Crimson Pro, under the SIL Open Font License (`assets/fonts/OFL.txt`).
