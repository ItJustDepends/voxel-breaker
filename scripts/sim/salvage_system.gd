class_name SalvageSystem
extends RefCounted

## Milestone 23 — Release 23D: Visible Salvage Workers & Resource Recovery Loop.
## Pure RefCounted 120 Hz simulation (zero Node or rendering dependencies):
## Destroy architecture -> Pooled glowing rubble nodes -> Visible voxel Salvage Workers
## haul debris to Left/Right Dugout Processor Hoppers -> Purely ADDITIVE bonus Scrap!

enum WorkerState {
	IDLE = 0,
	RUN_TO_RUBBLE = 1,
	COLLECT = 2,
	HAUL_TO_DUGOUT = 3,
	PROCESS = 4,
}

enum EquipTier {
	HAND_CARRY = 0,
	WHEELBARROW = 1,
	SALVAGE_CART = 2,
	MAGNETIC_SKIFF = 3,
}

const MAX_RUBBLE_NODES: int = 48
const MAX_SALVAGE_WORKERS: int = 8
const CLUSTER_RADIUS_SQ: float = 2.2 * 2.2
const COLLECT_TIME_SEC: float = 0.24
const PROCESS_TIME_SEC: float = 0.22
const DEPOT_Z: float = 3.2
const APRON_Y: float = VoxelTypes.APRON_GROUND_Y

const TIER_SPEEDS: Array[float] = [7.2, 8.5, 10.2, 12.2]
const TIER_CARRY: Array[int] = [1, 2, 3, 4]
const TIER_YIELD: Array[float] = [1.0, 1.35, 1.75, 2.30]
const TIER_PICKUP_RADIUS: Array[float] = [1.25, 1.45, 1.75, 6.50]

var rubble_nodes: Array[Dictionary] = []
var workers: Array[Dictionary] = []
var active_workers: int = 1
var equip_tier: int = EquipTier.HAND_CARRY
var conveyor_active: bool = false
var depot_pulse_l: float = 0.0
var depot_pulse_r: float = 0.0
var depot_x: float = 15.2
var depot_z: float = DEPOT_Z
var total_chunks_hauled: int = 0
var total_scrap_salvaged: float = 0.0
var _active_rubble_count: int = 0


func _init() -> void:
	rubble_nodes.clear()
	for i: int in range(MAX_RUBBLE_NODES):
		rubble_nodes.append({
			"active": false,
			"pos": Vector3.ZERO,
			"mass": 0,
			"value": 0.0,
			"color": Color(0.95, 0.78, 0.32, 1.0),
			"claimed_by": -1,
		})
	workers.clear()
	for w_i: int in range(MAX_SALVAGE_WORKERS):
		var side: int = -1 if (w_i % 2) == 0 else 1
		var start_p := Vector3(float(side) * (depot_x - 1.2), APRON_Y, depot_z - float(w_i / 2) * 1.1)
		workers.append({
			"active": w_i == 0,
			"state": WorkerState.IDLE,
			"pos": start_p,
			"heading": 0.0,
			"carried": 0,
			"carried_value": 0.0,
			"carried_color": Color(0.95, 0.78, 0.32, 1.0),
			"target_node": -1,
			"depot_side": side,
			"state_timer": 0.0,
			"tier": EquipTier.HAND_CARRY,
			"pickup_pos": start_p,
			"wheel_spin": 0.0,
		})


func reset_stage() -> void:
	_active_rubble_count = 0
	depot_pulse_l = 0.0
	depot_pulse_r = 0.0
	for i: int in range(MAX_RUBBLE_NODES):
		var n: Dictionary = rubble_nodes[i]
		n["active"] = false
		n["mass"] = 0
		n["value"] = 0.0
		n["claimed_by"] = -1
	for w_i: int in range(MAX_SALVAGE_WORKERS):
		var w: Dictionary = workers[w_i]
		var side: int = -1 if (w_i % 2) == 0 else 1
		var start_p := Vector3(float(side) * (depot_x - 1.2), APRON_Y, depot_z - float(w_i / 2) * 1.1)
		w["state"] = WorkerState.IDLE
		w["pos"] = start_p
		w["carried"] = 0
		w["carried_value"] = 0.0
		w["target_node"] = -1
		w["state_timer"] = 0.0
		w["pickup_pos"] = start_p


static func compute_equipment_tier(econ: Variant) -> int:
	if econ == null:
		return EquipTier.HAND_CARRY
	var mag_lv: int = int(econ.get_level("upg_scrap_magnet"))
	var drones: int = int(econ.get_unit_count(VoxelTypes.CrewUnitId.MAGNET_DRONE))
	var spd_lv: int = int(econ.get_level("upg_worker_speed"))
	var total_crew: int = int(econ.get_total_crew_count())
	if drones >= 3 or mag_lv >= 3:
		return EquipTier.MAGNETIC_SKIFF
	if drones >= 1 or spd_lv >= 2:
		return EquipTier.SALVAGE_CART
	if mag_lv >= 1 or total_crew >= 2:
		return EquipTier.WHEELBARROW
	return EquipTier.HAND_CARRY


static func compute_worker_count(econ: Variant) -> int:
	if econ == null:
		return 1
	var mag_lv: int = int(econ.get_level("upg_scrap_magnet"))
	var drones: int = int(econ.get_unit_count(VoxelTypes.CrewUnitId.MAGNET_DRONE))
	var total_crew: int = int(econ.get_total_crew_count())
	return clampi(1 + mini(7, total_crew / 2 + mag_lv + drones), 1, MAX_SALVAGE_WORKERS)


func ingest_destruction_event(ev: Dictionary) -> void:
	var ev_type: String = str(ev.get("type", ""))
	if ev_type != "brick_break" and ev_type != "collapse":
		return
	var raw_pos: Vector3 = ev.get("pos", ev.get("center", Vector3(0.0, APRON_Y, -12.0)))
	var clamped_x: float = clampf(raw_pos.x, -(depot_x - 2.0), depot_x - 2.0)
	var clamped_z: float = clampf(raw_pos.z, -24.0, depot_z - 1.2)
	var node_pos := Vector3(clamped_x, APRON_Y, clamped_z)

	var mass_add: int = 1
	var val_add: float = 0.8
	var col: Color = ev.get("color", Color(0.95, 0.78, 0.32, 1.0))
	if ev_type == "collapse":
		var cnt: int = maxi(1, int(ev.get("count", ev.get("voxel_count", 8))))
		mass_add = clampi(1 + cnt / 10, 2, 12)
		val_add = maxf(2.5, float(cnt) * 0.25)
		col = Color(1.0, 0.76, 0.26, 1.0)
	else:
		var extra_b: int = maxi(0, int(ev.get("extra_broken", 0)))
		mass_add = clampi(1 + extra_b / 4, 1, 6)
		val_add = maxf(0.8, 0.8 + float(extra_b) * 0.35)

	# Merge into nearby active rubble cluster within 2.2u so fast demolition builds rich piles
	var free_idx: int = -1
	var merge_idx: int = -1
	var best_d2: float = CLUSTER_RADIUS_SQ
	for i: int in range(MAX_RUBBLE_NODES):
		var n: Dictionary = rubble_nodes[i]
		if not bool(n["active"]):
			if free_idx < 0:
				free_idx = i
			continue
		var d2: float = (n["pos"] as Vector3).distance_squared_to(node_pos)
		if d2 <= best_d2:
			best_d2 = d2
			merge_idx = i

	if merge_idx >= 0:
		var m: Dictionary = rubble_nodes[merge_idx]
		m["mass"] = mini(24, int(m["mass"]) + mass_add)
		m["value"] = minf(500.0, float(m["value"]) + val_add)
		return

	if free_idx < 0:
		# Recycle the smallest unclaimed node if pool is full
		var min_mass: int = 999999
		for i: int in range(MAX_RUBBLE_NODES):
			var n: Dictionary = rubble_nodes[i]
			if int(n["claimed_by"]) < 0 and int(n["mass"]) < min_mass:
				min_mass = int(n["mass"])
				free_idx = i
		if free_idx < 0:
			return
	else:
		_active_rubble_count += 1

	var slot: Dictionary = rubble_nodes[free_idx]
	slot["active"] = true
	slot["pos"] = node_pos
	slot["mass"] = mass_add
	slot["value"] = val_add
	slot["color"] = col
	slot["claimed_by"] = -1


func _find_nearest_unclaimed_rubble(from_pos: Vector3) -> int:
	var best_i: int = -1
	var best_d2: float = INF
	for i: int in range(MAX_RUBBLE_NODES):
		var n: Dictionary = rubble_nodes[i]
		if not bool(n["active"]) or int(n["claimed_by"]) >= 0:
			continue
		var d2: float = from_pos.distance_squared_to(n["pos"] as Vector3)
		if d2 < best_d2:
			best_d2 = d2
			best_i = i
	return best_i


func step(
	sim: Variant,
	dt: float,
	out_events: Array[Dictionary],
	depot_half_x: float = 15.2
) -> void:
	if sim == null or dt <= 0.0:
		return
	depot_x = maxf(10.0, depot_half_x)
	depot_pulse_l = maxf(0.0, depot_pulse_l - dt * 2.6)
	depot_pulse_r = maxf(0.0, depot_pulse_r - dt * 2.6)

	var econ: Variant = sim.economy
	equip_tier = compute_equipment_tier(econ)
	active_workers = compute_worker_count(econ)
	conveyor_active = (equip_tier >= EquipTier.SALVAGE_CART)

	var move_spd: float = TIER_SPEEDS[equip_tier]
	var max_carry: int = TIER_CARRY[equip_tier]
	var tier_yield: float = TIER_YIELD[equip_tier]
	var pickup_r: float = TIER_PICKUP_RADIUS[equip_tier]
	var stage_mult: float = 1.0 + 0.15 * float(maxi(0, int(sim.stage_number) - 1))

	for w_i: int in range(MAX_SALVAGE_WORKERS):
		var w: Dictionary = workers[w_i]
		var should_active: bool = (w_i < active_workers)
		w["active"] = should_active
		w["tier"] = equip_tier
		if not should_active:
			var old_t: int = int(w["target_node"])
			if old_t >= 0 and old_t < MAX_RUBBLE_NODES and int(rubble_nodes[old_t]["claimed_by"]) == w_i:
				rubble_nodes[old_t]["claimed_by"] = -1
			w["target_node"] = -1
			w["state"] = WorkerState.IDLE
			continue

		var st: int = int(w["state"])
		var pos: Vector3 = w["pos"] as Vector3
		var side: int = int(w["depot_side"])
		var depot_pos := Vector3(float(side) * depot_x, APRON_Y, depot_z)

		match st:
			WorkerState.IDLE:
				var next_n: int = _find_nearest_unclaimed_rubble(pos)
				if next_n >= 0:
					rubble_nodes[next_n]["claimed_by"] = w_i
					w["target_node"] = next_n
					w["state"] = WorkerState.RUN_TO_RUBBLE
				else:
					# Calmly idle near home dugout hopper
					var rest_pos := Vector3(float(side) * (depot_x - 1.5), APRON_Y, depot_z - float(w_i / 2) * 1.0)
					var to_rest: Vector3 = rest_pos - pos
					var r_len: float = to_rest.length()
					if r_len > 0.25:
						var step_d: float = minf(r_len, move_spd * 0.65 * dt)
						pos += (to_rest / r_len) * step_d
						w["pos"] = pos
						w["heading"] = atan2(to_rest.x, to_rest.z)
						w["wheel_spin"] = float(w["wheel_spin"]) + step_d * 2.5

			WorkerState.RUN_TO_RUBBLE:
				var ti: int = int(w["target_node"])
				if ti < 0 or ti >= MAX_RUBBLE_NODES or not bool(rubble_nodes[ti]["active"]):
					w["target_node"] = -1
					w["state"] = WorkerState.HAUL_TO_DUGOUT if int(w["carried"]) > 0 else WorkerState.IDLE
					continue
				var tpos: Vector3 = rubble_nodes[ti]["pos"] as Vector3
				var to_t: Vector3 = tpos - pos
				var dist: float = to_t.length()
				if dist <= pickup_r:
					w["pickup_pos"] = tpos
					w["state"] = WorkerState.COLLECT
					w["state_timer"] = COLLECT_TIME_SEC
				else:
					var step_d: float = minf(dist, move_spd * dt)
					pos += (to_t / dist) * step_d
					w["pos"] = pos
					w["heading"] = atan2(to_t.x, to_t.z)
					w["wheel_spin"] = float(w["wheel_spin"]) + step_d * 3.0

			WorkerState.COLLECT:
				var rem_t: float = float(w["state_timer"]) - dt
				w["state_timer"] = rem_t
				if rem_t <= 0.0:
					var ti: int = int(w["target_node"])
					if ti >= 0 and ti < MAX_RUBBLE_NODES and bool(rubble_nodes[ti]["active"]):
						var n: Dictionary = rubble_nodes[ti]
						var take: int = mini(max_carry - int(w["carried"]), maxi(1, int(n["mass"])))
						var frac: float = float(take) / float(maxi(1, int(n["mass"])))
						var take_val: float = float(n["value"]) * frac
						w["carried"] = int(w["carried"]) + take
						w["carried_value"] = float(w["carried_value"]) + take_val
						w["carried_color"] = n["color"]
						n["mass"] = int(n["mass"]) - take
						n["value"] = maxf(0.0, float(n["value"]) - take_val)
						n["claimed_by"] = -1
						if int(n["mass"]) <= 0:
							n["active"] = false
							_active_rubble_count = maxi(0, _active_rubble_count - 1)
					w["target_node"] = -1
					# If capacity remains, grab another nearby node; else haul to Dugout!
					if int(w["carried"]) < max_carry:
						var more_n: int = _find_nearest_unclaimed_rubble(pos)
						if more_n >= 0 and pos.distance_to(rubble_nodes[more_n]["pos"] as Vector3) <= 8.0:
							rubble_nodes[more_n]["claimed_by"] = w_i
							w["target_node"] = more_n
							w["state"] = WorkerState.RUN_TO_RUBBLE
							continue
					w["state"] = WorkerState.HAUL_TO_DUGOUT if int(w["carried"]) > 0 else WorkerState.IDLE

			WorkerState.HAUL_TO_DUGOUT:
				var to_d: Vector3 = depot_pos - pos
				var dist: float = to_d.length()
				if dist <= 1.25:
					w["state"] = WorkerState.PROCESS
					w["state_timer"] = PROCESS_TIME_SEC
				else:
					var step_d: float = minf(dist, move_spd * dt)
					pos += (to_d / dist) * step_d
					w["pos"] = pos
					w["heading"] = atan2(to_d.x, to_d.z)
					w["wheel_spin"] = float(w["wheel_spin"]) + step_d * 3.0

			WorkerState.PROCESS:
				var rem_p: float = float(w["state_timer"]) - dt
				w["state_timer"] = rem_p
				if rem_p <= 0.0:
					var chunks: int = maxi(0, int(w["carried"]))
					var raw_v: float = maxf(0.0, float(w["carried_value"]))
					var gained: float = 0.0
					if chunks > 0 and econ != null:
						# Purely ADDITIVE ~10% bonus Scrap on top of immediate impact Scrap!
						var base_bonus: float = maxf(0.25, raw_v * 0.10) * tier_yield * stage_mult
						gained = econ.add_scrap(base_bonus, 1.0, "salvage")
						total_chunks_hauled += chunks
						total_scrap_salvaged += gained
						if side < 0:
							depot_pulse_l = 1.0
						else:
							depot_pulse_r = 1.0
						out_events.append({
							"type": "salvage_delivered",
							"pos": depot_pos + Vector3(0.0, 1.4, 0.0),
							"scrap": gained,
							"chunks": chunks,
							"tier": equip_tier,
							"worker_idx": w_i,
						})
					w["carried"] = 0
					w["carried_value"] = 0.0
					w["state"] = WorkerState.IDLE


func get_snapshot() -> Dictionary:
	return {
		"active_workers": active_workers,
		"equip_tier": equip_tier,
		"active_rubble": _active_rubble_count,
		"total_chunks_hauled": total_chunks_hauled,
		"total_scrap_salvaged": total_scrap_salvaged,
		"conveyor_active": conveyor_active,
	}
