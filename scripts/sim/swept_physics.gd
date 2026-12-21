class_name SweptPhysics
extends RefCounted

## Deterministic swept-sphere ball physics against the voxel grid and arena bounds.
## Uses the native Rust VoxelKernel batch solver as primary engine path with a
## staged GDScript fallback sharing identical return-corridor and 1-hop semantics.

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const BossControllerScript := preload("res://scripts/sim/boss_controller.gd")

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
		t = 2.0
		type = HIT_NONE
		nx = 0.0
		ny = 0.0
		nz = 0.0
		cx = 0
		cy = 0
		cz = 0
		center_dist_sq = INF


static var _shared_hit: _SweepHit = null


static func _get_shared_hit() -> _SweepHit:
	if _shared_hit == null:
		_shared_hit = _SweepHit.new()
	_shared_hit.reset()
	return _shared_hit


static func enforce_speed_and_min_vz(vel: Vector3, target_speed: float) -> Vector3:
	var speed: float = target_speed if target_speed > 0.0 else vel.length()
	if speed <= 1e-6:
		return Vector3.ZERO
	var v: Vector3 = vel
	var len_sq: float = v.length_squared()
	var target_sq: float = speed * speed
	if len_sq <= 1e-8:
		v = Vector3(0.0, 0.0, -speed)
	elif absf(len_sq - target_sq) > 1e-4 * target_sq:
		v = v * (speed / sqrt(len_sq))

	var min_vz: float = SIN_MIN_VZ_ANGLE * speed
	if absf(v.z) < min_vz:
		var z_sign: float = -1.0 if v.z < 0.0 else 1.0
		var new_vz: float = z_sign * min_vz
		var target_xy: float = sqrt(maxf(0.0, target_sq - new_vz * new_vz))
		var xy_len_sq: float = v.x * v.x + v.y * v.y
		if xy_len_sq > 1e-8:
			var xy_scale: float = target_xy / sqrt(xy_len_sq)
			v = Vector3(v.x * xy_scale, v.y * xy_scale, new_vz)
		else:
			v = Vector3(target_xy, 0.0, new_vz)
	return v


static func _get_court_min(grid: VoxelGrid) -> Vector3:
	return grid.court_min if grid != null else VoxelTypes.COURT_MIN


static func _get_court_max(grid: VoxelGrid) -> Vector3:
	return grid.court_max if grid != null else VoxelTypes.COURT_MAX


static func _get_plot_spec(grid: VoxelGrid) -> VoxelTypes.PlotTierSpec:
	var tier: int = grid.plot_tier if grid != null else 2
	return VoxelTypes.PlotTierSpec.for_tier(tier)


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
	var eff_tempo: VoxelTypes.TempoConfig = (
		tempo if tempo != null else VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)
	)
	var pspec: VoxelTypes.PlotTierSpec = _get_plot_spec(grid)
	var cmax: Vector3 = _get_court_max(grid)
	var raw_vel: Vector3 = ball.vel
	var raw_spd: float = maxf(ball.speed, raw_vel.length())
	var boost: float = maxf(1.0, speed_boost_mult)
	var min_spd: float = eff_tempo.return_speed_min
	var max_spd: float = minf(eff_tempo.return_speed_max * boost, MAX_BALL_SPEED)
	var target_horiz_spd: float = clampf(raw_spd * 0.78 * boost, min_spd, max_spd)

	var max_yaw_rad: float = deg_to_rad(eff_tempo.max_return_yaw_deg)
	var raw_yaw: float = atan2(raw_vel.x, maxf(0.5, raw_vel.z))
	var clamped_yaw: float = clampf(raw_yaw, -max_yaw_rad, max_yaw_rad)

	var vz: float = maxf(MIN_RETURN_VZ, cos(clamped_yaw) * target_horiz_spd)
	var vx: float = sin(clamped_yaw) * target_horiz_spd

	var z_player_strike: float = clampf(
		player_pos.z - 0.85,
		pspec.player_min_z + 1.0,
		pspec.player_max_z - 1.0
	)
	var z_target: float = maxf(ball.pos.z + 2.5, z_player_strike)
	var dz: float = z_target - ball.pos.z
	var t_flight: float = maxf(0.14, dz / maxf(MIN_RETURN_VZ, vz))

	# Lateral reachability guardrails within the active plot infield and reaction budget
	var safe_x_min: float = pspec.player_min_x + 1.0
	var safe_x_max: float = pspec.player_max_x - 1.0
	var pred_x: float = ball.pos.x + vx * t_flight
	if pred_x < safe_x_min or pred_x > safe_x_max:
		var clamped_x: float = clampf(pred_x, safe_x_min, safe_x_max)
		vx = lerpf(vx, (clamped_x - ball.pos.x) / t_flight, 0.80)

	var avail_t: float = maxf(0.10, t_flight - HUMAN_REACT_BUDGET)
	var max_human_x: float = (
		avail_t * eff_tempo.run_speed
		+ (eff_tempo.dash_speed - eff_tempo.run_speed) * minf(0.16, avail_t)
		+ 2.35
	)
	var final_pred_x: float = ball.pos.x + vx * t_flight
	var dx_from_player: float = final_pred_x - player_pos.x
	if absf(dx_from_player) > max_human_x:
		var goal_x: float = clampf(
			player_pos.x + signf(dx_from_player) * max_human_x * 0.90,
			safe_x_min,
			safe_x_max
		)
		vx = (goal_x - ball.pos.x) / t_flight

	# Apex-bounded Newtonian return parabola
	var y_bias: float = clampf(
		(ball.pos.y - VoxelTypes.APRON_GROUND_Y) / maxf(1.0, cmax.y - VoxelTypes.APRON_GROUND_Y),
		0.0,
		1.0
	)
	var y_target: float = clampf(
		RETURN_TARGET_Y_MIN + y_bias * (RETURN_TARGET_Y_MAX - RETURN_TARGET_Y_MIN),
		RETURN_TARGET_Y_MIN,
		RETURN_TARGET_Y_MAX
	)

	var g_scale: float = clampf(gravity_mult, 0.25, 2.5)
	var g_eff: float = maxf(1.0, eff_tempo.return_gravity * g_scale)
	var vy_star: float = (y_target - ball.pos.y + 0.5 * g_eff * t_flight * t_flight) / t_flight

	var h_cap: float = minf(cmax.y - ball.radius - 1.2, maxf(ball.pos.y + 2.0, 14.0))
	if ball.pos.y >= h_cap - 0.25:
		g_eff = maxf(1.0, (2.0 * maxf(0.5, ball.pos.y - y_target)) / (t_flight * t_flight))
		vy_star = 0.0
	elif vy_star > 0.0:
		var t_apex: float = vy_star / g_eff
		if t_apex < t_flight:
			var y_apex: float = ball.pos.y + 0.5 * vy_star * t_apex
			if y_apex > h_cap:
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

	# Primary path: native Rust VoxelKernel batched swept physics
	if grid != null:
		var kernel: Object = grid.get_kernel()
		if kernel != null and kernel.has_method(&"step_balls_batch"):
			return _step_balls_rust_batch(
				kernel, balls, grid, dt, player_pos, tempo, split_gates,
				overcharge_dmg_mult, crater_radius_mult, gravity_mult, boss_ctrl, prestige_combat
			)

	# GDScript fallback when native kernel is unavailable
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
	var eff_tempo: VoxelTypes.TempoConfig = (
		tempo if tempo != null else VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)
	)
	var pspec: VoxelTypes.PlotTierSpec = _get_plot_spec(grid)
	var g_scale: float = clampf(gravity_mult, 0.25, 2.5)

	var active_count: int = _pack_rust_balls(balls, eff_tempo, g_scale)
	if active_count == 0:
		return events

	_pack_rust_gates(split_gates)
	_pack_rust_tempo(eff_tempo, pspec, g_scale)

	VoxelPalettes.ensure_initialized()
	var res: Dictionary = kernel.call(
		&"step_balls_batch",
		_rb_pos,
		_rb_prev,
		_rb_vel,
		_rb_params,
		_rb_flags,
		grid.materials,
		VoxelPalettes._mat_kind,
		VoxelPalettes._mat_hardness,
		grid.flags,
		grid.elem_status,
		_rb_gates,
		player_pos,
		_rb_tempo,
		dt
	)

	_unpack_rust_kinematics(res, balls, active_count, g_scale)
	_unpack_rust_hits(res, balls, grid, split_gates, active_count, events, overcharge_dmg_mult, crater_radius_mult, boss_ctrl, prestige_combat)
	for k: int in range(active_count):
		var b: VoxelTypes.BallState = balls[_rb_idx_map[k]]
		if b.vel.z > 0.5 and not b.meteor:
			b.impact_tier = 0
	return events


static func _pack_rust_balls(
	balls: Array[VoxelTypes.BallState],
	eff_tempo: VoxelTypes.TempoConfig,
	g_scale: float = 1.0
) -> int:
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
	_rb_idx_map.resize(active_count)

	var w_i: int = 0
	for i: int in range(balls.size()):
		var b: VoxelTypes.BallState = balls[i]
		if not b.active or b.vel.length_squared() <= 1e-8:
			continue
		if b.speed <= 0.0:
			b.speed = b.vel.length()
		_rb_idx_map[w_i] = i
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
		var bits: int = (
			RUST_BIT_ACTIVE
			| (RUST_BIT_METEOR if b.meteor else 0)
			| ((clampi(b.split_gen, 0, 15) << RUST_SPLIT_GEN_SHIFT) & RUST_SPLIT_GEN_MASK)
		)
		_rb_flags[fb] = b.id
		_rb_flags[fb + 1] = bits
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
		_rb_gates[gb] = g.pos.x
		_rb_gates[gb + 1] = g.pos.y
		_rb_gates[gb + 2] = g.pos.z
		_rb_gates[gb + 3] = g.half_extents.x
		_rb_gates[gb + 4] = g.half_extents.y
		_rb_gates[gb + 5] = g.half_extents.z
		_rb_gates[gb + 6] = float(g.mult)
		_rb_gates[gb + 7] = float(g.id)
		gw_i += 1


static func _pack_rust_tempo(
	eff_tempo: VoxelTypes.TempoConfig,
	pspec: VoxelTypes.PlotTierSpec,
	g_scale: float = 1.0
) -> void:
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


static func _unpack_rust_kinematics(
	res: Dictionary,
	balls: Array[VoxelTypes.BallState],
	active_count: int,
	g_scale: float = 1.0
) -> void:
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


static func _impact_inward_vel(
	pre_vel: Vector3,
	post_vel: Vector3,
	hit_normal: Vector3
) -> Vector3:
	if hit_normal.length_squared() > 1e-6:
		if pre_vel.length_squared() > 0.01 and pre_vel.dot(hit_normal) < -0.05:
			return pre_vel
		if post_vel.length_squared() > 0.01 and post_vel.dot(hit_normal) < -0.05:
			return post_vel
		var spd: float = maxf(1.0, maxf(pre_vel.length(), post_vel.length()))
		return -hit_normal.normalized() * spd
	return pre_vel if pre_vel.length_squared() > 0.01 else post_vel


static func _unpack_rust_hits(
	res: Dictionary,
	balls: Array[VoxelTypes.BallState],
	grid: VoxelGrid,
	split_gates: Array[VoxelTypes.SplitGateState],
	active_count: int,
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0,
	crater_radius_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	prestige_combat: Vector4 = Vector4(1.0, 0.0, 2.5, 1.0)
) -> void:
	var hit_ball_idx: PackedInt32Array = res.get("hit_ball_idx", PackedInt32Array())
	var hit_type: PackedInt32Array = res.get("hit_type", PackedInt32Array())
	var hit_cell_idx: PackedInt32Array = res.get("hit_cell_idx", PackedInt32Array())
	var hit_pos: PackedVector3Array = res.get("hit_pos", PackedVector3Array())
	var hit_normal: PackedVector3Array = res.get("hit_normal", PackedVector3Array())
	var hit_extra: PackedInt32Array = res.get("hit_extra_i32", PackedInt32Array())

	var gw: int = grid.width
	var stride_z: int = gw * grid.height
	var n_hits: int = hit_ball_idx.size()

	for hi: int in range(n_hits):
		var local_b: int = hit_ball_idx[hi]
		if local_b < 0 or local_b >= active_count:
			continue
		var ball: VoxelTypes.BallState = balls[_rb_idx_map[local_b]]
		var htype: int = hit_type[hi]
		var hpos: Vector3 = hit_pos[hi]
		var hnorm: Vector3 = hit_normal[hi]
		var extra: int = hit_extra[hi]

		match htype:
			HIT_WALL:
				events.append({
					"type": "wall_bounce",
					"pos": hpos,
					"normal": hnorm,
					"ball_id": ball.id,
					"forecourt_hop": false,
				})
			HIT_FORECOURT_HOP:
				events.append({
					"type": "wall_bounce",
					"pos": hpos,
					"normal": hnorm,
					"ball_id": ball.id,
					"forecourt_hop": true,
				})
				events.append({
					"type": "forecourt_hop",
					"pos": hpos,
					"ball_id": ball.id,
				})
			HIT_MISS:
				ball.active = false
				if not ball.is_split_echo:
					events.append({
						"type": "ball_missed",
						"pos": hpos,
						"ball_id": ball.id,
						"reason": "double_bounce" if extra == 1 else "backline",
						"recycle": true,
					})
			HIT_SPLIT_GATE:
				_handle_split_gate_crossing(ball, hpos, extra, split_gates, balls, events, overcharge_dmg_mult)
			HIT_LIGHTNING_FLYBY:
				var fcx: int = extra & 0xFF
				var fcy: int = (extra >> 8) & 0xFF
				var fcz: int = (extra >> 16) & 0xFF
				var fcell := Vector3i(fcx, fcy, fcz)
				if not grid.in_bounds(fcell.x, fcell.y, fcell.z):
					var fcidx: int = hit_cell_idx[hi]
					if fcidx >= 0 and fcidx < grid.materials.size():
						var cz_f: int = fcidx / stride_z
						var rem_f: int = fcidx - cz_f * stride_z
						fcell = Vector3i(rem_f % gw, rem_f / gw, cz_f)
				_apply_lightning_flyby_shock(ball, grid, fcell, hpos, events, overcharge_dmg_mult, boss_ctrl, prestige_combat.w)
			HIT_VOXEL:
				var cidx: int = hit_cell_idx[hi]
				if cidx >= 0 and cidx < grid.materials.size():
					var cz: int = cidx / stride_z
					var rem: int = cidx - cz * stride_z
					var cy: int = rem / gw
					var cx: int = rem - cy * gw
					var in_vel: Vector3 = _impact_inward_vel(_rb_vel[local_b], ball.vel, hnorm)
					_apply_voxel_hit_events(
						ball,
						grid,
						Vector3i(cx, cy, cz),
						hpos,
						events,
						overcharge_dmg_mult,
						hnorm,
						in_vel,
						crater_radius_mult,
						boss_ctrl,
						prestige_combat
					)


static func _get_evolution_impact_mods(ball: VoxelTypes.BallState, grid: VoxelGrid, cell: Vector3i) -> Vector3:
	if ball.evolution_id.is_empty():
		return Vector3(1.0, 1.0, 0.0)
	var spec: Dictionary = ProjectileEvolutionScript.get_node(ball.evolution_id)
	if spec.is_empty():
		return Vector3(1.0, 1.0, 0.0)
	var d_mult: float = maxf(1.0, float(spec.get("dmg_mult", 1.0)))
	var c_mult: float = maxf(1.0, float(spec.get("crater_mult", 1.0)))
	var force_flag: float = 1.0 if ball.evolution_id == "std_planet_crusher" else 0.0
	if int(spec.get("element", -1)) == VoxelTypes.Element.FROST and grid.in_bounds(cell.x, cell.y, cell.z):
		if grid.elem_status[grid.idx(cell.x, cell.y, cell.z)] == VoxelTypes.ElemStatus.FROZEN:
			d_mult *= 1.5
	return Vector3(d_mult, c_mult, force_flag)


static func _is_armored_target(grid: VoxelGrid, cell: Vector3i, boss_ctrl: BossControllerScript) -> bool:
	if boss_ctrl != null and boss_ctrl.is_active():
		return true
	if grid == null or not grid.in_bounds(cell.x, cell.y, cell.z):
		return false
	var mat_id: int = grid.materials[grid.idx(cell.x, cell.y, cell.z)]
	if mat_id == 0:
		return false
	var kind: int = VoxelPalettes.get_kind(mat_id)
	if (
		kind == VoxelTypes.BrickKind.ARMORED
		or kind == VoxelTypes.BrickKind.REINFORCED
		or kind == VoxelTypes.BrickKind.SHIELD_GEN
		or kind == VoxelTypes.BrickKind.LOCK_NODE
		or kind == VoxelTypes.BrickKind.TURRET
		or kind == VoxelTypes.BrickKind.MAGMA_SLAG
		or kind == VoxelTypes.BrickKind.REGEN
	):
		return true
	var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
	return mat != null and (mat.hardness >= 3 or mat.audio_mat == VoxelTypes.AudioMaterial.METAL)


static func _compute_prestige_hit_mods(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	best_cell: Vector3i,
	hit_pos: Vector3,
	boss_ctrl: BossControllerScript,
	prestige_combat: Vector4
) -> Vector2:
	var p_mult: float = 1.0
	if prestige_combat.x > 1.0 and _is_armored_target(grid, best_cell, boss_ctrl):
		p_mult *= prestige_combat.x
	if prestige_combat.w > 1.0 and ball.element != VoxelTypes.Element.NONE:
		p_mult *= prestige_combat.w
	var is_crit: float = 0.0
	var crit_chance: float = prestige_combat.y
	if crit_chance > 0.0:
		var h: int = (
			(best_cell.x * 73856093)
			^ (best_cell.y * 19349663)
			^ (best_cell.z * 83492791)
			^ (ball.id * 2654435761)
			^ (int(roundf(hit_pos.x * 31.0)) * 12582917)
			^ (int(roundf(hit_pos.z * 31.0)) * 4256233)
		)
		var roll: float = float(h & 0xFFFF) / 65536.0
		if roll < crit_chance:
			is_crit = 1.0
			p_mult *= maxf(1.0, prestige_combat.z)
	return Vector2(p_mult, is_crit)


static func _append_crater_and_unlock_events(
	dmg_res: Dictionary,
	ball: VoxelTypes.BallState,
	hit_pos: Vector3,
	events: Array[Dictionary]
) -> void:
	var unlocks_var: Variant = dmg_res.get("group_unlocks", [])
	if unlocks_var is Array:
		for gu_var: Variant in unlocks_var:
			if gu_var is Dictionary:
				events.append(gu_var as Dictionary)

	var crater_var: Variant = dmg_res.get("crater", null)
	if crater_var is Dictionary:
		var crater_dict: Dictionary = crater_var as Dictionary
		var cbs_var: Variant = crater_dict.get("core_breaks", [])
		if cbs_var is Array:
			for cb_var: Variant in cbs_var:
				if cb_var is Dictionary:
					var cb: Dictionary = cb_var as Dictionary
					events.append({
						"type": "brick_break",
						"pos": cb.get("pos", hit_pos),
						"mat_id": int(cb.get("mat_id", 0)),
						"color": cb.get("color", Color.MAGENTA),
						"kind": VoxelTypes.BrickKind.CORE,
						"audio_mat": VoxelTypes.AudioMaterial.CORE,
						"source": "ball",
						"score": 1000,
						"ball_id": ball.id,
						"dmg_mult": ball.dmg_mult,
					})


static func _apply_voxel_hit_events(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	best_cell: Vector3i,
	hit_pos: Vector3,
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0,
	hit_normal: Vector3 = Vector3.ZERO,
	impact_vel: Vector3 = Vector3.ZERO,
	crater_radius_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	prestige_combat: Vector4 = Vector4(1.0, 0.0, 2.5, 1.0)
) -> Dictionary:
	var tier: int = clampi(ball.impact_tier, 0, 4)
	if ball.meteor and tier < 3:
		tier = 3
	var evo_mods: Vector3 = _get_evolution_impact_mods(ball, grid, best_cell)
	var boss_dmg_mult: float = boss_ctrl.get_damage_mult_for_hit(hit_pos) if (boss_ctrl != null and boss_ctrl.is_active()) else 1.0
	var p_mods: Vector2 = _compute_prestige_hit_mods(ball, grid, best_cell, hit_pos, boss_ctrl, prestige_combat)
	var is_crit: bool = p_mods.y > 0.5
	var eff_mult: float = ball.dmg_mult * evo_mods.x * boss_dmg_mult * p_mods.x
	if overcharge_dmg_mult > 1.0 and (ball.overcharged or ball.element == VoxelTypes.Element.LIGHTNING):
		eff_mult *= overcharge_dmg_mult
	var allow_force: bool = (ball.meteor or tier >= 3 or evo_mods.z > 0.5) and boss_dmg_mult >= 0.75
	var dmg: int = 99 if allow_force else maxi(1, int(roundf(eff_mult)))
	var base_radius: float = BalanceConfigScript.get_crater_radius_for_tier(tier)
	var power_mult: float = BalanceConfigScript.get_crater_power_mult_for_tier(tier) * evo_mods.x * boss_dmg_mult * p_mods.x
	var eff_crater_mult: float = maxf(1.0, crater_radius_mult) * evo_mods.y
	var crater_bonus: float = base_radius * (eff_crater_mult - 1.0)
	var crater_power: float = (16.5 + float(maxi(1, dmg)) * 4.5) * power_mult
	var force_brk: bool = allow_force
	var pen_vel: Vector3 = _impact_inward_vel(impact_vel, ball.vel, hit_normal)
	var dmg_res: Dictionary = grid.apply_ball_impact(
		best_cell, hit_pos, dmg, force_brk, ball.element, ball.overcharged,
		hit_normal, pen_vel, base_radius, crater_power, crater_bonus
	)

	var broken: bool = bool(dmg_res.get("broken", false))
	var hit_kind: int = int(dmg_res.get("kind", VoxelTypes.BrickKind.STANDARD))
	var is_shielded: bool = bool(dmg_res.get("shielded", false))
	var mat_id: int = int(dmg_res.get("mat_id", 0))
	var extra_broken: int = maxi(0, int(dmg_res.get("extra_broken", 0)))

	if is_crit and not is_shielded and (broken or bool(dmg_res.get("hit", false))):
		events.append({
			"type": "crit_demolition",
			"pos": dmg_res.get("pos", hit_pos),
			"cell": best_cell,
			"mult": maxf(1.0, prestige_combat.z),
			"ball_id": ball.id,
		})

	if is_shielded:
		events.append({
			"type": "shield_deflect",
			"cell": best_cell,
			"pos": dmg_res.get("pos", hit_pos),
			"mat_id": mat_id,
			"ball_id": ball.id,
			"hit_source": ball.last_hit_source,
			"direct": true,
		})
	elif broken:
		var brk_ev: Dictionary = {
			"type": "brick_break",
			"cell": best_cell,
			"pos": dmg_res.get("pos", hit_pos),
			"mat_id": mat_id,
			"color": dmg_res.get("color", Color.WHITE),
			"kind": hit_kind,
			"score": dmg_res.get("score", 100),
			"audio_mat": dmg_res.get("audio_mat", VoxelTypes.AudioMaterial.STONE),
			"source": "ball",
			"hit_source": ball.last_hit_source,
			"direct": true,
			"ball_id": ball.id,
			"element": ball.element,
			"overcharged": ball.overcharged,
			"crit": is_crit,
			"impact_tier": tier,
			"evolution_id": ball.evolution_id,
			"dmg_mult": ball.dmg_mult,
			"worker_shot": ball.worker_shot,
			"extra_broken": extra_broken,
			"crater_cells": dmg_res.get("crater_cells", []),
		}
		if dmg_res.has("rubble_positions"):
			brk_ev["rubble_positions"] = dmg_res["rubble_positions"]
			brk_ev["rubble_colors"] = dmg_res.get("rubble_colors", PackedColorArray())
		events.append(brk_ev)
	elif bool(dmg_res.get("hit", false)):
		var hit_ev: Dictionary = {
			"type": "brick_hit",
			"cell": best_cell,
			"pos": dmg_res.get("pos", hit_pos),
			"mat_id": mat_id,
			"kind": hit_kind,
			"hp_left": dmg_res.get("hp_left", 1),
			"audio_mat": dmg_res.get("audio_mat", VoxelTypes.AudioMaterial.STONE),
			"hit_source": ball.last_hit_source,
			"direct": true,
			"ball_id": ball.id,
			"element": ball.element,
			"overcharged": ball.overcharged,
			"crit": is_crit,
			"impact_tier": tier,
			"evolution_id": ball.evolution_id,
			"extra_broken": extra_broken,
			"dmg_mult": ball.dmg_mult,
		}
		if dmg_res.has("rubble_positions"):
			hit_ev["rubble_positions"] = dmg_res["rubble_positions"]
			hit_ev["rubble_colors"] = dmg_res.get("rubble_colors", PackedColorArray())
		events.append(hit_ev)

	if hit_kind == VoxelTypes.BrickKind.BUMPER:
		events.append({
			"type": "bumper_hit",
			"cell": best_cell,
			"pos": dmg_res.get("pos", hit_pos),
			"ball_id": ball.id,
		})

	_append_crater_and_unlock_events(dmg_res, ball, hit_pos, events)
	return dmg_res


static func _handle_split_gate_crossing(
	ball: VoxelTypes.BallState,
	gate_pos: Vector3,
	gate_id: int,
	split_gates: Array[VoxelTypes.SplitGateState],
	balls: Array[VoxelTypes.BallState],
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0
) -> void:
	var mult: int = 2
	for g: VoxelTypes.SplitGateState in split_gates:
		if g != null and g.active and g.id == gate_id:
			mult = maxi(2, g.mult)
			g.cooldown = 0.25
			break

	var want_clones: int = mult - 1
	var spawned: int = 0
	var base_dir: Vector3 = ball.vel.normalized()
	var spd: float = maxf(ball.speed, ball.vel.length())

	var player_gate_bonus: float = 2.0 if not ball.worker_shot else 1.0
	var grid_mult: float = maxf(1.0, overcharge_dmg_mult)
	ball.dmg_mult = minf(ball.dmg_mult * player_gate_bonus * grid_mult, 250.0)
	if grid_mult > 1.0:
		ball.overcharged = true

	for slot: VoxelTypes.BallState in balls:
		if spawned >= want_clones:
			break
		if slot.active:
			continue
		spawned += 1
		var sign_s: float = -1.0 if (spawned % 2) == 1 else 1.0
		var fan_deg: float = (8.0 + float((spawned - 1) / 2) * 5.5) * sign_s
		var c_dir: Vector3 = base_dir.rotated(Vector3.UP, deg_to_rad(fan_deg)).normalized()
		if c_dir.z > -0.26:
			c_dir = Vector3(c_dir.x, c_dir.y, -0.30).normalized()

		slot.active = true
		slot.is_split_echo = true
		slot.echo_life = 6.5
		slot.split_gen = maxi(1, ball.split_gen)
		slot.worker_shot = ball.worker_shot
		slot.last_hit_source = ball.last_hit_source
		slot.missed_by_player = false
		slot.reserved_for_player = false
		slot.pos = gate_pos + c_dir * 0.45
		slot.prev_pos = slot.pos
		slot.speed = spd
		slot.vel = enforce_speed_and_min_vz(c_dir * spd, spd)
		slot.radius = ball.radius
		slot.return_gravity = ball.return_gravity
		slot.dmg_mult = ball.dmg_mult
		slot.element = ball.element
		slot.elem_charges = mini(3, ball.elem_charges)
		slot.overcharged = ball.overcharged
		slot.pierce_charges = mini(1, ball.pierce_charges)
		slot.meteor = false
		slot.impact_tier = mini(2, ball.impact_tier)
		slot.evolution_id = ball.evolution_id
		slot.forecourt_bounces = 0

	# Excess clones past pool cap convert into Overcharge damage multiplier
	if spawned < want_clones:
		var excess_ratio: float = float(mult) / float(1 + spawned)
		ball.dmg_mult = minf(ball.dmg_mult * excess_ratio, 250.0)

	events.append({
		"type": "split_gate",
		"pos": gate_pos,
		"mult": mult,
		"spawned": spawned,
		"ball_id": ball.id,
		"gate_id": gate_id,
		"player_shot": not ball.worker_shot,
	})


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

	var eff_tempo: VoxelTypes.TempoConfig = (
		tempo if tempo != null else VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)
	)
	var fc_z: float = _get_plot_spec(grid).forecourt_z
	var cmin: Vector3 = _get_court_min(grid)
	var cmax: Vector3 = _get_court_max(grid)
	var grid_max_z: float = grid.origin.z + float(grid.depth) * grid.voxel_size

	ball.prev_pos = ball.pos
	_integrate_return_gravity(ball, eff_tempo, dt, gravity_mult)

	var remaining_t: float = dt
	var any_bounce: bool = false

	for _bounce: int in range(MAX_SUB_BOUNCES):
		if remaining_t <= 1e-6 or not ball.active:
			break

		var time_scale: float = FROST_CRYO_BRAKE_MULT if (
			ball.vel.z > 0.0 and ball.element == VoxelTypes.Element.FROST
		) else 1.0
		var disp: Vector3 = ball.vel * (remaining_t * time_scale)
		if disp.length_squared() <= 1e-10:
			break

		_check_split_gate_crossing_gd(ball, disp, split_gates, all_balls, events, overcharge_dmg_mult)

		var hit: _SweepHit = _get_shared_hit()
		_sweep_court_bounds(ball.pos, disp, ball.radius, cmin, cmax, grid_max_z, hit)
		_sweep_voxel_grid(grid, ball.pos, disp, ball.radius, hit)

		if hit.type == HIT_NONE:
			ball.pos += disp
			break

		ball.pos += disp * hit.t

		if hit.type == HIT_MISS:
			ball.active = false
			if not ball.is_split_echo:
				events.append({
					"type": "ball_missed",
					"pos": ball.pos,
					"ball_id": ball.id,
					"reason": "backline",
					"recycle": true,
				})
			break

		any_bounce = true
		var keep_stepping: bool = true
		if hit.type == HIT_WALL:
			keep_stepping = _resolve_wall_bounce(ball, hit, fc_z, player_pos, eff_tempo, grid, events, gravity_mult)
		elif hit.type == HIT_VOXEL:
			keep_stepping = _resolve_voxel_bounce(ball, hit, fc_z, player_pos, eff_tempo, grid, events, overcharge_dmg_mult, crater_radius_mult, gravity_mult, boss_ctrl, prestige_combat)
		if not keep_stepping:
			break

		remaining_t = (
			remaining_t * maxf(0.0, 1.0 - hit.t)
			if hit.t > 1e-6
			else maxf(0.0, remaining_t - 1e-5)
		)

	if ball.active:
		_clamp_and_normalize_ball(ball, cmin, cmax, grid_max_z, any_bounce)
		_scan_lightning_flyby_gd(ball, grid, dt, events, overcharge_dmg_mult, boss_ctrl, prestige_combat.w)

	return events


static func _apply_lightning_flyby_shock(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	cell: Vector3i,
	hit_pos: Vector3,
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	elem_dmg_mult: float = 1.0
) -> void:
	if not grid.in_bounds(cell.x, cell.y, cell.z) or not grid.is_solid(cell.x, cell.y, cell.z):
		return
	var evo_flyby_mult: float = 1.0
	if not ball.evolution_id.is_empty():
		var espec: Dictionary = ProjectileEvolutionScript.get_node(ball.evolution_id)
		if not espec.is_empty():
			evo_flyby_mult = maxf(1.0, float(espec.get("dmg_mult", 1.0)))
	var boss_mult: float = boss_ctrl.get_damage_mult_for_hit(hit_pos) if (boss_ctrl != null and boss_ctrl.is_active()) else 1.0
	var chip_dmg: int = maxi(
		1,
		int(roundf(float(BalanceConfigScript.LIGHTNING_FLYBY_DAMAGE) * maxf(1.0, ball.dmg_mult) * maxf(1.0, overcharge_dmg_mult) * evo_flyby_mult * boss_mult * maxf(1.0, elem_dmg_mult)))
	)
	var dmg_res: Dictionary = grid.damage_cell(cell, chip_dmg, false)
	var target_pos: Vector3 = dmg_res.get("pos", hit_pos)
	events.append({
		"type": "lightning_flyby",
		"from": ball.pos,
		"to": target_pos,
		"cell": cell,
		"ball_id": ball.id,
		"intensity": clampf(ball.speed / 28.0, 0.5, 1.5),
		"hit_source": ball.last_hit_source,
	})
	if bool(dmg_res.get("broken", false)):
		events.append({
			"type": "brick_break",
			"cell": cell,
			"pos": target_pos,
			"mat_id": int(dmg_res.get("mat_id", 0)),
			"color": dmg_res.get("color", Color(0.75, 0.55, 1.0)),
			"kind": int(dmg_res.get("kind", VoxelTypes.BrickKind.STANDARD)),
			"score": int(dmg_res.get("score", 100)),
			"audio_mat": int(dmg_res.get("audio_mat", VoxelTypes.AudioMaterial.STONE)),
			"source": "ball",
			"hit_source": ball.last_hit_source,
			"direct": false,
			"flyby": true,
			"ball_id": ball.id,
			"element": BalanceConfigScript.ELEM_LIGHTNING,
			"overcharged": false,
			"dmg_mult": ball.dmg_mult,
			"worker_shot": ball.worker_shot,
		})
	elif bool(dmg_res.get("hit", false)):
		events.append({
			"type": "brick_hit",
			"cell": cell,
			"pos": target_pos,
			"mat_id": int(dmg_res.get("mat_id", 0)),
			"kind": int(dmg_res.get("kind", VoxelTypes.BrickKind.STANDARD)),
			"hp_left": int(dmg_res.get("hp_left", 1)),
			"audio_mat": int(dmg_res.get("audio_mat", VoxelTypes.AudioMaterial.STONE)),
			"hit_source": ball.last_hit_source,
			"direct": false,
			"flyby": true,
			"ball_id": ball.id,
			"element": BalanceConfigScript.ELEM_LIGHTNING,
		})
	var unlocks_var: Variant = dmg_res.get("group_unlocks", [])
	if unlocks_var is Array:
		for gu_var: Variant in unlocks_var:
			if gu_var is Dictionary:
				events.append(gu_var as Dictionary)


static func _scan_lightning_flyby_gd(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	dt: float,
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	elem_dmg_mult: float = 1.0
) -> void:
	if ball.flyby_cooldown > 0.0:
		ball.flyby_cooldown = maxf(0.0, ball.flyby_cooldown - dt)
	if ball.element != BalanceConfigScript.ELEM_LIGHTNING or ball.flyby_cooldown > 0.0 or grid == null:
		return
	var rad: float = BalanceConfigScript.LIGHTNING_FLYBY_RADIUS
	var vs: float = grid.voxel_size
	var inv_vs: float = 1.0 / vs
	var orig: Vector3 = grid.origin
	var min_x: int = maxi(0, int(floor((ball.pos.x - rad - orig.x) * inv_vs)))
	var max_x: int = mini(grid.width - 1, int(floor((ball.pos.x + rad - orig.x) * inv_vs)))
	var min_y: int = maxi(1, int(floor((ball.pos.y - rad - orig.y) * inv_vs)))
	var max_y: int = mini(grid.height - 1, int(floor((ball.pos.y + rad - orig.y) * inv_vs)))
	var min_z: int = maxi(0, int(floor((ball.pos.z - rad - orig.z) * inv_vs)))
	var max_z: int = mini(grid.depth - 1, int(floor((ball.pos.z + rad - orig.z) * inv_vs)))
	if min_x > max_x or min_y > max_y or min_z > max_z:
		return

	var mats: PackedByteArray = grid.materials
	var kinds: PackedByteArray = VoxelPalettes._mat_kind
	var gw: int = grid.width
	var stride_z: int = gw * grid.height
	var best_d_sq: float = rad * rad
	var found: bool = false
	var best_cell := Vector3i.ZERO
	var best_pos := Vector3.ZERO

	for cz: int in range(min_z, max_z + 1):
		var wz: float = orig.z + (float(cz) + 0.5) * vs
		var dz: float = wz - ball.pos.z
		var dz_sq: float = dz * dz
		var z_off: int = cz * stride_z
		for cy: int in range(min_y, max_y + 1):
			var wy: float = orig.y + (float(cy) + 0.5) * vs
			var dy: float = wy - ball.pos.y
			var dyz_sq: float = dz_sq + dy * dy
			if dyz_sq >= best_d_sq:
				continue
			var row_off: int = z_off + cy * gw
			for cx: int in range(min_x, max_x + 1):
				var mid: int = mats[row_off + cx]
				if mid == 0:
					continue
				var k: int = kinds[mid]
				if k == VoxelTypes.BrickKind.INDESTRUCTIBLE or k == VoxelTypes.BrickKind.VAULT_GATE or k == VoxelTypes.BrickKind.BUMPER:
					continue
				var wx: float = orig.x + (float(cx) + 0.5) * vs
				var dx: float = wx - ball.pos.x
				var d_sq: float = dyz_sq + dx * dx
				if d_sq < best_d_sq:
					best_d_sq = d_sq
					best_cell = Vector3i(cx, cy, cz)
					best_pos = Vector3(wx, wy, wz)
					found = true

	if found:
		ball.flyby_cooldown = BalanceConfigScript.LIGHTNING_FLYBY_COOLDOWN
		_apply_lightning_flyby_shock(ball, grid, best_cell, best_pos, events, overcharge_dmg_mult, boss_ctrl, elem_dmg_mult)


static func _integrate_return_gravity(
	ball: VoxelTypes.BallState,
	eff_tempo: VoxelTypes.TempoConfig,
	dt: float,
	gravity_mult: float = 1.0
) -> void:
	if ball.vel.z <= 0.0:
		return
	var g_scale: float = clampf(gravity_mult, 0.25, 2.5)
	var base_g: float = ball.return_gravity if ball.return_gravity > 0.0 else eff_tempo.return_gravity
	var g_ret: float = maxf(1.0, base_g * g_scale)
	var cryo_scale: float = FROST_CRYO_BRAKE_MULT if ball.element == VoxelTypes.Element.FROST else 1.0
	ball.vel.y -= g_ret * (dt * cryo_scale)


static func _check_split_gate_crossing_gd(
	ball: VoxelTypes.BallState,
	disp: Vector3,
	split_gates: Array[VoxelTypes.SplitGateState],
	all_balls: Array[VoxelTypes.BallState],
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0
) -> void:
	if split_gates.is_empty() or ball.vel.z >= -0.5 or ball.split_gen != 0:
		return
	var r: float = ball.radius
	var pad := Vector3(r, r, r)
	for g: VoxelTypes.SplitGateState in split_gates:
		if g == null or not g.active:
			continue
		if segment_intersects_aabb(ball.pos, disp, g.pos - g.half_extents - pad, g.pos + g.half_extents + pad):
			ball.split_gen = 1
			_handle_split_gate_crossing(ball, g.pos, g.id, split_gates, all_balls, events, overcharge_dmg_mult)
			return


static func _sweep_court_bounds(
	start: Vector3,
	disp: Vector3,
	r: float,
	cmin: Vector3,
	cmax: Vector3,
	grid_max_z: float,
	hit: _SweepHit
) -> void:
	if disp.x < -1e-8:
		var lim: float = cmin.x + r
		var t_w: float = (lim - start.x) / disp.x
		if t_w <= 0.0 and start.x <= lim + SURFACE_EPSILON:
			t_w = 0.0
		if t_w >= 0.0 and t_w <= 1.0 and t_w < hit.t:
			hit.t = t_w; hit.type = HIT_WALL; hit.nx = 1.0; hit.ny = 0.0; hit.nz = 0.0

	if disp.x > 1e-8:
		var lim: float = cmax.x - r
		var t_w: float = (lim - start.x) / disp.x
		if t_w <= 0.0 and start.x >= lim - SURFACE_EPSILON:
			t_w = 0.0
		if t_w >= 0.0 and t_w <= 1.0 and t_w < hit.t:
			hit.t = t_w; hit.type = HIT_WALL; hit.nx = -1.0; hit.ny = 0.0; hit.nz = 0.0

	if disp.y < -1e-8:
		var apron_lim: float = VoxelTypes.APRON_GROUND_Y + r
		var t_apron: float = (apron_lim - start.y) / disp.y
		if t_apron <= 0.0 and start.y <= apron_lim + SURFACE_EPSILON and start.z > grid_max_z - r:
			t_apron = 0.0
		if t_apron >= 0.0 and t_apron <= 1.0 and t_apron < hit.t:
			if start.z + disp.z * t_apron > grid_max_z - r:
				hit.t = t_apron; hit.type = HIT_WALL; hit.nx = 0.0; hit.ny = 1.0; hit.nz = 0.0

		var floor_lim: float = cmin.y + r
		var t_w: float = (floor_lim - start.y) / disp.y
		if t_w <= 0.0 and start.y <= floor_lim + SURFACE_EPSILON:
			t_w = 0.0
		if t_w >= 0.0 and t_w <= 1.0 and t_w < hit.t:
			hit.t = t_w; hit.type = HIT_WALL; hit.nx = 0.0; hit.ny = 1.0; hit.nz = 0.0

	if disp.y > 1e-8:
		var lim: float = cmax.y - r
		var t_w: float = (lim - start.y) / disp.y
		if t_w <= 0.0 and start.y >= lim - SURFACE_EPSILON:
			t_w = 0.0
		if t_w >= 0.0 and t_w <= 1.0 and t_w < hit.t:
			hit.t = t_w; hit.type = HIT_WALL; hit.nx = 0.0; hit.ny = -1.0; hit.nz = 0.0

	if disp.z < -1e-8:
		var lim: float = cmin.z + r
		var t_w: float = (lim - start.z) / disp.z
		if t_w <= 0.0 and start.z <= lim + SURFACE_EPSILON:
			t_w = 0.0
		if t_w >= 0.0 and t_w <= 1.0 and t_w < hit.t:
			hit.t = t_w; hit.type = HIT_WALL; hit.nx = 0.0; hit.ny = 0.0; hit.nz = 1.0

	if disp.z > 1e-8:
		var lim: float = cmax.z
		var t_m: float = (lim - start.z) / disp.z
		if t_m <= 0.0 and start.z >= lim:
			t_m = 0.0
		if t_m >= 0.0 and t_m <= 1.0 and t_m < hit.t:
			hit.t = t_m; hit.type = HIT_MISS; hit.nx = 0.0; hit.ny = 0.0; hit.nz = -1.0


static func _sweep_voxel_grid(
	grid: VoxelGrid,
	start: Vector3,
	disp: Vector3,
	r: float,
	hit: _SweepHit
) -> void:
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

	var span_cells: int = (max_x - min_x + 1) * (max_y - min_y + 1) * (max_z - min_z + 1)
	if span_cells > LONG_SWEEP_CELL_THRESHOLD:
		_sweep_voxels_dda(grid, start, disp, r, pad, min_x, max_x, min_y, max_y, min_z, max_z, hit)
	else:
		_sweep_voxels_strided(grid, start, disp, r, min_x, max_x, min_y, max_y, min_z, max_z, hit)


static func _sweep_voxels_dda(
	grid: VoxelGrid,
	start: Vector3,
	disp: Vector3,
	r: float,
	pad: float,
	min_x: int,
	max_x: int,
	min_y: int,
	max_y: int,
	min_z: int,
	max_z: int,
	hit: _SweepHit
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

	var t_max_x: float = INF
	var t_delta_x: float = INF
	if step_x != 0:
		t_max_x = (orig.x + float(ray_cx + (1 if step_x > 0 else 0)) * vs - start.x) * inv_dx
		t_delta_x = absf(vs * inv_dx)

	var t_max_y: float = INF
	var t_delta_y: float = INF
	if step_y != 0:
		t_max_y = (orig.y + float(ray_cy + (1 if step_y > 0 else 0)) * vs - start.y) * inv_dy
		t_delta_y = absf(vs * inv_dy)

	var t_max_z: float = INF
	var t_delta_z: float = INF
	if step_z != 0:
		t_max_z = (orig.z + float(ray_cz + (1 if step_z > 0 else 0)) * vs - start.z) * inv_dz
		t_delta_z = absf(vs * inv_dz)

	# Unclamped Manhattan span so rays starting outside the grid (e.g. forecourt apron)
	# never exhaust their DDA step budget in empty air before entering the voxel volume.
	var max_dda_steps: int = absi(end_cx - ray_cx) + absi(end_cy - ray_cy) + absi(end_cz - ray_cz) + 8
	var t_slack: float = (r * 1.7320508 + 0.01) / maxf(1e-5, disp.length())
	var t_curr: float = 0.0
	var last_axis: int = -1

	for _dda_step: int in range(max_dda_steps):
		if t_curr > 1.0:
			break
		if hit.type == HIT_VOXEL and t_curr - t_slack > hit.t + 1e-5:
			break

		var bx0: int = maxi(min_x, ray_cx - pad_cells)
		var bx1: int = mini(max_x, ray_cx + pad_cells)
		var by0: int = maxi(min_y, ray_cy - pad_cells)
		var by1: int = mini(max_y, ray_cy + pad_cells)
		var bz0: int = maxi(min_z, ray_cz - pad_cells)
		var bz1: int = mini(max_z, ray_cz + pad_cells)

		if last_axis == 0:
			var lead_x: int = ray_cx + step_x * pad_cells
			bx0 = lead_x
			bx1 = lead_x if (lead_x >= min_x and lead_x <= max_x) else lead_x - 1
		elif last_axis == 1:
			var lead_y: int = ray_cy + step_y * pad_cells
			by0 = lead_y
			by1 = lead_y if (lead_y >= min_y and lead_y <= max_y) else lead_y - 1
		elif last_axis == 2:
			var lead_z: int = ray_cz + step_z * pad_cells
			bz0 = lead_z
			bz1 = lead_z if (lead_z >= min_z and lead_z <= max_z) else lead_z - 1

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


static func _sweep_voxels_strided(
	grid: VoxelGrid,
	start: Vector3,
	disp: Vector3,
	r: float,
	min_x: int,
	max_x: int,
	min_y: int,
	max_y: int,
	min_z: int,
	max_z: int,
	hit: _SweepHit
) -> void:
	var inv_dx: float = 1.0 / disp.x if absf(disp.x) >= 1e-8 else 0.0
	var inv_dy: float = 1.0 / disp.y if absf(disp.y) >= 1e-8 else 0.0
	var inv_dz: float = 1.0 / disp.z if absf(disp.z) >= 1e-8 else 0.0
	_test_voxel_box(grid, start, disp, r, inv_dx, inv_dy, inv_dz, min_x, max_x, min_y, max_y, min_z, max_z, hit)


static func _test_voxel_box(
	grid: VoxelGrid,
	start: Vector3,
	disp: Vector3,
	r: float,
	inv_dx: float,
	inv_dy: float,
	inv_dz: float,
	bx0: int,
	bx1: int,
	by0: int,
	by1: int,
	bz0: int,
	bz1: int,
	hit: _SweepHit
) -> void:
	var mats: PackedByteArray = grid.materials
	var gw: int = grid.width
	var gh: int = grid.height
	var gd: int = grid.depth
	var stride_z: int = gw * gh
	var vs: float = grid.voxel_size
	var half_vs: float = vs * 0.5
	var orig: Vector3 = grid.origin
	var abs_dx: float = absf(disp.x)
	var abs_dy: float = absf(disp.y)
	var abs_dz: float = absf(disp.z)

	var z_start: int = bz0 if disp.z >= 0.0 else bz1
	var z_end: int = (bz1 + 1) if disp.z >= 0.0 else (bz0 - 1)
	var z_step: int = 1 if disp.z >= 0.0 else -1
	var y_start: int = by0 if disp.y >= 0.0 else by1
	var y_end: int = (by1 + 1) if disp.y >= 0.0 else (by0 - 1)
	var y_step: int = 1 if disp.y >= 0.0 else -1
	var x_start: int = bx0 if disp.x >= 0.0 else bx1
	var x_end: int = (bx1 + 1) if disp.x >= 0.0 else (bx0 - 1)
	var x_step: int = 1 if disp.x >= 0.0 else -1

	var cz: int = z_start
	while cz != z_end:
		var vz_min: float = orig.z + float(cz) * vs - r
		var vz_max: float = vz_min + vs + r + r
		var tz_enter: float = -INF
		var tz_exit: float = INF
		var nz_slab: float = 0.0
		if abs_dz < 1e-8:
			if start.z < vz_min or start.z > vz_max:
				cz += z_step
				continue
		else:
			var tz1: float = (vz_min - start.z) * inv_dz
			var tz2: float = (vz_max - start.z) * inv_dz
			if tz1 <= tz2:
				tz_enter = tz1; tz_exit = tz2; nz_slab = -1.0
			else:
				tz_enter = tz2; tz_exit = tz1; nz_slab = 1.0
			if tz_exit < 0.0 or tz_enter > hit.t + 1e-5 or tz_enter > 1.0:
				cz += z_step
				continue

		var z_off: int = cz * stride_z
		var cy: int = y_start
		while cy != y_end:
			var vy_min: float = orig.y + float(cy) * vs - r
			var vy_max: float = vy_min + vs + r + r
			var tyz_enter: float = tz_enter
			var tyz_exit: float = tz_exit
			var nyz_axis: int = 2
			var nyz_sign: float = nz_slab
			if abs_dy < 1e-8:
				if start.y < vy_min or start.y > vy_max:
					cy += y_step
					continue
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
					cy += y_step
					continue

			var row_off: int = z_off + cy * gw
			var cx: int = x_start
			while cx != x_end:
				var cell_idx: int = row_off + cx
				if mats[cell_idx] != 0:
					_test_single_voxel(
						cx, cy, cz, cell_idx, gw, gh, gd, stride_z,
						orig, vs, half_vs, r, start, disp, abs_dx, inv_dx,
						tyz_enter, tyz_exit, nyz_axis, nyz_sign,
						vy_min, vy_max, vz_min, vz_max, mats, hit
					)
				cx += x_step
			cy += y_step
		cz += z_step


static func _test_single_voxel(
	cx: int, cy: int, cz: int, cell_idx: int,
	gw: int, gh: int, gd: int, stride_z: int,
	orig: Vector3, vs: float, half_vs: float, r: float,
	start: Vector3, disp: Vector3, abs_dx: float, inv_dx: float,
	tyz_enter: float, tyz_exit: float, nyz_axis: int, nyz_sign: float,
	vy_min: float, vy_max: float, vz_min: float, vz_max: float,
	mats: PackedByteArray, hit: _SweepHit
) -> void:
	var vx_min: float = orig.x + float(cx) * vs - r
	var vx_max: float = vx_min + vs + r + r
	var t_enter: float = tyz_enter
	var t_exit: float = tyz_exit
	var n_axis: int = nyz_axis
	var n_sign: float = nyz_sign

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

	var t_hit: float
	var hnx: float = 0.0
	var hny: float = 0.0
	var hnz: float = 0.0

	if t_enter >= 0.0:
		if t_enter > hit.t + 1e-5:
			return
		t_hit = t_enter
		if n_axis == 0:
			hnx = n_sign
			if (hnx < 0.0 and cx > 0 and mats[cell_idx - 1] != 0) or (hnx > 0.0 and cx + 1 < gw and mats[cell_idx + 1] != 0):
				return
			if disp.x * hnx >= 0.0:
				return
		elif n_axis == 1:
			hny = n_sign
			if (hny < 0.0 and cy > 0 and mats[cell_idx - gw] != 0) or (hny > 0.0 and cy + 1 < gh and mats[cell_idx + gw] != 0):
				return
			if disp.y * hny >= 0.0:
				return
		else:
			hnz = n_sign
			if (hnz < 0.0 and cz > 0 and mats[cell_idx - stride_z] != 0) or (hnz > 0.0 and cz + 1 < gd and mats[cell_idx + stride_z] != 0):
				return
			if disp.z * hnz >= 0.0:
				return
	else:
		if 0.0 > hit.t + 1e-5:
			return
		t_hit = 0.0
		var best_d: float = INF
		if disp.x > 0.0 and (cx == 0 or mats[cell_idx - 1] == 0):
			var d0: float = absf(start.x - vx_min)
			if d0 < best_d:
				best_d = d0; hnx = -1.0; hny = 0.0; hnz = 0.0
		if disp.x < 0.0 and (cx + 1 >= gw or mats[cell_idx + 1] == 0):
			var d1: float = absf(vx_max - start.x)
			if d1 < best_d:
				best_d = d1; hnx = 1.0; hny = 0.0; hnz = 0.0
		if disp.y > 0.0 and (cy == 0 or mats[cell_idx - gw] == 0):
			var d2: float = absf(start.y - vy_min)
			if d2 < best_d:
				best_d = d2; hnx = 0.0; hny = -1.0; hnz = 0.0
		if disp.y < 0.0 and (cy + 1 >= gh or mats[cell_idx + gw] == 0):
			var d3: float = absf(vy_max - start.y)
			if d3 < best_d:
				best_d = d3; hnx = 0.0; hny = 1.0; hnz = 0.0
		if disp.z > 0.0 and (cz == 0 or mats[cell_idx - stride_z] == 0):
			var d4: float = absf(start.z - vz_min)
			if d4 < best_d:
				best_d = d4; hnx = 0.0; hny = 0.0; hnz = -1.0
		if disp.z < 0.0 and (cz + 1 >= gd or mats[cell_idx + stride_z] == 0):
			var d5: float = absf(vz_max - start.z)
			if d5 < best_d:
				best_d = d5; hnx = 0.0; hny = 0.0; hnz = 1.0
		if best_d == INF:
			return

	var hpx: float = start.x + disp.x * t_hit - (orig.x + float(cx) * vs + half_vs)
	var hpy: float = start.y + disp.y * t_hit - (orig.y + float(cy) * vs + half_vs)
	var hpz: float = start.z + disp.z * t_hit - (orig.z + float(cz) * vs + half_vs)
	var center_dist_sq: float = hpx * hpx + hpy * hpy + hpz * hpz
	if t_hit < hit.t - 1e-5 or (
		absf(t_hit - hit.t) <= 1e-5
		and hit.type == HIT_VOXEL
		and center_dist_sq < hit.center_dist_sq
	):
		hit.t = t_hit
		hit.type = HIT_VOXEL
		hit.nx = hnx; hit.ny = hny; hit.nz = hnz
		hit.cx = cx; hit.cy = cy; hit.cz = cz
		hit.center_dist_sq = center_dist_sq


static func _apply_forecourt_hop_velocity(
	ball: VoxelTypes.BallState,
	reflected: Vector3,
	eff_tempo: VoxelTypes.TempoConfig,
	gravity_mult: float = 1.0
) -> void:
	var g_scale: float = clampf(gravity_mult, 0.25, 2.5)
	var g_hop: float = maxf(1.0, eff_tempo.return_gravity * g_scale)
	ball.return_gravity = (g_hop / g_scale) if absf(g_scale - 1.0) > 1e-4 else g_hop
	var vy_min: float = sqrt(2.0 * g_hop * maxf(0.45, FORECOURT_HOP_APEX_MIN - ball.pos.y))
	var vy_max: float = sqrt(2.0 * g_hop * maxf(0.85, FORECOURT_HOP_APEX_MAX - ball.pos.y))
	reflected.y = clampf(absf(reflected.y) * 0.80, vy_min, vy_max)
	reflected.z = maxf(reflected.z, MIN_RETURN_VZ)
	ball.vel = reflected
	ball.speed = ball.vel.length()


static func _resolve_wall_bounce(
	ball: VoxelTypes.BallState,
	hit: _SweepHit,
	fc_z: float,
	player_pos: Vector3,
	eff_tempo: VoxelTypes.TempoConfig,
	grid: VoxelGrid,
	events: Array[Dictionary],
	gravity_mult: float = 1.0
) -> bool:
	var best_normal := Vector3(hit.nx, hit.ny, hit.nz)
	var prev_vz: float = ball.vel.z
	var is_forecourt_ground: bool = (hit.ny > 0.5 and ball.pos.z >= fc_z and prev_vz > 0.0)
	if is_forecourt_ground:
		ball.forecourt_bounces += 1
		if ball.forecourt_bounces >= 2:
			ball.active = false
			if not ball.is_split_echo:
				events.append({
					"type": "ball_missed",
					"pos": ball.pos,
					"ball_id": ball.id,
					"reason": "double_bounce",
					"recycle": true,
				})
			return false

	ball.pos += best_normal * SURFACE_EPSILON
	var reflected: Vector3 = ball.vel.bounce(best_normal)
	if is_forecourt_ground:
		_apply_forecourt_hop_velocity(ball, reflected, eff_tempo, gravity_mult)
	elif reflected.z > 0.0:
		ball.split_gen = 0
		if not ball.meteor:
			ball.impact_tier = 0
		ball.vel = reflected
		if prev_vz <= 0.0 or ball.pos.z < fc_z:
			calibrate_return_velocity(ball, player_pos, eff_tempo, 1.0, grid, gravity_mult)
		else:
			ball.vel.z = maxf(ball.vel.z, MIN_RETURN_VZ)
			ball.speed = ball.vel.length()
	else:
		ball.vel = enforce_speed_and_min_vz(reflected, ball.speed)

	events.append({
		"type": "wall_bounce",
		"pos": ball.pos,
		"normal": best_normal,
		"ball_id": ball.id,
		"forecourt_hop": is_forecourt_ground,
	})
	if is_forecourt_ground:
		events.append({
			"type": "forecourt_hop",
			"pos": ball.pos,
			"ball_id": ball.id,
		})
	return true


static func _resolve_voxel_bounce(
	ball: VoxelTypes.BallState,
	hit: _SweepHit,
	fc_z: float,
	player_pos: Vector3,
	eff_tempo: VoxelTypes.TempoConfig,
	grid: VoxelGrid,
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0,
	crater_radius_mult: float = 1.0,
	gravity_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	prestige_combat: Vector4 = Vector4(1.0, 0.0, 2.5, 1.0)
) -> bool:
	var best_cell := Vector3i(hit.cx, hit.cy, hit.cz)
	var best_normal := Vector3(hit.nx, hit.ny, hit.nz)
	var prev_vz: float = ball.vel.z
	var is_forecourt_voxel_floor: bool = (hit.ny > 0.5 and ball.pos.z >= fc_z and prev_vz > 0.0)
	if ball.pos.z < fc_z:
		ball.forecourt_bounces = 0

	var dmg_res: Dictionary = _apply_voxel_hit_events(
		ball,
		grid,
		best_cell,
		ball.pos,
		events,
		overcharge_dmg_mult,
		best_normal,
		ball.vel,
		crater_radius_mult,
		boss_ctrl,
		prestige_combat
	)
	var broken: bool = bool(dmg_res.get("broken", false))
	var hit_kind: int = int(dmg_res.get("kind", VoxelTypes.BrickKind.STANDARD))

	if is_forecourt_voxel_floor and not broken:
		ball.forecourt_bounces += 1
		if ball.forecourt_bounces >= 2:
			ball.active = false
			if not ball.is_split_echo:
				events.append({
					"type": "ball_missed",
					"pos": ball.pos,
					"ball_id": ball.id,
					"reason": "double_bounce",
					"recycle": true,
				})
			return false

	if broken and ball.pierce_charges > 0:
		ball.pierce_charges -= 1
		if ball.pierce_charges <= 0:
			ball.meteor = false
		ball.pos += ball.vel.normalized() * SURFACE_EPSILON
		return true

	var bounce_normal: Vector3 = best_normal
	if hit_kind == VoxelTypes.BrickKind.MAGMA_SLAG and not broken and ball.element != VoxelTypes.Element.FROST:
		var h: int = (hit.cx * 73856093) ^ (hit.cy * 19349663) ^ (hit.cz * 83492791)
		var jitter_x: float = (float(h & 31) / 31.0 - 0.5) * 0.36
		var jitter_y: float = (float((h >> 5) & 31) / 31.0 - 0.5) * 0.28
		bounce_normal = (best_normal + Vector3(jitter_x, jitter_y, 0.0)).normalized()

	ball.pos += best_normal * SURFACE_EPSILON
	var reflected: Vector3 = ball.vel.bounce(bounce_normal)

	var ret_boost: float = 1.0
	if hit_kind == VoxelTypes.BrickKind.BUMPER:
		if reflected.z <= 0.0:
			ball.speed = minf(ball.speed * BUMPER_SPEED_MULT, MAX_BALL_SPEED)
		else:
			ret_boost = BUMPER_RETURN_BOOST_MULT

	if is_forecourt_voxel_floor:
		_apply_forecourt_hop_velocity(ball, reflected, eff_tempo, gravity_mult)
		events.append({
			"type": "forecourt_hop",
			"pos": ball.pos,
			"ball_id": ball.id,
		})
	elif reflected.z > 0.0:
		ball.split_gen = 0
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
	return true


static func _clamp_and_normalize_ball(
	ball: VoxelTypes.BallState,
	cmin: Vector3,
	cmax: Vector3,
	grid_max_z: float,
	any_bounce: bool
) -> void:
	var r: float = ball.radius
	var min_floor_y: float = (VoxelTypes.APRON_GROUND_Y + r) if ball.pos.z > grid_max_z else (cmin.y + r)
	ball.pos.x = clampf(ball.pos.x, cmin.x + r, cmax.x - r)
	ball.pos.y = clampf(ball.pos.y, min_floor_y, cmax.y - r)
	ball.pos.z = maxf(ball.pos.z, cmin.z + r)
	if ball.vel.z <= 0.0:
		if (
			any_bounce
			or absf(ball.vel.z) < SIN_MIN_VZ_ANGLE * ball.speed - 1e-4
			or absf(ball.vel.length_squared() - ball.speed * ball.speed) > 1e-3
		):
			ball.vel = enforce_speed_and_min_vz(ball.vel, ball.speed)
	else:
		if ball.vel.z < MIN_RETURN_VZ:
			ball.vel.z = MIN_RETURN_VZ
		ball.speed = ball.vel.length()


static func segment_intersects_aabb(
	start: Vector3,
	disp: Vector3,
	bmin: Vector3,
	bmax: Vector3
) -> bool:
	var t_min: float = 0.0
	var t_max: float = 1.0

	if absf(disp.x) < 1e-8:
		if start.x < bmin.x or start.x > bmax.x:
			return false
	else:
		var inv_x: float = 1.0 / disp.x
		var tx1: float = (bmin.x - start.x) * inv_x
		var tx2: float = (bmax.x - start.x) * inv_x
		if tx1 > tx2:
			var tmp: float = tx1; tx1 = tx2; tx2 = tmp
		if tx1 > t_min:
			t_min = tx1
		if tx2 < t_max:
			t_max = tx2
		if t_min > t_max:
			return false

	if absf(disp.y) < 1e-8:
		if start.y < bmin.y or start.y > bmax.y:
			return false
	else:
		var inv_y: float = 1.0 / disp.y
		var ty1: float = (bmin.y - start.y) * inv_y
		var ty2: float = (bmax.y - start.y) * inv_y
		if ty1 > ty2:
			var tmp: float = ty1; ty1 = ty2; ty2 = tmp
		if ty1 > t_min:
			t_min = ty1
		if ty2 < t_max:
			t_max = ty2
		if t_min > t_max:
			return false

	if absf(disp.z) < 1e-8:
		if start.z < bmin.z or start.z > bmax.z:
			return false
	else:
		var inv_z: float = 1.0 / disp.z
		var tz1: float = (bmin.z - start.z) * inv_z
		var tz2: float = (bmax.z - start.z) * inv_z
		if tz1 > tz2:
			var tmp: float = tz1; tz1 = tz2; tz2 = tmp
		if tz1 > t_min:
			t_min = tz1
		if tz2 < t_max:
			t_max = tz2
		if t_min > t_max:
			return false

	return t_max >= 0.0 and t_min <= 1.0
