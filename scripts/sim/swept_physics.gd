class_name SweptPhysics
extends RefCounted

## Deterministic swept-sphere ball physics against the voxel grid and arena bounds.
## Uses the native Rust VoxelKernel batch solver as primary engine path with a
## staged GDScript fallback sharing identical return-corridor and 1-hop semantics.

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const BossControllerScript := preload("res://scripts/sim/boss_controller.gd")
const ImpactResolverScript := preload("res://scripts/sim/impact_resolver.gd")

const MAX_SUB_BOUNCES: int = 4
const MIN_VZ_ANGLE_DEG: float = 15.0
const SIN_MIN_VZ_ANGLE: float = 0.25881904510252074 # sin(deg_to_rad(15.0))
const SURFACE_EPSILON: float = 0.001
const LONG_SWEEP_CELL_THRESHOLD: int = 256

const FORECOURT_Z_THRESHOLD: float = VoxelTypes.FORECOURT_Z
const FORECOURT_HOP_MIN_VY: float = 5.5
const FORECOURT_HOP_APEX_MIN: float = 2.35
const FORECOURT_HOP_APEX_MAX: float = 3.25
const RETURN_TARGET_Y_MIN: float = 1.55
const RETURN_TARGET_Y_MAX: float = 2.95
const RETURN_SPEED_MIN: float = 13.5
const RETURN_SPEED_MAX: float = 19.0
const MAX_BALL_SPEED: float = 42.0
const BUMPER_SPEED_MULT: float = 1.25
const BUMPER_RETURN_BOOST_MULT: float = 1.15
const FROST_CRYO_BRAKE_MULT: float = 0.82
const HUMAN_REACT_BUDGET: float = 0.22
const MIN_RETURN_VZ: float = 4.0
const MAGNUS_ACCEL_COEFF: float = 0.032

const HIT_NONE: int = 0
const HIT_WALL: int = 1
const HIT_VOXEL: int = 2
const HIT_MISS: int = 3
const HIT_FORECOURT_HOP: int = 4
const HIT_SPLIT_GATE: int = 5
const HIT_LIGHTNING_FLYBY: int = BalanceConfigScript.HIT_LIGHTNING_FLYBY

const RUST_BIT_ACTIVE: int = 1
const RUST_BIT_METEOR: int = 2
const RUST_SPLIT_GEN_SHIFT: int = 4
const RUST_SPLIT_GEN_MASK: int = 0xF0

# Reusable static SoA buffers for zero-alloc Rust step_balls_batch() FFI
static var _rb_pos: PackedVector3Array = PackedVector3Array()
static var _rb_prev: PackedVector3Array = PackedVector3Array()
static var _rb_vel: PackedVector3Array = PackedVector3Array()
static var _rb_params: PackedFloat32Array = PackedFloat32Array()
static var _rb_flags: PackedInt32Array = PackedInt32Array()
static var _rb_gates: PackedFloat32Array = PackedFloat32Array()
static var _rb_tempo: PackedFloat32Array = PackedFloat32Array()
static var _rb_spins: PackedFloat32Array = PackedFloat32Array()
static var _rb_idx_map: PackedInt32Array = PackedInt32Array()


class _SweepHit extends RefCounted:
	var t: float = 2.0
	var type: int = HIT_NONE
	var nx: float = 0.0
	var ny: float = 0.0
	var nz: float = 0.0
	var cx: int = 0
	var cy: int = 0
	var cz: int = 0
	var center_dist_sq: float = INF

	func reset() -> void:
		t = 2.0; type = HIT_NONE; nx = 0.0; ny = 0.0; nz = 0.0
		cx = 0; cy = 0; cz = 0; center_dist_sq = INF


static var _shared_hit: _SweepHit = null


static func _get_shared_hit() -> _SweepHit:
	if _shared_hit == null:
		_shared_hit = _SweepHit.new()
	_shared_hit.reset()
	return _shared_hit


static func enforce_speed_and_min_vz(vel: Vector3, target_speed: float) -> Vector3:
	return ImpactResolverScript.enforce_speed_and_min_vz(vel, target_speed)


static func _get_plot_spec(grid: VoxelGrid) -> VoxelTypes.PlotTierSpec:
	return VoxelTypes.PlotTierSpec.for_tier(grid.plot_tier if grid != null else 2)


## Calibrates a returning ball (+Z) onto an apex-bounded Newtonian parabola landing in
## [RETURN_TARGET_Y_MIN, RETURN_TARGET_Y_MAX] at the player's infield strike plane while
## keeping lateral yaw and horizontal travel within human reaction reach.
static func calibrate_return_velocity(
	ball: VoxelTypes.BallState,
	player_pos: Vector3 = VoxelTypes.PLAYER_SPAWN_POS,
	tempo: VoxelTypes.TempoConfig = null,
	speed_boost_mult: float = 1.0,
	grid: VoxelGrid = null,
	gravity_mult: float = 1.0
) -> void:
	var eff_tempo: VoxelTypes.TempoConfig = tempo if tempo != null else VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)
	var pspec: VoxelTypes.PlotTierSpec = _get_plot_spec(grid)
	var cmax: Vector3 = grid.court_max if grid != null else VoxelTypes.COURT_MAX
	var raw_vel: Vector3 = ball.vel
	var raw_spd: float = maxf(ball.speed, raw_vel.length())
	var boost: float = maxf(1.0, speed_boost_mult)
	var target_horiz_spd: float = clampf(raw_spd * 0.78 * boost, eff_tempo.return_speed_min, minf(eff_tempo.return_speed_max * boost, MAX_BALL_SPEED))

	var max_yaw_rad: float = deg_to_rad(eff_tempo.max_return_yaw_deg)
	var clamped_yaw: float = clampf(atan2(raw_vel.x, maxf(0.5, raw_vel.z)), -max_yaw_rad, max_yaw_rad)
	var vz: float = maxf(MIN_RETURN_VZ, cos(clamped_yaw) * target_horiz_spd)
	var vx: float = sin(clamped_yaw) * target_horiz_spd

	var z_player_strike: float = clampf(player_pos.z - 0.85, pspec.player_min_z + 1.0, pspec.player_max_z - 1.0)
	var t_flight: float = maxf(0.14, (maxf(ball.pos.z + 2.5, z_player_strike) - ball.pos.z) / maxf(MIN_RETURN_VZ, vz))

	var safe_x_min: float = pspec.player_min_x + 1.0
	var safe_x_max: float = pspec.player_max_x - 1.0
	var pred_x: float = ball.pos.x + vx * t_flight
	if pred_x < safe_x_min or pred_x > safe_x_max:
		vx = lerpf(vx, (clampf(pred_x, safe_x_min, safe_x_max) - ball.pos.x) / t_flight, 0.80)

	var avail_t: float = maxf(0.10, t_flight - HUMAN_REACT_BUDGET)
	var max_human_x: float = avail_t * eff_tempo.run_speed + (eff_tempo.dash_speed - eff_tempo.run_speed) * minf(0.16, avail_t) + 2.35
	var dx_from_player: float = (ball.pos.x + vx * t_flight) - player_pos.x
	if absf(dx_from_player) > max_human_x:
		var goal_x: float = clampf(player_pos.x + signf(dx_from_player) * max_human_x * 0.90, safe_x_min, safe_x_max)
		vx = (goal_x - ball.pos.x) / t_flight

	var y_bias: float = clampf((ball.pos.y - VoxelTypes.APRON_GROUND_Y) / maxf(1.0, cmax.y - VoxelTypes.APRON_GROUND_Y), 0.0, 1.0)
	var y_target: float = clampf(RETURN_TARGET_Y_MIN + y_bias * (RETURN_TARGET_Y_MAX - RETURN_TARGET_Y_MIN), RETURN_TARGET_Y_MIN, RETURN_TARGET_Y_MAX)

	var g_scale: float = clampf(gravity_mult, 0.25, 2.5)
	var g_eff: float = maxf(1.0, eff_tempo.return_gravity * g_scale)
	var vy_star: float = (y_target - ball.pos.y + 0.5 * g_eff * t_flight * t_flight) / t_flight

	var h_cap: float = minf(cmax.y - ball.radius - 1.2, maxf(ball.pos.y + 2.0, 14.0))
	if ball.pos.y >= h_cap - 0.25:
		g_eff = maxf(1.0, (2.0 * maxf(0.5, ball.pos.y - y_target)) / (t_flight * t_flight))
		vy_star = 0.0
	elif vy_star > 0.0:
		var t_apex: float = vy_star / g_eff
		if t_apex < t_flight and ball.pos.y + 0.5 * vy_star * t_apex > h_cap:
			var a: float = sqrt(maxf(0.15, h_cap - ball.pos.y))
			var b: float = sqrt(maxf(0.15, h_cap - y_target))
			g_eff = (2.0 * (a + b) * (a + b)) / (t_flight * t_flight)
			vy_star = a * sqrt(2.0 * g_eff)

	ball.return_gravity = g_eff / g_scale if absf(g_scale - 1.0) > 1e-4 else g_eff
	ball.vel = Vector3(vx, vy_star, vz)
	ball.speed = ball.vel.length()


static func step_balls(
	balls: Array[VoxelTypes.BallState],
	grid: VoxelGrid,
	dt: float,
	player_pos: Vector3 = VoxelTypes.PLAYER_SPAWN_POS,
	tempo: VoxelTypes.TempoConfig = null,
	split_gates: Array[VoxelTypes.SplitGateState] = [],
	overcharge_dmg_mult: float = 1.0,
	crater_radius_mult: float = 1.0,
	gravity_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	prestige_combat: Vector4 = Vector4(1.0, 0.0, 2.5, 1.0)
) -> Array[Dictionary]:
	var all_events: Array[Dictionary] = []
	if dt <= 0.0 or balls.is_empty():
		return all_events

	for b: VoxelTypes.BallState in balls:
		if b.active and b.is_split_echo:
			b.echo_life -= dt
			if b.echo_life <= 0.0:
				b.active = false

	if grid != null:
		var kernel: Object = grid.get_kernel()
		if kernel != null:
			return _step_balls_rust_batch(
				kernel, balls, grid, dt, player_pos, tempo, split_gates,
				overcharge_dmg_mult, crater_radius_mult, gravity_mult, boss_ctrl, prestige_combat
			)

	for ball: VoxelTypes.BallState in balls:
		if not ball.active:
			continue
		var evs: Array[Dictionary] = step_ball(
			ball, grid, dt, player_pos, tempo, split_gates, balls,
			overcharge_dmg_mult, crater_radius_mult, gravity_mult, boss_ctrl, prestige_combat
		)
		if not evs.is_empty():
			all_events.append_array(evs)
	return all_events


static func _step_balls_rust_batch(
	kernel: Object,
	balls: Array[VoxelTypes.BallState],
	grid: VoxelGrid,
	dt: float,
	player_pos: Vector3,
	tempo: VoxelTypes.TempoConfig,
	split_gates: Array[VoxelTypes.SplitGateState],
	overcharge_dmg_mult: float = 1.0,
	crater_radius_mult: float = 1.0,
	gravity_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	prestige_combat: Vector4 = Vector4(1.0, 0.0, 2.5, 1.0)
) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var eff_tempo: VoxelTypes.TempoConfig = tempo if tempo != null else VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)
	var pspec: VoxelTypes.PlotTierSpec = _get_plot_spec(grid)
	var g_scale: float = clampf(gravity_mult, 0.25, 2.5)

	var active_count: int = _pack_rust_balls(balls, eff_tempo, g_scale)
	if active_count == 0:
		return events

	_pack_rust_gates(split_gates)
	_pack_rust_tempo(eff_tempo, pspec, g_scale)

	VoxelPalettes.ensure_initialized()
	if kernel.has_method(&"set_ball_spins"):
		kernel.call(&"set_ball_spins", _rb_spins)
	var res: Dictionary = kernel.call(
		&"step_balls_batch",
		_rb_pos, _rb_prev, _rb_vel, _rb_params, _rb_flags,
		grid.materials, VoxelPalettes._mat_kind, VoxelPalettes._mat_hardness,
		grid.flags, grid.elem_status, _rb_gates, player_pos, _rb_tempo, dt
	)

	_unpack_rust_kinematics(res, balls, active_count, g_scale)
	ImpactResolverScript.unpack_rust_hits(
		res, balls, _rb_idx_map, _rb_vel, grid, split_gates, active_count, events,
		overcharge_dmg_mult, crater_radius_mult, boss_ctrl, prestige_combat
	)
	for k: int in range(active_count):
		var b: VoxelTypes.BallState = balls[_rb_idx_map[k]]
		if b.vel.z > 0.5:
			b.spin_y = 0.0; b.corridor_dmg_mult = 1.0; b.corridor_gate_mask = 0
			if not b.meteor:
				b.impact_tier = 0
	return events


static func _pack_rust_balls(balls: Array[VoxelTypes.BallState], eff_tempo: VoxelTypes.TempoConfig, g_scale: float = 1.0) -> int:
	var active_count: int = 0
	for i: int in range(balls.size()):
		if balls[i].active and balls[i].vel.length_squared() > 1e-8:
			active_count += 1
	if active_count == 0:
		return 0

	_rb_pos.resize(active_count)
	_rb_prev.resize(active_count)
	_rb_vel.resize(active_count)
	_rb_params.resize(active_count * 4)
	_rb_flags.resize(active_count * 6)
	_rb_spins.resize(active_count)
	_rb_idx_map.resize(active_count)

	var w_i: int = 0
	for i: int in range(balls.size()):
		var b: VoxelTypes.BallState = balls[i]
		if not b.active or b.vel.length_squared() <= 1e-8:
			continue
		if b.speed <= 0.0:
			b.speed = b.vel.length()
		_rb_idx_map[w_i] = i
		_rb_spins[w_i] = clampf(b.spin_y, -25.0, 25.0)
		_rb_pos[w_i] = b.pos
		_rb_prev[w_i] = b.prev_pos
		_rb_vel[w_i] = b.vel
		var pb: int = w_i * 4
		_rb_params[pb] = b.speed
		_rb_params[pb + 1] = b.radius
		var base_g: float = b.return_gravity if b.return_gravity > 0.0 else eff_tempo.return_gravity
		_rb_params[pb + 2] = maxf(1.0, base_g * g_scale)
		_rb_params[pb + 3] = b.dmg_mult
		var fb: int = w_i * 6
		_rb_flags[fb] = b.id
		_rb_flags[fb + 1] = RUST_BIT_ACTIVE | (RUST_BIT_METEOR if b.meteor else 0) | ((clampi(b.split_gen, 0, 15) << RUST_SPLIT_GEN_SHIFT) & RUST_SPLIT_GEN_MASK)
		_rb_flags[fb + 2] = b.element
		_rb_flags[fb + 3] = b.elem_charges
		_rb_flags[fb + 4] = b.pierce_charges
		_rb_flags[fb + 5] = b.forecourt_bounces
		w_i += 1
	return active_count


static func _pack_rust_gates(split_gates: Array[VoxelTypes.SplitGateState]) -> void:
	var g_count: int = 0
	for g: VoxelTypes.SplitGateState in split_gates:
		if g != null and g.active:
			g_count += 1
	_rb_gates.resize(g_count * 8)
	var gw_i: int = 0
	for g: VoxelTypes.SplitGateState in split_gates:
		if g == null or not g.active:
			continue
		var gb: int = gw_i * 8
		_rb_gates[gb] = g.pos.x; _rb_gates[gb + 1] = g.pos.y; _rb_gates[gb + 2] = g.pos.z
		_rb_gates[gb + 3] = g.half_extents.x; _rb_gates[gb + 4] = g.half_extents.y; _rb_gates[gb + 5] = g.half_extents.z
		_rb_gates[gb + 6] = float(g.mult); _rb_gates[gb + 7] = float(g.id)
		gw_i += 1


static func _pack_rust_tempo(eff_tempo: VoxelTypes.TempoConfig, pspec: VoxelTypes.PlotTierSpec, g_scale: float = 1.0) -> void:
	if _rb_tempo.size() != 11:
		_rb_tempo.resize(11)
	_rb_tempo[0] = eff_tempo.return_speed_min
	_rb_tempo[1] = eff_tempo.return_speed_max
	_rb_tempo[2] = maxf(1.0, eff_tempo.return_gravity * g_scale)
	_rb_tempo[3] = eff_tempo.max_return_yaw_deg
	_rb_tempo[4] = eff_tempo.run_speed
	_rb_tempo[5] = eff_tempo.dash_speed
	_rb_tempo[6] = pspec.forecourt_z
	_rb_tempo[7] = pspec.player_min_x
	_rb_tempo[8] = pspec.player_max_x
	_rb_tempo[9] = pspec.player_min_z
	_rb_tempo[10] = pspec.player_max_z


static func _unpack_rust_kinematics(res: Dictionary, balls: Array[VoxelTypes.BallState], active_count: int, g_scale: float = 1.0) -> void:
	var out_pos: PackedVector3Array = res.get("pos", _rb_pos)
	var out_prev: PackedVector3Array = res.get("prev_pos", _rb_prev)
	var out_vel: PackedVector3Array = res.get("vel", _rb_vel)
	var out_params: PackedFloat32Array = res.get("params", _rb_params)
	var out_flags: PackedInt32Array = res.get("flags_i32", _rb_flags)
	var unscale_g: bool = absf(g_scale - 1.0) > 1e-4

	for k: int in range(active_count):
		var b: VoxelTypes.BallState = balls[_rb_idx_map[k]]
		b.pos = out_pos[k]
		b.prev_pos = out_prev[k]
		b.vel = out_vel[k]
		var pb: int = k * 4
		b.speed = out_params[pb]
		b.return_gravity = (out_params[pb + 2] / g_scale) if unscale_g else out_params[pb + 2]
		var fb: int = k * 6
		var bits: int = out_flags[fb + 1]
		b.active = (bits & RUST_BIT_ACTIVE) != 0
		b.meteor = (bits & RUST_BIT_METEOR) != 0
		b.split_gen = (bits & RUST_SPLIT_GEN_MASK) >> RUST_SPLIT_GEN_SHIFT
		b.pierce_charges = out_flags[fb + 4]
		b.forecourt_bounces = out_flags[fb + 5]


static func step_ball(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	dt: float,
	player_pos: Vector3 = VoxelTypes.PLAYER_SPAWN_POS,
	tempo: VoxelTypes.TempoConfig = null,
	split_gates: Array[VoxelTypes.SplitGateState] = [],
	all_balls: Array[VoxelTypes.BallState] = [],
	overcharge_dmg_mult: float = 1.0,
	crater_radius_mult: float = 1.0,
	gravity_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	prestige_combat: Vector4 = Vector4(1.0, 0.0, 2.5, 1.0)
) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not ball.active or dt <= 0.0:
		return events

	if ball.speed <= 0.0:
		ball.speed = ball.vel.length()
	if ball.vel.length_squared() <= 1e-8:
		return events

	var eff_tempo: VoxelTypes.TempoConfig = tempo if tempo != null else VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)
	var fc_z: float = _get_plot_spec(grid).forecourt_z
	var cmin: Vector3 = grid.court_min if grid != null else VoxelTypes.COURT_MIN
	var cmax: Vector3 = grid.court_max if grid != null else VoxelTypes.COURT_MAX
	var grid_max_z: float = grid.origin.z + float(grid.depth) * grid.voxel_size

	ball.prev_pos = ball.pos
	_integrate_return_gravity(ball, eff_tempo, dt, gravity_mult)

	var remaining_t: float = dt
	var any_bounce: bool = false

	for _bounce: int in range(MAX_SUB_BOUNCES):
		if remaining_t <= 1e-6 or not ball.active:
			break

		var time_scale: float = FROST_CRYO_BRAKE_MULT if (ball.vel.z > 0.0 and ball.element == VoxelTypes.Element.FROST) else 1.0
		if absf(ball.spin_y) > 1e-5:
			ball.vel.x += clampf(ball.spin_y, -25.0, 25.0) * ball.speed * MAGNUS_ACCEL_COEFF * (remaining_t * time_scale)
			if ball.vel.z <= 0.0:
				ball.vel = enforce_speed_and_min_vz(ball.vel, ball.speed)
		var disp: Vector3 = ball.vel * (remaining_t * time_scale)
		if disp.length_squared() <= 1e-10:
			break

		ImpactResolverScript.check_split_gate_crossing_gd(ball, disp, split_gates, all_balls, events, overcharge_dmg_mult)

		var hit: _SweepHit = _get_shared_hit()
		_sweep_court_bounds(ball.pos, disp, ball.radius, cmin, cmax, grid_max_z, hit)
		_sweep_voxel_grid(grid, ball.pos, disp, ball.radius, hit)

		if hit.type == HIT_NONE:
			ball.pos += disp
			break

		ball.pos += disp * hit.t

		if hit.type == HIT_MISS:
			ImpactResolverScript.emit_miss_event(ball, "backline", events)
			break

		any_bounce = true
		var keep_stepping: bool = true
		if hit.type == HIT_WALL:
			keep_stepping = _resolve_wall_bounce(ball, hit, fc_z, player_pos, eff_tempo, grid, events, gravity_mult)
		elif hit.type == HIT_VOXEL:
			keep_stepping = _resolve_voxel_bounce(ball, hit, fc_z, player_pos, eff_tempo, grid, events, overcharge_dmg_mult, crater_radius_mult, gravity_mult, boss_ctrl, prestige_combat)
		if not keep_stepping:
			break

		remaining_t = remaining_t * maxf(0.0, 1.0 - hit.t) if hit.t > 1e-6 else maxf(0.0, remaining_t - 1e-5)

	if ball.active:
		_clamp_and_normalize_ball(ball, cmin, cmax, grid_max_z, any_bounce)
		ImpactResolverScript.scan_lightning_flyby_gd(ball, grid, dt, events, overcharge_dmg_mult, boss_ctrl, prestige_combat.w)

	return events


static func _integrate_return_gravity(ball: VoxelTypes.BallState, eff_tempo: VoxelTypes.TempoConfig, dt: float, gravity_mult: float = 1.0) -> void:
	if ball.vel.z <= 0.0:
		return
	var g_scale: float = clampf(gravity_mult, 0.25, 2.5)
	var base_g: float = ball.return_gravity if ball.return_gravity > 0.0 else eff_tempo.return_gravity
	var g_ret: float = maxf(1.0, base_g * g_scale)
	var cryo_scale: float = FROST_CRYO_BRAKE_MULT if ball.element == VoxelTypes.Element.FROST else 1.0
	ball.vel.y -= g_ret * (dt * cryo_scale)


static func _test_plane(s_val: float, d_val: float, lim: float, is_max: bool, hit_type: int, nx: float, ny: float, nz: float, hit: _SweepHit) -> void:
	var t_w: float = (lim - s_val) / d_val
	if t_w <= 0.0 and ((s_val >= lim - SURFACE_EPSILON) if is_max else (s_val <= lim + SURFACE_EPSILON)):
		t_w = 0.0
	if t_w >= 0.0 and t_w <= 1.0 and t_w < hit.t:
		hit.t = t_w; hit.type = hit_type; hit.nx = nx; hit.ny = ny; hit.nz = nz


static func _sweep_court_bounds(start: Vector3, disp: Vector3, r: float, cmin: Vector3, cmax: Vector3, grid_max_z: float, hit: _SweepHit) -> void:
	if disp.x < -1e-8:
		_test_plane(start.x, disp.x, cmin.x + r, false, HIT_WALL, 1.0, 0.0, 0.0, hit)
	elif disp.x > 1e-8:
		_test_plane(start.x, disp.x, cmax.x - r, true, HIT_WALL, -1.0, 0.0, 0.0, hit)

	if disp.y < -1e-8:
		var apron_lim: float = VoxelTypes.APRON_GROUND_Y + r
		var t_apron: float = (apron_lim - start.y) / disp.y
		if t_apron <= 0.0 and start.y <= apron_lim + SURFACE_EPSILON and start.z > grid_max_z - r:
			t_apron = 0.0
		if t_apron >= 0.0 and t_apron <= 1.0 and t_apron < hit.t and start.z + disp.z * t_apron > grid_max_z - r:
			hit.t = t_apron; hit.type = HIT_WALL; hit.nx = 0.0; hit.ny = 1.0; hit.nz = 0.0
		_test_plane(start.y, disp.y, cmin.y + r, false, HIT_WALL, 0.0, 1.0, 0.0, hit)
	elif disp.y > 1e-8:
		_test_plane(start.y, disp.y, cmax.y - r, true, HIT_WALL, 0.0, -1.0, 0.0, hit)

	if disp.z < -1e-8:
		_test_plane(start.z, disp.z, cmin.z + r, false, HIT_WALL, 0.0, 0.0, 1.0, hit)
	elif disp.z > 1e-8:
		var t_m: float = (cmax.z - start.z) / disp.z
		if t_m <= 0.0 and start.z >= cmax.z:
			t_m = 0.0
		if t_m >= 0.0 and t_m <= 1.0 and t_m < hit.t:
			hit.t = t_m; hit.type = HIT_MISS; hit.nx = 0.0; hit.ny = 0.0; hit.nz = -1.0


static func _sweep_voxel_grid(grid: VoxelGrid, start: Vector3, disp: Vector3, r: float, hit: _SweepHit) -> void:
	var vs: float = grid.voxel_size
	var inv_vs: float = 1.0 / vs
	var orig: Vector3 = grid.origin
	var pad: float = r + 0.005
	var end: Vector3 = start + disp

	var min_x: int = maxi(0, int(floor((minf(start.x, end.x) - pad - orig.x) * inv_vs)))
	var max_x: int = mini(grid.width - 1, int(floor((maxf(start.x, end.x) + pad - orig.x) * inv_vs)))
	var min_y: int = maxi(0, int(floor((minf(start.y, end.y) - pad - orig.y) * inv_vs)))
	var max_y: int = mini(grid.height - 1, int(floor((maxf(start.y, end.y) + pad - orig.y) * inv_vs)))
	var min_z: int = maxi(0, int(floor((minf(start.z, end.z) - pad - orig.z) * inv_vs)))
	var max_z: int = mini(grid.depth - 1, int(floor((maxf(start.z, end.z) + pad - orig.z) * inv_vs)))
	if min_x > max_x or min_y > max_y or min_z > max_z:
		return

	if (max_x - min_x + 1) * (max_y - min_y + 1) * (max_z - min_z + 1) > LONG_SWEEP_CELL_THRESHOLD:
		_sweep_voxels_dda(grid, start, disp, r, pad, min_x, max_x, min_y, max_y, min_z, max_z, hit)
	else:
		var inv_dx: float = 1.0 / disp.x if absf(disp.x) >= 1e-8 else 0.0
		var inv_dy: float = 1.0 / disp.y if absf(disp.y) >= 1e-8 else 0.0
		var inv_dz: float = 1.0 / disp.z if absf(disp.z) >= 1e-8 else 0.0
		_test_voxel_box(grid, start, disp, r, inv_dx, inv_dy, inv_dz, min_x, max_x, min_y, max_y, min_z, max_z, hit)


static func _sweep_voxels_dda(
	grid: VoxelGrid, start: Vector3, disp: Vector3, r: float, pad: float,
	min_x: int, max_x: int, min_y: int, max_y: int, min_z: int, max_z: int, hit: _SweepHit
) -> void:
	var vs: float = grid.voxel_size
	var inv_vs: float = 1.0 / vs
	var orig: Vector3 = grid.origin
	var inv_dx: float = 1.0 / disp.x if absf(disp.x) >= 1e-8 else 0.0
	var inv_dy: float = 1.0 / disp.y if absf(disp.y) >= 1e-8 else 0.0
	var inv_dz: float = 1.0 / disp.z if absf(disp.z) >= 1e-8 else 0.0

	var pad_cells: int = int(ceil(pad * inv_vs))
	var ray_cx: int = int(floor((start.x - orig.x) * inv_vs))
	var ray_cy: int = int(floor((start.y - orig.y) * inv_vs))
	var ray_cz: int = int(floor((start.z - orig.z) * inv_vs))
	var end_cx: int = int(floor((start.x + disp.x - orig.x) * inv_vs))
	var end_cy: int = int(floor((start.y + disp.y - orig.y) * inv_vs))
	var end_cz: int = int(floor((start.z + disp.z - orig.z) * inv_vs))

	var step_x: int = 1 if disp.x > 0.0 else (-1 if disp.x < 0.0 else 0)
	var step_y: int = 1 if disp.y > 0.0 else (-1 if disp.y < 0.0 else 0)
	var step_z: int = 1 if disp.z > 0.0 else (-1 if disp.z < 0.0 else 0)

	var t_max_x: float = (orig.x + float(ray_cx + (1 if step_x > 0 else 0)) * vs - start.x) * inv_dx if step_x != 0 else INF
	var t_delta_x: float = absf(vs * inv_dx) if step_x != 0 else INF
	var t_max_y: float = (orig.y + float(ray_cy + (1 if step_y > 0 else 0)) * vs - start.y) * inv_dy if step_y != 0 else INF
	var t_delta_y: float = absf(vs * inv_dy) if step_y != 0 else INF
	var t_max_z: float = (orig.z + float(ray_cz + (1 if step_z > 0 else 0)) * vs - start.z) * inv_dz if step_z != 0 else INF
	var t_delta_z: float = absf(vs * inv_dz) if step_z != 0 else INF

	var max_dda_steps: int = absi(end_cx - ray_cx) + absi(end_cy - ray_cy) + absi(end_cz - ray_cz) + 8
	var t_slack: float = (r * 1.7320508 + 0.01) / maxf(1e-5, disp.length())
	var t_curr: float = 0.0
	var last_axis: int = -1

	for _dda_step: int in range(max_dda_steps):
		if t_curr > 1.0 or (hit.type == HIT_VOXEL and t_curr - t_slack > hit.t + 1e-5):
			break
		var bx0: int = maxi(min_x, ray_cx - pad_cells)
		var bx1: int = mini(max_x, ray_cx + pad_cells)
		var by0: int = maxi(min_y, ray_cy - pad_cells)
		var by1: int = mini(max_y, ray_cy + pad_cells)
		var bz0: int = maxi(min_z, ray_cz - pad_cells)
		var bz1: int = mini(max_z, ray_cz + pad_cells)

		if last_axis == 0:
			var lead_x: int = ray_cx + step_x * pad_cells
			bx0 = lead_x; bx1 = lead_x if (lead_x >= min_x and lead_x <= max_x) else lead_x - 1
		elif last_axis == 1:
			var lead_y: int = ray_cy + step_y * pad_cells
			by0 = lead_y; by1 = lead_y if (lead_y >= min_y and lead_y <= max_y) else lead_y - 1
		elif last_axis == 2:
			var lead_z: int = ray_cz + step_z * pad_cells
			bz0 = lead_z; bz1 = lead_z if (lead_z >= min_z and lead_z <= max_z) else lead_z - 1

		if bx0 <= bx1 and by0 <= by1 and bz0 <= bz1:
			_test_voxel_box(grid, start, disp, r, inv_dx, inv_dy, inv_dz, bx0, bx1, by0, by1, bz0, bz1, hit)

		if t_max_x < t_max_y:
			if t_max_x < t_max_z:
				t_curr = t_max_x; t_max_x += t_delta_x; ray_cx += step_x; last_axis = 0
			else:
				t_curr = t_max_z; t_max_z += t_delta_z; ray_cz += step_z; last_axis = 2
		else:
			if t_max_y < t_max_z:
				t_curr = t_max_y; t_max_y += t_delta_y; ray_cy += step_y; last_axis = 1
			else:
				t_curr = t_max_z; t_max_z += t_delta_z; ray_cz += step_z; last_axis = 2


static func _test_voxel_box(
	grid: VoxelGrid, start: Vector3, disp: Vector3, r: float,
	inv_dx: float, inv_dy: float, inv_dz: float,
	bx0: int, bx1: int, by0: int, by1: int, bz0: int, bz1: int, hit: _SweepHit
) -> void:
	var mats: PackedByteArray = grid.materials
	var gw: int = grid.width; var gh: int = grid.height
	var stride_z: int = gw * gh; var vs: float = grid.voxel_size; var orig: Vector3 = grid.origin
	var abs_dx: float = absf(disp.x); var abs_dy: float = absf(disp.y); var abs_dz: float = absf(disp.z)

	var z_step: int = 1 if disp.z >= 0.0 else -1
	var y_step: int = 1 if disp.y >= 0.0 else -1
	var x_step: int = 1 if disp.x >= 0.0 else -1
	var cz: int = bz0 if z_step > 0 else bz1
	var z_end: int = (bz1 + 1) if z_step > 0 else (bz0 - 1)
	var y_start: int = by0 if y_step > 0 else by1
	var y_end: int = (by1 + 1) if y_step > 0 else (by0 - 1)
	var x_start: int = bx0 if x_step > 0 else bx1
	var x_end: int = (bx1 + 1) if x_step > 0 else (bx0 - 1)
	while cz != z_end:
		var vz_min: float = orig.z + float(cz) * vs - r
		var vz_max: float = vz_min + vs + r + r
		var tz_enter: float = -INF; var tz_exit: float = INF; var nz_slab: float = 0.0
		if abs_dz < 1e-8:
			if start.z < vz_min or start.z > vz_max:
				cz += z_step; continue
		else:
			var tz1: float = (vz_min - start.z) * inv_dz
			var tz2: float = (vz_max - start.z) * inv_dz
			if tz1 <= tz2:
				tz_enter = tz1; tz_exit = tz2; nz_slab = -1.0
			else:
				tz_enter = tz2; tz_exit = tz1; nz_slab = 1.0
			if tz_exit < 0.0 or tz_enter > hit.t + 1e-5 or tz_enter > 1.0:
				cz += z_step; continue

		var z_off: int = cz * stride_z
		var cy: int = y_start
		while cy != y_end:
			var vy_min: float = orig.y + float(cy) * vs - r
			var vy_max: float = vy_min + vs + r + r
			var tyz_enter: float = tz_enter; var tyz_exit: float = tz_exit
			var nyz_axis: int = 2; var nyz_sign: float = nz_slab
			if abs_dy < 1e-8:
				if start.y < vy_min or start.y > vy_max:
					cy += y_step; continue
			else:
				var ty1: float = (vy_min - start.y) * inv_dy
				var ty2: float = (vy_max - start.y) * inv_dy
				var ny_slab: float = -1.0
				if ty1 > ty2:
					var tmp_y: float = ty1; ty1 = ty2; ty2 = tmp_y; ny_slab = 1.0
				if ty1 > tyz_enter:
					tyz_enter = ty1; nyz_axis = 1; nyz_sign = ny_slab
				if ty2 < tyz_exit:
					tyz_exit = ty2
				if tyz_enter > tyz_exit or tyz_exit < 0.0 or tyz_enter > hit.t + 1e-5 or tyz_enter > 1.0:
					cy += y_step; continue

			var row_off: int = z_off + cy * gw
			var cx: int = x_start
			while cx != x_end:
				var cell_idx: int = row_off + cx
				if mats[cell_idx] != 0:
					_test_single_voxel(
						cx, cy, cz, cell_idx, grid, r, start, disp, abs_dx, inv_dx,
						tyz_enter, tyz_exit, nyz_axis, nyz_sign, vy_min, vy_max, vz_min, vz_max, hit
					)
				cx += x_step
			cy += y_step
		cz += z_step


static func _test_single_voxel(
	cx: int, cy: int, cz: int, cell_idx: int, grid: VoxelGrid,
	r: float, start: Vector3, disp: Vector3, abs_dx: float, inv_dx: float,
	tyz_enter: float, tyz_exit: float, nyz_axis: int, nyz_sign: float,
	vy_min: float, vy_max: float, vz_min: float, vz_max: float, hit: _SweepHit
) -> void:
	var mats: PackedByteArray = grid.materials
	var gw: int = grid.width; var gh: int = grid.height; var gd: int = grid.depth
	var stride_z: int = gw * gh; var vs: float = grid.voxel_size; var orig: Vector3 = grid.origin
	var vx_min: float = orig.x + float(cx) * vs - r
	var vx_max: float = vx_min + vs + r + r
	var t_enter: float = tyz_enter; var t_exit: float = tyz_exit
	var n_axis: int = nyz_axis; var n_sign: float = nyz_sign

	if abs_dx < 1e-8:
		if start.x < vx_min or start.x > vx_max:
			return
	else:
		var tx1: float = (vx_min - start.x) * inv_dx
		var tx2: float = (vx_max - start.x) * inv_dx
		var nx_slab: float = -1.0
		if tx1 > tx2:
			var tmp_x: float = tx1; tx1 = tx2; tx2 = tmp_x; nx_slab = 1.0
		if tx1 > t_enter:
			t_enter = tx1; n_axis = 0; n_sign = nx_slab
		if tx2 < t_exit:
			t_exit = tx2
		if t_enter > t_exit or t_exit < 0.0 or t_enter > 1.0:
			return

	var t_hit: float = t_enter if t_enter >= 0.0 else 0.0
	if t_hit > hit.t + 1e-5:
		return
	var hnorm := Vector3.ZERO
	if t_enter >= 0.0:
		var n_stride: int = 1 if n_axis == 0 else (gw if n_axis == 1 else stride_z)
		var coord: int = cx if n_axis == 0 else (cy if n_axis == 1 else cz)
		var dim: int = gw if n_axis == 0 else (gh if n_axis == 1 else gd)
		if (n_sign < 0.0 and coord > 0 and mats[cell_idx - n_stride] != 0) or (n_sign > 0.0 and coord + 1 < dim and mats[cell_idx + n_stride] != 0) or disp[n_axis] * n_sign >= 0.0:
			return
		hnorm[n_axis] = n_sign
	else:
		var best_d: float = INF
		var mins := Vector3(vx_min, vy_min, vz_min)
		var maxs := Vector3(vx_max, vy_max, vz_max)
		var coords := Vector3i(cx, cy, cz)
		var dims := Vector3i(gw, gh, gd)
		var strides := Vector3i(1, gw, stride_z)
		for ax: int in range(3):
			var c: int = coords[ax]; var st: int = strides[ax]
			if disp[ax] > 0.0 and (c == 0 or mats[cell_idx - st] == 0):
				var d0: float = absf(start[ax] - mins[ax])
				if d0 < best_d: best_d = d0; hnorm = Vector3.ZERO; hnorm[ax] = -1.0
			if disp[ax] < 0.0 and (c + 1 >= dims[ax] or mats[cell_idx + st] == 0):
				var d1: float = absf(maxs[ax] - start[ax])
				if d1 < best_d: best_d = d1; hnorm = Vector3.ZERO; hnorm[ax] = 1.0
		if best_d == INF:
			return

	var half_vs: float = vs * 0.5
	var center_dist_sq: float = (start + disp * t_hit - (orig + Vector3(float(cx), float(cy), float(cz)) * vs + Vector3(half_vs, half_vs, half_vs))).length_squared()
	if t_hit < hit.t - 1e-5 or (absf(t_hit - hit.t) <= 1e-5 and hit.type == HIT_VOXEL and center_dist_sq < hit.center_dist_sq):
		hit.t = t_hit; hit.type = HIT_VOXEL
		hit.nx = hnorm.x; hit.ny = hnorm.y; hit.nz = hnorm.z
		hit.cx = cx; hit.cy = cy; hit.cz = cz; hit.center_dist_sq = center_dist_sq


static func _apply_forecourt_hop_velocity(ball: VoxelTypes.BallState, reflected: Vector3, eff_tempo: VoxelTypes.TempoConfig, gravity_mult: float = 1.0) -> void:
	var g_scale: float = clampf(gravity_mult, 0.25, 2.5)
	var g_hop: float = maxf(1.0, eff_tempo.return_gravity * g_scale)
	ball.return_gravity = (g_hop / g_scale) if absf(g_scale - 1.0) > 1e-4 else g_hop
	var vy_min: float = sqrt(2.0 * g_hop * maxf(0.45, FORECOURT_HOP_APEX_MIN - ball.pos.y))
	var vy_max: float = sqrt(2.0 * g_hop * maxf(0.85, FORECOURT_HOP_APEX_MAX - ball.pos.y))
	reflected.y = clampf(absf(reflected.y) * 0.80, vy_min, vy_max)
	reflected.z = maxf(reflected.z, MIN_RETURN_VZ)
	ball.vel = reflected
	ball.speed = ball.vel.length()


static func _apply_post_bounce_velocity(
	ball: VoxelTypes.BallState, reflected: Vector3, is_fc_floor: bool, prev_vz: float,
	fc_z: float, player_pos: Vector3, eff_tempo: VoxelTypes.TempoConfig,
	ret_boost: float, grid: VoxelGrid, gravity_mult: float
) -> void:
	if is_fc_floor:
		_apply_forecourt_hop_velocity(ball, reflected, eff_tempo, gravity_mult)
	elif reflected.z > 0.0:
		ball.split_gen = 0; ball.spin_y = 0.0; ball.corridor_dmg_mult = 1.0; ball.corridor_gate_mask = 0
		if not ball.meteor:
			ball.impact_tier = 0
		ball.vel = reflected
		if prev_vz <= 0.0 or ball.pos.z < fc_z or ret_boost > 1.0:
			calibrate_return_velocity(ball, player_pos, eff_tempo, ret_boost, grid, gravity_mult)
		else:
			ball.vel.z = maxf(ball.vel.z, MIN_RETURN_VZ)
			ball.speed = ball.vel.length()
	else:
		ball.vel = enforce_speed_and_min_vz(reflected, ball.speed)


static func _resolve_wall_bounce(
	ball: VoxelTypes.BallState, hit: _SweepHit, fc_z: float, player_pos: Vector3,
	eff_tempo: VoxelTypes.TempoConfig, grid: VoxelGrid, events: Array[Dictionary], gravity_mult: float = 1.0
) -> bool:
	var best_normal := Vector3(hit.nx, hit.ny, hit.nz)
	var prev_vz: float = ball.vel.z
	var is_forecourt_ground: bool = (hit.ny > 0.5 and ball.pos.z >= fc_z and prev_vz > 0.0)
	if is_forecourt_ground:
		ball.forecourt_bounces += 1
		if ball.forecourt_bounces >= 2:
			ImpactResolverScript.emit_miss_event(ball, "double_bounce", events)
			return false
	ball.pos += best_normal * SURFACE_EPSILON
	_apply_post_bounce_velocity(ball, ball.vel.bounce(best_normal), is_forecourt_ground, prev_vz, fc_z, player_pos, eff_tempo, 1.0, grid, gravity_mult)
	ImpactResolverScript.emit_wall_bounce_events(ball, best_normal, is_forecourt_ground, events)
	return true


static func _resolve_voxel_bounce(
	ball: VoxelTypes.BallState, hit: _SweepHit, fc_z: float, player_pos: Vector3,
	eff_tempo: VoxelTypes.TempoConfig, grid: VoxelGrid, events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0, crater_radius_mult: float = 1.0, gravity_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null, prestige_combat: Vector4 = Vector4(1.0, 0.0, 2.5, 1.0)
) -> bool:
	var prev_vz: float = ball.vel.z
	var is_fc_floor: bool = (hit.ny > 0.5 and ball.pos.z >= fc_z and prev_vz > 0.0)
	if ball.pos.z < fc_z:
		ball.forecourt_bounces = 0
	var out: Dictionary = ImpactResolverScript.resolve_voxel_impact_outcome(
		ball, Vector3i(hit.cx, hit.cy, hit.cz), Vector3(hit.nx, hit.ny, hit.nz),
		is_fc_floor, grid, events, overcharge_dmg_mult, crater_radius_mult, boss_ctrl, prestige_combat
	)
	var act: int = int(out.get("action", 0))
	if act != 2:
		return act == 1
	_apply_post_bounce_velocity(ball, out["reflected"] as Vector3, is_fc_floor, prev_vz, fc_z, player_pos, eff_tempo, float(out.get("ret_boost", 1.0)), grid, gravity_mult)
	return true


static func _clamp_and_normalize_ball(ball: VoxelTypes.BallState, cmin: Vector3, cmax: Vector3, grid_max_z: float, any_bounce: bool) -> void:
	var r: float = ball.radius
	var min_floor_y: float = (VoxelTypes.APRON_GROUND_Y + r) if ball.pos.z > grid_max_z else (cmin.y + r)
	ball.pos.x = clampf(ball.pos.x, cmin.x + r, cmax.x - r)
	ball.pos.y = clampf(ball.pos.y, min_floor_y, cmax.y - r)
	ball.pos.z = maxf(ball.pos.z, cmin.z + r)
	if ball.vel.z <= 0.0:
		if any_bounce or absf(ball.vel.z) < SIN_MIN_VZ_ANGLE * ball.speed - 1e-4 or absf(ball.vel.length_squared() - ball.speed * ball.speed) > 1e-3:
			ball.vel = enforce_speed_and_min_vz(ball.vel, ball.speed)
	else:
		if ball.vel.z < MIN_RETURN_VZ:
			ball.vel.z = MIN_RETURN_VZ
		ball.speed = ball.vel.length()


static func segment_intersects_aabb(start: Vector3, disp: Vector3, bmin: Vector3, bmax: Vector3) -> bool:
	return ImpactResolverScript.segment_intersects_aabb(start, disp, bmin, bmax)
