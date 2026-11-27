extends SceneTree
## Headless project-wide GDScript syntax check (read-only).
## Usage:
##   Godot_v4.7.2-stable_win64.exe --path C:/Users/zacha/Documents/FacilityBound --headless --script res://tools/check_scripts.gd
## Exits with code 0 if every .gd under res:// (excluding addons/ and .godot/) compiles, 1 otherwise.

const SKIP_DIRS := ["res://.godot", "res://addons"]


func _initialize() -> void:
	var files: Array[String] = []
	_collect("res://", files)
	var failed := 0
	for path in files:
		var script := ResourceLoader.load(path, "GDScript") as GDScript
		if script == null or not script.can_instantiate():
			printerr("FAIL  ", path, " (parse/compile error, see messages above)")
			failed += 1
		else:
			print("ok    ", path)
	print("Checked %d script(s), %d failed." % [files.size(), failed])
	quit(1 if failed > 0 else 0)


func _collect(dir_path: String, out: Array[String]) -> void:
	if dir_path.trim_suffix("/") in SKIP_DIRS:
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		_collect(dir_path.path_join(sub), out)
	for f in dir.get_files():
		if f.get_extension() == "gd":
			out.append(dir_path.path_join(f))
