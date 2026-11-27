class_name DuctLandBurst
extends Object
## Cheap one-shot landing burst for a duct drop: chunky debris, a dust ring, and a brief
## ground shockwave ring scaled to the real splash radius (stats.duct_drop_splash_radius).


static func spawn(host: Node, land: Vector3, radius: float) -> void:
	if host == null or not host.is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		return
	var r := maxf(0.4, radius)
	var root := Node3D.new()
	root.name = "DuctLandBurst"
	host.add_child(root)
	root.global_position = land

	_add_debris(root, r)
	_add_dust(root, r)
	_add_shockwave(root, r)

	var life := 1.4
	host.get_tree().create_timer(life).timeout.connect(root.queue_free)


static func _add_debris(root: Node3D, radius: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = 32
	p.lifetime = 0.85
	p.explosiveness = 1.0
	p.randomness = 0.35
	p.local_coords = true
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var chunk := BoxMesh.new()
	chunk.size = Vector3(0.1, 0.05, 0.07)
	p.mesh = chunk
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.38, 0.3, 0.22)
	p.material_override = mat
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_radius = minf(0.45, radius * 0.35)
	p.emission_ring_inner_radius = 0.0
	p.emission_ring_height = 0.04
	p.direction = Vector3.UP
	p.spread = 75.0
	p.initial_velocity_min = radius * 1.4
	p.initial_velocity_max = radius * 2.6
	p.gravity = Vector3(0, -16.0, 0)
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.8
	root.add_child(p)
	p.restart()


static func _add_dust(root: Node3D, radius: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = 28
	p.lifetime = 0.7
	p.explosiveness = 0.95
	p.randomness = 0.25
	p.local_coords = true
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ball := SphereMesh.new()
	ball.radius = 0.12
	ball.height = 0.24
	ball.radial_segments = 8
	ball.rings = 4
	p.mesh = ball
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.5, 0.44, 0.36, 0.55)
	mat.disable_receive_shadows = true
	p.material_override = mat
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_radius = radius * 0.25
	p.emission_ring_inner_radius = 0.0
	p.emission_ring_height = 0.02
	p.direction = Vector3.UP
	p.spread = 90.0
	p.initial_velocity_min = radius * 1.1
	p.initial_velocity_max = radius * 2.0
	p.gravity = Vector3(0, -2.5, 0)
	p.scale_amount_min = 1.2
	p.scale_amount_max = 2.6
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	grad.colors = PackedColorArray([
		Color(0.55, 0.48, 0.38, 0.65),
		Color(0.45, 0.4, 0.32, 0.35),
		Color(0.4, 0.36, 0.3, 0.0),
	])
	p.color_ramp = grad
	root.add_child(p)
	p.restart()


static func _add_shockwave(root: Node3D, radius: float) -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.0
	torus.rings = 12
	torus.ring_segments = 24
	ring.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.62, 0.5, 0.34, 0.75)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = Vector3(0, 0.05, 0)
	var start_s := maxf(0.25, radius * 0.15)
	ring.scale = Vector3(start_s, 1.0, start_s)
	root.add_child(ring)
	var tw := root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(radius, 1.0, radius), 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.38)
