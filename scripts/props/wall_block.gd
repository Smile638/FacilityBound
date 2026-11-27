@tool
class_name WallBlock
extends StaticBody3D
## A solid block (wall, fuselage, crate stack). Resize with `size` in the inspector; the collision
## box and mesh follow. Rasterised into the AI nav grid as solid. Origin = centre of the
## footprint at floor level.
## `style` picks the look (textures + detail geometry at the same level as the doors):
##  WALL     : painted concrete block, darker lower band, rubber skirting, chair rail, top cap,
##             pilasters every `pilaster_spacing` metres on long walls
##  FUSELAGE : aircraft body (oval hull with riveted panels, window row, belly stripe, nose/tail caps)
##  CRATES   : stack of wooden shipping crates filling the footprint
##  PLAIN    : old flat colour box (uses `color`)
##  CONTAINER: stacked shipping containers (2.6 m tiers, 6 / 12 m boxes), TANK: boiler / pressure tank (DepotKit)
## Detail geometry only dresses the faces (a few cm); collision stays exactly `size`.

enum Style { WALL, FUSELAGE, CRATES, PLAIN, SORTER, CONTAINER, TANK }

@export var size := Vector3(2, 4, 2):
	set(v):
		size = v
		_rebuild()
@export var style: Style = Style.WALL:
	set(v):
		style = v
		_rebuild()
@export var color := Color(0.32, 0.33, 0.36):
	set(v):
		color = v
		_rebuild()
@export var roughness := 0.9
@export var pilaster_spacing := 8.0


func _ready() -> void:
	add_to_group("nav_blocker")
	collision_layer = 1
	collision_mask = 0
	_rebuild()


## Footprint on the ground plane (x, z).
func get_world_rect() -> Rect2:
	return Rect2(Vector2(global_position.x - size.x * 0.5, global_position.z - size.z * 0.5), Vector2(size.x, size.z))


func _detail_node() -> MeshInstance3D:
	var d := get_node_or_null("_Detail") as MeshInstance3D
	if d == null:
		d = MeshInstance3D.new()
		d.name = "_Detail"
		add_child(d)  # runtime-only child (no owner): never saved into the scene
	return d


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node:
		var bs := BoxShape3D.new()
		bs.size = size
		shape_node.shape = bs
		shape_node.position = Vector3(0, size.y * 0.5, 0)
	var vis := get_node_or_null("Visual") as MeshInstance3D
	if style == Style.PLAIN:
		if vis:
			var bm := BoxMesh.new()
			bm.size = size
			var mat := StandardMaterial3D.new()
			mat.albedo_color = color
			mat.roughness = roughness
			bm.material = mat
			vis.mesh = bm
			vis.position = Vector3(0, size.y * 0.5, 0)
			vis.visible = true
		_detail_node().mesh = null
		return
	if vis:
		vis.mesh = null
		vis.visible = false
	var old_belt := get_node_or_null("_Belt")
	if old_belt and style != Style.SORTER:
		old_belt.queue_free()
	var kit := MeshKit.new()
	match style:
		Style.WALL:
			_build_wall(kit)
		Style.FUSELAGE:
			_build_fuselage(kit)
		Style.CRATES:
			_build_crates(kit)
		Style.SORTER:
			_build_sorter(kit)
		Style.CONTAINER:
			DepotKit.container_stack(kit, size, absi(hash(name)))
		Style.TANK:
			DepotKit.tank(kit, size, absi(hash(name)))
	_detail_node().mesh = kit.commit()


func _build_wall(kit: MeshKit) -> void:
	var h := size.y
	var wall := MeshKit.mat("map_wall")
	var lower := MeshKit.tinted("map_wall", Color(0.62, 0.66, 0.72))  # blue-grey painted lower band
	var trim := MeshKit.mat("map_steel_dark")
	var cap := MeshKit.mat("map_metal_panel")
	var rubber := MeshKit.flat(Color(0.07, 0.07, 0.08), 0.9)
	# tiny per-wall offset so collinear neighbours' trims never z-fight
	var e := 0.004 * float(absi(hash(name)) % 5)
	kit.box(size, Vector3(0, h * 0.5, 0), wall)
	if h < 2.5:
		return
	var band := minf(1.2, h * 0.3)
	kit.box(Vector3(size.x + 0.02 + e, band, size.z + 0.02 + e), Vector3(0, band * 0.5, 0), lower)
	kit.box(Vector3(size.x + 0.06 + e, 0.16, size.z + 0.06 + e), Vector3(0, 0.08, 0), rubber)  # skirting
	kit.box(Vector3(size.x + 0.05 + e, 0.07, size.z + 0.05 + e), Vector3(0, band + 0.02, 0), trim)  # chair rail
	kit.box(Vector3(size.x + 0.08 + e, 0.14, size.z + 0.08 + e), Vector3(0, h - 0.07, 0), cap)  # top cap
	# pilasters on long faces
	var long_x := size.x >= size.z
	var length := size.x if long_x else size.z
	var thick := size.z if long_x else size.x
	if length >= pilaster_spacing * 1.5:
		var n := int(floor(length / pilaster_spacing))
		for i in range(1, n):
			var a := -length * 0.5 + length * float(i) / float(n)
			var psz := Vector3(0.45, h - 0.14, thick + 0.14) if long_x else Vector3(thick + 0.14, h - 0.14, 0.45)
			var pp := Vector3(a, (h - 0.14) * 0.5, 0) if long_x else Vector3(0, (h - 0.14) * 0.5, a)
			kit.box(psz, pp, wall)
			var bsz := Vector3(0.5, band, thick + 0.16) if long_x else Vector3(thick + 0.16, band, 0.5)
			kit.box(bsz, Vector3(pp.x, band * 0.5, pp.z), lower)
			var ssz := Vector3(0.53, 0.16, thick + 0.2) if long_x else Vector3(thick + 0.2, 0.16, 0.53)
			kit.box(ssz, Vector3(pp.x, 0.08, pp.z), rubber)


func _build_fuselage(kit: MeshKit) -> void:
	var long_x := size.x >= size.z
	var length := size.x if long_x else size.z
	var width := size.z if long_x else size.x
	var h := size.y
	var skin := MeshKit.mat("map_fuselage")
	var stripe := MeshKit.flat(Color(0.12, 0.22, 0.45), 0.5, 0.3)
	var glass := MeshKit.flat(Color(0.03, 0.04, 0.05), 0.15, 0.6)
	var dark := MeshKit.mat("map_steel_dark")
	var rot := Vector3(0, 0, PI * 0.5) if long_x else Vector3(PI * 0.5, 0, 0)
	var body_len := length - width
	# oval hull: cylinder scaled to the footprint width / block height
	var cm := CylinderMesh.new()
	cm.top_radius = 0.5
	cm.bottom_radius = 0.5
	cm.height = body_len
	cm.radial_segments = 20
	var b := Basis.from_euler(rot) * Basis.from_scale(Vector3(h, 1.0, width) if long_x else Vector3(width, 1.0, h))
	kit.add(cm, Transform3D(b, Vector3(0, h * 0.5, 0)), skin)
	# rounded nose / tail caps
	for sgn in [-1.0, 1.0]:
		var sm := SphereMesh.new()
		sm.radius = 0.5
		sm.height = 1.0
		sm.radial_segments = 16
		sm.rings = 8
		var cap_scale := Vector3(width * (1.1 if sgn > 0 else 0.9), h, width) if long_x else Vector3(width, h, width * (1.1 if sgn > 0 else 0.9))
		var cp := Vector3(sgn * body_len * 0.5, h * 0.5, 0) if long_x else Vector3(0, h * 0.5, sgn * body_len * 0.5)
		kit.add(sm, Transform3D(Basis.from_scale(cap_scale), cp), skin)
	# belly stripe + window rows both sides
	var along := func(a: float, y: float, side: float, sz_along: float, sz_y: float, depth: float) -> Array:
		var p := Vector3(a, y, side * (width * 0.5 - depth * 0.5 + 0.02)) if long_x else Vector3(side * (width * 0.5 - depth * 0.5 + 0.02), y, a)
		var s := Vector3(sz_along, sz_y, depth) if long_x else Vector3(depth, sz_y, sz_along)
		return [s, p]
	for side in [-1.0, 1.0]:
		var st: Array = along.call(0.0, h * 0.42, side, body_len, 0.22, 0.12)
		kit.box(st[0], st[1], stripe)
		var nwin := int(body_len / 1.1)
		for i in nwin:
			var a := -body_len * 0.5 + 0.6 + float(i) * (body_len - 1.2) / maxf(1.0, float(nwin - 1))
			var wv: Array = along.call(a, h * 0.66, side, 0.32, 0.42, 0.1)
			kit.box(wv[0], wv[1], glass)
		# cabin door outline near the nose
		var dv: Array = along.call(body_len * 0.5 - 1.6, h * 0.55, side, 0.9, 1.7, 0.08)
		kit.box(dv[0], dv[1], dark)
	# landing gear under the belly
	for a in [-body_len * 0.3, body_len * 0.35]:
		var gp := Vector3(a, 0.3, 0) if long_x else Vector3(0, 0.3, a)
		kit.cyl(0.3, 0.3, 0.35, gp, MeshKit.flat(Color(0.05, 0.05, 0.05), 0.9), Vector3(PI * 0.5, 0, 0) if long_x else Vector3(0, 0, PI * 0.5))


## Baggage sorting line (full height): plinth + hazard kick strip, panelled housing with
## inspection hatches and vents, a roller belt on top with guard rails and queued bags, control
## cabinets at both ends and "BAGGAGE SORTING" signs on the long faces.
func _build_sorter(kit: MeshKit) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var W := ld.y
	var h := size.y
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash(name))
	var steel := MeshKit.mat("map_steel_dark")
	var yellow := MeshKit.mat("map_steel_yellow")
	var panel := MeshKit.mat("map_metal_panel")
	var rubber := MeshKit.flat(Color(0.06, 0.06, 0.065), 0.85)
	var belt_y := h - 0.55
	kit.box(Vector3(L, 0.25, W), Vector3(0, 0.125, 0), steel)  # plinth
	kit.box(Vector3(L + 0.02, 0.12, W + 0.02), Vector3(0, 0.31, 0), yellow)  # hazard kick strip
	kit.box(Vector3(L - 0.3, belt_y - 0.37, W - 0.3), Vector3(0, 0.37 + (belt_y - 0.37) * 0.5, 0), panel)  # housing
	# housing detail: hatches + vents every 4 m on both long faces
	var n := int(L / 4.0)
	for i in n:
		var x := -L * 0.5 + 2.0 + float(i) * (L - 4.0) / maxf(1.0, float(n - 1))
		for sgn in [-1.0, 1.0]:
			var zf: float = sgn * (W * 0.5 - 0.15 + 0.02)
			if i % 2 == 0:
				kit.box(Vector3(1.1, 1.2, 0.04), Vector3(x, 1.15, zf), steel)  # inspection hatch
				kit.box(Vector3(0.25, 0.05, 0.06), Vector3(x + 0.35, 1.15, zf + sgn * 0.03), yellow)  # handle
			else:
				for v in 5:
					kit.box(Vector3(0.9, 0.04, 0.04), Vector3(x, 0.8 + v * 0.12, zf), steel)  # vent slats
			kit.box(Vector3(0.08, belt_y - 0.4, 0.06), Vector3(x + 2.0, 0.4 + (belt_y - 0.4) * 0.5, zf), steel)  # frame post
	# belt deck on top
	kit.box(Vector3(L - 0.1, 0.14, W - 0.1), Vector3(0, belt_y + 0.07, 0), steel)
	kit.box(Vector3(L - 0.4, 0.04, W - 0.7), Vector3(0, belt_y + 0.16, 0), rubber)
	# moving belt in a rendered game (BeltMotion); static seams / bags in the editor and training
	var belt: BeltMotion = BeltMotion.make(self, size, L - 0.5, 0.7) if BeltMotion.enabled() else null
	if belt:
		belt.seams(0.9, Vector3(0.03, 0.05, W - 0.7), belt_y + 0.16, steel)
	else:
		for r in int(L / 0.9):
			kit.box(Vector3(0.03, 0.05, W - 0.7), Vector3(-L * 0.5 + 0.45 + float(r) * 0.9, belt_y + 0.16, 0), steel)
	for sgn in [-1.0, 1.0]:
		var zr: float = sgn * (W * 0.5 - 0.15)
		kit.box(Vector3(L - 0.1, 0.06, 0.06), Vector3(0, h - 0.05, zr), yellow)
		for i in int(L / 2.0) + 1:
			kit.box(Vector3(0.06, 0.38, 0.06), Vector3(-L * 0.5 + 0.1 + float(i) * (L - 0.2) / float(int(L / 2.0)), belt_y + 0.33, zr), yellow)
	var colors := [Color(0.12, 0.13, 0.16), Color(0.35, 0.08, 0.07), Color(0.1, 0.2, 0.32), Color(0.28, 0.27, 0.24), Color(0.25, 0.22, 0.1)]
	for b in int(L / 3.0):
		var bs := Vector3(rng.randf_range(0.55, 0.8), rng.randf_range(0.22, 0.3), rng.randf_range(0.38, 0.5))
		var bp := Vector3(-L * 0.5 + 1.2 + float(b) * 3.0 + rng.randf_range(-0.6, 0.6), belt_y + 0.18 + bs.y * 0.5, rng.randf_range(-0.6, 0.6))
		var bag_mat := MeshKit.tinted("map_fabric", colors[rng.randi() % colors.size()])
		var bag_rot := rng.randf_range(-0.5, 0.5)
		if belt:
			belt.bag(bs, bp.x, belt_y + 0.18, bp.z, bag_rot, bag_mat)
		else:
			kit.box(bs, bp, bag_mat, Vector3(0, bag_rot, 0))
	# control cabinets at both ends
	for sgn in [-1.0, 1.0]:
		var cx: float = sgn * (L * 0.5 - 0.45)
		kit.box(Vector3(0.7, 1.9, W - 0.1), Vector3(cx, 0.25 + 0.95, 0), panel)
		kit.box(Vector3(0.04, 0.6, 0.9), Vector3(cx + sgn * 0.37, 1.5, 0), steel)  # control face
		kit.box(Vector3(0.05, 0.1, 0.1), Vector3(cx + sgn * 0.39, 1.6, -0.2), MeshKit.flat(Color(0.8, 0.1, 0.05), 0.4, 0.0, 0.8))
		kit.box(Vector3(0.05, 0.1, 0.1), Vector3(cx + sgn * 0.39, 1.6, 0.2), MeshKit.flat(Color(0.1, 0.8, 0.2), 0.4, 0.0, 0.8))
		kit.box(Vector3(0.05, 0.12, 0.12), Vector3(cx + sgn * 0.39, 1.35, 0), yellow)  # e-stop housing
	_sorter_signs(L, W)


func _sorter_signs(L: float, W: float) -> void:
	var holder := get_node_or_null("_Signs")
	if holder:
		holder.free()
	holder = Node3D.new()
	holder.name = "_Signs"
	add_child(holder)  # runtime only
	if size.z > size.x:
		(holder as Node3D).rotation.y = PI * 0.5
	var board := MeshKit.mat("map_sign_board")
	var line := "A" if absi(hash(name)) % 2 == 0 else "B"
	for sgn in [-1.0, 1.0]:
		for xo in [-L * 0.25, L * 0.25]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(4.0, 0.6, 0.05)
			bm.material = board
			mi.mesh = bm
			mi.position = Vector3(xo, 2.1, sgn * (W * 0.5 - 0.1))
			holder.add_child(mi)
			var lb := Label3D.new()
			lb.text = "BAGGAGE SORTING  -  LINE %s" % line
			lb.font_size = 48
			lb.pixel_size = 0.005
			lb.shaded = true
			lb.modulate = Color(0.95, 0.85, 0.35)
			lb.position = Vector3(xo, 2.1, sgn * (W * 0.5 - 0.07))
			if sgn < 0:
				lb.rotation.y = PI
			holder.add_child(lb)


func _build_crates(kit: MeshKit) -> void:
	var crate := MeshKit.mat("map_crate")
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash(name)) + 17
	var nx := maxi(1, int(round(size.x / 1.5)))
	var nz := maxi(1, int(round(size.z / 1.5)))
	var cx := size.x / nx
	var cz := size.z / nz
	for ix in nx:
		for iz in nz:
			var px := -size.x * 0.5 + cx * (ix + 0.5)
			var pz := -size.z * 0.5 + cz * (iz + 0.5)
			var y := 0.0
			var layers := 2 if size.y >= 1.8 else 1
			for l in layers:
				var top := size.y if l == layers - 1 else size.y * rng.randf_range(0.5, 0.6)
				var ch := top - y
				var shrink := rng.randf_range(0.04, 0.12) + (0.05 if l > 0 else 0.0)
				var sz := Vector3(cx - shrink, ch - 0.02, cz - shrink)
				# cap the visual at the collision top so nothing pokes out
				kit.box_uv(sz, Vector3(px + rng.randf_range(-0.03, 0.03), y + ch * 0.5, pz + rng.randf_range(-0.03, 0.03)), crate, Vector3(0, rng.randf_range(-0.05, 0.05), 0))
				y = top
