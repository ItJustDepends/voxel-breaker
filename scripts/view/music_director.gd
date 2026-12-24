class_name MusicDirector
extends Node

## Adaptive 4-stem procedural soundtrack & quarry ambience director.
## - Zero external binary assets; bar-locked 8-bar seamless 32 kHz loop synthesis.
## - 4 synced stems: ambience_yard, stem_groove, stem_hype (combo>=10 / frenzy),
##   and stem_boss (boss megastructure active).
## - Headless / Dummy audio driver safe: skips DSP/PCM/players with 0 ObjectDB leaks.

const SAMPLE_RATE: int = 32000
const BPM: float = 125.0
const STEP_SAMPLES: int = 3840       # Exact 16th-note at 125 BPM & 32 kHz (0.12 s)
const STEPS_PER_BAR: int = 16
const BARS: int = 8
const TOTAL_STEPS: int = STEPS_PER_BAR * BARS       # 128 steps
const LOOP_SAMPLES: int = STEP_SAMPLES * TOTAL_STEPS # 491,520 samples (15.36 s)

const STEM_AMBIENCE: int = 0
const STEM_GROOVE: int = 1
const STEM_HYPE: int = 2
const STEM_BOSS: int = 3
const STEM_COUNT: int = 4

const STEM_NAMES: Array[StringName] = [
	&"ambience_yard",
	&"stem_groove",
	&"stem_hype",
	&"stem_boss",
]

# Base mix trim per stem (dB) so soundtrack sits warmly beneath destruction SFX
const STEM_BASE_DB: Array[float] = [-14.0, -10.5, -11.5, -9.5]

# D-Dorian 8-bar chord roots (Hz): Dm7(2) -> Fmaj7(2) -> Cmaj7(2) -> Gm7(1) -> A7sus4(1)
const BAR_BASS_HZ: Array[float] = [73.42, 73.42, 87.31, 87.31, 65.41, 65.41, 98.00, 110.00]
const BAR_CHORD_ROOT: Array[float] = [293.66, 293.66, 349.23, 349.23, 261.63, 261.63, 392.00, 440.00]
const BAR_CHORD_3RD: Array[float] = [349.23, 349.23, 440.00, 440.00, 329.63, 329.63, 466.16, 523.25]
const BAR_CHORD_5TH: Array[float] = [440.00, 440.00, 523.25, 523.25, 392.00, 392.00, 587.33, 659.25]
const BAR_CHORD_7TH: Array[float] = [523.25, 523.25, 659.25, 659.25, 493.88, 493.88, 698.46, 783.99]

var _players: Array[AudioStreamPlayer] = []
var _stems: Dictionary = {}
var _gains: PackedFloat32Array = PackedFloat32Array()
var _targets: PackedFloat32Array = PackedFloat32Array()
var _music_vol: float = 0.65
var _initialized: bool = false
var _started: bool = false
var _is_silent_env: bool = false


func _ready() -> void:
	_ensure_initialized()


func _exit_tree() -> void:
	for p: AudioStreamPlayer in _players:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	_players.clear()
	_stems.clear()
	_started = false


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_gains.resize(STEM_COUNT)
	_targets.resize(STEM_COUNT)
	_gains.fill(0.0)
	_targets.fill(0.0)
	_gains[STEM_AMBIENCE] = 0.7
	_targets[STEM_AMBIENCE] = 0.7

	_is_silent_env = (
		AudioServer.get_driver_name() == "Dummy"
		or DisplayServer.get_name() == "headless"
	)

	var music_idx: int = _ensure_music_bus()
	if _is_silent_env:
		return

	if music_idx >= 0 and AudioServer.get_bus_effect_count(music_idx) == 0:
		var lim := AudioEffectLimiter.new()
		lim.ceiling_db = -2.0
		lim.threshold_db = -3.0
		AudioServer.add_bus_effect(music_idx, lim)

	_apply_bus_volume()
	_stems = build_all_stems()

	for i: int in range(STEM_COUNT):
		var p := AudioStreamPlayer.new()
		p.name = "MusicStem_%d" % i
		p.bus = &"Music"
		p.stream = _stems[STEM_NAMES[i]]
		p.volume_db = -80.0
		add_child(p)
		_players.append(p)

	_start_all_stems_locked()


func _ensure_music_bus() -> int:
	var idx: int = AudioServer.get_bus_index(&"Music")
	if idx == -1:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, &"Music")
		AudioServer.set_bus_send(idx, &"Master")
	return idx


func _start_all_stems_locked() -> void:
	if _is_silent_env or _started or _players.size() != STEM_COUNT:
		return
	_started = true
	for i: int in range(STEM_COUNT):
		_apply_stem_gain(i)
		_players[i].play(0.0)


func set_music_volume_linear(vol: float) -> void:
	_ensure_initialized()
	_music_vol = clampf(vol, 0.0, 1.0)
	if not _is_silent_env:
		_apply_bus_volume()


func _apply_bus_volume() -> void:
	var idx: int = AudioServer.get_bus_index(&"Music")
	if idx < 0:
		return
	if _music_vol <= 0.001:
		AudioServer.set_bus_mute(idx, true)
	else:
		AudioServer.set_bus_mute(idx, false)
		AudioServer.set_bus_volume_db(idx, linear_to_db(_music_vol))


func sync_music_state(
	phase: int,
	combo: int,
	frenzy_active: bool,
	boss_active: bool,
	dt: float
) -> void:
	_ensure_initialized()
	var in_play: bool = (
		phase == VoxelTypes.GamePhase.PLAYING
		or phase == VoxelTypes.GamePhase.SERVE
		or phase == VoxelTypes.GamePhase.EXPANDING
	)
	var is_title: bool = (phase == VoxelTypes.GamePhase.TITLE)

	# Compute target stem mix weights
	var amb_t: float = 0.85 if is_title else (0.70 if in_play else 0.55)
	var grv_t: float = 0.28 if is_title else (1.0 if in_play else 0.45)
	if boss_active and in_play:
		grv_t = 0.62
	var hyp_t: float = 1.0 if (in_play and (combo >= 10 or frenzy_active)) else 0.0
	var bos_t: float = 1.0 if (in_play and boss_active) else 0.0

	_targets[STEM_AMBIENCE] = amb_t
	_targets[STEM_GROOVE] = grv_t
	_targets[STEM_HYPE] = hyp_t
	_targets[STEM_BOSS] = bos_t

	var step_dt: float = clampf(dt, 0.0, 0.1)
	for i: int in range(STEM_COUNT):
		var cur: float = _gains[i]
		var tgt: float = _targets[i]
		var rate: float = 2.6 if tgt > cur else 1.25
		var alpha: float = clampf(step_dt * rate, 0.0, 1.0)
		_gains[i] = lerpf(cur, tgt, alpha)
		if absf(_gains[i] - tgt) < 0.002:
			_gains[i] = tgt
		if not _is_silent_env and i < _players.size():
			_apply_stem_gain(i)


func _apply_stem_gain(idx: int) -> void:
	var p: AudioStreamPlayer = _players[idx]
	if not is_instance_valid(p):
		return
	var g: float = _gains[idx]
	if g <= 0.002:
		p.volume_db = -80.0
	else:
		p.volume_db = STEM_BASE_DB[idx] + linear_to_db(g)


func get_stem_gains() -> PackedFloat32Array:
	return _gains


# ==============================================================================
# SEAMLESS 8-BAR 32 KHZ PROCEDURAL STEM SYNTHESIS
# ==============================================================================

static func build_all_stems() -> Dictionary:
	return {
		&"ambience_yard": _synth_ambience_yard(),
		&"stem_groove": _synth_stem_groove(),
		&"stem_hype": _synth_stem_hype(),
		&"stem_boss": _synth_stem_boss(),
	}


static func _encode_loop_wav(buf: PackedFloat32Array, drive: float = 1.08) -> AudioStreamWAV:
	var n: int = buf.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i: int in range(n):
		var s: float = tanh(buf[i] * drive)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	wav.data = bytes
	return wav


# Stamp helpers wrap modulo LOOP_SAMPLES so every tail loops with zero seam/click
static func _stamp_tone(
	buf: PackedFloat32Array,
	start_idx: int,
	freq: float,
	dur_s: float,
	amp: float,
	decay_rate: float,
	h2: float = 0.20,
	h3: float = 0.0
) -> void:
	var count: int = mini(LOOP_SAMPLES, int(dur_s * SAMPLE_RATE))
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var dp: float = TAU * freq * inv_sr
	var d_env: float = exp(-decay_rate * inv_sr)
	var atk_n: int = maxi(1, int(0.002 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var p: float = 0.0
	var env: float = amp
	for i: int in range(count):
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var v: float = sin(p) + h2 * sin(p * 2.0)
		if h3 > 0.0:
			v += h3 * sin(p * 3.0)
		var dst: int = (start_idx + i) % LOOP_SAMPLES
		buf[dst] += v * env * atk
		p += dp
		env *= d_env


static func _stamp_kick(buf: PackedFloat32Array, start_idx: int, amp: float, f0: float, f1: float) -> void:
	var count: int = int(0.18 * SAMPLE_RATE)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var sweep_n: int = int(0.075 * SAMPLE_RATE)
	var df: float = (f1 - f0) / float(maxi(1, sweep_n))
	var f: float = f0
	var p: float = 0.0
	var env: float = amp
	var d_env: float = exp(-20.0 * inv_sr)
	for i: int in range(count):
		if i < sweep_n:
			f += df
		p += tau_inv * f
		var dst: int = (start_idx + i) % LOOP_SAMPLES
		buf[dst] += sin(p) * env
		env *= d_env


static func _stamp_noise_perc(
	buf: PackedFloat32Array,
	start_idx: int,
	dur_s: float,
	amp: float,
	decay_rate: float,
	lp_cut: float,
	highpass: bool,
	seed_val: int
) -> void:
	var count: int = mini(LOOP_SAMPLES, int(dur_s * SAMPLE_RATE))
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var d_env: float = exp(-decay_rate * inv_sr)
	var env: float = amp
	var lp: float = 0.0
	var s_seed: int = seed_val
	for i: int in range(count):
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * lp_cut
		var sig: float = (w - lp) if highpass else lp
		var dst: int = (start_idx + i) % LOOP_SAMPLES
		buf[dst] += sig * env
		env *= d_env


# STEM 0: Warm sunlit quarry breeze + soft industrial power pulse (tiled 2-bar periodic base)
static func _synth_ambience_yard() -> AudioStreamWAV:
	var tile_n: int = STEP_SAMPLES * STEPS_PER_BAR * 2 # 2 bars = 122,880 samples
	var tile := PackedFloat32Array()
	tile.resize(tile_n)
	var inv_n: float = 1.0 / float(tile_n)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var lp1: float = 0.0
	var lp2: float = 0.0
	var hp: float = 0.0
	var s_seed: int = 501123
	# Exact integer cycles over tile_n (3.84 s) so drone phase wraps seamlessly
	var dp_d2: float = TAU * 282.0 * inv_n   # ~73.44 Hz (D2)
	var dp_a2: float = TAU * 422.0 * inv_n   # ~109.90 Hz (A2)
	var p_d2: float = 0.0
	var p_a2: float = 0.0
	for i: int in range(tile_n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var breeze_lfo: float = 0.55 + 0.45 * sin(TAU * u)
		var cut: float = 0.045 + 0.065 * breeze_lfo
		lp1 += (w - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		hp += (lp2 - hp) * 0.012
		var wind: float = (lp2 - hp) * 1.45 * (0.72 + 0.28 * sin(TAU * 2.0 * u))
		var hum_lfo: float = 0.65 + 0.35 * sin(TAU * 4.0 * u)
		var drone: float = (sin(p_d2) * 0.14 + sin(p_a2) * 0.07) * hum_lfo
		tile[i] = wind + drone
		p_d2 += dp_d2
		p_a2 += dp_a2
	# Short cosine crossfade across last 2048 samples into start for seamless noise filter wrap
	var xf: int = 2048
	for j: int in range(xf):
		var t: float = float(j) / float(xf)
		tile[j] = lerpf(tile[tile_n - xf + j], tile[j], t)
	var tile_bytes := PackedByteArray()
	tile_bytes.resize(tile_n * 2)
	for i: int in range(tile_n):
		var s: float = tanh(tile[i] * 1.05)
		tile_bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	var full_bytes := PackedByteArray()
	for _rep: int in range(4):
		full_bytes.append_array(tile_bytes)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = LOOP_SAMPLES
	wav.data = full_bytes
	return wav


# STEM 1: Upbeat workyard bass + rhythmic kick/woodblock + warm marimba groove
static func _synth_stem_groove() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(LOOP_SAMPLES)
	for bar: int in range(BARS):
		var b_off: int = bar * STEPS_PER_BAR
		var bass_f: float = BAR_BASS_HZ[bar]
		var r_f: float = BAR_CHORD_ROOT[bar]
		var t_f: float = BAR_CHORD_3RD[bar]
		var f_f: float = BAR_CHORD_5TH[bar]
		# Kick on 1, 3, and syncopated 3-and
		_stamp_kick(buf, (b_off + 0) * STEP_SAMPLES, 0.54, 132.0, 48.0)
		_stamp_kick(buf, (b_off + 8) * STEP_SAMPLES, 0.48, 126.0, 48.0)
		if (bar & 1) == 1:
			_stamp_kick(buf, (b_off + 10) * STEP_SAMPLES, 0.36, 120.0, 50.0)
		# Crisp rim / woodblock backbeat on 2 & 4
		_stamp_tone(buf, (b_off + 4) * STEP_SAMPLES, 640.0, 0.055, 0.20, 62.0, 0.35)
		_stamp_noise_perc(buf, (b_off + 4) * STEP_SAMPLES, 0.075, 0.22, 48.0, 0.40, false, 601 + bar * 17)
		_stamp_tone(buf, (b_off + 12) * STEP_SAMPLES, 660.0, 0.055, 0.22, 62.0, 0.35)
		_stamp_noise_perc(buf, (b_off + 12) * STEP_SAMPLES, 0.080, 0.24, 46.0, 0.42, false, 701 + bar * 19)
		# Bouncy syncopated bassline
		_stamp_tone(buf, (b_off + 0) * STEP_SAMPLES, bass_f, 0.32, 0.36, 7.5, 0.26)
		_stamp_tone(buf, (b_off + 3) * STEP_SAMPLES, bass_f * 1.5, 0.20, 0.22, 12.0, 0.22)
		_stamp_tone(buf, (b_off + 6) * STEP_SAMPLES, bass_f, 0.26, 0.30, 9.0, 0.26)
		_stamp_tone(buf, (b_off + 10) * STEP_SAMPLES, bass_f * 2.0, 0.22, 0.24, 11.0, 0.20)
		_stamp_tone(buf, (b_off + 14) * STEP_SAMPLES, bass_f * 1.5, 0.18, 0.22, 13.0, 0.22)
		# Warm wooden marimba chord riff
		_stamp_tone(buf, (b_off + 0) * STEP_SAMPLES, r_f, 0.22, 0.18, 16.0, 0.10, 0.06)
		_stamp_tone(buf, (b_off + 2) * STEP_SAMPLES, t_f, 0.18, 0.15, 19.0, 0.10)
		_stamp_tone(buf, (b_off + 6) * STEP_SAMPLES, f_f, 0.22, 0.17, 16.0, 0.10)
		_stamp_tone(buf, (b_off + 9) * STEP_SAMPLES, t_f, 0.18, 0.15, 19.0, 0.10)
		_stamp_tone(buf, (b_off + 12) * STEP_SAMPLES, r_f * 2.0, 0.20, 0.16, 17.0, 0.08)
	return _encode_loop_wav(buf, 1.12)


# STEM 2: Energetic 16th-note hi-hat drive + shimmering synth arpeggio (combo >= 10 / frenzy)
static func _synth_stem_hype() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(LOOP_SAMPLES)
	for bar: int in range(BARS):
		var b_off: int = bar * STEPS_PER_BAR
		var arp: Array[float] = [
			BAR_CHORD_ROOT[bar] * 2.0,
			BAR_CHORD_3RD[bar] * 2.0,
			BAR_CHORD_5TH[bar] * 2.0,
			BAR_CHORD_7TH[bar] * 2.0,
		]
		for step: int in range(STEPS_PER_BAR):
			var s_idx: int = (b_off + step) * STEP_SAMPLES
			# Driving 16th-note closed/accented hi-hat
			var hat_amp: float = 0.20 if (step % 4 == 2) else (0.14 if (step % 2 == 0) else 0.09)
			var hat_dur: float = 0.055 if (step % 4 == 2) else 0.032
			_stamp_noise_perc(buf, s_idx, hat_dur, hat_amp, 68.0 if hat_dur > 0.04 else 115.0, 0.36, true, 809 + bar * 31 + step * 7)
			# Sparkling rhythmic 8th/16th synth arp
			if (step % 2) == 0 or step == 7 or step == 15:
				var note_f: float = arp[(step / 2 + bar) % 4]
				var vel: float = 0.19 if (step % 4 == 0) else 0.13
				_stamp_tone(buf, s_idx, note_f, 0.14, vel, 22.0, 0.32, 0.14)
	return _encode_loop_wav(buf, 1.10)


# STEM 3: Dramatic industrial war-drum ostinato + heavy FM brass fifths (boss_active)
static func _synth_stem_boss() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(LOOP_SAMPLES)
	var boss_roots: Array[float] = [73.42, 73.42, 87.31, 82.41, 65.41, 65.41, 77.78, 82.41]
	for bar: int in range(BARS):
		var b_off: int = bar * STEPS_PER_BAR
		var rf: float = boss_roots[bar]
		# Heavy war-drum taiko pattern (1, 1-and, 2-and, 3, 4)
		for hit_step: int in [0, 2, 6, 8, 12, 14]:
			var accent: float = 0.60 if (hit_step == 0 or hit_step == 8) else 0.40
			_stamp_kick(buf, (b_off + hit_step) * STEP_SAMPLES, accent, 108.0, 36.0)
		# Metallic industrial anvil clang on bar 1, 3, 5, 7 downbeats
		if (bar & 1) == 0:
			_stamp_tone(buf, b_off * STEP_SAMPLES, 520.0, 0.24, 0.20, 14.0, 0.0, 0.0)
			_stamp_tone(buf, b_off * STEP_SAMPLES, 1175.0, 0.18, 0.14, 20.0, 0.0, 0.0)
		# Gritty sustained industrial brass fifths (D2/A2 -> F2/C3 -> C2/G2 -> Eb2/E2 tension)
		_stamp_tone(buf, (b_off + 0) * STEP_SAMPLES, rf, 0.72, 0.32, 3.6, 0.45, 0.28)
		_stamp_tone(buf, (b_off + 0) * STEP_SAMPLES, rf * 1.5, 0.68, 0.24, 4.0, 0.35, 0.20)
		_stamp_tone(buf, (b_off + 8) * STEP_SAMPLES, rf * 2.0, 0.56, 0.22, 4.8, 0.38, 0.22)
	return _encode_loop_wav(buf, 1.20)
