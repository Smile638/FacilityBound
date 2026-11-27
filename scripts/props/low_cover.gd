@tool
class_name LowCover
extends StaticBody3D
## Low cover (bench, baggage cart, aircraft wing): a slab raised on end supports.
## Blocks the hunter and a standing survivor (collision layer 2); a crouching survivor crawls
## underneath and is hard to see. Does not block line of sight.
## `style` picks the look (same texture/detail level as the doors); the free space under the top
## (`clearance`) is kept clear of detail so the crawl space reads honestly.
##  WORKBENCH : steel-framed workbench, laminate top, vice, tools, lower shelf rails at the ends
##  SEATS     : row of raised gate seats on a beam (fabric pads, backrests, armrests)
##  CART      : baggage cart (yellow steel frame, wheels, side rails, tow bar, suitcases on top)
##  WING      : aircraft wing (riveted skin, flap seam, tip light)
##  PLAIN     : old flat slab (uses `color`)
## Freight Depot pieces (DepotKit): TRAILER (semi-trailer), RAISED_CONTAINER (container on blocks),
##  DOCK (loading dock edge), PIPES (pipe rack), DUCT (crawl-through duct), TARP_GAP (crevice between
##  container stacks), RACK (pallet racking, crawl through the bottom bay), BREACH (hole through a wall).

enum Style { WORKBENCH, SEATS, CART, WING, PLAIN, CONVEYOR, TRAILER, RAISED_CONTAINER, DOCK, PIPES, DUCT, TARP_GAP, RACK, BREACH }

@export var size := Vector3(6, 1.2, 2):
	set(v):
		size = v
		_rebuild()
## Free height under the slab (crouched survivor capsule must fit).
@export var clearance := 0.95:
	set(v):
		clearance = v
		_rebuild()
@export var style: Style = Style.WORKBENCH:
	set(v):
		style = v
		_rebuild()
@export var color := Color(0.42, 0.36, 0.22):
	set(v):
		color = v
		_rebuild()
@export var support_width := 0.2


func _ready() -> void:
	add_to_group("nav_cover")
	collision_layer = 2
	collision_mask = 0
	_rebuild()


func get_world_rect() -> Rect2:
	return Rect2(Vector2(global_position.x - size.x * 0.5, global_position.z - size.z * 0.5), Vector2(size.x, size.z))


func _material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.7
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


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
	var thickness := maxf(0.05, size.y - clearance)
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node:
		var bs := BoxShape3D.new()
		bs.size = size
		shape_node.shape = bs
		shape_node.position = Vector3(0, size.y * 0.5, 0)
	var plain := style == Style.PLAIN
	for n in ["Top", "Support0", "Support1"]:
		var mi := get_node_or_null(n) as MeshInstance3D
		if mi:
			mi.visible = plain
			if not plain:
				mi.mesh = null
	if not plain:
		var kit := MeshKit.new()
		match style:
			Style.WORKBENCH:
				CoverKit.workbench(kit, size, clearance, absi(hash(name)))
			Style.SEATS:
				CoverKit.seat_row(kit, size, clearance, absi(hash(name)))
			Style.CART:
				CoverKit.baggage_cart(kit, size, clearance, absi(hash(name)))
			Style.WING:
				CoverKit.wing(kit, size, clearance)
			Style.CONVEYOR:
				var belt: BeltMotion = BeltMotion.make(self, size, maxf(size.x, size.z) - 0.4, 0.5) if BeltMotion.enabled() else null
				CoverKit.conveyor(kit, size, clearance, absi(hash(name)), belt)
			Style.TRAILER:
				DepotKit.trailer(kit, size, clearance, absi(hash(name)))
			Style.RAISED_CONTAINER:
				DepotKit.raised_container(kit, size, clearance, absi(hash(name)))
			Style.DOCK:
				DepotKit.dock(kit, size, clearance, absi(hash(name)))
			Style.PIPES:
				DepotKit.pipes(kit, size, clearance, absi(hash(name)))
			Style.DUCT:
				DepotKit.duct(kit, size, clearance, absi(hash(name)))
			Style.TARP_GAP:
				DepotKit.tarp_gap(kit, size, clearance, absi(hash(name)))
			Style.RACK:
				DepotKit.rack(kit, size, clearance, absi(hash(name)))
			Style.BREACH:
				DepotKit.breach(kit, size, clearance, absi(hash(name)))
		_detail_node().mesh = kit.commit()
		return
	_detail_node().mesh = null
	var mat := _material()
	var top := get_node_or_null("Top") as MeshInstance3D
	if top:
		var bm := BoxMesh.new()
		bm.size = Vector3(size.x, thickness, size.z)
		bm.material = mat
		top.mesh = bm
		top.position = Vector3(0, clearance + thickness * 0.5, 0)
	# two end supports along the long axis
	var long_x := size.x >= size.z
	for i in range(2):
		var leg := get_node_or_null("Support%d" % i) as MeshInstance3D
		if leg == null:
			continue
		var lm := BoxMesh.new()
		lm.size = Vector3(support_width, clearance, size.z) if long_x else Vector3(size.x, clearance, support_width)
		lm.material = mat
		leg.mesh = lm
		var sgn := -1.0 if i == 0 else 1.0
		leg.position = Vector3(sgn * (size.x - support_width) * 0.5, clearance * 0.5, 0) if long_x \
				else Vector3(0, clearance * 0.5, sgn * (size.z - support_width) * 0.5)
