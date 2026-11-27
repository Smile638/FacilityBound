extends SceneTree
## Headless helper: regenerates res://scenes/prefabs/monster_model.tscn from MonsterModel.build().
## godot --headless --path . --script res://tools/build_monster_model.gd [-- --variant=dark]
## --variant=dark builds res://scenes/prefabs/monster_model_dark.tscn: the same body with its own
## near-black, heavily textured materials (res://art/materials/monster_dark_*.tres).
const DARK_MATS := {
	"body_material": "monster_dark_body", "stain_material": "monster_dark_stain",
	"raw_bone_material": "monster_dark_raw_bone", "eye_material": "monster_dark_eye",
	"eye_tell_material": "monster_dark_eye_tell", "eye_socket_material": "monster_dark_eye_socket",
	"hollow_material": "monster_dark_hollow",
}


func _init() -> void:
	var dark := "--variant=dark" in OS.get_cmdline_user_args()
	var root := Node3D.new()
	root.name = "MonsterModel"
	root.set_script(load("res://scripts/actors/monster_model.gd"))
	if dark:
		for k in DARK_MATS:
			root.set(k, load("res://art/materials/%s.tres" % DARK_MATS[k]))
		root.set("upright_pose", true)  # dark variant stands straight (user request)
		root.set("single_spike_arms", false)  # dark copy keeps its 3-spike-cluster hands
		root.set("freshened", false)  # ...and its v7 body (set aside, unchanged)
	get_root().add_child(root)
	root.build()
	print("ref_height %.3f ref_eye %.3f" % [root.ref_height, root.ref_eye])
	var ps := PackedScene.new()
	var err := ps.pack(root)
	print("pack ", err, " save ", ResourceSaver.save(ps, "res://scenes/prefabs/monster_model_dark.tscn" if dark else "res://scenes/prefabs/monster_model.tscn"))
	quit()
