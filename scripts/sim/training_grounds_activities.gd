class_name TrainingGroundsActivities
extends RefCounted

## Milestone 26 — Release 26A: The Training Grounds Baseball Activities.
## Implements Activity 0 (Batting Practice) and Activity 1 (Home Run Derby)
## with a readable single-pitch mound machine, timing/exit-velocity/distance grading,
## 10-pitch Derby scoring & Bronze/Silver/Gold medals.
## Pure RefCounted simulation module (zero Node or rendering dependencies).

enum PitchState {
	COOLDOWN = 0,
	WINDUP = 1,
	IN_FLIGHT = 2,
	BATTED = 3,
}

const MOUND_POS: Vector3 = Vector3(0.0, 2.25, -13.5)
const STRIKE_ZONE_Z: float = 0.0
const WINDUP_SEC: float = 0.85
const COOLDOWN_SEC: float = 1.60
const BATTED_TRACK_SEC: float = 2.40
const IN_FLIGHT_TIMEOUT_SEC: float = 3.20

const DERBY_TOTAL_PITCHES: int = 10
const MEDAL_BRONZE_SCORE: int = 9000
const MEDAL_SILVER_SCORE: int = 16000
const MEDAL_GOLD_SCORE: int = 22000
const HOME_RUN_DISTANCE_FT: float = 350.0

const PITCH_TYPES: Array[Dictionary] = [
	{"id": "fastball", "name": "Fastball", "mph": 88, "speed": 15.8, "target_y": 1.85, "target_x": 0.0, "curve_x": 0.0},
	{"id": "curve", "name": "Breaking Curve", "mph": 76, "speed": 12.4, "target_y": 1.75, "target_x": 0.35, "curve_x": -2.4},
	{"id": "high_heater", "name": "High Heater", "mph": 96, "speed": 16.6, "target_y": 2.15, "target_x": -0.20, "curve_x": 0.0},
	{"id": "changeup", "name": "Changeup", "mph": 72, "speed": 10.6, "target_y": 1.65, "target_x": 0.15, "curve_x": 0.6},
]

var pitch_state: int = PitchState.COOLDOWN
var pitch_windup_t: float = 0.0
var _state_timer: float = 0.45
var _pitch_cycle_idx: int = 0
var _active_curve_x: float = 0.0
var _active_pitch_name: String = "Fastball"
var _active_pitch_mph: int = 88
var _active_hit_distance_ft: float = 0.0
var _active_hit_voxels: int = 0
var _active_hit_hr_wall: bool = false

# Batting Practice metrics
var bp_pitches_faced: int = 0
var bp_hits: int = 0
var bp_sweet_spots: int = 0
var bp_streak: int = 0
var bp_best_streak: int = 0
var bp_score: int = 0
var bp_best_score: int = 0
var bp_last_grade: String = ""
var bp_last_exit_mph: float = 0.0
var bp_last_distance_ft: float = 0.0
var bp_last_pitch_name: String = "Fastball"

# Home Run Derby metrics
var derby_pitch_num: int = 0
var derby_score: int = 0
var derby_best_score: int = 0
var derby_best_medal: int = 0
var derby_longest_ft: float = 0.0
var derby_total_voxels: int = 0
var derby_home_runs: int = 0
var derby_round_complete: bool = false
var derby_medal: int = 0


static func compute_derby_medal(score: int) -> int:
	if score >= MEDAL_GOLD_SCORE:
		return 3
	if score >= MEDAL_SILVER_SCORE:
		return 2
	if score >= MEDAL_BRONZE_SCORE:
		return 1
	return 0


func reset_for_activity(is_derby: bool) -> void:
	pitch_state = PitchState.COOLDOWN
	pitch_windup_t = 0.0
	_state_timer = 0.45
	_active_curve_x = 0.0
	_active_hit_distance_ft = 0.0
	_active_hit_voxels = 0
	_active_hit_hr_wall = false
	if is_derby:
		derby_pitch_num = 0
		derby_score = 0
		derby_longest_ft = 0.0
		derby_total_voxels = 0
		derby_home_runs = 0
		derby_round_complete = false
		derby_medal = 0
	else:
		bp_pitches_faced = 0
		bp_hits = 0
		bp_sweet_spots = 0
		bp_streak = 0
		bp_score = 0
		bp_last_grade = ""
		bp_last_exit_mph = 0.0
		bp_last_distance_ft = 0.0


func request_pitch_now() -> void:
	if pitch_state == PitchState.COOLDOWN and not derby_round_complete:
		_state_timer = 0.0


func _clear_all_balls(sim: Variant) -> void:
	if sim == null:
		return
	for b: VoxelTypes.BallState in sim.balls:
		b.active = false
		b.recycle_timer = 0.0
	sim.active_ball_count = 0


func _launch_mound_pitch(sim: Variant, is_derby: bool, out_events: Array[Dictionary]) -> void:
	if sim == null or sim.balls.is_empty():
		return
	_clear_all_balls(sim)
	var pdef: Dictionary = PITCH_TYPES[_pitch_cycle_idx % PITCH_TYPES.size()]
	_pitch_cycle_idx += 1
	_active_pitch_name = str(pdef["name"])
	_active_pitch_mph = int(pdef["mph"])
	bp_last_pitch_name = _active_pitch_name
	_active_curve_x = float(pdef["curve_x"])
	var spd: float = float(pdef["speed"])
	var tgt := Vector3(float(pdef["target_x"]), float(pdef["target_y"]), STRIKE_ZONE_Z)
	var disp: Vector3 = tgt - MOUND_POS
	var horiz_dist: float = maxf(1.0, Vector2(disp.x, disp.z).length())
	var flight_t: float = horiz_dist / maxf(4.0, spd)
	var grav: float = sim.tempo.return_gravity if sim.tempo != null else 7.8
	# Counter-compensate curve bend and gravity so the pitch arrives cleanly in the strike zone
	var vx: float = (disp.x - 0.5 * _active_curve_x * flight_t * flight_t) / flight_t
	var vy: float = (disp.y + 0.5 * grav * flight_t * flight_t) / flight_t
	var vz: float = disp.z / flight_t

	var b: VoxelTypes.BallState = sim.balls[0]
	b.active = true
	b.is_split_echo = false
	b.echo_life = 0.0
	b.recycle_timer = 0.0
	b.pos = MOUND_POS
	b.prev_pos = MOUND_POS
	b.vel = Vector3(vx, vy, vz)
	b.speed = b.vel.length()
	b.radius = VoxelTypes.BALL_RADIUS
	b.return_gravity = grav
	b.forecourt_bounces = 0
	b.pierce_charges = 0
	b.meteor = false
	b.worker_shot = false
	b.last_hit_source = "machine"
	b.missed_by_player = false
	b.element = VoxelTypes.Element.NONE
	b.elem_charges = 0
	b.dmg_mult = 2.0
	sim.active_ball_count = 1
	sim.phase = VoxelTypes.GamePhase.PLAYING

	if is_derby:
		derby_pitch_num += 1
	else:
		bp_pitches_faced += 1

	pitch_state = PitchState.IN_FLIGHT
	pitch_windup_t = 0.0
	_state_timer = 0.0
	_active_hit_distance_ft = 0.0
	_active_hit_voxels = 0
	_active_hit_hr_wall = false
	out_events.append({
		"type": "training_pitch_launched",
		"pitch_name": _active_pitch_name,
		"pos": MOUND_POS,
		"is_derby": is_derby,
		"pitch_num": derby_pitch_num if is_derby else bp_pitches_faced,
	})


func _grade_bat_hit(ev: Dictionary, is_derby: bool, out_events: Array[Dictionary]) -> void:
	var g_id: int = int(ev.get("grade", VoxelTypes.HitGrade.GOOD))
	var spd: float = float(ev.get("speed", 14.8))
	var dir: Vector3 = ev.get("dir", Vector3(0.0, 0.25, -0.95))
	var grade_lbl: String = "SOLID"
	var grade_bonus_ft: float = 0.0
	var base_pts: int = 120
	if bool(ev.get("bunt", false)):
		grade_lbl = "BUNT"
		base_pts = 60
	elif g_id == VoxelTypes.HitGrade.SWEET_SPOT:
		grade_lbl = "PERFECT"
		grade_bonus_ft = 115.0
		base_pts = 350
	elif g_id == VoxelTypes.HitGrade.GOOD:
		grade_lbl = "GREAT"
		grade_bonus_ft = 55.0
		base_pts = 200

	var exit_mph: float = clampf(68.0 + (spd - 10.0) * 3.1 + (14.0 if grade_lbl == "PERFECT" else (6.0 if grade_lbl == "GREAT" else 0.0)), 68.0, 124.0)
	var loft_bonus: float = clampf(dir.y * 190.0, -35.0, 110.0)
	var dist_ft: float = clampf(120.0 + (exit_mph - 68.0) * 4.4 + grade_bonus_ft + loft_bonus, 120.0, 520.0)

	bp_last_grade = grade_lbl
	bp_last_exit_mph = exit_mph
	bp_last_distance_ft = dist_ft
	_active_hit_distance_ft = dist_ft
	_active_hit_voxels = 0
	_active_hit_hr_wall = false

	if not is_derby:
		bp_hits += 1
		if grade_lbl == "PERFECT":
			bp_sweet_spots += 1
		bp_streak += 1
		bp_best_streak = maxi(bp_best_streak, bp_streak)
		bp_score += base_pts + int(round(dist_ft * 0.5)) + bp_streak * 25
		bp_best_score = maxi(bp_best_score, bp_score)

	pitch_state = PitchState.BATTED
	_state_timer = 0.0
	out_events.append({
		"type": "training_hit_graded",
		"grade": grade_lbl,
		"exit_mph": exit_mph,
		"distance_ft": dist_ft,
		"is_derby": is_derby,
	})


func _finalize_derby_pitch(is_miss: bool, out_events: Array[Dictionary]) -> void:
	if not is_miss:
		var is_hr: bool = (_active_hit_distance_ft >= HOME_RUN_DISTANCE_FT) or _active_hit_hr_wall
		var pitch_pts: int = int(round(
			_active_hit_distance_ft * 1.45
			+ float(mini(_active_hit_voxels, 120)) * 6.5
			+ (450.0 if is_hr else 0.0)
			+ (350.0 if _active_hit_distance_ft >= 430.0 else 0.0)
		))
		derby_score += pitch_pts
		derby_total_voxels += _active_hit_voxels
		derby_longest_ft = maxf(derby_longest_ft, _active_hit_distance_ft)
		if is_hr:
			derby_home_runs += 1
		derby_medal = compute_derby_medal(derby_score)
	if derby_pitch_num >= DERBY_TOTAL_PITCHES and not derby_round_complete:
		derby_round_complete = true
		derby_medal = compute_derby_medal(derby_score)
		var is_pb: bool = derby_score > derby_best_score
		derby_best_score = maxi(derby_best_score, derby_score)
		derby_best_medal = maxi(derby_best_medal, derby_medal)
		out_events.append({
			"type": "training_derby_complete",
			"score": derby_score,
			"best_score": derby_best_score,
			"medal": derby_medal,
			"home_runs": derby_home_runs,
			"longest_ft": derby_longest_ft,
			"total_voxels": derby_total_voxels,
			"is_personal_best": is_pb,
		})


func step(sim: Variant, is_derby: bool, dt: float, out_events: Array[Dictionary]) -> void:
	if sim == null or dt <= 0.0:
		return

	# Inspect events from this tick for bat_hit, ball_missed, and target destruction
	var got_hit_ev: Dictionary = {}
	var got_miss: bool = false
	var tick_vox: int = 0
	var deep_hit: bool = false
	for ev: Dictionary in out_events:
		var t: String = str(ev.get("type", ""))
		if t == "bat_hit" and pitch_state == PitchState.IN_FLIGHT:
			got_hit_ev = ev
		elif t == "ball_missed":
			got_miss = true
		elif t == "brick_break":
			tick_vox += 1 + maxi(0, int(ev.get("extra_broken", 0)))
			var pos_v: Variant = ev.get("pos", Vector3.ZERO)
			if pos_v is Vector3 and (pos_v as Vector3).z <= -30.0:
				deep_hit = true
		elif t == "collapse":
			tick_vox += maxi(0, int(ev.get("count", ev.get("voxel_count", 0))))
		elif t == "explosion":
			tick_vox += maxi(0, int(ev.get("destroyed_count", 0)))

	if not got_hit_ev.is_empty():
		_grade_bat_hit(got_hit_ev, is_derby, out_events)

	if pitch_state == PitchState.BATTED and tick_vox > 0:
		_active_hit_voxels += tick_vox
		if deep_hit:
			_active_hit_hr_wall = true
			_active_hit_distance_ft = minf(520.0, maxf(_active_hit_distance_ft, 385.0))
			bp_last_distance_ft = _active_hit_distance_ft
		if not is_derby:
			bp_score += tick_vox * 18
			bp_best_score = maxi(bp_best_score, bp_score)

	match pitch_state:
		PitchState.COOLDOWN:
			pitch_windup_t = 0.0
			if is_derby and derby_round_complete:
				return
			_state_timer -= dt
			if _state_timer <= 0.0:
				pitch_state = PitchState.WINDUP
				_state_timer = 0.0
				pitch_windup_t = 0.0

		PitchState.WINDUP:
			_state_timer += dt
			pitch_windup_t = clampf(_state_timer / WINDUP_SEC, 0.0, 1.0)
			if _state_timer >= WINDUP_SEC:
				_launch_mound_pitch(sim, is_derby, out_events)

		PitchState.IN_FLIGHT:
			_state_timer += dt
			var b0: VoxelTypes.BallState = sim.balls[0] if not sim.balls.is_empty() else null
			if b0 != null and b0.active and absf(_active_curve_x) > 0.01:
				b0.vel.x += _active_curve_x * dt
			var past_plate: bool = b0 == null or not b0.active or b0.pos.z > 3.5 or _state_timer >= IN_FLIGHT_TIMEOUT_SEC
			if got_miss or past_plate:
				bp_last_grade = "MISS"
				bp_last_exit_mph = 0.0
				bp_last_distance_ft = 0.0
				if not is_derby:
					bp_streak = 0
				else:
					_finalize_derby_pitch(true, out_events)
				_clear_all_balls(sim)
				pitch_state = PitchState.COOLDOWN
				_state_timer = COOLDOWN_SEC

		PitchState.BATTED:
			_state_timer += dt
			var any_active: bool = sim._count_active_balls() > 0
			if _state_timer >= BATTED_TRACK_SEC or not any_active:
				if is_derby:
					_finalize_derby_pitch(false, out_events)
				_clear_all_balls(sim)
				pitch_state = PitchState.COOLDOWN
				_state_timer = COOLDOWN_SEC


func get_activity_snapshot() -> Dictionary:
	return {
		"pitch_state": pitch_state,
		"pitch_windup_t": pitch_windup_t,
		"pitch_speed_mph": _active_pitch_mph,
		"mound_pos": MOUND_POS,
		"bp_pitches_faced": bp_pitches_faced,
		"bp_hits": bp_hits,
		"bp_sweet_spots": bp_sweet_spots,
		"bp_streak": bp_streak,
		"bp_best_streak": bp_best_streak,
		"bp_score": bp_score,
		"bp_best_score": bp_best_score,
		"bp_last_grade": bp_last_grade,
		"bp_last_exit_mph": bp_last_exit_mph,
		"bp_last_distance_ft": bp_last_distance_ft,
		"bp_last_pitch_name": bp_last_pitch_name,
		"derby_pitch_num": derby_pitch_num,
		"derby_total_pitches": DERBY_TOTAL_PITCHES,
		"derby_score": derby_score,
		"derby_best_score": derby_best_score,
		"derby_best_medal": derby_best_medal,
		"derby_longest_ft": derby_longest_ft,
		"derby_total_voxels": derby_total_voxels,
		"derby_home_runs": derby_home_runs,
		"derby_round_complete": derby_round_complete,
		"derby_medal": derby_medal,
	}


func export_session_records() -> Dictionary:
	return {
		"bp_hits": bp_hits,
		"bp_sweet_spots": bp_sweet_spots,
		"bp_best_streak": bp_best_streak,
		"bp_best_score": bp_best_score,
		"derby_best_score": derby_best_score,
		"derby_best_medal": derby_best_medal,
		"derby_longest_ft": derby_longest_ft,
		"derby_home_runs": derby_home_runs,
		"derby_total_voxels": derby_total_voxels,
	}
