class_name DebrisVfx
extends Node3D

## Destruction VFX pipeline (procedural GPU particles & pooled MultiMeshes):
## - Opaque billowing voxel cube smoke & dust plumes (0 alpha overdraw, +Y/-Z drift, 3.5u player exclusion)
## - Flying HDR voxel embers, material splinter chips, and voxel fire flame tongues
## - Pooled 192-segment cubic zigzag chain-lightning MultiMesh (1 draw call)
## - 6 pooled shadow-off transient blast OmniLight3Ds (180-240ms crevice illumination)
## - Pooled cubic fireball core flashes + octagonal Core/Meteor rings
## - Boot-dust puffs for articulated PlayerRig + delegation to VoxelRubbleSim.

const VoxelRubbleSimScript := preload("res://scripts/view/voxel_rubble_sim.gd")
const UpgradeTierVisualsScript := preload("res://scripts/view/upgrade_tier_visuals.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")

const MAX_BLAST_LIGHTS: int = 6
const MAX_ARC_SEGMENTS: int = 256
const MAX_FLASH_CORES: int = 8
const MAX_SHOCKWAVES: int = 12
const MAX_ORBITAL_BEAMS: int = 2
const SMOKE_PLAYER_EXCLUSION_SQ: float = 3.5 * 3.5
const ELEM_POISON: int = 4
const ELEM_VOID: int = 5
const VOID_CORE := Color(0.70, 0.44, 1.0, 1.0)
const VOID_DEEP := Color(0.20, 0.06, 0.38, 1.0)
const VOID_RIM := Color(0.92, 0.80, 1.0, 1.0)

const EMIT_FLAGS: int = (
	GPUParticles3D.EMIT_FLAG_POSITION
	| GPUParticles3D.EMIT_FLAG_VELOCITY
	| GPUParticles3D.EMIT_FLAG_COLOR
	| GPUParticles3D.EMIT_FLAG_ROTATION_SCALE
)

var _rng := RandomNumberGenerator.new()
var _initialized: bool = false
var _player_guard_pos: Vector3 = Vector3(0.0, 1.5, 2.0)
var _rubble_sim: VoxelRubbleSimScript = null
var _max_lights_allowed: int = MAX_BLAST_LIGHTS
var _quality_scale: float = 1.0
var _debris_density: float = 1.0
var _flash_intensity: float = 1.0

# 7 GPU particle systems (zero runtime node allocs, cast_shadow OFF)
var _smoke_gpu: GPUParticles3D
var _shard_gpu: GPUParticles3D
var _ember_gpu: GPUParticles3D
var _fire_gpu: GPUParticles3D
var _wood_gpu: GPUParticles3D
var _glass_gpu: GPUParticles3D
var _spark_gpu: GPUParticles3D

# Pooled shadow-off transient blast OmniLight3D bank
var _blast_lights: Array[OmniLight3D] = []
var _light_age: PackedFloat32Array = PackedFloat32Array()
var _light_inv_dur: PackedFloat32Array = PackedFloat32Array()
var _light_peak: PackedFloat32Array = PackedFloat32Array()
var _light_active: PackedByteArray = PackedByteArray()
var _active_light_count: int = 0
var _light_cursor: int = 0

# Pooled cubic zigzag chain-lightning MultiMesh (1 draw call)
var _arc_mm: MultiMesh
var _arc_inst: MultiMeshInstance3D
var _arc_a: PackedVector3Array = PackedVector3Array()
var _arc_b: PackedVector3Array = PackedVector3Array()
var _arc_thick: PackedFloat32Array = PackedFloat32Array()
var _arc_age: PackedFloat32Array = PackedFloat32Array()
var _arc_inv_dur: PackedFloat32Array = PackedFloat32Array()
var _arc_color: PackedColorArray = PackedColorArray()
var _arc_active: int = 0

# Pooled cubic fireball core flashes (1 draw call, <= 140ms)
var _flash_mm: MultiMesh
var _flash_inst: MultiMeshInstance3D
var _flash_pos: PackedVector3Array = PackedVector3Array()
var _flash_max_sc: PackedFloat32Array = PackedFloat32Array()
var _flash_age: PackedFloat32Array = PackedFloat32Array()
var _flash_inv_dur: PackedFloat32Array = PackedFloat32Array()
var _flash_color: PackedColorArray = PackedColorArray()
var _flash_active: int = 0

# Selective crisp octagonal shockwave rings (ONLY for Core shatter & Sweet-Spot / Meteor hits)
var _rings: Array[MeshInstance3D] = []
var _ring_mats: Array[StandardMaterial3D] = []
var _ring_age: PackedFloat32Array = PackedFloat32Array()
var _ring_inv_dur: PackedFloat32Array = PackedFloat32Array()
var _ring_max_radius: PackedFloat32Array = PackedFloat32Array()
var _ring_active: PackedByteArray = PackedByteArray()
var _active_ring_count: int = 0
var _ring_cursor: int = 0

# Colossal sky-piercing Orbital Wrecking Beam columns (2 pooled)
var _beams: Array[MeshInstance3D] = []
var _beam_mats: Array[StandardMaterial3D] = []
var _beam_age: PackedFloat32Array = PackedFloat32Array()
var _beam_inv_dur: PackedFloat32Array = PackedFloat32Array()
var _beam_active: PackedByteArray = PackedByteArray()
var _active_beam_count: int = 0
var _beam_cursor: int = 0

# Pooled 3D Demolition Finisher Target Beacon (hidden & 0 draw calls when inactive)
var _finisher_beacon: Node3D
var _finisher_ring: MeshInstance3D
var _finisher_ring_mat: StandardMaterial3D
var _finisher_needle: MeshInstance3D
var _finisher_needle_mat: StandardMaterial3D
var _finisher_dust_accum: float = 0.0

# Pooled 3D Golden Opportunity Target Beacon (hidden & 0 draw calls when inactive)
var _opp_beacon: Node3D
var _opp_diamond: MeshInstance3D
var _opp_diamond_mat: StandardMaterial3D
var _opp_halo: MeshInstance3D
var _opp_halo_mat: StandardMaterial3D
var _opp_kind_cached: int = -1
var _power_visual_tier: int = 0

var _time: float = 0.0


func _ready() -> void:
	_ensure_initialized()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_rng.randomize()

	_setup_gpu_particles()
	_setup_blast_lights()
	_setup_lightning_arcs()
	_setup_flash_cores()
	_setup_shockwaves()
	_setup_orbital_beams()
	_setup_finisher_beacon()
	_setup_opportunity_beacon()


func set_rubble_sim(sim_node: Node) -> void:
	_rubble_sim = sim_node as VoxelRubbleSimScript


func set_player_guard_pos(pos: Vector3) -> void:
	_player_guard_pos = pos


func set_power_visual_tier(tier: int) -> void:
	_power_visual_tier = clampi(tier, 0, 5)


func get_power_visual_tier() -> int:
	return _power_visual_tier


var _reduced_motion: bool = false


func set_vfx_scales(debris_scale: float, flash_scale: float) -> void:
	_debris_density = clampf(debris_scale, 0.25, 1.0)
	_flash_intensity = clampf(flash_scale, 0.0, 1.0)
	_refresh_dust_lifetime()


func set_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled
	_refresh_dust_lifetime()


func get_dust_settle_lifetime() -> float:
	if _reduced_motion:
		return 3.2
	return lerpf(4.5, 6.8, _debris_density)


func _refresh_dust_lifetime() -> void:
	if _smoke_gpu != null:
		_smoke_gpu.lifetime = get_dust_settle_lifetime()


func get_debris_density() -> float:
	return _debris_density


func get_flash_intensity() -> float:
	return _flash_intensity


func set_quality_tier(tier: int) -> void:
	_ensure_initialized()
	match tier:
		0:
			_quality_scale = 0.55
			_max_lights_allowed = 3
		1:
			_quality_scale = 0.85
			_max_lights_allowed = 6
		_:
			_quality_scale = 1.0
			_max_lights_allowed = MAX_BLAST_LIGHTS


func _setup_gpu_particles() -> void:
	var arena_aabb := AABB(Vector3(-28.0, -4.0, -60.0), Vector3(56.0, 38.0, 82.0))

	# 1. Soft Low-Poly Rounded Dust & Smoke Puffs (distinct from solid voxel rubble, gently expand then shrink to 0!)
	_smoke_gpu = GPUParticles3D.new()
	_smoke_gpu.name = "VoxelSmokePlumes"
	_smoke_gpu.amount = 768
	_smoke_gpu.lifetime = get_dust_settle_lifetime()
	_smoke_gpu.emitting = false
	_smoke_gpu.one_shot = false
	_smoke_gpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smoke_gpu.visibility_aabb = arena_aabb

	var smoke_proc := ParticleProcessMaterial.new()
	# Gentle buoyant upward drift so masonry dust clouds linger softly and shrink away
	smoke_proc.gravity = Vector3(0.0, 1.15, -0.45)
	smoke_proc.damping_min = 2.8
	smoke_proc.damping_max = 4.4
	smoke_proc.angular_velocity_min = -65.0
	smoke_proc.angular_velocity_max = 65.0
	smoke_proc.scale_min = 0.68
	smoke_proc.scale_max = 1.22

	var smoke_scale_curve := Curve.new()
	smoke_scale_curve.add_point(Vector2(0.0, 0.52))
	smoke_scale_curve.add_point(Vector2(0.18, 1.38))
	smoke_scale_curve.add_point(Vector2(0.46, 1.18))
	smoke_scale_curve.add_point(Vector2(0.76, 0.58))
	smoke_scale_curve.add_point(Vector2(1.0, 0.0))
	var smoke_curve_tex := CurveTexture.new()
	smoke_curve_tex.curve = smoke_scale_curve
	smoke_proc.scale_curve = smoke_curve_tex

	# Dark soot -> warm grey dissipation ramp
	var smoke_grad := Gradient.new()
	smoke_grad.offsets = PackedFloat32Array([0.0, 0.18, 0.65, 1.0])
	smoke_grad.colors = PackedColorArray([
		Color(0.32, 0.30, 0.30, 1.0),
		Color(0.58, 0.56, 0.56, 1.0),
		Color(0.86, 0.85, 0.84, 1.0),
		Color(0.95, 0.94, 0.93, 1.0),
	])
	var smoke_grad_tex := GradientTexture1D.new()
	smoke_grad_tex.gradient = smoke_grad
	smoke_proc.color_ramp = smoke_grad_tex
	_smoke_gpu.process_material = smoke_proc

	var smoke_mesh := SphereMesh.new()
	smoke_mesh.radius = 0.22
	smoke_mesh.height = 0.44
	smoke_mesh.radial_segments = 6
	smoke_mesh.rings = 3
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.vertex_color_use_as_albedo = true
	smoke_mat.roughness = 0.96
	smoke_mat.metallic = 0.0
	smoke_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	smoke_mesh.material = smoke_mat
	_smoke_gpu.draw_pass_1 = smoke_mesh
	add_child(_smoke_gpu)

	# 2. Fast Material Splinter Micro-Chips (lit matte cubes)
	_shard_gpu = GPUParticles3D.new()
	_shard_gpu.name = "VoxelSplinterChips"
	_shard_gpu.amount = 768
	_shard_gpu.lifetime = 0.68
	_shard_gpu.emitting = false
	_shard_gpu.one_shot = false
	_shard_gpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shard_gpu.visibility_aabb = arena_aabb

	var shard_proc := ParticleProcessMaterial.new()
	shard_proc.gravity = Vector3(0.0, -24.0, 0.0)
	shard_proc.damping_min = 0.4
	shard_proc.damping_max = 1.3
	shard_proc.angular_velocity_min = -420.0
	shard_proc.angular_velocity_max = 420.0
	shard_proc.scale_min = 0.60
	shard_proc.scale_max = 1.25
	var shard_curve := Curve.new()
	shard_curve.add_point(Vector2(0.0, 1.0))
	shard_curve.add_point(Vector2(0.68, 0.86))
	shard_curve.add_point(Vector2(1.0, 0.0))
	var shard_curve_tex := CurveTexture.new()
	shard_curve_tex.curve = shard_curve
	shard_proc.scale_curve = shard_curve_tex
	_shard_gpu.process_material = shard_proc

	var shard_mesh := BoxMesh.new()
	shard_mesh.size = Vector3(0.155, 0.155, 0.155)
	var shard_mat := StandardMaterial3D.new()
	shard_mat.vertex_color_use_as_albedo = true
	shard_mat.roughness = 0.78
	shard_mat.metallic = 0.08
	shard_mesh.material = shard_mat
	_shard_gpu.draw_pass_1 = shard_mesh
	add_child(_shard_gpu)

	_setup_ember_and_fire_particles(arena_aabb)
	_setup_material_debris_particles(arena_aabb)


func _setup_material_debris_particles(arena_aabb: AABB) -> void:
	# 5. Splintering Timber (thin elongated tumbling wood planks)
	_wood_gpu = GPUParticles3D.new()
	_wood_gpu.name = "VoxelTimberSplinters"
	_wood_gpu.amount = 256
	_wood_gpu.lifetime = 0.95
	_wood_gpu.emitting = false
	_wood_gpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wood_gpu.visibility_aabb = arena_aabb
	var wp := ParticleProcessMaterial.new()
	wp.gravity = Vector3(0.0, -22.0, 0.0)
	wp.damping_min = 0.5; wp.damping_max = 1.4
	wp.angular_velocity_min = -540.0; wp.angular_velocity_max = 540.0
	wp.scale_min = 0.72; wp.scale_max = 1.25
	var wc := Curve.new()
	wc.add_point(Vector2(0.0, 1.0)); wc.add_point(Vector2(0.75, 0.90)); wc.add_point(Vector2(1.0, 0.0))
	var wct := CurveTexture.new(); wct.curve = wc; wp.scale_curve = wct
	_wood_gpu.process_material = wp
	var wm := BoxMesh.new(); wm.size = Vector3(0.68, 0.13, 0.09)
	var wmat := StandardMaterial3D.new(); wmat.vertex_color_use_as_albedo = true; wmat.roughness = 0.85
	wm.material = wmat; _wood_gpu.draw_pass_1 = wm
	add_child(_wood_gpu)

	# 6. Shattering Glass (thin glinting translucent panes)
	_glass_gpu = GPUParticles3D.new()
	_glass_gpu.name = "VoxelGlassPanes"
	_glass_gpu.amount = 256
	_glass_gpu.lifetime = 0.88
	_glass_gpu.emitting = false
	_glass_gpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glass_gpu.visibility_aabb = arena_aabb
	var gp := ParticleProcessMaterial.new()
	gp.gravity = Vector3(0.0, -20.0, 0.0)
	gp.damping_min = 0.4; gp.damping_max = 1.1
	gp.angular_velocity_min = -620.0; gp.angular_velocity_max = 620.0
	gp.scale_min = 0.65; gp.scale_max = 1.20
	gp.scale_curve = wct
	_glass_gpu.process_material = gp
	var gm := BoxMesh.new(); gm.size = Vector3(0.38, 0.34, 0.05)
	var gmat := StandardMaterial3D.new()
	gmat.vertex_color_use_as_albedo = true; gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.roughness = 0.08; gmat.metallic = 0.18; gmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	gm.material = gmat; _glass_gpu.draw_pass_1 = gm
	add_child(_glass_gpu)

	# 7. Hot Fast Machinery / Steel Sparks (shooting off steel armor & spinning rotors)
	_spark_gpu = GPUParticles3D.new()
	_spark_gpu.name = "VoxelMetalSparks"
	_spark_gpu.amount = 384
	_spark_gpu.lifetime = 0.58
	_spark_gpu.emitting = false
	_spark_gpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spark_gpu.visibility_aabb = arena_aabb
	var sp := ParticleProcessMaterial.new()
	sp.gravity = Vector3(0.0, -15.0, 0.0)
	sp.damping_min = 0.9; sp.damping_max = 2.2
	sp.angular_velocity_min = -320.0; sp.angular_velocity_max = 320.0
	sp.scale_min = 0.70; sp.scale_max = 1.35
	var sg := Gradient.new()
	sg.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	sg.colors = PackedColorArray([Color(1.0, 0.98, 0.86, 1.0), Color(1.0, 0.64, 0.18, 1.0), Color(0.92, 0.24, 0.04, 1.0)])
	var sgt := GradientTexture1D.new(); sgt.gradient = sg; sp.color_ramp = sgt
	_spark_gpu.process_material = sp
	var sm := BoxMesh.new(); sm.size = Vector3(0.055, 0.055, 0.30)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.vertex_color_use_as_albedo = true; smat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sm.material = smat; _spark_gpu.draw_pass_1 = sm
	add_child(_spark_gpu)


func _setup_ember_and_fire_particles(arena_aabb: AABB) -> void:
	# 3. Bright Flying HDR Voxel Embers & Sparks
	_ember_gpu = GPUParticles3D.new()
	_ember_gpu.name = "VoxelEmberParticles"
	_ember_gpu.amount = 512
	_ember_gpu.lifetime = 1.02
	_ember_gpu.emitting = false
	_ember_gpu.one_shot = false
	_ember_gpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ember_gpu.visibility_aabb = arena_aabb

	var ember_proc := ParticleProcessMaterial.new()
	ember_proc.gravity = Vector3(0.0, -7.5, 0.0)
	ember_proc.damping_min = 1.8
	ember_proc.damping_max = 4.2
	ember_proc.angular_velocity_min = -240.0
	ember_proc.angular_velocity_max = 240.0
	ember_proc.scale_min = 0.65
	ember_proc.scale_max = 1.45
	var ember_curve := Curve.new()
	ember_curve.add_point(Vector2(0.0, 1.15))
	ember_curve.add_point(Vector2(0.45, 0.85))
	ember_curve.add_point(Vector2(1.0, 0.0))
	var ember_curve_tex := CurveTexture.new()
	ember_curve_tex.curve = ember_curve
	ember_proc.scale_curve = ember_curve_tex
	_ember_gpu.process_material = ember_proc

	var ember_mesh := BoxMesh.new()
	ember_mesh.size = Vector3(0.085, 0.085, 0.22)
	var ember_mat := StandardMaterial3D.new()
	ember_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ember_mat.vertex_color_use_as_albedo = true
	ember_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ember_mesh.material = ember_mat
	_ember_gpu.draw_pass_1 = ember_mesh
	add_child(_ember_gpu)

	# 4. Voxel Fire Flame Tongues & Blinding Fireball Core Cubes
	_fire_gpu = GPUParticles3D.new()
	_fire_gpu.name = "VoxelFireFlames"
	_fire_gpu.amount = 256
	_fire_gpu.lifetime = 0.42
	_fire_gpu.emitting = false
	_fire_gpu.one_shot = false
	_fire_gpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fire_gpu.visibility_aabb = arena_aabb

	var fire_proc := ParticleProcessMaterial.new()
	fire_proc.gravity = Vector3(0.0, 6.2, 0.0)
	fire_proc.damping_min = 2.4
	fire_proc.damping_max = 4.0
	fire_proc.angular_velocity_min = -180.0
	fire_proc.angular_velocity_max = 180.0
	fire_proc.scale_min = 0.75
	fire_proc.scale_max = 1.45
	var fire_curve := Curve.new()
	fire_curve.add_point(Vector2(0.0, 0.85))
	fire_curve.add_point(Vector2(0.25, 1.35))
	fire_curve.add_point(Vector2(1.0, 0.0))
	var fire_curve_tex := CurveTexture.new()
	fire_curve_tex.curve = fire_curve
	fire_proc.scale_curve = fire_curve_tex

	var fire_grad := Gradient.new()
	fire_grad.offsets = PackedFloat32Array([0.0, 0.25, 0.65, 1.0])
	fire_grad.colors = PackedColorArray([
		Color(1.0, 0.96, 0.76, 1.0),
		Color(1.0, 0.62, 0.14, 1.0),
		Color(0.95, 0.22, 0.05, 1.0),
		Color(0.28, 0.08, 0.04, 1.0),
	])
	var fire_grad_tex := GradientTexture1D.new()
	fire_grad_tex.gradient = fire_grad
	fire_proc.color_ramp = fire_grad_tex
	_fire_gpu.process_material = fire_proc

	var fire_mesh := BoxMesh.new()
	fire_mesh.size = Vector3(0.30, 0.30, 0.30)
	var fire_mat := StandardMaterial3D.new()
	fire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire_mat.vertex_color_use_as_albedo = true
	fire_mesh.material = fire_mat
	_fire_gpu.draw_pass_1 = fire_mesh
	add_child(_fire_gpu)


func _setup_blast_lights() -> void:
	_light_age.resize(MAX_BLAST_LIGHTS)
	_light_inv_dur.resize(MAX_BLAST_LIGHTS)
	_light_peak.resize(MAX_BLAST_LIGHTS)
	_light_active.resize(MAX_BLAST_LIGHTS)
	_light_active.fill(0)
	_active_light_count = 0

	for i: int in range(MAX_BLAST_LIGHTS):
		var omni := OmniLight3D.new()
		omni.name = "BlastOmniLight_%d" % i
		omni.shadow_enabled = false
		omni.omni_range = 10.0
		omni.omni_attenuation = 1.55
		omni.light_energy = 0.0
		omni.visible = false
		add_child(omni)
		_blast_lights.append(omni)


func _setup_lightning_arcs() -> void:
	_arc_a.resize(MAX_ARC_SEGMENTS)
	_arc_b.resize(MAX_ARC_SEGMENTS)
	_arc_thick.resize(MAX_ARC_SEGMENTS)
	_arc_age.resize(MAX_ARC_SEGMENTS)
	_arc_inv_dur.resize(MAX_ARC_SEGMENTS)
	_arc_color.resize(MAX_ARC_SEGMENTS)
	_arc_active = 0

	var seg_box := BoxMesh.new()
	seg_box.size = Vector3(1.0, 1.0, 1.0)
	var seg_mat := StandardMaterial3D.new()
	seg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	seg_mat.vertex_color_use_as_albedo = true
	seg_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	seg_box.material = seg_mat

	_arc_mm = MultiMesh.new()
	_arc_mm.transform_format = MultiMesh.TRANSFORM_3D
	_arc_mm.use_colors = true
	_arc_mm.mesh = seg_box
	_arc_mm.instance_count = MAX_ARC_SEGMENTS
	_arc_mm.visible_instance_count = 0

	_arc_inst = MultiMeshInstance3D.new()
	_arc_inst.name = "ChainLightningArcs"
	_arc_inst.multimesh = _arc_mm
	_arc_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc_inst.custom_aabb = AABB(Vector3(-26.0, -2.0, -58.0), Vector3(52.0, 34.0, 78.0))
	add_child(_arc_inst)


func _setup_flash_cores() -> void:
	_flash_pos.resize(MAX_FLASH_CORES)
	_flash_max_sc.resize(MAX_FLASH_CORES)
	_flash_age.resize(MAX_FLASH_CORES)
	_flash_inv_dur.resize(MAX_FLASH_CORES)
	_flash_color.resize(MAX_FLASH_CORES)
	_flash_active = 0

	var core_box := BoxMesh.new()
	core_box.size = Vector3.ONE
	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.vertex_color_use_as_albedo = true
	core_box.material = core_mat

	_flash_mm = MultiMesh.new()
	_flash_mm.transform_format = MultiMesh.TRANSFORM_3D
	_flash_mm.use_colors = true
	_flash_mm.mesh = core_box
	_flash_mm.instance_count = MAX_FLASH_CORES
	_flash_mm.visible_instance_count = 0

	_flash_inst = MultiMeshInstance3D.new()
	_flash_inst.name = "BlastFlashCores"
	_flash_inst.multimesh = _flash_mm
	_flash_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_inst.custom_aabb = AABB(Vector3(-26.0, -2.0, -58.0), Vector3(52.0, 34.0, 78.0))
	add_child(_flash_inst)


func _setup_shockwaves() -> void:
	_ring_age.resize(MAX_SHOCKWAVES)
	_ring_inv_dur.resize(MAX_SHOCKWAVES)
	_ring_max_radius.resize(MAX_SHOCKWAVES)
	_ring_active.resize(MAX_SHOCKWAVES)
	_ring_active.fill(0)
	_active_ring_count = 0

	# Crisp 8-sided voxelized octagonal ring (zero smooth arcade tori!)
	var oct_ring := TorusMesh.new()
	oct_ring.inner_radius = 0.85
	oct_ring.outer_radius = 1.0
	oct_ring.rings = 8
	oct_ring.ring_segments = 4

	for i: int in range(MAX_SHOCKWAVES):
		_ring_age[i] = 1.0
		_ring_inv_dur[i] = 1.0 / 0.34
		_ring_max_radius[i] = 2.0

		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_color = Color(1.0, 0.85, 0.35, 0.0)

		var mi := MeshInstance3D.new()
		mi.name = "VoxelShockRing_%d" % i
		mi.mesh = oct_ring
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)

		_rings.append(mi)
		_ring_mats.append(mat)


func _setup_orbital_beams() -> void:
	_beam_age.resize(MAX_ORBITAL_BEAMS)
	_beam_inv_dur.resize(MAX_ORBITAL_BEAMS)
	_beam_active.resize(MAX_ORBITAL_BEAMS)
	_beam_active.fill(0)
	_active_beam_count = 0

	var col_box := BoxMesh.new()
	col_box.size = Vector3(1.0, 56.0, 1.0)
	for i: int in range(MAX_ORBITAL_BEAMS):
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(1.0, 0.88, 0.35, 0.0)

		var mi := MeshInstance3D.new()
		mi.name = "OrbitalBeam_%d" % i
		mi.mesh = col_box
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_beams.append(mi)
		_beam_mats.append(mat)


func _setup_finisher_beacon() -> void:
	_finisher_beacon = Node3D.new()
	_finisher_beacon.name = "FinisherTargetBeacon"
	_finisher_beacon.visible = false
	add_child(_finisher_beacon)

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.15
	ring_mesh.outer_radius = 1.44
	ring_mesh.rings = 8
	ring_mesh.ring_segments = 4
	_finisher_ring_mat = StandardMaterial3D.new()
	_finisher_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_finisher_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_finisher_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_finisher_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_finisher_ring_mat.albedo_color = Color(1.0, 0.84, 0.22, 0.90)
	_finisher_ring = MeshInstance3D.new()
	_finisher_ring.name = "FinisherRing"
	_finisher_ring.mesh = ring_mesh
	_finisher_ring.material_override = _finisher_ring_mat
	_finisher_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_finisher_beacon.add_child(_finisher_ring)

	var needle_mesh := BoxMesh.new()
	needle_mesh.size = Vector3(0.24, 11.5, 0.24)
	_finisher_needle_mat = StandardMaterial3D.new()
	_finisher_needle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_finisher_needle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_finisher_needle_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_finisher_needle_mat.albedo_color = Color(1.0, 0.36, 0.86, 0.65)
	_finisher_needle = MeshInstance3D.new()
	_finisher_needle.name = "FinisherNeedle"
	_finisher_needle.mesh = needle_mesh
	_finisher_needle.material_override = _finisher_needle_mat
	_finisher_needle.position = Vector3(0.0, 5.75, 0.0)
	_finisher_needle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_finisher_beacon.add_child(_finisher_needle)


func _setup_opportunity_beacon() -> void:
	_opp_beacon = Node3D.new()
	_opp_beacon.name = "GoldenOpportunityBeacon"
	_opp_beacon.visible = false
	add_child(_opp_beacon)

	var dia_mesh := SphereMesh.new()
	dia_mesh.radius = 0.85
	dia_mesh.height = 1.95
	dia_mesh.radial_segments = 4
	dia_mesh.rings = 2
	_opp_diamond_mat = StandardMaterial3D.new()
	_opp_diamond_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_opp_diamond_mat.albedo_color = Color(1.0, 0.88, 0.22)
	_opp_diamond_mat.emission_enabled = true
	_opp_diamond_mat.emission = Color(1.0, 0.84, 0.16)
	_opp_diamond_mat.emission_energy_multiplier = 2.6
	_opp_diamond = MeshInstance3D.new()
	_opp_diamond.name = "OpportunityDiamond"
	_opp_diamond.mesh = dia_mesh
	_opp_diamond.material_override = _opp_diamond_mat
	_opp_diamond.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_opp_beacon.add_child(_opp_diamond)

	var halo_mesh := TorusMesh.new()
	halo_mesh.inner_radius = 1.45
	halo_mesh.outer_radius = 1.72
	halo_mesh.rings = 8
	halo_mesh.ring_segments = 4
	_opp_halo_mat = StandardMaterial3D.new()
	_opp_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_opp_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_opp_halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_opp_halo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_opp_halo_mat.albedo_color = Color(1.0, 0.88, 0.22, 0.88)
	_opp_halo = MeshInstance3D.new()
	_opp_halo.name = "OpportunityTimerHalo"
	_opp_halo.mesh = halo_mesh
	_opp_halo.material_override = _opp_halo_mat
	_opp_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_opp_beacon.add_child(_opp_halo)


func warm_up() -> void:
	_ensure_initialized()
	var offscreen := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.01), Vector3(0.0, -45.0, 8.0))
	_smoke_gpu.emit_particle(offscreen, Vector3.UP, Color(0.2, 0.2, 0.2), Color.BLACK, EMIT_FLAGS)
	_shard_gpu.emit_particle(offscreen, Vector3.UP, Color.WHITE, Color.BLACK, EMIT_FLAGS)
	_ember_gpu.emit_particle(offscreen, Vector3.UP, Color(1.0, 0.7, 0.2), Color.BLACK, EMIT_FLAGS)
	_fire_gpu.emit_particle(offscreen, Vector3.UP, Color(1.0, 0.6, 0.1), Color.BLACK, EMIT_FLAGS)
	_wood_gpu.emit_particle(offscreen, Vector3.UP, Color(0.65, 0.44, 0.22), Color.BLACK, EMIT_FLAGS)
	_glass_gpu.emit_particle(offscreen, Vector3.UP, Color(0.75, 0.95, 1.0, 0.72), Color.BLACK, EMIT_FLAGS)
	_spark_gpu.emit_particle(offscreen, Vector3.UP, Color(1.0, 0.92, 0.65), Color.BLACK, EMIT_FLAGS)


func clear_all() -> void:
	_ensure_initialized()
	_arc_active = 0
	_arc_mm.visible_instance_count = 0
	_flash_active = 0
	_flash_mm.visible_instance_count = 0
	if _active_light_count > 0:
		for i: int in range(MAX_BLAST_LIGHTS):
			if _light_active[i] != 0:
				_light_active[i] = 0
				_blast_lights[i].visible = false
				_blast_lights[i].light_energy = 0.0
		_active_light_count = 0
	if _active_ring_count > 0:
		for i: int in range(MAX_SHOCKWAVES):
			if _ring_active[i] != 0:
				_ring_active[i] = 0
				_rings[i].visible = false
		_active_ring_count = 0
	if _active_beam_count > 0:
		for i: int in range(MAX_ORBITAL_BEAMS):
			if _beam_active[i] != 0:
				_beam_active[i] = 0
				_beams[i].visible = false
		_active_beam_count = 0
	if _finisher_beacon != null:
		_finisher_beacon.visible = false
	_finisher_dust_accum = 0.0
	if _opp_beacon != null:
		_opp_beacon.visible = false
	_opp_kind_cached = -1


func spawn_brick_hit(pos: Vector3, color: Color, audio_mat: int = -1) -> void:
	_ensure_initialized()
	var bright := Color(
		minf(color.r * 1.4 + 0.35, 1.0),
		minf(color.g * 1.4 + 0.35, 1.0),
		minf(color.b * 1.4 + 0.35, 1.0),
		1.0
	)
	_emit_embers(pos, bright, _scaled_count(7), 6.2, 14.5)
	if audio_mat >= 0:
		spawn_material_debris(pos, color, audio_mat, 0.72)
	else:
		_emit_shards(pos, color, _scaled_count(6), 4.5, 11.5)
	_spawn_rubble_delegated(pos, color, 2, 6.2, 0.35, false)


func spawn_brick_break(pos: Vector3, color: Color, kind: int, audio_mat: int = -1) -> void:
	_ensure_initialized()
	var is_core: bool = (kind == VoxelTypes.BrickKind.CORE)
	var is_explosive: bool = (kind == VoxelTypes.BrickKind.EXPLOSIVE)

	var shard_count: int = _scaled_count(22 if is_core else 8)
	var ember_count: int = _scaled_count(28 if is_core else 6)
	if audio_mat >= 0 and not is_core:
		spawn_material_debris(pos, color, audio_mat, 1.0)
	else:
		_emit_shards(pos, color, shard_count, 7.0 if is_core else 5.5, 17.0 if is_core else 13.5)

	var ember_col: Color = Color(1.0, 0.45, 1.0, 1.0) if is_core else color.lightened(0.45)
	if is_explosive:
		ember_col = Color(1.0, 0.72, 0.22, 1.0)
	_emit_embers(pos, ember_col, ember_count, 7.5 if is_core else 6.0, 18.5 if is_core else 14.5)
	_spawn_rubble_delegated(pos, color, 8 if is_core else 3, 10.5 if is_core else 7.2, 0.45, is_explosive)

	# Soft rounded dust puff on standard masonry/wood breaks
	if not is_core and _can_spawn_smoke(pos):
		_emit_smoke_cubes(pos, color.lerp(Color(0.55, 0.52, 0.48), 0.65), 1, 1.0, 2.6, 0.62)

	if is_core:
		# Unmistakable Core shatter burst + bright magenta/cyan transient light + octagonal shockwave
		spawn_blast_light(pos, Color(1.0, 0.36, 0.96), 18.0, 8.2, 0.25)
		_spawn_flash_core(pos, 2.8, 0.14, Color(1.0, 0.75, 1.0))
		_spawn_shockwave(pos, Vector3.BACK, 5.8, 0.44, Color(1.0, 0.32, 0.94, 1.0))
		_spawn_shockwave(pos, Vector3.UP, 4.8, 0.38, Color(0.35, 0.98, 1.0, 0.92))


func spawn_material_debris(pos: Vector3, color: Color, audio_mat: int, intensity: float = 1.0) -> void:
	_ensure_initialized()
	var inten: float = clampf(intensity, 0.35, 2.2)
	match audio_mat:
		VoxelTypes.AudioMaterial.WOOD:
			_emit_wood_splinters(pos, color, _scaled_count(int(roundf(6.0 * inten))), 4.5, 12.5)
			if _can_spawn_smoke(pos):
				_emit_smoke_cubes(pos, Color(0.68, 0.56, 0.38), _scaled_count(int(roundf(2.0 * inten))), 0.9, 2.4, 0.55)
		VoxelTypes.AudioMaterial.GLASS:
			var g_col := Color(lerpf(color.r, 0.78, 0.45), lerpf(color.g, 0.95, 0.45), lerpf(color.b, 1.0, 0.45), 0.72)
			_emit_glass_panes(pos, g_col, _scaled_count(int(roundf(8.0 * inten))), 5.2, 13.5)
			_emit_metal_sparks(pos, Vector3.UP, Color(0.84, 0.98, 1.0), _scaled_count(int(roundf(4.0 * inten))), 6.0, 14.0)
		VoxelTypes.AudioMaterial.METAL:
			_emit_metal_sparks(pos, Vector3.UP, Color(1.0, 0.82, 0.38), _scaled_count(int(roundf(10.0 * inten))), 8.0, 19.5)
			_emit_shards(pos, color.darkened(0.25), _scaled_count(int(roundf(3.0 * inten))), 4.0, 10.0)
		_:
			_emit_shards(pos, color, _scaled_count(int(roundf(7.0 * inten))), 4.2, 11.2)
			if _can_spawn_smoke(pos):
				_emit_smoke_cubes(pos, color.lerp(Color(0.56, 0.52, 0.48), 0.6), _scaled_count(int(roundf(2.0 * inten))), 0.8, 2.2, 0.62)


func spawn_rotor_sparks(pos: Vector3, dir: Vector3 = Vector3.UP, count: int = 12, is_brass: bool = false) -> void:
	_ensure_initialized()
	var col: Color = Color(1.0, 0.86, 0.28) if is_brass else Color(1.0, 0.76, 0.32)
	_emit_metal_sparks(pos, dir, col, _scaled_count(count), 8.5, 22.0)
	_emit_embers(pos, col, _scaled_count(maxi(3, count / 3)), 6.0, 15.0)


func spawn_explosion(pos: Vector3, radius: float, element: int = VoxelTypes.Element.NONE) -> void:
	_ensure_initialized()
	var r: float = clampf(radius, 1.8, 9.5)

	# 1. Blinding core flash + transient OmniLight3D illuminating nearby voxel crevices for 230ms!
	var light_col := Color(1.0, 0.62, 0.20)
	var flash_col := Color(2.4, 1.55, 0.55)
	var smoke_base := Color(0.22, 0.21, 0.22)
	if element == VoxelTypes.Element.FROST:
		light_col = Color(0.42, 0.94, 1.0)
		flash_col = Color(1.4, 2.2, 2.6)
		smoke_base = Color(0.76, 0.90, 0.96)
	elif element == VoxelTypes.Element.LIGHTNING:
		light_col = Color(0.78, 0.42, 1.0)
		flash_col = Color(1.9, 1.3, 2.8)
		smoke_base = Color(0.36, 0.32, 0.46)
	elif element == ELEM_POISON:
		light_col = Color(0.24, 0.96, 0.34)
		flash_col = Color(0.75, 2.4, 0.85)
		smoke_base = Color(0.24, 0.42, 0.24)
	elif element == ELEM_VOID:
		light_col = VOID_CORE
		flash_col = Color(1.6, 0.9, 2.8)
		smoke_base = Color(0.16, 0.10, 0.24)

	spawn_blast_light(pos, light_col, r * 5.2, 11.2, 0.25)
	_spawn_flash_core(pos, r * 1.05, 0.14, flash_col * 1.25)
	_emit_metal_sparks(pos, Vector3.UP, Color(1.0, 0.88, 0.42), _scaled_count(clampi(int(r * 4.0), 8, 18)), 8.0, 22.0)
	if _power_visual_tier >= 2:
		var tier_mult: float = 1.0 + float(_power_visual_tier) * 0.15
		_spawn_shockwave(pos, Vector3.UP, clampf(r * 1.15 * tier_mult, 2.5, 11.5), 0.30, light_col)
		if _power_visual_tier >= 4:
			_spawn_shockwave(pos, Vector3.BACK, clampf(r * 1.35 * tier_mult, 3.2, 13.0), 0.36, light_col.lightened(0.28))

	# 2. Billowing opaque voxel cube smoke plume
	if _can_spawn_smoke(pos):
		var smoke_n: int = _scaled_count(clampi(int(r * 7.5), 14, 34))
		_emit_smoke_cubes(pos, smoke_base, smoke_n, 2.4, 5.5 + r * 1.1, clampf(0.85 + r * 0.14, 0.85, 1.55))

	# 3. Inner cubic fireball flames + glowing flying embers + jagged chips
	var fire_n: int = _scaled_count(clampi(int(r * 5.0), 10, 22))
	_emit_fire_cubes(pos, light_col, fire_n, 3.0, 8.5 + r * 1.3, 1.25)
	_emit_embers(pos, Color(1.0, 0.82, 0.28), _scaled_count(32), 9.0, 22.0)
	_emit_shards(pos, Color(0.22, 0.18, 0.16), _scaled_count(22), 8.0, 19.5)

	# 4. Wake settled rubble & spray fresh charred chunks via VoxelRubbleSim
	_spawn_rubble_delegated(pos, Color(0.24, 0.20, 0.18), 14, 15.0 + r * 1.6, r * 0.55, true)
	if _rubble_sim != null:
		_rubble_sim.wake_rubble_in_sphere(pos, r * 1.5, 13.5 + r)


func spawn_collapse_dust(pos: Vector3, count: int, spread_x: float, color: Color = Color(0.60, 0.56, 0.50)) -> void:
	_ensure_initialized()
	if not _can_spawn_smoke(pos):
		return
	var puffs: int = _scaled_count(clampi(int(sqrt(float(maxi(1, count))) * 2.2), 4, 18))
	for _i: int in range(puffs):
		var off := Vector3(
			_rng.randf_range(-spread_x * 0.5, spread_x * 0.5),
			_rng.randf_range(-0.3, 0.6),
			_rng.randf_range(-0.8, 0.8)
		)
		var p: Vector3 = pos + off
		if not _can_spawn_smoke(p):
			continue
		var dir := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.2, 0.9), _rng.randf_range(-0.8, 0.5)).normalized()
		var vel: Vector3 = dir * _rng.randf_range(1.5, 4.8)
		var sc: float = _rng.randf_range(0.85, 1.45)
		_smoke_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), p), vel, color, Color.BLACK, EMIT_FLAGS)


func emit_collapse_dust_cloud(
	pos: Vector3,
	radius: float = 3.5,
	color: Color = Color(0.62, 0.58, 0.52),
	count: int = 24
) -> void:
	_ensure_initialized()
	if not _can_spawn_smoke(pos):
		return
	var r: float = clampf(radius, 1.2, 10.0)
	var n: int = _scaled_count(clampi(count, 4, 34))
	for _i: int in range(n):
		var ang: float = _rng.randf_range(0.0, TAU)
		var dist: float = sqrt(_rng.randf()) * r
		var p: Vector3 = pos + Vector3(cos(ang) * dist, _rng.randf_range(0.1, 1.25), sin(ang) * dist * 0.65)
		if not _can_spawn_smoke(p):
			continue
		var out_dir := Vector3(cos(ang) * 0.85, _rng.randf_range(0.28, 0.95), sin(ang) * 0.55 - 0.18).normalized()
		var vel: Vector3 = out_dir * _rng.randf_range(1.6, 5.4)
		var sc: float = _rng.randf_range(1.05, 1.75)
		var shade: float = _rng.randf_range(0.82, 1.14)
		var col := Color(
			clampf(color.r * shade, 0.08, 0.96),
			clampf(color.g * shade, 0.08, 0.96),
			clampf(color.b * shade, 0.08, 0.96),
			1.0
		)
		_smoke_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), p), vel, col, Color.BLACK, EMIT_FLAGS)


func emit_feet_shockwave(pos: Vector3, color: Color = Color(1.0, 0.88, 0.28, 0.96)) -> void:
	_ensure_initialized()
	var foot_p: Vector3 = pos + Vector3(0.0, 0.14, 0.0)
	_spawn_shockwave(foot_p, Vector3.UP, 3.4, 0.30, color)
	_emit_embers(foot_p, color, _scaled_count(12), 4.2, 10.5)
	spawn_blast_light(foot_p + Vector3(0.0, 0.35, 0.0), color, 6.2, 3.2, 0.14)


func spawn_collapse_joint_dust(pos: Vector3, spread_x: float = 2.4, count: int = 35) -> void:
	_ensure_initialized()
	var r: float = clampf(spread_x * 0.5, 0.8, 5.0)
	if _can_spawn_smoke(pos):
		var puffs: int = _scaled_count(clampi(count / 24, 3, 8))
		for _i: int in range(puffs):
			var p: Vector3 = pos + Vector3(_rng.randf_range(-r, r), _rng.randf_range(-0.15, 0.45), _rng.randf_range(-0.6, 0.6))
			if not _can_spawn_smoke(p):
				continue
			var dir := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.15, 0.65), _rng.randf_range(-0.7, 0.7)).normalized()
			var sc: float = _rng.randf_range(0.65, 1.15)
			_smoke_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), p), dir * _rng.randf_range(2.2, 5.2), Color(0.70, 0.66, 0.60), Color.BLACK, EMIT_FLAGS)
	_emit_shards(pos, Color(0.56, 0.52, 0.46), _scaled_count(clampi(count / 22, 4, 10)), 2.8, 8.0)


func spawn_collapse_section_crack(pos: Vector3, spread_x: float = 3.0, count: int = 50) -> void:
	_ensure_initialized()
	emit_collapse_dust_cloud(pos, clampf(spread_x * 0.9, 2.0, 6.5), Color(0.68, 0.64, 0.58), clampi(count / 14, 8, 20))
	_emit_shards(pos, Color(0.54, 0.50, 0.44), _scaled_count(clampi(count / 12, 8, 18)), 5.0, 13.5)
	_emit_wood_splinters(pos, Color(0.66, 0.46, 0.26), _scaled_count(clampi(count / 28, 3, 8)), 4.5, 11.5)
	_emit_metal_sparks(pos, Vector3.UP, Color(1.0, 0.84, 0.42), _scaled_count(6), 5.0, 13.0)


func spawn_precollapse_loose_bricks(pos: Vector3, spread_x: float = 2.0, count: int = 40) -> void:
	_ensure_initialized()
	var brick_n: int = clampi(count / 26, 4, 10)
	if _reduced_motion:
		brick_n = mini(brick_n, 4)
	brick_n = _scaled_count(brick_n)
	var r: float = clampf(spread_x * 0.45, 0.6, 4.2)
	for _i: int in range(brick_n):
		var p: Vector3 = pos + Vector3(_rng.randf_range(-r, r), _rng.randf_range(0.15, 0.95), _rng.randf_range(-0.6, 0.6))
		var vel := Vector3(_rng.randf_range(-1.4, 1.4), _rng.randf_range(-2.6, -0.6), _rng.randf_range(-1.2, 1.2))
		var sc: float = _rng.randf_range(0.85, 1.35)
		_shard_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), p), vel, Color(0.58, 0.54, 0.48), Color.BLACK, EMIT_FLAGS)
	_spawn_rubble_delegated(pos + Vector3(0.0, 0.4, 0.0), Color(0.56, 0.52, 0.46), clampi(brick_n / 2, 2, 5), 2.8, r, false)
	if _can_spawn_smoke(pos):
		_emit_smoke_cubes(pos, Color(0.72, 0.68, 0.62), _scaled_count(3), 0.6, 1.8, 0.72)


func spawn_ceiling_dust_trickle(pos: Vector3, spread_x: float = 1.6) -> void:
	_ensure_initialized()
	if not _can_spawn_smoke(pos):
		return
	var n: int = _scaled_count(3 if _reduced_motion else 5)
	var r: float = clampf(spread_x * 0.42, 0.4, 3.0)
	for _i: int in range(n):
		var p: Vector3 = pos + Vector3(_rng.randf_range(-r, r), _rng.randf_range(-0.15, 0.20), _rng.randf_range(-0.45, 0.45))
		if not _can_spawn_smoke(p):
			continue
		var vel := Vector3(_rng.randf_range(-0.45, 0.45), _rng.randf_range(-2.2, -1.1), _rng.randf_range(-0.35, 0.35))
		var sc: float = _rng.randf_range(0.45, 0.82)
		_smoke_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), p), vel, Color(0.76, 0.72, 0.66), Color.BLACK, EMIT_FLAGS)


func spawn_window_shatter(positions: PackedVector3Array) -> void:
	_ensure_initialized()
	if positions.is_empty():
		return
	var cap: int = mini(positions.size(), 16)
	var sum_p := Vector3.ZERO
	var per_pane: int = _scaled_count(2 if _reduced_motion else 3)
	var glass_col := Color(0.68, 0.92, 1.0, 0.88)
	for i: int in range(cap):
		var p: Vector3 = positions[i]
		sum_p += p
		_emit_glass_panes(p, glass_col, per_pane, 4.2, 11.5)
	var centroid: Vector3 = sum_p / float(cap)
	_emit_metal_sparks(centroid, Vector3.UP, Color(0.84, 0.96, 1.0), _scaled_count(mini(8, cap + 2)), 3.5, 9.5)
	if not _reduced_motion:
		spawn_blast_light(centroid, Color(0.72, 0.94, 1.0), 6.5, 4.2, 0.14)


func spawn_bell_ringer_shockwave(pos: Vector3) -> void:
	_ensure_initialized()
	var gold := Color(1.0, 0.86, 0.22, 0.96)
	var cyan := Color(0.28, 0.94, 1.0, 0.92)
	_spawn_shockwave(pos, Vector3.UP, 6.2, 0.44, gold)
	_spawn_shockwave(pos, Vector3.BACK, 4.8, 0.36, cyan)
	_emit_metal_sparks(pos, Vector3.UP, Color(1.0, 0.92, 0.48), _scaled_count(10 if _reduced_motion else 22), 6.5, 16.5)
	_emit_embers(pos, cyan, _scaled_count(8 if _reduced_motion else 16), 5.0, 14.0)
	if not _reduced_motion:
		spawn_blast_light(pos, gold, 14.0, 7.5, 0.24)


func spawn_splinter_cascade(pos: Vector3) -> void:
	_ensure_initialized()
	var oak := Color(0.68, 0.46, 0.24)
	var pine := Color(0.80, 0.62, 0.36)
	_emit_wood_splinters(pos, oak, _scaled_count(8 if _reduced_motion else 18), 5.5, 14.5)
	_emit_wood_splinters(pos + Vector3(0.0, 0.25, 0.0), pine, _scaled_count(5 if _reduced_motion else 10), 4.0, 11.0)
	_emit_shards(pos, oak.darkened(0.18), _scaled_count(6 if _reduced_motion else 12), 4.2, 10.5)
	if _can_spawn_smoke(pos):
		_emit_smoke_cubes(pos, Color(0.76, 0.66, 0.50), _scaled_count(3 if _reduced_motion else 6), 1.4, 3.8, 0.78)


func spawn_demo_derby_launch(pos: Vector3) -> void:
	_ensure_initialized()
	var heavy_gold := Color(1.0, 0.64, 0.14, 0.96)
	_spawn_shockwave(pos, Vector3.BACK, 4.4, 0.36, heavy_gold)
	_spawn_flash_core(pos, 1.85, 0.14, Color(2.4, 1.5, 0.45))
	_emit_embers(pos, heavy_gold, _scaled_count(10 if _reduced_motion else 20), 6.0, 16.0)
	if not _reduced_motion:
		spawn_blast_light(pos, heavy_gold, 15.0, 6.8, 0.22)


func spawn_crew_celebration(pos: Vector3) -> void:
	_ensure_initialized()
	var gold := Color(1.0, 0.88, 0.24)
	var cyan := Color(0.28, 0.94, 1.0)
	var n: int = _scaled_count(8 if _reduced_motion else 16)
	var xform := Transform3D(Basis.IDENTITY, pos + Vector3(0.0, 0.6, 0.0))
	for i: int in range(n):
		var dir := Vector3(_rng.randf_range(-0.65, 0.65), _rng.randf_range(0.75, 1.45), _rng.randf_range(-0.65, 0.65)).normalized()
		_ember_gpu.emit_particle(xform, dir * _rng.randf_range(5.5, 13.5), gold if (i % 2 == 0) else cyan, Color.BLACK, EMIT_FLAGS)
	if not _reduced_motion:
		spawn_blast_light(pos + Vector3(0.0, 1.0, 0.0), gold, 9.0, 5.2, 0.26)


func spawn_bat_hit(pos: Vector3, grade: int, meteor: bool, element: int = VoxelTypes.Element.NONE) -> void:
	_ensure_initialized()
	var is_sweet: bool = (grade == VoxelTypes.HitGrade.SWEET_SPOT)
	var col := Color(0.32, 0.94, 1.0, 1.0)
	var embers: int = 10
	var ring_r: float = 0.0
	if meteor:
		col = Color(1.0, 0.68, 0.14, 1.0)
		embers = 28
		ring_r = 2.8
	elif is_sweet:
		col = Color(1.0, 0.88, 0.24, 1.0)
		embers = 22
		ring_r = 2.2
	elif element == VoxelTypes.Element.FIRE:
		col = Color(1.0, 0.45, 0.10, 1.0)
	elif element == VoxelTypes.Element.FROST:
		col = Color(0.48, 0.96, 1.0, 1.0)
	elif element == VoxelTypes.Element.LIGHTNING:
		col = Color(0.78, 0.42, 1.0, 1.0)
	elif element == ELEM_POISON:
		col = Color(0.24, 0.96, 0.34, 1.0)
	elif element == ELEM_VOID:
		col = VOID_CORE
	elif grade == VoxelTypes.HitGrade.BUNT:
		col = Color(0.55, 0.88, 1.0, 1.0)
		embers = 6

	_emit_embers(pos, col, _scaled_count(embers), 6.0, 16.5)
	if ring_r > 0.1:
		var tier_mult: float = 1.0 + float(_power_visual_tier) * 0.15
		_spawn_shockwave(pos, Vector3.BACK, ring_r * tier_mult, 0.24, col)
		if _power_visual_tier >= 3:
			_spawn_shockwave(pos, Vector3.UP, ring_r * tier_mult * 1.25, 0.32, col.lightened(0.25))
		spawn_blast_light(pos, col, 7.5 * tier_mult, (4.2 if meteor else 2.8) * (1.0 + float(_power_visual_tier) * 0.08), 0.14)


func spawn_wall_bounce(pos: Vector3, normal: Vector3) -> void:
	_ensure_initialized()
	var col := Color(0.95, 0.92, 0.82, 1.0)
	var xform := Transform3D(Basis.IDENTITY, pos)
	for _i: int in range(_scaled_count(6)):
		var spread := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-1.0, 1.0)
		).normalized()
		var dir: Vector3 = (normal * 1.2 + spread * 0.8).normalized()
		_ember_gpu.emit_particle(xform, dir * _rng.randf_range(3.5, 9.5), col, Color.BLACK, EMIT_FLAGS)


func spawn_boot_dust(pos: Vector3, move_dir: Vector3, count: int = 5, is_dash: bool = false) -> void:
	_ensure_initialized()
	var dust_col := Color(0.68, 0.62, 0.52, 1.0)
	var n: int = _scaled_count(count)
	for _i: int in range(n):
		var back_dir: Vector3 = -move_dir if move_dir.length_squared() > 0.01 else Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
		var vel := Vector3(
			back_dir.x * _rng.randf_range(1.2, 4.2) + _rng.randf_range(-1.2, 1.2),
			_rng.randf_range(1.2, 3.8 if is_dash else 2.4),
			back_dir.z * _rng.randf_range(1.2, 4.2) + _rng.randf_range(-1.2, 1.2)
		)
		var sc: float = _rng.randf_range(0.55, 0.95)
		var p: Vector3 = pos + Vector3(_rng.randf_range(-0.18, 0.18), 0.08, _rng.randf_range(-0.18, 0.18))
		_shard_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), p), vel, dust_col, Color.BLACK, EMIT_FLAGS)
	if is_dash:
		_emit_embers(pos + Vector3(0.0, 0.25, 0.0), Color(0.45, 0.94, 1.0), _scaled_count(5), 2.5, 6.5)


func spawn_burn_flame(pos: Vector3) -> void:
	_ensure_initialized()
	var vel := Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf_range(1.8, 3.6), _rng.randf_range(-0.6, 0.6))
	var sc: float = _rng.randf_range(0.55, 1.05)
	_fire_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), pos + Vector3(0.0, 0.12, 0.0)), vel, Color(1.0, 0.72, 0.22), Color.BLACK, EMIT_FLAGS)


func spawn_element_fx(element: int, action: String, pos: Vector3, intensity: float = 1.0) -> void:
	_ensure_initialized()
	match element:
		VoxelTypes.Element.FIRE:
			_emit_fire_cubes(pos, Color(1.0, 0.56, 0.12), _scaled_count(int(7.0 * intensity)), 2.0, 6.5, 0.95)
			_emit_embers(pos, Color(1.0, 0.68, 0.18), _scaled_count(int(9.0 * intensity)), 4.5, 11.5)
		VoxelTypes.Element.FROST:
			_emit_shards(pos, Color(0.76, 0.97, 1.0), _scaled_count(int(12.0 * intensity)), 5.0, 13.5)
			_emit_embers(pos, Color(0.52, 0.96, 1.0), _scaled_count(int(8.0 * intensity)), 4.0, 10.0)
			if action == "freeze" or action == "quench":
				spawn_blast_light(pos, Color(0.45, 0.95, 1.0), 8.0, 4.5 * intensity, 0.18)
		VoxelTypes.Element.LIGHTNING:
			_emit_embers(pos, Color(0.84, 0.56, 1.0), _scaled_count(int(12.0 * intensity)), 6.5, 15.0)
			spawn_blast_light(pos, Color(0.78, 0.45, 1.0), 8.5, 4.8 * intensity, 0.16)
		ELEM_POISON:
			if action == "corrode":
				# Subtle corrosive fizz on dissolving voxels (no blast light flood).
				_emit_shards(pos, Color(0.20, 0.82, 0.28), _scaled_count(2), 2.2, 5.5)
				_emit_embers(pos, Color(0.36, 0.98, 0.40), _scaled_count(3), 1.8, 4.8)
			else:
				_emit_shards(pos, Color(0.22, 0.88, 0.32), _scaled_count(int(6.0 * intensity)), 3.6, 9.5)
				_emit_embers(pos, Color(0.38, 1.0, 0.42), _scaled_count(int(7.0 * intensity)), 2.8, 8.0)
				spawn_blast_light(pos, Color(0.22, 0.96, 0.34), 6.5, 3.2 * intensity, 0.14)
		ELEM_VOID:
			if action == "crush":
				_emit_shards(pos, VOID_DEEP, _scaled_count(2), 1.6, 4.2)
				_emit_embers(pos, VOID_CORE, _scaled_count(2), 1.4, 3.6)
			else:
				_emit_embers(pos, VOID_CORE, _scaled_count(int(9.0 * intensity)), 3.0, 8.5)
				_emit_shards(pos, VOID_DEEP, _scaled_count(int(5.0 * intensity)), 2.5, 7.0)
				spawn_blast_light(pos, VOID_CORE, 7.0, 3.6 * intensity, 0.16)


func spawn_poison_splash(pos: Vector3, radius: float = 1.6, intensity: float = 1.0) -> void:
	_ensure_initialized()
	var r: float = clampf(radius, 0.8, 3.6)
	var inten: float = clampf(intensity, 0.4, 1.6)
	var acid_bright := Color(0.32, 1.0, 0.38, 1.0)
	var acid_deep := Color(0.14, 0.68, 0.20, 1.0)
	spawn_blast_light(pos, acid_bright, r * 3.0, 3.0 * inten, 0.15)
	_emit_shards(pos, acid_deep, _scaled_count(int(roundf(5.0 * inten))), 3.6, 9.0)
	_emit_embers(pos, acid_bright, _scaled_count(int(roundf(7.0 * inten))), 2.4, 7.2)
	if _can_spawn_smoke(pos):
		_emit_smoke_cubes(pos, Color(0.26, 0.54, 0.26), _scaled_count(clampi(int(roundf(r * 1.4)), 2, 3)), 1.2, 3.4, 0.54)
	_spawn_shockwave(pos, Vector3.UP, r * 0.95, 0.22, acid_bright)


func spawn_echo_clone_burst(pos: Vector3, is_swing: bool = false) -> void:
	_ensure_initialized()
	var holo_col := Color(0.28, 0.96, 1.0, 1.0)
	_emit_embers(pos + Vector3(0.0, 0.95, 0.0), holo_col, _scaled_count(12 if is_swing else 16), 3.8, 10.5)
	if not is_swing:
		_spawn_shockwave(pos + Vector3(0.0, 0.12, 0.0), Vector3.UP, 2.6, 0.28, holo_col)
		spawn_blast_light(pos + Vector3(0.0, 1.1, 0.0), holo_col, 6.5, 3.6, 0.16)
	else:
		_spawn_shockwave(pos + Vector3(0.0, 1.0, -0.5), Vector3.BACK, 1.9, 0.18, holo_col)


func spawn_reaction_burst(reaction_name: String, pos: Vector3, radius: float = 2.6) -> void:
	_ensure_initialized()
	var rn: String = reaction_name.to_upper()
	if rn.contains("THERMAL") or rn.contains("QUENCH"):
		spawn_blast_light(pos, Color(0.58, 0.96, 1.0), radius * 4.0, 8.2, 0.24)
		_spawn_flash_core(pos, radius * 0.7, 0.13, Color(1.2, 2.2, 2.5))
		_emit_shards(pos, Color(0.78, 0.97, 1.0), _scaled_count(28), 8.5, 21.0)
		_emit_embers(pos, Color(1.0, 0.62, 0.16), _scaled_count(24), 9.0, 20.0)
		if _can_spawn_smoke(pos):
			_emit_smoke_cubes(pos, Color(0.84, 0.92, 0.96), _scaled_count(14), 2.5, 6.5, 1.05)
		_spawn_shockwave(pos, Vector3.BACK, radius * 1.45, 0.34, Color(0.55, 0.96, 1.0, 0.95))
	elif rn.contains("TOXIC_IGNITION"):
		spawn_blast_light(pos, Color(0.64, 1.0, 0.22), radius * 4.4, 8.8, 0.24)
		_spawn_flash_core(pos, radius * 0.82, 0.14, Color(1.8, 2.4, 0.45))
		_emit_fire_cubes(pos, Color(0.85, 0.96, 0.18), _scaled_count(16), 3.2, 9.5, 1.15)
		_emit_embers(pos, Color(0.32, 1.0, 0.36), _scaled_count(28), 8.5, 21.0)
		if _can_spawn_smoke(pos):
			_emit_smoke_cubes(pos, Color(0.34, 0.52, 0.20), _scaled_count(16), 2.4, 6.8, 1.10)
		_spawn_shockwave(pos, Vector3.BACK, radius * 1.55, 0.34, Color(0.72, 1.0, 0.24, 0.95))
	elif rn.contains("ACID_ARC"):
		spawn_blast_light(pos, Color(0.46, 1.0, 0.56), radius * 4.2, 8.2, 0.22)
		_spawn_flash_core(pos, radius * 0.65, 0.12, Color(1.1, 2.4, 1.4))
		_emit_embers(pos, Color(0.42, 1.0, 0.44), _scaled_count(24), 8.0, 20.0)
		_emit_embers(pos, Color(0.82, 0.46, 1.0), _scaled_count(18), 8.5, 22.0)
		for k: int in range(3):
			var ang: float = float(k) * (TAU / 3.0) + _rng.randf_range(-0.3, 0.3)
			var dst: Vector3 = pos + Vector3(cos(ang) * radius * 0.9, _rng.randf_range(-0.6, 0.9), sin(ang) * radius * 0.9)
			spawn_lightning_arc(pos, dst, Color(0.48, 1.0, 0.58))
		_spawn_shockwave(pos, Vector3.UP, radius * 1.50, 0.30, Color(0.46, 1.0, 0.54, 0.95))
	elif rn.contains("CRYO_BLIGHT"):
		spawn_blast_light(pos, Color(0.28, 0.98, 0.72), radius * 4.0, 7.8, 0.22)
		_spawn_flash_core(pos, radius * 0.68, 0.12, Color(0.8, 2.3, 1.8))
		_emit_shards(pos, Color(0.44, 0.98, 0.74), _scaled_count(26), 7.5, 19.0)
		_emit_embers(pos, Color(0.32, 0.96, 0.64), _scaled_count(20), 6.5, 16.0)
		_spawn_shockwave(pos, Vector3.BACK, radius * 1.40, 0.32, Color(0.32, 0.98, 0.76, 0.95))
	elif rn.contains("OVERLOAD"):
		spawn_explosion(pos, radius * 1.15, VoxelTypes.Element.LIGHTNING)
		_spawn_shockwave(pos, Vector3.BACK, radius * 1.6, 0.34, Color(1.0, 0.55, 0.20, 0.95))
	elif rn.contains("SUPERCONDUCT"):
		spawn_blast_light(pos, Color(0.78, 0.48, 1.0), radius * 4.2, 8.4, 0.22)
		_spawn_flash_core(pos, radius * 0.65, 0.12, Color(1.7, 1.2, 2.8))
		_emit_shards(pos, Color(0.72, 0.92, 1.0), _scaled_count(22), 7.5, 18.0)
		_emit_embers(pos, Color(0.84, 0.52, 1.0), _scaled_count(28), 9.0, 22.0)
		_spawn_shockwave(pos, Vector3.UP, radius * 1.55, 0.32, Color(0.80, 0.48, 1.0, 0.95))
	elif rn.contains("SUPERNOVA"):
		spawn_explosion(pos, radius * 1.25, VoxelTypes.Element.FIRE)
		_spawn_flash_core(pos, radius * 0.9, 0.16, Color(2.6, 1.4, 2.8))
		_spawn_shockwave(pos, Vector3.BACK, radius * 1.8, 0.38, Color(1.0, 0.52, 0.86, 0.95))
		_spawn_shockwave(pos, Vector3.UP, radius * 1.5, 0.34, VOID_CORE)
	elif rn.contains("SHATTER_POINT"):
		spawn_blast_light(pos, Color(0.62, 0.70, 1.0), radius * 4.0, 8.0, 0.22)
		_spawn_flash_core(pos, radius * 0.62, 0.12, Color(1.4, 1.8, 2.8))
		_emit_shards(pos, Color(0.80, 0.90, 1.0), _scaled_count(30), 8.0, 20.0)
		_emit_embers(pos, VOID_CORE, _scaled_count(18), 6.0, 15.0)
		_spawn_shockwave(pos, Vector3.BACK, radius * 1.4, 0.30, Color(0.70, 0.80, 1.0, 0.95))
	elif rn.contains("EVENT_HORIZON"):
		spawn_blast_light(pos, VOID_CORE, radius * 4.4, 8.6, 0.26)
		_spawn_flash_core(pos, radius * 0.55, 0.14, Color(1.5, 0.9, 2.9))
		for k: int in range(4):
			var ang: float = float(k) * (TAU / 4.0) + _rng.randf_range(-0.25, 0.25)
			var src: Vector3 = pos + Vector3(cos(ang) * radius, _rng.randf_range(-0.4, 0.8), sin(ang) * radius)
			spawn_lightning_arc(src, pos, Color(0.82, 0.56, 1.0))
		_spawn_shockwave(pos, Vector3.UP, radius * 1.3, 0.36, VOID_RIM)
	elif rn.contains("ACID_VORTEX"):
		spawn_poison_splash(pos, radius * 0.8, 1.4)
		_spawn_flash_core(pos, radius * 0.55, 0.12, Color(1.0, 1.6, 2.4))
		_emit_embers(pos, VOID_CORE, _scaled_count(16), 5.0, 13.0)
		_spawn_shockwave(pos, Vector3.UP, radius * 1.3, 0.32, Color(0.48, 0.92, 0.72, 0.95))
	else:
		spawn_explosion(pos, radius, VoxelTypes.Element.NONE)


## Void well opening: dark flash, violet rim ring and a brief inward ember collapse.
func spawn_void_well_open(pos: Vector3, radius: float, overcharged: bool = false) -> void:
	_ensure_initialized()
	var r: float = clampf(radius, 1.0, 6.0)
	spawn_blast_light(pos, VOID_CORE, r * 3.2, 4.2 if overcharged else 3.2, 0.20)
	_spawn_flash_core(pos, r * 0.32, 0.12, Color(1.2, 0.7, 2.4))
	_spawn_shockwave(pos, Vector3.BACK, r, 0.26, VOID_RIM)
	_emit_inward_ring(pos, r, VOID_CORE, _scaled_count(14 if overcharged else 10))


## Void well swirl burst. Callers throttle this (ArenaController emits ~16x/s per well).
## life_frac runs 1 -> 0 as the well ages.
func tick_void_well(pos: Vector3, radius: float, life_frac: float) -> void:
	_ensure_initialized()
	var r: float = clampf(radius, 1.0, 6.0)
	var col: Color = VOID_CORE.lerp(VOID_RIM, clampf(1.0 - life_frac, 0.0, 1.0))
	_emit_inward_ring(pos, r * lerpf(0.55, 1.0, clampf(life_frac, 0.0, 1.0)), col, _scaled_count(3))


## Void implosion: bright collapse flash, double shockwave and violet debris spray.
func spawn_void_implode(pos: Vector3, radius: float, element: int = ELEM_VOID) -> void:
	_ensure_initialized()
	var r: float = clampf(radius, 1.2, 8.0)
	if element == VoxelTypes.Element.FIRE:
		spawn_explosion(pos, r, VoxelTypes.Element.FIRE)
	spawn_blast_light(pos, VOID_CORE, r * 4.6, 9.0, 0.26)
	_spawn_flash_core(pos, r * 0.85, 0.15, Color(2.0, 1.1, 3.0))
	_spawn_shockwave(pos, Vector3.BACK, r * 1.5, 0.36, VOID_CORE)
	_spawn_shockwave(pos, Vector3.UP, r * 1.2, 0.30, VOID_RIM)
	_emit_embers(pos, VOID_CORE, _scaled_count(26), 7.0, 18.0)
	_emit_shards(pos, VOID_DEEP, _scaled_count(18), 6.0, 16.0)
	if _can_spawn_smoke(pos):
		_emit_smoke_cubes(pos, Color(0.18, 0.12, 0.26), _scaled_count(clampi(int(r * 3.0), 6, 16)), 2.0, 5.0, 1.0)
	if _rubble_sim != null:
		_rubble_sim.wake_rubble_in_sphere(pos, r * 1.4, 12.0 + r)


func _emit_inward_ring(center: Vector3, radius: float, color: Color, count: int) -> void:
	for _i: int in range(count):
		var ang: float = _rng.randf_range(0.0, TAU)
		var elev: float = _rng.randf_range(-0.55, 0.75)
		var dir := Vector3(cos(ang), elev, sin(ang)).normalized()
		var start: Vector3 = center + dir * radius
		var tangent: Vector3 = dir.cross(Vector3.UP).normalized() * _rng.randf_range(1.0, 2.6)
		var vel: Vector3 = -dir * (radius * _rng.randf_range(2.2, 3.4)) + tangent
		_ember_gpu.emit_particle(Transform3D(Basis.IDENTITY, start), vel, color, Color.BLACK, EMIT_FLAGS)


func spawn_lightning_flyby(from_pos: Vector3, to_pos: Vector3, intensity: float = 1.0) -> void:
	_ensure_initialized()
	var diff: Vector3 = to_pos - from_pos
	var dist: float = diff.length()
	if dist < 0.05:
		return

	var segs: int = clampi(int(dist * 2.5), 3, 5)
	var dir: Vector3 = diff / dist
	var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
	var side_a: Vector3 = dir.cross(up_ref).normalized()
	var side_b: Vector3 = dir.cross(side_a).normalized()
	var jitter_amp: float = clampf(dist * 0.16, 0.08, 0.26)
	var boost: float = clampf(intensity, 0.6, 1.6)

	var prev_pt: Vector3 = from_pos
	for s: int in range(1, segs + 1):
		var u: float = float(s) / float(segs)
		var next_pt: Vector3 = from_pos.lerp(to_pos, u)
		if s < segs:
			next_pt += side_a * _rng.randf_range(-jitter_amp, jitter_amp)
			next_pt += side_b * _rng.randf_range(-jitter_amp, jitter_amp)

		var idx: int
		if _arc_active < MAX_ARC_SEGMENTS:
			idx = _arc_active
			_arc_active += 1
		else:
			idx = _rng.randi_range(0, MAX_ARC_SEGMENTS - 1)

		_arc_a[idx] = prev_pt
		_arc_b[idx] = next_pt
		_arc_thick[idx] = _rng.randf_range(0.055, 0.095) * boost
		_arc_age[idx] = 0.0
		_arc_inv_dur[idx] = 1.0 / _rng.randf_range(0.095, 0.125)
		var hdr_col := Color(1.65 * boost, 2.45 * boost, 2.85 * boost, 1.0)
		_arc_color[idx] = hdr_col
		_arc_mm.set_instance_color(idx, hdr_col)
		_write_arc_transform(idx, 1.0)
		prev_pt = next_pt

	_arc_mm.visible_instance_count = _arc_active
	_emit_embers(to_pos, Color(0.68, 0.96, 1.0, 1.0), _scaled_count(3), 3.5, 9.0)


func spawn_lightning_arc(from_pos: Vector3, to_pos: Vector3, color: Color = Color(0.85, 0.58, 1.0)) -> void:
	_ensure_initialized()
	var diff: Vector3 = to_pos - from_pos
	var dist: float = diff.length()
	if dist < 0.05:
		return

	var segs: int = clampi(int(dist * 2.2), 4, 7)
	var dir: Vector3 = diff / dist
	var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
	var side_a: Vector3 = dir.cross(up_ref).normalized()
	var side_b: Vector3 = dir.cross(side_a).normalized()
	var jitter_amp: float = clampf(dist * 0.14, 0.12, 0.42)

	var prev_pt: Vector3 = from_pos
	for s: int in range(1, segs + 1):
		var u: float = float(s) / float(segs)
		var next_pt: Vector3 = from_pos.lerp(to_pos, u)
		if s < segs:
			next_pt += side_a * _rng.randf_range(-jitter_amp, jitter_amp)
			next_pt += side_b * _rng.randf_range(-jitter_amp, jitter_amp)

		var idx: int
		if _arc_active < MAX_ARC_SEGMENTS:
			idx = _arc_active
			_arc_active += 1
		else:
			idx = _rng.randi_range(0, MAX_ARC_SEGMENTS - 1)

		_arc_a[idx] = prev_pt
		_arc_b[idx] = next_pt
		_arc_thick[idx] = _rng.randf_range(0.065, 0.115)
		_arc_age[idx] = 0.0
		_arc_inv_dur[idx] = 1.0 / _rng.randf_range(0.14, 0.21)
		var hdr_col := Color(color.r * 2.2, color.g * 2.0, color.b * 2.8, 1.0)
		_arc_color[idx] = hdr_col
		_arc_mm.set_instance_color(idx, hdr_col)
		_write_arc_transform(idx, 1.0)
		prev_pt = next_pt

	_arc_mm.visible_instance_count = _arc_active


func spawn_blast_light(pos: Vector3, color: Color, range_val: float, peak_energy: float, duration: float) -> void:
	_ensure_initialized()
	if _max_lights_allowed <= 0 or _flash_intensity <= 0.001:
		return
	var scaled_peak: float = peak_energy * _flash_intensity
	var idx: int = _light_cursor % _max_lights_allowed
	_light_cursor = (_light_cursor + 1) % _max_lights_allowed

	if _light_active[idx] == 0:
		_light_active[idx] = 1
		_active_light_count += 1

	var omni: OmniLight3D = _blast_lights[idx]
	omni.position = pos
	omni.light_color = color
	omni.omni_range = maxf(4.0, range_val)
	omni.light_energy = scaled_peak
	omni.visible = true

	_light_age[idx] = 0.0
	_light_inv_dur[idx] = 1.0 / maxf(0.05, duration)
	_light_peak[idx] = scaled_peak


func spawn_golden_burst(pos: Vector3) -> void:
	_ensure_initialized()
	var gold := Color(1.0, 0.86, 0.16, 1.0)
	var bright_gold := Color(1.0, 0.96, 0.55, 1.0)
	spawn_blast_light(pos, gold, 20.0, 9.5, 0.32)
	_spawn_flash_core(pos, 3.2, 0.16, Color(2.6, 2.2, 0.6))
	_emit_shards(pos, gold, _scaled_count(36), 8.5, 22.0)
	_emit_embers(pos, bright_gold, _scaled_count(42), 9.0, 24.0)
	_spawn_shockwave(pos, Vector3.UP, 7.5, 0.48, gold)
	_spawn_shockwave(pos, Vector3.BACK, 6.2, 0.42, bright_gold)
	_spawn_rubble_delegated(pos, gold, 16, 14.0, 1.2, true)


func spawn_orbital_beam(pos: Vector3, visual_tier: int = 0) -> void:
	_ensure_initialized()
	var tv: Dictionary = UpgradeTierVisualsScript.get_orbital_tier_visual(visual_tier)
	var width_sc: float = float(tv["width_scale"])
	var beam_col: Color = tv["beam_color"]
	var light_col: Color = tv["light_color"]
	var light_e: float = float(tv["light_energy"])

	var idx: int = _beam_cursor
	_beam_cursor = (_beam_cursor + 1) % MAX_ORBITAL_BEAMS
	if _beam_active[idx] == 0:
		_beam_active[idx] = 1
		_active_beam_count += 1
	var beam: MeshInstance3D = _beams[idx]
	beam.position = Vector3(pos.x, pos.y + 27.0, pos.z)
	beam.scale = Vector3(width_sc, 1.0, width_sc)
	beam.visible = true
	_beam_mats[idx].albedo_color = beam_col
	_beam_age[idx] = 0.0
	_beam_inv_dur[idx] = 1.0 / 0.72

	spawn_blast_light(pos + Vector3(0.0, 2.0, 0.0), light_col, 32.0 + float(visual_tier) * 2.5, light_e, 0.38)
	_spawn_flash_core(pos + Vector3(0.0, 1.0, 0.0), 5.5 + float(visual_tier) * 0.45, 0.22, Color(light_col.r * 2.4, light_col.g * 2.4, light_col.b * 2.6))
	_spawn_shockwave(pos + Vector3(0.0, 0.4, 0.0), Vector3.UP, 12.5 + float(visual_tier) * 0.9, 0.55, Color(light_col.r, light_col.g, light_col.b, 0.98))
	_spawn_shockwave(pos + Vector3(0.0, 0.6, 0.0), Vector3.UP, 9.5 + float(visual_tier) * 0.6, 0.42, Color(1.0, 0.86, 0.28, 0.95))
	if bool(tv["extra_ring"]):
		_spawn_shockwave(pos + Vector3(0.0, 1.1, 0.0), Vector3.UP, 15.0 + float(visual_tier), 0.62, beam_col)
	if _can_spawn_smoke(pos):
		_emit_smoke_cubes(pos, Color(0.24, 0.26, 0.30), _scaled_count(28), 4.0, 11.5, 1.65)
	_emit_embers(pos, light_col, _scaled_count(44), 10.0, 26.0)
	_emit_fire_cubes(pos, Color(1.0, 0.82, 0.28), _scaled_count(18), 4.5, 12.0, 1.55)


func spawn_shockwave_ripple(pos: Vector3, radius: float = 5.0, color: Color = Color(0.95, 0.88, 0.68, 0.85)) -> void:
	_ensure_initialized()
	var r: float = clampf(radius, 2.5, 14.0)
	_spawn_shockwave(pos + Vector3(0.0, 0.20, 0.0), Vector3.UP, r, 0.42, color)
	_emit_shards(pos + Vector3(0.0, 0.25, 0.0), color, _scaled_count(clampi(int(r * 2.2), 6, 18)), 4.5, 11.5)


func spawn_collapse_dust_vents(pos: Vector3, spread_x: float, voxel_count: int) -> void:
	_ensure_initialized()
	if not _can_spawn_smoke(pos):
		return
	var vents: int = _scaled_count(clampi(voxel_count / 36, 3, 7))
	var half_s: float = clampf(spread_x * 0.55, 1.4, 7.5)
	var vent_col := Color(0.68, 0.64, 0.56)
	for i: int in range(vents):
		var u: float = 0.0 if vents <= 1 else (float(i) / float(vents - 1)) * 2.0 - 1.0
		var vp: Vector3 = pos + Vector3(u * half_s, 0.25, _rng.randf_range(-0.9, 0.9))
		if not _can_spawn_smoke(vp):
			continue
		var out_dir := Vector3(u * 0.9 + _rng.randf_range(-0.25, 0.25), _rng.randf_range(0.18, 0.45), _rng.randf_range(0.35, 0.95)).normalized()
		var vel: Vector3 = out_dir * _rng.randf_range(4.2, 8.8)
		var sc: float = _rng.randf_range(0.95, 1.55)
		_smoke_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), vp), vel, vent_col, Color.BLACK, EMIT_FLAGS)


func spawn_tier_evolution_burst(pos: Vector3, tier: int) -> void:
	_ensure_initialized()
	var accent: Color = UpgradeTierVisualsScript.get_tier_accent(tier)
	var bright: Color = accent.lightened(0.35)
	spawn_blast_light(pos + Vector3(0.0, 1.2, 0.0), accent, 12.0, 6.2, 0.26)
	_spawn_shockwave(pos + Vector3(0.0, 0.25, 0.0), Vector3.UP, 4.2 + float(tier) * 0.45, 0.44, accent)
	_emit_embers(pos + Vector3(0.0, 1.0, 0.0), bright, _scaled_count(22), 4.5, 13.5)


func spawn_evolution_impact(evo_id: String, pos: Vector3, tier: int = 1) -> void:
	_ensure_initialized()
	if evo_id.is_empty():
		return
	var spec: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	var t: int = clampi(tier if tier > 0 else int(spec.get("tier", 1)), 1, 3)
	var core_col: Color = spec.get("core_color", Color(1.0, 0.72, 0.24))
	var trail_col: Color = spec.get("trail_color", core_col)
	if evo_id.begins_with("fire_"):
		_spawn_evo_fire_impact(evo_id, pos, t, core_col, trail_col)
	elif evo_id.begins_with("frost_"):
		_spawn_evo_frost_impact(evo_id, pos, t, core_col, trail_col)
	elif evo_id.begins_with("volt_"):
		_spawn_evo_volt_impact(evo_id, pos, t, core_col, trail_col)
	elif evo_id.begins_with("poison_"):
		_spawn_evo_poison_impact(evo_id, pos, t, core_col, trail_col)
	else:
		_spawn_evo_std_impact(evo_id, pos, t, core_col, trail_col)


func _spawn_evo_fire_impact(evo_id: String, pos: Vector3, tier: int, core_col: Color, trail_col: Color) -> void:
	var rad: float = 2.0 + float(tier) * 1.1
	spawn_blast_light(pos, core_col, 9.0 + float(tier) * 4.5, 5.5 + float(tier) * 2.0, 0.18 + float(tier) * 0.04)
	_spawn_flash_core(pos, 1.4 + float(tier) * 0.85, 0.13 + float(tier) * 0.02, Color(core_col.r * 2.4, core_col.g * 2.0, core_col.b * 1.6))
	_emit_fire_cubes(pos, core_col, _scaled_count(8 + tier * 6), 3.0, 8.5 + float(tier) * 2.2, 0.95 + float(tier) * 0.22)
	_emit_embers(pos, trail_col, _scaled_count(12 + tier * 8), 6.5, 16.5 + float(tier) * 3.0)
	if evo_id == "fire_cluster_bomb" or evo_id == "fire_supernova":
		var subs: int = 4 if evo_id == "fire_supernova" else 3
		var sub_r: float = 2.2 if evo_id == "fire_supernova" else 1.65
		for k: int in range(subs):
			var ang: float = float(k) * (TAU / float(subs)) + _rng.randf_range(-0.25, 0.25)
			var sub_p: Vector3 = pos + Vector3(cos(ang) * sub_r, _rng.randf_range(-0.35, 0.65), sin(ang) * sub_r)
			_emit_fire_cubes(sub_p, trail_col, _scaled_count(6), 2.5, 7.5, 1.1)
			_emit_embers(sub_p, core_col, _scaled_count(8), 5.5, 14.0)
	if evo_id == "fire_supernova" or evo_id == "fire_solar_inferno":
		_spawn_shockwave(pos, Vector3.BACK, rad * 1.55, 0.36, core_col)
		_spawn_shockwave(pos, Vector3.UP, rad * 1.35, 0.32, trail_col)
		if _can_spawn_smoke(pos):
			_emit_smoke_cubes(pos, Color(0.20, 0.16, 0.14), _scaled_count(16), 2.8, 7.2, 1.35)
		if _rubble_sim != null:
			_rubble_sim.wake_rubble_in_sphere(pos, rad * 1.6, 15.0)
	elif tier >= 2:
		_spawn_shockwave(pos, Vector3.UP, rad * 1.15, 0.26, trail_col)


func _spawn_evo_frost_impact(evo_id: String, pos: Vector3, tier: int, core_col: Color, trail_col: Color) -> void:
	spawn_blast_light(pos, core_col, 8.5 + float(tier) * 4.5, 5.2 + float(tier) * 1.8, 0.18 + float(tier) * 0.04)
	_spawn_flash_core(pos, 1.2 + float(tier) * 0.75, 0.13, Color(core_col.r * 1.8, core_col.g * 2.2, core_col.b * 2.6))
	_emit_shards(pos, core_col, _scaled_count(10 + tier * 8), 6.5, 15.0 + float(tier) * 3.5)
	_emit_embers(pos, trail_col, _scaled_count(8 + tier * 6), 5.0, 13.5 + float(tier) * 2.5)
	if evo_id == "frost_absolute_zero":
		_spawn_shockwave(pos, Vector3.BACK, 6.2, 0.36, Color(0.84, 0.98, 1.0, 0.96))
		_spawn_shockwave(pos, Vector3.UP, 5.4, 0.32, trail_col)
		if _can_spawn_smoke(pos):
			_emit_smoke_cubes(pos, Color(0.78, 0.94, 1.0), _scaled_count(14), 2.2, 5.8, 1.20)
	elif tier >= 2:
		_spawn_shockwave(pos, Vector3.BACK, 3.8, 0.25, core_col)


func _spawn_evo_volt_impact(evo_id: String, pos: Vector3, tier: int, core_col: Color, trail_col: Color) -> void:
	spawn_blast_light(pos, core_col, 9.5 + float(tier) * 5.0, 5.8 + float(tier) * 2.2, 0.18 + float(tier) * 0.04)
	_spawn_flash_core(pos, 1.2 + float(tier) * 0.75, 0.12, Color(core_col.r * 2.0, core_col.g * 2.0, core_col.b * 2.8))
	_emit_embers(pos, trail_col, _scaled_count(12 + tier * 7), 7.0, 18.0 + float(tier) * 3.0)
	var arc_n: int = 2 if tier == 1 else (4 if tier == 2 else 5)
	var arc_r: float = 2.0 + float(tier) * 0.95
	for k: int in range(arc_n):
		var ang: float = float(k) * (TAU / float(arc_n)) + _rng.randf_range(-0.3, 0.3)
		var dst: Vector3 = pos + Vector3(cos(ang) * arc_r, _rng.randf_range(-0.5, 1.3), sin(ang) * arc_r)
		spawn_lightning_arc(pos, dst, core_col)
	if evo_id == "volt_thunder_god":
		# Sky-splitting thunderbolt pillar crashing down into the struck bastion!
		var sky_top: Vector3 = pos + Vector3(0.0, 22.0, 0.0)
		for b: int in range(3):
			var off := Vector3(_rng.randf_range(-0.45, 0.45), 0.0, _rng.randf_range(-0.45, 0.45))
			spawn_lightning_arc(sky_top + off * 2.2, pos + off * 0.4, Color(0.95, 0.92, 1.0))
		_spawn_shockwave(pos, Vector3.UP, 6.4, 0.36, core_col)
		_spawn_shockwave(pos, Vector3.BACK, 4.8, 0.30, trail_col)
	elif tier >= 2:
		_spawn_shockwave(pos, Vector3.UP, 4.0, 0.26, trail_col)


func _spawn_evo_poison_impact(evo_id: String, pos: Vector3, tier: int, core_col: Color, trail_col: Color) -> void:
	spawn_blast_light(pos, core_col, 8.0 + float(tier) * 4.2, 4.8 + float(tier) * 1.8, 0.18 + float(tier) * 0.04)
	_emit_shards(pos, core_col.darkened(0.25), _scaled_count(8 + tier * 6), 4.5, 11.5 + float(tier) * 2.2)
	_emit_embers(pos, trail_col, _scaled_count(10 + tier * 7), 4.0, 12.0 + float(tier) * 2.0)
	if evo_id == "poison_biohazard":
		_spawn_flash_core(pos, 2.8, 0.15, Color(1.4, 2.5, 0.45))
		_spawn_shockwave(pos, Vector3.UP, 6.2, 0.38, core_col)
		_spawn_shockwave(pos, Vector3.BACK, 4.6, 0.30, trail_col)
		if _can_spawn_smoke(pos):
			_emit_smoke_cubes(pos, Color(0.26, 0.56, 0.18), _scaled_count(18), 2.0, 6.2, 1.32)
	else:
		_spawn_shockwave(pos, Vector3.UP, 2.4 + float(tier) * 1.1, 0.25, core_col)
		if tier >= 2 and _can_spawn_smoke(pos):
			_emit_smoke_cubes(pos, Color(0.24, 0.50, 0.22), _scaled_count(8), 1.6, 4.4, 0.95)


func _spawn_evo_std_impact(evo_id: String, pos: Vector3, tier: int, core_col: Color, trail_col: Color) -> void:
	spawn_blast_light(pos, trail_col, 8.5 + float(tier) * 4.5, 5.2 + float(tier) * 2.0, 0.18 + float(tier) * 0.05)
	_spawn_flash_core(pos, 1.3 + float(tier) * 0.80, 0.13, Color(core_col.r * 2.2, core_col.g * 2.1, core_col.b * 1.8))
	_emit_shards(pos, core_col, _scaled_count(10 + tier * 7), 6.5, 16.0 + float(tier) * 3.0)
	_emit_embers(pos, trail_col, _scaled_count(10 + tier * 6), 6.5, 16.5 + float(tier) * 3.0)
	if evo_id == "std_planet_crusher":
		_spawn_shockwave(pos + Vector3(0.0, 0.2, 0.0), Vector3.UP, 7.6, 0.44, core_col)
		_spawn_shockwave(pos + Vector3(0.0, 0.25, 0.0), Vector3.UP, 5.2, 0.34, trail_col)
		spawn_collapse_dust_vents(pos, 5.5, 180)
		if _rubble_sim != null:
			_rubble_sim.wake_rubble_in_sphere(pos, 7.5, 16.5)
	elif tier >= 2:
		_spawn_shockwave(pos + Vector3(0.0, 0.15, 0.0), Vector3.UP, 4.4, 0.30, trail_col)
		if _rubble_sim != null:
			_rubble_sim.wake_rubble_in_sphere(pos, 4.2, 11.5)


func spawn_split_gate_flash(pos: Vector3, mult: int) -> void:
	_ensure_initialized()
	var col := Color(0.25, 0.95, 1.0, 1.0)
	if mult >= 10:
		col = Color(1.0, 0.25, 0.92, 1.0)
	elif mult >= 5:
		col = Color(1.0, 0.84, 0.16, 1.0)
	elif mult >= 3:
		col = Color(0.22, 0.96, 0.56, 1.0)
	_emit_embers(pos, col, _scaled_count(14), 5.0, 14.0)
	spawn_blast_light(pos, col, 9.5, 4.5, 0.15)
	_spawn_shockwave(pos, Vector3.BACK, 2.8, 0.24, col)


func spawn_team_hype_pulse(player_pos: Vector3) -> void:
	_ensure_initialized()
	var gold := Color(1.0, 0.86, 0.22, 1.0)
	_spawn_shockwave(player_pos + Vector3(0.0, 0.22, 0.0), Vector3.UP, 7.2, 0.45, gold)
	_emit_embers(player_pos + Vector3(0.0, 1.0, 0.0), gold, _scaled_count(18), 4.5, 11.5)


func spawn_boss_phase_burst(pos: Vector3) -> void:
	_ensure_initialized()
	var crimson := Color(1.0, 0.26, 0.18, 1.0)
	var amber := Color(1.0, 0.82, 0.26, 1.0)
	spawn_blast_light(pos, crimson, 26.0, 11.0, 0.36)
	_spawn_flash_core(pos, 4.8, 0.18, Color(2.8, 1.2, 0.7))
	_spawn_shockwave(pos, Vector3.BACK, 11.5, 0.46, crimson)
	_spawn_shockwave(pos, Vector3.UP, 8.8, 0.38, amber)
	_emit_fire_cubes(pos, crimson, _scaled_count(20), 4.0, 12.0, 1.45)
	_emit_embers(pos, amber, _scaled_count(36), 8.5, 22.0)
	_emit_shards(pos, Color(0.26, 0.22, 0.24), _scaled_count(22), 7.5, 19.0)
	if _can_spawn_smoke(pos):
		_emit_smoke_cubes(pos, Color(0.22, 0.16, 0.18), _scaled_count(20), 3.0, 8.5, 1.50)
	for k: int in range(4):
		var ang: float = float(k) * (TAU * 0.25) + _rng.randf_range(-0.25, 0.25)
		var dst: Vector3 = pos + Vector3(cos(ang) * 5.2, _rng.randf_range(-1.2, 2.6), sin(ang) * 5.2)
		spawn_lightning_arc(pos, dst, Color(1.0, 0.46, 0.24))
	if _rubble_sim != null:
		_rubble_sim.wake_rubble_in_sphere(pos, 11.0, 16.0)


func spawn_boss_defeat_burst(pos: Vector3) -> void:
	_ensure_initialized()
	var gold := Color(1.0, 0.88, 0.24, 1.0)
	var blaze := Color(1.0, 0.56, 0.16, 1.0)
	spawn_golden_burst(pos)
	spawn_blast_light(pos + Vector3(0.0, 2.0, 0.0), gold, 32.0, 12.5, 0.42)
	_spawn_flash_core(pos + Vector3(0.0, 1.0, 0.0), 5.4, 0.22, Color(2.8, 2.3, 0.8))
	_spawn_shockwave(pos + Vector3(0.0, 0.4, 0.0), Vector3.UP, 14.0, 0.58, gold)
	_spawn_shockwave(pos + Vector3(0.0, 0.6, 0.0), Vector3.BACK, 11.5, 0.48, blaze)
	spawn_collapse_dust_vents(pos, 14.0, 360)
	for dx: float in [-5.5, 0.0, 5.5]:
		var sp: Vector3 = pos + Vector3(dx, _rng.randf_range(-0.5, 2.2), _rng.randf_range(-1.5, 1.5))
		_emit_fire_cubes(sp, blaze, _scaled_count(10), 3.5, 10.5, 1.35)
		_emit_embers(sp, gold, _scaled_count(16), 8.0, 22.0)
	if _rubble_sim != null:
		_rubble_sim.wake_rubble_in_sphere(pos, 14.0, 18.5)


func spawn_legendary_demo_order(pos: Vector3) -> void:
	_ensure_initialized()
	var crimson := Color(1.0, 0.32, 0.10, 1.0)
	var gold := Color(1.0, 0.86, 0.24, 1.0)
	spawn_blast_light(pos, crimson, 18.0, 9.5, 0.28)
	_spawn_flash_core(pos, 3.6, 0.16, Color(2.8, 1.5, 0.55))
	_spawn_shockwave(pos, Vector3.BACK, 6.8, 0.34, crimson)
	_spawn_shockwave(pos, Vector3.UP, 5.4, 0.30, gold)
	_emit_fire_cubes(pos, crimson, _scaled_count(18), 3.5, 11.0, 1.35)
	_emit_embers(pos, gold, _scaled_count(30), 8.5, 22.0)
	if _can_spawn_smoke(pos):
		_emit_smoke_cubes(pos, Color(0.20, 0.18, 0.18), _scaled_count(16), 2.5, 7.2, 1.25)
	if _rubble_sim != null:
		_rubble_sim.wake_rubble_in_sphere(pos, 7.2, 15.0)


func spawn_legendary_thunderclap(from_pos: Vector3, targets: Variant = null) -> void:
	_ensure_initialized()
	var volt := Color(0.95, 0.84, 1.0, 1.0)
	var gold := Color(1.0, 0.90, 0.36, 1.0)
	spawn_blast_light(from_pos, volt, 16.0, 8.2, 0.22)
	_spawn_flash_core(from_pos, 2.2, 0.12, Color(2.2, 1.8, 2.8))
	var drew_target: bool = false
	if targets is PackedVector3Array and (targets as PackedVector3Array).size() >= 2:
		var pts: PackedVector3Array = targets as PackedVector3Array
		for k: int in range(pts.size() - 1):
			spawn_lightning_arc(pts[k], pts[k + 1], volt)
		drew_target = true
	elif targets is Array and not (targets as Array).is_empty():
		var prev: Vector3 = from_pos
		for pt_v: Variant in (targets as Array):
			if pt_v is Vector3:
				spawn_lightning_arc(prev, pt_v as Vector3, volt)
				prev = pt_v as Vector3
				drew_target = true
	if not drew_target:
		for k: int in range(4):
			var ang: float = float(k) * (TAU * 0.25) + _rng.randf_range(-0.25, 0.25)
			var dst: Vector3 = from_pos + Vector3(cos(ang) * 4.4, _rng.randf_range(-0.4, 1.8), sin(ang) * 4.4)
			spawn_lightning_arc(from_pos, dst, volt)
	_emit_embers(from_pos, gold, _scaled_count(22), 7.0, 19.0)
	_spawn_shockwave(from_pos, Vector3.BACK, 4.4, 0.26, volt)


func spawn_legendary_aftershock(pos: Vector3) -> void:
	_ensure_initialized()
	var amber := Color(1.0, 0.80, 0.26, 1.0)
	var dust := Color(0.76, 0.70, 0.58, 1.0)
	spawn_blast_light(pos + Vector3(0.0, 0.6, 0.0), amber, 14.0, 6.8, 0.24)
	_spawn_shockwave(pos + Vector3(0.0, 0.16, 0.0), Vector3.UP, 6.8, 0.40, amber)
	_spawn_shockwave(pos + Vector3(0.0, 0.22, 0.0), Vector3.UP, 4.6, 0.30, dust)
	spawn_collapse_dust_vents(pos, 6.5, 160)
	_emit_shards(pos + Vector3(0.0, 0.2, 0.0), dust, _scaled_count(18), 5.5, 14.5)
	_emit_embers(pos + Vector3(0.0, 0.3, 0.0), amber, _scaled_count(16), 5.0, 13.0)
	if _rubble_sim != null:
		_rubble_sim.wake_rubble_in_sphere(pos, 6.8, 13.5)


func spawn_equipment_drop_burst(pos: Vector3, rarity: String = "legendary") -> void:
	_ensure_initialized()
	var is_leg: bool = (rarity.to_lower() == "legendary")
	var main_col: Color = Color(1.0, 0.84, 0.18, 1.0) if is_leg else Color(0.28, 0.86, 1.0, 1.0)
	var bright_col: Color = main_col.lightened(0.38)
	spawn_blast_light(pos, main_col, 22.0 if is_leg else 14.0, 10.0 if is_leg else 6.8, 0.36)
	_spawn_flash_core(pos, 3.0 if is_leg else 2.0, 0.18, Color(main_col.r * 2.6, main_col.g * 2.4, main_col.b * 2.2))
	_spawn_shockwave(pos, Vector3.UP, 7.4 if is_leg else 4.8, 0.48, main_col)
	_spawn_shockwave(pos, Vector3.BACK, 5.6 if is_leg else 3.6, 0.40, bright_col)
	_emit_embers(pos, bright_col, _scaled_count(36 if is_leg else 22), 7.5, 21.0)
	_emit_shards(pos, main_col, _scaled_count(22 if is_leg else 12), 6.0, 16.0)


func is_finisher_beacon_visible() -> bool:
	return _finisher_beacon != null and _finisher_beacon.visible


func sync_finisher_beacon(armed: bool, target_pos: Vector3, dt: float) -> void:
	_ensure_initialized()
	if _finisher_beacon == null:
		return
	if not armed:
		if _finisher_beacon.visible:
			_finisher_beacon.visible = false
		_finisher_dust_accum = 0.0
		return
	_finisher_beacon.visible = true
	_finisher_beacon.position = target_pos
	var pulse: float = 0.5 + 0.5 * sin(_time * 7.5)
	var ring_sc: float = lerpf(0.92, 1.32, pulse)
	_finisher_ring.scale = Vector3(ring_sc, 1.0, ring_sc)
	_finisher_ring.rotation = Vector3(sin(_time * 2.4) * 0.22, _time * 2.8, cos(_time * 2.1) * 0.18)
	var gold := Color(1.0, 0.86, 0.20, 0.92)
	var mag := Color(1.0, 0.28, 0.84, 0.92)
	_finisher_ring_mat.albedo_color = gold.lerp(mag, pulse)
	var needle_w: float = lerpf(0.75, 1.35, 1.0 - pulse)
	_finisher_needle.scale = Vector3(needle_w, 1.0, needle_w)
	_finisher_needle.rotation.y = -_time * 3.6
	var n_col: Color = mag.lerp(gold, pulse)
	n_col.a = lerpf(0.42, 0.78, pulse)
	_finisher_needle_mat.albedo_color = n_col

	_finisher_dust_accum += clampf(dt, 0.0, 0.1)
	if _finisher_dust_accum >= 0.16:
		_finisher_dust_accum = 0.0
		if _can_spawn_smoke(target_pos):
			_emit_smoke_cubes(target_pos, Color(0.66, 0.60, 0.52), _scaled_count(3), 0.9, 2.8, 0.78)
		_emit_embers(target_pos, Color(1.0, 0.72, 0.22), _scaled_count(4), 3.0, 8.5)


func sync_adaptive_assist(snap: Dictionary, dt: float) -> void:
	_ensure_initialized()
	if _finisher_beacon == null:
		return
	if snap.is_empty():
		sync_finisher_beacon(false, Vector3.ZERO, dt)
		return
	var armed: bool = bool(snap.get("armed", false))
	if armed:
		sync_finisher_beacon(true, snap.get("target_pos", Vector3.ZERO), dt)
		return
	var stage: int = int(snap.get("assist_stage", 0))
	if stage <= 0:
		sync_finisher_beacon(false, Vector3.ZERO, dt)
		return
	var target_pos: Vector3 = snap.get("last_core_pos", snap.get("target_pos", Vector3.ZERO))
	_finisher_beacon.visible = true
	_finisher_beacon.position = target_pos
	var is_homing: bool = (stage >= 2)
	var pulse_spd: float = 11.5 if is_homing else 5.8
	var pulse: float = 0.5 + 0.5 * sin(_time * pulse_spd)
	var ring_sc: float = lerpf(0.76, 1.08, pulse) if is_homing else lerpf(1.02, 1.38, pulse)
	_finisher_ring.scale = Vector3(ring_sc, 1.0, ring_sc)
	_finisher_ring.rotation = Vector3(sin(_time * 3.8) * 0.28, _time * (6.2 if is_homing else 2.2), cos(_time * 3.2) * 0.22)
	var col_a: Color = Color(1.0, 0.88, 0.16, 0.94) if is_homing else Color(0.24, 0.94, 1.0, 0.88)
	var col_b: Color = Color(0.45, 0.96, 1.0, 0.94) if is_homing else Color(1.0, 0.86, 0.22, 0.88)
	_finisher_ring_mat.albedo_color = col_a.lerp(col_b, pulse)
	var needle_w: float = lerpf(0.85, 1.35, pulse) if is_homing else lerpf(0.65, 1.05, pulse)
	_finisher_needle.scale = Vector3(needle_w, 1.0, needle_w)
	_finisher_needle.rotation.y = -_time * (5.8 if is_homing else 2.6)
	var n_col: Color = col_b.lerp(col_a, pulse)
	n_col.a = lerpf(0.48, 0.82, pulse) if is_homing else lerpf(0.32, 0.64, pulse)
	_finisher_needle_mat.albedo_color = n_col

	_finisher_dust_accum += clampf(dt, 0.0, 0.1)
	if is_homing and _finisher_dust_accum >= 0.14:
		_finisher_dust_accum = 0.0
		var ang: float = _time * 6.5
		var orb_p: Vector3 = target_pos + Vector3(cos(ang) * 1.4, 0.6 + sin(ang * 1.7) * 0.5, sin(ang) * 1.4)
		_emit_embers(orb_p, Color(1.0, 0.92, 0.32), _scaled_count(3), 1.8, 5.2)


func spawn_finisher_climax(pos: Vector3) -> void:
	_ensure_initialized()
	if _finisher_beacon != null:
		_finisher_beacon.visible = false
	_finisher_dust_accum = 0.0
	if _opp_beacon != null:
		_opp_beacon.visible = false
	_opp_kind_cached = -1
	var gold := Color(1.0, 0.82, 0.20, 1.0)
	var blaze := Color(1.0, 0.48, 0.12, 1.0)
	spawn_blast_light(pos + Vector3(0.0, 1.8, 0.0), gold, 30.0, 12.5, 0.42)
	_spawn_flash_core(pos + Vector3(0.0, 0.8, 0.0), 5.2, 0.22, Color(2.8, 2.0, 0.75))
	_spawn_shockwave(pos + Vector3(0.0, 0.35, 0.0), Vector3.UP, 12.5, 0.56, gold)
	_spawn_shockwave(pos + Vector3(0.0, 0.65, 0.0), Vector3.BACK, 9.8, 0.46, blaze)
	emit_collapse_dust_cloud(pos, 7.5, Color(0.68, 0.62, 0.54), 34)
	_emit_fire_cubes(pos, blaze, _scaled_count(20), 3.8, 11.5, 1.45)
	_emit_embers(pos, gold, _scaled_count(44), 9.0, 24.0)
	if _rubble_sim != null:
		_rubble_sim.wake_rubble_in_sphere(pos, 13.0, 17.0)


func is_opportunity_beacon_visible() -> bool:
	return _opp_beacon != null and _opp_beacon.visible


func sync_opportunity_beacon(snap: Dictionary, _dt: float) -> void:
	_ensure_initialized()
	if _opp_beacon == null:
		return
	if snap.is_empty() or not bool(snap.get("active", false)):
		if _opp_beacon.visible:
			_opp_beacon.visible = false
		return
	var kind: int = int(snap.get("kind", 1))
	var pos: Vector3 = snap.get("pos", Vector3.ZERO)
	var ttl: float = maxf(0.0, float(snap.get("ttl", 10.0)))
	var max_ttl: float = maxf(0.1, float(snap.get("max_ttl", 18.0)))
	var frac: float = clampf(ttl / max_ttl, 0.18, 1.0)

	_opp_beacon.visible = true
	_opp_beacon.position = pos + Vector3(0.0, 0.45 + sin(_time * 4.5) * 0.28, 0.0)
	_opp_diamond.rotation = Vector3(0.0, _time * 3.4, sin(_time * 2.2) * 0.16)
	var halo_sc: float = lerpf(0.35, 1.25, frac)
	_opp_halo.scale = Vector3(halo_sc, 1.0, halo_sc)
	_opp_halo.rotation = Vector3(PI * 0.5 + sin(_time * 2.6) * 0.22, _time * 2.4, 0.0)

	if kind != _opp_kind_cached:
		_opp_kind_cached = kind
		var c: Color = _opportunity_kind_color(kind)
		_opp_diamond_mat.albedo_color = c
		_opp_diamond_mat.emission = c
		_opp_halo_mat.albedo_color = Color(c.r, c.g, c.b, 0.88)


func spawn_opportunity_claimed(pos: Vector3, kind: int = 1) -> void:
	_ensure_initialized()
	if _opp_beacon != null:
		_opp_beacon.visible = false
	var c: Color = _opportunity_kind_color(kind)
	spawn_blast_light(pos, c, 20.0, 10.0, 0.34)
	_spawn_flash_core(pos, 3.4, 0.16, Color(c.r * 2.5, c.g * 2.4, c.b * 2.4))
	_spawn_shockwave(pos, Vector3.UP, 8.2, 0.44, c)
	_spawn_shockwave(pos, Vector3.BACK, 6.4, 0.38, c.lightened(0.35))
	_emit_embers(pos, c.lightened(0.25), _scaled_count(36), 8.5, 22.0)
	_emit_shards(pos, c, _scaled_count(22), 7.0, 18.0)


func spawn_stadium_cataclysm(pos: Vector3) -> void:
	_ensure_initialized()
	var gold := Color(1.0, 0.86, 0.18, 1.0)
	var cyan := Color(0.26, 0.96, 1.0, 1.0)
	var mag := Color(1.0, 0.32, 0.86, 1.0)
	spawn_blast_light(pos + Vector3(0.0, 2.5, 0.0), gold, 34.0, 13.5, 0.48)
	_spawn_flash_core(pos + Vector3(0.0, 1.0, 0.0), 5.6, 0.24, Color(2.9, 2.3, 0.9))
	_spawn_shockwave(pos + Vector3(0.0, 0.4, 0.0), Vector3.UP, 14.0, 0.62, gold)
	_spawn_shockwave(pos + Vector3(0.0, 0.7, 0.0), Vector3.BACK, 11.2, 0.52, cyan)
	emit_collapse_dust_cloud(pos, 8.5, Color(0.68, 0.62, 0.56), 34)
	_emit_fire_cubes(pos, Color(1.0, 0.52, 0.12), _scaled_count(22), 4.5, 13.0, 1.50)
	# Celebratory firework bursts across the stadium sky
	const FW_COLS: Array[Color] = [Color(1.0, 0.86, 0.20), Color(0.26, 0.96, 1.0), Color(1.0, 0.34, 0.84)]
	for k: int in range(3):
		var fp: Vector3 = pos + Vector3(float(k - 1) * 5.2, 5.5 + float(k % 2) * 2.2, -1.5)
		_emit_embers(fp, FW_COLS[k], _scaled_count(22), 7.5, 22.0)
		spawn_lightning_arc(pos + Vector3(0.0, 0.5, 0.0), fp, mag if k == 2 else cyan)
	if _rubble_sim != null:
		_rubble_sim.wake_rubble_in_sphere(pos, 15.0, 18.0)


func spawn_synergy_effect(ev: Dictionary) -> void:
	_ensure_initialized()
	var sid: String = str(ev.get("synergy_id", "")).to_upper()
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	var phase: String = str(ev.get("phase", "")).to_lower()
	match sid:
		"THERMAL_FRACTURE":
			var orange := Color(1.0, 0.55, 0.26, 1.0)
			var ice := Color(0.45, 0.96, 1.0, 1.0)
			spawn_blast_light(pos, orange, 18.0, 9.2, 0.28)
			_spawn_flash_core(pos, 3.4, 0.16, Color(2.4, 1.8, 1.6))
			_spawn_shockwave(pos + Vector3(0.0, 0.25, 0.0), Vector3.UP, 7.8, 0.42, orange)
			_spawn_shockwave(pos, Vector3.BACK, 6.2, 0.36, ice)
			_emit_shards(pos, ice, _scaled_count(22), 7.0, 18.5)
			_emit_embers(pos, orange, _scaled_count(28), 8.0, 20.0)
			if _can_spawn_smoke(pos):
				_emit_smoke_cubes(pos, Color(0.82, 0.90, 0.94), _scaled_count(12), 1.8, 5.2, 0.95)
		"HYDRO_ARC":
			var cyan := Color(0.22, 0.91, 1.0, 1.0)
			spawn_blast_light(pos, cyan, 16.0, 8.8, 0.24)
			_spawn_shockwave(pos, Vector3.UP, 5.6, 0.32, cyan)
			var pts_v: Variant = ev.get("arc_points", null)
			if pts_v is PackedVector3Array and (pts_v as PackedVector3Array).size() >= 2:
				var pts: PackedVector3Array = pts_v as PackedVector3Array
				for k: int in range(mini(pts.size() - 1, 14)):
					spawn_lightning_arc(pts[k], pts[k + 1], cyan)
					_emit_metal_sparks(pts[k + 1], Vector3.UP, Color(0.75, 0.98, 1.0), _scaled_count(3), 5.0, 13.0)
			else:
				for k: int in range(4):
					var ang: float = float(k) * (TAU * 0.25)
					var dst: Vector3 = pos + Vector3(cos(ang) * 4.5, _rng.randf_range(-0.6, 1.8), sin(ang) * 4.5)
					spawn_lightning_arc(pos, dst, cyan)
			_emit_embers(pos, Color(0.80, 0.98, 1.0), _scaled_count(20), 6.5, 17.0)
		"SINGULARITY_DETONATION":
			var violet := Color(0.72, 0.36, 1.0, 1.0)
			if phase == "implode":
				spawn_blast_light(pos, violet, 16.0, 7.5, 0.28)
				_spawn_shockwave(pos, Vector3.BACK, 4.2, 0.26, violet)
				_emit_inward_ring(pos, 5.5, violet, _scaled_count(22))
				if _can_spawn_smoke(pos):
					_emit_smoke_cubes(pos, Color(0.18, 0.10, 0.28), _scaled_count(8), 1.0, 3.0, 0.85)
			else:
				var blaze := Color(1.0, 0.50, 0.16, 1.0)
				spawn_blast_light(pos + Vector3(0.0, 1.5, 0.0), violet, 32.0, 13.5, 0.42)
				_spawn_flash_core(pos, 5.4, 0.22, Color(2.4, 1.3, 2.9))
				_spawn_shockwave(pos + Vector3(0.0, 0.3, 0.0), Vector3.UP, 12.5, 0.56, violet)
				_spawn_shockwave(pos + Vector3(0.0, 0.5, 0.0), Vector3.BACK, 10.2, 0.46, blaze)
				emit_collapse_dust_cloud(pos, 7.8, Color(0.46, 0.36, 0.54), 30)
				_emit_fire_cubes(pos, blaze, _scaled_count(20), 4.0, 12.5, 1.45)
				_emit_embers(pos, violet, _scaled_count(38), 9.0, 24.0)
				if _rubble_sim != null:
					_rubble_sim.wake_rubble_in_sphere(pos, 14.0, 18.0)
		"MOLTEN_TUNNELER":
			var molten := Color(1.0, 0.37, 0.10, 1.0)
			var gold := Color(1.0, 0.80, 0.22, 1.0)
			var end_p: Vector3 = ev.get("tunnel_end", pos + Vector3(0.0, 0.0, -10.0))
			spawn_blast_light(pos, molten, 20.0, 10.0, 0.30)
			_spawn_shockwave(pos, Vector3.BACK, 6.0, 0.36, molten)
			for b: int in range(2):
				spawn_lightning_arc(pos, end_p, gold if b == 0 else molten)
			for s: int in range(5):
				var p_step: Vector3 = pos.lerp(end_p, float(s) / 4.0)
				_emit_fire_cubes(p_step, molten, _scaled_count(5), 2.5, 8.5, 1.15)
				_emit_metal_sparks(p_step, Vector3.UP, gold, _scaled_count(5), 7.5, 19.0)
		"CRYO_SHATTER":
			var glacier := Color(0.49, 0.94, 1.0, 1.0)
			spawn_blast_light(pos, glacier, 20.0, 9.6, 0.30)
			_spawn_flash_core(pos, 3.8, 0.16, Color(1.4, 2.5, 2.9))
			_spawn_shockwave(pos + Vector3(0.0, 0.25, 0.0), Vector3.UP, 8.4, 0.44, glacier)
			_spawn_shockwave(pos, Vector3.BACK, 6.6, 0.36, Color(0.84, 0.98, 1.0, 0.96))
			_emit_glass_panes(pos, Color(0.76, 0.96, 1.0, 0.78), _scaled_count(24), 6.5, 18.0)
			_emit_shards(pos, glacier, _scaled_count(26), 7.5, 19.5)
			_emit_metal_sparks(pos, Vector3.UP, Color(0.86, 0.99, 1.0), _scaled_count(14), 7.0, 18.0)
		"CLUSTER_BARRAGE":
			var amber := Color(1.0, 0.72, 0.18, 1.0)
			spawn_blast_light(pos, amber, 18.0, 9.5, 0.28)
			_spawn_flash_core(pos, 3.2, 0.15, Color(2.6, 1.8, 0.55))
			_spawn_shockwave(pos, Vector3.UP, 6.2, 0.36, amber)
			var subs_v: Variant = ev.get("sub_positions", null)
			if subs_v is PackedVector3Array and not (subs_v as PackedVector3Array).is_empty():
				var subs: PackedVector3Array = subs_v as PackedVector3Array
				for k: int in range(mini(subs.size(), 6)):
					_emit_fire_cubes(subs[k], amber, _scaled_count(5), 3.0, 9.5, 1.15)
					_emit_metal_sparks(subs[k], Vector3.UP, Color(1.0, 0.88, 0.35), _scaled_count(6), 7.5, 19.0)
					if _can_spawn_smoke(subs[k]):
						_emit_smoke_cubes(subs[k], Color(0.30, 0.26, 0.24), _scaled_count(3), 1.4, 4.2, 0.85)
			else:
				_emit_fire_cubes(pos, amber, _scaled_count(14), 3.5, 10.5, 1.25)
				_emit_metal_sparks(pos, Vector3.UP, Color(1.0, 0.88, 0.35), _scaled_count(16), 8.0, 21.0)
		_:
			spawn_explosion(pos, 3.8, VoxelTypes.Element.FIRE)


static func _opportunity_kind_color(kind: int) -> Color:
	match kind:
		2: return Color(1.0, 0.30, 0.10) # UNSTABLE_REACTOR
		3: return Color(0.22, 0.96, 1.0) # SUPPLY_CACHE
		4: return Color(0.84, 0.42, 1.0) # TREASURE_VAULT
		_: return Color(1.0, 0.86, 0.16) # GOLDEN_CORE


func tick(dt: float) -> void:
	_ensure_initialized()
	if dt <= 0.0:
		return
	_time += dt

	if _active_light_count > 0:
		_tick_blast_lights(dt)
	if _arc_active > 0:
		_tick_lightning_arcs(dt)
	if _flash_active > 0:
		_tick_flash_cores(dt)
	if _active_ring_count > 0:
		_tick_shockwaves(dt)
	if _active_beam_count > 0:
		_tick_orbital_beams(dt)


func _tick_orbital_beams(dt: float) -> void:
	for i: int in range(MAX_ORBITAL_BEAMS):
		if _beam_active[i] == 0:
			continue
		var age: float = _beam_age[i] + dt
		_beam_age[i] = age
		var t: float = age * _beam_inv_dur[i]
		if t >= 1.0:
			_beam_active[i] = 0
			_active_beam_count -= 1
			_beams[i].visible = false
			continue
		var inv_t: float = 1.0 - t
		var width_sc: float = lerpf(4.4, 0.25, t * t) if t > 0.18 else lerpf(1.4, 4.4, t / 0.18)
		_beams[i].scale = Vector3(width_sc, 1.0, width_sc)
		_beams[i].rotation.y = age * 4.5
		var c: Color = Color(1.0, 0.92, 0.55).lerp(Color(0.32, 0.94, 1.0), clampf(t * 1.4, 0.0, 1.0))
		c.a = inv_t * 0.92
		_beam_mats[i].albedo_color = c


func _tick_blast_lights(dt: float) -> void:
	for i: int in range(MAX_BLAST_LIGHTS):
		if _light_active[i] == 0:
			continue
		var age: float = _light_age[i] + dt
		_light_age[i] = age
		var t: float = age * _light_inv_dur[i]
		if t >= 1.0:
			_light_active[i] = 0
			_active_light_count -= 1
			_blast_lights[i].light_energy = 0.0
			_blast_lights[i].visible = false
			continue
		# Punchy initial 20% peak then rapid exponential crevice ember falloff
		var inv_t: float = 1.0 - t
		var falloff: float = 1.0 if t < 0.16 else (inv_t * inv_t * 1.35)
		_blast_lights[i].light_energy = _light_peak[i] * clampf(falloff, 0.0, 1.0)


func _tick_lightning_arcs(dt: float) -> void:
	var i: int = 0
	while i < _arc_active:
		var age: float = _arc_age[i] + dt
		var t: float = age * _arc_inv_dur[i]
		if t >= 1.0:
			var last: int = _arc_active - 1
			_arc_active = last
			if i != last:
				_arc_a[i] = _arc_a[last]
				_arc_b[i] = _arc_b[last]
				_arc_thick[i] = _arc_thick[last]
				_arc_age[i] = _arc_age[last]
				_arc_inv_dur[i] = _arc_inv_dur[last]
				var moved_c: Color = _arc_color[last]
				_arc_color[i] = moved_c
				_arc_mm.set_instance_color(i, moved_c)
				_write_arc_transform(i, 1.0 - _arc_age[i] * _arc_inv_dur[i])
			continue
		_arc_age[i] = age
		var flicker: float = (1.0 - t) * (0.72 + 0.45 * absf(sin(_time * 95.0 + float(i) * 1.7)))
		_write_arc_transform(i, maxf(0.08, flicker))
		i += 1
	_arc_mm.visible_instance_count = _arc_active


func _write_arc_transform(idx: int, thick_mult: float) -> void:
	var a: Vector3 = _arc_a[idx]
	var b: Vector3 = _arc_b[idx]
	var delta: Vector3 = b - a
	var length: float = maxf(0.02, delta.length())
	var mid: Vector3 = (a + b) * 0.5
	var dir: Vector3 = delta / length
	var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.96 else Vector3.RIGHT
	var basis: Basis = Basis.looking_at(dir, up_ref)
	var th: float = _arc_thick[idx] * thick_mult
	_arc_mm.set_instance_transform(idx, Transform3D(basis.scaled(Vector3(th, th, length)), mid))


func _spawn_flash_core(pos: Vector3, max_scale: float, duration: float, color: Color) -> void:
	if _flash_intensity <= 0.001:
		return
	var scaled_col := Color(color.r * _flash_intensity, color.g * _flash_intensity, color.b * _flash_intensity, color.a)
	var idx: int
	if _flash_active < MAX_FLASH_CORES:
		idx = _flash_active
		_flash_active += 1
	else:
		idx = 0
	_flash_pos[idx] = pos
	_flash_max_sc[idx] = maxf(0.5, max_scale)
	_flash_age[idx] = 0.0
	_flash_inv_dur[idx] = 1.0 / maxf(0.05, duration)
	_flash_color[idx] = scaled_col
	_flash_mm.set_instance_color(idx, scaled_col)
	_flash_mm.set_instance_transform(idx, Transform3D(Basis.IDENTITY * 0.35, pos))
	_flash_mm.visible_instance_count = _flash_active


func _tick_flash_cores(dt: float) -> void:
	var i: int = 0
	while i < _flash_active:
		var age: float = _flash_age[i] + dt
		var t: float = age * _flash_inv_dur[i]
		if t >= 1.0:
			var last: int = _flash_active - 1
			_flash_active = last
			if i != last:
				_flash_pos[i] = _flash_pos[last]
				_flash_max_sc[i] = _flash_max_sc[last]
				_flash_age[i] = _flash_age[last]
				_flash_inv_dur[i] = _flash_inv_dur[last]
				var mc: Color = _flash_color[last]
				_flash_color[i] = mc
				_flash_mm.set_instance_color(i, mc)
			continue
		_flash_age[i] = age
		# Rapidly pop open then snap shut into smoke
		var sc_curve: float = sin(t * PI)
		var sc: float = maxf(0.05, _flash_max_sc[i] * sc_curve)
		var rot := Basis(Vector3.UP, age * 9.0) * Basis(Vector3.RIGHT, age * 6.5)
		_flash_mm.set_instance_transform(i, Transform3D(rot * sc, _flash_pos[i]))
		i += 1
	_flash_mm.visible_instance_count = _flash_active


func _tick_shockwaves(dt: float) -> void:
	for i: int in range(MAX_SHOCKWAVES):
		if _ring_active[i] == 0:
			continue
		var age: float = _ring_age[i] + dt
		_ring_age[i] = age
		var t: float = age * _ring_inv_dur[i]
		if t >= 1.0:
			_ring_active[i] = 0
			_active_ring_count -= 1
			_rings[i].visible = false
			continue
		var inv_t: float = 1.0 - t
		var eased: float = 1.0 - inv_t * inv_t * inv_t
		var rad: float = lerpf(0.28, _ring_max_radius[i], eased)
		_rings[i].scale = Vector3(rad, 1.0, rad)
		var c: Color = _ring_mats[i].albedo_color
		c.a = inv_t * 0.88
		_ring_mats[i].albedo_color = c


func _spawn_shockwave(pos: Vector3, normal: Vector3, max_radius: float, duration: float, color: Color) -> void:
	if _flash_intensity <= 0.001:
		return
	var idx: int = _ring_cursor
	_ring_cursor = (_ring_cursor + 1) % MAX_SHOCKWAVES
	if _ring_active[idx] == 0:
		_ring_active[idx] = 1
		_active_ring_count += 1

	var ring: MeshInstance3D = _rings[idx]
	ring.position = pos
	var n: Vector3 = normal.normalized()
	if absf(n.dot(Vector3.UP)) > 0.98:
		ring.basis = Basis.IDENTITY
	else:
		ring.basis = Basis(Quaternion(Vector3.UP, n))
	ring.scale = Vector3(0.28, 1.0, 0.28)
	ring.visible = true

	var scaled_c := Color(color.r, color.g, color.b, color.a * _flash_intensity)
	_ring_mats[idx].albedo_color = scaled_c
	_ring_age[idx] = 0.0
	_ring_inv_dur[idx] = 1.0 / maxf(0.02, duration)
	_ring_max_radius[idx] = max_radius


func _emit_smoke_cubes(pos: Vector3, base_col: Color, count: int, min_spd: float, max_spd: float, scale_mult: float) -> void:
	for _i: int in range(count):
		var off := Vector3(_rng.randf_range(-0.55, 0.55), _rng.randf_range(-0.3, 0.55), _rng.randf_range(-0.55, 0.45))
		var p: Vector3 = pos + off
		if not _can_spawn_smoke(p):
			continue
		var dir := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(0.15, 1.25),
			_rng.randf_range(-1.0, 0.35)
		).normalized()
		var vel: Vector3 = dir * _rng.randf_range(min_spd, max_spd)
		var sc: float = _rng.randf_range(0.65, 1.35) * scale_mult
		var shade: float = _rng.randf_range(0.75, 1.20)
		var c := Color(
			clampf(base_col.r * shade, 0.04, 1.0),
			clampf(base_col.g * shade, 0.04, 1.0),
			clampf(base_col.b * shade, 0.04, 1.0),
			1.0
		)
		_smoke_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), p), vel, c, Color.BLACK, EMIT_FLAGS)


func _emit_fire_cubes(pos: Vector3, base_col: Color, count: int, min_spd: float, max_spd: float, scale_mult: float) -> void:
	for _i: int in range(count):
		var off := Vector3(_rng.randf_range(-0.35, 0.35), _rng.randf_range(-0.25, 0.35), _rng.randf_range(-0.35, 0.35))
		var dir := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-0.1, 1.2),
			_rng.randf_range(-1.0, 1.0)
		).normalized()
		var vel: Vector3 = dir * _rng.randf_range(min_spd, max_spd)
		var sc: float = _rng.randf_range(0.75, 1.45) * scale_mult
		_fire_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), pos + off), vel, base_col, Color.BLACK, EMIT_FLAGS)


func _emit_shards(pos: Vector3, color: Color, count: int, min_spd: float, max_spd: float) -> void:
	for _i: int in range(count):
		var dir := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-0.15, 1.25),
			_rng.randf_range(-0.85, 1.0)
		).normalized()
		var vel: Vector3 = dir * _rng.randf_range(min_spd, max_spd)
		var sc: float = _rng.randf_range(0.60, 1.35)
		_shard_gpu.emit_particle(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), pos), vel, color, Color.BLACK, EMIT_FLAGS)


func _emit_embers(pos: Vector3, color: Color, count: int, min_spd: float, max_spd: float) -> void:
	var xform := Transform3D(Basis.IDENTITY, pos)
	for _i: int in range(count):
		var dir := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-0.3, 1.25),
			_rng.randf_range(-1.0, 1.0)
		).normalized()
		var vel: Vector3 = dir * _rng.randf_range(min_spd, max_spd)
		_ember_gpu.emit_particle(xform, vel, color, Color.BLACK, EMIT_FLAGS)


func _emit_wood_splinters(pos: Vector3, color: Color, count: int, min_spd: float, max_spd: float) -> void:
	for _i: int in range(count):
		var dir := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.15, 1.25), _rng.randf_range(-0.85, 1.0)).normalized()
		var rot := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)) * Basis(Vector3.RIGHT, _rng.randf_range(-1.0, 1.0))
		var sc: float = _rng.randf_range(0.70, 1.25)
		_wood_gpu.emit_particle(Transform3D(rot * sc, pos), dir * _rng.randf_range(min_spd, max_spd), color, Color.BLACK, EMIT_FLAGS)


func _emit_glass_panes(pos: Vector3, color: Color, count: int, min_spd: float, max_spd: float) -> void:
	for _i: int in range(count):
		var dir := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.10, 1.20), _rng.randf_range(-0.85, 1.0)).normalized()
		var rot := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)) * Basis(Vector3.FORWARD, _rng.randf_range(-1.2, 1.2))
		var sc: float = _rng.randf_range(0.65, 1.22)
		_glass_gpu.emit_particle(Transform3D(rot * sc, pos), dir * _rng.randf_range(min_spd, max_spd), color, Color.BLACK, EMIT_FLAGS)


func _emit_metal_sparks(pos: Vector3, bias_dir: Vector3, color: Color, count: int, min_spd: float, max_spd: float) -> void:
	var b_dir: Vector3 = bias_dir.normalized() if bias_dir.length_squared() > 0.01 else Vector3.UP
	for _i: int in range(count):
		var rand_v := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.15, 1.15), _rng.randf_range(-1.0, 1.0)).normalized()
		var dir: Vector3 = (rand_v * 0.72 + b_dir * 0.45).normalized()
		var up_r: Vector3 = Vector3.UP if absf(dir.y) < 0.94 else Vector3.RIGHT
		var xform := Transform3D(Basis.looking_at(dir, up_r), pos)
		_spark_gpu.emit_particle(xform, dir * _rng.randf_range(min_spd, max_spd), color, Color.BLACK, EMIT_FLAGS)


func _spawn_rubble_delegated(pos: Vector3, color: Color, count: int, power: float, radius: float, is_ember: bool) -> void:
	if _rubble_sim != null:
		_rubble_sim.spawn_burst(pos, color, _scaled_count(count), power, radius, is_ember)


func _can_spawn_smoke(pos: Vector3) -> bool:
	return pos.distance_squared_to(_player_guard_pos) >= SMOKE_PLAYER_EXCLUSION_SQ


func _scaled_count(base: int) -> int:
	return maxi(1, int(round(float(base) * _quality_scale * _debris_density)))
