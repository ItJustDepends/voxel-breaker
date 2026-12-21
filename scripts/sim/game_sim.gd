class_name GameSim
extends RefCounted

const PlayerControllerScript := preload("res://scripts/sim/player_controller.gd")
const ElementalResolverScript := preload("res://scripts/sim/elemental_resolver.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const WorkerSimScript := preload("res://scripts/incremental/worker_sim.gd")
const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const VoidWellSystemScript := preload("res://scripts/sim/void_well_system.gd")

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

var echo_clone_cooldown: float = 0.0
var active_echo_clone_count: int = 0
var _echo_clones: Array[Dictionary] = []
var _turret_fired_seen: bool = false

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
var stage_count: int = StageBuilder.get_stage_count()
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

var stage_elapsed: float = 0.0
var stage_elapsed_sec: float = 0.0
var stage_voxels_destroyed: int = 0
var stage_max_collapse: int = 0
var stage_best_combo: int = 0
var is_farm_repeat: bool = false
var grid_rebuilt: bool = false

var _final_core_shatter_emitted: bool = false

var _tti_cue_fired: bool = false
var _serve_bob_time: float = 0.0
var _turret_timers: Dictionary = {}
var _turret_telegraphed: Dictionary = {}
var _pending_events: Array[Dictionary] = []
var _clear_avalanche_timer: float = 0.0
var _pinata_spawn_timer: float = 42.0
var _extra_ball_launch_cd: float = 0.0
var _auto_refine_timer: float = 0.0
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
	golden_pinata = VoxelTypes.GoldenPinataState.new()
	_init_echo_clone_pool()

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

	stage_count = StageBuilder.get_stage_count()
	plot_tier = 0
	stage_number = 1
	material_tier = 1
	_apply_plot_tier_to_grid(plot_tier)
	stage_meta = _build_incremental_stage_safe(0, plot_tier, material_tier)
	stage_name = stage_meta.name
	initial_destructible = maxi(1, grid.remaining_destructible)
	initial_structure_voxels = maxi(1, grid.building_voxels_initial if grid.building_voxels_initial > 0 else grid.remaining_structure_voxels)
	grid.consume_dirty_cells()
	grid_rebuilt = true

	player.reset(VoxelTypes.PLAYER_SPAWN_POS)
	set_tempo_preset(VoxelTypes.TempoPreset.BALANCED)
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
	_clear_echo_clones()
	contracts.clear_for_reset()
	stage_number = maxi(1, stage_number)
	plot_tier = clampi(economy.plot_tier_unlocked, 0, 3)
	material_tier = maxi(1, 1 + (stage_number - 1) / 3)
	load_incremental_stage(stage_number - 1, plot_tier, material_tier, false)


## Backward-compatible stage loader (used by legacy tests and stage_index selectors).
func load_stage(index: int) -> void:
	stage_count = StageBuilder.get_stage_count()
	stage_index = clampi(index, 0, maxi(0, stage_count - 1))
	stage_number = stage_index + 1
	var target_tier: int = 2
	if grid != null and "plot_tier" in grid:
		target_tier = clampi(int(grid.plot_tier), 0, 3)
	elemental.clear()
	void_wells.clear()
	_turret_timers.clear()
	_turret_telegraphed.clear()
	_pending_events.clear()
	_clear_orbs_and_hazards()
	_clear_echo_clones()
	golden_pinata.active = false
	_clear_avalanche_timer = 0.0

	# Legacy StageBuilder.build_stage(0..4) assumes Tier 2; align grid cleanly.
	_apply_plot_tier_to_grid(2)
	plot_tier = 2
	stage_meta = _fetch_stage_metadata(stage_index)
	stage_name = StageBuilder.build_stage(stage_index, grid)
	initial_destructible = maxi(1, grid.remaining_destructible)
	initial_structure_voxels = maxi(1, grid.building_voxels_initial if grid.building_voxels_initial > 0 else grid.remaining_structure_voxels)
	grid.consume_dirty_cells()
	grid_rebuilt = true
	stage_elapsed = 0.0
	stage_elapsed_sec = 0.0
	stage_voxels_destroyed = 0
	stage_max_collapse = 0
	stage_best_combo = 0
	is_farm_repeat = (stage_number <= economy.highest_stage_cleared)
	_final_core_shatter_emitted = false
	combo = 0
	hitstop_timer = 0.0

	player.reset(VoxelTypes.PLAYER_SPAWN_POS)
	_apply_tempo_to_subsystems()
	weapon_solver.reset()
	workers.sync_from_economy(economy, _court_min(), _court_max())
	_sync_weapon_fields()
	_reset_ball_for_serve()
	_begin_stage_contracts()
	phase = VoxelTypes.GamePhase.SERVE


func load_incremental_stage(
	stage_zero_idx: int,
	p_tier: int = -1,
	m_tier: int = -1,
	trigger_expand_ev: bool = false
) -> void:
	var s_idx: int = maxi(0, stage_zero_idx)
	stage_number = s_idx + 1
	stage_index = s_idx % maxi(1, StageBuilder.get_stage_count())
	# Respect purchased Plot Tier expansion (exp_plot_tier_1/2/3); never auto-unlock for free on stage advance!
	var chosen_tier: int = clampi(
		economy.plot_tier_unlocked if p_tier < 0 else p_tier,
		0,
		3
	)
	plot_tier = chosen_tier
	material_tier = maxi(1, 1 + s_idx / 3) if m_tier < 0 else maxi(1, m_tier)

	elemental.clear()
	void_wells.clear()
	_turret_timers.clear()
	_turret_telegraphed.clear()
	_clear_orbs_and_hazards()
	_clear_echo_clones()
	golden_pinata.active = false
	_clear_avalanche_timer = 0.0

	_apply_plot_tier_to_grid(plot_tier)
	stage_meta = _build_incremental_stage_safe(s_idx, plot_tier, material_tier)
	stage_name = stage_meta.name
	initial_destructible = maxi(1, grid.remaining_destructible)
	initial_structure_voxels = maxi(1, grid.building_voxels_initial if grid.building_voxels_initial > 0 else grid.remaining_structure_voxels)
	grid.consume_dirty_cells()
	grid_rebuilt = true
	stage_elapsed = 0.0
	stage_elapsed_sec = 0.0
	stage_voxels_destroyed = 0
	stage_max_collapse = 0
	stage_best_combo = 0
	is_farm_repeat = (stage_number <= economy.highest_stage_cleared)
	_final_core_shatter_emitted = false
	hitstop_timer = 0.0

	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
	if not trigger_expand_ev:
		var spawn_p := Vector3(
			0.0,
			VoxelTypes.APRON_GROUND_Y,
			clampf(minf(3.0, pspec.player_max_z - 1.0), pspec.player_min_z + 1.0, pspec.player_max_z)
		)
		player.reset(spawn_p)
	else:
		# Smooth camera-safe expansion: NEVER snap/reset player pos or aim_yaw/pitch!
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
		# If Pitching Cannons are hired, auto-resume PLAYING seamlessly with zero serve friction!
		if economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) > 0:
			phase = VoxelTypes.GamePhase.PLAYING
			_launch_initial_cannon_volley()
		else:
			phase = VoxelTypes.GamePhase.SERVE
	else:
		phase = VoxelTypes.GamePhase.SERVE


func sync_after_load() -> void:
	economy.recompute_stats()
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
			SweptPhysics.calibrate_return_velocity(b, player.state.pos, tempo, 1.0, grid)


func _apply_tempo_to_subsystems() -> void:
	if weapon != null:
		weapon.base_speed = tempo.outbound_base_speed
		weapon.bunt_speed = tempo.bunt_speed
		weapon.sweet_spot_window = tempo.sweet_spot_window
		weapon.good_window = tempo.good_window
	if player != null:
		if player.has_method("apply_tempo"):
			player.call("apply_tempo", tempo)
		else:
			player.run_speed = tempo.run_speed
			player.dash_speed = tempo.dash_speed
	if weapon_solver != null and weapon_solver.has_method("set_tempo"):
		weapon_solver.call("set_tempo", tempo)


func try_buy_refinery(id: String) -> Dictionary:
	var before_u: Dictionary = _capture_unlock_snapshot()
	var res: Dictionary = economy.try_buy_refinery(id)
	if not bool(res.get("ok", false)):
		return res
	_emit_refinery_events(id, res, before_u)
	return res


func _emit_refinery_events(id: String, res: Dictionary, before_u: Dictionary = {}) -> void:
	var grants: Dictionary = res.get("grants", {})
	_pending_events.append({
		"type": "refinery_transmute",
		"id": id,
		"costs": res.get("costs", {}),
		"grants": grants,
		"total_transmutes": int(res.get("total_transmutes", economy.total_refinery_transmutes)),
	})
	var pop_pos: Vector3 = player.state.pos + Vector3(0.0, 2.2, -2.5)
	for k: Variant in grants.keys():
		var amt: float = float(grants[k])
		if amt > 0.0:
			_pending_events.append({
				"type": "currency_gain",
				"currency": str(k),
				"amount": amt,
				"pos": pop_pos,
				"source": "refinery",
			})
	_append_unlock_events(before_u, res.get("unlocked_events", []), _pending_events)


func try_buy_upgrade(id: String, mode: int = 1) -> Dictionary:
	var before_u: Dictionary = _capture_unlock_snapshot()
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

	_append_unlock_events(before_u, economy.evaluate_currency_unlocks(), _pending_events)

	# If player bought a new Plot Tier expansion while playing, smoothly expand the world right away!
	if bool(res.get("plot_tier_changed", false)):
		var new_tier: int = int(res.get("new_plot_tier", plot_tier))
		if new_tier > plot_tier and (phase == VoxelTypes.GamePhase.PLAYING or phase == VoxelTypes.GamePhase.SERVE):
			contracts.clear_for_reset()
			load_incremental_stage(stage_number - 1, new_tier, material_tier, true)

	# If player just hired their first Pitching Cannon while waiting to serve, start playing immediately!
	if phase == VoxelTypes.GamePhase.SERVE and economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) > 0:
		phase = VoxelTypes.GamePhase.PLAYING
		_launch_initial_cannon_volley()

	return res


func request_ascension() -> Dictionary:
	var before_u: Dictionary = _capture_unlock_snapshot()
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
	var extra_u: Array[Dictionary] = economy.evaluate_currency_unlocks()
	for eu: Dictionary in extra_u:
		reported_u.append(eu)
	_append_unlock_events(before_u, reported_u, _pending_events)
	_evaluate_cosmetic_trail_unlocks(_pending_events)
	_clear_echo_clones()
	contracts.clear_for_reset()
	load_incremental_stage(0, 0, 1, true)
	return res


func next_stage() -> void:
	stage_number += 1
	var target_tier: int = plot_tier if economy.farm_current_tier else clampi(economy.plot_tier_unlocked, 0, 3)
	load_incremental_stage(stage_number - 1, target_tier, -1, true)


func set_move_input(move_2d: Vector2) -> void:
	player.set_move_input(move_2d)


func set_aim(yaw: float, pitch: float, world_point: Vector3) -> void:
	player.set_aim(yaw, pitch, world_point)


func request_jump() -> void:
	if phase == VoxelTypes.GamePhase.SERVE or phase == VoxelTypes.GamePhase.PLAYING or phase == VoxelTypes.GamePhase.EXPANDING:
		player.request_jump()


func request_dash() -> void:
	if phase == VoxelTypes.GamePhase.SERVE or phase == VoxelTypes.GamePhase.PLAYING or phase == VoxelTypes.GamePhase.EXPANDING:
		player.request_dash()


# Backward-compatible strike-plane aim shim (for legacy test callers)
func set_bat_target(x: float, y: float) -> void:
	weapon_solver.set_target(x, y)
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
	var px: float = clampf(x, pspec.player_min_x, pspec.player_max_x)
	player.state.pos.x = px
	player.state.aim_world_point = Vector3(px, clampf(y, 1.0, 12.5), -22.0)


func set_charge_held(held: bool) -> void:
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
		var slugger_f: bool = economy.has_frenzy(VoxelTypes.FrenzyType.SLUGGER_FEVER)
		var ev: Dictionary = weapon_solver.set_charge_held(held, player, balls, hazards, meteor_active, slugger_f)
		if not ev.is_empty():
			_pending_events.append(ev)


func trigger_swing() -> void:
	if phase == VoxelTypes.GamePhase.SERVE:
		launch_serve()
		return
	if phase == VoxelTypes.GamePhase.PLAYING:
		var ev: Dictionary = weapon_solver.trigger_swing_3d(player, balls, hazards, meteor_active)
		if not ev.is_empty():
			_pending_events.append(ev)


func set_bunt(active: bool) -> void:
	bunt_held = active
	player.set_bunt(active)
	weapon_solver.set_bunt(active)


func launch_serve() -> void:
	if phase != VoxelTypes.GamePhase.SERVE:
		return

	var serve_pos: Vector3 = player.get_serve_ball_pos()
	var launch_vel: Vector3 = weapon_solver.compute_serve_velocity(player, serve_pos)

	var recycle_mult: float = maxf(1.0, economy.get_recycle_speed_mult())
	for i: int in range(balls.size()):
		var b: VoxelTypes.BallState = balls[i]
		b.active = (i == 0)
		b.is_split_echo = false
		b.echo_life = 0.0
		b.recycle_timer = 0.0 if i == 0 else float(i) * (0.22 / recycle_mult)
		b.pierce_charges = 0
		b.meteor = false
		b.spin = Vector3.ZERO
		b.overcharged = false
		b.forecourt_bounces = 0
		b.element = VoxelTypes.Element.NONE
		b.elem_charges = 0
		b.worker_shot = false
		b.last_hit_source = "none"
		b.missed_by_player = false
		b.flyby_cooldown = 0.0
		b.impact_tier = 0
		b.reserved_for_player = false
		b.split_gen = 0
		b.dmg_mult = maxf(1.0, economy.cached_ball_dmg * economy.cached_player_swing_mult)

	var primary: VoxelTypes.BallState = balls[0]
	primary.last_hit_source = "player"
	primary.missed_by_player = false
	primary.pos = serve_pos
	primary.prev_pos = serve_pos
	primary.speed = weapon.base_speed
	primary.vel = launch_vel
	primary.radius = VoxelTypes.BALL_RADIUS
	primary.return_gravity = tempo.return_gravity

	# Transfer bat elemental infusion if player caught an orb before serving
	if player.state.bat_element != VoxelTypes.Element.NONE and player.state.bat_elem_swings > 0:
		primary.element = player.state.bat_element
		primary.elem_charges = 5
		player.state.bat_elem_swings -= 1
		if player.state.bat_elem_swings <= 0:
			player.state.bat_element = VoxelTypes.Element.NONE

	active_ball_count = 1
	_tti_cue_fired = false
	time_to_impact = -1.0
	sweet_spot_imminent = false
	has_first_hop = false
	return_arc_points.clear()
	secondary_return_points.clear()
	phase = VoxelTypes.GamePhase.PLAYING
	weapon_solver.trigger_serve_swing()
	_sync_weapon_fields()


func step(dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if dt <= 0.0:
		return events

	if not _pending_events.is_empty():
		events.append_array(_pending_events)
		_pending_events.clear()

	if emergence_timer > 0.0:
		emergence_timer = maxf(0.0, emergence_timer - dt)

	# Tick incremental economy (Scrap/s EMA, Frenzies, Team Hype, Rally Fever) in all active phases
	if phase == VoxelTypes.GamePhase.PLAYING or phase == VoxelTypes.GamePhase.SERVE or phase == VoxelTypes.GamePhase.EXPANDING:
		economy.tick(dt)

	if phase != VoxelTypes.GamePhase.PLAYING:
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
				events.append_array(p_evs)
			workers.step_idle_income(self, dt, events)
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
			return events

		if phase == VoxelTypes.GamePhase.EXPANDING:
			# Let player run freely while the cleared stage crumbles & rubble showers down!
			var p_evs: Array[Dictionary] = player.step(grid, dt)
			_clamp_player_to_plot()
			if not p_evs.is_empty():
				events.append_array(p_evs)
			workers.step_idle_income(self, dt, events)
			_sync_weapon_fields()
			if grid.has_pending_explosions():
				var leftover_exp: Array[Dictionary] = grid.tick_explosions(dt)
				_ingest_explosion_events(leftover_exp, events, true)
			_step_collapse_if_supported(dt, events, true)
			_clear_avalanche_timer -= dt
			if _clear_avalanche_timer <= 0.0:
				var next_s_idx: int = (stage_number - 1) if economy.farm_current_tier else stage_number
				var next_tier: int = plot_tier if economy.farm_current_tier else clampi(economy.plot_tier_unlocked, 0, 3)
				load_incremental_stage(next_s_idx, next_tier, -1, true)
				if not _pending_events.is_empty():
					events.append_array(_pending_events)
					_pending_events.clear()
			return events

		# TITLE, STAGE_CLEAR, GAME_OVER, VICTORY
		player.freeze_interpolation()
		for b: VoxelTypes.BallState in balls:
			b.prev_pos = b.pos
		_sync_weapon_fields()
		if grid.has_pending_explosions():
			var leftover_exp: Array[Dictionary] = grid.tick_explosions(dt)
			_ingest_explosion_events(leftover_exp, events, false)
		_step_collapse_if_supported(dt, events, false)
		return events

	# PLAYING phase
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

	# 1. Step 3rd-person in-arena player locomotion (clamped to current expanding plot tier!)
	var player_evs: Array[Dictionary] = player.step(grid, dt)
	_clamp_player_to_plot()
	if not player_evs.is_empty():
		events.append_array(player_evs)

	# 2. Step 3D batting, Hold-to-Charge, Golden Piñata smash & hazard parry solver
	var core_positions: Array[Vector3] = grid.get_core_world_positions()
	var slugger_f: bool = economy.has_frenzy(VoxelTypes.FrenzyType.SLUGGER_FEVER)
	# Anti-obsolescence formula: player damage scales with upgraded bat + % of Crew DPS!
	var crew_dps_bonus: float = economy.ema_scrap_per_sec * economy.cached_crew_dps_share * 0.002
	var player_power_mult: float = economy.cached_ball_dmg * economy.cached_player_swing_mult * economy.cached_frenzy_swing_mult + crew_dps_bonus
	var weapon_evs: Array[Dictionary] = weapon_solver.step_3d(
		dt,
		player,
		balls,
		hazards,
		core_positions,
		meteor_active,
		golden_pinata,
		player_power_mult,
		slugger_f
	)
	_sync_weapon_fields()

	for wev: Dictionary in weapon_evs:
		var wtype: String = str(wev.get("type", ""))
		if wtype == "bat_hit":
			var grade: int = int(wev.get("grade", 0))
			if grade == VoxelTypes.HitGrade.SWEET_SPOT:
				sweet_spot_streak += 1
				player.reset_dash_cooldown()
				economy.bump_rally_fever(0.50)
				economy.trigger_team_hype(sweet_spot_streak)
				workers.shave_orbital_cooldown(1.2)
				events.append({
					"type": "team_hype",
					"tier": economy.team_hype_tier,
					"pos": player.state.pos,
				})
				if sweet_spot_streak >= METEOR_STREAK_REQUIRED:
					meteor_active = true
			elif grade == VoxelTypes.HitGrade.GOOD:
				economy.bump_rally_fever(0.25)
			else:
				economy.bump_rally_fever(0.12)
				sweet_spot_streak = 0
				meteor_active = false
			hitstop_timer = maxf(hitstop_timer, float(wev.get("hitstop", 0.0)))
			_tti_cue_fired = false
			events.append(wev)
		elif wtype == "golden_pinata_smashed":
			_resolve_golden_pinata_reward(wev, events)
		elif wtype == "hazard_parried":
			score += PARRY_HAZARD_BONUS
			high_score = maxi(high_score, score)
			var parry_scrap: float = _award_voxel_scrap(15.0, 1.5, "manual")
			hitstop_timer = maxf(hitstop_timer, float(wev.get("hitstop", 0.045)))
			wev["score_add"] = PARRY_HAZARD_BONUS
			wev["scrap_add"] = parry_scrap
			events.append(wev)
		else:
			events.append(wev)

	# 2b. Step Short-Lived Echo Clones (catches returning balls BEFORE player miss check -> protects combo!)
	_step_echo_clones(dt, core_positions, events)

	# 2c. Strict Player-Only Combo Miss Check (BEFORE back-line helpers catch the ball!)
	_check_player_ball_misses(events)

	# 3. Tick ball recycle timers & auto-launch extra owned balls even before hiring Cannons!
	_step_ball_recycling(dt, core_positions, events)

	# 4. Step Hired Demolition Crew (Back-Line Catchers, Cannons, Drones, Specialists, Sapper, Split Gates, Orbital)
	var worker_evs: Array[Dictionary] = workers.step(self, dt)
	for we: Dictionary in worker_evs:
		var wet: String = str(we.get("type", ""))
		if wet == "brick_break":
			var awarded: int = _register_brick_break_score(int(we.get("score", 100)), false)
			var scrap_g: float = _award_voxel_scrap(_base_voxel_scrap_for_event(we), 1.0, "crew")
			stage_voxels_destroyed += 1
			we["combo"] = combo
			we["score_add"] = awarded
			we["scrap_add"] = scrap_g
			_award_special_break_currencies(we, events)
			events.append(we)
		elif wet == "turret_frozen":
			_award_turret_freeze_essence(we, events)
			events.append(we)
		elif wet == "orbital_strike":
			var orb_cnt: int = maxi(40, int(we.get("destroyed_count", 80)))
			stage_voxels_destroyed += orb_cnt
			var orb_s: float = _award_voxel_scrap(float(orb_cnt) * 0.75, 2.0, "crew")
			we["scrap_add"] = orb_s
			events.append(we)
		elif wet == "explosion":
			var exp_cnt: int = maxi(6, int(we.get("destroyed_count", 16)))
			stage_voxels_destroyed += exp_cnt
			var ex_s: float = _award_voxel_scrap(float(exp_cnt) * 0.45, 1.25, "crew")
			we["scrap_add"] = ex_s
			events.append(we)
		else:
			events.append(we)

	# 5. Step all active balls via Rust VoxelKernel / GDScript SweptPhysics + Split Gates
	var sc_grid_mult: float = _get_superconduct_grid_mult()
	var crater_mult: float = _get_effective_crater_mult()
	var phys_events: Array[Dictionary] = SweptPhysics.step_balls(
		balls, grid, dt, player.state.pos, tempo, workers.split_gates, sc_grid_mult, crater_mult
	)
	var called_target: Dictionary = grid.get_called_shot_target()
	var has_called_target: bool = bool(called_target.get("active", false))
	var called_cell: Vector3i = Vector3i(called_target.get("cell", Vector3i(-1, -1, -1))) if has_called_target else Vector3i(-1, -1, -1)

	for ev: Dictionary in phys_events:
		var ev_type: String = str(ev["type"])
		match ev_type:
			"brick_break":
				var hit_src: String = str(ev.get("hit_source", "crew" if bool(ev.get("worker_shot", false)) else "player"))
				var is_player_hit: bool = (hit_src == "player")
				var is_flyby: bool = bool(ev.get("flyby", false))
				var scrap_bucket: String = "elemental" if is_flyby else ("crew" if hit_src == "crew" else "manual")
				var base_score: int = int(ev.get("score", 100))
				var awarded: int = _register_brick_break_score(base_score, is_player_hit)
				var base_v_scrap: float = _base_voxel_scrap_for_event(ev)
				var d_mult: float = clampf(float(ev.get("dmg_mult", 1.0)), 1.0, 20.0)
				var scrap_gained: float = _award_voxel_scrap(base_v_scrap * (1.0 + 0.08 * log(d_mult)), 1.0, scrap_bucket)
				stage_voxels_destroyed += 1
				var crater_cells: Variant = ev.get("crater_cells", [])
				if crater_cells is Array and not (crater_cells as Array).is_empty():
					stage_voxels_destroyed += (crater_cells as Array).size()
				else:
					stage_voxels_destroyed += maxi(0, int(ev.get("extra_broken", 0)))
				ev["combo"] = combo
				ev["score_add"] = awarded
				ev["scrap_add"] = scrap_gained
				_award_special_break_currencies(ev, events)
				events.append(ev)
				if is_player_hit and bool(ev.get("direct", false)) and has_called_target and ev.has("cell") and Vector3i(ev["cell"]) == called_cell:
					events.append({
						"type": "called_shot_hit",
						"cell": called_cell,
						"pos": ev.get("pos", Vector3.ZERO),
						"source": "player",
						"direct": true,
					})
				if not is_flyby:
					_handle_special_brick_impact(ev, true, events)
			"brick_hit":
				var hit_src_h: String = str(ev.get("hit_source", "player"))
				var hit_bucket: String = "elemental" if bool(ev.get("flyby", false)) else ("crew" if hit_src_h == "crew" else "manual")
				var hit_scrap: float = _award_voxel_scrap(0.10, 1.0, hit_bucket)
				stage_voxels_destroyed += maxi(0, int(ev.get("extra_broken", 0)))
				ev["scrap_add"] = hit_scrap
				events.append(ev)
				if hit_src_h == "player" and bool(ev.get("direct", false)) and has_called_target and ev.has("cell") and Vector3i(ev["cell"]) == called_cell:
					events.append({
						"type": "called_shot_hit",
						"cell": called_cell,
						"pos": ev.get("pos", Vector3.ZERO),
						"source": "player",
						"direct": true,
					})
				if not bool(ev.get("flyby", false)):
					_handle_special_brick_impact(ev, false, events)
			"shield_deflect", "bumper_hit", "wall_bounce", "forecourt_hop", "vault_unlock", "shield_drop", "split_gate", "lightning_flyby":
				events.append(ev)
			"ball_missed":
				var missed_b: VoxelTypes.BallState = _get_ball_by_id(int(ev.get("ball_id", 0)))
				if missed_b != null:
					if not missed_b.missed_by_player:
						missed_b.missed_by_player = true
						_break_player_combo(events)
					if not missed_b.is_split_echo:
						missed_b.recycle_timer = get_ball_recycle_delay()
				economy.rally_fever = maxf(1.0, economy.rally_fever * 0.80)
				active_ball_count = _count_active_balls()
				ev["remaining_balls"] = active_ball_count
				ev["lives_left"] = lives
				events.append(ev)
				if active_ball_count <= 0 and economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) <= 0:
					_break_player_combo(events)
					_reset_ball_for_serve()
					phase = VoxelTypes.GamePhase.SERVE

	# 6. Step Golden Voxel Piñata spawn, arc motion & player-ball intercept + Relic Auto-Refinery!
	_step_golden_pinata(dt, events)
	_step_relic_auto_refinery(dt, events)

	# 7. Flush coalesced spatial craters (capped at 6/frame during 50-ball storms)
	if grid.has_queued_craters():
		var flushed: Array[Dictionary] = grid.flush_craters(6)
		for fev: Dictionary in flushed:
			var f_cnt: int = maxi(4, int(fev.get("destroyed_count", 12)))
			stage_voxels_destroyed += f_cnt
			var fs: float = _award_voxel_scrap(float(f_cnt) * 0.45, 1.0, "crew")
			fev["scrap_add"] = fs
			events.append(fev)

	# 8. Step elemental DoTs, Fire spread, Frost freeze timers, Regen crystals & Poison corrosion
	var elem_events: Array[Dictionary] = elemental.tick(grid, dt)
	_ingest_secondary_events(elem_events, events, true)
	var poison_events: Array[Dictionary] = grid.step_poison_corrosion(dt)
	if not poison_events.is_empty():
		_ingest_secondary_events(poison_events, events, true)
	if void_wells.get_active_count() > 0:
		var void_events: Array[Dictionary] = void_wells.step(grid, balls, dt)
		if not void_events.is_empty():
			_ingest_secondary_events(void_events, events, true)

	# 9. Step staggered explosions & coalesced structural island collapse
	if grid.has_pending_explosions():
		var exp_events: Array[Dictionary] = grid.tick_explosions(dt)
		_ingest_explosion_events(exp_events, events, true)
	_step_collapse_if_supported(dt, events, true)

	# 10. Step drifting Elemental Orbs, Adversarial Turrets & Fly-By Lightning Hazard Zaps
	_step_orbs(dt, events)
	if phase == VoxelTypes.GamePhase.PLAYING:
		_step_turrets_and_hazards(dt, events)
		_step_lightning_flyby_hazards(events)

	active_ball_count = _count_active_balls()

	# 11. Demolition Contracts tick observation -> eligibility retirement -> Stage Clear settlement
	if phase == VoxelTypes.GamePhase.PLAYING:
		_observe_tick_contracts(events)
		contracts.on_tick_end_check_eligibility(
			grid.get_turret_cells().size() > 0,
			grid.is_called_shot_target_intact()
		)
		_update_intercept_prediction(events)
		_check_stage_clear(events)
	else:
		time_to_impact = -1.0
		sweet_spot_imminent = false
		has_first_hop = false
		return_arc_points.clear()
		secondary_return_points.clear()

	return events


func _step_ball_recycling(
	dt: float,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	var max_owned: int = economy.get_effective_max_balls()
	var active_owned: int = 0
	for b: VoxelTypes.BallState in balls:
		if b.active and not b.is_split_echo:
			active_owned += 1
		elif not b.active and b.recycle_timer > 0.0:
			b.recycle_timer = maxf(0.0, b.recycle_timer - dt)

	# When 0 Pitching Cannons are owned, still auto-launch extra bought balls (#2..N) from batter!
	if _extra_ball_launch_cd > 0.0:
		_extra_ball_launch_cd = maxf(0.0, _extra_ball_launch_cd - dt)
	if (
		economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) <= 0
		and active_owned > 0
		and active_owned < max_owned
		and _extra_ball_launch_cd <= 0.0
	):
		for b: VoxelTypes.BallState in balls:
			if not b.active and b.recycle_timer <= 0.0:
				var sp: Vector3 = player.get_serve_ball_pos() + Vector3(_rng.randf_range(-0.6, 0.6), 0.15, -0.3)
				var tgt: Vector3 = core_positions[_rng.randi() % core_positions.size()] if not core_positions.is_empty() else Vector3(0.0, 4.0, _court_min().z + 8.0)
				var dir: Vector3 = (tgt - sp).normalized()
				if dir.z > -0.35:
					dir = Vector3(dir.x, dir.y, -0.55).normalized()
				b.active = true
				b.is_split_echo = false
				b.worker_shot = false
				b.last_hit_source = "player"
				b.missed_by_player = false
				b.flyby_cooldown = 0.0
				b.impact_tier = 0
				b.pos = sp
				b.prev_pos = sp
				b.speed = weapon.base_speed
				b.vel = SweptPhysics.enforce_speed_and_min_vz(dir * b.speed, b.speed)
				b.radius = VoxelTypes.BALL_RADIUS
				b.return_gravity = tempo.return_gravity
				b.dmg_mult = maxf(1.0, economy.cached_ball_dmg)
				b.forecourt_bounces = 0
				b.split_gen = 0
				_extra_ball_launch_cd = maxf(0.04, 0.28 / maxf(1.0, economy.get_recycle_speed_mult()))
				out_events.append({
					"type": "cannon_fire",
					"slot": 0,
					"pos": sp,
					"dir": dir,
					"ball_id": b.id,
				})
				break


func _launch_initial_cannon_volley() -> void:
	var cap: int = mini(economy.get_effective_max_balls(), 4)
	var cores: Array[Vector3] = grid.get_core_world_positions()
	var cmin: Vector3 = _court_min()
	for i: int in range(cap):
		var b: VoxelTypes.BallState = balls[i]
		var sx: float = lerpf(-4.5, 4.5, 0.5 if cap == 1 else float(i) / float(cap - 1))
		var lp := Vector3(sx, VoxelTypes.APRON_GROUND_Y + 1.5, 1.5)
		var tgt: Vector3 = cores[i % cores.size()] if not cores.is_empty() else Vector3(sx * 0.5, 4.2, cmin.z + 8.0)
		var dir: Vector3 = (tgt - lp).normalized()
		if dir.z > -0.35:
			dir = Vector3(dir.x, dir.y, -0.55).normalized()
		b.active = true
		b.is_split_echo = false
		b.recycle_timer = 0.0
		b.worker_shot = true
		b.last_hit_source = "crew"
		b.missed_by_player = false
		b.flyby_cooldown = 0.0
		b.impact_tier = 0
		b.pos = lp
		b.prev_pos = lp
		b.speed = tempo.outbound_base_speed
		b.vel = SweptPhysics.enforce_speed_and_min_vz(dir * b.speed, b.speed)
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = tempo.return_gravity
		var team_batters: int = (
			economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER)
			+ economy.get_unit_count(VoxelTypes.CrewUnitId.PRO_SLUGGER)
		)
		var team_dmg_mult: float = 1.0 + 0.12 * float(team_batters)
		var twin_mult: float = maxf(1.0, economy.get_twin_cannons_mult())
		b.dmg_mult = maxf(2.0, economy.cached_ball_dmg * 2.0 * team_dmg_mult * twin_mult)
		b.forecourt_bounces = 0
		b.split_gen = 0
	active_ball_count = _count_active_balls()


func _step_golden_pinata(dt: float, out_events: Array[Dictionary]) -> void:
	if not golden_pinata.active:
		_pinata_spawn_timer -= dt
		if _pinata_spawn_timer <= 0.0:
			var twin_mult: float = 0.55 if economy.cached_relic_twin_pinata > 0 else 1.0
			_pinata_spawn_timer = _rng.randf_range(45.0, 75.0) * economy.cached_pinata_interval_mult * twin_mult
			var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
			var from_left: bool = (_rng.randf() < 0.5)
			var start_x: float = (pspec.player_min_x + 1.2) if from_left else (pspec.player_max_x - 1.2)
			var span_x: float = (pspec.player_max_x - pspec.player_min_x) - 2.4
			var dur: float = 15.0
			golden_pinata.active = true
			golden_pinata.life = dur
			golden_pinata.max_life = dur
			golden_pinata.bob_phase = 0.0
			golden_pinata.radius = 1.20
			golden_pinata.pos = Vector3(start_x, 3.0, clampf(pspec.forecourt_z + 2.5, -13.0, -5.5))
			golden_pinata.vel = Vector3((span_x / dur) * (1.0 if from_left else -1.0), 0.0, 0.0)
			out_events.append({
				"type": "golden_pinata_spawn",
				"pos": golden_pinata.pos,
			})
		return

	golden_pinata.life -= dt
	golden_pinata.bob_phase += dt * 3.0
	golden_pinata.pos.x += golden_pinata.vel.x * dt
	golden_pinata.pos.y = 3.0 + sin(golden_pinata.bob_phase) * 0.75
	if golden_pinata.life <= 0.0:
		golden_pinata.active = false
		return

	# Player-struck outbound balls can ALSO snipe the Golden Voxel Piñata!
	for b: VoxelTypes.BallState in balls:
		if not b.active or b.worker_shot or b.vel.z >= 0.0:
			continue
		var hit_r: float = golden_pinata.radius + b.radius + 0.35
		if b.pos.distance_squared_to(golden_pinata.pos) <= hit_r * hit_r:
			golden_pinata.active = false
			var pev: Dictionary = {
				"type": "golden_pinata_smashed",
				"pos": golden_pinata.pos,
				"source": "ball",
			}
			_resolve_golden_pinata_reward(pev, out_events)
			return


func _resolve_golden_pinata_reward(ev: Dictionary, out_events: Array[Dictionary]) -> void:
	var roll: float = _rng.randf()
	var ftype: int = VoxelTypes.FrenzyType.DEMOLITION_FRENZY
	var dur: float = 30.0
	var flabel: String = "DEMOLITION FRENZY 7x!"
	var jackpot_scrap: float = 0.0

	if roll < 0.45:
		ftype = VoxelTypes.FrenzyType.DEMOLITION_FRENZY
		dur = 30.0
		flabel = "DEMOLITION FRENZY 7x!"
	elif roll < 0.70:
		ftype = VoxelTypes.FrenzyType.BALL_STORM
		dur = 15.0
		flabel = "GOLDEN BALL STORM!"
	elif roll < 0.90:
		ftype = VoxelTypes.FrenzyType.CRATER_JACKPOT
		dur = 12.0
		flabel = "CRATER JACKPOT!"
		var bank_part: float = economy.scrap * 0.12
		var rate_part: float = economy.ema_scrap_per_sec * 45.0
		var raw_jp: float = maxf(75.0 * float(stage_number), minf(bank_part, rate_part) if (bank_part > 0.0 and rate_part > 0.0) else maxf(bank_part, rate_part))
		jackpot_scrap = economy.add_pinata_jackpot_scrap(raw_jp)
		if jackpot_scrap > 0.0:
			out_events.append({
				"type": "currency_gain",
				"currency": "scrap",
				"amount": jackpot_scrap,
				"pos": ev.get("pos", Vector3.ZERO),
				"source": "pinata",
			})
		# Drop a massive Golden Nuke Barrel onto the densest Core / structure!
		var cores: Array[Vector3] = grid.get_core_world_positions()
		var nuke_pos: Vector3 = cores[0] if not cores.is_empty() else Vector3(0.0, 5.0, _court_min().z + 10.0)
		var nuke_base_r: float = 9.0
		var nuke_bonus: float = nuke_base_r * (_get_effective_crater_mult() - 1.0)
		var nuke_eff_r: float = clampf(nuke_base_r + nuke_bonus, nuke_base_r, BalanceConfigScript.CRATER_MAX_RADIUS)
		var nres: Dictionary = grid.carve_crater(nuke_pos, nuke_base_r, 30.0, VoxelTypes.Element.FIRE, _rng.randi(), Vector3.ZERO, Vector3.ZERO, nuke_bonus)
		out_events.append({
			"type": "explosion",
			"pos": nuke_pos,
			"radius": nuke_eff_r * grid.voxel_size,
			"chain_depth": 0,
			"destroyed_count": int(nres.get("destroyed_count", 48)),
			"score_add": int(nres.get("score_add", 1500)),
			"scrap_add": jackpot_scrap,
			"rubble_positions": nres.get("rubble_positions", PackedVector3Array()),
			"rubble_colors": nres.get("rubble_colors", PackedColorArray()),
		})
	else:
		ftype = VoxelTypes.FrenzyType.SLUGGER_FEVER
		dur = 15.0
		flabel = "SLUGGER FEVER 50x!"

	var twin_dur_mult: float = 1.35 if economy.cached_relic_twin_pinata > 0 else 1.0
	economy.activate_frenzy(ftype, dur * twin_dur_mult)

	# Award Elemental Essence bonus from Golden Piñata once Essence is unlocked!
	var pinata_ess: float = economy.add_essence(8.0 * float(maxi(1, plot_tier + 1)), "pinata", 1.0)
	if pinata_ess > 0.0:
		ev["essence_add"] = pinata_ess
		out_events.append({
			"type": "currency_gain",
			"currency": "essence",
			"amount": pinata_ess,
			"pos": ev.get("pos", Vector3.ZERO),
			"source": "pinata",
		})

	ev["frenzy_type"] = ftype
	ev["frenzy_label"] = flabel
	ev["duration"] = dur * twin_dur_mult
	ev["scrap_add"] = jackpot_scrap
	out_events.append(ev)


func _handle_special_brick_impact(
	ev: Dictionary,
	broken: bool,
	out_events: Array[Dictionary]
) -> void:
	var cell: Vector3i = ev.get("cell", Vector3i.ZERO)
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	var kind: int = int(ev.get("kind", VoxelTypes.BrickKind.STANDARD))
	var mat_id: int = int(ev.get("mat_id", 0))
	var ball_id: int = int(ev.get("ball_id", 0))
	var striking_ball: VoxelTypes.BallState = _get_ball_by_id(ball_id)

	# 1. Infuser Brick: imbues striking ball on hit/break + spawns drifting Elemental Orb on break
	if kind == VoxelTypes.BrickKind.INFUSER and mat_id != 0:
		var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
		var inf_elem: int = mat.element
		if inf_elem != VoxelTypes.Element.NONE:
			if striking_ball != null and striking_ball.active:
				striking_ball.element = inf_elem
				striking_ball.elem_charges = mini(8, 6 if broken else 5)
			out_events.append({
				"type": "element_imbue",
				"element": inf_elem,
				"pos": pos,
				"ball_id": ball_id,
			})
			if broken:
				_spawn_elem_orb(pos, inf_elem)
				var splash_evs: Array[Dictionary] = elemental.apply_element_hit(grid, cell, pos, inf_elem, false)
				_ingest_secondary_events(splash_evs, out_events, true)

	# 2. Prism Splitter: spawns an extra Split Echo Multi-Ball (up to MAX_SIM_BALLS = 50)
	if broken and kind == VoxelTypes.BrickKind.PRISM:
		_spawn_prism_ball(pos, striking_ball, out_events)

	# 3. Regen Crystal damaged: register in O(R) regen timer pool
	if not broken and kind == VoxelTypes.BrickKind.REGEN:
		elemental.register_regen_damaged(grid, cell)

	# 4. Apply striking ball's active element & consume 1 charge
	var hit_elem: int = int(ev.get("element", VoxelTypes.Element.NONE))
	if hit_elem != VoxelTypes.Element.NONE:
		var overcharged: bool = bool(ev.get("overcharged", false))
		if hit_elem == BalanceConfigScript.ELEM_VOID:
			var void_evs: Array[Dictionary] = void_wells.spawn(
				grid, pos, cell, economy.get_void_gravity_rank(), overcharged, economy.get_poison_dps_mult()
			)
			_ingest_secondary_events(void_evs, out_events, true)
		elif hit_elem == BalanceConfigScript.ELEM_POISON:
			var p_rad: float = BalanceConfigScript.POISON_SPLASH_RADIUS * (1.25 if overcharged else 1.0)
			var p_dps: float = BalanceConfigScript.POISON_BASE_DPS * economy.get_poison_dps_mult()
			var p_cnt: int = grid.apply_poison_splash(
				cell.x, cell.y, cell.z, p_rad, p_dps, BalanceConfigScript.POISON_BASE_DURATION
			)
			if p_cnt > 0:
				out_events.append({
					"type": "poison_splash",
					"pos": pos,
					"cell": cell,
					"radius": p_rad * grid.voxel_size,
					"count": p_cnt,
					"intensity": 1.35 if overcharged else 1.0,
				})
		else:
			var elem_evs: Array[Dictionary] = elemental.apply_element_hit(grid, cell, pos, hit_elem, overcharged)
			_ingest_secondary_events(elem_evs, out_events, true)
		if striking_ball != null:
			striking_ball.overcharged = false
			if striking_ball.elem_charges > 0:
				striking_ball.elem_charges -= 1
				if striking_ball.elem_charges <= 0:
					striking_ball.element = VoxelTypes.Element.NONE


func _spawn_prism_ball(
	pos: Vector3,
	source_ball: VoxelTypes.BallState,
	out_events: Array[Dictionary]
) -> void:
	for b: VoxelTypes.BallState in balls:
		if not b.active:
			var base_vel: Vector3 = source_ball.vel if source_ball != null else Vector3(0.0, 2.0, -24.0)
			var base_spd: float = source_ball.speed if source_ball != null else weapon.base_speed
			var split_dir: Vector3 = base_vel.normalized().rotated(Vector3.UP, deg_to_rad(22.0))
			b.active = true
			b.is_split_echo = true
			b.echo_life = 10.0
			b.pos = pos + split_dir * 0.45
			b.prev_pos = b.pos
			b.speed = base_spd
			b.vel = SweptPhysics.enforce_speed_and_min_vz(split_dir * base_spd, base_spd)
			b.radius = VoxelTypes.BALL_RADIUS
			b.return_gravity = tempo.return_gravity
			b.pierce_charges = 0
			b.meteor = false
			b.forecourt_bounces = 0
			b.overcharged = false
			b.dmg_mult = source_ball.dmg_mult if source_ball != null else economy.cached_ball_dmg
			b.last_hit_source = source_ball.last_hit_source if source_ball != null else "player"
			b.missed_by_player = false
			b.flyby_cooldown = 0.0
			b.impact_tier = mini(2, source_ball.impact_tier) if source_ball != null else 0
			if source_ball != null:
				b.element = source_ball.element
				b.elem_charges = source_ball.elem_charges
			else:
				b.element = VoxelTypes.Element.NONE
				b.elem_charges = 0
			active_ball_count = _count_active_balls()
			out_events.append({
				"type": "prism_split",
				"pos": pos,
				"active_balls": active_ball_count,
			})
			return


func _spawn_elem_orb(pos: Vector3, element: int) -> void:
	for o: VoxelTypes.ElemOrbState in orbs:
		if not o.active:
			o.active = true
			o.pos = pos
			o.element = element
			o.life = 6.5
			var to_player_x: float = clampf((player.state.pos.x - pos.x) * 0.14, -2.8, 2.8)
			var to_player_y: float = clampf(((player.state.pos.y + 1.2) - pos.y) * 0.18, -1.8, 1.8)
			o.vel = Vector3(to_player_x, to_player_y, tempo.orb_speed)
			return


func _step_orbs(dt: float, out_events: Array[Dictionary]) -> void:
	var p_center: Vector3 = player.state.pos + Vector3(0.0, 1.05, 0.0)
	var cmax: Vector3 = _court_max()
	for o: VoxelTypes.ElemOrbState in orbs:
		if not o.active:
			continue
		o.life -= dt
		if o.life <= 0.0 or o.pos.z > cmax.z:
			o.active = false
			continue
		o.vel.y = lerpf(o.vel.y, clampf((p_center.y - o.pos.y) * 1.4, -2.5, 2.5), clampf(dt * 2.5, 0.0, 1.0))
		o.pos += o.vel * dt
		if o.pos.distance_squared_to(p_center) <= ORB_CATCH_RADIUS_SQ:
			o.active = false
			player.state.bat_element = o.element
			player.state.bat_elem_swings = 2 + economy.cached_elem_bat_charge_bonus
			out_events.append({
				"type": "orb_caught",
				"element": o.element,
				"pos": o.pos,
			})


func _step_turrets_and_hazards(dt: float, out_events: Array[Dictionary]) -> void:
	if grid.has_method("get_turret_cells"):
		var turrets: PackedInt32Array = grid.call("get_turret_cells")
		for k: int in range(turrets.size()):
			var tidx: int = turrets[k]
			if tidx < 0 or tidx >= grid.materials.size() or grid.materials[tidx] == 0:
				_turret_timers.erase(tidx)
				_turret_telegraphed.erase(tidx)
				continue
			if elemental.is_cell_frozen(grid, tidx):
				continue

			if not _turret_timers.has(tidx):
				_turret_timers[tidx] = 2.0 + float(k % 4) * 1.15
				_turret_telegraphed[tidx] = false

			var rem: float = float(_turret_timers[tidx]) - dt
			var tcell: Vector3i = _flat_idx_to_cell(tidx)
			var tpos: Vector3 = grid.cell_to_world_center(tcell)

			if rem <= TURRET_TELEGRAPH_TIME and not bool(_turret_telegraphed.get(tidx, false)):
				_turret_telegraphed[tidx] = true
				out_events.append({
					"type": "turret_telegraph",
					"cell": tcell,
					"pos": tpos,
				})

			if rem <= 0.0:
				_turret_timers[tidx] = tempo.turret_fire_interval
				_turret_telegraphed[tidx] = false
				_spawn_hazard_orb(tcell, tpos, out_events)
			else:
				_turret_timers[tidx] = rem

	var p_center: Vector3 = player.state.pos + Vector3(0.0, 1.0, 0.0)
	var cmin: Vector3 = _court_min()
	var cmax: Vector3 = _court_max()
	for h: VoxelTypes.HazardOrbState in hazards:
		if not h.active:
			continue
		h.prev_pos = h.pos
		h.life -= dt
		if h.life <= 0.0:
			h.active = false
			continue

		h.pos += h.vel * dt

		if h.parried:
			var hcell: Vector3i = grid.world_to_cell(h.pos)
			var hit_solid: bool = grid.in_bounds(hcell.x, hcell.y, hcell.z) and grid.is_solid(hcell.x, hcell.y, hcell.z)
			var out_of_bounds: bool = (
				h.pos.z <= cmin.z + 0.4
				or h.pos.x <= cmin.x + 0.2
				or h.pos.x >= cmax.x - 0.2
				or h.pos.y <= cmin.y + 0.2
				or h.pos.y >= cmax.y - 0.2
			)
			if hit_solid or out_of_bounds:
				h.active = false
				var destroyed_cnt: int = 0
				var crater_score: int = 0
				var dom_audio: int = VoxelTypes.AudioMaterial.STONE
				var r_pos := PackedVector3Array()
				var r_col := PackedColorArray()
				var par_base_r: float = 4.5
				var par_bonus: float = par_base_r * (_get_effective_crater_mult() - 1.0)
				var par_eff_r: float = clampf(par_base_r + par_bonus, par_base_r, BalanceConfigScript.CRATER_MAX_RADIUS)
				var cres: Dictionary = grid.carve_crater(
					h.pos,
					par_base_r,
					12.0,
					VoxelTypes.Element.FIRE,
					int(stage_elapsed * 100.0) + hcell.x,
					Vector3.ZERO,
					h.vel,
					par_bonus
				)
				destroyed_cnt = int(cres.get("destroyed_count", 0))
				crater_score = int(cres.get("score_add", 0))
				dom_audio = int(cres.get("dominant_audio_mat", VoxelTypes.AudioMaterial.STONE))
				r_pos = cres.get("rubble_positions", PackedVector3Array())
				r_col = cres.get("rubble_colors", PackedColorArray())
				if crater_score > 0:
					score += crater_score
					high_score = maxi(high_score, score)
					_award_voxel_scrap(float(maxi(4, destroyed_cnt)) * 0.45, 1.25)
				var core_breaks: Variant = cres.get("core_breaks", [])
				if core_breaks is Array:
					for cb: Variant in core_breaks:
						if cb is Dictionary:
							var cbd: Dictionary = cb
							var cb_awarded: int = _register_brick_break_score(1000)
							var cb_scrap: float = _award_voxel_scrap(25.0, 1.25)
							var before_cb: Dictionary = _capture_unlock_snapshot()
							economy.add_core_shards(1, "cores")
							var cb_pos: Vector3 = cbd.get("pos", h.pos)
							out_events.append({
								"type": "currency_gain",
								"currency": "shards",
								"amount": 1.0,
								"pos": cb_pos,
								"source": "cores",
							})
							_append_unlock_events(before_cb, economy.evaluate_currency_unlocks(), out_events)
							out_events.append({
								"type": "brick_break",
								"pos": cb_pos,
								"mat_id": int(cbd.get("mat_id", 0)),
								"color": cbd.get("color", Color.MAGENTA),
								"kind": VoxelTypes.BrickKind.CORE,
								"combo": combo,
								"score_add": cb_awarded,
								"scrap_add": cb_scrap,
							})
				var unlocks: Variant = cres.get("group_unlocks", [])
				if unlocks is Array:
					for ul: Variant in unlocks:
						if ul is Dictionary:
							out_events.append(ul)
				out_events.append({
					"type": "explosion",
					"pos": h.pos,
					"radius": par_eff_r * grid.voxel_size,
					"chain_depth": 0,
					"destroyed_count": destroyed_cnt,
					"score_add": crater_score,
					"dominant_audio_mat": dom_audio,
					"rubble_positions": r_pos,
					"rubble_colors": r_col,
				})
				out_events.append({
					"type": "hazard_impact",
					"pos": h.pos,
					"parried": true,
				})
		else:
			if not player.state.dashing and h.pos.distance_squared_to(p_center) <= 0.85 * 0.85:
				h.active = false
				_break_player_combo(out_events)
				economy.rally_fever = maxf(1.0, economy.rally_fever * 0.75)
				out_events.append({
					"type": "player_hazard_hit",
					"pos": h.pos,
				})
				continue
			if (
				h.pos.z >= cmax.z
				or h.pos.y <= VoxelTypes.APRON_GROUND_Y
				or h.pos.x <= cmin.x
				or h.pos.x >= cmax.x
			):
				h.active = false
				out_events.append({
					"type": "hazard_impact",
					"pos": h.pos,
					"parried": false,
				})


func _spawn_hazard_orb(cell: Vector3i, pos: Vector3, out_events: Array[Dictionary]) -> void:
	for h: VoxelTypes.HazardOrbState in hazards:
		if not h.active:
			var target: Vector3 = player.state.pos + Vector3(0.0, 1.15, 0.0)
			var dir: Vector3 = (target - pos).normalized()
			if dir.z < 0.25:
				dir = Vector3(dir.x, dir.y, 0.4).normalized()
			h.active = true
			h.parried = false
			h.source_cell = cell
			h.pos = pos + Vector3(0.0, 0.0, 0.5)
			h.prev_pos = h.pos
			h.vel = dir * tempo.hazard_speed
			h.radius = VoxelTypes.BALL_RADIUS
			h.life = 7.0
			out_events.append({
				"type": "turret_fire",
				"cell": cell,
				"pos": pos,
			})
			var was_seen: bool = _turret_fired_seen
			_turret_fired_seen = true
			if not was_seen and (
				contracts.status == ContractStateScript.STATUS_NONE
				or (contracts.status == ContractStateScript.STATUS_OFFERED and not contracts.turret_contract_ever_offered)
			):
				_begin_stage_contracts(out_events)
			return


func _step_collapse_if_supported(
	dt: float,
	out_events: Array[Dictionary],
	award_score: bool
) -> void:
	var col_evs: Array[Dictionary] = grid.step_structural_collapse(dt)
	for cev: Dictionary in col_evs:
		if str(cev.get("type", "")) == "collapse":
			cev["is_farm_repeat"] = is_farm_repeat
			if award_score:
				var cnt: int = int(cev.get("count", cev.get("voxel_count", 0)))
				if cnt > 0:
					stage_voxels_destroyed += cnt
					stage_max_collapse = maxi(stage_max_collapse, cnt)
					var bonus: int = cnt * COLLAPSE_VOXEL_BONUS
					score += bonus
					high_score = maxi(high_score, score)
					cev["score_add"] = bonus
					var col_scrap: float = _award_voxel_scrap(float(cnt) * 0.5, economy.get_avalanche_bonus_mult(), "manual")
					cev["scrap_add"] = col_scrap
					workers.shave_orbital_cooldown(2.0)
		out_events.append(cev)


func _sync_weapon_fields() -> void:
	bat_pos = Vector2(player.state.pos.x, player.state.pos.y + 1.15)
	swing_phase = weapon_solver.swing_phase
	swing_progress = weapon_solver.swing_progress
	bunt_held = player.state.bunt_held
	charge_ratio = weapon_solver.charge_ratio


func _reset_ball_for_serve() -> void:
	var sp: Vector3 = player.get_serve_ball_pos()
	for i: int in range(balls.size()):
		var b: VoxelTypes.BallState = balls[i]
		b.pos = sp
		b.prev_pos = sp
		b.vel = Vector3.ZERO
		b.speed = weapon.base_speed
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = tempo.return_gravity
		b.pierce_charges = 0
		b.meteor = false
		b.spin = Vector3.ZERO
		b.active = false
		b.is_split_echo = false
		b.echo_life = 0.0
		b.recycle_timer = 0.0
		b.worker_shot = false
		b.last_hit_source = "none"
		b.missed_by_player = false
		b.flyby_cooldown = 0.0
		b.impact_tier = 0
		b.reserved_for_player = false
		b.split_gen = 0
		b.dmg_mult = maxf(1.0, economy.cached_ball_dmg)
		b.element = VoxelTypes.Element.NONE
		b.elem_charges = 0
		b.overcharged = false
		b.forecourt_bounces = 0
	active_ball_count = 0
	_tti_cue_fired = false
	time_to_impact = -1.0
	sweet_spot_imminent = false
	has_first_hop = false
	return_arc_points.clear()
	secondary_return_points.clear()
	projected_intercept = Vector2(player.state.pos.x, player.state.pos.y + 1.15)


func _clear_orbs_and_hazards() -> void:
	for o: VoxelTypes.ElemOrbState in orbs:
		o.active = false
		o.life = 0.0
	for h: VoxelTypes.HazardOrbState in hazards:
		h.active = false
		h.parried = false
		h.life = 0.0


func _register_brick_break_score(base_score: int, is_player_source: bool = true) -> int:
	if is_player_source:
		combo += 1
		max_combo = maxi(max_combo, combo)
		stage_best_combo = maxi(stage_best_combo, combo)
	var eff_combo: int = maxi(1, combo) if is_player_source else 1
	var mult: float = 1.0 + minf(float(eff_combo - 1), 20.0) * 0.15
	var awarded: int = int(roundf(float(base_score) * mult))
	score += awarded
	high_score = maxi(high_score, score)
	return awarded


func _base_voxel_scrap_for_event(ev: Dictionary) -> float:
	var kind: int = int(ev.get("kind", VoxelTypes.BrickKind.STANDARD))
	match kind:
		VoxelTypes.BrickKind.CORE:
			return 25.0
		VoxelTypes.BrickKind.EXPLOSIVE, VoxelTypes.BrickKind.TURRET, VoxelTypes.BrickKind.MAGMA_SLAG:
			return 8.0
		VoxelTypes.BrickKind.REINFORCED, VoxelTypes.BrickKind.REGEN, VoxelTypes.BrickKind.SHIELD_GEN, VoxelTypes.BrickKind.LOCK_NODE, VoxelTypes.BrickKind.PRISM:
			return 4.0
		VoxelTypes.BrickKind.ARMORED:
			return 1.5
		_:
			var mat_id: int = int(ev.get("mat_id", 0))
			if mat_id > 0:
				var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
				if mat != null:
					if mat_id == VoxelPalettes.MAT_CONCRETE or mat.audio_mat == VoxelTypes.AudioMaterial.METAL:
						return 1.5
					if mat.audio_mat == VoxelTypes.AudioMaterial.WOOD or mat.audio_mat == VoxelTypes.AudioMaterial.DIRT or mat.audio_mat == VoxelTypes.AudioMaterial.GLASS or mat.hardness <= 1:
						return 0.25
			return 0.5


func _award_voxel_scrap(base_points: float, source_mult: float, source_tag: String = "voxels") -> float:
	if economy == null or base_points <= 0.0:
		return 0.0
	var tier_scale: float = pow(1.38, float(maxi(0, material_tier - 1)))
	return economy.add_scrap(base_points * tier_scale, source_mult, source_tag)


const _LEDGER_IDS: Array[String] = ["scrap", "shards", "essence", "permits", "relics"]


func _capture_unlock_snapshot() -> Dictionary:
	var snap: Dictionary = {}
	if economy == null or economy.ledger == null:
		return snap
	for cur_id: String in _LEDGER_IDS:
		snap[cur_id] = economy.ledger.is_unlocked(cur_id)
	return snap


func _append_unlock_events(before: Dictionary, reported: Variant, out_events: Array[Dictionary]) -> void:
	var emitted: Dictionary = {}
	if reported is Array:
		for ue: Variant in reported:
			if ue is Dictionary:
				var udict: Dictionary = ue as Dictionary
				var cid: String = str(udict.get("currency", ""))
				if not cid.is_empty():
					emitted[cid] = true
				out_events.append(udict)
	if before.is_empty() or economy == null or economy.ledger == null:
		return
	for cur_id: String in _LEDGER_IDS:
		var was_u: bool = bool(before.get(cur_id, false))
		if not was_u and economy.ledger.is_unlocked(cur_id) and not emitted.has(cur_id):
			var acct: Variant = economy.ledger.get_account(cur_id)
			out_events.append({
				"type": "currency_unlocked",
				"currency": str(acct.id),
				"display_name": str(acct.display_name),
				"icon_id": str(acct.icon_id),
				"color": acct.accent_color,
				"desc": str(acct.unlock_condition_desc),
			})
			emitted[cur_id] = true


func _award_special_break_currencies(ev: Dictionary, out_events: Array[Dictionary]) -> void:
	if economy == null:
		return
	var kind: int = int(ev.get("kind", VoxelTypes.BrickKind.STANDARD))
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	if kind == VoxelTypes.BrickKind.CORE:
		var before_u: Dictionary = _capture_unlock_snapshot()
		economy.add_core_shards(1, "cores")
		out_events.append({
			"type": "currency_gain",
			"currency": "shards",
			"amount": 1.0,
			"pos": pos,
			"source": "cores",
		})
		_append_unlock_events(before_u, economy.evaluate_currency_unlocks(), out_events)
		if not _final_core_shatter_emitted and grid.total_cores > 0 and grid.remaining_cores <= 0:
			_final_core_shatter_emitted = true
			out_events.append({
				"type": "final_core_shatter",
				"pos": pos,
				"is_farm_repeat": is_farm_repeat,
			})
	elif kind == VoxelTypes.BrickKind.TURRET:
		var hit_elem: int = int(ev.get("element", VoxelTypes.Element.NONE))
		var was_frozen: bool = (hit_elem == VoxelTypes.Element.FROST or bool(ev.get("frozen", false)))
		if was_frozen:
			var ess_t: float = economy.add_essence(3.0, "reactions", economy.cached_elem_magma_mult)
			if ess_t > 0.0:
				ev["essence_add"] = ess_t
				out_events.append({
					"type": "currency_gain",
					"currency": "essence",
					"amount": ess_t,
					"pos": pos,
					"source": "reactions",
				})
	elif kind == VoxelTypes.BrickKind.MAGMA_SLAG:
		var hit_elem: int = int(ev.get("element", VoxelTypes.Element.NONE))
		if hit_elem == VoxelTypes.Element.FROST or bool(ev.get("quenched", false)):
			var magma_m: float = economy.cached_elem_magma_mult
			if magma_m > 1.0:
				_award_voxel_scrap(8.0 * (magma_m - 1.0), 1.0, "reactions")
			var ess_m: float = economy.add_essence(2.0, "reactions", magma_m)
			if ess_m > 0.0:
				ev["essence_add"] = ess_m
				out_events.append({
					"type": "currency_gain",
					"currency": "essence",
					"amount": ess_m,
					"pos": pos,
					"source": "reactions",
				})


func _award_turret_freeze_essence(ev: Dictionary, out_events: Array[Dictionary]) -> void:
	if economy == null:
		return
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	var magma_m: float = economy.cached_elem_magma_mult
	if magma_m > 1.0:
		_award_voxel_scrap(6.0 * (magma_m - 1.0), 1.0, "reactions")
	var ess_f: float = economy.add_essence(1.5, "reactions", magma_m)
	if ess_f > 0.0:
		ev["essence_add"] = ess_f
		out_events.append({
			"type": "currency_gain",
			"currency": "essence",
			"amount": ess_f,
			"pos": pos,
			"source": "reactions",
		})


func _step_relic_auto_refinery(dt: float, out_events: Array[Dictionary]) -> void:
	if economy == null or economy.cached_relic_auto_refine_lv <= 0:
		return
	_auto_refine_timer += dt
	if _auto_refine_timer < 1.0:
		return
	_auto_refine_timer -= 1.0
	var lv: int = economy.cached_relic_auto_refine_lv
	var surplus: float = economy.scrap * 0.02 * float(lv)
	if surplus < 250.0:
		return
	# Passive 2%/s surplus trickle into Shards & Essence (without draining player bank!)
	var shard_gain: int = maxi(1, int(floor(log(surplus / 100.0))) * lv)
	economy.add_core_shards(shard_gain, "refinery")
	if economy.ledger.is_unlocked("essence"):
		var ess_gain: float = economy.ledger.grant_raw("essence", float(2 * lv), "refinery")
		if ess_gain > 0.0:
			out_events.append({
				"type": "currency_gain",
				"currency": "essence",
				"amount": ess_gain,
				"pos": player.state.pos + Vector3(0.0, 2.5, -3.0),
				"source": "refinery",
			})


func _ingest_explosion_events(
	exp_events: Array[Dictionary],
	out_events: Array[Dictionary],
	award_score: bool
) -> void:
	_ingest_secondary_events(exp_events, out_events, award_score)


func _ingest_secondary_events(
	src_events: Array[Dictionary],
	out_events: Array[Dictionary],
	award_score: bool
) -> void:
	for ev: Dictionary in src_events:
		var et: String = str(ev.get("type", ""))
		if et == "brick_break":
			var awarded: int = 0
			var scrap_g: float = 0.0
			if award_score:
				var pts: int = int(ev.get("score_add", ev.get("score", 100)))
				var is_p_src: bool = str(ev.get("hit_source", "")) == "player"
				awarded = _register_brick_break_score(pts, is_p_src)
				stage_voxels_destroyed += 1
				scrap_g = _award_voxel_scrap(_base_voxel_scrap_for_event(ev), 1.0, "manual" if is_p_src else "elemental")
				_award_special_break_currencies(ev, out_events)
			ev["combo"] = combo
			ev["score_add"] = awarded
			ev["scrap_add"] = scrap_g
		elif et == "poison_corrode_break" or et == "void_crush_break":
			var p_awarded: int = 0
			var p_scrap: float = 0.0
			if award_score:
				var p_pts: int = int(ev.get("score_add", 100))
				p_awarded = _register_brick_break_score(p_pts, false)
				stage_voxels_destroyed += 1
				p_scrap = _award_voxel_scrap(_base_voxel_scrap_for_event(ev), 1.0, "elemental")
				_award_special_break_currencies(ev, out_events)
			ev["combo"] = combo
			ev["score_add"] = p_awarded
			ev["scrap_add"] = p_scrap
			var p_unlocks: Variant = ev.get("group_unlocks", [])
			if p_unlocks is Array:
				for gu: Variant in p_unlocks:
					if gu is Dictionary:
						out_events.append(gu as Dictionary)
		elif et == "turret_frozen" and award_score:
			_award_turret_freeze_essence(ev, out_events)
		elif et == "reaction" and award_score:
			var r_pts: int = int(ev.get("score_add", 400))
			score += r_pts
			high_score = maxi(high_score, score)
			var r_name: String = str(ev.get("reaction", "")).to_upper()
			var sc_mult: float = _get_superconduct_grid_mult() if (r_name == "OVERLOAD" or r_name == "SUPERCONDUCT" or r_name == "ACID_ARC") else 1.0
			ev["scrap_add"] = _award_voxel_scrap(12.0, economy.cached_reaction_scrap_mult * sc_mult, "elemental")
			var base_ess: float = 6.0 if r_name == "SUPERCONDUCT" else (5.0 if (r_name == "OVERLOAD" or r_name == "TOXIC_IGNITION" or r_name == "ACID_ARC" or r_name == "CRYO_BLIGHT" or r_name == "SUPERNOVA" or r_name == "SHATTER_POINT" or r_name == "EVENT_HORIZON" or r_name == "ACID_VORTEX") else 4.0)
			var ess_r: float = economy.add_essence(base_ess, "reactions", 1.0)
			if ess_r > 0.0:
				ev["essence_add"] = ess_r
				out_events.append({
					"type": "currency_gain",
					"currency": "essence",
					"amount": ess_r,
					"pos": ev.get("pos", Vector3.ZERO),
					"source": "reactions",
				})
		elif (et == "explosion" or et == "void_implode") and award_score:
			var e_pts: int = int(ev.get("score_add", 0))
			var e_cnt: int = int(ev.get("destroyed_count", 0))
			if e_pts > 0 or e_cnt > 0:
				stage_voxels_destroyed += maxi(0, e_cnt)
				score += e_pts
				high_score = maxi(high_score, score)
				ev["scrap_add"] = _award_voxel_scrap(float(maxi(4, e_cnt)) * 0.45, 1.0, "elemental")
		out_events.append(ev)


func _update_intercept_prediction(events: Array[Dictionary]) -> void:
	# Strictly return-only: select 1 primary returning ball (preferring PLAYER_RESERVED / nearest to player)
	# and integrate the EXACT same Newtonian ballistic parabola as SweptPhysics!
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
	var z_target: float = clampf(player.state.pos.z - 0.85, pspec.player_min_z + 0.8, pspec.player_max_z - 0.8)
	var cmin: Vector3 = _court_min()
	var cmax: Vector3 = _court_max()

	var best_ball: VoxelTypes.BallState = null
	var best_score: float = INF
	secondary_return_points.clear()

	for b: VoxelTypes.BallState in balls:
		if not b.active or b.vel.z <= 0.5 or b.pos.z >= z_target:
			continue
		var eff_vz: float = b.vel.z * (
			SweptPhysics.FROST_CRYO_BRAKE_MULT if b.element == VoxelTypes.Element.FROST else 1.0
		)
		var est_tti: float = (z_target - b.pos.z) / maxf(0.5, eff_vz)
		var est_x: float = clampf(b.pos.x + b.vel.x * (est_tti * (SweptPhysics.FROST_CRYO_BRAKE_MULT if b.element == VoxelTypes.Element.FROST else 1.0)), cmin.x + b.radius, cmax.x - b.radius)
		var dist_p: float = absf(est_x - player.state.pos.x)
		var prio_score: float = est_tti + dist_p * 0.06 - (2.5 if b.reserved_for_player else 0.0)
		if est_tti >= 0.0 and prio_score < best_score:
			best_score = prio_score
			best_ball = b

	if phase == VoxelTypes.GamePhase.PLAYING and best_ball != null:
		# Record up to 3 subtle secondary landing dots for non-primary returning balls
		for b: VoxelTypes.BallState in balls:
			if secondary_return_points.size() >= 3:
				break
			if not b.active or b == best_ball or b.vel.z <= 0.5 or b.pos.z >= z_target:
				continue
			var s_vz: float = maxf(1.0, b.vel.z)
			var s_tti: float = (z_target - b.pos.z) / s_vz
			var sx: float = clampf(b.pos.x + b.vel.x * s_tti, cmin.x + b.radius, cmax.x - b.radius)
			secondary_return_points.append(Vector3(sx, VoxelTypes.APRON_GROUND_Y + 0.04, z_target))

		var r: float = best_ball.radius
		var cryo_scale: float = SweptPhysics.FROST_CRYO_BRAKE_MULT if best_ball.element == VoxelTypes.Element.FROST else 1.0
		var g: float = maxf(0.0, best_ball.return_gravity)
		var x_lo: float = cmin.x + r
		var x_hi: float = cmax.x - r
		var y_lo: float = VoxelTypes.APRON_GROUND_Y + r
		var y_hi: float = cmax.y - r
		var fc_z: float = pspec.forecourt_z

		var px: float = best_ball.pos.x
		var py: float = best_ball.pos.y
		var pz: float = best_ball.pos.z
		var vx: float = best_ball.vel.x
		var vy: float = best_ball.vel.y
		var vz: float = best_ball.vel.z

		var sim_dt: float = 1.0 / 60.0
		var dt_eff: float = sim_dt * cryo_scale
		var elapsed_t: float = 0.0
		var max_steps: int = 520
		var sim_bounces: int = best_ball.forecourt_bounces
		var recorded_pts := PackedVector3Array()
		recorded_pts.append(best_ball.pos)
		has_first_hop = false

		for _s: int in range(max_steps):
			var prev_x: float = px
			var prev_y: float = py
			var prev_z: float = pz
			vy -= g * dt_eff
			px += vx * dt_eff
			py += vy * dt_eff
			pz += vz * dt_eff
			elapsed_t += sim_dt

			if px < x_lo:
				px = x_lo + (x_lo - px)
				vx = absf(vx)
			elif px > x_hi:
				px = x_hi - (px - x_hi)
				vx = -absf(vx)

			if py > y_hi:
				py = y_hi - (py - y_hi)
				vy = -absf(vy)
			elif py < y_lo:
				py = y_lo
				if pz >= fc_z:
					sim_bounces += 1
					if sim_bounces == 1 and not has_first_hop:
						var hop_gy: float = VoxelTypes.APRON_GROUND_Y
						if pz <= -3.0 and grid.has_method("sample_ground_y"):
							hop_gy = float(grid.call("sample_ground_y", px, pz, 4.0))
						first_hop_pos = Vector3(px, hop_gy, pz)
						has_first_hop = true
					# Match SweptPhysics 1:1 on calibrated 1-hop forecourt bounce!
					g = maxf(1.0, tempo.return_gravity)
					var pop_min_vy: float = sqrt(2.0 * g * maxf(0.45, 2.35 - y_lo))
					var pop_max_vy: float = sqrt(2.0 * g * maxf(0.85, 3.25 - y_lo))
					vy = clampf(absf(vy) * 0.80, pop_min_vy, pop_max_vy)
				else:
					vy = absf(vy)

			if pz >= z_target:
				var dz: float = pz - prev_z
				var frac: float = clampf((z_target - prev_z) / dz, 0.0, 1.0) if dz > 1e-6 else 1.0
				px = lerpf(prev_x, px, frac)
				py = lerpf(prev_y, py, frac)
				pz = z_target
				elapsed_t -= sim_dt * (1.0 - frac)
				recorded_pts.append(Vector3(px, py, pz))
				break
			recorded_pts.append(Vector3(px, py, pz))

		time_to_impact = maxf(0.0, elapsed_t)
		projected_intercept = Vector2(px, py)
		projected_intercept_3d = Vector3(px, py, z_target)

		var g_y: float = VoxelTypes.APRON_GROUND_Y
		if z_target <= -3.0 and grid.has_method("sample_ground_y"):
			g_y = float(grid.call("sample_ground_y", px, z_target, py + 1.5))
		landing_ground_pos = Vector3(px, g_y, z_target)

		var n_rec: int = recorded_pts.size()
		return_arc_points.resize(RETURN_ARC_SAMPLES)
		if n_rec <= 1:
			for k: int in range(RETURN_ARC_SAMPLES):
				return_arc_points[k] = projected_intercept_3d
		else:
			var inv_arc: float = float(n_rec - 1) / float(RETURN_ARC_SAMPLES - 1)
			for k: int in range(RETURN_ARC_SAMPLES):
				var fidx: float = float(k) * inv_arc
				var i0: int = mini(n_rec - 1, int(floor(fidx)))
				var i1: int = mini(n_rec - 1, i0 + 1)
				return_arc_points[k] = recorded_pts[i0].lerp(recorded_pts[i1], fidx - float(i0))

		var sweet_cue_win: float = maxf(SWEET_IMMINENT_THRESHOLD, tempo.sweet_spot_window * 2.0)
		sweet_spot_imminent = (time_to_impact >= 0.0 and time_to_impact <= sweet_cue_win)
		if not _tti_cue_fired and time_to_impact <= maxf(TTI_CUE_THRESHOLD, sweet_cue_win + 0.04):
			_tti_cue_fired = true
			events.append({
				"type": "tti_cue",
				"tti": time_to_impact,
				"pos": projected_intercept_3d,
			})
	else:
		time_to_impact = -1.0
		sweet_spot_imminent = false
		has_first_hop = false
		if not return_arc_points.is_empty():
			return_arc_points.clear()
		var any_returning: bool = false
		for b: VoxelTypes.BallState in balls:
			if b.active and b.vel.z > 0.5:
				any_returning = true
				break
		if not any_returning:
			_tti_cue_fired = false


func _check_stage_clear(events: Array[Dictionary]) -> void:
	var cleared_by_cores: bool = (grid.total_cores > 0 and grid.remaining_cores <= 0)
	var cleared_all: bool = (grid.remaining_destructible <= 0)
	if not (cleared_by_cores or cleared_all):
		return

	if not _final_core_shatter_emitted and cleared_by_cores:
		_final_core_shatter_emitted = true
		events.append({
			"type": "final_core_shatter",
			"pos": grid.last_blast_world,
			"is_farm_repeat": is_farm_repeat,
		})

	var crumbled: Array[Dictionary] = grid.crumble_all_remaining()
	stage_voxels_destroyed += crumbled.size()
	var clear_pts: int = STAGE_CLEAR_BONUS + crumbled.size() * CRUMBLE_VOXEL_BONUS
	score += clear_pts
	high_score = maxi(high_score, score)
	var before_u: Dictionary = _capture_unlock_snapshot()
	var has_turbo_adv: bool = economy.has_turbo_advance()
	var clear_base_scrap: float = (40.0 * float(stage_number) + float(crumbled.size()) * 0.12) * (1.15 if has_turbo_adv else 1.0)
	var clear_scrap: float = _award_voxel_scrap(clear_base_scrap, 1.5, "manual")
	var contract_settle: Dictionary = contracts.settle_on_stage_clear(clear_scrap)
	var contract_bonus_scrap: float = 0.0
	if bool(contract_settle.get("settled", false)):
		contract_bonus_scrap = float(contract_settle.get("bonus_scrap", 0.0))
		if contract_bonus_scrap > 0.0:
			economy.add_contract_bonus_scrap(contract_bonus_scrap)
	var clear_res: Dictionary = economy.record_stage_clear(stage_number, plot_tier)
	var shards_awarded: int = int(clear_res.get("shards_gained", 0))
	var relics_awarded: int = int(clear_res.get("relics_gained", 0))
	var is_first_clear: bool = bool(clear_res.get("is_first_clear", false))
	var rec_res: Dictionary = economy.record_stage_personal_best(stage_index, stage_elapsed_sec)
	var is_new_record: bool = bool(rec_res.get("is_new_record", false))
	var best_sec: float = float(rec_res.get("best_sec", stage_elapsed_sec))
	_evaluate_cosmetic_trail_unlocks(events)

	for b: VoxelTypes.BallState in balls:
		b.active = false
		b.prev_pos = b.pos
	_clear_orbs_and_hazards()
	golden_pinata.active = false
	active_ball_count = 0
	time_to_impact = -1.0
	sweet_spot_imminent = false
	has_first_hop = false
	return_arc_points.clear()
	secondary_return_points.clear()

	events.append({
		"type": "stage_clear",
		"stage_index": stage_index,
		"stage_number": stage_number,
		"plot_tier": plot_tier,
		"score": score,
		"scrap_add": clear_scrap,
		"shards_add": shards_awarded,
		"relics_add": relics_awarded,
		"is_first_clear": is_first_clear,
		"clear_sec": stage_elapsed_sec,
		"voxels_destroyed": stage_voxels_destroyed,
		"max_collapse": stage_max_collapse,
		"best_combo": stage_best_combo,
		"is_new_record": is_new_record,
		"best_sec": best_sec,
		"is_farm_repeat": is_farm_repeat,
		"contract_bonus": contract_bonus_scrap,
		"crumbled": crumbled,
	})
	if is_new_record:
		events.append({
			"type": "stage_new_record",
			"stage_index": stage_index,
			"stage_number": stage_number,
			"best_sec": best_sec,
			"prev_best_sec": float(rec_res.get("prev_best_sec", 0.0)),
		})
	var pop_base: Vector3 = player.state.pos + Vector3(0.0, 2.5, -3.5)
	if shards_awarded > 0:
		events.append({
			"type": "currency_gain",
			"currency": "shards",
			"amount": float(shards_awarded),
			"pos": pop_base,
			"source": "first_clear" if is_first_clear else "stage_clear",
			"first_clear": is_first_clear,
		})
	if relics_awarded > 0:
		events.append({
			"type": "currency_gain",
			"currency": "relics",
			"amount": float(relics_awarded),
			"pos": pop_base + Vector3(0.0, 0.8, 0.0),
			"source": "first_clear" if bool(clear_res.get("is_first_post_asc_clear", false)) else "stage_clear",
			"first_clear": bool(clear_res.get("is_first_post_asc_clear", false)),
		})
	if bool(contract_settle.get("settled", false)):
		var settled_cid: String = str(contract_settle.get("contract_id", ""))
		var cdef: Dictionary = ContractStateScript.CONTRACT_DEFS.get(settled_cid, {})
		events.append({
			"type": "contract_settled",
			"contract_id": settled_cid,
			"title": str(cdef.get("title", "Contract")),
			"bonus_scrap": contract_bonus_scrap,
			"attempt_id": str(contract_settle.get("attempt_id", "")),
		})
		if contract_bonus_scrap > 0.0:
			events.append({
				"type": "currency_gain",
				"currency": "scrap",
				"amount": contract_bonus_scrap,
				"pos": pop_base + Vector3(0.0, 1.35, 0.0),
				"source": "contracts",
			})
	_append_unlock_events(before_u, clear_res.get("unlocked_events", []), events)

	# Seamless Auto-Advance / Expanding Plot Avalanche (Turbo Stage Advance cuts delay by 60%)
	if economy.auto_advance_enabled:
		phase = VoxelTypes.GamePhase.EXPANDING
		_clear_avalanche_timer = CLEAR_AVALANCHE_DURATION * (0.40 if has_turbo_adv else 1.0)
	else:
		phase = VoxelTypes.GamePhase.STAGE_CLEAR


func get_ball_recycle_delay() -> float:
	if economy == null:
		return BalanceConfigScript.RECYCLE_COOLDOWN_BASE_SEC
	return clampf(
		BalanceConfigScript.RECYCLE_COOLDOWN_BASE_SEC / maxf(1.0, economy.get_recycle_speed_mult()),
		BalanceConfigScript.RECYCLE_COOLDOWN_MIN_SEC,
		BalanceConfigScript.RECYCLE_COOLDOWN_BASE_SEC
	)


func get_collapse_scrap_mult() -> float:
	if economy == null:
		return BalanceConfigScript.COLLAPSE_SCRAP_MULT_BASE
	return economy.get_avalanche_bonus_mult()


func get_structural_integrity() -> float:
	if grid == null:
		return 0.0
	return grid.get_structural_integrity()


func get_remaining_building_voxels() -> int:
	if grid == null:
		return 0
	return grid.building_voxels_remaining if grid.building_voxels_initial > 0 else grid.remaining_destructible


func _get_effective_crater_mult() -> float:
	if economy == null:
		return 1.0
	return maxf(1.0, economy.cached_crater_mult * economy.cached_frenzy_crater_mult)


func _get_superconduct_grid_mult() -> float:
	if economy == null:
		return 1.0
	return economy.get_superconduct_grid_mult()


func _evaluate_cosmetic_trail_unlocks(out_events: Array[Dictionary]) -> void:
	if economy == null:
		return
	var newly_unlocked: Array[String] = []
	if economy.highest_stage_cleared >= 1 and economy.unlock_cosmetic_trail("neon_plasma"):
		newly_unlocked.append("neon_plasma")
	if economy.total_ascensions >= 1 and economy.unlock_cosmetic_trail("gold_bullion"):
		newly_unlocked.append("gold_bullion")
	if contracts != null and contracts.lifetime_completed >= 5 and economy.unlock_cosmetic_trail("prismatic"):
		newly_unlocked.append("prismatic")
	if (economy.relics >= 1 or (economy.total_ascensions >= 1 and economy.highest_post_asc_stage >= 4)) and economy.unlock_cosmetic_trail("void_starlight"):
		newly_unlocked.append("void_starlight")
	for tid: String in newly_unlocked:
		out_events.append({
			"type": "cosmetic_trail_unlocked",
			"trail_id": tid,
		})


func build_offline_earnings_breakdown(
	elapsed_sec: float,
	capped_sec: float,
	total_scrap: float
) -> Dictionary:
	var foreman_lv: int = economy.get_level("exp_offline_foreman") if economy != null else 0
	var cap_hours: float = BalanceConfigScript.offline_cap_hours(foreman_lv)
	var clean_total: float = maxf(0.0, total_scrap)
	var idle_crew_sps: float = economy.get_idle_crew_scrap_per_sec(material_tier) if economy != null else 0.0
	var w_crew: float = 0.0
	var w_cannon: float = 0.0
	var w_drone: float = 0.0
	if economy != null:
		var twin_mult: float = maxf(1.0, economy.get_twin_cannons_mult())
		var n_units: int = mini(economy.unit_counts.size(), BalanceConfigScript.CREW_BASE_SPS.size())
		for uid: int in range(n_units):
			var cnt: int = economy.unit_counts[uid]
			if cnt <= 0:
				continue
			var unit_sps: float = float(cnt) * BalanceConfigScript.CREW_BASE_SPS[uid] * float(EconomyStateScript.milestone_info(cnt)["mult"])
			if uid == VoxelTypes.CrewUnitId.PITCHING_CANNON:
				w_cannon += unit_sps * twin_mult
			elif uid == VoxelTypes.CrewUnitId.MAGNET_DRONE:
				w_drone += unit_sps
			else:
				w_crew += unit_sps
	var w_sum: float = w_crew + w_cannon + w_drone
	var crew_scrap: float = 0.0
	var cannon_scrap: float = 0.0
	var drone_scrap: float = 0.0
	if w_sum > 0.0 and clean_total > 0.0:
		crew_scrap = floor(clean_total * (w_crew / w_sum))
		cannon_scrap = floor(clean_total * (w_cannon / w_sum))
		drone_scrap = maxf(0.0, clean_total - crew_scrap - cannon_scrap)
	elif clean_total > 0.0:
		crew_scrap = clean_total
	return {
		"elapsed_sec": maxf(0.0, elapsed_sec),
		"capped_sec": maxf(0.0, capped_sec),
		"cap_hours": cap_hours,
		"idle_crew_sps": idle_crew_sps,
		"crew_scrap": crew_scrap,
		"cannon_scrap": cannon_scrap,
		"drone_scrap": drone_scrap,
		"total_scrap": clean_total,
	}


# --- Milestone 3: Echo Clone, Element Selector, Strict Combo & Demolition Contracts ---

func request_echo_clone() -> bool:
	return deploy_echo_clone()


func deploy_echo_clone(world_pos: Vector3 = Vector3.INF) -> bool:
	if economy == null:
		return false
	if phase != VoxelTypes.GamePhase.PLAYING and phase != VoxelTypes.GamePhase.SERVE and phase != VoxelTypes.GamePhase.EXPANDING:
		return false
	var ep: Dictionary = economy.get_echo_clone_params()
	if not bool(ep.get("unlocked", false)):
		return false
	if echo_clone_cooldown > 0.0:
		return false

	var max_c: int = mini(3, maxi(1, int(ep.get("max_clones", 1))))
	var dur: float = maxf(1.0, float(ep.get("duration", 4.5)))
	var cd: float = maxf(0.5, float(ep.get("cooldown", 7.5)))
	var pwr: float = maxf(0.5, float(ep.get("power_mult", 0.85)))

	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
	var base_p: Vector3 = world_pos if world_pos.is_finite() else player.state.pos
	var spawn_p := Vector3(
		clampf(base_p.x, pspec.player_min_x, pspec.player_max_x),
		VoxelTypes.APRON_GROUND_Y,
		clampf(base_p.z, pspec.player_min_z, pspec.player_max_z)
	)

	var slot_idx: int = -1
	var lowest_ttl: float = INF
	for i: int in range(max_c):
		var c: Dictionary = _echo_clones[i]
		if not bool(c["active"]):
			slot_idx = i
			break
		if float(c["ttl"]) < lowest_ttl:
			lowest_ttl = float(c["ttl"])
			slot_idx = i
	if slot_idx < 0:
		slot_idx = 0

	var target_c: Dictionary = _echo_clones[slot_idx]
	target_c["active"] = true
	target_c["pos"] = spawn_p
	target_c["aim_yaw"] = player.state.aim_yaw
	target_c["ttl"] = dur
	target_c["max_ttl"] = dur
	target_c["swing_timer"] = 0.0
	target_c["power_mult"] = pwr

	echo_clone_cooldown = cd
	active_echo_clone_count = _count_active_echo_clones()
	_pending_events.append({
		"type": "echo_clone_deployed",
		"clone_id": slot_idx,
		"pos": spawn_p,
		"duration": dur,
		"active_count": active_echo_clone_count,
	})
	return true


func get_echo_clone_state() -> Dictionary:
	var ep: Dictionary = economy.get_echo_clone_params() if economy != null else BalanceConfigScript.get_echo_clone_rank(0)
	var clones_out: Array[Dictionary] = []
	for c: Dictionary in _echo_clones:
		clones_out.append({
			"id": int(c["id"]),
			"active": bool(c["active"]),
			"pos": c["pos"],
			"aim_yaw": float(c["aim_yaw"]),
			"ttl": float(c["ttl"]),
			"max_ttl": float(c["max_ttl"]),
			"swing_timer": float(c["swing_timer"]),
		})
	return {
		"unlocked": bool(ep.get("unlocked", false)),
		"rank": int(ep.get("rank", 0)),
		"max_clones": int(ep.get("max_clones", 0)),
		"active_count": active_echo_clone_count,
		"cooldown": echo_clone_cooldown,
		"max_cooldown": float(ep.get("cooldown", 7.5)),
		"clones": clones_out,
	}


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


func _init_echo_clone_pool() -> void:
	_echo_clones.clear()
	for i: int in range(3):
		_echo_clones.append({
			"id": i,
			"active": false,
			"pos": Vector3.ZERO,
			"aim_yaw": 0.0,
			"ttl": 0.0,
			"max_ttl": 4.5,
			"swing_timer": 0.0,
			"power_mult": 0.85,
		})
	active_echo_clone_count = 0
	echo_clone_cooldown = 0.0


func _clear_echo_clones() -> void:
	for c: Dictionary in _echo_clones:
		c["active"] = false
		c["ttl"] = 0.0
		c["swing_timer"] = 0.0
	active_echo_clone_count = 0
	echo_clone_cooldown = 0.0


func _count_active_echo_clones() -> int:
	var n: int = 0
	for c: Dictionary in _echo_clones:
		if bool(c["active"]):
			n += 1
	return n


func _step_echo_clones(
	dt: float,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	if echo_clone_cooldown > 0.0:
		echo_clone_cooldown = maxf(0.0, echo_clone_cooldown - dt)
	var live_cnt: int = 0
	var cmin_z: float = _court_min().z
	for c: Dictionary in _echo_clones:
		if not bool(c["active"]):
			continue
		var rem_ttl: float = float(c["ttl"]) - dt
		if rem_ttl <= 0.0:
			c["active"] = false
			c["ttl"] = 0.0
			c["swing_timer"] = 0.0
			continue
		c["ttl"] = rem_ttl
		live_cnt += 1
		var sw_t: float = maxf(0.0, float(c["swing_timer"]) - dt)
		c["swing_timer"] = sw_t
		if sw_t > 0.0:
			continue

		var cpos: Vector3 = c["pos"]
		for b: VoxelTypes.BallState in balls:
			if not b.active or b.vel.z <= 0.5:
				continue
			var dx: float = b.pos.x - cpos.x
			var dz: float = b.pos.z - (cpos.z - 0.55)
			var dy: float = absf(b.pos.y - (cpos.y + 1.2))
			if dx * dx + dz * dz <= 2.4 * 2.4 and dy <= 2.5:
				var aim_t: Vector3 = core_positions[int(c["id"]) % core_positions.size()] if not core_positions.is_empty() else Vector3(cpos.x * 0.4, 5.0, cmin_z + 10.0)
				var dir: Vector3 = (aim_t - b.pos).normalized()
				if dir.z > -0.35:
					dir = Vector3(dir.x, dir.y, -0.55).normalized()
				var out_spd: float = minf(tempo.outbound_max_speed, tempo.outbound_base_speed * 1.08)
				b.worker_shot = false
				b.last_hit_source = "clone"
				b.missed_by_player = false
				b.flyby_cooldown = 0.0
				b.impact_tier = 0
				b.reserved_for_player = false
				b.forecourt_bounces = 0
				b.split_gen = 0
				b.return_gravity = tempo.return_gravity
				b.dmg_mult = maxf(1.0, economy.cached_ball_dmg * float(c["power_mult"]))
				b.speed = out_spd
				b.vel = SweptPhysics.enforce_speed_and_min_vz(dir * out_spd, out_spd)
				b.pos.z = minf(b.pos.z, cpos.z - 0.65)
				c["swing_timer"] = 0.24
				c["aim_yaw"] = clampf(atan2(-dir.x, -dir.z), -0.75, 0.75)
				out_events.append({
					"type": "echo_clone_swing",
					"clone_id": int(c["id"]),
					"pos": b.pos,
					"dir": dir,
					"ball_id": b.id,
				})
				break
	active_echo_clone_count = live_cnt


func _break_player_combo(out_events: Array[Dictionary]) -> void:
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


func _step_lightning_flyby_hazards(out_events: Array[Dictionary]) -> void:
	var rad_sq: float = BalanceConfigScript.LIGHTNING_FLYBY_RADIUS * BalanceConfigScript.LIGHTNING_FLYBY_RADIUS
	for b: VoxelTypes.BallState in balls:
		if not b.active or b.element != BalanceConfigScript.ELEM_LIGHTNING:
			continue
		for h: VoxelTypes.HazardOrbState in hazards:
			if not h.active or h.parried:
				continue
			if b.pos.distance_squared_to(h.pos) <= rad_sq:
				h.active = false
				out_events.append({
					"type": "lightning_flyby",
					"from": b.pos,
					"to": h.pos,
					"cell": grid.world_to_cell(h.pos),
					"ball_id": b.id,
					"intensity": 1.25,
					"hazard_zapped": true,
				})
				out_events.append({
					"type": "hazard_impact",
					"pos": h.pos,
					"parried": false,
				})


func _begin_stage_contracts(target_events: Variant = null) -> void:
	if contracts == null or economy == null:
		return
	contracts.configure_flags(economy.contracts_enabled, economy.hide_contract_offers)
	var s_seed: int = stage_meta.seed if stage_meta != null else (1001 + stage_number)
	var ctx: Dictionary = {
		"has_live_turret": grid.get_turret_cells().size() > 0,
		"turret_fired_seen": _turret_fired_seen,
		"has_parry": true,
		"fire_unlocked": true,
		"frost_unlocked": true,
		"called_shot_target": grid.get_called_shot_target(),
	}
	contracts.begin_stage_attempt(stage_number - 1, s_seed, ctx)
	if contracts.status == ContractStateScript.STATUS_OFFERED:
		var ev: Dictionary = {
			"type": "contract_offered",
			"offers": contracts.offers.duplicate(true),
		}
		if target_events is Array:
			(target_events as Array).append(ev)
		else:
			_pending_events.append(ev)


func _observe_tick_contracts(events: Array[Dictionary]) -> void:
	if contracts == null or contracts.status != ContractStateScript.STATUS_ACCEPTED:
		return
	var n_ev: int = events.size()
	for i: int in range(n_ev):
		var res: Dictionary = contracts.observe_event(events[i])
		if bool(res.get("changed", false)):
			var done_now: bool = bool(res.get("completed", false))
			events.append({
				"type": "contract_completed" if done_now else "contract_progress",
				"contract_id": str(res.get("contract_id", "")),
				"progress": int(res.get("progress", 0)),
				"goal": int(res.get("goal", 1)),
				"completed": done_now,
			})
			if done_now:
				break


func _apply_plot_tier_to_grid(tier_idx: int) -> void:
	var clamped: int = clampi(tier_idx, 0, 3)
	if grid != null and grid.has_method("set_plot_tier"):
		grid.call("set_plot_tier", clamped)
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(clamped)
	if player != null and player.has_method("set_infield_bounds"):
		player.call("set_infield_bounds", pspec.player_min_x, pspec.player_max_x, pspec.player_min_z, pspec.player_max_z)


func _build_incremental_stage_safe(s_idx: int, p_tier: int, m_tier: int) -> VoxelTypes.StageMetadata:
	var sb_script: Script = load("res://scripts/levels/stage_builder.gd") as Script
	if sb_script != null:
		for m: Dictionary in sb_script.get_script_method_list():
			if str(m.get("name", "")) == "build_incremental_stage":
				var res: Variant = sb_script.call("build_incremental_stage", s_idx, p_tier, m_tier, grid)
				if res is VoxelTypes.StageMetadata:
					return res as VoxelTypes.StageMetadata
				break
	var fallback_idx: int = s_idx % maxi(1, StageBuilder.get_stage_count())
	StageBuilder.build_stage(fallback_idx, grid)
	return _fetch_stage_metadata(fallback_idx)


func _recommended_plot_tier(s_idx: int) -> int:
	if s_idx <= 1:
		return 0
	if s_idx <= 3:
		return 1
	if s_idx <= 5:
		return 2
	return 3


func _clamp_player_to_plot() -> void:
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(plot_tier)
	player.state.pos.x = clampf(player.state.pos.x, pspec.player_min_x, pspec.player_max_x)
	player.state.pos.z = clampf(player.state.pos.z, pspec.player_min_z, pspec.player_max_z)


func _court_min() -> Vector3:
	if grid != null and "court_min" in grid:
		return grid.court_min
	return VoxelTypes.COURT_MIN


func _court_max() -> Vector3:
	if grid != null and "court_max" in grid:
		return grid.court_max
	return VoxelTypes.COURT_MAX


func _count_active_balls() -> int:
	var n: int = 0
	for b: VoxelTypes.BallState in balls:
		if b.active:
			n += 1
	return n


func _get_ball_by_id(bid: int) -> VoxelTypes.BallState:
	if bid >= 0 and bid < balls.size():
		return balls[bid]
	return balls[0] if not balls.is_empty() else null


func _flat_idx_to_cell(flat_idx: int) -> Vector3i:
	var w: int = grid.width
	var slice: int = w * grid.height
	var z: int = flat_idx / slice
	var rem: int = flat_idx - z * slice
	var y: int = rem / w
	var x: int = rem - y * w
	return Vector3i(x, y, z)


static func _fetch_stage_metadata(idx: int) -> VoxelTypes.StageMetadata:
	var sb_script: Script = load("res://scripts/levels/stage_builder.gd") as Script
	if sb_script != null:
		for m: Dictionary in sb_script.get_script_method_list():
			if str(m.get("name", "")) == "get_stage_metadata":
				var res: Variant = sb_script.call("get_stage_metadata", idx)
				if res is VoxelTypes.StageMetadata:
					return res as VoxelTypes.StageMetadata
				break
	return VoxelTypes.StageMetadata.new(StageBuilder.get_stage_name(idx), "", idx % 5, 4, 1001 + idx)


static func _fold_between(val: float, lo: float, hi: float) -> float:
	var span: float = hi - lo
	if span <= 1e-4:
		return lo
	var rel: float = fposmod(val - lo, 2.0 * span)
	if rel > span:
		return hi - (rel - span)
	return lo + rel
