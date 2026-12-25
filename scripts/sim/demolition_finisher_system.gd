class_name DemolitionFinisherSystem
extends RefCounted

## Milestone 16: Demolition Finisher Climax System.
## Arms when >= 80% of structural voxels are destroyed (or 1 core remains at >= 60%),
## eliminating late-stage single-core cleanup chases. On the very next structural ball
## impact, shears all remaining structural supports and cores into up to 4 cohesive
## toppling collapse chunks, grants +35% bonus stage-clear Scrap, and finishes the stage
## in a dramatic climax. Pure RefCounted (zero Node/rendering dependencies).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")

const ARM_DESTROYED_PCT: float = 0.80
const ARM_LAST_CORE_PCT: float = 0.60
const BOSS_COMPONENT_OVERRIDE_PCT: float = 0.85
const MIN_INITIAL_STRUCTURE_VOXELS: int = 100
const FINISHER_BONUS_SCRAP_RATIO: float = 0.35
const MAX_COLLAPSE_CHUNKS: int = 4
const COLLAPSE_VOXEL_BONUS: int = 15
const MAX_RUBBLE_SAMPLES: int = 360
const ASSIST_HIGHLIGHT_SEC: float = 15.0
const ASSIST_HOMING_SEC: float = 25.0
const ASSIST_AUTO_ARM_SEC: float = 35.0
const HOMING_TURN_RATE: float = 1.65

var armed: bool = false
var triggered: bool = false
var target_pos: Vector3 = Vector3.ZERO
var instability_age: float = 0.0
var destroyed_pct: float = 0.0
var last_core_elapsed: float = 0.0
var assist_stage: int = 0
var last_core_pos: Vector3 = Vector3.ZERO


func reset() -> void:
	armed = false
	triggered = false
	target_pos = Vector3.ZERO
	instability_age = 0.0
	destroyed_pct = 0.0
	last_core_elapsed = 0.0
	assist_stage = 0
	last_core_pos = Vector3.ZERO


func step(dt: float) -> void:
	if armed and not triggered and dt > 0.0:
		instability_age += dt


func get_snapshot() -> Dictionary:
	return {
		"armed": armed,
		"triggered": triggered,
		"target_pos": target_pos,
		"instability_age": instability_age,
		"destroyed_pct": destroyed_pct,
		"assist_stage": assist_stage,
		"last_core_elapsed": last_core_elapsed,
		"last_core_pos": last_core_pos,
	}


func step_adaptive_assist(
	grid: VoxelGrid,
	phase: int,
	dt: float,
	out_events: Array[Dictionary],
	boss: Variant = null
) -> void:
	step(dt)
	evaluate_arming(grid, phase, out_events, boss)
	if grid == null or phase != VoxelTypes.GamePhase.PLAYING or triggered or armed:
		return
	var initial_struct: int = grid.building_voxels_initial if grid.building_voxels_initial > 0 else grid._destructible_voxels_initial
	if initial_struct < MIN_INITIAL_STRUCTURE_VOXELS:
		last_core_elapsed = 0.0
		assist_stage = 0
		last_core_pos = Vector3.ZERO
		return
	if boss != null and boss.is_active():
		var bsnap: Dictionary = boss.get_ui_snapshot()
		if int(bsnap.get("components_intact", 0)) > 1:
			last_core_elapsed = 0.0
			assist_stage = 0
			last_core_pos = Vector3.ZERO
			return
	if grid.remaining_cores != 1:
		last_core_elapsed = 0.0
		assist_stage = 0
		last_core_pos = Vector3.ZERO
		return

	last_core_elapsed += maxf(0.0, dt)
	last_core_pos = _pick_target_pos(grid)
	if last_core_elapsed >= ASSIST_HIGHLIGHT_SEC and assist_stage < 1:
		assist_stage = 1
		out_events.append({
			"type": "last_core_highlighted",
			"pos": last_core_pos,
			"elapsed": last_core_elapsed,
		})
	if last_core_elapsed >= ASSIST_HOMING_SEC and assist_stage < 2:
		assist_stage = 2
		out_events.append({
			"type": "last_core_homing_active",
			"pos": last_core_pos,
			"elapsed": last_core_elapsed,
		})
	if last_core_elapsed >= ASSIST_AUTO_ARM_SEC and assist_stage < 3 and not armed:
		assist_stage = 3
		armed = true
		target_pos = last_core_pos
		instability_age = 0.0
		var rem_struct: int = grid.building_voxels_remaining if grid.building_voxels_initial > 0 else grid.remaining_destructible
		destroyed_pct = clampf(1.0 - float(rem_struct) / float(maxi(1, initial_struct)), 0.0, 1.0)
		out_events.append({
			"type": "finisher_armed",
			"pos": target_pos,
			"destroyed_pct": destroyed_pct,
			"remaining_voxels": rem_struct,
			"remaining_cores": grid.remaining_cores,
			"adaptive_fallback": true,
		})


func apply_adaptive_homing(balls: Array[VoxelTypes.BallState], dt: float) -> int:
	if assist_stage < 2 or triggered or dt <= 0.0:
		return 0
	var curved: int = 0
	var max_turn: float = HOMING_TURN_RATE * dt
	for b: VoxelTypes.BallState in balls:
		if not b.active or b.vel.z >= -2.0 or b.pos.z <= last_core_pos.z + 1.2:
			continue
		var spd: float = b.vel.length()
		if spd <= 0.1:
			continue
		var dir: Vector3 = b.vel / spd
		var to_core: Vector3 = (last_core_pos - b.pos).normalized()
		var dot_v: float = dir.dot(to_core)
		if dot_v < 0.20:
			continue
		var angle: float = acos(clampf(dot_v, -1.0, 1.0))
		if angle <= 0.001:
			continue
		var t: float = minf(1.0, max_turn / angle)
		var new_dir: Vector3 = dir.slerp(to_core, t).normalized()
		b.vel = new_dir * spd
		curved += 1
	return curved


func evaluate_arming(
	grid: VoxelGrid,
	phase: int,
	out_events: Array[Dictionary],
	boss: Variant = null
) -> bool:
	if grid == null or phase != VoxelTypes.GamePhase.PLAYING or armed or triggered:
		return false
	var initial_struct: int = grid.building_voxels_initial if grid.building_voxels_initial > 0 else grid._destructible_voxels_initial
	if initial_struct < MIN_INITIAL_STRUCTURE_VOXELS:
		return false
	var rem_struct: int = grid.building_voxels_remaining if grid.building_voxels_initial > 0 else grid.remaining_destructible
	if rem_struct <= 0 or (grid.total_cores > 0 and grid.remaining_cores <= 0):
		return false

	destroyed_pct = clampf(1.0 - float(rem_struct) / float(maxi(1, initial_struct)), 0.0, 1.0)
	if boss != null and boss.is_active():
		var bsnap: Dictionary = boss.get_ui_snapshot()
		if int(bsnap.get("components_intact", 0)) > 1 and destroyed_pct < BOSS_COMPONENT_OVERRIDE_PCT:
			return false

	var should_arm: bool = (destroyed_pct >= ARM_DESTROYED_PCT) or (grid.remaining_cores == 1 and destroyed_pct >= ARM_LAST_CORE_PCT)
	if not should_arm:
		return false

	target_pos = _pick_target_pos(grid)
	armed = true
	instability_age = 0.0
	out_events.append({
		"type": "finisher_armed",
		"pos": target_pos,
		"destroyed_pct": destroyed_pct,
		"remaining_voxels": rem_struct,
		"remaining_cores": grid.remaining_cores,
	})
	return true


func try_execute_on_hit(sim: Variant, hit_pos: Vector3, out_events: Array[Dictionary]) -> bool:
	if not armed or triggered or sim == null or sim.grid == null:
		return false
	triggered = true
	armed = false

	var grid: VoxelGrid = sim.grid
	var exec_pos: Vector3 = hit_pos if hit_pos.length_squared() > 0.0001 else target_pos
	var gathered: Dictionary = _gather_surviving_structural_cells(grid)
	var all_cells: PackedInt32Array = gathered["cells"]
	var total_collapsed: int = all_cells.size()
	var rubble_positions: PackedVector3Array = gathered["rubble_positions"]
	var rubble_colors: PackedColorArray = gathered["rubble_colors"]
	var chunks: Array[PackedInt32Array] = _partition_into_chunks(grid, all_cells, gathered["avg_x"], gathered["avg_z"])

	var islands: Array[Dictionary] = []
	var max_chunk_cnt: int = 0
	var kernel: Object = grid.get_kernel()
	var w: int = grid.width
	var slice: int = grid._slice_stride
	var vs: float = grid.voxel_size
	var ox: float = grid.origin.x
	var oy: float = grid.origin.y
	var oz: float = grid.origin.z
	var mat_colors: PackedColorArray = VoxelPalettes._mat_color
	var mat_audio: PackedByteArray = VoxelPalettes._mat_audio
	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind

	# Build Baked-AO chunk meshes BEFORE removing cells from VoxelGrid so FallingBodyPool
	# renders crisp cohesive toppling ruin slabs.
	var built_chunks: Array[Dictionary] = []
	for chunk_cells: PackedInt32Array in chunks:
		var cnt: int = chunk_cells.size()
		if cnt <= 0:
			continue
		max_chunk_cnt = maxi(max_chunk_cnt, cnt)
		built_chunks.append(_prepare_chunk_payload(grid, chunk_cells, kernel, w, slice, vs, ox, oy, oz, mat_colors, mat_audio, mat_kinds))

	# Remove all remaining structural & core cells cleanly from VoxelGrid.
	var total_cores_before: int = grid.remaining_cores
	for k: int in range(total_collapsed):
		var ci: int = all_cells[k]
		var mat_id: int = grid.materials[ci]
		if mat_id == 0:
			continue
		var z: int = ci / slice
		var rem: int = ci - z * slice
		var y: int = rem / w
		var x: int = rem - y * w
		grid._remove_cell_fast(ci, x, y, z, mat_id, grid.group_id[ci])

	grid.last_blast_world = exec_pos
	for payload: Dictionary in built_chunks:
		var cnt: int = int(payload["count"])
		var score_add: int = cnt * COLLAPSE_VOXEL_BONUS
		payload["score_add"] = score_add
		payload["remaining_cores"] = grid.remaining_cores
		payload["core_clusters_destroyed"] = maxi(0, total_cores_before - grid.remaining_cores)
		payload["is_farm_repeat"] = sim.is_farm_repeat
		payload["from_finisher"] = true
		out_events.append(payload)
		islands.append({
			"pos": payload["pos"],
			"count": cnt,
			"dominant_mat": int(payload["dominant_mat"]),
		})

	if total_collapsed > 0:
		sim.stage_voxels_destroyed += total_collapsed
		sim.stage_max_collapse = maxi(sim.stage_max_collapse, max_chunk_cnt)
		sim.score += total_collapsed * COLLAPSE_VOXEL_BONUS
		sim.high_score = maxi(sim.high_score, sim.score)
		if sim._ingestor != null:
			sim._ingestor.equipment_fx.record_voxels(sim, total_collapsed)
			sim._ingestor.equipment_fx.record_collapse(sim, max_chunk_cnt)
		if sim.replay != null and sim.replay.is_recording() and max_chunk_cnt >= BalanceConfigScript.FALLING_BODY_VOXEL_THRESHOLD:
			sim.replay.record_collapse_bookmark(sim.sim_tick, max_chunk_cnt, exec_pos)

	var has_turbo: bool = sim.economy != null and sim.economy.has_turbo_advance()
	var clear_base: float = (40.0 * float(sim.stage_number) + float(total_collapsed) * 0.12) * (1.15 if has_turbo else 1.0)
	var bonus_scrap: float = sim._award_voxel_scrap(clear_base * FINISHER_BONUS_SCRAP_RATIO, 1.5, "finisher")

	out_events.append({
		"type": "demolition_finisher_triggered",
		"pos": exec_pos,
		"collapsed_voxels": total_collapsed,
		"bonus_scrap": bonus_scrap,
		"rubble_positions": rubble_positions,
		"rubble_colors": rubble_colors,
		"islands": islands,
	})

	if sim._ingestor != null:
		sim._ingestor.check_stage_clear(sim, out_events)
	return true


func _pick_target_pos(grid: VoxelGrid) -> Vector3:
	if grid.remaining_cores == 1:
		var cores: Array[Vector3] = grid.get_core_world_positions()
		if not cores.is_empty():
			return cores[0]
	return _compute_tallest_cluster_centroid(grid)


func _compute_tallest_cluster_centroid(grid: VoxelGrid) -> Vector3:
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var vs: float = grid.voxel_size
	var ox: float = grid.origin.x
	var oy: float = grid.origin.y
	var oz: float = grid.origin.z
	var mats: PackedByteArray = grid.materials
	var flgs: PackedByteArray = grid.flags
	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind

	var max_y: int = -1
	var i: int = 0
	for _z: int in range(d):
		for y: int in range(h):
			for _x: int in range(w):
				var m: int = mats[i]
				if m != 0 and (flgs[i] & VoxelTypes.FLAG_TERRAIN) == 0 and mat_kinds[m] != VoxelTypes.BrickKind.INDESTRUCTIBLE:
					if y > max_y:
						max_y = y
				i += 1
	if max_y < 0:
		return grid.origin + Vector3(float(w) * 0.5, float(h) * 0.35, float(d) * 0.45) * vs

	var min_band_y: int = maxi(0, max_y - 4)
	var sum := Vector3.ZERO
	var count: int = 0
	i = 0
	for z: int in range(d):
		var wz: float = oz + (float(z) + 0.5) * vs
		for y: int in range(h):
			var wy: float = oy + (float(y) + 0.5) * vs
			for x: int in range(w):
				if y >= min_band_y:
					var m: int = mats[i]
					if m != 0 and (flgs[i] & VoxelTypes.FLAG_TERRAIN) == 0 and mat_kinds[m] != VoxelTypes.BrickKind.INDESTRUCTIBLE:
						sum += Vector3(ox + (float(x) + 0.5) * vs, wy, wz)
						count += 1
				i += 1
	if count <= 0:
		return grid.origin + Vector3(float(w) * 0.5, float(max_y) * vs, float(d) * 0.45) * vs
	return sum / float(count)


func _gather_surviving_structural_cells(grid: VoxelGrid) -> Dictionary:
	var cells := PackedInt32Array()
	var rubble_positions := PackedVector3Array()
	var rubble_colors := PackedColorArray()
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var vs: float = grid.voxel_size
	var ox: float = grid.origin.x
	var oy: float = grid.origin.y
	var oz: float = grid.origin.z
	var mats: PackedByteArray = grid.materials
	var flgs: PackedByteArray = grid.flags
	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var mat_colors: PackedColorArray = VoxelPalettes._mat_color

	var sum_x: float = 0.0
	var sum_z: float = 0.0
	var i: int = 0
	for z: int in range(d):
		var wz: float = oz + (float(z) + 0.5) * vs
		for y: int in range(h):
			var wy: float = oy + (float(y) + 0.5) * vs
			for x: int in range(w):
				var m: int = mats[i]
				if m != 0 and (flgs[i] & VoxelTypes.FLAG_TERRAIN) == 0:
					if mat_kinds[m] != VoxelTypes.BrickKind.INDESTRUCTIBLE:
						cells.append(i)
						sum_x += float(x)
						sum_z += float(z)
						if rubble_positions.size() < MAX_RUBBLE_SAMPLES:
							rubble_positions.append(Vector3(ox + (float(x) + 0.5) * vs, wy, wz))
							rubble_colors.append(mat_colors[m])
				i += 1
	var inv_n: float = 1.0 / float(maxi(1, cells.size()))
	return {
		"cells": cells,
		"rubble_positions": rubble_positions,
		"rubble_colors": rubble_colors,
		"avg_x": sum_x * inv_n,
		"avg_z": sum_z * inv_n,
	}


func _partition_into_chunks(
	grid: VoxelGrid,
	all_cells: PackedInt32Array,
	avg_x: float,
	avg_z: float
) -> Array[PackedInt32Array]:
	var out: Array[PackedInt32Array] = []
	var n: int = all_cells.size()
	if n <= 0:
		return out
	if n < 48:
		out.append(all_cells)
		return out

	var buckets: Array[PackedInt32Array] = [
		PackedInt32Array(),
		PackedInt32Array(),
		PackedInt32Array(),
		PackedInt32Array(),
	]
	var w: int = grid.width
	var slice: int = grid._slice_stride
	for k: int in range(n):
		var ci: int = all_cells[k]
		var z: int = ci / slice
		var rem: int = ci - z * slice
		var x: int = rem % w
		var q: int = (1 if float(x) >= avg_x else 0) + (2 if float(z) >= avg_z else 0)
		buckets[q].append(ci)
	for b: PackedInt32Array in buckets:
		if not b.is_empty():
			out.append(b)
	return out


func _prepare_chunk_payload(
	grid: VoxelGrid,
	cells: PackedInt32Array,
	kernel: Object,
	w: int,
	slice: int,
	vs: float,
	ox: float,
	oy: float,
	oz: float,
	mat_colors: PackedColorArray,
	mat_audio: PackedByteArray,
	mat_kinds: PackedByteArray
) -> Dictionary:
	var cnt: int = cells.size()
	var cell_positions := PackedVector3Array()
	var cell_colors := PackedColorArray()
	var core_cells := PackedInt32Array()
	cell_positions.resize(cnt)
	cell_colors.resize(cnt)

	var sum_pos := Vector3.ZERO
	var min_x_w: float = 1e9
	var max_x_w: float = -1e9
	var audio_hist := PackedInt32Array([0, 0, 0, 0, 0, 0])

	for k: int in range(cnt):
		var ci: int = cells[k]
		var z: int = ci / slice
		var rem: int = ci - z * slice
		var y: int = rem / w
		var x: int = rem - y * w
		var wp := Vector3(ox + (float(x) + 0.5) * vs, oy + (float(y) + 0.5) * vs, oz + (float(z) + 0.5) * vs)
		cell_positions[k] = wp
		sum_pos += wp
		min_x_w = minf(min_x_w, wp.x)
		max_x_w = maxf(max_x_w, wp.x)
		var m: int = grid.materials[ci]
		cell_colors[k] = mat_colors[m]
		var am: int = mat_audio[m]
		if am >= 0 and am < audio_hist.size():
			audio_hist[am] += 1
		if mat_kinds[m] == VoxelTypes.BrickKind.CORE:
			core_cells.append(ci)

	var centroid: Vector3 = sum_pos / float(maxi(1, cnt))
	var dom_audio: int = VoxelTypes.AudioMaterial.STONE
	var dom_best: int = -1
	for am: int in range(audio_hist.size()):
		if audio_hist[am] > dom_best:
			dom_best = audio_hist[am]
			dom_audio = am

	var mesh_arrays: Array = []
	if cnt > BalanceConfigScript.FALLING_BODY_VOXEL_THRESHOLD and kernel != null:
		var com_grid := Vector3((centroid.x - ox) / vs, (centroid.y - oy) / vs, (centroid.z - oz) / vs)
		mesh_arrays = kernel.call(
			&"build_island_mesh_arrays",
			cells, com_grid, Vector3i(grid.width, grid.height, grid.depth), vs,
			grid.materials, grid.hp, grid.soot, grid.flags, grid.elem_status
		)

	return {
		"type": "collapse",
		"pos": centroid,
		"count": cnt,
		"voxel_count": cnt,
		"dominant_mat": dom_audio,
		"spread_x": maxf(0.5, max_x_w - min_x_w),
		"cells": cells,
		"positions": cell_positions,
		"colors": cell_colors,
		"core_cells": core_cells,
		"mesh_arrays": mesh_arrays,
		"is_falling_body": cnt > BalanceConfigScript.FALLING_BODY_VOXEL_THRESHOLD,
	}
