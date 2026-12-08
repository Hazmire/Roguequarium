extends RefCounted
## Shared look for all UI: fonts, palettes, themes (gothic night / storybook day), widget helpers.

const INK := Color("#0A0807")
const SOOT := Color("#1E1814")
const BONE := Color("#E8DCC0")
const BLOOD := Color("#A3201B")
const BRASS := Color("#B08A4A")
const GHOST := Color("#5FB3A1")
const PARCHMENT := Color("#F1E0BA")
const OAK := Color("#A8784A")
const KELP := Color("#6FA36A")
const LAGOON := Color("#7CC4C0")
const CORAL := Color("#E07A5A")
const SUNBEAM := Color("#D9A441")
const DAY_TEXT := Color("#3A2A1A")

static var title_font: FontFile = load("res://assets/fonts/IMFellEnglishSC.ttf")
static var italic_font: FontFile = load("res://assets/fonts/IMFellEnglishItalic.ttf")
static var body_font: FontFile = load("res://assets/fonts/CrimsonPro.ttf")
static var _themes := {}


static func theme(day: bool) -> Theme:
	var key := "day" if day else "night"
	if _themes.has(key):
		return _themes[key]
	var t := Theme.new()
	t.default_font = body_font
	t.default_font_size = 21
	var text := DAY_TEXT if day else BONE
	for cls in ["Label", "Button", "RichTextLabel", "CheckBox", "LineEdit"]:
		t.set_color("font_color", cls, text)
	t.set_color("default_color", "RichTextLabel", text)
	t.set_color("font_hover_color", "Button", DAY_TEXT if day else Color.WHITE)
	t.set_color("font_pressed_color", "Button", DAY_TEXT if day else BONE)
	t.set_color("font_disabled_color", "Button", Color(text, 0.4))
	t.set_stylebox("panel", "PanelContainer", panel_box(day))
	t.set_stylebox("panel", "Panel", panel_box(day))
	t.set_stylebox("normal", "Button", button_box(day, 0))
	t.set_stylebox("hover", "Button", button_box(day, 1))
	t.set_stylebox("pressed", "Button", button_box(day, 2))
	t.set_stylebox("disabled", "Button", button_box(day, 3))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	var tip := panel_box(day)
	tip.content_margin_left = 10
	tip.content_margin_right = 10
	tip.content_margin_top = 6
	tip.content_margin_bottom = 6
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", text)
	t.set_font("font", "TooltipLabel", body_font)
	t.set_font_size("font_size", "TooltipLabel", 19)
	_themes[key] = t
	return t


static func panel_box(day: bool, alpha := 0.94) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if day:
		sb.bg_color = Color(PARCHMENT, alpha)
		sb.border_color = OAK
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(12)
		sb.shadow_color = Color(0.2, 0.1, 0.0, 0.25)
		sb.shadow_size = 8
	else:
		sb.bg_color = Color(SOOT, alpha)
		sb.border_color = Color(BRASS, 0.85)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(2)
		sb.shadow_color = Color(0, 0, 0, 0.6)
		sb.shadow_size = 10
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	return sb


static func button_box(day: bool, state: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if day:
		sb.bg_color = [KELP.lightened(0.25), KELP.lightened(0.45), KELP, Color(OAK, 0.25)][state]
		sb.border_color = [OAK, DAY_TEXT, DAY_TEXT, Color(OAK, 0.4)][state]
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(9)
	else:
		sb.bg_color = [Color("#2a211b"), Color("#3a2c22"), Color("#4a1612"), Color("#1a1512")][state]
		sb.border_color = [Color("#6b5332"), BRASS, BLOOD, Color("#3a2f24")][state]
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(1)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


static func label(text: String, size := 21, font: Font = null, color = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	if font != null:
		l.add_theme_font_override("font", font)
	if color != null:
		l.add_theme_color_override("font_color", color)
	return l


static func title(text: String, size := 40, color = null) -> Label:
	return label(text, size, title_font, color)


static func italic(text: String, size := 22, color = null) -> Label:
	var l := label(text, size, italic_font, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, size := 21, min_w := 0) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size.x = min_w
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


static func title_button(text: String, size := 30, min_w := 320) -> Button:
	var b := button(text, size, min_w)
	b.add_theme_font_override("font", title_font)
	return b


static func panel(day: bool) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", panel_box(day))
	return p


static func vbox(sep := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep := 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func rarity_color(rarity: String) -> Color:
	match rarity:
		"rare": return GHOST
		"cursed": return BLOOD
	return BRASS


static func breed_color(def: Dictionary) -> Color:
	return Color(def.get("colors", {}).get("body", "#cccccc"))
