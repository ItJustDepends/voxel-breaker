class_name AudioSynthBank
extends RefCounted

## Pure 32 kHz single-pass procedural PCM synthesis bank for AudioManager.
## Zero external binary assets; deterministic LCG noise + modal/filter DSP.

const SAMPLE_RATE: int = 32000
const HIT_STREAM_BY_MAT: Array[StringName] = [&"stone_hit", &"dirt_hit", &"wood_hit", &"metal_hit", &"glass_hit", &"stone_hit", &"stone_hit"]
const HIT_VOL_BY_MAT: Array[float] = [-4.8, -5.2, -4.6, -3.4, -4.8, -4.8, -4.8]
const BREAK_STREAM_A: Array[StringName] = [&"stone_break_0", &"dirt_break_0", &"wood_break_0", &"metal_break", &"glass_break_0", &"stone_break_0", &"core_break"]
const BREAK_STREAM_B: Array[StringName] = [&"stone_break_1", &"dirt_break_1", &"wood_break_1", &"metal_break", &"glass_break_1", &"stone_break_1", &"core_break"]
const BREAK_VOL_OFF: Array[float] = [0.0, -0.6, 0.0, -0.4, -0.6, 0.0, 0.0]
const DEBRIS_STREAM_A: Array[StringName] = [&"debris_stone_0", &"debris_dirt", &"debris_wood_0", &"debris_metal", &"debris_glass_0", &"debris_stone_0", &"debris_stone_0"]
const DEBRIS_STREAM_B: Array[StringName] = [&"debris_stone_1", &"debris_dirt", &"debris_wood_1", &"debris_metal", &"debris_glass_1", &"debris_stone_1", &"debris_stone_1"]
const DEBRIS_VOL_OFF: Array[float] = [0.0, -1.0, 0.0, -0.8, -1.2, 0.0, 0.0]

static func build_all_streams() -> Dictionary:
	var streams: Dictionary = {}
	# Hero / Bat / UI
	streams[&"bat_whoosh"] = _synth_bat_whoosh()
	streams[&"bat_good"] = _synth_bat_good()
	streams[&"bat_sweet"] = _synth_bat_sweet()
	streams[&"bat_meteor"] = _synth_bat_meteor()
	streams[&"bat_bunt"] = _synth_bat_bunt()
	streams[&"combo_glint"] = _synth_combo_glint()
	streams[&"core_break"] = _synth_core_break()
	streams[&"wall_tick"] = _synth_wall_tick()
	streams[&"tti_cue"] = _synth_tti_cue()
	streams[&"tti_tick"] = _synth_tti_tick()
	streams[&"ball_missed"] = _synth_ball_missed()
	streams[&"stage_clear"] = _synth_stage_clear()

	# Material-Specific Destruction Palette
	streams[&"dirt_hit"] = _synth_dirt_hit()
	streams[&"dirt_break_0"] = _synth_dirt_break(11)
	streams[&"dirt_break_1"] = _synth_dirt_break(29)
	streams[&"debris_dirt"] = _synth_debris_dirt()

	streams[&"stone_hit"] = _synth_stone_hit()
	streams[&"stone_break_0"] = _synth_stone_break(17)
	streams[&"stone_break_1"] = _synth_stone_break(43)
	streams[&"debris_stone_0"] = _synth_debris_stone(53, 1.0)
	streams[&"debris_stone_1"] = _synth_debris_stone(71, 1.18)

	streams[&"wood_hit"] = _synth_wood_hit()
	streams[&"wood_break_0"] = _synth_wood_break(23)
	streams[&"wood_break_1"] = _synth_wood_break(61)
	streams[&"debris_wood_0"] = _synth_debris_wood(79, 1.0)
	streams[&"debris_wood_1"] = _synth_debris_wood(97, 1.16)

	streams[&"metal_hit"] = _synth_metal_hit()
	streams[&"metal_break"] = _synth_metal_break()
	streams[&"debris_metal"] = _synth_debris_metal()

	streams[&"glass_hit"] = _synth_glass_hit()
	streams[&"glass_break_0"] = _synth_glass_break(37)
	streams[&"glass_break_1"] = _synth_glass_break(83)
	streams[&"debris_glass_0"] = _synth_debris_glass(101, 1.0)
	streams[&"debris_glass_1"] = _synth_debris_glass(127, 1.22)

	# Explosives & Structural Collapse
	streams[&"exp_crack"] = _synth_exp_crack()
	streams[&"exp_sub_tail"] = _synth_exp_sub_tail()
	streams[&"collapse_rumble"] = _synth_collapse_rumble()

	# Elemental & Tactical Bricks
	streams[&"elem_fire_whoosh"] = _synth_elem_fire_whoosh()
	streams[&"elem_fire_crackle"] = _synth_elem_fire_crackle()
	streams[&"elem_frost_freeze"] = _synth_elem_frost_freeze()
	streams[&"elem_frost_shatter"] = _synth_elem_frost_shatter()
	streams[&"elem_lightning_zap"] = _synth_elem_lightning_zap()
	streams[&"elem_lightning_tick"] = _synth_elem_lightning_tick()
	streams[&"turret_fire"] = _synth_turret_fire()
	streams[&"shield_deflect"] = _synth_shield_deflect()
	streams[&"vault_unlock"] = _synth_vault_unlock()
	streams[&"prism_split"] = _synth_prism_split()
	streams[&"bumper_boing"] = _synth_bumper_boing()

	# Incremental Demolition Voices
	streams[&"shop_buy"] = _synth_shop_buy()
	streams[&"golden_spawn"] = _synth_golden_spawn()
	streams[&"golden_smash"] = _synth_golden_smash()
	streams[&"split_gate"] = _synth_split_gate()
	streams[&"orbital_beam"] = _synth_orbital_beam()
	streams[&"ascension"] = _synth_ascension()
	streams[&"stage_expand"] = _synth_stage_expand()
	streams[&"charge_ready"] = _synth_charge_ready()
	streams[&"currency_unlock"] = _synth_currency_unlock()
	streams[&"refinery_transmute"] = _synth_refinery_transmute()

	# Milestone 3: Lightning Fly-By, Poison, Echo Clones, Combo Break & Contracts
	streams[&"lightning_flyby"] = _synth_lightning_flyby()
	streams[&"poison_splash"] = _synth_poison_splash()
	streams[&"void_well"] = _synth_void_well()
	streams[&"void_implode"] = _synth_void_implode()
	streams[&"echo_clone_deploy"] = _synth_echo_clone_deploy()
	streams[&"echo_clone_swing"] = _synth_echo_clone_swing()
	streams[&"combo_break"] = _synth_combo_break()
	streams[&"contract_offer"] = _synth_contract_offer()
	streams[&"contract_accept"] = _synth_contract_accept()
	streams[&"contract_progress"] = _synth_contract_progress()
	streams[&"contract_complete"] = _synth_contract_complete()

	# Milestone 4: Cinematics, Cascade Bass, Visual Tier Evolution & Records
	streams[&"cascade_bass"] = _synth_cascade_bass()
	streams[&"final_core_slowmo"] = _synth_final_core_slowmo()
	streams[&"tier_evolution"] = _synth_tier_evolution()
	streams[&"record_fanfare"] = _synth_record_fanfare()
	streams[&"shockwave_ripple"] = _synth_shockwave_ripple()

	# Milestone 5: Projectile Evolution Trees
	streams[&"evo_fire_impact"] = _synth_evo_fire_impact()
	streams[&"evo_frost_impact"] = _synth_evo_frost_impact()
	streams[&"evo_volt_impact"] = _synth_evo_volt_impact()
	streams[&"evo_poison_impact"] = _synth_evo_poison_impact()
	streams[&"evo_std_impact"] = _synth_evo_std_impact()
	streams[&"evo_unlock"] = _synth_evo_unlock()

	# Milestone 6: Boss Megastructures & Dynamic Stage Modifiers
	streams[&"boss_intro"] = _synth_boss_intro()
	streams[&"boss_phase_shift"] = _synth_boss_phase_shift()
	streams[&"boss_defeat"] = _synth_boss_defeat()
	streams[&"earthquake_tremor"] = _synth_earthquake_tremor()

	# Milestone 10: Weapon Archetypes, Corridor Power-Ups & Tactical Bricks
	streams[&"sledge_slam"] = _synth_sledge_slam()
	streams[&"racket_volley"] = _synth_racket_volley()
	streams[&"gauntlet_strike"] = _synth_gauntlet_strike()
	streams[&"corridor_boost"] = _synth_corridor_boost()
	streams[&"corridor_slow"] = _synth_corridor_slow()
	streams[&"crate_pickup"] = _synth_crate_pickup()
	streams[&"speed_deflect"] = _synth_speed_deflect()
	streams[&"resonance_shatter"] = _synth_resonance_shatter()

	# Milestone 11: Teardown Physics Toys & Crushing Collapses
	streams[&"rocket_tank_hiss"] = _synth_rocket_tank_hiss()
	streams[&"crane_cable_snap"] = _synth_crane_cable_snap()
	streams[&"crane_smash"] = _synth_crane_smash()
	streams[&"conduit_surge"] = _synth_conduit_surge()
	streams[&"collapse_crush"] = _synth_collapse_crush()

	# Milestone 14: Leaning Structure Creak & Heavy Settling Rubble
	streams[&"structure_creak"] = _synth_structure_creak()
	streams[&"rubble_settle"] = _synth_rubble_settle()

	# Milestone 15: Interactive Spinning Fan / Rotor Shear & Crash
	streams[&"rotor_detach"] = _synth_rotor_detach()
	streams[&"rotor_crash"] = _synth_rotor_crash()

	# Milestone 16: Demolition Finisher Armed & Climax
	streams[&"finisher_armed"] = _synth_finisher_armed()
	streams[&"finisher_climax"] = _synth_finisher_climax()
	return streams


static func infer_audio_mat(kind: int) -> int:
	match kind:
		VoxelTypes.BrickKind.ARMORED, VoxelTypes.BrickKind.INDESTRUCTIBLE, 6, 7, 9, 14:
			return 3 # AUDIO_METAL
		VoxelTypes.BrickKind.EXPLOSIVE:
			return 5 # AUDIO_EXPLOSIVE
		VoxelTypes.BrickKind.CORE:
			return 6 # AUDIO_CORE
		10, 11, 12:
			return 4 # AUDIO_GLASS
		_:
			return 0 # AUDIO_STONE


static func resolve_evo_stream_key(evo_id: String) -> StringName:
	if evo_id.begins_with("fire_"):
		return &"evo_fire_impact"
	if evo_id.begins_with("frost_"):
		return &"evo_frost_impact"
	if evo_id.begins_with("volt_"):
		return &"evo_volt_impact"
	if evo_id.begins_with("poison_"):
		return &"evo_poison_impact"
	return &"evo_std_impact"


static func _make_wav_from_pcm(bytes: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	return wav


# --- BAT, HERO & UI ---

static func _synth_bat_whoosh() -> AudioStreamWAV:
	var n: int = int(0.11 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_n: float = 1.0 / float(maxi(1, n))
	var lp1: float = 0.0
	var lp2: float = 0.0
	var hp: float = 0.0
	var s_seed: int = 104729
	for i: int in range(n):
		var u: float = float(i) * inv_n
		var bell: float = sin(PI * pow(u, 0.78))
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var white: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut: float = 0.09 + 0.34 * bell
		lp1 += (white - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		hp += (lp2 - hp) * 0.05
		var s: float = tanh((lp2 - hp) * bell * 1.45)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


static func _synth_bat_good() -> AudioStreamWAV:
	var n: int = int(0.18 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var atk_n: int = maxi(1, int(0.0011 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var sweep_n: int = int(0.052 * SAMPLE_RATE)
	var f_body: float = 250.0
	var df_body: float = (126.0 - 250.0) / float(maxi(1, sweep_n))
	var p_body: float = 0.0
	var p_form: float = 0.0
	var dp_form: float = tau_inv * 560.0
	var env_body: float = 0.74
	var d_body: float = exp(-25.0 * inv_sr)
	var env_form: float = 0.36
	var d_form: float = exp(-54.0 * inv_sr)
	var env_snap: float = 0.72
	var d_snap: float = exp(-145.0 * inv_sr)
	var lp_n: float = 0.0
	var s_seed: int = 221931
	for i: int in range(n):
		if i < sweep_n:
			f_body += df_body
		p_body += tau_inv * f_body
		p_form += dp_form
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var white: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_n += (white - lp_n) * 0.48
		var body: float = (sin(p_body) + 0.32 * sin(p_body * 2.0)) * env_body
		var wood: float = sin(p_form) * env_form
		var snap: float = lp_n * env_snap
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = tanh((body + wood + snap) * atk * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env_body *= d_body
		env_form *= d_form
		env_snap *= d_snap
	return _make_wav_from_pcm(bytes)


static func _synth_bat_sweet() -> AudioStreamWAV:
	var n: int = int(0.38 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var atk_n: int = maxi(1, int(0.0008 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var sub_n: int = int(0.20 * SAMPLE_RATE)
	var wood_n: int = int(0.060 * SAMPLE_RATE)
	var f_sub: float = 148.0
	var df_sub: float = (46.0 - 148.0) / float(maxi(1, sub_n))
	var f_wood: float = 365.0
	var df_wood: float = (172.0 - 365.0) / float(maxi(1, wood_n))
	var p_sub: float = 0.0
	var p_wood: float = 0.0
	var p_r1: float = 0.0
	var dp_r1: float = tau_inv * 783.99
	var p_r2: float = 0.0
	var dp_r2: float = tau_inv * 1174.66
	var env_sub: float = 0.86
	var d_sub: float = exp(-7.8 * inv_sr)
	var env_wood: float = 0.66
	var d_wood: float = exp(-28.0 * inv_sr)
	var env_snap: float = 0.78
	var d_snap: float = exp(-140.0 * inv_sr)
	var env_ring: float = 0.30
	var d_ring: float = exp(-11.0 * inv_sr)
	var lp_n: float = 0.0
	var s_seed: int = 338811
	for i: int in range(n):
		if i < sub_n:
			f_sub += df_sub
		if i < wood_n:
			f_wood += df_wood
		p_sub += tau_inv * f_sub
		p_wood += tau_inv * f_wood
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var white: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_n += (white - lp_n) * 0.52
		var sub: float = sin(p_sub) * env_sub
		var wood: float = (sin(p_wood) + 0.36 * sin(p_wood * 2.15)) * env_wood
		var snap: float = lp_n * env_snap
		var ring: float = (sin(p_r1) * 0.65 + sin(p_r2) * 0.35) * env_ring
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = tanh((sub + wood + snap + ring) * atk * 1.16)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_r1 += dp_r1
		p_r2 += dp_r2
		env_sub *= d_sub
		env_wood *= d_wood
		env_snap *= d_snap
		env_ring *= d_ring
	return _make_wav_from_pcm(bytes)


static func _synth_bat_meteor() -> AudioStreamWAV:
	var n: int = int(0.52 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var atk_n: int = maxi(1, int(0.0010 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var sub_n: int = int(0.30 * SAMPLE_RATE)
	var f_sub: float = 132.0
	var df_sub: float = (34.0 - 132.0) / float(maxi(1, sub_n))
	var p_sub: float = 0.0
	var p_body: float = 0.0
	var dp_body: float = tau_inv * 261.63
	var p_h1: float = 0.0
	var dp_h1: float = tau_inv * 523.25
	var p_h2: float = 0.0
	var dp_h2: float = tau_inv * 783.99
	var p_h3: float = 0.0
	var dp_h3: float = tau_inv * 1046.50
	var p_h4: float = 0.0
	var dp_h4: float = tau_inv * 1318.51
	var env_sub: float = 0.94
	var d_sub: float = exp(-5.2 * inv_sr)
	var env_snap: float = 0.84
	var d_snap: float = exp(-95.0 * inv_sr)
	var env_bloom: float = 0.36
	var d_bloom: float = exp(-6.4 * inv_sr)
	var lp_n: float = 0.0
	var bloom_n: int = maxi(1, int(0.040 * SAMPLE_RATE))
	var inv_bloom: float = 1.0 / float(bloom_n)
	var s_seed: int = 447719
	for i: int in range(n):
		if i < sub_n:
			f_sub += df_sub
		p_sub += tau_inv * f_sub
		p_body += dp_body
		p_h1 += dp_h1
		p_h2 += dp_h2
		p_h3 += dp_h3
		p_h4 += dp_h4
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var white: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_n += (white - lp_n) * 0.44
		var bloom_fade: float = float(i) * inv_bloom if i < bloom_n else 1.0
		var shimmer: float = (sin(p_h1) * 0.34 + sin(p_h2) * 0.28 + sin(p_h3) * 0.22 + sin(p_h4) * 0.16) * env_bloom * bloom_fade
		var sub: float = (sin(p_sub) + 0.24 * sin(p_body)) * env_sub
		var snap: float = lp_n * env_snap
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = tanh((sub + snap + shimmer) * atk * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env_sub *= d_sub
		env_snap *= d_snap
		env_bloom *= d_bloom
	return _make_wav_from_pcm(bytes)


static func _synth_bat_bunt() -> AudioStreamWAV:
	var n: int = int(0.12 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var atk_n: int = maxi(1, int(0.002 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var sweep_n: int = int(0.075 * SAMPLE_RATE)
	var freq: float = 152.0
	var dfreq: float = (68.0 - 152.0) / float(maxi(1, sweep_n))
	var phase: float = 0.0
	var p_hum: float = 0.0
	var dp_hum: float = tau_inv * 330.0
	var env_thud: float = 0.78
	var d_thud: float = exp(-32.0 * inv_sr)
	var env_tap: float = 0.26
	var d_tap: float = exp(-120.0 * inv_sr)
	var lp_n: float = 0.0
	var s_seed: int = 551109
	for i: int in range(n):
		if i < sweep_n:
			freq += dfreq
		phase += tau_inv * freq
		p_hum += dp_hum
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var white: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_n += (white - lp_n) * 0.24
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = (sin(phase) * env_thud + sin(p_hum) * env_thud * 0.14 + lp_n * env_tap) * atk
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env_thud *= d_thud
		env_tap *= d_tap
	return _make_wav_from_pcm(bytes)


static func _synth_combo_glint() -> AudioStreamWAV:
	var n: int = int(0.12 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var atk_n: int = maxi(1, int(0.002 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var p1: float = 0.0
	var dp1: float = tau_inv * 440.0
	var e1: float = 0.65
	var d1: float = exp(-28.0 * inv_sr)
	var e2: float = 0.24
	var d2: float = exp(-48.0 * inv_sr)
	for i: int in range(n):
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = (sin(p1) * e1 + sin(p1 * 2.0) * e2) * atk
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		e1 *= d1
		e2 *= d2
	return _make_wav_from_pcm(bytes)


static func _synth_core_break() -> AudioStreamWAV:
	var n: int = int(0.54 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var atk_n: int = maxi(1, int(0.0018 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var sub_n: int = int(0.30 * SAMPLE_RATE)
	var f_sub: float = 136.0
	var df_sub: float = (52.0 - 136.0) / float(maxi(1, sub_n))
	var p_sub: float = 0.0
	var env_sub: float = 0.58
	var d_sub: float = exp(-6.0 * inv_sr)
	var d_note: float = exp(-7.0 * inv_sr)
	var s1: int = int(0.020 * SAMPLE_RATE)
	var s2: int = int(0.042 * SAMPLE_RATE)
	var s3: int = int(0.064 * SAMPLE_RATE)
	var s4: int = int(0.088 * SAMPLE_RATE)
	var dp0: float = tau_inv * 523.25
	var dp1: float = tau_inv * 659.25
	var dp2: float = tau_inv * 783.99
	var dp3: float = tau_inv * 987.77
	var dp4: float = tau_inv * 1174.66
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var e0: float = 0.24
	var e1: float = 0.22
	var e2: float = 0.21
	var e3: float = 0.19
	var e4: float = 0.17
	for i: int in range(n):
		if i < sub_n:
			f_sub += df_sub
		p_sub += tau_inv * f_sub
		var acc: float = sin(p_sub) * env_sub
		env_sub *= d_sub
		acc += (sin(p0) + 0.22 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_note
		if i >= s1:
			acc += (sin(p1) + 0.22 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_note
		if i >= s2:
			acc += (sin(p2) + 0.22 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_note
		if i >= s3:
			acc += (sin(p3) + 0.20 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_note
		if i >= s4:
			acc += (sin(p4) + 0.18 * sin(p4 * 2.0)) * e4
			p4 += dp4
			e4 *= d_note
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = tanh(acc * atk * 1.12)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


static func _synth_wall_tick() -> AudioStreamWAV:
	var n: int = int(0.065 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var atk_n: int = maxi(1, int(0.001 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var sweep_n: int = int(0.040 * SAMPLE_RATE)
	var freq: float = 540.0
	var dfreq: float = (275.0 - 540.0) / float(maxi(1, sweep_n))
	var phase: float = 0.0
	var env: float = 0.62
	var d_env: float = exp(-56.0 * inv_sr)
	for i: int in range(n):
		if i < sweep_n:
			freq += dfreq
		phase += tau_inv * freq
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = (sin(phase) + 0.18 * sin(phase * 2.0)) * env * atk
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env *= d_env
	return _make_wav_from_pcm(bytes)


static func _synth_tti_cue() -> AudioStreamWAV:
	var n: int = int(0.14 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_n: float = 1.0 / float(maxi(1, n))
	var lp1: float = 0.0
	var lp2: float = 0.0
	var hp_ref: float = 0.0
	var s_seed: int = 661123
	for i: int in range(n):
		var u: float = float(i) * inv_n
		var bell: float = sin(PI * u)
		var env: float = bell * bell * 0.76
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var white: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut: float = 0.06 + 0.22 * bell
		lp1 += (white - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		hp_ref += (lp2 - hp_ref) * 0.025
		var s: float = (lp2 - hp_ref) * env
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


static func _synth_tti_tick() -> AudioStreamWAV:
	var n: int = int(0.045 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 920.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 1890.0
	var e1: float = 0.52
	var d1: float = exp(-105.0 * inv_sr)
	var e2: float = 0.26
	var d2: float = exp(-165.0 * inv_sr)
	for i: int in range(n):
		var s: float = sin(p1) * e1 + sin(p2) * e2
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		e1 *= d1
		e2 *= d2
	return _make_wav_from_pcm(bytes)


static func _synth_ball_missed() -> AudioStreamWAV:
	var n: int = int(0.38 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var atk_n: int = maxi(1, int(0.004 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var freq: float = 220.0
	var dfreq: float = (84.0 - 220.0) / float(maxi(1, n))
	var phase: float = 0.0
	var env: float = 0.58
	var d_env: float = exp(-5.0 * inv_sr)
	for i: int in range(n):
		phase += tau_inv * freq
		freq += dfreq
		var warm: float = sin(phase) * 0.78 + sin(phase * 2.0) * 0.16 + sin(phase * 0.5) * 0.24
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = tanh(warm * env * atk)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env *= d_env
	return _make_wav_from_pcm(bytes)


static func _synth_stage_clear() -> AudioStreamWAV:
	var n: int = int(0.78 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var d_note: float = exp(-5.0 * inv_sr)
	var d_bass: float = exp(-3.4 * inv_sr)
	var p_bass: float = 0.0
	var dp_bass: float = tau_inv * 130.81
	var e_bass: float = 0.28
	var s1: int = int(0.070 * SAMPLE_RATE)
	var s2: int = int(0.140 * SAMPLE_RATE)
	var s3: int = int(0.210 * SAMPLE_RATE)
	var s4: int = int(0.280 * SAMPLE_RATE)
	var dp0: float = tau_inv * 523.25
	var dp1: float = tau_inv * 659.25
	var dp2: float = tau_inv * 783.99
	var dp3: float = tau_inv * 1046.50
	var dp4: float = tau_inv * 1318.51
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var e0: float = 0.26
	var e1: float = 0.26
	var e2: float = 0.26
	var e3: float = 0.28
	var e4: float = 0.24
	for i: int in range(n):
		var acc: float = sin(p_bass) * e_bass
		p_bass += dp_bass
		e_bass *= d_bass
		acc += (sin(p0) + 0.24 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_note
		if i >= s1:
			acc += (sin(p1) + 0.24 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_note
		if i >= s2:
			acc += (sin(p2) + 0.24 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_note
		if i >= s3:
			acc += (sin(p3) + 0.24 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_note
		if i >= s4:
			acc += (sin(p4) + 0.20 * sin(p4 * 2.0)) * e4
			p4 += dp4
			e4 *= d_note
		var s: float = tanh(acc * 1.08)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# --- MATERIAL-SPECIFIC DESTRUCTION PALETTE ---

# 1. DIRT / TURF: soft muffled thump + warm damp loam crumbles
static func _synth_dirt_hit() -> AudioStreamWAV:
	var n: int = int(0.09 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var f: float = 122.0
	var df: float = (52.0 - 122.0) / float(maxi(1, n))
	var p: float = 0.0
	var env_t: float = 0.72
	var d_t: float = exp(-38.0 * inv_sr)
	var env_n: float = 0.44
	var d_n: float = exp(-52.0 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 71001
	for i: int in range(n):
		p += tau_inv * f
		f += df
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp1 += (w - lp1) * 0.08
		lp2 += (lp1 - lp2) * 0.08
		var s: float = tanh((sin(p) * env_t + lp2 * 2.4 * env_n) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env_t *= d_t
		env_n *= d_n
	return _make_wav_from_pcm(bytes)


static func _synth_dirt_break(seed_offset: int) -> AudioStreamWAV:
	var n: int = int(0.16 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var sweep_n: int = int(0.075 * SAMPLE_RATE)
	var f: float = 128.0 + float(seed_offset % 15)
	var df: float = (46.0 - f) / float(maxi(1, sweep_n))
	var p: float = 0.0
	var env_t: float = 0.76
	var d_t: float = exp(-30.0 * inv_sr)
	var env_n: float = 0.75
	var d_n: float = exp(-28.0 * inv_sr)
	var puff1: int = int(0.018 * SAMPLE_RATE)
	var puff2: int = int(0.044 * SAMPLE_RATE)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 73001 + seed_offset * 997
	for i: int in range(n):
		if i < sweep_n:
			f += df
		p += tau_inv * f
		if i == puff1 or i == puff2:
			env_n = minf(0.85, env_n + 0.36)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp1 += (w - lp1) * 0.095
		lp2 += (lp1 - lp2) * 0.095
		var s: float = tanh((sin(p) * env_t + lp2 * 2.8 * env_n) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env_t *= d_t
		env_n *= d_n
	return _make_wav_from_pcm(bytes)


static func _synth_debris_dirt() -> AudioStreamWAV:
	var n: int = int(0.065 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var env: float = 0.90
	var d_env: float = exp(-58.0 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 79103
	for i: int in range(n):
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp1 += (w - lp1) * 0.11
		lp2 += (lp1 - lp2) * 0.11
		var s: float = tanh(lp2 * 3.0 * env)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env *= d_env
	return _make_wav_from_pcm(bytes)


# 2. STONE / MASONRY: heavy dry concrete crack + gravel chip scatter
static func _synth_stone_hit() -> AudioStreamWAV:
	var n: int = int(0.10 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 235.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 515.0
	var e_body: float = 0.56
	var d_body: float = exp(-48.0 * inv_sr)
	var e_crack: float = 0.78
	var d_crack: float = exp(-145.0 * inv_sr)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	var s_seed: int = 81013
	for i: int in range(n):
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_hi += (w - lp_hi) * 0.52
		lp_lo += (lp_hi - lp_lo) * 0.14
		var crack: float = (lp_hi - lp_lo) * e_crack
		var body: float = (sin(p1) * 0.7 + sin(p2) * 0.3) * e_body
		var s: float = tanh((body + crack * 1.45) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		e_body *= d_body
		e_crack *= d_crack
	return _make_wav_from_pcm(bytes)


static func _synth_stone_break(seed_offset: int) -> AudioStreamWAV:
	var n: int = int(0.19 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var sweep_n: int = int(0.055 * SAMPLE_RATE)
	var f_body: float = 215.0 + float(seed_offset % 25)
	var df_body: float = (112.0 - f_body) / float(maxi(1, sweep_n))
	var p_body: float = 0.0
	var p_mid: float = 0.0
	var dp_mid: float = tau_inv * (470.0 + float(seed_offset % 40))
	var e_body: float = 0.68
	var d_body: float = exp(-32.0 * inv_sr)
	var e_crack: float = 0.92
	var d_crack: float = exp(-140.0 * inv_sr)
	var e_gravel: float = 0.54
	var d_gravel: float = exp(-34.0 * inv_sr)
	var chip1: int = int(0.015 * SAMPLE_RATE)
	var chip2: int = int(0.036 * SAMPLE_RATE)
	var chip3: int = int(0.064 * SAMPLE_RATE)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	var s_seed: int = 84017 + seed_offset * 1301
	for i: int in range(n):
		if i < sweep_n:
			f_body += df_body
		p_body += tau_inv * f_body
		p_mid += dp_mid
		if i == chip1 or i == chip2 or i == chip3:
			e_gravel = minf(0.85, e_gravel + 0.34)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_hi += (w - lp_hi) * 0.58
		lp_lo += (lp_hi - lp_lo) * 0.16
		var bp: float = lp_hi - lp_lo
		var body: float = (sin(p_body) * 0.72 + sin(p_mid) * 0.28) * e_body
		var s: float = tanh((body + bp * (e_crack * 1.45 + e_gravel * 0.95)) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_body *= d_body
		e_crack *= d_crack
		e_gravel *= d_gravel
	return _make_wav_from_pcm(bytes)


static func _synth_debris_stone(seed_offset: int, pitch_mul: float) -> AudioStreamWAV:
	var n: int = int(0.075 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p: float = 0.0
	var dp: float = tau_inv * 780.0 * pitch_mul
	var e_t: float = 0.42
	var d_t: float = exp(-120.0 * inv_sr)
	var e_n: float = 0.88
	var d_n: float = exp(-95.0 * inv_sr)
	var bounce2: int = int(0.024 * SAMPLE_RATE)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	var s_seed: int = 88019 + seed_offset * 733
	for i: int in range(n):
		if i == bounce2:
			e_n = minf(0.65, e_n + 0.32)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_hi += (w - lp_hi) * 0.56
		lp_lo += (lp_hi - lp_lo) * 0.18
		var s: float = tanh((sin(p) * e_t + (lp_hi - lp_lo) * e_n * 1.6) * 1.12)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p += dp
		e_t *= d_t
		e_n *= d_n
	return _make_wav_from_pcm(bytes)


# 3. WOOD / TIMBER: hollow resonant knock -> dry fibrous triple splinter snap
static func _synth_wood_hit() -> AudioStreamWAV:
	var n: int = int(0.11 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 295.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 632.0
	var p3: float = 0.0
	var dp3: float = tau_inv * 1205.0
	var e1: float = 0.62
	var d1: float = exp(-36.0 * inv_sr)
	var e2: float = 0.34
	var d2: float = exp(-62.0 * inv_sr)
	var e3: float = 0.20
	var d3: float = exp(-115.0 * inv_sr)
	for i: int in range(n):
		var s: float = tanh((sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		e1 *= d1
		e2 *= d2
		e3 *= d3
	return _make_wav_from_pcm(bytes)


static func _synth_wood_break(seed_offset: int) -> AudioStreamWAV:
	var n: int = int(0.20 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var f0: float = 285.0 + float(seed_offset % 30)
	var p1: float = 0.0
	var dp1: float = tau_inv * f0
	var p2: float = 0.0
	var dp2: float = tau_inv * (f0 * 2.14)
	var p3: float = 0.0
	var dp3: float = tau_inv * (f0 * 4.07)
	var e1: float = 0.56
	var d1: float = exp(-34.0 * inv_sr)
	var e2: float = 0.34
	var d2: float = exp(-58.0 * inv_sr)
	var e3: float = 0.24
	var d3: float = exp(-105.0 * inv_sr)
	var snap2: int = int(0.010 * SAMPLE_RATE)
	var snap3: int = int(0.023 * SAMPLE_RATE)
	var e_snap: float = 0.90
	var d_snap: float = exp(-185.0 * inv_sr)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	var s_seed: int = 92017 + seed_offset * 857
	for i: int in range(n):
		if i == snap2:
			e_snap = 0.78
		elif i == snap3:
			e_snap = 0.62
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_hi += (w - lp_hi) * 0.54
		lp_lo += (lp_hi - lp_lo) * 0.22
		var hollow: float = sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3
		var splinter: float = (lp_hi - lp_lo) * e_snap * 1.95
		var s: float = tanh((hollow + splinter) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		e1 *= d1
		e2 *= d2
		e3 *= d3
		e_snap *= d_snap
	return _make_wav_from_pcm(bytes)


static func _synth_debris_wood(seed_offset: int, pitch_mul: float) -> AudioStreamWAV:
	var n: int = int(0.08 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 440.0 * pitch_mul
	var p2: float = 0.0
	var dp2: float = tau_inv * 945.0 * pitch_mul
	var e1: float = 0.64
	var d1: float = exp(-75.0 * inv_sr)
	var e2: float = 0.34
	var d2: float = exp(-120.0 * inv_sr)
	var clack2: int = int(0.026 * SAMPLE_RATE) + (seed_offset % 120)
	for i: int in range(n):
		if i == clack2:
			e1 = minf(0.50, e1 + 0.30)
			e2 = minf(0.28, e2 + 0.18)
		var s: float = tanh((sin(p1) * e1 + sin(p2) * e2) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		e1 *= d1
		e2 *= d2
	return _make_wav_from_pcm(bytes)


# 4. METAL / REBAR: 5 inharmonic steel bar modes + sheared girder twang
static func _synth_metal_hit() -> AudioStreamWAV:
	var n: int = int(0.22 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var atk_n: int = maxi(1, int(0.0009 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var p1: float = 0.0
	var dp1: float = tau_inv * 510.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 1152.0
	var p3: float = 0.0
	var dp3: float = tau_inv * 1890.0
	var p4: float = 0.0
	var dp4: float = tau_inv * 2940.0
	var p5: float = 0.0
	var dp5: float = tau_inv * 4380.0
	var pt: float = 0.0
	var dpt: float = tau_inv * 175.0
	var e1: float = 0.42
	var d1: float = exp(-15.0 * inv_sr)
	var e2: float = 0.30
	var d2: float = exp(-20.0 * inv_sr)
	var e3: float = 0.20
	var d3: float = exp(-28.0 * inv_sr)
	var e4: float = 0.13
	var d4: float = exp(-42.0 * inv_sr)
	var e5: float = 0.08
	var d5: float = exp(-68.0 * inv_sr)
	var et: float = 0.34
	var dt_env: float = exp(-72.0 * inv_sr)
	for i: int in range(n):
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var bell: float = sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3 + sin(p4) * e4 + sin(p5) * e5
		var s: float = tanh((bell + sin(pt) * et) * atk * 1.10)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		p4 += dp4
		p5 += dp5
		pt += dpt
		e1 *= d1
		e2 *= d2
		e3 *= d3
		e4 *= d4
		e5 *= d5
		et *= dt_env
	return _make_wav_from_pcm(bytes)


static func _synth_metal_break() -> AudioStreamWAV:
	var n: int = int(0.28 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 465.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 1058.0
	var p3: float = 0.0
	var dp3: float = tau_inv * 1790.0
	var p4: float = 0.0
	var dp4: float = tau_inv * 2820.0
	var p_beat: float = 0.0
	var dp_beat: float = tau_inv * 35.0
	var pt: float = 0.0
	var dpt: float = tau_inv * 142.0
	var e1: float = 0.44
	var d1: float = exp(-12.0 * inv_sr)
	var e2: float = 0.34
	var d2: float = exp(-16.0 * inv_sr)
	var e3: float = 0.24
	var d3: float = exp(-24.0 * inv_sr)
	var e4: float = 0.16
	var d4: float = exp(-36.0 * inv_sr)
	var et: float = 0.48
	var dt_env: float = exp(-48.0 * inv_sr)
	var e_shear: float = 0.65
	var d_shear: float = exp(-95.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 99011
	for i: int in range(n):
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.62
		var mod: float = 0.78 + 0.22 * sin(p_beat)
		var clang: float = (sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3 + sin(p4) * e4) * mod
		var s: float = tanh((clang + sin(pt) * et + lp * e_shear) * 1.14)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		p4 += dp4
		p_beat += dp_beat
		pt += dpt
		e1 *= d1
		e2 *= d2
		e3 *= d3
		e4 *= d4
		et *= dt_env
		e_shear *= d_shear
	return _make_wav_from_pcm(bytes)


static func _synth_debris_metal() -> AudioStreamWAV:
	var n: int = int(0.11 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 980.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 2260.0
	var p3: float = 0.0
	var dp3: float = tau_inv * 3710.0
	var e1: float = 0.42
	var d1: float = exp(-36.0 * inv_sr)
	var e2: float = 0.28
	var d2: float = exp(-48.0 * inv_sr)
	var e3: float = 0.16
	var d3: float = exp(-72.0 * inv_sr)
	for i: int in range(n):
		var s: float = tanh((sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3) * 1.10)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		e1 *= d1
		e2 *= d2
		e3 *= d3
	return _make_wav_from_pcm(bytes)


# 5. GLASS / CRYSTAL: delicate high crystalline ping -> sparkling cascade shatter
static func _synth_glass_hit() -> AudioStreamWAV:
	var n: int = int(0.09 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 2650.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 4120.0
	var p3: float = 0.0
	var dp3: float = tau_inv * 6480.0
	var e1: float = 0.42
	var d1: float = exp(-45.0 * inv_sr)
	var e2: float = 0.28
	var d2: float = exp(-68.0 * inv_sr)
	var e3: float = 0.18
	var d3: float = exp(-110.0 * inv_sr)
	for i: int in range(n):
		var s: float = tanh((sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3) * 1.08)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		e1 *= d1
		e2 *= d2
		e3 *= d3
	return _make_wav_from_pcm(bytes)


static func _synth_glass_break(seed_offset: int) -> AudioStreamWAV:
	var n: int = int(0.26 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var base_mul: float = 1.0 + float(seed_offset % 13) * 0.012
	var p1: float = 0.0
	var dp1: float = tau_inv * 2420.0 * base_mul
	var p2: float = 0.0
	var dp2: float = tau_inv * 3790.0 * base_mul
	var p3: float = 0.0
	var dp3: float = tau_inv * 5180.0 * base_mul
	var p4: float = 0.0
	var dp4: float = tau_inv * 6920.0 * base_mul
	var p5: float = 0.0
	var dp5: float = tau_inv * 8940.0 * base_mul
	var e1: float = 0.34
	var e2: float = 0.30
	var e3: float = 0.26
	var e4: float = 0.22
	var e5: float = 0.16
	var d_hi: float = exp(-28.0 * inv_sr)
	var e_snap: float = 0.84
	var d_snap: float = exp(-130.0 * inv_sr)
	var lp_ref: float = 0.0
	var s_seed: int = 105013 + seed_offset * 641
	var tinkle_step: int = int(0.016 * SAMPLE_RATE)
	var next_tinkle: int = tinkle_step
	for i: int in range(n):
		if i == next_tinkle and i < int(0.14 * SAMPLE_RATE):
			# Re-excite staggered crystal shards for realistic glass cascade
			e2 = minf(0.32, e2 + 0.14)
			e4 = minf(0.28, e4 + 0.15)
			e5 = minf(0.22, e5 + 0.12)
			next_tinkle += int(0.013 * SAMPLE_RATE) + ((s_seed >> 16) % 240)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_ref += (w - lp_ref) * 0.42
		var hp_snap: float = (w - lp_ref) * e_snap
		var chime: float = sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3 + sin(p4) * e4 + sin(p5) * e5
		var s: float = tanh((chime + hp_snap * 0.85) * 1.12)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		p4 += dp4
		p5 += dp5
		e1 *= d_hi
		e2 *= d_hi
		e3 *= d_hi
		e4 *= d_hi
		e5 *= d_hi
		e_snap *= d_snap
	return _make_wav_from_pcm(bytes)


static func _synth_debris_glass(seed_offset: int, pitch_mul: float) -> AudioStreamWAV:
	var n: int = int(0.085 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 3920.0 * pitch_mul
	var p2: float = 0.0
	var dp2: float = tau_inv * 6310.0 * pitch_mul
	var e1: float = 0.36
	var d1: float = exp(-52.0 * inv_sr)
	var e2: float = 0.24
	var d2: float = exp(-68.0 * inv_sr)
	var ping2: int = int(0.022 * SAMPLE_RATE) + (seed_offset % 180)
	for i: int in range(n):
		if i == ping2:
			e1 = minf(0.32, e1 + 0.18)
			e2 = minf(0.22, e2 + 0.14)
		var s: float = tanh((sin(p1) * e1 + sin(p2) * e2) * 1.08)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		e1 *= d1
		e2 *= d2
	return _make_wav_from_pcm(bytes)


# --- EXPLOSIVE & STRUCTURAL COLLAPSE ---

static func _synth_exp_crack() -> AudioStreamWAV:
	var n: int = int(0.16 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var atk_n: int = maxi(1, int(0.0007 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var e_crack: float = 1.15
	var d_crack: float = exp(-48.0 * inv_sr)
	var e_snap: float = 0.95
	var d_snap: float = exp(-180.0 * inv_sr)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	var s_seed: int = 112233
	for i: int in range(n):
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_hi += (w - lp_hi) * 0.62
		lp_lo += (lp_hi - lp_lo) * 0.12
		var bp: float = lp_hi - lp_lo
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = tanh((bp * e_crack + w * e_snap * 0.55) * atk * 1.35)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_crack *= d_crack
		e_snap *= d_snap
	return _make_wav_from_pcm(bytes)


static func _synth_exp_sub_tail() -> AudioStreamWAV:
	var n: int = int(0.68 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var atk_n: int = maxi(1, int(0.002 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var sub_n: int = int(0.42 * SAMPLE_RATE)
	var f_sub: float = 118.0
	var df_sub: float = (24.0 - 118.0) / float(maxi(1, sub_n))
	var p_sub: float = 0.0
	var e_sub: float = 0.96
	var d_sub: float = exp(-4.8 * inv_sr)
	var e_roar: float = 1.10
	var d_roar: float = exp(-4.2 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 123457
	for i: int in range(n):
		if i < sub_n:
			f_sub += df_sub
		p_sub += tau_inv * f_sub
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		# Sweeping low-pass cutoff (280 -> 90 Hz feel) for authentic blast pressure wave
		var cut: float = lerpf(0.16, 0.045, u)
		lp1 += (w - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		var sub: float = (sin(p_sub) + 0.22 * sin(p_sub * 2.0)) * e_sub
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = tanh((sub + lp2 * 2.6 * e_roar) * atk * 1.38)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
		e_roar *= d_roar
	return _make_wav_from_pcm(bytes)


static func _synth_collapse_rumble() -> AudioStreamWAV:
	var n: int = int(0.85 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var p_groan: float = 0.0
	var dp_groan: float = tau_inv * 56.0
	var p_mod: float = 0.0
	var dp_mod: float = tau_inv * 6.5
	var lp1: float = 0.0
	var lp2: float = 0.0
	var lp_mid: float = 0.0
	var s_seed: int = 135791
	for i: int in range(n):
		var u: float = float(i) * inv_n
		# Smooth rise over first 10%, sustained structural weight, long natural rolloff
		var env: float = minf(1.0, u * 10.0) * exp(-2.9 * u)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp1 += (w - lp1) * 0.075
		lp2 += (lp1 - lp2) * 0.075
		lp_mid += (w - lp_mid) * 0.24
		var wobble: float = 0.78 + 0.22 * sin(p_mod)
		var bed: float = lp2 * 3.1 * wobble + (lp_mid - lp1) * 0.45 + sin(p_groan) * 0.22
		var s: float = tanh(bed * env * 1.25)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_groan += dp_groan
		p_mod += dp_mod
	return _make_wav_from_pcm(bytes)


# --- ELEMENTAL & TACTICAL VOICES ---

static func _synth_elem_fire_whoosh() -> AudioStreamWAV:
	var n: int = int(0.34 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_n: float = 1.0 / float(maxi(1, n))
	var lp1: float = 0.0
	var lp2: float = 0.0
	var hp: float = 0.0
	var s_seed: int = 148019
	for i: int in range(n):
		var u: float = float(i) * inv_n
		var env: float = sin(PI * pow(u, 0.65)) * exp(-1.8 * u)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut: float = 0.07 + 0.28 * sin(PI * u)
		lp1 += (w - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		hp += (lp2 - hp) * 0.03
		# Occasional hot flame crackle pops inside the whoosh
		var crack: float = w * 0.45 if ((s_seed & 511) == 0) else 0.0
		var s: float = tanh(((lp2 - hp) * 2.1 + crack) * env * 1.25)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


static func _synth_elem_fire_crackle() -> AudioStreamWAV:
	var n: int = int(0.07 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var env: float = 0.95
	var d_env: float = exp(-140.0 * inv_sr)
	var lp: float = 0.0
	var pop2: int = int(0.022 * SAMPLE_RATE)
	var s_seed: int = 152213
	for i: int in range(n):
		if i == pop2:
			env = 0.65
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.35
		var s: float = tanh((w - lp) * env * 1.35)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env *= d_env
	return _make_wav_from_pcm(bytes)


static func _synth_elem_frost_freeze() -> AudioStreamWAV:
	var n: int = int(0.24 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f: float = 1650.0
	var df: float = (5800.0 - 1650.0) * inv_n
	var p1: float = 0.0
	var p2: float = 0.0
	var e_tick: float = 0.65
	var d_tick: float = exp(-150.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 163309
	var tick_step: int = int(0.026 * SAMPLE_RATE)
	var next_tick: int = tick_step
	for i: int in range(n):
		var u: float = float(i) * inv_n
		if i == next_tick:
			e_tick = 0.55
			next_tick += int(0.020 * SAMPLE_RATE)
		f += df
		p1 += tau_inv * f
		p2 += tau_inv * (f * 1.51)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.40
		var env: float = sin(PI * pow(u, 0.72))
		var ice_tone: float = (sin(p1) * 0.32 + sin(p2) * 0.20) * env
		var creak: float = (w - lp) * e_tick * 0.72
		var s: float = tanh((ice_tone + creak) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_tick *= d_tick
	return _make_wav_from_pcm(bytes)


static func _synth_elem_frost_shatter() -> AudioStreamWAV:
	var n: int = int(0.26 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 2180.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 4680.0
	var p3: float = 0.0
	var dp3: float = tau_inv * 7420.0
	var e_tone: float = 0.42
	var d_tone: float = exp(-24.0 * inv_sr)
	var e_crunch: float = 1.05
	var d_crunch: float = exp(-42.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 171103
	var c1: int = int(0.014 * SAMPLE_RATE)
	var c2: int = int(0.038 * SAMPLE_RATE)
	for i: int in range(n):
		if i == c1 or i == c2:
			e_crunch = minf(1.0, e_crunch + 0.42)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.28
		var hp: float = w - lp
		var chime: float = (sin(p1) * 0.45 + sin(p2) * 0.35 + sin(p3) * 0.20) * e_tone
		var s: float = tanh((chime + hp * e_crunch * 0.95) * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		e_tone *= d_tone
		e_crunch *= d_crunch
	return _make_wav_from_pcm(bytes)


static func _synth_elem_lightning_zap() -> AudioStreamWAV:
	var n: int = int(0.26 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p_hum: float = 0.0
	var dp_hum: float = tau_inv * 120.0
	var p_fm: float = 0.0
	var dp_fm: float = tau_inv * 680.0
	var e_whip: float = 1.20
	var d_whip: float = exp(-120.0 * inv_sr)
	var e_buzz: float = 0.65
	var d_buzz: float = exp(-18.0 * inv_sr)
	var e_fizz: float = 0.72
	var d_fizz: float = exp(-24.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 182291
	for i: int in range(n):
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.32
		var hp_fizz: float = w - lp
		var buzz: float = sin(p_hum + sin(p_fm) * 2.4) * e_buzz
		var whip: float = w * e_whip
		var s: float = tanh((whip + buzz + hp_fizz * e_fizz) * 1.25)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_hum += dp_hum
		p_fm += dp_fm
		e_whip *= d_whip
		e_buzz *= d_buzz
		e_fizz *= d_fizz
	return _make_wav_from_pcm(bytes)


static func _synth_elem_lightning_tick() -> AudioStreamWAV:
	var n: int = int(0.055 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p: float = 0.0
	var dp: float = tau_inv * 1850.0
	var e: float = 0.95
	var d_e: float = exp(-130.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 191101
	for i: int in range(n):
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.35
		var s: float = tanh(((w - lp) * 0.85 + sin(p) * 0.45) * e * 1.25)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p += dp
		e *= d_e
	return _make_wav_from_pcm(bytes)


static func _synth_turret_fire() -> AudioStreamWAV:
	var n: int = int(0.22 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var sweep_n: int = int(0.14 * SAMPLE_RATE)
	var f: float = 195.0
	var df: float = (58.0 - 195.0) / float(maxi(1, sweep_n))
	var p: float = 0.0
	var e_thump: float = 0.85
	var d_thump: float = exp(-18.0 * inv_sr)
	var e_hiss: float = 0.56
	var d_hiss: float = exp(-22.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 201119
	for i: int in range(n):
		if i < sweep_n:
			f += df
		p += tau_inv * f
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.32
		var s: float = tanh((sin(p) * e_thump + lp * e_hiss) * 1.22)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_thump *= d_thump
		e_hiss *= d_hiss
	return _make_wav_from_pcm(bytes)


static func _synth_shield_deflect() -> AudioStreamWAV:
	var n: int = int(0.20 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var f1: float = 420.0
	var df1: float = (780.0 - 420.0) / float(maxi(1, n))
	var p1: float = 0.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 1240.0
	var env: float = 0.72
	var d_env: float = exp(-20.0 * inv_sr)
	for i: int in range(n):
		f1 += df1
		p1 += tau_inv * f1
		p2 += dp2
		var s: float = tanh((sin(p1) * 0.65 + sin(p2) * 0.35 + sin(p1 * 0.5) * 0.25) * env * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env *= d_env
	return _make_wav_from_pcm(bytes)


static func _synth_vault_unlock() -> AudioStreamWAV:
	var n: int = int(0.42 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var bolt_n: int = int(0.095 * SAMPLE_RATE)
	var p_bolt: float = 0.0
	var dp_bolt: float = tau_inv * 165.0
	var e_bolt: float = 0.75
	var d_bolt: float = exp(-36.0 * inv_sr)
	var p1: float = 0.0
	var dp1: float = tau_inv * 523.25
	var p2: float = 0.0
	var dp2: float = tau_inv * 783.99
	var p3: float = 0.0
	var dp3: float = tau_inv * 1046.50
	var e_chime: float = 0.54
	var d_chime: float = exp(-7.5 * inv_sr)
	for i: int in range(n):
		var acc: float = sin(p_bolt) * e_bolt
		p_bolt += dp_bolt
		e_bolt *= d_bolt
		if i >= bolt_n:
			acc += (sin(p1) * 0.42 + sin(p2) * 0.34 + sin(p3) * 0.24) * e_chime
			p1 += dp1
			p2 += dp2
			p3 += dp3
			e_chime *= d_chime
		var s: float = tanh(acc * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


static func _synth_prism_split() -> AudioStreamWAV:
	var n: int = int(0.28 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var s1: int = int(0.028 * SAMPLE_RATE)
	var s2: int = int(0.056 * SAMPLE_RATE)
	var p0: float = 0.0
	var dp0: float = tau_inv * 1046.50
	var p1: float = 0.0
	var dp1: float = tau_inv * 1318.51
	var p2: float = 0.0
	var dp2: float = tau_inv * 1567.98
	var e0: float = 0.36
	var e1: float = 0.34
	var e2: float = 0.32
	var d_n: float = exp(-14.0 * inv_sr)
	for i: int in range(n):
		var acc: float = (sin(p0) + 0.25 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_n
		if i >= s1:
			acc += (sin(p1) + 0.25 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_n
		if i >= s2:
			acc += (sin(p2) + 0.25 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_n
		var s: float = tanh(acc * 1.12)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


static func _synth_bumper_boing() -> AudioStreamWAV:
	var n: int = int(0.22 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var f: float = 185.0
	var df: float = (520.0 - 185.0) / float(maxi(1, int(0.11 * SAMPLE_RATE)))
	var p: float = 0.0
	var env: float = 0.78
	var d_env: float = exp(-16.0 * inv_sr)
	var rise_n: int = int(0.11 * SAMPLE_RATE)
	for i: int in range(n):
		if i < rise_n:
			f += df
		p += tau_inv * f
		var s: float = tanh((sin(p) * 0.78 + sin(p * 2.0) * 0.22) * env * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		env *= d_env
	return _make_wav_from_pcm(bytes)


# --- INCREMENTAL DEMOLITION VOICES ---

# Crisp metallic register ka-ching / bright dual-coin chime
static func _synth_shop_buy() -> AudioStreamWAV:
	var n: int = int(0.26 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var s2: int = int(0.052 * SAMPLE_RATE)
	var p1: float = 0.0
	var dp1: float = tau_inv * 1318.51 # E6
	var p2: float = 0.0
	var dp2: float = tau_inv * 1975.53 # B6
	var p_clk: float = 0.0
	var dp_clk: float = tau_inv * 2400.0
	var e1: float = 0.42
	var e2: float = 0.48
	var e_clk: float = 0.36
	var d1: float = exp(-22.0 * inv_sr)
	var d2: float = exp(-13.5 * inv_sr)
	var d_clk: float = exp(-180.0 * inv_sr)
	for i: int in range(n):
		var acc: float = (sin(p1) + 0.28 * sin(p1 * 2.0) + 0.14 * sin(p1 * 3.02)) * e1
		acc += sin(p_clk) * e_clk
		p1 += dp1
		p_clk += dp_clk
		e1 *= d1
		e_clk *= d_clk
		if i >= s2:
			acc += (sin(p2) + 0.30 * sin(p2 * 2.0) + 0.16 * sin(p2 * 2.98)) * e2
			p2 += dp2
			e2 *= d2
		var s: float = tanh(acc * 1.10)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Bright shimmering celestial bell arpeggio alerting to a Golden Voxel PiÃ±ata
static func _synth_golden_spawn() -> AudioStreamWAV:
	var n: int = int(0.50 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var d_n: float = exp(-8.5 * inv_sr)
	var s1: int = int(0.055 * SAMPLE_RATE)
	var s2: int = int(0.110 * SAMPLE_RATE)
	var s3: int = int(0.165 * SAMPLE_RATE)
	var dp0: float = tau_inv * 1174.66 # D6
	var dp1: float = tau_inv * 1479.98 # F#6
	var dp2: float = tau_inv * 1760.00 # A6
	var dp3: float = tau_inv * 2349.32 # D7
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var e0: float = 0.30
	var e1: float = 0.30
	var e2: float = 0.32
	var e3: float = 0.36
	for i: int in range(n):
		var acc: float = (sin(p0) + 0.25 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_n
		if i >= s1:
			acc += (sin(p1) + 0.25 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_n
		if i >= s2:
			acc += (sin(p2) + 0.25 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_n
		if i >= s3:
			acc += (sin(p3) + 0.22 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_n
		var s: float = tanh(acc * 1.12)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Euphoric jackpot chord + chest sub-boom for Golden Voxel PiÃ±ata smash
static func _synth_golden_smash() -> AudioStreamWAV:
	var n: int = int(0.62 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var sub_n: int = int(0.32 * SAMPLE_RATE)
	var f_sub: float = 138.0
	var df_sub: float = (38.0 - 138.0) / float(maxi(1, sub_n))
	var p_sub: float = 0.0
	var e_sub: float = 0.80
	var d_sub: float = exp(-5.8 * inv_sr)
	var d_ch: float = exp(-6.2 * inv_sr)
	var s1: int = int(0.025 * SAMPLE_RATE)
	var s2: int = int(0.052 * SAMPLE_RATE)
	var s3: int = int(0.080 * SAMPLE_RATE)
	var s4: int = int(0.112 * SAMPLE_RATE)
	var dp0: float = tau_inv * 587.33  # D5
	var dp1: float = tau_inv * 739.99  # F#5
	var dp2: float = tau_inv * 880.00  # A5
	var dp3: float = tau_inv * 1174.66 # D6
	var dp4: float = tau_inv * 1479.98 # F#6
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var e0: float = 0.25
	var e1: float = 0.24
	var e2: float = 0.24
	var e3: float = 0.24
	var e4: float = 0.22
	var e_snap: float = 0.55
	var d_snap: float = exp(-120.0 * inv_sr)
	var s_seed: int = 211337
	for i: int in range(n):
		if i < sub_n:
			f_sub += df_sub
		p_sub += tau_inv * f_sub
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var acc: float = sin(p_sub) * e_sub + w * e_snap * 0.45
		e_sub *= d_sub
		e_snap *= d_snap
		acc += (sin(p0) + 0.24 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_ch
		if i >= s1:
			acc += (sin(p1) + 0.24 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_ch
		if i >= s2:
			acc += (sin(p2) + 0.24 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_ch
		if i >= s3:
			acc += (sin(p3) + 0.22 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_ch
		if i >= s4:
			acc += (sin(p4) + 0.20 * sin(p4 * 2.0)) * e4
			p4 += dp4
			e4 *= d_ch
		var s: float = tanh(acc * 1.14)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Ascending crystalline prism chime for Mid-Corridor Split Gates
static func _synth_split_gate() -> AudioStreamWAV:
	var n: int = int(0.22 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f1: float = 783.99
	var df1: float = (1567.98 - 783.99) * inv_n
	var p1: float = 0.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 1174.66
	var p3: float = 0.0
	var dp3: float = tau_inv * 2349.32
	var e1: float = 0.44
	var e2: float = 0.30
	var e3: float = 0.22
	var d1: float = exp(-18.0 * inv_sr)
	var d2: float = exp(-16.0 * inv_sr)
	var d3: float = exp(-24.0 * inv_sr)
	for i: int in range(n):
		f1 += df1
		p1 += tau_inv * f1
		p2 += dp2
		p3 += dp3
		var s: float = tanh((sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e1 *= d1
		e2 *= d2
		e3 *= d3
	return _make_wav_from_pcm(bytes)


# Massive sci-fi bass drop + harmonic beam roar for Orbital Wrecking Beam
static func _synth_orbital_beam() -> AudioStreamWAV:
	var n: int = int(0.84 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var drop_n: int = int(0.45 * SAMPLE_RATE)
	var f_sub: float = 148.0
	var df_sub: float = (24.0 - 148.0) / float(maxi(1, drop_n))
	var p_sub: float = 0.0
	var p_beam: float = 0.0
	var dp_beam: float = tau_inv * 196.0
	var p_mod: float = 0.0
	var dp_mod: float = tau_inv * 588.0
	var e_sub: float = 0.92
	var d_sub: float = exp(-3.4 * inv_sr)
	var e_beam: float = 0.56
	var d_beam: float = exp(-4.0 * inv_sr)
	var e_roar: float = 0.85
	var d_roar: float = exp(-3.8 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 234567
	for i: int in range(n):
		if i < drop_n:
			f_sub += df_sub
		p_sub += tau_inv * f_sub
		p_beam += dp_beam
		p_mod += dp_mod
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut: float = lerpf(0.28, 0.055, u)
		lp1 += (w - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		var beam: float = sin(p_beam + sin(p_mod) * 1.8) * e_beam
		var sub: float = (sin(p_sub) + 0.25 * sin(p_sub * 2.0)) * e_sub
		var s: float = tanh((sub + beam + lp2 * 2.2 * e_roar) * 1.32)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
		e_beam *= d_beam
		e_roar *= d_roar
	return _make_wav_from_pcm(bytes)


# Epic reverberant celestial synth swell for Ascension prestige reset
static func _synth_ascension() -> AudioStreamWAV:
	var n: int = int(1.05 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var p_b1: float = 0.0
	var dp_b1: float = tau_inv * 65.41   # C2
	var p_b2: float = 0.0
	var dp_b2: float = tau_inv * 130.81  # C3
	var p1: float = 0.0
	var dp1: float = tau_inv * 523.25    # C5
	var p2: float = 0.0
	var dp2: float = tau_inv * 783.99    # G5
	var p3: float = 0.0
	var dp3: float = tau_inv * 987.77    # B5
	var p4: float = 0.0
	var dp4: float = tau_inv * 1174.66   # D6
	var p5: float = 0.0
	var dp5: float = tau_inv * 1567.98   # G6
	var s2: int = int(0.10 * SAMPLE_RATE)
	var s3: int = int(0.20 * SAMPLE_RATE)
	var s4: int = int(0.30 * SAMPLE_RATE)
	for i: int in range(n):
		var u: float = float(i) * inv_n
		var swell: float = sin(PI * pow(u, 0.72)) * (0.4 + 0.6 * (1.0 - u * 0.45))
		var bass: float = (sin(p_b1) * 0.42 + sin(p_b2) * 0.32) * swell
		var pad: float = sin(p1) * 0.24 * swell
		if i >= s2:
			pad += (sin(p2) * 0.22 + sin(p3) * 0.16) * swell
		if i >= s3:
			pad += sin(p4) * 0.18 * swell
		if i >= s4:
			pad += (sin(p5) * 0.16 + sin(p5 * 2.0) * 0.06) * swell
		var s: float = tanh((bass + pad) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_b1 += dp_b1
		p_b2 += dp_b2
		p1 += dp1
		p2 += dp2
		p3 += dp3
		p4 += dp4
		p5 += dp5
	return _make_wav_from_pcm(bytes)


# Deep rising earth tectonic rumble + uplifting chord for Stage Expansion
static func _synth_stage_expand() -> AudioStreamWAV:
	var n: int = int(0.90 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f_sub: float = 44.0
	var df_sub: float = (82.0 - 44.0) * inv_n
	var p_sub: float = 0.0
	var p1: float = 0.0
	var dp1: float = tau_inv * 392.00 # G4
	var p2: float = 0.0
	var dp2: float = tau_inv * 523.25 # C5
	var p3: float = 0.0
	var dp3: float = tau_inv * 659.25 # E5
	var s_chord: int = int(0.24 * SAMPLE_RATE)
	var e_ch: float = 0.38
	var d_ch: float = exp(-3.8 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 245671
	for i: int in range(n):
		var u: float = float(i) * inv_n
		var env_earth: float = sin(PI * pow(u, 0.78))
		f_sub += df_sub
		p_sub += tau_inv * f_sub
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut: float = lerpf(0.055, 0.14, u)
		lp1 += (w - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		var acc: float = (lp2 * 2.5 + sin(p_sub) * 0.48) * env_earth
		if i >= s_chord:
			acc += (sin(p1) * 0.34 + sin(p2) * 0.36 + sin(p3) * 0.30) * e_ch
			p1 += dp1
			p2 += dp2
			p3 += dp3
			e_ch *= d_ch
		var s: float = tanh(acc * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Crisp rising power-tick for Cataclysm Charge Swing Tiers 1/2/3
static func _synth_charge_ready() -> AudioStreamWAV:
	var n: int = int(0.13 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f: float = 640.0
	var df: float = (960.0 - 640.0) * inv_n
	var p1: float = 0.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 1440.0
	var e1: float = 0.54
	var e2: float = 0.32
	var d1: float = exp(-28.0 * inv_sr)
	var d2: float = exp(-42.0 * inv_sr)
	for i: int in range(n):
		f += df
		p1 += tau_inv * f
		p2 += dp2
		var s: float = tanh((sin(p1) * e1 + sin(p2) * e2) * 1.12)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e1 *= d1
		e2 *= d2
	return _make_wav_from_pcm(bytes)


# Celebratory layered discovery fanfare for newly unlocked currencies
static func _synth_currency_unlock() -> AudioStreamWAV:
	var n: int = int(0.62 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var d_n: float = exp(-5.8 * inv_sr)
	var d_b: float = exp(-4.2 * inv_sr)
	var s1: int = int(0.055 * SAMPLE_RATE)
	var s2: int = int(0.115 * SAMPLE_RATE)
	var s3: int = int(0.175 * SAMPLE_RATE)
	var dp_b: float = tau_inv * 146.83  # D3 warm foundation
	var dp0: float = tau_inv * 587.33   # D5
	var dp1: float = tau_inv * 880.00   # A5
	var dp2: float = tau_inv * 1108.73  # C#6
	var dp3: float = tau_inv * 1479.98  # F#6
	var pb: float = 0.0
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var eb: float = 0.34
	var e0: float = 0.28
	var e1: float = 0.28
	var e2: float = 0.30
	var e3: float = 0.34
	for i: int in range(n):
		var acc: float = sin(pb) * eb
		pb += dp_b
		eb *= d_b
		acc += (sin(p0) + 0.26 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_n
		if i >= s1:
			acc += (sin(p1) + 0.26 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_n
		if i >= s2:
			acc += (sin(p2) + 0.24 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_n
		if i >= s3:
			acc += (sin(p3) + 0.22 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_n
		var s: float = tanh(acc * 1.14)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Warm pressurized crucible hiss + crisp metallic ingot chime for Refinery Transmuter
static func _synth_refinery_transmute() -> AudioStreamWAV:
	var n: int = int(0.36 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var hiss_n: int = int(0.16 * SAMPLE_RATE)
	var inv_hiss: float = 1.0 / float(maxi(1, hiss_n))
	var chime_start: int = int(0.105 * SAMPLE_RATE)
	var p1: float = 0.0
	var dp1: float = tau_inv * 987.77   # B5 molten bronze fundamental
	var p2: float = 0.0
	var dp2: float = tau_inv * 1975.53  # B6 octave shimmer
	var p3: float = 0.0
	var dp3: float = tau_inv * 2765.0   # ~2.80x metallic ingot partial
	var e1: float = 0.44
	var e2: float = 0.28
	var e3: float = 0.18
	var d1: float = exp(-12.5 * inv_sr)
	var d2: float = exp(-18.0 * inv_sr)
	var d3: float = exp(-34.0 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var hp: float = 0.0
	var s_seed: int = 264119
	for i: int in range(n):
		var acc: float = 0.0
		if i < hiss_n:
			var u: float = float(i) * inv_hiss
			var hiss_env: float = sin(PI * pow(u, 0.7)) * 0.78
			s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
			var w: float = float(s_seed) * 9.3132257e-10 - 1.0
			var cut: float = lerpf(0.14, 0.46, u)
			lp1 += (w - lp1) * cut
			lp2 += (lp1 - lp2) * cut
			hp += (lp2 - hp) * 0.06
			acc += (lp2 - hp) * 1.85 * hiss_env
		if i >= chime_start:
			acc += sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3
			p1 += dp1
			p2 += dp2
			p3 += dp3
			e1 *= d1
			e2 *= d2
			e3 *= d3
		var s: float = tanh(acc * 1.14)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# --- MILESTONE 3 VOICES: LIGHTNING FLY-BY, POISON, ECHO CLONES, CONTRACTS ---

# Snappy high-voltage in-flight arc crackle (short so 50-ball storms never muddy)
static func _synth_lightning_flyby() -> AudioStreamWAV:
	var n: int = int(0.11 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f_arc: float = 1750.0
	var df_arc: float = (4400.0 - 1750.0) * inv_n
	var p_arc: float = 0.0
	var p_mod: float = 0.0
	var dp_mod: float = tau_inv * 410.0
	var e_snap: float = 1.10
	var d_snap: float = exp(-155.0 * inv_sr)
	var e_arc: float = 0.54
	var d_arc: float = exp(-34.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 271829
	for i: int in range(n):
		f_arc += df_arc
		p_arc += tau_inv * f_arc
		p_mod += dp_mod
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.30
		var hp: float = w - lp
		var zing: float = sin(p_arc + sin(p_mod) * 1.9) * e_arc
		var s: float = tanh((hp * e_snap + zing) * 1.20)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_snap *= d_snap
		e_arc *= d_arc
	return _make_wav_from_pcm(bytes)


# Wet acid splat + warm corrosive fizz + rising resonant bubble pops
static func _synth_poison_splash() -> AudioStreamWAV:
	var n: int = int(0.26 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var e_splat: float = 0.85
	var d_splat: float = exp(-58.0 * inv_sr)
	var e_fizz: float = 0.62
	var d_fizz: float = exp(-11.5 * inv_sr)
	var lp_s: float = 0.0
	var lp_f: float = 0.0
	var p_bub: float = 0.0
	var f_bub: float = 460.0
	var e_bub: float = 0.0
	var d_bub: float = exp(-85.0 * inv_sr)
	var b1: int = int(0.032 * SAMPLE_RATE)
	var b2: int = int(0.078 * SAMPLE_RATE)
	var b3: int = int(0.132 * SAMPLE_RATE)
	var b4: int = int(0.188 * SAMPLE_RATE)
	var s_seed: int = 283007
	for i: int in range(n):
		if i == b1:
			f_bub = 520.0
			e_bub = 0.42
		elif i == b2:
			f_bub = 740.0
			e_bub = 0.38
		elif i == b3:
			f_bub = 960.0
			e_bub = 0.34
		elif i == b4:
			f_bub = 1180.0
			e_bub = 0.28
		f_bub += 900.0 * inv_sr
		p_bub += tau_inv * f_bub
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_s += (w - lp_s) * 0.22
		lp_f += (w - lp_f) * 0.48
		var fizz: float = (w - lp_f) * e_fizz * 0.78
		var splat: float = lp_s * 1.9 * e_splat
		var bubble: float = sin(p_bub) * e_bub
		var env_end: float = 1.0 - maxf(0.0, (float(i) * inv_n - 0.85) / 0.15)
		var s: float = tanh((splat + fizz + bubble) * env_end * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_splat *= d_splat
		e_fizz *= d_fizz
		e_bub *= d_bub
	return _make_wav_from_pcm(bytes)


# Void well opening: falling sub-bass "suck" + reversed airy swell that tightens into a click
static func _synth_void_well() -> AudioStreamWAV:
	var n: int = int(0.42 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n))
	var p_sub: float = 0.0
	var p_mod: float = 0.0
	var lp: float = 0.0
	var bp_lo: float = 0.0
	var s_seed: int = 618033
	var click_at: int = int(0.36 * SAMPLE_RATE)
	for i: int in range(n):
		var t: float = float(i) * inv_n
		# Pitch falls 180 Hz -> 38 Hz while a slow wobble gives it a vortex feel
		var f_sub: float = lerpf(180.0, 38.0, sqrt(t))
		p_sub += TAU * f_sub * inv_sr
		p_mod += TAU * 7.5 * inv_sr
		var sub: float = sin(p_sub + 0.6 * sin(p_mod)) * (0.75 * (1.0 - t * 0.35))
		# Reversed-envelope filtered air: swells toward the end then is cut off
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * lerpf(0.05, 0.32, t)
		bp_lo += (lp - bp_lo) * 0.04
		var air: float = (lp - bp_lo) * t * t * 1.3
		var click: float = 0.0
		if i >= click_at:
			var k: float = float(i - click_at) * inv_sr
			click = sin(TAU * 1450.0 * k) * exp(-90.0 * k) * 0.5
		var env_in: float = minf(1.0, float(i) / (0.012 * SAMPLE_RATE))
		var env_out: float = 1.0 - maxf(0.0, (t - 0.9) / 0.1)
		var s: float = tanh((sub + air + click) * env_in * env_out * 1.1)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Void implosion: inhaled noise pre-swell, hard low thump and a glassy dark crack tail
static func _synth_void_implode() -> AudioStreamWAV:
	var n: int = int(0.62 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var hit_at: int = int(0.09 * SAMPLE_RATE)
	var p_thump: float = 0.0
	var p_ring: float = 0.0
	var lp: float = 0.0
	var hp_prev: float = 0.0
	var s_seed: int = 141421
	for i: int in range(n):
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.18
		var s: float = 0.0
		if i < hit_at:
			# Inhale: rising filtered noise
			var u: float = float(i) / float(hit_at)
			s = lp * u * u * 0.9
		else:
			var k: float = float(i - hit_at) * inv_sr
			var f_thump: float = 34.0 + 120.0 * exp(-26.0 * k)
			p_thump += TAU * f_thump * inv_sr
			p_ring += TAU * 310.0 * inv_sr
			var thump: float = sin(p_thump) * exp(-6.5 * k) * 1.25
			var hp: float = w - hp_prev
			hp_prev = w
			var crack: float = hp * exp(-38.0 * k) * 0.55
			var ring: float = sin(p_ring + 2.2 * sin(p_ring * 0.503)) * exp(-9.0 * k) * 0.22
			s = thump + crack + ring + lp * exp(-14.0 * k) * 0.35
		var env_out: float = 1.0 - maxf(0.0, (float(i) / float(n) - 0.9) / 0.1)
		s = tanh(s * env_out * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Holographic phase-warp shimmer + clean lock-in pulse for Echo Clone deployment
static func _synth_echo_clone_deploy() -> AudioStreamWAV:
	var n: int = int(0.24 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f1: float = 330.0
	var df1: float = (660.0 - 330.0) * inv_n
	var p1: float = 0.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 990.0
	var p_sub: float = 0.0
	var dp_sub: float = tau_inv * 165.0
	var e_sub: float = 0.48
	var d_sub: float = exp(-24.0 * inv_sr)
	var e_sh: float = 0.46
	var d_sh: float = exp(-12.0 * inv_sr)
	var lock_i: int = int(0.065 * SAMPLE_RATE)
	var e_clk: float = 0.0
	var d_clk: float = exp(-150.0 * inv_sr)
	var p_clk: float = 0.0
	var dp_clk: float = tau_inv * 1980.0
	for i: int in range(n):
		if i == lock_i:
			e_clk = 0.40
		f1 += df1
		p1 += tau_inv * f1
		p2 += dp2
		p_sub += dp_sub
		p_clk += dp_clk
		var u: float = float(i) * inv_n
		var bell: float = sin(PI * pow(u, 0.72))
		var warp: float = (sin(p1) * 0.62 + sin(p2) * 0.38) * e_sh * bell
		var s: float = tanh((warp + sin(p_sub) * e_sub + sin(p_clk) * e_clk) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
		e_sh *= d_sh
		e_clk *= d_clk
	return _make_wav_from_pcm(bytes)


# Crisp phased holographic bat-crack for Echo Clone swings
static func _synth_echo_clone_swing() -> AudioStreamWAV:
	var n: int = int(0.16 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 410.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 865.0
	var e_t: float = 0.56
	var d_t: float = exp(-34.0 * inv_sr)
	var e_sn: float = 0.62
	var d_sn: float = exp(-140.0 * inv_sr)
	var echo_i: int = int(0.036 * SAMPLE_RATE)
	var lp: float = 0.0
	var s_seed: int = 294401
	for i: int in range(n):
		if i == echo_i:
			e_t = minf(0.45, e_t + 0.24)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.42
		var crack: float = (w - lp) * e_sn
		var tone: float = (sin(p1) * 0.65 + sin(p2) * 0.35) * e_t
		var s: float = tanh((tone + crack) * 1.14)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		e_t *= d_t
		e_sn *= d_sn
	return _make_wav_from_pcm(bytes)


# Restrained descending minor drop signaling combo break (clear, never harsh)
static func _synth_combo_break() -> AudioStreamWAV:
	var n: int = int(0.26 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var s2: int = int(0.075 * SAMPLE_RATE)
	var p1: float = 0.0
	var dp1: float = tau_inv * 277.18 # C#4
	var p2: float = 0.0
	var dp2: float = tau_inv * 220.00 # A3
	var e1: float = 0.46
	var e2: float = 0.44
	var d1: float = exp(-22.0 * inv_sr)
	var d2: float = exp(-12.5 * inv_sr)
	for i: int in range(n):
		var acc: float = (sin(p1) * 0.78 + sin(p1 * 2.0) * 0.16) * e1
		p1 += dp1
		e1 *= d1
		if i >= s2:
			acc += (sin(p2) * 0.80 + sin(p2 * 0.5) * 0.22) * e2
			p2 += dp2
			e2 *= d2
		var s: float = tanh(acc * 1.08)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Subtle, classy 2-note upward chirp for Demolition Contract offer
static func _synth_contract_offer() -> AudioStreamWAV:
	var n: int = int(0.19 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var s2: int = int(0.058 * SAMPLE_RATE)
	var p1: float = 0.0
	var dp1: float = tau_inv * 523.25 # C5
	var p2: float = 0.0
	var dp2: float = tau_inv * 659.25 # E5
	var e1: float = 0.36
	var e2: float = 0.42
	var d1: float = exp(-28.0 * inv_sr)
	var d2: float = exp(-19.0 * inv_sr)
	for i: int in range(n):
		var acc: float = (sin(p1) + 0.20 * sin(p1 * 2.0)) * e1
		p1 += dp1
		e1 *= d1
		if i >= s2:
			acc += (sin(p2) + 0.22 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d2
		var s: float = tanh(acc * 1.08)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Confident mechanical stamp thump + G5->D6 lock-in confirmation for Contract Accept
static func _synth_contract_accept() -> AudioStreamWAV:
	var n: int = int(0.24 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var s2: int = int(0.048 * SAMPLE_RATE)
	var p_th: float = 0.0
	var dp_th: float = tau_inv * 155.0
	var p1: float = 0.0
	var dp1: float = tau_inv * 783.99  # G5
	var p2: float = 0.0
	var dp2: float = tau_inv * 1174.66 # D6
	var e_th: float = 0.58
	var d_th: float = exp(-48.0 * inv_sr)
	var e1: float = 0.36
	var e2: float = 0.42
	var d_n: float = exp(-16.0 * inv_sr)
	for i: int in range(n):
		var acc: float = sin(p_th) * e_th + (sin(p1) + 0.24 * sin(p1 * 2.0)) * e1
		p_th += dp_th
		p1 += dp1
		e_th *= d_th
		e1 *= d_n
		if i >= s2:
			acc += (sin(p2) + 0.24 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_n
		var s: float = tanh(acc * 1.12)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Crisp cyan-glass double ping for Contract 0/1 -> 1/1 ready-to-collect milestone
static func _synth_contract_progress() -> AudioStreamWAV:
	var n: int = int(0.22 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var s2: int = int(0.052 * SAMPLE_RATE)
	var p1: float = 0.0
	var dp1: float = tau_inv * 880.00  # A5
	var p2: float = 0.0
	var dp2: float = tau_inv * 1318.51 # E6
	var e1: float = 0.38
	var e2: float = 0.46
	var d1: float = exp(-24.0 * inv_sr)
	var d2: float = exp(-15.0 * inv_sr)
	for i: int in range(n):
		var acc: float = (sin(p1) + 0.25 * sin(p1 * 2.0)) * e1
		p1 += dp1
		e1 *= d1
		if i >= s2:
			acc += (sin(p2) + 0.28 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d2
		var s: float = tanh(acc * 1.12)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Triumphant Demolition Contract payout fanfare (warm root + ascending major 9th + coin glint)
static func _synth_contract_complete() -> AudioStreamWAV:
	var n: int = int(0.56 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var d_b: float = exp(-4.8 * inv_sr)
	var d_n: float = exp(-6.8 * inv_sr)
	var s1: int = int(0.045 * SAMPLE_RATE)
	var s2: int = int(0.092 * SAMPLE_RATE)
	var s3: int = int(0.145 * SAMPLE_RATE)
	var dp_b: float = tau_inv * 196.00  # G3 foundation
	var dp0: float = tau_inv * 587.33   # D5
	var dp1: float = tau_inv * 783.99   # G5
	var dp2: float = tau_inv * 987.77   # B5
	var dp3: float = tau_inv * 1567.98  # G6
	var pb: float = 0.0
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var eb: float = 0.34
	var e0: float = 0.26
	var e1: float = 0.28
	var e2: float = 0.30
	var e3: float = 0.34
	for i: int in range(n):
		var acc: float = sin(pb) * eb
		pb += dp_b
		eb *= d_b
		acc += (sin(p0) + 0.24 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_n
		if i >= s1:
			acc += (sin(p1) + 0.24 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_n
		if i >= s2:
			acc += (sin(p2) + 0.24 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_n
		if i >= s3:
			acc += (sin(p3) + 0.28 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_n
		var s: float = tanh(acc * 1.14)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# --- MILESTONE 4 VOICES: CINEMATICS, CASCADE BASS, EVOLUTION & RECORDS ---

# Tectonic low-end sub-cascade drop + sweeping rubble sub-bed for massive collapses
static func _synth_cascade_bass() -> AudioStreamWAV:
	var n: int = int(0.78 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var atk_n: int = maxi(1, int(0.012 * SAMPLE_RATE))
	var inv_atk: float = 1.0 / float(atk_n)
	var drop_n: int = int(0.55 * SAMPLE_RATE)
	var f_sub: float = 88.0
	var df_sub: float = (24.0 - 88.0) / float(maxi(1, drop_n))
	var p_sub: float = 0.0
	var e_sub: float = 0.96
	var d_sub: float = exp(-3.4 * inv_sr)
	var e_bed: float = 0.92
	var d_bed: float = exp(-3.2 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 310117
	for i: int in range(n):
		if i < drop_n:
			f_sub += df_sub
		p_sub += tau_inv * f_sub
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut: float = lerpf(0.11, 0.032, u)
		lp1 += (w - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		var sub: float = (sin(p_sub) * 0.80 + sin(p_sub * 2.0) * 0.24) * e_sub
		var atk: float = float(i) * inv_atk if i < atk_n else 1.0
		var s: float = tanh((sub + lp2 * 2.8 * e_bed) * atk * 1.32)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
		e_bed *= d_bed
	return _make_wav_from_pcm(bytes)


# Dramatic time-dilation bass dive + crystalline suspension for Final Core Slow-Mo
static func _synth_final_core_slowmo() -> AudioStreamWAV:
	var n: int = int(0.64 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var dive_n: int = int(0.36 * SAMPLE_RATE)
	var f_sub: float = 165.0
	var df_sub: float = (32.0 - 165.0) / float(maxi(1, dive_n))
	var p_sub: float = 0.0
	var p1: float = 0.0
	var dp1: float = tau_inv * 1046.50 # C6
	var p2: float = 0.0
	var dp2: float = tau_inv * 1567.98 # G6
	var p3: float = 0.0
	var dp3: float = tau_inv * 1975.53 # B6
	var e_sub: float = 0.88
	var d_sub: float = exp(-4.8 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 321457
	for i: int in range(n):
		var u: float = float(i) * inv_n
		if i < dive_n:
			f_sub += df_sub
		p_sub += tau_inv * f_sub
		p1 += dp1
		p2 += dp2
		p3 += dp3
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut: float = lerpf(0.32, 0.05, u)
		lp1 += (w - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		var air: float = lp2 * 1.45 * sin(PI * pow(u, 0.65))
		var crystal_env: float = sin(PI * pow(u, 0.72)) * 0.34
		var crystal: float = (sin(p1) * 0.45 + sin(p2) * 0.35 + sin(p3) * 0.20) * crystal_env
		var s: float = tanh((sin(p_sub) * e_sub + air + crystal) * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
	return _make_wav_from_pcm(bytes)


# Forged anvil lock-in + rising heroic brassy fifth/octave evolution swell
static func _synth_tier_evolution() -> AudioStreamWAV:
	var n: int = int(0.58 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var s_chord: int = int(0.055 * SAMPLE_RATE)
	var s_oct: int = int(0.135 * SAMPLE_RATE)
	var p_anv: float = 0.0
	var dp_anv: float = tau_inv * 720.0
	var p_anv2: float = 0.0
	var dp_anv2: float = tau_inv * 1625.0
	var e_anv: float = 0.56
	var d_anv: float = exp(-42.0 * inv_sr)
	var p_b: float = 0.0
	var dp_b: float = tau_inv * 220.00  # A3
	var p1: float = 0.0
	var dp1: float = tau_inv * 440.00   # A4
	var p2: float = 0.0
	var dp2: float = tau_inv * 659.25   # E5
	var p3: float = 0.0
	var dp3: float = tau_inv * 880.00   # A5
	var p4: float = 0.0
	var dp4: float = tau_inv * 1318.51  # E6
	var e_b: float = 0.36
	var e_c: float = 0.34
	var e_o: float = 0.34
	var d_b: float = exp(-4.8 * inv_sr)
	var d_c: float = exp(-5.6 * inv_sr)
	var d_o: float = exp(-6.2 * inv_sr)
	for i: int in range(n):
		var acc: float = (sin(p_anv) * 0.65 + sin(p_anv2) * 0.35) * e_anv
		p_anv += dp_anv
		p_anv2 += dp_anv2
		e_anv *= d_anv
		acc += sin(p_b) * e_b
		p_b += dp_b
		e_b *= d_b
		if i >= s_chord:
			acc += (sin(p1) * 0.44 + sin(p1 * 2.0) * 0.14 + sin(p2) * 0.42) * e_c
			p1 += dp1
			p2 += dp2
			e_c *= d_c
		if i >= s_oct:
			acc += (sin(p3) * 0.52 + sin(p4) * 0.32 + sin(p4 * 2.0) * 0.10) * e_o
			p3 += dp3
			p4 += dp4
			e_o *= d_o
		var s: float = tanh(acc * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Punchy "NEW RECORD!" bright 4-note brass-bell speedrun arpeggio
static func _synth_record_fanfare() -> AudioStreamWAV:
	var n: int = int(0.60 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var d_b: float = exp(-4.6 * inv_sr)
	var d_n: float = exp(-7.2 * inv_sr)
	var s1: int = int(0.058 * SAMPLE_RATE)
	var s2: int = int(0.116 * SAMPLE_RATE)
	var s3: int = int(0.174 * SAMPLE_RATE)
	var dp_b: float = tau_inv * 164.81  # E3
	var dp0: float = tau_inv * 659.25   # E5
	var dp1: float = tau_inv * 830.61   # G#5
	var dp2: float = tau_inv * 987.77   # B5
	var dp3: float = tau_inv * 1318.51  # E6
	var pb: float = 0.0
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var eb: float = 0.34
	var e0: float = 0.28
	var e1: float = 0.28
	var e2: float = 0.30
	var e3: float = 0.38
	for i: int in range(n):
		var acc: float = sin(pb) * eb
		pb += dp_b
		eb *= d_b
		acc += (sin(p0) + 0.28 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_n
		if i >= s1:
			acc += (sin(p1) + 0.28 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_n
		if i >= s2:
			acc += (sin(p2) + 0.28 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_n
		if i >= s3:
			acc += (sin(p3) + 0.30 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_n
		var s: float = tanh(acc * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Rolling ground-pressure air-pulse for voxel shockwave ripples
static func _synth_shockwave_ripple() -> AudioStreamWAV:
	var n: int = int(0.30 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f_sub: float = 112.0
	var df_sub: float = (42.0 - 112.0) * inv_n
	var p_sub: float = 0.0
	var e_sub: float = 0.78
	var d_sub: float = exp(-12.5 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var hp: float = 0.0
	var s_seed: int = 335519
	for i: int in range(n):
		var u: float = float(i) * inv_n
		f_sub += df_sub
		p_sub += tau_inv * f_sub
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut: float = lerpf(0.24, 0.06, u)
		lp1 += (w - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		hp += (lp2 - hp) * 0.04
		var wave_env: float = sin(PI * pow(u, 0.7))
		var s: float = tanh((sin(p_sub) * e_sub + (lp2 - hp) * 1.85 * wave_env) * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
	return _make_wav_from_pcm(bytes)


# --- MILESTONE 5 VOICES: PROJECTILE EVOLUTION IMPACTS & UNLOCK ---

# Fire Evolution (Napalm / Wildfire / Cluster / Supernova): combustion sub-boom + fiery crackle
static func _synth_evo_fire_impact() -> AudioStreamWAV:
	var n: int = int(0.30 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f_sub: float = 128.0
	var df_sub: float = (30.0 - 128.0) * inv_n
	var p_sub: float = 0.0
	var e_sub: float = 0.88
	var d_sub: float = exp(-10.5 * inv_sr)
	var e_fire: float = 0.92
	var d_fire: float = exp(-12.0 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var hp: float = 0.0
	var s_seed: int = 341101
	for i: int in range(n):
		var u: float = float(i) * inv_n
		f_sub += df_sub
		p_sub += tau_inv * f_sub
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		var cut: float = lerpf(0.42, 0.10, u)
		lp1 += (w - lp1) * cut
		lp2 += (lp1 - lp2) * cut
		hp += (lp2 - hp) * 0.04
		var pop: float = w * 0.45 if ((s_seed & 255) == 0) else 0.0
		var sub: float = (sin(p_sub) + 0.24 * sin(p_sub * 2.0)) * e_sub
		var s: float = tanh((sub + (lp2 - hp) * 1.95 * e_fire + pop * e_fire) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
		e_fire *= d_fire
	return _make_wav_from_pcm(bytes)


# Frost Evolution (Icicle / Glacial Spear / Absolute Zero): sub-zero thump + glacial crystal burst
static func _synth_evo_frost_impact() -> AudioStreamWAV:
	var n: int = int(0.28 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f_sub: float = 96.0
	var df_sub: float = (42.0 - 96.0) * inv_n
	var p_sub: float = 0.0
	var p1: float = 0.0
	var dp1: float = tau_inv * 1920.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 3640.0
	var p3: float = 0.0
	var dp3: float = tau_inv * 6240.0
	var e_sub: float = 0.62
	var d_sub: float = exp(-16.0 * inv_sr)
	var e_ice: float = 0.56
	var d_ice: float = exp(-15.0 * inv_sr)
	var e_cr: float = 0.85
	var d_cr: float = exp(-48.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 352217
	var sh2: int = int(0.030 * SAMPLE_RATE)
	for i: int in range(n):
		if i == sh2:
			e_ice = minf(0.60, e_ice + 0.24)
		f_sub += df_sub
		p_sub += tau_inv * f_sub
		p1 += dp1
		p2 += dp2
		p3 += dp3
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.30
		var chime: float = (sin(p1) * 0.44 + sin(p2) * 0.34 + sin(p3) * 0.22) * e_ice
		var s: float = tanh((sin(p_sub) * e_sub + chime + (w - lp) * e_cr * 0.82) * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
		e_ice *= d_ice
		e_cr *= d_cr
	return _make_wav_from_pcm(bytes)


# Lightning Evolution (Chain / Tesla Storm / Thunder God): sky-bolt crack + 90 Hz Tesla rumble
static func _synth_evo_volt_impact() -> AudioStreamWAV:
	var n: int = int(0.26 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p_th: float = 0.0
	var dp_th: float = tau_inv * 90.0
	var p_fm: float = 0.0
	var dp_fm: float = tau_inv * 540.0
	var e_whip: float = 1.25
	var d_whip: float = exp(-125.0 * inv_sr)
	var e_th: float = 0.72
	var d_th: float = exp(-14.0 * inv_sr)
	var e_arc: float = 0.68
	var d_arc: float = exp(-26.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 363307
	var arc2: int = int(0.044 * SAMPLE_RATE)
	for i: int in range(n):
		if i == arc2:
			e_arc = minf(0.75, e_arc + 0.36)
		p_th += dp_th
		p_fm += dp_fm
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.34
		var tesla: float = sin(p_th + sin(p_fm) * 2.6) * e_th
		var s: float = tanh((w * e_whip * 0.85 + tesla + (w - lp) * e_arc) * 1.22)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_whip *= d_whip
		e_th *= d_th
		e_arc *= d_arc
	return _make_wav_from_pcm(bytes)


# Poison Evolution (Corrosive Acid / Plague / Biohazard): pressurized acid blast + toxic gurgle
static func _synth_evo_poison_impact() -> AudioStreamWAV:
	var n: int = int(0.28 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f_g: float = 210.0
	var p_g: float = 0.0
	var p_wob: float = 0.0
	var dp_wob: float = tau_inv * 28.0
	var e_g: float = 0.62
	var d_g: float = exp(-14.0 * inv_sr)
	var e_hiss: float = 0.78
	var d_hiss: float = exp(-11.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 374413
	for i: int in range(n):
		var u: float = float(i) * inv_n
		p_wob += dp_wob
		p_g += tau_inv * (f_g + 120.0 * sin(p_wob))
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.44
		var fizz: float = (w - lp) * e_hiss * 0.90
		var env_end: float = 1.0 - maxf(0.0, (u - 0.85) / 0.15)
		var s: float = tanh((sin(p_g) * e_g + fizz) * env_end * 1.20)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_g *= d_g
		e_hiss *= d_hiss
	return _make_wav_from_pcm(bytes)


# Standard Evolution (Steel / Wrecking Ball / Planet Crusher): seismic tungsten anvil slam
static func _synth_evo_std_impact() -> AudioStreamWAV:
	var n: int = int(0.30 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f_sub: float = 108.0
	var df_sub: float = (26.0 - 108.0) * inv_n
	var p_sub: float = 0.0
	var p1: float = 0.0
	var dp1: float = tau_inv * 390.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 915.0
	var e_sub: float = 0.94
	var d_sub: float = exp(-10.0 * inv_sr)
	var e_ring: float = 0.48
	var d_ring: float = exp(-20.0 * inv_sr)
	var e_cr: float = 0.72
	var d_cr: float = exp(-72.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 385529
	for i: int in range(n):
		f_sub += df_sub
		p_sub += tau_inv * f_sub
		p1 += dp1
		p2 += dp2
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.46
		var sub: float = (sin(p_sub) + 0.26 * sin(p_sub * 2.0)) * e_sub
		var anvil: float = (sin(p1) * 0.62 + sin(p2) * 0.38) * e_ring
		var s: float = tanh((sub + anvil + lp * e_cr) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
		e_ring *= d_ring
		e_cr *= d_cr
	return _make_wav_from_pcm(bytes)


# Heroic Projectile Evolution Unlock Fanfare: rising power chord + crystalline bloom
static func _synth_evo_unlock() -> AudioStreamWAV:
	var n: int = int(0.68 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var d_b: float = exp(-4.0 * inv_sr)
	var d_n: float = exp(-5.6 * inv_sr)
	var s1: int = int(0.055 * SAMPLE_RATE)
	var s2: int = int(0.115 * SAMPLE_RATE)
	var s3: int = int(0.180 * SAMPLE_RATE)
	var s4: int = int(0.245 * SAMPLE_RATE)
	var dp_b: float = tau_inv * 146.83  # D3
	var dp0: float = tau_inv * 440.00   # A4
	var dp1: float = tau_inv * 587.33   # D5
	var dp2: float = tau_inv * 739.99   # F#5
	var dp3: float = tau_inv * 1174.66  # D6
	var dp4: float = tau_inv * 1760.00  # A6
	var pb: float = 0.0
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var eb: float = 0.38
	var e0: float = 0.28
	var e1: float = 0.30
	var e2: float = 0.30
	var e3: float = 0.34
	var e4: float = 0.32
	for i: int in range(n):
		var acc: float = (sin(pb) + 0.20 * sin(pb * 2.0)) * eb
		pb += dp_b
		eb *= d_b
		acc += (sin(p0) + 0.24 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_n
		if i >= s1:
			acc += (sin(p1) + 0.24 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_n
		if i >= s2:
			acc += (sin(p2) + 0.24 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_n
		if i >= s3:
			acc += (sin(p3) + 0.26 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_n
		if i >= s4:
			acc += (sin(p4) + 0.22 * sin(p4 * 2.0)) * e4
			p4 += dp4
			e4 *= d_n
		var s: float = tanh(acc * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# --- MILESTONE 6 VOICES: BOSS MEGASTRUCTURES & EARTHQUAKE MODIFIER ---

# Ominous monumental industrial brass horn + seismic tectonic bass swell
static func _synth_boss_intro() -> AudioStreamWAV:
	var n: int = int(0.88 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var p_b1: float = 0.0
	var dp_b1: float = tau_inv * 65.41  # C2
	var p_b2: float = 0.0
	var dp_b2: float = tau_inv * 98.00  # G2
	var p_horn: float = 0.0
	var dp_horn: float = tau_inv * 130.81 # C3 brassy FM horn
	var p_mod: float = 0.0
	var dp_mod: float = tau_inv * 261.63
	var p_anv: float = 0.0
	var dp_anv: float = tau_inv * 420.0
	var e_anv: float = 0.52
	var d_anv: float = exp(-14.0 * inv_sr)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 391103
	for i: int in range(n):
		var u: float = float(i) * inv_n
		var swell: float = minf(1.0, u * 5.5) * (1.0 - maxf(0.0, (u - 0.72) / 0.28))
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp1 += (w - lp1) * 0.055
		lp2 += (lp1 - lp2) * 0.055
		var horn: float = sin(p_horn + sin(p_mod) * (1.35 + 0.65 * swell)) * 0.54
		var bass: float = (sin(p_b1) * 0.48 + sin(p_b2) * 0.34)
		var s: float = tanh(((bass + horn + lp2 * 1.9) * swell + sin(p_anv) * e_anv) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_b1 += dp_b1
		p_b2 += dp_b2
		p_horn += dp_horn
		p_mod += dp_mod
		p_anv += dp_anv
		e_anv *= d_anv
	return _make_wav_from_pcm(bytes)


# Heavy hydraulic lock-release clang + rising twin-detuned warning siren
static func _synth_boss_phase_shift() -> AudioStreamWAV:
	var n: int = int(0.54 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f_sir: float = 185.0
	var df_sir: float = (450.0 - 185.0) * inv_n
	var p1: float = 0.0
	var p2: float = 0.0
	var p_cl: float = 0.0
	var dp_cl: float = tau_inv * 610.0
	var p_sub: float = 0.0
	var dp_sub: float = tau_inv * 110.0
	var e_cl: float = 0.68
	var d_cl: float = exp(-28.0 * inv_sr)
	var e_sub: float = 0.72
	var d_sub: float = exp(-12.0 * inv_sr)
	for i: int in range(n):
		var u: float = float(i) * inv_n
		f_sir += df_sir
		p1 += tau_inv * f_sir
		p2 += tau_inv * (f_sir * 1.018)
		p_cl += dp_cl
		p_sub += dp_sub
		var env_sir: float = sin(PI * pow(u, 0.75)) * 0.56
		var siren: float = (sin(p1) + sin(p2) * 0.75 + sin(p1 * 2.0) * 0.25) * env_sir
		var s: float = tanh((siren + sin(p_cl) * e_cl + sin(p_sub) * e_sub) * 1.18)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_cl *= d_cl
		e_sub *= d_sub
	return _make_wav_from_pcm(bytes)


# Massive fortress-collapse sub-boom + majestic heroic brass/bell victory fanfare
static func _synth_boss_defeat() -> AudioStreamWAV:
	var n: int = int(0.96 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var drop_n: int = int(0.42 * SAMPLE_RATE)
	var f_sub: float = 116.0
	var df_sub: float = (24.0 - 116.0) / float(maxi(1, drop_n))
	var p_sub: float = 0.0
	var e_sub: float = 0.88
	var d_sub: float = exp(-4.8 * inv_sr)
	var d_ch: float = exp(-3.8 * inv_sr)
	var s1: int = int(0.08 * SAMPLE_RATE)
	var s2: int = int(0.16 * SAMPLE_RATE)
	var s3: int = int(0.24 * SAMPLE_RATE)
	var s4: int = int(0.32 * SAMPLE_RATE)
	var dp0: float = tau_inv * 261.63  # C4
	var dp1: float = tau_inv * 392.00  # G4
	var dp2: float = tau_inv * 523.25  # C5
	var dp3: float = tau_inv * 659.25  # E5
	var dp4: float = tau_inv * 1046.50 # C6
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var p4: float = 0.0
	var e0: float = 0.30
	var e1: float = 0.30
	var e2: float = 0.32
	var e3: float = 0.32
	var e4: float = 0.36
	for i: int in range(n):
		if i < drop_n:
			f_sub += df_sub
		p_sub += tau_inv * f_sub
		var acc: float = sin(p_sub) * e_sub
		e_sub *= d_sub
		acc += (sin(p0) + 0.25 * sin(p0 * 2.0)) * e0
		p0 += dp0
		e0 *= d_ch
		if i >= s1:
			acc += (sin(p1) + 0.25 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_ch
		if i >= s2:
			acc += (sin(p2) + 0.25 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_ch
		if i >= s3:
			acc += (sin(p3) + 0.25 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_ch
		if i >= s4:
			acc += (sin(p4) + 0.22 * sin(p4 * 2.0)) * e4
			p4 += dp4
			e4 *= d_ch
		var s: float = tanh(acc * 1.16)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# Deep tectonic seismic pulse for Earthquake dynamic stage modifier
static func _synth_earthquake_tremor() -> AudioStreamWAV:
	var n: int = int(0.68 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var p_sub: float = 0.0
	var dp_sub: float = tau_inv * 46.0
	var p_lfo: float = 0.0
	var dp_lfo: float = tau_inv * 8.5
	var lp1: float = 0.0
	var lp2: float = 0.0
	var s_seed: int = 402239
	for i: int in range(n):
		var u: float = float(i) * inv_n
		var env: float = sin(PI * pow(u, 0.72))
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp1 += (w - lp1) * 0.062
		lp2 += (lp1 - lp2) * 0.062
		var pulse: float = 0.72 + 0.28 * sin(p_lfo)
		var s: float = tanh((lp2 * 3.0 * pulse + sin(p_sub) * 0.42) * env * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_sub += dp_sub
		p_lfo += dp_lfo
	return _make_wav_from_pcm(bytes)


# --- MILESTONE 10 VOICES: WEAPON ARCHETYPES, CORRIDOR POWER-UPS & TACTICAL BRICKS ---

# Bulldozer Demolition Sledge: massive iron-maul chest slam + heavy anvil ring
static func _synth_sledge_slam() -> AudioStreamWAV:
	var n: int = int(0.34 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var drop_n: int = int(0.18 * SAMPLE_RATE)
	var f_sub: float = 112.0
	var df_sub: float = (28.0 - 112.0) / float(maxi(1, drop_n))
	var p_sub: float = 0.0
	var p1: float = 0.0
	var dp1: float = tau_inv * 340.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 782.0
	var e_sub: float = 0.96
	var d_sub: float = exp(-8.5 * inv_sr)
	var e_anv: float = 0.46
	var d_anv: float = exp(-19.0 * inv_sr)
	var e_cr: float = 0.84
	var d_cr: float = exp(-92.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 411203
	for i: int in range(n):
		if i < drop_n:
			f_sub += df_sub
		p_sub += tau_inv * f_sub
		p1 += dp1
		p2 += dp2
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.44
		var sub: float = (sin(p_sub) + 0.28 * sin(p_sub * 2.0)) * e_sub
		var ring: float = (sin(p1) * 0.62 + sin(p2) * 0.38) * e_anv
		var s: float = tanh((sub + ring + lp * e_cr) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_sub *= d_sub
		e_anv *= d_anv
		e_cr *= d_cr
	return _make_wav_from_pcm(bytes)


# Ace Power Racket: taut carbon-string snap + whip-spin ping
static func _synth_racket_volley() -> AudioStreamWAV:
	var n: int = int(0.17 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var sw_n: int = int(0.055 * SAMPLE_RATE)
	var f1: float = 430.0
	var df1: float = (210.0 - 430.0) / float(maxi(1, sw_n))
	var p1: float = 0.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 1580.0
	var e1: float = 0.72
	var d1: float = exp(-28.0 * inv_sr)
	var e2: float = 0.36
	var d2: float = exp(-68.0 * inv_sr)
	var e_sn: float = 0.64
	var d_sn: float = exp(-150.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 422117
	for i: int in range(n):
		if i < sw_n:
			f1 += df1
		p1 += tau_inv * f1
		p2 += dp2
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.46
		var ping: float = (sin(p1) + 0.24 * sin(p1 * 2.0)) * e1 + sin(p2) * e2
		var s: float = tanh((ping + (w - lp) * e_sn * 0.75) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e1 *= d1
		e2 *= d2
		e_sn *= d_sn
	return _make_wav_from_pcm(bytes)


# Alchemist Reactor Gauntlets: pneumatic punch + dual-element plasma reaction prime
static func _synth_gauntlet_strike() -> AudioStreamWAV:
	var n: int = int(0.24 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p_th: float = 0.0
	var dp_th: float = tau_inv * 150.0
	var p1: float = 0.0
	var dp1: float = tau_inv * 620.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 930.0
	var p_fm: float = 0.0
	var dp_fm: float = tau_inv * 240.0
	var e_th: float = 0.74
	var d_th: float = exp(-30.0 * inv_sr)
	var e_el: float = 0.50
	var d_el: float = exp(-16.0 * inv_sr)
	var e_sn: float = 0.56
	var d_sn: float = exp(-110.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 433019
	for i: int in range(n):
		p_th += dp_th
		p1 += dp1
		p2 += dp2
		p_fm += dp_fm
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.36
		var react: float = (sin(p1 + sin(p_fm) * 1.1) * 0.55 + sin(p2) * 0.45) * e_el
		var s: float = tanh((sin(p_th) * e_th + react + (w - lp) * e_sn * 0.65) * 1.16)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e_th *= d_th
		e_el *= d_el
		e_sn *= d_sn
	return _make_wav_from_pcm(bytes)


# Corridor Damage Hoop / Speed Boost Gate: upward turbo-whoosh + shimmering power chime
static func _synth_corridor_boost() -> AudioStreamWAV:
	var n: int = int(0.22 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f: float = 520.0
	var df: float = (1480.0 - 520.0) * inv_n
	var p1: float = 0.0
	var p2: float = 0.0
	var e: float = 0.62
	var d_e: float = exp(-14.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 444109
	for i: int in range(n):
		var u: float = float(i) * inv_n
		f += df
		p1 += tau_inv * f
		p2 += tau_inv * (f * 1.5)
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * lerpf(0.14, 0.42, u)
		var env_w: float = sin(PI * u) * 0.42
		var s: float = tanh(((sin(p1) * 0.65 + sin(p2) * 0.35) * e + lp * env_w) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e *= d_e
	return _make_wav_from_pcm(bytes)


# Corridor Chrono-Brake Gate: silky downward glassy time-cushion sweep
static func _synth_corridor_slow() -> AudioStreamWAV:
	var n: int = int(0.24 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var inv_n: float = 1.0 / float(maxi(1, n))
	var f: float = 980.0
	var df: float = (340.0 - 980.0) * inv_n
	var p1: float = 0.0
	var p2: float = 0.0
	var e: float = 0.58
	var d_e: float = exp(-12.0 * inv_sr)
	for i: int in range(n):
		var u: float = float(i) * inv_n
		f += df
		p1 += tau_inv * f
		p2 += tau_inv * (f * 1.498)
		var bell: float = sin(PI * pow(u, 0.7))
		var s: float = tanh((sin(p1) * 0.68 + sin(p2) * 0.32) * e * bell * 1.20)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		e *= d_e
	return _make_wav_from_pcm(bytes)


# Parachute Supply Crate Pickup: crisp wooden unlatch + ascending G-major jackpot triad
static func _synth_crate_pickup() -> AudioStreamWAV:
	var n: int = int(0.36 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var d_n: float = exp(-11.0 * inv_sr)
	var s1: int = int(0.042 * SAMPLE_RATE)
	var s2: int = int(0.084 * SAMPLE_RATE)
	var s3: int = int(0.130 * SAMPLE_RATE)
	var p_lk: float = 0.0
	var dp_lk: float = tau_inv * 320.0
	var e_lk: float = 0.48
	var d_lk: float = exp(-68.0 * inv_sr)
	var dp0: float = tau_inv * 783.99  # G5
	var dp1: float = tau_inv * 987.77  # B5
	var dp2: float = tau_inv * 1174.66 # D6
	var dp3: float = tau_inv * 1567.98 # G6
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var e0: float = 0.32
	var e1: float = 0.34
	var e2: float = 0.36
	var e3: float = 0.40
	for i: int in range(n):
		var acc: float = sin(p_lk) * e_lk + (sin(p0) + 0.24 * sin(p0 * 2.0)) * e0
		p_lk += dp_lk
		p0 += dp0
		e_lk *= d_lk
		e0 *= d_n
		if i >= s1:
			acc += (sin(p1) + 0.24 * sin(p1 * 2.0)) * e1
			p1 += dp1
			e1 *= d_n
		if i >= s2:
			acc += (sin(p2) + 0.24 * sin(p2 * 2.0)) * e2
			p2 += dp2
			e2 *= d_n
		if i >= s3:
			acc += (sin(p3) + 0.26 * sin(p3 * 2.0)) * e3
			p3 += dp3
			e3 *= d_n
		var s: float = tanh(acc * 1.12)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	return _make_wav_from_pcm(bytes)


# SPEED_ARMOR low-speed deflect: dense reactive-titanium ricochet clank
static func _synth_speed_deflect() -> AudioStreamWAV:
	var n: int = int(0.18 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var dp1: float = tau_inv * 760.0
	var p2: float = 0.0
	var dp2: float = tau_inv * 1690.0
	var p3: float = 0.0
	var dp3: float = tau_inv * 2850.0
	var e1: float = 0.48
	var d1: float = exp(-22.0 * inv_sr)
	var e2: float = 0.36
	var d2: float = exp(-30.0 * inv_sr)
	var e3: float = 0.24
	var d3: float = exp(-48.0 * inv_sr)
	for i: int in range(n):
		var s: float = tanh((sin(p1) * e1 + sin(p2) * e2 + sin(p3) * e3) * 1.16)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		e1 *= d1
		e2 *= d2
		e3 *= d3
	return _make_wav_from_pcm(bytes)


# RESONANCE_CRYSTAL slow-hit shatter: pure singing-bowl harmonic ring -> sparkling burst
static func _synth_resonance_shatter() -> AudioStreamWAV:
	var n: int = int(0.42 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var tau_inv: float = TAU * inv_sr
	var burst_i: int = int(0.068 * SAMPLE_RATE)
	var p1: float = 0.0
	var dp1: float = tau_inv * 880.00   # A5
	var p2: float = 0.0
	var dp2: float = tau_inv * 1318.51  # E6
	var p3: float = 0.0
	var dp3: float = tau_inv * 1760.00  # A6
	var p4: float = 0.0
	var dp4: float = tau_inv * 2637.02  # E7
	var e_ring: float = 0.42
	var d_ring: float = exp(-7.5 * inv_sr)
	var e_sh: float = 0.0
	var d_sh: float = exp(-22.0 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 455123
	for i: int in range(n):
		if i == burst_i:
			e_sh = 0.92
			e_ring = 0.52
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.36
		var bowl: float = (sin(p1) * 0.36 + sin(p2) * 0.30 + sin(p3) * 0.22 + sin(p4) * 0.14) * e_ring
		var burst: float = (w - lp) * e_sh * 0.85
		var s: float = tanh((bowl + burst) * 1.15)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += dp1
		p2 += dp2
		p3 += dp3
		p4 += dp4
		e_ring *= d_ring
		e_sh *= d_sh
	return _make_wav_from_pcm(bytes)


# ==============================================================================
# MILESTONE 11: TEARDOWN PHYSICS TOYS & CRUSHING COLLAPSES
# ==============================================================================

# Pressurized rocket fuel tank puncture pop + screaming turbulent thruster hiss
static func _synth_rocket_tank_hiss() -> AudioStreamWAV:
	var n: int = int(0.52 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p_pop: float = 0.0
	var p_whistle: float = 0.0
	var p_roar: float = 0.0
	var p_flut: float = 0.0
	var e_pop: float = 0.85
	var d_pop: float = exp(-72.0 * inv_sr)
	var lp_roar: float = 0.0
	var lp_hiss: float = 0.0
	var s_seed: int = 511907
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_roar += (w - lp_roar) * 0.08
		lp_hiss += (w - lp_hiss) * 0.34
		var atk: float = minf(1.0, float(i) / (0.018 * float(SAMPLE_RATE)))
		var tail: float = pow(maxf(0.0, 1.0 - u), 0.72)
		var flut: float = 0.82 + 0.18 * sin(p_flut)
		var pop: float = sin(p_pop) * e_pop * 0.55
		var hiss: float = (w - lp_hiss) * 0.62 * atk * tail * flut
		var roar: float = (lp_roar * 1.45 + sin(p_roar) * 0.18) * atk * tail * 0.48
		var whistle: float = sin(p_whistle) * 0.17 * atk * pow(maxf(0.0, 1.0 - u), 1.15)
		var s: float = tanh((pop + hiss + roar + whistle) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_pop += tau_inv * lerpf(720.0, 220.0, minf(1.0, u * 14.0))
		p_whistle += tau_inv * lerpf(1180.0, 2680.0, u)
		p_roar += tau_inv * lerpf(112.0, 178.0, u)
		p_flut += tau_inv * 29.0
		e_pop *= d_pop
	return _make_wav_from_pcm(bytes)


# High-tension steel crane cable whip-snap + metallic tension-release twang
static func _synth_crane_cable_snap() -> AudioStreamWAV:
	var n: int = int(0.40 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	var e_crack: float = 1.0
	var d_crack: float = exp(-58.0 * inv_sr)
	var e_twang: float = 0.82
	var d_twang: float = exp(-10.5 * inv_sr)
	var lp: float = 0.0
	var s_seed: int = 524311
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.24
		var base_hz: float = 165.0 + 840.0 * exp(-u * 6.8)
		var twang: float = (sin(p1) * 0.46 + sin(p2) * 0.30 + sin(p3) * 0.18) * e_twang
		var crack: float = (w - lp) * e_crack * 0.92
		var s: float = tanh((twang + crack) * 1.28)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p1 += tau_inv * base_hz
		p2 += tau_inv * base_hz * 2.74
		p3 += tau_inv * base_hz * 4.19
		e_crack *= d_crack
		e_twang *= d_twang
	return _make_wav_from_pcm(bytes)


# Heavy steel crane counterweight pendulum slam: seismic sub + anvil girder clang + masonry crunch
static func _synth_crane_smash() -> AudioStreamWAV:
	var n: int = int(0.58 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p_sub: float = 0.0
	var p_m1: float = 0.0
	var p_m2: float = 0.0
	var p_m3: float = 0.0
	var e_sub: float = 1.0
	var d_sub: float = exp(-6.2 * inv_sr)
	var e_met: float = 0.78
	var d_met: float = exp(-12.5 * inv_sr)
	var e_crunch: float = 0.95
	var d_crunch: float = exp(-11.0 * inv_sr)
	var lp_low: float = 0.0
	var lp_mid: float = 0.0
	var s_seed: int = 537619
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_low += (w - lp_low) * 0.07
		lp_mid += (w - lp_mid) * 0.30
		var sub_hz: float = 36.0 + 74.0 * exp(-u * 14.0)
		var sub: float = sin(p_sub) * e_sub * 0.68
		var clang: float = (sin(p_m1) * 0.42 + sin(p_m2) * 0.32 + sin(p_m3) * 0.22) * e_met * 0.52
		var crunch: float = (lp_low * 1.35 + (lp_mid - lp_low) * 1.15 + (w - lp_mid) * 0.45) * e_crunch * 0.62
		var s: float = tanh((sub + clang + crunch) * 1.25)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_sub += tau_inv * sub_hz
		p_m1 += tau_inv * 284.0
		p_m2 += tau_inv * 613.0
		p_m3 += tau_inv * 1094.0
		e_sub *= d_sub
		e_met *= d_met
		e_crunch *= d_crunch
	return _make_wav_from_pcm(bytes)


# Copper electrical conduit high-voltage surge: transformer hum + rapid arc crackle + rising plasma sweep
static func _synth_conduit_surge() -> AudioStreamWAV:
	var n: int = int(0.44 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p_hum1: float = 0.0
	var p_hum2: float = 0.0
	var p_sweep: float = 0.0
	var lp: float = 0.0
	var s_seed: int = 549203
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp += (w - lp) * 0.32
		var env: float = minf(1.0, float(i) / (0.015 * float(SAMPLE_RATE))) * pow(maxf(0.0, 1.0 - u), 1.15)
		var hum: float = (sin(p_hum1) * 0.42 + sin(p_hum2) * 0.34 + sin(p_hum2 * 2.0) * 0.16) * 0.48
		var spike: float = (w - lp) * (1.85 if absf(w) > 0.84 else 0.42) * 0.62
		var sweep: float = sin(p_sweep) * 0.28 * pow(maxf(0.0, 1.0 - u), 0.75)
		var s: float = tanh((hum + spike + sweep) * env * 1.32)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_hum1 += tau_inv * 60.0
		p_hum2 += tau_inv * 120.0
		p_sweep += tau_inv * lerpf(620.0, 1520.0, u)
	return _make_wav_from_pcm(bytes)


# Multi-ton crushing collapse impact: seismic pancake slam + staggered floor-buckle crunches + rubble shear
static func _synth_collapse_crush() -> AudioStreamWAV:
	var n: int = int(0.64 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var c1_i: int = int(0.075 * SAMPLE_RATE)
	var c2_i: int = int(0.165 * SAMPLE_RATE)
	var p_sub: float = 0.0
	var e_sub: float = 1.0
	var d_sub: float = exp(-5.0 * inv_sr)
	var e_grind: float = 0.95
	var d_grind: float = exp(-6.8 * inv_sr)
	var lp_lo: float = 0.0
	var lp_mid: float = 0.0
	var s_seed: int = 561733
	for i: int in range(n):
		if i == c1_i:
			e_grind = minf(1.0, e_grind + 0.52)
			e_sub = minf(1.0, e_sub + 0.34)
		elif i == c2_i:
			e_grind = minf(1.0, e_grind + 0.36)
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_lo += (w - lp_lo) * 0.055
		lp_mid += (w - lp_mid) * 0.24
		var sub_hz: float = 28.0 + 58.0 * exp(-u * 10.5)
		var sub: float = sin(p_sub) * e_sub * 0.68
		var grind: float = (lp_lo * 1.65 + (lp_mid - lp_lo) * 1.05 + (w - lp_mid) * 0.30) * e_grind * 0.64
		var s: float = tanh((sub + grind) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_sub += tau_inv * sub_hz
		e_sub *= d_sub
		e_grind *= d_grind
	return _make_wav_from_pcm(bytes)


# ==============================================================================
# MILESTONE 14: LEANING STRUCTURE CREAK & HEAVY SETTLING RUBBLE
# ==============================================================================

# Groaning concrete/steel/timber hinge fracture as a large building begins leaning
static func _synth_structure_creak() -> AudioStreamWAV:
	var n: int = int(0.68 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var snap1_i: int = int(0.14 * SAMPLE_RATE)
	var snap2_i: int = int(0.39 * SAMPLE_RATE)
	var p_gr: float = 0.0
	var p_sub: float = 0.0
	var p_slip: float = 0.0
	var p_sn: float = 0.0
	var e_sn: float = 0.0
	var d_sn: float = exp(-48.0 * inv_sr)
	var lp_gr: float = 0.0
	var lp_hi: float = 0.0
	var s_seed: int = 614209
	for i: int in range(n):
		if i == snap1_i:
			e_sn = 0.78
		elif i == snap2_i:
			e_sn = 0.92
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_gr += (w - lp_gr) * 0.14
		lp_hi += (w - lp_hi) * 0.36
		var env: float = minf(1.0, float(i) / (0.045 * float(SAMPLE_RATE))) * pow(maxf(0.0, 1.0 - u), 0.55)
		var slip: float = 0.42 + 0.58 * pow(0.5 + 0.5 * sin(p_slip), 1.8)
		var groan_hz: float = lerpf(154.0, 76.0, pow(u, 0.85)) + sin(p_slip * 0.5) * 9.0
		var groan: float = (sin(p_gr) * 0.44 + sin(p_gr * 2.02) * 0.28 + sin(p_gr * 3.17) * 0.18 + sin(p_gr * 4.38) * 0.10) * slip * 0.58
		var sub: float = sin(p_sub) * 0.34
		var grit: float = (lp_gr * 0.72 + (lp_hi - lp_gr) * 0.52) * slip * 0.32
		var snap: float = ((w - lp_hi) * 0.75 + sin(p_sn) * 0.45) * e_sn * 0.82
		var s: float = tanh(((groan + sub + grit) * env + snap) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_gr += tau_inv * groan_hz
		p_sub += tau_inv * lerpf(50.0, 33.0, u)
		p_slip += tau_inv * lerpf(9.5, 16.5, u)
		p_sn += tau_inv * (690.0 if i < snap2_i else 940.0)
		e_sn *= d_sn
	return _make_wav_from_pcm(bytes)


# Cascading gravel, tumbling masonry pebbles & settling dust after a big collapse
static func _synth_rubble_settle() -> AudioStreamWAV:
	var n: int = int(0.82 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p_peb: float = 0.0
	var peb_hz: float = 1420.0
	var e_peb: float = 0.0
	var d_peb: float = exp(-62.0 * inv_sr)
	var next_peb: int = int(0.018 * SAMPLE_RATE)
	var peb_step: int = int(0.032 * SAMPLE_RATE)
	var lp_lo: float = 0.0
	var lp_mid: float = 0.0
	var lp_hi: float = 0.0
	var s_seed: int = 628871
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		if i >= next_peb and u < 0.88:
			e_peb = minf(1.0, e_peb + (0.48 + 0.42 * absf(w)) * (1.0 - u * 0.72))
			peb_hz = 780.0 + absf(w) * 1850.0
			peb_step = int(lerpf(0.024, 0.078, u * u) * float(SAMPLE_RATE) * (0.65 + 0.7 * absf(w)))
			next_peb = i + maxi(320, peb_step)
		lp_lo += (w - lp_lo) * 0.06
		lp_mid += (w - lp_mid) * 0.22
		lp_hi += (w - lp_hi) * 0.52
		var bed_env: float = minf(1.0, float(i) / (0.035 * float(SAMPLE_RATE))) * pow(maxf(0.0, 1.0 - u), 1.35)
		var slide: float = (lp_lo * 0.85 + (lp_mid - lp_lo) * 1.18) * bed_env * 0.52
		var dust: float = (w - lp_hi) * bed_env * 0.24
		var pebble: float = ((lp_hi - lp_mid) * 1.15 + sin(p_peb) * 0.36) * e_peb * 0.72
		var s: float = tanh((slide + dust + pebble) * 1.22)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_peb += tau_inv * peb_hz
		e_peb *= d_peb
	return _make_wav_from_pcm(bytes)


# ==============================================================================
# MILESTONE 15: INTERACTIVE SPINNING FAN / ROTOR SHEAR & CRASH
# ==============================================================================

# Shearing steel bolt snap + high-RPM spinning buzzsaw blade whine
static func _synth_rotor_detach() -> AudioStreamWAV:
	var n: int = int(0.56 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p_bolt: float = 0.0
	var p_saw: float = 0.0
	var p_chop: float = 0.0
	var e_bolt: float = 1.0
	var d_bolt: float = exp(-54.0 * inv_sr)
	var lp_air: float = 0.0
	var s_seed: int = 711409
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_air += (w - lp_air) * 0.28
		var atk: float = minf(1.0, float(i) / (0.022 * float(SAMPLE_RATE)))
		var tail: float = pow(maxf(0.0, 1.0 - u), 0.72)
		var chop: float = 0.58 + 0.42 * sin(p_chop)
		var bolt: float = ((w - lp_air) * 0.82 + sin(p_bolt) * 0.56 + sin(p_bolt * 2.68) * 0.34) * e_bolt * 0.86
		var buzz: float = (sin(p_saw) * 0.42 + sin(p_saw * 2.0) * 0.28 + sin(p_saw * 3.0) * 0.18 + sin(p_saw * 4.52) * 0.12) * chop * atk * tail * 0.64
		var air: float = (w - lp_air) * chop * atk * tail * 0.36
		var s: float = tanh((bolt + buzz + air) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_bolt += tau_inv * lerpf(1680.0, 520.0, minf(1.0, u * 16.0))
		p_saw += tau_inv * lerpf(420.0, 890.0, pow(u, 0.78))
		p_chop += tau_inv * lerpf(32.0, 54.0, u)
		e_bolt *= d_bolt
	return _make_wav_from_pcm(bytes)


# Heavy metallic rotor blade crunch + deformed steel jam + hot spark crackle
static func _synth_rotor_crash() -> AudioStreamWAV:
	var n: int = int(0.52 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var p_sub: float = 0.0
	var p_m1: float = 0.0
	var p_m2: float = 0.0
	var p_m3: float = 0.0
	var e_sub: float = 1.0
	var d_sub: float = exp(-7.2 * inv_sr)
	var e_met: float = 0.94
	var d_met: float = exp(-11.5 * inv_sr)
	var e_spk: float = 0.85
	var d_spk: float = exp(-8.0 * inv_sr)
	var lp_lo: float = 0.0
	var lp_hi: float = 0.0
	var s_seed: int = 725917
	for i: int in range(n):
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_lo += (w - lp_lo) * 0.08
		lp_hi += (w - lp_hi) * 0.42
		var jam: float = 1.0 - 0.34 * u
		var sub: float = sin(p_sub) * e_sub * 0.64
		var clang: float = (sin(p_m1) * 0.42 + sin(p_m2) * 0.32 + sin(p_m3) * 0.22) * e_met * 0.58
		var crunch: float = (lp_lo * 1.25 + (lp_hi - lp_lo) * 0.92) * e_met * 0.48
		var spark: float = (w - lp_hi) * (2.1 if absf(w) > 0.86 else 0.32) * e_spk * 0.58
		var s: float = tanh((sub + clang + crunch + spark) * 1.25)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_sub += tau_inv * (38.0 + 76.0 * exp(-u * 13.0))
		p_m1 += tau_inv * 338.0 * jam
		p_m2 += tau_inv * 746.0 * jam
		p_m3 += tau_inv * 1315.0 * jam
		e_sub *= d_sub
		e_met *= d_met
		e_spk *= d_spk
	return _make_wav_from_pcm(bytes)


# ==============================================================================
# MILESTONE 16: DEMOLITION FINISHER ARMED & CLIMAX
# ==============================================================================

# Ominous resonant structural stress groan + rising crystalline target-lock ping (0.65 s)
static func _synth_finisher_armed() -> AudioStreamWAV:
	var n: int = int(0.65 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var ping_i: int = int(0.18 * SAMPLE_RATE)
	var p_gr: float = 0.0
	var p_sub: float = 0.0
	var p_p1: float = 0.0
	var p_p2: float = 0.0
	var e_ping: float = 0.0
	var d_ping: float = exp(-6.8 * inv_sr)
	var lp_gr: float = 0.0
	var s_seed: int = 812417
	for i: int in range(n):
		if i == ping_i:
			e_ping = 0.96
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_gr += (w - lp_gr) * 0.12
		var gr_env: float = minf(1.0, float(i) / (0.04 * float(SAMPLE_RATE))) * pow(maxf(0.0, 1.0 - u), 0.72)
		var groan: float = (sin(p_gr) * 0.44 + sin(p_gr * 2.01) * 0.28 + sin(p_gr * 3.12) * 0.16 + lp_gr * 0.38) * gr_env * 0.54
		var sub: float = sin(p_sub) * gr_env * 0.40
		var ping: float = (sin(p_p1) * 0.52 + sin(p_p2) * 0.34 + sin(p_p2 * 2.0) * 0.14) * e_ping * 0.68
		var s: float = tanh((groan + sub + ping) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_gr += tau_inv * lerpf(118.0, 68.0, u)
		p_sub += tau_inv * lerpf(56.0, 38.0, u)
		var pu: float = clampf(float(i - ping_i) / float(maxi(1, n - ping_i)), 0.0, 1.0)
		var ping_hz: float = lerpf(880.0, 1318.51, minf(1.0, pu * 2.8))
		p_p1 += tau_inv * ping_hz
		p_p2 += tau_inv * ping_hz * 1.5
		e_ping *= d_ping
	return _make_wav_from_pcm(bytes)


# Massive sub-bass drop (88->28 Hz) + cascading concrete-shatter boom + bright brass-chord swell (1.10 s)
static func _synth_finisher_climax() -> AudioStreamWAV:
	var n: int = int(1.10 * SAMPLE_RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var inv_n: float = 1.0 / float(maxi(1, n - 1))
	var tau_inv: float = TAU * inv_sr
	var swell_i: int = int(0.14 * SAMPLE_RATE)
	var c1_i: int = int(0.08 * SAMPLE_RATE)
	var p_sub: float = 0.0
	var p_b1: float = 0.0
	var p_b2: float = 0.0
	var p_b3: float = 0.0
	var p_b4: float = 0.0
	var e_sub: float = 1.0
	var d_sub: float = exp(-2.4 * inv_sr)
	var e_boom: float = 1.0
	var d_boom: float = exp(-4.8 * inv_sr)
	var lp_lo: float = 0.0
	var lp_mid: float = 0.0
	var s_seed: int = 829513
	for i: int in range(n):
		if i == c1_i:
			e_boom = minf(1.0, e_boom + 0.45)
		var u: float = float(i) * inv_n
		s_seed = (s_seed * 1664525 + 1013904223) & 0x7FFFFFFF
		var w: float = float(s_seed) * 9.3132257e-10 - 1.0
		lp_lo += (w - lp_lo) * 0.06
		lp_mid += (w - lp_mid) * 0.28
		var sub_hz: float = 28.0 + 60.0 * exp(-u * 6.8)
		var sub: float = (sin(p_sub) * 0.78 + sin(p_sub * 2.0) * 0.18) * e_sub * 0.76
		var boom: float = (lp_lo * 1.55 + (lp_mid - lp_lo) * 1.10 + (w - lp_mid) * 0.36) * e_boom * 0.62
		var sw_t: float = clampf(float(i - swell_i) / float(maxi(1, n - swell_i)), 0.0, 1.0)
		var sw_env: float = (sin(minf(1.0, sw_t * 2.6) * PI * 0.5) * pow(maxf(0.0, 1.0 - sw_t), 0.78)) if i >= swell_i else 0.0
		var b1: float = sin(p_b1) + 0.38 * sin(p_b1 * 2.0) + 0.16 * sin(p_b1 * 3.0)
		var b2: float = sin(p_b2) + 0.34 * sin(p_b2 * 2.0) + 0.14 * sin(p_b2 * 3.0)
		var b3: float = sin(p_b3) + 0.30 * sin(p_b3 * 2.0)
		var b4: float = sin(p_b4) + 0.24 * sin(p_b4 * 2.0)
		var brass: float = (b1 * 0.28 + b2 * 0.24 + b3 * 0.22 + b4 * 0.18) * sw_env * 0.56
		var s: float = tanh((sub + boom + brass) * 1.24)
		bytes.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
		p_sub += tau_inv * sub_hz
		p_b1 += tau_inv * 261.63  # C4
		p_b2 += tau_inv * 392.00  # G4
		p_b3 += tau_inv * 523.25  # C5
		p_b4 += tau_inv * 659.25  # E5
		e_sub *= d_sub
		e_boom *= d_boom
	return _make_wav_from_pcm(bytes)
