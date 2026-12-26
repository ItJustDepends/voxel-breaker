class_name ManagerModeController
extends RefCounted

## Milestone 23 — Release 23A: Dedicated Manager Mode Controller.
## Provides seamless Slugger <-> Manager mode switching with relaxed automated serving,
## calm intercept tracking, and automatic batting that NEVER triggers SpeedControlSystem's
## manual-batting slowdown (preserving full 1.5x-4.0x management speed!).
## Pure RefCounted simulation module (zero Node or rendering dependencies).

enum PlayMode {
	SLUGGER = 0,
	MANAGER = 1,
}

# Talent is derived from owned equipment and crew, never a second save ledger.
const TRAINING_CAP := 24.0
var training := 0.0
var _attempt := 0
var _precision := false
var _unproductive := 0.0
var _last_remaining := -1

static func training_for(economy: Variant) -> float:
	var points: float = 2.0 * economy.get_total_crew_count() + 6.0 * economy.total_ascensions
	points += economy.get_level("upg_ball_dmg") + economy.get_level("upg_max_balls") + economy.get_level("upg_charge_swing")
	return clampf(points / TRAINING_CAP, 0.0, 1.0)


func _plan_shot() -> void:
	# A low-discrepancy sequence gives repeatable coverage without consuming the simulation RNG.
	_attempt += 1
	_precision = fmod(float(_attempt) * 0.61803398875, 1.0) < lerpf(0.45, 0.98, training)

const AUTO_SWING_COOLDOWN_SEC: float = 0.62
const RELAXED_MOVE_CAP: float = 0.82

var mode: int = PlayMode.SLUGGER
var auto_serves: int = 0
var auto_swings: int = 0
var _serve_timer: float = 0.0
var _swing_cd: float = 0.0
var _aim_phase: float = 0.0


func reset() -> void:
	mode = PlayMode.SLUGGER
	auto_serves = 0
	auto_swings = 0
	training = 0.0
	_attempt = 0
	_precision = false
	_unproductive = 0.0
	_last_remaining = -1
	_serve_timer = 0.0
	_swing_cd = 0.0
	_aim_phase = 0.0


func toggle_mode() -> int:
	return set_mode(PlayMode.SLUGGER if mode == PlayMode.MANAGER else PlayMode.MANAGER)


func set_mode(new_mode: int) -> int:
	var clamped: int = PlayMode.MANAGER if new_mode == PlayMode.MANAGER else PlayMode.SLUGGER
	if clamped != mode:
		mode = clamped
		_unproductive = 0.0
		_serve_timer = 0.0
		_swing_cd = 0.0
	return mode


func is_manager_mode() -> bool:
	return mode == PlayMode.MANAGER


func get_mode_name() -> String:
	return "MANAGER" if mode == PlayMode.MANAGER else "SLUGGER"


func get_snapshot() -> Dictionary:
	return {
		"mode": mode,
		"mode_name": get_mode_name(),
		"is_manager": is_manager_mode(),
		"auto_serves": auto_serves,
		"auto_swings": auto_swings,
		"training": training,
		"accuracy": lerpf(0.45, 0.98, training),
		"power": lerpf(0.35, 1.50, training),
		"serve_interval": lerpf(5.2, 0.85, training),
	}


func _pick_relaxed_aim_target(sim: Variant) -> Vector3:
	var jitter_x: float = sin(_aim_phase * 1.15) * 1.1
	var jitter_y: float = cos(_aim_phase * 0.85) * 0.45
	if sim.grid != null:
		var cores: Array[Vector3] = sim.grid.get_core_world_positions()
		if not cores.is_empty():
			var c_idx: int = int(floor(_aim_phase * 0.25)) % cores.size()
			var target := cores[c_idx]
			var spread := (1.0 - training) * (3.5 if _precision else 9.0)
			if _unproductive >= 12.0 or cores.size() == 1:
				spread = 0.25
			return target + Vector3(jitter_x * spread, jitter_y * spread, 0.0)
	return Vector3(sin(_aim_phase * 0.9) * 3.0, 4.2 + jitter_y, -22.0)


func step_manager_auto_play(sim: Variant, dt: float, is_editor_test: bool = false) -> Dictionary:
	var res: Dictionary = {"served": false, "swung": false, "mode": mode}
	if mode != PlayMode.MANAGER or sim == null or dt <= 0.0 or is_editor_test:
		return res
	if sim.phase == VoxelTypes.GamePhase.TITLE or sim.is_replay_playing():
		return res

	training = training_for(sim.economy)
	var power := lerpf(0.35, 1.50, training)
	var remaining: int = sim.grid.remaining_structure_voxels
	_unproductive = _unproductive + dt if remaining == _last_remaining else 0.0
	_last_remaining = remaining
	_aim_phase += dt
	_swing_cd = maxf(0.0, _swing_cd - dt)

	var aim_pt: Vector3 = _pick_relaxed_aim_target(sim)
	var p_pos: Vector3 = sim.player.state.pos
	var to_aim: Vector3 = aim_pt - (p_pos + Vector3(0.0, 1.35, 0.0))
	var yaw: float = atan2(-to_aim.x, maxf(0.5, -to_aim.z))
	var pitch: float = clampf(atan2(to_aim.y, maxf(0.5, Vector2(to_aim.x, to_aim.z).length())), -0.35, 0.45)
	sim.set_aim(yaw, pitch, aim_pt)

	if sim.phase == VoxelTypes.GamePhase.SERVE:
		sim.set_move_input(Vector2.ZERO)
		_serve_timer += dt
		if _serve_timer >= lerpf(5.2, 0.85, training):
			_serve_timer = 0.0
			sim.launch_serve()
			sim.ball.dmg_mult *= power
			_plan_shot()
			auto_serves += 1
			res["served"] = true
		return res

	_serve_timer = 0.0
	if sim.phase != VoxelTypes.GamePhase.PLAYING:
		sim.set_move_input(Vector2.ZERO)
		return res

	# Calmly track returning ball intercept
	var target_x: float = 0.0
	var incoming: bool = false
	var close_enough: bool = false
	var b0: VoxelTypes.BallState = sim.ball
	var tracking_slots := 1 + int(training * float(VoxelTypes.MAX_SIM_BALLS - 1))
	if b0 != null and b0.active and b0.vel.z > 0.5:
		incoming = true
		target_x = sim.projected_intercept.x
		if sim.time_to_impact >= 0.0 and sim.time_to_impact <= 0.14:
			close_enough = true
	else:
		var best_z: float = -999.0
		for b: VoxelTypes.BallState in sim.balls:
			if b != null and b.id < tracking_slots and b.active and b.vel.z > 0.5 and b.pos.z > best_z:
				best_z = b.pos.z
				incoming = true
				target_x = b.pos.x
				if absf(b.pos.z - p_pos.z) <= 2.4:
					close_enough = true

	if incoming:
		var dx: float = target_x - p_pos.x
		sim.set_move_input(Vector2(clampf(dx * 1.25, -RELAXED_MOVE_CAP, RELAXED_MOVE_CAP), 0.0))
	else:
		var home_dx: float = -p_pos.x
		sim.set_move_input(Vector2(clampf(home_dx * 0.35, -0.35, 0.35), 0.0))

	if incoming and close_enough and _swing_cd <= 0.0:
		# An untrained batter mistimes some returns. A missed opportunity is
		# sampled once per approach, not once per physics tick.
		if not _precision and _unproductive < 12.0 and sim.grid.remaining_cores > 1:
			_swing_cd = AUTO_SWING_COOLDOWN_SEC
			_plan_shot()
			return res
		# Invoke weapon_solver directly WITHOUT notify_manual_batting() so 1.5x-4.0x speed persists!
		var ev: Dictionary = sim.weapon_solver.trigger_swing_3d(sim.player, sim.balls, sim.hazards, sim.meteor_active, power)
		if not ev.is_empty():
			if sim.workers != null:
				sim.workers.record_player_swing()
			sim._pending_events.append(ev)
			_swing_cd = AUTO_SWING_COOLDOWN_SEC
			auto_swings += 1
			_plan_shot()
			res["swung"] = true
	return res
