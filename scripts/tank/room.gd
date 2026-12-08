extends Node3D
## The room around the tank: the fish rack (right) with bagged fish for sale, and the
## workbench (left) where upgrades are bought. The bench grows grimmer as the run goes on.

const FishView := preload("res://scripts/fish/fish_view.gd")
const BAG_SHADER := preload("res://shaders/bag.gdshader")

const RACK_X := 24.0
const DESK_X := -25.0
const SHELF_Y := [1.6, -3.4]
const BAG_SLOTS := [Vector3(20.6, 1.6, -0.6), Vector3(24.0, 1.6, -0.6), Vector3(27.4, 1.6, -0.6),
	Vector3(22.3, -3.4, -0.6), Vector3(25.7, -3.4, -0.6)]

var tank: Node3D
var bags: Array = []          # {node, mat, view, index, breed, tag}
var _props: Node3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_build_rack()
	_build_desk_base()
	_props = Node3D.new()
	add_child(_props)
	_room_layer(self)


## Room geometry lives on render layer 2 so the tank's "sunlight" never reaches it.
func _room_layer(n: Node) -> void:
	for c in n.get_children():
		if c is VisualInstance3D and not (c is Light3D):
			c.layers = 2
		_room_layer(c)


# ── rack ───────────────────────────────────────────────────────────────────────

func _build_rack() -> void:
	var steel := _mat(Color("#6d7173"), 0.4, 0.8)
	for x in [RACK_X - 5.4, RACK_X + 5.4]:
		for z in [-2.0, 1.0]:
			_box(Vector3(0.18, 25.0, 0.18), steel, Vector3(x, -7.0, z))
	for y in SHELF_Y:
		_box(Vector3(11.2, 0.12, 3.4), _mat(Color("#8a8e8f"), 0.5, 0.6), Vector3(RACK_X, y - 1.15, -0.5))
		# wire front lip
		_box(Vector3(11.2, 0.06, 0.06), steel, Vector3(RACK_X, y - 0.9, 1.15))
	_box(Vector3(11.2, 0.12, 3.4), steel, Vector3(RACK_X, -12.0, -0.5))
	var sign := Label3D.new()
	sign.text = "FRESH FISH"
	sign.font = load("res://assets/fonts/IMFellEnglishSC.ttf")
	sign.font_size = 120
	sign.pixel_size = 0.012
	sign.modulate = Color("#e8dcc0")
	sign.position = Vector3(RACK_X, 5.0, -0.4)
	add_child(sign)
	var tube := OmniLight3D.new()
	tube.light_color = Color("#d8f0ff")
	tube.light_energy = 1.6
	tube.omni_range = 12.0
	tube.position = Vector3(RACK_X, 6.5, 3.0)
	add_child(tube)


## Fill the rack from the shop list ("" = empty hook).
func set_stock(shop: Array, prices: Callable, names: Callable) -> void:
	for b in bags:
		b["node"].queue_free()
	bags.clear()
	for i in shop.size():
		if shop[i] == "" or i >= BAG_SLOTS.size():
			continue
		bags.append(_make_bag(i, shop[i], BAG_SLOTS[i], prices.call(shop[i]), names.call(shop[i])))


func _make_bag(i: int, breed: String, at: Vector3, price: int, title: String) -> Dictionary:
	var root := Node3D.new()
	root.position = at
	add_child(root)
	var m := MeshInstance3D.new()
	m.mesh = _bag_mesh()
	var mat := ShaderMaterial.new()
	mat.shader = BAG_SHADER
	m.material_override = mat
	root.add_child(m)
	var water := MeshInstance3D.new()      # the water inside, faintly blue
	var sm := SphereMesh.new()
	sm.radius = 0.95
	sm.height = 1.7
	water.mesh = sm
	water.position.y = -0.1
	var wm := ShaderMaterial.new()
	wm.shader = BAG_SHADER
	wm.set_shader_parameter("tint", Color(0.55, 0.8, 0.95))
	wm.set_shader_parameter("water_line", 9.0)
	water.material_override = wm
	water.scale = Vector3(1.0, 0.85, 1.0)
	root.add_child(water)
	var v := FishView.new()
	root.add_child(v)
	v.setup(breed, "ally", null, 0.62)
	v.place(Vector2.ZERO)
	v.position = Vector3(0, -0.1, 0)
	v.in_bag = true
	var tag := Label3D.new()
	tag.text = "%s\n%d coins" % [title, price]
	tag.font = load("res://assets/fonts/IMFellEnglishSC.ttf")
	tag.font_size = 54
	tag.pixel_size = 0.008
	tag.outline_size = 10
	tag.modulate = Color("#e8dcc0")
	tag.position = Vector3(0, -1.75, 1.2)
	tag.no_depth_test = true
	root.add_child(tag)
	return {"node": root, "mat": mat, "view": v, "index": i, "breed": breed, "tag": tag, "home": at}


func _bag_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 22
	var segs := 20
	var grid := []
	for i in rings + 1:
		var s := float(i) / rings          # 0 bottom → 1 knot
		var y := lerpf(-1.0, 1.35, s)
		var r := 1.0 * pow(sin(PI * clampf(s * 0.82 + 0.06, 0.0, 1.0)), 0.7)
		r = lerpf(r, 0.08, smoothstep(0.62, 0.86, s))     # gathered neck
		r += smoothstep(0.88, 1.0, s) * 0.18              # knot ears flare
		var row := []
		for j in segs + 1:
			var a := TAU * j / segs
			var wob := 1.0 + 0.05 * sin(a * 5.0 + s * 9.0)
			row.append(Vector3(cos(a) * r * wob, y, sin(a) * r * wob * 0.85))
		grid.append(row)
	for i in rings:
		for j in segs:
			st.add_vertex(grid[i][j]); st.add_vertex(grid[i][j + 1]); st.add_vertex(grid[i + 1][j + 1])
			st.add_vertex(grid[i][j]); st.add_vertex(grid[i + 1][j + 1]); st.add_vertex(grid[i + 1][j])
	st.generate_normals()
	return st.commit()


func bag_at_screen(cam: Camera3D, p: Vector2, radius := 90.0):
	var best = null
	var bd := radius
	for b in bags:
		if not is_instance_valid(b["node"]):
			continue
		var d := cam.unproject_position(b["node"].global_position).distance_to(p)
		if d < bd:
			bd = d
			best = b
	return best


# ── desk ───────────────────────────────────────────────────────────────────────

func _build_desk_base() -> void:
	var wood := _mat(Color("#2a1a0f"), 0.7, 0.0)
	_box(Vector3(13.0, 0.5, 6.0), wood, Vector3(DESK_X, -5.45, -0.5))
	for x in [DESK_X - 6.0, DESK_X + 6.0]:
		_box(Vector3(0.5, 13.5, 5.0), _mat(Color("#2a1b10"), 0.8, 0.0), Vector3(x, -12.4, -0.5))
	# pegboard on the wall
	_box(Vector3(13.0, 7.0, 0.2), _mat(Color("#2b2620"), 0.9, 0.0), Vector3(DESK_X, -0.5, -3.3))
	# lamp
	var lamp := OmniLight3D.new()
	lamp.light_color = Color("#ffb060")
	lamp.light_energy = 1.9
	lamp.omni_range = 9.0
	lamp.omni_attenuation = 1.6
	lamp.shadow_enabled = true
	lamp.position = Vector3(DESK_X + 3.5, 0.5, 1.0)
	add_child(lamp)
	var arm := _mat(Color("#2b2622"), 0.4, 0.7)
	_box(Vector3(0.12, 3.4, 0.12), arm, Vector3(DESK_X + 4.6, -3.5, -1.5))
	var shade := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.25
	cm.bottom_radius = 0.9
	cm.height = 0.8
	shade.mesh = cm
	shade.material_override = _mat(Color("#7a1a14"), 0.5, 0.3)
	shade.position = Vector3(DESK_X + 4.0, -1.5, -1.0)
	shade.rotation.z = 0.4
	add_child(shade)
	var plate := Label3D.new()
	plate.text = "WORKBENCH"
	plate.font = load("res://assets/fonts/IMFellEnglishSC.ttf")
	plate.font_size = 100
	plate.pixel_size = 0.01
	plate.modulate = Color("#b08a4a")
	plate.position = Vector3(DESK_X, 2.6, -3.1)
	add_child(plate)


## Rebuild the bench props. menace 0 = tidy hobby desk … 3+ = something awful happens here.
func set_menace(menace: int, deaths: int, seed_value: int) -> void:
	for c in _props.get_children():
		c.queue_free()
	_rng.seed = seed_value
	set_meta("menace", menace)
	var top := -5.2
	var x0 := DESK_X
	# always: flake jar, net, test tubes, notebook, thermometer
	_cyl(Vector3(x0 - 4.6, top + 0.75, -1.4), 0.55, 1.5, _mat(Color("#c9a35a"), 0.3, 0.0))
	_cyl(Vector3(x0 - 4.6, top + 1.6, -1.4), 0.6, 0.2, _mat(Color("#8a2a1a"), 0.5, 0.2))
	_box(Vector3(0.1, 0.1, 4.0), _mat(Color("#6a5030"), 0.6, 0.0), Vector3(x0 - 2.0, top + 0.1, 0.3), Vector3(0, 0.5, 0))
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.7
	tm.outer_radius = 0.8
	ring.mesh = tm
	ring.material_override = _mat(Color("#2a6a5a"), 0.6, 0.0)
	ring.position = Vector3(x0 - 0.8, top + 0.08, 2.0)
	_props.add_child(ring)
	for k in 5:
		var col: Color = [Color("#d84a3a"), Color("#4aa0d8"), Color("#e8d04a"), Color("#6ad84a"), Color("#d8d8d8")][k]
		_cyl(Vector3(x0 - 3.2 + k * 0.32, top + 0.6, -2.2), 0.12, 1.2, _mat(col.darkened(0.2), 0.2, 0.0))
	_box(Vector3(2.4, 0.12, 1.7), _mat(Color("#d9c9a0"), 0.9, 0.0), Vector3(x0 + 1.4, top + 0.06, 0.8), Vector3(0, 0.2, 0))
	_box(Vector3(0.08, 0.08, 1.6), _mat(Color("#e0b030"), 0.5, 0.0), Vector3(x0 + 2.8, top + 0.12, 0.9), Vector3(0, -0.4, 0))
	var steel := _mat(Color("#d8dcde"), 0.25, 0.45)
	var blood := _mat(Color("#4a0705"), 0.15, 0.0)
	blood.emission_enabled = true
	blood.emission = Color("#1a0000")
	if menace >= 1:
		_scalpel(Vector3(x0 + 3.6, top + 0.06, 1.6), 0.3, steel)
		_stain(Vector3(x0 + 3.0, top + 0.02, 1.9), 0.6, blood)
		_box(Vector3(0.06, 0.06, 1.2), steel, Vector3(x0 + 0.2, top + 0.05, 2.2), Vector3(0, 1.1, 0))   # tweezers
	if menace >= 2:
		_scalpel(Vector3(x0 - 1.0, top + 0.06, 2.4), -0.8, steel)
		_stain(Vector3(x0 - 0.4, top + 0.02, 1.4), 0.9, blood)
		_stain(Vector3(x0 + 4.4, top + 0.02, 0.4), 0.4, blood)
		# specimen jar with an eye
		_cyl(Vector3(x0 + 4.6, top + 0.9, -1.8), 0.6, 1.8, _glass(Color(0.85, 0.8, 0.4)))
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.32
		em.height = 0.64
		eye.mesh = em
		eye.material_override = _mat(Color("#e8e0d0"), 0.3, 0.0)
		eye.position = Vector3(x0 + 4.6, top + 1.0, -1.45)
		_props.add_child(eye)
		var iris := MeshInstance3D.new()
		var im := SphereMesh.new()
		im.radius = 0.14
		im.height = 0.28
		iris.mesh = im
		iris.material_override = _mat(Color("#1a0a08"), 0.2, 0.0)
		iris.position = Vector3(x0 + 4.62, top + 1.02, -1.16)
		_props.add_child(iris)
		# bloody rag
		var rag := MeshInstance3D.new()
		var rm := SphereMesh.new()
		rm.radius = 0.7
		rm.height = 0.6
		rag.mesh = rm
		rag.material_override = _mat(Color("#8a2a24"), 0.9, 0.0)
		rag.position = Vector3(x0 - 3.4, top + 0.2, 1.6)
		rag.scale = Vector3(1.3, 0.5, 1.0)
		_props.add_child(rag)
	if menace >= 3:
		# dissection tray with something pinned to it
		_box(Vector3(3.2, 0.15, 2.0), _mat(Color("#2a2a2a"), 0.4, 0.6), Vector3(x0 + 1.0, top + 0.08, -1.2))
		var sk := FishView.new()
		_props.add_child(sk)
		sk.setup("goldie", "ally", null, 0.8)
		sk.lie_as_skeleton(0.0)
		sk.set_process(false)
		sk.position = Vector3(x0 + 1.0, top + 0.3, -1.2)
		sk.rotation.x = -PI / 2.0
		for k in 4:
			_cyl(Vector3(x0 + 0.1 + k * 0.6, top + 0.35, -1.2 + (0.5 if k % 2 == 0 else -0.5)), 0.04, 0.5, steel)
		_stain(Vector3(x0 + 1.4, top + 0.02, -0.2), 1.4, blood)
		_box(Vector3(2.6, 0.5, 0.05), steel, Vector3(x0 - 2.5, top + 0.3, -0.4), Vector3(0, 0.3, 0))     # hacksaw blade
		_box(Vector3(0.5, 0.6, 0.3), _mat(Color("#2a1b10"), 0.7, 0.0), Vector3(x0 - 3.9, top + 0.3, -0.85), Vector3(0, 0.3, 0))
		_scalpel(Vector3(x0 - 1.6, top + 0.06, 1.2), 2.2, steel)
	for k in deaths:
		_stain(Vector3(x0 + _rng.randf_range(-5.0, 5.0), top + 0.02, _rng.randf_range(-1.8, 2.4)), _rng.randf_range(0.2, 0.5), blood)
	_room_layer(_props)


func _scalpel(at: Vector3, yaw: float, steel: Material) -> void:
	var n := Node3D.new()
	n.position = at
	n.rotation.y = yaw
	_props.add_child(n)
	var handle := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(1.4, 0.08, 0.16)
	handle.mesh = b
	handle.material_override = steel
	n.add_child(handle)
	var blade := MeshInstance3D.new()
	var p := PrismMesh.new()
	p.size = Vector3(0.6, 0.18, 0.03)
	blade.mesh = p
	blade.material_override = steel
	blade.position = Vector3(1.0, 0.0, 0.0)
	blade.rotation = Vector3(PI / 2.0, 0, -PI / 2.0)
	n.add_child(blade)


func _stain(at: Vector3, size: float, m: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 18
	var radii := []
	for i in n:
		radii.append(size * _rng.randf_range(0.6, 1.25))
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(cos(a1), 0, sin(a1)) * radii[(i + 1) % n])
		st.add_vertex(Vector3(cos(a0), 0, sin(a0)) * radii[i])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	mi.position = at
	_props.add_child(mi)
	# drips and spatter around it
	for k in _rng.randi_range(2, 5):
		var d := MeshInstance3D.new()
		var c := CylinderMesh.new()
		var r := size * _rng.randf_range(0.06, 0.16)
		c.top_radius = r
		c.bottom_radius = r
		c.height = 0.01
		d.mesh = c
		d.material_override = m
		var a := _rng.randf() * TAU
		d.position = at + Vector3(cos(a), 0, sin(a)) * size * _rng.randf_range(1.3, 2.2)
		_props.add_child(d)


# ── helpers ────────────────────────────────────────────────────────────────────

func _mat(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _glass(c: Color) -> StandardMaterial3D:
	var m := _mat(c, 0.05, 0.0)
	m.emission_enabled = true
	m.emission = c * 0.15
	m.rim_enabled = true
	return m


func _box(size: Vector3, m: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	(_props if _props != null and is_instance_valid(_props) and size.y < 3.0 and pos.y > -5.3 and pos.x < 0.0 else self).add_child(mi)
	return mi


func _cyl(pos: Vector3, r: float, h: float, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	_props.add_child(mi)
