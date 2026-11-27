extends Node
## Broadcasts sounds to every node in group "listeners" (the survivor and the hunter).
## Listeners decide themselves whether they hear it and only ever learn a coarse
## direction (forward / left / right / back relative to their facing), never a position.
## Autoload name: SoundBus

signal sound_emitted(pos: Vector3, radius: float, kind: String, source: Node)


func emit_sound(pos: Vector3, radius: float, kind: String, source: Node) -> void:
	if radius <= 0.0:
		return
	sound_emitted.emit(pos, radius, kind, source)
	for l in get_tree().get_nodes_in_group("listeners"):
		if l == source or not l.has_method("hear"):
			continue
		l.hear(pos, radius, kind, source)


## Ground-plane (x, z) view of a 3D vector. Seen from above with -Z up, +X is right and +Z
## is down, so angles behave exactly like the 2D game's screen space.
static func flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


static func unflat(v: Vector2) -> Vector3:
	return Vector3(v.x, 0.0, v.y)


## Quadrant of `to_pos` as seen from `from_pos` while facing `facing` (ground plane).
## Returns 0 = forward, 1 = right, 2 = back, 3 = left.
static func quadrant(from_pos: Vector3, facing: Vector3, to_pos: Vector3) -> int:
	var a := wrapf(flat(to_pos - from_pos).angle() - flat(facing).angle(), -PI, PI)
	if absf(a) <= PI * 0.25:
		return 0
	if a > PI * 0.25 and a <= PI * 0.75:
		return 1
	if a < -PI * 0.25 and a >= -PI * 0.75:
		return 3
	return 2


const QUADRANT_NAMES := ["FORWARD", "RIGHT", "BACK", "LEFT"]


## World-space unit vector for a quadrant (the centre of the 90 degree sector).
static func quadrant_vector(facing: Vector3, q: int) -> Vector3:
	return unflat(flat(facing).normalized().rotated(q * PI * 0.5))
