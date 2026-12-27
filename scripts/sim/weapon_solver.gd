class_name WeaponSolver
extends RefCounted

const INPUT_BUFFER_TIME: float = 0.12
const COYOTE_GRACE_TIME: float = 0.06
const MAX_YAW_DEG: float = 45.0
const MAX_PITCH_DEG: float = 25.0
const BAT_FOLLOW_RATE: float = 34.0
const AIM_ASSIST_CONE_DEG: float = 26.0
const COS_AIM_ASSIST_CONE: float = 0.898794046299167 # cos(deg_to_rad(26.0))

# 3rd-Person In-Arena Action-Batter 3D Reach & Timing Constants (+50% Stadium + Incremental Charge)
const SWING_REACH_XZ: float = 2.65
const SWING_REACH_Y: float = 2.25
const DASH_REACH_BONUS: float = 0.45
const AIR_SLAM_REACH_Y_BONUS: float = 0.55
const AIR_SLAM_SPEED_MULT: float = 1.18
const AIR_SLAM_PITCH_BIAS_RAD: float = -0.1047197551 # -6 deg power drive
const BUNT_REACH_XZ: float = 2.35
const BUNT_REACH_Y: float = 2.00
const BUNT_SPEED_3D: float = 16.5
const BUNT_SLOW_MULT: float = 0.65
const LUNGE_MIN_DIST: float = 1.50
const LUNGE_MAX_DIST: float = 4.20
const SWEET_SPOT_WINDOW_3D: float = 0.068
const GOOD_WINDOW_3D: float = 0.115
const RALLY_AIM_ASSIST_CAP_DEG: float = 3.0
const PARRY_HAZARD_SPEED: float = 34.0

# Hold-to-Charge Cataclysm Swing constants
const CHARGE_MIN_HOLD: float = 0.16
const CHARGE_MAX_HOLD: float = 0.85

var config: VoxelTypes.WeaponConfig
var tempo: VoxelTypes.TempoConfig
var bat_pos: Vector2 = Vector2(0.0, 5.0)
var bat_target: Vector2 = Vector2(0.0, 5.0)

var swing_phase: int = VoxelTypes.SwingPhase.IDLE
var phase_timer: float = 0.0
var swing_progress: float = 0.0

var input_buffer_timer: float = 0.0
var _swing_power_scale := 1.0
var coyote_timer: float = 0.0
var bunt_held: bool = false
var has_hit_this_swing: bool = false
var _hits_this_swing: int = 0
var _alchemist_primer_idx: int = 0
var _bunt_cooldown: float = 0.0
var _combo_speed_mult: float = 1.0
var _combo_crater_bonus: float = 0.0
var _milestone_pierce_bonus: int = 0
var _milestone_crater_bonus: float = 0.0
var _milestone_knockback_mult: float = 1.0
var _leg_demo_derby: bool = false
var _leg_wrecking_ball: bool = false
var _leg_bell_ringer: bool = false
var _leg_dmg_mult: float = 1.0
var _demo_derby_hits: int = 0
var _training_power_mult: float = 1.0
var _training_sweet_bonus_sec: float = 0.0

# Hold-to-Charge Swing state (0.0..1.0, tiers 0..3)
var charge_held: bool = false
var charge_time: float = 0.0
var charge_ratio: float = 0.0
var charge_tier: int = 0
var _released_charge_ratio: float = 0.0
var _released_charge_tier: int = 0


func _init(p_config: VoxelTypes.WeaponConfig = null, p_tempo: VoxelTypes.TempoConfig = null) -> void:
	config = p_config if p_config != null else VoxelTypes.WeaponConfig.slugger_bat()
	tempo = p_tempo if p_tempo != null else VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)
	apply_tempo(tempo)


func apply_tempo(p_tempo: VoxelTypes.TempoConfig) -> void:
	if p_tempo == null:
		return
	tempo = p_tempo
	config.base_speed = tempo.outbound_base_speed
	config.bunt_speed = tempo.bunt_speed
	config.sweet_spot_window = tempo.sweet_spot_window
	config.good_window = tempo.good_window


func set_tempo(p_tempo: VoxelTypes.TempoConfig) -> void:
	apply_tempo(p_tempo)


func apply_character_spec(spec: Dictionary) -> void:
	config = VoxelTypes.WeaponConfig.from_character_spec(spec)
	apply_tempo(tempo)


func apply_character_archetype(archetype: int) -> void:
	config = VoxelTypes.WeaponConfig.for_archetype(archetype)
	apply_tempo(tempo)


func reset() -> void:
	_swing_power_scale = 1.0
	swing_phase = VoxelTypes.SwingPhase.IDLE
	phase_timer = 0.0
	swing_progress = 0.0
	input_buffer_timer = 0.0
	coyote_timer = 0.0
	has_hit_this_swing = false
	_hits_this_swing = 0
	_bunt_cooldown = 0.0
	_combo_speed_mult = 1.0
	_combo_crater_bonus = 0.0
	_demo_derby_hits = 0
	_milestone_pierce_bonus = 0
	_milestone_crater_bonus = 0.0
	_milestone_knockback_mult = 1.0
	charge_held = false
	charge_time = 0.0
	charge_ratio = 0.0
	charge_tier = 0
	_released_charge_ratio = 0.0
	_released_charge_tier = 0


func set_combo_momentum_bonuses(speed_mult: float, crater_bonus: float) -> void:
	_combo_speed_mult = maxf(1.0, speed_mult)
	_combo_crater_bonus = maxf(0.0, crater_bonus)


func set_milestone_bonuses(bonuses: Dictionary) -> void:
	_milestone_pierce_bonus = maxi(0, int(bonuses.get("pierce_bonus", 0)))
	_milestone_crater_bonus = maxf(0.0, float(bonuses.get("crater_bonus", 0.0)))
	_milestone_knockback_mult = maxf(1.0, float(bonuses.get("knockback_mult", 1.0)))


func set_target(x: float, y: float) -> void:
	bat_target = Vector2(
		clampf(x, VoxelTypes.BAT_MIN_X, VoxelTypes.BAT_MAX_X),
		clampf(y, VoxelTypes.BAT_MIN_Y, VoxelTypes.BAT_MAX_Y)
	)


func snap_to_target() -> void:
	bat_pos = bat_target


func set_bunt(active: bool) -> void:
	bunt_held = active


func trigger_swing() -> void:
	input_buffer_timer = INPUT_BUFFER_TIME
	if swing_phase == VoxelTypes.SwingPhase.IDLE:
		_begin_windup()


func trigger_serve_swing() -> void:
	_begin_windup()
	has_hit_this_swing = true


## Hold-to-Charge Cataclysm Swing input handler.
## Holding LMB charges from 0..1 over 0.16..0.85s (instant 1.0 during Slugger Fever);
## releasing triggers the swing carrying the charged damage/pierce/crater bonus!
func set_charge_held(
	held: bool,
	player: PlayerController,
	balls: Array[VoxelTypes.BallState],
	hazards: Array[VoxelTypes.HazardOrbState],
	meteor_active: bool = false,
	instant_charge: bool = false
) -> Dictionary:
	if held:
		if not charge_held:
			charge_held = true
			charge_time = CHARGE_MAX_HOLD if instant_charge else 0.0
			charge_ratio = 1.0 if instant_charge else 0.0
			charge_tier = 3 if instant_charge else 0
		return {}

	if charge_held:
		_swing_power_scale = 1.0
		var held_dur: float = charge_time
		var was_coiled: bool = (held_dur >= CHARGE_MIN_HOLD or instant_charge)
		_released_charge_ratio = 1.0 if instant_charge else charge_ratio
		_released_charge_tier = 3 if instant_charge else charge_tier
		charge_held = false
		charge_time = 0.0
		charge_ratio = 0.0
		charge_tier = 0
		if was_coiled:
			# Batter is already coiled from holding charge -> 0 ms extra windup straight into ACTIVE!
			input_buffer_timer = INPUT_BUFFER_TIME
			if swing_phase == VoxelTypes.SwingPhase.IDLE:
				_begin_active_immediate()
				_activate_3d_swing_mechanics(player, balls, hazards)
				return {
					"type": "swing_start",
					"meteor_ready": meteor_active,
					"air_slam": player.state.air_slam,
					"charge_tier": _released_charge_tier,
					"archetype": config.archetype,
				}
			return {}
		# Quick tap release -> snappy 18 ms windup so release-batting feels razor-responsive!
		input_buffer_timer = INPUT_BUFFER_TIME
		if swing_phase == VoxelTypes.SwingPhase.IDLE:
			_begin_windup(0.018)
			_activate_3d_swing_mechanics(player, balls, hazards)
			return {
				"type": "swing_start",
				"meteor_ready": meteor_active,
				"air_slam": player.state.air_slam,
				"charge_tier": _released_charge_tier,
				"archetype": config.archetype,
			}
		return {}
	return {}


## 3rd-person in-arena swing trigger with Air-Slam hang-time and Auto-Micro-Lunge footwork.
func trigger_swing_3d(
	player: PlayerController,
	balls: Array[VoxelTypes.BallState],
	hazards: Array[VoxelTypes.HazardOrbState],
	meteor_ready: bool = false,
	power_scale: float = 1.0
) -> Dictionary:
	_swing_power_scale = power_scale
	input_buffer_timer = INPUT_BUFFER_TIME
	if swing_phase == VoxelTypes.SwingPhase.IDLE:
		_begin_windup()
		_activate_3d_swing_mechanics(player, balls, hazards)
		return {
			"type": "swing_start",
			"meteor_ready": meteor_ready,
			"air_slam": player.state.air_slam,
			"charge_tier": _released_charge_tier,
			"archetype": config.archetype,
		}
	return {}


## Strictly zero-aim-assist serve velocity straight along the player's crosshair ray.
func compute_serve_velocity(player: PlayerController, serve_pos: Vector3) -> Vector3:
	var raw_dir: Vector3 = player.state.aim_world_point - serve_pos
	if raw_dir.length_squared() < 1e-4 or raw_dir.z >= -0.15:
		raw_dir = player.get_aim_direction()
	raw_dir = raw_dir.normalized()
	if raw_dir.z > -0.26:
		raw_dir = Vector3(raw_dir.x, raw_dir.y, -0.26).normalized()
	var serve_spd: float = tempo.outbound_base_speed if tempo != null else config.base_speed
	return SweptPhysics.enforce_speed_and_min_vz(raw_dir * serve_spd, serve_spd)


func update_bat_position(dt: float) -> void:
	if dt <= 0.0:
		return
	var diff_sq: float = bat_pos.distance_squared_to(bat_target)
	if diff_sq <= 1e-8:
		bat_pos = bat_target
		return
	var alpha: float = 1.0 - exp(-BAT_FOLLOW_RATE * dt)
	bat_pos = bat_pos.lerp(bat_target, alpha)


## 3rd-Person In-Arena 120 Hz batting, charge-swing, Golden Piñata & hazard-parry solver.
func step_3d(
	dt: float,
	player: PlayerController,
	balls: Array[VoxelTypes.BallState],
	hazards: Array[VoxelTypes.HazardOrbState],
	core_positions: Array[Vector3],
	meteor_active: bool,
	golden_pinata: VoxelTypes.GoldenPinataState = null,
	player_power_mult: float = 1.0,
	slugger_fever: bool = false,
	active_evolutions: Dictionary = {},
	extra_reach_bonus: float = 0.0
) -> Array[Dictionary]:
	var out_events: Array[Dictionary] = []

	bat_pos = Vector2(player.state.pos.x, player.state.pos.y + 1.15)
	bat_target = bat_pos
	bunt_held = player.state.bunt_held

	if input_buffer_timer > 0.0:
		input_buffer_timer = maxf(0.0, input_buffer_timer - dt)
	if coyote_timer > 0.0:
		coyote_timer = maxf(0.0, coyote_timer - dt)
	if _bunt_cooldown > 0.0:
		_bunt_cooldown = maxf(0.0, _bunt_cooldown - dt)

	_advance_charge_meter(dt, slugger_fever, out_events)

	var prev_phase: int = swing_phase
	_advance_swing_state(dt)
	if prev_phase != VoxelTypes.SwingPhase.WINDUP and swing_phase == VoxelTypes.SwingPhase.WINDUP:
		_activate_3d_swing_mechanics(player, balls, hazards)
		out_events.append({
			"type": "swing_start",
			"meteor_ready": meteor_active,
			"air_slam": player.state.air_slam,
			"charge_tier": _released_charge_tier,
			"archetype": config.archetype,
		})
	elif prev_phase != VoxelTypes.SwingPhase.IDLE and swing_phase == VoxelTypes.SwingPhase.IDLE:
		_released_charge_ratio = 0.0
		_released_charge_tier = 0

	var strike_center: Vector3 = player.get_strike_center()
	var can_active_hit: bool = (
		(swing_phase == VoxelTypes.SwingPhase.ACTIVE or coyote_timer > 0.0)
		and not has_hit_this_swing
	)
	if can_active_hit:
		if _step_active_swing_3d(
			player, balls, hazards, core_positions, meteor_active, golden_pinata,
			player_power_mult, slugger_fever, active_evolutions, strike_center, extra_reach_bonus, out_events
		):
			return out_events

	if bunt_held and swing_phase == VoxelTypes.SwingPhase.IDLE and _bunt_cooldown <= 0.0:
		_step_bunt_stance_3d(player, balls, hazards, active_evolutions, strike_center, extra_reach_bonus, out_events)
	return out_events


func _advance_charge_meter(dt: float, slugger_fever: bool, out_events: Array[Dictionary]) -> void:
	if not charge_held:
		return
	charge_time += dt
	if slugger_fever:
		charge_ratio = 1.0
	elif charge_time <= CHARGE_MIN_HOLD:
		charge_ratio = 0.0
	else:
		charge_ratio = clampf((charge_time - CHARGE_MIN_HOLD) / (CHARGE_MAX_HOLD - CHARGE_MIN_HOLD), 0.0, 1.0)
	var new_tier: int = 3 if charge_ratio >= 0.95 else (2 if charge_ratio >= 0.55 else (1 if charge_ratio >= 0.15 else 0))
	if new_tier > charge_tier:
		charge_tier = new_tier
		out_events.append({"type": "charge_ready", "tier": charge_tier})


func _step_active_swing_3d(
	player: PlayerController,
	balls: Array[VoxelTypes.BallState],
	hazards: Array[VoxelTypes.HazardOrbState],
	core_positions: Array[Vector3],
	meteor_active: bool,
	golden_pinata: VoxelTypes.GoldenPinataState,
	player_power_mult: float,
	slugger_fever: bool,
	active_evolutions: Dictionary,
	strike_center: Vector3,
	extra_reach_bonus: float,
	out_events: Array[Dictionary]
) -> bool:
	var reach_xz: float = maxf(config.swing_reach_xz, SWING_REACH_XZ) + extra_reach_bonus + (config.dash_reach_bonus if player.state.dashing else 0.0)
	var reach_y: float = maxf(config.swing_reach_y, SWING_REACH_Y) + extra_reach_bonus * 0.65 + (config.air_slam_reach_bonus if player.state.air_slam else 0.0)
	var extents := Vector3(reach_xz, reach_y, reach_xz)

	if golden_pinata != null and golden_pinata.active:
		if _segment_in_box(golden_pinata.pos, golden_pinata.pos, golden_pinata.radius, strike_center, extents * 1.25):
			golden_pinata.active = false
			out_events.append({"type": "golden_pinata_smashed", "pos": golden_pinata.pos, "source": "bat", "hitstop": 0.065})

	var haz_extents: Vector3 = extents * (1.65 if config.aoe_turret_deflect else 1.0)
	for h: VoxelTypes.HazardOrbState in hazards:
		if not h.active or h.parried:
			continue
		if _segment_in_box(h.prev_pos, h.pos, h.radius, strike_center, haz_extents):
			var parry_dir: Vector3 = _crosshair_dir_from(player, h.pos)
			h.parried = true
			h.vel = parry_dir * PARRY_HAZARD_SPEED
			h.life = 4.0
			out_events.append({
				"type": "hazard_parried",
				"source": "player",
				"pos": h.pos,
				"dir": parry_dir,
				"hitstop": 0.045,
				"aoe_deflect": config.aoe_turret_deflect,
			})

	var hit_cap: int = maxi(1, config.multi_hit_cap)
	var connected_ball: bool = false
	for ball: VoxelTypes.BallState in balls:
		if _hits_this_swing >= hit_cap:
			break
		if not ball.active or ball.vel.z <= 0.0:
			continue
		var hit_ev: Dictionary = _try_resolve_swing_hit_3d(
			ball, player, strike_center, extents, core_positions,
			meteor_active, player_power_mult, slugger_fever, active_evolutions
		)
		if not hit_ev.is_empty():
			connected_ball = true
			_hits_this_swing += 1
			out_events.append(hit_ev)
			if bool(hit_ev.get("legendary_demo_derby", false)):
				out_events.append({"type": "legendary_demo_derby", "pos": hit_ev.get("pos", ball.pos), "ball_id": ball.id})
			if _leg_bell_ringer and int(hit_ev.get("grade", 0)) == VoxelTypes.HitGrade.SWEET_SPOT:
				out_events.append({"type": "legendary_bell_ringer", "pos": hit_ev.get("pos", ball.pos), "radius": 4.5, "ball_id": ball.id})

	if connected_ball:
		if _hits_this_swing >= hit_cap:
			has_hit_this_swing = true
			coyote_timer = 0.0
		_released_charge_ratio = 0.0
		_released_charge_tier = 0
		return true
	return false


func _step_bunt_stance_3d(
	player: PlayerController,
	balls: Array[VoxelTypes.BallState],
	hazards: Array[VoxelTypes.HazardOrbState],
	active_evolutions: Dictionary,
	strike_center: Vector3,
	extra_reach_bonus: float,
	out_events: Array[Dictionary]
) -> void:
	var bunt_xz: float = maxf(config.bunt_reach, BUNT_REACH_XZ) + extra_reach_bonus * 0.75
	var bunt_extents := Vector3(bunt_xz, BUNT_REACH_Y + extra_reach_bonus * 0.5, bunt_xz)
	for h: VoxelTypes.HazardOrbState in hazards:
		if not h.active or h.parried:
			continue
		if _segment_in_box(h.prev_pos, h.pos, h.radius, strike_center, bunt_extents):
			var deflect_dir: Vector3 = _crosshair_dir_from(player, h.pos)
			h.parried = true
			h.vel = deflect_dir * 22.0
			h.life = 3.5
			_bunt_cooldown = 0.16
			out_events.append({"type": "hazard_parried", "source": "player", "pos": h.pos, "dir": deflect_dir, "hitstop": 0.025})

	var bunted: bool = false
	for ball: VoxelTypes.BallState in balls:
		if not ball.active or ball.vel.z <= 0.0:
			continue
		var bunt_ev: Dictionary = _try_resolve_bunt_hit_3d(ball, player, strike_center, bunt_extents, active_evolutions)
		if not bunt_ev.is_empty():
			bunted = true
			out_events.append(bunt_ev)
	if bunted:
		_bunt_cooldown = 0.16


## Legacy single-ball fixed-plane step preserved for backward-compatible unit tests.
func step(
	dt: float,
	ball: VoxelTypes.BallState,
	core_positions: Array[Vector3],
	meteor_active: bool
) -> Dictionary:
	update_bat_position(dt)

	if input_buffer_timer > 0.0:
		input_buffer_timer = maxf(0.0, input_buffer_timer - dt)
	if coyote_timer > 0.0:
		coyote_timer = maxf(0.0, coyote_timer - dt)
	if _bunt_cooldown > 0.0:
		_bunt_cooldown = maxf(0.0, _bunt_cooldown - dt)

	_advance_swing_state(dt)

	if not ball.active or ball.vel.z <= 0.0:
		return {}

	var can_active_hit: bool = (
		(swing_phase == VoxelTypes.SwingPhase.ACTIVE or coyote_timer > 0.0)
		and not has_hit_this_swing
	)

	if can_active_hit:
		var hit: Dictionary = _try_resolve_swing_hit(ball, core_positions, meteor_active)
		if not hit.is_empty():
			has_hit_this_swing = true
			coyote_timer = 0.0
			return hit

	if bunt_held and swing_phase == VoxelTypes.SwingPhase.IDLE and _bunt_cooldown <= 0.0:
		var bunt_hit: Dictionary = _try_resolve_bunt_hit(ball, core_positions)
		if not bunt_hit.is_empty():
			_bunt_cooldown = 0.16
			return bunt_hit

	return {}


func _activate_3d_swing_mechanics(
	player: PlayerController,
	balls: Array[VoxelTypes.BallState],
	hazards: Array[VoxelTypes.HazardOrbState]
) -> void:
	if not player.state.grounded:
		player.trigger_air_slam_stall()

	# Auto-micro-lunge toward nearest returning ball or incoming turret hazard in [1.5..3.8 u]
	var ppos: Vector3 = player.state.pos
	var best_dist_sq: float = LUNGE_MAX_DIST * LUNGE_MAX_DIST
	var min_dist_sq: float = LUNGE_MIN_DIST * LUNGE_MIN_DIST
	var found_lunge: bool = false
	var lunge_target := Vector2.ZERO

	for b: VoxelTypes.BallState in balls:
		if not b.active or b.vel.z <= 0.5:
			continue
		if absf(b.pos.y - (ppos.y + 1.15)) > 3.2:
			continue
		var dx: float = b.pos.x - ppos.x
		var dz: float = b.pos.z - ppos.z
		var d_sq: float = dx * dx + dz * dz
		if d_sq >= min_dist_sq and d_sq <= best_dist_sq:
			best_dist_sq = d_sq
			lunge_target = Vector2(b.pos.x, b.pos.z + 0.75)
			found_lunge = true

	if not found_lunge:
		for h: VoxelTypes.HazardOrbState in hazards:
			if not h.active or h.parried:
				continue
			if absf(h.pos.y - (ppos.y + 1.15)) > 3.2:
				continue
			var dx: float = h.pos.x - ppos.x
			var dz: float = h.pos.z - ppos.z
			var d_sq: float = dx * dx + dz * dz
			if d_sq >= min_dist_sq and d_sq <= best_dist_sq:
				best_dist_sq = d_sq
				lunge_target = Vector2(h.pos.x, h.pos.z + 0.75)
				found_lunge = true

	if found_lunge:
		player.trigger_lunge(lunge_target)


func _begin_windup(custom_windup: float = -1.0) -> void:
	input_buffer_timer = 0.0
	coyote_timer = 0.0
	has_hit_this_swing = false
	_hits_this_swing = 0
	swing_phase = VoxelTypes.SwingPhase.WINDUP
	phase_timer = custom_windup if custom_windup >= 0.0 else config.windup_time
	swing_progress = 0.0


func _begin_active_immediate() -> void:
	input_buffer_timer = 0.0
	coyote_timer = 0.0
	has_hit_this_swing = false
	_hits_this_swing = 0
	swing_phase = VoxelTypes.SwingPhase.ACTIVE
	phase_timer = config.active_time
	swing_progress = 0.0


func _advance_swing_state(dt: float) -> void:
	match swing_phase:
		VoxelTypes.SwingPhase.IDLE:
			swing_progress = 0.0
			if input_buffer_timer > 0.0:
				_begin_windup()
		VoxelTypes.SwingPhase.WINDUP:
			phase_timer -= dt
			var dur: float = maxf(0.001, config.windup_time)
			swing_progress = clampf(1.0 - phase_timer / dur, 0.0, 1.0)
			if phase_timer <= 0.0:
				swing_phase = VoxelTypes.SwingPhase.ACTIVE
				phase_timer = config.active_time + phase_timer
				swing_progress = 0.0
		VoxelTypes.SwingPhase.ACTIVE:
			phase_timer -= dt
			var dur: float = maxf(0.001, config.active_time)
			swing_progress = clampf(1.0 - phase_timer / dur, 0.0, 1.0)
			if phase_timer <= 0.0:
				swing_phase = VoxelTypes.SwingPhase.RECOVERY
				phase_timer = config.recovery_time + phase_timer
				swing_progress = 0.0
				if not has_hit_this_swing:
					coyote_timer = COYOTE_GRACE_TIME
		VoxelTypes.SwingPhase.RECOVERY:
			phase_timer -= dt
			var dur: float = maxf(0.001, config.recovery_time)
			swing_progress = clampf(1.0 - phase_timer / dur, 0.0, 1.0)
			if phase_timer <= 0.0:
				swing_phase = VoxelTypes.SwingPhase.IDLE
				phase_timer = 0.0
				swing_progress = 0.0
				if input_buffer_timer > 0.0:
					_begin_windup()


static func _segment_in_box(
	prev_pos: Vector3,
	cur_pos: Vector3,
	radius: float,
	center: Vector3,
	extents: Vector3
) -> bool:
	var ex: float = extents.x + radius
	var ey: float = extents.y + radius
	var ez: float = extents.z + radius
	var bmin := Vector3(center.x - ex, center.y - ey, center.z - ez)
	var bmax := Vector3(center.x + ex, center.y + ey, center.z + ez)

	if (
		cur_pos.x >= bmin.x and cur_pos.x <= bmax.x
		and cur_pos.y >= bmin.y and cur_pos.y <= bmax.y
		and cur_pos.z >= bmin.z and cur_pos.z <= bmax.z
	):
		return true

	var disp: Vector3 = cur_pos - prev_pos
	if disp.length_squared() <= 1e-8:
		return false
	return SweptPhysics.segment_intersects_aabb(prev_pos, disp, bmin, bmax)


func _crosshair_dir_from(player: PlayerController, origin_pos: Vector3) -> Vector3:
	var raw: Vector3 = player.state.aim_world_point - origin_pos
	if raw.length_squared() < 1e-4 or raw.z >= -0.15:
		raw = player.get_aim_direction()
	raw = raw.normalized()
	if raw.z > -0.26:
		raw = Vector3(raw.x, raw.y, -0.26).normalized()
	return raw


func _grade_swing_hit_3d(
	eval_pos: Vector3,
	strike_center: Vector3,
	extents: Vector3,
	approach_vz: float
) -> Dictionary:
	var t_err: float = (eval_pos.z - strike_center.z) / maxf(1.0, approach_vz)
	var rel_x: float = clampf((eval_pos.x - strike_center.x) / maxf(0.1, extents.x), -1.0, 1.0)
	var rel_y: float = clampf((eval_pos.y - strike_center.y) / maxf(0.1, extents.y), -1.0, 1.0)
	var radial_sq: float = rel_x * rel_x + rel_y * rel_y
	var sweet_win: float = (tempo.sweet_spot_window if tempo != null else config.sweet_spot_window) + _training_sweet_bonus_sec
	var good_win: float = tempo.good_window if tempo != null else config.good_window
	var grade: int = VoxelTypes.HitGrade.GOOD
	if absf(t_err) <= sweet_win:
		grade = VoxelTypes.HitGrade.SWEET_SPOT if radial_sq <= 0.7225 else VoxelTypes.HitGrade.GOOD
	elif absf(t_err) <= good_win:
		grade = VoxelTypes.HitGrade.GOOD
	elif t_err < -good_win:
		grade = VoxelTypes.HitGrade.EARLY
	else:
		grade = VoxelTypes.HitGrade.LATE
	return {"grade": grade, "rel_x": rel_x, "rel_y": rel_y}


func _apply_swing_charge_and_tier(
	ball: VoxelTypes.BallState,
	grade: int,
	is_meteor_in: bool,
	slugger_fever: bool
) -> Dictionary:
	var charge_t: int = 3 if slugger_fever else _released_charge_tier
	var charge_dmg_mult: float = 5.0
	var charge_spd_mult: float = 1.0
	var charge_pierce: int = 0
	match charge_t:
		1:
			charge_dmg_mult = 8.0
			charge_spd_mult = 1.15
			charge_pierce = 1
		2:
			charge_dmg_mult = 15.0
			charge_spd_mult = 1.28
			charge_pierce = 2
		3:
			charge_dmg_mult = 25.0
			charge_spd_mult = 1.38
			charge_pierce = 4

	var is_meteor_hit: bool = is_meteor_in
	if slugger_fever:
		charge_dmg_mult = 50.0
		is_meteor_hit = true
		ball.meteor = true
		ball.pierce_charges = maxi(ball.pierce_charges, 6)
	elif charge_t >= 3 and grade == VoxelTypes.HitGrade.SWEET_SPOT:
		is_meteor_hit = true
		ball.meteor = true
		ball.pierce_charges = maxi(ball.pierce_charges, 4)
	else:
		ball.pierce_charges += charge_pierce

	var resolved_tier: int = 0
	if charge_t >= 3 or slugger_fever:
		resolved_tier = 4
	elif is_meteor_hit:
		resolved_tier = 3
	elif grade == VoxelTypes.HitGrade.SWEET_SPOT:
		resolved_tier = 2
	elif charge_t >= 1:
		resolved_tier = 1
	return {
		"charge_t": charge_t,
		"dmg_mult": charge_dmg_mult,
		"spd_mult": charge_spd_mult,
		"meteor": is_meteor_hit,
		"tier": resolved_tier,
	}


func _try_resolve_swing_hit_3d(
	ball: VoxelTypes.BallState,
	player: PlayerController,
	strike_center: Vector3,
	extents: Vector3,
	core_positions: Array[Vector3],
	meteor_active: bool,
	player_power_mult: float = 1.0,
	slugger_fever: bool = false,
	active_evolutions: Dictionary = {}
) -> Dictionary:
	if not _segment_in_box(ball.prev_pos, ball.pos, ball.radius, strike_center, extents):
		return {}

	var strike_z: float = strike_center.z
	var eval_pos: Vector3 = ball.pos
	if ball.prev_pos.z < strike_z and ball.pos.z > strike_z:
		var seg_dz: float = ball.pos.z - ball.prev_pos.z
		if seg_dz > 1e-6:
			eval_pos = ball.prev_pos.lerp(ball.pos, (strike_z - ball.prev_pos.z) / seg_dz)

	var graded: Dictionary = _grade_swing_hit_3d(eval_pos, strike_center, extents, ball.vel.z)
	var grade: int = int(graded["grade"])
	var rel_x: float = float(graded["rel_x"])
	var rel_y: float = float(graded["rel_y"])

	# Crosshair-driven aim direction with subtle timing English on Early/Late
	var dir: Vector3 = _crosshair_dir_from(player, eval_pos)
	if grade == VoxelTypes.HitGrade.EARLY:
		dir = dir.rotated(Vector3.UP, deg_to_rad(8.0)).normalized()
	elif grade == VoxelTypes.HitGrade.LATE:
		dir = dir.rotated(Vector3.UP, deg_to_rad(-8.0)).normalized()

	var is_air_slam: bool = player.state.air_slam
	if is_air_slam:
		var right_axis: Vector3 = dir.cross(Vector3.UP)
		if right_axis.length_squared() > 1e-6:
			dir = dir.rotated(right_axis.normalized(), AIR_SLAM_PITCH_BIAS_RAD).normalized()

	var assist_cap: float = minf(config.aim_assist_deg, RALLY_AIM_ASSIST_CAP_DEG)
	if assist_cap > 0.0 and not core_positions.is_empty():
		dir = _apply_core_aim_assist(eval_pos, dir, core_positions, assist_cap)

	var base_spd: float = tempo.outbound_base_speed if tempo != null else config.base_speed
	var max_out_spd: float = tempo.outbound_max_speed if tempo != null else SweptPhysics.MAX_BALL_SPEED
	var out_speed: float = base_spd
	var hitstop: float = config.hitstop_early_late
	var is_meteor_hit: bool = false

	match grade:
		VoxelTypes.HitGrade.SWEET_SPOT:
			out_speed = base_spd * config.sweet_speed_mult
			hitstop = config.hitstop_sweet
			player.reset_dash_cooldown()
			if meteor_active:
				is_meteor_hit = true
				ball.meteor = true
				ball.pierce_charges = 4
				out_speed *= 1.08
			else:
				ball.meteor = false
				ball.pierce_charges = 2
		VoxelTypes.HitGrade.GOOD:
			out_speed = base_spd * 1.10
			hitstop = config.hitstop_good
			ball.meteor = false
			ball.pierce_charges = 0
		_:
			out_speed = base_spd
			hitstop = config.hitstop_early_late
			ball.meteor = false
			ball.pierce_charges = 0

	var chg_res: Dictionary = _apply_swing_charge_and_tier(ball, grade, is_meteor_hit, slugger_fever)
	var charge_t: int = int(chg_res["charge_t"])
	var charge_dmg_mult: float = float(chg_res["dmg_mult"])
	is_meteor_hit = bool(chg_res["meteor"])
	var resolved_tier: int = int(chg_res["tier"])
	out_speed *= float(chg_res["spd_mult"])

	if is_air_slam:
		out_speed *= config.air_slam_speed_mult
		hitstop += 0.015
	out_speed *= _combo_speed_mult * (1.0 + (_milestone_knockback_mult - 1.0) * 0.25)

	var primer_elem: int = _apply_archetype_and_element_effects(ball, player, grade, rel_x, active_evolutions)
	if grade == VoxelTypes.HitGrade.SWEET_SPOT:
		charge_dmg_mult *= maxf(1.0, config.sweet_spot_dmg_mult)

	var speed_cap: float = minf(max_out_spd * _combo_speed_mult * (1.15 if (is_meteor_hit or charge_t >= 3) else 1.0), SweptPhysics.MAX_BALL_SPEED)
	ball.forecourt_bounces = 0
	ball.worker_shot = false
	ball.last_hit_source = "player"
	ball.missed_by_player = false
	ball.flyby_cooldown = 0.0
	ball.impact_tier = resolved_tier
	ball.reserved_for_player = false
	ball.split_gen = 0
	ball.corridor_dmg_mult = 1.0
	ball.corridor_gate_mask = 0
	ball.pierce_charges += _milestone_pierce_bonus
	ball.crater_bonus = config.crater_bonus + _combo_crater_bonus + _milestone_crater_bonus
	ball.armor_pen_mult = config.armor_pen_mult
	ball.radius = VoxelTypes.BALL_RADIUS
	var is_demo_derby: bool = false
	if _leg_demo_derby:
		_demo_derby_hits += 1
		if _demo_derby_hits >= 5:
			_demo_derby_hits = 0
			is_demo_derby = true
			ball.radius = VoxelTypes.BALL_RADIUS * 1.45
			ball.crater_bonus += 1.8
	if _leg_wrecking_ball:
		out_speed *= 0.82
		ball.pierce_charges += 2
		ball.armor_pen_mult = maxf(ball.armor_pen_mult, 1.35)
	var derby_dmg_m: float = 1.50 if is_demo_derby else 1.0
	ball.dmg_mult = _swing_power_scale * maxf(1.0, charge_dmg_mult * maxf(1.0, player_power_mult) * _leg_dmg_mult * derby_dmg_m * _training_power_mult)
	ball.return_gravity = tempo.return_gravity if tempo != null else 13.0
	ball.pos = Vector3(eval_pos.x, eval_pos.y, minf(eval_pos.z, strike_z - 0.05))
	ball.speed = minf(out_speed, speed_cap)
	ball.vel = SweptPhysics.enforce_speed_and_min_vz(dir * ball.speed, ball.speed)
	ball.spin = Vector3(-rel_y * 3.0, rel_x * 4.5, 0.0)

	return {
		"type": "bat_hit",
		"source": "player",
		"ball_id": ball.id,
		"pos": ball.pos,
		"grade": grade,
		"dir": ball.vel.normalized(),
		"speed": ball.speed,
		"hitstop": hitstop + (0.018 if charge_t >= 3 else 0.0),
		"meteor": is_meteor_hit,
		"air_slam": is_air_slam,
		"element": ball.element,
		"overcharged": ball.overcharged,
		"charge_tier": charge_t,
		"impact_tier": resolved_tier,
		"evolution_id": ball.evolution_id,
		"cataclysm": charge_t >= 3,
		"dmg_mult": ball.dmg_mult,
		"archetype": config.archetype,
		"spin_y": ball.spin_y,
		"primer_element": primer_elem,
		"legendary_demo_derby": is_demo_derby,
	}


func set_legendary_context(econ: Variant, combo_val: int = 0, active_balls: int = 1) -> void:
	if econ == null:
		_leg_demo_derby = false
		_leg_wrecking_ball = false
		_leg_bell_ringer = false
		_leg_dmg_mult = 1.0
		return
	_leg_demo_derby = econ.has_legendary_effect("oversized_every_5th")
	_leg_wrecking_ball = econ.has_legendary_effect("heavy_slow_penetration")
	_leg_bell_ringer = econ.has_legendary_effect("perfect_circular_shockwave")
	var acc_m: float = 1.0
	if econ.has_legendary_effect("unspent_scrap_dmg"):
		acc_m = 1.0 + clampf(0.12 * (log(maxf(1.0, float(econ.scrap))) / log(10.0)), 0.0, 1.20)
	var show_m: float = 1.0
	if econ.has_legendary_effect("crowd_power_scale"):
		var fev: float = maxf(0.0, float(econ.rally_fever) - 1.0)
		var frz: int = econ.active_frenzies.size() if econ.active_frenzies is Array else 0
		show_m = 1.0 + clampf(float(maxi(0, combo_val)) * 0.008 + fev * 0.04 + float(frz) * 0.12, 0.0, 0.45)
	var ud_m: float = 1.65 if (econ.has_legendary_effect("lone_ball_bonus") and active_balls == 1) else 1.0
	_leg_dmg_mult = acc_m * show_m * ud_m


func set_training_mastery_bonus(power_mult: float, sweet_bonus_sec: float) -> void:
	_training_power_mult = clampf(power_mult, 1.0, 1.25)
	_training_sweet_bonus_sec = clampf(sweet_bonus_sec, 0.0, 0.015)


func _apply_archetype_and_element_effects(
	ball: VoxelTypes.BallState,
	player: PlayerController,
	grade: int,
	rel_x: float,
	active_evolutions: Dictionary
) -> int:
	if player.state.bat_element != VoxelTypes.Element.NONE and player.state.bat_elem_swings > 0:
		ball.element = player.state.bat_element
		ball.elem_charges = maxi(ball.elem_charges, 4)
		player.state.bat_elem_swings -= 1
		if player.state.bat_elem_swings <= 0:
			player.state.bat_element = VoxelTypes.Element.NONE

	var primer_elem: int = VoxelTypes.Element.NONE
	if config.dual_elem_primer:
		var cycle: Array[int] = [VoxelTypes.Element.FIRE, VoxelTypes.Element.FROST, VoxelTypes.Element.LIGHTNING]
		if ball.element == VoxelTypes.Element.NONE:
			ball.element = cycle[_alchemist_primer_idx % 3]
			ball.elem_charges = maxi(ball.elem_charges, 4)
			_alchemist_primer_idx = (_alchemist_primer_idx + 1) % 3
		var cur_idx: int = cycle.find(ball.element)
		primer_elem = cycle[(cur_idx + 1) % 3] if cur_idx >= 0 else cycle[_alchemist_primer_idx % 3]
		if player.state.bat_elem_swings <= 0:
			player.state.bat_element = primer_elem
			player.state.bat_elem_swings = 2

	if grade == VoxelTypes.HitGrade.SWEET_SPOT and ball.element != VoxelTypes.Element.NONE:
		ball.overcharged = true
		ball.elem_charges += 2
	else:
		ball.overcharged = false

	ball.evolution_id = str(active_evolutions.get(str(ball.element), ""))
	if config.magnus_spin:
		var raw_spin: float = rel_x * 11.0 + clampf(player.state.vel.x * 0.45, -5.0, 5.0)
		if absf(raw_spin) < 2.0:
			raw_spin = clampf(-player.state.aim_yaw * 9.0, -9.0, 9.0)
			if absf(raw_spin) < 1.5:
				raw_spin = 6.5 if (ball.id % 2 == 0) else -6.5
		ball.spin_y = clampf(raw_spin, -14.0, 14.0)
	else:
		ball.spin_y = 0.0
	return primer_elem


func _try_resolve_bunt_hit_3d(
	ball: VoxelTypes.BallState,
	player: PlayerController,
	strike_center: Vector3,
	extents: Vector3,
	active_evolutions: Dictionary = {}
) -> Dictionary:
	if not _segment_in_box(ball.prev_pos, ball.pos, ball.radius, strike_center, extents):
		return {}

	var dir: Vector3 = _crosshair_dir_from(player, ball.pos)
	# Bunt 0.65x Slow-Down: cushions fast returns into a precision crosshair lob for Split Gates!
	var base_bunt: float = tempo.bunt_speed if tempo != null else maxf(config.bunt_speed, BUNT_SPEED_3D)
	var out_speed: float = maxf(9.5, base_bunt * BUNT_SLOW_MULT)
	ball.meteor = false
	ball.overcharged = false
	ball.pierce_charges = 0
	ball.forecourt_bounces = 0
	ball.worker_shot = false
	ball.last_hit_source = "player"
	ball.missed_by_player = false
	ball.flyby_cooldown = 0.0
	ball.impact_tier = 0
	ball.evolution_id = str(active_evolutions.get(str(ball.element), ""))
	ball.reserved_for_player = false
	ball.split_gen = 0
	ball.corridor_dmg_mult = 1.0
	ball.corridor_gate_mask = 0
	ball.crater_bonus = 0.0
	ball.armor_pen_mult = 1.0
	ball.spin_y = 0.0
	ball.dmg_mult = 2.0
	ball.return_gravity = tempo.return_gravity if tempo != null else 13.0
	ball.pos.z = minf(ball.pos.z, strike_center.z - 0.05)
	ball.speed = out_speed
	ball.vel = SweptPhysics.enforce_speed_and_min_vz(dir * out_speed, out_speed)
	ball.spin = Vector3.ZERO

	return {
		"type": "bat_hit",
		"source": "player",
		"ball_id": ball.id,
		"pos": ball.pos,
		"grade": VoxelTypes.HitGrade.BUNT,
		"dir": ball.vel.normalized(),
		"speed": out_speed,
		"hitstop": 0.016,
		"meteor": false,
		"air_slam": false,
		"element": ball.element,
		"overcharged": false,
		"impact_tier": 0,
		"evolution_id": ball.evolution_id,
	}


func _ball_in_strike_zone(ball: VoxelTypes.BallState, extents: Vector3) -> bool:
	var center := Vector3(bat_pos.x, bat_pos.y, VoxelTypes.STRIKE_Z)
	return _segment_in_box(ball.prev_pos, ball.pos, ball.radius, center, extents)


func _try_resolve_swing_hit(
	ball: VoxelTypes.BallState,
	core_positions: Array[Vector3],
	meteor_active: bool
) -> Dictionary:
	if not _ball_in_strike_zone(ball, config.half_extents):
		return {}

	var eval_pos: Vector3 = ball.pos
	if ball.prev_pos.z < VoxelTypes.STRIKE_Z and ball.pos.z > VoxelTypes.STRIKE_Z:
		var seg_dz: float = ball.pos.z - ball.prev_pos.z
		if seg_dz > 1e-6:
			var cross_t: float = (VoxelTypes.STRIKE_Z - ball.prev_pos.z) / seg_dz
			eval_pos = ball.prev_pos.lerp(ball.pos, cross_t)

	var approach_vz: float = maxf(1.0, ball.vel.z)
	var t_err: float = (eval_pos.z - VoxelTypes.STRIKE_Z) / approach_vz
	var rel_x: float = clampf((eval_pos.x - bat_pos.x) / maxf(0.1, config.half_extents.x), -1.0, 1.0)
	var rel_y: float = clampf((eval_pos.y - bat_pos.y) / maxf(0.1, config.half_extents.y), -1.0, 1.0)
	var radial_ratio_sq: float = rel_x * rel_x + rel_y * rel_y

	var grade: int = VoxelTypes.HitGrade.GOOD
	if absf(t_err) <= config.sweet_spot_window:
		if radial_ratio_sq <= 0.7225: # 0.85^2
			grade = VoxelTypes.HitGrade.SWEET_SPOT
		else:
			grade = VoxelTypes.HitGrade.GOOD
	elif t_err < -config.sweet_spot_window:
		grade = VoxelTypes.HitGrade.EARLY
	else:
		grade = VoxelTypes.HitGrade.LATE

	var timing_norm: float = clampf(t_err / 0.08, -1.0, 1.0)
	var yaw_deg: float = clampf(timing_norm * 36.0 + rel_x * 16.0, -MAX_YAW_DEG, MAX_YAW_DEG)
	var pitch_deg: float = clampf(rel_y * MAX_PITCH_DEG, -MAX_PITCH_DEG, MAX_PITCH_DEG)

	var dir: Vector3 = _angles_to_forward_dir(yaw_deg, pitch_deg)
	dir = _apply_core_aim_assist(eval_pos, dir, core_positions, config.aim_assist_deg)

	var out_speed: float = config.base_speed
	var hitstop: float = config.hitstop_good * 0.75
	var is_meteor_hit: bool = false

	match grade:
		VoxelTypes.HitGrade.SWEET_SPOT:
			out_speed = config.base_speed * config.sweet_speed_mult
			hitstop = config.hitstop_sweet
			if meteor_active:
				is_meteor_hit = true
				ball.meteor = true
				ball.pierce_charges = 4
				out_speed *= 1.08
			else:
				ball.meteor = false
				ball.pierce_charges = 2
		VoxelTypes.HitGrade.GOOD:
			out_speed = config.base_speed * 1.08
			hitstop = config.hitstop_good
			ball.meteor = false
			ball.pierce_charges = 0
		_:
			out_speed = config.base_speed
			hitstop = config.hitstop_good * 0.75
			ball.meteor = false
			ball.pierce_charges = 0

	var legacy_tier: int = 3 if is_meteor_hit else (2 if grade == VoxelTypes.HitGrade.SWEET_SPOT else 0)
	ball.forecourt_bounces = 0
	ball.last_hit_source = "player"
	ball.missed_by_player = false
	ball.impact_tier = legacy_tier
	ball.pos = Vector3(eval_pos.x, eval_pos.y, minf(eval_pos.z, VoxelTypes.STRIKE_Z - 0.05))
	ball.speed = out_speed
	ball.vel = SweptPhysics.enforce_speed_and_min_vz(dir * out_speed, out_speed)
	ball.spin = Vector3(-pitch_deg * 0.12, yaw_deg * 0.18, 0.0)

	return {
		"type": "bat_hit",
		"ball_id": ball.id,
		"pos": ball.pos,
		"grade": grade,
		"dir": ball.vel.normalized(),
		"speed": out_speed,
		"hitstop": hitstop,
		"meteor": is_meteor_hit,
		"impact_tier": legacy_tier,
	}


func _try_resolve_bunt_hit(
	ball: VoxelTypes.BallState,
	core_positions: Array[Vector3]
) -> Dictionary:
	var bunt_extents := Vector3(
		config.half_extents.x * 0.95,
		config.half_extents.y * 0.95,
		config.half_extents.z * 0.85
	)
	if not _ball_in_strike_zone(ball, bunt_extents):
		return {}

	var rel_x: float = clampf((ball.pos.x - bat_pos.x) / maxf(0.1, bunt_extents.x), -1.0, 1.0)
	var rel_y: float = clampf((ball.pos.y - bat_pos.y) / maxf(0.1, bunt_extents.y), -1.0, 1.0)
	var yaw_deg: float = clampf(rel_x * 20.0, -24.0, 24.0)
	var pitch_deg: float = clampf(rel_y * 14.0 + 4.0, -18.0, 18.0)

	var dir: Vector3 = _angles_to_forward_dir(yaw_deg, pitch_deg)
	dir = _apply_core_aim_assist(ball.pos, dir, core_positions, config.aim_assist_deg * 0.8)

	var out_speed: float = config.bunt_speed
	ball.meteor = false
	ball.pierce_charges = 0
	ball.forecourt_bounces = 0
	ball.last_hit_source = "player"
	ball.missed_by_player = false
	ball.impact_tier = 0
	ball.pos.z = minf(ball.pos.z, VoxelTypes.STRIKE_Z - 0.05)
	ball.speed = out_speed
	ball.vel = SweptPhysics.enforce_speed_and_min_vz(dir * out_speed, out_speed)
	ball.spin = Vector3.ZERO

	return {
		"type": "bat_hit",
		"ball_id": ball.id,
		"pos": ball.pos,
		"grade": VoxelTypes.HitGrade.BUNT,
		"dir": ball.vel.normalized(),
		"speed": out_speed,
		"hitstop": 0.016,
		"meteor": false,
		"impact_tier": 0,
	}


static func _angles_to_forward_dir(yaw_deg: float, pitch_deg: float) -> Vector3:
	var yaw_rad: float = deg_to_rad(yaw_deg)
	var pitch_rad: float = deg_to_rad(pitch_deg)
	var cos_p: float = cos(pitch_rad)
	return Vector3(
		sin(yaw_rad) * cos_p,
		sin(pitch_rad),
		-cos(yaw_rad) * cos_p
	).normalized()


static func _apply_core_aim_assist(
	origin_pos: Vector3,
	dir: Vector3,
	core_positions: Array[Vector3],
	max_assist_deg: float
) -> Vector3:
	if core_positions.is_empty() or max_assist_deg <= 0.0:
		return dir

	var best_dot: float = COS_AIM_ASSIST_CONE
	var best_dir: Vector3 = dir
	var found: bool = false

	for core_pos: Vector3 in core_positions:
		var to_core: Vector3 = core_pos - origin_pos
		var dist_sq: float = to_core.length_squared()
		if dist_sq < 1e-4 or to_core.z >= 0.0:
			continue
		var target_dir: Vector3 = to_core / sqrt(dist_sq)
		var d: float = dir.dot(target_dir)
		if d > best_dot:
			best_dot = d
			best_dir = target_dir
			found = true

	if not found:
		return dir

	var best_angle: float = acos(clampf(best_dot, -1.0, 1.0))
	if best_angle < 1e-4:
		return dir

	var max_rad: float = deg_to_rad(max_assist_deg)
	var rot_rad: float = minf(best_angle, max_rad)
	var axis: Vector3 = dir.cross(best_dir)
	var axis_len_sq: float = axis.length_squared()
	if axis_len_sq < 1e-8:
		return dir
	return dir.rotated(axis / sqrt(axis_len_sq), rot_rad).normalized()
