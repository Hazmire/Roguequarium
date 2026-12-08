extends Control
## Italic narrator banners that fade in and out (grim at night, kinder by day).

const UIKit := preload("res://scripts/ui/ui_kit.gd")

const LINES := {
	"menu": ["The lamp is lit. The water waits."],
	"day_start": ["Morning light. The little ones are hungry.", "Sun through the glass. For now, all is well.",
		"A quiet day. Tend them while you can.", "The water is warm and the fish are foolish and happy."],
	"dusk": ["The light is going. Arrange them carefully.", "Something stirs beyond the rim.", "Dusk. Choose who stands at the front."],
	"night_start": ["Night falls. Teeth in the dark.", "They are coming over the rim.", "Hold the line, little ones.",
		"No more sunshine. Only the glass, and what climbs in."],
	"boss": ["The Inkwell has climbed in. It has eight arms and no mercy.", "A shadow spills over the rim — the Inkwell."],
	"first_blood": ["First blood clouds the water.", "Red in the water now."],
	"ally_death": ["{name} is gone. Only bones remain.", "{name} sinks. The others swim on.", "Farewell, {name}."],
	"crit": ["A savage blow!", "Torn open!"],
	"wave": ["More of them.", "Another wave.", "They keep coming."],
	"won": ["Dawn. They lived.", "The night breaks. Count the survivors.", "Grey light. The tank is quiet again."],
	"lost": ["The tank falls silent.", "Nothing moves but the bubbles."],
	"victory": ["The Inkwell sinks into its own ink. Your tank endures."],
	"chest": ["Something glints in the gravel.", "A chest, washed in from the dark."],
	"grime": ["The water is turning. Green, and sick.", "Bones rot. The water remembers."],
	"evolve": ["{name} grows stronger.", "{name} has changed."],
}

var _label: Label
var _tween: Tween
var _last := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_label = UIKit.italic("", 34, UIKit.BONE)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector2(0, 150)
	_label.size = Vector2(get_viewport_rect().size.x, 60)
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_label.add_theme_constant_override("shadow_offset_x", 2)
	_label.add_theme_constant_override("shadow_offset_y", 2)
	_label.add_theme_constant_override("shadow_outline_size", 8)
	_label.modulate.a = 0.0
	add_child(_label)


func say(key: String, vars := {}, day := false) -> void:
	var pool: Array = LINES.get(key, [key])
	var line: String = pool[randi() % pool.size()]
	if pool.size() > 1 and _last.get(key, "") == line:
		line = pool[(pool.find(line) + 1) % pool.size()]
	_last[key] = line
	for k in vars:
		line = line.replace("{%s}" % k, str(vars[k]))
	speak(line, day)


func speak(text: String, day := false) -> void:
	_label.text = text
	_label.add_theme_color_override("font_color", UIKit.DAY_TEXT if day else UIKit.BONE)
	_label.add_theme_color_override("font_shadow_color", Color(1, 0.95, 0.85, 0.7) if day else Color(0, 0, 0, 0.9))
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_label, "modulate:a", 1.0, 0.5)
	_tween.tween_interval(2.6)
	_tween.tween_property(_label, "modulate:a", 0.0, 1.0)
