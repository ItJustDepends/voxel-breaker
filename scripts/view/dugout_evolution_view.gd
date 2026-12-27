class_name DugoutEvolutionView
extends Node3D

## Milestone 17 5-Tier Visible Dugout HQ Evolution along the forecourt sidelines
## (x = +/-15.2..19.2, z = 1.5..6.8 — clear of player infield & camera).
## Grounded on APRON_GROUND_Y, shadow-off, zero runtime allocs, zero leaks.

const ArenaCamScript := preload("res://scripts/view/arena_camera.gd")
const RubbleSimScript := preload("res://scripts/view/voxel_rubble_sim.gd")
const CinematicsScript := preload("res://scripts/view/destruction_cinematics.gd")
const BalCfgScript := preload("res://scripts/config/balance_config.gd")
const SalvageViewScript := preload("res://scripts/view/salvage_worker_view.gd")
const TitleDioramaScript := preload("res://scripts/view/title_diorama_view.gd")
const TrainingViewScript := preload("res://scripts/view/training_grounds_view.gd")

var _built: bool = false
var _tier: int = 0
var _time: float = 0.0
var _ceremony_dim: float = 0.0
var _ceremony_base_valid: bool = false
var _ceremony_base_key: float = 1.65
var _ceremony_base_amb: float = 0.42
var _tier_roots: Array[Node3D] = []
var _radar_pivots: Array[Node3D] = []
var _holo_mats: Array[StandardMaterial3D] = []
var _salvage_view: SalvageViewScript = null
var _title_diorama: TitleDioramaScript = null
var _training_view: TrainingViewScript = null


func _ready() -> void:
	_ensure_built()


func get_current_tier() -> int:
	return _tier


static func compute_dugout_tier(total_crew: int, highest_upg_tier: int, total_ascensions: int) -> int:
	if total_ascensions >= 2 or (total_ascensions >= 1 and total_crew >= 10) or highest_upg_tier >= 5:
		return 4
	if total_ascensions >= 1 or total_crew >= 8 or highest_upg_tier >= 4:
		return 3
	if total_crew >= 4 or highest_upg_tier >= 3:
		return 2
	if total_crew >= 1 or highest_upg_tier >= 2:
		return 1
	return 0


func set_tier(next_tier: int) -> void:
	_ensure_built()
	var clamped: int = clampi(next_tier, 0, 4)
	_tier = clamped
	for i: int in range(_tier_roots.size()):
		_tier_roots[i].visible = (i <= clamped)


func sync_from_sim(sim: GameSim, highest_upg_tier: int = 0) -> int:
	_ensure_built()
	if sim == null or sim.economy == null:
		return _tier
	var e := sim.economy
	var total_crew: int = (
		e.get_level("crew_rookie_batter")
		+ e.get_level("crew_pitching_cannon")
		+ e.get_level("crew_magnet_drone")
		+ e.get_level("crew_pro_slugger")
		+ e.get_level("crew_orbital_beam")
	)
	var next_t: int = compute_dugout_tier(total_crew, highest_upg_tier, e.total_ascensions)
	if next_t != _tier:
		set_tier(next_t)
	return _tier


func tick(dt: float) -> void:
	if not _built or dt <= 0.0:
		return
	_time += clampf(dt, 0.0, 0.1)
	if _tier >= 3:
		for i: int in range(_radar_pivots.size()):
			_radar_pivots[i].rotation.y = _time * (1.35 if i % 2 == 0 else -1.15)
	if _tier >= 4:
		var pulse: float = 0.5 + 0.5 * sin(_time * 4.2)
		for i: int in range(_holo_mats.size()):
			var c: Color = Color(0.24, 0.94, 1.0).lerp(Color(1.0, 0.84, 0.22), pulse if i % 2 == 0 else 1.0 - pulse)
			_holo_mats[i].albedo_color = Color(c.r, c.g, c.b, lerpf(0.45, 0.88, pulse))
			_holo_mats[i].emission = c
			_holo_mats[i].emission_energy_multiplier = lerpf(1.4, 3.0, pulse)


func sync_m17_frame(sim: GameSim, dt: float, vfx: DebrisVfx, aud: AudioManager) -> void:
	tick(dt)
	if sim == null:
		return
	var opp_v: Variant = sim.get("opportunities")
	if opp_v is Object:
		var opp_snap: Dictionary = (opp_v as Object).get_snapshot()
		vfx.sync_opportunity_beacon(opp_snap, dt)
	var cm_v: Variant = sim.get("combo_momentum")
	var frenzy: bool = (sim.economy != null and not sim.economy.active_frenzies.is_empty())
	var grace_active: bool = false
	if cm_v is Object:
		if float((cm_v as Object).get("multiball_timer")) > 0.0:
			frenzy = true
		grace_active = bool((cm_v as Object).get("grace_active"))
	aud.sync_crowd_state(sim.phase, sim.combo, frenzy, dt, grace_active)
	if _salvage_view != null:
		var workers_v: Variant = sim.get("workers")
		var salvage_v: Variant = (workers_v as Object).get("salvage") if workers_v is Object else null
		_salvage_view.sync_from_salvage(salvage_v as RefCounted if salvage_v is RefCounted else null, dt)
	if _title_diorama != null:
		var rm: bool = bool(vfx.get("_reduced_motion")) if vfx != null else false
		_title_diorama.sync_for_phase(sim.phase, dt, rm)
	if _training_view != null:
		_training_view.sync_from_sim(sim, dt)


func get_salvage_worker_view() -> SalvageViewScript:
	_ensure_built()
	return _salvage_view


func get_title_diorama_view() -> TitleDioramaScript:
	_ensure_built()
	return _title_diorama


func get_training_grounds_view() -> TrainingViewScript:
	_ensure_built()
	return _training_view


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	position = Vector3(0.0, VoxelTypes.APRON_GROUND_Y, 0.0)
	_tier_roots.clear()
	_radar_pivots.clear()
	_holo_mats.clear()

	var t0 := _make_tier_node("DugoutTier0_WoodBench")
	var t1 := _make_tier_node("DugoutTier1_SteelRack")
	var t2 := _make_tier_node("DugoutTier2_MetalAwning")
	var t3 := _make_tier_node("DugoutTier3_CommandBunker")
	var t4 := _make_tier_node("DugoutTier4_OrbitalHQ")

	_build_tier0_wood_bench(t0)
	_build_tier1_steel_rack(t1)
	_build_tier2_metal_awning(t2)
	_build_tier3_command_bunker(t3)
	_build_tier4_orbital_hq(t4)
	_salvage_view = SalvageViewScript.new()
	_salvage_view.name = "SalvageWorkerView"
	add_child(_salvage_view)
	_title_diorama = TitleDioramaScript.new()
	_title_diorama.name = "TitleDioramaView"
	add_child(_title_diorama)
	_training_view = TrainingViewScript.new()
	_training_view.name = "TrainingGroundsView"
	add_child(_training_view)
	set_tier(_tier)


func _make_tier_node(node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	add_child(n)
	_tier_roots.append(n)
	return n


func _build_tier0_wood_bench(root: Node3D) -> void:
	var wood := _matte_mat(Color(0.56, 0.38, 0.22), 0.86)
	var crate_wood := _matte_mat(Color(0.68, 0.50, 0.28), 0.88)
	var bucket_mat := _matte_mat(Color(0.18, 0.42, 0.72), 0.55)
	var ball_mat := _matte_mat(Color(0.96, 0.94, 0.88), 0.65)
	# Right sideline wooden batting bench + plywood crate + ball bucket
	_box(root, Vector3(16.4, 0.55, 3.8), Vector3(0.75, 0.14, 3.6), wood)
	_box(root, Vector3(16.4, 0.26, 2.3), Vector3(0.65, 0.52, 0.22), wood)
	_box(root, Vector3(16.4, 0.26, 5.3), Vector3(0.65, 0.52, 0.22), wood)
	_box(root, Vector3(17.4, 0.48, 6.2), Vector3(1.1, 0.96, 1.1), crate_wood)
	_box(root, Vector3(15.6, 0.34, 1.8), Vector3(0.56, 0.68, 0.56), bucket_mat)
	for dx: float in [-0.12, 0.12]:
		_box(root, Vector3(15.6 + dx, 0.74, 1.8), Vector3(0.18, 0.18, 0.18), ball_mat)
	# Left sideline mirror tool crate
	_box(root, Vector3(-16.6, 0.42, 4.4), Vector3(1.0, 0.84, 1.2), crate_wood)


func _build_tier1_steel_rack(root: Node3D) -> void:
	var steel := _metal_mat(Color(0.46, 0.50, 0.56), 0.78, 0.36)
	var ammo := _matte_mat(Color(0.32, 0.42, 0.28), 0.78)
	var lamp := _glow_mat(Color(1.0, 0.90, 0.62), 2.4)
	# Steel batting rack + spare bats
	_box(root, Vector3(16.2, 0.75, 6.9), Vector3(0.55, 1.5, 1.8), steel)
	for bz: float in [6.3, 6.9, 7.5]:
		_box(root, Vector3(16.05, 0.88, bz), Vector3(0.14, 1.15, 0.14), _matte_mat(Color(0.76, 0.58, 0.34), 0.6))
	# Grounded worklight stanchion + stacked ammo crates
	_box(root, Vector3(17.6, 1.4, 1.8), Vector3(0.22, 2.8, 0.22), steel)
	_box(root, Vector3(17.4, 2.85, 1.8), Vector3(0.55, 0.38, 0.65), lamp)
	_box(root, Vector3(-16.6, 1.18, 4.4), Vector3(0.92, 0.68, 1.05), ammo)
	_box(root, Vector3(-16.4, 0.38, 2.6), Vector3(1.1, 0.76, 0.95), ammo)


func _build_tier2_metal_awning(root: Node3D) -> void:
	var frame := _metal_mat(Color(0.26, 0.30, 0.36), 0.80, 0.40)
	var roof := _metal_mat(Color(0.36, 0.42, 0.50), 0.68, 0.48)
	var console_glow := _glow_mat(Color(0.22, 0.92, 1.0), 2.2)
	var score_glow := _glow_mat(Color(1.0, 0.76, 0.18), 2.4)
	# Covered steel dugout awning (4 grounded posts + roof)
	for px: float in [15.5, 18.2]:
		for pz: float in [1.6, 6.8]:
			_box(root, Vector3(px, 1.85, pz), Vector3(0.26, 3.7, 0.26), frame)
	_box(root, Vector3(16.85, 3.78, 4.2), Vector3(3.3, 0.24, 5.8), roof)
	# Glowing neon scoreboard fascia strip + tactical console
	_box(root, Vector3(15.22, 3.52, 4.2), Vector3(0.16, 0.42, 4.6), score_glow)
	_box(root, Vector3(-16.8, 0.68, 5.8), Vector3(1.2, 1.36, 1.6), frame)
	_box(root, Vector3(-16.18, 1.16, 5.8), Vector3(0.12, 0.56, 1.35), console_glow)


func _build_tier3_command_bunker(root: Node3D) -> void:
	var armor := _metal_mat(Color(0.22, 0.25, 0.30), 0.82, 0.38)
	var dish_mat := _metal_mat(Color(0.74, 0.78, 0.84), 0.76, 0.28)
	var tank_cyan := _glow_mat(Color(0.26, 0.94, 1.0), 2.0)
	var tank_amber := _glow_mat(Color(1.0, 0.56, 0.14), 2.0)
	# Industrial command bunker rear wall + left armored bunker
	_box(root, Vector3(18.4, 2.0, 4.2), Vector3(0.65, 4.0, 5.8), armor)
	_box(root, Vector3(-17.8, 1.9, 4.2), Vector3(2.4, 3.8, 5.2), armor)
	# Elemental conduit tanks
	_box(root, Vector3(-16.4, 1.35, 2.0), Vector3(0.75, 2.7, 0.75), tank_cyan)
	_box(root, Vector3(-16.4, 1.35, 6.4), Vector3(0.75, 2.7, 0.75), tank_amber)
	# Twin spinning rooftop radar dishes
	for side_pos: Vector3 in [Vector3(17.2, 4.15, 2.6), Vector3(-17.6, 4.05, 4.2)]:
		var piv := Node3D.new()
		piv.position = side_pos
		root.add_child(piv)
		_box(piv, Vector3(0.0, 0.45, 0.0), Vector3(0.32, 0.9, 0.32), armor)
		_box(piv, Vector3(0.0, 0.95, 0.35), Vector3(1.5, 0.95, 0.18), dish_mat)
		_box(piv, Vector3(0.0, 0.95, 0.65), Vector3(0.14, 0.14, 0.55), tank_cyan)
		_radar_pivots.append(piv)


func _build_tier4_orbital_hq(root: Node3D) -> void:
	var obsidian := _metal_mat(Color(0.14, 0.16, 0.22), 0.88, 0.28)
	var gold := _metal_mat(Color(0.96, 0.76, 0.22), 0.85, 0.26)
	for i: int in range(2):
		var hm := StandardMaterial3D.new()
		hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		hm.albedo_color = Color(0.24, 0.94, 1.0, 0.72)
		hm.emission_enabled = true
		hm.emission = Color(0.24, 0.94, 1.0)
		hm.emission_energy_multiplier = 2.2
		_holo_mats.append(hm)
	# Grounded orbital sky-spire pylons & pulsing holo-pillars on both sidelines
	for side_i: int in range(2):
		var sx: float = 18.8 if side_i == 0 else -18.8
		_box(root, Vector3(sx, 5.2, 1.4), Vector3(1.1, 10.4, 1.1), obsidian)
		_box(root, Vector3(sx, 10.6, 1.4), Vector3(1.35, 0.55, 1.35), gold)
		_box(root, Vector3(sx, 6.2, 1.4), Vector3(0.52, 8.8, 0.52), _holo_mats[side_i])
		_box(root, Vector3(sx, 4.4, 6.8), Vector3(0.95, 8.8, 0.95), obsidian)
		_box(root, Vector3(sx, 9.0, 6.8), Vector3(1.15, 0.45, 1.15), gold)
		_box(root, Vector3(sx, 5.2, 6.8), Vector3(0.45, 7.2, 0.45), _holo_mats[1 - side_i])


func handle_m17_event(
	ev: Dictionary,
	ev_type: String,
	vfx: DebrisVfx,
	aud: AudioManager,
	cam: ArenaCamScript,
	rubble: RubbleSimScript = null
) -> bool:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	match ev_type:
		"combo_tier_reached":
			var tier: int = int(ev.get("tier", 1))
			vfx.spawn_tier_evolution_burst(pos, clampi(tier, 1, 5))
			if tier >= 4:
				aud.play_stadium_horn(pos)
			cam.add_trauma(clampf(0.12 + float(tier) * 0.05, 0.14, 0.36))
		"stadium_demolition_event":
			vfx.spawn_stadium_cataclysm(pos)
			if rubble != null and ev.has("rubble_positions"):
				var rp: Variant = ev.get("rubble_positions")
				if rp is PackedVector3Array and not (rp as PackedVector3Array).is_empty():
					rubble.spawn_from_voxel_list(rp as PackedVector3Array, ev.get("rubble_colors", PackedColorArray()), pos, 9.5)
			aud.play_stadium_horn(pos)
			aud.play_finisher_climax(pos)
			cam.add_trauma(0.56)
			cam.add_fov_punch(1.90)
		"golden_opportunity_spawned":
			aud.play_golden_spawn()
			vfx.spawn_blast_light(pos, Color(1.0, 0.86, 0.22), 14.0, 6.5, 0.24)
		"golden_opportunity_claimed":
			var kind: int = int(ev.get("kind", 1))
			vfx.spawn_opportunity_claimed(pos, kind)
			aud.play_golden_smash()
			if kind == 2 or kind == 4:
				aud.play_stadium_horn(pos)
			cam.add_trauma(0.36)
			cam.add_fov_punch(1.55)
		"last_core_highlighted":
			aud.play_core_highlight(pos)
			vfx.spawn_blast_light(pos, Color(0.24, 0.94, 1.0), 12.0, 5.5, 0.22)
		"last_core_homing_active":
			aud.play_core_homing_lock(pos)
			vfx.spawn_blast_light(pos, Color(1.0, 0.88, 0.16), 14.0, 7.0, 0.26)
			cam.add_trauma(0.14)
		"loaner_crew_deployed":
			aud.play_loaner_deployed()
			vfx.spawn_team_hype_pulse(pos)
		"projectile_synergy":
			var sid: String = str(ev.get("synergy_id", ""))
			var phase: String = str(ev.get("phase", ""))
			var newly: bool = bool(ev.get("newly_discovered", false))
			vfx.spawn_synergy_effect(ev)
			aud.play_synergy(sid, pos, newly, phase)
			if rubble != null and ev.has("rubble_positions"):
				var rp: Variant = ev.get("rubble_positions")
				if rp is PackedVector3Array and not (rp as PackedVector3Array).is_empty():
					rubble.spawn_from_voxel_list(rp as PackedVector3Array, ev.get("rubble_colors", PackedColorArray()), pos, 9.0)
			var is_sing_boom: bool = (sid == "SINGULARITY_DETONATION" and phase != "implode")
			if is_sing_boom or newly:
				aud.play_stadium_horn(pos)
			cam.add_trauma(0.48 if is_sing_boom else (0.14 if phase == "implode" else 0.28))
			if is_sing_boom:
				cam.add_fov_punch(1.75)
		"window_shatter":
			var wpos: Variant = ev.get("positions", PackedVector3Array())
			var wcnt: int = int(ev.get("count", 4))
			if wpos is PackedVector3Array and not (wpos as PackedVector3Array).is_empty():
				vfx.spawn_window_shatter(wpos as PackedVector3Array)
			else:
				vfx.spawn_window_shatter(PackedVector3Array([pos]))
			aud.play_window_shatter(pos, wcnt)
		"legendary_bell_ringer":
			vfx.spawn_bell_ringer_shockwave(pos)
			aud.play_shockwave_ripple(1.15, pos)
			cam.add_trauma(0.32)
			cam.trigger_major_impact_response(pos, 0.92, 0.20)
		"legendary_splinter":
			vfx.spawn_splinter_cascade(pos)
			cam.add_trauma(0.14)
		"legendary_demo_derby":
			vfx.spawn_demo_derby_launch(pos)
			cam.add_trauma(0.24)
			cam.add_fov_punch(1.15)
		"crew_celebrate":
			vfx.spawn_crew_celebration(pos)
			aud.play_crowd_gasp(pos)
		"crew_promoted":
			vfx.spawn_crew_celebration(pos)
			vfx.spawn_tier_evolution_burst(pos, 2)
			aud.play_tier_evolution(2)
		_:
			return false
	return true


func apply_ceremony_dim(dim_t: float, key_light: DirectionalLight3D, env: Environment) -> void:
	if key_light == null or env == null:
		return
	if dim_t < 0.0 or not _ceremony_base_valid:
		_ceremony_base_key = key_light.light_energy
		_ceremony_base_amb = env.ambient_light_energy
		_ceremony_base_valid = true
	if dim_t >= 0.0:
		_ceremony_dim = clampf(dim_t, 0.0, 1.0)
	key_light.light_energy = _ceremony_base_key * lerpf(1.0, 0.24, _ceremony_dim)
	env.ambient_light_energy = _ceremony_base_amb * lerpf(1.0, 0.30, _ceremony_dim)


func get_ceremony_dim() -> float:
	return _ceremony_dim


func handle_m21_falling_event(
	t: String,
	d: Dictionary,
	vfx: DebrisVfx,
	aud: AudioManager,
	cam: ArenaCamScript
) -> bool:
	var pos: Vector3 = d.get("pos", Vector3.ZERO)
	var cnt: int = int(d.get("count", 18))
	match t:
		"collapse_creak":
			aud.play_structure_creak(pos, cnt)
			aud.play_crowd_gasp(pos)
		"collapse_joint_dust":
			vfx.spawn_collapse_joint_dust(pos, float(d.get("spread_x", 2.4)), cnt)
		"collapse_loose_bricks":
			vfx.spawn_precollapse_loose_bricks(pos, float(d.get("spread_x", 2.2)), cnt)
		"collapse_section_crack":
			vfx.spawn_collapse_section_crack(pos, float(d.get("spread_x", 3.0)), cnt)
			aud.play_collapse_crack(pos, cnt)
			cam.add_trauma(0.16)
			cam.trigger_major_impact_response(pos, 0.72, 0.18)
		"collapse_topple_dust":
			vfx.emit_collapse_dust_cloud(pos, float(d.get("spread_x", 2.8)), Color(0.64, 0.60, 0.54), mini(14, maxi(6, cnt / 10)))
		"collapse_dust":
			vfx.spawn_collapse_dust(pos, 4, 1.6)
		_:
			return false
	return true


func apply_m21_impact_feel(
	ev: Dictionary,
	ev_type: String,
	sim: GameSim,
	is_farm: bool,
	reduced_motion: bool,
	vfx: DebrisVfx,
	cam: ArenaCamScript,
	cin: CinematicsScript
) -> void:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	var active_balls: int = _count_active_balls(sim)
	var src: String = str(ev.get("source", "ball"))
	var is_auto: bool = (src == "worker" or src == "cannon" or src == "auto" or bool(ev.get("automated", false)))
	match ev_type:
		"brick_break":
			var am: int = int(ev.get("audio_mat", VoxelTypes.AudioMaterial.STONE))
			if pos.y >= 3.2 and (am == VoxelTypes.AudioMaterial.STONE or am == VoxelTypes.AudioMaterial.WOOD):
				vfx.spawn_ceiling_dust_trickle(pos, 1.4)
			if not is_auto and int(ev.get("kind", VoxelTypes.BrickKind.STANDARD)) == VoxelTypes.BrickKind.CORE:
				cin.trigger_tapered_hitstop(CinematicsScript.HITSTOP_ORDINARY_DUR, active_balls, false, is_farm, reduced_motion)
				cam.trigger_major_impact_response(pos, 0.78, 0.18)
		"explosion":
			var rad: float = float(ev.get("radius", 2.2))
			if rad >= 2.6:
				cam.trigger_major_impact_response(pos, clampf(0.55 + rad * 0.12, 0.60, 1.25), 0.20)
		"collapse", "chunk_detached":
			var cnt: int = int(ev.get("count", ev.get("voxel_count", 16)))
			if cnt >= 60:
				cam.trigger_major_impact_response(pos, clampf(float(cnt) / 180.0, 0.55, 1.35), 0.22)
		"bat_hit":
			var grade: int = int(ev.get("grade", VoxelTypes.HitGrade.GOOD))
			var meteor: bool = bool(ev.get("meteor", false))
			if meteor:
				cin.trigger_tapered_hitstop(CinematicsScript.HITSTOP_HEAVY_DUR, active_balls, is_auto, is_farm, reduced_motion)
				cam.trigger_major_impact_response(pos + Vector3(0.0, 0.0, -3.0), 1.15, 0.22)
			elif grade == VoxelTypes.HitGrade.SWEET_SPOT:
				cin.trigger_tapered_hitstop(CinematicsScript.HITSTOP_HEAVY_DUR * 0.85, active_balls, is_auto, is_farm, reduced_motion)
				cam.trigger_major_impact_response(pos + Vector3(0.0, 0.0, -3.0), 0.85, 0.18)
			elif grade == VoxelTypes.HitGrade.GOOD:
				cin.trigger_tapered_hitstop(CinematicsScript.HITSTOP_ORDINARY_DUR, active_balls, is_auto, is_farm, reduced_motion)


static func _count_active_balls(sim: GameSim) -> int:
	if sim == null or sim.balls.is_empty():
		return 1
	var n: int = 0
	for b: VoxelTypes.BallState in sim.balls:
		if b != null and b.active:
			n += 1
	return maxi(1, n)


static func should_play_stage_intro(meta: Dictionary, skip_auto: bool, reduced_motion: bool) -> bool:
	if skip_auto or reduced_motion:
		return false
	if bool(meta.get("is_farm_repeat", false)) or bool(meta.get("auto_advance_enabled", false)) or bool(meta.get("skip_intro", false)):
		return false
	return true


static func spawn_stage_clear_crumble(cv: Variant, vfx: DebrisVfx) -> void:
	if not (cv is Array):
		return
	var cr: Array = cv
	var mx: int = mini(cr.size(), 32)
	var st: int = maxi(1, cr.size() / maxi(1, mx))
	var idx: int = 0
	var sp: int = 0
	while idx < cr.size() and sp < mx:
		if cr[idx] is Dictionary:
			var d: Dictionary = cr[idx]
			vfx.spawn_brick_break(d.get("pos", Vector3.ZERO), d.get("color", Color(0.65, 0.62, 0.56)), VoxelTypes.BrickKind.STANDARD)
		idx += st
		sp += 1


static func apply_void_wells(sim: GameSim, dt: float, accum: float, rubble: RubbleSimScript, vfx: DebrisVfx) -> float:
	if sim.void_wells == null or sim.void_wells.get_active_count() == 0:
		return 0.0
	var next_acc: float = accum + dt
	var emit_swirl: bool = next_acc >= 0.06
	if emit_swirl:
		next_acc = 0.0
	for w: RefCounted in sim.void_wells.get_wells():
		if not w.active:
			continue
		rubble.apply_attractor(w.pos, w.radius * 1.35, 22.0 * (w.pull / BalCfgScript.VOID_PULL_STRENGTH), dt)
		if emit_swirl:
			vfx.tick_void_well(w.pos, w.radius, clampf(w.ttl / maxf(0.01, w.max_ttl), 0.0, 1.0))
	return next_acc


static func _box(parent: Node3D, pos: Vector3, sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _matte_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


static func _metal_mat(col: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	return m


static func _glow_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.22
	return m


static func build_scenic_skirt_multimesh(data: Dictionary) -> MultiMeshInstance3D:
	var xfs_v: Variant = data.get("transforms", [])
	if not (xfs_v is Array) or (xfs_v as Array).is_empty():
		return null
	var xfs: Array = xfs_v
	var n: int = xfs.size()
	var cols: PackedColorArray = data.get("colors", PackedColorArray())
	var ems: PackedFloat32Array = data.get("emissive", PackedFloat32Array())
	var ub := BoxMesh.new()
	ub.size = Vector3.ONE
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode blend_mix,depth_draw_opaque,cull_back,diffuse_lambert,specular_schlick_ggx;\nuniform float u_inv_vs=2.1333333;\nvarying flat vec3 v_col;varying flat float v_emit;varying vec3 v_wp;varying flat vec3 v_wn;\nfloat h31(vec3 p){p=fract(p*vec3(.1031,.103,.0973));p+=dot(p,p.yxz+33.33);return fract((p.x+p.y)*p.z);}\nvoid vertex(){v_col=COLOR.rgb;v_emit=INSTANCE_CUSTOM.r;v_wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;v_wn=normalize((MODEL_MATRIX*vec4(NORMAL,0.)).xyz);}\nvoid fragment(){float j=(h31(floor((v_wp-v_wn*.01)*u_inv_vs))-.5)*.1;ALBEDO=clamp(v_col*(1.+j)*(1.+v_wn.y*.06-abs(v_wn.x)*.03),vec3(0.),vec3(1.));ROUGHNESS=v_emit>.05?.25:.9;METALLIC=0.;SPECULAR=.14;EMISSION=v_col*v_emit;}\n"
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter("u_inv_vs", 1.0 / maxf(0.05, float(data.get("voxel_size", VoxelTypes.GRID_VOXEL_SIZE))))
	ub.material = sm
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = ub
	mm.instance_count = n
	for i: int in range(n):
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_color(i, cols[i] if i < cols.size() else Color(0.55, 0.52, 0.46))
		mm.set_instance_custom_data(i, Color(ems[i] if i < ems.size() else 0.0, 0.0, 0.0, 0.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ScenicVoxelSkirtMM"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-48.0, -2.0, -78.0), Vector3(96.0, 34.0, 102.0))
	return mmi
