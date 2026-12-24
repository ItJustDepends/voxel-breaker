class_name ReplayRecorder
extends RefCounted

## Lightweight 120 Hz fixed-tick deterministic input recorder & playback driver (F3).
## - Records sparse delta/action frames keyed by exact tick index so long runs stay compact.
## - Records collapse bookmarks (tick + voxel mass + world pos) for instant dramatic replay.
## - Zero Node dependencies, zero RNG, strictly acyclic RefCounted.

const REPLAY_VERSION: int = 1
const MAX_RECORDED_TICKS: int = 72000 # 10 minutes @ 120 Hz
const MAX_BOOKMARKS: int = 64

var _recording: bool = false
var _playing: bool = false
var _header: Dictionary = {}
var _frames: Array[Dictionary] = []
var _bookmarks: Array[Dictionary] = []
var _total_ticks: int = 0
var _last_state_sig: String = ""

var _play_header: Dictionary = {}
var _play_frames: Array[Dictionary] = []
var _play_bookmarks: Array[Dictionary] = []
var _play_total_ticks: int = 0
var _play_cursor: int = 0
var playback_just_finished: bool = false

# Latched per-tick input state for automatic recording from GameSim calls
var _in_move: Vector2 = Vector2.ZERO
var _in_aim_yaw: float = 0.0
var _in_aim_pitch: float = 0.08
var _in_aim_world: Vector3 = Vector3(0.0, 5.5, -28.0)
var _in_bunt: bool = false
var _in_charge: bool = false
var _in_swing: bool = false
var _in_jump: bool = false
var _in_dash: bool = false
var _in_echo: bool = false
var _in_serve: bool = false
var _in_elem: int = -1
var _applying_playback: bool = false


func is_recording() -> bool:
	return _recording


func is_playing() -> bool:
	return _playing


func get_recorded_tick_count() -> int:
	return _total_ticks


func consume_playback_finished() -> bool:
	if not playback_just_finished:
		return false
	playback_just_finished = false
	return true


func start_recording(header: Dictionary) -> void:
	_playing = false
	playback_just_finished = false
	_recording = true
	_header = header.duplicate(true)
	_header["version"] = REPLAY_VERSION
	_frames.clear()
	_bookmarks.clear()
	_total_ticks = 0
	_last_state_sig = ""


func record_tick(tick_idx: int, input_frame: Dictionary) -> void:
	if not _recording:
		return
	if tick_idx < 0 or tick_idx >= MAX_RECORDED_TICKS:
		return
	_total_ticks = maxi(_total_ticks, tick_idx + 1)
	var has_edge_action: bool = (
		bool(input_frame.get("swing", false))
		or bool(input_frame.get("jump", false))
		or bool(input_frame.get("dash", false))
		or bool(input_frame.get("echo", false))
		or bool(input_frame.get("serve", false))
		or int(input_frame.get("elem", -1)) >= 0
	)
	var sig: String = _continuous_signature(input_frame)
	if not has_edge_action and sig == _last_state_sig:
		return
	_last_state_sig = sig
	var entry: Dictionary = input_frame.duplicate(true)
	entry["tick"] = tick_idx
	_frames.append(entry)


func record_collapse_bookmark(tick_idx: int, mass: int, pos: Vector3 = Vector3.ZERO) -> void:
	if not _recording or mass <= 0:
		return
	var bm: Dictionary = {
		"tick": maxi(0, tick_idx),
		"mass": mass,
		"pos": [pos.x, pos.y, pos.z],
	}
	if _bookmarks.size() < MAX_BOOKMARKS:
		_bookmarks.append(bm)
		return
	var min_i: int = 0
	var min_m: int = int(_bookmarks[0].get("mass", 0))
	for i: int in range(1, _bookmarks.size()):
		var m: int = int(_bookmarks[i].get("mass", 0))
		if m < min_m:
			min_m = m
			min_i = i
	if mass > min_m:
		_bookmarks[min_i] = bm


func stop_recording() -> Dictionary:
	_recording = false
	return {
		"version": REPLAY_VERSION,
		"header": _header.duplicate(true),
		"total_ticks": _total_ticks,
		"frames": _frames.duplicate(true),
		"bookmarks": _bookmarks.duplicate(true),
	}


func start_playback(recording: Dictionary) -> bool:
	if recording.is_empty():
		return false
	var hdr: Variant = recording.get("header", null)
	var raw_frames: Variant = recording.get("frames", null)
	if not (hdr is Dictionary) or not (raw_frames is Array):
		return false
	var tot: int = maxi(0, int(recording.get("total_ticks", 0)))
	if tot <= 0:
		return false

	_recording = false
	_playing = true
	playback_just_finished = false
	_play_header = (hdr as Dictionary).duplicate(true)
	_play_frames.clear()
	for fv: Variant in (raw_frames as Array):
		if fv is Dictionary:
			_play_frames.append((fv as Dictionary).duplicate(true))
	_play_bookmarks.clear()
	var raw_bm: Variant = recording.get("bookmarks", [])
	if raw_bm is Array:
		for bv: Variant in (raw_bm as Array):
			if bv is Dictionary:
				_play_bookmarks.append((bv as Dictionary).duplicate(true))
	_play_total_ticks = tot
	_play_cursor = 0
	return true


func stop_playback() -> void:
	_playing = false
	playback_just_finished = false
	_play_cursor = 0


func next_playback_input(tick_idx: int) -> Dictionary:
	if not _playing:
		return {}
	if tick_idx >= _play_total_ticks:
		_playing = false
		playback_just_finished = true
		return {}
	while _play_cursor < _play_frames.size():
		var f: Dictionary = _play_frames[_play_cursor]
		var ft: int = int(f.get("tick", -1))
		if ft < tick_idx:
			_play_cursor += 1
			continue
		if ft == tick_idx:
			_play_cursor += 1
			return f
		break
	return {}


func get_playback_header() -> Dictionary:
	return _play_header.duplicate(true)


func get_playback_total_ticks() -> int:
	return _play_total_ticks


func get_bookmarks() -> Array[Dictionary]:
	return _play_bookmarks.duplicate(true) if _playing else _bookmarks.duplicate(true)


func get_best_collapse_bookmark() -> Dictionary:
	var src: Array[Dictionary] = _play_bookmarks if _playing else _bookmarks
	var best: Dictionary = {}
	var best_mass: int = -1
	for bm: Dictionary in src:
		var m: int = int(bm.get("mass", 0))
		if m > best_mass:
			best_mass = m
			best = bm
	return best.duplicate(true) if not best.is_empty() else {}


func note_move(move_2d: Vector2) -> void:
	if not _applying_playback:
		_in_move = move_2d


func note_aim(yaw: float, pitch: float, world_point: Vector3) -> void:
	if not _applying_playback:
		_in_aim_yaw = yaw
		_in_aim_pitch = pitch
		_in_aim_world = world_point


func note_bunt(active: bool) -> void:
	if not _applying_playback:
		_in_bunt = active


func note_charge(held: bool) -> void:
	if not _applying_playback:
		_in_charge = held


func note_swing() -> void:
	if not _applying_playback:
		_in_swing = true


func note_jump() -> void:
	if not _applying_playback:
		_in_jump = true


func note_dash() -> void:
	if not _applying_playback:
		_in_dash = true


func note_echo() -> void:
	if not _applying_playback:
		_in_echo = true


func note_serve() -> void:
	if not _applying_playback:
		_in_serve = true


func note_elem(elem_id: int) -> void:
	if not _applying_playback:
		_in_elem = elem_id


func start_recording_for_sim(sim: Variant) -> void:
	var rec_seed: int = int(sim.stage_meta.seed) if sim.stage_meta != null else 20261220
	sim._rng.seed = rec_seed
	sim.workers._rng_state = 133791
	if sim.grid != null and sim.grid._destruction != null:
		sim.grid._destruction._crater_seed_counter = 1001
	sim.sim_tick = 0
	var is_daily: bool = (sim.daily != null and sim.daily.active)
	var header: Dictionary = {
		"rng_seed": rec_seed,
		"stage_zero_idx": maxi(0, sim.stage_number - 1),
		"plot_tier": sim.plot_tier,
		"material_tier": sim.material_tier,
		"tempo_preset": sim.tempo_preset,
		"is_daily": is_daily,
		"daily_date_utc": sim.daily.date_utc if is_daily else "",
		"economy_dict": sim.economy.to_dict() if not is_daily else {},
		"initial_score": sim.score,
		"initial_combo": sim.combo,
	}
	_reset_latched_inputs(sim)
	start_recording(header)


func flush_recorded_tick(tick_idx: int) -> void:
	if not _recording:
		return
	var frame: Dictionary = {
		"move": [_in_move.x, _in_move.y],
		"aim": [_in_aim_yaw, _in_aim_pitch, _in_aim_world.x, _in_aim_world.y, _in_aim_world.z],
		"bunt": _in_bunt,
		"charge": _in_charge,
		"swing": _in_swing,
		"jump": _in_jump,
		"dash": _in_dash,
		"echo": _in_echo,
		"serve": _in_serve,
		"elem": _in_elem,
	}
	record_tick(tick_idx, frame)
	_in_swing = false
	_in_jump = false
	_in_dash = false
	_in_echo = false
	_in_serve = false
	_in_elem = -1


func start_playback_on_sim(sim: Variant, recording: Dictionary) -> bool:
	if not start_playback(recording):
		return false
	var hdr: Dictionary = _play_header
	var is_daily: bool = bool(hdr.get("is_daily", false))
	var rec_seed: int = int(hdr.get("rng_seed", 20261220))
	var t_preset: int = int(hdr.get("tempo_preset", VoxelTypes.TempoPreset.BALANCED))
	if is_daily:
		sim.daily.start(sim, str(hdr.get("daily_date_utc", "")))
	else:
		var econ_d: Variant = hdr.get("economy_dict", {})
		if econ_d is Dictionary and not (econ_d as Dictionary).is_empty():
			sim.economy.from_dict(econ_d as Dictionary)
		sim.load_incremental_stage(
			int(hdr.get("stage_zero_idx", 0)),
			int(hdr.get("plot_tier", 0)),
			int(hdr.get("material_tier", 1)),
			false
		)
	sim.set_tempo_preset(t_preset)
	sim.score = int(hdr.get("initial_score", 0))
	sim.combo = int(hdr.get("initial_combo", 0))
	sim.sweet_spot_streak = 0
	sim.meteor_active = false
	sim._rng.seed = rec_seed
	sim.workers._rng_state = 133791
	if sim.grid != null and sim.grid._destruction != null:
		sim.grid._destruction._crater_seed_counter = 1001
	sim.sim_tick = 0
	_reset_latched_inputs(sim)
	return true


func apply_playback_tick(sim: Variant, tick_idx: int) -> void:
	if not _playing:
		return
	var frame: Dictionary = next_playback_input(tick_idx)
	if frame.is_empty():
		return
	_applying_playback = true
	var mv: Variant = frame.get("move", null)
	if mv is Array and (mv as Array).size() >= 2:
		sim.set_move_input(Vector2(float(mv[0]), float(mv[1])))
	var am: Variant = frame.get("aim", null)
	if am is Array and (am as Array).size() >= 5:
		sim.set_aim(float(am[0]), float(am[1]), Vector3(float(am[2]), float(am[3]), float(am[4])))
	sim.set_bunt(bool(frame.get("bunt", false)))
	var want_charge: bool = bool(frame.get("charge", false))
	if want_charge != _in_charge:
		_in_charge = want_charge
		sim.set_charge_held(want_charge)
	if bool(frame.get("jump", false)):
		sim.request_jump()
	if bool(frame.get("dash", false)):
		sim.request_dash()
	var elem_id: int = int(frame.get("elem", -1))
	if elem_id >= 0:
		sim.request_select_element(elem_id)
	if bool(frame.get("echo", false)):
		sim.deploy_echo_clone()
	if bool(frame.get("serve", false)) and sim.phase == VoxelTypes.GamePhase.SERVE:
		sim.launch_serve()
	elif bool(frame.get("swing", false)):
		sim.trigger_swing()
	_applying_playback = false


func _reset_latched_inputs(sim: Variant) -> void:
	_in_move = Vector2.ZERO
	_in_aim_yaw = sim.player.state.aim_yaw if sim.player != null else 0.0
	_in_aim_pitch = sim.player.state.aim_pitch if sim.player != null else 0.08
	_in_aim_world = sim.player.state.aim_world_point if sim.player != null else Vector3(0.0, 5.5, -28.0)
	_in_bunt = false
	_in_charge = false
	_in_swing = false
	_in_jump = false
	_in_dash = false
	_in_echo = false
	_in_serve = false
	_in_elem = -1


static func _continuous_signature(f: Dictionary) -> String:
	var mv: Variant = f.get("move", [0.0, 0.0])
	var am: Variant = f.get("aim", [0.0, 0.08, 0.0, 5.5, -28.0])
	return "%s|%s|%d|%d" % [
		str(mv),
		str(am),
		1 if bool(f.get("bunt", false)) else 0,
		1 if bool(f.get("charge", false)) else 0,
	]
