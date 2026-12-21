class_name EchoCloneSystem
extends RefCounted

## Simulation-owned Short-Lived Echo Clone pool:
## - Deployment, cooldown & slot recycling (1..3 clones by upg_echo_clone rank)
## - Returning-ball interception BEFORE player miss checks (protects combo without inflating it)
## - Read-only snapshot for ArenaController / WorkerRigPool visuals
##
## Intentionally stores NO strong back-reference to GameSim (zero Node deps).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")

var cooldown: float = 0.0
var active_count: int = 0
var _clones: Array[Dictionary] = []


func _init() -> void:
	_clones.clear()
	for i: int in range(3):
		_clones.append({
			"id": i,
			"active": false,
			"pos": Vector3.ZERO,
			"aim_yaw": 0.0,
			"ttl": 0.0,
			"max_ttl": 4.5,
			"swing_timer": 0.0,
			"power_mult": 0.85,
		})
	active_count = 0
	cooldown = 0.0


func clear() -> void:
	for c: Dictionary in _clones:
		c["active"] = false
		c["ttl"] = 0.0
		c["swing_timer"] = 0.0
	active_count = 0
	cooldown = 0.0


func deploy(sim: Variant, world_pos: Vector3 = Vector3.INF) -> bool:
	if sim.economy == null:
		return false
	if (
		sim.phase != VoxelTypes.GamePhase.PLAYING
		and sim.phase != VoxelTypes.GamePhase.SERVE
		and sim.phase != VoxelTypes.GamePhase.EXPANDING
	):
		return false
	var ep: Dictionary = sim.economy.get_echo_clone_params()
	if not bool(ep.get("unlocked", false)):
		return false
	if cooldown > 0.0:
		return false

	var max_c: int = mini(3, maxi(1, int(ep.get("max_clones", 1))))
	var dur: float = maxf(1.0, float(ep.get("duration", 4.5)))
	var cd: float = maxf(0.5, float(ep.get("cooldown", 7.5)))
	var pwr: float = maxf(0.5, float(ep.get("power_mult", 0.85)))

	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(sim.plot_tier)
	var base_p: Vector3 = world_pos if world_pos.is_finite() else sim.player.state.pos
	var spawn_p := Vector3(
		clampf(base_p.x, pspec.player_min_x, pspec.player_max_x),
		VoxelTypes.APRON_GROUND_Y,
		clampf(base_p.z, pspec.player_min_z, pspec.player_max_z)
	)

	var slot_idx: int = -1
	var lowest_ttl: float = INF
	for i: int in range(max_c):
		var c: Dictionary = _clones[i]
		if not bool(c["active"]):
			slot_idx = i
			break
		if float(c["ttl"]) < lowest_ttl:
			lowest_ttl = float(c["ttl"])
			slot_idx = i
	if slot_idx < 0:
		slot_idx = 0

	var target_c: Dictionary = _clones[slot_idx]
	target_c["active"] = true
	target_c["pos"] = spawn_p
	target_c["aim_yaw"] = sim.player.state.aim_yaw
	target_c["ttl"] = dur
	target_c["max_ttl"] = dur
	target_c["swing_timer"] = 0.0
	target_c["power_mult"] = pwr

	cooldown = cd
	active_count = _count_active()
	sim._pending_events.append({
		"type": "echo_clone_deployed",
		"clone_id": slot_idx,
		"pos": spawn_p,
		"duration": dur,
		"active_count": active_count,
	})
	return true


func get_state(economy: EconomyStateScript) -> Dictionary:
	var ep: Dictionary = economy.get_echo_clone_params() if economy != null else BalanceConfigScript.get_echo_clone_rank(0)
	var clones_out: Array[Dictionary] = []
	for c: Dictionary in _clones:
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
		"active_count": active_count,
		"cooldown": cooldown,
		"max_cooldown": float(ep.get("cooldown", 7.5)),
		"clones": clones_out,
	}


func step(
	sim: Variant,
	dt: float,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	if cooldown > 0.0:
		cooldown = maxf(0.0, cooldown - dt)
	var live_cnt: int = 0
	var cmin_z: float = sim._court_min().z
	for c: Dictionary in _clones:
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
		for b: VoxelTypes.BallState in sim.balls:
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
				var out_spd: float = minf(sim.tempo.outbound_max_speed, sim.tempo.outbound_base_speed * 1.08)
				b.worker_shot = false
				b.last_hit_source = "clone"
				b.missed_by_player = false
				b.flyby_cooldown = 0.0
				b.impact_tier = 0
				b.reserved_for_player = false
				b.forecourt_bounces = 0
				b.split_gen = 0
				b.return_gravity = sim.tempo.return_gravity
				b.dmg_mult = maxf(1.0, sim.economy.cached_ball_dmg * float(c["power_mult"]))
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
	active_count = live_cnt


func _count_active() -> int:
	var n: int = 0
	for c: Dictionary in _clones:
		if bool(c["active"]):
			n += 1
	return n
