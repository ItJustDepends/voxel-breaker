class_name PlayerController
extends RefCounted

## Pure deterministic 120 Hz 3rd-person in-arena action-batter controller.
## Handles camera-yaw-relative WASD/stick locomotion, snappy dash/dive, jump + air-slam,
## auto-micro-lunge footwork, and O(1) voxel crater step-up footing with zero Physics3D dependency.

const DEFAULT_SPAWN_POS: Vector3 = VoxelTypes.PLAYER_SPAWN_POS
const AIM_YAW_MIN_RAD: float = -0.9599310886 # -55 deg
const AIM_YAW_MAX_RAD: float = 0.9599310886  # +55 deg
const AIM_PITCH_MIN_RAD: float = -0.4886921906 # -28 deg
const AIM_PITCH_MAX_RAD: float = 0.7330382858  # +42 deg

const JUMP_BUFFER_TIME: float = 0.10
const COYOTE_JUMP_TIME: float = 0.10
const AIR_SLAM_STALL_TIME: float = 0.08
const AIR_LEDGE_CATCH: float = 0.12
const BUNT_SPEED_MULT: float = 0.72
const FOOTPRINT_OFFSET: float = 0.30

var state: VoxelTypes.PlayerState

# Locomotion tuning (Balanced tempo defaults; overridden via apply_tempo)
var run_speed: float = 12.8
var ground_accel: float = 98.0
var ground_decel: float = 118.0
var air_accel: float = 44.0
var dash_speed: float = 26.0
var dash_duration: float = 0.16
var dash_cooldown_time: float = 0.55
var jump_vel: float = 11.4
var gravity: float = 30.0
var player_radius: float = 0.44
var player_height: float = 1.75
var max_step_up: float = VoxelTypes.PLAYER_MAX_STEP_UP
var lunge_duration: float = 0.09
var lunge_max_dist: float = 1.35
var move_speed_mult: float = 1.0

# Dynamic active plot infield bounds (synced from PlotTierSpec on stage expansion)
var infield_min_x: float = VoxelTypes.PLAYER_MIN_X
var infield_max_x: float = VoxelTypes.PLAYER_MAX_X
var infield_min_z: float = VoxelTypes.PLAYER_MIN_Z
var infield_max_z: float = VoxelTypes.PLAYER_MAX_Z

var _move_input: Vector2 = Vector2.ZERO
var _dash_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _lunge_vel: Vector3 = Vector3.ZERO
var _jump_buffer_timer: float = 0.0
var _coyote_jump_timer: float = 0.0
var _air_slam_stall_timer: float = 0.0
var _dash_requested: bool = false


func _init() -> void:
	state = VoxelTypes.PlayerState.new()
	reset(VoxelTypes.PLAYER_SPAWN_POS)


func apply_tempo(tempo: VoxelTypes.TempoConfig) -> void:
	if tempo == null:
		return
	run_speed = tempo.run_speed
	dash_speed = tempo.dash_speed


func set_move_speed_mult(mult: float) -> void:
	move_speed_mult = clampf(mult, 0.5, 2.5)


func set_infield_bounds(min_x: float, max_x: float, min_z: float, max_z: float) -> void:
	infield_min_x = min_x
	infield_max_x = max_x
	infield_min_z = min_z
	infield_max_z = max_z
	if state != null:
		state.pos.x = clampf(state.pos.x, infield_min_x, infield_max_x)
		state.pos.z = clampf(state.pos.z, infield_min_z, infield_max_z)


func reset(pos: Vector3 = VoxelTypes.PLAYER_SPAWN_POS) -> void:
	state.pos = Vector3(
		clampf(pos.x, infield_min_x, infield_max_x),
		maxf(pos.y, VoxelTypes.APRON_GROUND_Y),
		clampf(pos.z, infield_min_z, infield_max_z)
	)
	state.prev_pos = state.pos
	state.vel = Vector3.ZERO
	state.aim_yaw = 0.0
	state.aim_pitch = 0.08
	state.aim_world_point = Vector3(0.0, 6.0, -32.0)
	state.grounded = true
	state.dashing = false
	state.dash_timer = 0.0
	state.dash_cooldown = 0.0
	state.air_slam = false
	state.lunge_timer = 0.0
	state.bunt_held = false
	state.bat_element = VoxelTypes.Element.NONE
	state.bat_elem_swings = 0

	_move_input = Vector2.ZERO
	_dash_dir = Vector3(0.0, 0.0, -1.0)
	_lunge_vel = Vector3.ZERO
	_jump_buffer_timer = 0.0
	_coyote_jump_timer = 0.0
	_air_slam_stall_timer = 0.0
	_dash_requested = false


func set_move_input(move_2d: Vector2) -> void:
	var len_sq: float = move_2d.length_squared()
	if len_sq > 1.0:
		_move_input = move_2d / sqrt(len_sq)
	elif len_sq < 1e-4:
		_move_input = Vector2.ZERO
	else:
		_move_input = move_2d


func set_aim(yaw: float, pitch: float, world_point: Vector3) -> void:
	state.aim_yaw = clampf(yaw, AIM_YAW_MIN_RAD, AIM_YAW_MAX_RAD)
	state.aim_pitch = clampf(pitch, AIM_PITCH_MIN_RAD, AIM_PITCH_MAX_RAD)
	state.aim_world_point = world_point


func set_bunt(active: bool) -> void:
	state.bunt_held = active


func request_jump() -> void:
	_jump_buffer_timer = JUMP_BUFFER_TIME


func request_dash() -> void:
	_dash_requested = true


func reset_dash_cooldown() -> void:
	state.dash_cooldown = 0.0


func trigger_air_slam_stall() -> void:
	if not state.grounded:
		state.air_slam = true
		_air_slam_stall_timer = AIR_SLAM_STALL_TIME
		if state.vel.y < 0.0:
			state.vel.y = 0.0


func trigger_lunge(target_xz: Vector2) -> void:
	var delta := Vector2(target_xz.x - state.pos.x, target_xz.y - state.pos.z)
	var dist_sq: float = delta.length_squared()
	if dist_sq < 0.01:
		return
	var dist: float = sqrt(dist_sq)
	var step_dist: float = minf(dist, lunge_max_dist)
	var dir_2d: Vector2 = delta / dist
	var speed: float = step_dist / maxf(0.01, lunge_duration)
	_lunge_vel = Vector3(dir_2d.x * speed, 0.0, dir_2d.y * speed)
	state.lunge_timer = lunge_duration


func get_forward_xz() -> Vector3:
	return Vector3(-sin(state.aim_yaw), 0.0, -cos(state.aim_yaw))


func get_right_xz() -> Vector3:
	return Vector3(cos(state.aim_yaw), 0.0, -sin(state.aim_yaw))


func get_aim_direction() -> Vector3:
	var cos_p: float = cos(state.aim_pitch)
	return Vector3(
		-sin(state.aim_yaw) * cos_p,
		sin(state.aim_pitch),
		-cos(state.aim_yaw) * cos_p
	).normalized()


func get_strike_center() -> Vector3:
	var fwd: Vector3 = get_forward_xz()
	return Vector3(
		state.pos.x + fwd.x * 0.85,
		state.pos.y + 1.15,
		state.pos.z + fwd.z * 0.85
	)


func get_serve_ball_pos() -> Vector3:
	var fwd: Vector3 = get_forward_xz()
	return Vector3(
		state.pos.x + fwd.x * 1.15,
		state.pos.y + 1.45,
		state.pos.z + fwd.z * 1.15
	)


func freeze_interpolation() -> void:
	state.prev_pos = state.pos


func step(grid: VoxelGrid, dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if dt <= 0.0:
		return events

	state.prev_pos = state.pos

	# Timers
	if _jump_buffer_timer > 0.0:
		_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - dt)
	if _coyote_jump_timer > 0.0:
		_coyote_jump_timer = maxf(0.0, _coyote_jump_timer - dt)
	if state.dash_cooldown > 0.0:
		state.dash_cooldown = maxf(0.0, state.dash_cooldown - dt)
	if _air_slam_stall_timer > 0.0:
		_air_slam_stall_timer = maxf(0.0, _air_slam_stall_timer - dt)
	if state.lunge_timer > 0.0:
		state.lunge_timer = maxf(0.0, state.lunge_timer - dt)

	var fwd: Vector3 = get_forward_xz()
	var right: Vector3 = get_right_xz()

	# Input.get_vector: x = right (+1) / left (-1), y = back (+1) / forward (-1)
	var wish_dir := Vector3(
		right.x * _move_input.x - fwd.x * _move_input.y,
		0.0,
		right.z * _move_input.x - fwd.z * _move_input.y
	)
	var wish_len_sq: float = wish_dir.x * wish_dir.x + wish_dir.z * wish_dir.z
	if wish_len_sq > 1e-6:
		wish_dir /= sqrt(wish_len_sq)
	else:
		wish_dir = Vector3.ZERO

	# Start Dash if requested and off cooldown
	if _dash_requested:
		_dash_requested = false
		if not state.dashing and state.dash_cooldown <= 0.0:
			var eff_dash: float = dash_speed * move_speed_mult
			state.dashing = true
			state.dash_timer = dash_duration
			state.dash_cooldown = dash_cooldown_time
			_dash_dir = wish_dir if wish_len_sq > 1e-6 else fwd
			state.vel.x = _dash_dir.x * eff_dash
			state.vel.z = _dash_dir.z * eff_dash
			if state.vel.y < 0.0:
				state.vel.y *= 0.25
			events.append({
				"type": "player_dash",
				"pos": state.pos,
				"dir": _dash_dir,
			})

	_step_horizontal_velocity(wish_dir, wish_len_sq, dt)

	# Jump (with input buffer + coyote grace)
	if _jump_buffer_timer > 0.0 and (state.grounded or _coyote_jump_timer > 0.0):
		state.vel.y = jump_vel
		state.grounded = false
		state.air_slam = false
		_jump_buffer_timer = 0.0
		_coyote_jump_timer = 0.0
		events.append({
			"type": "player_jump",
			"pos": state.pos,
		})

	# Gravity (paused briefly during Air-Slam hang-time stall)
	if not state.grounded:
		if _air_slam_stall_timer <= 0.0:
			state.vel.y -= gravity * dt
	else:
		state.vel.y = 0.0

	# Integrate horizontal position & clamp to active plot's playable infield
	var next_x: float = clampf(state.pos.x + state.vel.x * dt, infield_min_x, infield_max_x)
	var next_z: float = clampf(state.pos.z + state.vel.z * dt, infield_min_z, infield_max_z)

	# Horizontal voxel wall push-out when venturing into the destructible forecourt
	if grid != null:
		var grid_max_z: float = grid.origin.z + float(grid.depth) * grid.voxel_size
		if next_z <= grid_max_z + player_radius + 0.15:
			var resolved_xz: Vector2 = _resolve_horizontal_voxels(grid, next_x, next_z, state.pos.y)
			next_x = clampf(resolved_xz.x, infield_min_x, infield_max_x)
			next_z = clampf(resolved_xz.y, infield_min_z, infield_max_z)

	# Sample voxel terrain ground height at new footprint (allows smooth crater step-up)
	var prev_grounded: bool = state.grounded
	var step_cap: float = max_step_up if prev_grounded else AIR_LEDGE_CATCH
	var ground_y: float = _sample_footing_y(grid, next_x, next_z, state.pos.y, step_cap)
	var prev_vy: float = state.vel.y
	var next_y: float = state.pos.y + state.vel.y * dt

	if prev_grounded:
		# Stay snapped to terrain on step-ups (<= max_step_up) and gentle step-downs (<= max_step_up)
		var dy: float = ground_y - state.pos.y
		if dy <= max_step_up and dy >= -max_step_up:
			next_y = ground_y
			state.vel.y = 0.0
			state.grounded = true
			_coyote_jump_timer = COYOTE_JUMP_TIME
		elif dy < -max_step_up:
			# Stepped off a deep crater rim -> enter airborne with coyote grace
			state.grounded = false
			_coyote_jump_timer = COYOTE_JUMP_TIME
		else:
			# Step too steep to climb without jumping -> revert horizontal move
			next_x = state.pos.x
			next_z = state.pos.z
			next_y = state.pos.y
			state.vel.x = 0.0
			state.vel.z = 0.0
	else:
		if next_y <= ground_y and state.vel.y <= 0.0:
			next_y = ground_y
			state.vel.y = 0.0
			state.grounded = true
			state.air_slam = false
			_air_slam_stall_timer = 0.0
			_coyote_jump_timer = COYOTE_JUMP_TIME
			if prev_vy < -2.0:
				events.append({
					"type": "player_land",
					"pos": Vector3(next_x, next_y, next_z),
					"impact_speed": absf(prev_vy),
				})

	state.pos = Vector3(next_x, next_y, next_z)
	return events


func _step_horizontal_velocity(wish_dir: Vector3, wish_len_sq: float, dt: float) -> void:
	var eff_run: float = run_speed * move_speed_mult
	var eff_dash: float = dash_speed * move_speed_mult
	if state.dashing:
		state.dash_timer = maxf(0.0, state.dash_timer - dt)
		state.vel.x = _dash_dir.x * eff_dash
		state.vel.z = _dash_dir.z * eff_dash
		if state.dash_timer <= 0.0:
			state.dashing = false
			state.vel.x = _dash_dir.x * eff_run
			state.vel.z = _dash_dir.z * eff_run
	elif state.lunge_timer > 0.0:
		state.vel.x = _lunge_vel.x
		state.vel.z = _lunge_vel.z
	else:
		var max_spd: float = eff_run * (BUNT_SPEED_MULT if state.bunt_held else 1.0)
		var target_vx: float = wish_dir.x * max_spd
		var target_vz: float = wish_dir.z * max_spd
		var accel: float
		if state.grounded:
			accel = ground_accel if wish_len_sq > 1e-6 else ground_decel
		else:
			accel = air_accel if wish_len_sq > 1e-6 else air_accel * 0.35

		var dvx: float = target_vx - state.vel.x
		var dvz: float = target_vz - state.vel.z
		var dv_sq: float = dvx * dvx + dvz * dvz
		var max_dv: float = accel * dt
		if dv_sq <= max_dv * max_dv:
			state.vel.x = target_vx
			state.vel.z = target_vz
		else:
			var scale: float = max_dv / sqrt(dv_sq)
			state.vel.x += dvx * scale
			state.vel.z += dvz * scale


func _sample_column_ground_y(grid: VoxelGrid, wx: float, wz: float, cap_y: float) -> float:
	return grid.sample_ground_y(wx, wz, cap_y)


func _sample_footing_y(grid: VoxelGrid, wx: float, wz: float, ref_y: float, step_cap: float) -> float:
	if grid == null:
		return VoxelTypes.APRON_GROUND_Y
	var grid_max_z: float = grid.origin.z + float(grid.depth) * grid.voxel_size
	if wz > grid_max_z:
		return VoxelTypes.APRON_GROUND_Y

	var cap_y: float = ref_y + step_cap
	var floor_min: float = grid.origin.y + grid.voxel_size
	var best_y: float = _sample_column_ground_y(grid, wx, wz, cap_y)
	if not state.grounded and best_y > cap_y:
		# While airborne, never snap upward to a ledge whose top exceeds our feet + AIR_LEDGE_CATCH
		best_y = _sample_column_ground_y(grid, wx, wz, maxf(floor_min, ref_y - grid.voxel_size))

	var h0: float = _sample_column_ground_y(grid, wx - FOOTPRINT_OFFSET, wz - FOOTPRINT_OFFSET, cap_y)
	var h1: float = _sample_column_ground_y(grid, wx + FOOTPRINT_OFFSET, wz - FOOTPRINT_OFFSET, cap_y)
	var h2: float = _sample_column_ground_y(grid, wx - FOOTPRINT_OFFSET, wz + FOOTPRINT_OFFSET, cap_y)
	var h3: float = _sample_column_ground_y(grid, wx + FOOTPRINT_OFFSET, wz + FOOTPRINT_OFFSET, cap_y)

	if h0 <= cap_y and h0 > best_y:
		best_y = h0
	if h1 <= cap_y and h1 > best_y:
		best_y = h1
	if h2 <= cap_y and h2 > best_y:
		best_y = h2
	if h3 <= cap_y and h3 > best_y:
		best_y = h3
	return maxf(best_y, floor_min)


func _resolve_horizontal_voxels(grid: VoxelGrid, wx: float, wz: float, foot_y: float) -> Vector2:
	var vs: float = grid.voxel_size
	var inv_vs: float = 1.0 / vs
	var orig: Vector3 = grid.origin
	var gw: int = grid.width
	var gh: int = grid.height
	var gd: int = grid.depth
	var stride_z: int = gw * gh
	var mats: PackedByteArray = grid.materials
	var r: float = player_radius

	var min_y: int = maxi(0, int(floor((foot_y + max_step_up + 0.02 - orig.y) * inv_vs)))
	var max_y: int = mini(gh - 1, int(floor((foot_y + player_height - 0.05 - orig.y) * inv_vs)))
	if min_y > max_y:
		return Vector2(wx, wz)

	var px: float = wx
	var pz: float = wz
	var min_x: int = maxi(0, int(floor((px - r - orig.x) * inv_vs)))
	var max_x: int = mini(gw - 1, int(floor((px + r - orig.x) * inv_vs)))
	var min_z: int = maxi(0, int(floor((pz - r - orig.z) * inv_vs)))
	var max_z: int = mini(gd - 1, int(floor((pz + r - orig.z) * inv_vs)))

	if min_x > max_x or min_z > max_z:
		return Vector2(px, pz)

	for cz: int in range(min_z, max_z + 1):
		var z_off: int = cz * stride_z
		var vz_min: float = orig.z + float(cz) * vs
		var vz_max: float = vz_min + vs
		for cx: int in range(min_x, max_x + 1):
			var blocked: bool = false
			for cy: int in range(min_y, max_y + 1):
				if mats[z_off + cy * gw + cx] != 0:
					blocked = true
					break
			if not blocked:
				continue

			var vx_min: float = orig.x + float(cx) * vs
			var vx_max: float = vx_min + vs
			var near_x: float = clampf(px, vx_min, vx_max)
			var near_z: float = clampf(pz, vz_min, vz_max)
			var dx: float = px - near_x
			var dz: float = pz - near_z
			var d_sq: float = dx * dx + dz * dz
			if d_sq < r * r:
				if d_sq > 1e-6:
					var d: float = sqrt(d_sq)
					var push: float = r - d
					px += (dx / d) * push
					pz += (dz / d) * push
				else:
					# Center inside cell -> push back toward +Z (infield)
					pz = vz_max + r

	return Vector2(px, pz)
