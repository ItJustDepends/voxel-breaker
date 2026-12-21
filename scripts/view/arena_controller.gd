class_name ArenaController
extends Node3D

## Arena diorama orchestrator: delegates camera (ArenaCamera), ball/entity views (BallSwarmView),
## cinematics (DestructionCinematics), and Structural X-Ray (StructuralXrayView).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const DioramaKitScript := preload("res://scripts/levels/diorama_kit.gd")
const VoxelChunkViewScript := preload("res://scripts/view/voxel_chunk_view.gd")
const VoxelRubbleSimScript := preload("res://scripts/view/voxel_rubble_sim.gd")
const FallingBodyPoolScript := preload("res://scripts/view/falling_voxel_body.gd")
const WorkerRigPoolScript := preload("res://scripts/view/worker_rig_pool.gd")
const ArenaCameraScript := preload("res://scripts/view/arena_camera.gd")
const BallSwarmViewScript := preload("res://scripts/view/ball_swarm_view.gd")
const DestructionCinematicsScript := preload("res://scripts/view/destruction_cinematics.gd")
const UpgradeTierVisualsScript := preload("res://scripts/view/upgrade_tier_visuals.gd")
const VoidWellSystemScript := preload("res://scripts/sim/void_well_system.gd")
const StructuralXrayViewScript := preload("res://scripts/view/structural_xray_view.gd")

const VOID_SWIRL_INTERVAL: float = 0.06
const VOID_RUBBLE_RADIUS_MULT: float = 1.25
const VOID_RUBBLE_PULL: float = 38.0

const BIOME_PRESETS: Dictionary = {
	VoxelTypes.BiomeId.GOLDEN_VIADUCT: [
		Color(0.18, 0.44, 0.80), Color(0.86, 0.80, 0.68), Color(0.22, 0.20, 0.17), Color(0.50, 0.45, 0.38),
		Color(0.80, 0.76, 0.68), 0.0011, 0.70, Color(1.0, 0.94, 0.82), 2.15, Vector3(-38.0, 34.0, 0.0),
		Color(0.54, 0.78, 1.0), 0.44, Vector3(-18.0, -146.0, 0.0),
	],
	VoxelTypes.BiomeId.INDUSTRIAL_DEPOT: [
		Color(0.28, 0.38, 0.52), Color(0.68, 0.72, 0.76), Color(0.18, 0.19, 0.21), Color(0.46, 0.48, 0.50),
		Color(0.64, 0.69, 0.74), 0.0015, 0.78, Color(0.98, 0.96, 0.92), 1.85, Vector3(-48.0, 32.0, 0.0),
		Color(0.62, 0.76, 0.92), 0.46, Vector3(-22.0, -148.0, 0.0),
	],
	VoxelTypes.BiomeId.NORDIC_FROSTSPIRE: [
		Color(0.14, 0.36, 0.72), Color(0.76, 0.88, 0.98), Color(0.26, 0.34, 0.44), Color(0.66, 0.76, 0.86),
		Color(0.74, 0.86, 0.96), 0.0011, 0.76, Color(0.96, 0.98, 1.0), 2.05, Vector3(-34.0, 42.0, 0.0),
		Color(0.48, 0.78, 1.0), 0.52, Vector3(-20.0, -138.0, 0.0),
	],
	VoxelTypes.BiomeId.CLOCKWORK_GORGE: [
		Color(0.16, 0.44, 0.80), Color(0.90, 0.82, 0.64), Color(0.26, 0.20, 0.16), Color(0.56, 0.45, 0.34),
		Color(0.84, 0.76, 0.60), 0.0012, 0.68, Color(1.0, 0.92, 0.76), 2.18, Vector3(-40.0, -32.0, 0.0),
		Color(0.54, 0.78, 1.0), 0.42, Vector3(-18.0, 148.0, 0.0),
	],
	VoxelTypes.BiomeId.SUNSET_FORTRESS: [
		Color(0.14, 0.22, 0.46), Color(0.96, 0.58, 0.36), Color(0.20, 0.15, 0.16), Color(0.58, 0.38, 0.28),
		Color(0.84, 0.56, 0.40), 0.0013, 0.64, Color(1.0, 0.80, 0.58), 2.25, Vector3(-28.0, 38.0, 0.0),
		Color(0.46, 0.68, 0.98), 0.48, Vector3(-20.0, -142.0, 0.0),
	],
}

@onready var _world_env: WorldEnvironment = $WorldEnvironment
@onready var _key_light: DirectionalLight3D = $KeyLight
@onready var _camera: Camera3D = $MainCamera
@onready var _court_root: Node3D = $CourtGeometry
@onready var _debris_vfx: DebrisVfx = $DebrisVfx
@onready var _audio: AudioManager = $AudioManager

var audio: AudioManager:
	get:
		_ensure_built()
		return _audio

var _built: bool = false
var _void_vfx_accum: float = 0.0
var _env: Environment
var _sky_mat: ProceduralSkyMaterial
var _rim_light: DirectionalLight3D
var _current_biome: int = -1
var _current_plot_tier: int = 2
var _shadow_quality_cached: int = 1
var _time_elapsed: float = 0.0

var _cam_ctrl: ArenaCameraScript = null
var _ball_swarm: BallSwarmViewScript = null
var _cinematics: DestructionCinematicsScript = null
var _chunk_view: VoxelChunkViewScript = null
var _rubble_sim: VoxelRubbleSimScript = null
var _falling_pool: FallingBodyPoolScript = null
var _player_rig: PlayerRig = null
var _worker_pool: WorkerRigPoolScript = null
var _scenic_root: Node3D = null
var _scenic_skirt_node: Node3D = null
var _fallback_apron: MeshInstance3D = null
var _xray_view: StructuralXrayViewScript = null
var _last_grid: VoxelGrid = null
var _tier_cache: PackedInt32Array = PackedInt32Array([-1, -1, -1, -1, -1])


func _ready() -> void:
	_ensure_built()


func _exit_tree() -> void:
	if _cinematics != null:
		_cinematics.reset()


func _ensure_built() -> void:
	if _built:
		return
	_built = true

	_resolve_nodes()
	_setup_environment_and_lights()
	_build_scenic_container()
	set_biome_lighting(VoxelTypes.BiomeId.GOLDEN_VIADUCT)
	_cam_ctrl = ArenaCameraScript.new()
	_cam_ctrl.setup(_camera)
	_ball_swarm = BallSwarmViewScript.new()
	_ball_swarm.setup(self)
	_cinematics = DestructionCinematicsScript.new()


func _resolve_nodes() -> void:
	_world_env = _ensure_child_node(_world_env, "WorldEnvironment", WorldEnvironment.new) as WorldEnvironment
	_key_light = _ensure_child_node(_key_light, "KeyLight", DirectionalLight3D.new) as DirectionalLight3D
	_camera = _ensure_child_node(_camera, "MainCamera", Camera3D.new) as Camera3D
	_court_root = _ensure_child_node(_court_root, "CourtGeometry", Node3D.new) as Node3D
	_debris_vfx = _ensure_child_node(_debris_vfx, "DebrisVfx", DebrisVfx.new) as DebrisVfx
	_audio = _ensure_child_node(_audio, "AudioManager", AudioManager.new) as AudioManager
	var legacy: Node = get_node_or_null("VoxelWorld")
	if legacy is Node3D:
		(legacy as Node3D).visible = false; legacy.set_process(false); legacy.set_physics_process(false)
	_chunk_view = _ensure_child_node(null, "VoxelChunkWorld", VoxelChunkViewScript.new) as VoxelChunkViewScript
	_rubble_sim = _ensure_child_node(null, "VoxelRubbleSim", VoxelRubbleSimScript.new) as VoxelRubbleSimScript
	if _rubble_sim != null: _rubble_sim.setup(1536)
	if _debris_vfx != null and _rubble_sim != null: _debris_vfx.set_rubble_sim(_rubble_sim)
	_falling_pool = _ensure_child_node(null, "FallingBodyPool", FallingBodyPoolScript.new) as FallingBodyPoolScript
	_player_rig = _ensure_child_node(null, "PlayerRig", PlayerRig.new) as PlayerRig
	_worker_pool = _ensure_child_node(null, "WorkerRigPool", WorkerRigPoolScript.new) as WorkerRigPoolScript
	_xray_view = _ensure_child_node(null, "StructuralXrayView", StructuralXrayViewScript.new) as StructuralXrayViewScript


func _ensure_child_node(existing: Node, node_name: String, factory: Callable) -> Node:
	if existing != null: return existing
	var found: Node = get_node_or_null(node_name)
	if found != null: return found
	var created: Node = factory.call() as Node
	created.name = node_name; add_child(created)
	return created


func _setup_environment_and_lights() -> void:
	_sky_mat = ProceduralSkyMaterial.new(); _sky_mat.sun_angle_max = 26.0; _sky_mat.sun_curve = 0.08
	var sky := Sky.new(); sky.sky_material = _sky_mat
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY; _env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; _env.ambient_light_sky_contribution = 0.85; _env.ambient_light_energy = 0.68
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX; _env.tonemap_exposure = 1.04; _env.tonemap_white = 6.0
	_env.glow_enabled = true; _env.glow_intensity = 0.45; _env.glow_bloom = 0.18; _env.glow_hdr_threshold = 1.15
	_env.ssao_enabled = true; _env.ssao_radius = 0.75; _env.ssao_intensity = 0.85; _env.ssao_power = 1.6
	_env.fog_enabled = true; _env.fog_density = 0.0012; _env.fog_aerial_perspective = 0.35; _env.fog_sun_scatter = 0.25
	_world_env.environment = _env
	_key_light.shadow_enabled = true; _key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_key_light.directional_shadow_max_distance = 115.0; _key_light.shadow_bias = 0.026; _key_light.shadow_normal_bias = 0.50; _key_light.shadow_blur = 0.55
	_rim_light = _ensure_child_node(null, "RimLight", DirectionalLight3D.new) as DirectionalLight3D
	_rim_light.shadow_enabled = false


func set_biome_lighting(biome_id: int, plot_tier: int = -1) -> void:
	_ensure_built()
	var target_tier: int = plot_tier if plot_tier >= 0 else _current_plot_tier
	var biome_changed: bool = (biome_id != _current_biome)
	if not biome_changed and target_tier == _current_plot_tier:
		return
	_current_biome = biome_id; _current_plot_tier = target_tier
	_apply_shadow_distance_for_tier()
	if biome_changed:
		var p: Array = BIOME_PRESETS.get(biome_id, BIOME_PRESETS[VoxelTypes.BiomeId.GOLDEN_VIADUCT])
		_sky_mat.sky_top_color = p[0]; _sky_mat.sky_horizon_color = p[1]; _sky_mat.ground_bottom_color = p[2]; _sky_mat.ground_horizon_color = p[3]
		_env.fog_light_color = p[4]; _env.fog_density = float(p[5]); _env.ambient_light_energy = float(p[6])
		_key_light.light_color = p[7]; _key_light.light_energy = float(p[8]); _key_light.rotation_degrees = p[9]
		_rim_light.light_color = p[10]; _rim_light.light_energy = float(p[11]); _rim_light.rotation_degrees = p[12]
	_rebuild_scenic_skirt(biome_id, target_tier)


func set_shop_open(open: bool) -> void:
	_ensure_built(); if _cam_ctrl != null: _cam_ctrl.set_shop_open(open)

func set_camera_shake_scale(scale_val: float) -> void:
	_ensure_built(); if _cam_ctrl != null: _cam_ctrl.set_camera_shake_scale(scale_val)

func set_cinematics_enabled(enabled: bool) -> void:
	_ensure_built(); if _cinematics != null: _cinematics.set_cinematics_enabled(enabled)

func set_cosmetic_trail(trail_id: String) -> void:
	_ensure_built(); if _ball_swarm != null: _ball_swarm.set_cosmetic_trail(trail_id)

func set_colorblind_mode(enabled: bool) -> void:
	_ensure_built(); if _ball_swarm != null: _ball_swarm.set_colorblind_mode(enabled)

func skip_active_cinematic() -> void:
	if _cinematics != null: _cinematics.skip_active_cinematic()

func set_photo_mode(enabled: bool) -> void:
	_ensure_built(); if _cam_ctrl != null: _cam_ctrl.set_photo_mode(enabled, _last_grid)

func is_photo_mode() -> bool:
	return _cam_ctrl != null and _cam_ctrl.is_photo_mode()

func step_photo_camera(dt: float, move_vec: Vector3, look_delta: Vector2, fast: bool) -> void:
	if _cam_ctrl != null: _cam_ctrl.step_photo_camera(dt, move_vec, look_delta, fast)

func set_xray_mode(enabled: bool) -> void:
	_ensure_built(); if _xray_view != null: _xray_view.set_enabled(enabled, _last_grid)

func is_xray_mode() -> bool:
	return _xray_view != null and _xray_view.is_enabled()


func _apply_shadow_distance_for_tier() -> void:
	if _key_light == null: return
	_key_light.directional_shadow_max_distance = (105.0 if _shadow_quality_cached == 0 else (115.0 if _shadow_quality_cached == 1 else 125.0)) + (15.0 if _current_plot_tier >= 3 else 0.0)


func _build_scenic_container() -> void:
	_scenic_root = Node3D.new(); _scenic_root.name = "ScenicVoxelDiorama"; _court_root.add_child(_scenic_root)
	_fallback_apron = MeshInstance3D.new(); _fallback_apron.name = "FallbackVoxelApron"
	var ab := BoxMesh.new(); ab.size = Vector3(31.2, VoxelTypes.APRON_GROUND_Y, 19.0); _fallback_apron.mesh = ab
	var am := StandardMaterial3D.new(); am.albedo_color = Color(0.52, 0.49, 0.43); am.roughness = 0.90
	_fallback_apron.material_override = am; _fallback_apron.position = Vector3(0.0, VoxelTypes.APRON_GROUND_Y * 0.5, 1.5)
	_fallback_apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; _scenic_root.add_child(_fallback_apron)


func _rebuild_scenic_skirt(biome_id: int, plot_tier: int = 2) -> void:
	if _scenic_root == null: return
	if _scenic_skirt_node != null and is_instance_valid(_scenic_skirt_node):
		_scenic_skirt_node.queue_free(); _scenic_skirt_node = null
	var built: bool = false
	var sd: Dictionary = DioramaKitScript.build_scenic_skirt(biome_id, plot_tier)
	if not sd.is_empty():
		var mm: MultiMeshInstance3D = _build_scenic_skirt_multimesh(sd)
		if mm != null:
			_scenic_skirt_node = mm; _scenic_root.add_child(_scenic_skirt_node); built = true
	if _fallback_apron != null: _fallback_apron.visible = not built


func _build_scenic_skirt_multimesh(data: Dictionary) -> MultiMeshInstance3D:
	var xf_v: Variant = data.get("transforms", [])
	if not (xf_v is Array) or (xf_v as Array).is_empty(): return null
	var xfs: Array = xf_v as Array
	var n: int = xfs.size()
	var cols: PackedColorArray = data.get("colors", PackedColorArray())
	var ems: PackedFloat32Array = data.get("emissive", PackedFloat32Array())
	var ub := BoxMesh.new(); ub.size = Vector3.ONE
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode blend_mix,depth_draw_opaque,cull_back,diffuse_lambert,specular_schlick_ggx;\nuniform float u_inv_vs=2.1333333;\nvarying flat vec3 v_col;varying flat float v_emit;varying vec3 v_wp;varying flat vec3 v_wn;\nfloat h31(vec3 p){p=fract(p*vec3(0.1031,0.1030,0.0973));p+=dot(p,p.yxz+33.33);return fract((p.x+p.y)*p.z);}\nvoid vertex(){v_col=COLOR.rgb;v_emit=INSTANCE_CUSTOM.r;v_wp=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;v_wn=normalize((MODEL_MATRIX*vec4(NORMAL,0.0)).xyz);}\nvoid fragment(){float j=(h31(floor((v_wp-v_wn*0.01)*u_inv_vs))-0.5)*0.10;ALBEDO=clamp(v_col*(1.0+j)*(1.0+v_wn.y*0.06-abs(v_wn.x)*0.03),vec3(0.0),vec3(1.0));ROUGHNESS=v_emit>0.05?0.25:0.90;METALLIC=0.0;SPECULAR=0.14;EMISSION=v_col*v_emit;}\n"
	var sm := ShaderMaterial.new(); sm.shader = sh
	sm.set_shader_parameter("u_inv_vs", 1.0 / maxf(0.05, float(data.get("voxel_size", VoxelTypes.GRID_VOXEL_SIZE))))
	ub.material = sm
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true; mm.mesh = ub; mm.instance_count = n
	for i: int in range(n):
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_color(i, cols[i] if i < cols.size() else Color(0.55, 0.52, 0.46))
		mm.set_instance_custom_data(i, Color(ems[i] if i < ems.size() else 0.0, 0.0, 0.0, 0.0))
	var mmi := MultiMeshInstance3D.new(); mmi.name = "ScenicVoxelSkirtMM"; mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mmi.custom_aabb = AABB(Vector3(-48.0, -2.0, -78.0), Vector3(96.0, 34.0, 102.0))
	return mmi


func setup_from_sim(sim: GameSim) -> void:
	_ensure_built()
	if sim == null: return
	_last_grid = sim.grid
	var grid_tier: int = sim.grid.plot_tier if sim.grid != null else 2
	var b_id: int = sim.stage_meta.biome_id if sim.stage_meta != null else (_current_biome if _current_biome >= 0 else VoxelTypes.BiomeId.GOLDEN_VIADUCT)
	set_biome_lighting(b_id, grid_tier)
	if _chunk_view != null: _chunk_view.rebuild_all(sim.grid)
	if _xray_view != null and _xray_view.is_enabled(): _xray_view.refresh_from_grid(sim.grid)
	if _rubble_sim != null: _rubble_sim.clear()
	if _falling_pool != null: _falling_pool.clear()
	if _worker_pool != null: _worker_pool.clear_all()
	_debris_vfx.clear_all()
	_cam_ctrl.reset_for_sim(sim); _ball_swarm.reset()
	if _cinematics != null: _cinematics.reset()
	_tier_cache.fill(-1); _sync_tiers(sim, false)
	if _player_rig != null and sim.player != null and sim.player.state != null:
		_player_rig.reset_pose(sim.player.state.pos, sim.player.state.aim_yaw)
	_ball_swarm.update_core_beacons(sim, _time_elapsed); _ball_swarm.update_called_shot_beacon(sim.grid, sim.contracts.get_ui_snapshot() if sim.contracts != null else {}, _time_elapsed)
	_cam_ctrl.update(sim, _player_rig, _time_elapsed, 0.016); _ball_swarm.update_balls_and_trails(sim, 0.016); _ball_swarm.update_orbs_and_hazards(sim, _time_elapsed)
	if _worker_pool != null: _worker_pool.sync_from_sim(sim, 0.016); _worker_pool.sync_echo_clones(sim.get_echo_clone_state(), 0.016)
	_ball_swarm.update_return_telegraphs(sim, _time_elapsed)


func sync_from_sim(sim: GameSim, events: Array[Dictionary], render_dt: float) -> void:
	_ensure_built()
	if sim == null: return
	_last_grid = sim.grid
	var dt: float = clampf(render_dt, 0.0, 0.1); _time_elapsed += dt
	if _cinematics != null: _cinematics.tick(clampf(render_dt / maxf(0.05, Engine.time_scale), 0.0, 0.1))
	_sync_tiers(sim, true)
	if sim.grid_rebuilt:
		set_biome_lighting(sim.stage_meta.biome_id if sim.stage_meta != null else _current_biome, sim.grid.plot_tier if sim.grid != null else _current_plot_tier)
		if _chunk_view != null: _chunk_view.rebuild_all(sim.grid)
		if _xray_view != null: _xray_view.mark_dirty()
		sim.grid_rebuilt = false
	elif _chunk_view != null:
		_chunk_view.sync_dirty_chunks(sim.grid)
	if _xray_view != null: _xray_view.tick(sim.grid, dt)
	if not events.is_empty(): _process_events(sim, events)
	if _chunk_view != null: _chunk_view.tick_flashes(dt); _chunk_view.tick_emergence(dt)
	if _falling_pool != null:
		var fe: Array[Dictionary] = _falling_pool.step(sim.grid, dt)
		if not fe.is_empty(): _handle_falling_events(fe)
	if _rubble_sim != null:
		_apply_void_wells_to_view(sim, dt)
		var be: Array[Dictionary] = _rubble_sim.step_and_upload(sim.grid, dt)
		if not be.is_empty(): _handle_rubble_bounces(be)
	if _player_rig != null:
		_player_rig.set_charge_ratio(sim.charge_ratio); _player_rig.sync_from_sim(sim, dt, _debris_vfx)
		_debris_vfx.set_player_guard_pos(_player_rig.global_position + Vector3(0.0, 1.3, 0.0))
	if _worker_pool != null:
		_worker_pool.sync_from_sim(sim, dt); _worker_pool.sync_echo_clones(sim.get_echo_clone_state(), dt)
	_debris_vfx.tick(dt)
	if _audio != null: _audio.flush_frame_destruction(); _audio.tick(dt)
	_ball_swarm.update_core_beacons(sim, _time_elapsed)
	_ball_swarm.update_called_shot_beacon(sim.grid, sim.contracts.get_ui_snapshot() if sim.contracts != null else {}, _time_elapsed)
	_cam_ctrl.update(sim, _player_rig, _time_elapsed, dt, _cinematics.get_camera_pullback() if _cinematics != null else 0.0, _cinematics.get_camera_yaw_offset() if _cinematics != null else 0.0, _cinematics.get_camera_pitch_offset() if _cinematics != null else 0.0)
	_ball_swarm.update_balls_and_trails(sim, dt); _ball_swarm.update_orbs_and_hazards(sim, _time_elapsed)
	_ball_swarm.update_return_telegraphs(sim, _time_elapsed)


func compute_crosshair_world_point(sim: GameSim) -> Vector3:
	_ensure_built(); return _cam_ctrl.compute_crosshair_world_point(sim)

func screen_to_strike_plane(screen_pos: Vector2) -> Vector2:
	_ensure_built(); return _cam_ctrl.screen_to_strike_plane(get_viewport(), screen_pos)

func warm_up_shaders() -> void:
	_ensure_built()
	if _chunk_view != null: _chunk_view.warm_up()
	if _player_rig != null: _player_rig.warm_up()
	if _debris_vfx != null: _debris_vfx.warm_up()


func apply_graphics_settings(cfg: Dictionary) -> void:
	_ensure_built()
	if _env != null:
		_env.glow_enabled = bool(cfg.get("bloom_enabled", true)); _env.ssao_enabled = bool(cfg.get("ssao_enabled", true))
	var sq: int = int(cfg.get("shadow_quality", 1))
	_shadow_quality_cached = sq
	if _key_light != null:
		_key_light.shadow_enabled = true
		_key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if sq == 0 else (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if sq == 1 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
		_key_light.shadow_blur = 0.35 if sq == 0 else (0.55 if sq == 1 else 0.70)
		_apply_shadow_distance_for_tier()
	if _debris_vfx != null: _debris_vfx.set_quality_tier(sq)
	if _rubble_sim != null: _rubble_sim.set_quality_cap(768 if sq == 0 else (1536 if sq == 1 else 2560))
	if cfg.has("camera_shake_scale"): set_camera_shake_scale(float(cfg["camera_shake_scale"]))
	if cfg.has("cinematics_enabled"): set_cinematics_enabled(bool(cfg["cinematics_enabled"]))
	if cfg.has("cosmetic_trail_id"): set_cosmetic_trail(str(cfg["cosmetic_trail_id"]))
	if cfg.has("colorblind_mode"): set_colorblind_mode(bool(cfg["colorblind_mode"]))


func _sync_tiers(sim: GameSim, announce: bool) -> void:
	if sim == null or sim.economy == null:
		return
	var e := sim.economy
	var res: Dictionary = UpgradeTierVisualsScript.evaluate_tier_changes(
		e.get_level("upg_ball_dmg") + e.get_level("upg_charge_swing") + e.get_level("upg_crater_radius"),
		e.get_level("crew_pitching_cannon"), e.get_level("crew_magnet_drone"),
		e.get_level("crew_rookie_batter") + e.get_level("crew_pro_slugger"),
		e.get_level("crew_orbital_beam"), _tier_cache
	)
	if bool(res["bat_changed"]) and _player_rig != null:
		_player_rig.set_visual_tier(_tier_cache[0])
		if announce and bool(res["bat_evolved"]):
			_debris_vfx.spawn_tier_evolution_burst(_player_rig.global_position, _tier_cache[0])
			_audio.play_tier_evolution(_tier_cache[0])
	if bool(res["crew_changed"]) and _worker_pool != null:
		_worker_pool.set_visual_tiers(_tier_cache[1], _tier_cache[2], _tier_cache[3])
		var ev_t: int = int(res["crew_evolved"])
		if announce and ev_t >= 0 and _player_rig != null:
			_debris_vfx.spawn_tier_evolution_burst(_player_rig.global_position, ev_t)
			_audio.play_tier_evolution(ev_t)


func _process_events(sim: GameSim, events: Array[Dictionary]) -> void:
	var caps := PackedInt32Array([0, 0, 0, 0]) # [0]=corrode, [1]=splash, [2]=void_crush, [3]=evo_impact
	var is_farm: bool = (sim.economy != null and sim.stage_number <= sim.economy.highest_stage_cleared)
	for ev: Dictionary in events:
		var ev_type: String = str(ev.get("type", ""))
		if _handle_impact_event(sim, ev, ev_type, is_farm, caps): continue
		if _handle_element_event(ev, ev_type, caps): continue
		_handle_stage_event(ev, ev_type, is_farm)


func _handle_impact_event(sim: GameSim, ev: Dictionary, ev_type: String, is_farm: bool, caps: PackedInt32Array) -> bool:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	match ev_type:
		"brick_hit":
			var mid: int = int(ev.get("mat_id", 1))
			var md: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mid)
			if _chunk_view != null: _chunk_view.add_hit_flash(pos, 1.0)
			_debris_vfx.spawn_brick_hit(pos, md.color if md != null else Color.WHITE)
			_audio.play_brick_hit(md.kind if md != null else VoxelTypes.BrickKind.STANDARD, pos, VoxelPalettes.get_audio_mat(mid))
			_ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 0.45)
		"brick_break":
			var kind: int = int(ev.get("kind", VoxelTypes.BrickKind.STANDARD))
			var mid: int = int(ev.get("mat_id", 1))
			_debris_vfx.spawn_brick_break(pos, ev.get("color", Color.WHITE), kind)
			_audio.queue_voxel_break(pos, VoxelPalettes.get_audio_mat(mid), str(ev.get("source", "ball")), int(ev.get("combo", sim.combo)))
			_ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 0.55)
			if kind == VoxelTypes.BrickKind.CORE:
				_cam_ctrl.add_trauma(0.30); _cam_ctrl.add_fov_punch(1.35); _cam_ctrl.apply_lateral_kick(pos, 0.12)
			_forward_rubble_list(ev, pos, 11.5)
			if _xray_view != null: _xray_view.mark_dirty()
		"explosion":
			var rad: float = float(ev.get("radius", 2.2))
			_debris_vfx.spawn_explosion(pos, rad, int(ev.get("element", VoxelTypes.Element.NONE)))
			_forward_rubble_list(ev, pos, 14.5 + rad * 1.4)
			_audio.play_explosion_ext(pos, int(ev.get("chain_depth", 0)), int(ev.get("destroyed_count", 24)))
			_cam_ctrl.add_trauma(clampf(0.18 + rad * 0.04, 0.18, 0.38)); _cam_ctrl.add_fov_punch(1.15); _cam_ctrl.apply_lateral_kick(pos, 0.12)
			if _xray_view != null: _xray_view.mark_dirty()
		"evolution_impact":
			var evo_id: String = str(ev.get("evo_id", ""))
			var tier: int = int(ev.get("tier", 1))
			if caps[3] < 3:
				caps[3] += 1
				_debris_vfx.spawn_evolution_impact(evo_id, pos, tier)
				_audio.play_evolution_impact(evo_id, tier, pos)
				_cam_ctrl.add_trauma(clampf(0.10 + float(tier) * 0.08, 0.14, 0.34))
				if tier >= 3: _cam_ctrl.add_fov_punch(1.20)
		"collapse", "chunk_detached":
			var count: int = int(ev.get("count", ev.get("voxel_count", 16)))
			var spread_x: float = float(ev.get("spread_x", 2.5))
			var blast_origin: Vector3 = ev.get("blast_origin", pos)
			if bool(ev.get("is_falling_body", false)) and _falling_pool != null:
				_falling_pool.spawn_from_collapse_event(ev, blast_origin)
			elif ev.has("positions") and _rubble_sim != null:
				var c_pos: Variant = ev.get("positions")
				if c_pos is PackedVector3Array and not (c_pos as PackedVector3Array).is_empty():
					_rubble_sim.spawn_from_voxel_list(c_pos as PackedVector3Array, ev.get("colors", PackedColorArray()), blast_origin, 9.5)
			else:
				var cells_var: Variant = ev.get("cells", null)
				if cells_var is PackedInt32Array and _falling_pool != null: _falling_pool.spawn_chunk(sim.grid, cells_var as PackedInt32Array, blast_origin)
			_debris_vfx.spawn_collapse_dust(pos, count, spread_x)
			_audio.play_collapse(pos, count, int(ev.get("dominant_mat", VoxelTypes.AudioMaterial.STONE)), spread_x)
			_cam_ctrl.add_trauma(clampf(float(count) * 0.004, 0.14, 0.48))
			if count >= BalanceConfigScript.COLLAPSE_PULLBACK_MIN_VOXELS:
				if _cinematics != null: _cinematics.trigger_collapse(count, bool(ev.get("is_farm_repeat", is_farm)))
				_debris_vfx.spawn_collapse_dust_vents(pos, spread_x, count)
				_debris_vfx.spawn_shockwave_ripple(pos, clampf(spread_x * 1.4, 4.0, 10.0))
				_audio.play_cascade_bass(count, pos)
				_audio.play_shockwave_ripple(clampf(float(count) / 260.0, 0.7, 1.5), pos)
			if _xray_view != null: _xray_view.mark_dirty()
		"bat_hit":
			var grade: int = int(ev.get("grade", VoxelTypes.HitGrade.GOOD))
			var meteor: bool = bool(ev.get("meteor", false))
			_debris_vfx.spawn_bat_hit(pos, grade, meteor, int(ev.get("element", VoxelTypes.Element.NONE)))
			_audio.play_bat_hit(grade, meteor, sim.sweet_spot_streak)
			_ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 1.0)
			if meteor:
				_cam_ctrl.add_trauma(0.44); _cam_ctrl.add_fov_punch(1.85); _cam_ctrl.apply_lateral_kick(pos + Vector3(0.0, 0.0, -3.0), 0.14)
				if _cinematics != null: _cinematics.trigger_hitstop(0.040, is_farm)
			elif grade == VoxelTypes.HitGrade.SWEET_SPOT:
				_cam_ctrl.add_trauma(0.32); _cam_ctrl.add_fov_punch(1.45); _cam_ctrl.apply_lateral_kick(pos + Vector3(0.0, 0.0, -3.0), 0.10)
				if _cinematics != null: _cinematics.trigger_hitstop(0.026, is_farm)
			elif grade == VoxelTypes.HitGrade.BUNT: _cam_ctrl.add_trauma(0.08)
			else: _cam_ctrl.add_trauma(0.16); _cam_ctrl.add_fov_punch(0.85)
		"wall_bounce": _debris_vfx.spawn_wall_bounce(pos, ev.get("normal", Vector3.UP)); _audio.play_wall_bounce(); _ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 0.38)
		"forecourt_hop": _debris_vfx.spawn_boot_dust(pos, Vector3.ZERO, 4, false); _audio.play_wall_bounce(); _ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 0.45)
		"bumper_hit": _debris_vfx.spawn_brick_hit(pos, Color(1.0, 0.92, 0.28)); _audio.play_bumper(pos)
		_: return false
	return true


func _handle_element_event(ev: Dictionary, ev_type: String, caps: PackedInt32Array) -> bool:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	match ev_type:
		"lightning_arc":
			var pts_v: Variant = ev.get("points", null)
			var audio_p: Vector3 = Vector3.ZERO
			var jumps: int = int(ev.get("jumps", 1))
			if pts_v is PackedVector3Array and (pts_v as PackedVector3Array).size() >= 2:
				var pts: PackedVector3Array = pts_v as PackedVector3Array
				jumps = maxi(jumps, pts.size() - 1)
				for k: int in range(pts.size() - 1): _debris_vfx.spawn_lightning_arc(pts[k], pts[k + 1])
				audio_p = pts[pts.size() - 1]
			else:
				audio_p = ev.get("to", Vector3.ZERO)
				_debris_vfx.spawn_lightning_arc(ev.get("from", Vector3.ZERO), audio_p)
			_audio.play_element_fx(VoxelTypes.Element.LIGHTNING, "arc", audio_p, 1.0, jumps)
		"lightning_flyby":
			var to_p: Vector3 = ev.get("to", Vector3.ZERO)
			var inten: float = float(ev.get("intensity", 1.0))
			_debris_vfx.spawn_lightning_flyby(ev.get("from", Vector3.ZERO), to_p, inten)
			if _chunk_view != null: _chunk_view.add_hit_flash(to_p, 0.55)
			_audio.play_lightning_flyby(inten, to_p)
		"reaction":
			var rn: String = str(ev.get("reaction", "OVERLOAD"))
			_debris_vfx.spawn_reaction_burst(rn, pos, float(ev.get("radius", 2.6)))
			_audio.play_element_fx(int(ev.get("element", VoxelTypes.Element.FIRE)), rn.to_lower(), pos, 1.4, 3)
			_cam_ctrl.add_trauma(0.32); _cam_ctrl.add_fov_punch(1.35); _cam_ctrl.apply_lateral_kick(pos, 0.12)
		"element_fx":
			var elem: int = int(ev.get("element", VoxelTypes.Element.NONE))
			var act: String = str(ev.get("action", "apply"))
			var inten: float = float(ev.get("intensity", 1.0))
			_debris_vfx.spawn_element_fx(elem, act, pos, inten)
			_audio.play_element_fx(elem, act, pos, inten, int(ev.get("jumps", 0)))
		"poison_splash":
			if caps[1] < 2:
				caps[1] += 1; var inten: float = float(ev.get("intensity", 1.0))
				_debris_vfx.spawn_poison_splash(pos, float(ev.get("radius", 1.6)), inten); _audio.play_poison_splash(inten, pos)
		"poison_corrode_break":
			if caps[0] < 3: caps[0] += 1; _debris_vfx.spawn_element_fx(4, "corrode", pos, 0.75)
		"void_well_spawn":
			_debris_vfx.spawn_void_well_open(pos, float(ev.get("radius", 3.6)), bool(ev.get("overcharged", false)))
			_audio.play_void_well(pos); _cam_ctrl.add_trauma(0.10)
		"void_well_merge": _debris_vfx.spawn_element_fx(VoxelTypes.Element.VOID, "apply", pos, 0.8)
		"void_crush_break":
			if caps[2] < 4: caps[2] += 1; _debris_vfx.spawn_element_fx(VoxelTypes.Element.VOID, "crush", pos, 0.8)
		"void_implode":
			var rad: float = float(ev.get("radius", 1.5))
			_debris_vfx.spawn_void_implode(pos, rad, int(ev.get("element", VoxelTypes.Element.VOID)))
			_forward_rubble_list(ev, pos, 12.5 + rad * 1.2)
			_audio.play_void_implode(pos, clampf(float(int(ev.get("destroyed_count", 12))) / 40.0, 0.6, 1.5))
			_cam_ctrl.add_trauma(clampf(0.20 + rad * 0.04, 0.20, 0.42)); _cam_ctrl.add_fov_punch(1.25); _cam_ctrl.apply_lateral_kick(pos, 0.12)
		"turret_fire": _debris_vfx.spawn_element_fx(VoxelTypes.Element.FIRE, "fire", pos, 0.8); _audio.play_turret_fire(pos)
		"turret_frozen":
			_debris_vfx.spawn_element_fx(VoxelTypes.Element.FROST, "freeze", pos, 1.35)
			_audio.play_element_fx(VoxelTypes.Element.FROST, "freeze", pos, 1.25, 0)
		"orb_caught":
			var elem: int = int(ev.get("element", VoxelTypes.Element.NONE))
			_debris_vfx.spawn_element_fx(elem, "apply", pos, 0.9); _audio.play_element_fx(elem, "apply", pos, 0.9, 0)
		"hazard_parry", "hazard_parried":
			_debris_vfx.spawn_bat_hit(pos, VoxelTypes.HitGrade.SWEET_SPOT, false, VoxelTypes.Element.FIRE)
			_audio.play_parry_fireball(); _cam_ctrl.add_trauma(0.28); _cam_ctrl.add_fov_punch(1.35)
		"shield_deflect": _debris_vfx.spawn_element_fx(VoxelTypes.Element.LIGHTNING, "deflect", pos, 0.7); _audio.play_shield_deflect(pos)
		"prism_split": _debris_vfx.spawn_element_fx(VoxelTypes.Element.FROST, "prism", pos, 1.2); _audio.play_prism_split(pos)
		_: return false
	return true


func _handle_stage_event(ev: Dictionary, ev_type: String, is_farm: bool) -> void:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	var ppos: Vector3 = _player_rig.global_position if _player_rig != null else Vector3.ZERO
	match ev_type:
		"swing_start": _audio.play_swing_start(bool(ev.get("meteor_ready", false)))
		"player_dash": _audio.play_dash()
		"vault_unlock": _debris_vfx.spawn_collapse_dust(pos, 24, 3.5); _audio.play_vault_unlock(pos); _cam_ctrl.add_trauma(0.26)
		"ball_missed":
			if int(ev.get("remaining_balls", 0)) <= 0: _audio.play_ball_missed(); _cam_ctrl.add_trauma(0.32)
		"stage_clear":
			_audio.play_stage_clear(); _cam_ctrl.add_trauma(0.30); _cam_ctrl.add_fov_punch(1.35); _spawn_stage_clear_crumble(ev.get("crumbled", []))
		"tti_cue": _audio.play_tti_cue()
		"golden_pinata_spawn": _audio.play_golden_spawn()
		"golden_pinata_smashed": _debris_vfx.spawn_golden_burst(pos); _audio.play_golden_smash(); _cam_ctrl.add_trauma(0.36); _cam_ctrl.add_fov_punch(1.65)
		"orbital_strike":
			_debris_vfx.spawn_orbital_beam(pos, maxi(0, _tier_cache[4])); _audio.play_orbital_beam(pos)
			_cam_ctrl.add_trauma(0.44); _cam_ctrl.add_fov_punch(1.75); _cam_ctrl.apply_lateral_kick(pos, 0.14)
		"split_gate":
			var mult: int = int(ev.get("mult", 2))
			_debris_vfx.spawn_split_gate_flash(pos, mult); _audio.play_split_gate(pos, mult)
		"team_hype": _debris_vfx.spawn_team_hype_pulse(ev.get("pos", ppos))
		"cannon_fire":
			if _worker_pool != null: _worker_pool.trigger_cannon_recoil(int(ev.get("slot", 0)))
			_debris_vfx.spawn_boot_dust(pos, Vector3.FORWARD, 4, true)
		"stage_expand":
			if _chunk_view != null: _chunk_view.start_emergence_animation(1.4)
			_audio.play_stage_expand(); _cam_ctrl.add_trauma(0.38)
		"ascension":
			_audio.play_ascension()
			if _player_rig != null: _debris_vfx.spawn_golden_burst(ppos + Vector3(0.0, 2.0, 0.0))
		"shop_buy": _audio.play_shop_buy()
		"charge_ready": _audio.play_charge_ready(int(ev.get("tier", 1)))
		"echo_clone_deployed": _debris_vfx.spawn_echo_clone_burst(pos, false)
		"echo_clone_swing": _debris_vfx.spawn_echo_clone_burst(pos, true); _audio.play_echo_clone_swing(pos)
		"called_shot_hit": _debris_vfx.spawn_golden_burst(pos); _cam_ctrl.add_trauma(0.28); _cam_ctrl.add_fov_punch(1.25)
		"final_core_shatter":
			if _cinematics != null and _cinematics.trigger_final_core_slowmo(bool(ev.get("is_farm_repeat", is_farm))): _audio.play_final_core_slowmo()
		"stage_record", "new_record", "stage_new_record": _audio.play_record_fanfare()
		"tier_evolution", "tier_evolved":
			var ev_tier: int = int(ev.get("tier", 1))
			_debris_vfx.spawn_tier_evolution_burst(ev.get("pos", ppos), ev_tier); _audio.play_tier_evolution(ev_tier)
		"evolution_unlocked":
			_debris_vfx.spawn_tier_evolution_burst(ev.get("pos", ppos), clampi(int(ev.get("tier", 1)) + 1, 1, 5))
			_audio.play_evolution_unlock(); _cam_ctrl.add_trauma(0.16)


func _apply_void_wells_to_view(sim: GameSim, dt: float) -> void:
	if sim.void_wells == null or sim.void_wells.get_active_count() == 0:
		_void_vfx_accum = 0.0; return
	_void_vfx_accum += dt
	var emit_swirl: bool = _void_vfx_accum >= VOID_SWIRL_INTERVAL
	if emit_swirl: _void_vfx_accum = 0.0
	for w: VoidWellSystemScript.Well in sim.void_wells.get_wells():
		if not w.active: continue
		_rubble_sim.apply_attractor(w.pos, w.radius * VOID_RUBBLE_RADIUS_MULT, VOID_RUBBLE_PULL * (w.pull / BalanceConfigScript.VOID_PULL_STRENGTH), dt)
		if emit_swirl: _debris_vfx.tick_void_well(w.pos, w.radius, clampf(w.ttl / maxf(0.01, w.max_ttl), 0.0, 1.0))


func _forward_rubble_list(ev: Dictionary, origin: Vector3, power: float) -> void:
	if not ev.has("rubble_positions") or _rubble_sim == null: return
	var rp: Variant = ev.get("rubble_positions")
	if rp is PackedVector3Array and not (rp as PackedVector3Array).is_empty():
		_rubble_sim.spawn_from_voxel_list(rp as PackedVector3Array, ev.get("rubble_colors", PackedColorArray()), origin, power)


func _spawn_stage_clear_crumble(crumbled_var: Variant) -> void:
	if not (crumbled_var is Array): return
	var crumbled: Array = crumbled_var
	var max_fx: int = mini(crumbled.size(), 32)
	var stride: int = maxi(1, int(floor(float(crumbled.size()) / float(maxi(1, max_fx)))))
	var idx: int = 0; var spawned: int = 0
	while idx < crumbled.size() and spawned < max_fx:
		if crumbled[idx] is Dictionary:
			var d: Dictionary = crumbled[idx]
			_debris_vfx.spawn_brick_break(d.get("pos", Vector3.ZERO), d.get("color", Color(0.65, 0.62, 0.56)), VoxelTypes.BrickKind.STANDARD)
		idx += stride; spawned += 1


func _handle_falling_events(fall_evs: Array[Dictionary]) -> void:
	for d: Dictionary in fall_evs:
		var pos: Vector3 = d.get("pos", Vector3.ZERO); var count: int = int(d.get("count", 18))
		var ev_t: String = str(d.get("type", "collapse_impact"))
		if ev_t == "collapse_impact":
			_debris_vfx.spawn_collapse_dust(pos, count, float(d.get("spread_x", 3.2)))
			if _rubble_sim != null:
				var rp: Variant = d.get("rubble_positions", d.get("positions", null))
				if rp is PackedVector3Array and not (rp as PackedVector3Array).is_empty():
					_rubble_sim.spawn_from_voxel_list(rp as PackedVector3Array, d.get("rubble_colors", d.get("colors", PackedColorArray())), pos, 11.5)
				else: _rubble_sim.spawn_burst(pos, d.get("color", Color(0.56, 0.52, 0.46)), mini(count, 28), 11.5, 1.8, false)
			if _audio != null: _audio.play_collapse(pos, count, VoxelTypes.AudioMaterial.STONE, 3.2)
			_cam_ctrl.add_trauma(0.25)
		elif ev_t == "collapse_dust": _debris_vfx.spawn_collapse_dust(pos, 4, 1.6)


func _handle_rubble_bounces(bounces: Array[Dictionary]) -> void:
	if _audio == null: return
	for i: int in range(mini(bounces.size(), 4)):
		var d: Dictionary = bounces[i]
		_audio.notify_rubble_bounce(d.get("pos", Vector3.ZERO), int(d.get("audio_mat", VoxelTypes.AudioMaterial.STONE)), float(d.get("speed", 6.0)))
