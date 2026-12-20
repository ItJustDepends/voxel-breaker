class_name VoxelMultiMeshView
extends Node3D

const MAX_INSTANCES: int = 16384
const MICRO_GROOVE: float = 0.02

var _mm_inst: MultiMeshInstance3D
var _mm: MultiMesh
var _box_mesh: BoxMesh
var _shader_mat: ShaderMaterial

# Flat index tables (zero Dictionary hashing / Vector3i Variant boxing)
var _cell_to_slot: PackedInt32Array = PackedInt32Array()
var _slot_to_idx: PackedInt32Array = PackedInt32Array()
var _slot_pos: PackedVector3Array = PackedVector3Array()
var _slot_color: PackedColorArray = PackedColorArray()
var _slot_custom: PackedColorArray = PackedColorArray()
var _grid_total: int = 0
var _active_count: int = 0

# Compact active hit-flash list (O(1) lookup, zero per-frame allocations)
var _cell_flash_slot: PackedInt32Array = PackedInt32Array()
var _flash_grid_idx: PackedInt32Array = PackedInt32Array()
var _flash_vals: PackedFloat32Array = PackedFloat32Array()
var _flash_count: int = 0

var _voxel_size: float = VoxelTypes.GRID_VOXEL_SIZE
var _warmup_frames_left: int = 0
var _initialized: bool = false


func _ready() -> void:
	_ensure_initialized()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true

	_box_mesh = BoxMesh.new()
	var vis_size: float = maxf(0.1, _voxel_size - MICRO_GROOVE)
	_box_mesh.size = Vector3.ONE * vis_size

	var shader_res: Resource = load("res://shaders/voxel_brick.gdshader")
	if shader_res is Shader:
		_shader_mat = ShaderMaterial.new()
		_shader_mat.shader = shader_res as Shader
		_shader_mat.set_shader_parameter("half_extent", vis_size * 0.5)
		_box_mesh.material = _shader_mat
	else:
		var fallback := StandardMaterial3D.new()
		fallback.vertex_color_use_as_albedo = true
		fallback.roughness = 0.35
		_box_mesh.material = fallback

	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.use_custom_data = true
	_mm.mesh = _box_mesh
	_mm.instance_count = MAX_INSTANCES
	_mm.visible_instance_count = 0

	_mm_inst = MultiMeshInstance3D.new()
	_mm_inst.name = "VoxelMultiMesh"
	_mm_inst.multimesh = _mm
	_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_mm_inst.custom_aabb = AABB(Vector3(-14.0, -2.0, -38.0), Vector3(28.0, 22.0, 46.0))
	add_child(_mm_inst)

	_slot_to_idx.resize(MAX_INSTANCES)
	_slot_pos.resize(MAX_INSTANCES)
	_slot_color.resize(MAX_INSTANCES)
	_slot_custom.resize(MAX_INSTANCES)

	_flash_grid_idx.resize(256)
	_flash_vals.resize(256)

	_ensure_grid_tables(VoxelTypes.GRID_W * VoxelTypes.GRID_H * VoxelTypes.GRID_D)


func _ensure_grid_tables(total: int) -> void:
	if _grid_total == total:
		return
	_grid_total = total
	_cell_to_slot.resize(total)
	_cell_to_slot.fill(-1)
	_cell_flash_slot.resize(total)
	_cell_flash_slot.fill(-1)
	_flash_count = 0
	_active_count = 0


func rebuild_from_grid(grid: VoxelGrid) -> void:
	_ensure_initialized()
	if grid == null:
		return

	var gw: int = grid.width
	var gh: int = grid.height
	var gd: int = grid.depth
	var total: int = gw * gh * gd
	_ensure_grid_tables(total)

	# Reset only active entries instead of full fill when fewer slots were occupied
	if _active_count > 0:
		for s: int in range(_active_count):
			_cell_to_slot[_slot_to_idx[s]] = -1
	if _flash_count > 0:
		for f: int in range(_flash_count):
			_cell_flash_slot[_flash_grid_idx[f]] = -1
	_active_count = 0
	_flash_count = 0
	_warmup_frames_left = 0

	var vs: float = grid.voxel_size
	if not is_equal_approx(_voxel_size, vs):
		_voxel_size = vs
		var vis_size: float = maxf(0.1, _voxel_size - MICRO_GROOVE)
		_box_mesh.size = Vector3.ONE * vis_size
		if _shader_mat != null:
			_shader_mat.set_shader_parameter("half_extent", vis_size * 0.5)

	# Clear any queued dirty cells because we are performing a full surface-culled build.
	var _discard: Array[Vector3i] = grid.consume_dirty_cells()

	var mats: PackedByteArray = grid.materials
	var hps: PackedByteArray = grid.hp
	var orig: Vector3 = grid.origin
	var half_vs: float = vs * 0.5
	var stride_z: int = gw * gh
	var wm1: int = gw - 1
	var hm1: int = gh - 1
	var dm1: int = gd - 1

	var mm: MultiMesh = _mm
	var slot: int = 0
	var g_idx: int = 0

	for cz: int in range(gd):
		var z_edge: bool = (cz == 0 or cz == dm1)
		var wz: float = orig.z + float(cz) * vs + half_vs
		for cy: int in range(gh):
			var yz_edge: bool = z_edge or (cy == 0 or cy == hm1)
			var wy: float = orig.y + float(cy) * vs + half_vs
			for cx: int in range(gw):
				var mat_id: int = mats[g_idx]
				if mat_id == 0:
					g_idx += 1
					continue

				# Inline 6-neighbor surface exposure test (zero function calls)
				if not (
					yz_edge
					or cx == 0
					or cx == wm1
					or mats[g_idx + 1] == 0
					or mats[g_idx - 1] == 0
					or mats[g_idx + gw] == 0
					or mats[g_idx - gw] == 0
					or mats[g_idx + stride_z] == 0
					or mats[g_idx - stride_z] == 0
				):
					g_idx += 1
					continue

				if slot >= MAX_INSTANCES:
					break

				var mat_def: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
				var base_col: Color = mat_def.color
				var emissive: float = mat_def.emissive
				var kind: int = mat_def.kind
				var max_hp: int = maxi(1, mat_def.hp)

				# Subtle per-voxel tone variation (preserve full brilliance on Cores, tight sheen on Armored)
				var jitter: float = 1.0
				if kind != VoxelTypes.BrickKind.CORE:
					var h: int = (cx * 73856093) ^ (cy * 19349663) ^ (cz * 83492791)
					var amp: float = 0.04 if kind == VoxelTypes.BrickKind.ARMORED else 0.08
					jitter = 1.0 + (float(h & 31) / 31.0 - 0.5) * amp
				var tinted := Color(
					clampf(base_col.r * jitter, 0.0, 1.0),
					clampf(base_col.g * jitter, 0.0, 1.0),
					clampf(base_col.b * jitter, 0.0, 1.0),
					1.0
				)

				var damage_ratio: float = clampf(1.0 - float(hps[g_idx]) / float(max_hp), 0.0, 1.0)
				var style_tag: float = float(maxi(0, kind - 1))
				var custom := Color(emissive, damage_ratio, 0.0, style_tag)
				var center := Vector3(orig.x + float(cx) * vs + half_vs, wy, wz)

				_cell_to_slot[g_idx] = slot
				_slot_to_idx[slot] = g_idx
				_slot_pos[slot] = center
				_slot_color[slot] = tinted
				_slot_custom[slot] = custom

				mm.set_instance_transform(slot, Transform3D(Basis.IDENTITY, center))
				mm.set_instance_color(slot, tinted)
				mm.set_instance_custom_data(slot, custom)

				slot += 1
				g_idx += 1

	_active_count = slot
	mm.visible_instance_count = _active_count


func sync_dirty_cells(grid: VoxelGrid) -> void:
	_ensure_initialized()
	if grid == null:
		return

	var dirty: Array[Vector3i] = grid.consume_dirty_cells()
	if dirty.is_empty():
		return

	if _warmup_frames_left > 0:
		_warmup_frames_left = 0

	var gw: int = grid.width
	var gh: int = grid.height
	var gd: int = grid.depth
	_ensure_grid_tables(gw * gh * gd)

	# O(1) fast path when the entire grid was cleared (e.g. stage clear crumble_all_remaining)
	if grid.solid_count == 0:
		if _active_count > 0:
			for s: int in range(_active_count):
				_cell_to_slot[_slot_to_idx[s]] = -1
			_active_count = 0
		if _flash_count > 0:
			for f: int in range(_flash_count):
				_cell_flash_slot[_flash_grid_idx[f]] = -1
			_flash_count = 0
		_mm.visible_instance_count = 0
		return

	var mats: PackedByteArray = grid.materials
	var stride_z: int = gw * gh
	var wm1: int = gw - 1
	var hm1: int = gh - 1
	var dm1: int = gd - 1

	for cell: Vector3i in dirty:
		var cx: int = cell.x
		var cy: int = cell.y
		var cz: int = cell.z
		if cx < 0 or cx >= gw or cy < 0 or cy >= gh or cz < 0 or cz >= gd:
			continue

		var g_idx: int = cx + gw * (cy + gh * cz)
		var mat_id: int = mats[g_idx]
		var visible_now: bool = false
		if mat_id != 0:
			visible_now = (
				cx == 0 or cx == wm1
				or cy == 0 or cy == hm1
				or cz == 0 or cz == dm1
				or mats[g_idx + 1] == 0
				or mats[g_idx - 1] == 0
				or mats[g_idx + gw] == 0
				or mats[g_idx - gw] == 0
				or mats[g_idx + stride_z] == 0
				or mats[g_idx - stride_z] == 0
			)

		var existing_slot: int = _cell_to_slot[g_idx]
		if visible_now:
			if existing_slot >= 0:
				_write_slot(existing_slot, g_idx, cx, cy, cz, grid)
			elif _active_count < MAX_INSTANCES:
				var new_slot: int = _active_count
				_active_count += 1
				_cell_to_slot[g_idx] = new_slot
				_slot_to_idx[new_slot] = g_idx
				_write_slot(new_slot, g_idx, cx, cy, cz, grid)
		elif existing_slot >= 0:
			_remove_idx_swap_pop(g_idx)

	_mm.visible_instance_count = _active_count


func trigger_hit_flash(cell: Vector3i, grid: VoxelGrid) -> void:
	_ensure_initialized()
	if grid == null or not grid.in_bounds(cell.x, cell.y, cell.z):
		return
	var g_idx: int = grid.idx(cell.x, cell.y, cell.z)
	if g_idx < 0 or g_idx >= _grid_total:
		return
	var slot: int = _cell_to_slot[g_idx]
	if slot < 0:
		return

	var f_slot: int = _cell_flash_slot[g_idx]
	if f_slot >= 0:
		_flash_vals[f_slot] = 1.0
	else:
		if _flash_count >= _flash_grid_idx.size():
			var next_cap: int = _flash_grid_idx.size() * 2
			_flash_grid_idx.resize(next_cap)
			_flash_vals.resize(next_cap)
		f_slot = _flash_count
		_flash_count += 1
		_flash_grid_idx[f_slot] = g_idx
		_flash_vals[f_slot] = 1.0
		_cell_flash_slot[g_idx] = f_slot

	var custom: Color = _slot_custom[slot]
	custom.b = 1.0
	_slot_custom[slot] = custom
	_mm.set_instance_custom_data(slot, custom)


func tick_flashes(dt: float, grid: VoxelGrid) -> void:
	_ensure_initialized()

	if _warmup_frames_left > 0:
		_warmup_frames_left -= 1
		if _warmup_frames_left <= 0:
			_mm.visible_instance_count = _active_count

	if _flash_count <= 0 or grid == null:
		return

	var decay: float = dt * 5.0
	var i: int = 0
	while i < _flash_count:
		var g_idx: int = _flash_grid_idx[i]
		var v: float = _flash_vals[i] - decay
		var slot: int = _cell_to_slot[g_idx]

		if v <= 0.0 or slot < 0:
			if slot >= 0:
				var custom: Color = _slot_custom[slot]
				custom.b = 0.0
				_slot_custom[slot] = custom
				_mm.set_instance_custom_data(slot, custom)
			_cell_flash_slot[g_idx] = -1
			var last: int = _flash_count - 1
			_flash_count = last
			if i != last:
				var moved_g: int = _flash_grid_idx[last]
				_flash_grid_idx[i] = moved_g
				_flash_vals[i] = _flash_vals[last]
				_cell_flash_slot[moved_g] = i
			continue

		_flash_vals[i] = v
		var custom: Color = _slot_custom[slot]
		custom.b = v
		_slot_custom[slot] = custom
		_mm.set_instance_custom_data(slot, custom)
		i += 1


func warm_up() -> void:
	_ensure_initialized()
	if _active_count > 0:
		return
	# Temporarily render 1 tiny hidden voxel far below the arena for 2 frames so the
	# Forward+ pipeline compiles voxel_brick.gdshader before gameplay starts.
	var hidden_xform := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.01), Vector3(0.0, -45.0, 8.0))
	_mm.set_instance_transform(0, hidden_xform)
	_mm.set_instance_color(0, Color.WHITE)
	_mm.set_instance_custom_data(0, Color(1.0, 0.5, 0.5, 3.0))
	_mm.visible_instance_count = 1
	_warmup_frames_left = 2


func get_visible_voxel_count() -> int:
	return _active_count


func _remove_idx_swap_pop(g_idx: int) -> void:
	var slot: int = _cell_to_slot[g_idx]
	if slot < 0:
		return
	var last_slot: int = _active_count - 1
	_active_count = maxi(0, last_slot)

	if slot != last_slot and last_slot >= 0:
		var moved_idx: int = _slot_to_idx[last_slot]
		var moved_pos: Vector3 = _slot_pos[last_slot]
		var moved_col: Color = _slot_color[last_slot]
		var moved_cust: Color = _slot_custom[last_slot]

		# Zero RenderingServer readbacks: copy directly from CPU mirror arrays
		_mm.set_instance_transform(slot, Transform3D(Basis.IDENTITY, moved_pos))
		_mm.set_instance_color(slot, moved_col)
		_mm.set_instance_custom_data(slot, moved_cust)

		_slot_to_idx[slot] = moved_idx
		_slot_pos[slot] = moved_pos
		_slot_color[slot] = moved_col
		_slot_custom[slot] = moved_cust
		_cell_to_slot[moved_idx] = slot

	_cell_to_slot[g_idx] = -1

	# Remove from active flash list in O(1) if present
	var f_slot: int = _cell_flash_slot[g_idx]
	if f_slot >= 0:
		_cell_flash_slot[g_idx] = -1
		var last_f: int = _flash_count - 1
		_flash_count = maxi(0, last_f)
		if f_slot != last_f and last_f >= 0:
			var moved_g: int = _flash_grid_idx[last_f]
			_flash_grid_idx[f_slot] = moved_g
			_flash_vals[f_slot] = _flash_vals[last_f]
			_cell_flash_slot[moved_g] = f_slot


func _write_slot(slot: int, g_idx: int, cx: int, cy: int, cz: int, grid: VoxelGrid) -> void:
	var mat_id: int = grid.materials[g_idx]
	var mat_def: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
	var base_col: Color = mat_def.color
	var emissive: float = mat_def.emissive
	var kind: int = mat_def.kind
	var max_hp: int = maxi(1, mat_def.hp)

	# Subtle per-voxel tone variation (preserve full brilliance on Cores, tight sheen on Armored)
	var jitter: float = 1.0
	if kind != VoxelTypes.BrickKind.CORE:
		var h: int = (cx * 73856093) ^ (cy * 19349663) ^ (cz * 83492791)
		var amp: float = 0.04 if kind == VoxelTypes.BrickKind.ARMORED else 0.08
		jitter = 1.0 + (float(h & 31) / 31.0 - 0.5) * amp
	var tinted := Color(
		clampf(base_col.r * jitter, 0.0, 1.0),
		clampf(base_col.g * jitter, 0.0, 1.0),
		clampf(base_col.b * jitter, 0.0, 1.0),
		1.0
	)

	var damage_ratio: float = clampf(1.0 - float(grid.hp[g_idx]) / float(max_hp), 0.0, 1.0)
	var f_slot: int = _cell_flash_slot[g_idx]
	var flash: float = _flash_vals[f_slot] if f_slot >= 0 else 0.0
	var style_tag: float = float(maxi(0, kind - 1))
	var custom := Color(emissive, damage_ratio, flash, style_tag)

	var vs: float = grid.voxel_size
	var half_vs: float = vs * 0.5
	var orig: Vector3 = grid.origin
	var center := Vector3(
		orig.x + float(cx) * vs + half_vs,
		orig.y + float(cy) * vs + half_vs,
		orig.z + float(cz) * vs + half_vs
	)

	_slot_pos[slot] = center
	_slot_color[slot] = tinted
	_slot_custom[slot] = custom

	_mm.set_instance_transform(slot, Transform3D(Basis.IDENTITY, center))
	_mm.set_instance_color(slot, tinted)
	_mm.set_instance_custom_data(slot, custom)


func _kind_to_style_tag(kind: int) -> float:
	match kind:
		VoxelTypes.BrickKind.ARMORED:
			return 1.0
		VoxelTypes.BrickKind.EXPLOSIVE:
			return 2.0
		VoxelTypes.BrickKind.CORE:
			return 3.0
		VoxelTypes.BrickKind.INDESTRUCTIBLE:
			return 4.0
		_:
			return 0.0
