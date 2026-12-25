class_name CrowdAudioDirector
extends Node

## Adaptive baseball stadium crowd reaction director.
## - Zero external binary assets; 6 single-pass 32 kHz procedural ballpark WAVs.
## - 3 seamless looping beds: crowd_murmur, crowd_cheer (combo>=5 / grace), crowd_chant (combo>=50 / frenzy).
## - 3 punchy one-shots: crowd_gasp, stadium_horn, organ_riff ("Charge!").
## - Headless / Dummy audio driver safe: skips DSP/PCM/players with 0 ObjectDB leaks.

const SAMPLE_RATE := 32000
const LOOP_MURMUR := 0
const LOOP_CHEER := 1
const LOOP_CHANT := 2
const LOOP_COUNT := 3

const LOOP_NAMES: Array[StringName] = [
	&"crowd_murmur",
	&"crowd_cheer",
	&"crowd_chant",
]

# Base mix trim per crowd bed (dB) so stadium crowd supports destruction without masking impacts
const LOOP_BASE_DB: Array[float] = [-17.5, -13.5, -12.5]

var _loop_players: Array[AudioStreamPlayer] = []
var _oneshot_player: AudioStreamPlayer = null
var _world_player: AudioStreamPlayer3D = null
var _streams: Dictionary = {}
var _gains: PackedFloat32Array = PackedFloat32Array()
var _targets: PackedFloat32Array = PackedFloat32Array()
var _rng := RandomNumberGenerator.new()
var _last_gasp_ms: int = 0
var _last_horn_ms: int = 0
var _last_organ_ms: int = 0
var _initialized: bool = false
var _started: bool = false
var _is_silent_env: bool = false


func _ready() -> void:
	_ensure_initialized()


func _exit_tree() -> void:
	for p: AudioStreamPlayer in _loop_players:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	_loop_players.clear()
	if is_instance_valid(_oneshot_player):
		_oneshot_player.stop()
		_oneshot_player.stream = null
	if is_instance_valid(_world_player):
		_world_player.stop()
		_world_player.stream = null
	_oneshot_player = null
	_world_player = null
	_streams.clear()
	_started = false


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_rng.seed = 7712491
	_gains.resize(LOOP_COUNT)
	_targets.resize(LOOP_COUNT)
	_gains.fill(0.0)
	_targets.fill(0.0)
	_gains[LOOP_MURMUR] = 0.22
	_targets[LOOP_MURMUR] = 0.22

	_is_silent_env = (
		AudioServer.get_driver_name() == "Dummy"
		or DisplayServer.get_name() == "headless"
	)
	if _is_silent_env:
		return

	var world_bus: StringName = _resolve_bus(&"SFX_World", &"SFX")
	var impact_bus: StringName = _resolve_bus(&"SFX_Impact", &"SFX")
	_streams = build_all_streams()

	for i: int in range(LOOP_COUNT):
		var p := AudioStreamPlayer.new()
		p.name = "CrowdLoop_%d" % i
		p.bus = world_bus
		p.stream = _streams[LOOP_NAMES[i]]
		p.volume_db = -80.0
		add_child(p)
		_loop_players.append(p)

	_oneshot_player = AudioStreamPlayer.new()
	_oneshot_player.name = "CrowdOneshot"
	_oneshot_player.bus = impact_bus
	add_child(_oneshot_player)

	_world_player = AudioStreamPlayer3D.new()
	_world_player.name = "CrowdWorldOneshot"
	_world_player.bus = world_bus
	_world_player.unit_size = 34.0
	_world_player.max_distance = 110.0
	_world_player.panning_strength = 0.55
	add_child(_world_player)

	_start_loops()


func _resolve_bus(preferred: StringName, fallback: StringName) -> StringName:
	if AudioServer.get_bus_index(preferred) >= 0:
		return preferred
	if AudioServer.get_bus_index(fallback) >= 0:
		return fallback
	return &"Master"


func _start_loops() -> void:
	if _is_silent_env or _started or _loop_players.size() != LOOP_COUNT:
		return
	_started = true
	for i: int in range(LOOP_COUNT):
		_apply_loop_gain(i)
		_loop_players[i].play(0.0)


func sync_crowd_state(phase: int, combo: int, frenzy_active: bool, dt: float, grace_active: bool = false) -> void:
	_ensure_initialized()
	var in_play: bool = (
		phase == VoxelTypes.GamePhase.PLAYING
		or phase == VoxelTypes.GamePhase.SERVE
		or phase == VoxelTypes.GamePhase.EXPANDING
	)
	var is_clear: bool = (phase == VoxelTypes.GamePhase.STAGE_CLEAR)

	var cheer_t: float = 0.0
	var chant_t: float = 0.0
	var murmur_t: float = 0.22
	if in_play:
		if combo >= 5 or frenzy_active:
			var c_norm: float = clampf(float(maxi(0, combo - 5)) / 40.0, 0.0, 1.0)
			cheer_t = maxf(lerpf(0.38, 1.0, c_norm), 0.90 if frenzy_active else 0.0)
		if grace_active:
			cheer_t = maxf(cheer_t, 0.28)
		chant_t = 1.0 if (combo >= 50 or frenzy_active) else 0.0
		murmur_t = lerpf(0.68, 0.36, maxf(cheer_t, chant_t))
	elif is_clear:
		murmur_t = 0.42
		cheer_t = 0.72

	_targets[LOOP_MURMUR] = murmur_t
	_targets[LOOP_CHEER] = cheer_t
	_targets[LOOP_CHANT] = chant_t

	var step: float = clampf(maxf(dt, 0.0) * 3.0, 0.0, 1.0)
	for i: int in range(LOOP_COUNT):
		_gains[i] = move_toward(_gains[i], _targets[i], step)
		if not _is_silent_env and i < _loop_players.size():
			_apply_loop_gain(i)


func _apply_loop_gain(idx: int) -> void:
	var p: AudioStreamPlayer = _loop_players[idx]
	if not is_instance_valid(p):
		return
	var g: float = _gains[idx]
	if g <= 0.005:
		p.volume_db = -80.0
	else:
		p.volume_db = LOOP_BASE_DB[idx] + linear_to_db(g)


func get_loop_gains() -> PackedFloat32Array:
	return _gains.duplicate()


func play_crowd_gasp(pos: Vector3 = Vector3.ZERO) -> void:
	_ensure_initialized()
	if _is_silent_env or not _streams.has(&"crowd_gasp"):
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_gasp_ms < 350:
		return
	_last_gasp_ms = now_ms
	var pit: float = _rng.randf_range(0.96, 1.06)
	_play_oneshot(&"crowd_gasp", -5.2, pit, pos, -6.5)


func play_stadium_horn(pos: Vector3 = Vector3.ZERO) -> void:
	_ensure_initialized()
	if _is_silent_env or not _streams.has(&"stadium_horn"):
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_horn_ms < 600:
		return
	_last_horn_ms = now_ms
	var pit: float = _rng.randf_range(0.98, 1.03)
	_play_oneshot(&"stadium_horn", -3.4, pit, pos, -4.8)


func play_organ_riff() -> void:
	_ensure_initialized()
	if _is_silent_env or not _streams.has(&"organ_riff"):
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_organ_ms < 500:
		return
	_last_organ_ms = now_ms
	_play_oneshot(&"organ_riff", -3.2, 1.0, Vector3.ZERO, -80.0)


func _play_oneshot(key: StringName, imp_db: float, pit: float, pos: Vector3, world_db: float) -> void:
	if is_instance_valid(_oneshot_player):
		if _oneshot_player.playing:
			_oneshot_player.stop()
		_oneshot_player.stream = _streams[key]
		_oneshot_player.volume_db = imp_db
		_oneshot_player.pitch_scale = pit
		_oneshot_player.play()
	if pos != Vector3.ZERO and world_db > -70.0 and is_instance_valid(_world_player):
		if _world_player.playing:
			_world_player.stop()
		_world_player.global_position = pos
		_world_player.stream = _streams[key]
		_world_player.volume_db = world_db
		_world_player.pitch_scale = pit
		_world_player.play()


static func build_all_streams() -> Dictionary:
	return {
		&"crowd_murmur": _synth_crowd_bed(81920, false, 901213),
		&"crowd_cheer": _synth_crowd_bed(81920, true, 914527),
		&"crowd_chant": _synth_crowd_chant(),
		&"crowd_gasp": _synth_crowd_gasp(),
		&"stadium_horn": _synth_stadium_horn(),
		&"organ_riff": _synth_organ_riff(),
	}


static func _make_wav(bytes: PackedByteArray, looping: bool, loop_end: int = 0) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	if looping:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = loop_end
	return wav


# Seamless looping ballpark crowd murmur (bright=false) or rising stadium cheer roar (bright=true)
static func _synth_crowd_bed(n: int, bright: bool, seed_val: int) -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(n)
	var inv_n: float = 1.0 / float(n)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var lp3: float = 0.0
	var lp4: float = 0.0
	var s_seed: int = seed_val
	var c1: float = 0.09 if bright else 0.055
	var c2: float = 0.24 if bright else 0.14
	var c3: float = 0.48 if bright else 0.28
	var c4: float = 0.72 if bright else 0.48
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp1 += (w - lp1) * c1
		lp2 += (w - lp2) * c2
		lp3 += (w - lp3) * c3
		lp4 += (w - lp4) * c4
		var swell: float = 0.86 + 0.10 * sin(TAU * u) + 0.04 * sin(TAU * 2.0 * u + 1.1)
		var f_low: float = lp2 - lp1
		var f_mid: float = lp3 - lp2
		var f_hi: float = lp4 - lp3
		var mix: float = (
			(f_low * 1.15 + f_mid * 1.45 + f_hi * 1.10 + (w - lp4) * 0.26)
			if bright else
			(lp1 * 0.65 + f_low * 1.35 + f_mid * 0.85 + f_hi * 0.30)
		)
		buf[i] = tanh(mix * swell * (1.28 if bright else 1.12))

	# 64 ms seamless wrap crossfade at loop boundary
	var xfade: int = mini(2048, n / 8)
	for k: int in range(xfade):
		var t: float = float(k) / float(xfade)
		var end_i: int = n - xfade + k
		buf[k] = lerpf(buf[end_i], buf[k], t)

	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i: int in range(n):
		bytes.encode_s16(i * 2, clampi(int(buf[i] * 32767.0), -32767, 32767))
	return _make_wav(bytes, true, n)


# Seamless 1-bar (1.92 s @ 125 BPM) rhythmic ballpark clap-clap-clap-clap + stomp chant bed
static func _synth_crowd_chant() -> AudioStreamWAV:
	var n: int = 61440 # 1.92 s exact 4 beats @ 125 BPM
	var beat_len: int = 15360 # 0.48 s per beat
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p_stomp: float = 0.0
	var lp_bed: float = 0.0
	var lp_cl1: float = 0.0
	var lp_cl2: float = 0.0
	var s_seed: int = 928741
	for i: int in range(n):
		var b_idx: int = i / beat_len
		var b_pos: int = i - b_idx * beat_len
		var bt: float = float(b_pos) * inv_sr
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_bed += (w - lp_bed) * 0.22
		lp_cl1 += (w - lp_cl1) * 0.18
		lp_cl2 += (w - lp_cl2) * 0.56

		# Multi-burst unison crowd clap envelope (3 staggered micro-claps per beat)
		var clap_e: float = (
			exp(-bt * 34.0) * 0.55
			+ (exp(-(bt - 0.014) * 30.0) * 0.48 if bt >= 0.014 else 0.0)
			+ (exp(-(bt - 0.029) * 26.0) * 0.36 if bt >= 0.029 else 0.0)
		)
		var clap: float = (lp_cl2 - lp_cl1) * clap_e * 1.45
		var stomp: float = 0.0
		if (b_idx & 1) == 0 and bt < 0.18:
			if b_pos == 0:
				p_stomp = 0.0
			p_stomp += tau_inv * (48.0 + 42.0 * exp(-bt * 18.0))
			stomp = sin(p_stomp) * exp(-bt * 14.0) * 0.52
		var bed: float = (lp_bed * 0.55 + (lp_cl2 - lp_bed) * 0.32) * 0.34
		var s: float = tanh((clap + stomp + bed) * 1.22)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav(bytes, true, n)


# Collective stadium inhale/gasp (0.58 s) on collapse_creak / finisher_armed
static func _synth_crowd_gasp() -> AudioStreamWAV:
	var n: int = int(0.58 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var lp_lo: float = 0.0
	var lp_hi: float = 0.0
	var lp_v: float = 0.0
	var s_seed: int = 941103
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut_lo: float = lerpf(0.10, 0.26, u)
		var cut_hi: float = lerpf(0.32, 0.68, u)
		lp_lo += (w - lp_lo) * cut_lo
		lp_hi += (w - lp_hi) * cut_hi
		lp_v += (w - lp_v) * 0.07
		# Quick breathy inhale rise peaking at u=0.38 then catching sharply
		var env: float = (
			sin((u / 0.38) * PI * 0.5) if u < 0.38 else pow(maxf(0.0, (1.0 - u) / 0.62), 1.45)
		)
		var breath: float = (lp_hi - lp_lo) * 1.35 + (w - lp_hi) * 0.42 + lp_v * 0.30
		var s: float = tanh(breath * env * 1.30)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav(bytes, false)


# Deep brass ballpark foghorn/airhorn (0.95 s) on Mega Collapses, Finisher & 250x Cataclysm
static func _synth_stadium_horn() -> AudioStreamWAV:
	var n: int = int(0.95 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var lp_air: float = 0.0
	var s_seed: int = 955619
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_air += (w - lp_air) * 0.16
		var atk: float = minf(1.0, float(i) / (0.042 * float(SAMPLE_RATE)))
		var rel: float = 1.0 if u < 0.72 else pow(maxf(0.0, (1.0 - u) / 0.28), 1.35)
		var env: float = atk * rel
		var h1: float = sin(p1) + 0.48 * sin(p1 * 2.0) + 0.26 * sin(p1 * 3.0) + 0.14 * sin(p1 * 4.0)
		var h2: float = sin(p2) + 0.42 * sin(p2 * 2.0) + 0.22 * sin(p2 * 3.0)
		var h3: float = sin(p3) + 0.36 * sin(p3 * 2.0) + 0.18 * sin(p3 * 3.0)
		var h4: float = sin(p4) + 0.30 * sin(p4 * 2.0)
		var brass: float = (h1 * 0.36 + h2 * 0.26 + h3 * 0.22 + h4 * 0.16) * 0.56
		var air: float = lp_air * 0.14
		var s: float = tanh((brass + air) * env * 1.28)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += tau_inv * 116.54  # Bb2
		p2 += tau_inv * 146.83  # D3
		p3 += tau_inv * 174.61  # F3
		p4 += tau_inv * 234.20  # Bb3 (slightly detuned twin horn beating)
	return _make_wav(bytes, false)


# Classic baseball stadium Hammond organ "Charge!" riff (1.35 s): G4-C5-E5-G5 -- E5-G5!
static func _synth_organ_riff() -> AudioStreamWAV:
	var n: int = int(1.35 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var note_starts: Array[float] = [0.00, 0.13, 0.26, 0.39, 0.66, 0.80]
	var note_durs: Array[float] = [0.11, 0.11, 0.11, 0.24, 0.12, 0.52]
	var note_hz: Array[float] = [392.00, 523.25, 659.25, 783.99, 659.25, 783.99]
	var p_org: float = 0.0
	var p_vib: float = 0.0
	var cur_idx: int = -1
	for i: int in range(n):
		var t: float = float(i) * inv_sr
		var active_idx: int = -1
		var local_t: float = 0.0
		var local_dur: float = 0.1
		for k: int in range(note_starts.size()):
			if t >= note_starts[k] and t < note_starts[k] + note_durs[k]:
				active_idx = k
				local_t = t - note_starts[k]
				local_dur = note_durs[k]
				break
		if active_idx < 0:
			bytes.encode_s16(i * 2, 0)
			p_vib += tau_inv * 6.2
			continue
		if active_idx != cur_idx:
			cur_idx = active_idx
			p_org = 0.0
		var atk: float = minf(1.0, local_t / 0.008)
		var rel: float = minf(1.0, maxf(0.0, (local_dur - local_t) / 0.032))
		var click: float = exp(-local_t * 180.0) * 0.22
		var vib: float = 1.0 + 0.0045 * sin(p_vib)
		# Hammond drawbars: 16' (0.5x), 8' (1x), 4' (2x), 2-2/3' (3x), 2' (4x)
		var org: float = (
			sin(p_org * 0.5) * 0.28
			+ sin(p_org) * 0.44
			+ sin(p_org * 2.0) * 0.26
			+ sin(p_org * 3.0) * 0.16
			+ sin(p_org * 4.0) * 0.10
		)
		var s: float = tanh((org + click) * atk * rel * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_org += tau_inv * note_hz[active_idx] * vib
		p_vib += tau_inv * 6.2
	return _make_wav(bytes, false)
