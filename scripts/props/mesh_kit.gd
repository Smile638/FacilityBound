class_name MeshKit
extends RefCounted
## Small helper the map props use to build their detail geometry: primitive pieces (boxes,
## cylinders, prisms...) are merged into ONE ArrayMesh with one surface per material, so a wall
## with trims and pilasters or a desk with drawers stays a single MeshInstance3D.

var _surf: Dictionary = {}  # Material -> [verts, normals, tangents, uvs, indices]
var _order: Array[Material] = []
## Applied to every piece added (builders use it to rotate a layout by quarter turns).
var origin := Transform3D.IDENTITY


func add(mesh: PrimitiveMesh, xf: Transform3D, mat: Material) -> void:
	var arr := mesh.get_mesh_arrays()
	xf = origin * xf
	if not _surf.has(mat):
		_surf[mat] = [PackedVector3Array(), PackedVector3Array(), PackedFloat32Array(), PackedVector2Array(), PackedInt32Array()]
		_order.append(mat)
	var s: Array = _surf[mat]
	var base: int = (s[0] as PackedVector3Array).size()
	var basis := xf.basis
	var nb := basis.inverse().transposed()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var t: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for i in v.size():
		s[0].append(xf * v[i])
		s[1].append((nb * n[i]).normalized())
		if t.size() >= (i + 1) * 4:
			var tv := (basis * Vector3(t[i * 4], t[i * 4 + 1], t[i * 4 + 2])).normalized()
			s[2].append_array(PackedFloat32Array([tv.x, tv.y, tv.z, t[i * 4 + 3]]))
		else:
			s[2].append_array(PackedFloat32Array([1, 0, 0, 1]))
		s[3].append(uv[i] if i < uv.size() else Vector2.ZERO)
	if idx.is_empty():
		for i in v.size():
			s[4].append(base + i)
	else:
		for i in idx:
			s[4].append(base + i)


## Box of `size` centred at `pos` (local), optional Euler rotation.
func box(size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	add(bm, Transform3D(Basis.from_euler(rot), pos), mat)


## Vertical cylinder (rotate with `rot` for horizontal ones).
## Box whose six faces each map the full 0..1 texture (crates, boxes, sign boards), unlike
## BoxMesh's 3x2 atlas. `uv_scale` repeats the texture per face.
func box_uv(size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO, uv_scale := Vector2.ONE) -> void:
	if not _surf.has(mat):
		_surf[mat] = [PackedVector3Array(), PackedVector3Array(), PackedFloat32Array(), PackedVector2Array(), PackedInt32Array()]
		_order.append(mat)
	var s: Array = _surf[mat]
	var xf := origin * Transform3D(Basis.from_euler(rot), pos)
	var hs := size * 0.5
	# normal, tangent (u direction), bitangent (v down)
	var faces := [
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, -1, 0)],
		[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, -1, 0)],
		[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, -1, 0)],
		[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)],
		[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
		[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var base: int = (s[0] as PackedVector3Array).size()
		var c := n * hs
		var eu := u * hs
		var ev := v * hs
		var corners := [c - eu - ev, c + eu - ev, c + eu + ev, c - eu + ev]
		var uvs := [Vector2(0, 0), Vector2(uv_scale.x, 0), Vector2(uv_scale.x, uv_scale.y), Vector2(0, uv_scale.y)]
		var wn := (xf.basis * n).normalized()
		var wt := (xf.basis * u).normalized()
		for k in 4:
			s[0].append(xf * (corners[k] as Vector3))
			s[1].append(wn)
			s[2].append_array(PackedFloat32Array([wt.x, wt.y, wt.z, 1.0]))
			s[3].append(uvs[k])
		# winding: Godot front faces are clockwise
		var tri := [0, 2, 1, 0, 3, 2] if n.cross(u).dot(v) > 0.0 else [0, 1, 2, 0, 2, 3]
		for k in tri:
			s[4].append(base + k)


func cyl(radius_top: float, radius_bottom: float, height: float, pos: Vector3, mat: Material, rot := Vector3.ZERO, segments := 12) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = radius_top
	cm.bottom_radius = radius_bottom
	cm.height = height
	cm.radial_segments = segments
	cm.rings = 1
	add(cm, Transform3D(Basis.from_euler(rot), pos), mat)


func sphere(radius: float, pos: Vector3, mat: Material, scale := Vector3.ONE) -> void:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 12
	sm.rings = 6
	add(sm, Transform3D(Basis.from_scale(scale), pos), mat)


func is_empty() -> bool:
	return _order.is_empty()


func commit() -> ArrayMesh:
	var am := ArrayMesh.new()
	for mat in _order:
		var s: Array = _surf[mat]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = s[0]
		arrays[Mesh.ARRAY_NORMAL] = s[1]
		arrays[Mesh.ARRAY_TANGENT] = s[2]
		arrays[Mesh.ARRAY_TEX_UV] = s[3]
		arrays[Mesh.ARRAY_INDEX] = s[4]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		am.surface_set_material(am.get_surface_count() - 1, mat)
	return am


## Shared map materials (res://art/materials/map_*.tres), cached.
static var _mats: Dictionary = {}


static func mat(name: String) -> Material:
	if not _mats.has(name):
		_mats[name] = load("res://art/materials/%s.tres" % name)
	return _mats[name]


## Tinted copy of a shared material (cached per tint), e.g. darker lower wall band.
static func tinted(name: String, tint: Color) -> Material:
	var key := "%s#%s" % [name, tint.to_html()]
	if not _mats.has(key):
		var m := (mat(name) as StandardMaterial3D).duplicate() as StandardMaterial3D
		m.albedo_color = tint
		_mats[key] = m
	return _mats[key]


## Plain colour material (small parts: rubber, glass, screens), cached.
static func flat(col: Color, rough := 0.7, metal := 0.0, emit := 0.0) -> Material:
	var key := "flat#%s#%s#%s#%s" % [col.to_html(), rough, metal, emit]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		m.metallic = metal
		if emit > 0.0:
			m.emission_enabled = true
			m.emission = col
			m.emission_energy_multiplier = emit
		_mats[key] = m
	return _mats[key]
