class_name GameSim
extends RefCounted

const PlayerControllerScript := preload("res://scripts/sim/player_controller.gd")
const ElementalResolverScript := preload("res://scripts/sim/elemental_resolver.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const WorkerSimScript := preload("res://scripts/incremental/worker_sim.gd")
const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const VoidWellSystemScript := preload("res://scripts/sim/void_well_system.gd")
const TurretHazardSystemScript := preload("res://scripts/sim/turret_hazard_system.gd")
const InterceptPredictorScript := preload("res://scripts/sim/intercept_predictor.gd")
const PinataFrenzySystemScript := preload("res://scripts/sim/pinata_frenzy_system.gd")
const EchoCloneSystemScript := preload("res://scripts/sim/echo_clone_system.gd")
const SimEventIngestorScript := preload("res://scripts/sim/sim_event_ingestor.gd")
const DailyChallengeStateScript := preload("res://scripts/sim/daily_challenge_state.gd")
const ReplayRecorderScript := preload("res://scripts/sim/replay_recorder.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const StageBuilderScript := preload("res://scripts/levels/stage_builder.gd")
const BossControllerScript := preload("res://scripts/sim/boss_controller.gd")
const StageModifiersScript := preload("res://scripts/sim/stage_modifiers.gd")
const AutoForemanScript := preload("res://scripts/incremental/auto_foreman.gd")
const CorridorPowerupSystemScript := preload("res://scripts/sim/corridor_powerup_system.gd")
const DemoPropsSystemScript := preload("res://scripts/sim/demo_props_system.gd")
const MasteryTrialStateScript := preload("res://scripts/sim/mastery_trial_state.gd")
const DpsDummySimScript := preload("res://scripts/sim/dps_dummy_sim.gd")
const VoxelDestructionScript := preload("res://scripts/sim/voxel_destruction.gd")
const ImpactResolverScript := preload("res://scripts/sim/impact_resolver.gd")
const DemolitionFinisherSystemScript := preload("res://scripts/sim/demolition_finisher_system.gd")
const ComboMomentumSystemScript := preload("res://scripts/sim/combo_momentum_system.gd")
const GoldenOpportunitySystemScript := preload("res://scripts/sim/golden_opportunity_system.gd")
const ProjectileSynergySystemScript := preload("res://scripts/sim/projectile_synergy_system.gd")
const BattingCageStateScript := preload("res://scripts/sim/batting_cage_state.gd")
const SpeedControlSystemScript := preload("res://scripts/sim/speed_control_system.gd")
const UpgradeMilestonesScript := preload("res://scripts/incremental/upgrade_milestones.gd")

const STARTING_LIVES: int = 3
const STAGE_CLEAR_BONUS: int = 2500
const CRUMBLE_VOXEL_BONUS: int = 15
const COLLAPSE_VOXEL_BONUS: int = 15
const PARRY_HAZARD_BONUS: int = 350
const TTI_CUE_THRESHOLD: float = 0.16
const SWEET_IMMINENT_THRESHOLD: float = 0.14
const METEOR_STREAK_REQUIRED: int = 3

const TURRET_FIRE_INTERVAL: float = 4.2
const TURRET_TELEGRAPH_TIME: float = 0.9
const HAZARD_LOB_SPEED: float = 11.5
const ORB_CATCH_RADIUS_SQ: float = 1.65 * 1.65
const RETURN_ARC_SAMPLES: int = 16
const CLEAR_AVALANCHE_DURATION: float = 1.80
const EMERGENCE_DURATION: float = 1.40

var grid: VoxelGrid
var player: PlayerControllerScript
var weapon: VoxelTypes.WeaponConfig
var weapon_solver: WeaponSolver
var elemental: ElementalResolverScript
var void_wells: VoidWellSystemScript
var economy: EconomyStateScript
var workers: WorkerSimScript
var contracts: ContractStateScript
var daily: DailyChallengeStateScript
var replay: ReplayRecorderScript
var boss: BossControllerScript
var auto_foreman: AutoForemanScript
var corridor: CorridorPowerupSystemScript
var demo_props: DemoPropsSystemScript
var finisher: DemolitionFinisherSystemScript
var combo_momentum: ComboMomentumSystemScript
var opportunities: GoldenOpportunitySystemScript
var synergies: ProjectileSynergySystemScript
var trials: MasteryTrialStateScript
var dps_dummy: DpsDummySimScript
var batting_cage: BattingCageStateScript
var speed_ctrl: SpeedControlSystemScript
var active_modifier_id: String = ""
var last_away_report: Dictionary = {}
var sim_tick: int = 0
var temporary_mode_id: int = 0

# Cohesive RefCounted simulation sub-systems (zero Node/rendering dependencies)
var _turret_sys: TurretHazardSystemScript
var _intercept: InterceptPredictorScript
var _pinata_sys: PinataFrenzySystemScript
var _echo_clones_sys: EchoCloneSystemScript
var _ingestor: SimEventIngestorScript

var echo_clone_cooldown: float:
	get:
		return _echo_clones_sys.cooldown if _echo_clones_sys != null else 0.0
	set(v):
		if _echo_clones_sys != null:
			_echo_clones_sys.cooldown = v

var active_echo_clone_count: int:
	get:
		return _echo_clones_sys.active_count if _echo_clones_sys != null else 0
	set(v):
		if _echo_clones_sys != null:
			_echo_clones_sys.active_count = v

var balls: Array[VoxelTypes.BallState] = []
var orbs: Array[VoxelTypes.ElemOrbState] = []
var hazards: Array[VoxelTypes.HazardOrbState] = []
var golden_pinata: VoxelTypes.GoldenPinataState
var stage_meta: VoxelTypes.StageMetadata

# Backward-compatible primary ball property (returns first active player-priority ball or balls[0])
var ball: VoxelTypes.BallState:
	get:
		for b: VoxelTypes.BallState in balls:
			if b.active and b.reserved_for_player:
				return b
		for b: VoxelTypes.BallState in balls:
			if b.active and not b.is_split_echo:
				return b
		for b: VoxelTypes.BallState in balls:
			if b.active:
				return b
		return balls[0] if not balls.is_empty() else null

var tempo_preset: int = VoxelTypes.TempoPreset.BALANCED
var tempo: VoxelTypes.TempoConfig = VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)

var phase: int = VoxelTypes.GamePhase.TITLE
var stage_index: int = 0
var stage_count: int = StageBuilderScript.get_stage_count()
var stage_name: String = ""
var stage_number: int = 1
var material_tier: int = 1
var plot_tier: int = 0
var initial_destructible: int = 1
var initial_structure_voxels: int = 1
var active_ball_count: int = 0

var structural_integrity: float:
	get:
		return get_structural_integrity()

var score: int = 0
var high_score: int = 0
var combo: int = 0
var max_combo: int = 0
var lives: int = STARTING_LIVES
var sweet_spot_streak: int = 0
var meteor_active: bool = false
var hitstop_timer: float = 0.0
var charge_ratio: float = 0.0
var emergence_timer: float = 0.0

var bat_pos: Vector2 = Vector2(0.0, 1.8)
var swing_phase: int = VoxelTypes.SwingPhase.IDLE
var swing_progress: float = 0.0
var bunt_held: bool = false

# Return-only 3D landing-zone & trajectory arc projection (primary player-targeted ball only)
var projected_intercept: Vector2 = Vector2(0.0, 1.8)
var projected_intercept_3d: Vector3 = Vector3(0.0, 1.8, 0.0)
var landing_ground_pos: Vector3 = Vector3(0.0, VoxelTypes.APRON_GROUND_Y, 0.0)
var first_hop_pos: Vector3 = Vector3.ZERO
var has_first_hop: bool = false
var time_to_impact: float = -1.0
var sweet_spot_imminent: bool = false
var return_arc_points: PackedVector3Array = PackedVector3Array()
var secondary_return_points: PackedVector3Array = PackedVector3Array()

var pacing := preload("res://scripts/sim/career_pacing.gd").new()
var stage_elapsed: float = 0.0
var stage_elapsed_sec: float = 0.0
var stage_voxels_destroyed: int = 0
var stage_max_collapse: int = 0
var stage_best_combo: int = 0
var stage_max_ball_speed: float = 0.0
var stage_best_impact_scrap: float = 0.0
var stage_worker_scrap: Dictionary = {}
var is_farm_repeat: bool = false
var grid_rebuilt: bool = false

var _final_core_shatter_emitted: bool = false
var _serve_bob_time: float = 0.0
var _pending_events: Array[Dictionary] = []
var _clear_avalanche_timer: float = 0.0
var _extra_ball_launch_cd: float = 0.0
var _earthquake_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	_rng.seed = 20261220
	grid = VoxelGrid.new()
	player = PlayerControllerScript.new()
	weapon = VoxelTypes.WeaponConfig.slugger_bat()
	weapon_solver = WeaponSolver.new(weapon)
	elemental = ElementalResolverScript.new()
	void_wells = VoidWellSystemScript.new()
	economy = EconomyStateScript.new()
	workers = WorkerSimScript.new()
	contracts = ContractStateScript.new()
	daily = DailyChallengeStateScript.new()
	replay = ReplayRecorderScript.new()
	boss = BossControllerScript.new()
	auto_foreman = AutoForemanScript.new()
	auto_foreman.from_dict(economy.foreman_config)
	corridor = CorridorPowerupSystemScript.new()
	demo_props = DemoPropsSystemScript.new()
	finisher = DemolitionFinisherSystemScript.new()
	combo_momentum = ComboMomentumSystemScript.new()
	opportunities = GoldenOpportunitySystemScript.new()
	synergies = ProjectileSynergySystemScript.new()
	trials = MasteryTrialStateScript.new()
	dps_dummy = DpsDummySimScript.new()
	batting_cage = BattingCageStateScript.new(); speed_ctrl = SpeedControlSystemScript.new()
	golden_pinata = VoxelTypes.GoldenPinataState.new()
	_turret_sys = TurretHazardSystemScript.new()
	_intercept = InterceptPredictorScript.new()
	_pinata_sys = PinataFrenzySystemScript.new()
	_echo_clones_sys = EchoCloneSystemScript.new()
	_ingestor = SimEventIngestorScript.new()

	balls.clear()
	for i: int in range(VoxelTypes.MAX_SIM_BALLS):
		var b := VoxelTypes.BallState.new()
		b.id = i
		balls.append(b)
	orbs.clear()
	for _i: int in range(VoxelTypes.MAX_ORBS):
		orbs.append(VoxelTypes.ElemOrbState.new())
	hazards.clear()
	for _i: int in range(VoxelTypes.MAX_HAZARDS):
		hazards.append(VoxelTypes.HazardOrbState.new())

	stage_count = StageBuilderScript.get_stage_count()
	plot_tier = 0
	stage_number = 1
	material_tier = 1
	_apply_plot_tier_to_grid(plot_tier)
	stage_meta = StageBuilderScript.build_incremental_stage(0, plot_tier, material_tier, grid)
	stage_name = stage_meta.name
	initial_destructible = maxi(1, grid.remaining_destructible)
	initial_structure_voxels = maxi(1, grid.building_voxels_initial if grid.building_voxels_initial > 0 else grid.remaining_structure_voxels)
	grid.consume_dirty_cells()
	grid_rebuilt = true
	demo_props.scan_stage_props(grid, stage_meta.biome_id)
	finisher.reset()

	player.reset(VoxelTypes.PLAYER_SPAWN_POS)
	set_tempo_preset(VoxelTypes.TempoPreset.BALANCED)
	_sync_active_character()
	workers.sync_from_economy(economy, _court_min(), _court_max())
	_sync_weapon_fields()
	_reset_ball_for_serve()
	phase = VoxelTypes.GamePhase.TITLE

func start_new_run() -> void:
	score = 0
	combo = 0
	max_combo = 0
	lives = STARTING_LIVES
	sweet_spot_streak = 0
	meteor_active = false
	hitstop_timer = 0.0
	_clear_avalanche_timer = 0.0
	emergence_timer = 0.0
	_echo_clones_sys.clear()
	workers.reset_loaner()
	contracts.clear_for_reset()
	stage_number = maxi(1, stage_number)
	plot_tier = clampi(economy.plot_tier_unlocked, 0, 3)
	material_tier = maxi(1, 1 + (stage_number - 1) / 3)
	load_incremental_stage(stage_number - 1, plot_tier, material_tier, false)

func load_incremental_stage(
	stage_zero_idx: int,
	p_tier: int = -1,
	m_tier: int = -1,
	trigger_expand_ev: bool = false
) -> void:
	var s_idx: int = maxi(0, stage_zero_idx)
	stage_number = s_idx + 1
	stage_index = s_idx % maxi(1, StageBuilderScript.get_stage_count())
	plot_tier = clampi(economy.plot_tier_unlocked if p_tier < 0 else p_tier, 0, 3)
	material_tier = maxi(1, 1 + s_idx / 3) if m_tier < 0 else maxi(1, m_tier)

	elemental.clear()
	void_wells.clear()
	_turret_sys.clear_stage_state()
	_clear_orbs_and_hazards()
	_echo_clones_sys.clear()
	corridor.clear()
	_pinata_sys.reset_active(golden_pinata)
	_clear_avalanche_timer = 0.0

	_apply_plot_tier_to_grid(plot_tier)
	_ingestor.setup_stage_boss_and_modifier(self, s_idx, plot_tier, material_tier)
	demo_props.scan_stage_props(grid, stage_meta.biome_id)
	stage_name = stage_meta.name
	_reset_stage_counters()

	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
	if not trigger_expand_ev:
		var spawn_p := Vector3(
			0.0,
			VoxelTypes.APRON_GROUND_Y,
			clampf(minf(3.0, pspec.player_max_z - 1.0), pspec.player_min_z + 1.0, pspec.player_max_z)
		)
		player.reset(spawn_p)
	else:
		var clamped_x: float = clampf(player.state.pos.x, pspec.player_min_x, pspec.player_max_x)
		var clamped_z: float = clampf(player.state.pos.z, pspec.player_min_z, pspec.player_max_z)
		if clamped_x != player.state.pos.x or clamped_z != player.state.pos.z:
			player.state.pos.x = clamped_x
			player.state.pos.z = clamped_z
			player.state.prev_pos = player.state.pos

	_apply_tempo_to_subsystems()
	weapon_solver.reset()
	workers.sync_from_economy(economy, _court_min(), _court_max())
	workers.reset_timers()
	_sync_weapon_fields()
	_reset_ball_for_serve()
	_ingestor.apply_prestige_starting_infusion(self)
	_begin_stage_contracts()

	if trigger_expand_ev:
		emergence_timer = EMERGENCE_DURATION
		_pending_events.append({
			"type": "stage_expand",
			"plot_tier": plot_tier,
			"stage_number": stage_number,
			"material_tier": material_tier,
			"stage_name": stage_name,
		})
		if economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) > 0:
			phase = VoxelTypes.GamePhase.PLAYING
			_launch_initial_cannon_volley()
		else:
			phase = VoxelTypes.GamePhase.SERVE
	else:
		phase = VoxelTypes.GamePhase.SERVE
	if replay != null and not replay.is_playing():
		replay.start_recording_for_sim(self)


func sync_after_load() -> void:
	economy.recompute_stats()
	auto_foreman.from_dict(economy.foreman_config)
	_sync_active_character()
	plot_tier = clampi(economy.plot_tier_unlocked, 0, 3)
	stage_number = maxi(1, stage_number)
	material_tier = maxi(1, material_tier)
	load_incremental_stage(stage_number - 1, plot_tier, material_tier, false)
	if economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) > 0:
		phase = VoxelTypes.GamePhase.PLAYING
		_launch_initial_cannon_volley()


func set_tempo_preset(preset: int) -> void:
	tempo_preset = clampi(preset, VoxelTypes.TempoPreset.FAST, VoxelTypes.TempoPreset.DELIBERATE)
	tempo = VoxelTypes.TempoConfig.for_preset(tempo_preset)
	_apply_tempo_to_subsystems()
	for b: VoxelTypes.BallState in balls:
		b.return_gravity = tempo.return_gravity
		if b.active and b.vel.z > 0.5:
			SweptPhysics.calibrate_return_velocity(b, player.state.pos, tempo, 1.0, grid, get_active_modifier_gravity_mult())


func _apply_tempo_to_subsystems() -> void:
	if weapon != null:
		weapon.base_speed = tempo.outbound_base_speed
		weapon.bunt_speed = tempo.bunt_speed
		weapon.sweet_spot_window = tempo.sweet_spot_window
		weapon.good_window = tempo.good_window
	if player != null:
		player.apply_tempo(tempo)
		if economy != null:
			player.set_move_speed_mult(economy.cached_move_speed_mult)
	if weapon_solver != null:
		weapon_solver.set_tempo(tempo)


func try_buy_refinery(id: String) -> Dictionary:
	var before_u: Dictionary = _ingestor.capture_unlock_snapshot(self)
	var res: Dictionary = economy.try_buy_refinery(id)
	if not bool(res.get("ok", false)):
		return res
	_emit_refinery_events(id, res, before_u)
	return res


func _emit_refinery_events(id: String, res: Dictionary, before_u: Dictionary = {}) -> void:
	_ingestor.emit_refinery_events(self, id, res, before_u)


func try_buy_upgrade(id: String, mode: int = 1) -> Dictionary:
	var before_u: Dictionary = _ingestor.capture_unlock_snapshot(self)
	var old_lv: int = economy.get_level(id)
	var old_vis_tier: int = BalanceConfigScript.get_visual_tier(old_lv)
	var res: Dictionary = economy.try_buy(id, mode)
	if not bool(res.get("ok", false)):
		return res
	if res.has("grants"):
		_emit_refinery_events(id, res, before_u)
		return res

	var new_lv: int = int(res.get("new_level", economy.get_level(id)))
	var new_vis_tier: int = BalanceConfigScript.get_visual_tier(new_lv)
	workers.sync_from_economy(economy, _court_min(), _court_max())
	_pending_events.append({
		"type": "shop_buy",
		"id": id,
		"bought": int(res.get("bought", 1)),
		"new_level": new_lv,
		"cost": float(res.get("cost", 0.0)),
	})
	if new_vis_tier > old_vis_tier:
		_pending_events.append({
			"type": "tier_evolved",
			"upgrade_id": id,
			"tier": new_vis_tier,
			"level": new_lv,
		})
	_ingestor.append_unlock_events(self, before_u, economy.evaluate_currency_unlocks(), _pending_events)

	if bool(res.get("plot_tier_changed", false)):
		var new_tier: int = int(res.get("new_plot_tier", plot_tier))
		if new_tier > plot_tier and (phase == VoxelTypes.GamePhase.PLAYING or phase == VoxelTypes.GamePhase.SERVE):
			contracts.clear_for_reset()
			load_incremental_stage(stage_number - 1, new_tier, material_tier, true)

	if phase == VoxelTypes.GamePhase.SERVE and economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) > 0:
		phase = VoxelTypes.GamePhase.PLAYING
		_launch_initial_cannon_volley()
	return res


func request_ascension() -> Dictionary:
	var before_u: Dictionary = _ingestor.capture_unlock_snapshot(self)
	var res: Dictionary = economy.perform_ascension()
	if not bool(res.get("ok", false)):
		return res

	score = 0
	combo = 0
	sweet_spot_streak = 0
	meteor_active = false
	stage_number = 1
	plot_tier = 0
	material_tier = 1
	var permits_gained: int = int(res.get("permits_gained", 0))
	_pending_events.append({
		"type": "ascension",
		"permits_gained": permits_gained,
		"total_permits": int(res.get("total_permits", 0)),
		"ascensions": int(res.get("ascensions", 1)),
	})
	if permits_gained > 0:
		_pending_events.append({
			"type": "currency_gain",
			"currency": "permits",
			"amount": float(permits_gained),
			"pos": player.state.pos + Vector3(0.0, 2.6, -2.5),
			"source": "ascension",
		})
	var reported_u: Array[Dictionary] = []
	var u_evs: Variant = res.get("unlocked_events", [])
	if u_evs is Array:
		for ue: Variant in u_evs:
			if ue is Dictionary:
				reported_u.append(ue as Dictionary)
	for eu: Dictionary in economy.evaluate_currency_unlocks():
		reported_u.append(eu)
	_ingestor.append_unlock_events(self, before_u, reported_u, _pending_events)
	_ingestor.evaluate_cosmetic_trail_unlocks(self, _pending_events)
	_echo_clones_sys.clear()
	workers.reset_loaner()
	contracts.clear_for_reset()
	load_incremental_stage(0, 0, 1, true)
	return res


func next_stage() -> void:
	stage_number += 1
	var target_tier: int = plot_tier if economy.farm_current_tier else clampi(economy.plot_tier_unlocked, 0, 3)
	load_incremental_stage(stage_number - 1, target_tier, -1, true)


func set_move_input(move_2d: Vector2) -> void:
	player.set_move_input(move_2d); replay.note_move(move_2d)

func set_aim(yaw: float, pitch: float, world_point: Vector3) -> void:
	player.set_aim(yaw, pitch, world_point); replay.note_aim(yaw, pitch, world_point)


func request_jump() -> void:
	if phase == VoxelTypes.GamePhase.SERVE or phase == VoxelTypes.GamePhase.PLAYING or phase == VoxelTypes.GamePhase.EXPANDING:
		player.request_jump()
		replay.note_jump()


func request_dash() -> void:
	if phase == VoxelTypes.GamePhase.SERVE or phase == VoxelTypes.GamePhase.PLAYING or phase == VoxelTypes.GamePhase.EXPANDING:
		player.request_dash()
		replay.note_dash()


# Backward-compatible strike-plane aim shim (for legacy test callers)
func set_bat_target(x: float, y: float) -> void:
	weapon_solver.set_target(x, y)
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
	var px: float = clampf(x, pspec.player_min_x, pspec.player_max_x)
	player.state.pos.x = px
	player.state.aim_world_point = Vector3(px, clampf(y, 1.0, 12.5), -22.0)


func set_charge_held(held: bool) -> void:
	replay.note_charge(held)
	if phase == VoxelTypes.GamePhase.SERVE:
		if not held and weapon_solver.charge_held:
			weapon_solver.charge_held = false
			weapon_solver.charge_ratio = 0.0
			weapon_solver.charge_tier = 0
			launch_serve()
		elif held:
			weapon_solver.charge_held = true
			weapon_solver.charge_time = 0.0
		return
	if phase == VoxelTypes.GamePhase.PLAYING:
		speed_ctrl.notify_manual_batting()
		var slugger_f: bool = economy.has_frenzy(VoxelTypes.FrenzyType.SLUGGER_FEVER)
		var ev: Dictionary = weapon_solver.set_charge_held(held, player, balls, hazards, meteor_active, slugger_f)
		if not ev.is_empty():
			workers.record_player_swing()
			_pending_events.append(ev)


func trigger_swing() -> void:
	replay.note_swing()
	if phase == VoxelTypes.GamePhase.SERVE:
		launch_serve()
		return
	if phase == VoxelTypes.GamePhase.PLAYING:
		speed_ctrl.notify_manual_batting()
		var ev: Dictionary = weapon_solver.trigger_swing_3d(player, balls, hazards, meteor_active)
		if not ev.is_empty():
			workers.record_player_swing()
			_pending_events.append(ev)


func set_bunt(active: bool) -> void:
	bunt_held = active
	if active: speed_ctrl.notify_manual_batting()
	player.set_bunt(active)
	weapon_solver.set_bunt(active)
	replay.note_bunt(active)


func launch_serve() -> void:
	if phase != VoxelTypes.GamePhase.SERVE:
		return
	replay.note_serve()

	var serve_pos: Vector3 = player.get_serve_ball_pos()
	var launch_vel: Vector3 = weapon_solver.compute_serve_velocity(player, serve_pos)
	var recycle_mult: float = maxf(1.0, economy.get_recycle_speed_mult())
	for i: int in range(balls.size()):
		var b: VoxelTypes.BallState = balls[i]
		b.active = (i == 0); b.is_split_echo = false; b.echo_life = 0.0
		b.recycle_timer = 0.0 if i == 0 else float(i) * (0.22 / recycle_mult)
		b.pierce_charges = 0; b.meteor = false; b.spin = Vector3.ZERO
		b.overcharged = false; b.forecourt_bounces = 0
		b.element = VoxelTypes.Element.NONE; b.elem_charges = 0
		b.worker_shot = false; b.last_hit_source = "none"; b.missed_by_player = false
		b.flyby_cooldown = 0.0; b.impact_tier = 0; b.evolution_id = ""
		b.reserved_for_player = false; b.split_gen = 0
		b.spin_y = 0.0; b.corridor_dmg_mult = 1.0; b.corridor_gate_mask = 0
		b.crater_bonus = weapon.crater_bonus; b.armor_pen_mult = weapon.armor_pen_mult
		b.dmg_mult = maxf(1.0, economy.cached_ball_dmg * economy.cached_player_swing_mult * economy.get_veteran_blitz_mult(stage_number))

	var primary: VoxelTypes.BallState = balls[0]
	primary.last_hit_source = "player"
	primary.missed_by_player = false
	primary.pos = serve_pos
	primary.prev_pos = serve_pos
	primary.speed = weapon.base_speed
	primary.vel = launch_vel
	primary.radius = VoxelTypes.BALL_RADIUS
	primary.return_gravity = tempo.return_gravity

	if player.state.bat_element != VoxelTypes.Element.NONE and player.state.bat_elem_swings > 0:
		primary.element = player.state.bat_element
		primary.elem_charges = 5
		player.state.bat_elem_swings -= 1
		if player.state.bat_elem_swings <= 0:
			player.state.bat_element = VoxelTypes.Element.NONE
	primary.evolution_id = economy.get_active_evolution_id(primary.element)
	primary.overcharged = (active_modifier_id == "overcharged")

	active_ball_count = 1
	_ingestor.spawn_frenzy_bonus_balls(self, serve_pos, launch_vel)
	_intercept.clear_projection(self)
	phase = VoxelTypes.GamePhase.PLAYING
	weapon_solver.trigger_serve_swing()
	_sync_weapon_fields()


func step(dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if dt <= 0.0:
		return events
	if batting_cage != null and batting_cage.active: dt *= batting_cage.slow_mo_scale
	elif speed_ctrl != null: dt *= speed_ctrl.get_effective_scale(self, dt)
	weapon_solver.set_milestone_bonuses(UpgradeMilestonesScript.compute_combat_bonuses(economy))
	if not _pending_events.is_empty():
		events.append_array(_pending_events)
		_pending_events.clear()
	if emergence_timer > 0.0:
		emergence_timer = maxf(0.0, emergence_timer - dt)
	if replay.is_playing():
		replay.apply_playback_tick(self, sim_tick)
	elif replay.is_recording():
		replay.flush_recorded_tick(sim_tick)

	if phase == VoxelTypes.GamePhase.PLAYING or phase == VoxelTypes.GamePhase.SERVE or phase == VoxelTypes.GamePhase.EXPANDING:
		economy.tick(dt)
		sim_tick += 1
	if phase != VoxelTypes.GamePhase.PLAYING:
		_step_non_playing(dt, events)
		return events

	stage_elapsed += dt
	stage_elapsed_sec = stage_elapsed
	if hitstop_timer > 0.0:
		hitstop_timer = maxf(0.0, hitstop_timer - dt)
		player.freeze_interpolation()
		for b: VoxelTypes.BallState in balls:
			b.prev_pos = b.pos
		for h: VoxelTypes.HazardOrbState in hazards:
			h.prev_pos = h.pos
		_sync_weapon_fields()
		return events

	var player_evs: Array[Dictionary] = player.step(grid, dt)
	_clamp_player_to_plot()
	if not player_evs.is_empty():
		_ingestor.ingest_player_events(self, player_evs, events)

	var core_positions: Array[Vector3] = grid.get_core_world_positions()
	var slugger_f: bool = economy.has_frenzy(VoxelTypes.FrenzyType.SLUGGER_FEVER) or opportunities.is_supply_cache_active()
	weapon_solver.set_combo_momentum_bonuses(combo_momentum.get_ball_speed_mult(), combo_momentum.get_explosive_crater_bonus())
	var crew_dps_bonus: float = economy.ema_scrap_per_sec * economy.cached_crew_dps_share * 0.002
	var veteran_mult: float = economy.get_veteran_blitz_mult(stage_number)
	var player_power_mult: float = economy.cached_ball_dmg * economy.cached_player_swing_mult * economy.cached_frenzy_swing_mult * veteran_mult + crew_dps_bonus
	var weapon_evs: Array[Dictionary] = weapon_solver.step_3d(
		dt, player, balls, hazards, core_positions, meteor_active, golden_pinata,
		player_power_mult, slugger_f, economy.active_evolutions, corridor.get_super_reach_bonus()
	)
	_sync_weapon_fields()
	_ingestor.ingest_weapon_events(self, weapon_evs, events)

	_echo_clones_sys.step(self, dt, core_positions, events)
	_check_player_ball_misses(events)
	_ingestor.step_ball_recycling(self, dt, core_positions, events)
	_ingestor.ingest_worker_events(self, workers.step(self, dt), events)
	finisher.apply_adaptive_homing(balls, dt)

	var phys_events: Array[Dictionary] = SweptPhysics.step_balls(
		balls, grid, dt, player.state.pos, tempo, workers.split_gates,
		_get_superconduct_grid_mult(), pacing.radius_scale(self) * _get_effective_crater_mult(),
		get_active_modifier_gravity_mult(), boss, _get_prestige_combat_vec()
	)
	_ingestor.ingest_physics_events(self, phys_events, events)
	ImpactResolverScript.forward_tactical_events(phys_events, events)
	corridor.step(self, dt, events)
	demo_props.observe_events(self, events)
	demo_props.step(self, dt, events)
	combo_momentum.step(dt)
	opportunities.step(self, dt, events)
	synergies.step(self, dt, events)
	for b_spd: VoxelTypes.BallState in balls:
		if b_spd.active and b_spd.speed > stage_max_ball_speed:
			stage_max_ball_speed = b_spd.speed

	_pinata_sys.step(self, dt, events)
	_ingestor.step_relic_auto_refinery(self, dt, events)
	if not is_temporary_mode_active():
		_ingestor.step_auto_foreman(self, dt, events)
	_ingestor.step_legendary_equipment(self, dt, events)
	_step_world_destruction_and_hazards(dt, events)
	var had_ball := active_ball_count > 0
	active_ball_count = _count_active_balls()

	if phase == VoxelTypes.GamePhase.PLAYING:
		finisher.step_adaptive_assist(grid, phase, dt, events, boss)
		_observe_tick_contracts(events)
		contracts.on_tick_end_check_eligibility(grid.get_turret_cells().size() > 0, grid.is_called_shot_target_intact())
		_intercept.update(self, events)
		_ingestor.check_stage_clear(self, events)
		pacing.after_physics(self, dt, had_ball)
	else:
		_intercept.clear_projection(self)
	if trials.active:
		trials.step(self, dt, events)
	if batting_cage != null and batting_cage.active: batting_cage.step(self, dt, events)
	return events


func _step_non_playing(dt: float, events: Array[Dictionary]) -> void:
	time_to_impact = -1.0
	sweet_spot_imminent = false
	has_first_hop = false
	if not return_arc_points.is_empty():
		return_arc_points.clear()
	if not secondary_return_points.is_empty():
		secondary_return_points.clear()

	if phase == VoxelTypes.GamePhase.SERVE:
		var p_evs: Array[Dictionary] = player.step(grid, dt)
		_clamp_player_to_plot()
		if not p_evs.is_empty():
			_ingestor.ingest_player_events(self, p_evs, events)
		workers.step_idle_income(self, dt, events)
		if not is_temporary_mode_active():
			_ingestor.step_auto_foreman(self, dt, events)
		_ingestor.step_legendary_equipment(self, dt, events)
		demo_props.step(self, dt, events)
		if trials.active: trials.step(self, dt, events)
		if temporary_mode_id == 5: dps_dummy.step(dt)
		_sync_weapon_fields()
		_serve_bob_time += dt
		var sp: Vector3 = player.get_serve_ball_pos()
		sp.y += sin(_serve_bob_time * 4.2) * 0.12
		var primary: VoxelTypes.BallState = balls[0]
		primary.pos = sp
		primary.prev_pos = sp
		primary.vel = Vector3.ZERO
		primary.active = false
		active_ball_count = 0
		projected_intercept = Vector2(player.state.pos.x, player.state.pos.y + 1.15)
		return

	if phase == VoxelTypes.GamePhase.EXPANDING:
		var p_evs: Array[Dictionary] = player.step(grid, dt)
		_clamp_player_to_plot()
		if not p_evs.is_empty():
			events.append_array(p_evs)
		workers.step_idle_income(self, dt, events)
		demo_props.step(self, dt, events)
		if trials.active: trials.step(self, dt, events)
		_sync_weapon_fields()
		if grid.has_pending_explosions():
			_ingestor.ingest_secondary_events(self, grid.tick_explosions(dt), events, true)
		_ingestor.step_collapse(self, dt, events, true)
		_clear_avalanche_timer -= dt
		if _clear_avalanche_timer <= 0.0:
			var next_s_idx: int = (stage_number - 1) if economy.farm_current_tier else stage_number
			var next_tier: int = plot_tier if economy.farm_current_tier else clampi(economy.plot_tier_unlocked, 0, 3)
			load_incremental_stage(next_s_idx, next_tier, -1, true)
			if not _pending_events.is_empty():
				events.append_array(_pending_events)
				_pending_events.clear()
		return

	player.freeze_interpolation()
	for b: VoxelTypes.BallState in balls:
		b.prev_pos = b.pos
	_sync_weapon_fields()
	if grid.has_pending_explosions():
		_ingestor.ingest_secondary_events(self, grid.tick_explosions(dt), events, false)
	_ingestor.step_collapse(self, dt, events, false)


func _step_world_destruction_and_hazards(dt: float, events: Array[Dictionary]) -> void:
	if grid.has_queued_craters():
		var flushed: Array[Dictionary] = grid.flush_craters(6)
		for fev: Dictionary in flushed:
			var f_cnt: int = maxi(4, int(fev.get("destroyed_count", 12)))
			stage_voxels_destroyed += f_cnt
			fev["scrap_add"] = _award_voxel_scrap(float(f_cnt) * 0.45, 1.0, "crew")
			events.append(fev)
			opportunities.try_claim_at(self, fev.get("pos", Vector3.ZERO), events)
			if finisher.armed:
				finisher.try_execute_on_hit(self, fev.get("pos", finisher.target_pos), events)

	_ingestor.ingest_secondary_events(self, elemental.tick(grid, dt), events, true)
	var poison_events: Array[Dictionary] = grid.step_poison_corrosion(dt)
	if not poison_events.is_empty():
		_ingestor.ingest_secondary_events(self, poison_events, events, true)
	if void_wells.get_active_count() > 0:
		var void_events: Array[Dictionary] = void_wells.step(grid, balls, dt)
		if not void_events.is_empty():
			_ingestor.ingest_secondary_events(self, void_events, events, true)

	if grid.has_pending_explosions():
		_ingestor.ingest_secondary_events(self, grid.tick_explosions(dt), events, true)
	_ingestor.step_collapse(self, dt, events, true)

	_ingestor.step_orbs(self, dt, events)
	if phase == VoxelTypes.GamePhase.PLAYING:
		_ingestor.step_boss_and_modifiers(self, dt, events)
		_turret_sys.step(self, dt, events)
		_turret_sys.step_lightning_flyby_hazards(self, events)


func _launch_initial_cannon_volley() -> void: _ingestor.launch_initial_cannon_volley(self)
func get_boss_snapshot() -> Dictionary: return boss.get_ui_snapshot() if boss != null else {}
func get_active_modifier() -> Dictionary: return StageModifiersScript.get_modifier(active_modifier_id) if not active_modifier_id.is_empty() else {}
func get_active_modifier_scrap_mult() -> float: return 1.0 if active_modifier_id.is_empty() else maxf(0.1, float(StageModifiersScript.get_modifier(active_modifier_id).get("scrap_mult", 1.0)))
func get_active_modifier_gravity_mult() -> float:
	var mod_g: float = 1.0 if active_modifier_id.is_empty() else float(StageModifiersScript.get_modifier(active_modifier_id).get("gravity_mult", 1.0))
	var tr_g: float = trials.get_gravity_mult() if trials != null else 1.0
	return clampf(mod_g * tr_g, 0.25, 2.5)
func get_active_modifier_turret_rate_mult() -> float: return 1.0 if active_modifier_id.is_empty() else maxf(0.25, float(StageModifiersScript.get_modifier(active_modifier_id).get("turret_rate_mult", 1.0)))
func get_active_modifier_bonus_balls() -> int: return 0 if active_modifier_id.is_empty() else maxi(0, int(StageModifiersScript.get_modifier(active_modifier_id).get("bonus_balls", 0)))
func get_ball_recycle_delay() -> float:
	if economy == null: return BalanceConfigScript.RECYCLE_COOLDOWN_BASE_SEC
	return clampf((BalanceConfigScript.RECYCLE_COOLDOWN_BASE_SEC / maxf(1.0, economy.get_recycle_speed_mult())) * WorkerSimScript.get_retrieval_speed_mult(economy), BalanceConfigScript.RECYCLE_COOLDOWN_MIN_SEC, BalanceConfigScript.RECYCLE_COOLDOWN_BASE_SEC)
func get_collapse_scrap_mult() -> float: return BalanceConfigScript.COLLAPSE_SCRAP_MULT_BASE if economy == null else economy.get_avalanche_bonus_mult()
func get_structural_integrity() -> float: return grid.get_structural_integrity() if grid != null else 0.0
func get_remaining_building_voxels() -> int:
	if grid == null: return 0
	return grid.building_voxels_remaining if grid.building_voxels_initial > 0 else grid.remaining_destructible
func build_offline_earnings_breakdown(elapsed_sec: float, capped_sec: float, total_scrap: float) -> Dictionary: return SimEventIngestorScript.build_offline_earnings_breakdown(self, elapsed_sec, capped_sec, total_scrap)
func apply_offline_progress_with_report(elapsed_sec: float) -> Dictionary: return SimEventIngestorScript.apply_offline_progress_with_report(self, elapsed_sec)


func start_daily_challenge(utc_date_str: String = "") -> Dictionary:
	boss.clear()
	active_modifier_id = ""
	_earthquake_timer = 0.0
	return daily.start(self, utc_date_str)


func exit_daily_challenge() -> void:
	daily.exit(self)
	if auto_foreman != null and economy != null:
		auto_foreman.from_dict(economy.foreman_config)


func set_temporary_mode(mode_id: int) -> void: temporary_mode_id = maxi(0, mode_id)
func is_temporary_mode_active() -> bool: return temporary_mode_id != 0 or is_daily_challenge_active() or is_replay_playing() or (trials != null and trials.active)
func is_daily_challenge_active() -> bool: return daily != null and daily.active
func start_replay_recording() -> void: replay.start_recording_for_sim(self)
func stop_replay_recording() -> Dictionary: return replay.stop_recording()
func start_replay_playback(recording: Dictionary) -> bool: return replay.start_playback_on_sim(self, recording)
func stop_replay_playback() -> void: replay.stop_playback()
func is_replay_playing() -> bool: return replay != null and replay.is_playing()
func has_valid_replay_recording() -> bool: return replay != null and replay.is_recording() and replay.get_recorded_tick_count() > 0


func try_unlock_evolution(evo_id: String) -> bool:
	if economy == null or not economy.try_unlock_evolution(evo_id):
		return false
	var spec: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	_pending_events.append({
		"type": "evolution_unlocked",
		"evo_id": evo_id,
		"name": str(spec.get("name", evo_id)),
		"element": int(spec.get("element", 0)),
		"tier": int(spec.get("tier", 1)),
	})
	return true


func select_evolution(evo_id: String) -> bool:
	return economy != null and economy.select_evolution(evo_id)


func try_buy_prestige_node(node_id: String) -> bool:
	return _ingestor.try_buy_prestige_node(self, node_id)


func respec_prestige_tree() -> int:
	return _ingestor.respec_prestige_tree(self)


func equip_item(item_id: String) -> bool:
	if economy == null or not economy.equip_item(item_id):
		return false
	player.set_move_speed_mult(economy.cached_move_speed_mult)
	workers.sync_from_economy(economy, _court_min(), _court_max())
	return true


func unequip_slot(slot: String) -> bool:
	if economy == null or not economy.unequip_slot(slot):
		return false
	player.set_move_speed_mult(economy.cached_move_speed_mult)
	workers.sync_from_economy(economy, _court_min(), _court_max())
	return true


func try_unlock_character(char_id: String) -> bool:
	if economy == null or is_temporary_mode_active() or not economy.try_unlock_character(char_id):
		return false
	_sync_active_character()
	_pending_events.append({"type": "character_unlocked", "character_id": economy.active_character_id, "archetype": weapon.archetype})
	return true


func select_character(char_id: String) -> bool:
	if economy == null or not economy.select_character(char_id):
		return false
	_sync_active_character()
	_pending_events.append({"type": "character_selected", "character_id": economy.active_character_id, "archetype": weapon.archetype})
	return true


func _sync_active_character() -> void:
	if economy == null:
		return
	var spec: Dictionary = economy.get_active_character_spec()
	player.state.character_id = str(spec.get("id", "slugger"))
	player.set_move_speed_mult(economy.cached_move_speed_mult)
	weapon_solver.apply_character_spec(spec)
	weapon = weapon_solver.config


func load_custom_vox_stage_bytes(bytes: PackedByteArray, custom_name: String = "Custom Stage") -> Dictionary:
	return _ingestor.load_custom_vox_stage_bytes(self, bytes, custom_name)


func load_custom_vox_stage_path(path: String) -> Dictionary:
	return _ingestor.load_custom_vox_stage_path(self, path)


func apply_collapse_crush_impact(pos: Vector3, falling_mass: int) -> Dictionary:
	var res: Dictionary = VoxelDestructionScript.apply_collapse_crush(grid, pos, falling_mass, sim_tick + 1)
	var d_cnt: int = int(res.get("destroyed_count", 0))
	if d_cnt > 0:
		stage_voxels_destroyed += d_cnt
		_award_voxel_scrap(float(d_cnt) * 0.70, get_collapse_scrap_mult(), "collapse")
		var sc: int = int(res.get("score_add", d_cnt * COLLAPSE_VOXEL_BONUS))
		score += sc; high_score = maxi(high_score, score)
		_pending_events.append({
			"type": "collapse_crush", "pos": pos, "mass": falling_mass,
			"radius": float(res.get("radius", 0.0)), "destroyed_count": d_cnt,
			"rubble_positions": res.get("rubble_positions", PackedVector3Array()),
			"rubble_colors": res.get("rubble_colors", PackedColorArray()),
		})
	return res


func set_foreman_config(cfg: Dictionary) -> void:
	var clean: Dictionary = AutoForemanScript.sanitize_config(cfg)
	if auto_foreman != null:
		auto_foreman.from_dict(clean)
	if economy != null:
		economy.foreman_config = clean
		if auto_foreman != null and auto_foreman.enabled and auto_foreman.is_unlocked(economy):
			economy.auto_advance_enabled = auto_foreman.auto_stage_advance


func get_foreman_config() -> Dictionary:
	return auto_foreman.to_dict() if auto_foreman != null else AutoForemanScript.default_config()


func _get_prestige_combat_vec() -> Vector4:
	if economy == null:
		return Vector4(1.0, 0.0, 2.5, 1.0)
	var b: Dictionary = economy.get_prestige_bonuses()
	return Vector4(
		float(b.get("armor_dmg_mult", 1.0)),
		float(b.get("crit_chance", 0.0)),
		float(b.get("crit_mult", 2.5)),
		float(b.get("elem_dmg_mult", 1.0))
	)


func request_echo_clone() -> bool:
	return deploy_echo_clone()


func deploy_echo_clone(world_pos: Vector3 = Vector3.INF) -> bool:
	var ok: bool = _echo_clones_sys.deploy(self, world_pos)
	if ok:
		if economy != null:
			_echo_clones_sys.cooldown = maxf(0.5, _echo_clones_sys.cooldown * economy.cached_echo_cd_mult)
		replay.note_echo()
	return ok


func get_echo_clone_state() -> Dictionary:
	var st: Dictionary = _echo_clones_sys.get_state(economy)
	if economy != null:
		st["max_cooldown"] = maxf(0.5, float(st.get("max_cooldown", 7.5)) * economy.cached_echo_cd_mult)
	return st


func request_select_element(elem_id: int) -> bool:
	if economy == null:
		return false
	if elem_id == BalanceConfigScript.ELEM_NONE:
		player.state.bat_element = VoxelTypes.Element.NONE
		player.state.bat_elem_swings = 0
		return true
	if elem_id == BalanceConfigScript.ELEM_POISON:
		if not economy.is_poison_unlocked():
			return false
	elif elem_id == BalanceConfigScript.ELEM_VOID:
		if not economy.is_void_unlocked():
			return false
	elif elem_id < BalanceConfigScript.ELEM_FIRE or elem_id > BalanceConfigScript.ELEM_LIGHTNING:
		return false

	player.state.bat_element = elem_id
	player.state.bat_elem_swings = 4 + economy.cached_elem_bat_charge_bonus
	replay.note_elem(elem_id)
	_pending_events.append({
		"type": "orb_caught",
		"element": elem_id,
		"pos": player.state.pos + Vector3(0.0, 1.35, 0.0),
		"manual": true,
	})
	return true


func accept_contract(contract_id: String = "") -> bool:
	if contracts == null:
		return false
	var ok: bool = contracts.accept_offer(contract_id)
	if ok:
		_pending_events.append({
			"type": "contract_accepted",
			"contract_id": contracts.active_contract_id,
		})
	return ok


func skip_contract() -> void:
	if contracts != null:
		contracts.skip_offers()


func _reset_stage_counters() -> void:
	sim_tick = 0
	_serve_bob_time = 0.0
	initial_destructible = maxi(1, grid.remaining_destructible)
	initial_structure_voxels = maxi(1, grid.building_voxels_initial if grid.building_voxels_initial > 0 else grid.remaining_structure_voxels)
	grid.consume_dirty_cells()
	grid_rebuilt = true
	demo_props.scan_stage_props(grid, stage_meta.biome_id)
	finisher.reset()
	combo_momentum.reset()
	opportunities.reset(stage_meta.seed if stage_meta != null else (1001 + stage_number * 7919))
	synergies.reset()
	pacing.reset()
	stage_elapsed = 0.0
	stage_elapsed_sec = 0.0
	stage_voxels_destroyed = 0
	stage_max_collapse = 0
	stage_best_combo = 0
	stage_max_ball_speed = 0.0
	stage_best_impact_scrap = 0.0
	stage_worker_scrap.clear()
	is_farm_repeat = (stage_number <= economy.highest_stage_cleared)
	_final_core_shatter_emitted = false
	hitstop_timer = 0.0


func _sync_weapon_fields() -> void:
	bat_pos = Vector2(player.state.pos.x, player.state.pos.y + 1.15)
	swing_phase = weapon_solver.swing_phase
	swing_progress = weapon_solver.swing_progress
	bunt_held = player.state.bunt_held
	charge_ratio = weapon_solver.charge_ratio


func _reset_ball_for_serve() -> void:
	var sp: Vector3 = player.get_serve_ball_pos()
	for b: VoxelTypes.BallState in balls:
		b.pos = sp; b.prev_pos = sp; b.vel = Vector3.ZERO
		b.speed = weapon.base_speed; b.radius = VoxelTypes.BALL_RADIUS; b.return_gravity = tempo.return_gravity
		b.pierce_charges = 0; b.meteor = false; b.spin = Vector3.ZERO
		b.active = false; b.is_split_echo = false; b.echo_life = 0.0; b.recycle_timer = 0.0
		b.worker_shot = false; b.last_hit_source = "none"; b.missed_by_player = false
		b.flyby_cooldown = 0.0; b.impact_tier = 0; b.evolution_id = ""
		b.reserved_for_player = false; b.split_gen = 0
		b.spin_y = 0.0; b.corridor_dmg_mult = 1.0; b.corridor_gate_mask = 0
		b.crater_bonus = 0.0; b.armor_pen_mult = 1.0
		b.dmg_mult = maxf(1.0, economy.cached_ball_dmg * economy.get_veteran_blitz_mult(stage_number))
		b.element = VoxelTypes.Element.NONE; b.elem_charges = 0
		b.overcharged = false; b.forecourt_bounces = 0
	active_ball_count = 0
	_intercept.clear_projection(self)
	projected_intercept = Vector2(player.state.pos.x, player.state.pos.y + 1.15)


func _clear_orbs_and_hazards() -> void:
	for o: VoxelTypes.ElemOrbState in orbs:
		o.active = false
		o.life = 0.0
	_turret_sys.clear_hazards(hazards)


func _register_brick_break_score(base_score: int, is_player_source: bool = true) -> int:
	if is_player_source:
		combo += 1
		max_combo = maxi(max_combo, combo)
		stage_best_combo = maxi(stage_best_combo, combo)
		_ingestor.record_collection_combo(self, combo)
	var eff_combo: int = maxi(1, combo) if is_player_source else 1
	var mult: float = 1.0 + minf(float(eff_combo - 1), 20.0) * 0.15
	var awarded: int = int(roundf(float(base_score) * mult))
	score += awarded
	high_score = maxi(high_score, score)
	return awarded


func record_impact_scrap(amount: float, contributor: String = "Player") -> void:
	if amount <= 0.0: return
	if amount > stage_best_impact_scrap: stage_best_impact_scrap = amount
	stage_worker_scrap[contributor] = float(stage_worker_scrap.get(contributor, 0.0)) + amount


func get_stage_mvp_worker() -> String:
	var best_name: String = "Player"
	var best_val: float = -1.0
	for k: Variant in stage_worker_scrap.keys():
		var v: float = float(stage_worker_scrap[k])
		if v > best_val:
			best_val = v; best_name = str(k)
	return best_name


func _award_voxel_scrap(base_points: float, source_mult: float, source_tag: String = "voxels") -> float:
	if economy == null or base_points <= 0.0:
		return 0.0
	var tier_scale: float = pow(1.38, float(maxi(0, material_tier - 1)))
	var combo_m: float = combo_momentum.get_scrap_mult() if (combo_momentum != null and source_tag == "manual") else 1.0
	return economy.add_scrap(base_points * tier_scale * get_active_modifier_scrap_mult() * pacing.reward_scale(self), source_mult * combo_m, source_tag)


func _get_effective_crater_mult() -> float:
	if economy == null:
		return 1.0
	return maxf(1.0, economy.cached_crater_mult * economy.cached_frenzy_crater_mult)


func _get_superconduct_grid_mult() -> float:
	var base_m: float = economy.get_superconduct_grid_mult() if economy != null else 1.0
	return maxf(base_m, 1.25) if active_modifier_id == "overcharged" else base_m


func _break_player_combo(out_events: Array[Dictionary]) -> void:
	if combo_momentum != null:
		combo_momentum.on_combo_broken()
	if combo > 0:
		var prev: int = combo
		combo = 0
		sweet_spot_streak = 0
		meteor_active = false
		out_events.append({
			"type": "combo_break",
			"prev_combo": prev,
		})
	else:
		sweet_spot_streak = 0
		meteor_active = false


func _check_player_ball_misses(out_events: Array[Dictionary]) -> void:
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
	var miss_z: float = minf(player.state.pos.z + WorkerSimScript.DIVE_SAVE_Z_OFFSET, pspec.player_max_z + 0.35)
	for b: VoxelTypes.BallState in balls:
		if not b.active or b.vel.z <= 0.5 or b.missed_by_player:
			continue
		if b.pos.z > miss_z:
			b.missed_by_player = true
			_break_player_combo(out_events)


func _begin_stage_contracts(target_events: Variant = null) -> void: _ingestor.begin_stage_contracts(self, target_events)
func _observe_tick_contracts(events: Array[Dictionary]) -> void: _ingestor.observe_tick_contracts(self, events)
func _court_min() -> Vector3: return grid.court_min if grid != null else VoxelTypes.COURT_MIN
func _court_max() -> Vector3: return grid.court_max if grid != null else VoxelTypes.COURT_MAX
func _handle_special_brick_impact(ev: Dictionary, broken: bool, out_events: Array[Dictionary]) -> void: _ingestor.handle_special_brick_impact(self, ev, broken, out_events)
func _ingest_secondary_events(src_events: Array[Dictionary], out_events: Array[Dictionary], award_score: bool) -> void: _ingestor.ingest_secondary_events(self, src_events, out_events, award_score)

func _apply_plot_tier_to_grid(tier_idx: int) -> void:
	var clamped: int = clampi(tier_idx, 0, 3)
	if grid != null: grid.set_plot_tier(clamped)
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(clamped)
	if player != null: player.set_infield_bounds(pspec.player_min_x, pspec.player_max_x, pspec.player_min_z, pspec.player_max_z)

func _clamp_player_to_plot() -> void:
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
	player.state.pos.x = clampf(player.state.pos.x, pspec.player_min_x, pspec.player_max_x)
	player.state.pos.z = clampf(player.state.pos.z, pspec.player_min_z, pspec.player_max_z)

func _count_active_balls() -> int:
	var n: int = 0
	for b: VoxelTypes.BallState in balls:
		if b.active: n += 1
	return n

func _get_ball_by_id(bid: int) -> VoxelTypes.BallState:
	if bid >= 0 and bid < balls.size(): return balls[bid]
	return balls[0] if not balls.is_empty() else null
