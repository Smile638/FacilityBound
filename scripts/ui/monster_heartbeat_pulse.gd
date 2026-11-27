class_name MonsterHeartbeatPulse
extends Node3D
## Blood Moon, monster view only: a crisp through-wall heartbeat dot pinned at a beat-stamped
## world position. Never live-follows the survivor. Hidden in regular play and in survivor view.

var _core: MeshInstance3D
var _halo: MeshInstance3D
var _core_mat: StandardMaterial3D
var _halo_mat: StandardMaterial3D
var born := 0.0
var fade := 3.2


func _ready() -> void:
	_core_mat = _make_mat(Color(1.0, 0.12, 0.1, 0.95), Color(1.0, 0.18, 0.12), 3.2)
	_halo_mat = _make_mat(Color(0.85, 0.05, 0.08, 0.35), Color(0.7, 0.04, 0.06), 1.4)
	_core = _make_sphere(0.22, _core_mat)
	_halo = _make_sphere(0.48, _halo_mat)
	add_child(_halo)
	add_child(_core)


func _make_mat(albedo: Color, emit: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true  # visible through walls to the monster
	m.albedo_color = albedo
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = energy
	m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	return m


func _make_sphere(radius: float, mat: StandardMaterial3D) -> MeshInstance3D:
	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 2.0
	sph.radial_segments = 12
	sph.rings = 8
	var mi := MeshInstance3D.new()
	mi.mesh = sph
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func setup(p_born: float, p_fade: float) -> void:
	born = p_born
	fade = p_fade


func refresh(now: float, hunter_view: bool) -> bool:
	var age := now - born
	if age >= fade:
		visible = false
		return false
	visible = hunter_view
	if not hunter_view:
		return true
	var u := clampf(age / maxf(0.05, fade), 0.0, 1.0)
	# Sharp at the beat, then a slow fade — position stays pinned (caller never moves us).
	var a := (1.0 - u) * (1.0 - u)
	_core_mat.albedo_color.a = 0.95 * a
	_halo_mat.albedo_color.a = 0.35 * a
	# Tiny attack bloom on the beat itself, then settle. Never grows into a smear.
	var bloom := 1.0 + 0.35 * exp(-age * 8.0)
	_core.scale = Vector3.ONE * bloom
	_halo.scale = Vector3.ONE * bloom
	return true
