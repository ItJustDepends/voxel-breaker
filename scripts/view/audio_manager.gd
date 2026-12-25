class_name AudioManager
extends Node

## 32 kHz procedural destruction audio engine (AudioSynthBank PCM, 32-voice pool, 48-slot granular scheduler, headless-safe).

const Bank = preload("res://scripts/view/audio_synth_bank.gd")
const MusicDir = preload("res://scripts/view/music_director.gd")
const CrowdDir = preload("res://scripts/view/crowd_audio_director.gd")
const SynergyBank = preload("res://scripts/view/synergy_audio_bank.gd")

const SAMPLE_RATE := 32000
const IMPACT_POOL_SIZE := 10
const WORLD_POOL_SIZE := 10
const DEBRIS_POOL_SIZE := 12
const MAX_GRAINS := 48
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
	CD_ROTOR_DETACH, CD_ROTOR_CRASH, CD_FINISHER_ARMED, CD_FINISHER_CLIMAX,
	CD_CORE_CUE, CD_LOANER, CD_COLLAPSE_CRACK, CD_WINDOW_SHATTER, CD_COUNT
}

const DEFAULT_WORLD_POS := Vector3(0.0, 5.0, -18.0)
const GRAVITY_REF := 28.0
const BALL_IMPACT_RATE_PER_SEC := 24.0
const BALL_IMPACT_BURST_CAP := 6.0

var _iv: Array[AudioStreamPlayer] = []
var _wv: Array[AudioStreamPlayer3D] = []
var _dv: Array[AudioStreamPlayer3D] = []
var _tti_v: AudioStreamPlayer3D = null
var _col_v: AudioStreamPlayer3D = null
var _music: MusicDir = null
var crowd: CrowdDir = null
var synergy_audio: SynergyBank = null
var _ic := 0
var _wc := 0
var _dc := 0

var _streams := {}
var _rng := RandomNumberGenerator.new()
var _cd_ms := PackedInt64Array()
var _ball_impact_tokens := BALL_IMPACT_BURST_CAP
var _ball_impact_refill_ms := 0
var _initialized := false
var _is_silent_env := false

var _fb_cnt := 0
var _fb_pos := Vector3.ZERO
var _frame_min_x := 1e9
var _frame_max_x := -1e9
var _fb_mats := PackedInt32Array()
var _fb_dir := false
var _fb_dpos := DEFAULT_WORLD_POS
var _fb_dmat := AUDIO_STONE
var _fb_dcmb := 0
var _frame_has_core := false
var _fb_src := 0

var _ga := PackedByteArray()
var _gd := PackedFloat32Array()
var _gp := PackedVector3Array()
var _gm := PackedInt32Array()
var _gv := PackedFloat32Array()
var _gpt := PackedFloat32Array()
var _gk := PackedByteArray()
var _active_grain_count := 0
var _g_cd := 0.0
var _g_cur := 0


func _ready() -> void:
	_init_audio()


func _exit_tree() -> void:
	for p: AudioStreamPlayer in _iv:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	_clear_3d_pool(_wv)
	_clear_3d_pool(_dv)
	_stop_3d(_tti_v)
	_stop_3d(_col_v)
	_iv.clear()
	_tti_v = null
	_col_v = null
	_music = null
	crowd = null
	synergy_audio = null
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


func _init_audio() -> void:
	if _initialized:
		return
	_initialized = true
	_rng.seed = 9481723

	_cd_ms.resize(CD_COUNT)
	_cd_ms.fill(0)
	_fb_mats.resize(AUDIO_MAT_COUNT)
	_fb_mats.fill(0)
	_ga.resize(MAX_GRAINS)
	_gd.resize(MAX_GRAINS)
	_gp.resize(MAX_GRAINS)
	_gm.resize(MAX_GRAINS)
	_gv.resize(MAX_GRAINS)
	_gpt.resize(MAX_GRAINS)
	_gk.resize(MAX_GRAINS)
	_reset_grain_pool()
	_reset_frame_aggregator()

	_is_silent_env = AudioServer.get_driver_name() == "Dummy" or DisplayServer.get_name() == "headless"
	var sfx_idx := _ensure_bus(&"SFX", &"Master")
	if _is_silent_env:
		_mount_directors()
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
	var world_idx := _ensure_bus(&"SFX_World", &"SFX")
	if world_idx >= 0 and AudioServer.get_bus_effect_count(world_idx) == 0:
		var rev := AudioEffectReverb.new()
		rev.room_size = 0.32
		rev.damping = 0.62
		rev.spread = 0.80
		rev.wet = 0.14
		rev.dry = 0.94
		AudioServer.add_bus_effect(world_idx, rev)

	_mount_directors()

	for i in range(IMPACT_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "ImpactVoice_%d" % i
		p.bus = &"SFX_Impact"
		add_child(p)
		_iv.append(p)
	_fill_3d_pool(_wv, "WorldVoice_%d", WORLD_POOL_SIZE)
	_fill_3d_pool(_dv, "DebrisVoice_%d", DEBRIS_POOL_SIZE)

	_tti_v = _create_world_player("TtiStereoVoice", &"SFX_Impact")
	_tti_v.panning_strength = 0.78
	_tti_v.unit_size = 32.0
	add_child(_tti_v)

	_col_v = _create_world_player("CollapseRumbleVoice", &"SFX_World")
	_col_v.unit_size = 36.0
	_col_v.panning_strength = 0.45
	add_child(_col_v)

	_generate_all_streams()


func _generate_all_streams() -> void:
	_streams = Bank.build_all_streams()


func _mount_sub(cur: Node, node_name: String, cls: GDScript) -> Node:
	if is_instance_valid(cur):
		return cur
	var n := get_node_or_null(node_name)
	if n == null:
		n = cls.new()
		n.name = node_name
		add_child(n)
	return n


func _mount_directors() -> void:
	_music = _mount_sub(_music, "MusicDirector", MusicDir) as MusicDir
	crowd = _mount_sub(crowd, "CrowdAudioDirector", CrowdDir) as CrowdDir
	synergy_audio = _mount_sub(synergy_audio, "SynergyAudioBank", SynergyBank) as SynergyBank


func play_synergy(synergy_id: String, pos: Vector3 = Vector3.ZERO, newly_discovered: bool = false, phase: String = "") -> void:
	_init_audio()
	if is_instance_valid(synergy_audio):
		synergy_audio.play_synergy(synergy_id, pos, phase)
	if newly_discovered:
		play_organ_riff()


func sync_music_state(phase: int, combo: int, frenzy_active: bool, boss_active: bool, dt: float) -> void:
	_init_audio()
	if is_instance_valid(_music):
		_music.sync_music_state(phase, combo, frenzy_active, boss_active, dt)


func set_music_volume_linear(vol: float) -> void:
	_init_audio()
	if is_instance_valid(_music):
		_music.set_music_volume_linear(vol)


func sync_crowd_state(phase: int, combo: int, frenzy_active: bool, dt: float, grace_active: bool = false) -> void:
	_init_audio()
	if is_instance_valid(crowd):
		crowd.sync_crowd_state(phase, combo, frenzy_active, dt, grace_active)


func play_crowd_gasp(pos: Vector3 = Vector3.ZERO) -> void:
	_init_audio()
	if is_instance_valid(crowd):
		crowd.play_crowd_gasp(pos)


func play_stadium_horn(pos: Vector3 = Vector3.ZERO) -> void:
	_init_audio()
	if is_instance_valid(crowd):
		crowd.play_stadium_horn(pos)


func play_organ_riff() -> void:
	_init_audio()
	if is_instance_valid(crowd):
		crowd.play_organ_riff()


func _can_play() -> bool:
	_init_audio()
	return not _is_silent_env


func _wpos(pos: Vector3) -> Vector3:
	return pos if pos != Vector3.ZERO else DEFAULT_WORLD_POS


func _ensure_bus(bus_name: StringName, send_to: StringName) -> int:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx == -1:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, send_to)
	return idx


func _fill_3d_pool(pool: Array[AudioStreamPlayer3D], fmt: String, count: int) -> void:
	for i in range(count):
		var p := _create_world_player(fmt % i, &"SFX_World")
		add_child(p)
		pool.append(p)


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
	_ga.fill(0)
	_gd.fill(0.0)
	_active_grain_count = 0
	_g_cd = 0.0
	_g_cur = 0


func _reset_frame_aggregator() -> void:
	_fb_cnt = 0
	_fb_pos = Vector3.ZERO
	_frame_min_x = 1e9
	_frame_max_x = -1e9
	if _fb_mats.size() == AUDIO_MAT_COUNT:
		_fb_mats.fill(0)
	_fb_dir = false
	_fb_dpos = DEFAULT_WORLD_POS
	_fb_dmat = AUDIO_STONE
	_fb_dcmb = 0
	_frame_has_core = false
	_fb_src = 0


func _rr(lo: float, hi: float) -> float:
	return _rng.randf_range(lo, hi)


func _int_db(intensity: float, scale: float = 4.5, lo: float = -5.0, hi: float = 2.0) -> float:
	return clampf((clampf(intensity, 0.25, 1.5) - 1.0) * scale, lo, hi)


func play_swing_start(meteor_ready: bool = false) -> void:
	if not _can_play():
		return
	_imp(&"bat_whoosh", -4.2 if meteor_ready else -6.4, _rr(1.08, 1.18) if meteor_ready else _rr(0.94, 1.06))
	if meteor_ready:
		_imp(&"elem_fire_crackle", -9.5, _rr(0.95, 1.12))


func play_bat_hit(grade: int, meteor: bool, streak: int = 0) -> void:
	if not _can_play():
		return
	if meteor:
		_imp(&"bat_meteor", -0.6, _rr(0.98, 1.03))
		_imp(&"cascade_bass", -7.5, 1.18)
		return
	match grade:
		VoxelTypes.HitGrade.SWEET_SPOT:
			_imp(&"bat_sweet", -1.0, (1.0 + clampf(float(maxi(0, streak - 1)) * 0.045, 0.0, 0.14)) * _rr(0.985, 1.015))
			_imp(&"cascade_bass", -9.5, 1.38)
		VoxelTypes.HitGrade.BUNT:
			_imp(&"bat_bunt", -3.8, _rr(0.96, 1.04))
		_:
			_imp(&"bat_good", -2.0, _rr(0.95, 1.06))


func play_brick_hit(mat_kind: int, pos: Vector3 = Vector3.ZERO, audio_mat: int = -1) -> void:
	var duck_db: float = _ball_slot(CD_HIT, 36)
	if duck_db < -100.0:
		return
	var am: int = clampi(audio_mat if audio_mat >= 0 else Bank.infer_audio_mat(mat_kind), 0, AUDIO_MAT_COUNT - 1)
	_wld(Bank.HIT_STREAM_BY_MAT[am], _wpos(pos), Bank.HIT_VOL_BY_MAT[am] + duck_db, _rr(0.90, 1.15))


func play_brick_break(combo: int, kind: int, pos: Vector3 = Vector3.ZERO, audio_mat: int = -1) -> void:
	_init_audio()
	var am: int = audio_mat if audio_mat >= 0 else Bank.infer_audio_mat(kind)
	if kind == VoxelTypes.BrickKind.CORE or am == AUDIO_CORE:
		_imp(&"core_break", -0.8, 1.0)
		_imp(&"exp_sub_tail", -7.2, 1.12)
		return
	queue_voxel_break(_wpos(pos), am, "ball", combo)


func queue_voxel_break(pos: Vector3, audio_mat: int = AUDIO_STONE, source: String = "ball", combo: int = 0) -> void:
	_init_audio()
	var am: int = clampi(audio_mat, 0, AUDIO_MAT_COUNT - 1)
	if am == AUDIO_CORE:
		_frame_has_core = true
	_fb_cnt += 1
	_fb_pos += pos
	_frame_min_x = minf(_frame_min_x, pos.x)
	_frame_max_x = maxf(_frame_max_x, pos.x)
	_fb_mats[am] += 1

	match source:
		"explosion":
			_fb_src |= SRC_EXPLOSION
		"collapse":
			_fb_src |= SRC_COLLAPSE
		"element":
			_fb_src |= SRC_ELEMENT
		_:
			_fb_src |= SRC_BALL
			if not _fb_dir:
				_fb_dir = true
				_fb_dpos = pos
				_fb_dmat = am
				_fb_dcmb = combo


func flush_frame_destruction() -> void:
	if _fb_cnt <= 0:
		return
	var dom_mat := AUDIO_STONE
	var dom_cnt := -1
	var sec_mat := -1
	var sec_cnt := 0
	for m in range(AUDIO_MAT_COUNT):
		var c := _fb_mats[m]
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
		_imp(&"core_break", -0.8, 1.0)
		_imp(&"exp_sub_tail", -7.2, 1.12)

	var count := _fb_cnt
	if count < 4 and (_fb_src & (SRC_EXPLOSION | SRC_COLLAPSE)) == 0:
		var duck_db := _ball_slot(CD_SHATTER, 32)
		if duck_db >= -100.0:
			var wpos := _fb_dpos if _fb_dir else (_fb_pos / float(count))
			var mat := _fb_dmat if _fb_dir else dom_mat
			_play_material_break(mat, wpos, -2.8 + duck_db, _rr(0.90, 1.12))
			if _fb_dir and _fb_dcmb > 0:
				var semi := float(PENTATONIC_SEMITONES[clampi(_fb_dcmb - 1, 0, PENTATONIC_SEMITONES.size() - 1)])
				_imp(&"combo_glint", -10.8, pow(2.0, semi / 12.0) * _rr(0.992, 1.008))
			for _k in range(mini(2, count)):
				_q_grain(_rr(0.18, 0.42), Vector3(wpos.x + _rr(-0.6, 0.6), maxf(0.2, wpos.y * 0.25), wpos.z + _rr(-0.5, 0.5)), mat, _rr(-15.5, -12.0), _rr(0.90, 1.28), GRAIN_DEBRIS)
		_reset_frame_aggregator()
		return

	var centroid := _fb_pos / float(count)
	var spread_x := maxf(1.6, _frame_max_x - _frame_min_x)
	var mass_norm := clampf(float(count) / 140.0, 0.0, 1.0)
	var gain_boost := minf(2.6, log(float(maxi(1, count))) * 0.55)
	var heavy_pitch := lerpf(1.0, 0.76, mass_norm) * _rr(0.95, 1.05)

	_play_material_break(dom_mat, centroid, -2.6 + gain_boost, heavy_pitch)
	if sec_mat >= 0 and sec_mat != dom_mat and sec_cnt >= maxi(2, count / 4):
		_play_material_break(sec_mat, centroid + Vector3(_rr(-spread_x * 0.3, spread_x * 0.3), 0.0, 0.0), -5.8 + gain_boost * 0.6, heavy_pitch * _rr(0.94, 1.08))
	if count >= 6:
		_imp(&"cascade_bass", lerpf(-11.0, -5.8, mass_norm), lerpf(1.26, 0.92, mass_norm))
	if count >= 10 or (_fb_src & SRC_COLLAPSE) != 0:
		_rumble(centroid, mass_norm)
	_sched_rain(centroid, count, dom_mat, sec_mat if sec_cnt >= maxi(2, count / 5) else dom_mat, spread_x)
	_reset_frame_aggregator()


func tick(dt: float) -> void:
	if _fb_cnt > 0:
		flush_frame_destruction()
	if _is_silent_env or _active_grain_count <= 0:
		return
	var step_dt := clampf(dt, 0.0, 0.1)
	if _g_cd > 0.0:
		_g_cd = maxf(0.0, _g_cd - step_dt)

	for i in range(MAX_GRAINS):
		if _ga[i] == 0:
			continue
		var d := _gd[i] - step_dt
		_gd[i] = d
		if d > 0.0:
			continue
		if _g_cd <= 0.0 or _gk[i] == GRAIN_TTI_TICK:
			_fire_grain(i)
			_ga[i] = 0
			_active_grain_count = maxi(0, _active_grain_count - 1)
			if _gk[i] != GRAIN_TTI_TICK:
				_g_cd = lerpf(0.035, 0.024, clampf(float(_active_grain_count) / 24.0, 0.0, 1.0))
		elif d < -0.14:
			_ga[i] = 0
			_active_grain_count = maxi(0, _active_grain_count - 1)


func play_explosion(pos: Vector3 = Vector3.ZERO) -> void:
	play_explosion_ext(pos, 0, 16)


func play_explosion_ext(pos: Vector3, chain_depth: int = 0, destroyed_count: int = 16) -> void:
	if not _can_play():
		return
	var wpos := _wpos(pos)
	var depth := clampi(chain_depth, 0, 8)
	var mass_t := clampf(float(maxi(1, destroyed_count)) / 80.0, 0.0, 1.0)
	var cp := lerpf(1.0, 0.76, clampf(float(depth) * 0.24, 0.0, 1.0))
	var cd := -minf(5.5, float(depth) * 1.45)
	_wld(&"exp_crack", wpos, -1.4 + cd * 0.65 + mass_t * 1.2, cp * _rr(0.95, 1.07))
	_wld(&"exp_sub_tail", wpos, -0.8 + cd + mass_t * 1.4, cp * lerpf(1.04, 0.86, mass_t) * _rr(0.97, 1.03))


func play_collapse(pos: Vector3, count: int, dominant_mat: int = AUDIO_STONE, spread_x: float = 3.0) -> void:
	if not _can_play():
		return
	var wpos := _wpos(pos)
	var cnt := maxi(4, count)
	var dom := clampi(dominant_mat, 0, AUDIO_MAT_COUNT - 1)
	var mn := clampf(float(cnt) / 140.0, 0.12, 1.0)
	_rumble(wpos, mn)
	_play_material_break(dom, wpos, -2.0 + mn * 1.8, lerpf(0.96, 0.74, mn))
	_sched_rain(wpos, cnt, dom, dom, maxf(1.8, spread_x))


func play_element_fx(element: int, action: String, pos: Vector3 = Vector3.ZERO, intensity: float = 1.0, jumps: int = 1) -> void:
	if not _can_play():
		return
	var wpos := _wpos(pos)
	var g := _int_db(intensity, 4.5, -5.0, 2.5)
	match element:
		ELEM_FIRE:
			if action == "crackle":
				_wld(&"elem_fire_crackle", wpos, -6.5 + g, _rr(0.86, 1.24))
			else:
				_wld(&"elem_fire_whoosh", wpos, -2.4 + g, _rr(0.92, 1.08))
				for _k in range(clampi(int(roundf(2.0 + intensity * 2.5)), 2, 5)):
					_q_grain(_rr(0.05, 0.36), wpos + Vector3(_rr(-1.4, 1.4), _rr(0.0, 1.2), _rr(-1.0, 1.0)), AUDIO_WOOD, _rr(-11.5, -7.5) + g * 0.5, _rr(0.85, 1.32), GRAIN_FIRE_CRACKLE)
		ELEM_FROST:
			if action == "shatter" or action == "thermal_shock":
				_wld(&"elem_frost_shatter", wpos, -1.6 + g, _rr(0.94, 1.08))
				_wld(&"glass_break_0", wpos, -4.5 + g, _rr(1.06, 1.24))
				if action == "thermal_shock":
					_wld(&"exp_crack", wpos, -2.2 + g, 1.12)
				_sched_rain(wpos, 18, AUDIO_GLASS, AUDIO_GLASS, 2.6)
			else:
				_wld(&"elem_frost_freeze", wpos, -2.6 + g, _rr(0.95, 1.08))
		ELEM_LIGHTNING:
			_imp(&"elem_lightning_zap", -1.8 + g, _rr(0.94, 1.08))
			for j in range(clampi(jumps, 1, 6)):
				_q_grain(0.018 * float(j + 1) + _rr(0.0, 0.012), wpos + Vector3(_rr(-2.2, 2.2), _rr(-0.8, 1.4), _rr(-1.5, 1.5)), AUDIO_METAL, -5.2 - float(j) * 0.8 + g * 0.5, _rr(0.92, 1.36), GRAIN_LIGHTNING_TICK)
		ELEM_POISON:
			play_poison_splash(intensity, wpos)
		ELEM_VOID:
			if action == "crush":
				_wld(&"void_well", wpos, -11.0 + g, _rr(1.35, 1.6))
			else:
				play_void_well(wpos)
		_:
			_imp(&"core_break", -2.5 + g, _rr(0.92, 1.08))


func play_turret_fire(pos: Vector3 = Vector3.ZERO) -> void:
	_w_now(&"turret_fire", pos, -2.2, _rr(0.92, 1.08))


func play_shield_deflect(pos: Vector3 = Vector3.ZERO) -> void:
	_w_now(&"shield_deflect", pos, -2.8, _rr(0.94, 1.12))


func play_vault_unlock(pos: Vector3 = Vector3.ZERO) -> void:
	if _can_play():
		_wld(&"vault_unlock", _wpos(pos), -1.2, 1.0)
		_imp(&"combo_glint", -4.5, 1.5)


func play_prism_split(pos: Vector3 = Vector3.ZERO) -> void:
	_w_now(&"prism_split", pos, -2.0, _rr(0.97, 1.05))


func play_bumper(pos: Vector3 = Vector3.ZERO) -> void:
	_w_bud(CD_BUMPER, 45, &"bumper_boing", pos, -2.4, _rr(0.92, 1.16))


func play_worker_bat_hit(pos: Vector3 = Vector3.ZERO, is_pro: bool = false) -> void:
	var duck_db: float = _ball_slot(CD_WORKER_BAT, 48)
	if duck_db >= -100.0:
		_wld(&"bat_sweet" if is_pro else &"bat_good", pos if pos != Vector3.ZERO else Vector3(0.0, 1.8, -2.0), (-5.2 if is_pro else -6.4) + duck_db, _rr(0.92, 1.12))


func play_shop_buy() -> void:
	_i_cd(CD_SHOP, 45, &"shop_buy", -2.2, _rr(0.98, 1.05))


func play_golden_spawn() -> void:
	_i_now(&"golden_spawn", -1.4)


func play_golden_smash() -> void:
	if not _can_play():
		return
	_imp(&"golden_smash", -0.6, 1.0)
	for k: int in range(8):
		_q_grain(0.06 + float(k) * 0.055 + _rr(0.0, 0.025), Vector3(_rr(-8.0, 8.0), _rr(2.5, 7.0), _rr(-20.0, -6.0)), AUDIO_GLASS, lerpf(-9.0, -15.5, float(k) / 8.0), _rr(1.05, 1.45), GRAIN_DEBRIS)


func play_split_gate(pos: Vector3 = Vector3.ZERO, mult: int = 2) -> void:
	var pm: float = 1.498 if mult >= 10 else (1.260 if mult >= 5 else (1.122 if mult >= 3 else 1.0))
	_w_bud(CD_SPLIT, 48, &"split_gate", pos, -2.2, pm * _rr(0.98, 1.03))


func play_orbital_beam(pos: Vector3 = Vector3.ZERO) -> void:
	if not _can_play():
		return
	var wpos: Vector3 = _wpos(pos)
	_wld(&"orbital_beam", wpos, -0.4, _rr(0.97, 1.03))
	_imp(&"exp_crack", -2.2, 0.84)
	_rumble(wpos, 0.95)
	_sched_rain(wpos, 96, AUDIO_STONE, AUDIO_METAL, 8.0)


func play_ascension() -> void:
	_i_now(&"ascension", -0.8)


func play_stage_expand() -> void:
	_i_now(&"stage_expand", -1.0)


func play_charge_ready(tier: int = 1) -> void:
	if not _can_play():
		return
	var t: int = clampi(tier, 1, 3)
	_imp(&"charge_ready", -4.2 + float(t - 1) * 1.1, 1.0 if t == 1 else (1.26 if t == 2 else 1.50))


func play_currency_unlock(currency_id: String = "") -> void:
	if not _can_play():
		return
	var id := currency_id.to_lower()
	_imp(&"currency_unlock", -0.6 if id == "relics" else (-0.8 if id == "essence" or id == "permits" else -1.0), 1.06 if id == "shards" else (1.18 if id == "essence" else (0.94 if id == "permits" else (0.84 if id == "relics" else 1.0))))
	match id:
		"shards": _imp(&"prism_split", -7.5, 1.12)
		"essence": _imp(&"elem_frost_freeze", -9.5, 1.08)
		"permits": _imp(&"vault_unlock", -7.0, 1.04)
		"relics":
			_imp(&"exp_sub_tail", -7.5, 0.88)
			_imp(&"combo_glint", -6.0, 1.50)


func play_refinery_transmute() -> void:
	_i_cd(CD_REFINERY, 65, &"refinery_transmute", -1.8, _rr(0.97, 1.05))


func play_lightning_flyby(intensity: float = 1.0, pos: Vector3 = Vector3.ZERO) -> void:
	_w_bud(CD_LIGHTNING_FLYBY, 42, &"lightning_flyby", pos, -4.2 + _int_db(intensity, 4.0, -4.5), _rr(0.88, 1.24))


func play_poison_splash(intensity: float = 1.0, pos: Vector3 = Vector3.ZERO) -> void:
	_w_bud(CD_POISON, 55, &"poison_splash", pos, -3.2 + _int_db(intensity, 4.0, -4.5), _rr(0.90, 1.14))


func play_void_well(pos: Vector3 = Vector3.ZERO) -> void:
	_w_cd(CD_VOID, 70, &"void_well", pos, -2.6, _rr(0.94, 1.06))


func play_void_implode(pos: Vector3 = Vector3.ZERO, intensity: float = 1.0) -> void:
	if not _can_play():
		return
	var gain_db: float = _int_db(maxf(intensity, 0.5), 4.0, -2.5)
	_wld(&"void_implode", _wpos(pos), -1.2 + gain_db, _rr(0.95, 1.05))
	_imp(&"exp_sub_tail", -6.5 + gain_db, 0.82)


func play_echo_clone_deploy(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_ECHO_DEPLOY, 45, &"echo_clone_deploy", pos, -2.6, -6.5, 0.96, 1.06)


func play_echo_clone_swing(pos: Vector3 = Vector3.ZERO) -> void:
	_w_bud(CD_ECHO_SWING, 45, &"echo_clone_swing", pos if pos != Vector3.ZERO else Vector3(0.0, 1.8, -2.0), -4.4, _rr(0.94, 1.12))


func play_combo_break() -> void:
	_i_cd(CD_COMBO_BREAK, 120, &"combo_break", -4.2, _rr(0.97, 1.03))


func play_contract_offer() -> void:
	_i_now(&"contract_offer", -4.6)


func play_contract_accept() -> void:
	_i_now(&"contract_accept", -2.2)


func play_contract_progress() -> void:
	_i_now(&"contract_progress", -2.0)


func play_contract_complete() -> void:
	_i_now(&"contract_complete", -1.2)


func play_cascade_bass(mass_voxels: int, pos: Vector3 = Vector3.ZERO) -> void:
	var mass_t: float = clampf(float(maxi(1, mass_voxels)) / 350.0, 0.0, 1.0)
	_w_cd(CD_CASCADE_BASS, 240, &"cascade_bass", pos, lerpf(-7.5, -0.6, mass_t), lerpf(1.12, 0.76, mass_t) * _rr(0.96, 1.04))


func play_final_core_slowmo() -> void:
	_i_cd(CD_FINAL_SLOWMO, 350, &"final_core_slowmo", -0.8)


func play_tier_evolution(tier: int) -> void:
	var t: int = clampi(tier, 0, 5)
	_i_cd(CD_TIER_EVO, 120, &"tier_evolution", -1.4 + float(t) * 0.16, 0.94 + float(t) * 0.055)


func play_record_fanfare() -> void:
	_i_cd(CD_RECORD, 250, &"record_fanfare", -1.2)


func play_shockwave_ripple(intensity: float = 1.0, pos: Vector3 = Vector3.ZERO) -> void:
	_w_cd(CD_SHOCKWAVE, 95, &"shockwave_ripple", pos, -3.2 + _int_db(intensity), _rr(0.92, 1.12))


func play_evolution_impact(evo_id: String, tier: int, pos: Vector3 = Vector3.ZERO) -> void:
	var duck_db: float = _ball_slot(CD_EVO_IMPACT, 55)
	if duck_db < -100.0:
		return
	var t: int = clampi(tier, 1, 3)
	var wpos: Vector3 = _wpos(pos)
	_wld(Bank.resolve_evo_stream_key(evo_id), wpos, -2.8 + float(t - 1) * 1.1 + duck_db, lerpf(1.06, 0.86, float(t - 1) * 0.5) * _rr(0.96, 1.04))
	if t >= 3:
		if evo_id == "fire_supernova" or evo_id == "fire_cluster_bomb":
			_wld(&"exp_crack", wpos, -3.5 + duck_db, 0.92)
		elif evo_id == "std_planet_crusher":
			_rumble(wpos, 0.55)


func play_evolution_unlock() -> void:
	_i_cd(CD_EVO_UNLOCK, 180, &"evo_unlock", -1.0)


func play_boss_intro() -> void:
	_i_cd(CD_BOSS_INTRO, 500, &"boss_intro", -0.8)


func play_boss_phase_shift() -> void:
	_i_cd(CD_BOSS_PHASE, 250, &"boss_phase_shift", -1.0)


func play_boss_defeat() -> void:
	_i_cd(CD_BOSS_DEFEAT, 500, &"boss_defeat", -0.6)


func play_earthquake_tremor(intensity: float = 1.0) -> void:
	_i_cd(CD_EARTHQUAKE, 350, &"earthquake_tremor", -2.4 + _int_db(intensity), _rr(0.92, 1.08))


func play_sledge_slam(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_SLEDGE, 65, &"sledge_slam", pos, -1.0, -5.5, 0.95, 1.05)


func play_racket_volley(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_RACKET, 40, &"racket_volley", pos, -2.0, -6.5, 0.95, 1.08)


func play_gauntlet_strike(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_GAUNTLET, 45, &"gauntlet_strike", pos, -1.6, -6.0, 0.96, 1.06)


func play_corridor_boost(is_slow: bool = false, pos: Vector3 = Vector3.ZERO) -> void:
	_w_bud(CD_CORRIDOR, 48, &"corridor_slow" if is_slow else &"corridor_boost", pos, -2.4, _rr(0.96, 1.06))


func play_crate_pickup(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_CRATE, 80, &"crate_pickup", pos, -1.6, -5.5, 0.98, 1.04)


func play_speed_deflect(pos: Vector3 = Vector3.ZERO) -> void:
	_w_bud(CD_SPEED_DEFLECT, 45, &"speed_deflect", pos, -2.6, _rr(0.94, 1.12))


func play_resonance_shatter(pos: Vector3 = Vector3.ZERO) -> void:
	_w_cd(CD_RESONANCE, 65, &"resonance_shatter", pos, -1.4, _rr(0.96, 1.06))


func play_rocket_tank_hiss(pos: Vector3 = Vector3.ZERO) -> void:
	_w_cd(CD_ROCKET_HISS, 75, &"rocket_tank_hiss", pos, -1.6, _rr(0.94, 1.08))


func play_crane_cable_snap(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_CRANE_SNAP, 90, &"crane_cable_snap", pos, -2.2, -1.8, 0.96, 1.06)


func play_crane_smash(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_CRANE_SMASH, 85, &"crane_smash", pos, -1.4, -0.8, 0.92, 1.04)


func play_conduit_surge(pos: Vector3 = Vector3.ZERO) -> void:
	_w_cd(CD_CONDUIT_SURGE, 55, &"conduit_surge", pos, -1.8, _rr(0.92, 1.12))


func play_collapse_crush(mass: int = 40, pos: Vector3 = Vector3.ZERO) -> void:
	if not _cd_ok(CD_COLLAPSE_CRUSH, 130):
		return
	var m: float = clampf(float(maxi(1, mass)) / 180.0, 0.0, 1.0)
	var pit: float = lerpf(1.08, 0.78, m) * _rr(0.96, 1.04)
	_wld(&"collapse_crush", _wpos(pos), lerpf(-4.2, -0.4, m), pit)
	if mass >= 50:
		_imp(&"collapse_crush", -5.8, pit * 0.92)


func play_structure_creak(pos: Vector3 = Vector3.ZERO, count: int = 40) -> void:
	if not _cd_ok(CD_CREAK, 180):
		return
	var heavy := count >= 150
	var h := clampf(float(maxi(0, count - 150)) / 300.0, 0.0, 1.0)
	var pit := (lerpf(0.84, 0.68, h) if heavy else 1.0) * _rr(0.92, 1.06)
	_wld(&"structure_creak", _wpos(pos), -0.6 if heavy else -2.0, pit)
	if heavy:
		_imp(&"structure_creak", -6.2, pit * 0.86)


func play_window_shatter(pos: Vector3 = Vector3.ZERO, count: int = 4) -> void:
	if not _cd_ok(CD_WINDOW_SHATTER, 90):
		return
	var wpos := _wpos(pos)
	var boost := minf(2.0, float(maxi(1, count)) * 0.22)
	_wld(&"glass_break_0", wpos, -3.2 + boost, _rr(1.06, 1.24))
	if count >= 2:
		_wld(&"glass_break_1", wpos, -4.6 + boost, _rr(1.16, 1.38))
	for k in range(mini(4, maxi(1, count / 2))):
		_q_grain(0.05 + float(k) * 0.055 + _rr(0.0, 0.025), wpos + Vector3(_rr(-1.2, 1.2), _rr(-0.6, 0.4), _rr(-0.8, 0.8)), AUDIO_GLASS, -11.5 - float(k) * 1.4, _rr(1.10, 1.45), GRAIN_DEBRIS)


func play_rubble_settle(pos: Vector3 = Vector3.ZERO) -> void:
	_w_cd(CD_SETTLE, 220, &"rubble_settle", pos, -3.4, _rr(0.92, 1.10))


func play_collapse_crack(pos: Vector3 = Vector3.ZERO, count: int = 40) -> void:
	if not _cd_ok(CD_COLLAPSE_CRACK, 110):
		return
	var m := clampf(float(maxi(1, count)) / 240.0, 0.0, 1.0)
	var wpos := _wpos(pos)
	_wld(&"stone_break_0" if (_rng.randi() & 1) == 0 else &"stone_break_1", wpos, lerpf(-4.0, -0.8, m), lerpf(1.06, 0.74, m) * _rr(0.95, 1.05))
	_wld(&"wood_break_0", wpos, lerpf(-6.8, -3.2, m), lerpf(1.14, 0.82, m) * _rr(0.95, 1.06))
	if count >= 90:
		_imp(&"structure_creak", -7.2, lerpf(0.96, 0.78, m))


func play_rotor_detach(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_ROTOR_DETACH, 80, &"rotor_detach", pos, -2.0, -1.4, 0.94, 1.08)


func play_rotor_crash(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_ROTOR_CRASH, 85, &"rotor_crash", pos, -1.6, -1.0, 0.92, 1.06)


func play_finisher_armed(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_FINISHER_ARMED, 350, &"finisher_armed", pos, -1.4, -1.2, 0.98, 1.03)


func play_finisher_climax(pos: Vector3 = Vector3.ZERO) -> void:
	_h_cd(CD_FINISHER_CLIMAX, 500, &"finisher_climax", pos, -0.6, -0.4, 0.98, 1.02)


func play_core_highlight(pos: Vector3 = Vector3.ZERO) -> void:
	if _cd_ok(CD_CORE_CUE, 300):
		_imp(&"charge_ready", -2.4, 1.34)
		_wld(&"prism_split", _wpos(pos), -4.8, 1.18)


func play_core_homing_lock(pos: Vector3 = Vector3.ZERO) -> void:
	if _cd_ok(CD_CORE_CUE, 300):
		_imp(&"finisher_armed", -2.2, 1.18)
		_imp(&"combo_glint", -4.5, 1.50)
		if pos != Vector3.ZERO:
			_wld(&"prism_split", pos, -5.0, 1.26)


func play_loaner_deployed() -> void:
	if _cd_ok(CD_LOANER, 400):
		_imp(&"echo_clone_deploy", -2.2, 1.06)
		_imp(&"contract_accept", -3.4, 1.12)
		play_organ_riff()


func play_dash() -> void:
	_i_now(&"bat_whoosh", -5.8, _rr(1.22, 1.36))


func play_parry_fireball(pos: Vector3 = Vector3.ZERO) -> void:
	if not _can_play():
		return
	_imp(&"bat_sweet", -0.8, 1.08)
	_wld(&"elem_fire_whoosh", pos if pos != Vector3.ZERO else Vector3(0.0, 2.0, 0.0), -3.5, 1.15)


func notify_rubble_bounce(pos: Vector3, audio_mat: int = AUDIO_STONE, speed: float = 6.0) -> void:
	if speed >= 2.2 and _cd_ok(CD_BOUNCE, 55):
		_play_debris_mat(audio_mat, pos, lerpf(-18.5, -9.5, clampf((speed - 2.0) / 14.0, 0.0, 1.0)), _rr(0.84, 1.30))


func play_wall_bounce(pos: Vector3 = Vector3.ZERO) -> void:
	var duck_db: float = _ball_slot(CD_WALL, 44)
	if duck_db < -100.0:
		return
	var p: float = _rr(0.92, 1.12)
	if pos != Vector3.ZERO:
		_wld(&"wall_tick", pos, -6.5 + duck_db, p)
	else:
		_imp(&"wall_tick", -7.5 + duck_db, p)


func play_tti_cue(intercept_x: float = 0.0, ball_speed: float = 22.0) -> void:
	if not _can_play():
		return
	var spd_norm: float = clampf((ball_speed - 16.0) / 16.0, 0.0, 1.0)
	var pitch: float = lerpf(0.94, 1.16, spd_norm)
	if is_instance_valid(_tti_v) and _streams.has(&"tti_cue"):
		_play_3d_voice(_tti_v, &"tti_cue", Vector3(clampf(intercept_x, -10.0, 10.0), 3.0, -2.0), -8.0, pitch)
	else:
		_imp(&"tti_cue", -8.2, pitch)
	if ball_speed > 26.0:
		_q_grain(0.058, Vector3(clampf(intercept_x, -10.0, 10.0), 3.0, -1.0), AUDIO_WOOD, -10.2, lerpf(1.0, 1.15, spd_norm), GRAIN_TTI_TICK)


func play_ball_missed() -> void:
	_i_now(&"ball_missed", -2.4)


func play_stage_clear() -> void:
	_i_now(&"stage_clear", -1.6)


func _i_now(key: StringName, v_db: float, p: float = 1.0) -> void:
	if _can_play():
		_imp(key, v_db, p)


func _i_cd(slot: int, min_ms: int, key: StringName, v_db: float, p: float = 1.0) -> void:
	if _cd_ok(slot, min_ms):
		_imp(key, v_db, p)


func _w_now(key: StringName, pos: Vector3, v_db: float, p: float = 1.0) -> void:
	if _can_play():
		_wld(key, _wpos(pos), v_db, p)


func _w_cd(slot: int, min_ms: int, key: StringName, pos: Vector3, v_db: float, p: float = 1.0) -> void:
	if _cd_ok(slot, min_ms):
		_wld(key, _wpos(pos), v_db, p)


func _h_cd(slot: int, min_ms: int, key: StringName, pos: Vector3, imp_db: float, w_db: float, p_lo: float, p_hi: float) -> void:
	if not _cd_ok(slot, min_ms):
		return
	_imp(key, imp_db, _rr(p_lo, p_hi))
	if pos != Vector3.ZERO:
		_wld(key, pos, w_db, _rr(p_lo, p_hi))


func _w_bud(slot: int, min_ms: int, key: StringName, pos: Vector3, v_db: float, p: float = 1.0) -> void:
	var d_db: float = _ball_slot(slot, min_ms)
	if d_db >= -100.0:
		_wld(key, _wpos(pos), v_db + d_db, p)


func _cd_ok(slot: int, min_ms: int) -> bool:
	if not _can_play():
		return false
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _cd_ms[slot] < min_ms:
		return false
	_cd_ms[slot] = now_ms
	return true


func _ball_slot(slot: int, min_ms: int) -> float:
	if not _can_play():
		return -999.0
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _cd_ms[slot] < min_ms:
		return -999.0
	var duck_db: float = _consume_ball_impact_budget(now_ms)
	if duck_db < -100.0:
		return -999.0
	_cd_ms[slot] = now_ms
	return duck_db


func _imp(key: StringName, v_db: float, pit: float) -> void:
	if _is_silent_env or not _streams.has(key) or _iv.is_empty():
		return
	var p := _iv[_ic]
	_ic = (_ic + 1) % _iv.size()
	if p.playing:
		p.stop()
	p.stream = _streams[key]
	p.volume_db = v_db
	p.pitch_scale = clampf(pit, 0.35, 3.0)
	p.play()


func _play_3d_voice(p: AudioStreamPlayer3D, key: StringName, pos: Vector3, v_db: float, pit: float) -> void:
	if p.playing:
		p.stop()
	p.global_position = pos
	p.stream = _streams[key]
	p.volume_db = v_db
	p.pitch_scale = clampf(pit, 0.35, 3.0)
	p.play()


func _wld(key: StringName, pos: Vector3, v_db: float, pit: float) -> void:
	if _is_silent_env or not _streams.has(key) or _wv.is_empty():
		return
	var p := _wv[_wc]
	_wc = (_wc + 1) % _wv.size()
	_play_3d_voice(p, key, pos, v_db, pit)


func _play_debris_stream(key: StringName, pos: Vector3, v_db: float, pit: float) -> void:
	if _is_silent_env or not _streams.has(key) or _dv.is_empty():
		return
	var p := _dv[_dc]
	_dc = (_dc + 1) % _dv.size()
	_play_3d_voice(p, key, pos, v_db, pit)


func _play_material_break(audio_mat: int, pos: Vector3, v_db: float, pit: float) -> void:
	var am := clampi(audio_mat, 0, AUDIO_MAT_COUNT - 1)
	if am == AUDIO_CORE:
		_imp(&"core_break", -0.8, 1.0)
		return
	var key: StringName = Bank.BREAK_STREAM_A[am] if (_rng.randi() & 1) == 0 else Bank.BREAK_STREAM_B[am]
	_wld(key, pos, v_db + Bank.BREAK_VOL_OFF[am], pit * (0.88 if am == AUDIO_EXPLOSIVE else 1.0))


func _play_debris_mat(audio_mat: int, pos: Vector3, v_db: float, pit: float) -> void:
	var am := clampi(audio_mat, 0, AUDIO_MAT_COUNT - 1)
	var key: StringName = Bank.DEBRIS_STREAM_A[am] if (_rng.randi() & 1) == 0 else Bank.DEBRIS_STREAM_B[am]
	_play_debris_stream(key, pos, v_db + Bank.DEBRIS_VOL_OFF[am], pit)


func _rumble(pos: Vector3, mass_norm: float) -> void:
	if not _cd_ok(CD_COLLAPSE, 220):
		return
	if not is_instance_valid(_col_v) or not _streams.has(&"collapse_rumble"):
		return
	var m: float = clampf(mass_norm, 0.0, 1.0)
	_play_3d_voice(_col_v, &"collapse_rumble", pos, lerpf(-11.5, -1.6, m), lerpf(1.12, 0.78, m) * _rr(0.96, 1.04))


func _sched_rain(centroid: Vector3, count: int, dom_mat: int, sec_mat: int, spread_x: float) -> void:
	var n := clampi(int(4.0 + sqrt(float(maxi(1, count))) * 2.4), 6, 34)
	var w1 := maxi(2, int(roundf(float(n) * 0.35)))
	var t_fall := clampf(sqrt(2.0 * maxf(0.8, centroid.y) / GRAVITY_REF), 0.24, 0.92)
	var hx := maxf(1.0, spread_x * 0.65)
	for k in range(n):
		var g_mat := sec_mat if (sec_mat != dom_mat and (k % 3) == 1) else dom_mat
		var is_w1 := k < w1
		var u := float(k) / float(maxi(1, w1)) if is_w1 else float(k - w1) / float(maxi(1, n - w1))
		var delay := lerpf(0.055, 0.34, u) + _rr(0.0, 0.04) if is_w1 else clampf(t_fall + u * u * 0.72 + _rr(-0.08, 0.16), 0.16, 1.48)
		var vol := lerpf(-7.8, -12.8, u) if is_w1 else lerpf(-7.0, -19.5, u)
		var pit := _rr(1.04, 1.36) if is_w1 else _rr(0.78, 1.24)
		var gy := maxf(0.5, centroid.y * _rr(0.5, 1.05)) if is_w1 else 0.25
		_q_grain(delay, Vector3(clampf(centroid.x + _rr(-hx, hx), -22.5, 22.5), gy, clampf(centroid.z + _rr(-2.6, 2.6), -63.0, 9.0)), g_mat, vol, pit, GRAIN_DEBRIS)


func _consume_ball_impact_budget(now_ms: int) -> float:
	if _ball_impact_refill_ms == 0:
		_ball_impact_refill_ms = now_ms
	var elapsed := maxi(0, now_ms - _ball_impact_refill_ms)
	if elapsed > 0:
		_ball_impact_tokens = minf(BALL_IMPACT_BURST_CAP, _ball_impact_tokens + float(elapsed) * 0.001 * BALL_IMPACT_RATE_PER_SEC)
		_ball_impact_refill_ms = now_ms
	if _ball_impact_tokens < 1.0:
		return -999.0
	_ball_impact_tokens -= 1.0
	return lerpf(-2.8, 0.0, _ball_impact_tokens / BALL_IMPACT_BURST_CAP)


func _q_grain(delay: float, pos: Vector3, audio_mat: int, vol_db: float, pitch: float, kind: int) -> void:
	var slot := -1
	for probe in range(MAX_GRAINS):
		var idx := (_g_cur + probe) % MAX_GRAINS
		if _ga[idx] == 0:
			slot = idx
			_g_cur = (idx + 1) % MAX_GRAINS
			break
	if slot == -1:
		slot = _g_cur
		_g_cur = (slot + 1) % MAX_GRAINS
	else:
		_active_grain_count += 1
	_ga[slot] = 1
	_gd[slot] = maxf(0.0, delay)
	_gp[slot] = pos
	_gm[slot] = clampi(audio_mat, 0, AUDIO_MAT_COUNT - 1)
	_gv[slot] = vol_db
	_gpt[slot] = pitch
	_gk[slot] = kind


func _fire_grain(slot: int) -> void:
	var pos := _gp[slot]
	var v_db := _gv[slot]
	var pit := _gpt[slot]
	match _gk[slot]:
		GRAIN_FIRE_CRACKLE:
			_play_debris_stream(&"elem_fire_crackle", pos, v_db, pit)
		GRAIN_LIGHTNING_TICK:
			_play_debris_stream(&"elem_lightning_tick", pos, v_db, pit)
		GRAIN_TTI_TICK:
			_imp(&"tti_tick", v_db, pit)
		_:
			_play_debris_mat(_gm[slot], pos, v_db, pit)
