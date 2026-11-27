extends SceneTree
## Creates the default balance .tres files under res://balance/ if they are missing.
## Usage: Godot --headless --path <project> --script res://tools/make_balance_resources.gd

const FILES := {
	"res://balance/hunter_stats.tres": "res://balance/hunter_stats.gd",
	"res://balance/survivor_stats.tres": "res://balance/survivor_stats.gd",
	"res://balance/prop_stats.tres": "res://balance/prop_stats.gd",
	"res://balance/game_rules.tres": "res://balance/game_rules.gd",
	"res://balance/learning_config.tres": "res://balance/learning_config.gd",
}


func _initialize() -> void:
	for path in FILES:
		if FileAccess.file_exists(path):
			print("exists ", path)
			continue
		var script: GDScript = load(FILES[path])
		var res: Resource = script.new()
		var err := ResourceSaver.save(res, path)
		print("saved ", path, " err=", err)
	quit()
