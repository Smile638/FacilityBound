extends SceneTree
## Read-only scene inspector: prints a .tscn node tree without instancing it
## (no _ready/_init of game nodes runs, nothing is saved or modified).
## Usage:
##   Godot_v4.7.2-stable_win64.exe --path C:/Users/zacha/Documents/FacilityBound --headless --script res://tools/inspect_scene.gd -- res://scenes/hub.tscn
## Defaults to res://scenes/hub.tscn when no path is given.


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0] if args.size() > 0 else "res://scenes/hub.tscn"
	var packed := ResourceLoader.load(path, "PackedScene") as PackedScene
	if packed == null:
		printerr("Could not load scene: ", path)
		quit(1)
		return
	var state := packed.get_state()
	print("Scene: ", path, "  (", state.get_node_count(), " nodes)")
	for i in state.get_node_count():
		var node_path := String(state.get_node_path(i))
		var depth := 0 if node_path == "." else node_path.count("/") + 1
		var type := String(state.get_node_type(i))
		var extra := ""
		var inst := state.get_node_instance(i)
		if inst != null:
			extra += "  [instance: %s]" % inst.resource_path
			if type.is_empty():
				type = "(instanced)"
		for p in state.get_node_property_count(i):
			if String(state.get_node_property_name(i, p)) == "script":
				var s = state.get_node_property_value(i, p)
				if s is Script:
					extra += "  [script: %s]" % s.resource_path
		print("  ".repeat(depth), state.get_node_name(i), " : ", type, extra)
	quit(0)
