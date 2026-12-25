class_name SynergyAudioBank
extends Node

## Procedural 32 kHz sound bank for Milestone 19 Projectile Synergies.
## - Zero external binary assets; 6 single-pass signature synergy WAVs.
## - Headless / Dummy audio driver safe: skips DSP/PCM/players with 0 ObjectDB leaks.

const SAMPLE_RATE := 32000

const SYNERGY_IDS: PackedStringArray = [
	"THERMAL_FRACTURE",
	"HYDRO_ARC",
	"SINGULARITY_DETONATION",
	"MOLTEN_TUNNELER",
	"CRYO_SHATTER",
	"CLUSTER_BARRAGE",
]

var _impact_player: AudioStreamPlayer = null
var _world_player: AudioStreamPlayer3D = null
var _streams: Dictionary = {}
var _last_play_ms: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _initialized: bool = false
var _is_silent_env: bool = false


func _ready() -> void:
	_ensure_initialized()


func _exit_tree() -> void:
	if is_instance_valid(_impact_player):
		_impact_player.stop()
		_impact_player.stream = null
	if is_instance_valid(_world_player):
		_world_player.stop()
		_world_player.stream = null
	_impact_player = null
	_world_player = null
	_streams.clear()
	_last_play_ms.clear()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_rng.seed = 6619421
	_is_silent_env = (
		AudioServer.get_driver_name() == "Dummy"
		or DisplayServer.get_name() == "headless"
	)
	if _is_silent_env:
		return

	_streams = build_all_streams()

	_impact_player = AudioStreamPlayer.new()
	_impact_player.name = "SynergyImpactVoice"
	_impact_player.bus = _resolve_bus(&"SFX_Impact", &"SFX")
	add_child(_impact_player)

	_world_player = AudioStreamPlayer3D.new()
	_world_player.name = "SynergyWorldVoice"
	_world_player.bus = _resolve_bus(&"SFX_World", &"SFX")
	_world_player.unit_size = 34.0
	_world_player.max_distance = 110.0
	_world_player.panning_strength = 0.62
	add_child(_world_player)


func _resolve_bus(preferred: StringName, fallback: StringName) -> StringName:
	if AudioServer.get_bus_index(preferred) >= 0:
		return preferred
	if AudioServer.get_bus_index(fallback) >= 0:
		return fallback
	return &"Master"


func get_stream_count() -> int:
	return _streams.size() if not _streams.is_empty() else SYNERGY_IDS.size()


func play_synergy(synergy_id: String, pos: Vector3 = Vector3.ZERO, phase: String = "") -> void:
	_ensure_initialized()
	if _is_silent_env:
		return
	var key := StringName(synergy_id)
	if not _streams.has(key):
		return
	var now_ms: int = Time.get_ticks_msec()
	var gate_key: String = synergy_id + ":" + phase
	var prev_ms: int = int(_last_play_ms.get(gate_key, 0))
	if now_ms - prev_ms < 160:
		return
	_last_play_ms[gate_key] = now_ms

	var is_implode: bool = (phase == "implode")
	var imp_db: float = -4.8 if is_implode else -1.2
	var wld_db: float = -5.2 if is_implode else -1.0
	var pit: float = (1.22 if is_implode else 1.0) * _rng.randf_range(0.96, 1.04)

	if is_instance_valid(_impact_player):
		if _impact_player.playing:
			_impact_player.stop()
		_impact_player.stream = _streams[key]
		_impact_player.volume_db = imp_db
		_impact_player.pitch_scale = pit
		_impact_player.play()
	if pos != Vector3.ZERO and is_instance_valid(_world_player):
		if _world_player.playing:
			_world_player.stop()
		_world_player.global_position = pos
		_world_player.stream = _streams[key]
		_world_player.volume_db = wld_db
		_world_player.pitch_scale = pit
		_world_player.play()


static func build_all_streams() -> Dictionary:
	return {
		&"THERMAL_FRACTURE": _synth_thermal_fracture(),
		&"HYDRO_ARC": _synth_hydro_arc(),
		&"SINGULARITY_DETONATION": _synth_singularity_detonation(),
		&"MOLTEN_TUNNELER": _synth_molten_tunneler(),
		&"CRYO_SHATTER": _synth_cryo_shatter(),
		&"CLUSTER_BARRAGE": _synth_cluster_barrage(),
	}


static func _make_wav(bytes: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	return wav


# 1. THERMAL_FRACTURE: searing pressurized steam hiss + deep seismic tectonic snap (0.68 s)
static func _synth_thermal_fracture() -> AudioStreamWAV:
	var n: int = int(0.68 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var s1_i: int = int(0.06 * SAMPLE_RATE)
	var s2_i: int = int(0.17 * SAMPLE_RATE)
	var p_sub: float = 0.0
	var e_sub: float = 0.95
	var d_sub: float = exp(-5.2 * inv_sr)
	var e_snap: float = 0.0
	var d_snap: float = exp(-42.0 * inv_sr)
	var lp_lo: float = 0.0
	var lp_hi: float = 0.0
	var s_seed: int = 190113
	for i: int in range(n):
		if i == s1_i:
			e_snap = 0.92
			e_sub = minf(1.0, e_sub + 0.35)
		elif i == s2_i:
			e_snap = 0.78
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_lo += (w - lp_lo) * 0.07
		lp_hi += (w - lp_hi) * 0.38
		var hiss_env: float = minf(1.0, float(i) / (0.015 * float(SAMPLE_RATE))) * pow(maxf(0.0, 1.0 - u), 0.95)
		var steam: float = (w - lp_hi) * hiss_env * 0.62
		var crack: float = ((lp_hi - lp_lo) * 1.25 + (w - lp_hi) * 0.55) * e_snap * 0.85
		var sub: float = (sin(p_sub) * 0.72 + lp_lo * 0.85) * e_sub * 0.62
		var s: float = tanh((steam + crack + sub) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_sub += tau_inv * (34.0 + 62.0 * exp(-u * 9.0))
		e_sub *= d_sub
		e_snap *= d_snap
	return _make_wav(bytes)


# 2. HYDRO_ARC: crackling multi-hop electric arc zap over wet sizzle bed (0.62 s)
static func _synth_hydro_arc() -> AudioStreamWAV:
	var n: int = int(0.62 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var hops: Array[int] = [0, int(0.075 * SAMPLE_RATE), int(0.155 * SAMPLE_RATE), int(0.245 * SAMPLE_RATE), int(0.35 * SAMPLE_RATE)]
	var hop_idx: int = 0
	var p_zap: float = 0.0
	var p_hum: float = 0.0
	var zap_hz: float = 920.0
	var e_zap: float = 0.0
	var d_zap: float = exp(-34.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 190227
	for i: int in range(n):
		if hop_idx < hops.size() and i == hops[hop_idx]:
			e_zap = 0.96 - float(hop_idx) * 0.09
			zap_hz = 860.0 + float(hop_idx) * 240.0
			hop_idx += 1
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.34
		var bed_env: float = pow(maxf(0.0, 1.0 - u), 1.15)
		var arc: float = ((w - lp) * (1.85 if absf(w) > 0.78 else 0.65) + sin(p_zap) * 0.42 + sin(p_zap * 2.13) * 0.24) * e_zap * 0.78
		var hum: float = (sin(p_hum) * 0.36 + sin(p_hum * 2.0) * 0.22 + (w - lp) * 0.28) * bed_env * 0.44
		var s: float = tanh((arc + hum) * 1.26)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_zap += tau_inv * zap_hz
		p_hum += tau_inv * 120.0
		e_zap *= d_zap
	return _make_wav(bytes)


# 3. SINGULARITY_DETONATION: vacuum sub-bass implode whine -> colossal bass-drop detonation (0.96 s)
static func _synth_singularity_detonation() -> AudioStreamWAV:
	var n: int = int(0.96 * SAMPLE_RATE)
	var det_i: int = int(0.28 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p_vac: float = 0.0
	var p_sub: float = 0.0
	var e_boom: float = 0.0
	var d_boom: float = exp(-3.4 * inv_sr)
	var e_cr: float = 0.0
	var d_cr: float = exp(-12.0 * inv_sr)
	var lp_lo: float = 0.0
	var lp_mid: float = 0.0
	var s_seed: int = 190341
	for i: int in range(n):
		if i == det_i:
			e_boom = 1.0
			e_cr = 1.0
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_lo += (w - lp_lo) * 0.055
		lp_mid += (w - lp_mid) * 0.26
		var s_val: float = 0.0
		if i < det_i:
			var iu: float = float(i) / float(maxi(1, det_i))
			var vac_env: float = pow(iu, 1.45)
			var vac_hz: float = lerpf(85.0, 640.0, iu * iu)
			s_val = (sin(p_vac) * 0.56 + sin(p_vac * 1.5) * 0.28 + (lp_mid - lp_lo) * 0.52) * vac_env * 0.72
			p_vac += tau_inv * vac_hz
		else:
			var du: float = float(i - det_i) / float(maxi(1, n - det_i))
			var sub_hz: float = 26.0 + 78.0 * exp(-du * 6.5)
			var sub: float = (sin(p_sub) * 0.82 + sin(p_sub * 2.0) * 0.20) * e_boom * 0.80
			var blast: float = (lp_lo * 1.65 + (lp_mid - lp_lo) * 1.05 + (w - lp_mid) * 0.42) * (e_boom * 0.48 + e_cr * 0.52)
			s_val = sub + blast
			p_sub += tau_inv * sub_hz
			e_boom *= d_boom
			e_cr *= d_cr
		var s: float = tanh(s_val * 1.28)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav(bytes)


# 4. MOLTEN_TUNNELER: rotary thermal bore roar + white-hot slag sizzle (0.72 s)
static func _synth_molten_tunneler() -> AudioStreamWAV:
	var n: int = int(0.72 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p_bore: float = 0.0
	var p_rot: float = 0.0
	var lp_lo: float = 0.0
	var lp_hi: float = 0.0
	var s_seed: int = 190459
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_lo += (w - lp_lo) * 0.09
		lp_hi += (w - lp_hi) * 0.42
		var env: float = minf(1.0, float(i) / (0.025 * float(SAMPLE_RATE))) * pow(maxf(0.0, 1.0 - u), 0.72)
		var rot: float = 0.58 + 0.42 * sin(p_rot)
		var bore: float = (sin(p_bore) * 0.48 + sin(p_bore * 2.02) * 0.30 + lp_lo * 1.15) * rot * 0.64
		var sizzle: float = (w - lp_hi) * 0.56 + (lp_hi - lp_lo) * rot * 0.44
		var s: float = tanh((bore + sizzle) * env * 1.26)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_bore += tau_inv * lerpf(136.0, 74.0, u)
		p_rot += tau_inv * lerpf(28.0, 44.0, u)
	return _make_wav(bytes)


# 5. CRYO_SHATTER: shimmering crystalline ice explosion cascade (0.74 s)
static func _synth_cryo_shatter() -> AudioStreamWAV:
	var n: int = int(0.74 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var e_sh: float = 1.0
	var d_sh: float = exp(-12.5 * inv_sr)
	var e_ring: float = 0.92
	var d_ring: float = exp(-5.4 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 190571
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.36
		var sparkle: float = (w - lp) * (1.75 if absf(w) > 0.80 else 0.48) * (e_sh * 0.72 + pow(maxf(0.0, 1.0 - u), 1.4) * 0.34)
		var bells: float = (sin(p1) * 0.34 + sin(p2) * 0.28 + sin(p3) * 0.22 + sin(p4) * 0.16) * e_ring * 0.68
		var s: float = tanh((sparkle + bells) * 1.22)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += tau_inv * 1318.51
		p2 += tau_inv * 2093.00
		p3 += tau_inv * 3135.96
		p4 += tau_inv * 4434.92
		e_sh *= d_sh
		e_ring *= d_ring
	return _make_wav(bytes)


# 6. CLUSTER_BARRAGE: rapid 5-pop incendiary cluster volley (0.66 s)
static func _synth_cluster_barrage() -> AudioStreamWAV:
	var n: int = int(0.66 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var pops: Array[int] = [0, int(0.10 * SAMPLE_RATE), int(0.19 * SAMPLE_RATE), int(0.29 * SAMPLE_RATE), int(0.39 * SAMPLE_RATE)]
	var pop_idx: int = 0
	var p_sub: float = 0.0
	var sub_hz: float = 120.0
	var e_pop: float = 0.0
	var d_pop: float = exp(-19.0 * inv_sr)
	var lp_lo: float = 0.0
	var lp_hi: float = 0.0
	var s_seed: int = 190683
	for i: int in range(n):
		if pop_idx < pops.size() and i == pops[pop_idx]:
			e_pop = minf(1.0, e_pop + 0.88)
			sub_hz = 112.0 + float(pop_idx) * 16.0
			pop_idx += 1
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_lo += (w - lp_lo) * 0.10
		lp_hi += (w - lp_hi) * 0.36
		var thump: float = sin(p_sub) * e_pop * 0.66
		var burst: float = (lp_lo * 1.15 + (lp_hi - lp_lo) * 0.95 + (w - lp_hi) * 0.55) * e_pop * 0.64
		var s: float = tanh((thump + burst) * 1.26)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		sub_hz = maxf(42.0, sub_hz * (1.0 - 9.0 * inv_sr))
		p_sub += tau_inv * sub_hz
		e_pop *= d_pop
	return _make_wav(bytes)
