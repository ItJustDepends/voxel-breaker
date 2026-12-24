class_name BossRigOverlay
extends Node3D

## Dynamic 3D kinetic accent layer for the 5 Milestone 6 Boss Megastructures.
## Synced to GameSim.get_boss_snapshot() with zero per-frame allocations and zero draw calls
## on non-boss stages.

const DioramaKitScript := preload("res://scripts/levels/diorama_kit.gd")

var _built: bool = false
var _active_boss_id: String = ""
var _time: float = 0.0
var _span_x: float = 8.5
var _span_z: float = 5.2

var _groups: Dictionary = {} # boss_id -> Node3D
# Walking Foundry: 4 pulsing hydraulic pistons
var _foundry_pistons: Array[MeshInstance3D] = []
var _foundry_beacons: Array[MeshInstance3D] = []
var _foundry_mat_on: StandardMaterial3D
var _foundry_mat_off: StandardMaterial3D
# Clockwork Colossus: 2 gearwheels + weak-point aperture ring
var _clock_gears: Array[Node3D] = []
var _clock_aperture: Node3D
var _clock_aperture_mat: StandardMaterial3D
# Frozen Leviathan: rotating crystalline frost barrier halo
var _frost_halo: Node3D
var _frost_mat: StandardMaterial3D
# Iron Cathedral: 4 gothic spire column markers
var _cathedral_spires: Array[Node3D] = []
var _cathedral_mat_on: StandardMaterial3D
var _cathedral_mat_off: StandardMaterial3D
# Worldbreaker: 3 concentric orbital shield rings (shatter phase 1 -> 2 -> 3)
var _world_rings: Array[Node3D] = []


func _ready() -> void:
	_ensure_built()


func clear() -> void:
	_active_boss_id = ""
	visible = false
	for g: Node3D in _groups.values():
		g.visible = false


func get_active_boss_id() -> String:
	return _active_boss_id


func get_visible_group_count() -> int:
	if not visible:
		return 0
	var n: int = 0
	for g: Node3D in _groups.values():
		if g.visible:
			n += 1
	return n


func sync_from_boss_snapshot(snap: Dictionary, grid: VoxelGrid, dt: float) -> void:
	_ensure_built()
	if snap.is_empty() or not bool(snap.get("active", false)):
		if visible or not _active_boss_id.is_empty():
			clear()
		return

	var boss_id: String = str(snap.get("boss_id", ""))
	if not _groups.has(boss_id):
		clear()
		return

	_time += clampf(dt, 0.0, 0.1)
	if boss_id != _active_boss_id:
		_active_boss_id = boss_id
		visible = true
		for k: String in _groups.keys():
			(_groups[k] as Node3D).visible = (k == boss_id)
		_reanchor_to_grid(grid)
	elif not visible:
		visible = true
		_reanchor_to_grid(grid)

	var intact: int = int(snap.get("components_intact", 4))
	var phase: int = int(snap.get("phase", 1))
	var wp_open: bool = bool(snap.get("weak_point_open", false))
	var integrity: float = clampf(float(snap.get("integrity_pct", 1.0)), 0.0, 1.0)

	match boss_id:
		"walking_foundry":
			_animate_walking_foundry(intact)
		"clockwork_colossus":
			_animate_clockwork_colossus(wp_open)
		"frozen_leviathan":
			_animate_frozen_leviathan(integrity)
		"iron_cathedral":
			_animate_iron_cathedral(intact)
		"worldbreaker":
			_animate_worldbreaker(phase)


func _reanchor_to_grid(grid: VoxelGrid) -> void:
	if grid == null:
		position = Vector3(0.0, 0.0, -28.5)
		_span_x = 8.5
		_span_z = 5.2
	else:
		var foul_z: int = DioramaKitScript.compute_foul_line_z_cell(grid)
		var crust_max_z: int = maxi(16, foul_z - 4)
		var z_mid: int = int(float(crust_max_z) * 0.44)
		var vs: float = grid.voxel_size
		var world_z: float = grid.origin.z + (float(z_mid) + 0.5) * vs
		var world_x: float = grid.origin.x + float(grid.width) * 0.5 * vs
		position = Vector3(world_x, 0.0, world_z)
		_span_x = maxf(6.5, float(maxi(14, grid.width / 4)) * vs)
		_span_z = maxf(4.4, float(maxi(10, int(float(crust_max_z) * 0.16))) * vs)
	_layout_flank_anchors()


func _layout_flank_anchors() -> void:
	var corners: Array[Vector3] = [
		Vector3(-_span_x, 0.0, _span_z),
		Vector3(_span_x, 0.0, _span_z),
		Vector3(-_span_x, 0.0, -_span_z),
		Vector3(_span_x, 0.0, -_span_z),
	]
	for i: int in range(4):
		if i < _foundry_pistons.size():
			var c: Vector3 = corners[i]
			_foundry_pistons[i].position = Vector3(c.x, 4.2, c.z)
			_foundry_beacons[i].position = Vector3(c.x, 7.6, c.z)
		if i < _cathedral_spires.size():
			var c2: Vector3 = corners[i]
			_cathedral_spires[i].position = Vector3(c2.x, 9.5, c2.z)
	if _clock_gears.size() == 2:
		_clock_gears[0].position = Vector3(-_span_x * 0.62, 9.8, _span_z * 0.65)
		_clock_gears[1].position = Vector3(_span_x * 0.62, 9.8, _span_z * 0.65)
	if _clock_aperture != null:
		_clock_aperture.position = Vector3(0.0, 9.2, _span_z * 0.85)


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	visible = false
	_build_walking_foundry_rig()
	_build_clockwork_colossus_rig()
	_build_frozen_leviathan_rig()
	_build_iron_cathedral_rig()
	_build_worldbreaker_rig()


func _build_walking_foundry_rig() -> void:
	var root := _make_group("walking_foundry", "BossRig_WalkingFoundry")
	_foundry_mat_on = _make_glow_mat(Color(1.0, 0.56, 0.14, 0.90), true)
	_foundry_mat_off = _make_glow_mat(Color(0.28, 0.24, 0.22, 0.30), false)
	var piston_box := BoxMesh.new()
	piston_box.size = Vector3(0.65, 4.4, 0.65)
	var collar_ring := _make_oct_ring(0.75, 1.08)
	for i: int in range(4):
		var p_mi := _add_mi(root, piston_box, _foundry_mat_on, "FoundryPiston_%d" % i)
		var b_mi := _add_mi(root, collar_ring, _foundry_mat_on, "FoundryBeacon_%d" % i)
		_foundry_pistons.append(p_mi)
		_foundry_beacons.append(b_mi)


func _build_clockwork_colossus_rig() -> void:
	var root := _make_group("clockwork_colossus", "BossRig_ClockworkColossus")
	var brass_mat := _make_glow_mat(Color(0.96, 0.76, 0.26, 0.88), true)
	var gear_ring := _make_oct_ring(2.6, 3.25)
	var cog_box := BoxMesh.new()
	cog_box.size = Vector3(0.55, 0.85, 0.45)
	for g_idx: int in range(2):
		var gear := Node3D.new()
		gear.name = "ClockGear_%d" % g_idx
		root.add_child(gear)
		var ring_mi := _add_mi(gear, gear_ring, brass_mat, "GearRim")
		ring_mi.rotation.x = PI * 0.5
		for c: int in range(8):
			var ang: float = float(c) * (TAU / 8.0)
			var tooth := _add_mi(gear, cog_box, brass_mat, "GearTooth_%d" % c)
			tooth.position = Vector3(cos(ang) * 3.45, sin(ang) * 3.45, 0.0)
			tooth.rotation.z = ang - PI * 0.5
		_clock_gears.append(gear)

	_clock_aperture = Node3D.new()
	_clock_aperture.name = "WeakPointAperture"
	root.add_child(_clock_aperture)
	_clock_aperture_mat = _make_glow_mat(Color(0.32, 0.96, 1.0, 0.92), true)
	var ap_outer := _add_mi(_clock_aperture, _make_oct_ring(2.4, 2.95), _clock_aperture_mat, "ApertureOuter")
	ap_outer.rotation.x = PI * 0.5
	var ap_inner := _add_mi(_clock_aperture, _make_oct_ring(1.2, 1.55), _clock_aperture_mat, "ApertureInner")
	ap_inner.rotation.x = PI * 0.5


func _build_frozen_leviathan_rig() -> void:
	var root := _make_group("frozen_leviathan", "BossRig_FrozenLeviathan")
	_frost_mat = _make_glow_mat(Color(0.42, 0.94, 1.0, 0.82), true)
	_frost_halo = Node3D.new()
	_frost_halo.name = "FrostBarrierHalo"
	_frost_halo.position = Vector3(0.0, 8.8, 0.0)
	root.add_child(_frost_halo)
	var ring_a := _add_mi(_frost_halo, _make_oct_ring(7.4, 8.1), _frost_mat, "FrostRingA")
	ring_a.rotation = Vector3(0.24, 0.0, 0.14)
	var ring_b := _add_mi(_frost_halo, _make_oct_ring(5.6, 6.1), _frost_mat, "FrostRingB")
	ring_b.rotation = Vector3(-0.28, 0.0, -0.18)
	var shard_box := BoxMesh.new()
	shard_box.size = Vector3(0.42, 2.4, 0.42)
	for k: int in range(6):
		var ang: float = float(k) * (TAU / 6.0)
		var sh := _add_mi(_frost_halo, shard_box, _frost_mat, "FrostPrism_%d" % k)
		sh.position = Vector3(cos(ang) * 7.8, 0.5 * sin(float(k) * 2.0), sin(ang) * 7.8)
		sh.rotation = Vector3(0.2, -ang, 0.35)


func _build_iron_cathedral_rig() -> void:
	var root := _make_group("iron_cathedral", "BossRig_IronCathedral")
	_cathedral_mat_on = _make_glow_mat(Color(1.0, 0.78, 0.22, 0.86), true)
	_cathedral_mat_off = _make_glow_mat(Color(0.24, 0.22, 0.24, 0.22), false)
	var spire_box := BoxMesh.new()
	spire_box.size = Vector3(0.42, 4.8, 0.42)
	var crown_ring := _make_oct_ring(0.85, 1.25)
	for i: int in range(4):
		var sp := Node3D.new()
		sp.name = "CathedralSpire_%d" % i
		root.add_child(sp)
		_add_mi(sp, spire_box, _cathedral_mat_on, "SpireBeam")
		var r_mi := _add_mi(sp, crown_ring, _cathedral_mat_on, "SpireRing")
		r_mi.position.y = -1.4
		_cathedral_spires.append(sp)


func _build_worldbreaker_rig() -> void:
	var root := _make_group("worldbreaker", "BossRig_Worldbreaker")
	var specs: Array = [
		[11.4, 12.1, Color(1.0, 0.28, 0.34, 0.86), Vector3(0.32, 0.0, 0.18)],
		[8.4, 9.05, Color(1.0, 0.72, 0.18, 0.88), Vector3(-0.36, 0.0, 0.26)],
		[5.6, 6.15, Color(0.96, 0.94, 0.65, 0.92), Vector3(0.18, 0.0, -0.32)],
	]
	for idx: int in range(specs.size()):
		var s: Array = specs[idx]
		var holder := Node3D.new()
		holder.name = "WorldbreakerShieldRing_%d" % idx
		holder.position = Vector3(0.0, 10.2, 0.0)
		root.add_child(holder)
		var mat := _make_glow_mat(s[2] as Color, true)
		var mi := _add_mi(holder, _make_oct_ring(float(s[0]), float(s[1])), mat, "OrbitalRing")
		mi.rotation = s[3] as Vector3
		_world_rings.append(holder)


func _animate_walking_foundry(intact: int) -> void:
	for i: int in range(_foundry_pistons.size()):
		var alive: bool = i < intact
		var mat: StandardMaterial3D = _foundry_mat_on if alive else _foundry_mat_off
		_foundry_pistons[i].material_override = mat
		_foundry_beacons[i].material_override = mat
		var stroke: float = sin(_time * 4.4 + float(i) * 1.55) * (1.25 if alive else 0.0)
		_foundry_pistons[i].position.y = 4.2 + stroke
		var b_sc: float = (1.0 + 0.18 * absf(sin(_time * 6.0 + float(i)))) if alive else 0.65
		_foundry_beacons[i].scale = Vector3(b_sc, 1.0, b_sc)


func _animate_clockwork_colossus(wp_open: bool) -> void:
	var gear_spd: float = 1.65 if wp_open else 0.55
	_clock_gears[0].rotation.z = _time * gear_spd
	_clock_gears[1].rotation.z = -_time * gear_spd
	_clock_aperture.rotation.z = _time * (2.8 if wp_open else 0.45)
	var pulse: float = 0.5 + 0.5 * sin(_time * (10.0 if wp_open else 2.4))
	var sc: float = lerpf(1.08, 1.34, pulse) if wp_open else 0.78
	_clock_aperture.scale = Vector3.ONE * sc
	_clock_aperture_mat.albedo_color = (
		Color(0.32, 0.98, 1.0, 0.96).lerp(Color(1.0, 0.90, 0.24, 0.96), pulse)
		if wp_open
		else Color(0.62, 0.42, 0.18, 0.44)
	)


func _animate_frozen_leviathan(integrity: float) -> void:
	_frost_halo.rotation.y = _time * 0.72
	_frost_halo.position.y = 8.8 + sin(_time * 1.9) * 0.45
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.8)
	_frost_mat.albedo_color = Color(0.42, 0.94, 1.0, clampf(0.38 + integrity * 0.42 + pulse * 0.14, 0.30, 0.94))


func _animate_iron_cathedral(intact: int) -> void:
	for i: int in range(_cathedral_spires.size()):
		var alive: bool = i < intact
		var sp: Node3D = _cathedral_spires[i]
		sp.visible = alive
		if not alive:
			continue
		sp.rotation.y = _time * 1.1 + float(i) * 0.8
		sp.position.y = 9.5 + sin(_time * 3.2 + float(i) * 1.4) * 0.35


func _animate_worldbreaker(phase: int) -> void:
	var p: int = clampi(phase, 1, 3)
	# Phase 1: rings 0,1,2 intact; Phase 2: outer ring 0 shatters; Phase 3: outer & mid shatter
	for idx: int in range(_world_rings.size()):
		var active_ring: bool = (idx >= p - 1)
		_world_rings[idx].visible = active_ring
		if not active_ring:
			continue
		var dir: float = 1.0 if (idx & 1) == 0 else -1.0
		_world_rings[idx].rotation.y = _time * (0.55 + float(p) * 0.35 + float(idx) * 0.28) * dir
		_world_rings[idx].rotation.x = sin(_time * (0.9 + float(idx) * 0.4)) * 0.18


func _make_group(boss_id: String, node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.visible = false
	add_child(n)
	_groups[boss_id] = n
	return n


static func _make_oct_ring(inner_r: float, outer_r: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner_r
	t.outer_radius = outer_r
	t.rings = 8
	t.ring_segments = 4
	return t


static func _make_glow_mat(col: Color, additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	return m


static func _add_mi(parent: Node3D, mesh: Mesh, mat: Material, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
