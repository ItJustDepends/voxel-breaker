class_name VoxelDestruction
extends RefCounted

## Handles voxel destruction pipelines for VoxelGrid:
## - Single-cell damage & ball impact micro-cratering
## - Spatial crater coalescing queue & per-frame flushing
## - Rust VoxelKernel 0.3.0 crater carving + 100% parity GDScript fallback
## - Staggered chain-explosion queue & ticking
## - Structural connectivity BFS / detached island extraction
## - Stage-clear structural crumble (preserving terrain bed)
##
## Intentionally stores NO reference to VoxelGrid (grid is passed per call)
## so RefCounted ownership remains strictly acyclic with zero ObjectDB leaks.

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")

const EXPLOSION_INITIAL_DELAY: float = BalanceConfigScript.EXPLOSION_INITIAL_DELAY
const EXPLOSION_CHAIN_DELAY: float = BalanceConfigScript.EXPLOSION_CHAIN_DELAY
const COLLAPSE_CHECK_INTERVAL: float = BalanceConfigScript.COLLAPSE_CHECK_INTERVAL
const MAX_CRATERS_PER_FRAME: int = BalanceConfigScript.MAX_CRATERS_PER_FRAME
const FALLING_BODY_VOXEL_THRESHOLD: int = BalanceConfigScript.FALLING_BODY_VOXEL_THRESHOLD
const ELEM_POISON: int = BalanceConfigScript.ELEM_POISON
const ELEM_STATUS_POISONED: int = BalanceConfigScript.ELEM_STATUS_POISONED

var _crater_seed_counter: int = 1001

# Parallel packed explosion queue (zero per-tick Dictionary/Array churn)
var _exp_x: PackedInt32Array = PackedInt32Array()
var _exp_y: PackedInt32Array = PackedInt32Array()
var _exp_z: PackedInt32Array = PackedInt32Array()
var _exp_radius: PackedInt32Array = PackedInt32Array()
var _exp_timer: PackedFloat32Array = PackedFloat32Array()
var _exp_depth: PackedInt32Array = PackedInt32Array()
var _exp_element: PackedByteArray = PackedByteArray()

# Structural collapse BFS seeds & throttling
var _support_seeds: PackedInt32Array = PackedInt32Array()
var _collapse_pending: bool = false
var _collapse_cooldown: float = 0.0
var _collapse_visited_gen: PackedInt32Array = PackedInt32Array()
var _collapse_gen: int = 1

# Coalesced crater queue (merges overlapping impacts within 1.5 voxels during 50-ball storms)
var _q_crater_pos: PackedVector3Array = PackedVector3Array()
var _q_crater_r: PackedFloat32Array = PackedFloat32Array()
var _q_crater_pow: PackedFloat32Array = PackedFloat32Array()
var _q_crater_elem: PackedByteArray = PackedByteArray()
var _q_crater_seed: PackedInt32Array = PackedInt32Array()

# Compact O(K) Poison Corrosion DoT pool (zero full-grid scans at 120 Hz)
var _poison_indices: PackedInt32Array = PackedInt32Array()
var _poison_dps: PackedFloat32Array = PackedFloat32Array()
var _poison_timer: PackedFloat32Array = PackedFloat32Array()
var _poison_accum: PackedFloat32Array = PackedFloat32Array()
var _poison_gen: PackedByteArray = PackedByteArray()
var _poison_slot: Dictionary = {} # flat idx -> slot idx
var _poison_pending_reactions: Array[Dictionary] = []


func clear() -> void:
	_exp_x.clear()
	_exp_y.clear()
	_exp_z.clear()
	_exp_radius.clear()
	_exp_timer.clear()
	_exp_depth.clear()
	_exp_element.clear()

	_support_seeds.clear()
	_collapse_pending = false
	_collapse_cooldown = 0.0

	_q_crater_pos.clear()
	_q_crater_r.clear()
	_q_crater_pow.clear()
	_q_crater_elem.clear()
	_q_crater_seed.clear()

	_clear_poison_pool()


func has_pending_explosions() -> bool:
	return not _exp_x.is_empty()


func has_queued_craters() -> bool:
	return not _q_crater_pos.is_empty()


func mark_collapse_pending() -> void:
	_collapse_pending = true


func queue_support_neighbors(grid: VoxelGrid, x: int, y: int, z: int, i: int) -> void:
	var mats: PackedByteArray = grid.materials
	var flgs: PackedByteArray = grid.flags
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = grid._slice_stride
	var mask: int = VoxelTypes.FLAG_ANCHOR | VoxelTypes.FLAG_TERRAIN
	if x > 0 and mats[i - 1] != 0: _support_seeds.append(i - 1)
	if x + 1 < w and mats[i + 1] != 0: _support_seeds.append(i + 1)
	if y > 0 and mats[i - w] != 0: _support_seeds.append(i - w)
	if y + 1 < h and mats[i + w] != 0: _support_seeds.append(i + w)
	if z > 0 and mats[i - slice] != 0: _support_seeds.append(i - slice)
	if z + 1 < d and mats[i + slice] != 0: _support_seeds.append(i + slice)
	# 2-voxel upward & lateral structural rim reach for roofs and adjacent pillars
	if y + 2 < h and mats[i + w * 2] != 0 and (flgs[i + w * 2] & mask) == 0: _support_seeds.append(i + w * 2)
	if x > 1 and mats[i - 2] != 0 and (flgs[i - 2] & mask) == 0: _support_seeds.append(i - 2)
	if x + 2 < w and mats[i + 2] != 0 and (flgs[i + 2] & mask) == 0: _support_seeds.append(i + 2)
	if z > 1 and mats[i - slice * 2] != 0 and (flgs[i - slice * 2] & mask) == 0: _support_seeds.append(i - slice * 2)
	if z + 2 < d and mats[i + slice * 2] != 0 and (flgs[i + slice * 2] & mask) == 0: _support_seeds.append(i + slice * 2)


func damage_cell(
	grid: VoxelGrid,
	cell: Vector3i,
	dmg: int,
	force_break: bool = false,
	explosion_delay: float = EXPLOSION_INITIAL_DELAY,
	element: int = VoxelTypes.Element.NONE
) -> Dictionary:
	var cx: int = cell.x
	var cy: int = cell.y
	var cz: int = cell.z
	if cx < 0 or cx >= grid.width or cy < 0 or cy >= grid.height or cz < 0 or cz >= grid.depth:
		return {"hit": false, "broken": false, "cell": cell}

	var i: int = cx + grid.width * cy + grid._slice_stride * cz
	var mat_id: int = grid.materials[i]
	if mat_id == 0:
		return {"hit": false, "broken": false, "cell": cell}

	var kind: int = VoxelPalettes._mat_kind[mat_id]
	var col: Color = VoxelPalettes._mat_color[mat_id]
	var audio_mat: int = VoxelPalettes._mat_audio[mat_id]
	var world_pos := Vector3(
		grid.origin.x + (float(cx) + 0.5) * grid.voxel_size,
		grid.origin.y + (float(cy) + 0.5) * grid.voxel_size,
		grid.origin.z + (float(cz) + 0.5) * grid.voxel_size
	)

	var is_shielded: bool = (grid.flags[i] & VoxelTypes.FLAG_SHIELDED) != 0 and element != VoxelTypes.Element.LIGHTNING
	if is_shielded and not force_break:
		return {
			"hit": true,
			"broken": false,
			"shielded": true,
			"indestructible": false,
			"cell": cell,
			"pos": world_pos,
			"mat_id": mat_id,
			"hp_left": grid.hp[i],
			"color": col,
			"kind": kind,
			"audio_mat": audio_mat,
			"score": 0,
		}

	if (kind == VoxelTypes.BrickKind.INDESTRUCTIBLE or kind == VoxelTypes.BrickKind.VAULT_GATE or kind == VoxelTypes.BrickKind.BUMPER) and not force_break:
		grid._mark_dirty_idx(i)
		return {
			"hit": true,
			"broken": false,
			"shielded": false,
			"indestructible": true,
			"cell": cell,
			"pos": world_pos,
			"mat_id": mat_id,
			"hp_left": grid.hp[i],
			"color": col,
			"kind": kind,
			"audio_mat": audio_mat,
			"score": 0,
		}

	# Frozen bricks take 2x physical shatter damage!
	var eff_dmg: int = maxi(1, dmg)
	if grid.elem_status[i] == VoxelTypes.ElemStatus.FROZEN:
		eff_dmg *= 2

	var current_hp: int = grid.hp[i]
	var next_hp: int = 0 if force_break else maxi(0, current_hp - eff_dmg)

	if next_hp > 0:
		grid._set_cell_hp_dirty(i, cx, cy, cz, next_hp)
		return {
			"hit": true,
			"broken": false,
			"shielded": false,
			"indestructible": false,
			"cell": cell,
			"pos": world_pos,
			"mat_id": mat_id,
			"hp_left": next_hp,
			"color": col,
			"kind": kind,
			"audio_mat": audio_mat,
			"score": 0,
		}

	# Cell breaks!
	var cores_before: int = grid.remaining_cores
	var gid: int = grid.group_id[i]
	var cluster_id: int = int(grid._cell_to_cluster.get(i, -1))
	grid._remove_cell_fast(i, cx, cy, cz, mat_id, gid)
	queue_support_neighbors(grid, cx, cy, cz, i)
	_collapse_pending = true

	# If this was a CORE cluster, shatter the entire 2x2x2 Core reactor cluster cleanly!
	if kind == VoxelTypes.BrickKind.CORE:
		if cluster_id >= 0 and grid._cluster_cells.has(cluster_id):
			var siblings: PackedInt32Array = grid._cluster_cells[cluster_id]
			for s_idx: int in siblings:
				if grid.materials[s_idx] != 0:
					var sz: int = s_idx / grid._slice_stride
					var srem: int = s_idx - sz * grid._slice_stride
					var sy: int = srem / grid.width
					var sx: int = srem - sy * grid.width
					grid._remove_cell_fast(s_idx, sx, sy, sz, grid.materials[s_idx], grid.group_id[s_idx])
	var core_cluster_destroyed: bool = (grid.remaining_cores < cores_before)

	var unlocks: Array[Dictionary] = []
	if kind == VoxelTypes.BrickKind.SHIELD_GEN and gid > 0 and int(grid._group_shield_gens.get(gid, 0)) <= 0:
		var unlocked: PackedInt32Array = grid.unlock_group_shields(gid)
		if not unlocked.is_empty():
			unlocks.append({"type": "shield_drop", "group_id": gid, "count": unlocked.size(), "pos": world_pos})
	elif kind == VoxelTypes.BrickKind.LOCK_NODE and gid > 0 and int(grid._group_lock_nodes.get(gid, 0)) <= 0:
		var opened: PackedInt32Array = grid.unlock_vault_group(gid)
		if not opened.is_empty():
			unlocks.append({"type": "vault_unlock", "group_id": gid, "count": opened.size(), "pos": world_pos})

	if kind == VoxelTypes.BrickKind.EXPLOSIVE:
		var exp_r: int = VoxelPalettes._mat_exp_radius[mat_id]
		if exp_r > 0:
			if element == VoxelTypes.Element.FIRE:
				exp_r += 1
			_queue_explosion(cx, cy, cz, exp_r, explosion_delay, 0, element)

	return {
		"hit": true,
		"broken": true,
		"shielded": false,
		"indestructible": false,
		"core_shattered": core_cluster_destroyed,
		"core_cluster_destroyed": core_cluster_destroyed,
		"remaining_cores": grid.remaining_cores,
		"cell": cell,
		"pos": world_pos,
		"mat_id": mat_id,
		"hp_left": 0,
		"color": col,
		"kind": kind,
		"audio_mat": audio_mat,
		"element": VoxelPalettes._mat_element[mat_id],
		"score": VoxelPalettes._mat_score[mat_id],
		"group_unlocks": unlocks,
	}


func apply_ball_impact(
	grid: VoxelGrid,
	cell: Vector3i,
	world_pos: Vector3,
	dmg: int,
	force_break: bool = false,
	element: int = VoxelTypes.Element.NONE,
	overcharged: bool = false,
	hit_normal: Vector3 = Vector3.ZERO,
	ball_vel: Vector3 = Vector3.ZERO,
	crater_radius_override: float = -1.0,
	crater_power_override: float = -1.0,
	crater_radius_bonus: float = 0.0
) -> Dictionary:
	var was_poisoned: bool = (
		(element == VoxelTypes.Element.FIRE or element == VoxelTypes.Element.FROST or element == VoxelTypes.Element.LIGHTNING)
		and is_cell_poisoned(grid, cell.x, cell.y, cell.z)
	)
	var eff_dmg: int = dmg
	if was_poisoned and element == VoxelTypes.Element.FROST:
		eff_dmg = maxi(dmg + 1, int(ceil(float(maxi(1, dmg)) * BalanceConfigScript.REACTION_CRYO_BLIGHT_DMG_MULT)))

	var primary: Dictionary = damage_cell(grid, cell, eff_dmg, force_break, EXPLOSION_INITIAL_DELAY, element)
	if not bool(primary.get("hit", false)):
		return primary

	if was_poisoned:
		var flat_i: int = grid.idx(cell.x, cell.y, cell.z)
		_remove_poison_by_idx(flat_i)
		if grid.materials[flat_i] != 0:
			grid.set_elem_status(cell.x, cell.y, cell.z, VoxelTypes.ElemStatus.NONE, 0.0)
		var rname: String = (
			"TOXIC_IGNITION" if element == VoxelTypes.Element.FIRE
			else ("ACID_ARC" if element == VoxelTypes.Element.LIGHTNING else "CRYO_BLIGHT")
		)
		var poison_rx: Dictionary = _queue_poison_reaction(grid, cell, rname, element)
		primary["poison_reaction"] = poison_rx
		primary["score"] = int(primary.get("score", 0)) + int(poison_rx.get("score_add", 0))

	# Carve an inward-penetrating crater so every ball tier visibly punches into masonry
	# rather than wasting ~75% of the blast sphere in empty air outside the wall.
	var kind: int = int(primary.get("kind", VoxelTypes.BrickKind.STANDARD))
	var shielded: bool = bool(primary.get("shielded", false))
	var indestructible: bool = bool(primary.get("indestructible", false))
	if not shielded and not indestructible and kind != VoxelTypes.BrickKind.BUMPER and kind != VoxelTypes.BrickKind.VAULT_GATE:
		var base_r: float = BalanceConfigScript.CRATER_RADIUS_STANDARD
		if crater_radius_override > 0.0:
			base_r = crater_radius_override
		elif force_break:
			base_r = BalanceConfigScript.CRATER_RADIUS_METEOR if overcharged else BalanceConfigScript.CRATER_RADIUS_PERFECT
		elif overcharged or dmg >= 3:
			base_r = BalanceConfigScript.CRATER_RADIUS_CHARGED

		var eff_r: float = clampf(base_r + maxf(0.0, crater_radius_bonus), 0.5, BalanceConfigScript.CRATER_MAX_RADIUS)
		var r_scale: float = pow(eff_r / maxf(1.0, BalanceConfigScript.CRATER_RADIUS_STANDARD), 1.35)
		var chip_power: float
		if crater_power_override > 0.0:
			chip_power = maxf(crater_power_override, 21.0 * r_scale) * (eff_r / maxf(0.5, base_r))
		else:
			chip_power = (16.5 + float(maxi(1, dmg)) * 4.5) * r_scale
			if force_break:
				chip_power = maxf(chip_power, 36.0 * r_scale)

		var pen_dir: Vector3 = _resolve_penetration_dir(hit_normal, ball_vel)
		var crater_center: Vector3 = grid.cell_to_world_center(cell) if grid.in_bounds(cell.x, cell.y, cell.z) else world_pos
		if pen_dir.length_squared() > 0.01:
			crater_center += pen_dir * (eff_r * BalanceConfigScript.CRATER_INWARD_PENETRATION_FRAC * grid.voxel_size)

		var crater_res: Dictionary = carve_crater(grid, crater_center, eff_r, chip_power, element, _next_seed())
		primary["crater"] = crater_res
		primary["extra_broken"] = int(crater_res.get("destroyed_count", 0))
		primary["score"] = int(primary.get("score", 0)) + int(crater_res.get("score_add", 0))
		primary["rubble_positions"] = crater_res.get("rubble_positions", PackedVector3Array())
		primary["rubble_colors"] = crater_res.get("rubble_colors", PackedColorArray())
		primary["dominant_audio_mat"] = int(crater_res.get("dominant_audio_mat", primary.get("audio_mat", VoxelTypes.AudioMaterial.STONE)))
		var merged_unlocks: Array = []
		var existing_unlocks: Variant = primary.get("group_unlocks", [])
		if existing_unlocks is Array:
			for u: Variant in existing_unlocks:
				merged_unlocks.append(u)
		var crater_unlocks: Variant = crater_res.get("group_unlocks", [])
		if crater_unlocks is Array:
			for u: Variant in crater_unlocks:
				merged_unlocks.append(u)
		primary["group_unlocks"] = merged_unlocks
	return primary


# Queues a crater with spatial coalescing: impacts within 1.5 voxels of an existing queued crater
# merge cleanly into one stronger blast so 50-ball storms never stall CPU.
func queue_crater(
	grid: VoxelGrid,
	center_world: Vector3,
	radius_voxels: float,
	power: float,
	element: int = VoxelTypes.Element.NONE,
	seed: int = 0
) -> void:
	var merge_dist: float = grid.voxel_size * 1.5
	var merge_sq: float = merge_dist * merge_dist
	var n: int = _q_crater_pos.size()
	for k: int in range(n):
		if _q_crater_pos[k].distance_squared_to(center_world) <= merge_sq:
			_q_crater_r[k] = minf(BalanceConfigScript.CRATER_MAX_RADIUS, maxf(_q_crater_r[k], radius_voxels) + 0.35)
			_q_crater_pow[k] = _q_crater_pow[k] + power * 0.35
			if _q_crater_elem[k] == VoxelTypes.Element.NONE and element != VoxelTypes.Element.NONE:
				_q_crater_elem[k] = element
			return

	_q_crater_pos.append(center_world)
	_q_crater_r.append(radius_voxels)
	_q_crater_pow.append(power)
	_q_crater_elem.append(clampi(element, 0, 255))
	_q_crater_seed.append(seed if seed != 0 else _next_seed())


# Flushes up to `max_per_frame` coalesced craters per render/sim tick.
func flush_craters(
	grid: VoxelGrid,
	max_per_frame: int = MAX_CRATERS_PER_FRAME
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var total_q: int = _q_crater_pos.size()
	if total_q == 0:
		return results

	var run_n: int = mini(total_q, maxi(1, max_per_frame))
	var batch_pos := PackedVector3Array()
	var batch_r := PackedFloat32Array()
	var batch_pow := PackedFloat32Array()
	var batch_elem := PackedByteArray()
	var batch_seed := PackedInt32Array()
	batch_pos.resize(run_n)
	batch_r.resize(run_n)
	batch_pow.resize(run_n)
	batch_elem.resize(run_n)
	batch_seed.resize(run_n)

	for k: int in range(run_n):
		batch_pos[k] = _q_crater_pos[k]
		batch_r[k] = _q_crater_r[k]
		batch_pow[k] = _q_crater_pow[k]
		batch_elem[k] = _q_crater_elem[k]
		batch_seed[k] = _q_crater_seed[k]

	var rem_n: int = total_q - run_n
	for k: int in range(rem_n):
		_q_crater_pos[k] = _q_crater_pos[k + run_n]
		_q_crater_r[k] = _q_crater_r[k + run_n]
		_q_crater_pow[k] = _q_crater_pow[k + run_n]
		_q_crater_elem[k] = _q_crater_elem[k + run_n]
		_q_crater_seed[k] = _q_crater_seed[k + run_n]
	_q_crater_pos.resize(rem_n)
	_q_crater_r.resize(rem_n)
	_q_crater_pow.resize(rem_n)
	_q_crater_elem.resize(rem_n)
	_q_crater_seed.resize(rem_n)

	for k: int in range(run_n):
		var res: Dictionary = carve_crater(
			grid,
			batch_pos[k],
			batch_r[k],
			batch_pow[k],
			batch_elem[k],
			batch_seed[k]
		)
		res["pos"] = batch_pos[k]
		res["radius_world"] = batch_r[k] * grid.voxel_size
		res["element"] = batch_elem[k]
		results.append(res)
	return results


func carve_crater(
	grid: VoxelGrid,
	center_world: Vector3,
	radius_voxels: float,
	power: float,
	element: int = VoxelTypes.Element.NONE,
	seed: int = 0,
	hit_normal: Vector3 = Vector3.ZERO,
	ball_vel: Vector3 = Vector3.ZERO,
	crater_radius_bonus: float = 0.0
) -> Dictionary:
	var eff_r: float = clampf(radius_voxels + maxf(0.0, crater_radius_bonus), 0.5, BalanceConfigScript.CRATER_MAX_RADIUS)
	var eff_power: float = power * (eff_r / maxf(0.5, radius_voxels)) if crater_radius_bonus > 0.0 else power
	var eff_center: Vector3 = center_world
	var pen_dir: Vector3 = _resolve_penetration_dir(hit_normal, ball_vel)
	if pen_dir.length_squared() > 0.01:
		eff_center += pen_dir * (eff_r * BalanceConfigScript.CRATER_INWARD_PENETRATION_FRAC * grid.voxel_size)

	grid.last_blast_world = eff_center
	var use_seed: int = seed if seed != 0 else _next_seed()
	var inv_vs: float = 1.0 / grid.voxel_size
	var center_grid := Vector3(
		(eff_center.x - grid.origin.x) * inv_vs,
		(eff_center.y - grid.origin.y) * inv_vs,
		(eff_center.z - grid.origin.z) * inv_vs
	)

	var destroyed_indices := PackedInt32Array()
	var destroyed_mats := PackedByteArray()
	var damaged_indices := PackedInt32Array()
	var soot_indices := PackedInt32Array()
	var triggered_explosives := PackedInt32Array()
	var support_seeds := PackedInt32Array()
	var d_chunks := PackedInt32Array()

	var kernel: Object = grid.get_kernel()
	# A tunneling shot can leave the grid. The native kernel casts negative
	# upper bounds to unsigned indices. Use the signed fallback beyond the blast.
	if kernel != null and center_grid.is_finite() and center_grid[center_grid.min_axis_index()] >= -eff_r:
		var kres: Dictionary = kernel.call(
			&"carve_crater",
			Vector3i(grid.width, grid.height, grid.depth),
			center_grid,
			eff_r,
			eff_power,
			element,
			# Godot randi() is unsigned. Preserve its low 32 bits as a Rust i32.
			((use_seed + 0x80000000) & 0xffffffff) - 0x80000000,
			grid.materials,
			grid.hp,
			grid.soot,
			grid.flags
		)
		if not kres.is_empty():
			grid.materials = kres["materials"]
			grid.hp = kres["hp"]
			grid.soot = kres["soot"]
			destroyed_indices = kres["destroyed_indices"]
			destroyed_mats = kres["destroyed_mats"]
			damaged_indices = kres["damaged_indices"]
			soot_indices = kres["soot_indices"]
			triggered_explosives = kres["triggered_explosives"]
			support_seeds = kres["support_seeds"]
			d_chunks = kres["dirty_chunks"]
	else:
		var gres: Dictionary = _carve_crater_gdscript(grid, center_grid, eff_r, eff_power, element, use_seed)
		destroyed_indices = gres["destroyed_indices"]
		destroyed_mats = gres["destroyed_mats"]
		damaged_indices = gres["damaged_indices"]
		soot_indices = gres["soot_indices"]
		triggered_explosives = gres["triggered_explosives"]
		support_seeds = gres["support_seeds"]
		d_chunks = gres["dirty_chunks"]

	grid._mark_dirty_chunks(d_chunks)

	var d_count: int = destroyed_indices.size()
	var score_add: int = 0
	var core_breaks: Array[Dictionary] = []
	var rotor_positions: Array[Vector3] = []
	var group_unlocks: Array[Dictionary] = []
	var rubble_positions := PackedVector3Array()
	var rubble_colors := PackedColorArray()
	var mat_counts: PackedInt32Array = PackedInt32Array()
	mat_counts.resize(8)
	mat_counts.fill(0)

	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var mat_scores: PackedInt32Array = VoxelPalettes._mat_score
	var mat_colors: PackedColorArray = VoxelPalettes._mat_color
	var mat_exp_radii: PackedByteArray = VoxelPalettes._mat_exp_radius
	var mat_audio: PackedByteArray = VoxelPalettes._mat_audio
	var w: int = grid.width
	var slice: int = grid._slice_stride
	var vs: float = grid.voxel_size
	var ox: float = grid.origin.x
	var oy: float = grid.origin.y
	var oz: float = grid.origin.z

	# Stride-sample rubble spawns so a 600-voxel blast emits up to ~110 crisp physical shards.
	var rubble_stride: int = maxi(1, d_count / 110)

	for k: int in range(d_count):
		var cell_i: int = destroyed_indices[k]
		var mat_id: int = destroyed_mats[k]
		var gid: int = grid.group_id[cell_i]
		var kind: int = mat_kinds[mat_id]

		# Update counters & special sets (Rust already zeroed materials/hp/soot).
		var cores_before: int = grid.remaining_cores
		grid._finalize_destroyed_cell(cell_i, mat_id, gid)
		var cluster_destroyed: bool = (grid.remaining_cores < cores_before)

		score_add += mat_scores[mat_id]
		var am: int = mat_audio[mat_id]
		if am >= 0 and am < mat_counts.size():
			mat_counts[am] += 1

		var z: int = cell_i / slice
		var rem: int = cell_i - z * slice
		var y: int = rem / w
		var x: int = rem - y * w
		var wpos := Vector3(ox + (float(x) + 0.5) * vs, oy + (float(y) + 0.5) * vs, oz + (float(z) + 0.5) * vs)

		if (k % rubble_stride) == 0:
			rubble_positions.append(wpos)
			rubble_colors.append(mat_colors[mat_id])

		if kind == VoxelTypes.BrickKind.CORE and cluster_destroyed:
			core_breaks.append({
				"pos": wpos,
				"mat_id": mat_id,
				"color": mat_colors[mat_id],
				"core_cluster_destroyed": true,
				"remaining_cores": grid.remaining_cores,
			})
		elif mat_id == VoxelPalettes.MAT_MACHINERY_ROTOR and rotor_positions.size() < 4:
			rotor_positions.append(wpos)
		elif kind == VoxelTypes.BrickKind.SHIELD_GEN and gid > 0:
			if int(grid._group_shield_gens.get(gid, 0)) <= 0:
				var unlocked: PackedInt32Array = grid.unlock_group_shields(gid)
				if not unlocked.is_empty():
					group_unlocks.append({"type": "shield_drop", "group_id": gid, "count": unlocked.size(), "pos": wpos})
		elif kind == VoxelTypes.BrickKind.LOCK_NODE and gid > 0:
			if int(grid._group_lock_nodes.get(gid, 0)) <= 0:
				var opened: PackedInt32Array = grid.unlock_vault_group(gid)
				if not opened.is_empty():
					group_unlocks.append({"type": "vault_unlock", "group_id": gid, "count": opened.size(), "pos": wpos})

	# Queue any chain-detonated explosives found in the blast (MAT_ROCKET_TANK launches live rockets via DemoPropsSystem).
	var rocket_tank_positions: Array[Vector3] = []
	for e_idx: int in triggered_explosives:
		var z: int = e_idx / slice
		var rem: int = e_idx - z * slice
		var y: int = rem / w
		var x: int = rem - y * w
		var exp_r: int = 5
		var is_rocket_tank: bool = false
		for dk: int in range(d_count):
			if destroyed_indices[dk] == e_idx:
				if destroyed_mats[dk] == VoxelPalettes.MAT_ROCKET_TANK:
					is_rocket_tank = true
				else:
					exp_r = maxi(4, mat_exp_radii[destroyed_mats[dk]])
				break
		if is_rocket_tank:
			if rocket_tank_positions.size() < 4:
				rocket_tank_positions.append(grid.cell_to_world_center(Vector3i(x, y, z)))
			continue
		if element == VoxelTypes.Element.FIRE:
			exp_r += 1
		_queue_explosion(x, y, z, exp_r, EXPLOSION_CHAIN_DELAY, 1, element)

	if not support_seeds.is_empty():
		for s_idx: int in support_seeds:
			_support_seeds.append(s_idx)
		_collapse_pending = true

	# Expanded 2-voxel perimeter & upward structural support-seed shell so severing pillars/walls
	# reliably triggers structural foundation shear & roof cave-in detection.
	if d_count > 0 and eff_r >= 1.2:
		_collect_crater_rim_support_seeds(grid, center_grid, eff_r)
		_collapse_pending = true
		if eff_r >= BalanceConfigScript.CRATER_RADIUS_CHARGED:
			_collapse_cooldown = minf(_collapse_cooldown, 0.02)

	# Determine dominant audio material for aggregated blast sound.
	var dom_audio: int = VoxelTypes.AudioMaterial.STONE
	var dom_best: int = -1
	for am: int in range(mat_counts.size()):
		if mat_counts[am] > dom_best:
			dom_best = mat_counts[am]
			dom_audio = am

	return {
		"destroyed_count": d_count,
		"destroyed_indices": destroyed_indices,
		"destroyed_mats": destroyed_mats,
		"damaged_count": damaged_indices.size(),
		"soot_count": soot_indices.size(),
		"score_add": score_add,
		"dominant_audio_mat": dom_audio,
		"core_breaks": core_breaks,
		"rocket_tank_positions": rocket_tank_positions,
		"rotor_positions": rotor_positions,
		"group_unlocks": group_unlocks,
		"rubble_positions": rubble_positions,
		"rubble_colors": rubble_colors,
		"dirty_chunks": d_chunks,
	}


static func apply_collapse_crush(
	grid: VoxelGrid,
	pos: Vector3,
	falling_mass: int,
	seed_val: int = 0
) -> Dictionary:
	if grid == null or falling_mass < 28:
		return {
			"crushed": false,
			"pos": pos,
			"mass": falling_mass,
			"radius": 0.0,
			"destroyed_count": 0,
			"rubble_positions": PackedVector3Array(),
			"rubble_colors": PackedColorArray(),
			"core_breaks": [],
		}
	var radius: float = clampf(sqrt(float(falling_mass)) * 0.28, 2.0, 5.5)
	var raw_s: int = seed_val if seed_val != 0 else (
		(int(roundf(pos.x * 13.0)) * 73856093)
		^ (int(roundf(pos.y * 13.0)) * 19349663)
		^ (int(roundf(pos.z * 13.0)) * 83492791)
		^ (falling_mass * 977)
	)
	var safe_seed: int = int(raw_s & 0x7FFFFFFF)
	if safe_seed <= 0:
		safe_seed = 1
	var power: float = clampf(22.0 + float(falling_mass) * 0.55, 28.0, 95.0)
	var crater: Dictionary = grid.carve_crater(
		pos, radius, power, VoxelTypes.Element.NONE, safe_seed,
		Vector3.UP, Vector3(0.0, -14.0, 0.0), 0.0
	)
	var d_cnt: int = maxi(0, int(crater.get("destroyed_count", 0)))
	return {
		"crushed": d_cnt > 0,
		"pos": pos,
		"mass": falling_mass,
		"radius": radius,
		"destroyed_count": d_cnt,
		"score_add": int(crater.get("score_add", 0)),
		"rubble_positions": crater.get("rubble_positions", PackedVector3Array()),
		"rubble_colors": crater.get("rubble_colors", PackedColorArray()),
		"core_breaks": crater.get("core_breaks", []),
	}


func tick_explosions(grid: VoxelGrid, dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var count: int = _exp_x.size()
	if count == 0:
		return events

	var ready_x := PackedInt32Array()
	var ready_y := PackedInt32Array()
	var ready_z := PackedInt32Array()
	var ready_r := PackedInt32Array()
	var ready_d := PackedInt32Array()
	var ready_e := PackedByteArray()
	var write_k: int = 0

	for k: int in range(count):
		var t: float = _exp_timer[k] - dt
		if t <= 0.0:
			ready_x.append(_exp_x[k])
			ready_y.append(_exp_y[k])
			ready_z.append(_exp_z[k])
			ready_r.append(_exp_radius[k])
			ready_d.append(_exp_depth[k])
			ready_e.append(_exp_element[k])
		else:
			_exp_x[write_k] = _exp_x[k]
			_exp_y[write_k] = _exp_y[k]
			_exp_z[write_k] = _exp_z[k]
			_exp_radius[write_k] = _exp_radius[k]
			_exp_timer[write_k] = t
			_exp_depth[write_k] = _exp_depth[k]
			_exp_element[write_k] = _exp_element[k]
			write_k += 1

	_exp_x.resize(write_k)
	_exp_y.resize(write_k)
	_exp_z.resize(write_k)
	_exp_radius.resize(write_k)
	_exp_timer.resize(write_k)
	_exp_depth.resize(write_k)
	_exp_element.resize(write_k)

	var ready_count: int = ready_x.size()
	if ready_count == 0:
		return events

	var vs: float = grid.voxel_size
	var ox: float = grid.origin.x
	var oy: float = grid.origin.y
	var oz: float = grid.origin.z

	for e: int in range(ready_count):
		var cx: int = ready_x[e]
		var cy: int = ready_y[e]
		var cz: int = ready_z[e]
		var radius_vox: int = ready_r[e]
		var chain_depth: int = ready_d[e]
		var elem: int = ready_e[e]
		var wpos := Vector3(ox + (float(cx) + 0.5) * vs, oy + (float(cy) + 0.5) * vs, oz + (float(cz) + 0.5) * vs)

		var power: float = 9.0 + float(radius_vox) * 1.4
		var crater: Dictionary = carve_crater(grid, wpos, float(radius_vox), power, elem, _next_seed())
		var destroyed_n: int = int(crater["destroyed_count"])

		events.append({
			"type": "explosion",
			"pos": wpos,
			"radius": float(radius_vox) * vs,
			"chain_depth": chain_depth,
			"destroyed_count": destroyed_n,
			"dominant_audio_mat": int(crater["dominant_audio_mat"]),
			"score_add": int(crater["score_add"]),
			"rubble_positions": crater["rubble_positions"],
			"rubble_colors": crater["rubble_colors"],
			"element": elem,
		})

		for cb: Dictionary in crater["core_breaks"]:
			events.append({
				"type": "brick_break",
				"pos": cb["pos"],
				"mat_id": cb["mat_id"],
				"color": cb["color"],
				"kind": VoxelTypes.BrickKind.CORE,
				"audio_mat": VoxelTypes.AudioMaterial.CORE,
				"source": "explosion",
				"score_add": 1000,
				"core_cluster_destroyed": bool(cb.get("core_cluster_destroyed", true)),
				"remaining_cores": int(cb.get("remaining_cores", grid.remaining_cores)),
			})

		for gu: Dictionary in crater["group_unlocks"]:
			events.append(gu)

	return events


# Evaluates structural connectivity from y == 0 / FLAG_ANCHOR and returns detached island payloads
# ready for FallingBodyPool (medium/large chunks) or direct VoxelRubbleSim crumbling (tiny chunks).
func step_structural_collapse(grid: VoxelGrid, dt: float) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if _collapse_cooldown > 0.0:
		_collapse_cooldown = maxf(0.0, _collapse_cooldown - dt)
	if not _collapse_pending or _collapse_cooldown > 0.0 or not _exp_x.is_empty():
		return results

	_collapse_pending = false
	_collapse_cooldown = COLLAPSE_CHECK_INTERVAL

	var seeds: PackedInt32Array = _support_seeds.duplicate()
	_support_seeds.clear()

	var islands: Array = []
	var kernel: Object = grid.get_kernel()
	if kernel != null:
		islands = kernel.call(
			&"find_detached_islands",
			Vector3i(grid.width, grid.height, grid.depth),
			grid.materials,
			grid.flags,
			seeds,
			16
		)
	else:
		islands = _find_detached_islands_gdscript(grid, seeds, 12)

	if islands.is_empty():
		return results

	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var mat_colors: PackedColorArray = VoxelPalettes._mat_color
	var mat_scores: PackedInt32Array = VoxelPalettes._mat_score
	var mat_audio: PackedByteArray = VoxelPalettes._mat_audio
	var w: int = grid.width
	var slice: int = grid._slice_stride
	var vs: float = grid.voxel_size
	var ox: float = grid.origin.x
	var oy: float = grid.origin.y
	var oz: float = grid.origin.z

	for comp_var: Variant in islands:
		var cells: PackedInt32Array = comp_var
		var cnt: int = cells.size()
		if cnt == 0:
			continue

		var sum_pos := Vector3.ZERO
		var min_x_w: float = INF
		var max_x_w: float = -INF
		var score_add: int = 0
		var core_cells := PackedInt32Array()
		var cell_mats := PackedByteArray()
		cell_mats.resize(cnt)
		var cell_positions := PackedVector3Array()
		cell_positions.resize(cnt)
		var cell_colors := PackedColorArray()
		cell_colors.resize(cnt)
		var audio_hist := PackedInt32Array()
		audio_hist.resize(8)
		audio_hist.fill(0)

		for k: int in range(cnt):
			var ci: int = cells[k]
			var mat_id: int = grid.materials[ci]
			cell_mats[k] = mat_id
			var z: int = ci / slice
			var rem: int = ci - z * slice
			var y: int = rem / w
			var x: int = rem - y * w
			var wpos := Vector3(ox + (float(x) + 0.5) * vs, oy + (float(y) + 0.5) * vs, oz + (float(z) + 0.5) * vs)
			cell_positions[k] = wpos
			cell_colors[k] = mat_colors[mat_id]
			sum_pos += wpos
			min_x_w = minf(min_x_w, wpos.x)
			max_x_w = maxf(max_x_w, wpos.x)
			score_add += mat_scores[mat_id]
			var am: int = mat_audio[mat_id]
			if am >= 0 and am < audio_hist.size():
				audio_hist[am] += 1
			if mat_kinds[mat_id] == VoxelTypes.BrickKind.CORE:
				core_cells.append(ci)

		var centroid: Vector3 = sum_pos / float(cnt)
		var dom_audio: int = VoxelTypes.AudioMaterial.STONE
		var dom_best: int = -1
		for am: int in range(audio_hist.size()):
			if audio_hist[am] > dom_best:
				dom_best = audio_hist[am]
				dom_audio = am

		# Build visual mesh BEFORE removing the cells from VoxelGrid so FallingBodyPool
		# gets exact baked AO, colors, soot, and damage from the live arrays!
		var mesh_arrays: Array = []
		var com_grid := Vector3(
			(centroid.x - ox) / vs,
			(centroid.y - oy) / vs,
			(centroid.z - oz) / vs
		)
		if cnt > FALLING_BODY_VOXEL_THRESHOLD and kernel != null:
			mesh_arrays = kernel.call(
				&"build_island_mesh_arrays",
				cells,
				com_grid,
				Vector3i(grid.width, grid.height, grid.depth),
				vs,
				grid.materials,
				grid.hp,
				grid.soot,
				grid.flags,
				grid.elem_status
			)

		# Now remove all cells of the detached island from VoxelGrid cleanly.
		var col_cores_before: int = grid.remaining_cores
		for k: int in range(cnt):
			var ci: int = cells[k]
			var mat_id: int = cell_mats[k]
			if mat_id == 0:
				continue
			var z: int = ci / slice
			var rem: int = ci - z * slice
			var y: int = rem / w
			var x: int = rem - y * w
			grid._remove_cell_fast(ci, x, y, z, mat_id, grid.group_id[ci])

		results.append({
			"type": "collapse",
			"pos": centroid,
			"count": cnt,
			"voxel_count": cnt,
			"dominant_mat": dom_audio,
			"spread_x": maxf(0.5, max_x_w - min_x_w),
			"score_add": score_add,
			"cells": cells,
			"positions": cell_positions,
			"colors": cell_colors,
			"core_cells": core_cells,
			"core_clusters_destroyed": maxi(0, col_cores_before - grid.remaining_cores),
			"remaining_cores": grid.remaining_cores,
			"mesh_arrays": mesh_arrays,
			"is_falling_body": cnt > FALLING_BODY_VOXEL_THRESHOLD,
		})

	return results


# Collapses all remaining non-terrain structural voxels on Stage Clear while preserving
# the cratered, scorched earth terrain bed underneath!
func crumble_all_remaining(grid: VoxelGrid) -> Array[Dictionary]:
	var crumbled: Array[Dictionary] = []
	_exp_x.clear()
	_exp_y.clear()
	_exp_z.clear()
	_exp_radius.clear()
	_exp_timer.clear()
	_exp_depth.clear()
	_exp_element.clear()
	_support_seeds.clear()
	_collapse_pending = false
	_clear_poison_pool()

	if grid.solid_count <= 0:
		grid.remaining_cores = 0
		grid.remaining_destructible = 0
		grid.remaining_structure_voxels = 0
		return crumbled

	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var mat_colors: PackedColorArray = VoxelPalettes._mat_color
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var vs: float = grid.voxel_size
	var ox: float = grid.origin.x
	var oy: float = grid.origin.y
	var oz: float = grid.origin.z
	var max_report: int = 320
	var removed_total: int = 0

	var i: int = 0
	for z: int in range(d):
		var wz: float = oz + (float(z) + 0.5) * vs
		for y: int in range(h):
			var wy: float = oy + (float(y) + 0.5) * vs
			for x: int in range(w):
				var mat_id: int = grid.materials[i]
				if mat_id != 0 and (grid.flags[i] & VoxelTypes.FLAG_TERRAIN) == 0:
					var kind: int = mat_kinds[mat_id]
					if kind != VoxelTypes.BrickKind.INDESTRUCTIBLE:
						removed_total += 1
						if crumbled.size() < max_report or (removed_total % 8) == 0 and crumbled.size() < 480:
							crumbled.append({
								"cell": Vector3i(x, y, z),
								"pos": Vector3(ox + (float(x) + 0.5) * vs, wy, wz),
								"mat_id": mat_id,
								"color": mat_colors[mat_id],
								"kind": kind,
							})
						grid._remove_cell_fast(i, x, y, z, mat_id, grid.group_id[i])
				i += 1

	grid._finalize_crumble_clear()
	return crumbled


# --- Poison Corrosion & Cross-Element Reaction Pipeline ---

func get_active_poison_count() -> int:
	return _poison_indices.size()


func is_cell_poisoned(grid: VoxelGrid, cx: int, cy: int, cz: int) -> bool:
	if not grid.in_bounds(cx, cy, cz):
		return false
	var i: int = grid.idx(cx, cy, cz)
	return _poison_slot.has(i) and grid.materials[i] != 0 and grid.elem_status[i] == ELEM_STATUS_POISONED


func apply_poison_splash(
	grid: VoxelGrid,
	cx: int,
	cy: int,
	cz: int,
	radius: float,
	dps: float,
	duration: float
) -> int:
	if radius <= 0.0 or dps <= 0.0 or duration <= 0.0:
		return 0
	var r_ceil: int = int(ceil(radius))
	var r_sq: float = radius * radius
	var min_x: int = maxi(0, cx - r_ceil)
	var max_x: int = mini(grid.width - 1, cx + r_ceil)
	var min_y: int = maxi(0, cy - r_ceil)
	var max_y: int = mini(grid.height - 1, cy + r_ceil)
	var min_z: int = maxi(0, cz - r_ceil)
	var max_z: int = mini(grid.depth - 1, cz + r_ceil)
	if min_x > max_x or min_y > max_y or min_z > max_z:
		return 0

	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var w: int = grid.width
	var slice: int = grid._slice_stride
	var applied: int = 0
	var reaction_triggered: bool = false

	for z: int in range(min_z, max_z + 1):
		var dz: float = float(z - cz)
		var dz_sq: float = dz * dz
		var z_off: int = z * slice
		for y: int in range(min_y, max_y + 1):
			var dy: float = float(y - cy)
			var dyz_sq: float = dz_sq + dy * dy
			if dyz_sq > r_sq:
				continue
			var row_off: int = z_off + y * w
			for x: int in range(min_x, max_x + 1):
				var dx: float = float(x - cx)
				if dyz_sq + dx * dx > r_sq:
					continue
				var i: int = row_off + x
				var mat_id: int = grid.materials[i]
				if mat_id == 0:
					continue
				if (grid.flags[i] & VoxelTypes.FLAG_SHIELDED) != 0:
					continue
				var kind: int = mat_kinds[mat_id]
				if not VoxelGrid._is_kind_destructible(kind):
					continue

				# Check for cross-element reaction with pre-existing Fire/Frost/Lightning status
				if not reaction_triggered:
					var existing_st: int = grid.elem_status[i]
					if existing_st == VoxelTypes.ElemStatus.BURNING:
						reaction_triggered = true
						_queue_poison_reaction(grid, Vector3i(x, y, z), "TOXIC_IGNITION", VoxelTypes.Element.FIRE)
					elif existing_st == VoxelTypes.ElemStatus.SHOCKED:
						reaction_triggered = true
						_queue_poison_reaction(grid, Vector3i(x, y, z), "ACID_ARC", VoxelTypes.Element.LIGHTNING)
					elif existing_st == VoxelTypes.ElemStatus.FROZEN:
						reaction_triggered = true
						_queue_poison_reaction(grid, Vector3i(x, y, z), "CRYO_BLIGHT", VoxelTypes.Element.FROST)

				if grid.materials[i] == 0:
					continue

				if _register_poison_cell(grid, i, x, y, z, dps, duration, 0):
					applied += 1

	return applied


func trigger_poison_cross_reaction(
	grid: VoxelGrid,
	cell: Vector3i,
	incoming_element: int
) -> Dictionary:
	if not is_cell_poisoned(grid, cell.x, cell.y, cell.z):
		return {}
	var reaction_name: String = ""
	if incoming_element == VoxelTypes.Element.FIRE:
		reaction_name = "TOXIC_IGNITION"
	elif incoming_element == VoxelTypes.Element.LIGHTNING:
		reaction_name = "ACID_ARC"
	elif incoming_element == VoxelTypes.Element.FROST:
		reaction_name = "CRYO_BLIGHT"
	else:
		return {}
	var flat_i: int = grid.idx(cell.x, cell.y, cell.z)
	_remove_poison_by_idx(flat_i)
	grid.set_elem_status(cell.x, cell.y, cell.z, VoxelTypes.ElemStatus.NONE, 0.0)
	return _queue_poison_reaction(grid, cell, reaction_name, incoming_element)


func step_poison_corrosion(grid: VoxelGrid, dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not _poison_pending_reactions.is_empty():
		for rev: Dictionary in _poison_pending_reactions:
			rev["active_poison_count"] = _poison_indices.size()
			events.append(rev)
		_poison_pending_reactions.clear()

	if dt <= 0.0 or _poison_indices.is_empty():
		return events

	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = grid._slice_stride
	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var spread_queue_x := PackedInt32Array()
	var spread_queue_y := PackedInt32Array()
	var spread_queue_z := PackedInt32Array()
	var spread_queue_dps := PackedFloat32Array()
	var spread_queue_dur := PackedFloat32Array()
	var spread_queue_gen := PackedByteArray()

	var slot: int = _poison_indices.size() - 1
	while slot >= 0:
		var ci: int = _poison_indices[slot]
		if ci < 0 or ci >= grid.materials.size() or grid.materials[ci] == 0 or grid.elem_status[ci] != ELEM_STATUS_POISONED:
			_swap_remove_poison_slot(slot)
			slot -= 1
			continue

		var rem_t: float = _poison_timer[slot] - dt
		var dps_val: float = _poison_dps[slot]
		var cur_gen: int = _poison_gen[slot]
		var acc: float = _poison_accum[slot] + dps_val * dt
		var z: int = ci / slice
		var rem: int = ci - z * slice
		var y: int = rem / w
		var x: int = rem - y * w

		if acc >= 1.0:
			var dmg_int: int = int(floor(acc))
			acc -= float(dmg_int)
			_poison_accum[slot] = acc
			var res: Dictionary = damage_cell(grid, Vector3i(x, y, z), dmg_int, false, EXPLOSION_INITIAL_DELAY, ELEM_POISON)
			if bool(res.get("broken", false)):
				_swap_remove_poison_slot(slot)
				events.append({
					"type": "poison_corrode_break",
					"cell": Vector3i(x, y, z),
					"pos": res["pos"],
					"mat_id": res["mat_id"],
					"color": res["color"],
					"kind": res["kind"],
					"audio_mat": res["audio_mat"],
					"score_add": int(res.get("score", 0)),
					"group_unlocks": res.get("group_unlocks", []),
					"active_poison_count": _poison_indices.size(),
				})
				if (
					cur_gen < BalanceConfigScript.POISON_MAX_SPREAD_GEN
					and rem_t > 0.6
					and (float(_next_seed() & 0xFFFF) / 65535.0) < BalanceConfigScript.POISON_SPREAD_CHANCE
				):
					for dir: Vector3i in VoxelGrid.CARDINAL_DIRS:
						var nx: int = x + dir.x
						var ny: int = y + dir.y
						var nz: int = z + dir.z
						if nx >= 0 and nx < w and ny >= 0 and ny < h and nz >= 0 and nz < d:
							var ni: int = nx + w * ny + slice * nz
							var nmat: int = grid.materials[ni]
							if nmat != 0 and not _poison_slot.has(ni) and VoxelGrid._is_kind_destructible(mat_kinds[nmat]):
								spread_queue_x.append(nx)
								spread_queue_y.append(ny)
								spread_queue_z.append(nz)
								spread_queue_dps.append(dps_val * 0.75)
								spread_queue_dur.append(rem_t * 0.65)
								spread_queue_gen.append(cur_gen + 1)
								break
				slot -= 1
				continue
		else:
			_poison_accum[slot] = acc

		if rem_t <= 0.0:
			grid.set_elem_status(x, y, z, VoxelTypes.ElemStatus.NONE, 0.0)
			_swap_remove_poison_slot(slot)
		else:
			_poison_timer[slot] = rem_t

		slot -= 1

	for sk: int in range(spread_queue_x.size()):
		var sx: int = spread_queue_x[sk]
		var sy: int = spread_queue_y[sk]
		var sz: int = spread_queue_z[sk]
		var si: int = sx + w * sy + slice * sz
		if grid.materials[si] != 0:
			_register_poison_cell(grid, si, sx, sy, sz, spread_queue_dps[sk], spread_queue_dur[sk], spread_queue_gen[sk])

	return events


func _clear_poison_pool() -> void:
	_poison_indices.clear()
	_poison_dps.clear()
	_poison_timer.clear()
	_poison_accum.clear()
	_poison_gen.clear()
	_poison_slot.clear()
	_poison_pending_reactions.clear()


func _register_poison_cell(
	grid: VoxelGrid,
	flat_i: int,
	x: int,
	y: int,
	z: int,
	dps: float,
	duration: float,
	gen: int = 0
) -> bool:
	if _poison_slot.has(flat_i):
		var slot: int = int(_poison_slot[flat_i])
		_poison_dps[slot] = maxf(_poison_dps[slot], dps)
		_poison_timer[slot] = maxf(_poison_timer[slot], duration)
		_poison_gen[slot] = mini(_poison_gen[slot], clampi(gen, 0, 255))
		grid.set_elem_status(x, y, z, ELEM_STATUS_POISONED, _poison_timer[slot])
		return true
	if _poison_indices.size() >= BalanceConfigScript.POISON_MAX_ACTIVE_CELLS:
		return false
	grid.set_elem_status(x, y, z, ELEM_STATUS_POISONED, duration)
	var h_stagger: int = ((x * 73856093) ^ (y * 19349663) ^ (z * 83492791)) & 0xFFFF
	var init_accum: float = (float(h_stagger) / 65535.0) * 0.45
	var slot: int = _poison_indices.size()
	_poison_indices.append(flat_i)
	_poison_dps.append(dps)
	_poison_timer.append(duration)
	_poison_accum.append(init_accum)
	_poison_gen.append(clampi(gen, 0, 255))
	_poison_slot[flat_i] = slot
	return true


func _remove_poison_by_idx(flat_i: int) -> void:
	if _poison_slot.has(flat_i):
		_swap_remove_poison_slot(int(_poison_slot[flat_i]))


func _swap_remove_poison_slot(slot: int) -> void:
	var last: int = _poison_indices.size() - 1
	if slot < 0 or slot > last:
		return
	var removed_idx: int = _poison_indices[slot]
	_poison_slot.erase(removed_idx)
	if slot != last:
		var moved_idx: int = _poison_indices[last]
		_poison_indices[slot] = moved_idx
		_poison_dps[slot] = _poison_dps[last]
		_poison_timer[slot] = _poison_timer[last]
		_poison_accum[slot] = _poison_accum[last]
		_poison_gen[slot] = _poison_gen[last]
		_poison_slot[moved_idx] = slot
	_poison_indices.resize(last)
	_poison_dps.resize(last)
	_poison_timer.resize(last)
	_poison_accum.resize(last)
	_poison_gen.resize(last)


func _queue_poison_reaction(
	grid: VoxelGrid,
	cell: Vector3i,
	reaction_name: String,
	trigger_element: int
) -> Dictionary:
	var wpos: Vector3 = grid.cell_to_world_center(cell)
	var destroyed_n: int = 0
	var score_add: int = 420
	if reaction_name == "TOXIC_IGNITION":
		var cres: Dictionary = carve_crater(
			grid,
			wpos,
			BalanceConfigScript.REACTION_TOXIC_IGNITION_RADIUS,
			BalanceConfigScript.REACTION_TOXIC_IGNITION_POWER,
			VoxelTypes.Element.FIRE,
			_next_seed()
		)
		destroyed_n = int(cres.get("destroyed_count", 0))
		score_add += int(cres.get("score_add", 0))
	elif reaction_name == "ACID_ARC":
		var w: int = grid.width
		var h: int = grid.height
		var d: int = grid.depth
		var slice: int = grid._slice_stride
		var jumps: int = 0
		for dir: Vector3i in VoxelGrid.CARDINAL_DIRS:
			if jumps >= BalanceConfigScript.REACTION_ACID_ARC_JUMPS:
				break
			var nc: Vector3i = cell + dir
			if nc.x >= 0 and nc.x < w and nc.y >= 0 and nc.y < h and nc.z >= 0 and nc.z < d:
				var ni: int = nc.x + w * nc.y + slice * nc.z
				if grid.materials[ni] != 0:
					var dres: Dictionary = damage_cell(grid, nc, 3, false, EXPLOSION_INITIAL_DELAY, VoxelTypes.Element.LIGHTNING)
					if bool(dres.get("broken", false)):
						destroyed_n += 1
					jumps += 1
	elif reaction_name == "CRYO_BLIGHT":
		var dres: Dictionary = damage_cell(grid, cell, 4, false, EXPLOSION_INITIAL_DELAY, VoxelTypes.Element.FROST)
		if bool(dres.get("broken", false)):
			destroyed_n += 1

	var ev: Dictionary = {
		"type": "reaction",
		"reaction": reaction_name,
		"pos": wpos,
		"cell": cell,
		"trigger_element": trigger_element,
		"destroyed_count": destroyed_n,
		"score_add": score_add,
		"active_poison_count": _poison_indices.size(),
	}
	_poison_pending_reactions.append(ev)
	return ev


# --- Internal Helpers ---

func _queue_explosion(
	x: int,
	y: int,
	z: int,
	radius: int,
	delay: float,
	chain_depth: int = 0,
	element: int = VoxelTypes.Element.NONE
) -> void:
	_exp_x.append(x)
	_exp_y.append(y)
	_exp_z.append(z)
	_exp_radius.append(radius)
	_exp_timer.append(delay)
	_exp_depth.append(chain_depth)
	_exp_element.append(element)


func _next_seed() -> int:
	_crater_seed_counter = (_crater_seed_counter * 1664525 + 1013904223) & 0x7FFFFFFF
	return _crater_seed_counter


static func _resolve_penetration_dir(hit_normal: Vector3, ball_vel: Vector3) -> Vector3:
	if ball_vel.length_squared() > 0.01:
		return ball_vel.normalized()
	if hit_normal.length_squared() > 0.01:
		return -hit_normal.normalized()
	return Vector3.ZERO


func _collect_crater_rim_support_seeds(grid: VoxelGrid, center_grid: Vector3, eff_r: float) -> void:
	var inner_sq: float = maxf(0.25, (eff_r - 0.5) * (eff_r - 0.5))
	var outer_r: float = eff_r + 2.25
	var outer_sq: float = outer_r * outer_r
	var r_ceil: int = int(ceil(outer_r))
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = grid._slice_stride
	var min_x: int = maxi(0, int(floor(center_grid.x)) - r_ceil)
	var max_x: int = mini(w - 1, int(ceil(center_grid.x)) + r_ceil)
	var min_y: int = maxi(1, int(floor(center_grid.y)) - r_ceil)
	var max_y: int = mini(h - 1, int(ceil(center_grid.y)) + r_ceil + 2)
	var min_z: int = maxi(0, int(floor(center_grid.z)) - r_ceil)
	var max_z: int = mini(d - 1, int(ceil(center_grid.z)) + r_ceil)
	var mats: PackedByteArray = grid.materials
	var flgs: PackedByteArray = grid.flags
	var mask: int = VoxelTypes.FLAG_ANCHOR | VoxelTypes.FLAG_TERRAIN
	var added: int = 0
	var max_extra: int = 160
	var stride: int = 2 if eff_r >= 5.0 else 1
	for z: int in range(min_z, max_z + 1, stride):
		var dz: float = float(z) + 0.5 - center_grid.z
		var dz_sq: float = dz * dz
		var z_off: int = z * slice
		for y: int in range(min_y, max_y + 1, stride):
			var dy: float = float(y) + 0.5 - center_grid.y
			var dy_up_reach: bool = (dy > 0.0 and dy <= outer_r + 2.0)
			var dyz_sq: float = dz_sq + dy * dy
			if not dy_up_reach and dyz_sq > outer_sq:
				continue
			var row_off: int = z_off + y * w
			for x: int in range(min_x, max_x + 1, stride):
				var dx: float = float(x) + 0.5 - center_grid.x
				var d_sq: float = dyz_sq + dx * dx
				var in_up_col: bool = dy_up_reach and (dx * dx + dz_sq <= outer_sq)
				if not in_up_col and (d_sq < inner_sq or d_sq > outer_sq):
					continue
				var i: int = row_off + x
				if mats[i] == 0 or (flgs[i] & mask) != 0:
					continue
				if (
					(y > 0 and mats[i - w] == 0)
					or (y > 1 and mats[i - w * 2] == 0)
					or (x > 0 and mats[i - 1] == 0)
					or (x + 1 < w and mats[i + 1] == 0)
					or (z > 0 and mats[i - slice] == 0)
					or (z + 1 < d and mats[i + slice] == 0)
				):
					_support_seeds.append(i)
					added += 1
					if added >= max_extra:
						return


# --- Pure-GDScript Fallbacks (when Rust VoxelKernel DLL is absent) ---

func _carve_crater_gdscript(
	grid: VoxelGrid,
	center_grid: Vector3,
	radius: float,
	power: float,
	element: int,
	seed_val: int
) -> Dictionary:
	var destroyed_indices := PackedInt32Array()
	var destroyed_mats := PackedByteArray()
	var damaged_indices := PackedInt32Array()
	var soot_indices := PackedInt32Array()
	var triggered_explosives := PackedInt32Array()
	var support_seeds := PackedInt32Array()

	var mats: PackedByteArray = grid.materials
	var hps: PackedByteArray = grid.hp
	var soots: PackedByteArray = grid.soot
	var flgs: PackedByteArray = grid.flags

	var soot_rim: float = 1.85
	var outer_r: float = radius + soot_rim
	var r_ceil: int = int(ceil(outer_r))
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = grid._slice_stride
	var min_x: int = maxi(0, int(floor(center_grid.x)) - r_ceil)
	var max_x: int = mini(w - 1, int(ceil(center_grid.x)) + r_ceil)
	var min_y: int = maxi(0, int(floor(center_grid.y)) - r_ceil)
	var max_y: int = mini(h - 1, int(ceil(center_grid.y)) + r_ceil)
	var min_z: int = maxi(0, int(floor(center_grid.z)) - r_ceil)
	var max_z: int = mini(d - 1, int(ceil(center_grid.z)) + r_ceil)

	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var mat_hard: PackedByteArray = VoxelPalettes._mat_hardness
	var inv_r: float = 1.0 / maxf(0.1, radius)
	var pierce_shield: bool = (element == VoxelTypes.Element.LIGHTNING)

	for z: int in range(min_z, max_z + 1):
		var dz: float = float(z) + 0.5 - center_grid.z
		var dz_sq: float = dz * dz
		var z_off: int = z * slice
		for y: int in range(min_y, max_y + 1):
			var dy: float = float(y) + 0.5 - center_grid.y
			var dyz_sq: float = dz_sq + dy * dy
			if dyz_sq > (outer_r + 1.0) * (outer_r + 1.0):
				continue
			var row_off: int = z_off + y * w
			for x: int in range(min_x, max_x + 1):
				var i: int = row_off + x
				var mat_id: int = mats[i]
				if mat_id == 0:
					continue
				var dx: float = float(x) + 0.5 - center_grid.x
				var d_sq: float = dyz_sq + dx * dx
				if d_sq > (outer_r + 0.8) * (outer_r + 0.8):
					continue
				var dist: float = sqrt(d_sq)
				var h_int: int = ((x * 374761393) ^ (y * 668265263) ^ (z * 2147483647) ^ (seed_val * 1274126177)) & 0xFFFF
				var raw_warp: float = (float(h_int) / 65535.0 - 0.5) * 0.44
				var warp: float = raw_warp * 0.25 if dist <= radius * 0.65 else raw_warp
				var d_eff: float = dist * (1.0 + warp)
				if d_eff > outer_r:
					continue

				var kind: int = mat_kinds[mat_id]
				var hard: int = maxi(1, mat_hard[mat_id])
				var shielded: bool = (flgs[i] & VoxelTypes.FLAG_SHIELDED) != 0 and not pierce_shield
				if kind == VoxelTypes.BrickKind.INDESTRUCTIBLE or hard == 255 or shielded:
					var next_s: int = mini(3, soots[i] + 2)
					if next_s != soots[i]:
						soots[i] = next_s
						soot_indices.append(i)
						grid._mark_chunk_dirty_xyz(x, y, z)
					continue

				if d_eff <= radius:
					var norm_d: float = clampf(d_eff * inv_r, 0.0, 1.0)
					var impulse: float = power * (1.0 - pow(norm_d, 1.55))
					var resistance: float = float(maxi(1, hps[i])) * float(hard) * 0.48
					var is_exp: bool = (kind == VoxelTypes.BrickKind.EXPLOSIVE)
					if is_exp or impulse >= resistance:
						mats[i] = 0
						hps[i] = 0
						soots[i] = 0
						destroyed_indices.append(i)
						destroyed_mats.append(mat_id)
						if is_exp:
							triggered_explosives.append(i)
						grid._mark_chunk_dirty_xyz(x, y, z)
					elif impulse > resistance * 0.25:
						var dmg_v: int = maxi(1, int(floor(impulse / (float(hard) * 0.48))))
						hps[i] = maxi(1, hps[i] - dmg_v)
						soots[i] = mini(3, soots[i] + 2)
						damaged_indices.append(i)
						soot_indices.append(i)
						grid._mark_chunk_dirty_xyz(x, y, z)
				else:
					var rim_f: float = clampf(1.0 - (d_eff - radius) / soot_rim, 0.0, 1.0)
					var target_s: int = 3 if rim_f > 0.65 else (2 if rim_f > 0.30 else 1)
					if target_s > soots[i]:
						soots[i] = target_s
						soot_indices.append(i)
						grid._mark_chunk_dirty_xyz(x, y, z)

	grid.materials = mats
	grid.hp = hps
	grid.soot = soots

	var seen := {}
	for di: int in destroyed_indices:
		var z: int = di / slice
		var rem: int = di - z * slice
		var y: int = rem / w
		var x: int = rem - y * w
		if x > 0 and mats[di - 1] != 0 and not seen.has(di - 1):
			seen[di - 1] = true
			support_seeds.append(di - 1)
		if x + 1 < w and mats[di + 1] != 0 and not seen.has(di + 1):
			seen[di + 1] = true
			support_seeds.append(di + 1)
		if y > 0 and mats[di - w] != 0 and not seen.has(di - w):
			seen[di - w] = true
			support_seeds.append(di - w)
		if y + 1 < h and mats[di + w] != 0 and not seen.has(di + w):
			seen[di + w] = true
			support_seeds.append(di + w)
		if z > 0 and mats[di - slice] != 0 and not seen.has(di - slice):
			seen[di - slice] = true
			support_seeds.append(di - slice)
		if z + 1 < d and mats[di + slice] != 0 and not seen.has(di + slice):
			seen[di + slice] = true
			support_seeds.append(di + slice)

	var d_chunks := PackedInt32Array()
	for ci: int in range(grid.total_chunks):
		if grid.dirty_chunks[ci] != 0:
			d_chunks.append(ci)

	return {
		"destroyed_indices": destroyed_indices,
		"destroyed_mats": destroyed_mats,
		"damaged_indices": damaged_indices,
		"soot_indices": soot_indices,
		"triggered_explosives": triggered_explosives,
		"support_seeds": support_seeds,
		"dirty_chunks": d_chunks,
	}


func _find_detached_islands_gdscript(
	grid: VoxelGrid,
	seeds: PackedInt32Array,
	max_islands: int
) -> Array:
	var islands: Array = []
	if seeds.is_empty():
		return islands
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = grid._slice_stride
	var total: int = slice * d
	if _collapse_visited_gen.size() != total:
		_collapse_visited_gen.resize(total)
		_collapse_visited_gen.fill(0)
		_collapse_gen = 1

	var mats: PackedByteArray = grid.materials
	var flgs: PackedByteArray = grid.flags
	var local_cap: int = 3600

	_collapse_gen += 1
	var done_gen: int = _collapse_gen

	for raw_seed: int in seeds:
		if islands.size() >= max_islands:
			break
		if raw_seed < 0 or raw_seed >= total:
			continue
		if mats[raw_seed] == 0 or _collapse_visited_gen[raw_seed] == done_gen:
			continue
		var sy0: int = (raw_seed % slice) / w
		if sy0 == 0 or (flgs[raw_seed] & VoxelTypes.FLAG_ANCHOR) != 0:
			continue

		_collapse_gen += 1
		var probe_gen: int = _collapse_gen
		var queue: Array[int] = [raw_seed]
		var comp := PackedInt32Array()
		_collapse_visited_gen[raw_seed] = probe_gen
		var grounded: bool = false
		var exceeded: bool = false

		while not queue.is_empty():
			var curr: int = queue.pop_front()
			comp.append(curr)
			if comp.size() > local_cap:
				exceeded = true
				break
			var z: int = curr / slice
			var rem: int = curr - z * slice
			var y: int = rem / w
			var x: int = rem - y * w

			# Gravity-biased downward probe first.
			if y > 0:
				var dn: int = curr - w
				if mats[dn] != 0 and _collapse_visited_gen[dn] != probe_gen:
					if y - 1 == 0 or (flgs[dn] & VoxelTypes.FLAG_ANCHOR) != 0:
						grounded = true
						break
					_collapse_visited_gen[dn] = probe_gen
					queue.push_front(dn)

			if x > 0:
				var n0: int = curr - 1
				if mats[n0] != 0 and _collapse_visited_gen[n0] != probe_gen:
					if (flgs[n0] & VoxelTypes.FLAG_ANCHOR) != 0:
						grounded = true
						break
					_collapse_visited_gen[n0] = probe_gen
					queue.push_back(n0)
			if x + 1 < w:
				var n1: int = curr + 1
				if mats[n1] != 0 and _collapse_visited_gen[n1] != probe_gen:
					if (flgs[n1] & VoxelTypes.FLAG_ANCHOR) != 0:
						grounded = true
						break
					_collapse_visited_gen[n1] = probe_gen
					queue.push_back(n1)
			if z > 0:
				var n4: int = curr - slice
				if mats[n4] != 0 and _collapse_visited_gen[n4] != probe_gen:
					if (flgs[n4] & VoxelTypes.FLAG_ANCHOR) != 0:
						grounded = true
						break
					_collapse_visited_gen[n4] = probe_gen
					queue.push_back(n4)
			if z + 1 < d:
				var n5: int = curr + slice
				if mats[n5] != 0 and _collapse_visited_gen[n5] != probe_gen:
					if (flgs[n5] & VoxelTypes.FLAG_ANCHOR) != 0:
						grounded = true
						break
					_collapse_visited_gen[n5] = probe_gen
					queue.push_back(n5)
			if y + 1 < h:
				var n3: int = curr + w
				if mats[n3] != 0 and _collapse_visited_gen[n3] != probe_gen:
					if (flgs[n3] & VoxelTypes.FLAG_ANCHOR) != 0:
						grounded = true
						break
					_collapse_visited_gen[n3] = probe_gen
					queue.push_back(n3)

		if not grounded and not exceeded and not comp.is_empty():
			for ci: int in comp:
				_collapse_visited_gen[ci] = done_gen
			islands.append(comp)

	return islands
