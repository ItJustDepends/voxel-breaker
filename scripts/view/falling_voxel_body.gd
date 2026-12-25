class_name FallingBodyPool
extends Node3D

const MAX_BODIES: int = 10
const GRAVITY: float = 15.5
const GRAVITY_SMALL: float = 15.5
const GRAVITY_HEAVY: float = 11.5
const MAX_FALL_AGE: float = 6.5
const SHATTER_SPEED_Y: float = 3.2
const CRUSH_MIN_VOXELS: int = 28
const CRUSH_MIN_SPEED_Y: float = 3.8
const TOPPLE_MIN_VOXELS: int = 22
const BUCKLE_DUR_MIN: float = 0.32
const BUCKLE_DUR_MAX: float = 0.78
const TOPPLE_DUR_MIN: float = 0.42
const TOPPLE_DUR_MAX: float = 1.92
const TOPPLE_ANGLE_MIN: float = 0.88
const TOPPLE_ANGLE_MAX: float = 1.18
const SURFACE_FLAGS: int = (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)


class FallingChunkSlot extends RefCounted:
	var active: bool = false
	var mesh_inst: MeshInstance3D = null
	var array_mesh: ArrayMesh = null
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var rot_axis: Vector3 = Vector3.RIGHT
	var rot_angle: float = 0.0
	var ang_vel: float = 0.0
	var age: float = 0.0
	var half_height: float = 0.5
	var spread_x: float = 1.0
	var voxel_count: int = 0
	var dominant_mat: int = VoxelTypes.AudioMaterial.STONE
	var local_samples: PackedVector3Array = PackedVector3Array()
	var sample_colors: PackedColorArray = PackedColorArray()
	var core_cells: PackedInt32Array = PackedInt32Array()
	var stage: int = 1
	var size_t: float = 0.0
	var buckle_dur: float = 0.0
	var buckle_elapsed: float = 0.0
	var base_centroid: Vector3 = Vector3.ZERO
	var topple_dur: float = 0.0
	var topple_elapsed: float = 0.0
	var topple_target_angle: float = 0.0
	var hinge_world: Vector3 = Vector3.ZERO
	var com_from_hinge: Vector3 = Vector3.ZERO
	var away_dir: Vector3 = Vector3.FORWARD
	var topple_dust_accum: float = 0.0
	var fall_dust_accum: float = 0.0
	var emitted_creak: bool = false
	var emitted_loose_bricks: bool = false
	var emitted_section_crack: bool = false


var _slots: Array[FallingChunkSlot] = []
var _local_mat: Material = null
var _initialized: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_ensure_initialized()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_rng.randomize()

	var shader_res: Resource = load("res://shaders/voxel_teardown.gdshader")
	if shader_res is Shader:
		var sm := ShaderMaterial.new()
		sm.shader = shader_res as Shader
		sm.set_shader_parameter("u_voxel_size", VoxelTypes.GRID_VOXEL_SIZE)
		sm.set_shader_parameter("u_inv_voxel_size", 1.0 / VoxelTypes.GRID_VOXEL_SIZE)
		sm.set_shader_parameter("u_use_local_voxel_space", true)
		sm.set_shader_parameter("u_dither_alpha", 1.0)
		_local_mat = sm
	else:
		var fb := StandardMaterial3D.new()
		fb.vertex_color_use_as_albedo = true
		fb.roughness = 0.84
		_local_mat = fb

	for i: int in range(MAX_BODIES):
		var slot := FallingChunkSlot.new()
		slot.array_mesh = ArrayMesh.new()
		var mi := MeshInstance3D.new()
		mi.name = "FallingChunk_%d" % i
		mi.mesh = slot.array_mesh
		mi.material_override = _local_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visible = false
		add_child(mi)
		slot.mesh_inst = mi
		_slots.append(slot)


func clear() -> void:
	_ensure_initialized()
	for slot: FallingChunkSlot in _slots:
		slot.active = false
		slot.mesh_inst.visible = false
		slot.array_mesh.clear_surfaces()
		slot.local_samples.clear()
		slot.sample_colors.clear()
		slot.core_cells.clear()


func get_active_count() -> int:
	var n: int = 0
	for slot: FallingChunkSlot in _slots:
		if slot.active:
			n += 1
	return n


static func get_expected_collapse_duration(voxel_count: int) -> float:
	if voxel_count < TOPPLE_MIN_VOXELS:
		return 0.55
	if voxel_count < 80:
		var t_wall: float = clampf(float(voxel_count - TOPPLE_MIN_VOXELS) / 58.0, 0.0, 1.0)
		return lerpf(0.95, 1.50, t_wall)
	if voxel_count < 250:
		var t_tower: float = clampf(float(voxel_count - 80) / 170.0, 0.0, 1.0)
		return lerpf(2.15, 3.85, t_tower)
	var t_major: float = clampf(float(voxel_count - 250) / 200.0, 0.0, 1.0)
	return lerpf(3.95, 5.65, t_major)


# Spawns a falling rigid voxel chunk from a collapse event dictionary (or directly from a grid + cell list).
func spawn_from_collapse_event(ev: Dictionary, blast_origin: Vector3) -> bool:
	_ensure_initialized()
	var mesh_arrays: Array = ev.get("mesh_arrays", [])
	var positions: PackedVector3Array = ev.get("positions", PackedVector3Array())
	var colors: PackedColorArray = ev.get("colors", PackedColorArray())
	var centroid: Vector3 = ev.get("pos", Vector3.ZERO)
	if positions.is_empty():
		return false

	var slot: FallingChunkSlot = _acquire_slot()
	slot.array_mesh.clear_surfaces()
	if not mesh_arrays.is_empty():
		slot.array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh_arrays, [], {}, SURFACE_FLAGS)
	else:
		var fallback_arrays: Array = _build_box_proxy_mesh(positions, colors, centroid, VoxelTypes.GRID_VOXEL_SIZE)
		if fallback_arrays.is_empty():
			return false
		slot.array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fallback_arrays, [], {}, SURFACE_FLAGS)

	slot.active = true
	slot.pos = centroid
	slot.age = 0.0
	slot.voxel_count = int(ev.get("count", positions.size()))
	slot.dominant_mat = int(ev.get("dominant_mat", VoxelTypes.AudioMaterial.STONE))
	slot.spread_x = float(ev.get("spread_x", 1.5))
	slot.core_cells = ev.get("core_cells", PackedInt32Array())

	var away: Vector3 = centroid - blast_origin
	away.y = 0.0
	if away.length_squared() < 0.01:
		away = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
	away = away.normalized()

	slot.vel = Vector3(away.x * 2.2, 0.8, away.z * 2.2)
	slot.away_dir = away
	var tilt_axis: Vector3 = Vector3.UP.cross(away)
	if tilt_axis.length_squared() < 0.01:
		tilt_axis = Vector3.RIGHT
	slot.rot_axis = tilt_axis.normalized()
	slot.rot_angle = 0.0
	slot.ang_vel = _rng.randf_range(1.1, 2.4)

	# Sub-sample up to 260 rubble points in local COM coordinates for ground collision & impact shatter.
	var total_pts: int = positions.size()
	var step_n: int = maxi(1, total_pts / 260)
	slot.local_samples.clear()
	slot.sample_colors.clear()
	var min_ly: float = 0.0
	var max_away_ext: float = 0.0
	for k: int in range(0, total_pts, step_n):
		var lp: Vector3 = positions[k] - centroid
		min_ly = minf(min_ly, lp.y)
		max_away_ext = maxf(max_away_ext, lp.dot(away))
		slot.local_samples.append(lp)
		slot.sample_colors.append(colors[k] if k < colors.size() else Color.GRAY)
	slot.half_height = maxf(VoxelTypes.GRID_VOXEL_SIZE, -min_ly)

	# 4-Phase Monumental Collapse Cascade for sections >= 22 voxels (Phase 0 Cracking -> Phase 1 Lean -> Phase 2 Tumble -> Phase 3 Settle)
	if slot.voxel_count >= TOPPLE_MIN_VOXELS:
		slot.stage = -1
		slot.size_t = clampf(float(slot.voxel_count - TOPPLE_MIN_VOXELS) / 428.0, 0.0, 1.0)
		if slot.voxel_count < 80:
			var t_w: float = clampf(float(slot.voxel_count - TOPPLE_MIN_VOXELS) / 58.0, 0.0, 1.0)
			slot.buckle_dur = lerpf(BUCKLE_DUR_MIN, 0.44, t_w)
			slot.topple_dur = lerpf(TOPPLE_DUR_MIN, 0.65, t_w)
		elif slot.voxel_count < 250:
			var t_t: float = clampf(float(slot.voxel_count - 80) / 170.0, 0.0, 1.0)
			slot.buckle_dur = lerpf(0.44, 0.62, t_t)
			slot.topple_dur = lerpf(0.75, 1.35, t_t)
		else:
			var t_m: float = clampf(float(slot.voxel_count - 250) / 200.0, 0.0, 1.0)
			slot.buckle_dur = lerpf(0.62, BUCKLE_DUR_MAX, t_m)
			slot.topple_dur = lerpf(1.35, TOPPLE_DUR_MAX, t_m)
		slot.buckle_elapsed = 0.0
		slot.base_centroid = centroid
		slot.topple_elapsed = 0.0
		slot.topple_target_angle = _rng.randf_range(TOPPLE_ANGLE_MIN, TOPPLE_ANGLE_MAX)
		slot.hinge_world = centroid + Vector3(0.0, min_ly, 0.0) + away * clampf(max_away_ext * 0.52, 0.25, 4.5)
		slot.com_from_hinge = centroid - slot.hinge_world
		slot.topple_dust_accum = 0.0
		slot.fall_dust_accum = 0.0
		slot.emitted_creak = false
		slot.emitted_loose_bricks = false
		slot.emitted_section_crack = false
		slot.vel = Vector3.ZERO
	else:
		slot.stage = 1
		slot.size_t = 0.0
		slot.emitted_creak = true
		slot.emitted_loose_bricks = true
		slot.emitted_section_crack = true

	slot.mesh_inst.transform = Transform3D(Basis.IDENTITY, slot.pos)
	slot.mesh_inst.visible = true
	return true


func spawn_chunk(grid: VoxelGrid, cells: PackedInt32Array, blast_origin: Vector3) -> bool:
	_ensure_initialized()
	if grid == null or cells.is_empty():
		return false

	var cnt: int = cells.size()
	var positions := PackedVector3Array()
	var colors := PackedColorArray()
	positions.resize(cnt)
	colors.resize(cnt)
	var sum_pos := Vector3.ZERO
	var w: int = grid.width
	var slice: int = w * grid.height
	var vs: float = grid.voxel_size
	var ox: float = grid.origin.x
	var oy: float = grid.origin.y
	var oz: float = grid.origin.z

	for k: int in range(cnt):
		var ci: int = cells[k]
		var z: int = ci / slice
		var rem: int = ci - z * slice
		var y: int = rem / w
		var x: int = rem - y * w
		var wp := Vector3(ox + (float(x) + 0.5) * vs, oy + (float(y) + 0.5) * vs, oz + (float(z) + 0.5) * vs)
		positions[k] = wp
		colors[k] = VoxelPalettes.get_color(grid.materials[ci])
		sum_pos += wp

	var centroid: Vector3 = sum_pos / float(cnt)
	var com_grid := Vector3((centroid.x - ox) / vs, (centroid.y - oy) / vs, (centroid.z - oz) / vs)
	var mesh_arrays: Array = []
	var kernel: Object = grid.get_kernel()
	if kernel != null:
		mesh_arrays = kernel.call(
			&"build_island_mesh_arrays",
			cells,
			com_grid,
			Vector3i(grid.width, grid.height, grid.depth),
			grid.voxel_size,
			grid.materials,
			grid.hp,
			grid.soot,
			grid.flags,
			grid.elem_status
		)

	return spawn_from_collapse_event({
		"pos": centroid,
		"count": cnt,
		"dominant_mat": VoxelTypes.AudioMaterial.STONE,
		"spread_x": 1.6,
		"positions": positions,
		"colors": colors,
		"mesh_arrays": mesh_arrays,
		"core_cells": PackedInt32Array(),
	}, blast_origin)


func step(grid: VoxelGrid, dt: float) -> Array[Dictionary]:
	_ensure_initialized()
	var events: Array[Dictionary] = []
	if dt <= 0.0:
		return events

	for slot: FallingChunkSlot in _slots:
		if not slot.active:
			continue

		slot.age += dt
		if slot.stage == -1:
			_step_structural_buckle(slot, dt, events)
			continue
		if slot.stage == 0:
			_step_hinge_topple(slot, dt, events)
			continue

		var grav: float = lerpf(GRAVITY_SMALL, GRAVITY_HEAVY, slot.size_t)
		slot.vel.y -= grav * dt
		slot.pos += slot.vel * dt
		slot.rot_angle += slot.ang_vel * dt

		var basis := Basis(slot.rot_axis, slot.rot_angle)
		var xform := Transform3D(basis, slot.pos)
		slot.mesh_inst.transform = xform

		if slot.voxel_count >= TOPPLE_MIN_VOXELS:
			slot.fall_dust_accum += dt
			if slot.fall_dust_accum >= 0.18:
				slot.fall_dust_accum = 0.0
				events.append({"type": "collapse_dust", "pos": slot.pos, "count": slot.voxel_count})

		# Check impact against VoxelGrid ground / solid structure voxels using bottom shell probes.
		var hit_count: int = 0
		var hit_solid_structure: bool = false
		var ground_y: float = grid.sample_ground_y(slot.pos.x, slot.pos.z, slot.pos.y + 0.5) if grid != null else VoxelTypes.APRON_GROUND_Y
		if grid != null:
			var sample_n: int = slot.local_samples.size()
			var stride: int = maxi(1, sample_n / 18)
			for k: int in range(0, sample_n, stride):
				var wp: Vector3 = xform * slot.local_samples[k]
				var cell: Vector3i = grid.world_to_cell(wp)
				if grid.is_solid(cell.x, cell.y, cell.z):
					hit_count += 1
					if _is_structure_cell(grid, cell):
						hit_solid_structure = true
					if hit_count >= 3 and hit_solid_structure:
						break
		if slot.pos.y - slot.half_height <= ground_y + 0.08:
			hit_count = maxi(hit_count, 4)
			if grid != null and not hit_solid_structure:
				var probe_cell: Vector3i = grid.world_to_cell(Vector3(slot.pos.x, ground_y - grid.voxel_size * 0.5, slot.pos.z))
				if grid.is_solid(probe_cell.x, probe_cell.y, probe_cell.z) and _is_structure_cell(grid, probe_cell):
					hit_solid_structure = true

		var impact_speed: float = absf(slot.vel.y)
		var should_shatter: bool = (
			(hit_count >= 3 and (impact_speed >= SHATTER_SPEED_Y or slot.age >= 0.22))
			or slot.age >= MAX_FALL_AGE
			or slot.pos.y < -2.0
		)
		if should_shatter:
			var rubble_pos := PackedVector3Array()
			var n_pts: int = slot.local_samples.size()
			rubble_pos.resize(n_pts)
			for k: int in range(n_pts):
				rubble_pos[k] = xform * slot.local_samples[k]

			var crushes_structure: bool = (
				hit_solid_structure
				and slot.voxel_count >= CRUSH_MIN_VOXELS
				and impact_speed >= CRUSH_MIN_SPEED_Y
			)
			events.append({
				"type": "collapse_impact",
				"pos": slot.pos,
				"count": slot.voxel_count,
				"dominant_mat": slot.dominant_mat,
				"spread_x": slot.spread_x,
				"crushes_structure": crushes_structure,
				"impact_speed": impact_speed,
				"rubble_positions": rubble_pos,
				"rubble_colors": slot.sample_colors.duplicate(),
				"core_cells": slot.core_cells.duplicate(),
			})

			slot.active = false
			slot.mesh_inst.visible = false
			slot.array_mesh.clear_surfaces()

	return events


func _step_structural_buckle(slot: FallingChunkSlot, dt: float, events: Array[Dictionary]) -> void:
	if not slot.emitted_creak:
		slot.emitted_creak = true
		events.append({
			"type": "collapse_creak",
			"pos": slot.hinge_world,
			"count": slot.voxel_count,
			"dominant_mat": slot.dominant_mat,
		})

	slot.buckle_elapsed += dt
	var u: float = clampf(slot.buckle_elapsed / maxf(0.15, slot.buckle_dur), 0.0, 1.0)
	var sag_ang: float = 0.044 * (u * u)
	var tremor := Vector3(
		sin(slot.age * 76.0) * 0.055,
		-0.08 * u + cos(slot.age * 88.0) * 0.025,
		cos(slot.age * 68.0) * 0.055
	)
	slot.rot_angle = sag_ang
	var basis := Basis(slot.rot_axis, sag_ang)
	slot.pos = slot.hinge_world + basis * slot.com_from_hinge + tremor
	slot.mesh_inst.transform = Transform3D(basis, slot.pos)

	if u >= 0.42 and not slot.emitted_loose_bricks:
		slot.emitted_loose_bricks = true
		events.append({
			"type": "collapse_loose_bricks",
			"pos": slot.hinge_world + Vector3(0.0, 0.45, 0.0),
			"count": slot.voxel_count,
			"spread_x": maxf(1.8, slot.spread_x),
		})

	slot.topple_dust_accum += dt
	if slot.topple_dust_accum >= 0.12:
		slot.topple_dust_accum = 0.0
		events.append({
			"type": "collapse_joint_dust",
			"pos": slot.hinge_world + Vector3(0.0, 0.25, 0.0),
			"count": slot.voxel_count,
			"spread_x": maxf(1.6, slot.spread_x),
		})

	if u >= 1.0:
		slot.stage = 0
		slot.topple_dust_accum = 0.0


func _step_hinge_topple(slot: FallingChunkSlot, dt: float, events: Array[Dictionary]) -> void:
	slot.topple_elapsed += dt
	var u: float = clampf(slot.topple_elapsed / maxf(0.15, slot.topple_dur), 0.0, 1.0)
	var ease_u: float = pow(u, 2.25)
	slot.rot_angle = 0.044 + (slot.topple_target_angle - 0.044) * ease_u
	var basis := Basis(slot.rot_axis, slot.rot_angle)
	var slip: Vector3 = slot.away_dir * (0.22 * u) + Vector3(0.0, -0.14 * u, 0.0)
	slot.pos = slot.hinge_world + basis * slot.com_from_hinge + slip
	slot.mesh_inst.transform = Transform3D(basis, slot.pos)

	if u >= 0.45 and not slot.emitted_section_crack:
		slot.emitted_section_crack = true
		events.append({
			"type": "collapse_section_crack",
			"pos": slot.pos,
			"count": slot.voxel_count,
			"spread_x": maxf(2.0, slot.spread_x),
		})

	if u >= 0.42 and not slot.emitted_loose_bricks:
		slot.emitted_loose_bricks = true
		events.append({
			"type": "collapse_loose_bricks",
			"pos": slot.hinge_world + Vector3(0.0, 0.45, 0.0),
			"count": slot.voxel_count,
			"spread_x": maxf(1.8, slot.spread_x),
		})

	slot.topple_dust_accum += dt
	if slot.topple_dust_accum >= 0.14:
		slot.topple_dust_accum = 0.0
		events.append({
			"type": "collapse_topple_dust",
			"pos": slot.hinge_world + Vector3(0.0, 0.35, 0.0),
			"count": slot.voxel_count,
			"spread_x": maxf(1.8, slot.spread_x),
		})

	if u >= 1.0:
		slot.stage = 1
		var omega: float = (slot.topple_target_angle / maxf(0.20, slot.topple_dur)) * 1.95
		var lever: Vector3 = basis * slot.com_from_hinge
		var tangential: Vector3 = (slot.rot_axis * omega).cross(lever)
		slot.vel = tangential + slot.away_dir * 2.1 + Vector3(0.0, -1.4, 0.0)
		slot.ang_vel = clampf(omega * 0.78, 0.85, 2.4)


static func _is_structure_cell(grid: VoxelGrid, cell: Vector3i) -> bool:
	if cell.y < 1 or not grid.in_bounds(cell.x, cell.y, cell.z):
		return false
	var ci: int = grid.idx(cell.x, cell.y, cell.z)
	return (grid.flags[ci] & VoxelGrid.FLAG_TERRAIN) == 0


func _acquire_slot() -> FallingChunkSlot:
	for slot: FallingChunkSlot in _slots:
		if not slot.active:
			return slot
	# Evict oldest falling chunk if all 6 are busy
	var oldest: FallingChunkSlot = _slots[0]
	for k: int in range(1, _slots.size()):
		if _slots[k].age > oldest.age:
			oldest = _slots[k]
	return oldest


# Lightweight fallback proxy mesh when Rust kernel isn't loaded.
func _build_box_proxy_mesh(
	positions: PackedVector3Array,
	colors: PackedColorArray,
	centroid: Vector3,
	vs: float
) -> Array:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var cust0 := PackedByteArray()
	var idxs := PackedInt32Array()

	var step_n: int = maxi(1, positions.size() / 96)
	var half: float = vs * 0.5
	const NDIRS: Array = [
		[Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
		[Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)],
		[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
		[Vector3(0, -1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)],
		[Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(1, 0, 0)],
		[Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
	]

	for k: int in range(0, positions.size(), step_n):
		var lp: Vector3 = positions[k] - centroid
		var col: Color = colors[k] if k < colors.size() else Color.GRAY
		col.a = 0.85
		for fd: Array in NDIRS:
			var n: Vector3 = fd[0]
			var u: Vector3 = fd[1] * vs
			var v: Vector3 = fd[2] * vs
			var base_p: Vector3 = lp + n * half - (u + v) * 0.5
			var bv: int = verts.size()
			verts.append(base_p)
			verts.append(base_p + u)
			verts.append(base_p + u + v)
			verts.append(base_p + v)
			norms.append(n); norms.append(n); norms.append(n); norms.append(n)
			cols.append(col); cols.append(col); cols.append(col); cols.append(col)
			for _c: int in range(4):
				cust0.append(0); cust0.append(0); cust0.append(0); cust0.append(k & 255)
			idxs.append(bv); idxs.append(bv + 1); idxs.append(bv + 2)
			idxs.append(bv); idxs.append(bv + 2); idxs.append(bv + 3)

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
