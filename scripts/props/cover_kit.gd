class_name CoverKit
extends RefCounted
## Detail geometry for the map's cover pieces (LowCover styles and CoverProp prefabs).
## Every builder works inside its footprint: length along local X, depth along Z, height Y,
## origin = footprint centre at floor level. Crawl-under pieces keep the space below `clr`
## free apart from legs at the ends, so what you can crawl under looks crawlable.

const SUITCASE_COLORS := [Color(0.12, 0.12, 0.13), Color(0.35, 0.08, 0.07), Color(0.1, 0.18, 0.32),
		Color(0.22, 0.3, 0.2), Color(0.45, 0.4, 0.33), Color(0.5, 0.45, 0.1)]


## Lay out along the long axis: returns [length, depth] and rotates the kit when Z is longer.
static func _orient(kit: MeshKit, size: Vector3) -> Vector2:
	if size.z > size.x:
		kit.origin = kit.origin * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)
		return Vector2(size.z, size.x)
	return Vector2(size.x, size.z)


static func _legs(kit: MeshKit, L: float, D: float, h: float, mat: Material, inset := 0.12, w := 0.08) -> void:
	var n := maxi(2, int(ceil(L / 2.6)) + 1)
	for i in n:
		var x := -L * 0.5 + inset + (L - inset * 2.0) * float(i) / float(n - 1)
		for z in [-D * 0.5 + inset, D * 0.5 - inset]:
			kit.box(Vector3(w, h, w), Vector3(x, h * 0.5, z), mat)
			kit.box(Vector3(w + 0.06, 0.03, w + 0.06), Vector3(x, 0.015, z), mat)  # foot plate


static func workbench(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var o := kit.origin
	var ld := _orient(kit, size)
	var L := ld.x
	var D := ld.y
	var H := size.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var steel := MeshKit.mat("map_steel_dark")
	var top := MeshKit.mat("map_laminate")
	var t := H - clr
	kit.box(Vector3(L - 0.04, t * 0.55, D - 0.04), Vector3(0, H - t * 0.275, 0), top)
	kit.box(Vector3(L, t * 0.45, D), Vector3(0, clr + t * 0.225, 0), steel)  # steel apron frame
	_legs(kit, L, D, clr, steel)
	for x in [-L * 0.5 + 0.12, L * 0.5 - 0.12]:  # end braces (ends only - middle stays crawlable)
		kit.box(Vector3(0.05, 0.05, D - 0.24), Vector3(x, 0.3, 0), steel)
	# vice, toolbox, loose tools, oil can
	var vx := -L * 0.5 + 0.5
	kit.box(Vector3(0.3, 0.18, 0.22), Vector3(vx, H + 0.09, D * 0.5 - 0.2), steel)
	kit.box(Vector3(0.1, 0.05, 0.3), Vector3(vx, H + 0.2, D * 0.5 - 0.2), MeshKit.flat(Color(0.5, 0.5, 0.52), 0.4, 0.8))
	var tb := MeshKit.mat("map_steel_dark")
	kit.box(Vector3(0.6, 0.28, 0.3), Vector3(rng.randf_range(-L * 0.2, L * 0.25), H + 0.14, rng.randf_range(-0.2, 0.2)), MeshKit.flat(Color(0.55, 0.1, 0.08), 0.5, 0.4))
	kit.box(Vector3(0.5, 0.03, 0.04), Vector3(L * 0.3, H + 0.015, -0.3), tb, Vector3(0, 0.6, 0))
	kit.box(Vector3(0.28, 0.025, 0.05), Vector3(L * 0.15, H + 0.013, 0.25), tb, Vector3(0, -0.4, 0))
	kit.cyl(0.07, 0.08, 0.24, Vector3(L * 0.5 - 0.35, H + 0.12, 0.2), MeshKit.flat(Color(0.25, 0.3, 0.12), 0.5, 0.5))
	kit.origin = o


static func seat_row(kit: MeshKit, size: Vector3, clr: float, _seed_v: int) -> void:
	var o := kit.origin
	var ld := _orient(kit, size)
	var L := ld.x
	var D := ld.y
	var H := size.y
	var steel := MeshKit.mat("map_steel_dark")
	var fabric := MeshKit.mat("map_fabric")
	var back_to_back := D >= 1.6
	var rows := [1.0, -1.0] if back_to_back else [1.0]
	var pitch := 0.62
	var n := int(floor((L - 0.2) / pitch))
	var x0 := -float(n - 1) * pitch * 0.5
	var pan_y := clr + (H - clr) * 0.5
	kit.box(Vector3(L - 0.1, 0.1, 0.14), Vector3(0, clr + 0.02, 0), steel)  # main beam
	for r in rows:
		var zc: float = r * (D * 0.25 if back_to_back else 0.0)
		for i in n:
			var x := x0 + float(i) * pitch
			kit.box(Vector3(0.52, 0.09, 0.5), Vector3(x, pan_y, zc + r * 0.05), fabric)  # seat pad
			kit.box(Vector3(0.5, 0.03, 0.46), Vector3(x, pan_y - 0.06, zc + r * 0.05), steel)  # seat shell
			kit.box(Vector3(0.52, 0.55, 0.08), Vector3(x, pan_y + 0.32, zc - r * 0.22), fabric, Vector3(-r * 0.12, 0, 0))  # backrest
			kit.box(Vector3(0.5, 0.57, 0.03), Vector3(x, pan_y + 0.31, zc - r * 0.27), steel, Vector3(-r * 0.12, 0, 0))
		for i in n + 1:  # armrests between seats
			var ax := x0 + (float(i) - 0.5) * pitch
			kit.box(Vector3(0.05, 0.2, 0.05), Vector3(ax, pan_y + 0.1, zc + r * 0.1), steel)
			kit.box(Vector3(0.06, 0.04, 0.42), Vector3(ax, pan_y + 0.21, zc + r * 0.05), MeshKit.flat(Color(0.06, 0.06, 0.07), 0.8))
	# T-legs at the ends and every ~3 m (thin posts + floor feet)
	var nl := maxi(2, int(ceil(L / 3.0)) + 1)
	for i in nl:
		var lx := -L * 0.5 + 0.2 + (L - 0.4) * float(i) / float(nl - 1)
		kit.box(Vector3(0.08, clr, 0.08), Vector3(lx, clr * 0.5, 0), steel)
		kit.box(Vector3(0.1, 0.04, D - 0.2), Vector3(lx, 0.02, 0), steel)
	kit.origin = o


static func _suitcase(kit: MeshKit, sz: Vector3, pos: Vector3, rot_y: float, col: Color) -> void:
	var body := MeshKit.flat(col, 0.55, 0.1)
	var trim := MeshKit.flat(Color(0.05, 0.05, 0.05), 0.6, 0.3)
	kit.box(sz, pos, body, Vector3(0, rot_y, 0))
	var b := Basis(Vector3.UP, rot_y)
	kit.box(Vector3(sz.x + 0.01, 0.025, sz.z + 0.01), pos + Vector3(0, sz.y * 0.2, 0), trim, Vector3(0, rot_y, 0))  # zip band
	kit.box(Vector3(sz.x * 0.35, 0.04, 0.04), pos + Vector3(0, sz.y * 0.5 + 0.02, 0), trim, Vector3(0, rot_y, 0))  # handle
	kit.box(Vector3(0.06, 0.09, 0.005), pos + b * Vector3(sz.x * 0.3, sz.y * 0.3, sz.z * 0.5 + 0.004), MeshKit.flat(Color(0.85, 0.8, 0.6), 0.9), Vector3(0, rot_y, 0))  # tag


static func baggage_cart(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var o := kit.origin
	var ld := _orient(kit, size)
	var L := ld.x
	var D := ld.y
	var H := size.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var yel := MeshKit.mat("map_steel_yellow")
	var dark := MeshKit.mat("map_steel_dark")
	var deck := MeshKit.mat("map_metal_panel")
	var rubber := MeshKit.flat(Color(0.04, 0.04, 0.04), 0.95)
	var t := H - clr
	kit.box(Vector3(L - 0.1, t * 0.4, D - 0.1), Vector3(0, H - t * 0.2, 0), deck)
	for z in [-D * 0.5 + 0.08, D * 0.5 - 0.08]:  # chassis rails
		kit.box(Vector3(L - 0.05, t * 0.6, 0.12), Vector3(0, clr + t * 0.3, z), yel)
	for x in [-L * 0.5 + 0.08, L * 0.5 - 0.08]:
		kit.box(Vector3(0.12, t * 0.6, D - 0.05), Vector3(x, clr + t * 0.3, 0), yel)
	# wheels + struts at the four corners (only the corners - crawl space stays open)
	for x in [-L * 0.5 + 0.35, L * 0.5 - 0.35]:
		for z in [-D * 0.5 + 0.2, D * 0.5 - 0.2]:
			kit.cyl(0.22, 0.22, 0.14, Vector3(x, 0.22, z), rubber, Vector3(PI * 0.5, 0, 0), 14)
			kit.cyl(0.1, 0.1, 0.16, Vector3(x, 0.22, z), dark, Vector3(PI * 0.5, 0, 0), 10)
			kit.box(Vector3(0.08, clr - 0.22, 0.08), Vector3(x, 0.22 + (clr - 0.22) * 0.5, z - signf(z) * 0.1), yel)
	# corner posts + side rail
	for x in [-L * 0.5 + 0.06, L * 0.5 - 0.06]:
		for z in [-D * 0.5 + 0.06, D * 0.5 - 0.06]:
			kit.box(Vector3(0.06, 0.45, 0.06), Vector3(x, H + 0.22, z), yel)
	for z in [-D * 0.5 + 0.06, D * 0.5 - 0.06]:
		kit.box(Vector3(L - 0.1, 0.05, 0.05), Vector3(0, H + 0.42, z), yel)
	# tow bar sticking out low at one end (inside the footprint)
	kit.box(Vector3(0.7, 0.06, 0.06), Vector3(L * 0.5 - 0.35, 0.45, 0), dark, Vector3(0, 0, -0.35))
	# suitcases on the deck
	var x := -L * 0.5 + 0.35
	while x < L * 0.5 - 0.5:
		var sz := Vector3(rng.randf_range(0.45, 0.75), rng.randf_range(0.22, 0.32), rng.randf_range(0.5, 0.75))
		var col: Color = SUITCASE_COLORS[rng.randi() % SUITCASE_COLORS.size()]
		_suitcase(kit, sz, Vector3(x + sz.x * 0.5, H + sz.y * 0.5, rng.randf_range(-0.15, 0.15)), rng.randf_range(-0.2, 0.2), col)
		if rng.randf() < 0.5:
			var sz2 := sz * Vector3(0.8, 1.0, 0.8)
			_suitcase(kit, sz2, Vector3(x + sz.x * 0.5, H + sz.y + sz2.y * 0.5, rng.randf_range(-0.1, 0.1)), rng.randf_range(-0.4, 0.4), SUITCASE_COLORS[rng.randi() % SUITCASE_COLORS.size()])
		x += sz.x + rng.randf_range(0.08, 0.25)
	kit.origin = o


static func wing(kit: MeshKit, size: Vector3, clr: float) -> void:
	var skin := MeshKit.mat("map_fuselage")
	var dark := MeshKit.mat("map_steel_dark")
	var t := maxf(0.08, size.y - clr)
	kit.box(Vector3(size.x, t, size.z), Vector3(0, clr + t * 0.5, 0), skin)
	kit.box(Vector3(size.x - 0.4, t * 0.4, size.z - 0.4), Vector3(0, clr + t + t * 0.2 - 0.02, 0), skin)  # raised spar ridge
	# flap seams + access panels
	var long_x := size.x >= size.z
	for k in [-0.3, 0.3]:
		var p := Vector3(0, size.y + 0.005, size.z * k) if long_x else Vector3(size.x * k, size.y + 0.005, 0)
		var s := Vector3(size.x - 0.2, 0.012, 0.04) if long_x else Vector3(0.04, 0.012, size.z - 0.2)
		kit.box(s, p, dark)
	# tip lights (red / green) at both ends of the long axis
	for sgn in [-1.0, 1.0]:
		var lp := Vector3(sgn * (size.x * 0.5 - 0.1), clr + t * 0.5, 0) if long_x else Vector3(0, clr + t * 0.5, sgn * (size.z * 0.5 - 0.1))
		kit.box(Vector3(0.16, 0.1, 0.16), lp, MeshKit.flat(Color(0.8, 0.1, 0.05) if sgn < 0 else Color(0.1, 0.8, 0.2), 0.3, 0.0, 0.6))
	# maintenance jacks: the wing rests on four yellow tripod stands (thin - you crawl past them)
	var yellow := MeshKit.mat("map_steel_yellow")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var jp := Vector3(sx * (size.x * 0.5 - 0.7), 0, sz * (size.z * 0.5 - 0.7))
			kit.box(Vector3(0.7, 0.05, 0.7), jp + Vector3(0, 0.025, 0), dark)  # base plate
			kit.cyl(0.07, 0.07, clr - 0.05, jp + Vector3(0, 0.05 + (clr - 0.05) * 0.5, 0), yellow, Vector3.ZERO, 8)  # ram
			kit.box(Vector3(0.3, 0.05, 0.3), jp + Vector3(0, clr - 0.025, 0), dark)  # saddle
			for a in 3:
				var ang := TAU * a / 3.0
				var leg := Vector3(cos(ang) * 0.28, 0, sin(ang) * 0.28)
				kit.box(Vector3(0.05, clr * 0.55, 0.05), jp + leg * 0.5 + Vector3(0, clr * 0.27, 0), yellow)


# ------------------------------------------------------------------------------- CoverProp pieces
static func desk(kit: MeshKit, size: Vector3, clr: float, seed_v: int) -> void:
	var o := kit.origin
	var ld := _orient(kit, size)
	var L := ld.x
	var D := ld.y
	var H := size.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var top := MeshKit.mat("map_laminate")
	var steel := MeshKit.mat("map_steel_dark")
	var dw := L - 0.25
	var dd := minf(D - 0.2, 1.0)
	var dz := -D * 0.5 + 0.1 + dd * 0.5  # desk against the back of the cell
	kit.box(Vector3(dw, H - clr, dd), Vector3(0, clr + (H - clr) * 0.5, dz), top)
	kit.box(Vector3(dw - 0.1, clr - 0.35, 0.03), Vector3(0, 0.35 + (clr - 0.35) * 0.5, dz - dd * 0.5 + 0.04), steel)  # modesty panel
	for x in [-dw * 0.5 + 0.05, dw * 0.5 - 0.05]:
		kit.box(Vector3(0.05, clr, dd - 0.06), Vector3(x, clr * 0.5, dz), steel)  # side panels
	# drawer pedestal on one side
	var px := dw * 0.5 - 0.3
	kit.box(Vector3(0.45, clr - 0.05, dd - 0.15), Vector3(px, (clr - 0.05) * 0.5, dz - 0.03), steel)
	for i in 3:
		var y := 0.18 + i * 0.27
		kit.box(Vector3(0.4, 0.22, 0.02), Vector3(px, y, dz + dd * 0.5 - 0.08), MeshKit.mat("map_metal_panel"))
		kit.box(Vector3(0.14, 0.025, 0.03), Vector3(px, y + 0.06, dz + dd * 0.5 - 0.06), MeshKit.flat(Color(0.6, 0.6, 0.62), 0.3, 0.9))
	# monitor, keyboard, papers, mug, phone
	var mx := rng.randf_range(-0.3, 0.1)
	var case_m := MeshKit.flat(Color(0.75, 0.73, 0.66), 0.6)
	kit.box(Vector3(0.45, 0.38, 0.4), Vector3(mx, H + 0.25, dz - 0.15), case_m)  # old CRT body
	kit.box(Vector3(0.36, 0.28, 0.02), Vector3(mx, H + 0.27, dz + 0.06), MeshKit.flat(Color(0.03, 0.05, 0.05), 0.15, 0.3))
	kit.box(Vector3(0.2, 0.06, 0.2), Vector3(mx, H + 0.03, dz - 0.15), case_m)
	kit.box(Vector3(0.45, 0.03, 0.16), Vector3(mx, H + 0.015, dz + 0.3), case_m, Vector3(0, rng.randf_range(-0.15, 0.15), 0))
	var paper := MeshKit.flat(Color(0.85, 0.84, 0.78), 0.95)
	for i in rng.randi_range(2, 4):
		kit.box(Vector3(0.21, 0.004 + 0.002 * i, 0.3), Vector3(rng.randf_range(0.1, dw * 0.4), H + 0.003 * (i + 1), dz + rng.randf_range(-0.2, 0.25)), paper, Vector3(0, rng.randf_range(-0.6, 0.6), 0))
	kit.cyl(0.04, 0.04, 0.1, Vector3(-dw * 0.4, H + 0.05, dz + 0.25), MeshKit.flat(Color(0.7, 0.15, 0.1), 0.5))
	kit.box(Vector3(0.18, 0.06, 0.2), Vector3(-dw * 0.35, H + 0.03, dz - 0.25), MeshKit.flat(Color(0.12, 0.12, 0.12), 0.5))
	# office chair pushed out in front of the desk (low enough to crawl past)
	var cx := rng.randf_range(-0.35, 0.0)
	var cz := dz + dd * 0.5 + 0.35
	var crot := rng.randf_range(-0.6, 0.6)
	var cb := Basis(Vector3.UP, crot)
	var cf := MeshKit.mat("map_fabric")
	kit.box(Vector3(0.48, 0.08, 0.46), Vector3(cx, 0.48, cz), cf, Vector3(0, crot, 0))
	kit.box(Vector3(0.46, 0.5, 0.07), Vector3(cx, 0.82, cz) + cb * Vector3(0, 0, 0.24), cf, Vector3(0.12, crot, 0))
	kit.cyl(0.03, 0.03, 0.4, Vector3(cx, 0.24, cz), steel)
	for k in 5:
		var a := crot + TAU * float(k) / 5.0
		kit.box(Vector3(0.3, 0.03, 0.04), Vector3(cx, 0.05, cz) + Basis(Vector3.UP, a) * Vector3(0.15, 0, 0), steel, Vector3(0, a, 0))
	kit.origin = o


static func cabinets(kit: MeshKit, size: Vector3, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var body := MeshKit.tinted("map_steel_dark", Color(0.85, 0.9, 0.85))
	var front := MeshKit.mat("map_metal_panel")
	var handle := MeshKit.flat(Color(0.62, 0.62, 0.64), 0.3, 0.9)
	var label := MeshKit.flat(Color(0.86, 0.84, 0.74), 0.9)
	var nx := maxi(1, int(round(size.x / 0.95)))
	var nz := maxi(1, int(round(size.z / 0.95)))
	var cw := size.x / nx
	var cd := size.z / nz
	for ix in nx:
		for iz in nz:
			var x := -size.x * 0.5 + cw * (ix + 0.5)
			var z := -size.z * 0.5 + cd * (iz + 0.5)
			var h := size.y if (ix + iz) % 2 == 0 else size.y * rng.randf_range(0.82, 0.95)
			kit.box(Vector3(cw - 0.06, h, cd - 0.06), Vector3(x, h * 0.5, z), body)
			var face := -1.0 if iz == 0 else 1.0  # drawers face outward
			var drawers := 4 if h > 1.6 else 3
			var dh := (h - 0.12) / drawers
			for d in drawers:
				var y := 0.08 + dh * (d + 0.5)
				var pull := 0.0
				if rng.randf() < 0.12:
					pull = rng.randf_range(0.1, 0.25)  # a drawer left half open
				var fz := z + face * ((cd - 0.06) * 0.5 + 0.012 + pull * 0.5)
				kit.box(Vector3(cw - 0.14, dh - 0.05, 0.025 + pull), Vector3(x, y, fz), front)
				kit.box(Vector3(cw * 0.35, 0.03, 0.04), Vector3(x, y + dh * 0.15, z + face * ((cd - 0.06) * 0.5 + 0.035 + pull)), handle)
				kit.box(Vector3(0.12, 0.05, 0.005), Vector3(x, y + dh * 0.3, z + face * ((cd - 0.06) * 0.5 + 0.028 + pull)), label)
	# a box or binders on top of the low ones
	kit.box_uv(Vector3(0.4, 0.28, 0.32), Vector3(-size.x * 0.25, size.y * 0.82 + 0.14, 0), MeshKit.mat("map_cardboard"), Vector3(0, 0.3, 0))


static func box_stack(kit: MeshKit, size: Vector3, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var card := MeshKit.mat("map_cardboard")
	var nx := maxi(1, int(round(size.x / 0.8)))
	var nz := maxi(1, int(round(size.z / 0.8)))
	var cw := size.x / nx
	var cd := size.z / nz
	for ix in nx:
		for iz in nz:
			var edge := ix == 0 or iz == 0 or ix == nx - 1 or iz == nz - 1
			var target := size.y if not edge or rng.randf() < 0.6 else size.y * rng.randf_range(0.55, 0.85)
			var y := 0.0
			while y < target - 0.15:
				var bh := minf(rng.randf_range(0.35, 0.6), target - y)
				var shrink := rng.randf_range(0.04, 0.16)
				var sz := Vector3(cw - shrink, bh - 0.01, cd - shrink)
				var p := Vector3(-size.x * 0.5 + cw * (ix + 0.5) + rng.randf_range(-0.04, 0.04), y + bh * 0.5, -size.z * 0.5 + cd * (iz + 0.5) + rng.randf_range(-0.04, 0.04))
				kit.box_uv(sz, p, card, Vector3(0, rng.randf_range(-0.12, 0.12), 0))
				y += bh


static func crate_stack(kit: MeshKit, size: Vector3, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var crate := MeshKit.mat("map_crate")
	var nx := maxi(1, int(round(size.x / 1.0)))
	var nz := maxi(1, int(round(size.z / 1.0)))
	var cw := size.x / nx
	var cd := size.z / nz
	for ix in nx:
		for iz in nz:
			var y := 0.0
			var layers := 2 if rng.randf() < 0.8 else 1
			for l in layers:
				var top := size.y if l == layers - 1 else size.y * rng.randf_range(0.45, 0.55)
				if layers == 1:
					top = size.y * rng.randf_range(0.5, 1.0)
				var ch := top - y
				var sh := rng.randf_range(0.04, 0.1) + 0.06 * l
				kit.box_uv(Vector3(cw - sh, ch - 0.02, cd - sh), Vector3(-size.x * 0.5 + cw * (ix + 0.5), y + ch * 0.5, -size.z * 0.5 + cd * (iz + 0.5)), crate, Vector3(0, rng.randf_range(-0.08, 0.08), 0))
				y = top


static func pallet_stack(kit: MeshKit, size: Vector3, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var wood := MeshKit.mat("door_plank")
	var card := MeshKit.mat("map_cardboard")
	var wrap := MeshKit.flat(Color(0.5, 0.53, 0.56, 1.0), 0.35, 0.0)  # dusty shrink-wrap bands
	var pw := size.x - 0.12
	var pd := size.z - 0.12
	# pallet: bottom boards, blocks, top slats
	for z in [-pd * 0.45, 0.0, pd * 0.45]:
		kit.box(Vector3(pw, 0.03, 0.14), Vector3(0, 0.015, z), wood)
		for x in [-pw * 0.45, 0.0, pw * 0.45]:
			kit.box(Vector3(0.14, 0.09, 0.14), Vector3(x, 0.075, z), wood)
	var ns := int(pd / 0.16)
	for i in ns:
		kit.box(Vector3(pw, 0.025, 0.11), Vector3(0, 0.135, -pd * 0.5 + 0.08 + i * (pd - 0.16) / maxf(1.0, ns - 1)), wood)
	# shrink-wrapped load of boxes on top (wrap is a thin shell around the boxes)
	var y := 0.15
	var lh := size.y - y
	var nx := 2
	var nz := 2
	for l in 3:
		var bh := lh / 3.0
		for ix in nx:
			for iz in nz:
				kit.box_uv(Vector3(pw / nx - 0.04, bh - 0.02, pd / nz - 0.04), Vector3(-pw * 0.25 + pw * 0.5 * ix, y + bh * (l + 0.5), -pd * 0.25 + pd * 0.5 * iz), card)
	for k in 5:  # wrap bands
		var wy := y + lh * (0.1 + 0.2 * k)
		kit.box(Vector3(pw + 0.02, 0.18, pd + 0.02), Vector3(0, wy, 0), wrap)
	if rng.randf() < 0.6:  # torn wrap hanging off one corner
		kit.box(Vector3(0.3, 0.5, 0.01), Vector3(pw * 0.5 - 0.1, y + lh * 0.4, pd * 0.5 + 0.02), wrap, Vector3(0, 0, 0.3))


static func luggage_pile(kit: MeshKit, size: Vector3, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var steel := MeshKit.mat("map_steel_dark")
	# lost-luggage trolley base
	kit.box(Vector3(size.x - 0.2, 0.06, size.z - 0.2), Vector3(0, 0.2, 0), MeshKit.mat("map_metal_panel"))
	for x in [-size.x * 0.5 + 0.2, size.x * 0.5 - 0.2]:
		for z in [-size.z * 0.5 + 0.2, size.z * 0.5 - 0.2]:
			kit.cyl(0.08, 0.08, 0.06, Vector3(x, 0.08, z), MeshKit.flat(Color(0.04, 0.04, 0.04), 0.9), Vector3(PI * 0.5, 0, 0))
			kit.box(Vector3(0.04, size.y - 0.2, 0.04), Vector3(x, 0.2 + (size.y - 0.2) * 0.5, z), steel)
	for z in [-size.z * 0.5 + 0.2, size.z * 0.5 - 0.2]:
		for y in [0.9, size.y - 0.05]:
			kit.box(Vector3(size.x - 0.4, 0.04, 0.04), Vector3(0, y, z), steel)
	var y := 0.23
	while y < size.y - 0.3:
		var layer_h := 0.0
		var x := -size.x * 0.5 + 0.25
		while x < size.x * 0.5 - 0.45:
			var upright := rng.randf() < 0.4
			var sz := Vector3(rng.randf_range(0.35, 0.6), rng.randf_range(0.5, 0.7), rng.randf_range(0.22, 0.3)) if upright \
					else Vector3(rng.randf_range(0.45, 0.75), rng.randf_range(0.22, 0.3), rng.randf_range(0.45, 0.65))
			sz.z = minf(sz.z, size.z - 0.5)
			var col: Color = SUITCASE_COLORS[rng.randi() % SUITCASE_COLORS.size()]
			_suitcase(kit, sz, Vector3(x + sz.x * 0.5, y + sz.y * 0.5, rng.randf_range(-0.2, 0.2)), rng.randf_range(-0.15, 0.15), col)
			layer_h = maxf(layer_h, sz.y)
			x += sz.x + 0.06
		y += layer_h + 0.01
	# LOST LUGGAGE sign plate on the rail
	kit.box_uv(Vector3(0.7, 0.2, 0.02), Vector3(0, size.y - 0.18, size.z * 0.5 - 0.17), MeshKit.mat("map_sign_board"))


## Raised baggage conveyor / sorting platform (crawl-under: deck from `clr` to size.y). Steel legs,
## yellow side channels, rubber belt lanes with roller seams, guard rails, a few bags riding on it.
static func conveyor(kit: MeshKit, size: Vector3, clr: float, seed_v: int, belt: BeltMotion = null) -> void:
	var ld := _orient(kit, size)
	var L := ld.x
	var D := ld.y
	var H := size.y
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var steel := MeshKit.mat("map_steel_dark")
	var yellow := MeshKit.mat("map_steel_yellow")
	var panel := MeshKit.mat("map_metal_panel")
	var rubber := MeshKit.flat(Color(0.06, 0.06, 0.065), 0.85)
	var t := maxf(0.08, H - clr)
	# legs on a ~2.4 m grid with foot plates (nothing low in between: you crawl through)
	var nx := maxi(2, int(ceil(L / 2.4)) + 1)
	var nz := maxi(2, int(ceil(D / 2.4)) + 1)
	for i in nx:
		for j in nz:
			var x := -L * 0.5 + 0.3 + (L - 0.6) * float(i) / float(nx - 1)
			var z := -D * 0.5 + 0.3 + (D - 0.6) * float(j) / float(nz - 1)
			kit.box(Vector3(0.12, clr, 0.12), Vector3(x, clr * 0.5, z), steel)
			kit.box(Vector3(0.3, 0.03, 0.3), Vector3(x, 0.015, z), steel)
			kit.box(Vector3(0.2, 0.08, 0.2), Vector3(x, clr - 0.04, z), yellow)  # leg head
	# deck: panel underside, yellow side channels, belt lanes along L
	kit.box(Vector3(L, t * 0.45, D), Vector3(0, clr + t * 0.225, 0), panel)
	for sgn in [-1.0, 1.0]:
		kit.box(Vector3(L, t, 0.12), Vector3(0, clr + t * 0.5, sgn * (D * 0.5 - 0.06)), yellow)
		kit.box(Vector3(0.12, t, D), Vector3(sgn * (L * 0.5 - 0.06), clr + t * 0.5, 0), yellow)
	var lanes := maxi(1, int(round((D - 0.3) / 1.3)))
	var lw := (D - 0.3) / float(lanes)
	for k in lanes:
		var z := -D * 0.5 + 0.15 + lw * (float(k) + 0.5)
		kit.box(Vector3(L - 0.3, 0.04, lw - 0.12), Vector3(0, H - 0.02, z), rubber)
		if k > 0:
			kit.box(Vector3(L - 0.3, 0.06, 0.06), Vector3(0, H - 0.01, z - lw * 0.5), steel)  # lane divider
	if belt:
		belt.run_length = L - 0.4
		belt.seams(0.8, Vector3(0.03, 0.045, D - 0.3), H - 0.015, steel)  # moving roller seams
	else:
		var nr := int(L / 0.8)
		for r in nr:
			var x := -L * 0.5 + 0.4 + float(r) * 0.8
			kit.box(Vector3(0.03, 0.045, D - 0.3), Vector3(x, H - 0.015, 0), steel)  # roller seams
	# guard rails along the long edges
	for sgn in [-1.0, 1.0]:
		var zr: float = sgn * (D * 0.5 - 0.06)
		kit.box(Vector3(L, 0.05, 0.05), Vector3(0, H + 0.32, zr), yellow)
		var np := maxi(2, int(L / 2.0) + 1)
		for i in np:
			kit.box(Vector3(0.05, 0.32, 0.05), Vector3(-L * 0.5 + 0.1 + (L - 0.2) * float(i) / float(np - 1), H + 0.16, zr), yellow)
	# a few bags riding the belt
	var colors := [Color(0.12, 0.13, 0.16), Color(0.35, 0.08, 0.07), Color(0.1, 0.2, 0.32), Color(0.28, 0.27, 0.24)]
	var nb := 2 + int(L * D / 40.0)
	for b in nb:
		var bs := Vector3(rng.randf_range(0.5, 0.75), rng.randf_range(0.22, 0.3), rng.randf_range(0.35, 0.48))
		var bp := Vector3(rng.randf_range(-L * 0.5 + 0.6, L * 0.5 - 0.6), H + bs.y * 0.5, -D * 0.5 + 0.15 + lw * (float(rng.randi() % lanes) + 0.5))
		var bag := MeshKit.tinted("map_fabric", colors[rng.randi() % colors.size()])
		var bag_rot := rng.randf_range(-0.4, 0.4)
		if belt:
			belt.bag(bs, bp.x, H, bp.z, bag_rot, bag, steel)
			continue
		kit.box(bs, bp, bag, Vector3(0, bag_rot, 0))
		kit.box(Vector3(0.16, 0.05, 0.03), bp + Vector3(0, bs.y * 0.5 + 0.025, 0), steel)  # handle
