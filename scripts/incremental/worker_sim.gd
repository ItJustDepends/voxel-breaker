class_name WorkerSim
extends RefCounted

## Deterministic 120 Hz Hired Demolition Crew & Mid-Corridor Split-Gate Simulation.
## Batting helpers patrol the back-line catcher zone strictly behind the player's
## forecourt batting zone so they only catch/return balls that slip past the player.

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const SalvageSystemScript := preload("res://scripts/sim/salvage_system.gd")

const PLAYER_RESERVE_RADIUS: float = 3.5
const PLAYER_RESERVE_CONE_COS: float = 0.9271838545667874 # cos(deg_to_rad(22.0))
const PLAYER_RESERVE_CONE_DIST: float = 7.5
const PLAYER_REPULSION_RADIUS: float = 3.5
const DIVE_SAVE_Z_OFFSET: float = 1.2

const ROOKIE_RUN_SPEED: float = 9.5
const PRO_RUN_SPEED: float = 13.0
const BATTER_SWING_REACH_XZ: float = 2.35
const BATTER_SWING_REACH_Y: float = 2.45
const BATTER_SWING_COOLDOWN: float = 0.28

const SLOT_BATTER_START: int = 0
const SLOT_BATTER_COUNT: int = VoxelTypes.MAX_CREW_VISUAL # 8
const SLOT_CANNON_START: int = 8
const SLOT_CANNON_COUNT: int = VoxelTypes.MAX_CANNONS_VISUAL # 2
const SLOT_DRONE_START: int = 10
const SLOT_DRONE_COUNT: int = VoxelTypes.MAX_DRONES_VISUAL # 2
const SLOT_PYRO: int = 12
const SLOT_CRYO: int = 13
const SLOT_TESLA: int = 14
const SLOT_SAPPER: int = 15
const SLOT_ORBITAL: int = 16
const TOTAL_CREW_SLOTS: int = 17
const LOANER_TRIGGER_SEC: float = 18.0
const LOANER_TRIGGER_SWINGS: int = 3
const LOANER_DURATION_SEC: float = 75.0
const LOANER_FIRE_INTERVAL: float = 4.2

var crew: Array[VoxelTypes.CrewMemberState] = []
var split_gates: Array[VoxelTypes.SplitGateState] = []
var salvage: SalvageSystemScript = SalvageSystemScript.new()
var loaner_active: bool = false
var loaner_timer: float = 0.0
var loaner_deployed_ever: bool = false
var loaner_shots_fired: int = 0
var loaner_stage_elapsed: float = 0.0
var loaner_player_swings: int = 0
var _loaner_fire_cd: float = 0.0

var _court_min: Vector3 = VoxelTypes.COURT_MIN
var _court_max: Vector3 = VoxelTypes.COURT_MAX
var _infield_min_x: float = VoxelTypes.PLAYER_MIN_X
var _infield_max_x: float = VoxelTypes.PLAYER_MAX_X
var _infield_min_z: float = VoxelTypes.PLAYER_MIN_Z
var _infield_max_z: float = VoxelTypes.PLAYER_MAX_Z
var _backline_min_z: float = VoxelTypes.PLAYER_MAX_Z + BalanceConfigScript.BACKLINE_HELPER_Z_OFFSET
var _backline_max_z: float = VoxelTypes.COURT_MAX.z - 0.85

var _cannon_timers: PackedFloat32Array = PackedFloat32Array([0.0, 0.35])
var _idle_crew_scrap_timer: float = 0.0
var _pyro_timer: float = 0.0
var _cryo_timer: float = 0.0
var _tesla_timer: float = 0.0
var _sapper_timer: float = 0.0
var _orbital_cooldown: float = 18.0
var _orbital_max_cd: float = 22.0
var _storm_spawn_timer: float = 0.0
var _time: float = 0.0
var _rng_state: int = 133791


func _init() -> void:
	crew.clear()
	for i: int in range(TOTAL_CREW_SLOTS):
		var m := VoxelTypes.CrewMemberState.new()
		m.slot_idx = i
		m.active = false
		crew.append(m)

	split_gates.clear()
	for g_idx: int in range(VoxelTypes.MAX_SPLIT_GATES):
		var g := VoxelTypes.SplitGateState.new()
		g.id = g_idx
		g.active = false
		g.half_extents = Vector3(2.2, 2.0, 0.45)
		g.mult = 2
		split_gates.append(g)


func reset_timers() -> void:
	_cannon_timers[0] = 0.15
	_cannon_timers[1] = 0.50
	_idle_crew_scrap_timer = 0.0
	_pyro_timer = 1.5
	_cryo_timer = 1.0
	_tesla_timer = 1.8
	_sapper_timer = 2.0
	_orbital_cooldown = 16.0
	_storm_spawn_timer = 0.0
	_loaner_fire_cd = 0.25
	salvage.reset_stage()


func reset_loaner() -> void:
	loaner_active = false
	loaner_timer = 0.0
	loaner_deployed_ever = false
	loaner_shots_fired = 0
	loaner_stage_elapsed = 0.0
	loaner_player_swings = 0
	_loaner_fire_cd = 0.25


func record_player_swing() -> void:
	loaner_player_swings += 1


func is_loaner_active() -> bool:
	return loaner_active and loaner_timer > 0.0


func get_loaner_snapshot() -> Dictionary:
	return {
		"active": is_loaner_active(),
		"remaining": maxf(0.0, loaner_timer),
		"shots_fired": loaner_shots_fired,
		"deployed": loaner_deployed_ever,
	}


func shave_orbital_cooldown(seconds: float) -> void:
	if seconds > 0.0:
		_orbital_cooldown = maxf(0.0, _orbital_cooldown - seconds)


func get_orbital_progress() -> float:
	if _orbital_max_cd <= 0.01:
		return 1.0
	return clampf(1.0 - _orbital_cooldown / _orbital_max_cd, 0.0, 1.0)


func sync_from_economy(econ: Variant, court_min: Vector3, court_max: Vector3) -> void:
	_court_min = court_min
	_court_max = court_max
	var half_w: float = maxf(5.5, (court_max.x - court_min.x) * 0.5)
	_infield_min_x = maxf(court_min.x + 0.9, -half_w + 0.9)
	_infield_max_x = minf(court_max.x - 0.9, half_w - 0.9)
	_infield_min_z = maxf(-13.0, court_min.z + 9.0)
	_infield_max_z = clampf(court_max.z - 3.5, 6.5, 8.0)
	_backline_min_z = minf(court_max.z - 1.2, _infield_max_z + BalanceConfigScript.BACKLINE_HELPER_Z_OFFSET)
	_backline_max_z = maxf(_backline_min_z + 0.35, court_max.z - 0.75)

	if econ == null:
		return

	var counts: PackedInt32Array = econ.unit_counts
	if counts.size() < 10:
		return

	var n_rookie: int = maxi(0, counts[VoxelTypes.CrewUnitId.ROOKIE_BATTER])
	var n_cannon: int = maxi(0, counts[VoxelTypes.CrewUnitId.PITCHING_CANNON])
	var n_drone: int = maxi(0, counts[VoxelTypes.CrewUnitId.MAGNET_DRONE])
	var n_pro: int = maxi(0, counts[VoxelTypes.CrewUnitId.PRO_SLUGGER])
	var n_pyro: int = maxi(0, counts[VoxelTypes.CrewUnitId.PYRO_PITCHER])
	var n_cryo: int = maxi(0, counts[VoxelTypes.CrewUnitId.CRYO_GUNNER])
	var n_tesla: int = maxi(0, counts[VoxelTypes.CrewUnitId.TESLA_COIL])
	var n_sapper: int = maxi(0, counts[VoxelTypes.CrewUnitId.DEMO_SAPPER])
	var n_gates: int = maxi(0, counts[VoxelTypes.CrewUnitId.SPLIT_PROJECTOR])
	var n_orbital: int = maxi(0, counts[VoxelTypes.CrewUnitId.ORBITAL_BEAM])

	# 1. Moving AI Batters (max 8 physical bodies: Pro Sluggers + Rookie Batters)
	var total_batters: int = n_rookie + n_pro
	var vis_batters: int = mini(SLOT_BATTER_COUNT, total_batters)
	var vis_pro: int = mini(n_pro, mini(4, vis_batters) if n_rookie > 0 else vis_batters)
	var vis_rookie: int = mini(n_rookie, vis_batters - vis_pro)

	var lane_span: float = (_infield_max_x - _infield_min_x) * 0.86
	for i: int in range(SLOT_BATTER_COUNT):
		var m: VoxelTypes.CrewMemberState = crew[SLOT_BATTER_START + i]
		if i < vis_pro:
			var was_active: bool = m.active
			m.active = true
			m.unit_type = VoxelTypes.CrewUnitId.PRO_SLUGGER
			var stack: int = maxi(1, int(ceil(float(n_pro) / float(maxi(1, vis_pro)))))
			m.stack_count = stack
			m.rank_tier = _stack_to_rank(stack)
			m.lane_x = _compute_lane_x(i, vis_batters, lane_span)
			if not was_active:
				m.pos = Vector3(m.lane_x, VoxelTypes.APRON_GROUND_Y, _backline_min_z)
				m.prev_pos = m.pos
				m.vel = Vector3.ZERO
			elif m.pos.z < _backline_min_z:
				m.pos.z = _backline_min_z
				m.prev_pos = m.pos
		elif i < vis_pro + vis_rookie:
			var r_idx: int = i - vis_pro
			var was_active: bool = m.active
			m.active = true
			m.unit_type = VoxelTypes.CrewUnitId.ROOKIE_BATTER
			var stack: int = maxi(1, int(ceil(float(n_rookie) / float(maxi(1, vis_rookie)))))
			m.stack_count = stack
			m.rank_tier = _stack_to_rank(stack)
			m.lane_x = _compute_lane_x(i, vis_batters, lane_span)
			if not was_active:
				var init_z: float = minf(_backline_max_z, _backline_min_z + float(r_idx % 2) * 0.45)
				m.pos = Vector3(m.lane_x, VoxelTypes.APRON_GROUND_Y, init_z)
				m.prev_pos = m.pos
				m.vel = Vector3.ZERO
			elif m.pos.z < _backline_min_z:
				m.pos.z = _backline_min_z
				m.prev_pos = m.pos
		else:
			m.active = false
			m.stack_count = 0

	# 2. Sideline Pitching Cannons (max 2 physical cannons on left & right infield flanks)
	var total_perm_crew: int = n_rookie + n_cannon + n_drone + n_pro + n_pyro + n_cryo + n_tesla + n_sapper + n_gates + n_orbital
	if total_perm_crew > 0 and loaner_active:
		loaner_active = false
		loaner_timer = 0.0
	var vis_cannons: int = mini(SLOT_CANNON_COUNT, n_cannon)
	for c_i: int in range(SLOT_CANNON_COUNT):
		var mc: VoxelTypes.CrewMemberState = crew[SLOT_CANNON_START + c_i]
		if c_i < vis_cannons:
			mc.active = true
			mc.unit_type = VoxelTypes.CrewUnitId.PITCHING_CANNON
			var c_side: float = -1.0 if c_i == 0 else 1.0
			var c_stack: int = maxi(1, int(ceil(float(n_cannon) / float(vis_cannons))))
			mc.stack_count = c_stack
			mc.rank_tier = _stack_to_rank(c_stack)
			mc.pos = Vector3(c_side * (_infield_max_x - 0.45), VoxelTypes.APRON_GROUND_Y, clampf(1.8, _infield_min_z + 2.0, _infield_max_z - 0.8))
			mc.prev_pos = mc.pos
			mc.aim_yaw = -c_side * 0.18
		elif c_i == 0 and loaner_active:
			mc.active = true
			mc.unit_type = VoxelTypes.CrewUnitId.PITCHING_CANNON
			mc.stack_count = 1
			mc.rank_tier = 0
			mc.pos = Vector3(-(_infield_max_x - 0.45), VoxelTypes.APRON_GROUND_Y, clampf(1.8, _infield_min_z + 2.0, _infield_max_z - 0.8))
			mc.prev_pos = mc.pos
			mc.aim_yaw = 0.18
		else:
			mc.active = false
			mc.stack_count = 0

	# 3. Hovering Scrap Magnet Drones (max 2)
	var vis_drones: int = mini(SLOT_DRONE_COUNT, n_drone)
	for d_i: int in range(SLOT_DRONE_COUNT):
		var md: VoxelTypes.CrewMemberState = crew[SLOT_DRONE_START + d_i]
		if d_i < vis_drones:
			var was_a: bool = md.active
			md.active = true
			md.unit_type = VoxelTypes.CrewUnitId.MAGNET_DRONE
			var d_stack: int = maxi(1, int(ceil(float(n_drone) / float(vis_drones))))
			md.stack_count = d_stack
			md.rank_tier = _stack_to_rank(d_stack)
			if not was_a:
				md.pos = Vector3((-3.5 if d_i == 0 else 3.5), 4.6, -5.0)
				md.prev_pos = md.pos
		else:
			md.active = false
			md.stack_count = 0

	# 4. Back-Line Elemental Specialists, Demolition Sapper & Orbital Spire
	_sync_static_specialist(crew[SLOT_PYRO], VoxelTypes.CrewUnitId.PYRO_PITCHER, n_pyro,
		Vector3(_infield_min_x + 0.55, VoxelTypes.APRON_GROUND_Y, _backline_min_z), VoxelTypes.Element.FIRE)
	_sync_static_specialist(crew[SLOT_CRYO], VoxelTypes.CrewUnitId.CRYO_GUNNER, n_cryo,
		Vector3(_infield_max_x - 0.55, VoxelTypes.APRON_GROUND_Y, _backline_min_z), VoxelTypes.Element.FROST)
	_sync_static_specialist(crew[SLOT_TESLA], VoxelTypes.CrewUnitId.TESLA_COIL, n_tesla,
		Vector3(_infield_min_x + 1.85, VoxelTypes.APRON_GROUND_Y, _backline_max_z), VoxelTypes.Element.LIGHTNING)

	var msap: VoxelTypes.CrewMemberState = crew[SLOT_SAPPER]
	if n_sapper > 0:
		var was_s: bool = msap.active
		msap.active = true
		msap.unit_type = VoxelTypes.CrewUnitId.DEMO_SAPPER
		msap.stack_count = n_sapper
		msap.rank_tier = _stack_to_rank(n_sapper)
		msap.element = VoxelTypes.Element.FIRE
		if not was_s:
			msap.pos = Vector3(0.0, VoxelTypes.APRON_GROUND_Y, _infield_min_z + 0.75)
			msap.prev_pos = msap.pos
	else:
		msap.active = false
		msap.stack_count = 0

	_sync_static_specialist(crew[SLOT_ORBITAL], VoxelTypes.CrewUnitId.ORBITAL_BEAM, n_orbital,
		Vector3(_infield_max_x - 0.35, VoxelTypes.APRON_GROUND_Y, clampf(-8.5, _infield_min_z + 0.8, -4.0)), VoxelTypes.Element.LIGHTNING)
	var orb_cd_mult: float = float(econ.cached_orbital_cd_mult) if econ != null else 1.0
	_orbital_max_cd = maxf(5.0, (22.0 / (1.0 + 0.22 * float(maxi(0, n_orbital - 1)))) * orb_cd_mult)

	# 5. Mid-Corridor Split Gates (up to 4 active gates: 2x -> 3x -> 5x -> 10x)
	var vis_gates: int = mini(VoxelTypes.MAX_SPLIT_GATES, n_gates)
	var base_mult: int = 10 if n_gates >= 12 else (5 if n_gates >= 6 else (3 if n_gates >= 3 else 2))
	var gate_mult: int = maxi(base_mult, int(econ.cached_split_max_mult) if econ != null else 2)
	var z_near: float = maxf(_court_min.z + 5.0, -11.5)
	var z_far: float = maxf(_court_min.z + 7.5, -18.5)
	for g_i: int in range(VoxelTypes.MAX_SPLIT_GATES):
		var g: VoxelTypes.SplitGateState = split_gates[g_i]
		if g_i < vis_gates:
			g.active = true
			g.mult = gate_mult
			var frac: float = 0.5 if vis_gates == 1 else float(g_i) / float(vis_gates - 1)
			var gx: float = lerpf(_infield_min_x * 0.58, _infield_max_x * 0.58, frac)
			var gz: float = lerpf(z_near, z_far, 0.35 + 0.45 * float(g_i % 2))
			var gy: float = 3.4 + float(g_i % 2) * 1.45
			g.pos = Vector3(gx, gy, gz)
			g.half_extents = Vector3(2.25, 2.0, 0.55)
			g.move_phase = float(g_i) * 1.57
		else:
			g.active = false


func step(sim: GameSim, dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if sim == null or dt <= 0.0 or sim.economy == null:
		return events

	_time += dt
	var econ: Variant = sim.economy
	var counts: PackedInt32Array = econ.unit_counts
	var hype_mult: float = (1.0 + 0.35 * float(econ.team_hype_tier)) * float(econ.cached_worker_speed_mult)
	var player_pos: Vector3 = sim.player.state.pos
	var player_fwd: Vector3 = sim.player.get_forward_xz()
	var core_positions: Array[Vector3] = sim.grid.get_core_world_positions()

	# 1. Tag PLAYER_RESERVED balls (within 3.5u of player OR in 22-deg aim cone, unless slipped past Z+1.2)
	_tag_player_reserved_balls(sim.balls, player_pos, player_fwd)

	# 2. Step Moving AI Batters (Rookie Batters + Pro Sluggers)
	_step_ai_batters(sim, dt, hype_mult, player_pos, core_positions, events)

	# 3. Step Sideline Pitching Cannons (auto-serve recycling balls + Ball Storm spawns)
	_step_pitching_cannons(sim, dt, hype_mult, counts, core_positions, events)
	_step_loaner_automation(sim, dt, counts, core_positions, events)

	# 4. Step Hovering Scrap Magnet Drones (orb vacuum + periodic rubble Scrap)
	_step_magnet_drones(sim, dt, counts, events)

	# 5. Step Elemental Specialists (Pyro / Cryo / Tesla)
	_step_elemental_specialists(sim, dt, hype_mult, counts, core_positions, events)

	# 6. Step Demolition Sapper (foul-line TNT barrel craters)
	_step_demo_sapper(sim, dt, hype_mult, counts, core_positions, events)

	# 7. Step Mid-Corridor Split Gates (gentle lateral sway)
	_step_split_gates(dt)

	# 8. Step Orbital Wrecking Beam (colossal sky-to-earth strike)
	_step_orbital_beam(sim, dt, hype_mult, counts, core_positions, events)

	# 9. Step steady 1 Hz idle crew Scrap/s synced 1:1 with EconomyState.get_idle_crew_base_scrap_per_sec()
	step_idle_income(sim, dt, events)
	# 10. Release 23D: Visible Salvage Workers & Rubble Recovery Loop
	salvage.step(sim, dt, events, _infield_max_x + 1.4)

	return events


func step_idle_income(
	sim: GameSim,
	dt: float,
	out_events: Array[Dictionary]
) -> void:
	if sim == null or dt <= 0.0 or sim.economy == null:
		return
	_idle_crew_scrap_timer += dt
	if _idle_crew_scrap_timer < 1.0:
		return
	var pulses: int = int(floor(_idle_crew_scrap_timer))
	_idle_crew_scrap_timer -= float(pulses)
	var base_sps: float = sim.economy.get_idle_crew_base_scrap_per_sec(sim.material_tier)
	if base_sps <= 0.0:
		return
	var gained: float = sim.economy.add_scrap(base_sps * float(pulses), 1.0, "crew")
	if gained > 0.0:
		var pop_pos: Vector3 = crew[SLOT_DRONE_START].pos if crew[SLOT_DRONE_START].active else Vector3(0.0, 2.8, _infield_min_z + 1.5)
		out_events.append({
			"type": "scrap_gain",
			"pos": pop_pos,
			"amount": gained,
			"source": "crew_idle",
		})


func _step_loaner_automation(
	sim: GameSim,
	dt: float,
	counts: PackedInt32Array,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	var total_perm: int = 0
	for k: int in range(mini(10, counts.size())):
		total_perm += maxi(0, counts[k])
	var mc: VoxelTypes.CrewMemberState = crew[SLOT_CANNON_START]

	if loaner_active:
		if total_perm > 0 or sim.stage_number != 1 or sim.is_temporary_mode_active():
			loaner_active = false
			loaner_timer = 0.0
			if counts.size() > VoxelTypes.CrewUnitId.PITCHING_CANNON and counts[VoxelTypes.CrewUnitId.PITCHING_CANNON] == 0:
				mc.active = false
				mc.stack_count = 0
			return
		loaner_timer -= dt
		if loaner_timer <= 0.0:
			loaner_active = false
			loaner_timer = 0.0
			mc.active = false
			mc.stack_count = 0
			out_events.append({"type": "loaner_crew_expired"})
			return
		if mc.swing_timer > 0.0:
			mc.swing_timer = maxf(0.0, mc.swing_timer - dt)
		_loaner_fire_cd -= dt
		if _loaner_fire_cd > 0.0:
			return
		var b: VoxelTypes.BallState = _find_free_ball_slot(sim.balls, sim.economy.cached_max_balls, true)
		if b == null:
			_loaner_fire_cd = 0.20
			return
		_loaner_fire_cd = LOANER_FIRE_INTERVAL
		mc.swing_timer = 0.22
		var muzzle: Vector3 = mc.pos + Vector3(0.0, 1.35, -0.65)
		var tgt: Vector3 = _pick_fortress_target(core_positions, false, muzzle.x)
		var dir: Vector3 = (tgt - muzzle).normalized()
		if dir.z > -0.35:
			dir = Vector3(dir.x, dir.y, -0.55).normalized()
		var spd: float = sim.tempo.outbound_base_speed
		b.active = true
		b.is_split_echo = true
		b.echo_life = 10.0
		b.recycle_timer = 0.0
		b.worker_shot = true
		b.last_hit_source = "crew"
		b.missed_by_player = false
		b.reserved_for_player = false
		b.pos = muzzle
		b.prev_pos = muzzle
		b.speed = spd
		b.vel = SweptPhysics.enforce_speed_and_min_vz(dir * spd, spd)
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = sim.tempo.return_gravity
		b.dmg_mult = maxf(0.55, float(sim.economy.cached_ball_dmg) * 0.55)
		b.pierce_charges = 0
		b.meteor = false
		b.impact_tier = 0
		b.forecourt_bounces = 0
		b.split_gen = 0
		loaner_shots_fired += 1
		out_events.append({
			"type": "cannon_fire",
			"pos": muzzle,
			"dir": dir,
			"ball_id": b.id,
			"loaner": true,
			"worker_name": "Loaner Pitching Machine",
		})
		return

	if loaner_deployed_ever or sim.stage_number != 1 or sim.economy.total_ascensions > 0 or total_perm > 0 or sim.is_temporary_mode_active():
		return
	loaner_stage_elapsed += dt
	if loaner_stage_elapsed >= LOANER_TRIGGER_SEC or loaner_player_swings >= LOANER_TRIGGER_SWINGS:
		loaner_active = true
		loaner_deployed_ever = true
		loaner_timer = LOANER_DURATION_SEC
		_loaner_fire_cd = 0.25
		mc.active = true
		mc.unit_type = VoxelTypes.CrewUnitId.PITCHING_CANNON
		mc.stack_count = 1
		mc.rank_tier = 0
		mc.pos = Vector3(-(_infield_max_x - 0.45), VoxelTypes.APRON_GROUND_Y, clampf(1.8, _infield_min_z + 2.0, _infield_max_z - 0.8))
		mc.prev_pos = mc.pos
		mc.aim_yaw = 0.18
		out_events.append({
			"type": "loaner_crew_deployed",
			"duration": LOANER_DURATION_SEC,
			"unit_name": "Loaner Pitching Machine",
		})


static func get_retrieval_speed_mult(econ: Variant) -> float:
	if econ == null:
		return 1.0
	var n_rookie: int = maxi(econ.unit_counts[VoxelTypes.CrewUnitId.ROOKIE_BATTER], econ.get_level("crew_rookie_batter"))
	return maxf(0.60, 1.0 - 0.08 * float(maxi(0, n_rookie)))


static func get_drone_salvage_mult(econ: Variant) -> float:
	if econ == null:
		return 1.0
	var n_drone: int = maxi(econ.unit_counts[VoxelTypes.CrewUnitId.MAGNET_DRONE], econ.get_level("crew_magnet_drone"))
	return 1.0 + minf(0.48, 0.06 * float(maxi(0, n_drone)))


func get_cannon_cadence(econ: EconomyStateScript, hype_mult: float = 1.0) -> float:
	if econ == null:
		return 3.4
	var n_cannon: int = maxi(1, econ.unit_counts[VoxelTypes.CrewUnitId.PITCHING_CANNON])
	var twin_mult: float = maxf(1.0, econ.get_twin_cannons_mult())
	var spd_mult: float = 1.0 + 0.12 * float(maxi(0, econ.get_level("upg_worker_speed")))
	return maxf(0.55, 3.4 / ((1.0 + 0.24 * float(n_cannon - 1)) * spd_mult * clampf(hype_mult, 1.0, 2.5) * twin_mult))


func _tag_player_reserved_balls(
	balls: Array[VoxelTypes.BallState],
	player_pos: Vector3,
	player_fwd: Vector3
) -> void:
	var z_player_strike: float = clampf(player_pos.z - 0.85, _infield_min_z + 0.8, _infield_max_z - 0.8)
	for b: VoxelTypes.BallState in balls:
		b.reserved_for_player = false
		if not b.active or b.vel.z <= 0.5:
			continue
		# If ball already slipped past the player, release reservation so AI can dive-save it!
		if b.pos.z > player_pos.z + DIVE_SAVE_Z_OFFSET:
			continue
		var est_t: float = maxf(0.0, (z_player_strike - b.pos.z) / maxf(1.0, b.vel.z))
		var est_x: float = clampf(b.pos.x + b.vel.x * est_t, _court_min.x + b.radius, _court_max.x - b.radius)
		var dx_land: float = est_x - player_pos.x
		var dz_land: float = z_player_strike - player_pos.z
		if dx_land * dx_land + dz_land * dz_land <= PLAYER_RESERVE_RADIUS * PLAYER_RESERVE_RADIUS:
			b.reserved_for_player = true
			continue

		var to_b := Vector3(b.pos.x - player_pos.x, 0.0, b.pos.z - player_pos.z)
		var dist_sq: float = to_b.length_squared()
		if dist_sq > 0.01 and dist_sq <= PLAYER_RESERVE_CONE_DIST * PLAYER_RESERVE_CONE_DIST:
			var dot_f: float = (to_b / sqrt(dist_sq)).dot(player_fwd)
			if dot_f >= PLAYER_RESERVE_CONE_COS:
				b.reserved_for_player = true


func _step_ai_batters(
	sim: GameSim,
	dt: float,
	hype_mult: float,
	player_pos: Vector3,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	var claimed_ids: PackedInt32Array = PackedInt32Array()
	var econ: Variant = sim.economy
	var counts: PackedInt32Array = econ.unit_counts
	var total_batter_heads: int = (
		maxi(0, counts[VoxelTypes.CrewUnitId.ROOKIE_BATTER])
		+ maxi(0, counts[VoxelTypes.CrewUnitId.PRO_SLUGGER])
	)
	var team_batter_dmg_mult: float = 1.0 + 0.05 * float(total_batter_heads)
	var team_batter_spd_mult: float = minf(1.35, 1.0 + 0.12 * float(total_batter_heads) * 0.25)
	var base_ball_dmg: float = float(econ.cached_ball_dmg)
	var tempo: VoxelTypes.TempoConfig = sim.tempo

	for i: int in range(SLOT_BATTER_COUNT):
		var m: VoxelTypes.CrewMemberState = crew[SLOT_BATTER_START + i]
		if not m.active:
			continue
		m.prev_pos = m.pos
		if m.swing_timer > 0.0:
			m.swing_timer = maxf(0.0, m.swing_timer - dt)

		var is_pro: bool = (m.unit_type == VoxelTypes.CrewUnitId.PRO_SLUGGER)
		var run_spd: float = (PRO_RUN_SPEED if is_pro else ROOKIE_RUN_SPEED) * clampf(hype_mult, 1.0, 2.8)

		# Back-Line Catcher Rule: helpers stay behind the player's forecourt batting zone
		# and ONLY catch/return balls that have already slipped past the player!
		var target_ball: VoxelTypes.BallState = null
		var best_score: float = INF
		var intercept_x: float = m.lane_x
		var intercept_z: float = _backline_min_z
		var slip_z: float = player_pos.z + DIVE_SAVE_Z_OFFSET

		for b: VoxelTypes.BallState in sim.balls:
			if not b.active or b.vel.z <= 0.5:
				continue
			if b.reserved_for_player and b.pos.z <= slip_z:
				continue
			if claimed_ids.has(b.id):
				continue

			var z_hit: float = maxf(_backline_min_z - 0.55, m.pos.z - 0.55)
			var tti: float = maxf(0.0, (z_hit - b.pos.z) / maxf(1.0, b.vel.z))
			var pred_x: float = clampf(b.pos.x + b.vel.x * tti, _infield_min_x, _infield_max_x)
			var urgent_bonus: float = -4.0 if b.pos.z > slip_z else 0.0
			var lane_cost: float = absf(pred_x - m.lane_x) * 0.22
			var score_v: float = tti + lane_cost + urgent_bonus
			if score_v < best_score:
				best_score = score_v
				target_ball = b
				intercept_x = pred_x
				intercept_z = clampf(maxf(_backline_min_z, b.pos.z + 0.45), _backline_min_z, _backline_max_z)

		if target_ball != null:
			claimed_ids.append(target_ball.id)

		# Patrol strictly inside the back-line catcher corridor
		var goal := Vector3(intercept_x, VoxelTypes.APRON_GROUND_Y, intercept_z)
		if target_ball == null:
			var idle_z: float = clampf(
				_backline_min_z + (0.5 + 0.5 * sin(_time * 1.4 + float(i) * 1.1)) * (_backline_max_z - _backline_min_z),
				_backline_min_z,
				_backline_max_z
			)
			goal = Vector3(m.lane_x, VoxelTypes.APRON_GROUND_Y, idle_z)

		# Soft repulsion away from player + clamp goal strictly to back-line zone
		var away_x: float = m.pos.x - player_pos.x
		var away_z: float = m.pos.z - player_pos.z
		var away_sq: float = away_x * away_x + away_z * away_z
		if away_sq < PLAYER_REPULSION_RADIUS * PLAYER_REPULSION_RADIUS and away_sq > 1e-4:
			var away_d: float = sqrt(away_sq)
			var push: float = (PLAYER_REPULSION_RADIUS - away_d) * 1.6
			goal.x += (away_x / away_d) * push
			goal.z = clampf(goal.z + (away_z / away_d) * push, _backline_min_z, _backline_max_z)

		var delta_x: float = goal.x - m.pos.x
		var delta_z: float = goal.z - m.pos.z
		var dist_g: float = sqrt(delta_x * delta_x + delta_z * delta_z)
		if dist_g > 0.12:
			var step_spd: float = minf(run_spd, dist_g / maxf(dt, 0.05))
			m.vel = Vector3((delta_x / dist_g) * step_spd, 0.0, (delta_z / dist_g) * step_spd)
		else:
			m.vel = Vector3.ZERO

		var z_floor: float = minf(m.pos.z, _backline_min_z)
		m.pos.x = clampf(m.pos.x + m.vel.x * dt, _infield_min_x, _infield_max_x)
		m.pos.z = clampf(m.pos.z + m.vel.z * dt, z_floor, _backline_max_z)
		m.pos.y = VoxelTypes.APRON_GROUND_Y
		m.aim_yaw = clampf(-delta_x * 0.12, -0.55, 0.55)

		# Only swing once the returning ball has slipped past the player's batting zone!
		if target_ball != null and m.swing_timer <= 0.0 and target_ball.pos.z > slip_z:
			var dx_b: float = target_ball.pos.x - m.pos.x
			var dz_b: float = target_ball.pos.z - (m.pos.z - 0.55)
			var dy_b: float = absf(target_ball.pos.y - (m.pos.y + 1.25))
			var reach_xz: float = BATTER_SWING_REACH_XZ + (0.40 if is_pro else 0.0)
			if (dx_b * dx_b + dz_b * dz_b) <= reach_xz * reach_xz and dy_b <= BATTER_SWING_REACH_Y:
				m.swing_timer = BATTER_SWING_COOLDOWN / clampf(hype_mult, 1.0, 2.2)
				var aim_target: Vector3 = _pick_fortress_target(core_positions, is_pro, m.pos.x)
				var dir: Vector3 = (aim_target - target_ball.pos).normalized()
				if dir.z > -0.35:
					dir = Vector3(dir.x, dir.y, -0.55).normalized()

				var out_spd: float = tempo.outbound_base_speed * (1.22 if is_pro else 1.02) * team_batter_spd_mult
				out_spd = minf(out_spd, tempo.outbound_max_speed)
				var stack_mult: float = float(maxi(1, m.stack_count))
				var rank_mult: float = 1.0 + 0.25 * float(m.rank_tier)

				target_ball.worker_shot = true
				target_ball.last_hit_source = "crew"
				target_ball.missed_by_player = false
				target_ball.reserved_for_player = false
				target_ball.forecourt_bounces = 0
				target_ball.split_gen = 0
				target_ball.return_gravity = tempo.return_gravity
				target_ball.dmg_mult = maxf(0.65, base_ball_dmg * (0.65 + 0.12 * float(maxi(0, m.stack_count - 1))) * rank_mult * team_batter_dmg_mult * (2.5 if is_pro else 1.0))
				target_ball.pierce_charges = 1 if is_pro else 0
				target_ball.meteor = false
				target_ball.impact_tier = 0
				target_ball.speed = out_spd
				target_ball.vel = SweptPhysics.enforce_speed_and_min_vz(dir * out_spd, out_spd)
				target_ball.pos.z = minf(target_ball.pos.z, m.pos.z - 0.70)

				# Team Hype Tier 2+: crew swings inherit player's active bat element
				if econ.team_hype_tier >= 2 and sim.player.state.bat_element != VoxelTypes.Element.NONE:
					target_ball.element = sim.player.state.bat_element
					target_ball.elem_charges = maxi(target_ball.elem_charges, 3)

				econ.bump_crew_rally_fever(0.08, 4.0)

				out_events.append({
					"type": "worker_hit",
					"source": "crew",
					"unit_type": m.unit_type,
					"slot_idx": m.slot_idx,
					"pos": target_ball.pos,
					"dir": dir,
					"is_crit": is_pro,
					"ball_id": target_ball.id,
				})


func _step_pitching_cannons(
	sim: GameSim,
	dt: float,
	hype_mult: float,
	counts: PackedInt32Array,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	var econ: Variant = sim.economy
	var n_cannon: int = maxi(0, counts[VoxelTypes.CrewUnitId.PITCHING_CANNON])
	var has_ball_storm: bool = _has_frenzy(econ, VoxelTypes.FrenzyType.BALL_STORM)

	# 1. Ball Storm Frenzy: fire rapid golden echo balls even without cannons!
	if has_ball_storm:
		_storm_spawn_timer -= dt
		if _storm_spawn_timer <= 0.0:
			_storm_spawn_timer = 0.22
			var b_storm: VoxelTypes.BallState = _find_free_ball_slot(sim.balls, econ.cached_max_balls, true)
			if b_storm != null:
				var sx: float = lerpf(_infield_min_x * 0.75, _infield_max_x * 0.75, _randf())
				var launch_p := Vector3(sx, VoxelTypes.APRON_GROUND_Y + 2.4, clampf(1.2, _infield_min_z + 2.0, _infield_max_z - 0.8))
				var tgt: Vector3 = _pick_fortress_target(core_positions, true, sx)
				var dir: Vector3 = (tgt - launch_p).normalized()
				if dir.z > -0.35:
					dir = Vector3(dir.x, dir.y, -0.55).normalized()
				var spd: float = sim.tempo.outbound_base_speed * 1.15
				b_storm.active = true
				b_storm.is_split_echo = true
				b_storm.echo_life = 14.0
				b_storm.worker_shot = true
				b_storm.last_hit_source = "crew"
				b_storm.missed_by_player = false
				b_storm.pos = launch_p
				b_storm.prev_pos = launch_p
				b_storm.speed = spd
				b_storm.vel = SweptPhysics.enforce_speed_and_min_vz(dir * spd, spd)
				b_storm.radius = VoxelTypes.BALL_RADIUS
				b_storm.return_gravity = sim.tempo.return_gravity
				b_storm.dmg_mult = maxf(2.0, float(econ.cached_ball_dmg) * 2.0)
				b_storm.pierce_charges = 1
				b_storm.meteor = false
				b_storm.impact_tier = 0
				b_storm.forecourt_bounces = 0
				b_storm.split_gen = 0
				out_events.append({
					"type": "cannon_fire",
					"pos": launch_p,
					"dir": dir,
					"storm": true,
					"ball_id": b_storm.id,
				})

	# 2. Sideline Pitching Cannons auto-serve & auto-maintain up to cached_max_balls!
	if n_cannon <= 0:
		return

	var total_batter_heads: int = (
		maxi(0, counts[VoxelTypes.CrewUnitId.ROOKIE_BATTER])
		+ maxi(0, counts[VoxelTypes.CrewUnitId.PRO_SLUGGER])
	)
	var team_batter_dmg_mult: float = 1.0 + 0.05 * float(total_batter_heads)
	var team_batter_spd_mult: float = minf(1.35, 1.0 + 0.12 * float(total_batter_heads) * 0.25)

	var twin_mult: float = maxf(1.0, econ.get_twin_cannons_mult())
	var recycle_mult: float = maxf(1.0, econ.get_recycle_speed_mult())
	var has_twin_salvo: bool = (econ.get_level("syn_twin_cannons") > 0)
	var cadence: float = get_cannon_cadence(econ, hype_mult)
	var vis_cannons: int = mini(SLOT_CANNON_COUNT, n_cannon)
	for c_i: int in range(vis_cannons):
		var mc: VoxelTypes.CrewMemberState = crew[SLOT_CANNON_START + c_i]
		if mc.swing_timer > 0.0:
			mc.swing_timer = maxf(0.0, mc.swing_timer - dt)
		_cannon_timers[c_i] -= dt
		if _cannon_timers[c_i] > 0.0:
			continue

		var ready_ball: VoxelTypes.BallState = _find_free_ball_slot(sim.balls, econ.cached_max_balls, false)
		if ready_ball == null:
			_cannon_timers[c_i] = maxf(0.03, 0.12 / recycle_mult)
			continue

		_cannon_timers[c_i] = cadence
		mc.swing_timer = 0.22
		var muzzle: Vector3 = mc.pos + Vector3(0.0, 1.35, -0.65)
		var tgt: Vector3 = _pick_fortress_target(core_positions, false, muzzle.x)
		var dir: Vector3 = (tgt - muzzle).normalized()
		if dir.z > -0.35:
			dir = Vector3(dir.x, dir.y, -0.55).normalized()

		var spd: float = minf(sim.tempo.outbound_max_speed, sim.tempo.outbound_base_speed * team_batter_spd_mult)
		var shot_dmg: float = maxf(0.65, float(econ.cached_ball_dmg) * (0.65 + 0.14 * float(maxi(0, n_cannon - 1))) * team_batter_dmg_mult * twin_mult)
		ready_ball.active = true
		ready_ball.is_split_echo = false
		ready_ball.echo_life = 0.0
		ready_ball.recycle_timer = 0.0
		ready_ball.worker_shot = true
		ready_ball.last_hit_source = "crew"
		ready_ball.missed_by_player = false
		ready_ball.reserved_for_player = false
		ready_ball.pos = muzzle
		ready_ball.prev_pos = muzzle
		ready_ball.speed = spd
		ready_ball.vel = SweptPhysics.enforce_speed_and_min_vz(dir * spd, spd)
		ready_ball.radius = VoxelTypes.BALL_RADIUS
		ready_ball.return_gravity = sim.tempo.return_gravity
		ready_ball.dmg_mult = shot_dmg
		ready_ball.pierce_charges = 0
		ready_ball.meteor = false
		ready_ball.impact_tier = 0
		ready_ball.forecourt_bounces = 0
		ready_ball.split_gen = 0
		ready_ball.overcharged = false
		ready_ball.element = VoxelTypes.Element.NONE
		ready_ball.elem_charges = 0

		econ.bump_crew_rally_fever(0.08, 4.0)

		out_events.append({
			"type": "cannon_fire",
			"slot": c_i,
			"slot_idx": mc.slot_idx,
			"pos": muzzle,
			"dir": dir,
			"storm": false,
			"ball_id": ready_ball.id,
		})

		# Twin-Barrel Synergy: launch a twin-barrel companion echo shot when a pool slot is free!
		if has_twin_salvo:
			var twin_ball: VoxelTypes.BallState = _find_free_ball_slot(sim.balls, econ.cached_max_balls, true)
			if twin_ball != null:
				var fan_sign: float = 1.0 if c_i == 0 else -1.0
				var twin_dir: Vector3 = dir.rotated(Vector3.UP, deg_to_rad(5.5 * fan_sign)).normalized()
				if twin_dir.z > -0.35:
					twin_dir = Vector3(twin_dir.x, twin_dir.y, -0.55).normalized()
				twin_ball.active = true
				twin_ball.is_split_echo = true
				twin_ball.echo_life = 8.0
				twin_ball.recycle_timer = 0.0
				twin_ball.worker_shot = true
				twin_ball.last_hit_source = "crew"
				twin_ball.missed_by_player = false
				twin_ball.reserved_for_player = false
				twin_ball.pos = muzzle + Vector3(fan_sign * 0.35, 0.0, 0.0)
				twin_ball.prev_pos = twin_ball.pos
				twin_ball.speed = spd
				twin_ball.vel = SweptPhysics.enforce_speed_and_min_vz(twin_dir * spd, spd)
				twin_ball.radius = VoxelTypes.BALL_RADIUS
				twin_ball.return_gravity = sim.tempo.return_gravity
				twin_ball.dmg_mult = shot_dmg * 0.75
				twin_ball.pierce_charges = 0
				twin_ball.meteor = false
				twin_ball.impact_tier = 0
				twin_ball.forecourt_bounces = 0
				twin_ball.split_gen = 1
				twin_ball.overcharged = false
				twin_ball.element = VoxelTypes.Element.NONE
				twin_ball.elem_charges = 0


func _step_magnet_drones(
	sim: GameSim,
	dt: float,
	counts: PackedInt32Array,
	out_events: Array[Dictionary]
) -> void:
	var n_drone: int = maxi(0, counts[VoxelTypes.CrewUnitId.MAGNET_DRONE])
	if n_drone <= 0:
		return

	var vis_drones: int = mini(SLOT_DRONE_COUNT, n_drone)
	for d_i: int in range(vis_drones):
		var md: VoxelTypes.CrewMemberState = crew[SLOT_DRONE_START + d_i]
		md.prev_pos = md.pos
		var ang: float = _time * (1.15 + 0.25 * float(d_i)) + float(d_i) * PI
		var rx: float = (_infield_max_x - _infield_min_x) * 0.36
		var rz: float = 4.5
		md.pos = Vector3(
			cos(ang) * rx,
			4.6 + sin(_time * 2.4 + float(d_i)) * 0.55,
			clampf(_infield_min_z + 2.0 + sin(ang) * rz, _court_min.z + 6.0, 2.0)
		)
		md.aim_yaw = ang

		# Vacuum any active Elemental Orbs straight to the player's bat!
		for o: VoxelTypes.ElemOrbState in sim.orbs:
			if not o.active:
				continue
			if o.pos.distance_squared_to(md.pos) <= 6.5 * 6.5:
				o.active = false
				sim.player.state.bat_element = o.element
				sim.player.state.bat_elem_swings = maxi(sim.player.state.bat_elem_swings, 3)
				out_events.append({
					"type": "orb_caught",
					"element": o.element,
					"pos": o.pos,
					"by_drone": true,
				})


func _step_elemental_specialists(
	sim: GameSim,
	dt: float,
	hype_mult: float,
	counts: PackedInt32Array,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	var n_pyro: int = maxi(0, counts[VoxelTypes.CrewUnitId.PYRO_PITCHER])
	var n_cryo: int = maxi(0, counts[VoxelTypes.CrewUnitId.CRYO_GUNNER])
	var n_tesla: int = maxi(0, counts[VoxelTypes.CrewUnitId.TESLA_COIL])

	# Passively coat nearby passing outbound balls with owned specialist elements!
	if n_pyro > 0 or n_cryo > 0 or n_tesla > 0:
		for b: VoxelTypes.BallState in sim.balls:
			if not b.active or b.vel.z >= -1.0 or b.element != VoxelTypes.Element.NONE:
				continue
			if b.pos.z > _infield_min_z and b.pos.z < 1.5:
				if n_pyro > 0 and b.pos.x < -2.0:
					b.element = VoxelTypes.Element.FIRE
					b.elem_charges = 4
				elif n_cryo > 0 and b.pos.x > 2.0:
					b.element = VoxelTypes.Element.FROST
					b.elem_charges = 4
				elif n_tesla > 0 and absf(b.pos.x) <= 2.5:
					b.element = VoxelTypes.Element.LIGHTNING
					b.elem_charges = 4

	# Cryo Gunner: periodically auto-freezes active Adversarial Turrets!
	if n_cryo > 0:
		_cryo_timer -= dt * clampf(hype_mult, 1.0, 2.2)
		if _cryo_timer <= 0.0:
			_cryo_timer = maxf(1.2, 3.2 / (1.0 + 0.18 * float(n_cryo - 1)))
			var turrets: PackedInt32Array = sim.grid.get_turret_cells()
			for k: int in range(turrets.size()):
				var tidx: int = turrets[k]
				if tidx >= 0 and tidx < sim.grid.materials.size() and sim.grid.materials[tidx] != 0:
					if not sim.elemental.is_cell_frozen(sim.grid, tidx):
						var w: int = sim.grid.width
						var slice: int = w * sim.grid.height
						var cz: int = tidx / slice
						var rem: int = tidx - cz * slice
						var cy: int = rem / w
						var cx: int = rem - cy * w
						var tcell := Vector3i(cx, cy, cz)
						var tpos: Vector3 = sim.grid.cell_to_world_center(tcell)
						var fevs: Array[Dictionary] = sim.elemental.apply_element_hit(sim.grid, tcell, tpos, VoxelTypes.Element.FROST, false)
						if not fevs.is_empty():
							out_events.append_array(fevs)
						crew[SLOT_CRYO].swing_timer = 0.25
						break

	# Pyro Pitcher: periodic incendiary ember mortar on fortress structures
	if n_pyro > 0:
		_pyro_timer -= dt * clampf(hype_mult, 1.0, 2.2)
		if _pyro_timer <= 0.0:
			_pyro_timer = maxf(1.4, 4.2 / (1.0 + 0.18 * float(n_pyro - 1)))
			var tgt: Vector3 = _pick_fortress_target(core_positions, false, -3.0)
			var cell: Vector3i = sim.grid.world_to_cell(tgt)
			if sim.grid.in_bounds(cell.x, cell.y, cell.z):
				var pevs: Array[Dictionary] = sim.elemental.apply_element_hit(sim.grid, cell, tgt, VoxelTypes.Element.FIRE, n_pyro >= 5)
				if not pevs.is_empty():
					out_events.append_array(pevs)
				crew[SLOT_PYRO].swing_timer = 0.25

	# Tesla Coil: periodic chain lightning strike across fortress
	if n_tesla > 0:
		_tesla_timer -= dt * clampf(hype_mult, 1.0, 2.2)
		if _tesla_timer <= 0.0:
			_tesla_timer = maxf(1.3, 3.8 / (1.0 + 0.20 * float(n_tesla - 1)))
			var tgt: Vector3 = _pick_fortress_target(core_positions, true, 0.0)
			var cell: Vector3i = sim.grid.world_to_cell(tgt)
			if sim.grid.in_bounds(cell.x, cell.y, cell.z):
				var tevs: Array[Dictionary] = sim.elemental.apply_element_hit(sim.grid, cell, tgt, VoxelTypes.Element.LIGHTNING, n_tesla >= 4)
				if not tevs.is_empty():
					out_events.append_array(tevs)
				crew[SLOT_TESLA].swing_timer = 0.25


func _step_demo_sapper(
	sim: GameSim,
	dt: float,
	hype_mult: float,
	counts: PackedInt32Array,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	var n_sapper: int = maxi(0, counts[VoxelTypes.CrewUnitId.DEMO_SAPPER])
	if n_sapper <= 0:
		return

	var ms: VoxelTypes.CrewMemberState = crew[SLOT_SAPPER]
	ms.prev_pos = ms.pos
	if ms.swing_timer > 0.0:
		ms.swing_timer = maxf(0.0, ms.swing_timer - dt)
	ms.pos = Vector3(
		sin(_time * 0.85) * (_infield_max_x * 0.55),
		VoxelTypes.APRON_GROUND_Y,
		_infield_min_z + 0.75
	)
	ms.aim_yaw = cos(_time * 0.85) * 0.35

	_sapper_timer -= dt * clampf(hype_mult, 1.0, 2.4)
	if _sapper_timer > 0.0:
		return

	_sapper_timer = maxf(1.5, 5.4 / (1.0 + 0.22 * float(n_sapper - 1)))
	ms.swing_timer = 0.35

	var blast_pos: Vector3 = _pick_fortress_target(core_positions, false, ms.pos.x)
	var crater_r: float = clampf(5.5 + 0.35 * float(n_sapper - 1), 5.5, 9.0) * float(sim.economy.cached_crater_mult)
	crater_r = minf(crater_r, 10.5)
	var dmg: int = maxi(8, int(roundf(10.0 * float(sim.economy.cached_ball_dmg))))

	sim.grid.queue_crater(blast_pos, crater_r, dmg, VoxelTypes.Element.FIRE, _next_hash())
	out_events.append({
		"type": "sapper_blast",
		"source": "crew",
		"pos": blast_pos,
		"radius": crater_r * sim.grid.voxel_size,
	})


func _step_split_gates(dt: float) -> void:
	var half_sway: float = maxf(2.0, (_infield_max_x - _infield_min_x) * 0.24)
	for g: VoxelTypes.SplitGateState in split_gates:
		if not g.active:
			continue
		if g.cooldown > 0.0:
			g.cooldown = maxf(0.0, g.cooldown - dt)
		g.move_phase += dt * (0.55 + 0.12 * float(g.id))
		var base_x: float = sin(g.move_phase) * half_sway
		g.pos.x = clampf(base_x, _infield_min_x * 0.72, _infield_max_x * 0.72)


func _step_orbital_beam(
	sim: GameSim,
	dt: float,
	hype_mult: float,
	counts: PackedInt32Array,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	var n_orbital: int = maxi(0, counts[VoxelTypes.CrewUnitId.ORBITAL_BEAM])
	if n_orbital <= 0:
		return

	_orbital_cooldown -= dt * clampf(hype_mult, 1.0, 2.2)
	if _orbital_cooldown > 0.0:
		return

	_orbital_cooldown = _orbital_max_cd
	crew[SLOT_ORBITAL].swing_timer = 0.85

	var strike_pos: Vector3 = _pick_fortress_target(core_positions, true, 0.0)
	var crater_r: float = clampf(10.0 + 0.5 * float(n_orbital - 1), 10.0, 13.0)
	var sc_mult: float = sim.economy.get_superconduct_grid_mult()
	var dmg: int = maxi(40, int(roundf(35.0 * float(sim.economy.cached_ball_dmg) * float(n_orbital) * sc_mult)))

	var destroyed_cnt: int = 0
	var crater_score: int = 0
	var r_pos := PackedVector3Array()
	var r_col := PackedColorArray()
	var cres: Dictionary = sim.grid.carve_crater(strike_pos, crater_r, dmg, VoxelTypes.Element.LIGHTNING, _next_hash())
	destroyed_cnt = int(cres.get("destroyed_count", 0))
	crater_score = int(cres.get("score_add", 0))
	r_pos = cres.get("rubble_positions", PackedVector3Array())
	r_col = cres.get("rubble_colors", PackedColorArray())
	var cbs: Variant = cres.get("core_breaks", [])
	if cbs is Array:
		for cb: Variant in cbs:
			if cb is Dictionary:
				var cbd: Dictionary = cb
				out_events.append({
					"type": "brick_break",
					"pos": cbd.get("pos", strike_pos),
					"mat_id": int(cbd.get("mat_id", 0)),
					"color": cbd.get("color", Color.MAGENTA),
					"kind": VoxelTypes.BrickKind.CORE,
					"score": 1000,
					"source": "orbital",
					"hit_source": "crew",
				})
	var unlocks: Variant = cres.get("group_unlocks", [])
	if unlocks is Array:
		for ul: Variant in unlocks:
			if ul is Dictionary:
				out_events.append(ul)

	out_events.append({
		"type": "orbital_strike",
		"pos": strike_pos,
		"radius": crater_r * sim.grid.voxel_size,
		"destroyed_count": destroyed_cnt,
		"score_add": crater_score,
		"rubble_positions": r_pos,
		"rubble_colors": r_col,
	})


func _sync_static_specialist(
	m: VoxelTypes.CrewMemberState,
	unit_type: int,
	count: int,
	pos: Vector3,
	elem: int
) -> void:
	if count > 0:
		m.active = true
		m.unit_type = unit_type
		m.stack_count = count
		m.rank_tier = _stack_to_rank(count)
		m.pos = pos
		m.prev_pos = pos
		m.element = elem
	else:
		m.active = false
		m.stack_count = 0


func _find_free_ball_slot(
	balls: Array[VoxelTypes.BallState],
	max_owned: int,
	for_echo: bool
) -> VoxelTypes.BallState:
	if for_echo:
		# Echo balls can use any inactive slot up to MAX_SIM_BALLS
		for i: int in range(balls.size()):
			if not balls[i].active:
				return balls[i]
		return null

	var cap: int = mini(balls.size(), maxi(1, max_owned))
	var active_owned: int = 0
	for i: int in range(balls.size()):
		if balls[i].active and not balls[i].is_split_echo:
			active_owned += 1
	if active_owned >= cap:
		return null

	for i: int in range(balls.size()):
		var b: VoxelTypes.BallState = balls[i]
		if not b.active and b.recycle_timer <= 0.0:
			return b
	return null


func _pick_fortress_target(core_positions: Array[Vector3], prefer_core: bool, bias_x: float) -> Vector3:
	if not core_positions.is_empty() and (prefer_core or _randf() < 0.55):
		return core_positions[_next_hash() % core_positions.size()]
	var tx: float = clampf(bias_x * 0.45 + (_randf() - 0.5) * (_infield_max_x * 1.3), _court_min.x + 2.5, _court_max.x - 2.5)
	var ty: float = 2.4 + _randf() * maxf(3.0, (_court_max.y - 4.0) * 0.55)
	var tz: float = lerpf(_court_min.z + 5.0, minf(-13.0, _infield_min_z - 3.0), _randf())
	return Vector3(tx, ty, tz)


static func _compute_lane_x(idx: int, total: int, span: float) -> float:
	if total <= 1:
		return -span * 0.34
	var u: float = float(idx) / float(total - 1) # 0..1
	var raw_x: float = lerpf(-span * 0.5, span * 0.5, u)
	# Keep center 2.2u corridor clear for player spawn sightline
	if absf(raw_x) < 1.8:
		raw_x = -2.2 if raw_x <= 0.0 else 2.2
	return raw_x


static func _stack_to_rank(stack: int) -> int:
	if stack >= 20:
		return 4 # Cosmic
	if stack >= 10:
		return 3 # Diamond
	if stack >= 5:
		return 2 # Gold
	if stack >= 2:
		return 1 # Silver
	return 0 # Bronze


static func _has_frenzy(econ: EconomyStateScript, ftype: int) -> bool:
	return econ != null and econ.has_frenzy(ftype)


func _next_hash() -> int:
	_rng_state = ((_rng_state * 1664525) + 1013904223) & 0x7FFFFFFF
	return _rng_state


func _randf() -> float:
	return float(_next_hash() & 0xFFFF) / 65535.0
