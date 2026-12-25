class_name DestructionCinematics
extends RefCounted

## Bounded destruction cinematics controller for ArenaController & ArenaCamera.
## Manages final-core slow-motion (0.28x for 0.28s), sweet-spot/charge hitstop (25-45ms),
## bounded collapse camera pullback (<= +3.5u on >=120 voxels) & rare dramatic angle (>=350 voxels),
## automatic 70% farm-repeat shortening, skip-on-input, and cinematics_enabled toggle.

const COLLAPSE_PULLBACK_MIN_VOXELS: int = 120
const COLLAPSE_EPIC_MIN_VOXELS: int = 350
const MAX_COLLAPSE_PULLBACK: float = 3.5
const FINAL_CORE_SLOWMO_SCALE: float = 0.28
const FINAL_CORE_SLOWMO_DUR: float = 0.28
const FINISHER_SLOWMO_SCALE: float = 0.35
const FINISHER_SLOWMO_DUR: float = 0.55
const FARM_CINEMATIC_SCALE: float = 0.30
const HITSTOP_ORDINARY_DUR: float = 0.028
const HITSTOP_HEAVY_DUR: float = 0.064
const HITSTOP_HEAT_DECAY: float = 0.55

var cinematics_enabled: bool = true

var _slowmo_remaining: float = 0.0
var _hitstop_remaining: float = 0.0
var _hitstop_heat: float = 0.0
var _pullback_timer: float = 0.0
var _pullback_duration: float = 1.0
var _pullback_target: float = 0.0
var _pullback_current: float = 0.0
var _yaw_target: float = 0.0
var _yaw_current: float = 0.0
var _pitch_target: float = 0.0
var _pitch_current: float = 0.0
var _dramatic_side: float = 1.0
var _time_scale_owned: bool = false


func set_cinematics_enabled(enabled: bool) -> void:
	cinematics_enabled = enabled
	if not cinematics_enabled:
		reset()


func reset() -> void:
	_slowmo_remaining = 0.0
	_hitstop_remaining = 0.0
	_hitstop_heat = 0.0
	_pullback_timer = 0.0
	_pullback_target = 0.0
	_pullback_current = 0.0
	_yaw_target = 0.0
	_yaw_current = 0.0
	_pitch_target = 0.0
	_pitch_current = 0.0
	_restore_time_scale()


func skip_active_cinematic() -> void:
	_slowmo_remaining = 0.0
	_hitstop_remaining = 0.0
	_hitstop_heat = 0.0
	_pullback_timer = 0.0
	_pullback_target = 0.0
	_yaw_target = 0.0
	_pitch_target = 0.0
	_restore_time_scale()


func is_active() -> bool:
	return _slowmo_remaining > 0.0 or _hitstop_remaining > 0.0 or _pullback_timer > 0.0


func trigger_final_core_slowmo(is_farm_repeat: bool = false) -> bool:
	if not cinematics_enabled:
		return false
	var mult: float = FARM_CINEMATIC_SCALE if is_farm_repeat else 1.0
	_slowmo_remaining = maxf(_slowmo_remaining, FINAL_CORE_SLOWMO_DUR * mult)
	_apply_time_scale(FINAL_CORE_SLOWMO_SCALE)
	return true


func trigger_finisher_climax(is_farm_repeat: bool = false) -> bool:
	if not cinematics_enabled:
		return false
	var mult: float = FARM_CINEMATIC_SCALE if is_farm_repeat else 1.0
	_slowmo_remaining = maxf(_slowmo_remaining, FINISHER_SLOWMO_DUR * mult)
	_apply_time_scale(FINISHER_SLOWMO_SCALE)
	_pullback_target = MAX_COLLAPSE_PULLBACK
	_pullback_duration = 1.45 * mult
	_pullback_timer = maxf(_pullback_timer, _pullback_duration)
	_pitch_target = deg_to_rad(-3.6)
	_dramatic_side = -_dramatic_side
	_yaw_target = deg_to_rad(10.5 * _dramatic_side)
	return true


func trigger_hitstop(duration_sec: float = 0.032, is_farm_repeat: bool = false) -> bool:
	return trigger_tapered_hitstop(duration_sec, 1, false, is_farm_repeat, false) > 0.0


func trigger_tapered_hitstop(
	base_dur: float,
	active_balls: int = 1,
	is_automated: bool = false,
	is_farm: bool = false,
	reduced_motion: bool = false
) -> float:
	if not cinematics_enabled or _slowmo_remaining > 0.0 or is_automated or reduced_motion or active_balls >= 8:
		return 0.0
	var ball_scale: float = 1.0 if active_balls <= 2 else (0.55 if active_balls <= 5 else 0.25)
	var heat_scale: float = clampf(1.0 - _hitstop_heat * 0.45, 0.25, 1.0)
	var farm_scale: float = FARM_CINEMATIC_SCALE if is_farm else 1.0
	var dur: float = clampf(base_dur, 0.020, 0.080) * ball_scale * heat_scale * farm_scale
	if dur < 0.008:
		return 0.0
	_hitstop_heat = minf(2.0, _hitstop_heat + 0.55)
	_hitstop_remaining = maxf(_hitstop_remaining, dur)
	_apply_time_scale(0.08)
	return dur


func trigger_collapse(voxel_count: int, is_farm_repeat: bool = false) -> bool:
	if not cinematics_enabled or voxel_count < COLLAPSE_PULLBACK_MIN_VOXELS:
		return false
	var mult: float = FARM_CINEMATIC_SCALE if is_farm_repeat else 1.0
	var is_epic: bool = (voxel_count >= COLLAPSE_EPIC_MIN_VOXELS)
	var ratio: float = clampf(float(voxel_count - COLLAPSE_PULLBACK_MIN_VOXELS) / float(COLLAPSE_EPIC_MIN_VOXELS - COLLAPSE_PULLBACK_MIN_VOXELS), 0.0, 1.0)
	var target_pb: float = lerpf(1.85, MAX_COLLAPSE_PULLBACK, ratio)
	_pullback_target = maxf(_pullback_target, minf(target_pb, MAX_COLLAPSE_PULLBACK))
	_pullback_duration = (1.30 if is_epic else 0.95) * mult
	_pullback_timer = maxf(_pullback_timer, _pullback_duration)
	_pitch_target = deg_to_rad(-3.2 if is_epic else -1.8)
	if is_epic:
		_dramatic_side = -_dramatic_side
		_yaw_target = deg_to_rad(9.5 * _dramatic_side)
	return true


func tick(real_dt: float) -> void:
	var dt: float = clampf(real_dt, 0.0, 0.1)
	if _hitstop_heat > 0.0:
		_hitstop_heat = maxf(0.0, _hitstop_heat - dt / HITSTOP_HEAT_DECAY)

	if _slowmo_remaining > 0.0:
		_slowmo_remaining = maxf(0.0, _slowmo_remaining - dt)
		if _slowmo_remaining <= 0.0:
			if _hitstop_remaining > 0.0:
				_apply_time_scale(0.08)
			else:
				_restore_time_scale()
	elif _hitstop_remaining > 0.0:
		_hitstop_remaining = maxf(0.0, _hitstop_remaining - dt)
		if _hitstop_remaining <= 0.0:
			_restore_time_scale()

	if _pullback_timer > 0.0:
		_pullback_timer = maxf(0.0, _pullback_timer - dt)
		if _pullback_timer <= 0.0:
			_pullback_target = 0.0
			_yaw_target = 0.0
			_pitch_target = 0.0

	var in_rate: float = 9.0 if _pullback_target > _pullback_current else 5.5
	var t: float = clampf(dt * in_rate, 0.0, 1.0)
	_pullback_current = lerpf(_pullback_current, _pullback_target, t)
	_yaw_current = lerpf(_yaw_current, _yaw_target, clampf(dt * 6.5, 0.0, 1.0))
	_pitch_current = lerpf(_pitch_current, _pitch_target, clampf(dt * 6.5, 0.0, 1.0))

	if absf(_pullback_current) < 0.005 and _pullback_target == 0.0:
		_pullback_current = 0.0
	if absf(_yaw_current) < 0.0005 and _yaw_target == 0.0:
		_yaw_current = 0.0
	if absf(_pitch_current) < 0.0005 and _pitch_target == 0.0:
		_pitch_current = 0.0


func get_camera_pullback() -> float:
	return clampf(_pullback_current, 0.0, MAX_COLLAPSE_PULLBACK)


func get_camera_yaw_offset() -> float:
	return _yaw_current


func get_camera_pitch_offset() -> float:
	return _pitch_current


func _apply_time_scale(scale_val: float) -> void:
	_time_scale_owned = true
	Engine.time_scale = clampf(scale_val, 0.05, 1.0)


func _restore_time_scale() -> void:
	if _time_scale_owned:
		_time_scale_owned = false
		Engine.time_scale = 1.0
