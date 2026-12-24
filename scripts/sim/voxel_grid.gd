class_name VoxelGrid
extends RefCounted

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const VoxelDestructionScript := preload("res://scripts/sim/voxel_destruction.gd")

const CARDINAL_DIRS: Array[Vector3i] = [
	Vector3i(1, 0, 0),
	Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0),
	Vector3i(0, -1, 0),
	Vector3i(0, 0, 1),
	Vector3i(0, 0, -1),
]

const CHUNK_SIZE: int = VoxelTypes.CHUNK_SIZE
const EXPLOSION_INITIAL_DELAY: float = BalanceConfigScript.EXPLOSION_INITIAL_DELAY
const EXPLOSION_CHAIN_DELAY: float = BalanceConfigScript.EXPLOSION_CHAIN_DELAY
const COLLAPSE_CHECK_INTERVAL: float = BalanceConfigScript.COLLAPSE_CHECK_INTERVAL
const MAX_CRATERS_PER_FRAME: int = BalanceConfigScript.MAX_CRATERS_PER_FRAME

const FLAG_DIRTY: int = VoxelTypes.FLAG_DIRTY
const FLAG_TERRAIN: int = VoxelTypes.FLAG_TERRAIN
const FLAG_ANCHOR: int = VoxelTypes.FLAG_ANCHOR
const FLAG_SHIELDED: int = VoxelTypes.FLAG_SHIELDED

# Flat SoA arrays (dynamically sized per PlotTier up to 96 x 48 x 128 @ 0.46875)
var materials: PackedByteArray = PackedByteArray()
var hp: PackedByteArray = PackedByteArray()
var soot: PackedByteArray = PackedByteArray()
var flags: PackedByteArray = PackedByteArray()
var elem_status: PackedByteArray = PackedByteArray()
var elem_timer: PackedFloat32Array = PackedFloat32Array()
var group_id: PackedByteArray = PackedByteArray()
var dirty_chunks: PackedByteArray = PackedByteArray()

var width: int = VoxelTypes.GRID_W
var height: int = VoxelTypes.GRID_H
var depth: int = VoxelTypes.GRID_D
var voxel_size: float = VoxelTypes.GRID_VOXEL_SIZE
var origin: Vector3 = VoxelTypes.GRID_ORIGIN

var chunks_x: int = VoxelTypes.CHUNKS_X
var chunks_y: int = VoxelTypes.CHUNKS_Y
var chunks_z: int = VoxelTypes.CHUNKS_Z
var total_chunks: int = VoxelTypes.TOTAL_CHUNKS

# Active Plot Tier bounds (dynamically expanded from Tier 0 -> Tier 3+)
var plot_tier: int = 2
var active_min_cell: Vector3i = Vector3i.ZERO
var active_max_cell: Vector3i = Vector3i(VoxelTypes.GRID_W - 1, VoxelTypes.GRID_H - 1, VoxelTypes.GRID_D - 1)
var court_min: Vector3 = VoxelTypes.COURT_MIN
var court_max: Vector3 = VoxelTypes.COURT_MAX
var forecourt_z: float = VoxelTypes.FORECOURT_Z
var player_min_x: float = VoxelTypes.PLAYER_MIN_X
var player_max_x: float = VoxelTypes.PLAYER_MAX_X
var player_min_z: float = VoxelTypes.PLAYER_MIN_Z
var player_max_z: float = VoxelTypes.PLAYER_MAX_Z
var last_blast_world: Vector3 = Vector3(0.0, 4.0, -20.0)

var solid_count: int = 0
var total_cores: int = 0
var remaining_cores: int = 0
var remaining_destructible: int = 0
var remaining_structure_voxels: int = 0
var building_voxels_initial: int = 0
var building_voxels_remaining: int = 0
var _destructible_voxels_initial: int = 0

var structural_integrity: float:
	get:
		return get_structural_integrity()

var _slice_stride: int = VoxelTypes.GRID_W * VoxelTypes.GRID_H
var _chunk_stride_z: int = VoxelTypes.CHUNKS_X * VoxelTypes.CHUNKS_Y
var _dirty_indices: PackedInt32Array = PackedInt32Array()
var _bulk_edit: bool = false
var _destruction: VoxelDestructionScript = null

# Core cluster tracking (each contiguous CORE cluster = 1 Core pip & 1 world centroid)
var _cell_to_cluster: Dictionary = {} # flat idx -> cluster_id (int)
var _cluster_cells: Dictionary = {} # cluster_id -> PackedInt32Array
var _cluster_centers: Dictionary = {} # cluster_id -> Vector3
var _next_cluster_id: int = 1
var _core_positions_cache: Array[Vector3] = []
var _cores_dirty: bool = false

# Active special-cell sets (O(1) lookup, zero full-grid scans)
var _turret_set: Dictionary = {} # flat idx -> true
var _turret_cache: PackedInt32Array = PackedInt32Array()
var _turrets_dirty: bool = false

var _regen_set: Dictionary = {} # flat idx -> true
var _regen_cache: PackedInt32Array = PackedInt32Array()
var _regens_dirty: bool = false

var _elem_active_set: Dictionary = {} # flat idx -> true
var _group_shield_gens: Dictionary = {} # gid -> count
var _group_lock_nodes: Dictionary = {} # gid -> count

# Called Shot target voxel (cleared automatically on reset/resize)
var _called_shot_active: bool = false
var _called_shot_cell: Vector3i = Vector3i(-1, -1, -1)
var _called_shot_label: String = ""

# Optional native Rust GDExtension hot kernel (lazy instantiated)
static var _shared_kernel: Object = null
static var _kernel_checked: bool = false


func _init() -> void:
	_destruction = VoxelDestructionScript.new()
	VoxelPalettes.ensure_initialized()
	setup(
		VoxelTypes.GRID_W,
		VoxelTypes.GRID_H,
		VoxelTypes.GRID_D,
		VoxelTypes.GRID_VOXEL_SIZE,
		VoxelTypes.GRID_ORIGIN
	)


func get_kernel() -> Object:
	if not _kernel_checked:
		_kernel_checked = true
		if ClassDB.class_exists(&"VoxelKernel"):
			_shared_kernel = ClassDB.instantiate(&"VoxelKernel")
			if _shared_kernel != null:
				VoxelPalettes.ensure_initialized()
				_shared_kernel.call(
					&"set_palette_luts",
					VoxelPalettes._mat_color,
					VoxelPalettes._mat_hp,
					VoxelPalettes._mat_style,
					VoxelPalettes._mat_emissive,
					VoxelPalettes._mat_kind,
					VoxelPalettes._mat_hardness
				)
				_sync_kernel_bounds()
	return _shared_kernel


func _sync_kernel_bounds() -> void:
	if _shared_kernel == null:
		return
	if _shared_kernel.has_method(&"set_grid_dims"):
		_shared_kernel.call(&"set_grid_dims", width, height, depth)
	if _shared_kernel.has_method(&"set_active_plot_bounds"):
		_shared_kernel.call(&"set_active_plot_bounds", active_min_cell, active_max_cell)
	if _shared_kernel.has_method(&"set_world_bounds"):
		_shared_kernel.call(
			&"set_world_bounds",
			voxel_size,
			origin,
			VoxelTypes.APRON_GROUND_Y,
			court_min,
			court_max
		)


func set_plot_tier(tier_idx: int) -> VoxelTypes.PlotTierSpec:
	var spec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(tier_idx)
	plot_tier = spec.tier
	court_min = spec.court_min
	court_max = spec.court_max
	forecourt_z = spec.forecourt_z
	player_min_x = spec.player_min_x
	player_max_x = spec.player_max_x
	player_min_z = spec.player_min_z
	player_max_z = spec.player_max_z
	setup(spec.grid_w, spec.grid_h, spec.grid_d, VoxelTypes.GRID_VOXEL_SIZE, spec.origin)
	return spec


func setup(
	w: int = VoxelTypes.GRID_W,
	h: int = VoxelTypes.GRID_H,
	d: int = VoxelTypes.GRID_D,
	v_size: float = VoxelTypes.GRID_VOXEL_SIZE,
	orig: Vector3 = VoxelTypes.GRID_ORIGIN
) -> void:
	VoxelPalettes.ensure_initialized()
	width = maxi(1, w)
	height = maxi(1, h)
	depth = maxi(1, d)
	_slice_stride = width * height
	voxel_size = maxf(0.05, v_size)
	origin = orig

	chunks_x = (width + CHUNK_SIZE - 1) / CHUNK_SIZE
	chunks_y = (height + CHUNK_SIZE - 1) / CHUNK_SIZE
	chunks_z = (depth + CHUNK_SIZE - 1) / CHUNK_SIZE
	_chunk_stride_z = chunks_x * chunks_y
	total_chunks = _chunk_stride_z * chunks_z
	active_min_cell = Vector3i.ZERO
	active_max_cell = Vector3i(width - 1, height - 1, depth - 1)

	var total: int = _slice_stride * depth
	materials.resize(total)
	hp.resize(total)
	soot.resize(total)
	flags.resize(total)
	elem_status.resize(total)
	elem_timer.resize(total)
	group_id.resize(total)
	dirty_chunks.resize(total_chunks)
	clear()
	_sync_kernel_bounds()


func clear() -> void:
	materials.fill(0)
	hp.fill(0)
	soot.fill(0)
	flags.fill(0)
	elem_status.fill(0)
	elem_timer.fill(0.0)
	group_id.fill(0)
	dirty_chunks.fill(0)

	solid_count = 0
	total_cores = 0
	remaining_cores = 0
	remaining_destructible = 0
	remaining_structure_voxels = 0
	building_voxels_initial = 0
	building_voxels_remaining = 0
	_destructible_voxels_initial = 0

	_dirty_indices.clear()
	_cell_to_cluster.clear()
	_cluster_cells.clear()
	_cluster_centers.clear()
	_next_cluster_id = 1
	_core_positions_cache.clear()
	_cores_dirty = false

	_turret_set.clear()
	_turret_cache.clear()
	_turrets_dirty = false

	_regen_set.clear()
	_regen_cache.clear()
	_regens_dirty = false

	_elem_active_set.clear()
	_group_shield_gens.clear()
	_group_lock_nodes.clear()
	clear_called_shot_target()

	if _destruction != null:
		_destruction.clear()


func begin_bulk_edit() -> void:
	_bulk_edit = true


func end_bulk_edit() -> void:
	_bulk_edit = false
	building_voxels_remaining = remaining_structure_voxels
	building_voxels_initial = remaining_structure_voxels
	_destructible_voxels_initial = remaining_destructible
	_rebuild_core_clusters()
	dirty_chunks.fill(1)


func get_structural_integrity() -> float:
	if building_voxels_initial > 0:
		return clampf(float(building_voxels_remaining) / float(building_voxels_initial), 0.0, 1.0)
	if _destructible_voxels_initial > 0:
		return clampf(float(remaining_destructible) / float(_destructible_voxels_initial), 0.0, 1.0)
	return 0.0


func in_bounds(x: int, y: int, z: int) -> bool:
	return x >= 0 and x < width and y >= 0 and y < height and z >= 0 and z < depth


func idx(x: int, y: int, z: int) -> int:
	return x + width * y + _slice_stride * z


func cell_to_world_center(cell: Vector3i) -> Vector3:
	return origin + Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5) * voxel_size


func world_to_cell(pos: Vector3) -> Vector3i:
	var inv_vs: float = 1.0 / voxel_size
	return Vector3i(
		int(floor((pos.x - origin.x) * inv_vs)),
		int(floor((pos.y - origin.y) * inv_vs)),
		int(floor((pos.z - origin.z) * inv_vs))
	)


func set_voxel(x: int, y: int, z: int, mat_id: int) -> void:
	set_voxel_ex(x, y, z, mat_id, 0, 0)


func set_voxel_ex(
	x: int,
	y: int,
	z: int,
	mat_id: int,
	extra_flags: int = 0,
	gid: int = 0
) -> void:
	if x < 0 or x >= width or y < 0 or y >= height or z < 0 or z >= depth:
		return
	var i: int = x + width * y + _slice_stride * z
	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var mat_hps: PackedByteArray = VoxelPalettes._mat_hp
	var mat_fbits: PackedByteArray = VoxelPalettes._mat_flags_bits
	var lut_len: int = mat_kinds.size()

	var write_id: int = 0
	var new_kind: int = VoxelTypes.BrickKind.EMPTY
	var new_hp: int = 0
	var new_flags: int = extra_flags & (~FLAG_DIRTY)
	if mat_id > 0 and mat_id < lut_len:
		new_kind = mat_kinds[mat_id]
		if new_kind != VoxelTypes.BrickKind.EMPTY:
			write_id = mat_id
			new_hp = clampi(mat_hps[mat_id], 1, 255)
			if (mat_fbits[mat_id] & VoxelPalettes.FLAG_BIT_TERRAIN) != 0:
				new_flags |= FLAG_TERRAIN
			if y == 0 or new_kind == VoxelTypes.BrickKind.INDESTRUCTIBLE:
				new_flags |= FLAG_ANCHOR

	var old_id: int = materials[i]
	var old_flags: int = flags[i] & (~FLAG_DIRTY)
	var old_gid: int = group_id[i]
	if old_id == write_id and old_flags == new_flags and old_gid == (gid & 255):
		return

	if old_id != 0:
		_untrack_removed_cell(i, old_id, old_gid, not _bulk_edit)

	materials[i] = write_id
	hp[i] = new_hp
	soot[i] = 0
	elem_status[i] = VoxelTypes.ElemStatus.NONE
	elem_timer[i] = 0.0
	_elem_active_set.erase(i)

	if write_id == 0:
		flags[i] = 0
		group_id[i] = 0
	else:
		flags[i] = new_flags
		var clamped_gid: int = clampi(gid, 0, 255)
		group_id[i] = clamped_gid
		_track_added_cell(i, x, y, z, write_id, new_kind, new_flags, clamped_gid, not _bulk_edit)

	if not _bulk_edit:
		_mark_dirty_with_neighbors_xyz(x, y, z, i)


func fill_box(x0: int, y0: int, z0: int, x1: int, y1: int, z1: int, mat_id: int) -> void:
	fill_box_grouped(x0, y0, z0, x1, y1, z1, mat_id, 0, false)


func mark_load_bearing_box(x0: int, y0: int, z0: int, x1: int, y1: int, z1: int) -> void:
	var lx0: int = clampi(mini(x0, x1), 0, width - 1); var lx1: int = clampi(maxi(x0, x1), 0, width - 1)
	var ly0: int = clampi(mini(y0, y1), 0, height - 1); var ly1: int = clampi(maxi(y0, y1), 0, height - 1)
	var lz0: int = clampi(mini(z0, z1), 0, depth - 1); var lz1: int = clampi(maxi(z0, z1), 0, depth - 1)
	for z: int in range(lz0, lz1 + 1):
		var zo: int = z * _slice_stride
		for y: int in range(ly0, ly1 + 1):
			var ro: int = zo + y * width
			for x: int in range(lx0, lx1 + 1):
				if materials[ro + x] != 0 and (flags[ro + x] & (FLAG_TERRAIN | FLAG_ANCHOR)) == 0:
					flags[ro + x] |= VoxelTypes.FLAG_LOAD_BEARING


func fill_box_grouped(
	x0: int,
	y0: int,
	z0: int,
	x1: int,
	y1: int,
	z1: int,
	mat_id: int,
	gid: int,
	shielded: bool = false
) -> void:
	var min_x: int = maxi(0, x0)
	var max_x: int = mini(width - 1, x1)
	var min_y: int = maxi(0, y0)
	var max_y: int = mini(height - 1, y1)
	var min_z: int = maxi(0, z0)
	var max_z: int = mini(depth - 1, z1)
	if min_x > max_x or min_y > max_y or min_z > max_z:
		return

	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var mat_hps: PackedByteArray = VoxelPalettes._mat_hp
	var mat_fbits: PackedByteArray = VoxelPalettes._mat_flags_bits
	var lut_len: int = mat_kinds.size()

	var write_id: int = 0
	var new_kind: int = VoxelTypes.BrickKind.EMPTY
	var new_hp: int = 0
	var base_flags: int = FLAG_SHIELDED if shielded else 0
	if mat_id > 0 and mat_id < lut_len:
		new_kind = mat_kinds[mat_id]
		if new_kind != VoxelTypes.BrickKind.EMPTY:
			write_id = mat_id
			new_hp = clampi(mat_hps[mat_id], 1, 255)
			if (mat_fbits[mat_id] & VoxelPalettes.FLAG_BIT_TERRAIN) != 0:
				base_flags |= FLAG_TERRAIN
			if new_kind == VoxelTypes.BrickKind.INDESTRUCTIBLE:
				base_flags |= FLAG_ANCHOR

	var clamped_gid: int = clampi(gid, 0, 255) if write_id != 0 else 0
	var track_dirty: bool = not _bulk_edit
	var w: int = width
	var slice: int = _slice_stride
	var is_new_solid: bool = write_id != 0
	var is_new_terrain: bool = (base_flags & FLAG_TERRAIN) != 0
	var is_new_destr: bool = is_new_solid and _is_kind_destructible(new_kind)
	var is_new_struct: bool = is_new_destr and not is_new_terrain

	for z: int in range(min_z, max_z + 1):
		var z_off: int = z * slice
		for y: int in range(min_y, max_y + 1):
			var row_off: int = z_off + y * w
			var row_flags: int = base_flags | (FLAG_ANCHOR if (y == 0 and is_new_solid) else 0)
			for x: int in range(min_x, max_x + 1):
				var i: int = row_off + x
				var old_id: int = materials[i]
				if old_id != 0:
					_untrack_removed_cell(i, old_id, group_id[i], track_dirty)

				materials[i] = write_id
				hp[i] = new_hp
				soot[i] = 0
				elem_status[i] = VoxelTypes.ElemStatus.NONE
				elem_timer[i] = 0.0
				flags[i] = row_flags if is_new_solid else 0
				group_id[i] = clamped_gid
				if not _elem_active_set.is_empty():
					_elem_active_set.erase(i)

				if is_new_solid:
					solid_count += 1
					if is_new_destr:
						remaining_destructible += 1
						if track_dirty:
							_destructible_voxels_initial = maxi(_destructible_voxels_initial, remaining_destructible)
					if is_new_struct:
						remaining_structure_voxels += 1
						building_voxels_remaining = remaining_structure_voxels
						if track_dirty:
							building_voxels_initial = maxi(building_voxels_initial, building_voxels_remaining)
					if new_kind == VoxelTypes.BrickKind.TURRET:
						_turret_set[i] = true
						_turrets_dirty = true
					elif new_kind == VoxelTypes.BrickKind.REGEN:
						_regen_set[i] = true
						_regens_dirty = true
					elif new_kind == VoxelTypes.BrickKind.SHIELD_GEN and clamped_gid > 0:
						_group_shield_gens[clamped_gid] = int(_group_shield_gens.get(clamped_gid, 0)) + 1
					elif new_kind == VoxelTypes.BrickKind.LOCK_NODE and clamped_gid > 0:
						_group_lock_nodes[clamped_gid] = int(_group_lock_nodes.get(clamped_gid, 0)) + 1
					elif new_kind == VoxelTypes.BrickKind.CORE and track_dirty:
						_register_single_core_cell(i, x, y, z)

				if track_dirty:
					_mark_dirty_with_neighbors_xyz(x, y, z, i)


func set_shielded(x: int, y: int, z: int, shielded: bool, gid: int = -1) -> void:
	if x < 0 or x >= width or y < 0 or y >= height or z < 0 or z >= depth:
		return
	var i: int = x + width * y + _slice_stride * z
	if materials[i] == 0:
		return
	if shielded:
		flags[i] |= FLAG_SHIELDED
	else:
		flags[i] &= ~FLAG_SHIELDED
	if gid >= 0:
		group_id[i] = clampi(gid, 0, 255)
	if not _bulk_edit:
		_mark_chunk_dirty_xyz(x, y, z)
		_mark_dirty_idx(i)


func set_elem_status(x: int, y: int, z: int, status: int, duration: float = 0.0) -> void:
	if x < 0 or x >= width or y < 0 or y >= height or z < 0 or z >= depth:
		return
	var i: int = x + width * y + _slice_stride * z
	if materials[i] == 0:
		return
	var clamped_status: int = clampi(status, 0, 7)
	elem_status[i] = clamped_status
	elem_timer[i] = maxf(0.0, duration)
	if clamped_status == VoxelTypes.ElemStatus.NONE:
		_elem_active_set.erase(i)
	else:
		_elem_active_set[i] = true
	if not _bulk_edit:
		_mark_chunk_dirty_xyz(x, y, z)
		_mark_dirty_idx(i)


func set_soot(x: int, y: int, z: int, soot_level: int) -> void:
	if x < 0 or x >= width or y < 0 or y >= height or z < 0 or z >= depth:
		return
	var i: int = x + width * y + _slice_stride * z
	if materials[i] == 0:
		return
	var clamped: int = clampi(soot_level, 0, 3)
	if soot[i] != clamped:
		soot[i] = clamped
		if not _bulk_edit:
			_mark_chunk_dirty_xyz(x, y, z)
			_mark_dirty_idx(i)


func get_mat(x: int, y: int, z: int) -> int:
	return materials[x + width * y + _slice_stride * z] if in_bounds(x, y, z) else 0


func get_hp(x: int, y: int, z: int) -> int:
	return hp[x + width * y + _slice_stride * z] if in_bounds(x, y, z) else 0


func get_max_hp(x: int, y: int, z: int) -> int:
	if not in_bounds(x, y, z):
		return 0
	var mat_id: int = materials[x + width * y + _slice_stride * z]
	return VoxelPalettes._mat_hp[mat_id] if mat_id != 0 else 0


func get_soot(x: int, y: int, z: int) -> int:
	return soot[x + width * y + _slice_stride * z] if in_bounds(x, y, z) else 0


func get_flags(x: int, y: int, z: int) -> int:
	return flags[x + width * y + _slice_stride * z] if in_bounds(x, y, z) else 0


func get_elem_status(x: int, y: int, z: int) -> int:
	return elem_status[x + width * y + _slice_stride * z] if in_bounds(x, y, z) else 0


func get_elem_timer(x: int, y: int, z: int) -> float:
	return elem_timer[x + width * y + _slice_stride * z] if in_bounds(x, y, z) else 0.0


func get_group_id(x: int, y: int, z: int) -> int:
	return group_id[x + width * y + _slice_stride * z] if in_bounds(x, y, z) else 0


func is_solid(x: int, y: int, z: int) -> bool:
	return materials[x + width * y + _slice_stride * z] != 0 if in_bounds(x, y, z) else false


func is_terrain_cell(x: int, y: int, z: int) -> bool:
	return (flags[x + width * y + _slice_stride * z] & FLAG_TERRAIN) != 0 if in_bounds(x, y, z) else false


func is_exposed(x: int, y: int, z: int) -> bool:
	if x < 0 or x >= width or y < 0 or y >= height or z < 0 or z >= depth:
		return false
	var i: int = x + width * y + _slice_stride * z
	if materials[i] == 0:
		return false
	if x == 0 or materials[i - 1] == 0:
		return true
	if x + 1 == width or materials[i + 1] == 0:
		return true
	if y == 0 or materials[i - width] == 0:
		return true
	if y + 1 == height or materials[i + width] == 0:
		return true
	if z == 0 or materials[i - _slice_stride] == 0:
		return true
	if z + 1 == depth or materials[i + _slice_stride] == 0:
		return true
	return false


# O(H) top-down column ground height query for PlayerController & drop-shadows.
# Outside the Z grid footprint (batter's apron, Z > -3.0), returns APRON_GROUND_Y cleanly.
func sample_ground_y(wx: float, wz: float, max_y: float = 20.0) -> float:
	var inv_vs: float = 1.0 / voxel_size
	var gx: int = int(floor((wx - origin.x) * inv_vs))
	var gz: int = int(floor((wz - origin.z) * inv_vs))
	if gz >= depth:
		return VoxelTypes.APRON_GROUND_Y
	if gx < 0 or gx >= width or gz < 0:
		return origin.y + voxel_size

	var top_cell_y: int = mini(height - 1, int(floor((max_y - origin.y) * inv_vs)))
	var z_off: int = gz * _slice_stride + gx
	var mats: PackedByteArray = materials
	var w: int = width
	for cy: int in range(top_cell_y, -1, -1):
		if mats[z_off + cy * w] != 0:
			return origin.y + float(cy + 1) * voxel_size
	return origin.y + voxel_size


func get_active_element_cells() -> PackedInt32Array:
	return _dict_keys_to_packed(_elem_active_set)


func get_turret_cells() -> PackedInt32Array:
	if _turrets_dirty:
		_turret_cache = _dict_keys_to_packed(_turret_set)
		_turrets_dirty = false
	return _turret_cache


func get_regen_cells() -> PackedInt32Array:
	if _regens_dirty:
		_regen_cache = _dict_keys_to_packed(_regen_set)
		_regens_dirty = false
	return _regen_cache


static func _dict_keys_to_packed(src: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	if src.is_empty():
		return out
	out.resize(src.size())
	var k: int = 0
	for ci: int in src.keys():
		out[k] = ci
		k += 1
	return out


func get_core_world_positions() -> Array[Vector3]:
	if _cores_dirty:
		_core_positions_cache.resize(_cluster_centers.size())
		var k: int = 0
		for pos: Vector3 in _cluster_centers.values():
			_core_positions_cache[k] = pos
			k += 1
		_cores_dirty = false
	return _core_positions_cache


func unlock_group_shields(gid: int) -> PackedInt32Array:
	var unlocked := PackedInt32Array()
	if gid <= 0:
		return unlocked
	var total: int = _slice_stride * depth
	var w: int = width
	var slice: int = _slice_stride
	for i: int in range(total):
		if materials[i] != 0 and group_id[i] == gid and (flags[i] & FLAG_SHIELDED) != 0:
			flags[i] &= ~FLAG_SHIELDED
			unlocked.append(i)
			var z: int = i / slice
			var rem: int = i - z * slice
			var y: int = rem / w
			var x: int = rem - y * w
			_mark_chunk_dirty_xyz(x, y, z)
	return unlocked


func unlock_vault_group(gid: int) -> PackedInt32Array:
	var opened := PackedInt32Array()
	if gid <= 0:
		return opened
	var total: int = _slice_stride * depth
	var w: int = width
	var slice: int = _slice_stride
	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	for i: int in range(total):
		var m: int = materials[i]
		if m != 0 and group_id[i] == gid and mat_kinds[m] == VoxelTypes.BrickKind.VAULT_GATE:
			var z: int = i / slice
			var rem: int = i - z * slice
			var y: int = rem / w
			var x: int = rem - y * w
			_remove_cell_fast(i, x, y, z, m, gid)
			opened.append(i)
			_destruction.queue_support_neighbors(self, x, y, z, i)
	if not opened.is_empty():
		_destruction.mark_collapse_pending()
	return opened


# --- Destruction Pipeline Delegations (VoxelDestruction) ---
func has_pending_explosions() -> bool: return _destruction.has_pending_explosions()
func has_queued_craters() -> bool: return _destruction.has_queued_craters()
func damage_cell(cell: Vector3i, dmg: int, force_break: bool = false) -> Dictionary: return _destruction.damage_cell(self, cell, dmg, force_break, EXPLOSION_INITIAL_DELAY, VoxelTypes.Element.NONE)
func apply_ball_impact(cell: Vector3i, world_pos: Vector3, dmg: int, force_break: bool = false, element: int = VoxelTypes.Element.NONE, overcharged: bool = false, hit_normal: Vector3 = Vector3.ZERO, ball_vel: Vector3 = Vector3.ZERO, crater_radius_override: float = -1.0, crater_power_override: float = -1.0, crater_radius_bonus: float = 0.0) -> Dictionary: return _destruction.apply_ball_impact(self, cell, world_pos, dmg, force_break, element, overcharged, hit_normal, ball_vel, crater_radius_override, crater_power_override, crater_radius_bonus)
func queue_crater(center_world: Vector3, radius_voxels: float, power: float, element: int = VoxelTypes.Element.NONE, seed: int = 0) -> void: _destruction.queue_crater(self, center_world, radius_voxels, power, element, seed)
func flush_craters(max_per_frame: int = MAX_CRATERS_PER_FRAME) -> Array[Dictionary]: return _destruction.flush_craters(self, max_per_frame)
func carve_crater(center_world: Vector3, radius_voxels: float, power: float, element: int = VoxelTypes.Element.NONE, seed: int = 0, hit_normal: Vector3 = Vector3.ZERO, ball_vel: Vector3 = Vector3.ZERO, crater_radius_bonus: float = 0.0) -> Dictionary: return _destruction.carve_crater(self, center_world, radius_voxels, power, element, seed, hit_normal, ball_vel, crater_radius_bonus)
func tick_explosions(dt: float) -> Array[Dictionary]: return _destruction.tick_explosions(self, dt)
func step_structural_collapse(dt: float) -> Array[Dictionary]: return _destruction.step_structural_collapse(self, dt)
func crumble_all_remaining() -> Array[Dictionary]: return _destruction.crumble_all_remaining(self)
func apply_poison_splash(cx: int, cy: int, cz: int, radius: float, dps: float, duration: float) -> int: return _destruction.apply_poison_splash(self, cx, cy, cz, radius, dps, duration)
func step_poison_corrosion(dt: float) -> Array[Dictionary]: return _destruction.step_poison_corrosion(self, dt)
func is_cell_poisoned(cx: int, cy: int, cz: int) -> bool: return _destruction.is_cell_poisoned(self, cx, cy, cz)
func get_active_poison_count() -> int: return _destruction.get_active_poison_count()


# --- Demolition Contracts: Called Shot Target ---

func set_called_shot_target(cell: Vector3i, label: String = "Target") -> void:
	if not in_bounds(cell.x, cell.y, cell.z):
		clear_called_shot_target()
		return
	var mat_id: int = materials[idx(cell.x, cell.y, cell.z)]
	if mat_id == 0 or VoxelPalettes._mat_kind[mat_id] == VoxelTypes.BrickKind.INDESTRUCTIBLE:
		clear_called_shot_target()
		return
	_called_shot_active = true
	_called_shot_cell = cell
	_called_shot_label = label


func get_called_shot_target() -> Dictionary:
	if not _called_shot_active:
		return {"active": false, "cell": Vector3i(-1, -1, -1), "world_pos": Vector3.ZERO, "label": ""}
	return {
		"active": true,
		"cell": _called_shot_cell,
		"world_pos": cell_to_world_center(_called_shot_cell),
		"label": _called_shot_label,
	}


func is_called_shot_target_intact() -> bool:
	return _called_shot_active and is_solid(_called_shot_cell.x, _called_shot_cell.y, _called_shot_cell.z)


func clear_called_shot_target() -> void:
	_called_shot_active = false
	_called_shot_cell = Vector3i(-1, -1, -1)
	_called_shot_label = ""


# --- Dirty Tracking & Queries ---

func consume_dirty_chunks() -> PackedInt32Array:
	var out := PackedInt32Array()
	for ci: int in range(total_chunks):
		if dirty_chunks[ci] != 0:
			dirty_chunks[ci] = 0
			out.append(ci)
	return out


func consume_dirty_cells() -> Array[Vector3i]:
	var count: int = _dirty_indices.size()
	var result: Array[Vector3i] = []
	if count == 0:
		return result
	result.resize(count)
	var w: int = width
	var slice: int = _slice_stride
	var clear_mask: int = ~FLAG_DIRTY
	for k: int in range(count):
		var ci: int = _dirty_indices[k]
		flags[ci] &= clear_mask
		var z: int = ci / slice
		var rem: int = ci - z * slice
		var y: int = rem / w
		var x: int = rem - y * w
		result[k] = Vector3i(x, y, z)
	_dirty_indices.clear()
	return result


func get_all_exposed_cells() -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	if solid_count <= 0:
		return result
	var w: int = width
	var h: int = height
	var d: int = depth
	var w_last: int = w - 1
	var h_last: int = h - 1
	var d_last: int = d - 1
	var slice: int = _slice_stride
	var mats: PackedByteArray = materials

	var i: int = 0
	for z: int in range(d):
		var z_edge: bool = (z == 0 or z == d_last)
		for y: int in range(h):
			var zy_edge: bool = z_edge or (y == 0 or y == h_last)
			for x: int in range(w):
				if mats[i] != 0:
					if (
						zy_edge
						or x == 0
						or x == w_last
						or mats[i - 1] == 0
						or mats[i + 1] == 0
						or mats[i - w] == 0
						or mats[i + w] == 0
						or mats[i - slice] == 0
						or mats[i + slice] == 0
					):
						result.append(Vector3i(x, y, z))
				i += 1
	return result


# --- Internal Helpers (shared with VoxelDestruction) ---

func _set_cell_hp_dirty(i: int, cx: int, cy: int, cz: int, next_hp: int) -> void:
	hp[i] = next_hp
	_mark_chunk_dirty_xyz(cx, cy, cz)
	_mark_dirty_idx(i)


func _mark_dirty_chunks(d_chunks: PackedInt32Array) -> void:
	for ci: int in d_chunks:
		if ci >= 0 and ci < total_chunks:
			dirty_chunks[ci] = 1


func _finalize_destroyed_cell(cell_i: int, mat_id: int, gid: int) -> void:
	_untrack_removed_cell(cell_i, mat_id, gid, true)
	flags[cell_i] = 0
	group_id[cell_i] = 0
	elem_status[cell_i] = VoxelTypes.ElemStatus.NONE
	elem_timer[cell_i] = 0.0
	_elem_active_set.erase(cell_i)


func _finalize_crumble_clear() -> void:
	remaining_cores = 0
	remaining_structure_voxels = 0
	building_voxels_remaining = 0
	_cell_to_cluster.clear()
	_cluster_cells.clear()
	_cluster_centers.clear()
	_core_positions_cache.clear()
	_cores_dirty = false
	dirty_chunks.fill(1)


func _remove_cell_fast(i: int, x: int, y: int, z: int, mat_id: int, gid: int) -> void:
	_untrack_removed_cell(i, mat_id, gid, true)
	materials[i] = 0
	hp[i] = 0
	soot[i] = 0
	flags[i] = 0
	elem_status[i] = VoxelTypes.ElemStatus.NONE
	elem_timer[i] = 0.0
	group_id[i] = 0
	_elem_active_set.erase(i)
	_mark_dirty_with_neighbors_xyz(x, y, z, i)


func _track_added_cell(i: int, x: int, y: int, z: int, _mat_id: int, kind: int, cell_flags: int, gid: int, update_clusters: bool) -> void:
	solid_count += 1
	if _is_kind_destructible(kind):
		remaining_destructible += 1
		if not _bulk_edit:
			_destructible_voxels_initial = maxi(_destructible_voxels_initial, remaining_destructible)
		if (cell_flags & FLAG_TERRAIN) == 0:
			remaining_structure_voxels += 1
			building_voxels_remaining = remaining_structure_voxels
			if not _bulk_edit:
				building_voxels_initial = maxi(building_voxels_initial, building_voxels_remaining)
	if kind == VoxelTypes.BrickKind.TURRET:
		_turret_set[i] = true
		_turrets_dirty = true
	elif kind == VoxelTypes.BrickKind.REGEN:
		_regen_set[i] = true
		_regens_dirty = true
	elif kind == VoxelTypes.BrickKind.SHIELD_GEN and gid > 0:
		_group_shield_gens[gid] = int(_group_shield_gens.get(gid, 0)) + 1
	elif kind == VoxelTypes.BrickKind.LOCK_NODE and gid > 0:
		_group_lock_nodes[gid] = int(_group_lock_nodes.get(gid, 0)) + 1
	elif kind == VoxelTypes.BrickKind.CORE and update_clusters:
		_register_single_core_cell(i, x, y, z)


func _untrack_removed_cell(i: int, old_id: int, old_gid: int, update_clusters: bool) -> void:
	solid_count = maxi(0, solid_count - 1)
	var old_kind: int = VoxelPalettes._mat_kind[old_id] if old_id < VoxelPalettes._mat_kind.size() else VoxelTypes.BrickKind.EMPTY
	if _is_kind_destructible(old_kind):
		remaining_destructible = maxi(0, remaining_destructible - 1)
		if (flags[i] & FLAG_TERRAIN) == 0:
			remaining_structure_voxels = maxi(0, remaining_structure_voxels - 1)
			building_voxels_remaining = remaining_structure_voxels
	if old_kind == VoxelTypes.BrickKind.TURRET:
		_turret_set.erase(i)
		_turrets_dirty = true
	elif old_kind == VoxelTypes.BrickKind.REGEN:
		_regen_set.erase(i)
		_regens_dirty = true
	elif old_kind == VoxelTypes.BrickKind.SHIELD_GEN and old_gid > 0:
		_group_shield_gens[old_gid] = maxi(0, int(_group_shield_gens.get(old_gid, 0)) - 1)
	elif old_kind == VoxelTypes.BrickKind.LOCK_NODE and old_gid > 0:
		_group_lock_nodes[old_gid] = maxi(0, int(_group_lock_nodes.get(old_gid, 0)) - 1)
	elif old_kind == VoxelTypes.BrickKind.CORE and update_clusters:
		_unregister_core_cell(i)


static func _is_kind_destructible(kind: int) -> bool:
	return kind != VoxelTypes.BrickKind.EMPTY and kind != VoxelTypes.BrickKind.INDESTRUCTIBLE and kind != VoxelTypes.BrickKind.BUMPER and kind != VoxelTypes.BrickKind.VAULT_GATE


func _register_single_core_cell(i: int, x: int, y: int, z: int) -> void:
	# Join an adjacent cluster if any 6-neighbor is already a CORE cell.
	var found_cid: int = -1
	var w: int = width
	var slice: int = _slice_stride
	var nbs: Array[int] = []
	if x > 0: nbs.append(i - 1)
	if x + 1 < w: nbs.append(i + 1)
	if y > 0: nbs.append(i - w)
	if y + 1 < height: nbs.append(i + w)
	if z > 0: nbs.append(i - slice)
	if z + 1 < depth: nbs.append(i + slice)
	for nb: int in nbs:
		if _cell_to_cluster.has(nb):
			found_cid = int(_cell_to_cluster[nb])
			break

	var wpos := Vector3(
		origin.x + (float(x) + 0.5) * voxel_size,
		origin.y + (float(y) + 0.5) * voxel_size,
		origin.z + (float(z) + 0.5) * voxel_size
	)
	if found_cid >= 0:
		var arr: PackedInt32Array = _cluster_cells[found_cid]
		var prev_n: int = arr.size()
		arr.append(i)
		_cluster_cells[found_cid] = arr
		_cell_to_cluster[i] = found_cid
		var prev_c: Vector3 = _cluster_centers[found_cid]
		_cluster_centers[found_cid] = (prev_c * float(prev_n) + wpos) / float(prev_n + 1)
	else:
		var cid: int = _next_cluster_id
		_next_cluster_id += 1
		var arr := PackedInt32Array()
		arr.append(i)
		_cluster_cells[cid] = arr
		_cell_to_cluster[i] = cid
		_cluster_centers[cid] = wpos
		total_cores += 1
		remaining_cores += 1
	_cores_dirty = true


func _unregister_core_cell(i: int) -> bool:
	if not _cell_to_cluster.has(i):
		return false
	var cid: int = int(_cell_to_cluster[i])
	_cell_to_cluster.erase(i)
	if not _cluster_cells.has(cid):
		return false
	var arr: PackedInt32Array = _cluster_cells[cid]
	var next_arr := PackedInt32Array()
	for ci: int in arr:
		if ci != i:
			next_arr.append(ci)
	var destroyed: bool = next_arr.is_empty()
	if destroyed:
		_cluster_cells.erase(cid)
		_cluster_centers.erase(cid)
		remaining_cores = maxi(0, remaining_cores - 1)
	else:
		_cluster_cells[cid] = next_arr
	_cores_dirty = true
	return destroyed


func _rebuild_core_clusters() -> void:
	_cell_to_cluster.clear()
	_cluster_cells.clear()
	_cluster_centers.clear()
	_next_cluster_id = 1
	total_cores = 0
	remaining_cores = 0

	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var w: int = width
	var h: int = height
	var d: int = depth
	var slice: int = _slice_stride
	var total: int = slice * d
	var vs: float = voxel_size
	var ox: float = origin.x
	var oy: float = origin.y
	var oz: float = origin.z

	var queue: Array[int] = []
	for i: int in range(total):
		var m: int = materials[i]
		if m == 0 or mat_kinds[m] != VoxelTypes.BrickKind.CORE or _cell_to_cluster.has(i):
			continue
		var cid: int = _next_cluster_id
		_next_cluster_id += 1
		var comp := PackedInt32Array()
		var sum_pos := Vector3.ZERO
		queue.clear()
		queue.append(i)
		_cell_to_cluster[i] = cid
		var head: int = 0
		while head < queue.size():
			var curr: int = queue[head]
			head += 1
			comp.append(curr)
			var cz: int = curr / slice
			var rem: int = curr - cz * slice
			var cy: int = rem / w
			var cx: int = rem - cy * w
			sum_pos += Vector3(ox + (float(cx) + 0.5) * vs, oy + (float(cy) + 0.5) * vs, oz + (float(cz) + 0.5) * vs)

			for d_vec: Vector3i in CARDINAL_DIRS:
				var nx: int = cx + d_vec.x
				var ny: int = cy + d_vec.y
				var nz: int = cz + d_vec.z
				if nx >= 0 and nx < w and ny >= 0 and ny < h and nz >= 0 and nz < d:
					var nb: int = nx + w * ny + slice * nz
					if materials[nb] != 0 and mat_kinds[materials[nb]] == VoxelTypes.BrickKind.CORE and not _cell_to_cluster.has(nb):
						_cell_to_cluster[nb] = cid
						queue.append(nb)

		_cluster_cells[cid] = comp
		_cluster_centers[cid] = sum_pos / float(comp.size())
		total_cores += 1
		remaining_cores += 1

	_cores_dirty = true


func _mark_dirty_idx(i: int) -> void:
	if (flags[i] & FLAG_DIRTY) == 0:
		flags[i] |= FLAG_DIRTY
		_dirty_indices.append(i)


func _mark_chunk_dirty_xyz(x: int, y: int, z: int) -> void:
	var cx: int = x >> 4
	var cy: int = y >> 4
	var cz: int = z >> 4
	var ci: int = cx + chunks_x * cy + _chunk_stride_z * cz
	if ci >= 0 and ci < total_chunks:
		dirty_chunks[ci] = 1
	var lx: int = x & 15
	var ly: int = y & 15
	var lz: int = z & 15
	if lx == 0 and cx > 0:
		dirty_chunks[(cx - 1) + chunks_x * cy + _chunk_stride_z * cz] = 1
	elif lx == 15 and cx + 1 < chunks_x:
		dirty_chunks[(cx + 1) + chunks_x * cy + _chunk_stride_z * cz] = 1
	if ly == 0 and cy > 0:
		dirty_chunks[cx + chunks_x * (cy - 1) + _chunk_stride_z * cz] = 1
	elif ly == 15 and cy + 1 < chunks_y:
		dirty_chunks[cx + chunks_x * (cy + 1) + _chunk_stride_z * cz] = 1
	if lz == 0 and cz > 0:
		dirty_chunks[cx + chunks_x * cy + _chunk_stride_z * (cz - 1)] = 1
	elif lz == 15 and cz + 1 < chunks_z:
		dirty_chunks[cx + chunks_x * cy + _chunk_stride_z * (cz + 1)] = 1


func _mark_dirty_with_neighbors_xyz(x: int, y: int, z: int, i: int) -> void:
	_mark_chunk_dirty_xyz(x, y, z)
	_mark_dirty_idx(i)
	if x > 0:
		_mark_dirty_idx(i - 1)
	if x + 1 < width:
		_mark_dirty_idx(i + 1)
	if y > 0:
		_mark_dirty_idx(i - width)
	if y + 1 < height:
		_mark_dirty_idx(i + width)
	if z > 0:
		_mark_dirty_idx(i - _slice_stride)
	if z + 1 < depth:
		_mark_dirty_idx(i + _slice_stride)
