# Roguequarium — Game Design Document

Living document. "Decided" means agreed with the project owner; "Proposal" means a default to be confirmed or tuned.
Visual mockups: the design board (pages v1–v5). The 3D look test is on page v5.

## 1. Pitch
A single-player roguelike autobattler set in a living fish tank. By day you tend your fish in a calm, storybook tank: buy, merge, heal, clean. By night things invade, and your fish fight on their own in water that reacts to every bite, while you step in with Tank Powers and grab drifting coins. Fish level up, scar, and die for good.

Inspirations: Teamfight Tactics and Dota Underlords (shop, tiers, traits, auto-combat), Darkest Dungeon (ranks, tone, narrator), Plants vs. Zombies (lane placement), Balatro (escalating acts, broken builds), Insaniquarium (coins, invaders).

## 2. Pillars
1. **Attachment.** Named fish with their own XP, scars and evolutions, and permadeath.
2. **Broken builds.** Random shop, chest cards, merges and traits that stack in silly ways.
3. **Visceral water.** Every movement and hit pushes a live fluid simulation. Damage is visible on the fish.

## 3. Run structure
- **Decided:** 5 acts. Each act is a number of nights followed by a boss night. Bosses 1–4 are minibosses; boss 5 is the final boss. Beating it wins the run.
- **First build:** 1 act of 3 nights, then the boss (Inkwell).
- **Planned acts:**

| Act | Setting | Boss |
|---|---|---|
| I | The Shallows | Inkwell, an octopus |
| II | The Reef | Baron Pinch, a hermit crab in a skull |
| III | The Wreck | The Pike Mother |
| IV | The Abyss | The Leech Choir |
| V | The Room | The Cat (final) |

## 4. The day/night loop
1. **Day** (calm, no timer):
   - Market: random daily stock; buy, reroll, lock.
   - Merge duplicates to evolve.
   - Heal; use items; bury the dead or keep the bones.
   - Clean the tank.
2. **Dusk: placement.** Assign fish to lanes and scout the first wave.
3. **Night:** about 3 waves of autobattle, roughly 60–90 seconds in total.
4. **Dawn:** a chest (pick 1 of 3 cards), XP becomes levels, wounds become scars, grime ticks up.

## 4b. The room (decided)
- **Day:** the camera sits back so you see the tank on its table in a dim room. You walk between three stations with the arrows, by clicking either side of the tank, or with A/D.
  - **Tank:** your fish, grime, burying the dead, and your cards.
  - **Fish Rack (right):** today's 5 fish hang in clear plastic bags. Pick a bag up and drop it into the tank.
    - It splashes, sinks, dissolves, and the fish wriggles free in a stream of bubbles.
    - Drop it onto a twin to evolve that fish instead.
  - **Workbench (left):** the upgrade shop. It's a tidy hobby desk at first. As the run goes on, scalpels, blood, a specimen jar with an eye and a dissection tray appear, plus a stain for every fish that died.
- **Dusk and night:** the camera returns to the glass.

## 4c. The Workbench shop (decided)
1. **Tank Upgrades.** Linear tracks (3 levels of rising cost), then a choice of two specialist paths:
   - Capacity (+1 lane slot per level) → Nursery or Schooling.
   - Filtration (−20% grime build-up, scrubs grime each dawn) → Bone Filter or Medicated Water.
   - Coral Arch (+6% damage) → Sunken Treasure or Skull Cairn.
   - Heater (+6% attack speed) → Thermal Vent or Boiling Front.
2. **Your Hands.** Player power, so you stay relevant as enemies scale:
   - Sharp Finger (click damage) → Nail Tap or Glass Shard.
   - Coin Sense → Magnet or Gold Rush.
   - Steady Hand (power cooldowns) → Overcharge or Deep Ward.
   - Feeder (food pellets) → Frenzy Food or Hearty Flakes.
   - Strong Flick → Bowling or Concussion.
3. **Items & Care.**
   - Four random stat items a day. Give each to a fish; a fish carries two at most.
   - Always in stock: Healing Flakes (heal to full), Medicated Flakes (cure ailments), Water Conditioner.

## 5. Lanes (decided)
- Your half of the tank is split into **3 vertical lanes (ranks)**: Front, Middle, Back. Each holds up to 2 fish.
- Lanes set where a fish starts and where it returns to.
- Each breed has a **leash**: how far it roams from its lane. Tanks hold the front, duelists roam, healers and supports hang back.
- Enemies still swim straight to the back line if their AI wants to, so lanes are a strategy, not a wall.
- Some enemies favour certain ranks (piranhas rush the weakest; Pike target the back line).
- **First build:** 3 lanes × 2 slots = 6 fish maximum.

## 6a. Dogfight movement (decided)
Every creature is a steered body. Nobody parks; lanes are patrol zones that fish are softly pulled back toward.

**Flight styles:**
- Bettafly makes fighter passes: dive in, bite, peel away on a curve, loop back.
- Pufferguard intercepts whoever is deepest into your side and rams.
- Cleaner Shrimp darts between wounded allies and dodges biters.
- Goldie kites at range, spitting pebbles.
- Piranhas circle their prey in packs and dart in.
- Jellies drift.
- The Inkwell lumbers forward.

## 6b. Player actions at night (decided)
- **Click an invader:** a bite of damage (upgradable). Every click counts, so you stay busy.
- **Drag an invader and let go:** flick it; it takes damage and is stunned when it slams into the glass.
- **Drag from your fish to an invader:** command it to hunt that target for 6s.
- **Right-click:** drop a food pellet. Nearby fish chase it; the one that eats it heals and gets a speed burst.
- **Tank Powers (Q, W, E)** and clicking falling coins.

## 6. Combat
- Autobattle. Each unit has HP, ATK, attack interval, range, speed, leash and mana.
  - Mana fills from dealing and taking hits. At full mana the unit casts its active ability.
  - Targeting is breed-specific (nearest, lowest HP, back line, taunted).
- Player input: **Tank Powers** on cooldowns, and clicking drifting coins.
- **XP (decided):** earned only from damage dealt, damage tanked and healing done.
- **Permadeath:** a dead fish sinks and becomes a skeleton, which stays in the tank and adds to grime.

## 7. Damage as visual design (decided)
- **Gore is always on**, with no option to turn it down. It's dark and visceral but stylised.
- **Hit feedback:**
  - A blood burst in the fluid simulation, sized by damage.
  - Brief slow motion, a flash and camera shake on heavy hits.
  - A bigger spray on crits.
- **Wound stages** at 75%, 50% and 25% HP. Wounds appear where hits landed:
  - **Light:** bite marks, missing scales.
  - **Heavy:** torn and holed fins, gashes, fading colour.
  - **Critical:** a clouded eye, a blood trail, a limping uneven swim.
- **Scars:** at dawn, wounds heal into scars and notched fins that stay for the run.
- **Enemies:** they show damage too.

## 8. Health readability (Claude's call)
- Each fish has a **stylised health bar floating under it**: an iron-framed, segmented bar where recent damage shows as a fading red "ghost". There's a thin mana bar underneath, and allies get a small rank marker.
- A bottom roster panel (Darkest Dungeon style) shows the selected fish's portrait, HP, mana, XP and wounds.
- Floating bars track the fish; the panel is for detail.

## 9. Art direction (decided)
- **3D**, with procedural fish and environments built in code, and a fixed side-on camera that pushes and shakes on big moments.
- **Enemies:** fully Grotesque Deep (translucent skin, needle teeth, milky eyes, scars).
- **Your fish:** the same stylised rendering, but friendly breeds in friendly colours (yellows, oranges, soft pinks, teals). Rounder shapes, bigger clear eyes. Damage looks worse on them because they're cute.
- **Night:** inked, high-contrast gothic, with a blood-red and brass UI and a grim narrator.
- **Day:** warm storybook light, parchment and oak UI, and a kinder narrator.
- **Water:** a GPU fluid simulation in a thin slab, with refraction, caustics, light shafts, blood and ink advection, a spring surface, bubbles and particles.

## 10. Friendly ally roster
Launch target is 8 breeds. ★ = in the first build.

| Breed | Role | Friendly look | Innate | Active |
|---|---|---|---|---|
| ★ Pufferguard | Tank (Front) | Round, sunny yellow, soft spines | Inflate: armour below 50% HP | Spine Burst: area damage + knockback |
| ★ Bettafly | Duelist (Front/Mid, roams) | Coral and pink veil fins | Rival: +30% damage vs the highest HP | Silk Lash: hits up to 3 |
| ★ Cleaner Shrimp | Healer (Back) | Candy-striped red and white | Tidy: cleans grime each dawn | Mend: heals the most wounded ally |
| ★ Goldie | Fortune (Back) | Classic goldfish, fan tail | Lucky Scales: drops a coin when hit | Jackpot: damage scales with your coins |
| Neon Tetras | Swarm | Three bright neon fish | Schooling bonus | Dazzle |
| Clownfin | Brawler | Orange and white | Regenerates near the anemone | Taunt |
| Sunny Starfish | Guardian | Sunny orange star | Regrows limbs (regen) | Anchor: shields neighbours |
| Seahorse Sentinel | Ranged support | Pastel, curled tail | Ranged bubble shots | Bubble Ward on an ally |

- Former roster entries **Lanternjaw** and **Voltail Eel** move to the enemy side.
- **Enemies (first build):** Piranha (rusher), Bloom Jelly (slow area stinger), Inkwell (boss).
- **Later enemies:** Lanternjaw, Voltail Eel, Pike, Hermit Crab, Leeches.

## 11. Economy and shop
- **Coins:** drifting coin rain at night (click to collect; uncollected coins rot into grime), plus kill bounties.
- **Shop:** 5 slots of daily stock; tier odds are set by tank level. Reroll costs coins; you can lock the stock.
- **Duplicates (decided):** drag one onto its twin to evolve, or keep both. Each breed has 3 evolutions and then an Ultimate.
  - Proposed gates:
    - Evo I: a duplicate.
    - Evo II: Lv 4.
    - Evo III: Lv 8.
    - Ultimate: Lv 12 plus a boss drop.
  - **First build:** merging up to Evo I only.

## 12. Dawn chest (decided)
- At the end of every night, pick 1 of 3 powerful cards that change the run.
- Some are pure boons. Cursed pacts give a big upside plus a drawback.
- Chest tier follows how the night went: Driftwood (lost a fish), Iron (no losses), Bone (after a boss).
- **First build:** about 10 cards.

## 13. Tank grime (decided)
- Grime runs 0–100: Clear → Cloudy → Green → Foul → Rancid.
- **Sources:** skeletons left in the tank (per night), rotting coins, overfeeding.
- **Cleaning:** the Cleaner Shrimp, Water Change items, the filter, burying skeletons.
- **Effects:** the water greens, algae spreads on the glass, and random ailments hit fish at dawn from Green upwards.
- **First build:** grime levels, their visuals, one or two ailments, and two ways to clean.

## 14. UI
- **Night:** the gothic kit (iron frames, parchment tooltips, IM Fell English type).
- **Day:** the storybook kit.
- **Narrator:** italic banners at key moments.
- **Player input:** a PC mouse.

## 15. Tech
- Godot 4.5+, Forward+ renderer, GDScript, built code-first: everything is text, content is data files.
- The **combat simulation is pure logic** with no scene nodes. It can run headless in large batches to balance numbers, and it emits events (hit, cast, death, coin) for the presentation layer to animate.
- The fluid simulation runs on the GPU via compute or fragment shaders. Desktop builds only.
- Each run is seeded, so it can be replayed and debugged.

## 16. Open questions
- Run length for the full game (nights per act).
- Whether cursed pacts can be removed.
- Whether two fish of the same breed both count toward traits.
- Meta progression between runs.
- Music: licensed or commissioned (sound effects will be synthesised).
