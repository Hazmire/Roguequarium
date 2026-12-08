extends Control
## All screens: menu, day (market, roster, care), dusk (lanes, scouting), night HUD (powers),
## dawn report, chest cards, victory / defeat, pause. Talks to game.gd; holds no rules.

const UIKit := preload("res://scripts/ui/ui_kit.gd")
const CombatSim := preload("res://scripts/sim/combat_sim.gd")
const RunState := preload("res://scripts/game/run_state.gd")

var game                  # game.gd
var _screen: Control
var _pause: Control
var _toast: Label
var _night_hud := {}
var _slots: Array = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_toast = UIKit.label("", 24, UIKit.italic_font, UIKit.BONE)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.position = Vector2(0, get_viewport_rect().size.y - 330)
	_toast.size = Vector2(get_viewport_rect().size.x, 40)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.modulate.a = 0.0
	_toast.z_index = 10
	add_child(_toast)


func clear() -> void:
	if _screen != null:
		_screen.queue_free()
	_screen = Control.new()
	_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_screen)
	move_child(_screen, 0)
	_night_hud.clear()
	_slots.clear()


func toast(text: String) -> void:
	_toast.text = text
	var tw := create_tween()
	_toast.modulate.a = 1.0
	tw.tween_interval(1.6)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.6)


func _process(_d: float) -> void:
	if not _night_hud.is_empty() and game.sim != null:
		_update_night_hud()
	for s in _slots:
		s.position = game.tank.screen_from_world(Vector3(s.world.x, s.world.y, 0.0)) - s.size * 0.5


## Absolute placement in the 1920×1080 design space (stretch mode keeps it scaled).
func _place(c: Control, preset: int, offset: Vector2, size := Vector2.ZERO) -> Control:
	_screen.add_child(c)
	var vp := get_viewport_rect().size
	var base := Vector2.ZERO
	match preset:
		Control.PRESET_TOP_RIGHT: base = Vector2(vp.x, 0)
		Control.PRESET_BOTTOM_LEFT: base = Vector2(0, vp.y)
		Control.PRESET_BOTTOM_RIGHT: base = vp
		Control.PRESET_CENTER_TOP: base = Vector2(vp.x * 0.5, 0)
		Control.PRESET_CENTER_BOTTOM: base = Vector2(vp.x * 0.5, vp.y)
		Control.PRESET_CENTER_LEFT: base = Vector2(0, vp.y * 0.5)
		Control.PRESET_CENTER: base = vp * 0.5
	if size != Vector2.ZERO:
		c.size = size
		c.custom_minimum_size.x = maxf(c.custom_minimum_size.x, size.x)
	c.position = base + offset
	return c


# ── menu ───────────────────────────────────────────────────────────────────────

func show_menu() -> void:
	clear()
	theme = UIKit.theme(false)
	var box := UIKit.vbox(14)
	box.position = Vector2(110, 150)
	_screen.add_child(box)
	box.add_child(UIKit.title("ROGUEQUARIUM", 104, UIKit.BONE))
	box.add_child(UIKit.italic("a roguelike of little fish and the things that come at night", 30, UIKit.BRASS))
	var gap := Control.new()
	gap.custom_minimum_size.y = 40
	box.add_child(gap)
	var start := UIKit.title_button("Begin a Run", 34, 380)
	start.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	start.pressed.connect(func():
		game.audio.play("click")
		game.start_run())
	box.add_child(start)
	var how := UIKit.title_button("How to Play", 30, 380)
	how.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(how)
	var quit := UIKit.title_button("Quit", 30, 380)
	quit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	quit.pressed.connect(func(): get_tree().quit())
	box.add_child(quit)
	var help := UIKit.panel(false)
	help.visible = false
	help.position = Vector2(1080, 220)
	help.custom_minimum_size = Vector2(700, 0)
	var ht := RichTextLabel.new()
	ht.bbcode_enabled = true
	ht.fit_content = true
	ht.custom_minimum_size = Vector2(660, 0)
	ht.add_theme_font_size_override("normal_font_size", 21)
	ht.add_theme_font_override("bold_font", UIKit.title_font)
	ht.text = "[b]By day[/b] tend your fish: buy from the Fishmonger, heal, cure, bury the dead and change the water. Drag a fish you already own from the market onto its twin to [b]evolve[/b] it, or buy it as a second fish.\n\n[b]At dusk[/b] place your fish in three lanes. Tanks at the front, healers and Goldie at the back. Enemies may still dive for the back line.\n\n[b]At night[/b] they fight on their own. Click falling [b]coins[/b] before they rot into grime. Use Tank Powers: [b]Q[/b] Tap the Glass, [b]W[/b] Bubble Ward (then click a fish), [b]E[/b] Flake Storm. [b]Space[/b] toggles 2× speed.\n\n[b]At dawn[/b] a chest offers one of three cards that change the run. Some are cursed.\n\nDead fish stay dead. Their bones foul the water; dirty water makes fish sick.\n\nSurvive three nights, then the Inkwell."
	help.add_child(ht)
	_screen.add_child(help)
	how.pressed.connect(func():
		game.audio.play("click")
		help.visible = not help.visible)
	var foot := UIKit.label("Esc pauses during a run  ·  F11 toggles fullscreen", 20, UIKit.italic_font, Color(UIKit.BONE, 0.6))
	foot.position = Vector2(124, 980)
	_screen.add_child(foot)


# ── day ────────────────────────────────────────────────────────────────────────

var desk_tab := "tank"
var _rack_hint: Label
var _bag_info: PanelContainer
var _picker: Control


func show_day() -> void:
	clear()
	theme = UIKit.theme(true)
	_picker = null
	_top_bar(true)
	match game.day_view:
		"tank": _day_tank()
		"rack": _day_rack()
		"desk": _day_desk()
	var go := UIKit.title_button("To Dusk  ▸", 32, 300)
	go.pressed.connect(func():
		game.audio.play("click")
		game.enter_dusk())
	_place(go, Control.PRESET_BOTTOM_RIGHT, Vector2(-330, -100), Vector2(300, 70))


func _nav(text: String, view: String, left: bool) -> void:
	var b := UIKit.title_button(text, 26, 240)
	b.pressed.connect(func(): game.go_view(view))
	if left:
		_place(b, Control.PRESET_CENTER_LEFT, Vector2(20, -35), Vector2(240, 70))
	else:
		_place(b, Control.PRESET_CENTER_RIGHT if false else Control.PRESET_TOP_RIGHT, Vector2(-260, 505), Vector2(240, 70))


func _day_tank() -> void:
	var run = game.run
	_nav("◂  Workbench", "desk", true)
	_nav("Fish Rack  ▸", "rack", false)
	var care := UIKit.panel(true)
	_place(care, Control.PRESET_TOP_LEFT, Vector2(20, 110), Vector2(330, 0))
	var cv := UIKit.vbox(8)
	care.add_child(cv)
	cv.add_child(UIKit.title("The Tank", 30))
	cv.add_child(_grime_meter())
	if not run.skeletons.is_empty():
		cv.add_child(UIKit.italic("The fallen (each fouls the water nightly):", 18))
		for sk in run.skeletons:
			var b := UIKit.button("Bury %s (−12 grime)" % sk["name"], 19)
			b.pressed.connect(func():
				run.bury(sk["id"])
				game.audio.play("thud")
				game.tank.set_grime(run.grime / 100.0)
				game._sync_views(true)
				show_day())
			cv.add_child(b)
	if not run.cards.is_empty():
		cv.add_child(UIKit.title("Pacts & Boons", 24))
		for c in run.cards:
			var cd: Dictionary = game.db.cards[c]
			var l := UIKit.label("• " + cd["name"], 19, null, UIKit.rarity_color(cd["rarity"]).darkened(0.3))
			l.tooltip_text = cd["text"]
			l.mouse_filter = Control.MOUSE_FILTER_PASS
			cv.add_child(l)
	var hint := UIKit.italic("Click left for the Workbench, right for the Fish Rack (or A / D).", 19, UIKit.DAY_TEXT)
	cv.add_child(hint)
	_roster(false)


func _roster(with_care: bool) -> void:
	var run = game.run
	var roster := UIKit.panel(true)
	_place(roster, Control.PRESET_BOTTOM_LEFT, Vector2(20, -232), Vector2(1500, 214))
	var rh := UIKit.hbox(8)
	roster.add_child(rh)
	for f in run.fish:
		rh.add_child(_fish_card(f, with_care))
	for i in range(run.fish.size(), run.max_slots()):
		var empty := UIKit.italic("empty", 18, Color(UIKit.DAY_TEXT, 0.4))
		empty.custom_minimum_size = Vector2(60, 0)
		rh.add_child(empty)


func _day_rack() -> void:
	var run = game.run
	_nav("◂  Tank", "tank", true)
	var p := UIKit.panel(true)
	_place(p, Control.PRESET_BOTTOM_LEFT, Vector2(20, -520), Vector2(420, 0))
	var v := UIKit.vbox(8)
	p.add_child(v)
	v.add_child(UIKit.title("The Fish Rack", 32))
	v.add_child(UIKit.italic("Pick up a bag and drop it into the tank. Drop it onto a twin to evolve that fish.", 19))
	_rack_hint = UIKit.label("", 19, UIKit.italic_font, Color("#7a3a8a"))
	_rack_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_rack_hint)
	_bag_info = PanelContainer.new()
	_bag_info.add_theme_stylebox_override("panel", _card_box("x"))
	_bag_info.visible = false
	v.add_child(_bag_info)
	var row := UIKit.hbox(8)
	var reroll := UIKit.button("Restock (%d)" % RunState.REROLL_COST, 20)
	reroll.disabled = run.coins < RunState.REROLL_COST
	reroll.pressed.connect(func():
		if run.reroll():
			game.audio.play("bubble")
			game._refresh_room()
			show_day())
	row.add_child(reroll)
	var lock := UIKit.button("Unhold stock" if run.shop_locked else "Hold stock", 20)
	lock.tooltip_text = "Keep today's bags for tomorrow."
	lock.pressed.connect(func():
		run.shop_locked = not run.shop_locked
		game.audio.play("click")
		show_day())
	row.add_child(lock)
	v.add_child(row)
	v.add_child(UIKit.label("Tank: %d/%d fish" % [run.fish.size(), run.max_slots()], 19))


func set_rack_hint(text: String) -> void:
	if _rack_hint != null and is_instance_valid(_rack_hint):
		_rack_hint.text = text


func show_bag_info(bag) -> void:
	if _bag_info == null or not is_instance_valid(_bag_info):
		return
	for c in _bag_info.get_children():
		c.queue_free()
	_bag_info.visible = bag != null
	if bag == null:
		return
	var def: Dictionary = game.db.breeds[bag["breed"]]
	var v := UIKit.vbox(2)
	_bag_info.add_child(v)
	var top := UIKit.hbox(8)
	top.add_child(_swatch(def))
	top.add_child(UIKit.title("%s — %d" % [def["name"], game.run.price(bag["breed"])], 24))
	v.add_child(top)
	v.add_child(UIKit.label("Tier %d · %s · prefers the %s lane" % [def["tier"], def["role"].capitalize(), def["preferred_lane"]], 17))
	for k in ["innate", "ability"]:
		var l := UIKit.label(def["text"][k], 17)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 360
		v.add_child(l)
	var twins: Array = game.run.fish.filter(func(f): return f["breed"] == bag["breed"])
	if not twins.is_empty():
		v.add_child(UIKit.italic("Twin in the tank: drop onto %s to evolve." % twins[0]["name"], 17, Color("#7a3a8a")))


# ── workbench shop ─────────────────────────────────────────────────────────────

func _day_desk() -> void:
	var back := UIKit.title_button("Back to the Tank  ▸", 26, 300)
	back.pressed.connect(func(): game.go_view("tank"))
	_place(back, Control.PRESET_BOTTOM_LEFT, Vector2(30, -100), Vector2(300, 70))
	var p := UIKit.panel(true)
	_place(p, Control.PRESET_TOP_RIGHT, Vector2(-900, 100), Vector2(880, 0))
	var v := UIKit.vbox(10)
	p.add_child(v)
	v.add_child(UIKit.title("The Workbench", 34))
	var tabs := UIKit.hbox(8)
	for t in [["tank", "Tank Upgrades"], ["hands", "Your Hands"], ["items", "Items & Care"]]:
		var b := UIKit.title_button(t[1], 22, 260)
		b.toggle_mode = true
		b.button_pressed = desk_tab == t[0]
		b.pressed.connect(func():
			desk_tab = t[0]
			game.audio.play("click")
			show_day())
		tabs.add_child(b)
	v.add_child(tabs)
	match desk_tab:
		"tank":
			v.add_child(UIKit.italic("Improve the tank itself. Each line splits into a specialist path at the end.", 18))
			for tr in game.run.upgrade_defs.get("tank", {}):
				v.add_child(_track_row(tr))
		"hands":
			v.add_child(UIKit.italic("Your own part in the fight: clicks, coins, powers, food and flicks.", 18))
			for tr in game.run.upgrade_defs.get("hands", {}):
				v.add_child(_track_row(tr))
		"items":
			_items_tab(v)


func _track_row(tr: String) -> Control:
	var run = game.run
	var d: Dictionary = run.track_def(tr)
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _card_box("x"))
	var h := UIKit.hbox(12)
	row.add_child(h)
	var info := UIKit.vbox(2)
	info.custom_minimum_size.x = 470
	var lv: int = run.level_of(tr)
	var pips := ""
	for i in d["costs"].size():
		pips += "●" if i < lv else "○"
	pips += "  ◆" if run.branches.has(tr) else "  ◇"
	var title := UIKit.hbox(10)
	title.add_child(UIKit.title("%s %s" % [d.get("icon", ""), d["name"]], 24))
	title.add_child(UIKit.label(pips, 22, null, UIKit.OAK.darkened(0.2)))
	info.add_child(title)
	var txt := UIKit.label(d["text"], 17)
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(txt)
	h.add_child(info)
	var cost: int = run.upgrade_cost(tr)
	if run.branches.has(tr):
		var opt: Dictionary = d["branch"]["options"][run.branches[tr]]
		var l := UIKit.label("Mastered: %s\n%s" % [opt["name"], opt["text"]], 17, null, Color("#5a3a7a"))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 300
		h.add_child(l)
	elif lv < d["costs"].size():
		var b := UIKit.button("Upgrade — %d" % cost, 20, 200)
		b.disabled = run.coins < cost
		b.pressed.connect(func(): _buy_upgrade(tr, ""))
		h.add_child(b)
	else:
		var opts := UIKit.vbox(4)
		for o in d["branch"]["options"]:
			var od: Dictionary = d["branch"]["options"][o]
			var b := UIKit.button("%s — %d" % [od["name"], cost], 18, 300)
			b.tooltip_text = od["text"]
			b.disabled = run.coins < cost
			b.pressed.connect(func(): _buy_upgrade(tr, o))
			opts.add_child(b)
			var ol := UIKit.label(od["text"], 15, null, Color(UIKit.DAY_TEXT, 0.7))
			ol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ol.custom_minimum_size.x = 300
			opts.add_child(ol)
		h.add_child(opts)
	return row


func _buy_upgrade(tr: String, opt: String) -> void:
	var r: Dictionary = game.run.buy_upgrade(tr, opt)
	if r["ok"]:
		game.audio.play("evolve" if opt != "" else "buy")
		if tr == "capacity" or tr == "filtration" or tr == "decor":
			game._sync_views(true)
		show_day()
	else:
		toast(r["reason"])


func _items_tab(v: VBoxContainer) -> void:
	var run = game.run
	v.add_child(UIKit.italic("Give an item to a fish (two each). Care supplies are always in stock.", 18))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	for i in run.shop_items.size():
		var id: String = run.shop_items[i]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _card_box(id))
		card.custom_minimum_size = Vector2(410, 0)
		var cv := UIKit.vbox(2)
		card.add_child(cv)
		if id == "":
			cv.add_child(UIKit.italic("— sold —", 18, Color(UIKit.DAY_TEXT, 0.5)))
		else:
			var d: Dictionary = run.item_defs[id]
			cv.add_child(UIKit.title("%s — %d" % [d["name"], run.item_price(id)], 22))
			cv.add_child(UIKit.label(d["text"], 17))
			var b := UIKit.button("Give to…", 18, 140)
			b.disabled = run.coins < run.item_price(id)
			b.pressed.connect(func(): _pick_fish("Give %s to:" % d["name"], func(fid): return run.buy_item(i, fid)))
			cv.add_child(b)
		grid.add_child(card)
	v.add_child(UIKit.title("Care", 24))
	var care := UIKit.hbox(10)
	var heal := UIKit.button("Healing Flakes — %d" % RunState.HEAL_COST, 19)
	heal.tooltip_text = "Heal one fish to full."
	heal.pressed.connect(func(): _pick_fish("Heal which fish?", func(fid): return run.heal(fid)))
	care.add_child(heal)
	var cure := UIKit.button("Medicated Flakes — %d" % RunState.CURE_COST, 19)
	cure.tooltip_text = "Cure all ailments on one fish."
	cure.pressed.connect(func(): _pick_fish("Cure which fish?", func(fid): return run.cure(fid)))
	care.add_child(cure)
	var wc := UIKit.button("Water Conditioner — %d" % RunState.WATER_CHANGE_COST, 19)
	wc.tooltip_text = "Removes 40 grime."
	wc.pressed.connect(func():
		var r: Dictionary = run.water_change()
		if r["ok"]:
			game.audio.play("splash")
			game.tank.set_grime(run.grime / 100.0)
			show_day()
		else:
			toast(r["reason"]))
	care.add_child(wc)
	v.add_child(care)


func _pick_fish(title: String, action: Callable) -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
	var p := UIKit.panel(true)
	_picker = p
	_place(p, Control.PRESET_CENTER, Vector2(-420, -120), Vector2(840, 0))
	var v := UIKit.vbox(8)
	p.add_child(v)
	v.add_child(UIKit.title(title, 28))
	var grid := GridContainer.new()
	grid.columns = 3
	v.add_child(grid)
	for f in game.run.fish:
		var b := UIKit.button("%s (%s) · HP %d/%d · items %d" % [f["name"], game.db.breeds[f["breed"]]["name"], int(f["hp"]), int(game.run.max_hp(f)), f["items"].size()], 17, 260)
		b.pressed.connect(func():
			var r: Dictionary = action.call(f["id"])
			if r["ok"]:
				game.audio.play("heal")
				var fv = game.views.get(f["id"])
				if fv:
					fv.on_heal(0)
				game._sync_views(true)
				show_day()
			else:
				toast(r["reason"]))
		grid.add_child(b)
	var c := UIKit.button("Cancel", 18)
	c.pressed.connect(func(): p.queue_free())
	v.add_child(c)


func _top_bar(day: bool) -> void:
	var run = game.run
	var bar := UIKit.panel(day)
	_place(bar, Control.PRESET_CENTER_TOP, Vector2(-420, 14), Vector2(840, 0))
	var h := UIKit.hbox(26)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(h)
	var title := "Night %d of %d" % [run.night + 1, RunState.NIGHTS] if not run.is_boss_night() else "The Inkwell"
	h.add_child(UIKit.title(("Day %d · " % (run.night + 1) if day else "") + title, 30))
	var pips := ""
	for i in RunState.NIGHTS:
		pips += "● " if i < run.night else "○ "
	pips += "☠"
	h.add_child(UIKit.label(pips, 24, null, UIKit.BLOOD if not day else UIKit.OAK))
	var coins := UIKit.title("%d coins" % run.coins, 28, UIKit.SUNBEAM.darkened(0.25) if day else UIKit.SUNBEAM)
	coins.name = "Coins"
	h.add_child(coins)
	h.add_child(UIKit.label("%d/%d fish" % [run.fish.size(), run.max_slots()], 22))


func _grime_meter() -> Control:
	var run = game.run
	var v := UIKit.vbox(2)
	v.add_child(UIKit.label("Water: %s (%d)" % [run.grime_stage(), int(run.grime)], 20))
	var pb := ProgressBar.new()
	pb.max_value = 100
	pb.value = run.grime
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(280, 14)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(UIKit.LAGOON, 0.5)
	bg.set_corner_radius_all(6)
	var fg := StyleBoxFlat.new()
	fg.bg_color = Color("#6a8a2a").lerp(Color("#3a4a10"), run.grime / 100.0)
	fg.set_corner_radius_all(6)
	pb.add_theme_stylebox_override("background", bg)
	pb.add_theme_stylebox_override("fill", fg)
	pb.tooltip_text = "Clear < 20 · Cloudy < 40 · Green < 60 (1 ailment each dawn) · Foul < 80 (2) · Rancid (3)"
	v.add_child(pb)
	return v


func _card_box(breed: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#fff6de") if breed != "" else Color(0, 0, 0, 0.05)
	sb.border_color = UIKit.OAK
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _swatch(def: Dictionary) -> Control:
	var c := ColorRect.new()
	c.color = UIKit.breed_color(def)
	c.custom_minimum_size = Vector2(22, 22)
	return c


func _fish_card(f: Dictionary, care: bool) -> Control:
	var run = game.run
	var def: Dictionary = game.db.breeds[f["breed"]]
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _card_box(f["breed"]))
	p.custom_minimum_size = Vector2(205, 0)
	var v := UIKit.vbox(2)
	p.add_child(v)
	var top := UIKit.hbox(6)
	top.add_child(_swatch(def))
	top.add_child(UIKit.title(f["name"], 22))
	v.add_child(top)
	var evo: String = run.evo_name(f)
	v.add_child(UIKit.label("%s · Lv %d%s" % [def["name"], f["level"], (" · " + evo) if evo != "" else ""], 16, null, Color(UIKit.DAY_TEXT, 0.8)))
	var mhp: float = run.max_hp(f)
	v.add_child(_mini_bar(f["hp"] / mhp, Color("#6FA36A").lerp(UIKit.BLOOD, 1.0 - f["hp"] / mhp), "HP %d/%d" % [int(f["hp"]), int(mhp)]))
	v.add_child(_mini_bar(float(f["xp"]) / run.xp_to_next(f), UIKit.LAGOON.darkened(0.2), "XP %d/%d" % [f["xp"], run.xp_to_next(f)]))
	if not f["ailments"].is_empty():
		var al := UIKit.label(", ".join(f["ailments"].map(func(a): return a.replace("_", " ").capitalize())), 16, null, Color("#5a7a10"))
		al.tooltip_text = "\n".join(f["ailments"].map(func(a): return RunState.AILMENTS[a]))
		al.mouse_filter = Control.MOUSE_FILTER_PASS
		v.add_child(al)
	if not f["items"].is_empty():
		var il := UIKit.label("◈ " + ", ".join(f["items"].map(func(i): return run.item_defs[i]["name"])), 15, null, Color("#5a3a7a"))
		v.add_child(il)
	if care:
		pass
	else:
		var row := UIKit.hbox(4)
		var heal := UIKit.button("Heal %d" % RunState.HEAL_COST, 16)
		heal.visible = false
		heal.tooltip_text = "Healing Flakes: restore half of max HP."
		heal.disabled = f["hp"] >= mhp - 0.5
		heal.pressed.connect(func():
			var r: Dictionary = run.heal(f["id"])
			if r["ok"]:
				game.audio.play("heal")
				var fv = game.views.get(f["id"])
				if fv:
					fv.hp = f["hp"]
					fv.on_heal(0)
				show_day()
			else:
				toast(r["reason"]))
		row.add_child(heal)
		if false:
			var cure := UIKit.button("Cure %d" % RunState.CURE_COST, 16)
			cure.tooltip_text = "Medicated Flakes: remove all ailments."
			cure.pressed.connect(func():
				var r: Dictionary = run.cure(f["id"])
				if r["ok"]:
					game.audio.play("heal")
					game._sync_views(true)
					show_day()
				else:
					toast(r["reason"]))
			row.add_child(cure)
		var rel := UIKit.button("Release", 16)
		rel.tooltip_text = "Let %s go for %d coins." % [f["name"], run.price(f["breed"]) / 2]
		rel.pressed.connect(func():
			run.release(f["id"])
			game.audio.play("splash")
			game._sync_views(true)
			show_day())
		row.add_child(rel)
		v.add_child(row)
	p.mouse_entered.connect(func(): game.bars.hover_view = game.views.get(f["id"]))
	return p


func _mini_bar(frac: float, col: Color, text: String) -> Control:
	var pb := ProgressBar.new()
	pb.max_value = 1.0
	pb.value = clampf(frac, 0.0, 1.0)
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(200, 18)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.15)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = col
	fg.set_corner_radius_all(4)
	pb.add_theme_stylebox_override("background", bg)
	pb.add_theme_stylebox_override("fill", fg)
	var l := UIKit.label(text, 14)
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pb.add_child(l)
	return pb


# ── dusk ───────────────────────────────────────────────────────────────────────

func show_dusk() -> void:
	clear()
	theme = UIKit.theme(false)
	var run = game.run
	_top_bar(false)
	var hint := UIKit.italic("Drag fish between lanes. Tanks hold the front; healers and Goldie prefer the back.", 22, UIKit.BONE)
	_place(hint, Control.PRESET_CENTER_TOP, Vector2(-560, 96), Vector2(1120, 30))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# lane headers
	for lane in RunState.LANES:
		var x: float = CombatSim.LANE_X[lane]
		var sp: Vector2 = game.tank.screen_from_world(Vector3(x, 3.6, 0))
		var l := UIKit.title(lane.to_upper(), 30, UIKit.BRASS)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.position = sp - Vector2(100, 40)
		l.size = Vector2(200, 40)
		_screen.add_child(l)
	# slots
	for lane in RunState.LANES:
		for slot in 2:
			var s := SlotBox.new()
			s.ui = self
			s.lane = lane
			s.slot = slot
			s.world = game.slot_pos(lane, slot) + Vector2(0, -1.4)
			s.size = Vector2(170, 62)
			s.fish = run.occupant(lane, slot)
			_screen.add_child(s)
			s.build()
			_slots.append(s)
	# bench for unplaced fish
	var unplaced: Array = run.fish.filter(func(f): return f["lane"] == "")
	var bench := SlotBox.new()
	bench.ui = self
	bench.lane = ""
	bench.slot = -1
	bench.fish = null
	bench.size = Vector2(560, 70)
	bench.position = Vector2(40, 900)
	_screen.add_child(bench)
	bench.build()
	bench.set_bench(unplaced)

	# scouting
	var scout := UIKit.panel(false)
	_place(scout, Control.PRESET_TOP_RIGHT, Vector2(-450, 110), Vector2(430, 0))
	var sv := UIKit.vbox(6)
	scout.add_child(sv)
	var nd: Dictionary = run.night_def()
	sv.add_child(UIKit.title("Tonight: " + nd.get("name", "?"), 28))
	var waves: Array = nd.get("waves", [])
	for wi in waves.size():
		var counts := {}
		for s in waves[wi]["spawn"]:
			counts[s[0]] = counts.get(s[0], 0) + 1
		if wi == 0:
			var parts := []
			for k in counts:
				parts.append("%d × %s" % [counts[k], game.db.enemies[k]["name"]])
			sv.add_child(UIKit.label("Wave 1: " + ", ".join(parts), 20))
			for k in counts:
				var tl := UIKit.label("   " + game.db.enemies[k]["text"], 17, null, Color(UIKit.BONE, 0.7))
				tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				tl.custom_minimum_size.x = 390
				sv.add_child(tl)
		else:
			var n: int = waves[wi]["spawn"].size()
			sv.add_child(UIKit.label("Wave %d: %s" % [wi + 1, "shapes in the dark ×%d" % n], 20, null, Color(UIKit.BONE, 0.6)))
	if run.mods.get("extra_wave", false):
		sv.add_child(UIKit.label("The Long Night: one more wave.", 19, null, UIKit.BLOOD.lightened(0.3)))
	sv.add_child(UIKit.italic("Powers: Q Tap the Glass · W Bubble Ward · E Flake Storm. Click coins as they fall.", 17, UIKit.GHOST))

	var back := UIKit.title_button("◂  Back to Day", 26, 260)
	back.pressed.connect(func():
		game.audio.play("click")
		game.enter_day())
	_place(back, Control.PRESET_BOTTOM_RIGHT, Vector2(-640, -110), Vector2(260, 70))
	var go := UIKit.title_button("Begin the Night  ▸", 30, 340)
	go.pressed.connect(func():
		game.audio.play("click")
		game.enter_night())
	_place(go, Control.PRESET_BOTTOM_RIGHT, Vector2(-370, -110), Vector2(340, 70))


func place_fish(fish_id: int, lane: String, slot: int) -> void:
	var run = game.run
	if lane == "":
		var f = run.get_fish(fish_id)
		if f:
			f["lane"] = ""
			f["slot"] = -1
	else:
		run.place(fish_id, lane, slot)
	game.audio.play("bubble")
	game._park_for_placement()
	show_dusk()


# ── night ──────────────────────────────────────────────────────────────────────

func show_night() -> void:
	clear()
	theme = UIKit.theme(false)
	var run = game.run
	var top := UIKit.panel(false)
	_place(top, Control.PRESET_CENTER_TOP, Vector2(-300, 14), Vector2(600, 0))
	var th := UIKit.hbox(24)
	th.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_child(th)
	var title := UIKit.title(run.night_def().get("name", "Night"), 30)
	th.add_child(title)
	var wave := UIKit.label("", 22)
	th.add_child(wave)
	var coins := UIKit.title("", 28, UIKit.SUNBEAM)
	th.add_child(coins)
	_night_hud["wave"] = wave
	_night_hud["coins"] = coins

	var bar := UIKit.panel(false)
	_place(bar, Control.PRESET_CENTER_BOTTOM, Vector2(-430, -120), Vector2(860, 0))
	var bh := UIKit.hbox(12)
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(bh)
	var keys := {"tap_glass": "Q", "bubble_ward": "W", "flake_storm": "E"}
	for p in CombatSim.POWERS:
		var b := UIKit.button("", 20, 240)
		b.custom_minimum_size.y = 64
		b.tooltip_text = CombatSim.POWERS[p]["text"]
		b.pressed.connect(func(): game.use_power(p))
		bh.add_child(b)
		_night_hud[p] = [b, keys[p]]
	var acts := UIKit.label("", 19, null, UIKit.BONE)
	acts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(acts, Control.PRESET_CENTER_BOTTOM, Vector2(-700, -160), Vector2(1400, 30))
	acts.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	acts.add_theme_constant_override("outline_size", 6)
	_night_hud["acts"] = acts
	var speed := UIKit.button("1×", 22, 70)
	speed.custom_minimum_size.y = 64
	speed.tooltip_text = "Toggle 2× speed (Space)."
	speed.pressed.connect(func(): game.toggle_speed())
	bh.add_child(speed)
	_night_hud["speed"] = speed


func _update_night_hud() -> void:
	var sim = game.sim
	_night_hud["coins"].text = "%d coins" % sim.coins
	var nwaves: int = sim._waves.size()
	_night_hud["wave"].text = "Wave %d/%d" % [mini(sim._next_wave, nwaves), nwaves]
	for p in CombatSim.POWERS:
		var b: Button = _night_hud[p][0]
		var cd: float = sim.power_cd[p]
		var nm: String = CombatSim.POWERS[p]["name"]
		b.text = "[%s] %s%s" % [_night_hud[p][1], nm, ("  %ds" % ceili(cd)) if cd > 0.0 else ""]
		b.disabled = cd > 0.0
		if game.pending_power == p:
			b.text = "Click a fish…"
	_night_hud["speed"].text = "%d×" % int(game.sim_speed)
	var cd := func(k: String) -> String:
		var c: float = sim.action_cd[k]
		return "ready" if c <= 0.0 else "%ds" % ceili(c)
	_night_hud["acts"].text = "Click invader: bite %d   ·   Drag invader: flick (%s)   ·   Drag fish → invader: command (%s)   ·   Right-click: food (%s)" % [
		int(sim.mods.get("click_damage", 3.0)), cd.call("flick"), cd.call("command"), cd.call("pellet")]


# ── dawn & chest ───────────────────────────────────────────────────────────────

func show_dawn() -> void:
	clear()
	theme = UIKit.theme(false)
	var run = game.run
	var rep: Dictionary = game.report
	var d: Dictionary = game.dawn_info
	var p := UIKit.panel(false)
	_place(p, Control.PRESET_CENTER_LEFT, Vector2(80, -330), Vector2(620, 0))
	var v := UIKit.vbox(8)
	p.add_child(v)
	v.add_child(UIKit.title("Dawn", 48))
	v.add_child(UIKit.italic("The water stills. Count what is left.", 22, UIKit.BRASS))
	var survived: int = run.fish.size()
	v.add_child(UIKit.label("Survived: %d   ·   Lost: %d" % [survived, rep["deaths"].size()], 24))
	for n in rep["deaths"]:
		v.add_child(UIKit.label("   ✝ %s — bones on the gravel" % n, 21, null, UIKit.BLOOD.lightened(0.35)))
	v.add_child(UIKit.label("Coins gathered: %+d   ·   Interest: +%d" % [rep["coins"], d["interest"]], 21, null, UIKit.SUNBEAM))
	for lv in rep["levels"]:
		v.add_child(UIKit.label("   ★ %s reached level %d" % lv, 21, null, UIKit.GHOST))
	if rep["rot"] > 0:
		v.add_child(UIKit.label("%d coins rotted on the gravel." % rep["rot"], 19, null, Color(UIKit.BONE, 0.7)))
	v.add_child(UIKit.label("Water: %s (%d → %d)%s" % [run.grime_stage(), int(d["grime_before"]), int(d["grime_after"]),
		("   · the shrimp cleaned %d" % int(d["tidy"])) if d["tidy"] > 0 else ""], 21))
	for a in d["ailments"]:
		v.add_child(UIKit.label("   ☣ %s caught %s" % [a[0], RunState.AILMENTS[a[1]]], 20, null, Color("#9ab84a")))
	var b := UIKit.title_button("Open the Chest", 30, 340)
	b.pressed.connect(func():
		b.disabled = true
		game.audio.play("click")
		p.visible = false
		game.open_chest())
	v.add_child(b)


func show_chest(options: Array, tier: String) -> void:
	clear()
	theme = UIKit.theme(false)
	var head := UIKit.title({"driftwood": "A Driftwood Chest", "iron": "An Iron Chest", "bone": "A Bone Chest"}.get(tier, "A Chest"), 44, UIKit.BONE)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(head, Control.PRESET_CENTER_TOP, Vector2(-500, 110), Vector2(1000, 60))
	var sub := UIKit.italic("Choose one. It will shape the rest of the run.", 24, UIKit.BRASS)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(sub, Control.PRESET_CENTER_TOP, Vector2(-500, 170), Vector2(1000, 40))
	var row := UIKit.hbox(30)
	_place(row, Control.PRESET_CENTER, Vector2(-555, -230))
	for id in options:
		var c: Dictionary = game.db.cards[id]
		var card := PanelContainer.new()
		var sb := UIKit.panel_box(false, 0.97)
		sb.border_color = UIKit.rarity_color(c["rarity"])
		sb.set_border_width_all(3)
		card.add_theme_stylebox_override("panel", sb)
		card.custom_minimum_size = Vector2(350, 400)
		var v := UIKit.vbox(14)
		card.add_child(v)
		var rl := UIKit.label(c["rarity"].to_upper() + (" PACT" if c["rarity"] == "cursed" else ""), 18, null, UIKit.rarity_color(c["rarity"]).lightened(0.2))
		rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(rl)
		var nl := UIKit.title(c["name"], 34)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(nl)
		var tl := UIKit.label(c["text"], 22)
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(tl)
		var pick := UIKit.title_button("Take it", 26, 200)
		pick.pressed.connect(func(): game.choose_card(id))
		v.add_child(pick)
		row.add_child(card)
	if options.is_empty():
		var b := UIKit.title_button("The chest is empty. Onward.", 26, 420)
		b.pressed.connect(func():
			game.run.advance_night()
			game.enter_day())
		row.add_child(b)


# ── end ────────────────────────────────────────────────────────────────────────

func show_end(victory: bool) -> void:
	clear()
	theme = UIKit.theme(victory)
	var run = game.run
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.0 if victory else 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(shade)
	var p := UIKit.panel(victory)
	_place(p, Control.PRESET_CENTER, Vector2(-380, -260), Vector2(760, 0))
	var v := UIKit.vbox(12)
	p.add_child(v)
	var t := UIKit.title("The Inkwell Sinks" if victory else "The Tank Falls Silent", 52)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := UIKit.italic("Your little fish saw the dawn. For now, the water is theirs." if victory else
		"Nothing moves but the bubbles. Perhaps another tank, another night.", 24)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	v.add_child(UIKit.label("Nights survived: %d   ·   Enemies slain: %d   ·   Fish lost: %d" % [run.stats["nights"] - (0 if victory else 1), run.stats["kills"], run.stats["deaths"]], 22))
	v.add_child(UIKit.label("Coins earned: %d   ·   Cards taken: %d" % [run.stats["coins_earned"], run.cards.size()], 22))
	if victory:
		var names: Array = run.fish.map(func(f): return "%s (Lv %d)" % [f["name"], f["level"]])
		var sl := UIKit.label("Survivors: " + ", ".join(names), 21)
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(sl)
		v.add_child(UIKit.italic("This is the end of the first act. More of the deep is coming.", 20))
	var b := UIKit.title_button("Return to the Menu", 30, 380)
	b.pressed.connect(func(): game.enter_menu())
	v.add_child(b)
	var q := UIKit.title_button("Quit", 26, 380)
	q.pressed.connect(func(): get_tree().quit())
	v.add_child(q)


# ── pause ──────────────────────────────────────────────────────────────────────

func toggle_pause() -> void:
	if _pause != null:
		_pause.queue_free()
		_pause = null
		get_tree().paused = false
		return
	get_tree().paused = true
	_pause = ColorRect.new()
	(_pause as ColorRect).color = Color(0, 0, 0, 0.6)
	_pause.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.theme = UIKit.theme(false)
	add_child(_pause)
	var p := UIKit.panel(false)
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.position = Vector2(-220, -170)
	p.size = Vector2(440, 0)
	_pause.add_child(p)
	var v := UIKit.vbox(12)
	p.add_child(v)
	var t := UIKit.title("Paused", 44)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var r := UIKit.title_button("Resume", 28, 380)
	r.pressed.connect(toggle_pause)
	v.add_child(r)
	var a := UIKit.title_button("Abandon Run", 28, 380)
	a.pressed.connect(func():
		toggle_pause()
		game.enter_menu())
	v.add_child(a)
	var q := UIKit.title_button("Quit to Desktop", 28, 380)
	q.pressed.connect(func(): get_tree().quit())
	v.add_child(q)


# ── drag & drop widgets ────────────────────────────────────────────────────────

class SlotBox extends PanelContainer:
	var ui
	var lane := ""
	var slot := 0
	var world := Vector2.ZERO
	var fish = null
	var _bench: Array = []

	func build() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.1, 0.08, 0.06, 0.55 if fish == null else 0.85)
		sb.border_color = Color("#b08a4a") if fish != null else Color(0.69, 0.54, 0.29, 0.5)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(3)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		add_theme_stylebox_override("panel", sb)
		mouse_default_cursor_shape = Control.CURSOR_DRAG if fish != null else Control.CURSOR_ARROW
		if lane == "":
			return
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		add_child(v)
		var l := Label.new()
		l.add_theme_font_override("font", UIKit.title_font)
		l.add_theme_font_size_override("font_size", 22)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.text = fish["name"] if fish != null else "empty"
		l.add_theme_color_override("font_color", UIKit.BONE if fish != null else Color(0.9, 0.86, 0.75, 0.4))
		v.add_child(l)
		if fish != null:
			var s := Label.new()
			s.add_theme_font_size_override("font_size", 16)
			s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			s.text = "%s · Lv %d" % [ui.game.db.breeds[fish["breed"]]["name"], fish["level"]]
			s.add_theme_color_override("font_color", Color(0.9, 0.86, 0.75, 0.75))
			v.add_child(s)

	func set_bench(list: Array) -> void:
		_bench = list
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		add_child(h)
		var l := Label.new()
		l.text = "Unplaced:" if not list.is_empty() else "Unplaced: none (drag a fish here to bench it)"
		l.add_theme_color_override("font_color", Color(0.9, 0.86, 0.75, 0.7))
		h.add_child(l)
		for f in list:
			var t := SlotBox.new()
			t.ui = ui
			t.lane = "bench_token"
			t.fish = f
			t.custom_minimum_size = Vector2(150, 50)
			h.add_child(t)
			t.build_token()

	func build_token() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.2, 0.15, 0.1, 0.9)
		sb.border_color = Color("#b08a4a")
		sb.set_border_width_all(1)
		add_theme_stylebox_override("panel", sb)
		var l := Label.new()
		l.text = fish["name"]
		l.add_theme_font_override("font", UIKit.title_font)
		l.add_theme_font_size_override("font_size", 20)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(l)
		mouse_default_cursor_shape = Control.CURSOR_DRAG

	func _get_drag_data(_p: Vector2):
		if fish == null:
			return null
		var prev := Label.new()
		prev.text = fish["name"]
		prev.add_theme_font_override("font", UIKit.title_font)
		prev.add_theme_font_size_override("font_size", 26)
		prev.add_theme_color_override("font_color", UIKit.BONE)
		set_drag_preview(prev)
		return {"fish": fish["id"]}

	func _can_drop_data(_p: Vector2, data) -> bool:
		return data is Dictionary and data.has("fish") and lane != "bench_token"

	func _drop_data(_p: Vector2, data) -> void:
		if lane == "":
			ui.place_fish(data["fish"], "", -1)
		else:
			ui.place_fish(data["fish"], lane, slot)
