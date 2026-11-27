class_name DepotKit
extends RefCounted
## Builders for the Freight Depot map props (same texture / detail level as the doors and the
## airport kit in CoverKit). Every crawl-under piece keeps the space under `clr` clear of detail
## except at its very edges, so the crawlspace reads honestly; collision is the prop's box.
## All builders work in the prop's oriented frame (long axis = X, see CoverKit._orient).

const CONTAINER_TINTS := [
	Color(0.62, 0.2, 0.14), Color(0.16, 0.3, 0.52), Color(0.2, 0.42, 0.28), Color(0.72, 0.42, 0.12),
	Color(0.55, 0.56, 0.58), Color(0.78, 0.76, 0.7), Color(0.38, 0.17, 0.26), Color(0.12, 0.42, 0.45),
]
const LINES := ["NORDLINE", "KESTREL", "HALCYON", "OCEANIC", "TRANSAT", "MERIDIAN"]


static func _tint(rng: RandomNumberGenerator) -> Material:
	return MeshKit.tinted("map_container", CONTAINER_TINTS[rng.randi() % CONTAINER_TINTS.size()])


## One shipping container (L along X, D along Z) standing at y0, height h. Door end at +X if
## doors_px else -X. Corrugated walls, top / bottom rails, corner posts + castings, door leaves
## with four locking bars and cam keepers, a CSC plate.
static func container(kit: MeshKit, c: Vector3, L: float, D: float, y0: float, h: float, mat: Material, doors_px: bool) -> void:
	var steel := MeshKit.mat("map_steel_dark")
	var rail := MeshKit.tinted("map_steel_dark", Color(0.75, 0.75, 0.78))
	kit.box(Vector3(L - 0.08, h - 0.08, D - 0.06), c + Vector3(0, y0 + h * 0.5, 0), mat)
	for yy in [y0 + 0.06, y0 + h - 0.06]:  # top + bottom side rails
		for sz in [-1.0, 1.0]:
			kit.box(Vector3(L - 0.1, 0.12, 0.06), c + Vector3(0, yy, sz * (D * 0.5 - 0.03)), rail)
		for sx in [-1.0, 1.0]:
			kit.box(Vector3(0.06, 0.12, D - 0.1), c + Vector3(sx * (L * 0.5 - 0.03), yy, 0), rail)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.box(Vector3(0.12, h, 0.12), c + Vector3(sx * (L * 0.5 - 0.06), y0 + h * 0.5, sz * (D * 0.5 - 0.06)), rail)  # corner post
			for yy in [y0 + 0.08, y0 + h - 0.08]:
				kit.box(Vector3(0.17, 0.16, 0.17), c + Vector3(sx * (L * 0.5 - 0.08), yy, sz * (D * 0.5 - 0.08)), steel)  # casting
	var dx := (L * 0.5 + 0.005) * (1.0 if doors_px else -1.0)
	var sgn := 1.0 if doors_px else -1.0
	# door end: two leaves, seam, 4 locking bars with handles + keepers, hinges
	kit.box(Vector3(0.03, h - 0.3, D - 0.3), c + Vector3(dx, y0 + h * 0.5, 0), mat)
	kit.box(Vector3(0.04, h - 0.3, 0.02), c + Vector3(dx + sgn * 0.01, y0 + h * 0.5, 0), steel)
	for zz in [-0.36, -0.14, 0.14, 0.36]:
		var bz: float = float(zz) * D
		kit.cyl(0.022, 0.022, h - 0.32, c + Vector3(dx + sgn * 0.04, y0 + h * 0.5, bz), steel, Vector3.ZERO, 6)
		kit.box(Vector3(0.05, 0.05, 0.16), c + Vector3(dx + sgn * 0.06, y0 + h * 0.42, bz + (0.06 if zz > 0 else -0.06)), steel)  # handle
		for yy in [y0 + 0.22, y0 + h - 0.22]:
			kit.box(Vector3(0.06, 0.08, 0.08), c + Vector3(dx + sgn * 0.04, yy, bz), steel)  # cam keeper
	for zz in [-1.0, 1.0]:
		for yy in [0.3, 0.5, 0.7]:
			kit.box(Vector3(0.05, 0.12, 0.06), c + Vector3(dx + sgn * 0.02, y0 + h * yy, zz * (D * 0.5 - 0.17)), steel)  # hinge
	kit.box(Vector3(0.012, 0.18, 0.28), c + Vector3(dx + sgn * 0.02, y0 + h * 0.62, -D * 0.25), MeshKit.flat(Color(0.75, 0.74, 0.68), 0.5))  # CSC plate


## Stack of containers filling a footprint (WallBlock CONTAINER): 6 / 12 m boxes, 2 m slots,
## 2.6 m tiers, colour + door end varied per box.
static func container_stack(kit: MeshKit, size: Vector3, seed_v: int) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var D := ld.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var tiers := maxi(1, int(round(size.y / 2.6)))
	var th := size.y / tiers
	var seg := 12.0 if fmod(L, 12.0) < 0.01 else 6.0
	var nseg := maxi(1, int(round(L / seg)))
	seg = L / nseg
	var slots := maxi(1, int(round(D / 2.0)))
	var sw := D / slots
	for t in tiers:
		for i in nseg:
			for j in slots:
				if t == tiers - 1 and tiers > 1 and rng.randf() < 0.12:
					continue  # a missing top box breaks the silhouette (still blocks: the collision is the stack)
				var c := Vector3(-L * 0.5 + seg * (i + 0.5) + rng.randf_range(-0.04, 0.04), 0, -D * 0.5 + sw * (j + 0.5))
				container(kit, c, seg - 0.06, sw - 0.06, t * th, th - 0.02, _tint(rng), rng.randf() < 0.5)


## Container on timber sleepers / concrete blocks with a crawlspace underneath (LowCover RAISED_CONTAINER).
static func raised_container(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var D := ld.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var timber := MeshKit.mat("door_plank")
	var conc := MeshKit.mat("map_concrete")
	var n := maxi(2, int(round(L / 3.0)) + 1)
	for i in n:
		var x := -L * 0.5 + 0.35 + (L - 0.7) * float(i) / float(n - 1)
		for sz in [-1.0, 1.0]:
			var z: float = sz * (D * 0.5 - 0.3)
			if i == 0 or i == n - 1:
				kit.box(Vector3(0.55, clr * 0.55, 0.55), Vector3(x, clr * 0.275, z), conc)  # concrete block
				for k in 2:  # cribbing sleepers on top
					kit.box(Vector3(0.6, clr * 0.22, 0.18), Vector3(x, clr * 0.55 + clr * 0.11 + k * clr * 0.22, z + (0.12 if k == 0 else -0.12)), timber, Vector3(0, PI * 0.5 * k, 0))
			else:
				kit.box(Vector3(0.22, clr, 0.22), Vector3(x, clr * 0.5, z), timber)  # mid post
	container(kit, Vector3.ZERO, L - 0.05, D - 0.05, clr, size.y - clr, _tint(rng), rng.randf() < 0.5)
	# a tarp hanging off one side, stopping above the crawl gap
	var tarp := MeshKit.tinted("map_fabric", Color(0.18, 0.3, 0.5))
	kit.box(Vector3(L * 0.35, 0.9, 0.03), Vector3(rng.randf_range(-L * 0.2, L * 0.2), clr + 0.55, D * 0.5 + 0.02), tarp, Vector3(0.05, 0, 0))


## Semi-trailer box on its chassis (LowCover TRAILER): crawl under between the rails.
static func trailer(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var D := ld.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var steel := MeshKit.mat("map_steel_dark")
	var body := MeshKit.tinted("map_corrugated", [Color(0.95, 0.95, 0.95), Color(0.85, 0.82, 0.75), Color(0.7, 0.75, 0.8)][rng.randi() % 3])
	var rubber := MeshKit.flat(Color(0.05, 0.05, 0.05), 0.85)
	var hub := MeshKit.flat(Color(0.55, 0.56, 0.58), 0.4, 0.8)
	var by := clr + 0.28
	var front_px := rng.randf() < 0.5
	var fs := 1.0 if front_px else -1.0
	kit.box(Vector3(L - 0.1, size.y - by, D + 0.3), Vector3(0, by + (size.y - by) * 0.5, 0), body)  # box (slightly wider than the cell, like a real 2.5 m trailer)
	kit.box(Vector3(L - 0.05, 0.08, D + 0.34), Vector3(0, size.y - 0.04, 0), steel)  # roof rail
	kit.box(Vector3(L - 0.05, 0.12, D + 0.34), Vector3(0, by + 0.06, 0), steel)  # floor rail
	for k in int(L / 1.2):  # side posts
		for sz in [-1.0, 1.0]:
			kit.box(Vector3(0.06, size.y - by - 0.2, 0.03), Vector3(-L * 0.5 + 0.6 + k * 1.2, by + (size.y - by) * 0.5, sz * (D * 0.5 + 0.16)), steel)
	for sz in [-1.0, 1.0]:  # red / white conspicuity tape along the bottom
		for k in int(L / 0.6):
			kit.box(Vector3(0.28, 0.05, 0.01), Vector3(-L * 0.5 + 0.3 + k * 0.6, by + 0.2, sz * (D * 0.5 + 0.18)), MeshKit.flat(Color(0.8, 0.1, 0.08) if k % 2 == 0 else Color(0.9, 0.9, 0.88), 0.3, 0.0, 0.25))
	for sz in [-1.0, 1.0]:  # chassis rails (above the crawl gap)
		kit.box(Vector3(L - 0.4, 0.22, 0.1), Vector3(0, clr + 0.13, sz * 0.42), steel)
	# rear doors (away from the landing gear) with locking bars + tail lights
	var rx := -fs * (L * 0.5 - 0.02)
	kit.box(Vector3(0.04, size.y - by - 0.15, D + 0.2), Vector3(rx, by + (size.y - by) * 0.5, 0), MeshKit.tinted("map_corrugated", Color(0.8, 0.8, 0.8)))
	for zz in [-0.6, -0.2, 0.2, 0.6]:
		kit.cyl(0.02, 0.02, size.y - by - 0.3, Vector3(rx - fs * 0.04, by + (size.y - by) * 0.5, zz), steel, Vector3.ZERO, 6)
	for sz in [-1.0, 1.0]:
		kit.box(Vector3(0.04, 0.12, 0.2), Vector3(rx - fs * 0.03, by + 0.12, sz * (D * 0.5 - 0.05)), MeshKit.flat(Color(0.9, 0.05, 0.04), 0.3, 0.0, 0.6))
	# rear tandem axle: wheels hug the outer edges
	for ax in [L * 0.5 - 1.5, L * 0.5 - 2.7]:
		var x: float = -fs * ax
		for sz in [-1.0, 1.0]:
			kit.cyl(0.5, 0.5, 0.26, Vector3(x, 0.5, sz * (D * 0.5 + 0.02)), rubber, Vector3(PI * 0.5, 0, 0), 16)
			kit.cyl(0.26, 0.26, 0.28, Vector3(x, 0.5, sz * (D * 0.5 + 0.02)), hub, Vector3(PI * 0.5, 0, 0), 10)
		kit.box(Vector3(0.12, 0.12, D - 0.2), Vector3(x, 0.5, 0), steel)  # axle beam (low: you squeeze past it)
	for sz in [-1.0, 1.0]:  # mud flaps
		kit.box(Vector3(0.02, 0.55, 0.45), Vector3(-fs * (L * 0.5 - 0.8), 0.45, sz * (D * 0.5)), rubber)
	# landing gear near the front
	for sz in [-1.0, 1.0]:
		kit.box(Vector3(0.12, by, 0.12), Vector3(fs * (L * 0.5 - 2.2), by * 0.5, sz * 0.75), MeshKit.mat("map_steel_yellow"))
		kit.box(Vector3(0.3, 0.04, 0.3), Vector3(fs * (L * 0.5 - 2.2), 0.02, sz * 0.75), steel)
	kit.box(Vector3(0.06, 0.06, 1.5), Vector3(fs * (L * 0.5 - 2.2), by * 0.6, 0), steel)  # crank shaft


## Loading dock edge (LowCover DOCK): concrete deck on piers, rubber bumpers + hazard edge on
## the apron side (-Z), dark crawlspace underneath.
static func dock(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var D := ld.y
	var conc := MeshKit.mat("map_concrete")
	var steel := MeshKit.mat("map_steel_dark")
	var rubber := MeshKit.flat(Color(0.05, 0.05, 0.05), 0.9)
	var t := size.y - clr
	kit.box(Vector3(L, t, D), Vector3(0, clr + t * 0.5, 0), conc)  # deck
	kit.box(Vector3(L, 0.08, 0.1), Vector3(0, size.y - 0.04, -D * 0.5 + 0.05), steel)  # steel edge angle
	for k in int(L / 0.5):  # hazard stripes on the face
		kit.box(Vector3(0.5, 0.16, 0.02), Vector3(-L * 0.5 + 0.25 + k * 0.5, size.y - 0.16, -D * 0.5 - 0.01), MeshKit.flat(Color(0.9, 0.7, 0.05) if k % 2 == 0 else Color(0.06, 0.06, 0.06), 0.5))
	var n := maxi(2, int(L / 2.4) + 1)
	for i in n:
		var x := -L * 0.5 + 0.3 + (L - 0.6) * float(i) / float(n - 1)
		for z in [-D * 0.5 + 0.25, D * 0.5 - 0.25]:
			kit.box(Vector3(0.4, clr, 0.4), Vector3(x, clr * 0.5, z), conc)  # pier
		if i % 2 == 1:
			kit.box(Vector3(0.5, 0.45, 0.14), Vector3(x, clr + t * 0.4, -D * 0.5 - 0.07), rubber)  # bumper
			for bx in [-0.15, 0.15]:
				kit.box(Vector3(0.04, 0.04, 0.03), Vector3(x + bx, clr + t * 0.4, -D * 0.5 - 0.15), steel)
	kit.box(Vector3(1.8, 0.03, 1.2), Vector3(0, size.y + 0.015, -D * 0.5 + 0.7), MeshKit.mat("map_floor_grating"))  # leveler plate
	# junk under the dock (flat, out of the crawl line)
	kit.box(Vector3(0.6, 0.02, 0.5), Vector3(-L * 0.3, 0.01, D * 0.3), MeshKit.mat("map_cardboard"), Vector3(0, 0.4, 0))


## Pipe rack (LowCover PIPES): insulated and painted pipes bundled above the crawl gap on H-frames.
static func pipes(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var D := ld.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var steel := MeshKit.mat("map_steel_dark")
	var yel := MeshKit.mat("map_steel_yellow")
	var n := maxi(2, int(L / 3.0) + 1)
	for i in n:
		var x := -L * 0.5 + 0.2 + (L - 0.4) * float(i) / float(n - 1)
		for sz in [-1.0, 1.0]:
			kit.box(Vector3(0.14, size.y, 0.14), Vector3(x, size.y * 0.5, sz * (D * 0.5 - 0.12)), yel)
			kit.box(Vector3(0.3, 0.03, 0.3), Vector3(x, 0.015, sz * (D * 0.5 - 0.12)), steel)
		for yy in [clr + 0.04, size.y - 0.08]:
			kit.box(Vector3(0.12, 0.1, D - 0.1), Vector3(x, yy, 0), yel)
	var kinds := [MeshKit.tinted("map_metal_panel", Color(0.85, 0.87, 0.9)), MeshKit.tinted("map_steel_dark", Color(0.6, 0.15, 0.12)),
		MeshKit.tinted("map_steel_dark", Color(0.2, 0.45, 0.25)), MeshKit.tinted("map_steel_dark", Color(0.25, 0.35, 0.6))]
	var z := -D * 0.5 + 0.35
	var lane := 0
	while z < D * 0.5 - 0.3:
		var r := rng.randf_range(0.14, 0.24)
		var y := clr + 0.12 + r + (0.0 if lane % 2 == 0 else 0.35)
		y = minf(y, size.y - 0.15 - r)
		var m: Material = kinds[rng.randi() % kinds.size()]
		kit.cyl(r, r, L, Vector3(0, y, z + r), m, Vector3(0, 0, PI * 0.5), 14)
		for k in int(L / 3.0):  # flanges / bands
			var fx := -L * 0.5 + 1.5 + k * 3.0
			kit.cyl(r + 0.03, r + 0.03, 0.06, Vector3(fx, y, z + r), steel, Vector3(0, 0, PI * 0.5), 14)
			if k % 2 == 0:
				kit.cyl(r + 0.005, r + 0.005, 0.12, Vector3(fx + 0.4, y, z + r), MeshKit.flat(Color(0.9, 0.7, 0.05), 0.5), Vector3(0, 0, PI * 0.5), 14)
		if lane == 1:  # valve wheel on top
			kit.cyl(0.04, 0.04, 0.25, Vector3(L * 0.15, y + r + 0.12, z + r), steel)
			kit.cyl(0.16, 0.16, 0.03, Vector3(L * 0.15, y + r + 0.25, z + r), MeshKit.flat(Color(0.7, 0.08, 0.06), 0.5))
		z += r * 2.0 + 0.12
		lane += 1


## Crawl-through ventilation duct (LowCover DUCT): galvanised shell with flanges, inside clear to clr.
static func duct(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var D := ld.y
	var galv := MeshKit.tinted("map_corrugated", Color(0.85, 0.86, 0.88))
	var steel := MeshKit.mat("map_steel_dark")
	var top := size.y
	kit.box(Vector3(L, top - clr, D - 0.04), Vector3(0, clr + (top - clr) * 0.5, 0), galv)  # roof of the duct
	for sz in [-1.0, 1.0]:
		kit.box(Vector3(L, clr, 0.04), Vector3(0, clr * 0.5, sz * (D * 0.5 - 0.02)), galv)  # side walls
	kit.box(Vector3(L, 0.02, D - 0.08), Vector3(0, 0.01, 0), MeshKit.mat("map_floor_grating"))
	for k in int(L / 1.2) + 1:  # flanges all round
		var x := -L * 0.5 + k * L / maxf(1.0, float(int(L / 1.2)))
		kit.box(Vector3(0.05, top + 0.04, 0.04), Vector3(x, top * 0.5, -D * 0.5 - 0.0), steel)
		kit.box(Vector3(0.05, top + 0.04, 0.04), Vector3(x, top * 0.5, D * 0.5), steel)
		kit.box(Vector3(0.05, 0.04, D + 0.04), Vector3(x, top + 0.02, 0), steel)
	for sx in [-1.0, 1.0]:  # pushed-out grilles at both mouths, leaning on the wall
		kit.box(Vector3(0.04, clr * 0.9, D * 0.7), Vector3(sx * (L * 0.5 + 0.25), clr * 0.45, D * 0.1), steel, Vector3(0, 0, sx * 0.35))
	kit.box(Vector3(0.5, 0.4, 0.02), Vector3(0, clr + 0.25, D * 0.5 + 0.01), MeshKit.flat(Color(0.9, 0.7, 0.05), 0.5))  # access hatch label


## Crevice between two container stacks (LowCover TARP_GAP): a lashing rack wedged across the gap
## at crawl height, a tarp sagging over the top and hanging down to the rack at both mouths.
static func tarp_gap(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var D := ld.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var steel := MeshKit.mat("map_steel_dark")
	var yel := MeshKit.mat("map_steel_yellow")
	var tarp := MeshKit.tinted("map_fabric", [Color(0.2, 0.32, 0.55), Color(0.25, 0.4, 0.22), Color(0.55, 0.4, 0.15)][rng.randi() % 3])
	# lashing bars across the gap (along D) every 0.5 m, resting on two rails
	for sz in [-1.0, 1.0]:
		kit.box(Vector3(L, 0.1, 0.1), Vector3(0, clr + 0.05, sz * (D * 0.5 - 0.08)), yel)
	for k in int(L / 0.5):
		kit.cyl(0.025, 0.025, D - 0.1, Vector3(-L * 0.5 + 0.25 + k * 0.5, clr + 0.12, 0), steel, Vector3(PI * 0.5, 0, 0), 6)
	# tarp: roof + curtains at both mouths ending just above the crawl gap
	kit.box(Vector3(L + 0.1, 0.04, D - 0.1), Vector3(0, size.y - 0.4, 0), tarp, Vector3(0.0, 0, 0.03))
	for sx in [-1.0, 1.0]:
		var hh := size.y - 0.4 - (clr + 0.2)
		kit.box(Vector3(0.03, hh, D - 0.2), Vector3(sx * (L * 0.5 - 0.05), clr + 0.2 + hh * 0.5, 0), tarp, Vector3(0, 0, sx * 0.06))
		for k in 4:  # torn hem strips
			kit.box(Vector3(0.02, rng.randf_range(0.1, 0.3), 0.18), Vector3(sx * (L * 0.5 - 0.04), clr + 0.2, -D * 0.35 + k * D * 0.23), tarp)
	# ratchet straps tying it down
	for sz in [-0.3, 0.3]:
		kit.box(Vector3(0.04, size.y - clr, 0.05), Vector3(-L * 0.5 + 0.1, clr + (size.y - clr) * 0.5, sz * D), MeshKit.flat(Color(0.85, 0.5, 0.05), 0.6))
	# twistlocks / lashing rods piled at the edges of the gap (out of the crawl line)
	for k in 3:
		kit.cyl(0.02, 0.02, 1.2, Vector3(rng.randf_range(-L * 0.3, L * 0.3), 0.03 + k * 0.04, D * 0.5 - 0.15), steel, Vector3(PI * 0.5, rng.randf_range(-0.3, 0.3), PI * 0.5), 6)


## Pallet racking (LowCover RACK): blue frames, orange beams; the bottom bay is empty so you crawl
## through between aisles, the upper levels are loaded (they block the monster's view).
static func rack(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var D := ld.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var blue := MeshKit.tinted("map_steel_dark", Color(0.22, 0.38, 0.75))
	var orange := MeshKit.tinted("map_steel_yellow", Color(1.0, 0.55, 0.2))
	var deck := MeshKit.mat("map_floor_grating")
	var wood := MeshKit.mat("door_plank")
	var card := MeshKit.mat("map_cardboard")
	var crate := MeshKit.mat("map_crate")
	var wrap := MeshKit.flat(Color(0.62, 0.65, 0.68), 0.3)
	var bays := maxi(1, int(round(L / 2.7)))
	var bw := L / bays
	var levels := [clr, clr + 1.3, clr + 2.6]
	for i in bays + 1:
		var x := -L * 0.5 + 0.05 + (L - 0.1) * float(i) / float(bays)
		for sz in [-1.0, 1.0]:
			kit.box(Vector3(0.09, size.y, 0.07), Vector3(x, size.y * 0.5, sz * (D * 0.5 - 0.05)), blue)
			kit.box(Vector3(0.2, 0.02, 0.18), Vector3(x, 0.01, sz * (D * 0.5 - 0.05)), blue)
		for k in 5:  # frame bracing in the frame plane
			kit.box(Vector3(0.04, 0.04, D - 0.14), Vector3(x, 0.4 + k * (size.y - 0.6) / 4.0, 0), blue)
	for lv in levels:
		if lv > size.y - 0.3:
			continue
		for sz in [-1.0, 1.0]:
			kit.box(Vector3(L - 0.1, 0.12, 0.06), Vector3(0, lv + 0.06, sz * (D * 0.5 - 0.09)), orange)
		kit.box(Vector3(L - 0.12, 0.03, D - 0.2), Vector3(0, lv + 0.13, 0), deck)
		if lv == levels[0] and rng.randf() < 0.3:
			pass
		for b in bays:  # loads
			if rng.randf() < 0.15:
				continue
			var cx := -L * 0.5 + bw * (b + 0.5)
			var y0: float = lv + 0.15
			var room: float = (levels[levels.find(lv) + 1] - 0.15 if levels.find(lv) + 1 < levels.size() else size.y - 0.05) - y0
			var lw := bw - 0.35
			kit.box(Vector3(lw, 0.13, D - 0.3), Vector3(cx, y0 + 0.065, 0), wood)  # pallet
			var hh := room * rng.randf_range(0.55, 0.9)
			match rng.randi() % 3:
				0:
					kit.box_uv(Vector3(lw - 0.1, hh, D - 0.4), Vector3(cx, y0 + 0.13 + hh * 0.5, 0), card)
				1:
					kit.box_uv(Vector3(lw - 0.1, hh, D - 0.4), Vector3(cx, y0 + 0.13 + hh * 0.5, 0), crate)
				_:
					kit.box(Vector3(lw - 0.05, hh, D - 0.35), Vector3(cx, y0 + 0.13 + hh * 0.5, 0), wrap)
	# floor: yellow aisle lines at the foot of the frames + a hanging aisle sign on top
	for sz in [-1.0, 1.0]:
		kit.box(Vector3(L, 0.012, 0.08), Vector3(0, 0.006, sz * (D * 0.5 + 0.1)), MeshKit.flat(Color(0.9, 0.7, 0.05), 0.6))


## Hole knocked through a wall low enough to crawl through (LowCover BREACH). The wall above
## matches the WALL style (painted block, blue-grey lower band, skirting, chair rail, top cap).
static func breach(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var ld := CoverKit._orient(kit, size)
	var L := ld.x
	var D := ld.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var wall := MeshKit.mat("map_wall")
	var lower := MeshKit.tinted("map_wall", Color(0.62, 0.66, 0.72))
	var trim := MeshKit.mat("map_steel_dark")
	var cap := MeshKit.mat("map_metal_panel")
	var rubber := MeshKit.flat(Color(0.07, 0.07, 0.08), 0.9)
	var h := size.y
	var top0 := clr + 0.2  # broken lintel line
	kit.box(Vector3(L, h - top0, D), Vector3(0, top0 + (h - top0) * 0.5, 0), wall)
	var band := minf(1.2, h * 0.3)
	if band > top0:
		kit.box(Vector3(L + 0.02, band - top0, D + 0.02), Vector3(0, top0 + (band - top0) * 0.5, 0), lower)
	kit.box(Vector3(L + 0.05, 0.07, D + 0.05), Vector3(0, band + 0.02, 0), trim)
	kit.box(Vector3(L + 0.08, 0.14, D + 0.08), Vector3(0, h - 0.07, 0), cap)
	for sx in [-1.0, 1.0]:  # jambs (ragged), skirting stubs
		kit.box(Vector3(0.22, top0, D), Vector3(sx * (L * 0.5 - 0.11), top0 * 0.5, 0), lower)
		kit.box(Vector3(0.24, 0.16, D + 0.06), Vector3(sx * (L * 0.5 - 0.12), 0.08, 0), rubber)
	# broken block edges hanging from the lintel and sticking out of the jambs
	for k in 7:
		var bx := rng.randf_range(-L * 0.4, L * 0.4)
		kit.box(Vector3(rng.randf_range(0.15, 0.35), rng.randf_range(0.08, 0.2), rng.randf_range(0.2, D)), Vector3(bx, top0 - 0.04, rng.randf_range(-0.2, 0.2)), lower, Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3)))
	for k in 4:  # bent rebar
		kit.cyl(0.012, 0.012, rng.randf_range(0.25, 0.5), Vector3(rng.randf_range(-L * 0.35, L * 0.35), top0 - 0.12, rng.randf_range(-D * 0.4, D * 0.4)), MeshKit.flat(Color(0.35, 0.2, 0.12), 0.8, 0.4), Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6)), 5)
	for sz in [-1.0, 1.0]:  # rubble at both sides, against the jambs (out of the crawl line)
		for k in 4:
			var rx := (L * 0.5 - 0.3) * (1.0 if k % 2 == 0 else -1.0) + rng.randf_range(-0.1, 0.1)
			kit.box(Vector3(rng.randf_range(0.12, 0.3), rng.randf_range(0.06, 0.16), rng.randf_range(0.12, 0.25)), Vector3(rx, 0.05, sz * (D * 0.5 + rng.randf_range(0.1, 0.5))), lower, Vector3(0, rng.randf_range(0, 3), 0))
		# spray-painted arrow + marker above the hole (somebody went through here before)
		kit.box(Vector3(0.5, 0.06, 0.01), Vector3(0, top0 + 0.35, sz * (D * 0.5 + 0.012)), MeshKit.flat(Color(0.95, 0.45, 0.05), 0.8, 0.0, 0.15))
		kit.box(Vector3(0.06, 0.25, 0.01), Vector3(0, top0 + 0.22, sz * (D * 0.5 + 0.012)), MeshKit.flat(Color(0.95, 0.45, 0.05), 0.8, 0.0, 0.15))


## Boiler / pressure tank (WallBlock TANK): plinth, insulated drum, dome, bands, manway, gauge, ladder.
static func tank(kit: MeshKit, size: Vector3, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var conc := MeshKit.mat("map_concrete")
	var skin := MeshKit.tinted("map_metal_panel", [Color(0.82, 0.84, 0.86), Color(0.55, 0.2, 0.15), Color(0.3, 0.42, 0.3)][rng.randi() % 3])
	var steel := MeshKit.mat("map_steel_dark")
	var yel := MeshKit.mat("map_steel_yellow")
	var r := minf(size.x, size.z) * 0.5 - 0.15
	var h := size.y
	kit.box(Vector3(size.x, 0.3, size.z), Vector3(0, 0.15, 0), conc)
	var body_h := h - 0.3 - r * 0.6
	kit.cyl(r, r, body_h, Vector3(0, 0.3 + body_h * 0.5, 0), skin, Vector3.ZERO, 24)
	kit.sphere(r, Vector3(0, 0.3 + body_h, 0), skin, Vector3(1, 0.6, 1))
	for k in 4:
		kit.cyl(r + 0.03, r + 0.03, 0.08, Vector3(0, 0.6 + k * body_h / 4.0, 0), steel, Vector3.ZERO, 24)
	kit.cyl(0.28, 0.28, 0.12, Vector3(0, 1.3, -r - 0.03), steel, Vector3(PI * 0.5, 0, 0), 14)  # manway
	kit.cyl(0.08, 0.08, 0.05, Vector3(0.45, 1.7, -r - 0.05), steel, Vector3(PI * 0.5, 0, 0), 10)  # gauge
	kit.cyl(0.07, 0.07, 0.01, Vector3(0.45, 1.7, -r - 0.08), MeshKit.flat(Color(0.92, 0.9, 0.82), 0.3), Vector3(PI * 0.5, 0, 0), 10)
	for sx in [-0.2, 0.2]:  # ladder on the side
		kit.box(Vector3(0.04, body_h, 0.04), Vector3(r + 0.12, 0.3 + body_h * 0.5, sx), yel)
	for k in int(body_h / 0.35):
		kit.box(Vector3(0.03, 0.03, 0.44), Vector3(r + 0.12, 0.5 + k * 0.35, 0), yel)
	kit.cyl(0.12, 0.12, 1.2, Vector3(0, 0.3 + body_h + r * 0.5, 0), steel, Vector3.ZERO, 10)  # flue stub
	kit.box_uv(Vector3(0.5, 0.3, 0.01), Vector3(-0.3, 2.2, -r - 0.02), MeshKit.mat("map_sign_board"))


## Oil drums (CoverProp DRUMS): a cluster of 200 l drums, some rusty, one on its side.
static func drums(kit: MeshKit, size: Vector3, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var cols := [Color(0.15, 0.3, 0.55), Color(0.6, 0.15, 0.1), Color(0.2, 0.35, 0.2), Color(0.7, 0.55, 0.1)]
	var steel := MeshKit.mat("map_steel_dark")
	var nx := maxi(1, int(size.x / 0.65))
	var nz := maxi(1, int(size.z / 0.65))
	for ix in nx:
		for iz in nz:
			if rng.randf() < 0.15:
				continue
			var m := MeshKit.tinted("map_steel_dark", cols[rng.randi() % cols.size()])
			var p := Vector3(-size.x * 0.5 + (ix + 0.5) * size.x / nx + rng.randf_range(-0.05, 0.05), 0, -size.z * 0.5 + (iz + 0.5) * size.z / nz + rng.randf_range(-0.05, 0.05))
			var dh := minf(0.9, size.y)
			kit.cyl(0.28, 0.28, dh, p + Vector3(0, dh * 0.5, 0), m, Vector3.ZERO, 16)
			for yy in [dh * 0.33, dh * 0.66]:
				kit.cyl(0.29, 0.29, 0.03, p + Vector3(0, yy, 0), steel, Vector3.ZERO, 16)
			kit.cyl(0.04, 0.04, 0.02, p + Vector3(0.12, dh + 0.01, 0.05), steel, Vector3.ZERO, 8)  # bung


## Tyre stack (CoverProp TIRES).
static func tires(kit: MeshKit, size: Vector3, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var rubber := MeshKit.flat(Color(0.05, 0.05, 0.05), 0.9)
	var nx := maxi(1, int(size.x / 0.9))
	var nz := maxi(1, int(size.z / 0.9))
	for ix in nx:
		for iz in nz:
			var p := Vector3(-size.x * 0.5 + (ix + 0.5) * size.x / nx, 0, -size.z * 0.5 + (iz + 0.5) * size.z / nz)
			var n := rng.randi_range(3, int(size.y / 0.25))
			for k in n:
				kit.cyl(0.4, 0.4, 0.24, p + Vector3(rng.randf_range(-0.04, 0.04), 0.12 + k * 0.25, rng.randf_range(-0.04, 0.04)), rubber, Vector3.ZERO, 16)
				kit.cyl(0.22, 0.22, 0.25, p + Vector3(0, 0.12 + k * 0.25, 0), MeshKit.flat(Color(0.02, 0.02, 0.02), 1.0), Vector3.ZERO, 10)
