class_name ArenaCamera
extends RefCounted

## Over-the-shoulder arena camera controller.
## Handles spring-arm collision hysteresis, lateral micro-kick, capped FOV punch,
## live-shop framing pan, title diorama orbit, and crosshair voxel raycasting.

const CAM_BASE_FOV: float = 70.0
const CAM_SHOULDER_RIGHT: float = 1.05
const CAM_SHOULDER_UP: float = 1.35
const CAM_DIST_NORMAL: float = 6.20
const CAM_DIST_DASH: float = 6.50
const CAM_PROBE_STEP: float = 0.24
const CAM_COLLISION_PAD: float = 0.26
const CAM_WALL_LIMIT_X: float = 15.8
const CAM_WALL_MIN_Y: float = 1.2
const CAM_WALL_MAX_Z: float = 12.0
const CAM_MAX_KICK_OFFSET: float = 0.14
const CAM_MAX_EXTRA_FOV: float = 2.0

const TITLE_CAM_POS: Vector3 = Vector3(0.0, 14.5, 19.5)
const TITLE_CAM_TARGET: Vector3 = Vector3(0.0, 7.0, -24.0)
const MANAGER_BLEND_DUR: float = 0.45
const MANAGER_CAM_FOV: float = 56.0

var _camera: Camera3D = null
var _trauma: float = 0.0
var _fov_punch: float = 0.0
var _cam_kick: Vector3 = Vector3.ZERO
var _cam_kick_vel: Vector3 = Vector3.ZERO
var _impact_resp_dir: Vector3 = Vector3.ZERO
var _impact_resp_strength: float = 0.0
var _impact_resp_elapsed: float = 0.0
var _impact_resp_dur: float = 0.0
var _cam_smooth_dist: float = CAM_DIST_NORMAL
var _cam_spring_dist: float = CAM_DIST_NORMAL
var _cam_initialized: bool = false
var _shop_open: bool = false
var _shop_pan_t: float = 0.0
var _shake_scale: float = 1.0
var _photo_mode: bool = false
var _photo_pos: Vector3 = Vector3.ZERO
var _photo_yaw: float = 0.0
var _photo_pitch: float = 0.0
var _saved_ots_transform: Transform3D = Transform3D.IDENTITY
var _saved_ots_fov: float = CAM_BASE_FOV
var _photo_min: Vector3 = Vector3(-28.0, 0.8, -68.0)
var _photo_max: Vector3 = Vector3(28.0, 34.0, 22.0)
var _trailer_mode: bool = false
var _trailer_time: float = 0.0
var _intro_active: bool = false
var _intro_elapsed: float = 0.0
var _intro_dur: float = 2.4
var _intro_p0: Vector3 = Vector3(-11.0, 11.0, 2.0)
var _intro_p1: Vector3 = Vector3(0.0, 12.6, -1.0)
var _intro_p2: Vector3 = Vector3(9.0, 9.2, 1.0)
var _intro_look: Vector3 = Vector3(0.0, 6.0, -16.0)
var _manager_mode: bool = false
var _manager_blend: float = 0.0
var _reduced_motion: bool = false
var _rng := RandomNumberGenerator.new()


func setup(camera: Camera3D) -> void:
	_rng.randomize()
	_camera = camera
	if _camera == null:
		return
	_camera.fov = CAM_BASE_FOV
	_camera.near = 0.15
	_camera.far = 220.0
	_camera.look_at_from_position(TITLE_CAM_POS, TITLE_CAM_TARGET, Vector3.UP)
	_camera.current = true


func reset_for_sim(sim: GameSim) -> void:
	_trauma = 0.0
	_fov_punch = 0.0
	_cam_kick = Vector3.ZERO
	_cam_kick_vel = Vector3.ZERO
	_impact_resp_dir = Vector3.ZERO
	_impact_resp_strength = 0.0
	_impact_resp_elapsed = 0.0
	_impact_resp_dur = 0.0
	_intro_active = false
	_intro_elapsed = 0.0
	if sim == null or sim.phase == VoxelTypes.GamePhase.TITLE or not _cam_initialized:
		_cam_smooth_dist = CAM_DIST_NORMAL
		_cam_spring_dist = CAM_DIST_NORMAL


func set_shop_open(open: bool) -> void:
	_shop_open = open


func set_camera_shake_scale(scale_val: float) -> void:
	_shake_scale = clampf(scale_val, 0.0, 1.0)


func set_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled


func set_manager_mode(enabled: bool, instant: bool = false) -> void:
	_manager_mode = enabled
	if instant or _reduced_motion:
		_manager_blend = 1.0 if enabled else 0.0


func is_manager_mode() -> bool:
	return _manager_mode


func get_manager_blend() -> float:
	return _manager_blend


func set_photo_mode(enabled: bool, grid: VoxelGrid = null) -> void:
	if _camera == null:
		_photo_mode = enabled
		return
	if enabled == _photo_mode:
		return
	if enabled:
		_intro_active = false
		if _trailer_mode:
			_trailer_mode = false
		else:
			_saved_ots_transform = _camera.global_transform
			_saved_ots_fov = _camera.fov
		_photo_pos = _camera.global_position
		var fwd: Vector3 = (-_camera.global_basis.z).normalized()
		_photo_yaw = atan2(-fwd.x, -fwd.z)
		_photo_pitch = clampf(asin(clampf(fwd.y, -0.99, 0.99)), deg_to_rad(-82.0), deg_to_rad(82.0))
		if grid != null:
			_photo_min = Vector3(grid.court_min.x - 10.0, 0.7, grid.court_min.z - 10.0)
			_photo_max = Vector3(grid.court_max.x + 10.0, grid.court_max.y + 18.0, grid.court_max.z + 14.0)
		_photo_mode = true
	else:
		_photo_mode = false
		_camera.global_transform = _saved_ots_transform
		_camera.fov = _saved_ots_fov


func is_photo_mode() -> bool:
	return _photo_mode


func set_trailer_mode(enabled: bool) -> void:
	if _camera == null:
		_trailer_mode = enabled
		return
	if enabled == _trailer_mode:
		return
	if enabled:
		_intro_active = false
		if _photo_mode:
			_photo_mode = false
		else:
			_saved_ots_transform = _camera.global_transform
			_saved_ots_fov = _camera.fov
		_trailer_time = 0.0
		_trailer_mode = true
	else:
		_trailer_mode = false
		_camera.global_transform = _saved_ots_transform
		_camera.fov = _saved_ots_fov


func is_trailer_mode() -> bool:
	return _trailer_mode


func start_stage_intro_sweep(grid: VoxelGrid, duration_sec: float = 2.4, reduced_motion: bool = false) -> bool:
	if _camera == null or reduced_motion or _photo_mode or _trailer_mode or duration_sec <= 0.05:
		_intro_active = false
		return false
	var cx: float = 0.0
	var cy: float = 6.2
	var cz: float = -16.0
	var span_x: float = 10.5
	if grid != null:
		var cmin: Vector3 = grid.court_min
		var cmax: Vector3 = grid.court_max
		cx = (cmin.x + cmax.x) * 0.5
		cz = lerpf(cmin.z, cmax.z, 0.34)
		cy = clampf(cmax.y * 0.42, 4.2, 11.0)
		span_x = clampf((cmax.x - cmin.x) * 0.46, 7.5, 16.5)
	_intro_look = Vector3(cx, cy, cz)
	_intro_p0 = Vector3(cx - span_x, cy + 4.8, cz + 17.5)
	_intro_p1 = Vector3(cx, cy + 6.4, cz + 14.5)
	_intro_p2 = Vector3(cx + span_x * 0.78, cy + 3.2, cz + 16.0)
	_intro_dur = clampf(duration_sec, 0.4, 5.0)
	_intro_elapsed = 0.0
	_intro_active = true
	return true


func cancel_stage_intro_sweep() -> void:
	_intro_active = false
	_intro_elapsed = 0.0


func is_intro_sweep_active() -> bool:
	return _intro_active


func get_intro_sweep_progress() -> float:
	if not _intro_active or _intro_dur <= 0.0:
		return 1.0
	return clampf(_intro_elapsed / _intro_dur, 0.0, 1.0)


func step_trailer_camera(dt: float, sim: GameSim = null) -> void:
	if not _trailer_mode or _camera == null:
		return
	var step_dt: float = clampf(dt, 0.0, 0.1)
	_trailer_time += step_dt

	var target := Vector3(0.0, 7.2, -23.0)
	if sim != null and sim.grid != null:
		var g: VoxelGrid = sim.grid
		target.x = (g.court_min.x + g.court_max.x) * 0.5
		target.z = lerpf(g.court_min.z, g.court_max.z, 0.36)
		target.y = 6.6 + sin(_trailer_time * 0.41) * 1.35
	if sim != null and not sim.balls.is_empty():
		var sum_pos := Vector3.ZERO
		var active_balls: int = 0
		for b: VoxelTypes.BallState in sim.balls:
			if b != null and b.active:
				sum_pos += b.pos
				active_balls += 1
		if active_balls > 0:
			var centroid: Vector3 = sum_pos / float(active_balls)
			centroid.x = clampf(centroid.x, -12.0, 12.0)
			centroid.y = clampf(centroid.y, 3.0, 16.0)
			centroid.z = clampf(centroid.z, -42.0, 2.0)
			target = target.lerp(centroid, 0.22)

	var yaw: float = sin(_trailer_time * 0.27) * 0.96 + sin(_trailer_time * 0.11) * 0.20
	var dist: float = 24.5 + sin(_trailer_time * 0.39) * 6.8
	var height: float = 11.2 + cos(_trailer_time * 0.31) * 4.2
	var cam_pos := Vector3(
		target.x + sin(yaw) * dist,
		maxf(3.2, target.y + height - 5.5),
		target.z + cos(yaw) * dist
	)
	_camera.look_at_from_position(cam_pos, target, Vector3.UP)
	_camera.fov = 56.0 + sin(_trailer_time * 0.33) * 3.5


func step_photo_camera(dt: float, move_vec: Vector3, look_delta: Vector2, fast: bool) -> void:
	if not _photo_mode or _camera == null:
		return
	var step_dt: float = clampf(dt, 0.0, 0.1)
	_photo_yaw -= look_delta.x
	_photo_pitch = clampf(_photo_pitch - look_delta.y, deg_to_rad(-85.0), deg_to_rad(85.0))
	var cam_b: Basis = Basis(Vector3.UP, _photo_yaw) * Basis(Vector3.RIGHT, _photo_pitch)
	var m: Vector3 = move_vec
	if m.length_squared() > 1.0:
		m = m.normalized()
	var spd: float = 26.0 if fast else 12.5
	var delta_p: Vector3 = (cam_b.x * m.x + Vector3.UP * m.y + cam_b.z * m.z) * (spd * step_dt)
	_photo_pos = Vector3(
		clampf(_photo_pos.x + delta_p.x, _photo_min.x, _photo_max.x),
		clampf(_photo_pos.y + delta_p.y, _photo_min.y, _photo_max.y),
		clampf(_photo_pos.z + delta_p.z, _photo_min.z, _photo_max.z)
	)
	_camera.global_position = _photo_pos
	_camera.global_basis = cam_b


func add_trauma(amount: float) -> void:
	_trauma = minf(1.0, _trauma + maxf(0.0, amount))


func add_fov_punch(deg: float) -> void:
	_fov_punch = maxf(_fov_punch, deg)


func apply_lateral_kick(source_pos: Vector3, strength: float) -> void:
	if _camera == null or _shake_scale <= 0.001:
		return
	# Lateral/vertical micro-kick only (no backward +Z offset).
	var cam_b: Basis = _camera.global_basis
	var to_src: Vector3 = source_pos - _camera.global_position
	var lat_x: float = clampf(to_src.dot(cam_b.x) * 0.15, -1.0, 1.0)
	if absf(lat_x) < 0.2:
		lat_x = 0.65 if (_rng.randf() > 0.5) else -0.65
	var lat_y: float = clampf(0.35 + to_src.dot(cam_b.y) * 0.08, -0.6, 0.8)
	var lateral_dir: Vector3 = (cam_b.x * lat_x + cam_b.y * lat_y).normalized()
	_cam_kick_vel += lateral_dir * (clampf(strength * _shake_scale, 0.0, 0.18) * 12.0)


func trigger_major_impact_response(world_pos: Vector3, strength: float = 1.0, duration_sec: float = 0.20) -> void:
	if _camera == null or _shake_scale <= 0.001:
		return
	var cam_b: Basis = _camera.global_basis
	var to_src: Vector3 = world_pos - _camera.global_position
	var lat_x: float = clampf(-to_src.dot(cam_b.x) * 0.14, -1.0, 1.0)
	if absf(lat_x) < 0.22:
		lat_x = 0.55 if (_rng.randf() > 0.5) else -0.55
	var lat_y: float = clampf(-0.48 - to_src.dot(cam_b.y) * 0.06, -0.85, -0.25)
	_impact_resp_dir = (cam_b.x * lat_x + cam_b.y * lat_y).normalized()
	_impact_resp_strength = clampf(strength, 0.15, 1.5) * _shake_scale
	_impact_resp_elapsed = 0.0
	_impact_resp_dur = clampf(duration_sec, 0.15, 0.25)


func get_impact_response_offset() -> Vector3:
	if _impact_resp_dur <= 0.0 or _impact_resp_elapsed >= _impact_resp_dur or _shake_scale <= 0.001:
		return Vector3.ZERO
	var u: float = clampf(_impact_resp_elapsed / _impact_resp_dur, 0.0, 1.0)
	var env: float = sin(u * PI) * exp(-u * 2.0) * (1.0 - 0.16 * sin(u * TAU))
	return _impact_resp_dir * (_impact_resp_strength * 0.26 * env)


func update(
	sim: GameSim,
	player_rig: PlayerRig,
	time_elapsed: float,
	dt: float,
	cin_pullback: float = 0.0,
	cin_yaw: float = 0.0,
	cin_pitch: float = 0.0
) -> void:
	if _camera == null or sim == null:
		return
	if _photo_mode or _trailer_mode:
		if player_rig != null:
			player_rig.set_camera_distance_fade(1.0)
		return

	if _trauma > 0.0:
		_trauma = maxf(0.0, _trauma - dt * 2.6)
	if _fov_punch > 0.0:
		_fov_punch = maxf(0.0, _fov_punch * exp(-dt * 7.5))
		if _fov_punch < 0.01:
			_fov_punch = 0.0
	if _impact_resp_dur > 0.0:
		_impact_resp_elapsed += dt
		if _impact_resp_elapsed >= _impact_resp_dur:
			_impact_resp_dur = 0.0
			_impact_resp_elapsed = 0.0
			_impact_resp_strength = 0.0

	# Critically-damped lateral-only micro-kick spring (clamped <= 0.14 u).
	if _cam_kick.length_squared() > 1e-6 or _cam_kick_vel.length_squared() > 1e-6:
		var k_force: Vector3 = -_cam_kick * 180.0 - _cam_kick_vel * 26.0
		_cam_kick_vel += k_force * dt
		_cam_kick += _cam_kick_vel * dt
		if _cam_kick.length_squared() > CAM_MAX_KICK_OFFSET * CAM_MAX_KICK_OFFSET:
			_cam_kick = _cam_kick.normalized() * CAM_MAX_KICK_OFFSET
		if _cam_kick.length_squared() < 1e-6 and _cam_kick_vel.length_squared() < 1e-5:
			_cam_kick = Vector3.ZERO
			_cam_kick_vel = Vector3.ZERO

	# Wide diorama camera only on TITLE screen.
	if sim.phase == VoxelTypes.GamePhase.TITLE or sim.player == null or sim.player.state == null:
		var sway_x: float = sin(time_elapsed * 0.35) * 2.2
		var sway_y: float = cos(time_elapsed * 0.25) * 0.45
		_camera.look_at_from_position(TITLE_CAM_POS + Vector3(sway_x, sway_y, 0.0), TITLE_CAM_TARGET, Vector3.UP)
		_camera.fov = lerpf(_camera.fov, 58.0, clampf(dt * 8.0, 0.0, 1.0))
		if player_rig != null:
			player_rig.set_camera_distance_fade(1.0)
		return

	_cam_initialized = true
	var p: VoxelTypes.PlayerState = sim.player.state
	var vis_player: Vector3 = p.pos
	if sim.phase == VoxelTypes.GamePhase.PLAYING and sim.hitstop_timer <= 0.0:
		var frac: float = clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
		vis_player = p.prev_pos.lerp(p.pos, frac)

	# Smooth gentle dash shift (6.20 -> 6.50 over ~0.25s) + Live-Shop Camera Pan
	var target_shop_t: float = 1.0 if _shop_open else 0.0
	_shop_pan_t = lerpf(_shop_pan_t, target_shop_t, clampf(dt * 8.0, 0.0, 1.0))

	var target_dist: float = CAM_DIST_DASH if p.dashing else CAM_DIST_NORMAL
	target_dist += _shop_pan_t * 2.2 + clampf(cin_pullback, 0.0, 3.5)
	_cam_smooth_dist = lerpf(_cam_smooth_dist, target_dist, clampf(dt * 5.2, 0.0, 1.0))

	# Over-the-shoulder basis built cleanly from player aim_yaw & aim_pitch + shop/cinematic offsets
	var shop_yaw_off: float = deg_to_rad(-10.0) * _shop_pan_t + cin_yaw
	var shop_pitch_off: float = deg_to_rad(-4.5) * _shop_pan_t + cin_pitch
	var cam_basis: Basis = Basis(Vector3.UP, p.aim_yaw + shop_yaw_off) * Basis(Vector3.RIGHT, p.aim_pitch + shop_pitch_off)
	var shoulder_pivot: Vector3 = vis_player + Vector3(0.0, 1.38, 0.0)
	var ideal_offset: Vector3 = (
		cam_basis.x * (CAM_SHOULDER_RIGHT + _shop_pan_t * 1.4)
		+ Vector3.UP * (CAM_SHOULDER_UP + _shop_pan_t * 1.45 + clampf(cin_pullback, 0.0, 3.5) * 0.28)
		+ cam_basis.z * _cam_smooth_dist
	)

	var safe_cam: Vector3 = _sweep_spring_arm_smooth(sim.grid, shoulder_pivot, ideal_offset, dt)
	var target_mgr: float = 1.0 if _manager_mode else 0.0
	if _reduced_motion:
		_manager_blend = target_mgr
	elif not is_equal_approx(_manager_blend, target_mgr):
		var step_b: float = clampf(dt / MANAGER_BLEND_DUR, 0.0, 1.0)
		_manager_blend = move_toward(_manager_blend, target_mgr, step_b)

	# Harmonic lateral/rotational micro-trauma only (scaled by camera_shake_scale).
	var shake: float = _trauma * _trauma * _shake_scale
	var shake_off := Vector3.ZERO
	var roll_shake: float = 0.0
	if shake > 1e-4:
		var sx: float = sin(time_elapsed * 47.0) + 0.5 * sin(time_elapsed * 73.0)
		var sy: float = cos(time_elapsed * 53.0) + 0.5 * cos(time_elapsed * 81.0)
		shake_off = (cam_basis.x * sx * 0.13 + cam_basis.y * sy * 0.10) * shake
		roll_shake = sin(time_elapsed * 61.0) * 0.015 * shake

	# Strip any accidental Z component from _cam_kick and impact response in current camera space
	var kick_lateral: Vector3 = (_cam_kick - cam_basis.z * _cam_kick.dot(cam_basis.z)) * _shake_scale
	var imp_raw: Vector3 = get_impact_response_offset()
	var imp_lateral: Vector3 = imp_raw - cam_basis.z * imp_raw.dot(cam_basis.z)
	var slugger_pos: Vector3 = safe_cam + shake_off + kick_lateral + imp_lateral
	var slugger_basis: Basis = cam_basis * Basis(Vector3.BACK, roll_shake)

	var dash_fov: float = 0.75 if p.dashing else 0.0
	var meteor_fov: float = 0.65 if (sim.ball != null and sim.ball.meteor) else 0.0
	var extra_fov: float = minf(_fov_punch + dash_fov + meteor_fov, CAM_MAX_EXTRA_FOV)
	var target_fov: float = CAM_BASE_FOV + extra_fov

	var final_pos: Vector3 = slugger_pos
	var final_basis: Basis = slugger_basis
	if _manager_blend > 0.0001:
		var mgr_pose: Dictionary = _compute_manager_pose(sim)
		var ease_m: float = (1.0 - pow(1.0 - _manager_blend, 3.0)) if _manager_mode else (_manager_blend * _manager_blend * _manager_blend)
		final_pos = slugger_pos.lerp(mgr_pose["pos"], ease_m)
		final_basis = slugger_basis.slerp(mgr_pose["basis"], ease_m)
		target_fov = lerpf(target_fov, float(mgr_pose["fov"]), ease_m)

	if _intro_active:
		_apply_intro_sweep_frame(final_pos, final_basis, player_rig, dt)
		return

	_camera.global_position = final_pos
	_camera.global_basis = final_basis

	# Proximity Bayer dither fade if camera compresses close to character
	if player_rig != null:
		if _manager_blend >= 0.45:
			player_rig.set_camera_distance_fade(1.0)
		else:
			var torso_dist: float = _camera.global_position.distance_to(vis_player + Vector3(0.0, 1.15, 0.0))
			var fade_alpha: float = clampf((torso_dist - 1.1) / 1.1, 0.18, 1.0)
			player_rig.set_camera_distance_fade(fade_alpha)

	if absf(_camera.fov - target_fov) > 0.01:
		_camera.fov = lerpf(_camera.fov, target_fov, clampf(dt * 8.5, 0.0, 1.0))
	else:
		_camera.fov = target_fov


func compute_crosshair_world_point(sim: GameSim) -> Vector3:
	if _camera == null:
		return Vector3(0.0, 6.0, -30.0)

	var origin: Vector3 = _camera.global_position
	var dir: Vector3 = (-_camera.global_basis.z).normalized()
	var fallback: Vector3 = origin + dir * 72.0
	if sim == null or sim.grid == null:
		return fallback

	var grid: VoxelGrid = sim.grid
	var step_len: float = VoxelTypes.GRID_VOXEL_SIZE * 0.85
	var max_dist: float = 96.0
	var dist: float = 1.5
	while dist <= max_dist:
		var p: Vector3 = origin + dir * dist
		var cell: Vector3i = grid.world_to_cell(p)
		if grid.in_bounds(cell.x, cell.y, cell.z) and grid.is_solid(cell.x, cell.y, cell.z):
			return p
		if p.y < 0.0:
			return Vector3(p.x, 0.0, p.z)
		dist += step_len

	return fallback


func screen_to_strike_plane(vp: Viewport, screen_pos: Vector2) -> Vector2:
	if _camera == null or vp == null or vp.get_visible_rect().size.length_squared() < 1.0:
		return Vector2(0.0, 4.5)
	var origin: Vector3 = _camera.project_ray_origin(screen_pos)
	var dir: Vector3 = _camera.project_ray_normal(screen_pos)
	var strike_plane := Plane(Vector3.BACK, VoxelTypes.STRIKE_Z)
	var hit: Variant = strike_plane.intersects_ray(origin, dir)
	if hit == null:
		return Vector2(0.0, 4.5)
	var hit_pos: Vector3 = hit
	return Vector2(
		clampf(hit_pos.x, VoxelTypes.BAT_MIN_X, VoxelTypes.BAT_MAX_X),
		clampf(hit_pos.y, VoxelTypes.BAT_MIN_Y, VoxelTypes.BAT_MAX_Y)
	)


func _sweep_spring_arm_smooth(grid: VoxelGrid, from_pt: Vector3, ideal_offset: Vector3, dt: float) -> Vector3:
	var ideal_len: float = ideal_offset.length()
	if ideal_len < 0.05:
		return from_pt + ideal_offset
	var dir: Vector3 = ideal_offset / ideal_len

	var min_x: float = -CAM_WALL_LIMIT_X
	var max_x: float = CAM_WALL_LIMIT_X
	var min_z: float = VoxelTypes.COURT_MIN.z + CAM_COLLISION_PAD
	var max_z: float = CAM_WALL_MAX_Z
	if grid != null:
		var cmin: Vector3 = grid.court_min
		var cmax: Vector3 = grid.court_max
		min_x = minf(cmin.x - 1.2, -10.0)
		max_x = maxf(cmax.x + 1.2, 10.0)
		min_z = cmin.z + CAM_COLLISION_PAD
		max_z = maxf(cmax.z + 3.0, 9.5)

	var ignore_low_y: float = VoxelTypes.APRON_GROUND_Y + 1.2
	var safe_len: float = ideal_len
	var d: float = CAM_PROBE_STEP
	while d <= ideal_len:
		var p: Vector3 = from_pt + dir * d
		if p.x < min_x or p.x > max_x or p.z < min_z or p.z > max_z:
			safe_len = maxf(1.35, d - CAM_PROBE_STEP)
			break
		if grid != null and p.y > ignore_low_y:
			var cell: Vector3i = grid.world_to_cell(p)
			if grid.in_bounds(cell.x, cell.y, cell.z) and grid.is_solid(cell.x, cell.y, cell.z):
				safe_len = maxf(1.35, d - CAM_PROBE_STEP)
				break
		d += CAM_PROBE_STEP

	var rate: float = 11.0 if safe_len < _cam_spring_dist else 5.0
	_cam_spring_dist = lerpf(_cam_spring_dist, safe_len, clampf(dt * rate, 0.0, 1.0))
	var final_p: Vector3 = from_pt + dir * _cam_spring_dist
	final_p.x = clampf(final_p.x, min_x, max_x)
	final_p.z = clampf(final_p.z, min_z, max_z)
	var end_gy: float = _sample_ground_y_safe(grid, final_p.x, final_p.z, final_p.y + 0.5)
	var end_min_y: float = maxf(CAM_WALL_MIN_Y, end_gy + 0.45)
	if final_p.y < end_min_y:
		final_p.y = end_min_y
	return final_p


static func _sample_ground_y_safe(grid: VoxelGrid, wx: float, wz: float, max_y: float) -> float:
	if grid != null:
		return grid.sample_ground_y(wx, wz, max_y)
	return VoxelTypes.APRON_GROUND_Y if wz >= VoxelTypes.FORECOURT_Z else 0.0


func _compute_manager_pose(sim: GameSim) -> Dictionary:
	var plot_tier: int = 2
	var cx: float = 0.0
	var cz: float = -12.0
	if sim != null and sim.grid != null:
		plot_tier = sim.grid.plot_tier
		cx = (sim.grid.court_min.x + sim.grid.court_max.x) * 0.5
		cz = lerpf(sim.grid.court_min.z, sim.grid.court_max.z, 0.44)
	var tf: float = clampf(float(plot_tier) / 3.0, 0.0, 1.0)
	var cam_pos := Vector3(
		cx - lerpf(9.5, 13.0, tf),
		lerpf(16.5, 23.5, tf),
		lerpf(15.5, 22.0, tf)
	)
	var look_target := Vector3(
		cx + lerpf(5.4, 7.4, tf),
		lerpf(4.8, 6.8, tf),
		cz
	)
	var look_dir: Vector3 = (look_target - cam_pos).normalized()
	return {
		"pos": cam_pos,
		"basis": Basis.looking_at(look_dir, Vector3.UP),
		"fov": MANAGER_CAM_FOV,
	}


func _apply_intro_sweep_frame(safe_cam: Vector3, cam_basis: Basis, player_rig: PlayerRig, dt: float) -> void:
	_intro_elapsed += clampf(dt, 0.0, 0.1)
	var u: float = clampf(_intro_elapsed / maxf(0.1, _intro_dur), 0.0, 1.0)
	if u < 0.68:
		var t: float = u / 0.68
		var s: float = t * t * (3.0 - 2.0 * t)
		var omt: float = 1.0 - s
		var pos: Vector3 = omt * omt * _intro_p0 + 2.0 * omt * s * _intro_p1 + s * s * _intro_p2
		_camera.look_at_from_position(pos, _intro_look, Vector3.UP)
		_camera.fov = lerpf(60.0, 63.0, s)
	else:
		var t: float = clampf((u - 0.68) / 0.32, 0.0, 1.0)
		var s: float = t * t * (3.0 - 2.0 * t)
		_camera.global_position = _intro_p2.lerp(safe_cam, s)
		var look_dir: Vector3 = (_intro_look - _intro_p2).normalized()
		var start_basis: Basis = Basis.looking_at(look_dir, Vector3.UP)
		_camera.global_basis = start_basis.slerp(cam_basis, s)
		_camera.fov = lerpf(63.0, CAM_BASE_FOV, s)
	if player_rig != null:
		player_rig.set_camera_distance_fade(1.0)
	if u >= 1.0:
		_intro_active = false
