@tool
class_name CoverProp
extends StaticBody3D
## Hand-placed clutter that doubles as cover (prefabs in res://scenes/prefabs/props/).
## Footprint is whole nav cells (`cells`, 2 m each) so the AI grid sees exactly what you see.
##  Crawl-under pieces (DESK, SEAT_ROW, LUGGAGE_CART, WORKBENCH) behave like LowCover: group
##  nav_cover, collision layer 2 - block the hunter and a standing survivor, a crouching survivor
##  crawls underneath and hides; they do not block sight.
##  Full-height pieces (CABINETS, BOX_STACK, CRATE_STACK, PALLET_STACK, LUGGAGE_PILE) behave like
##  walls: group nav_blocker, layer 1 - block movement and line of sight (break the hunter's view).
## `facing` turns the layout in quarter turns (0/2 only flip a non-square footprint).

enum Type { DESK, SEAT_ROW, LUGGAGE_CART, WORKBENCH, CABINETS, BOX_STACK, CRATE_STACK, PALLET_STACK, LUGGAGE_PILE, DRUMS, TIRES }

const CRAWL_TYPES := [Type.DESK, Type.SEAT_ROW, Type.LUGGAGE_CART, Type.WORKBENCH]
const DEFAULT_HEIGHT := {
	Type.DESK: 1.15, Type.SEAT_ROW: 1.2, Type.LUGGAGE_CART: 1.25, Type.WORKBENCH: 1.2,
	Type.CABINETS: 2.0, Type.BOX_STACK: 2.0, Type.CRATE_STACK: 2.1, Type.PALLET_STACK: 1.9, Type.LUGGAGE_PILE: 1.8,
	Type.DRUMS: 0.95, Type.TIRES: 1.3,
}

@export var prop_type: Type = Type.BOX_STACK:
	set(v):
		prop_type = v
		_rebuild()
## Footprint in nav cells (x, z).
@export var cells := Vector2i(1, 1):
	set(v):
		cells = Vector2i(maxi(1, v.x), maxi(1, v.y))
		_rebuild()
## 0 = default height for the type.
@export var height := 0.0:
	set(v):
		height = v
		_rebuild()
@export_range(0, 3) var facing := 0:
	set(v):
		facing = v
		_rebuild()
## Free space under crawl-under pieces (crouched survivor must fit).
@export var clearance := 0.95
@export var tile := 2.0
## Gap between the collision box and the cell edges (lets actors slide past corners).
@export var inset := 0.1
@export var seed_offset := 0


func is_crawl_under() -> bool:
	return prop_type in CRAWL_TYPES


func _ready() -> void:
	if is_crawl_under():
		add_to_group("nav_cover")
		collision_layer = 2
	else:
		add_to_group("nav_blocker")
		collision_layer = 1
	collision_mask = 0
	_rebuild()


func size() -> Vector3:
	var h := height if height > 0.0 else float(DEFAULT_HEIGHT.get(prop_type, 1.8))
	return Vector3(cells.x * tile - inset * 2.0, h, cells.y * tile - inset * 2.0)


## Footprint on the ground plane (x, z) - origin is the footprint centre.
func get_world_rect() -> Rect2:
	var s := size()
	return Rect2(Vector2(global_position.x - s.x * 0.5, global_position.z - s.z * 0.5), Vector2(s.x, s.z))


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
	var s := size()
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node:
		var bs := BoxShape3D.new()
		bs.size = s
		shape_node.shape = bs
		shape_node.position = Vector3(0, s.y * 0.5, 0)
	var kit := MeshKit.new()
	kit.origin = Transform3D(Basis(Vector3.UP, facing * PI * 0.5), Vector3.ZERO)
	var ls := Vector3(s.z, s.y, s.x) if facing % 2 == 1 else s  # footprint in the turned frame
	var sd := absi(hash(name)) + seed_offset * 7919
	match prop_type:
		Type.DESK:
			CoverKit.desk(kit, ls, clearance, sd)
		Type.SEAT_ROW:
			CoverKit.seat_row(kit, ls, clearance, sd)
		Type.LUGGAGE_CART:
			CoverKit.baggage_cart(kit, ls, clearance, sd)
		Type.WORKBENCH:
			CoverKit.workbench(kit, ls, clearance, sd)
		Type.CABINETS:
			CoverKit.cabinets(kit, ls, sd)
		Type.BOX_STACK:
			CoverKit.box_stack(kit, ls, sd)
		Type.CRATE_STACK:
			CoverKit.crate_stack(kit, ls, sd)
		Type.PALLET_STACK:
			CoverKit.pallet_stack(kit, ls, sd)
		Type.LUGGAGE_PILE:
			CoverKit.luggage_pile(kit, ls, sd)
		Type.DRUMS:
			DepotKit.drums(kit, ls, sd)
		Type.TIRES:
			DepotKit.tires(kit, ls, sd)
	_detail_node().mesh = kit.commit()
