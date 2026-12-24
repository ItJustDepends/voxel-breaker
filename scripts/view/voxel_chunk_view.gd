class_name VoxelChunkView
extends Node3D

const CHUNK_SIZE: int = VoxelTypes.CHUNK_SIZE
const MAX_HIT_FLASHES: int = 8
const MAX_CHUNK_POOL: int = VoxelTypes.MAX_TOTAL_CHUNKS # 6 x 4 x 8 chunks for Tier 3+ Megaplot (96 x 64 x 128)
const MAX_REMESH_PER_FRAME: int = 8
const EMERGENCE_DROP_Y: float = -6.0
const AO_CURVE: Array[float] = [0.38, 0.62, 0.82, 1.00]
const SURFACE_FLAGS: int = (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)

const LandmarkMotion := preload("res://scripts/view/landmark_motion.gd")
var _machinery: LandmarkMotion
var _chunk_nodes: Array[MeshInstance3D] = []
var _chunk_meshes: Array[ArrayMesh] = []
var _chunk_base_pos: PackedVector3Array = PackedVector3Array()
var _chunk_stagger: PackedFloat32Array = PackedFloat32Array()
var _shader_mat: ShaderMaterial = null
var _fallback_mat: StandardMaterial3D = null
var _chunks_x: int = VoxelTypes.CHUNKS_X
var _chunks_y: int = VoxelTypes.CHUNKS_Y
var _chunks_z: int = VoxelTypes.CHUNKS_Z
var _total_chunks: int = VoxelTypes.TOTAL_CHUNKS
var _visible_chunks: int = 0
var _initialized: bool = false
var max_remesh_per_frame: int = MAX_REMESH_PER_FRAME

# Rising-from-earth stage expansion emergence animation
var _emergence_active: bool = false
var _emergence_elapsed: float = 0.0
var _emergence_duration: float = 1.4

# Zero-rebuild hit-flash uniform ring (up to 8 simultaneous world-space flashes)
var _flash_pos: PackedVector3Array = PackedVector3Array()
var _flash_intensity: PackedFloat32Array = PackedFloat32Array()
var _flash_count: int = 0
var _flash_uniform_buf: Array[Vector4] = []
var _warmup_node: MeshInstance3D = null
var _warmup_frames_left: int = 0


func _ready() -> void:
	_ensure_initialized()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true

	var shader_res: Resource = load("res://shaders/voxel_teardown.gdshader")
	if shader_res is Shader:
		_shader_mat = ShaderMaterial.new()
		_shader_mat.shader = shader_res as Shader
		_shader_mat.set_shader_parameter("u_grid_origin", VoxelTypes.GRID_ORIGIN)
		_shader_mat.set_shader_parameter("u_voxel_size", VoxelTypes.GRID_VOXEL_SIZE)
		_shader_mat.set_shader_parameter("u_inv_voxel_size", 1.0 / VoxelTypes.GRID_VOXEL_SIZE)
		_shader_mat.set_shader_parameter("u_use_local_voxel_space", false)
		_shader_mat.set_shader_parameter("u_dither_alpha", 1.0)
	else:
		_fallback_mat = StandardMaterial3D.new()
		_fallback_mat.vertex_color_use_as_albedo = true
		_fallback_mat.roughness = 0.82
		_fallback_mat.metallic = 0.05

	_flash_pos.resize(MAX_HIT_FLASHES)
	_flash_intensity.resize(MAX_HIT_FLASHES)
	_flash_uniform_buf.resize(MAX_HIT_FLASHES)
	for k: int in range(MAX_HIT_FLASHES):
		_flash_uniform_buf[k] = Vector4.ZERO

	_allocate_chunk_pool(_chunks_x, _chunks_y, _chunks_z)


func _allocate_chunk_pool(cx_count: int, cy_count: int, cz_count: int) -> void:
	var target_total: int = clampi(cx_count * cy_count * cz_count, 1, MAX_CHUNK_POOL)
	_chunks_x = cx_count
	_chunks_y = cy_count
	_chunks_z = cz_count
	_total_chunks = target_total

	var active_mat: Material = _shader_mat if _shader_mat != null else _fallback_mat
	var prev_pool: int = _chunk_nodes.size()
	if prev_pool < target_total:
		_chunk_base_pos.resize(target_total)
		_chunk_stagger.resize(target_total)
		for ci: int in range(prev_pool, target_total):
			var am := ArrayMesh.new()
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d" % ci
			mi.mesh = am
			mi.material_override = active_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mi.visible = false
			add_child(mi)
			_chunk_nodes.append(mi)
			_chunk_meshes.append(am)
			_chunk_base_pos[ci] = Vector3.ZERO
			_chunk_stagger[ci] = 0.0

	# Hide any pooled chunks outside the current active tier count (zero queue_free churn!)
	for ci: int in range(target_total, _chunk_nodes.size()):
		var mi: MeshInstance3D = _chunk_nodes[ci]
		if mi.visible:
			mi.visible = false
			_chunk_meshes[ci].clear_surfaces()


func sync_machinery(sim: GameSim, time: float, xray: bool) -> void:
	if _machinery == null:
		_machinery = LandmarkMotion.new()
		add_child(_machinery)
	if _machinery.is_node_ready():
		_machinery.sync(sim, time, is_emerging() or xray)


func rebuild_all(grid: VoxelGrid) -> void:
	if _machinery != null and _machinery.multimesh != null:
		_machinery.multimesh.visible_instance_count = 0
	_ensure_initialized()
	if grid == null:
		return

	_allocate_chunk_pool(grid.chunks_x, grid.chunks_y, grid.chunks_z)
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("u_grid_origin", grid.origin)
		_shader_mat.set_shader_parameter("u_voxel_size", grid.voxel_size)
		_shader_mat.set_shader_parameter("u_inv_voxel_size", 1.0 / maxf(0.01, grid.voxel_size))

	# Clear queued dirty chunks because we are rebuilding the entire chunk grid.
	var _discard: PackedInt32Array = grid.consume_dirty_chunks()
	_flash_count = 0
	_push_flash_uniforms()

	_visible_chunks = 0
	var chunk_world: float = float(CHUNK_SIZE) * grid.voxel_size
	var stride_z: int = _chunks_x * _chunks_y
	var max_cx_f: float = maxf(1.0, float(_chunks_x - 1))
	var max_cz_f: float = maxf(1.0, float(_chunks_z - 1))
	for cz: int in range(_chunks_z):
		for cy: int in range(_chunks_y):
			for cx: int in range(_chunks_x):
				var ci: int = cx + _chunks_x * cy + stride_z * cz
				if ci >= _chunk_nodes.size():
					continue
				var mi: MeshInstance3D = _chunk_nodes[ci]
				var base_p: Vector3 = grid.origin + Vector3(float(cx), float(cy), float(cz)) * chunk_world
				_chunk_base_pos[ci] = base_p
				# Center-front chunks rise slightly earlier than distant outer wings during emergence
				var nx: float = absf(float(cx) / max_cx_f - 0.5) * 2.0
				var nz: float = 1.0 - float(cz) / max_cz_f
				_chunk_stagger[ci] = clampf(nx * 0.14 + nz * 0.18, 0.0, 0.32)
				mi.position = base_p
				if _rebuild_single_chunk(grid, ci, cx, cy, cz):
					_visible_chunks += 1
	if _emergence_active:
		_apply_emergence_offsets()


func rebuild_from_grid(grid: VoxelGrid) -> void:
	rebuild_all(grid)


func sync_dirty_chunks(grid: VoxelGrid) -> void:
	_ensure_initialized()
	if grid == null:
		return
	var dirty: PackedInt32Array = grid.consume_dirty_chunks()
	if dirty.is_empty():
		return

	_allocate_chunk_pool(grid.chunks_x, grid.chunks_y, grid.chunks_z)
	var stride_z: int = _chunks_x * _chunks_y
	var chunk_world: float = float(CHUNK_SIZE) * grid.voxel_size
	var budget: int = maxi(1, max_remesh_per_frame)

	# If a massive 50-ball storm dirties more chunks than our per-frame budget,
	# prioritize chunks closest to the last blast and defer overflow cleanly by 1 frame.
	var to_build: PackedInt32Array = dirty
	if dirty.size() > budget:
		var blast_p: Vector3 = grid.last_blast_world
		var dists := PackedFloat32Array()
		dists.resize(dirty.size())
		var order: Array[int] = []
		order.resize(dirty.size())
		for k: int in range(dirty.size()):
			var ci_k: int = dirty[k]
			order[k] = k
			var cz_k: int = ci_k / stride_z
			var rem_k: int = ci_k - cz_k * stride_z
			var cy_k: int = rem_k / _chunks_x
			var cx_k: int = rem_k - cy_k * _chunks_x
			var center_k: Vector3 = grid.origin + (Vector3(float(cx_k), float(cy_k), float(cz_k)) + Vector3(0.5, 0.5, 0.5)) * chunk_world
			dists[k] = center_k.distance_squared_to(blast_p)
		# Partial selection of `budget` closest dirty chunks (zero allocs)
		to_build = PackedInt32Array()
		to_build.resize(budget)
		for pick: int in range(budget):
			var best_j: int = pick
			var best_d: float = dists[order[pick]]
			for j: int in range(pick + 1, order.size()):
				var dj: float = dists[order[j]]
				if dj < best_d:
					best_d = dj
					best_j = j
			var tmp: int = order[pick]
			order[pick] = order[best_j]
			order[best_j] = tmp
			to_build[pick] = dirty[order[pick]]
		for defer_k: int in range(budget, order.size()):
			var defer_ci: int = dirty[order[defer_k]]
			if defer_ci >= 0 and defer_ci < grid.dirty_chunks.size():
				grid.dirty_chunks[defer_ci] = 1

	for ci: int in to_build:
		if ci < 0 or ci >= _total_chunks or ci >= _chunk_nodes.size():
			continue
		var cz: int = ci / stride_z
		var rem: int = ci - cz * stride_z
		var cy: int = rem / _chunks_x
		var cx: int = rem - cy * _chunks_x
		var mi: MeshInstance3D = _chunk_nodes[ci]
		var was_vis: bool = mi.visible
		var base_p: Vector3 = grid.origin + Vector3(float(cx), float(cy), float(cz)) * chunk_world
		_chunk_base_pos[ci] = base_p
		if not _emergence_active:
			mi.position = base_p
		var now_vis: bool = _rebuild_single_chunk(grid, ci, cx, cy, cz)
		if now_vis and not was_vis:
			_visible_chunks += 1
		elif not now_vis and was_vis:
			_visible_chunks = maxi(0, _visible_chunks - 1)


func start_emergence_animation(duration: float = 1.4) -> void:
	_ensure_initialized()
	_emergence_active = true
	_emergence_elapsed = 0.0
	_emergence_duration = maxf(0.15, duration)
	_apply_emergence_offsets()


func tick_emergence(dt: float) -> bool:
	if not _emergence_active:
		return false
	_emergence_elapsed += maxf(0.0, dt)
	if _emergence_elapsed >= _emergence_duration:
		_emergence_active = false
		for ci: int in range(mini(_total_chunks, _chunk_nodes.size())):
			_chunk_nodes[ci].position = _chunk_base_pos[ci]
		return false
	_apply_emergence_offsets()
	return true


func is_emerging() -> bool:
	return _emergence_active


func _apply_emergence_offsets() -> void:
	var norm_t: float = clampf(_emergence_elapsed / maxf(0.01, _emergence_duration), 0.0, 1.0)
	var limit: int = mini(_total_chunks, _chunk_nodes.size())
	for ci: int in range(limit):
		var mi: MeshInstance3D = _chunk_nodes[ci]
		if not mi.visible:
			continue
		var st: float = _chunk_stagger[ci]
		var local_t: float = clampf((norm_t - st) / maxf(0.15, 1.0 - st), 0.0, 1.0)
		var inv: float = 1.0 - local_t
		var eased: float = 1.0 - inv * inv * inv
		var base_p: Vector3 = _chunk_base_pos[ci]
		mi.position = Vector3(base_p.x, base_p.y + EMERGENCE_DROP_Y * (1.0 - eased), base_p.z)


func sync_dirty_cells(grid: VoxelGrid) -> void:
	sync_dirty_chunks(grid)


func add_hit_flash(world_pos: Vector3, intensity: float = 1.0) -> void:
	_ensure_initialized()
	var clamped_i: float = clampf(intensity, 0.0, 1.5)
	if clamped_i <= 0.01:
		return

	# Refresh existing nearby flash if within ~1.4 voxels
	for k: int in range(_flash_count):
		if _flash_pos[k].distance_squared_to(world_pos) <= 0.45:
			_flash_pos[k] = world_pos
			_flash_intensity[k] = maxf(_flash_intensity[k], clamped_i)
			_push_flash_uniforms()
			return

	var slot: int = _flash_count
	if slot < MAX_HIT_FLASHES:
		_flash_count += 1
	else:
		# Overwrite dimmest active flash
		slot = 0
		var lowest: float = _flash_intensity[0]
		for k: int in range(1, MAX_HIT_FLASHES):
			if _flash_intensity[k] < lowest:
				lowest = _flash_intensity[k]
				slot = k

	_flash_pos[slot] = world_pos
	_flash_intensity[slot] = clamped_i
	_push_flash_uniforms()


func trigger_hit_flash(cell: Vector3i, grid: VoxelGrid) -> void:
	if grid != null:
		add_hit_flash(grid.cell_to_world_center(cell), 1.0)


func tick_flashes(dt: float, _grid: VoxelGrid = null) -> void:
	_ensure_initialized()

	if _warmup_frames_left > 0:
		_warmup_frames_left -= 1
		if _warmup_frames_left <= 0 and _warmup_node != null:
			_warmup_node.visible = false

	if _flash_count <= 0:
		return

	var decay: float = dt * 6.5
	var i: int = 0
	while i < _flash_count:
		var next_v: float = _flash_intensity[i] - decay
		if next_v <= 0.01:
			var last: int = _flash_count - 1
			_flash_count = last
			if i != last:
				_flash_pos[i] = _flash_pos[last]
				_flash_intensity[i] = _flash_intensity[last]
			continue
		_flash_intensity[i] = next_v
		i += 1

	_push_flash_uniforms()


func warm_up() -> void:
	_ensure_initialized()
	if _shader_mat == null:
		return
	if _warmup_node == null:
		var box := BoxMesh.new()
		box.size = Vector3.ONE * 0.05
		_warmup_node = MeshInstance3D.new()
		_warmup_node.name = "WarmupVoxel"
		_warmup_node.mesh = box
		_warmup_node.material_override = _shader_mat
		_warmup_node.position = Vector3(0.0, -45.0, 8.0)
		_warmup_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_warmup_node)
	_warmup_node.visible = true
	_warmup_frames_left = 2


func get_visible_chunk_count() -> int:
	return _visible_chunks


func get_shared_material() -> Material:
	_ensure_initialized()
	return _shader_mat if _shader_mat != null else _fallback_mat


func _push_flash_uniforms() -> void:
	if _shader_mat == null:
		return
	for k: int in range(MAX_HIT_FLASHES):
		if k < _flash_count:
			var p: Vector3 = _flash_pos[k]
			_flash_uniform_buf[k] = Vector4(p.x, p.y, p.z, _flash_intensity[k])
		else:
			_flash_uniform_buf[k] = Vector4.ZERO
	_shader_mat.set_shader_parameter("u_hit_flash_count", _flash_count)
	_shader_mat.set_shader_parameter("u_hit_flashes", _flash_uniform_buf)


func _rebuild_single_chunk(grid: VoxelGrid, ci: int, cx: int, cy: int, cz: int) -> bool:
	var am: ArrayMesh = _chunk_meshes[ci]
	var mi: MeshInstance3D = _chunk_nodes[ci]
	am.clear_surfaces()

	var arrays: Array = []
	var kernel: Object = grid.get_kernel()
	if kernel != null:
		arrays = kernel.call(
			&"build_chunk_mesh_arrays",
			Vector3i(cx, cy, cz),
			Vector3i(grid.width, grid.height, grid.depth),
			grid.voxel_size,
			grid.materials,
			grid.hp,
			grid.soot,
			grid.flags,
			grid.elem_status
		)
	else:
		arrays = _build_chunk_mesh_gdscript(grid, cx, cy, cz)

	if arrays.is_empty():
		mi.visible = false
		return false

	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, SURFACE_FLAGS)
	mi.visible = true
	return true


# Pure-GDScript face-culled 4-corner AO chunk mesher (used only if Rust VoxelKernel DLL is absent).
func _build_chunk_mesh_gdscript(grid: VoxelGrid, cx: int, cy: int, cz: int) -> Array:
	var x0: int = cx * CHUNK_SIZE
	var y0: int = cy * CHUNK_SIZE
	var z0: int = cz * CHUNK_SIZE
	if x0 >= grid.width or y0 >= grid.height or z0 >= grid.depth:
		return []

	var x1: int = mini(grid.width, x0 + CHUNK_SIZE)
	var y1: int = mini(grid.height, y0 + CHUNK_SIZE)
	var z1: int = mini(grid.depth, z0 + CHUNK_SIZE)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var cust0 := PackedByteArray()
	var idxs := PackedInt32Array()

	var mats: PackedByteArray = grid.materials
	var hps: PackedByteArray = grid.hp
	var soots: PackedByteArray = grid.soot
	var flgs: PackedByteArray = grid.flags
	var elems: PackedByteArray = grid.elem_status
	var m_colors: PackedColorArray = VoxelPalettes._mat_color
	var m_max_hp: PackedByteArray = VoxelPalettes._mat_hp
	var m_style: PackedByteArray = VoxelPalettes._mat_style
	var m_emissive: PackedFloat32Array = VoxelPalettes._mat_emissive

	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = w * h
	var vs: float = grid.voxel_size

	# Face table matching Godot CW front-face convention: [nx, ny, nz, ux, uy, uz, vx, vy, vz]
	const FACES: Array = [
		[1, 0, 0, 0, 0, 1, 0, 1, 0],
		[-1, 0, 0, 0, 1, 0, 0, 0, 1],
		[0, 1, 0, 1, 0, 0, 0, 0, 1],
		[0, -1, 0, 0, 0, 1, 1, 0, 0],
		[0, 0, 1, 0, 1, 0, 1, 0, 0],
		[0, 0, -1, 1, 0, 0, 0, 1, 0],
	]

	for gz: int in range(z0, z1):
		var z_off: int = gz * slice
		var lz: int = gz - z0
		for gy: int in range(y0, y1):
			var row_off: int = z_off + gy * w
			var ly: int = gy - y0
			for gx: int in range(x0, x1):
				var gi: int = row_off + gx
				var mat_id: int = mats[gi]
				if mat_id == 0:
					continue
				var lx: int = gx - x0
				var base_col: Color = m_colors[mat_id]
				var style_b: int = m_style[mat_id] & 31
				var raw_soot: int = soots[gi]
				var soot_4b: int = mini(15, raw_soot * 5 if raw_soot <= 3 else raw_soot)
				var max_hp_v: int = maxi(1, m_max_hp[mat_id])
				var dmg_4b: int = mini(15, int(roundf((1.0 - float(hps[gi]) / float(max_hp_v)) * 15.0)))
				var em_4b: int = clampi(int(roundf((m_emissive[mat_id] / 4.5) * 15.0)), 0, 15)
				var sh_1b: int = 1 if (flgs[gi] & VoxelTypes.FLAG_SHIELDED) != 0 else 0
				var el_3b: int = elems[gi] & 7
				var seed_b: int = (((gx * 73856093) ^ (gy * 19349663) ^ (gz * 83492791)) >> 8) & 255

				var cr: int = style_b
				var cg: int = (soot_4b << 4) | dmg_4b
				var cb: int = (em_4b << 4) | (sh_1b << 3) | el_3b

				for f_arr: Array in FACES:
					var nx: int = f_arr[0]
					var ny: int = f_arr[1]
					var nz: int = f_arr[2]
					var bx: int = gx + nx
					var by: int = gy + ny
					var bz: int = gz + nz
					if bx >= 0 and bx < w and by >= 0 and by < h and bz >= 0 and bz < d:
						if mats[bx + w * by + slice * bz] != 0:
							continue

					var ux: int = f_arr[3]; var uy: int = f_arr[4]; var uz: int = f_arr[5]
					var vx: int = f_arr[6]; var vy: int = f_arr[7]; var vz: int = f_arr[8]

					var s_nu: bool = _solid_at(mats, w, h, d, slice, bx - ux, by - uy, bz - uz)
					var s_pu: bool = _solid_at(mats, w, h, d, slice, bx + ux, by + uy, bz + uz)
					var s_nv: bool = _solid_at(mats, w, h, d, slice, bx - vx, by - vy, bz - vz)
					var s_pv: bool = _solid_at(mats, w, h, d, slice, bx + vx, by + vy, bz + vz)

					var ao0: int = _ao_level(s_nu, s_nv, _solid_at(mats, w, h, d, slice, bx - ux - vx, by - uy - vy, bz - uz - vz))
					var ao1: int = _ao_level(s_pu, s_nv, _solid_at(mats, w, h, d, slice, bx + ux - vx, by + uy - vy, bz + uz - vz))
					var ao2: int = _ao_level(s_pu, s_pv, _solid_at(mats, w, h, d, slice, bx + ux + vx, by + uy + vy, bz + uz + vz))
					var ao3: int = _ao_level(s_nu, s_pv, _solid_at(mats, w, h, d, slice, bx - ux + vx, by - uy + vy, bz - uz + vz))

					var px: float = (float(lx) + (1.0 if nx > 0 else 0.0)) * vs
					var py: float = (float(ly) + (1.0 if ny > 0 else 0.0)) * vs
					var pz: float = (float(lz) + (1.0 if nz > 0 else 0.0)) * vs
					var v0 := Vector3(px, py, pz)
					var du := Vector3(float(ux) * vs, float(uy) * vs, float(uz) * vs)
					var dv := Vector3(float(vx) * vs, float(vy) * vs, float(vz) * vs)
					var nvec := Vector3(float(nx), float(ny), float(nz))

					var bv: int = verts.size()
					verts.append(v0)
					verts.append(v0 + du)
					verts.append(v0 + du + dv)
					verts.append(v0 + dv)

					norms.append(nvec); norms.append(nvec); norms.append(nvec); norms.append(nvec)

					cols.append(Color(base_col.r, base_col.g, base_col.b, AO_CURVE[ao0]))
					cols.append(Color(base_col.r, base_col.g, base_col.b, AO_CURVE[ao1]))
					cols.append(Color(base_col.r, base_col.g, base_col.b, AO_CURVE[ao2]))
					cols.append(Color(base_col.r, base_col.g, base_col.b, AO_CURVE[ao3]))

					for _k: int in range(4):
						cust0.append(cr); cust0.append(cg); cust0.append(cb); cust0.append(seed_b)

					if ao0 + ao2 > ao1 + ao3:
						idxs.append(bv); idxs.append(bv + 1); idxs.append(bv + 2)
						idxs.append(bv); idxs.append(bv + 2); idxs.append(bv + 3)
					else:
						idxs.append(bv + 1); idxs.append(bv + 2); idxs.append(bv + 3)
						idxs.append(bv + 1); idxs.append(bv + 3); idxs.append(bv)

	if verts.is_empty():
		return []
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_CUSTOM0] = cust0
	arrays[Mesh.ARRAY_INDEX] = idxs
	return arrays


static func _solid_at(mats: PackedByteArray, w: int, h: int, d: int, slice: int, x: int, y: int, z: int) -> bool:
	if x < 0 or x >= w or y < 0 or y >= h or z < 0 or z >= d:
		return false
	return mats[x + w * y + slice * z] != 0


static func _ao_level(side1: bool, side2: bool, corner: bool) -> int:
	if side1 and side2:
		return 0
	return 3 - (int(side1) + int(side2) + int(corner))
