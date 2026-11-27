class_name MonsterHeartbeatDots
extends Control
## Blood Moon, monster view only: crisp through-wall 2D dots at beat-stamped world positions.
## No radar, dial, ring, or sweep is drawn — just the dots. Hidden in regular play / survivor view.

var world: World


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 20


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if world == null or not world.blood_moon or world.viewer_side() != "hunter" or world.run_over:
		return
	var cam: Camera3D = null
	if world.camera_rig and world.camera_rig.camera:
		cam = world.camera_rig.camera
	else:
		cam = get_viewport().get_camera_3d()
	if cam == null:
		return
	for p in world.heartbeat_pulses:
		var pos: Vector3 = p["pos"] + Vector3(0, 1.1, 0)
		if cam.is_position_behind(pos):
			continue
		var sp: Vector2 = cam.unproject_position(pos)
		var age := world.time - float(p.get("t", 0.0))
		var fade := float(p.get("fade", 3.2))
		if age >= fade:
			continue
		var u := clampf(age / maxf(0.05, fade), 0.0, 1.0)
		var a := (1.0 - u) * (1.0 - u)
		# Crisp glowing disc at the frozen stamp — not attached to the moving survivor.
		draw_circle(sp, 11.0, Color(1.0, 0.16, 0.12, 0.22 * a))
		draw_circle(sp, 5.5, Color(1.0, 0.2, 0.14, 0.7 * a))
		draw_circle(sp, 2.4, Color(1.0, 0.75, 0.7, 0.95 * a))
