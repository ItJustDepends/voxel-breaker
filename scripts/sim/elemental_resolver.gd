class_name ElementalResolver
extends RefCounted

const FIRE_DURATION: float = 4.0
const FIRE_TICK_INTERVAL: float = 0.85
const MAX_BURN_GEN: int = 2
const FROST_DURATION: float = 6.0
const SHOCK_DURATION: float = 5.0
const REGEN_HEAL_INTERVAL: float = 3.5

const REACTION_THERMAL_SCORE: int = 400
const REACTION_OVERLOAD_SCORE: int = 450
const REACTION_SUPERCONDUCT_SCORE: int = 450

const CARDINAL_OFFSETS: Array[Vector3i] = [
	Vector3i(1, 0, 0),
	Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0),
	Vector3i(0, -1, 0),
	Vector3i(0, 0, 1),
	Vector3i(0, 0, -1),
]

# Compact O(K) active elemental-status pool (zero full-grid scans at 120 Hz)
var _status_indices: PackedInt32Array = PackedInt32Array()
var _status_gen: PackedByteArray = PackedByteArray()
var _status_tick_cd: PackedFloat32Array = PackedFloat32Array()
var _status_slot_by_idx: Dictionary = {}

# Compact O(R) damaged Regen-Crystal pool
var _regen_indices: PackedInt32Array = PackedInt32Array()
var _regen_timers: PackedFloat32Array = PackedFloat32Array()
var _regen_slot_by_idx: Dictionary = {}


func clear() -> void:
	_status_indices.clear()
	_status_gen.clear()
	_status_tick_cd.clear()
	_status_slot_by_idx.clear()
	_regen_indices.clear()
	_regen_timers.clear()
	_regen_slot_by_idx.clear()


func is_cell_frozen(grid: VoxelGrid, flat_idx: int) -> bool:
	if flat_idx < 0 or flat_idx >= grid.elem_status.size():
		return false
	return grid.elem_status[flat_idx] == VoxelTypes.ElemStatus.FROZEN


func register_regen_damaged(grid: VoxelGrid, cell: Vector3i) -> void:
	if not grid.in_bounds(cell.x, cell.y, cell.z):
		return
	var i: int = grid.idx(cell.x, cell.y, cell.z)
	var mat_id: int = grid.materials[i]
	if mat_id == 0:
		return
	var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
	if mat.kind != VoxelTypes.BrickKind.REGEN:
		return
	if grid.hp[i] >= mat.hp:
		return
	if _regen_slot_by_idx.has(i):
		var slot: int = int(_regen_slot_by_idx[i])
		_regen_timers[slot] = 0.0
	else:
		var slot: int = _regen_indices.size()
		_regen_indices.append(i)
		_regen_timers.append(0.0)
		_regen_slot_by_idx[i] = slot


func apply_element_hit(
	grid: VoxelGrid,
	cell: Vector3i,
	world_pos: Vector3,
	element: int,
	overcharged: bool = false
) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if element == VoxelTypes.Element.NONE:
		return events
	if not grid.in_bounds(cell.x, cell.y, cell.z):
		return events

	var i: int = grid.idx(cell.x, cell.y, cell.z)
	var mat_id: int = grid.materials[i]
	var incoming_status: int = _element_to_status(element)
	var existing_status: int = grid.elem_status[i] if i < grid.elem_status.size() else VoxelTypes.ElemStatus.NONE

	# 1. Special adversarial synergy: Frost hitting superheated MAGMA_SLAG triggers instant Thermal Shock Quench!
	if element == VoxelTypes.Element.FROST and mat_id != 0:
		var hit_mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
		if hit_mat.kind == VoxelTypes.BrickKind.MAGMA_SLAG:
			_clear_status_at(grid, i)
			_trigger_thermal_shock(grid, cell, world_pos, true, events)
			return events

	# 2. Check 2-element Reactions if cell already holds a DIFFERENT status
	if existing_status != VoxelTypes.ElemStatus.NONE and existing_status != incoming_status:
		var prev_elem: int = _status_to_element(existing_status)
		_clear_status_at(grid, i)
		if (
			(prev_elem == VoxelTypes.Element.FIRE and element == VoxelTypes.Element.FROST)
			or (prev_elem == VoxelTypes.Element.FROST and element == VoxelTypes.Element.FIRE)
		):
			_trigger_thermal_shock(grid, cell, world_pos, false, events)
			return events
		elif (
			(prev_elem == VoxelTypes.Element.FIRE and element == VoxelTypes.Element.LIGHTNING)
			or (prev_elem == VoxelTypes.Element.LIGHTNING and element == VoxelTypes.Element.FIRE)
		):
			_trigger_overload(grid, cell, world_pos, events)
			return events
		elif (
			(prev_elem == VoxelTypes.Element.FROST and element == VoxelTypes.Element.LIGHTNING)
			or (prev_elem == VoxelTypes.Element.LIGHTNING and element == VoxelTypes.Element.FROST)
		):
			_trigger_superconduct(grid, cell, world_pos, events)
			return events

	# 3. Single-element effects
	match element:
		VoxelTypes.Element.FIRE:
			_apply_fire(grid, cell, world_pos, overcharged, events)
		VoxelTypes.Element.FROST:
			_apply_frost(grid, cell, world_pos, overcharged, events)
		VoxelTypes.Element.LIGHTNING:
			_apply_lightning(grid, cell, world_pos, overcharged, events)

	return events


func tick(grid: VoxelGrid, dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if dt <= 0.0:
		return events

	# 1. Tick active elemental statuses (compact O(K) loop)
	var slot: int = 0
	while slot < _status_indices.size():
		var i: int = _status_indices[slot]
		if i < 0 or i >= grid.materials.size() or grid.materials[i] == 0:
			if i >= 0 and i < grid.elem_status.size():
				grid.elem_status[i] = VoxelTypes.ElemStatus.NONE
				grid.elem_timer[i] = 0.0
			_remove_status_slot(slot)
			continue

		var status: int = grid.elem_status[i]
		if status == VoxelTypes.ElemStatus.NONE:
			_remove_status_slot(slot)
			continue

		var rem_t: float = grid.elem_timer[i] - dt
		if rem_t <= 0.0:
			grid.elem_status[i] = VoxelTypes.ElemStatus.NONE
			grid.elem_timer[i] = 0.0
			_mark_chunk_dirty_by_idx(grid, i)
			_remove_status_slot(slot)
			continue
		grid.elem_timer[i] = rem_t

		if status == VoxelTypes.ElemStatus.BURNING:
			var cd: float = _status_tick_cd[slot] - dt
			if cd <= 0.0:
				_status_tick_cd[slot] = FIRE_TICK_INTERVAL
				var cell: Vector3i = _idx_to_cell(grid, i)
				var gen: int = int(_status_gen[slot])
				if i < grid.soot.size() and grid.soot[i] < 3:
					grid.soot[i] = mini(3, grid.soot[i] + 1)
				_mark_chunk_dirty(grid, cell.x, cell.y, cell.z)

				# Spread fire to up to 2 cardinal neighbors if burn_gen < MAX_BURN_GEN
				if gen < MAX_BURN_GEN:
					_spread_fire(grid, cell, gen + 1)

				var mat_id: int = grid.materials[i]
				var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
				if mat.kind == VoxelTypes.BrickKind.EXPLOSIVE:
					_detonate_explosive_instant(grid, cell, mat.explosion_radius + 1, events)
				elif mat.kind != VoxelTypes.BrickKind.INDESTRUCTIBLE:
					var dmg_res: Dictionary = grid.damage_cell(cell, 1, false)
					_emit_damage_result(dmg_res, events)
					if bool(dmg_res.get("broken", false)):
						grid.elem_status[i] = VoxelTypes.ElemStatus.NONE
						grid.elem_timer[i] = 0.0
						_remove_status_slot(slot)
						continue
			else:
				_status_tick_cd[slot] = cd

		slot += 1

	# 2. Tick damaged REGEN crystals (paused while BURNING or FROZEN)
	var r_slot: int = 0
	while r_slot < _regen_indices.size():
		var ri: int = _regen_indices[r_slot]
		if ri < 0 or ri >= grid.materials.size() or grid.materials[ri] == 0:
			_remove_regen_slot(r_slot)
			continue
		var rmat_id: int = grid.materials[ri]
		var rmat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(rmat_id)
		if rmat.kind != VoxelTypes.BrickKind.REGEN or grid.hp[ri] >= rmat.hp:
			_remove_regen_slot(r_slot)
			continue

		var r_status: int = grid.elem_status[ri]
		if r_status == VoxelTypes.ElemStatus.BURNING or r_status == VoxelTypes.ElemStatus.FROZEN:
			r_slot += 1
			continue

		var rt: float = _regen_timers[r_slot] + dt
		if rt >= REGEN_HEAL_INTERVAL:
			_regen_timers[r_slot] = 0.0
			grid.hp[ri] = mini(rmat.hp, grid.hp[ri] + 1)
			var rcell: Vector3i = _idx_to_cell(grid, ri)
			_mark_chunk_dirty(grid, rcell.x, rcell.y, rcell.z)
			events.append({
				"type": "regen_heal",
				"cell": rcell,
				"pos": grid.cell_to_world_center(rcell),
				"hp_left": grid.hp[ri],
			})
			if grid.hp[ri] >= rmat.hp:
				_remove_regen_slot(r_slot)
				continue
		else:
			_regen_timers[r_slot] = rt
		r_slot += 1

	return events


func _apply_fire(
	grid: VoxelGrid,
	cell: Vector3i,
	world_pos: Vector3,
	overcharged: bool,
	events: Array[Dictionary]
) -> void:
	var i: int = grid.idx(cell.x, cell.y, cell.z)
	var mat_id: int = grid.materials[i]
	if mat_id != 0:
		var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
		if mat.kind == VoxelTypes.BrickKind.EXPLOSIVE:
			_detonate_explosive_instant(grid, cell, mat.explosion_radius + 1, events)
		elif mat.kind != VoxelTypes.BrickKind.INDESTRUCTIBLE:
			_set_status_at(grid, cell, i, VoxelTypes.ElemStatus.BURNING, FIRE_DURATION, 0)
			if i < grid.soot.size() and grid.soot[i] < 3:
				grid.soot[i] = mini(3, grid.soot[i] + 1)

	if overcharged:
		for off: Vector3i in CARDINAL_OFFSETS:
			var nc: Vector3i = cell + off
			if not grid.in_bounds(nc.x, nc.y, nc.z):
				continue
			var ni: int = grid.idx(nc.x, nc.y, nc.z)
			var n_mat_id: int = grid.materials[ni]
			if n_mat_id == 0:
				continue
			var n_mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(n_mat_id)
			if n_mat.kind == VoxelTypes.BrickKind.EXPLOSIVE:
				_detonate_explosive_instant(grid, nc, n_mat.explosion_radius + 1, events)
			elif n_mat.kind != VoxelTypes.BrickKind.INDESTRUCTIBLE:
				_set_status_at(grid, nc, ni, VoxelTypes.ElemStatus.BURNING, FIRE_DURATION, 1)

	events.append({
		"type": "element_fx",
		"element": VoxelTypes.Element.FIRE,
		"action": "ignite",
		"pos": world_pos,
		"intensity": 1.4 if overcharged else 1.0,
		"jumps": 0,
	})


func _apply_frost(
	grid: VoxelGrid,
	cell: Vector3i,
	world_pos: Vector3,
	overcharged: bool,
	events: Array[Dictionary]
) -> void:
	var radius: int = 2 if overcharged else 1
	var r_sq: int = 4 if overcharged else 1
	var min_x: int = maxi(0, cell.x - radius)
	var max_x: int = mini(grid.width - 1, cell.x + radius)
	var min_y: int = maxi(0, cell.y - radius)
	var max_y: int = mini(grid.height - 1, cell.y + radius)
	var min_z: int = maxi(0, cell.z - radius)
	var max_z: int = mini(grid.depth - 1, cell.z + radius)

	for z: int in range(min_z, max_z + 1):
		var dz: int = z - cell.z
		for y: int in range(min_y, max_y + 1):
			var dy: int = y - cell.y
			for x: int in range(min_x, max_x + 1):
				var dx: int = x - cell.x
				if dx * dx + dy * dy + dz * dz > r_sq:
					continue
				var ni: int = grid.idx(x, y, z)
				var n_mat_id: int = grid.materials[ni]
				if n_mat_id == 0:
					continue
				var n_mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(n_mat_id)
				if n_mat.kind == VoxelTypes.BrickKind.INDESTRUCTIBLE:
					continue
				var nc := Vector3i(x, y, z)
				if n_mat.kind == VoxelTypes.BrickKind.MAGMA_SLAG:
					_trigger_thermal_shock(grid, nc, grid.cell_to_world_center(nc), true, events)
					continue
				var was_frozen: bool = (grid.elem_status[ni] == VoxelTypes.ElemStatus.FROZEN)
				_set_status_at(grid, nc, ni, VoxelTypes.ElemStatus.FROZEN, FROST_DURATION, 0)
				if n_mat.kind == VoxelTypes.BrickKind.TURRET and not was_frozen:
					events.append({
						"type": "turret_frozen",
						"cell": nc,
						"pos": grid.cell_to_world_center(nc),
						"duration": FROST_DURATION,
					})

	events.append({
		"type": "element_fx",
		"element": VoxelTypes.Element.FROST,
		"action": "freeze",
		"pos": world_pos,
		"intensity": 1.4 if overcharged else 1.0,
		"jumps": 0,
	})


func _apply_lightning(
	grid: VoxelGrid,
	cell: Vector3i,
	world_pos: Vector3,
	overcharged: bool,
	events: Array[Dictionary]
) -> void:
	var max_targets: int = 8 if overcharged else 5
	var max_manhattan: int = 5 if overcharged else 4
	_run_chain_lightning(grid, cell, world_pos, max_targets, max_manhattan, 1, false, events)


func _run_chain_lightning(
	grid: VoxelGrid,
	origin_cell: Vector3i,
	world_pos: Vector3,
	max_targets: int,
	max_manhattan: int,
	chain_dmg: int,
	is_superconduct: bool,
	events: Array[Dictionary]
) -> void:
	var arc_points := PackedVector3Array()
	arc_points.append(world_pos)

	var visited: Dictionary = {}
	var queue: Array[Vector3i] = [origin_cell]
	var head: int = 0
	var start_idx: int = grid.idx(origin_cell.x, origin_cell.y, origin_cell.z)
	visited[start_idx] = true

	var hit_count: int = 0
	var stripped_any: bool = false

	while head < queue.size() and hit_count < max_targets:
		var curr: Vector3i = queue[head]
		head += 1

		var ci: int = grid.idx(curr.x, curr.y, curr.z)
		var mat_id: int = grid.materials[ci]
		if mat_id != 0:
			var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
			var is_eligible: bool = is_superconduct or curr == origin_cell or mat.conductive \
				or mat.kind == VoxelTypes.BrickKind.ARMORED \
				or mat.kind == VoxelTypes.BrickKind.SHIELD_GEN \
				or mat.kind == VoxelTypes.BrickKind.TURRET \
				or mat.kind == VoxelTypes.BrickKind.REGEN \
				or (grid.flags[ci] & VoxelTypes.FLAG_SHIELDED) != 0

			if is_eligible and mat.kind != VoxelTypes.BrickKind.INDESTRUCTIBLE:
				# Strip SHIELDED immunity immediately!
				if (grid.flags[ci] & VoxelTypes.FLAG_SHIELDED) != 0:
					grid.flags[ci] &= ~VoxelTypes.FLAG_SHIELDED
					stripped_any = true
					_mark_chunk_dirty(grid, curr.x, curr.y, curr.z)

				if curr != origin_cell:
					arc_points.append(grid.cell_to_world_center(curr))
					var dmg_res: Dictionary = grid.damage_cell(curr, chain_dmg, false)
					_emit_damage_result(dmg_res, events)
					if grid.materials[ci] != 0:
						_set_status_at(grid, curr, ci, VoxelTypes.ElemStatus.SHOCKED, SHOCK_DURATION, 0)
					hit_count += 1
				else:
					if grid.materials[ci] != 0:
						_set_status_at(grid, curr, ci, VoxelTypes.ElemStatus.SHOCKED, SHOCK_DURATION, 0)

		# Expand 6 cardinal neighbors within bounded Manhattan radius
		for off: Vector3i in CARDINAL_OFFSETS:
			var nb: Vector3i = curr + off
			if not grid.in_bounds(nb.x, nb.y, nb.z):
				continue
			var dist_m: int = absi(nb.x - origin_cell.x) + absi(nb.y - origin_cell.y) + absi(nb.z - origin_cell.z)
			if dist_m > max_manhattan:
				continue
			var nbi: int = grid.idx(nb.x, nb.y, nb.z)
			if visited.has(nbi):
				continue
			if grid.materials[nbi] == 0:
				continue
			visited[nbi] = true
			queue.append(nb)

	if stripped_any:
		events.append({
			"type": "shield_strip",
			"cell": origin_cell,
			"pos": world_pos,
		})

	events.append({
		"type": "lightning_arc",
		"points": arc_points,
		"jumps": hit_count,
		"pos": world_pos,
		"superconduct": is_superconduct,
	})
	events.append({
		"type": "element_fx",
		"element": VoxelTypes.Element.LIGHTNING,
		"action": "superconduct" if is_superconduct else "chain",
		"pos": world_pos,
		"intensity": 1.5 if is_superconduct else 1.0,
		"jumps": hit_count,
	})


func _trigger_thermal_shock(
	grid: VoxelGrid,
	center: Vector3i,
	world_pos: Vector3,
	is_quench: bool,
	events: Array[Dictionary]
) -> void:
	events.append({
		"type": "reaction",
		"reaction": "THERMAL_SHOCK",
		"quench": is_quench,
		"pos": world_pos,
		"score_add": REACTION_THERMAL_SCORE,
		"element_a": VoxelTypes.Element.FIRE,
		"element_b": VoxelTypes.Element.FROST,
	})
	events.append({
		"type": "element_fx",
		"element": VoxelTypes.Element.FROST,
		"action": "thermal_shock",
		"pos": world_pos,
		"intensity": 1.6,
		"jumps": 0,
	})

	# Radius ~2.2 voxels shatter burst dealing 4 damage to all destructible bricks in sphere
	var r: int = 2
	var r_sq: float = 2.2 * 2.2
	var min_x: int = maxi(0, center.x - r)
	var max_x: int = mini(grid.width - 1, center.x + r)
	var min_y: int = maxi(0, center.y - r)
	var max_y: int = mini(grid.height - 1, center.y + r)
	var min_z: int = maxi(0, center.z - r)
	var max_z: int = mini(grid.depth - 1, center.z + r)

	for z: int in range(min_z, max_z + 1):
		var dz: float = float(z - center.z)
		for y: int in range(min_y, max_y + 1):
			var dy: float = float(y - center.y)
			for x: int in range(min_x, max_x + 1):
				var dx: float = float(x - center.x)
				if dx * dx + dy * dy + dz * dz > r_sq:
					continue
				var ni: int = grid.idx(x, y, z)
				var mid: int = grid.materials[ni]
				if mid == 0:
					continue
				var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mid)
				if mat.kind == VoxelTypes.BrickKind.INDESTRUCTIBLE:
					continue
				var dmg_res: Dictionary = grid.damage_cell(Vector3i(x, y, z), 4, false)
				_emit_damage_result(dmg_res, events)


func _trigger_overload(
	grid: VoxelGrid,
	center: Vector3i,
	world_pos: Vector3,
	events: Array[Dictionary]
) -> void:
	events.append({
		"type": "reaction",
		"reaction": "OVERLOAD",
		"quench": false,
		"pos": world_pos,
		"score_add": REACTION_OVERLOAD_SCORE,
		"element_a": VoxelTypes.Element.FIRE,
		"element_b": VoxelTypes.Element.LIGHTNING,
	})
	events.append({
		"type": "element_fx",
		"element": VoxelTypes.Element.FIRE,
		"action": "overload",
		"pos": world_pos,
		"intensity": 1.8,
		"jumps": 0,
	})

	if grid.has_method("carve_crater"):
		var crater_res: Dictionary = grid.call("carve_crater", world_pos, 3.5, 10, VoxelTypes.Element.FIRE, center.x * 31 + center.y * 17 + center.z)
		_emit_crater_explosion(crater_res, world_pos, 3.5 * grid.voxel_size, 1, events)
	else:
		events.append({
			"type": "explosion",
			"pos": world_pos,
			"radius": 3.5 * grid.voxel_size,
			"chain_depth": 1,
			"destroyed_count": 0,
		})
		_damage_sphere_fallback(grid, center, 3, 4, true, events)


func _trigger_superconduct(
	grid: VoxelGrid,
	center: Vector3i,
	world_pos: Vector3,
	events: Array[Dictionary]
) -> void:
	events.append({
		"type": "reaction",
		"reaction": "SUPERCONDUCT",
		"quench": false,
		"pos": world_pos,
		"score_add": REACTION_SUPERCONDUCT_SCORE,
		"element_a": VoxelTypes.Element.FROST,
		"element_b": VoxelTypes.Element.LIGHTNING,
	})
	_run_chain_lightning(grid, center, world_pos, 10, 5, 2, true, events)


func _detonate_explosive_instant(
	grid: VoxelGrid,
	cell: Vector3i,
	radius_cells: int,
	events: Array[Dictionary]
) -> void:
	var wpos: Vector3 = grid.cell_to_world_center(cell)
	var break_res: Dictionary = grid.damage_cell(cell, 99, true)
	_emit_damage_result(break_res, events)
	var eff_r: int = maxi(2, radius_cells)
	if grid.has_method("carve_crater"):
		var crater_res: Dictionary = grid.call("carve_crater", wpos, float(eff_r), 12, VoxelTypes.Element.FIRE, cell.x * 73 + cell.z * 19)
		_emit_crater_explosion(crater_res, wpos, float(eff_r) * grid.voxel_size, 0, events)
	else:
		events.append({
			"type": "explosion",
			"pos": wpos,
			"radius": float(eff_r) * grid.voxel_size,
			"chain_depth": 0,
			"destroyed_count": 0,
		})
		_damage_sphere_fallback(grid, cell, eff_r, 4, false, events)


func _emit_crater_explosion(
	crater_res: Dictionary,
	world_pos: Vector3,
	radius_world: float,
	chain_depth: int,
	events: Array[Dictionary]
) -> void:
	events.append({
		"type": "explosion",
		"pos": world_pos,
		"radius": radius_world,
		"chain_depth": chain_depth,
		"destroyed_count": int(crater_res.get("destroyed_count", 0)),
		"score_add": int(crater_res.get("score_add", 0)),
		"dominant_audio_mat": int(crater_res.get("dominant_audio_mat", VoxelTypes.AudioMaterial.STONE)),
		"rubble_positions": crater_res.get("rubble_positions", PackedVector3Array()),
		"rubble_colors": crater_res.get("rubble_colors", PackedColorArray()),
	})
	var core_breaks: Variant = crater_res.get("core_breaks", [])
	if core_breaks is Array:
		for cb: Variant in core_breaks:
			if cb is Dictionary:
				var cbd: Dictionary = cb
				events.append({
					"type": "brick_break",
					"pos": cbd.get("pos", world_pos),
					"mat_id": int(cbd.get("mat_id", 0)),
					"color": cbd.get("color", Color.MAGENTA),
					"kind": VoxelTypes.BrickKind.CORE,
					"combo": 1,
					"score_add": 1000,
				})
	var unlocks: Variant = crater_res.get("group_unlocks", [])
	if unlocks is Array:
		for ul: Variant in unlocks:
			if ul is Dictionary:
				events.append(ul)


func _damage_sphere_fallback(
	grid: VoxelGrid,
	center: Vector3i,
	radius: int,
	dmg: int,
	ignite_perimeter: bool,
	events: Array[Dictionary]
) -> void:
	var r_sq: int = radius * radius
	var perim_sq: int = (radius + 1) * (radius + 1)
	var span: int = radius + (1 if ignite_perimeter else 0)
	var min_x: int = maxi(0, center.x - span)
	var max_x: int = mini(grid.width - 1, center.x + span)
	var min_y: int = maxi(0, center.y - span)
	var max_y: int = mini(grid.height - 1, center.y + span)
	var min_z: int = maxi(0, center.z - span)
	var max_z: int = mini(grid.depth - 1, center.z + span)

	for z: int in range(min_z, max_z + 1):
		var dz: int = z - center.z
		for y: int in range(min_y, max_y + 1):
			var dy: int = y - center.y
			for x: int in range(min_x, max_x + 1):
				var dx: int = x - center.x
				var d2: int = dx * dx + dy * dy + dz * dz
				if d2 > (perim_sq if ignite_perimeter else r_sq):
					continue
				var ni: int = grid.idx(x, y, z)
				var mid: int = grid.materials[ni]
				if mid == 0:
					continue
				var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mid)
				if mat.kind == VoxelTypes.BrickKind.INDESTRUCTIBLE:
					continue
				var nc := Vector3i(x, y, z)
				if d2 <= r_sq:
					var dmg_res: Dictionary = grid.damage_cell(nc, dmg, mat.kind == VoxelTypes.BrickKind.EXPLOSIVE)
					_emit_damage_result(dmg_res, events)
				elif ignite_perimeter:
					_set_status_at(grid, nc, ni, VoxelTypes.ElemStatus.BURNING, FIRE_DURATION, 1)


func _spread_fire(grid: VoxelGrid, cell: Vector3i, next_gen: int) -> void:
	var spread_count: int = 0
	for off: Vector3i in CARDINAL_OFFSETS:
		if spread_count >= 2:
			break
		var nc: Vector3i = cell + off
		if not grid.in_bounds(nc.x, nc.y, nc.z):
			continue
		var ni: int = grid.idx(nc.x, nc.y, nc.z)
		var mid: int = grid.materials[ni]
		if mid == 0:
			continue
		if grid.elem_status[ni] != VoxelTypes.ElemStatus.NONE:
			continue
		var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mid)
		if mat.kind == VoxelTypes.BrickKind.INDESTRUCTIBLE:
			continue
		if mat.flammable or next_gen <= 1:
			_set_status_at(grid, nc, ni, VoxelTypes.ElemStatus.BURNING, FIRE_DURATION, next_gen)
			spread_count += 1


func _set_status_at(
	grid: VoxelGrid,
	cell: Vector3i,
	flat_idx: int,
	status: int,
	duration: float,
	gen: int
) -> void:
	if flat_idx < 0 or flat_idx >= grid.elem_status.size():
		return
	grid.elem_status[flat_idx] = status
	grid.elem_timer[flat_idx] = duration
	_mark_chunk_dirty(grid, cell.x, cell.y, cell.z)

	if _status_slot_by_idx.has(flat_idx):
		var slot: int = int(_status_slot_by_idx[flat_idx])
		_status_gen[slot] = mini(_status_gen[slot], gen)
		if status == VoxelTypes.ElemStatus.BURNING:
			_status_tick_cd[slot] = minf(_status_tick_cd[slot], FIRE_TICK_INTERVAL)
	else:
		var slot: int = _status_indices.size()
		_status_indices.append(flat_idx)
		_status_gen.append(gen)
		_status_tick_cd.append(FIRE_TICK_INTERVAL)
		_status_slot_by_idx[flat_idx] = slot


func _clear_status_at(grid: VoxelGrid, flat_idx: int) -> void:
	if flat_idx >= 0 and flat_idx < grid.elem_status.size():
		grid.elem_status[flat_idx] = VoxelTypes.ElemStatus.NONE
		grid.elem_timer[flat_idx] = 0.0
		_mark_chunk_dirty_by_idx(grid, flat_idx)
	if _status_slot_by_idx.has(flat_idx):
		_remove_status_slot(int(_status_slot_by_idx[flat_idx]))


func _remove_status_slot(slot: int) -> void:
	var last: int = _status_indices.size() - 1
	var removed_idx: int = _status_indices[slot]
	_status_slot_by_idx.erase(removed_idx)
	if slot != last:
		var moved_idx: int = _status_indices[last]
		_status_indices[slot] = moved_idx
		_status_gen[slot] = _status_gen[last]
		_status_tick_cd[slot] = _status_tick_cd[last]
		_status_slot_by_idx[moved_idx] = slot
	_status_indices.resize(last)
	_status_gen.resize(last)
	_status_tick_cd.resize(last)


func _remove_regen_slot(slot: int) -> void:
	var last: int = _regen_indices.size() - 1
	var removed_idx: int = _regen_indices[slot]
	_regen_slot_by_idx.erase(removed_idx)
	if slot != last:
		var moved_idx: int = _regen_indices[last]
		_regen_indices[slot] = moved_idx
		_regen_timers[slot] = _regen_timers[last]
		_regen_slot_by_idx[moved_idx] = slot
	_regen_indices.resize(last)
	_regen_timers.resize(last)


func _emit_damage_result(res: Dictionary, events: Array[Dictionary]) -> void:
	if bool(res.get("broken", false)):
		events.append({
			"type": "brick_break",
			"cell": res["cell"],
			"pos": res["pos"],
			"mat_id": res["mat_id"],
			"color": res["color"],
			"kind": res["kind"],
			"combo": 1,
			"score_add": int(res.get("score", 100)),
		})
	elif bool(res.get("hit", false)):
		events.append({
			"type": "brick_hit",
			"cell": res["cell"],
			"pos": res["pos"],
			"mat_id": res["mat_id"],
			"hp_left": res["hp_left"],
		})


static func _element_to_status(element: int) -> int:
	match element:
		VoxelTypes.Element.FIRE:
			return VoxelTypes.ElemStatus.BURNING
		VoxelTypes.Element.FROST:
			return VoxelTypes.ElemStatus.FROZEN
		VoxelTypes.Element.LIGHTNING:
			return VoxelTypes.ElemStatus.SHOCKED
		_:
			return VoxelTypes.ElemStatus.NONE


static func _status_to_element(status: int) -> int:
	match status:
		VoxelTypes.ElemStatus.BURNING:
			return VoxelTypes.Element.FIRE
		VoxelTypes.ElemStatus.FROZEN:
			return VoxelTypes.Element.FROST
		VoxelTypes.ElemStatus.SHOCKED:
			return VoxelTypes.Element.LIGHTNING
		_:
			return VoxelTypes.Element.NONE


static func _idx_to_cell(grid: VoxelGrid, flat_idx: int) -> Vector3i:
	var w: int = grid.width
	var slice: int = w * grid.height
	var z: int = flat_idx / slice
	var rem: int = flat_idx - z * slice
	var y: int = rem / w
	var x: int = rem - y * w
	return Vector3i(x, y, z)


static func _mark_chunk_dirty(grid: VoxelGrid, x: int, y: int, z: int) -> void:
	if "dirty_chunks" in grid:
		var dc: PackedByteArray = grid.dirty_chunks
		var cx: int = x >> 4
		var cy: int = y >> 4
		var cz: int = z >> 4
		var cidx: int = cx + VoxelTypes.CHUNKS_X * (cy + VoxelTypes.CHUNKS_Y * cz)
		if cidx >= 0 and cidx < dc.size():
			dc[cidx] = 1


static func _mark_chunk_dirty_by_idx(grid: VoxelGrid, flat_idx: int) -> void:
	var c: Vector3i = _idx_to_cell(grid, flat_idx)
	_mark_chunk_dirty(grid, c.x, c.y, c.z)
