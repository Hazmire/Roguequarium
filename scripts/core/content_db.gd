extends RefCounted
## Loads and validates all game content from res://data/*.json.
## Pure data — safe to use from headless tools and tests (no autoload needed).

const DATA_DIR := "res://data/"

var breeds: Dictionary = {}
var enemies: Dictionary = {}
var waves: Dictionary = {}
var cards: Dictionary = {}


func _init() -> void:
	breeds = _load("breeds.json")
	enemies = _load("enemies.json")
	waves = _load("waves.json")
	cards = _load("cards.json")


func _load(file: String) -> Dictionary:
	var path := DATA_DIR + file
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("ContentDB: missing or empty %s" % path)
		return {}
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("ContentDB: %s is not a JSON object" % path)
		return {}
	return parsed


## Returns a night definition: act id + index (0-based) or "boss".
func night(act: String, which) -> Dictionary:
	var a: Dictionary = waves.get(act, {})
	if str(which) == "boss":
		return a.get("boss", {})
	var nights: Array = a.get("nights", [])
	var i := int(which)
	return nights[i] if i >= 0 and i < nights.size() else {}


## Returns a list of human-readable problems; empty means content is valid.
func validate() -> Array[String]:
	var errors: Array[String] = []
	var stat_keys := ["hp", "atk", "interval", "range", "speed", "mana"]
	for id in breeds:
		var b: Dictionary = breeds[id]
		for k in stat_keys + ["leash"]:
			if not b.get("stats", {}).has(k):
				errors.append("breed %s missing stat %s" % [id, k])
		if not ["front", "mid", "back"].has(b.get("preferred_lane", "")):
			errors.append("breed %s has bad preferred_lane" % id)
	for id in enemies:
		for k in stat_keys:
			if not enemies[id].get("stats", {}).has(k):
				errors.append("enemy %s missing stat %s" % [id, k])
	for act in waves:
		var all_nights: Array = waves[act].get("nights", []).duplicate()
		all_nights.append(waves[act].get("boss", {}))
		for n in all_nights:
			for w in n.get("waves", []):
				for s in w.get("spawn", []):
					if not enemies.has(s[0]):
						errors.append("%s/%s spawns unknown enemy %s" % [act, n.get("name", "?"), s[0]])
	for id in cards:
		if not ["boon", "rare", "cursed"].has(cards[id].get("rarity", "")):
			errors.append("card %s has bad rarity" % id)
	return errors
