class_name ArenaController
extends Node3D

## Arena diorama orchestrator (camera, balls, cinematics, X-Ray, Clubhouse Trophy Shelf).

const BalCfg := preload("res://scripts/config/balance_config.gd")
const DioramaKit := preload("res://scripts/levels/diorama_kit.gd")
const ChunkView := preload("res://scripts/view/voxel_chunk_view.gd")
const RubbleSim := preload("res://scripts/view/voxel_rubble_sim.gd")
const FallingPool := preload("res://scripts/view/falling_voxel_body.gd")
const WorkerPool := preload("res://scripts/view/worker_rig_pool.gd")
const ArenaCam := preload("res://scripts/view/arena_camera.gd")
const BallSwarm := preload("res://scripts/view/ball_swarm_view.gd")
const Cinematics := preload("res://scripts/view/destruction_cinematics.gd")
const TierVisuals := preload("res://scripts/view/upgrade_tier_visuals.gd")
const VoidWells := preload("res://scripts/sim/void_well_system.gd")
const XrayView := preload("res://scripts/view/structural_xray_view.gd")
const TrophyShelf := preload("res://scripts/view/trophy_shelf_view.gd")
const BossRig := preload("res://scripts/view/boss_rig_overlay.gd")
const CorridorView := preload("res://scripts/view/corridor_powerup_view.gd")
const BiomeAtmo := preload("res://scripts/view/biome_atmosphere.gd")
const DemoProps := preload("res://scripts/view/demo_props_view.gd")
const Clubhouse3d := preload("res://scripts/view/clubhouse_3d_view.gd")
const StageEditor := preload("res://scripts/view/stage_editor_view.gd")

const VOID_SWIRL_INTERVAL: float = 0.06
const VOID_RUBBLE_RADIUS_MULT: float = 1.25
const VOID_RUBBLE_PULL: float = 38.0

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

var _built := false
var _void_vfx_accum := 0.0
var _env: Environment
var _sky_mat: ProceduralSkyMaterial
var _rim_light: DirectionalLight3D
var _current_biome := -1
var _current_plot_tier := 2
var _shadow_quality_cached := 1
var _time_elapsed := 0.0
var _cam_ctrl: ArenaCam
var _ball_swarm: BallSwarm
var _cinematics: Cinematics
var _chunk_view: ChunkView
var _rubble_sim: RubbleSim
var _falling_pool: FallingPool
var _player_rig: PlayerRig
var _worker_pool: WorkerPool
var _scenic_root: Node3D
var _scenic_skirt_node: Node3D
var _fallback_apron: MeshInstance3D
var _xray_view: XrayView
var _trophy_shelf: TrophyShelf
var _boss_rig: BossRig
var _corridor_view: CorridorView
var _biome_atmo: BiomeAtmo
var _demo_props_view: DemoProps
var _clubhouse_3d: Clubhouse3d
var _stage_editor: StageEditor
var _last_grid: VoxelGrid
var _finisher_armed := false
var _finisher_target := Vector3.ZERO
var _tier_cache := PackedInt32Array([-1, -1, -1, -1, -1])


func _ready() -> void: _ensure_built()
func _exit_tree() -> void:
	if _cinematics != null: _cinematics.reset()


func _ensure_built() -> void:
	if _built: return
	_built = true
	_resolve_nodes(); _setup_environment_and_lights(); _build_scenic_container()
	set_biome_lighting(VoxelTypes.BiomeId.GOLDEN_VIADUCT)
	_cam_ctrl = ArenaCam.new(); _cam_ctrl.setup(_camera)
	_ball_swarm = BallSwarm.new(); _ball_swarm.setup(self)
	_cinematics = Cinematics.new()


func _resolve_nodes() -> void:
	_world_env = _cn(_world_env, "WorldEnvironment", WorldEnvironment.new); _key_light = _cn(_key_light, "KeyLight", DirectionalLight3D.new)
	_camera = _cn(_camera, "MainCamera", Camera3D.new); _court_root = _cn(_court_root, "CourtGeometry", Node3D.new)
	_debris_vfx = _cn(_debris_vfx, "DebrisVfx", DebrisVfx.new); _audio = _cn(_audio, "AudioManager", AudioManager.new)
	var leg: Node = get_node_or_null("VoxelWorld")
	if leg is Node3D: (leg as Node3D).visible = false; leg.set_process(false); leg.set_physics_process(false)
	_chunk_view = _cn(null, "VoxelChunkWorld", ChunkView.new); _rubble_sim = _cn(null, "VoxelRubbleSim", RubbleSim.new)
	_rubble_sim.setup(3072); _rubble_sim.set_quality_cap(2048); _debris_vfx.set_rubble_sim(_rubble_sim)
	_falling_pool = _cn(null, "FallingBodyPool", FallingPool.new); _player_rig = _cn(null, "PlayerRig", PlayerRig.new)
	_worker_pool = _cn(null, "WorkerRigPool", WorkerPool.new); _xray_view = _cn(null, "StructuralXrayView", XrayView.new)
	_trophy_shelf = _cn(null, "ClubhouseTrophyShelf", TrophyShelf.new); _trophy_shelf.setup(_current_plot_tier)
	_boss_rig = _cn(null, "BossRigOverlay", BossRig.new); _corridor_view = _cn(null, "CorridorPowerupView", CorridorView.new)
	_biome_atmo = _cn(null, "BiomeAtmosphere", BiomeAtmo.new); _demo_props_view = _cn(null, "DemoPropsView", DemoProps.new)
	_clubhouse_3d = _cn(null, "Clubhouse3dView", Clubhouse3d.new); _stage_editor = _cn(null, "StageEditorView", StageEditor.new)


func _cn(existing: Node, node_name: String, factory: Callable) -> Variant:
	if existing != null: return existing
	var found: Node = get_node_or_null(node_name)
	if found != null: return found
	var created: Node = factory.call() as Node
	created.name = node_name; add_child(created)
	return created


func _setup_environment_and_lights() -> void:
	_sky_mat = ProceduralSkyMaterial.new(); _sky_mat.sun_angle_max = 26.0; _sky_mat.sun_curve = 0.08
	var sky := Sky.new(); sky.sky_material = _sky_mat; var e := Environment.new(); _env = e
	e.background_mode = Environment.BG_SKY; e.sky = sky; e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_sky_contribution = 0.85; e.ambient_light_energy = 0.5; e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 0.88; e.tonemap_white = 6.0; e.glow_enabled = true; e.glow_intensity = 0.34
	e.glow_bloom = 0.14; e.glow_hdr_threshold = 1.22; e.ssao_enabled = true; e.ssao_radius = 0.78
	e.ssao_intensity = 0.95; e.ssao_power = 1.7; e.fog_enabled = true; e.fog_density = 0.0012
	e.fog_aerial_perspective = 0.35; e.fog_sun_scatter = 0.25; _world_env.environment = e
	var kl := _key_light; kl.shadow_enabled = true; kl.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	kl.directional_shadow_max_distance = 115.0; kl.shadow_bias = 0.026; kl.shadow_normal_bias = 0.5; kl.shadow_blur = 0.55
	_rim_light = _cn(null, "RimLight", DirectionalLight3D.new); _rim_light.shadow_enabled = false
	_biome_atmo.setup(_env, _sky_mat, _key_light, _rim_light)


func set_biome_lighting(biome_id: int, plot_tier: int = -1) -> void:
	_ensure_built()
	var t: int = plot_tier if plot_tier >= 0 else _current_plot_tier; var ch := (biome_id != _current_biome)
	if not ch and t == _current_plot_tier: return
	_current_biome = biome_id; _current_plot_tier = t; _apply_shadow_distance_for_tier()
	if ch: _biome_atmo.apply_biome(biome_id)
	_rebuild_scenic_skirt(biome_id, t); _trophy_shelf.set_plot_tier(t)


func set_shop_open(open: bool) -> void: _ensure_built(); _cam_ctrl.set_shop_open(open)
func set_camera_shake_scale(v: float) -> void: _ensure_built(); _cam_ctrl.set_camera_shake_scale(v)
func set_cinematics_enabled(en: bool) -> void: _ensure_built(); _cinematics.set_cinematics_enabled(en)
func set_cosmetic_trail(id: String) -> void: _ensure_built(); _ball_swarm.set_cosmetic_trail(id)
func set_colorblind_mode(en: bool) -> void: _ensure_built(); _ball_swarm.set_colorblind_mode(en)
func skip_active_cinematic() -> void:
	if _cinematics != null: _cinematics.skip_active_cinematic()
func set_photo_mode(en: bool) -> void: _ensure_built(); _cam_ctrl.set_photo_mode(en, _last_grid)
func is_photo_mode() -> bool: return _cam_ctrl != null and _cam_ctrl.is_photo_mode()
func step_photo_camera(dt: float, mv: Vector3, ld: Vector2, fast: bool) -> void:
	if _cam_ctrl != null: _cam_ctrl.step_photo_camera(dt, mv, ld, fast)
func set_trailer_mode(en: bool) -> void: _ensure_built(); _cam_ctrl.set_trailer_mode(en)
func is_trailer_mode() -> bool: return _cam_ctrl != null and _cam_ctrl.is_trailer_mode()
func step_trailer_camera(dt: float, sim: GameSim = null) -> void:
	if _cam_ctrl != null: _cam_ctrl.step_trailer_camera(dt, sim)
func set_xray_mode(en: bool) -> void: _ensure_built(); _xray_view.set_enabled(en, _last_grid)
func is_xray_mode() -> bool: return _xray_view != null and _xray_view.is_enabled()
func get_trophy_shelf() -> TrophyShelf: _ensure_built(); return _trophy_shelf
func get_boss_rig_overlay() -> BossRig: _ensure_built(); return _boss_rig
func get_corridor_view() -> CorridorView: _ensure_built(); return _corridor_view
func get_biome_atmosphere() -> BiomeAtmo: _ensure_built(); return _biome_atmo
func get_demo_props_view() -> DemoProps: _ensure_built(); return _demo_props_view
func get_clubhouse_3d_view() -> Clubhouse3d: _ensure_built(); return _clubhouse_3d
func set_clubhouse_3d_mode(active: bool, sim: GameSim = null) -> void:
	_ensure_built(); if active and _stage_editor.is_active(): _stage_editor.set_active(false)
	_clubhouse_3d.set_active(active, sim); if active: _clubhouse_3d.apply_camera(_camera)
func is_clubhouse_3d_mode() -> bool: return _clubhouse_3d != null and _clubhouse_3d.is_active()
func step_clubhouse_orbit(dt: float, ld: Vector2 = Vector2.ZERO, mx: float = 0.0) -> void:
	if _clubhouse_3d != null and _clubhouse_3d.is_active(): _clubhouse_3d.step_orbit(dt, ld, mx); _clubhouse_3d.apply_camera(_camera)
func get_stage_editor_view() -> StageEditor: _ensure_built(); return _stage_editor
func set_stage_editor_mode(active: bool, session = null) -> void:
	_ensure_built()
	if active:
		if _clubhouse_3d.is_active(): _clubhouse_3d.set_active(false)
		if _cam_ctrl.is_photo_mode(): _cam_ctrl.set_photo_mode(false)
		if _cam_ctrl.is_trailer_mode(): _cam_ctrl.set_trailer_mode(false)
	_stage_editor.set_active(active, session); if active: _stage_editor.apply_camera(_camera)
func is_stage_editor_mode() -> bool: return _stage_editor != null and _stage_editor.is_active()
func step_stage_editor_orbit(dt: float, ld := Vector2.ZERO, zd := 0.0, py := 0.0) -> void:
	if _stage_editor != null and _stage_editor.is_active(): _stage_editor.step_orbit(dt, ld, zd, py); _stage_editor.apply_camera(_camera)


func _apply_shadow_distance_for_tier() -> void:
	_key_light.directional_shadow_max_distance = (105.0 if _shadow_quality_cached == 0 else (115.0 if _shadow_quality_cached == 1 else 125.0)) + (15.0 if _current_plot_tier >= 3 else 0.0)


func _build_scenic_container() -> void:
	_scenic_root = Node3D.new(); _scenic_root.name = "ScenicVoxelDiorama"; _court_root.add_child(_scenic_root)
	var fa := MeshInstance3D.new(); _fallback_apron = fa; fa.name = "FallbackVoxelApron"
	var ab := BoxMesh.new(); ab.size = Vector3(31.2, VoxelTypes.APRON_GROUND_Y, 19.0); fa.mesh = ab
	var am := StandardMaterial3D.new(); am.albedo_color = Color(0.52, 0.49, 0.43); am.roughness = 0.9
	fa.material_override = am; fa.position = Vector3(0, VoxelTypes.APRON_GROUND_Y * 0.5, 1.5)
	fa.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; _scenic_root.add_child(fa)


func _rebuild_scenic_skirt(biome_id: int, plot_tier: int = 2) -> void:
	if _scenic_root == null: return
	if _scenic_skirt_node != null and is_instance_valid(_scenic_skirt_node): _scenic_skirt_node.queue_free(); _scenic_skirt_node = null
	var built := false; var sd: Dictionary = DioramaKit.build_scenic_skirt(biome_id, plot_tier)
	if not sd.is_empty():
		var mm: MultiMeshInstance3D = _build_scenic_skirt_multimesh(sd)
		if mm != null: _scenic_skirt_node = mm; _scenic_root.add_child(_scenic_skirt_node); built = true
	_fallback_apron.visible = not built


func _build_scenic_skirt_multimesh(data: Dictionary) -> MultiMeshInstance3D:
	var xfs_v: Variant = data.get("transforms", [])
	if not (xfs_v is Array) or (xfs_v as Array).is_empty(): return null
	var xfs: Array = xfs_v; var n: int = xfs.size()
	var cols: PackedColorArray = data.get("colors", PackedColorArray()); var ems: PackedFloat32Array = data.get("emissive", PackedFloat32Array())
	var ub := BoxMesh.new(); ub.size = Vector3.ONE; var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode blend_mix,depth_draw_opaque,cull_back,diffuse_lambert,specular_schlick_ggx;\nuniform float u_inv_vs=2.1333333;\nvarying flat vec3 v_col;varying flat float v_emit;varying vec3 v_wp;varying flat vec3 v_wn;\nfloat h31(vec3 p){p=fract(p*vec3(.1031,.103,.0973));p+=dot(p,p.yxz+33.33);return fract((p.x+p.y)*p.z);}\nvoid vertex(){v_col=COLOR.rgb;v_emit=INSTANCE_CUSTOM.r;v_wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;v_wn=normalize((MODEL_MATRIX*vec4(NORMAL,0.)).xyz);}\nvoid fragment(){float j=(h31(floor((v_wp-v_wn*.01)*u_inv_vs))-.5)*.1;ALBEDO=clamp(v_col*(1.+j)*(1.+v_wn.y*.06-abs(v_wn.x)*.03),vec3(0.),vec3(1.));ROUGHNESS=v_emit>.05?.25:.9;METALLIC=0.;SPECULAR=.14;EMISSION=v_col*v_emit;}\n"
	var sm := ShaderMaterial.new(); sm.shader = sh; sm.set_shader_parameter("u_inv_vs", 1.0 / maxf(0.05, float(data.get("voxel_size", VoxelTypes.GRID_VOXEL_SIZE)))); ub.material = sm
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true; mm.mesh = ub; mm.instance_count = n
	for i: int in range(n):
		mm.set_instance_transform(i, xfs[i]); mm.set_instance_color(i, cols[i] if i < cols.size() else Color(0.55, 0.52, 0.46)); mm.set_instance_custom_data(i, Color(ems[i] if i < ems.size() else 0.0, 0, 0, 0))
	var mmi := MultiMeshInstance3D.new(); mmi.name = "ScenicVoxelSkirtMM"; mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mmi.custom_aabb = AABB(Vector3(-48,-2,-78), Vector3(96,34,102))
	return mmi


func setup_from_sim(sim: GameSim) -> void:
	_ensure_built()
	if sim == null: return
	_last_grid = sim.grid
	set_biome_lighting(sim.stage_meta.biome_id if sim.stage_meta != null else (_current_biome if _current_biome >= 0 else VoxelTypes.BiomeId.GOLDEN_VIADUCT), sim.grid.plot_tier if sim.grid != null else 2)
	_chunk_view.rebuild_all(sim.grid)
	if _xray_view.is_enabled(): _xray_view.refresh_from_grid(sim.grid)
	_rubble_sim.clear(); _falling_pool.clear(); _worker_pool.clear_all(); _finisher_armed = false
	_debris_vfx.clear_all(); _cam_ctrl.reset_for_sim(sim); _ball_swarm.reset(); _cinematics.reset()
	_tier_cache.fill(-1); _sync_tiers(sim, false)
	if sim.economy != null: _trophy_shelf.sync_unlocked_bosses(sim.economy.bosses_defeated)
	_boss_rig.sync_from_boss_snapshot(sim.get_boss_snapshot(), sim.grid, 0.0)
	_corridor_view.sync_from_snapshot(sim.corridor.get_snapshot() if sim.corridor != null else {}, 0.0)
	_demo_props_view.sync_from_snapshot(sim.demo_props.get_snapshot() if sim.demo_props != null else {}, 0.0)
	if sim.player != null and sim.player.state != null:
		_player_rig.sync_archetype_from_sim(sim); _player_rig.reset_pose(sim.player.state.pos, sim.player.state.aim_yaw)
	_ball_swarm.update_core_beacons(sim, _time_elapsed); _ball_swarm.update_called_shot_beacon(sim.grid, sim.contracts.get_ui_snapshot() if sim.contracts != null else {}, _time_elapsed)
	_sync_swarm_and_cam(sim, 0.016, false); _worker_pool.sync_from_sim(sim, 0.016); _worker_pool.sync_echo_clones(sim.get_echo_clone_state(), 0.016)


func _sync_swarm_and_cam(sim: GameSim, dt: float, use_cin: bool) -> void:
	if _stage_editor.is_active(): _stage_editor.apply_camera(_camera); return
	if _clubhouse_3d.is_active(): _clubhouse_3d.apply_camera(_camera); return
	var c: Cinematics = _cinematics if use_cin else null
	_cam_ctrl.update(sim, _player_rig, _time_elapsed, dt, c.get_camera_pullback() if c != null else 0.0, c.get_camera_yaw_offset() if c != null else 0.0, c.get_camera_pitch_offset() if c != null else 0.0)
	_ball_swarm.update_balls_and_trails(sim, dt); _ball_swarm.update_orbs_and_hazards(sim, _time_elapsed); _ball_swarm.update_return_telegraphs(sim, _time_elapsed)


func sync_from_sim(sim: GameSim, events: Array[Dictionary], render_dt: float) -> void:
	_ensure_built()
	if sim == null: return
	_last_grid = sim.grid; var dt: float = clampf(render_dt, 0.0, 0.1); _time_elapsed += dt
	_cinematics.tick(clampf(render_dt / maxf(0.05, Engine.time_scale), 0.0, 0.1)); _sync_tiers(sim, true)
	if sim.grid_rebuilt:
		set_biome_lighting(sim.stage_meta.biome_id if sim.stage_meta != null else _current_biome, sim.grid.plot_tier if sim.grid != null else _current_plot_tier)
		_chunk_view.rebuild_all(sim.grid); _xray_view.mark_dirty(); sim.grid_rebuilt = false
	else: _chunk_view.sync_dirty_chunks(sim.grid)
	_xray_view.tick(sim.grid, dt)
	if not events.is_empty(): _process_events(sim, events)
	_chunk_view.tick_flashes(dt); _chunk_view.tick_emergence(dt); _chunk_view.sync_machinery(sim, _time_elapsed, is_xray_mode())
	var fe := _falling_pool.step(sim.grid, dt); if not fe.is_empty(): _handle_falling_events(sim, fe)
	_apply_void_wells_to_view(sim, dt); var be := _rubble_sim.step_and_upload(sim.grid, dt); if not be.is_empty(): _handle_rubble_bounces(be)
	_player_rig.set_charge_ratio(sim.charge_ratio); _player_rig.sync_from_sim(sim, dt, _debris_vfx); _debris_vfx.set_player_guard_pos(_player_rig.global_position + Vector3(0, 1.3, 0))
	_worker_pool.sync_from_sim(sim, dt); _worker_pool.sync_echo_clones(sim.get_echo_clone_state(), dt)
	if sim.economy != null: _trophy_shelf.sync_unlocked_bosses(sim.economy.bosses_defeated)
	_trophy_shelf.tick(dt); _boss_rig.sync_from_boss_snapshot(sim.get_boss_snapshot(), sim.grid, dt)
	if sim.corridor != null: _corridor_view.sync_from_snapshot(sim.corridor.get_snapshot(), dt)
	if sim.demo_props != null: _demo_props_view.sync_from_snapshot(sim.demo_props.get_snapshot(), dt, _debris_vfx)
	_biome_atmo.tick(dt); _sync_finisher_vfx(sim, dt); _debris_vfx.tick(dt); _audio.flush_frame_destruction(); _audio.tick(dt)
	_ball_swarm.update_core_beacons(sim, _time_elapsed); _ball_swarm.update_called_shot_beacon(sim.grid, sim.contracts.get_ui_snapshot() if sim.contracts != null else {}, _time_elapsed)
	_sync_swarm_and_cam(sim, dt, true)


func compute_crosshair_world_point(sim: GameSim) -> Vector3: _ensure_built(); return _cam_ctrl.compute_crosshair_world_point(sim)
func screen_to_strike_plane(screen_pos: Vector2) -> Vector2: _ensure_built(); return _cam_ctrl.screen_to_strike_plane(get_viewport(), screen_pos)
func warm_up_shaders() -> void: _ensure_built(); _chunk_view.warm_up(); _player_rig.warm_up(); _debris_vfx.warm_up()


func apply_graphics_settings(cfg: Dictionary) -> void:
	_ensure_built()
	_env.glow_enabled = bool(cfg.get("bloom_enabled", true)); _env.ssao_enabled = bool(cfg.get("ssao_enabled", true))
	var sq: int = int(cfg.get("shadow_quality", 1)); _shadow_quality_cached = sq
	_key_light.shadow_enabled = true
	_key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if sq == 0 else (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if sq == 1 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	_key_light.shadow_blur = 0.35 if sq == 0 else (0.55 if sq == 1 else 0.70); _apply_shadow_distance_for_tier()
	_debris_vfx.set_quality_tier(sq); _rubble_sim.set_quality_cap(1024 if sq == 0 else (2048 if sq == 1 else 3072))
	if cfg.has("camera_shake_scale"): set_camera_shake_scale(float(cfg["camera_shake_scale"]))
	if cfg.has("cinematics_enabled"): set_cinematics_enabled(bool(cfg["cinematics_enabled"]))
	if cfg.has("cosmetic_trail_id"): set_cosmetic_trail(str(cfg["cosmetic_trail_id"]))
	if cfg.has("colorblind_mode"): set_colorblind_mode(bool(cfg["colorblind_mode"]))


func _sync_tiers(sim: GameSim, announce: bool) -> void:
	if sim == null or sim.economy == null: return
	var e := sim.economy
	var res: Dictionary = TierVisuals.evaluate_tier_changes(
		e.get_level("upg_ball_dmg") + e.get_level("upg_charge_swing") + e.get_level("upg_crater_radius"),
		e.get_level("crew_pitching_cannon"), e.get_level("crew_magnet_drone"),
		e.get_level("crew_rookie_batter") + e.get_level("crew_pro_slugger"), e.get_level("crew_orbital_beam"), _tier_cache
	)
	if bool(res["bat_changed"]):
		_player_rig.set_visual_tier(_tier_cache[0])
		if announce and bool(res["bat_evolved"]): _debris_vfx.spawn_tier_evolution_burst(_player_rig.global_position, _tier_cache[0]); _audio.play_tier_evolution(_tier_cache[0])
	if bool(res["crew_changed"]):
		_worker_pool.set_visual_tiers(_tier_cache[1], _tier_cache[2], _tier_cache[3])
		var ev_t: int = int(res["crew_evolved"])
		if announce and ev_t >= 0: _debris_vfx.spawn_tier_evolution_burst(_player_rig.global_position, ev_t); _audio.play_tier_evolution(ev_t)


func _process_events(sim: GameSim, events: Array[Dictionary]) -> void:
	var caps := PackedInt32Array([0, 0, 0, 0]); var is_farm: bool = (sim.economy != null and sim.stage_number <= sim.economy.highest_stage_cleared); var ppos: Vector3 = _player_rig.global_position
	for ev: Dictionary in events:
		var ev_type: String = str(ev.get("type", ""))
		if _handle_impact_event(sim, ev, ev_type, is_farm, caps): continue
		if _handle_element_event(ev, ev_type, caps): continue
		if _corridor_view.handle_m10_event(ev, ev_type, ppos, _debris_vfx, _audio, _cam_ctrl, _cinematics): continue
		if _demo_props_view.handle_m11_event(ev, ev_type, _debris_vfx, _audio, _cam_ctrl, _rubble_sim): continue
		_handle_stage_event(ev, ev_type, is_farm)


func _handle_impact_event(sim: GameSim, ev: Dictionary, ev_type: String, is_farm: bool, caps: PackedInt32Array) -> bool:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO); var vfx := _debris_vfx; var aud := _audio; var cam := _cam_ctrl
	match ev_type:
		"brick_hit":
			var mid: int = int(ev.get("mat_id", 1)); var md: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mid); var am: int = int(ev.get("audio_mat", VoxelPalettes.get_audio_mat(mid)))
			_chunk_view.add_hit_flash(pos, 1.0); vfx.spawn_brick_hit(pos, md.color if md != null else Color.WHITE, am)
			aud.play_brick_hit(md.kind if md != null else VoxelTypes.BrickKind.STANDARD, pos, am); _ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 0.45)
		"brick_break":
			var kind: int = int(ev.get("kind", VoxelTypes.BrickKind.STANDARD)); var mid: int = int(ev.get("mat_id", 1)); var am: int = int(ev.get("audio_mat", VoxelPalettes.get_audio_mat(mid)))
			vfx.spawn_brick_break(pos, ev.get("color", Color.WHITE), kind, am); aud.queue_voxel_break(pos, am, str(ev.get("source", "ball")), int(ev.get("combo", sim.combo)))
			_ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 0.55)
			if kind == VoxelTypes.BrickKind.CORE: cam.add_trauma(0.30); cam.add_fov_punch(1.35); cam.apply_lateral_kick(pos, 0.12)
			_forward_rubble_list(ev, pos, 8.4); _xray_view.mark_dirty()
		"explosion":
			var rad: float = float(ev.get("radius", 2.2))
			vfx.spawn_explosion(pos, rad, int(ev.get("element", 0))); _forward_rubble_list(ev, pos, 14.5 + rad * 1.4)
			aud.play_explosion_ext(pos, int(ev.get("chain_depth", 0)), int(ev.get("destroyed_count", 24)))
			cam.add_trauma(clampf(0.18 + rad * 0.04, 0.18, 0.38)); cam.add_fov_punch(1.15); cam.apply_lateral_kick(pos, 0.12); _xray_view.mark_dirty()
		"evolution_impact":
			var evo_id: String = str(ev.get("evo_id", "")); var tier: int = int(ev.get("tier", 1))
			if caps[3] < 3:
				caps[3] += 1; vfx.spawn_evolution_impact(evo_id, pos, tier); aud.play_evolution_impact(evo_id, tier, pos)
				cam.add_trauma(clampf(0.10 + float(tier) * 0.08, 0.14, 0.34)); if tier >= 3: cam.add_fov_punch(1.20)
		"collapse", "chunk_detached":
			var count: int = int(ev.get("count", ev.get("voxel_count", 16))); var spread_x: float = float(ev.get("spread_x", 2.5)); var bo: Vector3 = ev.get("blast_origin", pos)
			if bool(ev.get("is_falling_body", false)): _falling_pool.spawn_from_collapse_event(ev, bo)
			elif ev.has("positions"):
				var c_pos: Variant = ev.get("positions")
				if c_pos is PackedVector3Array and not (c_pos as PackedVector3Array).is_empty(): _rubble_sim.spawn_from_voxel_list(c_pos as PackedVector3Array, ev.get("colors", PackedColorArray()), bo, 9.5)
			else:
				var cells_v: Variant = ev.get("cells", null)
				if cells_v is PackedInt32Array: _falling_pool.spawn_chunk(sim.grid, cells_v as PackedInt32Array, bo)
			vfx.spawn_collapse_dust(pos, count, spread_x); aud.play_collapse(pos, count, int(ev.get("dominant_mat", VoxelTypes.AudioMaterial.STONE)), spread_x); cam.add_trauma(clampf(float(count) * 0.004, 0.14, 0.48))
			if count >= BalCfg.COLLAPSE_PULLBACK_MIN_VOXELS:
				_cinematics.trigger_collapse(count, bool(ev.get("is_farm_repeat", is_farm))); vfx.spawn_collapse_dust_vents(pos, spread_x, count); vfx.spawn_shockwave_ripple(pos, clampf(spread_x * 1.4, 4.0, 10.0))
				aud.play_cascade_bass(count, pos); aud.play_shockwave_ripple(clampf(float(count) / 260.0, 0.7, 1.5), pos)
			_xray_view.mark_dirty()
		"bat_hit":
			var grade: int = int(ev.get("grade", VoxelTypes.HitGrade.GOOD)); var meteor: bool = bool(ev.get("meteor", false))
			vfx.spawn_bat_hit(pos, grade, meteor, int(ev.get("element", 0))); aud.play_bat_hit(grade, meteor, sim.sweet_spot_streak); _ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 1.0)
			_corridor_view.play_archetype_bat_hit(int(ev.get("archetype", _player_rig.get_weapon_archetype())), pos, vfx, aud)
			if meteor: _player_rig.trigger_hero_hit_pose(true, vfx); cam.add_trauma(0.44); cam.add_fov_punch(1.85); cam.apply_lateral_kick(pos + Vector3(0, 0, -3), 0.14); _cinematics.trigger_hitstop(0.04, is_farm)
			elif grade == VoxelTypes.HitGrade.SWEET_SPOT: _player_rig.trigger_hero_hit_pose(false, vfx); cam.add_trauma(0.32); cam.add_fov_punch(1.45); cam.apply_lateral_kick(pos + Vector3(0, 0, -3), 0.1); _cinematics.trigger_hitstop(0.026, is_farm)
			elif grade == VoxelTypes.HitGrade.BUNT: cam.add_trauma(0.08)
			else: cam.add_trauma(0.16); cam.add_fov_punch(0.85)
		"wall_bounce": vfx.spawn_wall_bounce(pos, ev.get("normal", Vector3.UP)); aud.play_wall_bounce(); _ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 0.38)
		"forecourt_hop": vfx.spawn_boot_dust(pos, Vector3.ZERO, 4, false); aud.play_wall_bounce(); _ball_swarm.bump_squash(int(ev.get("ball_id", 0)), 0.45)
		"bumper_hit": vfx.spawn_brick_hit(pos, Color(1, 0.92, 0.28)); aud.play_bumper(pos)
		_: return false
	return true


func _handle_element_event(ev: Dictionary, ev_type: String, caps: PackedInt32Array) -> bool:
	var z := Vector3.ZERO; var pos: Vector3 = ev.get("pos", z); var vfx := _debris_vfx; var aud := _audio; var cam := _cam_ctrl
	match ev_type:
		"lightning_arc":
			var pv: Variant = ev.get("points", null); var ap := z; var j: int = int(ev.get("jumps", 1))
			if pv is PackedVector3Array and (pv as PackedVector3Array).size() >= 2:
				var pts: PackedVector3Array = pv; j = maxi(j, pts.size() - 1)
				for k: int in range(pts.size() - 1): vfx.spawn_lightning_arc(pts[k], pts[k + 1])
				ap = pts[pts.size() - 1]
			else: ap = ev.get("to", z); vfx.spawn_lightning_arc(ev.get("from", z), ap)
			aud.play_element_fx(3, "arc", ap, 1.0, j)
		"lightning_flyby":
			var tp: Vector3 = ev.get("to", z); var it: float = float(ev.get("intensity", 1.0))
			vfx.spawn_lightning_flyby(ev.get("from", z), tp, it); _chunk_view.add_hit_flash(tp, 0.55); aud.play_lightning_flyby(it, tp)
		"reaction":
			var rn: String = str(ev.get("reaction", "OVERLOAD"))
			vfx.spawn_reaction_burst(rn, pos, float(ev.get("radius", 2.6))); aud.play_element_fx(int(ev.get("element", 1)), rn.to_lower(), pos, 1.4, 3)
			cam.add_trauma(0.32); cam.add_fov_punch(1.35); cam.apply_lateral_kick(pos, 0.12)
		"element_fx":
			var el: int = int(ev.get("element", 0)); var act: String = str(ev.get("action", "apply")); var it: float = float(ev.get("intensity", 1.0))
			vfx.spawn_element_fx(el, act, pos, it); aud.play_element_fx(el, act, pos, it, int(ev.get("jumps", 0)))
		"poison_splash":
			if caps[1] < 2: caps[1] += 1; var it: float = float(ev.get("intensity", 1.0)); vfx.spawn_poison_splash(pos, float(ev.get("radius", 1.6)), it); aud.play_poison_splash(it, pos)
		"poison_corrode_break":
			if caps[0] < 3: caps[0] += 1; vfx.spawn_element_fx(4, "corrode", pos, 0.75)
		"void_well_spawn": vfx.spawn_void_well_open(pos, float(ev.get("radius", 3.6)), bool(ev.get("overcharged", false))); aud.play_void_well(pos); cam.add_trauma(0.1)
		"void_well_merge": vfx.spawn_element_fx(5, "apply", pos, 0.8)
		"void_crush_break":
			if caps[2] < 4: caps[2] += 1; vfx.spawn_element_fx(5, "crush", pos, 0.8)
		"void_implode":
			var r: float = float(ev.get("radius", 1.5))
			vfx.spawn_void_implode(pos, r, int(ev.get("element", 5))); _forward_rubble_list(ev, pos, 12.5 + r * 1.2)
			aud.play_void_implode(pos, clampf(float(int(ev.get("destroyed_count", 12))) / 40.0, 0.6, 1.5))
			cam.add_trauma(clampf(0.2 + r * 0.04, 0.2, 0.42)); cam.add_fov_punch(1.25); cam.apply_lateral_kick(pos, 0.12)
		"void_devourer_echo":
			vfx.spawn_shockwave_ripple(pos, 7.2, Color(0.76, 0.34, 1.0, 0.96)); vfx.spawn_shockwave_ripple(pos + Vector3(0, 0.2, 0), 5.0, Color(1.0, 0.84, 0.24, 0.96))
			vfx.spawn_void_well_open(pos, float(ev.get("radius", 3.6)), true); aud.play_void_implode(pos, 1.2); cam.add_trauma(0.28)
		"turret_fire": vfx.spawn_element_fx(1, "fire", pos, 0.8); aud.play_turret_fire(pos)
		"turret_frozen": vfx.spawn_element_fx(2, "freeze", pos, 1.35); aud.play_element_fx(2, "freeze", pos, 1.25, 0)
		"orb_caught": var el: int = int(ev.get("element", 0)); vfx.spawn_element_fx(el, "apply", pos, 0.9); aud.play_element_fx(el, "apply", pos, 0.9, 0)
		"hazard_parry", "hazard_parried": vfx.spawn_bat_hit(pos, VoxelTypes.HitGrade.SWEET_SPOT, false, 1); aud.play_parry_fireball(); cam.add_trauma(0.28); cam.add_fov_punch(1.35)
		"shield_deflect": vfx.spawn_element_fx(3, "deflect", pos, 0.7); aud.play_shield_deflect(pos)
		"prism_split": vfx.spawn_element_fx(2, "prism", pos, 1.2); aud.play_prism_split(pos)
		_: return false
	return true


func _handle_stage_event(ev: Dictionary, ev_type: String, is_farm: bool) -> void:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO); var ppos: Vector3 = _player_rig.global_position; var vfx := _debris_vfx; var aud := _audio; var cam := _cam_ctrl
	match ev_type:
		"swing_start": aud.play_swing_start(bool(ev.get("meteor_ready", false)))
		"player_dash": aud.play_dash()
		"vault_unlock": vfx.spawn_collapse_dust(pos, 24, 3.5); aud.play_vault_unlock(pos); cam.add_trauma(0.26)
		"ball_missed":
			if int(ev.get("remaining_balls", 0)) <= 0: aud.play_ball_missed(); cam.add_trauma(0.32)
		"stage_clear": _finisher_armed = false; aud.play_stage_clear(); cam.add_trauma(0.30); cam.add_fov_punch(1.35); _spawn_stage_clear_crumble(ev.get("crumbled", []))
		"tti_cue": aud.play_tti_cue()
		"golden_pinata_spawn": aud.play_golden_spawn()
		"golden_pinata_smashed": vfx.spawn_golden_burst(pos); aud.play_golden_smash(); cam.add_trauma(0.36); cam.add_fov_punch(1.65)
		"orbital_strike": vfx.spawn_orbital_beam(pos, maxi(0, _tier_cache[4])); aud.play_orbital_beam(pos); cam.add_trauma(0.44); cam.add_fov_punch(1.75); cam.apply_lateral_kick(pos, 0.14)
		"split_gate": var mult: int = int(ev.get("mult", 2)); vfx.spawn_split_gate_flash(pos, mult); aud.play_split_gate(pos, mult)
		"team_hype": vfx.spawn_team_hype_pulse(ev.get("pos", ppos))
		"cannon_fire": _worker_pool.trigger_cannon_recoil(int(ev.get("slot", 0))); vfx.spawn_boot_dust(pos, Vector3.FORWARD, 4, true)
		"stage_expand": _chunk_view.start_emergence_animation(1.4); aud.play_stage_expand(); cam.add_trauma(0.38)
		"ascension": aud.play_ascension(); vfx.spawn_golden_burst(ppos + Vector3(0, 2, 0))
		"shop_buy": aud.play_shop_buy()
		"charge_ready": aud.play_charge_ready(int(ev.get("tier", 1)))
		"echo_clone_deployed": vfx.spawn_echo_clone_burst(pos, false)
		"echo_clone_swing": vfx.spawn_echo_clone_burst(pos, true); aud.play_echo_clone_swing(pos)
		"called_shot_hit": vfx.spawn_golden_burst(pos); cam.add_trauma(0.28); cam.add_fov_punch(1.25)
		"final_core_shatter":
			if _cinematics.trigger_final_core_slowmo(bool(ev.get("is_farm_repeat", is_farm))): aud.play_final_core_slowmo()
		"finisher_armed": _finisher_armed = true; _finisher_target = pos; aud.play_finisher_armed(pos); cam.add_trauma(0.18)
		"demolition_finisher_triggered":
			_finisher_armed = false; vfx.spawn_finisher_climax(pos); _cinematics.trigger_finisher_climax(bool(ev.get("is_farm_repeat", is_farm)))
			_forward_rubble_list(ev, pos, 9.0); aud.play_finisher_climax(pos); cam.add_trauma(0.52); cam.add_fov_punch(1.85)
		"stage_record", "new_record", "stage_new_record": aud.play_record_fanfare()
		"tier_evolution", "tier_evolved": var et: int = int(ev.get("tier", 1)); vfx.spawn_tier_evolution_burst(ev.get("pos", ppos), et); aud.play_tier_evolution(et)
		"evolution_unlocked": vfx.spawn_tier_evolution_burst(ev.get("pos", ppos), clampi(int(ev.get("tier", 1)) + 1, 1, 5)); aud.play_evolution_unlock(); cam.add_trauma(0.16)


func _sync_finisher_vfx(sim: GameSim, dt: float) -> void:
	var armed: bool = _finisher_armed; var tpos: Vector3 = _finisher_target
	if sim.finisher != null:
		if sim.finisher.armed: armed = true; tpos = sim.finisher.target_pos
		elif sim.finisher.triggered: _finisher_armed = false; armed = false
	_debris_vfx.sync_finisher_beacon(armed, tpos, dt)
	if armed: _cam_ctrl.add_trauma(dt * 0.14)

func _apply_void_wells_to_view(sim: GameSim, dt: float) -> void:
	if sim.void_wells == null or sim.void_wells.get_active_count() == 0: _void_vfx_accum = 0.0; return
	_void_vfx_accum += dt; var emit_swirl: bool = _void_vfx_accum >= VOID_SWIRL_INTERVAL
	if emit_swirl: _void_vfx_accum = 0.0
	for w: VoidWells.Well in sim.void_wells.get_wells():
		if not w.active: continue
		_rubble_sim.apply_attractor(w.pos, w.radius * VOID_RUBBLE_RADIUS_MULT, VOID_RUBBLE_PULL * (w.pull / BalCfg.VOID_PULL_STRENGTH), dt)
		if emit_swirl: _debris_vfx.tick_void_well(w.pos, w.radius, clampf(w.ttl / maxf(0.01, w.max_ttl), 0.0, 1.0))

func _forward_rubble_list(ev: Dictionary, origin: Vector3, power: float) -> void:
	if not ev.has("rubble_positions"): return
	var rp: Variant = ev.get("rubble_positions")
	if rp is PackedVector3Array and not (rp as PackedVector3Array).is_empty(): _rubble_sim.spawn_from_voxel_list(rp as PackedVector3Array, ev.get("rubble_colors", PackedColorArray()), origin, power)

func _spawn_stage_clear_crumble(cv: Variant) -> void:
	if not (cv is Array): return
	var cr: Array = cv; var mx: int = mini(cr.size(), 32); var st: int = maxi(1, cr.size() / maxi(1, mx)); var idx := 0; var sp := 0
	while idx < cr.size() and sp < mx:
		if cr[idx] is Dictionary: var d: Dictionary = cr[idx]; _debris_vfx.spawn_brick_break(d.get("pos", Vector3.ZERO), d.get("color", Color(0.65, 0.62, 0.56)), VoxelTypes.BrickKind.STANDARD)
		idx += st; sp += 1

func _handle_falling_events(sim: GameSim, fall_evs: Array[Dictionary]) -> void:
	for d: Dictionary in fall_evs:
		var pos: Vector3 = d.get("pos", Vector3.ZERO); var cnt: int = int(d.get("count", 18)); var t: String = str(d.get("type", "collapse_impact"))
		if t == "collapse_impact":
			var sp: float = float(d.get("spread_x", 3.2))
			_debris_vfx.spawn_collapse_dust(pos, cnt, sp); _debris_vfx.emit_collapse_dust_cloud(pos, sp * 1.35, Color(0.62, 0.58, 0.52), mini(28, maxi(10, cnt / 8)))
			var rp: Variant = d.get("rubble_positions", d.get("positions", null))
			if rp is PackedVector3Array and not (rp as PackedVector3Array).is_empty(): _rubble_sim.spawn_from_voxel_list(rp, d.get("rubble_colors", d.get("colors", PackedColorArray())), pos, 8.2)
			else: _rubble_sim.spawn_burst(pos, d.get("color", Color(0.56, 0.52, 0.46)), mini(cnt, 48), 8.2, 1.8, false)
			if bool(d.get("crushes_structure", false)) and sim != null: sim.apply_collapse_crush_impact(pos, cnt); _xray_view.mark_dirty()
			_audio.play_collapse(pos, cnt, VoxelTypes.AudioMaterial.STONE, sp); _audio.play_rubble_settle(pos); _cam_ctrl.add_trauma(0.28)
		elif t == "collapse_creak": _audio.play_structure_creak(pos)
		elif t == "collapse_topple_dust": _debris_vfx.emit_collapse_dust_cloud(pos, float(d.get("spread_x", 2.8)), Color(0.64, 0.60, 0.54), mini(14, maxi(6, cnt / 10)))
		elif t == "collapse_dust": _debris_vfx.spawn_collapse_dust(pos, 4, 1.6)

func _handle_rubble_bounces(bs: Array[Dictionary]) -> void:
	for i: int in range(mini(bs.size(), 4)):
		var d: Dictionary = bs[i]; _audio.notify_rubble_bounce(d.get("pos", Vector3.ZERO), int(d.get("audio_mat", VoxelTypes.AudioMaterial.STONE)), float(d.get("speed", 6.0)))
