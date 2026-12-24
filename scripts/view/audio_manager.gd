class_name AudioManager
extends Node

## 32 kHz procedural destruction audio engine (AudioSynthBank PCM, 32-voice pool, 48-slot granular scheduler, headless-safe).

const AudioSynthBankScript = preload("res://scripts/view/audio_synth_bank.gd")
const MusicDirectorScript = preload("res://scripts/view/music_director.gd")

const SAMPLE_RATE: int = 32000
const IMPACT_POOL_SIZE: int = 10
const WORLD_POOL_SIZE: int = 10
const DEBRIS_POOL_SIZE: int = 12
const MAX_GRAINS: int = 48
const PENTATONIC_SEMITONES: Array[int] = [0, 2, 4, 7, 9, 12, 14, 16, 19, 21, 24]

enum { AUDIO_STONE, AUDIO_DIRT, AUDIO_WOOD, AUDIO_METAL, AUDIO_GLASS, AUDIO_EXPLOSIVE, AUDIO_CORE, AUDIO_MAT_COUNT }
enum { ELEM_NONE, ELEM_FIRE, ELEM_FROST, ELEM_LIGHTNING, ELEM_POISON, ELEM_VOID }
enum { GRAIN_DEBRIS, GRAIN_FIRE_CRACKLE, GRAIN_LIGHTNING_TICK, GRAIN_TTI_TICK }
enum { SRC_BALL = 1, SRC_EXPLOSION = 2, SRC_COLLAPSE = 4, SRC_ELEMENT = 8 }

enum {
	CD_HIT, CD_SHATTER, CD_COLLAPSE, CD_BOUNCE, CD_WALL, CD_SPLIT, CD_SHOP, CD_REFINERY,
	CD_WORKER_BAT, CD_BUMPER, CD_LIGHTNING_FLYBY, CD_POISON, CD_ECHO_DEPLOY, CD_ECHO_SWING,
	CD_COMBO_BREAK, CD_CASCADE_BASS, CD_FINAL_SLOWMO, CD_TIER_EVO, CD_RECORD, CD_SHOCKWAVE,
	CD_VOID, CD_EVO_IMPACT, CD_EVO_UNLOCK, CD_BOSS_INTRO, CD_BOSS_PHASE, CD_BOSS_DEFEAT,
	CD_EARTHQUAKE, CD_SLEDGE, CD_RACKET, CD_GAUNTLET, CD_CORRIDOR, CD_CRATE,
	CD_SPEED_DEFLECT, CD_RESONANCE, CD_ROCKET_HISS, CD_CRANE_SNAP, CD_CRANE_SMASH,
	CD_CONDUIT_SURGE, CD_COLLAPSE_CRUSH, CD_CREAK, CD_SETTLE,
	CD_ROTOR_DETACH, CD_ROTOR_CRASH, CD_COUNT
}

const DEFAULT_WORLD_POS := Vector3(0.0, 5.0, -18.0)
const GRAVITY_REF := 28.0
const BALL_IMPACT_RATE_PER_SEC := 24.0
const BALL_IMPACT_BURST_CAP := 6.0

var _impact_voices: Array[AudioStreamPlayer] = []
var _world_voices: Array[AudioStreamPlayer3D] = []
var _debris_voices: Array[AudioStreamPlayer3D] = []
var _tti_voice: AudioStreamPlayer3D = null
var _collapse_voice: AudioStreamPlayer3D = null
var _music: MusicDirectorScript = null
var _impact_cursor := 0
var _world_cursor := 0
var _debris_cursor := 0

var _streams := {}
var _rng := RandomNumberGenerator.new()
var _cat_last_ms := PackedInt64Array()
var _ball_impact_tokens := BALL_IMPACT_BURST_CAP
var _ball_impact_refill_ms := 0
var _initialized := false
var _is_silent_env := false

var _frame_break_count := 0
var _frame_pos_sum := Vector3.ZERO
var _frame_min_x := 1e9
var _frame_max_x := -1e9
var _frame_mat_counts := PackedInt32Array()
var _frame_has_direct := false
var _frame_direct_pos := DEFAULT_WORLD_POS
var _frame_direct_mat := AUDIO_STONE
var _frame_direct_combo := 0
var _frame_has_core := false
var _frame_source_mask := 0

var _grain_active := PackedByteArray()
var _grain_delay := PackedFloat32Array()
var _grain_pos := PackedVector3Array()
var _grain_mat := PackedInt32Array()
var _grain_vol_db := PackedFloat32Array()
var _grain_pitch := PackedFloat32Array()
var _grain_kind := PackedByteArray()
var _active_grain_count := 0
var _grain_cooldown := 0.0
var _grain_write_cursor := 0


func _ready() -> void:
	_ensure_initialized()


func _exit_tree() -> void:
	for p: AudioStreamPlayer in _impact_voices:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	_clear_3d_pool(_world_voices)
	_clear_3d_pool(_debris_voices)
	_stop_3d(_tti_voice)
	_stop_3d(_collapse_voice)
	_impact_voices.clear()
	_tti_voice = null
	_collapse_voice = null
	_music = null
	_streams.clear()
	_reset_grain_pool()
	_reset_frame_aggregator()


func _stop_3d(p: AudioStreamPlayer3D) -> void:
	if is_instance_valid(p):
		p.stop()
		p.stream = null


func _clear_3d_pool(pool: Array[AudioStreamPlayer3D]) -> void:
	for p: AudioStreamPlayer3D in pool:
		_stop_3d(p)
	pool.clear()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_rng.seed = 9481723

	_cat_last_ms.resize(CD_COUNT)
	_cat_last_ms.fill(0)
	_frame_mat_counts.resize(AUDIO_MAT_COUNT)
	_frame_mat_counts.fill(0)
	_grain_active.resize(MAX_GRAINS)
	_grain_delay.resize(MAX_GRAINS)
	_grain_pos.resize(MAX_GRAINS)
	_grain_mat.resize(MAX_GRAINS)
	_grain_vol_db.resize(MAX_GRAINS)
	_grain_pitch.resize(MAX_GRAINS)
	_grain_kind.resize(MAX_GRAINS)
	_reset_grain_pool()
	_reset_frame_aggregator()

	_is_silent_env = AudioServer.get_driver_name() == "Dummy" or DisplayServer.get_name() == "headless"
	var sfx_idx: int = _ensure_bus(&"SFX", &"Master")
	_ensure_music_director()
	if _is_silent_env:
		return

	if sfx_idx >= 0 and AudioServer.get_bus_effect_count(sfx_idx) == 0:
		var comp := AudioEffectCompressor.new()
		comp.threshold = -8.0
		comp.ratio = 3.0
		comp.attack_us = 6000.0
		comp.release_ms = 90.0
		AudioServer.add_bus_effect(sfx_idx, comp)

		var lim := AudioEffectLimiter.new()
		lim.ceiling_db = -1.0
		lim.threshold_db = -1.5
		AudioServer.add_bus_effect(sfx_idx, lim)

	_ensure_bus(&"SFX_Impact", &"SFX")
	var world_idx: int = _ensure_bus(&"SFX_World", &"SFX")
	if world_idx >= 0 and AudioServer.get_bus_effect_count(world_idx) == 0:
		var rev := AudioEffectReverb.new()
		rev.room_size = 0.32
		rev.damping = 0.62
		rev.spread = 0.80
		rev.wet = 0.14
		rev.dry = 0.94
		AudioServer.add_bus_effect(world_idx, rev)

	for i: int in range(IMPACT_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "ImpactVoice_%d" % i
		p.bus = &"SFX_Impact"
		add_child(p)
		_impact_voices.append(p)
	for i: int in range(WORLD_POOL_SIZE):
		var p3: AudioStreamPlayer3D = _create_world_player("WorldVoice_%d" % i, &"SFX_World")
		add_child(p3)
		_world_voices.append(p3)
	for i: int in range(DEBRIS_POOL_SIZE):
		var pd: AudioStreamPlayer3D = _create_world_player("DebrisVoice_%d" % i, &"SFX_World")
		add_child(pd)
		_debris_voices.append(pd)

	_tti_voice = _create_world_player("TtiStereoVoice", &"SFX_Impact")
	_tti_voice.panning_strength = 0.78
	_tti_voice.unit_size = 32.0
	add_child(_tti_voice)

	_collapse_voice = _create_world_player("CollapseRumbleVoice", &"SFX_World")
	_collapse_voice.unit_size = 36.0
	_collapse_voice.panning_strength = 0.45
	add_child(_collapse_voice)

	_generate_all_streams()


func _generate_all_streams() -> void:
	_streams = AudioSynthBankScript.build_all_streams()


func _ensure_music_director() -> void:
	if is_instance_valid(_music):
		return
	var existing: Node = get_node_or_null("MusicDirector")
	if existing is MusicDirectorScript:
		_music = existing as MusicDirectorScript
		return
	_music = MusicDirectorScript.new()
	_music.name = "MusicDirector"
	add_child(_music)


func sync_music_state(phase: int, combo: int, frenzy_active: bool, boss_active: bool, dt: float) -> void:
	_ensure_initialized()
	if is_instance_valid(_music):
		_music.sync_music_state(phase, combo, frenzy_active, boss_active, dt)


func set_music_volume_linear(vol: float) -> void:
	_ensure_initialized()
	if is_instance_valid(_music):
		_music.set_music_volume_linear(vol)


func _ready_to_play() -> bool:
	_ensure_initialized()
	return not _is_silent_env


func _world_pos(pos: Vector3) -> Vector3:
	return pos if pos != Vector3.ZERO else DEFAULT_WORLD_POS


func _ensure_bus(bus_name: StringName, send_to: StringName) -> int:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx == -1:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, send_to)
	return idx


func _create_world_player(node_name: String, bus_name: StringName) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = node_name
	p.bus = bus_name
	p.unit_size = 28.0
	p.max_distance = 96.0
	p.max_db = 3.0
	p.panning_strength = 0.65
	p.attenuation_filter_cutoff_hz = 18500.0
	p.attenuation_filter_db = -6.0
	return p


func _reset_grain_pool() -> void:
	_grain_active.fill(0)
	_grain_delay.fill(0.0)
	_active_grain_count = 0
	_grain_cooldown = 0.0
	_grain_write_cursor = 0


func _reset_frame_aggregator() -> void:
	_frame_break_count = 0
	_frame_pos_sum = Vector3.ZERO
	_frame_min_x = 1e9
	_frame_max_x = -1e9
	if _frame_mat_counts.size() == AUDIO_MAT_COUNT:
		_frame_mat_counts.fill(0)
	_frame_has_direct = false
	_frame_direct_pos = DEFAULT_WORLD_POS
	_frame_direct_mat = AUDIO_STONE
	_frame_direct_combo = 0
	_frame_has_core = false
	_frame_source_mask = 0


func _rr(lo: float, hi: float) -> float:
	return _rng.randf_range(lo, hi)


func _int_db(intensity: float, scale: float = 4.5, lo: float = -5.0, hi: float = 2.0) -> float:
	return clampf((clampf(intensity, 0.25, 1.5) - 1.0) * scale, lo, hi)


func play_swing_start(meteor_ready: bool = false) -> void:
	if not _ready_to_play():
		return
	_play_impact(&"bat_whoosh", -4.2 if meteor_ready else -6.4, _rr(1.08, 1.18) if meteor_ready else _rr(0.94, 1.06))
	if meteor_ready:
		_play_impact(&"elem_fire_crackle", -9.5, _rr(0.95, 1.12))


func play_bat_hit(grade: int, meteor: bool, streak: int = 0) -> void:
	if not _ready_to_play():
		return
	if meteor:
		_play_impact(&"bat_meteor", -0.6, _rr(0.98, 1.03))
		return
	match grade:
		VoxelTypes.HitGrade.SWEET_SPOT:
			_play_impact(&"bat_sweet", -1.0, (1.0 + clampf(float(maxi(0, streak - 1)) * 0.045, 0.0, 0.14)) * _rr(0.985, 1.015))
		VoxelTypes.HitGrade.BUNT:
			_play_impact(&"bat_bunt", -3.8, _rr(0.96, 1.04))
		_:
			_play_impact(&"bat_good", -2.0, _rr(0.95, 1.06))


func play_brick_hit(mat_kind: int, pos: Vector3 = Vector3.ZERO, audio_mat: int = -1) -> void:
	var duck_db: float = _try_ball_impact_slot(CD_HIT, 36)
	if duck_db < -100.0:
		return
	var am: int = clampi(audio_mat if audio_mat >= 0 else AudioSynthBankScript.infer_audio_mat(mat_kind), 0, AUDIO_MAT_COUNT - 1)
	_play_world(AudioSynthBankScript.HIT_STREAM_BY_MAT[am], _world_pos(pos), AudioSynthBankScript.HIT_VOL_BY_MAT[am] + duck_db, _rr(0.90, 1.15))


func play_brick_break(combo: int, kind: int, pos: Vector3 = Vector3.ZERO, audio_mat: int = -1) -> void:
	_ensure_initialized()
	var am: int = audio_mat if audio_mat >= 0 else AudioSynthBankScript.infer_audio_mat(kind)
	if kind == VoxelTypes.BrickKind.CORE or am == AUDIO_CORE:
		_play_impact(&"core_break", -0.8, 1.0)
		return
	queue_voxel_break(_world_pos(pos), am, "ball", combo)


func queue_voxel_break(pos: Vector3, audio_mat: int = AUDIO_STONE, source: String = "ball", combo: int = 0) -> void:
	_ensure_initialized()
	var am: int = clampi(audio_mat, 0, AUDIO_MAT_COUNT - 1)
	if am == AUDIO_CORE:
		_frame_has_core = true
	_frame_break_count += 1
	_frame_pos_sum += pos
	_frame_min_x = minf(_frame_min_x, pos.x)
	_frame_max_x = maxf(_frame_max_x, pos.x)
	_frame_mat_counts[am] += 1

	match source:
		"explosion":
			_frame_source_mask |= SRC_EXPLOSION
		"collapse":
			_frame_source_mask |= SRC_COLLAPSE
		"element":
			_frame_source_mask |= SRC_ELEMENT
		_:
			_frame_source_mask |= SRC_BALL
			if not _frame_has_direct:
				_frame_has_direct = true
				_frame_direct_pos = pos
				_frame_direct_mat = am
				_frame_direct_combo = combo


func flush_frame_destruction() -> void:
	if _frame_break_count <= 0:
		return
	var dom_mat: int = AUDIO_STONE
	var dom_cnt: int = -1
	var sec_mat: int = -1
	var sec_cnt: int = 0
	for m: int in range(AUDIO_MAT_COUNT):
		var c: int = _frame_mat_counts[m]
		if c > dom_cnt:
			sec_mat = dom_mat
			sec_cnt = dom_cnt
			dom_mat = m
			dom_cnt = c
		elif c > sec_cnt:
			sec_mat = m
			sec_cnt = c

	if _is_silent_env:
		_reset_frame_aggregator()
		return
	if _frame_has_core:
		_play_impact(&"core_break", -0.8, 1.0)

	var count: int = _frame_break_count
	if count < 4 and (_frame_source_mask & (SRC_EXPLOSION | SRC_COLLAPSE)) == 0:
		var duck_db: float = _try_ball_impact_slot(CD_SHATTER, 32)
		if duck_db >= -100.0:
			var wpos: Vector3 = _frame_direct_pos if _frame_has_direct else (_frame_pos_sum / float(count))
			var mat_to_play: int = _frame_direct_mat if _frame_has_direct else dom_mat
			_play_material_break(mat_to_play, wpos, -2.8 + duck_db, _rr(0.90, 1.12))
			if _frame_has_direct and _frame_direct_combo > 0:
				var semi: float = float(PENTATONIC_SEMITONES[clampi(_frame_direct_combo - 1, 0, PENTATONIC_SEMITONES.size() - 1)])
				_play_impact(&"combo_glint", -10.8, pow(2.0, semi / 12.0) * _rr(0.992, 1.008))
			for _k: int in range(mini(2, count)):
				var gp := Vector3(wpos.x + _rr(-0.6, 0.6), maxf(0.2, wpos.y * 0.25), wpos.z + _rr(-0.5, 0.5))
				_enqueue_grain(_rr(0.18, 0.42), gp, mat_to_play, _rr(-15.5, -12.0), _rr(0.90, 1.28), GRAIN_DEBRIS)
		_reset_frame_aggregator()
		return

	var centroid: Vector3 = _frame_pos_sum / float(count)
	var spread_x: float = maxf(1.6, _frame_max_x - _frame_min_x)
	var mass_norm: float = clampf(float(count) / 140.0, 0.0, 1.0)
	var gain_boost: float = minf(2.6, log(float(maxi(1, count))) * 0.55)
	var heavy_pitch: float = lerpf(1.0, 0.76, mass_norm) * _rr(0.95, 1.05)

	_play_material_break(dom_mat, centroid, -2.6 + gain_boost, heavy_pitch)
	if sec_mat >= 0 and sec_mat != dom_mat and sec_cnt >= maxi(2, count / 4):
		_play_material_break(sec_mat, centroid + Vector3(_rr(-spread_x * 0.3, spread_x * 0.3), 0.0, 0.0), -5.8 + gain_boost * 0.6, heavy_pitch * _rr(0.94, 1.08))
	if count >= 10 or (_frame_source_mask & SRC_COLLAPSE) != 0:
		_trigger_collapse_rumble(centroid, mass_norm)
	_schedule_debris_rain(centroid, count, dom_mat, sec_mat if sec_cnt >= maxi(2, count / 5) else dom_mat, spread_x)
	_reset_frame_aggregator()


func tick(dt: float) -> void:
	if _frame_break_count > 0:
		flush_frame_destruction()
	if _is_silent_env or _active_grain_count <= 0:
		return
	var step_dt: float = clampf(dt, 0.0, 0.1)
	if _grain_cooldown > 0.0:
		_grain_cooldown = maxf(0.0, _grain_cooldown - step_dt)

	for i: int in range(MAX_GRAINS):
		if _grain_active[i] == 0:
			continue
		var d: float = _grain_delay[i] - step_dt
		_grain_delay[i] = d
		if d > 0.0:
			continue
		if _grain_cooldown <= 0.0 or _grain_kind[i] == GRAIN_TTI_TICK:
			_fire_grain(i)
			_grain_active[i] = 0
			_active_grain_count = maxi(0, _active_grain_count - 1)
			if _grain_kind[i] != GRAIN_TTI_TICK:
				_grain_cooldown = lerpf(0.035, 0.024, clampf(float(_active_grain_count) / 24.0, 0.0, 1.0))
		elif d < -0.14:
			_grain_active[i] = 0
			_active_grain_count = maxi(0, _active_grain_count - 1)


func play_explosion(pos: Vector3 = Vector3.ZERO) -> void:
	play_explosion_ext(pos, 0, 16)


func play_explosion_ext(pos: Vector3, chain_depth: int = 0, destroyed_count: int = 16) -> void:
	if not _ready_to_play():
		return
	var wpos: Vector3 = _world_pos(pos)
	var depth: int = clampi(chain_depth, 0, 8)
	var mass_t: float = clampf(float(maxi(1, destroyed_count)) / 80.0, 0.0, 1.0)
	var chain_pitch: float = lerpf(1.0, 0.76, clampf(float(depth) * 0.24, 0.0, 1.0))
	var chain_duck_db: float = -minf(5.5, float(depth) * 1.45)
	_play_world(&"exp_crack", wpos, -1.4 + chain_duck_db * 0.65 + mass_t * 1.2, chain_pitch * _rr(0.95, 1.07))
	_play_world(&"exp_sub_tail", wpos, -0.8 + chain_duck_db + mass_t * 1.4, chain_pitch * lerpf(1.04, 0.86, mass_t) * _rr(0.97, 1.03))


func play_collapse(pos: Vector3, count: int, dominant_mat: int = AUDIO_STONE, spread_x: float = 3.0) -> void:
	if not _ready_to_play():
		return
	var wpos: Vector3 = _world_pos(pos)
	var clamped_count: int = maxi(4, count)
	var dom: int = clampi(dominant_mat, 0, AUDIO_MAT_COUNT - 1)
	var mass_norm: float = clampf(float(clamped_count) / 140.0, 0.12, 1.0)
	_trigger_collapse_rumble(wpos, mass_norm)
	_play_material_break(dom, wpos, -2.0 + mass_norm * 1.8, lerpf(0.96, 0.74, mass_norm))
	_schedule_debris_rain(wpos, clamped_count, dom, dom, maxf(1.8, spread_x))


func play_element_fx(element: int, action: String, pos: Vector3 = Vector3.ZERO, intensity: float = 1.0, jumps: int = 1) -> void:
	if not _ready_to_play():
		return
	var wpos: Vector3 = _world_pos(pos)
	var gain_db: float = _int_db(intensity, 4.5, -5.0, 2.5)
	match element:
		ELEM_FIRE:
			if action == "crackle":
				_play_world(&"elem_fire_crackle", wpos, -6.5 + gain_db, _rr(0.86, 1.24))
			else:
				_play_world(&"elem_fire_whoosh", wpos, -2.4 + gain_db, _rr(0.92, 1.08))
				for _k: int in range(clampi(int(roundf(2.0 + intensity * 2.5)), 2, 5)):
					_enqueue_grain(_rr(0.05, 0.36), wpos + Vector3(_rr(-1.4, 1.4), _rr(0.0, 1.2), _rr(-1.0, 1.0)), AUDIO_WOOD, _rr(-11.5, -7.5) + gain_db * 0.5, _rr(0.85, 1.32), GRAIN_FIRE_CRACKLE)
		ELEM_FROST:
			if action == "shatter" or action == "thermal_shock":
				_play_world(&"elem_frost_shatter", wpos, -1.6 + gain_db, _rr(0.94, 1.08))
				_play_world(&"glass_break_0", wpos, -4.5 + gain_db, _rr(1.06, 1.24))
				if action == "thermal_shock":
					_play_world(&"exp_crack", wpos, -2.2 + gain_db, 1.12)
				_schedule_debris_rain(wpos, 18, AUDIO_GLASS, AUDIO_GLASS, 2.6)
			else:
				_play_world(&"elem_frost_freeze", wpos, -2.6 + gain_db, _rr(0.95, 1.08))
		ELEM_LIGHTNING:
			_play_impact(&"elem_lightning_zap", -1.8 + gain_db, _rr(0.94, 1.08))
			for j: int in range(clampi(jumps, 1, 6)):
				_enqueue_grain(0.018 * float(j + 1) + _rr(0.0, 0.012), wpos + Vector3(_rr(-2.2, 2.2), _rr(-0.8, 1.4), _rr(-1.5, 1.5)), AUDIO_METAL, -5.2 - float(j) * 0.8 + gain_db * 0.5, _rr(0.92, 1.36), GRAIN_LIGHTNING_TICK)
		ELEM_POISON:
			play_poison_splash(intensity, wpos)
		ELEM_VOID:
			if action == "crush":
				_play_world(&"void_well", wpos, -11.0 + gain_db, _rr(1.35, 1.6))
			else:
				play_void_well(wpos)
		_:
			_play_impact(&"core_break", -2.5 + gain_db, _rr(0.92, 1.08))


func play_turret_fire(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_now(&"turret_fire", pos, -2.2, _rr(0.92, 1.08))


func play_shield_deflect(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_now(&"shield_deflect", pos, -2.8, _rr(0.94, 1.12))


func play_vault_unlock(pos: Vector3 = Vector3.ZERO) -> void:
	if _ready_to_play():
		_play_world(&"vault_unlock", _world_pos(pos), -1.2, 1.0)
		_play_impact(&"combo_glint", -4.5, 1.5)


func play_prism_split(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_now(&"prism_split", pos, -2.0, _rr(0.97, 1.05))


func play_bumper(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_budget(CD_BUMPER, 45, &"bumper_boing", pos, -2.4, _rr(0.92, 1.16))


func play_worker_bat_hit(pos: Vector3 = Vector3.ZERO, is_pro: bool = false) -> void:
	var duck_db: float = _try_ball_impact_slot(CD_WORKER_BAT, 48)
	if duck_db >= -100.0:
		_play_world(&"bat_sweet" if is_pro else &"bat_good", pos if pos != Vector3.ZERO else Vector3(0.0, 1.8, -2.0), (-5.2 if is_pro else -6.4) + duck_db, _rr(0.92, 1.12))


func play_shop_buy() -> void:
	_play_impact_cd(CD_SHOP, 45, &"shop_buy", -2.2, _rr(0.98, 1.05))


func play_golden_spawn() -> void:
	_play_impact_now(&"golden_spawn", -1.4)


func play_golden_smash() -> void:
	if not _ready_to_play():
		return
	_play_impact(&"golden_smash", -0.6, 1.0)
	for k: int in range(8):
		_enqueue_grain(0.06 + float(k) * 0.055 + _rr(0.0, 0.025), Vector3(_rr(-8.0, 8.0), _rr(2.5, 7.0), _rr(-20.0, -6.0)), AUDIO_GLASS, lerpf(-9.0, -15.5, float(k) / 8.0), _rr(1.05, 1.45), GRAIN_DEBRIS)


func play_split_gate(pos: Vector3 = Vector3.ZERO, mult: int = 2) -> void:
	var pm: float = 1.498 if mult >= 10 else (1.260 if mult >= 5 else (1.122 if mult >= 3 else 1.0))
	_play_world_budget(CD_SPLIT, 48, &"split_gate", pos, -2.2, pm * _rr(0.98, 1.03))


func play_orbital_beam(pos: Vector3 = Vector3.ZERO) -> void:
	if not _ready_to_play():
		return
	var wpos: Vector3 = _world_pos(pos)
	_play_world(&"orbital_beam", wpos, -0.4, _rr(0.97, 1.03))
	_play_impact(&"exp_crack", -2.2, 0.84)
	_trigger_collapse_rumble(wpos, 0.95)
	_schedule_debris_rain(wpos, 96, AUDIO_STONE, AUDIO_METAL, 8.0)


func play_ascension() -> void:
	_play_impact_now(&"ascension", -0.8)


func play_stage_expand() -> void:
	_play_impact_now(&"stage_expand", -1.0)


func play_charge_ready(tier: int = 1) -> void:
	if not _ready_to_play():
		return
	var t: int = clampi(tier, 1, 3)
	_play_impact(&"charge_ready", -4.2 + float(t - 1) * 1.1, 1.0 if t == 1 else (1.26 if t == 2 else 1.50))


func play_currency_unlock(currency_id: String = "") -> void:
	if not _ready_to_play():
		return
	match currency_id.to_lower():
		"shards":
			_play_impact(&"currency_unlock", -1.0, 1.06)
			_play_impact(&"prism_split", -7.5, 1.12)
		"essence":
			_play_impact(&"currency_unlock", -0.8, 1.18)
			_play_impact(&"elem_frost_freeze", -9.5, 1.08)
		"permits":
			_play_impact(&"currency_unlock", -0.8, 0.94)
			_play_impact(&"vault_unlock", -7.0, 1.04)
		"relics":
			_play_impact(&"currency_unlock", -0.6, 0.84)
			_play_impact(&"exp_sub_tail", -7.5, 0.88)
			_play_impact(&"combo_glint", -6.0, 1.50)
		_:
			_play_impact(&"currency_unlock", -1.0, 1.0)


func play_refinery_transmute() -> void:
	_play_impact_cd(CD_REFINERY, 65, &"refinery_transmute", -1.8, _rr(0.97, 1.05))


func play_lightning_flyby(intensity: float = 1.0, pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_budget(CD_LIGHTNING_FLYBY, 42, &"lightning_flyby", pos, -4.2 + _int_db(intensity, 4.0, -4.5), _rr(0.88, 1.24))


func play_poison_splash(intensity: float = 1.0, pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_budget(CD_POISON, 55, &"poison_splash", pos, -3.2 + _int_db(intensity, 4.0, -4.5), _rr(0.90, 1.14))


func play_void_well(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_cd(CD_VOID, 70, &"void_well", pos, -2.6, _rr(0.94, 1.06))


func play_void_implode(pos: Vector3 = Vector3.ZERO, intensity: float = 1.0) -> void:
	if not _ready_to_play():
		return
	var gain_db: float = _int_db(maxf(intensity, 0.5), 4.0, -2.5)
	_play_world(&"void_implode", _world_pos(pos), -1.2 + gain_db, _rr(0.95, 1.05))
	_play_impact(&"exp_sub_tail", -6.5 + gain_db, 0.82)


func play_echo_clone_deploy(pos: Vector3 = Vector3.ZERO) -> void:
	_play_hero_cd(CD_ECHO_DEPLOY, 45, &"echo_clone_deploy", pos, -2.6, -6.5, 0.96, 1.06)


func play_echo_clone_swing(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_budget(CD_ECHO_SWING, 45, &"echo_clone_swing", pos if pos != Vector3.ZERO else Vector3(0.0, 1.8, -2.0), -4.4, _rr(0.94, 1.12))


func play_combo_break() -> void:
	_play_impact_cd(CD_COMBO_BREAK, 120, &"combo_break", -4.2, _rr(0.97, 1.03))


func play_contract_offer() -> void:
	_play_impact_now(&"contract_offer", -4.6)


func play_contract_accept() -> void:
	_play_impact_now(&"contract_accept", -2.2)


func play_contract_progress() -> void:
	_play_impact_now(&"contract_progress", -2.0)


func play_contract_complete() -> void:
	_play_impact_now(&"contract_complete", -1.2)


func play_cascade_bass(mass_voxels: int, pos: Vector3 = Vector3.ZERO) -> void:
	var mass_t: float = clampf(float(maxi(1, mass_voxels)) / 350.0, 0.0, 1.0)
	_play_world_cd(CD_CASCADE_BASS, 240, &"cascade_bass", pos, lerpf(-7.5, -0.6, mass_t), lerpf(1.12, 0.76, mass_t) * _rr(0.96, 1.04))


func play_final_core_slowmo() -> void:
	_play_impact_cd(CD_FINAL_SLOWMO, 350, &"final_core_slowmo", -0.8)


func play_tier_evolution(tier: int) -> void:
	var t: int = clampi(tier, 0, 5)
	_play_impact_cd(CD_TIER_EVO, 120, &"tier_evolution", -1.4 + float(t) * 0.16, 0.94 + float(t) * 0.055)


func play_record_fanfare() -> void:
	_play_impact_cd(CD_RECORD, 250, &"record_fanfare", -1.2)


func play_shockwave_ripple(intensity: float = 1.0, pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_cd(CD_SHOCKWAVE, 95, &"shockwave_ripple", pos, -3.2 + _int_db(intensity), _rr(0.92, 1.12))


func play_evolution_impact(evo_id: String, tier: int, pos: Vector3 = Vector3.ZERO) -> void:
	var duck_db: float = _try_ball_impact_slot(CD_EVO_IMPACT, 55)
	if duck_db < -100.0:
		return
	var t: int = clampi(tier, 1, 3)
	var wpos: Vector3 = _world_pos(pos)
	_play_world(AudioSynthBankScript.resolve_evo_stream_key(evo_id), wpos, -2.8 + float(t - 1) * 1.1 + duck_db, lerpf(1.06, 0.86, float(t - 1) * 0.5) * _rr(0.96, 1.04))
	if t >= 3:
		if evo_id == "fire_supernova" or evo_id == "fire_cluster_bomb":
			_play_world(&"exp_crack", wpos, -3.5 + duck_db, 0.92)
		elif evo_id == "std_planet_crusher":
			_trigger_collapse_rumble(wpos, 0.55)


func play_evolution_unlock() -> void:
	_play_impact_cd(CD_EVO_UNLOCK, 180, &"evo_unlock", -1.0)


func play_boss_intro() -> void:
	_play_impact_cd(CD_BOSS_INTRO, 500, &"boss_intro", -0.8)


func play_boss_phase_shift() -> void:
	_play_impact_cd(CD_BOSS_PHASE, 250, &"boss_phase_shift", -1.0)


func play_boss_defeat() -> void:
	_play_impact_cd(CD_BOSS_DEFEAT, 500, &"boss_defeat", -0.6)


func play_earthquake_tremor(intensity: float = 1.0) -> void:
	_play_impact_cd(CD_EARTHQUAKE, 350, &"earthquake_tremor", -2.4 + _int_db(intensity), _rr(0.92, 1.08))


func play_sledge_slam(pos: Vector3 = Vector3.ZERO) -> void:
	_play_hero_cd(CD_SLEDGE, 65, &"sledge_slam", pos, -1.0, -5.5, 0.95, 1.05)


func play_racket_volley(pos: Vector3 = Vector3.ZERO) -> void:
	_play_hero_cd(CD_RACKET, 40, &"racket_volley", pos, -2.0, -6.5, 0.95, 1.08)


func play_gauntlet_strike(pos: Vector3 = Vector3.ZERO) -> void:
	_play_hero_cd(CD_GAUNTLET, 45, &"gauntlet_strike", pos, -1.6, -6.0, 0.96, 1.06)


func play_corridor_boost(is_slow: bool = false, pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_budget(CD_CORRIDOR, 48, &"corridor_slow" if is_slow else &"corridor_boost", pos, -2.4, _rr(0.96, 1.06))


func play_crate_pickup(pos: Vector3 = Vector3.ZERO) -> void:
	_play_hero_cd(CD_CRATE, 80, &"crate_pickup", pos, -1.6, -5.5, 0.98, 1.04)


func play_speed_deflect(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_budget(CD_SPEED_DEFLECT, 45, &"speed_deflect", pos, -2.6, _rr(0.94, 1.12))


func play_resonance_shatter(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_cd(CD_RESONANCE, 65, &"resonance_shatter", pos, -1.4, _rr(0.96, 1.06))


func play_rocket_tank_hiss(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_cd(CD_ROCKET_HISS, 75, &"rocket_tank_hiss", pos, -1.6, _rr(0.94, 1.08))


func play_crane_cable_snap(pos: Vector3 = Vector3.ZERO) -> void:
	_play_hero_cd(CD_CRANE_SNAP, 90, &"crane_cable_snap", pos, -2.2, -1.8, 0.96, 1.06)


func play_crane_smash(pos: Vector3 = Vector3.ZERO) -> void:
	_play_hero_cd(CD_CRANE_SMASH, 85, &"crane_smash", pos, -1.4, -0.8, 0.92, 1.04)


func play_conduit_surge(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_cd(CD_CONDUIT_SURGE, 55, &"conduit_surge", pos, -1.8, _rr(0.92, 1.12))


func play_collapse_crush(mass: int = 40, pos: Vector3 = Vector3.ZERO) -> void:
	if not _try_cooldown_slot(CD_COLLAPSE_CRUSH, 130):
		return
	var m: float = clampf(float(maxi(1, mass)) / 180.0, 0.0, 1.0)
	var pit: float = lerpf(1.08, 0.78, m) * _rr(0.96, 1.04)
	_play_world(&"collapse_crush", _world_pos(pos), lerpf(-4.2, -0.4, m), pit)
	if mass >= 50:
		_play_impact(&"collapse_crush", -5.8, pit * 0.92)


func play_structure_creak(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_cd(CD_CREAK, 180, &"structure_creak", pos, -2.0, _rr(0.90, 1.08))


func play_rubble_settle(pos: Vector3 = Vector3.ZERO) -> void:
	_play_world_cd(CD_SETTLE, 220, &"rubble_settle", pos, -3.4, _rr(0.92, 1.10))


func play_rotor_detach(pos: Vector3 = Vector3.ZERO) -> void:
	_play_hero_cd(CD_ROTOR_DETACH, 80, &"rotor_detach", pos, -2.0, -1.4, 0.94, 1.08)


func play_rotor_crash(pos: Vector3 = Vector3.ZERO) -> void:
	_play_hero_cd(CD_ROTOR_CRASH, 85, &"rotor_crash", pos, -1.6, -1.0, 0.92, 1.06)


func play_dash() -> void:
	_play_impact_now(&"bat_whoosh", -5.8, _rr(1.22, 1.36))


func play_parry_fireball(pos: Vector3 = Vector3.ZERO) -> void:
	if not _ready_to_play():
		return
	_play_impact(&"bat_sweet", -0.8, 1.08)
	_play_world(&"elem_fire_whoosh", pos if pos != Vector3.ZERO else Vector3(0.0, 2.0, 0.0), -3.5, 1.15)


func notify_rubble_bounce(pos: Vector3, audio_mat: int = AUDIO_STONE, speed: float = 6.0) -> void:
	if speed >= 2.2 and _try_cooldown_slot(CD_BOUNCE, 55):
		_play_debris_mat(audio_mat, pos, lerpf(-18.5, -9.5, clampf((speed - 2.0) / 14.0, 0.0, 1.0)), _rr(0.84, 1.30))


func play_wall_bounce(pos: Vector3 = Vector3.ZERO) -> void:
	var duck_db: float = _try_ball_impact_slot(CD_WALL, 44)
	if duck_db < -100.0:
		return
	var p: float = _rr(0.92, 1.12)
	if pos != Vector3.ZERO:
		_play_world(&"wall_tick", pos, -6.5 + duck_db, p)
	else:
		_play_impact(&"wall_tick", -7.5 + duck_db, p)


func play_tti_cue(intercept_x: float = 0.0, ball_speed: float = 22.0) -> void:
	if not _ready_to_play():
		return
	var spd_norm: float = clampf((ball_speed - 16.0) / 16.0, 0.0, 1.0)
	var pitch: float = lerpf(0.94, 1.16, spd_norm)
	if is_instance_valid(_tti_voice) and _streams.has(&"tti_cue"):
		_play_3d_voice(_tti_voice, &"tti_cue", Vector3(clampf(intercept_x, -10.0, 10.0), 3.0, -2.0), -8.0, pitch)
	else:
		_play_impact(&"tti_cue", -8.2, pitch)
	if ball_speed > 26.0:
		_enqueue_grain(0.058, Vector3(clampf(intercept_x, -10.0, 10.0), 3.0, -1.0), AUDIO_WOOD, -10.2, lerpf(1.0, 1.15, spd_norm), GRAIN_TTI_TICK)


func play_ball_missed() -> void:
	_play_impact_now(&"ball_missed", -2.4)


func play_stage_clear() -> void:
	_play_impact_now(&"stage_clear", -1.6)


func _play_impact_now(key: StringName, v_db: float, p: float = 1.0) -> void:
	if _ready_to_play():
		_play_impact(key, v_db, p)


func _play_impact_cd(slot: int, min_ms: int, key: StringName, v_db: float, p: float = 1.0) -> void:
	if _try_cooldown_slot(slot, min_ms):
		_play_impact(key, v_db, p)


func _play_world_now(key: StringName, pos: Vector3, v_db: float, p: float = 1.0) -> void:
	if _ready_to_play():
		_play_world(key, _world_pos(pos), v_db, p)


func _play_world_cd(slot: int, min_ms: int, key: StringName, pos: Vector3, v_db: float, p: float = 1.0) -> void:
	if _try_cooldown_slot(slot, min_ms):
		_play_world(key, _world_pos(pos), v_db, p)


func _play_hero_cd(slot: int, min_ms: int, key: StringName, pos: Vector3, imp_db: float, w_db: float, p_lo: float, p_hi: float) -> void:
	if not _try_cooldown_slot(slot, min_ms):
		return
	_play_impact(key, imp_db, _rr(p_lo, p_hi))
	if pos != Vector3.ZERO:
		_play_world(key, pos, w_db, _rr(p_lo, p_hi))


func _play_world_budget(slot: int, min_ms: int, key: StringName, pos: Vector3, v_db: float, p: float = 1.0) -> void:
	var d_db: float = _try_ball_impact_slot(slot, min_ms)
	if d_db >= -100.0:
		_play_world(key, _world_pos(pos), v_db + d_db, p)


func _try_cooldown_slot(slot: int, min_ms: int) -> bool:
	if not _ready_to_play():
		return false
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _cat_last_ms[slot] < min_ms:
		return false
	_cat_last_ms[slot] = now_ms
	return true


func _try_ball_impact_slot(slot: int, min_ms: int) -> float:
	if not _ready_to_play():
		return -999.0
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _cat_last_ms[slot] < min_ms:
		return -999.0
	var duck_db: float = _consume_ball_impact_budget(now_ms)
	if duck_db < -100.0:
		return -999.0
	_cat_last_ms[slot] = now_ms
	return duck_db


func _play_impact(key: StringName, volume_db: float, pitch_scale: float) -> void:
	if _is_silent_env or not _streams.has(key) or _impact_voices.is_empty():
		return
	var p: AudioStreamPlayer = _impact_voices[_impact_cursor]
	_impact_cursor = (_impact_cursor + 1) % _impact_voices.size()
	if p.playing:
		p.stop()
	p.stream = _streams[key]
	p.volume_db = volume_db
	p.pitch_scale = clampf(pitch_scale, 0.35, 3.0)
	p.play()


func _play_3d_voice(p: AudioStreamPlayer3D, key: StringName, pos: Vector3, volume_db: float, pitch_scale: float) -> void:
	if p.playing:
		p.stop()
	p.global_position = pos
	p.stream = _streams[key]
	p.volume_db = volume_db
	p.pitch_scale = clampf(pitch_scale, 0.35, 3.0)
	p.play()


func _play_world(key: StringName, pos: Vector3, volume_db: float, pitch_scale: float) -> void:
	if _is_silent_env or not _streams.has(key) or _world_voices.is_empty():
		return
	var p: AudioStreamPlayer3D = _world_voices[_world_cursor]
	_world_cursor = (_world_cursor + 1) % _world_voices.size()
	_play_3d_voice(p, key, pos, volume_db, pitch_scale)


func _play_debris_stream(key: StringName, pos: Vector3, volume_db: float, pitch_scale: float) -> void:
	if _is_silent_env or not _streams.has(key) or _debris_voices.is_empty():
		return
	var p: AudioStreamPlayer3D = _debris_voices[_debris_cursor]
	_debris_cursor = (_debris_cursor + 1) % _debris_voices.size()
	_play_3d_voice(p, key, pos, volume_db, pitch_scale)


func _play_material_break(audio_mat: int, pos: Vector3, volume_db: float, pitch_scale: float) -> void:
	var am: int = clampi(audio_mat, 0, AUDIO_MAT_COUNT - 1)
	if am == AUDIO_CORE:
		_play_impact(&"core_break", -0.8, 1.0)
		return
	var key: StringName = AudioSynthBankScript.BREAK_STREAM_A[am] if (_rng.randi() & 1) == 0 else AudioSynthBankScript.BREAK_STREAM_B[am]
	_play_world(key, pos, volume_db + AudioSynthBankScript.BREAK_VOL_OFF[am], pitch_scale * (0.88 if am == AUDIO_EXPLOSIVE else 1.0))


func _play_debris_mat(audio_mat: int, pos: Vector3, volume_db: float, pitch_scale: float) -> void:
	var am: int = clampi(audio_mat, 0, AUDIO_MAT_COUNT - 1)
	var key: StringName = AudioSynthBankScript.DEBRIS_STREAM_A[am] if (_rng.randi() & 1) == 0 else AudioSynthBankScript.DEBRIS_STREAM_B[am]
	_play_debris_stream(key, pos, volume_db + AudioSynthBankScript.DEBRIS_VOL_OFF[am], pitch_scale)


func _trigger_collapse_rumble(pos: Vector3, mass_norm: float) -> void:
	if not _try_cooldown_slot(CD_COLLAPSE, 220):
		return
	if not is_instance_valid(_collapse_voice) or not _streams.has(&"collapse_rumble"):
		return
	var m: float = clampf(mass_norm, 0.0, 1.0)
	_play_3d_voice(_collapse_voice, &"collapse_rumble", pos, lerpf(-11.5, -1.6, m), lerpf(1.12, 0.78, m) * _rr(0.96, 1.04))


func _schedule_debris_rain(centroid: Vector3, count: int, dom_mat: int, sec_mat: int, spread_x: float) -> void:
	var n: int = clampi(int(4.0 + sqrt(float(maxi(1, count))) * 2.4), 6, 34)
	var w1: int = maxi(2, int(roundf(float(n) * 0.35)))
	var t_fall: float = clampf(sqrt(2.0 * maxf(0.8, centroid.y) / GRAVITY_REF), 0.24, 0.92)
	var hx: float = maxf(1.0, spread_x * 0.65)
	for k: int in range(n):
		var g_mat: int = sec_mat if (sec_mat != dom_mat and (k % 3) == 1) else dom_mat
		var is_w1: bool = k < w1
		var u: float = float(k) / float(maxi(1, w1)) if is_w1 else float(k - w1) / float(maxi(1, n - w1))
		var delay: float = lerpf(0.055, 0.34, u) + _rr(0.0, 0.04) if is_w1 else clampf(t_fall + u * u * 0.72 + _rr(-0.08, 0.16), 0.16, 1.48)
		var vol: float = lerpf(-7.8, -12.8, u) if is_w1 else lerpf(-7.0, -19.5, u)
		var pit: float = _rr(1.04, 1.36) if is_w1 else _rr(0.78, 1.24)
		var gy: float = maxf(0.5, centroid.y * _rr(0.5, 1.05)) if is_w1 else 0.25
		_enqueue_grain(delay, Vector3(clampf(centroid.x + _rr(-hx, hx), -22.5, 22.5), gy, clampf(centroid.z + _rr(-2.6, 2.6), -63.0, 9.0)), g_mat, vol, pit, GRAIN_DEBRIS)


func _consume_ball_impact_budget(now_ms: int) -> float:
	if _ball_impact_refill_ms == 0:
		_ball_impact_refill_ms = now_ms
	var elapsed_ms: int = maxi(0, now_ms - _ball_impact_refill_ms)
	if elapsed_ms > 0:
		_ball_impact_tokens = minf(BALL_IMPACT_BURST_CAP, _ball_impact_tokens + float(elapsed_ms) * 0.001 * BALL_IMPACT_RATE_PER_SEC)
		_ball_impact_refill_ms = now_ms
	if _ball_impact_tokens < 1.0:
		return -999.0
	_ball_impact_tokens -= 1.0
	return lerpf(-2.8, 0.0, _ball_impact_tokens / BALL_IMPACT_BURST_CAP)


func _enqueue_grain(delay: float, pos: Vector3, audio_mat: int, vol_db: float, pitch: float, kind: int) -> void:
	var slot: int = -1
	for probe: int in range(MAX_GRAINS):
		var idx: int = (_grain_write_cursor + probe) % MAX_GRAINS
		if _grain_active[idx] == 0:
			slot = idx
			_grain_write_cursor = (idx + 1) % MAX_GRAINS
			break
	if slot == -1:
		slot = _grain_write_cursor
		_grain_write_cursor = (slot + 1) % MAX_GRAINS
	else:
		_active_grain_count += 1
	_grain_active[slot] = 1
	_grain_delay[slot] = maxf(0.0, delay)
	_grain_pos[slot] = pos
	_grain_mat[slot] = clampi(audio_mat, 0, AUDIO_MAT_COUNT - 1)
	_grain_vol_db[slot] = vol_db
	_grain_pitch[slot] = pitch
	_grain_kind[slot] = kind


func _fire_grain(slot: int) -> void:
	var pos: Vector3 = _grain_pos[slot]
	var vol_db: float = _grain_vol_db[slot]
	var pitch: float = _grain_pitch[slot]
	match _grain_kind[slot]:
		GRAIN_FIRE_CRACKLE:
			_play_debris_stream(&"elem_fire_crackle", pos, vol_db, pitch)
		GRAIN_LIGHTNING_TICK:
			_play_debris_stream(&"elem_lightning_tick", pos, vol_db, pitch)
		GRAIN_TTI_TICK:
			_play_impact(&"tti_tick", vol_db, pitch)
		_:
			_play_debris_mat(_grain_mat[slot], pos, vol_db, pitch)
