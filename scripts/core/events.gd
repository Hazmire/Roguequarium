extends Node
## Autoload "Events": a global signal bus between game logic and presentation.
## Logic emits, presentation (water, fish, UI, audio) listens. Keep payloads plain dictionaries.

# Night combat — mirrors the event types emitted by CombatSim.
signal unit_spawned(info: Dictionary)
signal unit_hit(info: Dictionary)        # src, dst, amount, crit, hp, pos
signal unit_healed(info: Dictionary)
signal unit_cast(info: Dictionary)       # ability name, caster, pos
signal unit_died(info: Dictionary)       # leaves a skeleton for allies
signal coin_dropped(info: Dictionary)
signal night_ended(result: Dictionary)

# Run flow
signal phase_changed(phase: String)      # "menu", "day", "dusk", "night", "dawn"
signal card_chosen(card_id: String)
signal grime_changed(value: float)
