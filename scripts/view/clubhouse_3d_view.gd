class_name Clubhouse3dView
extends Node3D

## Milestone 12 Interactive 3D Clubhouse Showcase Yard & Live DPS Training Dummy.
## Displays 5 earned Boss Trophy Pedestals, evolved Cannon & Orbital Display Bay,
## idle Hired Crew squad, and an armored spring-mounted Voxel DPS Training Dummy with
## hit-flash, recoil tilt, and pooled hit sparks. Zero draw calls when inactive; 0 leaks.

const UpgradeTierVisualsScript := preload("res://scripts/view/upgrade_tier_visuals.gd")

const YARD_WORLD_POS := Vector3(0.0, 42.0, 24.0)
const BOSS_ORDER: PackedStringArray = [
	"iron_cathedral",
	"walking_foundry",
	"frozen_leviathan",
	"clockwork_colossus",
	"worldbreaker",
]
const MAX_CREW_FIGURES: int = 6
const MAX_HIT_SPARKS: int = 16

var _built: bool = false
var _active: bool = false
var _time: float = 0.0
var _orbit_yaw: float = 0.0
var _orbit_pitch: float = 0.34
var _orbit_dist: float = 11.4
var _pan_x: float = 0.0

var _trophy_pivots: Array[Node3D] = []
var _trophy_meshes: Array[MeshInstance3D] = []
var _trophy_unlocked: PackedByteArray = PackedByteArray()
var _mat_locked: StandardMaterial3D
var _mat_gold: StandardMaterial3D

var _cannon_bay_mat: StandardMaterial3D
var _cannon_bay_root: Node3D
var _orbital_spire_mat: StandardMaterial3D
var _orbital_spire_mesh: MeshInstance3D
var _crew_nodes: Array[Node3D] = []

var _dummy_pivot: Node3D
var _dummy_plate_mat: StandardMaterial3D
var _dummy_flash: float = 0.0
var _dummy_recoil: float = 0.0
var _last_dummy_hits: int = -1

var _spark_mm: MultiMesh
var _spark_pos: PackedVector3Array = PackedVector3Array()
var _spark_vel: PackedVector3Array = PackedVector3Array()
var _spark_age: PackedFloat32Array = PackedFloat32Array()
var _spark_active: int = 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	visible = false


func is_active() -> bool:
	return _active


func set_active(enabled: bool, sim: GameSim = null) -> void:
	_ensure_built()
	_active = enabled
	visible = enabled
	if not enabled:
		_spark_active = 0
		if _spark_mm != null:
			_spark_mm.visible_instance_count = 0
		return
	_orbit_yaw = 0.0
	_orbit_pitch = 0.34
	_pan_x = 0.0
	_dummy_flash = 0.0
	_dummy_recoil = 0.0
	_last_dummy_hits = -1
	sync_from_sim(sim)


func sync_from_sim(sim: GameSim) -> void:
	_ensure_built()
	if sim == null or sim.economy == null:
		return
	var econ := sim.economy
	for i: int in range(BOSS_ORDER.size()):
		var unlocked: bool = econ.bosses_defeated.has(BOSS_ORDER[i])
		_trophy_unlocked[i] = 1 if unlocked else 0
		_trophy_meshes[i].material_override = _mat_gold if unlocked else _mat_locked

	var cannon_lv: int = econ.get_level("crew_pitching_cannon")
	var orbital_lv: int = econ.get_level("crew_orbital_beam")
	var c_tier: int = UpgradeTierVisualsScript.tier_for_level(cannon_lv)
	var o_tier: int = UpgradeTierVisualsScript.tier_for_level(orbital_lv)
	var c_col: Color = UpgradeTierVisualsScript.get_tier_accent(c_tier)
	var o_col: Color = UpgradeTierVisualsScript.get_tier_accent(o_tier)
	_cannon_bay_mat.albedo_color = c_col
	_cannon_bay_mat.emission = c_col
	_cannon_bay_mat.emission_energy_multiplier = 0.4 + float(c_tier) * 0.45
	_cannon_bay_root.scale = Vector3.ONE * (1.0 + float(c_tier) * 0.08)
	_orbital_spire_mat.albedo_color = o_col
	_orbital_spire_mat.emission = o_col
	_orbital_spire_mat.emission_energy_multiplier = 0.6 + float(o_tier) * 0.55
	_orbital_spire_mesh.visible = (orbital_lv > 0)

	var total_crew: int = (
		econ.get_level("crew_rookie_batter")
		+ econ.get_level("crew_pro_slugger")
		+ econ.get_level("crew_magnet_drone")
		+ cannon_lv
	)
	var vis_crew: int = clampi(total_crew, 0, MAX_CREW_FIGURES)
	for i: int in range(MAX_CREW_FIGURES):
		_crew_nodes[i].visible = (i < vis_crew)


func sync_dummy(snap: Dictionary) -> void:
	_ensure_built()
	if snap.is_empty():
		return
	var hits: int = int(snap.get("total_hits", 0))
	if _last_dummy_hits >= 0 and hits > _last_dummy_hits:
		_dummy_flash = 1.0
		_spawn_hit_sparks()
	_last_dummy_hits = hits
	_dummy_recoil = clampf(float(snap.get("recoil", 0.0)), 0.0, 1.5)
	var max_hp: float = maxf(1.0, float(snap.get("max_hp", 1000.0)))
	var hp_ratio: float = clampf(float(snap.get("hp", max_hp)) / max_hp, 0.0, 1.0)
	var base_c: Color = Color(1.0, 0.24, 0.20).lerp(Color(0.28, 0.94, 1.0), hp_ratio)
	var final_c: Color = base_c.lerp(Color(1.0, 0.96, 0.68), _dummy_flash)
	_dummy_plate_mat.albedo_color = final_c
	_dummy_plate_mat.emission = final_c
	_dummy_plate_mat.emission_energy_multiplier = 1.4 + _dummy_flash * 4.0


func step_orbit(dt: float, look_delta: Vector2 = Vector2.ZERO, move_x: float = 0.0) -> void:
	if not _active:
		return
	var step_dt: float = clampf(dt, 0.0, 0.1)
	_time += step_dt
	_orbit_yaw = clampf(_orbit_yaw - look_delta.x, -1.15, 1.15)
	_orbit_pitch = clampf(_orbit_pitch + look_delta.y, 0.14, 0.72)
	_pan_x = clampf(_pan_x + move_x * step_dt * 6.5, -4.8, 4.8)

	_dummy_flash = maxf(0.0, _dummy_flash - step_dt * 5.2)
	if _dummy_pivot != null:
		var wobble: float = sin(_time * 24.0) * _dummy_recoil * 0.16
		_dummy_pivot.rotation.x = -_dummy_recoil * 0.48 + wobble

	for i: int in range(BOSS_ORDER.size()):
		if _trophy_unlocked[i] != 0:
			_trophy_pivots[i].rotation.y = _time * 0.8 + float(i) * 0.9
			_trophy_pivots[i].position.y = 1.42 + sin(_time * 2.4 + float(i)) * 0.05

	for i: int in range(MAX_CREW_FIGURES):
		if _crew_nodes[i].visible:
			_crew_nodes[i].position.y = 0.25 + absf(sin(_time * 2.8 + float(i) * 1.1)) * 0.08

	_tick_sparks(step_dt)


func apply_camera(cam: Camera3D) -> void:
	if not _active or cam == null:
		return
	var focus: Vector3 = global_position + Vector3(_pan_x, 1.75, -0.4)
	var horiz: float = cos(_orbit_pitch) * _orbit_dist
	var cam_off := Vector3(sin(_orbit_yaw) * horiz, sin(_orbit_pitch) * _orbit_dist, cos(_orbit_yaw) * horiz)
	cam.look_at_from_position(focus + cam_off, focus, Vector3.UP)
	cam.fov = 62.0


func get_unlocked_trophy_count() -> int:
	var n: int = 0
	for b: int in _trophy_unlocked:
		if b != 0:
			n += 1
	return n


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_rng.seed = 20261224
	position = YARD_WORLD_POS
	_trophy_unlocked.resize(BOSS_ORDER.size())
	_trophy_unlocked.fill(0)
	_build_materials()
	_build_courtyard_deck()
	_build_trophy_pedestals()
	_build_cannon_and_crew_bays()
	_build_dps_dummy_and_sparks()


func _build_materials() -> void:
	_mat_locked = StandardMaterial3D.new()
	_mat_locked.albedo_color = Color(0.24, 0.26, 0.30)
	_mat_locked.roughness = 0.84
	_mat_locked.metallic = 0.15

	_mat_gold = StandardMaterial3D.new()
	_mat_gold.albedo_color = Color(1.0, 0.84, 0.26)
	_mat_gold.metallic = 0.88
	_mat_gold.roughness = 0.22
	_mat_gold.emission_enabled = true
	_mat_gold.emission = Color(1.0, 0.78, 0.20)
	_mat_gold.emission_energy_multiplier = 0.55

	_cannon_bay_mat = StandardMaterial3D.new()
	_cannon_bay_mat.albedo_color = Color(0.75, 0.80, 0.86)
	_cannon_bay_mat.metallic = 0.72
	_cannon_bay_mat.roughness = 0.30
	_cannon_bay_mat.emission_enabled = true
	_cannon_bay_mat.emission = Color(0.32, 0.94, 1.0)
	_cannon_bay_mat.emission_energy_multiplier = 0.4

	_orbital_spire_mat = StandardMaterial3D.new()
	_orbital_spire_mat.albedo_color = Color(0.45, 0.92, 1.0)
	_orbital_spire_mat.emission_enabled = true
	_orbital_spire_mat.emission = Color(0.45, 0.92, 1.0)
	_orbital_spire_mat.emission_energy_multiplier = 1.4


func _build_courtyard_deck() -> void:
	var boxes: Array[Transform3D] = []
	var cols: PackedColorArray = PackedColorArray()
	_push_box(boxes, cols, Vector3(0.0, 0.0, 0.0), Vector3(16.5, 0.5, 11.5), Color(0.44, 0.45, 0.47))
	_push_box(boxes, cols, Vector3(0.0, 2.2, -5.4), Vector3(16.2, 4.0, 0.45), Color(0.32, 0.23, 0.16))
	_push_box(boxes, cols, Vector3(0.0, 4.35, -4.4), Vector3(16.8, 0.35, 2.8), Color(0.22, 0.26, 0.34))
	for px: float in [-7.6, 0.0, 7.6]:
		_push_box(boxes, cols, Vector3(px, 2.2, -3.2), Vector3(0.32, 4.1, 0.32), Color(0.46, 0.34, 0.22))
	for i: int in range(BOSS_ORDER.size()):
		var tx: float = (float(i) - 2.0) * 2.5
		_push_box(boxes, cols, Vector3(tx, 0.65, -3.6), Vector3(1.2, 0.9, 1.2), Color(0.36, 0.38, 0.42))
		_push_box(boxes, cols, Vector3(tx, 0.72, -2.96), Vector3(0.75, 0.20, 0.10), Color(0.92, 0.74, 0.22))

	var ub := BoxMesh.new()
	ub.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.84
	ub.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = ub
	mm.instance_count = boxes.size()
	for i: int in range(boxes.size()):
		mm.set_instance_transform(i, boxes[i])
		mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ClubhouseDeckMM"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_trophy_pedestals() -> void:
	var shapes: Array[Vector3] = [
		Vector3(0.70, 1.25, 0.70),
		Vector3(0.95, 0.85, 0.85),
		Vector3(0.85, 1.05, 0.65),
		Vector3(1.00, 1.00, 0.45),
		Vector3(1.10, 1.35, 1.10),
	]
	for i: int in range(BOSS_ORDER.size()):
		var pivot := Node3D.new()
		pivot.name = "YardTrophy_" + BOSS_ORDER[i]
		pivot.position = Vector3((float(i) - 2.0) * 2.5, 1.42, -3.6)
		add_child(pivot)
		_trophy_pivots.append(pivot)
		var b := BoxMesh.new()
		b.size = shapes[i]
		var mi := _add_mi(pivot, b, _mat_locked, "TrophySculpture")
		_trophy_meshes.append(mi)


func _build_cannon_and_crew_bays() -> void:
	_cannon_bay_root = Node3D.new()
	_cannon_bay_root.name = "CannonDisplayBay"
	_cannon_bay_root.position = Vector3(-5.2, 0.25, 0.6)
	add_child(_cannon_bay_root)
	var base_b := BoxMesh.new(); base_b.size = Vector3(1.7, 0.85, 1.7)
	_add_mi(_cannon_bay_root, base_b, _cannon_bay_mat, "CannonBase").position.y = 0.42
	var barrel_b := BoxMesh.new(); barrel_b.size = Vector3(0.62, 0.62, 2.2)
	var barrel := _add_mi(_cannon_bay_root, barrel_b, _cannon_bay_mat, "CannonBarrel")
	barrel.position = Vector3(0.0, 1.15, -0.55); barrel.rotation_degrees.x = 14.0
	var spire_b := BoxMesh.new(); spire_b.size = Vector3(0.38, 3.2, 0.38)
	_orbital_spire_mesh = _add_mi(_cannon_bay_root, spire_b, _orbital_spire_mat, "OrbitalDisplaySpire")
	_orbital_spire_mesh.position = Vector3(-1.35, 1.65, -0.5)
	_orbital_spire_mesh.visible = false

	var crew_mat := StandardMaterial3D.new()
	crew_mat.albedo_color = Color(0.24, 0.48, 0.82)
	crew_mat.roughness = 0.62
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.98, 0.82, 0.24)
	var body_b := BoxMesh.new(); body_b.size = Vector3(0.54, 0.92, 0.36)
	var head_b := BoxMesh.new(); head_b.size = Vector3(0.42, 0.42, 0.42)
	for i: int in range(MAX_CREW_FIGURES):
		var c := Node3D.new()
		c.name = "IdleCrew_%d" % i
		c.position = Vector3(4.2 + float(i % 3) * 1.15, 0.25, -0.2 + float(i / 3) * 1.35)
		c.visible = false
		add_child(c)
		_add_mi(c, body_b, crew_mat, "Body").position.y = 0.48
		_add_mi(c, head_b, head_mat, "Helmet").position.y = 1.15
		_crew_nodes.append(c)


func _build_dps_dummy_and_sparks() -> void:
	_dummy_pivot = Node3D.new()
	_dummy_pivot.name = "DpsTrainingDummy"
	_dummy_pivot.position = Vector3(0.0, 0.25, 1.6)
	add_child(_dummy_pivot)

	var armor_mat := StandardMaterial3D.new()
	armor_mat.albedo_color = Color(0.28, 0.32, 0.38)
	armor_mat.metallic = 0.68; armor_mat.roughness = 0.36
	_dummy_plate_mat = StandardMaterial3D.new()
	_dummy_plate_mat.albedo_color = Color(0.28, 0.94, 1.0)
	_dummy_plate_mat.emission_enabled = true
	_dummy_plate_mat.emission = Color(0.28, 0.94, 1.0)
	_dummy_plate_mat.emission_energy_multiplier = 1.4

	var post_b := BoxMesh.new(); post_b.size = Vector3(0.32, 1.1, 0.32)
	var torso_b := BoxMesh.new(); torso_b.size = Vector3(1.18, 1.25, 0.72)
	var plate_b := BoxMesh.new(); plate_b.size = Vector3(0.76, 0.76, 0.80)
	var head_b := BoxMesh.new(); head_b.size = Vector3(0.68, 0.68, 0.68)
	_add_mi(_dummy_pivot, post_b, armor_mat, "DummyPost").position.y = 0.55
	_add_mi(_dummy_pivot, torso_b, armor_mat, "DummyTorso").position.y = 1.55
	_add_mi(_dummy_pivot, plate_b, _dummy_plate_mat, "DummyBullseye").position.y = 1.58
	_add_mi(_dummy_pivot, head_b, armor_mat, "DummyHead").position.y = 2.52

	_spark_pos.resize(MAX_HIT_SPARKS); _spark_vel.resize(MAX_HIT_SPARKS); _spark_age.resize(MAX_HIT_SPARKS)
	var sp_box := BoxMesh.new(); sp_box.size = Vector3(0.16, 0.16, 0.16)
	var sp_mat := StandardMaterial3D.new()
	sp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sp_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sp_mat.vertex_color_use_as_albedo = true
	sp_box.material = sp_mat
	_spark_mm = MultiMesh.new()
	_spark_mm.transform_format = MultiMesh.TRANSFORM_3D
	_spark_mm.use_colors = true; _spark_mm.mesh = sp_box
	_spark_mm.instance_count = MAX_HIT_SPARKS; _spark_mm.visible_instance_count = 0
	var sp_mi := MultiMeshInstance3D.new()
	sp_mi.name = "DummyHitSparksMM"; sp_mi.multimesh = _spark_mm
	sp_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sp_mi)


func _spawn_hit_sparks() -> void:
	_spark_active = MAX_HIT_SPARKS
	var origin := Vector3(0.0, 1.85, 1.6)
	for i: int in range(MAX_HIT_SPARKS):
		_spark_pos[i] = origin
		_spark_vel[i] = Vector3(_rng.randf_range(-5.5, 5.5), _rng.randf_range(1.5, 6.5), _rng.randf_range(-4.5, 4.5))
		_spark_age[i] = 0.0
		_spark_mm.set_instance_color(i, Color(1.0, 0.88, 0.28))
		_spark_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, origin))
	_spark_mm.visible_instance_count = _spark_active


func _tick_sparks(dt: float) -> void:
	if _spark_active <= 0:
		return
	var alive: int = 0
	for i: int in range(MAX_HIT_SPARKS):
		_spark_age[i] += dt
		var t: float = _spark_age[i] / 0.42
		if t >= 1.0:
			continue
		_spark_vel[i].y -= 14.0 * dt
		_spark_pos[i] += _spark_vel[i] * dt
		var sc: float = maxf(0.05, 1.0 - t)
		_spark_mm.set_instance_transform(alive, Transform3D(Basis.IDENTITY * sc, _spark_pos[i]))
		_spark_mm.set_instance_color(alive, Color(1.0, 0.88, 0.28).lerp(Color(1.0, 0.36, 0.12), t))
		alive += 1
	_spark_active = alive
	_spark_mm.visible_instance_count = alive


static func _push_box(boxes: Array[Transform3D], cols: PackedColorArray, pos: Vector3, sz: Vector3, col: Color) -> void:
	boxes.append(Transform3D(Basis.IDENTITY.scaled(sz), pos))
	cols.append(col)


static func _add_mi(parent: Node3D, mesh: Mesh, mat: Material, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
