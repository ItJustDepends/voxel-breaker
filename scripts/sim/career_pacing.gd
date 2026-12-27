extends RefCounted

# Career-only starting equipment. Prestige keeps full-size impacts from the first pitch.
var core_drought := 0.0
var last_cores := -1
var salvage_clock := 0.0
var dry_time := 0.0
var last_structure := -1

func reset() -> void:
	core_drought = 0.0
	last_cores = -1
	salvage_clock = 0.0
	dry_time = 0.0
	last_structure = -1

# Replay applies the same damage curve as the career that recorded it.
static func _career(sim: Variant) -> bool:
	return sim.temporary_mode_id == 0 and not sim.is_daily_challenge_active() and not sim.trials.active


func radius_scale(sim: Variant) -> float:
	if sim.stage_number > 6 or sim.economy.total_ascensions > 0 or not _career(sim):
		return 1.0
	var upg_crater: int = int(sim.economy.get_level("upg_crater_radius"))
	var upg_dmg: int = int(sim.economy.get_level("upg_ball_dmg"))
	var upg_chg: int = int(sim.economy.get_level("upg_charge_swing"))
	var upg_boost: float = 0.05 * float(upg_crater) + 0.02 * float(upg_dmg) + 0.025 * float(upg_chg)
	var base := 0.15 + 0.04 * float(maxi(0, sim.stage_number - 1)) + upg_boost
	var assist := 0.16 * smoothstep(60.0, 120.0, core_drought) + 0.34 * smoothstep(130.0, 210.0, core_drought)
	return minf(1.0, base + assist)

static func reward_scale(sim: Variant) -> float:
	if sim.stage_number > 4 or sim.economy.total_ascensions > 0 or not _career(sim):
		return 1.0
	return 0.16 + 0.15 * float(sim.stage_number - 1)

func after_physics(sim: Variant, dt: float, had_ball: bool) -> void:
	if sim.phase != VoxelTypes.GamePhase.PLAYING or not _career(sim):
		return
	# Expiring split balls and trial pitches do not emit ball_missed.
	if had_ball and sim.active_ball_count == 0 and sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) == 0:
		sim._reset_ball_for_serve()
		sim.phase = VoxelTypes.GamePhase.SERVE
	if sim.stage_number > 2 or sim.grid.remaining_cores <= 1 or sim.economy.total_ascensions > 0:
		return
	if last_cores != sim.grid.remaining_cores:
		last_cores = sim.grid.remaining_cores
		core_drought = 0.0
	core_drought += dt
	var left: int = sim.grid.remaining_structure_voxels
	# Sweep up residual scrap while the player is working the first site.
	# Only bridge low-income intervals before the first permanent hire.
	if sim.stage_number == 1 and sim.economy.get_total_crew_count() == 0 and left < sim.grid.building_voxels_initial:
		salvage_clock += dt
		if salvage_clock >= 1.0:
			salvage_clock -= 1.0
			var reserve := maxf(0.0, 6000.0 - float(sim.economy.lifetime_scrap))
			var gap := clampf(110.0 - float(sim.economy.ema_scrap_per_sec), 0.0, reserve)
			if gap > 0.0:
				sim.economy.ledger.grant_raw("scrap", gap, "salvage")
	if last_structure < 0 or left < last_structure - 8:
		last_structure = left
		dry_time = 0.0
		return
	dry_time += dt
	var no_crew: bool = sim.economy.get_total_crew_count() == 0
	var dry_req: float = 9.0 if no_crew else 16.0
	var drought_req: float = 45.0 if no_crew else 70.0
	if dry_time < dry_req and core_drought < drought_req:
		return
	var targets: Array[Vector3] = sim.grid.get_core_world_positions()
	if targets.is_empty():
		return
	var aim := targets[int(core_drought / 15.0) % targets.size()]
	var steer_rate: float = 3.0 if no_crew else 1.9
	for ball in sim.balls:
		if not ball.active or (not no_crew and ball.worker_shot) or ball.vel.z > -2.0 or ball.pos.z <= aim.z + 1.2:
			continue
		var speed: float = ball.vel.length()
		var direction: Vector3 = ball.vel / speed
		ball.vel = direction.slerp((aim - ball.pos).normalized(), minf(1.0, dt * steer_rate)) * speed
