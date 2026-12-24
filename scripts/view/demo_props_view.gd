class_name DemoPropsView
extends Node3D

## Pooled zero-alloc 3D renderer for Milestone 11 Teardown Physics Toys:
## - Streaking crimson pressurized Rocket Fuel Tanks with flickering exhaust flame cones
## - Taut/swinging Wrecking Crane cables + heavy steel/hazard voxel counterweights
## - Pulsing cyan-gold electrical surges along Copper Conduits (single MultiMesh draw call)
## Plus typed M11 event VFX/Audio routing.

const ArenaCamScript := preload("res://scripts/view/arena_camera.gd")
const RubbleSimScript := preload("res://scripts/view/voxel_rubble_sim.gd")

const MAX_ROCKETS: int = 4
const MAX_CRANES: int = 4
const MAX_SURGES: int = 48

var _built: bool = false
var _time: float = 0.0

var _rocket_roots: Array[Node3D] = []
var _rocket_flames: Array[MeshInstance3D] = []

var _crane_roots: Array[Node3D] = []
var _crane_cables: Array[MeshInstance3D] = []
var _crane_bobs: Array[Node3D] = []

var _surge_mm: MultiMesh
var _surge_inst: MultiMeshInstance3D


func _ready() -> void:
	_ensure_built()


func clear() -> void:
	_ensure_built()
	for r: Node3D in _rocket_roots:
		r.visible = false
	for c: Node3D in _crane_roots:
		c.visible = false
	if _surge_mm != null:
		_surge_mm.visible_instance_count = 0


func get_active_rocket_count() -> int:
	var n: int = 0
	for r: Node3D in _rocket_roots:
		if r.visible:
			n += 1
	return n


func get_active_crane_count() -> int:
	var n: int = 0
	for c: Node3D in _crane_roots:
		if c.visible:
			n += 1
	return n


func get_active_surge_count() -> int:
	return _surge_mm.visible_instance_count if _surge_mm != null else 0


func sync_from_snapshot(snap: Dictionary, dt: float) -> void:
	_ensure_built()
	_time += clampf(dt, 0.0, 0.1)
	if snap.is_empty():
		clear()
		return
	var rockets_v: Variant = snap.get("rockets", [])
	var cranes_v: Variant = snap.get("cranes", [])
	var surges_v: Variant = snap.get("surges", [])
	_sync_rockets(rockets_v as Array if rockets_v is Array else [])
	_sync_cranes(cranes_v as Array if cranes_v is Array else [])
	_sync_surges(surges_v as Array if surges_v is Array else [])


func handle_m11_event(
	ev: Dictionary,
	ev_type: String,
	vfx: DebrisVfx,
	aud: AudioManager,
	cam: ArenaCamScript,
	rubble: RubbleSimScript = null
) -> bool:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	match ev_type:
		"rocket_tank_launch":
			vfx.spawn_element_fx(VoxelTypes.Element.FIRE, "fire", pos, 1.4)
			aud.play_rocket_tank_hiss(pos)
			cam.add_trauma(0.18)
		"rocket_tank_detonate":
			var rad: float = float(ev.get("radius", 6.0))
			vfx.spawn_explosion(pos, rad, VoxelTypes.Element.FIRE)
			_forward_rubble(rubble, ev, pos, 15.0 + rad * 1.3)
			aud.play_explosion_ext(pos, 1, int(ev.get("destroyed_count", 48)))
			cam.add_trauma(0.42)
			cam.add_fov_punch(1.65)
		"crane_cable_snap":
			vfx.spawn_wall_bounce(pos, Vector3.UP)
			aud.play_crane_cable_snap(pos)
			cam.add_trauma(0.16)
		"crane_pendulum_smash":
			vfx.spawn_shockwave_ripple(pos, 6.2, Color(1.0, 0.78, 0.24, 0.92))
			vfx.spawn_collapse_dust(pos, 28, 3.8)
			_forward_rubble(rubble, ev, pos, 14.0)
			aud.play_crane_smash(pos)
			cam.add_trauma(0.38)
			cam.add_fov_punch(1.40)
		"conduit_surge":
			var pts_v: Variant = ev.get("path_points", ev.get("points", null))
			if pts_v is PackedVector3Array and (pts_v as PackedVector3Array).size() >= 2:
				var pts: PackedVector3Array = pts_v as PackedVector3Array
				for k: int in range(mini(pts.size() - 1, 8)):
					vfx.spawn_lightning_arc(pts[k], pts[k + 1], Color(0.42, 0.96, 1.0))
			vfx.spawn_element_fx(VoxelTypes.Element.LIGHTNING, "arc", pos, 1.3)
			aud.play_conduit_surge(pos)
			cam.add_trauma(0.20)
		"collapse_crush":
			var mass: int = int(ev.get("mass", ev.get("falling_mass", 40)))
			var rad: float = float(ev.get("radius", 4.0))
			vfx.spawn_shockwave_ripple(pos, clampf(rad * 1.6, 4.5, 10.5))
			vfx.spawn_collapse_dust_vents(pos, 6.5, mass)
			_forward_rubble(rubble, ev, pos, 13.5)
			aud.play_collapse_crush(mass, pos)
			cam.add_trauma(0.36)
			cam.add_fov_punch(1.35)
		_:
			return false
	return true


static func _forward_rubble(rubble: RubbleSimScript, ev: Dictionary, origin: Vector3, power: float) -> void:
	if rubble == null or not ev.has("rubble_positions"):
		return
	var rp: Variant = ev.get("rubble_positions")
	if rp is PackedVector3Array and not (rp as PackedVector3Array).is_empty():
		rubble.spawn_from_voxel_list(rp as PackedVector3Array, ev.get("rubble_colors", PackedColorArray()), origin, power)


func _sync_rockets(rockets: Array) -> void:
	for i: int in range(MAX_ROCKETS):
		var root: Node3D = _rocket_roots[i]
		if i >= rockets.size() or not (rockets[i] is Dictionary):
			root.visible = false
			continue
		var d: Dictionary = rockets[i] as Dictionary
		if not bool(d.get("active", false)):
			root.visible = false
			continue
		root.visible = true
		var pos: Vector3 = d.get("pos", Vector3.ZERO)
		var vel: Vector3 = d.get("vel", Vector3.FORWARD)
		root.position = pos
		if vel.length_squared() > 0.04:
			var dir: Vector3 = vel.normalized()
			var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.94 else Vector3.RIGHT
			root.basis = Basis.looking_at(dir, up_ref)
		var flick: float = 0.82 + 0.36 * absf(sin(_time * 48.0 + float(i) * 2.1))
		_rocket_flames[i].scale = Vector3(1.0, flick, 1.0)


func _sync_cranes(cranes: Array) -> void:
	for i: int in range(MAX_CRANES):
		var root: Node3D = _crane_roots[i]
		if i >= cranes.size() or not (cranes[i] is Dictionary):
			root.visible = false
			continue
		var d: Dictionary = cranes[i] as Dictionary
		if not bool(d.get("active", false)):
			root.visible = false
			continue
		root.visible = true
		var anchor: Vector3 = d.get("anchor", d.get("pivot", Vector3.ZERO))
		var bob_pos: Vector3 = d.get("bob_pos", d.get("pos", anchor + Vector3(0.0, -5.0, 0.0)))
		var snapped: bool = bool(d.get("snapped", d.get("swinging", false)))
		var bob: Node3D = _crane_bobs[i]
		bob.position = bob_pos
		var delta: Vector3 = bob_pos - anchor
		var dist: float = maxf(0.25, delta.length())
		var cable: MeshInstance3D = _crane_cables[i]
		cable.visible = true
		cable.position = (anchor + bob_pos) * 0.5
		var dir: Vector3 = delta / dist
		var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		cable.basis = Basis.looking_at(dir, up_ref) * Basis.from_scale(Vector3(1.0, 1.0, dist))
		bob.basis = Basis.looking_at(dir, up_ref) if snapped else Basis.IDENTITY


func _sync_surges(surges: Array) -> void:
	if _surge_mm == null:
		return
	var write_n: int = 0
	for item: Variant in surges:
		if write_n >= MAX_SURGES:
			break
		if not (item is Dictionary):
			continue
		var d: Dictionary = item as Dictionary
		if d.has("active") and not bool(d["active"]):
			continue
		var pos: Vector3 = d.get("pos", Vector3.ZERO)
		var pulse: float = 0.72 + 0.42 * absf(sin(_time * 28.0 + float(write_n) * 0.9))
		var sc: float = clampf(float(d.get("intensity", 1.0)), 0.5, 1.8) * pulse
		_surge_mm.set_instance_transform(write_n, Transform3D(Basis.IDENTITY * sc, pos))
		var col: Color = Color(0.32, 0.96, 1.0, 0.92).lerp(Color(1.0, 0.88, 0.28, 0.96), 0.5 * pulse)
		_surge_mm.set_instance_color(write_n, col)
		write_n += 1
	_surge_mm.visible_instance_count = write_n


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_build_rocket_pool()
	_build_crane_pool()
	_build_surge_pool()


func _build_rocket_pool() -> void:
	var body_cyl := CylinderMesh.new()
	body_cyl.top_radius = 0.34
	body_cyl.bottom_radius = 0.36
	body_cyl.height = 1.45
	body_cyl.radial_segments = 8
	var band_cyl := CylinderMesh.new()
	band_cyl.top_radius = 0.38
	band_cyl.bottom_radius = 0.38
	band_cyl.height = 0.22
	band_cyl.radial_segments = 8
	var flame_cyl := CylinderMesh.new()
	flame_cyl.top_radius = 0.36
	flame_cyl.bottom_radius = 0.06
	flame_cyl.height = 1.25
	flame_cyl.radial_segments = 6

	var red_mat := StandardMaterial3D.new()
	red_mat.albedo_color = Color(0.88, 0.16, 0.14)
	red_mat.metallic = 0.45
	red_mat.roughness = 0.38
	var band_mat := StandardMaterial3D.new()
	band_mat.albedo_color = Color(1.0, 0.80, 0.16)
	band_mat.emission_enabled = true
	band_mat.emission = Color(1.0, 0.65, 0.12)
	band_mat.emission_energy_multiplier = 1.4
	var flame_mat := StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flame_mat.albedo_color = Color(1.0, 0.78, 0.22, 0.92)

	for i: int in range(MAX_ROCKETS):
		var root := Node3D.new()
		root.name = "RocketTank_%d" % i
		root.visible = false
		add_child(root)
		_rocket_roots.append(root)

		var body := _add_mi(root, body_cyl, red_mat, "TankCylinder")
		body.rotation.x = PI * 0.5
		var band := _add_mi(root, band_cyl, band_mat, "HazardBand")
		band.rotation.x = PI * 0.5
		band.position.z = -0.25
		var flame := _add_mi(root, flame_cyl, flame_mat, "ExhaustFlame")
		flame.rotation.x = -PI * 0.5
		flame.position.z = 1.25
		_rocket_flames.append(flame)


func _build_crane_pool() -> void:
	var cable_box := BoxMesh.new()
	cable_box.size = Vector3(0.14, 0.14, 1.0)
	var bob_box := BoxMesh.new()
	bob_box.size = Vector3(1.30, 1.30, 1.30)
	var stripe_box := BoxMesh.new()
	stripe_box.size = Vector3(1.38, 0.28, 1.38)

	var cable_mat := StandardMaterial3D.new()
	cable_mat.albedo_color = Color(0.55, 0.58, 0.64)
	cable_mat.metallic = 0.78
	cable_mat.roughness = 0.35
	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.24, 0.27, 0.32)
	steel_mat.metallic = 0.72
	steel_mat.roughness = 0.42
	var hazard_mat := StandardMaterial3D.new()
	hazard_mat.albedo_color = Color(0.98, 0.78, 0.12)
	hazard_mat.roughness = 0.45

	for i: int in range(MAX_CRANES):
		var root := Node3D.new()
		root.name = "WreckingCrane_%d" % i
		root.visible = false
		add_child(root)
		_crane_roots.append(root)

		var cable := _add_mi(root, cable_box, cable_mat, "CraneCable")
		_crane_cables.append(cable)

		var bob := Node3D.new()
		bob.name = "CraneCounterweight"
		root.add_child(bob)
		_add_mi(bob, bob_box, steel_mat, "WeightCore")
		_add_mi(bob, stripe_box, hazard_mat, "HazardCollar")
		_crane_bobs.append(bob)


func _build_surge_pool() -> void:
	var surge_box := BoxMesh.new()
	surge_box.size = Vector3(0.62, 0.62, 0.62)
	var s_mat := StandardMaterial3D.new()
	s_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	s_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	s_mat.vertex_color_use_as_albedo = true
	s_mat.albedo_color = Color.WHITE
	surge_box.material = s_mat

	_surge_mm = MultiMesh.new()
	_surge_mm.transform_format = MultiMesh.TRANSFORM_3D
	_surge_mm.use_colors = true
	_surge_mm.mesh = surge_box
	_surge_mm.instance_count = MAX_SURGES
	_surge_mm.visible_instance_count = 0

	_surge_inst = MultiMeshInstance3D.new()
	_surge_inst.name = "ConduitSurgeMM"
	_surge_inst.multimesh = _surge_mm
	_surge_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_surge_inst.custom_aabb = AABB(Vector3(-28.0, -2.0, -68.0), Vector3(56.0, 38.0, 86.0))
	add_child(_surge_inst)


static func _add_mi(parent: Node3D, mesh: Mesh, mat: Material, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
