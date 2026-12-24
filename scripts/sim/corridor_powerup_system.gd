class_name CorridorPowerupSystem
extends RefCounted

## Milestone 10: Mid-Corridor Power-Up Gates & Forecourt Parachute Supply Crates.
## Pure RefCounted simulation sub-system (zero Node or rendering dependencies).
## - Up to 4 floating corridor gates (HOOP_DAMAGE_2X, HOOP_DAMAGE_4X, GATE_SPEED_BOOST,
##   GATE_CHRONO_BRAKE, RING_ELEM_INFUSE).
## - Up to 2 descending Forecourt Parachute Supply Crates (CRATE_SCRAP_BURST,
##   CRATE_ELEM_REFILL, CRATE_SUPER_REACH).
## - Emits corridor_gate_triggered, parachute_crate_spawned, parachute_crate_collected.

const MAX_GATES: int = VoxelTypes.MAX_CORRIDOR_GATES
const MAX_CRATES: int = VoxelTypes.MAX_PARACHUTE_CRATES

const GATE_SPAWN_INTERVAL: float = 5.5
const CRATE_SPAWN_INTERVAL: float = 14.0
const GATE_DEFAULT_TTL: float = 18.0
const CRATE_DEFAULT_TTL: float = 16.0
const CRATE_DESCENT_SPEED: float = 2.6
const CRATE_START_Y: float = 12.5
const SUPER_REACH_DURATION: float = 8.0
const SUPER_REACH_BONUS: float = 1.15

const SPEED_BOOST_MIN: float = 36.0
const SPEED_BOOST_MULT: float = 1.45
const CHRONO_BRAKE_MAX: float = 19.0
const CHRONO_BRAKE_MULT: float = 0.58

var super_reach_timer: float = 0.0

var _gates: Array[Dictionary] = []
var _crates: Array[Dictionary] = []
var _gate_spawn_cd: float = 2.2
var _crate_spawn_cd: float = 9.5
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 20261223
	for i: int in range(MAX_GATES):
		_gates.append({
			"id": i,
			"active": false,
			"kind": VoxelTypes.CorridorGateKind.HOOP_DAMAGE_2X,
			"pos": Vector3.ZERO,
			"radius": 1.95,
			"element": VoxelTypes.Element.NONE,
			"ttl": 0.0,
			"max_ttl": GATE_DEFAULT_TTL,
			"cooldown": 0.0,
		})
	for i: int in range(MAX_CRATES):
		_crates.append({
			"id": i,
			"active": false,
			"kind": VoxelTypes.ParachuteCrateKind.CRATE_SCRAP_BURST,
			"pos": Vector3.ZERO,
			"ttl": 0.0,
			"max_ttl": CRATE_DEFAULT_TTL,
			"landed": false,
		})


func clear() -> void:
	super_reach_timer = 0.0
	_gate_spawn_cd = 2.2
	_crate_spawn_cd = 9.5
	for g: Dictionary in _gates:
		g["active"] = false
		g["ttl"] = 0.0
		g["cooldown"] = 0.0
	for c: Dictionary in _crates:
		c["active"] = false
		c["ttl"] = 0.0
		c["landed"] = false


func get_super_reach_bonus() -> float:
	return SUPER_REACH_BONUS if super_reach_timer > 0.0 else 0.0


func get_active_gate_count() -> int:
	var n: int = 0
	for g: Dictionary in _gates:
		if bool(g["active"]):
			n += 1
	return n


func get_active_crate_count() -> int:
	var n: int = 0
	for c: Dictionary in _crates:
		if bool(c["active"]):
			n += 1
	return n


func get_snapshot() -> Dictionary:
	var g_out: Array[Dictionary] = []
	for g: Dictionary in _gates:
		g_out.append({
			"id": int(g["id"]),
			"active": bool(g["active"]),
			"kind": int(g["kind"]),
			"pos": g["pos"],
			"radius": float(g["radius"]),
			"element": int(g["element"]),
			"ttl": float(g["ttl"]),
			"max_ttl": float(g["max_ttl"]),
		})
	var c_out: Array[Dictionary] = []
	for c: Dictionary in _crates:
		c_out.append({
			"id": int(c["id"]),
			"active": bool(c["active"]),
			"kind": int(c["kind"]),
			"pos": c["pos"],
			"ttl": float(c["ttl"]),
			"max_ttl": float(c["max_ttl"]),
			"landed": bool(c["landed"]),
		})
	return {
		"gates": g_out,
		"crates": c_out,
		"super_reach_timer": super_reach_timer,
	}


func spawn_gate(
	kind: int,
	pos: Vector3,
	radius: float = 1.95,
	element: int = VoxelTypes.Element.NONE,
	ttl: float = GATE_DEFAULT_TTL
) -> int:
	var slot: int = -1
	for i: int in range(MAX_GATES):
		if not bool(_gates[i]["active"]):
			slot = i
			break
	if slot < 0:
		return -1
	var g: Dictionary = _gates[slot]
	g["active"] = true
	g["kind"] = clampi(kind, 0, VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE)
	g["pos"] = pos
	g["radius"] = clampf(radius, 1.1, 3.4)
	g["element"] = element if element != VoxelTypes.Element.NONE else (VoxelTypes.Element.FIRE if kind == VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE else VoxelTypes.Element.NONE)
	g["ttl"] = maxf(2.0, ttl)
	g["max_ttl"] = maxf(2.0, ttl)
	g["cooldown"] = 0.0
	return slot


func spawn_crate(
	kind: int,
	pos: Vector3,
	ttl: float = CRATE_DEFAULT_TTL,
	out_events: Array[Dictionary] = []
) -> int:
	var slot: int = -1
	for i: int in range(MAX_CRATES):
		if not bool(_crates[i]["active"]):
			slot = i
			break
	if slot < 0:
		return -1
	var c: Dictionary = _crates[slot]
	c["active"] = true
	c["kind"] = clampi(kind, 0, VoxelTypes.ParachuteCrateKind.CRATE_SUPER_REACH)
	c["pos"] = pos
	c["ttl"] = maxf(3.0, ttl)
	c["max_ttl"] = maxf(3.0, ttl)
	c["landed"] = pos.y <= VoxelTypes.APRON_GROUND_Y + 0.55
	out_events.append({
		"type": "parachute_crate_spawned",
		"crate_id": slot,
		"kind": int(c["kind"]),
		"pos": pos,
	})
	return slot


func step(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if dt <= 0.0:
		return
	if super_reach_timer > 0.0:
		super_reach_timer = maxf(0.0, super_reach_timer - dt)

	_tick_spawners(sim, dt, out_events)
	_step_gates(sim, dt, out_events)
	_step_crates(sim, dt, out_events)


func _tick_spawners(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(sim.plot_tier)
	_gate_spawn_cd -= dt
	if _gate_spawn_cd <= 0.0:
		_gate_spawn_cd = GATE_SPAWN_INTERVAL
		if get_active_gate_count() < MAX_GATES:
			var kind: int = _pick_gate_kind()
			var gx: float = _rng.randf_range(pspec.player_min_x * 0.62, pspec.player_max_x * 0.62)
			var gy: float = _rng.randf_range(3.2, 8.8)
			var gz: float = _rng.randf_range(pspec.forecourt_z - 11.5, pspec.forecourt_z - 3.2)
			var elem: int = _pick_infuse_element(sim.economy) if kind == VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE else VoxelTypes.Element.NONE
			var rad: float = 1.65 if kind == VoxelTypes.CorridorGateKind.HOOP_DAMAGE_4X else 2.05
			spawn_gate(kind, Vector3(gx, gy, gz), rad, elem, GATE_DEFAULT_TTL)

	_crate_spawn_cd -= dt
	if _crate_spawn_cd <= 0.0:
		_crate_spawn_cd = CRATE_SPAWN_INTERVAL
		if get_active_crate_count() < MAX_CRATES:
			var c_kind: int = _rng.randi_range(0, VoxelTypes.ParachuteCrateKind.CRATE_SUPER_REACH)
			var cx: float = _rng.randf_range(pspec.player_min_x * 0.68, pspec.player_max_x * 0.68)
			var cz: float = _rng.randf_range(pspec.player_min_z + 2.5, pspec.player_max_z - 1.5)
			spawn_crate(c_kind, Vector3(cx, CRATE_START_Y, cz), CRATE_DEFAULT_TTL, out_events)


func _pick_gate_kind() -> int:
	var roll: float = _rng.randf()
	if roll < 0.30:
		return VoxelTypes.CorridorGateKind.HOOP_DAMAGE_2X
	if roll < 0.45:
		return VoxelTypes.CorridorGateKind.HOOP_DAMAGE_4X
	if roll < 0.65:
		return VoxelTypes.CorridorGateKind.GATE_SPEED_BOOST
	if roll < 0.82:
		return VoxelTypes.CorridorGateKind.GATE_CHRONO_BRAKE
	return VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE


func _pick_infuse_element(econ: Variant) -> int:
	var pool: Array[int] = [
		VoxelTypes.Element.FIRE,
		VoxelTypes.Element.FROST,
		VoxelTypes.Element.LIGHTNING,
	]
	if econ != null and econ.is_poison_unlocked():
		pool.append(VoxelTypes.Element.POISON)
	if econ != null and econ.is_void_unlocked():
		pool.append(VoxelTypes.Element.VOID)
	return pool[_rng.randi() % pool.size()]


func _step_gates(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	for g: Dictionary in _gates:
		if not bool(g["active"]):
			continue
		var ttl: float = float(g["ttl"]) - dt
		if ttl <= 0.0:
			g["active"] = false
			g["ttl"] = 0.0
			continue
		g["ttl"] = ttl
		if float(g["cooldown"]) > 0.0:
			g["cooldown"] = maxf(0.0, float(g["cooldown"]) - dt)

		var g_id: int = int(g["id"])
		var g_bit: int = 1 << g_id
		var g_pos: Vector3 = g["pos"]
		var g_rad: float = float(g["radius"])
		var g_kind: int = int(g["kind"])
		var bmin := Vector3(g_pos.x - g_rad, g_pos.y - g_rad, g_pos.z - 0.85)
		var bmax := Vector3(g_pos.x + g_rad, g_pos.y + g_rad, g_pos.z + 0.85)

		for b: VoxelTypes.BallState in sim.balls:
			if not b.active or b.vel.z >= -0.25:
				continue
			if (b.corridor_gate_mask & g_bit) != 0:
				continue
			if not _ball_crosses_box(b, bmin, bmax):
				continue
			b.corridor_gate_mask |= g_bit
			g["cooldown"] = 0.08
			_apply_gate_effect(sim, b, g_id, g_kind, g_pos, int(g["element"]), out_events)


func _apply_gate_effect(
	sim: Variant,
	b: VoxelTypes.BallState,
	gate_id: int,
	kind: int,
	pos: Vector3,
	elem: int,
	out_events: Array[Dictionary]
) -> void:
	match kind:
		VoxelTypes.CorridorGateKind.HOOP_DAMAGE_2X:
			b.corridor_dmg_mult = minf(8.0, maxf(1.0, b.corridor_dmg_mult) * 2.0)
		VoxelTypes.CorridorGateKind.HOOP_DAMAGE_4X:
			b.corridor_dmg_mult = minf(8.0, maxf(1.0, b.corridor_dmg_mult) * 4.0)
			b.impact_tier = maxi(b.impact_tier, 2)
		VoxelTypes.CorridorGateKind.GATE_SPEED_BOOST:
			var new_spd: float = clampf(maxf(b.speed * SPEED_BOOST_MULT, SPEED_BOOST_MIN), SPEED_BOOST_MIN, SweptPhysics.MAX_BALL_SPEED)
			b.speed = new_spd
			b.vel = SweptPhysics.enforce_speed_and_min_vz(b.vel.normalized() * new_spd, new_spd)
		VoxelTypes.CorridorGateKind.GATE_CHRONO_BRAKE:
			var slow_spd: float = clampf(minf(b.speed * CHRONO_BRAKE_MULT, CHRONO_BRAKE_MAX), 10.0, CHRONO_BRAKE_MAX)
			b.speed = slow_spd
			b.vel = SweptPhysics.enforce_speed_and_min_vz(b.vel.normalized() * slow_spd, slow_spd)
		VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE:
			if elem != VoxelTypes.Element.NONE:
				b.element = elem
				b.elem_charges = maxi(b.elem_charges, 4)
				if sim.economy != null:
					b.evolution_id = sim.economy.get_active_evolution_id(elem)

	out_events.append({
		"type": "corridor_gate_triggered",
		"gate_id": gate_id,
		"kind": kind,
		"is_slow": (kind == VoxelTypes.CorridorGateKind.GATE_CHRONO_BRAKE),
		"pos": pos,
		"ball_id": b.id,
		"element": elem,
		"dmg_mult": b.corridor_dmg_mult,
		"speed": b.speed,
	})


func _step_crates(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var ppos: Vector3 = sim.player.state.pos
	var floor_y: float = VoxelTypes.APRON_GROUND_Y + 0.50
	for c: Dictionary in _crates:
		if not bool(c["active"]):
			continue
		var ttl: float = float(c["ttl"]) - dt
		if ttl <= 0.0:
			c["active"] = false
			c["ttl"] = 0.0
			continue
		c["ttl"] = ttl

		var pos: Vector3 = c["pos"]
		if pos.y > floor_y:
			pos.y = maxf(floor_y, pos.y - CRATE_DESCENT_SPEED * dt)
			c["pos"] = pos
			c["landed"] = (pos.y <= floor_y + 0.05)

		var dx: float = pos.x - ppos.x
		var dz: float = pos.z - ppos.z
		var dy: float = absf(pos.y - (ppos.y + 1.1))
		var collected: bool = (dx * dx + dz * dz <= 2.25 * 2.25 and dy <= 2.4)
		if not collected:
			for b: VoxelTypes.BallState in sim.balls:
				if b.active and b.pos.distance_squared_to(pos) <= 1.85 * 1.85:
					collected = true
					break
		if collected:
			c["active"] = false
			c["ttl"] = 0.0
			_grant_crate_reward(sim, int(c["id"]), int(c["kind"]), pos, out_events)


func _grant_crate_reward(
	sim: Variant,
	crate_id: int,
	kind: int,
	pos: Vector3,
	out_events: Array[Dictionary]
) -> void:
	var scrap_add: float = 0.0
	var elem_granted: int = VoxelTypes.Element.NONE
	var dur: float = 0.0

	match kind:
		VoxelTypes.ParachuteCrateKind.CRATE_SCRAP_BURST:
			scrap_add = sim._award_voxel_scrap(45.0, 2.5, "manual")
			sim.score += 500
			sim.high_score = maxi(sim.high_score, sim.score)
		VoxelTypes.ParachuteCrateKind.CRATE_ELEM_REFILL:
			elem_granted = sim.player.state.bat_element
			if elem_granted == VoxelTypes.Element.NONE:
				elem_granted = _pick_infuse_element(sim.economy)
			var bonus: int = sim.economy.cached_elem_bat_charge_bonus if sim.economy != null else 0
			sim.player.state.bat_element = elem_granted
			sim.player.state.bat_elem_swings = maxi(sim.player.state.bat_elem_swings, 6 + bonus)
		VoxelTypes.ParachuteCrateKind.CRATE_SUPER_REACH:
			super_reach_timer = SUPER_REACH_DURATION
			dur = SUPER_REACH_DURATION

	out_events.append({
		"type": "parachute_crate_collected",
		"crate_id": crate_id,
		"kind": kind,
		"pos": pos,
		"scrap_add": scrap_add,
		"element": elem_granted,
		"duration": dur,
	})


static func _ball_crosses_box(b: VoxelTypes.BallState, bmin: Vector3, bmax: Vector3) -> bool:
	var r: float = b.radius
	var emin := Vector3(bmin.x - r, bmin.y - r, bmin.z - r)
	var emax := Vector3(bmax.x + r, bmax.y + r, bmax.z + r)
	if (
		b.pos.x >= emin.x and b.pos.x <= emax.x
		and b.pos.y >= emin.y and b.pos.y <= emax.y
		and b.pos.z >= emin.z and b.pos.z <= emax.z
	):
		return true
	var disp: Vector3 = b.pos - b.prev_pos
	if disp.length_squared() <= 1e-8:
		return false
	return SweptPhysics.segment_intersects_aabb(b.prev_pos, disp, emin, emax)
