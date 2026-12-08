extends Control
## Stylised floating health bars under every creature (Darkest Dungeon-ish iron frames),
## with a lagging pale "ghost" of recent damage, a thin mana bar, level pips and a boss bar.

const UIKit := preload("res://scripts/ui/ui_kit.gd")

var tank: Node3D
var views: Array = []           # FishView nodes to draw for
var show_names := false
var day := false
var boss_view = null
var hover_view = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	if tank == null:
		return
	views = views.filter(func(v): return is_instance_valid(v))
	for v in views:
		if v.dead or v.is_skeleton or not v.visible:
			continue
		if v == boss_view:
			continue
		var d: Vector2 = v.dims()
		var anchor := Vector3(v.position.x, v.position.y - d.y * 0.62 - 0.12, v.position.z)
		if tank.camera.is_position_behind(anchor):
			continue
		var p: Vector2 = tank.screen_from_world(anchor)
		_draw_bar(v, p)
	if boss_view != null and is_instance_valid(boss_view) and not boss_view.dead:
		_draw_boss(boss_view)


func _draw_bar(v, p: Vector2) -> void:
	var ally: bool = v.side == "ally"
	var w := clampf(46.0 + v.max_hp * 0.32, 56.0, 120.0)
	var h := 9.0
	var r := Rect2(p.x - w * 0.5, p.y, w, h)
	var frac := clampf(v.hp / v.max_hp, 0.0, 1.0)
	var ghost := clampf(v.ghost_hp / v.max_hp, 0.0, 1.0)
	# iron frame
	draw_rect(r.grow(3.0), Color(0.05, 0.04, 0.03, 0.92))
	draw_rect(r.grow(3.0), Color("#5a4630"), false, 1.5)
	draw_rect(r, Color(0.12, 0.08, 0.07))
	# ghost of recent damage, then health
	draw_rect(Rect2(r.position, Vector2(w * ghost, h)), Color(UIKit.BONE, 0.85))
	var col: Color
	if ally:
		col = Color("#6FA36A").lerp(Color("#D9A441"), smoothstep(0.7, 0.35, frac)).lerp(UIKit.BLOOD, smoothstep(0.4, 0.1, frac))
	else:
		col = UIKit.BLOOD.lightened(0.05)
	draw_rect(Rect2(r.position, Vector2(w * frac, h)), col)
	draw_rect(Rect2(r.position, Vector2(w * frac, 2.5)), Color(1, 1, 1, 0.18))
	# segment ticks every 25 HP
	var seg := 25.0
	var n := int(v.max_hp / seg)
	for i in range(1, n + 1):
		var x: float = r.position.x + w * (i * seg / v.max_hp)
		if x < r.end.x - 1.0:
			draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(0, 0, 0, 0.55), 1.0)
	# brass corner studs
	for c in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
		draw_circle(c, 2.2, UIKit.BRASS)
	# mana
	if v.max_mana > 0.0:
		var mr := Rect2(r.position.x, r.end.y + 4.0, w, 3.0)
		draw_rect(mr, Color(0, 0, 0, 0.7))
		draw_rect(Rect2(mr.position, Vector2(w * clampf(v.mana / v.max_mana, 0.0, 1.0), 3.0)), UIKit.GHOST)
	# level pips and evolution stars (allies)
	if ally and v.species != "skeleton":
		var lx := r.position.x - 6.0
		draw_string(UIKit.title_font, Vector2(lx - 24.0, r.end.y + 1.0), str(v.level), HORIZONTAL_ALIGNMENT_RIGHT, 24.0, 16, UIKit.BONE)
		for i in v.evo:
			_star(Vector2(r.end.x + 9.0 + i * 11.0, r.position.y + 4.0), 4.5, UIKit.SUNBEAM)
	if show_names or v == hover_view:
		var pos := Vector2(r.position.x - 40.0, r.position.y - 6.0)
		var name_col := UIKit.DAY_TEXT if day else UIKit.BONE
		draw_string_outline(UIKit.italic_font, pos, v.display_name, HORIZONTAL_ALIGNMENT_CENTER, w + 80.0, 19, 5, Color(1, 0.97, 0.88, 0.75) if day else Color(0, 0, 0, 0.8))
		draw_string(UIKit.italic_font, pos, v.display_name, HORIZONTAL_ALIGNMENT_CENTER, w + 80.0, 19, name_col)
	if v.grabbed:
		draw_string(UIKit.italic_font, Vector2(r.position.x - 40.0, r.end.y + 22.0), "grabbed!", HORIZONTAL_ALIGNMENT_CENTER, w + 80.0, 16, UIKit.BLOOD.lightened(0.3))


func _draw_boss(v) -> void:
	var vp := get_viewport_rect().size
	var w := minf(820.0, vp.x * 0.5)
	var r := Rect2(vp.x * 0.5 - w * 0.5, 128.0, w, 18.0)
	var frac := clampf(v.hp / v.max_hp, 0.0, 1.0)
	var ghost := clampf(v.ghost_hp / v.max_hp, 0.0, 1.0)
	draw_rect(r.grow(5.0), Color(0.04, 0.03, 0.03, 0.95))
	draw_rect(r.grow(5.0), UIKit.BRASS, false, 2.0)
	draw_rect(r, Color(0.1, 0.06, 0.06))
	draw_rect(Rect2(r.position, Vector2(w * ghost, r.size.y)), UIKit.BONE)
	draw_rect(Rect2(r.position, Vector2(w * frac, r.size.y)), UIKit.BLOOD)
	for i in range(1, 10):
		var x := r.position.x + w * i / 10.0
		draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(0, 0, 0, 0.6), 1.5)
	draw_string(UIKit.title_font, Vector2(r.position.x, r.position.y - 10.0), v.display_name.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, w, 30, UIKit.BONE)


func _star(c: Vector2, rad: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2.0 + i * PI / 5.0
		var rr := rad if i % 2 == 0 else rad * 0.45
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, col)
