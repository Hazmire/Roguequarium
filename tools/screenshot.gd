extends SceneTree
## Render a scene to PNG for visual checks (needs a display; use xvfb-run in the cloud workspace).
##   godot -s res://tools/screenshot.gd -- --scene=res://scenes/main.tscn --frames=120 --out=/tmp/shot.png [--call=method]
func _init() -> void:
	var o := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		o[kv[0]] = kv[1] if kv.size() > 1 else ""
	var res = load(o.get("scene", "res://scenes/main.tscn"))
	var node: Node = res.instantiate() if res is PackedScene else res.new()
	root.add_child(node)
	var frames := int(o.get("frames", "120"))
	for i in frames:
		if o.has("call") and i == int(o.get("call_at", "5")) and node.has_method(o["call"]):
			node.call(o["call"])
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(o.get("out", "/tmp/shot.png"))
	quit()
