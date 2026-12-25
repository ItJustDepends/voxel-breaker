class_name TitleDioramaView
extends Node3D

## Milestone 23F: Title Screen Animated Stadium Backdrop Diorama.
## Visible ONLY while sim.phase == VoxelTypes.GamePhase.TITLE (hides immediately during play).
## Grounded on local y=0 (APRON_GROUND_Y), shadow-off, zero runtime allocs, zero leaks:
## - Articulated voxel Leaning Batter casually resting on an oversized gold-ringed Slugger bat
## - Physical riveted 3D stadium marquee archway with pulsing warm bulbs
## - Twin gently waving Navy & Gold voxel pennants on grounded flagpoles
## - Subtle sweeping warm stadium floodlight cones + 24 drifting golden ambient dust motes.

const MOTE_COUNT: int = 24
const PENNANT_SEGS: int = 4

var _built: bool = false
var _time: float = 0.0
var _batter_root: Node3D = null
var _torso_pivot: Node3D = null
var _head_pivot: Node3D = null
var _lean_arm_pivot: Node3D = null
var _pennant_segs: Array[Array] = []
var _flood_cones: Array[Node3D] = []
var _bulb_mats: Array[StandardMaterial3D] = []
var _motes: Array[Node3D] = []
var _mote_base: PackedVector3Array = PackedVector3Array()
var _mote_phase: PackedFloat32Array = PackedFloat32Array()


func _ready() -> void:
	_ensure_built()


func is_diorama_visible() -> bool:
	return visible


func get_batter_world_pos() -> Vector3:
	_ensure_built()
	return _batter_root.global_position if _batter_root != null else global_position


func get_pennant_count() -> int:
	_ensure_built()
	return _pennant_segs.size()


func get_mote_count() -> int:
	_ensure_built()
	return _motes.size()


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_pennant_segs.clear()
	_flood_cones.clear()
	_bulb_mats.clear()
	_motes.clear()
	_mote_base.clear()
	_mote_phase.clear()

	var mats: Dictionary = _create_materials()
	_build_leaning_batter(mats)
	_build_stadium_marquee_sign(mats)
	_build_waving_pennants(mats)
	_build_floodlight_cones(mats)
	_build_ambient_motes(mats)


func _create_materials() -> Dictionary:
	for i: int in range(2):
		_bulb_mats.append(_glow_mat(Color(1.0, 0.88, 0.48), 2.2 if i == 0 else 1.5))
	var cone_mat := StandardMaterial3D.new()
	cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cone_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	cone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cone_mat.albedo_color = Color(1.0, 0.92, 0.66, 0.085)
	return {
		"navy": _matte_mat(Color(0.12, 0.19, 0.34), 0.78),
		"cream": _matte_mat(Color(0.94, 0.91, 0.84), 0.76),
		"gold": _metal_mat(Color(0.96, 0.76, 0.20), 0.82, 0.28),
		"skin": _matte_mat(Color(0.88, 0.70, 0.56), 0.80),
		"glove": _matte_mat(Color(0.18, 0.20, 0.24), 0.72),
		"cleat": _matte_mat(Color(0.14, 0.15, 0.18), 0.82),
		"pack": _matte_mat(Color(0.36, 0.26, 0.18), 0.86),
		"wood": _matte_mat(Color(0.76, 0.56, 0.32), 0.58),
		"steel": _metal_mat(Color(0.34, 0.40, 0.48), 0.80, 0.38),
		"rivet": _metal_mat(Color(0.68, 0.74, 0.82), 0.86, 0.26),
		"sign_bg": _matte_mat(Color(0.10, 0.15, 0.26), 0.84),
		"mote": _glow_mat(Color(1.0, 0.90, 0.54), 1.9),
		"cone": cone_mat,
	}


func _build_leaning_batter(mats: Dictionary) -> void:
	# Framed cleanly in the right 45% of Title Camera (0, 14.5, 19.5) -> (0, 7, -24)
	_batter_root = _subnode(self, "LeaningBatter")
	_batter_root.position = Vector3(7.6, 0.0, -4.2)
	_batter_root.rotation.y = deg_to_rad(-28.0)

	# Grounded concrete/wood dugout deck slab under cleats (y = 0.0..0.34)
	_box(_batter_root, Vector3(0.0, 0.17, 0.0), Vector3(3.4, 0.34, 2.8), mats["steel"])
	_box(_batter_root, Vector3(0.0, 0.36, 0.0), Vector3(3.1, 0.06, 2.5), mats["gold"])

	# Legs & cleats (relaxed crossed-ankle casual lean stance)
	var base_y: float = 0.39
	_box(_batter_root, Vector3(-0.34, base_y + 0.16, 0.05), Vector3(0.38, 0.32, 0.56), mats["cleat"])
	_box(_batter_root, Vector3(0.34, base_y + 0.16, -0.10), Vector3(0.38, 0.32, 0.56), mats["cleat"])
	_box(_batter_root, Vector3(-0.32, base_y + 0.82, 0.02), Vector3(0.38, 1.05, 0.40), mats["cream"])
	var leg_r := _box(_batter_root, Vector3(0.30, base_y + 0.80, -0.06), Vector3(0.38, 1.05, 0.40), mats["cream"])
	leg_r.rotation.z = deg_to_rad(-8.0)
	_box(_batter_root, Vector3(0.0, base_y + 1.38, 0.0), Vector3(1.04, 0.22, 0.54), mats["navy"])
	_box(_batter_root, Vector3(0.0, base_y + 1.38, 0.28), Vector3(0.30, 0.18, 0.08), mats["gold"])

	# Articulated torso leaning slightly toward the planted bat on +X
	_torso_pivot = _subnode(_batter_root, "TorsoPivot")
	_torso_pivot.position = Vector3(0.0, base_y + 1.48, 0.0)
	_torso_pivot.rotation.z = deg_to_rad(-6.5)
	_box(_torso_pivot, Vector3(0.0, 0.62, 0.0), Vector3(1.16, 1.24, 0.62), mats["navy"])
	_box(_torso_pivot, Vector3(0.0, 0.66, 0.32), Vector3(0.24, 1.12, 0.06), mats["gold"])
	_box(_torso_pivot, Vector3(-0.32, 0.72, 0.32), Vector3(0.14, 0.48, 0.06), mats["cream"])
	_box(_torso_pivot, Vector3(0.0, 0.62, -0.44), Vector3(0.76, 0.86, 0.34), mats["pack"])
	_box(_torso_pivot, Vector3(0.0, 0.74, -0.62), Vector3(0.56, 0.24, 0.08), mats["gold"])

	# Left arm resting casually on hip
	var arm_l := _box(_torso_pivot, Vector3(-0.74, 0.66, 0.06), Vector3(0.34, 0.92, 0.36), mats["navy"])
	arm_l.rotation.z = deg_to_rad(14.0)
	_box(_torso_pivot, Vector3(-0.72, 0.14, 0.16), Vector3(0.30, 0.28, 0.32), mats["glove"])

	# Right arm leaning onto the pommel of the oversized gold-ringed Slugger bat
	_lean_arm_pivot = _subnode(_torso_pivot, "LeanArmPivot")
	_lean_arm_pivot.position = Vector3(0.68, 1.06, 0.08)
	var arm_r := _box(_lean_arm_pivot, Vector3(0.26, -0.34, 0.14), Vector3(0.34, 0.92, 0.36), mats["navy"])
	arm_r.rotation = Vector3(deg_to_rad(-16.0), 0.0, deg_to_rad(-28.0))
	_box(_lean_arm_pivot, Vector3(0.46, -0.78, 0.26), Vector3(0.32, 0.28, 0.34), mats["glove"])

	# Articulated Head + Peaked Slugger Cap
	_head_pivot = _subnode(_torso_pivot, "HeadPivot")
	_head_pivot.position = Vector3(0.0, 1.32, 0.02)
	_box(_head_pivot, Vector3(0.0, 0.36, 0.0), Vector3(0.78, 0.72, 0.74), mats["skin"])
	_box(_head_pivot, Vector3(0.0, 0.74, 0.0), Vector3(0.86, 0.34, 0.82), mats["navy"])
	_box(_head_pivot, Vector3(0.0, 0.62, 0.50), Vector3(0.84, 0.12, 0.42), mats["gold"])
	_box(_head_pivot, Vector3(0.0, 0.78, 0.42), Vector3(0.28, 0.18, 0.06), mats["gold"])

	# Oversized Gold-Ringed Voxel Slugger Bat planted diagonally on deck
	var bat := _subnode(_batter_root, "SluggerBat")
	bat.position = Vector3(1.18, base_y + 1.02, 0.36)
	bat.rotation = Vector3(deg_to_rad(-10.0), 0.0, deg_to_rad(14.0))
	_box(bat, Vector3(0.0, -0.58, 0.0), Vector3(0.44, 1.15, 0.44), mats["wood"])
	_box(bat, Vector3(0.0, -0.82, 0.0), Vector3(0.50, 0.16, 0.50), mats["gold"])
	_box(bat, Vector3(0.0, -0.22, 0.0), Vector3(0.50, 0.14, 0.50), mats["gold"])
	_box(bat, Vector3(0.0, 0.42, 0.0), Vector3(0.24, 0.96, 0.24), mats["navy"])
	_box(bat, Vector3(0.0, 0.92, 0.0), Vector3(0.36, 0.16, 0.36), mats["gold"])


func _build_stadium_marquee_sign(mats: Dictionary) -> void:
	var sign_root := _subnode(self, "StadiumMarqueeSign")
	sign_root.position = Vector3(12.2, 0.0, -8.4)
	sign_root.rotation.y = deg_to_rad(-22.0)

	# Grounded steel girders
	_box(sign_root, Vector3(-2.6, 3.1, 0.0), Vector3(0.42, 6.2, 0.42), mats["steel"])
	_box(sign_root, Vector3(2.6, 3.1, 0.0), Vector3(0.42, 6.2, 0.42), mats["steel"])
	# Riveted scoreboard sign plate
	_box(sign_root, Vector3(0.0, 5.2, 0.0), Vector3(6.0, 2.2, 0.54), mats["steel"])
	_box(sign_root, Vector3(0.0, 5.2, 0.28), Vector3(5.4, 1.65, 0.10), mats["sign_bg"])
	_box(sign_root, Vector3(0.0, 5.55, 0.35), Vector3(4.2, 0.26, 0.08), mats["gold"])
	_box(sign_root, Vector3(0.0, 4.90, 0.35), Vector3(3.4, 0.20, 0.08), mats["cream"])

	# Rivets + alternating warm marquee bulbs across top & bottom rails
	for i: int in range(7):
		var bx: float = -2.4 + float(i) * 0.80
		var bmat: StandardMaterial3D = _bulb_mats[i % 2]
		_box(sign_root, Vector3(bx, 6.18, 0.32), Vector3(0.20, 0.20, 0.20), bmat)
		_box(sign_root, Vector3(bx, 4.22, 0.32), Vector3(0.20, 0.20, 0.20), _bulb_mats[(i + 1) % 2])
		_box(sign_root, Vector3(bx, 5.2, 0.30), Vector3(0.10, 0.10, 0.10), mats["rivet"])


func _build_waving_pennants(mats: Dictionary) -> void:
	var pole_positions: Array[Vector3] = [Vector3(9.4, 0.0, -7.2), Vector3(14.8, 0.0, -9.8)]
	for p_i: int in range(pole_positions.size()):
		var pole := _subnode(self, "PennantPole_%d" % p_i)
		pole.position = pole_positions[p_i]
		_box(pole, Vector3(0.0, 3.6, 0.0), Vector3(0.20, 7.2, 0.20), mats["steel"])
		_box(pole, Vector3(0.0, 7.32, 0.0), Vector3(0.38, 0.38, 0.38), mats["gold"])
		var segs: Array = []
		var parent_seg: Node3D = pole
		for s_i: int in range(PENNANT_SEGS):
			var piv := _subnode(parent_seg, "Seg_%d" % s_i)
			piv.position = Vector3(0.12 if s_i == 0 else 0.72, 6.65 if s_i == 0 else 0.0, 0.0)
			var h: float = maxf(0.28, 1.08 - float(s_i) * 0.24)
			var col_mat: Material = mats["gold"] if ((p_i + s_i) % 2 == 0) else mats["navy"]
			_box(piv, Vector3(0.36, 0.0, 0.0), Vector3(0.72, h, 0.10), col_mat)
			segs.append(piv)
			parent_seg = piv
		_pennant_segs.append(segs)


func _build_floodlight_cones(mats: Dictionary) -> void:
	var origins: Array[Vector3] = [Vector3(14.0, 11.5, -10.5), Vector3(5.2, 11.2, -9.5)]
	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.45
	cone_mesh.bottom_radius = 4.6
	cone_mesh.height = 14.0
	cone_mesh.radial_segments = 8
	for i: int in range(origins.size()):
		var piv := _subnode(self, "FloodCone_%d" % i)
		piv.position = origins[i]
		var mi := MeshInstance3D.new()
		mi.mesh = cone_mesh
		mi.material_override = mats["cone"]
		mi.position = Vector3(0.0, -7.0, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piv.add_child(mi)
		piv.rotation = Vector3(deg_to_rad(14.0), 0.0, deg_to_rad(-16.0 if i == 0 else 12.0))
		_flood_cones.append(piv)


func _build_ambient_motes(mats: Dictionary) -> void:
	var mote_box := BoxMesh.new()
	mote_box.size = Vector3(0.12, 0.12, 0.12)
	for i: int in range(MOTE_COUNT):
		var t: float = float(i) / float(MOTE_COUNT)
		var bp := Vector3(
			3.2 + fposmod(float(i) * 2.73, 12.0),
			1.2 + fposmod(float(i) * 1.91, 8.6),
			-11.5 + fposmod(float(i) * 3.17, 9.5)
		)
		var mi := MeshInstance3D.new()
		mi.name = "TitleMote_%d" % i
		mi.mesh = mote_box
		mi.material_override = mats["mote"]
		mi.position = bp
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_motes.append(mi)
		_mote_base.append(bp)
		_mote_phase.append(t * TAU)


func sync_for_phase(phase: int, dt: float, reduced_motion: bool = false) -> void:
	_ensure_built()
	var is_title: bool = (phase == VoxelTypes.GamePhase.TITLE)
	if visible != is_title:
		visible = is_title
	if not is_title:
		return

	var step_dt: float = clampf(dt, 0.0, 0.1)
	if reduced_motion:
		return
	_time += step_dt

	# Batter idle breathing, gentle head glance toward fortress & soft arm settle
	var breath: float = sin(_time * 1.9)
	if _torso_pivot != null:
		_torso_pivot.position.y = 0.39 + 1.48 + breath * 0.032
		_torso_pivot.rotation.z = deg_to_rad(-6.5 + breath * 1.1)
	if _head_pivot != null:
		_head_pivot.rotation.y = sin(_time * 0.65) * deg_to_rad(14.0)
		_head_pivot.rotation.x = sin(_time * 1.15) * deg_to_rad(3.5)
	if _lean_arm_pivot != null:
		_lean_arm_pivot.rotation.z = breath * deg_to_rad(2.2)

	# Waving voxel pennants
	for p_i: int in range(_pennant_segs.size()):
		var segs: Array = _pennant_segs[p_i]
		for s_i: int in range(segs.size()):
			var seg: Node3D = segs[s_i]
			seg.rotation.y = sin(_time * 3.4 - float(s_i) * 0.85 + float(p_i) * 1.4) * deg_to_rad(11.0 + float(s_i) * 3.0)

	# Subtle warm marquee bulb shimmer & floodlight sweep
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.2)
	_bulb_mats[0].emission_energy_multiplier = lerpf(1.4, 2.7, pulse)
	_bulb_mats[1].emission_energy_multiplier = lerpf(1.4, 2.7, 1.0 - pulse)
	for f_i: int in range(_flood_cones.size()):
		var base_z: float = -16.0 if f_i == 0 else 12.0
		_flood_cones[f_i].rotation.z = deg_to_rad(base_z + sin(_time * 0.45 + float(f_i) * 1.8) * 7.5)

	# Drifting golden ambient dust motes
	for i: int in range(_motes.size()):
		var bp: Vector3 = _mote_base[i]
		var ph: float = _mote_phase[i]
		var dy: float = fposmod(_time * 0.42 + ph, 4.0) - 2.0
		_motes[i].position = Vector3(bp.x + sin(_time * 0.85 + ph) * 0.45, maxf(0.6, bp.y + dy), bp.z + cos(_time * 0.65 + ph) * 0.35)
		_motes[i].rotation.y = _time * 1.1 + ph


static func _subnode(parent: Node3D, node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	return n


static func _box(parent: Node3D, pos: Vector3, sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _matte_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


static func _metal_mat(col: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	return m


static func _glow_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.24
	return m
