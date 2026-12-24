class_name DemoPropsSystem
extends RefCounted

## Milestone 11: Teardown-style Interactive Demolition Props Simulation System.
## Pure RefCounted simulation module (zero Node/rendering dependencies, deterministic RNG).
## - Pressurized Rocket Fuel Tanks (MAT_ROCKET_TANK = 52): erratic 1.2s tunnel-carving flight -> r=6.0 fireball.
## - Suspended Wrecking Cranes (MAT_CRANE_CABLE = 53): cable snap -> 1.4s damped pendulum smashing r=3.4 craters.
## - Copper Electrical Conduits (MAT_COPPER_CONDUIT = 54): Lightning BFS (<=96 cells) pulsing arcs that detonate
##   adjacent explosives & crack adjacent masonry.

const MAX_ROCKETS: int = 4
const MAX_CRANES: int = 4
const MAX_SURGES: int = 8
const MAX_ROTORS: int = 4
const MAX_CONDUIT_BFS_CELLS: int = 96

const ROCKET_DURATION: float = 1.2
const ROCKET_SPEED: float = 22.0
const ROCKET_CARVE_INTERVAL: float = 0.10
const ROCKET_TUNNEL_RADIUS: float = 1.8
const ROCKET_DETONATE_RADIUS: float = 6.0

const CRANE_SWING_DURATION: float = 1.4
const CRANE_SMASH_INTERVAL: float = 0.22
const CRANE_SMASH_RADIUS: float = 3.4
const CRANE_MIN_CABLE_CELLS: int = 3

const ROTOR_DURATION: float = 1.3
const ROTOR_SPEED: float = 19.5
const ROTOR_SLICE_INTERVAL: float = 0.08
const ROTOR_SLICE_RADIUS: float = 2.2
const ROTOR_CRASH_RADIUS: float = 3.2
const ROTOR_VISUAL_RADIUS: float = 1.15

const SURGE_DURATION: float = 0.65
const SURGE_COOLDOWN_SEC: float = 0.45

const _DIRS_6: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]

var _rockets: Array[Dictionary] = []
var _cranes: Array[Dictionary] = []
var _surges: Array[Dictionary] = []
var _rotors: Array[Dictionary] = []
var _surge_cooldowns: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 20261224
	for i: int in range(MAX_ROCKETS):
		_rockets.append({
			"id": i, "active": false, "pos": Vector3.ZERO, "vel": Vector3.FORWARD,
			"dir": Vector3.FORWARD, "ttl": 0.0, "max_ttl": ROCKET_DURATION,
			"carve_cd": 0.0, "wobble_phase": 0.0, "wobble_freq": 10.0,
		})
	for i: int in range(MAX_CRANES):
		_cranes.append({
			"id": i, "active": false, "snapped": false, "settled": false,
			"pivot": Vector3.ZERO, "bob_pos": Vector3.ZERO, "cable_length": 4.0,
			"swing_dir": Vector3.RIGHT, "angle": 0.0, "ttl": 0.0, "max_ttl": CRANE_SWING_DURATION,
			"smash_cd": 0.0, "cable_cells": [],
		})
	for i: int in range(MAX_SURGES):
		_surges.append({
			"id": i, "active": false, "pos": Vector3.ZERO, "from_pos": Vector3.ZERO,
			"progress": 0.0, "ttl": 0.0, "max_ttl": SURGE_DURATION, "path": PackedVector3Array(),
		})
	for i: int in range(MAX_ROTORS):
		_rotors.append({
			"id": i, "active": false, "detached": false, "pos": Vector3.ZERO,
			"vel": Vector3.ZERO, "dir": Vector3.RIGHT, "spin_angle": 0.0,
			"is_brass": false, "radius": ROTOR_VISUAL_RADIUS,
			"ttl": 0.0, "max_ttl": ROTOR_DURATION, "slice_cd": 0.0, "hub_cells": [],
		})


func clear() -> void:
	_surge_cooldowns.clear()
	for r: Dictionary in _rockets:
		r["active"] = false; r["ttl"] = 0.0; r["carve_cd"] = 0.0
	for c: Dictionary in _cranes:
		c["active"] = false; c["snapped"] = false; c["settled"] = false
		c["ttl"] = 0.0; c["smash_cd"] = 0.0; c["cable_cells"] = []
	for s: Dictionary in _surges:
		s["active"] = false; s["ttl"] = 0.0; s["progress"] = 0.0; s["path"] = PackedVector3Array()
	for rt: Dictionary in _rotors:
		rt["active"] = false; rt["detached"] = false; rt["ttl"] = 0.0
		rt["slice_cd"] = 0.0; rt["hub_cells"] = []


func get_active_rotor_count() -> int:
	var n: int = 0
	for rt: Dictionary in _rotors:
		if bool(rt["active"]):
			n += 1
	return n


func get_active_rocket_count() -> int:
	var n: int = 0
	for r: Dictionary in _rockets:
		if bool(r["active"]):
			n += 1
	return n


func get_active_crane_count() -> int:
	var n: int = 0
	for c: Dictionary in _cranes:
		if bool(c["active"]):
			n += 1
	return n


func get_active_surge_count() -> int:
	var n: int = 0
	for s: Dictionary in _surges:
		if bool(s["active"]):
			n += 1
	return n


func get_snapshot() -> Dictionary:
	var r_out: Array[Dictionary] = []
	for r: Dictionary in _rockets:
		r_out.append({
			"id": int(r["id"]), "active": bool(r["active"]),
			"pos": r["pos"], "vel": r["vel"], "dir": r["dir"],
			"ttl": float(r["ttl"]), "max_ttl": float(r["max_ttl"]),
		})
	var c_out: Array[Dictionary] = []
	for c: Dictionary in _cranes:
		c_out.append({
			"id": int(c["id"]), "active": bool(c["active"]),
			"snapped": bool(c["snapped"]), "settled": bool(c["settled"]),
			"pivot": c["pivot"], "bob_pos": c["bob_pos"],
			"cable_length": float(c["cable_length"]), "swing_dir": c["swing_dir"],
			"angle": float(c["angle"]), "ttl": float(c["ttl"]), "max_ttl": float(c["max_ttl"]),
		})
	var s_out: Array[Dictionary] = []
	for s: Dictionary in _surges:
		s_out.append({
			"id": int(s["id"]), "active": bool(s["active"]),
			"pos": s["pos"], "from_pos": s["from_pos"],
			"progress": float(s["progress"]), "ttl": float(s["ttl"]),
		})
	var rt_out: Array[Dictionary] = []
	for rt: Dictionary in _rotors:
		rt_out.append({
			"id": int(rt["id"]), "active": bool(rt["active"]), "detached": bool(rt["detached"]),
			"pos": rt["pos"], "vel": rt["vel"], "dir": rt["dir"],
			"spin_angle": float(rt["spin_angle"]), "is_brass": bool(rt["is_brass"]),
			"radius": float(rt["radius"]), "ttl": float(rt["ttl"]), "max_ttl": float(rt["max_ttl"]),
		})
	return {"rockets": r_out, "cranes": c_out, "surges": s_out, "rotors": rt_out}


## Scans a loaded VoxelGrid for vertical MAT_CRANE_CABLE columns and MAT_MACHINERY_ROTOR hubs.
func scan_stage_props(grid: VoxelGrid, biome_id: int = -1) -> int:
	clear()
	if grid == null:
		return 0
	var mats: PackedByteArray = grid.materials
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = w * h
	var center_x: float = float(w) * 0.5
	var found: int = 0

	for cz: int in range(d):
		if found >= MAX_CRANES:
			break
		var z_off: int = cz * slice
		for cx: int in range(w):
			if found >= MAX_CRANES:
				break
			var run_start: int = -1
			for cy: int in range(h):
				var is_cable: bool = (mats[z_off + cy * w + cx] == VoxelPalettes.MAT_CRANE_CABLE)
				if is_cable and run_start < 0:
					run_start = cy
				elif (not is_cable or cy == h - 1) and run_start >= 0:
					var run_end: int = cy if is_cable else (cy - 1)
					var run_len: int = run_end - run_start + 1
					if run_len >= CRANE_MIN_CABLE_CELLS:
						var cells: Array[Vector3i] = []
						for yk: int in range(run_start, run_end + 1):
							cells.append(Vector3i(cx, yk, cz))
						var pivot: Vector3 = grid.cell_to_world_center(Vector3i(cx, run_end, cz))
						var bob: Vector3 = grid.cell_to_world_center(Vector3i(cx, run_start, cz))
						var swing_x: float = 1.0 if float(cx) < center_x else -1.0
						var sdir: Vector3 = Vector3(swing_x, 0.0, -0.35).normalized()
						if register_crane(pivot, maxf(3.0, pivot.y - bob.y), sdir, cells) >= 0:
							found += 1
					run_start = -1
					if found >= MAX_CRANES:
						break
	_scan_stage_rotors(grid, biome_id)
	return found


func _scan_stage_rotors(grid: VoxelGrid, biome_id: int) -> int:
	var mats: PackedByteArray = grid.materials
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = w * h
	var center_x: float = float(w) * 0.5
	var is_brass: bool = (biome_id == VoxelTypes.BiomeId.CLOCKWORK_GORGE or biome_id == VoxelTypes.BiomeId.GOLDEN_VIADUCT)
	var visited: Dictionary = {}
	var found: int = 0

	for cz: int in range(d):
		if found >= MAX_ROTORS:
			break
		var z_off: int = cz * slice
		for cy: int in range(h):
			var row_off: int = z_off + cy * w
			for cx: int in range(w):
				var idx: int = row_off + cx
				if mats[idx] != VoxelPalettes.MAT_MACHINERY_ROTOR or visited.has(idx):
					continue
				var hub_cells: Array[Vector3i] = []
				var q: Array[Vector3i] = [Vector3i(cx, cy, cz)]
				visited[idx] = true
				var sum_w := Vector3.ZERO
				var qh: int = 0
				while qh < q.size() and hub_cells.size() < 27:
					var cur: Vector3i = q[qh]
					qh += 1
					hub_cells.append(cur)
					sum_w += grid.cell_to_world_center(cur)
					for step_d: Vector3i in _DIRS_6:
						var nx: int = cur.x + step_d.x; var ny: int = cur.y + step_d.y; var nz: int = cur.z + step_d.z
						if grid.in_bounds(nx, ny, nz):
							var nidx: int = grid.idx(nx, ny, nz)
							if not visited.has(nidx) and mats[nidx] == VoxelPalettes.MAT_MACHINERY_ROTOR:
								visited[nidx] = true
								q.append(Vector3i(nx, ny, nz))
				var hub_pos: Vector3 = sum_w / float(maxi(1, hub_cells.size()))
				var aim_x: float = 1.0 if float(cx) < center_x else -1.0
				var ldir: Vector3 = Vector3(aim_x * 0.85, 0.04, -0.52).normalized()
				if register_rotor(hub_pos, ldir, is_brass, hub_cells) >= 0:
					found += 1
					if found >= MAX_ROTORS:
						return found
	return found


func register_rotor(
	pos: Vector3,
	launch_dir: Vector3 = Vector3.RIGHT,
	is_brass: bool = false,
	hub_cells: Array[Vector3i] = []
) -> int:
	var slot: int = -1
	for i: int in range(MAX_ROTORS):
		if not bool(_rotors[i]["active"]):
			slot = i
			break
	if slot < 0:
		return -1
	var dir: Vector3 = launch_dir if launch_dir.length_squared() > 1e-4 else Vector3(0.85, 0.04, -0.52)
	dir = dir.normalized()
	var rt: Dictionary = _rotors[slot]
	rt["active"] = true
	rt["detached"] = false
	rt["pos"] = pos
	rt["vel"] = Vector3.ZERO
	rt["dir"] = dir
	rt["spin_angle"] = float(slot) * 1.1
	rt["is_brass"] = is_brass
	rt["radius"] = ROTOR_VISUAL_RADIUS
	rt["ttl"] = ROTOR_DURATION
	rt["max_ttl"] = ROTOR_DURATION
	rt["slice_cd"] = 0.0
	rt["hub_cells"] = hub_cells.duplicate()
	return slot


func detach_rotor(rotor_id: int, sim: Variant, out_events: Array[Dictionary]) -> bool:
	if rotor_id < 0 or rotor_id >= MAX_ROTORS:
		return false
	var rt: Dictionary = _rotors[rotor_id]
	if not bool(rt["active"]) or bool(rt["detached"]):
		return false
	rt["detached"] = true
	rt["ttl"] = ROTOR_DURATION
	rt["slice_cd"] = ROTOR_SLICE_INTERVAL * 0.5
	var dir: Vector3 = (rt["dir"] as Vector3).normalized()
	rt["vel"] = dir * ROTOR_SPEED
	if sim != null and sim.grid != null:
		for cell_v: Variant in (rt["hub_cells"] as Array):
			var cc: Vector3i = Vector3i(cell_v)
			if sim.grid.in_bounds(cc.x, cc.y, cc.z) and sim.grid.get_mat(cc.x, cc.y, cc.z) == VoxelPalettes.MAT_MACHINERY_ROTOR:
				sim.grid.set_voxel(cc.x, cc.y, cc.z, 0)
	out_events.append({
		"type": "rotor_detach",
		"rotor_id": rotor_id,
		"pos": rt["pos"],
		"dir": dir,
		"is_brass": bool(rt["is_brass"]),
	})
	return true


func register_crane(
	pivot: Vector3,
	cable_length: float,
	swing_dir: Vector3 = Vector3.RIGHT,
	cable_cells: Array[Vector3i] = []
) -> int:
	var slot: int = -1
	for i: int in range(MAX_CRANES):
		if not bool(_cranes[i]["active"]):
			slot = i
			break
	if slot < 0:
		return -1
	var flat_dir := Vector3(swing_dir.x, 0.0, swing_dir.z)
	if flat_dir.length_squared() < 1e-4:
		flat_dir = Vector3.RIGHT
	flat_dir = flat_dir.normalized()
	var clen: float = clampf(cable_length, 2.5, 16.0)
	var c: Dictionary = _cranes[slot]
	c["active"] = true
	c["snapped"] = false
	c["settled"] = false
	c["pivot"] = pivot
	c["cable_length"] = clen
	c["swing_dir"] = flat_dir
	c["angle"] = -0.25
	c["bob_pos"] = pivot + Vector3(0.0, -clen, 0.0)
	c["ttl"] = CRANE_SWING_DURATION
	c["max_ttl"] = CRANE_SWING_DURATION
	c["smash_cd"] = 0.0
	c["cable_cells"] = cable_cells.duplicate()
	return slot


func launch_rocket_tank(
	pos: Vector3,
	init_dir: Vector3 = Vector3.ZERO,
	out_events: Array[Dictionary] = []
) -> int:
	var slot: int = -1
	for i: int in range(MAX_ROCKETS):
		if not bool(_rockets[i]["active"]):
			slot = i
			break
	if slot < 0:
		return -1
	var dir: Vector3 = init_dir
	if dir.length_squared() < 1e-4:
		dir = Vector3(_rng.randf_range(-0.45, 0.45), _rng.randf_range(0.18, 0.55), -1.0).normalized()
	else:
		dir = dir.normalized()
	var r: Dictionary = _rockets[slot]
	r["active"] = true
	r["pos"] = pos
	r["dir"] = dir
	r["vel"] = dir * ROCKET_SPEED
	r["ttl"] = ROCKET_DURATION
	r["max_ttl"] = ROCKET_DURATION
	r["carve_cd"] = ROCKET_CARVE_INTERVAL * 0.5
	r["wobble_phase"] = _rng.randf_range(0.0, TAU)
	r["wobble_freq"] = _rng.randf_range(9.0, 14.0)
	out_events.append({
		"type": "rocket_tank_launch",
		"rocket_id": slot,
		"pos": pos,
		"dir": dir,
	})
	return slot


func snap_crane(crane_id: int, sim: Variant, out_events: Array[Dictionary]) -> bool:
	if crane_id < 0 or crane_id >= MAX_CRANES:
		return false
	var c: Dictionary = _cranes[crane_id]
	if not bool(c["active"]) or bool(c["snapped"]):
		return false
	c["snapped"] = true
	c["settled"] = false
	c["ttl"] = CRANE_SWING_DURATION
	c["smash_cd"] = 0.05
	if sim != null and sim.grid != null:
		for cell_v: Variant in (c["cable_cells"] as Array):
			var cc: Vector3i = Vector3i(cell_v)
			if sim.grid.in_bounds(cc.x, cc.y, cc.z) and sim.grid.get_mat(cc.x, cc.y, cc.z) == VoxelPalettes.MAT_CRANE_CABLE:
				sim.grid.set_voxel(cc.x, cc.y, cc.z, 0)
	out_events.append({
		"type": "crane_cable_snap",
		"crane_id": crane_id,
		"pivot": c["pivot"],
		"pos": c["bob_pos"],
		"bob_pos": c["bob_pos"],
	})
	return true


func trigger_conduit_surge(
	sim: Variant,
	start_cell: Vector3i,
	out_events: Array[Dictionary]
) -> Dictionary:
	if sim == null or sim.grid == null:
		return {}
	var grid: VoxelGrid = sim.grid
	if not grid.in_bounds(start_cell.x, start_cell.y, start_cell.z):
		return {}
	var cd_key: String = "%d_%d_%d" % [start_cell.x, start_cell.y, start_cell.z]
	if float(_surge_cooldowns.get(cd_key, 0.0)) > 0.0:
		return {}
	_surge_cooldowns[cd_key] = SURGE_COOLDOWN_SEC

	var visited: Dictionary = {}
	var queue: Array[Vector3i] = [start_cell]
	var conduit_cells: Array[Vector3i] = []
	visited[grid.idx(start_cell.x, start_cell.y, start_cell.z)] = true

	var head: int = 0
	while head < queue.size() and conduit_cells.size() < MAX_CONDUIT_BFS_CELLS:
		var cur: Vector3i = queue[head]
		head += 1
		conduit_cells.append(cur)
		for d: Vector3i in _DIRS_6:
			var nx: int = cur.x + d.x
			var ny: int = cur.y + d.y
			var nz: int = cur.z + d.z
			if not grid.in_bounds(nx, ny, nz):
				continue
			var nidx: int = grid.idx(nx, ny, nz)
			if visited.has(nidx):
				continue
			if grid.materials[nidx] == VoxelPalettes.MAT_COPPER_CONDUIT:
				visited[nidx] = true
				queue.append(Vector3i(nx, ny, nz))

	var path_pts := PackedVector3Array()
	var adj_visited: Dictionary = {}
	var exp_triggered: int = 0
	var masonry_cracked: int = 0
	var origin_w: Vector3 = grid.cell_to_world_center(start_cell)

	for cc: Vector3i in conduit_cells:
		path_pts.append(grid.cell_to_world_center(cc))
		for d: Vector3i in _DIRS_6:
			var ax: int = cc.x + d.x
			var ay: int = cc.y + d.y
			var az: int = cc.z + d.z
			if not grid.in_bounds(ax, ay, az):
				continue
			var aidx: int = grid.idx(ax, ay, az)
			if adj_visited.has(aidx):
				continue
			var amat: int = grid.materials[aidx]
			if amat == 0 or amat == VoxelPalettes.MAT_COPPER_CONDUIT:
				continue
			adj_visited[aidx] = true
			var akind: int = VoxelPalettes.get_kind(amat)
			if akind == VoxelTypes.BrickKind.INDESTRUCTIBLE or akind == VoxelTypes.BrickKind.VAULT_GATE or akind == VoxelTypes.BrickKind.BUMPER:
				continue
			if akind == VoxelTypes.BrickKind.EXPLOSIVE:
				exp_triggered += 1
				var ap: Vector3 = grid.cell_to_world_center(Vector3i(ax, ay, az))
				grid.damage_cell(Vector3i(ax, ay, az), 99, true)
				if amat == VoxelPalettes.MAT_ROCKET_TANK:
					launch_rocket_tank(ap, Vector3.ZERO, out_events)
			else:
				var dres: Dictionary = grid.damage_cell(Vector3i(ax, ay, az), 2, false)
				if bool(dres.get("hit", false)):
					masonry_cracked += 1
					if bool(dres.get("broken", false)):
						sim.stage_voxels_destroyed += 1
						sim._award_voxel_scrap(1.0, 1.0, "elemental")
					else:
						grid.set_elem_status(ax, ay, az, VoxelTypes.ElemStatus.SHOCKED, 3.0)

	_spawn_surge_visual(path_pts, origin_w)
	var ev: Dictionary = {
		"type": "conduit_surge",
		"origin": origin_w,
		"pos": path_pts[path_pts.size() - 1] if not path_pts.is_empty() else origin_w,
		"cell_count": conduit_cells.size(),
		"explosives_triggered": exp_triggered,
		"masonry_cracked": masonry_cracked,
		"path_points": path_pts,
	}
	out_events.append(ev)
	return ev


## Inspects newly emitted tick events to trigger Rocket Tanks, Crane Cable Snaps, and Copper Conduit Surges.
func observe_events(sim: Variant, events: Array[Dictionary]) -> void:
	if sim == null or sim.grid == null or events.is_empty():
		return
	var triggered_events: Array[Dictionary] = []
	var ev_count: int = events.size()
	for i: int in range(ev_count):
		var ev: Dictionary = events[i]
		var etype: String = str(ev.get("type", ""))
		var mat_id: int = int(ev.get("mat_id", 0))
		if etype == "brick_break" or etype == "brick_hit":
			if mat_id == VoxelPalettes.MAT_ROCKET_TANK:
				var rpos: Vector3 = ev.get("pos", Vector3.ZERO)
				if etype == "brick_hit" and ev.has("cell"):
					var rcell: Vector3i = Vector3i(ev["cell"])
					if sim.grid.in_bounds(rcell.x, rcell.y, rcell.z):
						sim.grid.set_voxel(rcell.x, rcell.y, rcell.z, 0)
				launch_rocket_tank(rpos, Vector3.ZERO, triggered_events)
			elif mat_id == VoxelPalettes.MAT_CRANE_CABLE and etype == "brick_break":
				_handle_cable_break_cell(sim, Vector3i(ev.get("cell", Vector3i(-1, -1, -1))), ev.get("pos", Vector3.ZERO), triggered_events)
			elif mat_id == VoxelPalettes.MAT_COPPER_CONDUIT and int(ev.get("element", 0)) == VoxelTypes.Element.LIGHTNING:
				if ev.has("cell"):
					trigger_conduit_surge(sim, Vector3i(ev["cell"]), triggered_events)
			elif mat_id == VoxelPalettes.MAT_MACHINERY_ROTOR:
				_handle_rotor_hit_cell(sim, Vector3i(ev.get("cell", Vector3i(-1, -1, -1))), ev.get("pos", Vector3.ZERO), triggered_events)
		elif etype == "rocket_tank_hit":
			launch_rocket_tank(ev.get("pos", Vector3.ZERO), Vector3.ZERO, triggered_events)
		elif etype == "rotor_hit":
			_handle_rotor_hit_cell(sim, Vector3i(-1, -1, -1), ev.get("pos", Vector3.ZERO), triggered_events)
		elif etype == "lightning_flyby" and mat_id == VoxelPalettes.MAT_COPPER_CONDUIT and ev.has("cell"):
			trigger_conduit_surge(sim, Vector3i(ev["cell"]), triggered_events)
		elif etype == "lightning_flyby" and mat_id == VoxelPalettes.MAT_MACHINERY_ROTOR:
			_handle_rotor_hit_cell(sim, Vector3i(ev.get("cell", Vector3i(-1, -1, -1))), ev.get("to", Vector3.ZERO), triggered_events)
	if not triggered_events.is_empty():
		events.append_array(triggered_events)


func step(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if sim == null or sim.grid == null or dt <= 0.0:
		return
	_tick_surge_cooldowns(dt)
	_step_rockets(sim, dt, out_events)
	_step_cranes(sim, dt, out_events)
	_step_rotors(sim, dt, out_events)
	_step_surges(dt)


func _tick_surge_cooldowns(dt: float) -> void:
	if _surge_cooldowns.is_empty():
		return
	var expired: Array[String] = []
	for k: Variant in _surge_cooldowns.keys():
		var ks: String = str(k)
		var rem: float = float(_surge_cooldowns[ks]) - dt
		if rem <= 0.0:
			expired.append(ks)
		else:
			_surge_cooldowns[ks] = rem
	for ek: String in expired:
		_surge_cooldowns.erase(ek)


func _step_rockets(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	var cmin: Vector3 = grid.court_min + Vector3(0.8, 1.2, 0.8)
	var cmax: Vector3 = grid.court_max - Vector3(0.8, 0.8, 0.8)
	for r: Dictionary in _rockets:
		if not bool(r["active"]):
			continue
		var ttl: float = float(r["ttl"]) - dt
		var pos: Vector3 = r["pos"]
		var dir: Vector3 = r["dir"]
		var wphase: float = float(r["wobble_phase"]) + float(r["wobble_freq"]) * dt
		r["wobble_phase"] = wphase

		# Erratic helical thrust wobble kept biased into structure elevation band [2.5..12.5]
		var y_bias: float = -2.2 if pos.y > 11.5 else (1.8 if pos.y < 3.0 else 0.0)
		var wobble := Vector3(sin(wphase) * 2.4, cos(wphase * 1.37) * 1.6 + y_bias, sin(wphase * 0.7) * 0.8)
		dir = (dir + wobble * dt).normalized()
		pos += dir * (ROCKET_SPEED * dt)
		if pos.x < cmin.x or pos.x > cmax.x:
			dir.x = -dir.x; pos.x = clampf(pos.x, cmin.x, cmax.x)
		if pos.y < cmin.y or pos.y > cmax.y:
			dir.y = -dir.y; pos.y = clampf(pos.y, cmin.y, cmax.y)
		if pos.z < cmin.z or pos.z > cmax.z:
			dir.z = -dir.z; pos.z = clampf(pos.z, cmin.z, cmax.z)
		dir = dir.normalized()
		r["pos"] = pos; r["dir"] = dir; r["vel"] = dir * ROCKET_SPEED

		var carve_cd: float = float(r["carve_cd"]) - dt
		if carve_cd <= 0.0 and ttl > 0.0:
			carve_cd = ROCKET_CARVE_INTERVAL
			var t_seed: int = _safe_seed(pos, int(r["id"]) + 11, sim.sim_tick)
			var tc: Dictionary = grid.carve_crater(pos, ROCKET_TUNNEL_RADIUS, 30.0, VoxelTypes.Element.FIRE, t_seed, -dir, dir * ROCKET_SPEED, 0.0)
			_credit_crater(sim, tc, pos, out_events)
		r["carve_cd"] = carve_cd

		if ttl <= 0.0:
			r["active"] = false; r["ttl"] = 0.0
			var d_seed: int = _safe_seed(pos, int(r["id"]) + 73, sim.sim_tick)
			var dc: Dictionary = grid.carve_crater(pos, ROCKET_DETONATE_RADIUS, 68.0, VoxelTypes.Element.FIRE, d_seed, Vector3.UP, Vector3.ZERO, 0.0)
			var d_cnt: int = _credit_crater(sim, dc, pos, out_events)
			out_events.append({
				"type": "rocket_tank_detonate",
				"rocket_id": int(r["id"]),
				"pos": pos,
				"radius": ROCKET_DETONATE_RADIUS,
				"destroyed_count": d_cnt,
				"rubble_positions": dc.get("rubble_positions", PackedVector3Array()),
				"rubble_colors": dc.get("rubble_colors", PackedColorArray()),
			})
		else:
			r["ttl"] = ttl


func _step_cranes(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	for c: Dictionary in _cranes:
		if not bool(c["active"]) or bool(c["settled"]):
			continue
		if not bool(c["snapped"]):
			var cells: Array = c["cable_cells"] as Array
			for cell_v: Variant in cells:
				var cc: Vector3i = Vector3i(cell_v)
				if grid.in_bounds(cc.x, cc.y, cc.z) and grid.get_mat(cc.x, cc.y, cc.z) != VoxelPalettes.MAT_CRANE_CABLE:
					snap_crane(int(c["id"]), sim, out_events)
					break
			continue

		var ttl: float = float(c["ttl"]) - dt
		var elapsed: float = CRANE_SWING_DURATION - maxf(0.0, ttl)
		var angle: float = -1.05 * cos(elapsed * 4.2) * exp(-elapsed * 0.45)
		var pivot: Vector3 = c["pivot"]
		var clen: float = float(c["cable_length"])
		var sdir: Vector3 = c["swing_dir"]
		var bob: Vector3 = pivot + sdir * (sin(angle) * clen) + Vector3(0.0, -cos(angle) * clen, 0.0)
		bob.y = maxf(VoxelTypes.APRON_GROUND_Y + 0.6, bob.y)
		c["angle"] = angle
		c["bob_pos"] = bob

		var smash_cd: float = float(c["smash_cd"]) - dt
		if smash_cd <= 0.0:
			smash_cd = CRANE_SMASH_INTERVAL
			var s_seed: int = _safe_seed(bob, int(c["id"]) + 31, sim.sim_tick)
			var sc: Dictionary = grid.carve_crater(bob, CRANE_SMASH_RADIUS, 54.0, VoxelTypes.Element.NONE, s_seed, sdir, sdir * 16.0, 0.0)
			var d_cnt: int = _credit_crater(sim, sc, bob, out_events)
			if d_cnt > 0 or elapsed <= CRANE_SMASH_INTERVAL * 1.5:
				out_events.append({
					"type": "crane_pendulum_smash",
					"crane_id": int(c["id"]),
					"pos": bob,
					"radius": CRANE_SMASH_RADIUS,
					"destroyed_count": d_cnt,
					"rubble_positions": sc.get("rubble_positions", PackedVector3Array()),
					"rubble_colors": sc.get("rubble_colors", PackedColorArray()),
				})
		c["smash_cd"] = smash_cd

		if ttl <= 0.0:
			c["ttl"] = 0.0
			c["settled"] = true
			c["active"] = false
		else:
			c["ttl"] = ttl


func _step_surges(dt: float) -> void:
	for s: Dictionary in _surges:
		if not bool(s["active"]):
			continue
		var ttl: float = float(s["ttl"]) - dt
		if ttl <= 0.0:
			s["active"] = false; s["ttl"] = 0.0; s["progress"] = 1.0
			continue
		s["ttl"] = ttl
		var max_t: float = maxf(0.05, float(s["max_ttl"]))
		var prog: float = clampf(1.0 - ttl / max_t, 0.0, 1.0)
		s["progress"] = prog
		var pts: PackedVector3Array = s["path"]
		if pts.size() >= 2:
			var f_idx: float = prog * float(pts.size() - 1)
			var i0: int = clampi(int(floor(f_idx)), 0, pts.size() - 2)
			var frac: float = f_idx - float(i0)
			s["from_pos"] = pts[i0]
			s["pos"] = pts[i0].lerp(pts[i0 + 1], frac)


func _spawn_surge_visual(path_pts: PackedVector3Array, origin_w: Vector3) -> void:
	var slot: int = -1
	for i: int in range(MAX_SURGES):
		if not bool(_surges[i]["active"]):
			slot = i
			break
	if slot < 0:
		slot = 0
	var s: Dictionary = _surges[slot]
	s["active"] = true
	s["pos"] = origin_w
	s["from_pos"] = origin_w
	s["progress"] = 0.0
	s["ttl"] = SURGE_DURATION
	s["max_ttl"] = SURGE_DURATION
	s["path"] = path_pts


func _handle_cable_break_cell(
	sim: Variant,
	cell: Vector3i,
	world_pos: Vector3,
	out_events: Array[Dictionary]
) -> void:
	for c: Dictionary in _cranes:
		if not bool(c["active"]) or bool(c["snapped"]):
			continue
		if (c["cable_cells"] as Array).has(cell):
			snap_crane(int(c["id"]), sim, out_events)
			return
	# Fallback if a MAT_CRANE_CABLE cell was painted dynamically after stage scan
	var cid: int = register_crane(world_pos + Vector3(0.0, 4.5, 0.0), 4.5, Vector3(1.0, 0.0, -0.35), [cell])
	if cid >= 0:
		snap_crane(cid, sim, out_events)


func _handle_rotor_hit_cell(
	sim: Variant,
	cell: Vector3i,
	world_pos: Vector3,
	out_events: Array[Dictionary]
) -> void:
	for rt: Dictionary in _rotors:
		if not bool(rt["active"]) or bool(rt["detached"]):
			continue
		if (cell.x >= 0 and (rt["hub_cells"] as Array).has(cell)) or (rt["pos"] as Vector3).distance_squared_to(world_pos) <= 4.0:
			detach_rotor(int(rt["id"]), sim, out_events)
			return
	var aim_x: float = 1.0 if world_pos.x < 0.0 else -1.0
	var is_brass: bool = (sim != null and sim.stage_meta != null and (sim.stage_meta.biome_id == VoxelTypes.BiomeId.CLOCKWORK_GORGE or sim.stage_meta.biome_id == VoxelTypes.BiomeId.GOLDEN_VIADUCT))
	var hub_c: Array[Vector3i] = [cell] if cell.x >= 0 else []
	var rid: int = register_rotor(world_pos, Vector3(aim_x * 0.85, 0.04, -0.52), is_brass, hub_c)
	if rid >= 0:
		detach_rotor(rid, sim, out_events)


func _step_rotors(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	var cmin: Vector3 = grid.court_min + Vector3(0.9, VoxelTypes.APRON_GROUND_Y + 0.8, 0.9)
	var cmax: Vector3 = grid.court_max - Vector3(0.9, 1.0, 0.9)
	for rt: Dictionary in _rotors:
		if not bool(rt["active"]):
			continue
		if not bool(rt["detached"]):
			rt["spin_angle"] = fmod(float(rt["spin_angle"]) + 8.5 * dt, TAU)
			for cell_v: Variant in (rt["hub_cells"] as Array):
				var cc: Vector3i = Vector3i(cell_v)
				if grid.in_bounds(cc.x, cc.y, cc.z) and grid.get_mat(cc.x, cc.y, cc.z) != VoxelPalettes.MAT_MACHINERY_ROTOR:
					detach_rotor(int(rt["id"]), sim, out_events)
					break
			continue

		rt["spin_angle"] = fmod(float(rt["spin_angle"]) + 28.0 * dt, TAU)
		var ttl: float = float(rt["ttl"]) - dt
		var pos: Vector3 = rt["pos"]
		var dir: Vector3 = (rt["dir"] as Vector3).normalized()
		# Gyroscopic buzzsaw curve slightly arcing inward while keeping crisp masonry-tearing plane
		var yaw_wobble: float = sin((ROTOR_DURATION - maxf(0.0, ttl)) * 7.5) * 0.65 * dt
		dir = dir.rotated(Vector3.UP, yaw_wobble).normalized()
		pos += dir * (ROTOR_SPEED * dt)
		if pos.x < cmin.x or pos.x > cmax.x:
			dir.x = -dir.x; pos.x = clampf(pos.x, cmin.x, cmax.x)
		if pos.y < cmin.y or pos.y > cmax.y:
			dir.y = -dir.y; pos.y = clampf(pos.y, cmin.y, cmax.y)
		if pos.z < cmin.z or pos.z > cmax.z:
			dir.z = -dir.z; pos.z = clampf(pos.z, cmin.z, cmax.z)
		dir = dir.normalized()
		rt["pos"] = pos; rt["dir"] = dir; rt["vel"] = dir * ROTOR_SPEED

		var slice_cd: float = float(rt["slice_cd"]) - dt
		if slice_cd <= 0.0 and ttl > 0.0:
			slice_cd = ROTOR_SLICE_INTERVAL
			var s_seed: int = _safe_seed(pos, int(rt["id"]) + 53, sim.sim_tick)
			var sc: Dictionary = grid.carve_crater(pos, ROTOR_SLICE_RADIUS, 40.0, VoxelTypes.Element.NONE, s_seed, -dir, dir * ROTOR_SPEED, 0.0)
			var d_cnt: int = _credit_crater(sim, sc, pos, out_events)
			if d_cnt > 0:
				out_events.append({
					"type": "rotor_slice",
					"rotor_id": int(rt["id"]),
					"pos": pos,
					"destroyed_count": d_cnt,
					"audio_mat": int(sc.get("dominant_audio_mat", VoxelTypes.AudioMaterial.METAL)),
					"rubble_positions": sc.get("rubble_positions", PackedVector3Array()),
					"rubble_colors": sc.get("rubble_colors", PackedColorArray()),
				})
		rt["slice_cd"] = slice_cd

		if ttl <= 0.0:
			rt["active"] = false; rt["ttl"] = 0.0
			var c_seed: int = _safe_seed(pos, int(rt["id"]) + 97, sim.sim_tick)
			var cc_res: Dictionary = grid.carve_crater(pos, ROTOR_CRASH_RADIUS, 56.0, VoxelTypes.Element.FIRE, c_seed, Vector3.UP, Vector3.ZERO, 0.0)
			var cd_cnt: int = _credit_crater(sim, cc_res, pos, out_events)
			out_events.append({
				"type": "rotor_crash",
				"rotor_id": int(rt["id"]),
				"pos": pos,
				"radius": ROTOR_CRASH_RADIUS,
				"destroyed_count": cd_cnt,
				"audio_mat": VoxelTypes.AudioMaterial.METAL,
				"rubble_positions": cc_res.get("rubble_positions", PackedVector3Array()),
				"rubble_colors": cc_res.get("rubble_colors", PackedColorArray()),
			})
		else:
			rt["ttl"] = ttl


func _credit_crater(sim: Variant, crater: Dictionary, pos: Vector3, out_events: Array[Dictionary]) -> int:
	var d_cnt: int = maxi(0, int(crater.get("destroyed_count", 0)))
	if d_cnt > 0:
		sim.stage_voxels_destroyed += d_cnt
		sim._award_voxel_scrap(float(d_cnt) * 0.65, 1.35, "manual")
		var sc: int = int(crater.get("score_add", d_cnt * 20))
		if sc > 0:
			sim.score += sc
			sim.high_score = maxi(sim.high_score, sim.score)
	var cbs_v: Variant = crater.get("core_breaks", [])
	if cbs_v is Array:
		for cb_v: Variant in (cbs_v as Array):
			if cb_v is Dictionary:
				var cb: Dictionary = cb_v as Dictionary
				out_events.append({
					"type": "brick_break",
					"pos": cb.get("pos", pos),
					"mat_id": int(cb.get("mat_id", 0)),
					"color": cb.get("color", Color.MAGENTA),
					"kind": VoxelTypes.BrickKind.CORE,
					"audio_mat": VoxelTypes.AudioMaterial.CORE,
					"source": "demo_prop",
					"score": 1000,
				})
	return d_cnt


static func _safe_seed(pos: Vector3, salt: int, tick: int) -> int:
	var raw: int = (
		(int(roundf(pos.x * 17.0)) * 73856093)
		^ (int(roundf(pos.y * 17.0)) * 19349663)
		^ (int(roundf(pos.z * 17.0)) * 83492791)
		^ (salt * 2654435761)
		^ (tick * 977)
	)
	var masked: int = int(raw & 0x7FFFFFFF)
	return masked if masked > 0 else 1
