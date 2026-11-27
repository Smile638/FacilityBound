@tool
class_name Airport
extends Node3D
## Map root. Everything inside is a placed node: Zones (floors), Walls (WallBlock),
## Obstacles, LowCovers, Doors, Objectives, Spawns (Marker3D: exactly one fixed entrance spot in
## group survivor_spawn, three variable monster spots in group hunter_spawn), VentSpots (Marker3D in
## group vent_spot: the ceiling duct grates, see DuctNetwork) and PowerLamps (PowerLamp fixtures; their Light child is in group power_lights). The AI nav grid is
## rasterised from these nodes at runtime (x/z footprint), so editing the scene changes
## the AI's map too.

@export var size_tiles := Vector2i(100, 72)
## Metres per nav-grid cell.
@export var tile_size := 2.0


## Map extent on the ground plane (x, z) in metres.
func size_px() -> Vector2:
	return Vector2(size_tiles) * tile_size
