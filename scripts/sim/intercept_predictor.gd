class_name InterceptPredictor
extends RefCounted

## Return-only 3D landing-zone, first-hop, TTI cue & trajectory arc predictor.
## Integrates the exact same Newtonian return parabola + 1-hop forecourt bounce
## as SweptPhysics with zero Node dependencies and zero strong back-refs.

const TTI_CUE_THRESHOLD: float = 0.16
const SWEET_IMMINENT_THRESHOLD: float = 0.14
const RETURN_ARC_SAMPLES: int = 16

var _tti_cue_fired: bool = false


func reset_tti_cue() -> void:
	_tti_cue_fired = false


func clear_projection(sim: Variant) -> void:
	_tti_cue_fired = false
	sim.time_to_impact = -1.0
	sim.sweet_spot_imminent = false
	sim.has_first_hop = false
	if not sim.return_arc_points.is_empty():
		sim.return_arc_points.clear()
	if not sim.secondary_return_points.is_empty():
		sim.secondary_return_points.clear()


func update(sim: Variant, out_events: Array[Dictionary]) -> void:
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(sim.plot_tier)
	var z_target: float = clampf(sim.player.state.pos.z - 0.85, pspec.player_min_z + 0.8, pspec.player_max_z - 0.8)
	var cmin: Vector3 = sim._court_min()
	var cmax: Vector3 = sim._court_max()

	sim.secondary_return_points.clear()
	var best_ball: VoxelTypes.BallState = _select_primary_returning_ball(sim, z_target, cmin, cmax)

	if sim.phase != VoxelTypes.GamePhase.PLAYING or best_ball == null:
		sim.time_to_impact = -1.0
		sim.sweet_spot_imminent = false
		sim.has_first_hop = false
		if not sim.return_arc_points.is_empty():
			sim.return_arc_points.clear()
		var any_returning: bool = false
		for b: VoxelTypes.BallState in sim.balls:
			if b.active and b.vel.z > 0.5:
				any_returning = true
				break
		if not any_returning:
			_tti_cue_fired = false
		return

	_collect_secondary_dots(sim, best_ball, z_target, cmin, cmax)
	var res: Dictionary = _integrate_return_parabola(sim, best_ball, z_target, pspec, cmin, cmax)
	var px: float = float(res["px"])
	var py: float = float(res["py"])
	var recorded_pts: PackedVector3Array = res["recorded_pts"]

	sim.time_to_impact = maxf(0.0, float(res["elapsed_t"]))
	sim.projected_intercept = Vector2(px, py)
	sim.projected_intercept_3d = Vector3(px, py, z_target)

	var g_y: float = VoxelTypes.APRON_GROUND_Y
	if z_target <= -3.0:
		g_y = sim.grid.sample_ground_y(px, z_target, py + 1.5)
	sim.landing_ground_pos = Vector3(px, g_y, z_target)

	_resample_arc(recorded_pts, sim.projected_intercept_3d, sim.return_arc_points)

	var sweet_cue_win: float = maxf(SWEET_IMMINENT_THRESHOLD, sim.tempo.sweet_spot_window * 2.0)
	sim.sweet_spot_imminent = (sim.time_to_impact >= 0.0 and sim.time_to_impact <= sweet_cue_win)
	if not _tti_cue_fired and sim.time_to_impact <= maxf(TTI_CUE_THRESHOLD, sweet_cue_win + 0.04):
		_tti_cue_fired = true
		out_events.append({
			"type": "tti_cue",
			"tti": sim.time_to_impact,
			"pos": sim.projected_intercept_3d,
		})


func _select_primary_returning_ball(
	sim: Variant,
	z_target: float,
	cmin: Vector3,
	cmax: Vector3
) -> VoxelTypes.BallState:
	var best_ball: VoxelTypes.BallState = null
	var best_score: float = INF
	var player_x: float = sim.player.state.pos.x
	for b: VoxelTypes.BallState in sim.balls:
		if not b.active or b.vel.z <= 0.5 or b.pos.z >= z_target:
			continue
		var cryo_m: float = SweptPhysics.FROST_CRYO_BRAKE_MULT if b.element == VoxelTypes.Element.FROST else 1.0
		var eff_vz: float = b.vel.z * cryo_m
		var est_tti: float = (z_target - b.pos.z) / maxf(0.5, eff_vz)
		var est_x: float = clampf(b.pos.x + b.vel.x * (est_tti * cryo_m), cmin.x + b.radius, cmax.x - b.radius)
		var dist_p: float = absf(est_x - player_x)
		var prio_score: float = est_tti + dist_p * 0.06 - (2.5 if b.reserved_for_player else 0.0)
		if est_tti >= 0.0 and prio_score < best_score:
			best_score = prio_score
			best_ball = b
	return best_ball


func _collect_secondary_dots(
	sim: Variant,
	best_ball: VoxelTypes.BallState,
	z_target: float,
	cmin: Vector3,
	cmax: Vector3
) -> void:
	for b: VoxelTypes.BallState in sim.balls:
		if sim.secondary_return_points.size() >= 3:
			break
		if not b.active or b == best_ball or b.vel.z <= 0.5 or b.pos.z >= z_target:
			continue
		var s_tti: float = (z_target - b.pos.z) / maxf(1.0, b.vel.z)
		var sx: float = clampf(b.pos.x + b.vel.x * s_tti, cmin.x + b.radius, cmax.x - b.radius)
		sim.secondary_return_points.append(Vector3(sx, VoxelTypes.APRON_GROUND_Y + 0.04, z_target))


func _integrate_return_parabola(
	sim: Variant,
	best_ball: VoxelTypes.BallState,
	z_target: float,
	pspec: VoxelTypes.PlotTierSpec,
	cmin: Vector3,
	cmax: Vector3
) -> Dictionary:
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
	var sim_bounces: int = best_ball.forecourt_bounces
	var recorded_pts := PackedVector3Array()
	recorded_pts.append(best_ball.pos)
	sim.has_first_hop = false

	for _s: int in range(520):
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
				if sim_bounces == 1 and not sim.has_first_hop:
					var hop_gy: float = sim.grid.sample_ground_y(px, pz, 4.0) if pz <= -3.0 else VoxelTypes.APRON_GROUND_Y
					sim.first_hop_pos = Vector3(px, hop_gy, pz)
					sim.has_first_hop = true
				g = maxf(1.0, sim.tempo.return_gravity)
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

	return {
		"px": px,
		"py": py,
		"elapsed_t": elapsed_t,
		"recorded_pts": recorded_pts,
	}


static func _resample_arc(
	recorded_pts: PackedVector3Array,
	fallback_pt: Vector3,
	out_arc: PackedVector3Array
) -> void:
	var n_rec: int = recorded_pts.size()
	out_arc.resize(RETURN_ARC_SAMPLES)
	if n_rec <= 1:
		for k: int in range(RETURN_ARC_SAMPLES):
			out_arc[k] = fallback_pt
		return
	var inv_arc: float = float(n_rec - 1) / float(RETURN_ARC_SAMPLES - 1)
	for k: int in range(RETURN_ARC_SAMPLES):
		var fidx: float = float(k) * inv_arc
		var i0: int = mini(n_rec - 1, int(floor(fidx)))
		var i1: int = mini(n_rec - 1, i0 + 1)
		out_arc[k] = recorded_pts[i0].lerp(recorded_pts[i1], fidx - float(i0))
