class_name VoxelRubbleSim
extends Node3D

const DEFAULT_MAX_RUBBLE: int = 3072
const STATE_DEAD: int = 0
const STATE_ACTIVE: int = 1
const STATE_SLEEPING: int = 2

const GRAVITY: float = 28.0
const RESTITUTION: float = 0.36
const FLOOR_FRICTION: float = 0.74
const SPIN_DAMPING: float = 0.68
const SLEEP_SPEED_SQ: float = 0.14
const SLEEP_TIME_REQ: float = 0.18
const MAX_PILE_PER_CELL: int = 10
const PILE_Y_FACTOR: float = 0.34

var _mm_inst: MultiMeshInstance3D = null
var _mm: MultiMesh = null
var _cube_mesh: BoxMesh = null
var _voxel_size_mesh: float = VoxelTypes.GRID_VOXEL_SIZE
var _max_rubble: int = DEFAULT_MAX_RUBBLE
var _quality_cap: int = DEFAULT_MAX_RUBBLE
var _allocated_slots: int = 0
var _write_cursor: int = 0
var _active_count: int = 0
var _sleeping_count: int = 0
var _initialized: bool = false
var _buffer_dirty: bool = false
var _rng := RandomNumberGenerator.new()

# SoA flat buffers matching Rust VoxelKernel.step_rubble_batch(...)
var _pos: PackedVector3Array = PackedVector3Array()
var _vel: PackedVector3Array = PackedVector3Array()
var _axis: PackedVector3Array = PackedVector3Array()
var _angle: PackedFloat32Array = PackedFloat32Array()
var _spin: PackedFloat32Array = PackedFloat32Array()
var _scale: PackedFloat32Array = PackedFloat32Array()
var _color: PackedColorArray = PackedColorArray()
var _sleep_timer: PackedFloat32Array = PackedFloat32Array()
var _state: PackedByteArray = PackedByteArray()
var _settled_cell: PackedInt32Array = PackedInt32Array()
var _pile_height: PackedByteArray = PackedByteArray()
var _mm_buffer: PackedFloat32Array = PackedFloat32Array()


func _ready() -> void:
	_ensure_initialized()


func setup(max_rubble: int = DEFAULT_MAX_RUBBLE) -> void:
	_max_rubble = clampi(max_rubble, 128, 3072)
	_quality_cap = _max_rubble
	_initialized = false
	_ensure_initialized()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_rng.randomize()

	_voxel_size_mesh = VoxelTypes.GRID_VOXEL_SIZE
	if _cube_mesh == null:
		_cube_mesh = BoxMesh.new()
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.80
		mat.metallic = 0.08
		_cube_mesh.material = mat
	_cube_mesh.size = Vector3.ONE * (_voxel_size_mesh * 0.96)

	if _mm == null:
		_mm = MultiMesh.new()
		_mm.transform_format = MultiMesh.TRANSFORM_3D
		_mm.use_colors = true
		_mm.use_custom_data = false
		_mm.mesh = _cube_mesh
	_mm.instance_count = _max_rubble
	_mm.visible_instance_count = 0

	var aabb_min: Vector3 = VoxelTypes.COURT_MIN - Vector3(2.0, 1.0, 2.0)
	var aabb_size: Vector3 = (VoxelTypes.COURT_MAX - VoxelTypes.COURT_MIN) + Vector3(4.0, 3.0, 4.0)
	if _mm_inst == null:
		_mm_inst = MultiMeshInstance3D.new()
		_mm_inst.name = "PersistentVoxelRubble"
		_mm_inst.multimesh = _mm
		_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_mm_inst)
	_mm_inst.custom_aabb = AABB(aabb_min, aabb_size)

	_pos.resize(_max_rubble)
	_vel.resize(_max_rubble)
	_axis.resize(_max_rubble)
	_angle.resize(_max_rubble)
	_spin.resize(_max_rubble)
	_scale.resize(_max_rubble)
	_color.resize(_max_rubble)
	_sleep_timer.resize(_max_rubble)
	_state.resize(_max_rubble)
	_settled_cell.resize(_max_rubble)
	_mm_buffer.resize(_max_rubble * 16)

	_pile_height.resize(VoxelTypes.GRID_W * VoxelTypes.GRID_D)
	clear()


func clear() -> void:
	_ensure_initialized()
	_allocated_slots = 0
	_write_cursor = 0
	_active_count = 0
	_sleeping_count = 0
	_state.fill(STATE_DEAD)
	_settled_cell.fill(-1)
	_pile_height.fill(0)
	_mm_buffer.fill(0.0)
	_mm.visible_instance_count = 0
	_buffer_dirty = false


func set_quality_cap(cap: int) -> void:
	_ensure_initialized()
	_quality_cap = clampi(cap, 128, _max_rubble)
	if _allocated_slots > _quality_cap:
		for i: int in range(_quality_cap, _allocated_slots):
			_release_pile_slot(i)
			_state[i] = STATE_DEAD
		_allocated_slots = _quality_cap
		_write_cursor = _write_cursor % _quality_cap
		_mm.visible_instance_count = _allocated_slots


func spawn_burst(
	pos: Vector3,
	color: Color,
	count: int,
	power: float = 11.0,
	radius: float = 0.45,
	is_ember: bool = false
) -> void:
	_ensure_initialized()
	var n: int = clampi(count, 0, 280)
	for _k: int in range(n):
		var slot: int = _alloc_slot()
		var offset := Vector3(
			_rng.randf_range(-radius, radius),
			_rng.randf_range(-radius * 0.5, radius),
			_rng.randf_range(-radius, radius)
		)
		var dir := Vector3(
			_rng.randf_range(-0.85, 0.85),
			_rng.randf_range(0.22, 1.15),
			_rng.randf_range(-0.75, 0.90)
		).normalized()
		var spd_mult: float = _rng.randf_range(0.45, 1.12) if is_ember else _rng.randf_range(0.34, 0.84)
		var spd: float = power * spd_mult
		var shade: float = _rng.randf_range(0.84, 1.10)
		var c := Color(
			clampf(color.r * shade, 0.0, 1.0),
			clampf(color.g * shade, 0.0, 1.0),
			clampf(color.b * shade, 0.0, 1.0),
			1.0
		)
		if is_ember:
			c = c.lerp(Color(1.0, 0.42, 0.08, 1.0), 0.55)
		_init_slot(slot, pos + offset, dir * spd, c, _rng.randf_range(0.75, 1.12))


func spawn_from_voxel_list(
	positions: PackedVector3Array,
	colors: PackedColorArray,
	blast_origin: Vector3,
	power: float = 8.2
) -> void:
	_ensure_initialized()
	var count: int = positions.size()
	if count == 0:
		return
	var stride: int = maxi(1, count / 280)
	for k: int in range(0, count, stride):
		var p: Vector3 = positions[k]
		var col: Color = colors[k] if k < colors.size() else Color.GRAY
		var away: Vector3 = p - blast_origin
		var dist: float = maxf(0.25, away.length())
		var dir: Vector3 = (away / dist * 0.65 + Vector3(_rng.randf_range(-0.28, 0.28), _rng.randf_range(0.22, 0.78), _rng.randf_range(-0.28, 0.28))).normalized()
		var falloff: float = clampf(0.95 - dist * 0.10, 0.28, 0.88)
		var spd: float = power * falloff * _rng.randf_range(0.48, 0.88)
		var slot: int = _alloc_slot()
		_init_slot(slot, p, dir * spd, col, _rng.randf_range(0.84, 1.08))


func wake_rubble_in_sphere(center: Vector3, radius: float, power: float = 14.0) -> int:
	_ensure_initialized()
	if _allocated_slots == 0 or radius <= 0.05:
		return 0
	var r_sq: float = radius * radius
	var woken: int = 0
	for i: int in range(_allocated_slots):
		if _state[i] != STATE_SLEEPING:
			continue
		var diff: Vector3 = _pos[i] - center
		var d_sq: float = diff.length_squared()
		if d_sq <= r_sq:
			_release_pile_slot(i)
			var dist: float = maxf(0.2, sqrt(d_sq))
			var falloff: float = clampf(1.0 - dist / radius, 0.25, 1.0)
			var dir: Vector3 = (diff / dist + Vector3(0.0, 0.85, 0.0)).normalized()
			_vel[i] = dir * (power * falloff * _rng.randf_range(0.7, 1.25))
			_spin[i] = _rng.randf_range(-13.0, 13.0)
			_sleep_timer[i] = 0.0
			_state[i] = STATE_ACTIVE
			woken += 1
	if woken > 0:
		_active_count += woken
		_sleeping_count = maxi(0, _sleeping_count - woken)
		_buffer_dirty = true
	return woken


## Void gravity well attractor: wakes settled rubble inside `radius` and accelerates every
## rubble piece in range toward `center` (with gravity compensation so pieces lift off).
## Cost is O(allocated slots); call once per active well per render frame.
func apply_attractor(center: Vector3, radius: float, strength: float, dt: float) -> int:
	_ensure_initialized()
	if _allocated_slots == 0 or radius <= 0.05 or dt <= 0.0:
		return 0
	var r_sq: float = radius * radius
	var affected: int = 0
	var woken: int = 0
	for i: int in range(_allocated_slots):
		var st: int = _state[i]
		if st == STATE_DEAD:
			continue
		var diff: Vector3 = center - _pos[i]
		var d_sq: float = diff.length_squared()
		if d_sq > r_sq or d_sq < 0.0025:
			continue
		var dist: float = sqrt(d_sq)
		var falloff: float = 1.0 - dist / radius
		if st == STATE_SLEEPING:
			_release_pile_slot(i)
			_state[i] = STATE_ACTIVE
			_sleep_timer[i] = 0.0
			_spin[i] = _rng.randf_range(-9.0, 9.0)
			woken += 1
		var accel: Vector3 = (diff / dist) * (strength * falloff) + Vector3(0.0, GRAVITY * 0.85 * falloff, 0.0)
		var v: Vector3 = _vel[i] + accel * dt
		# Damp near the core so rubble orbits/clumps instead of overshooting wildly.
		_vel[i] = v * (1.0 - clampf(falloff * 2.5 * dt, 0.0, 0.25))
		affected += 1
	if woken > 0:
		_active_count += woken
		_sleeping_count = maxi(0, _sleeping_count - woken)
	if affected > 0:
		_buffer_dirty = true
	return affected


func step_and_upload(grid: VoxelGrid, dt: float) -> Array[Dictionary]:
	_ensure_initialized()
	var bounces: Array[Dictionary] = []
	if _allocated_slots <= 0 or dt <= 0.0:
		return bounces
	if _active_count <= 0 and not _buffer_dirty:
		return bounces

	if grid != null and not is_equal_approx(_voxel_size_mesh, grid.voxel_size):
		_voxel_size_mesh = grid.voxel_size
		if _cube_mesh != null:
			_cube_mesh.size = Vector3.ONE * (_voxel_size_mesh * 0.96)

	var clamped_dt: float = minf(dt, 0.033)
	var gw: int = grid.width if grid != null else VoxelTypes.GRID_W
	var gh: int = grid.height if grid != null else VoxelTypes.GRID_H
	var gd: int = grid.depth if grid != null else VoxelTypes.GRID_D
	if _pile_height.size() != gw * gd:
		_pile_height.resize(gw * gd)
		_pile_height.fill(0)

	var kernel: Object = grid.get_kernel() if grid != null else null
	if kernel != null and grid != null:
		var state_in: Dictionary = {
			"pile_height": _pile_height,
			"pos": _pos,
			"vel": _vel,
			"axis": _axis,
			"angle": _angle,
			"spin": _spin,
			"scale": _scale,
			"color": _color,
			"sleep_timer": _sleep_timer,
			"state": _state,
			"settled_cell": _settled_cell,
			"mm_buffer": _mm_buffer,
		}
		var kres: Dictionary = kernel.call(
			&"step_rubble_batch",
			_allocated_slots,
			clamped_dt,
			Vector3i(gw, gh, gd),
			grid.origin,
			grid.voxel_size,
			VoxelTypes.COURT_MIN,
			VoxelTypes.COURT_MAX,
			VoxelTypes.APRON_GROUND_Y,
			grid.materials,
			state_in
		)
		if not kres.is_empty():
			_active_count = int(kres["active_count"])
			_sleeping_count = int(kres["sleeping_count"])
			_pile_height = kres["pile_height"]
			_pos = kres["pos"]
			_vel = kres["vel"]
			_angle = kres["angle"]
			_spin = kres["spin"]
			_sleep_timer = kres["sleep_timer"]
			_state = kres["state"]
			_settled_cell = kres["settled_cell"]
			_mm_buffer = kres["mm_buffer"]
			var b_pos: PackedVector3Array = kres["bounce_pos"]
			var b_spd: PackedFloat32Array = kres["bounce_speed"]
			for k: int in range(b_pos.size()):
				bounces.append({"pos": b_pos[k], "speed": b_spd[k]})
	else:
		bounces = _step_rubble_gdscript(grid, clamped_dt)

	RenderingServer.multimesh_set_buffer(_mm.get_rid(), _mm_buffer)
	_mm.visible_instance_count = _allocated_slots
	_buffer_dirty = false
	return bounces


func get_active_count() -> int:
	return _active_count


func get_total_visible_count() -> int:
	return _allocated_slots


func _alloc_slot() -> int:
	var cap: int = _quality_cap
	var slot: int
	if _allocated_slots < cap:
		slot = _allocated_slots
		_allocated_slots += 1
	else:
		# Prefer overwriting oldest sleeping shard in ring order.
		slot = _write_cursor
		for _step: int in range(mini(24, cap)):
			var probe: int = (_write_cursor + _step) % cap
			if _state[probe] == STATE_SLEEPING:
				slot = probe
				break
		_write_cursor = (slot + 1) % cap
		_release_pile_slot(slot)
	return slot


func _init_slot(slot: int, p: Vector3, v: Vector3, c: Color, sc: float) -> void:
	var ax := Vector3(
		_rng.randf_range(-1.0, 1.0),
		_rng.randf_range(-1.0, 1.0),
		_rng.randf_range(-1.0, 1.0)
	)
	if ax.length_squared() < 1e-4:
		ax = Vector3.UP
	else:
		ax = ax.normalized()

	var ang: float = _rng.randf_range(0.0, TAU)
	_pos[slot] = p
	_vel[slot] = v
	_axis[slot] = ax
	_angle[slot] = ang
	_spin[slot] = _rng.randf_range(-14.0, 14.0)
	_scale[slot] = sc
	_color[slot] = c
	_sleep_timer[slot] = 0.0
	_state[slot] = STATE_ACTIVE
	_settled_cell[slot] = -1
	_active_count += 1
	_buffer_dirty = true

	var basis := Basis(ax, ang) * sc
	_write_buffer_slot(slot, basis, p, c)


func _release_pile_slot(slot: int) -> void:
	var scell: int = _settled_cell[slot]
	if scell >= 0 and scell < _pile_height.size():
		_pile_height[scell] = maxi(0, _pile_height[scell] - 1)
	_settled_cell[slot] = -1


func _write_buffer_slot(slot: int, b: Basis, p: Vector3, c: Color) -> void:
	var base: int = slot * 16
	_mm_buffer[base] = b.x.x
	_mm_buffer[base + 1] = b.y.x
	_mm_buffer[base + 2] = b.z.x
	_mm_buffer[base + 3] = p.x

	_mm_buffer[base + 4] = b.x.y
	_mm_buffer[base + 5] = b.y.y
	_mm_buffer[base + 6] = b.z.y
	_mm_buffer[base + 7] = p.y

	_mm_buffer[base + 8] = b.x.z
	_mm_buffer[base + 9] = b.y.z
	_mm_buffer[base + 10] = b.z.z
	_mm_buffer[base + 11] = p.z

	_mm_buffer[base + 12] = c.r
	_mm_buffer[base + 13] = c.g
	_mm_buffer[base + 14] = c.b
	_mm_buffer[base + 15] = c.a


func _step_rubble_gdscript(grid: VoxelGrid, dt: float) -> Array[Dictionary]:
	var bounces: Array[Dictionary] = []
	var active_n: int = 0
	var sleep_n: int = 0
	var vs: float = grid.voxel_size if grid != null else VoxelTypes.GRID_VOXEL_SIZE
	var inv_vs: float = 1.0 / vs
	var orig: Vector3 = grid.origin if grid != null else VoxelTypes.GRID_ORIGIN
	var gw: int = grid.width if grid != null else VoxelTypes.GRID_W
	var gh: int = grid.height if grid != null else VoxelTypes.GRID_H
	var gd: int = grid.depth if grid != null else VoxelTypes.GRID_D
	var slice: int = gw * gh
	var mats: PackedByteArray = grid.materials if grid != null else PackedByteArray()
	var cmin: Vector3 = VoxelTypes.COURT_MIN
	var cmax: Vector3 = VoxelTypes.COURT_MAX
	var grav_dt: float = GRAVITY * dt
	var grid_max_z: float = orig.z + float(gd) * vs
	var bedrock_top: float = orig.y + vs
	var half_r: float = vs * 0.42

	for i: int in range(_allocated_slots):
		var st: int = _state[i]
		if st == STATE_DEAD:
			continue
		if st == STATE_SLEEPING:
			sleep_n += 1
			continue

		var p: Vector3 = _pos[i]
		var v: Vector3 = _vel[i]
		var r: float = clampf(half_r * _scale[i], 0.05, vs * 0.48)
		v.y -= grav_dt
		var supported: bool = false
		var hit_spd: float = 0.0

		var next_x: float = p.x + v.x * dt
		if next_x < cmin.x + r:
			p.x = cmin.x + r; hit_spd = maxf(hit_spd, absf(v.x)); v.x = absf(v.x) * RESTITUTION
		elif next_x > cmax.x - r:
			p.x = cmax.x - r; hit_spd = maxf(hit_spd, absf(v.x)); v.x = -absf(v.x) * RESTITUTION
		else:
			p.x = next_x

		var next_z: float = p.z + v.z * dt
		if next_z < cmin.z + r:
			p.z = cmin.z + r; hit_spd = maxf(hit_spd, absf(v.z)); v.z = absf(v.z) * RESTITUTION
		elif next_z > cmax.z - r:
			p.z = cmax.z - r; hit_spd = maxf(hit_spd, absf(v.z)); v.z = -absf(v.z) * RESTITUTION
		else:
			p.z = next_z

		var gx: int = int(floor((p.x - orig.x) * inv_vs))
		var gz: int = int(floor((p.z - orig.z) * inv_vs))
		var pile_idx: int = -1
		var pile_y: float = 0.0
		if gx >= 0 and gx < gw and gz >= 0 and gz < gd:
			pile_idx = gx + gw * gz
			pile_y = float(mini(MAX_PILE_PER_CELL, _pile_height[pile_idx])) * (vs * PILE_Y_FACTOR)

		var next_y: float = p.y + v.y * dt
		var floor_y: float = (VoxelTypes.APRON_GROUND_Y if p.z > grid_max_z else bedrock_top) + r + pile_y
		var gy_probe: int = int(floor((next_y - r - orig.y) * inv_vs))
		if next_y < floor_y:
			p.y = floor_y
			hit_spd = maxf(hit_spd, absf(v.y))
			v.y = absf(v.y) * RESTITUTION if absf(v.y) > 1.2 else 0.0
			v.x *= FLOOR_FRICTION; v.z *= FLOOR_FRICTION; _spin[i] *= SPIN_DAMPING
			supported = true
		elif v.y < 0.0 and not mats.is_empty() and gx >= 0 and gx < gw and gz >= 0 and gz < gd and gy_probe >= 0 and gy_probe < gh and mats[gx + gw * gy_probe + slice * gz] != 0:
			p.y = orig.y + float(gy_probe + 1) * vs + r + pile_y
			hit_spd = maxf(hit_spd, absf(v.y))
			v.y = absf(v.y) * RESTITUTION if absf(v.y) > 1.2 else 0.0
			v.x *= FLOOR_FRICTION; v.z *= FLOOR_FRICTION; _spin[i] *= SPIN_DAMPING
			supported = true
		else:
			p.y = next_y

		if hit_spd > 2.2 and bounces.size() < 12:
			bounces.append({"pos": p, "speed": hit_spd})

		var ang: float = _angle[i] + _spin[i] * dt
		_angle[i] = ang
		if supported and v.length_squared() < SLEEP_SPEED_SQ:
			_sleep_timer[i] += dt
			if _sleep_timer[i] >= SLEEP_TIME_REQ:
				_state[i] = STATE_SLEEPING
				_vel[i] = Vector3.ZERO
				_spin[i] = 0.0
				_pos[i] = p
				if pile_idx >= 0:
					_pile_height[pile_idx] = mini(MAX_PILE_PER_CELL, _pile_height[pile_idx] + 1)
					_settled_cell[i] = pile_idx
				var flat_b := Basis(Vector3.UP, ang) * _scale[i]
				_write_buffer_slot(i, flat_b, p, _color[i])
				sleep_n += 1
				continue
		else:
			_sleep_timer[i] = 0.0

		_pos[i] = p
		_vel[i] = v
		_write_buffer_slot(i, Basis(_axis[i], ang) * _scale[i], p, _color[i])
		active_n += 1

	_active_count = active_n
	_sleeping_count = sleep_n
	return bounces
