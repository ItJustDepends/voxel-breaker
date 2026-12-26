class_name SimEventIngestor
extends RefCounted

## Simulation event ingestion, currency/unlock attribution, collapse scoring,
## boss/stage-modifier lifecycle, contracts, custom .vox stage loading, and stage-clear settlement.
## Delegates projectile evolutions to EvolutionImpactResolver and legendary gear /
## collection / prestige / offline hooks to EquipmentEffectSystem.
##
## Intentionally stores NO strong back-reference to GameSim (zero Node deps).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const StageBuilderScript := preload("res://scripts/levels/stage_builder.gd")
const BossStageBuilderScript := preload("res://scripts/levels/boss_stage_builder.gd")
const StageModifiersScript := preload("res://scripts/sim/stage_modifiers.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const EquipmentEffectSystemScript := preload("res://scripts/sim/equipment_effect_system.gd")
const EvolutionImpactResolverScript := preload("res://scripts/sim/evolution_impact_resolver.gd")
const DemolitionPhaseSystemScript := preload("res://scripts/sim/demolition_phase_system.gd")

const STAGE_CLEAR_BONUS: int = 2500
const CRUMBLE_VOXEL_BONUS: int = 15
const COLLAPSE_VOXEL_BONUS: int = 15
const PARRY_HAZARD_BONUS: int = 350
const METEOR_STREAK_REQUIRED: int = 3
const CLEAR_AVALANCHE_DURATION: float = 1.80
const EARTHQUAKE_INTERVAL: float = 9.0
const _LEDGER_IDS: Array[String] = ["scrap", "shards", "essence", "permits", "relics"]

var equipment_fx: EquipmentEffectSystemScript = EquipmentEffectSystemScript.new()
var evo_resolver: EvolutionImpactResolverScript = EvolutionImpactResolverScript.new()
var demo_phases: DemolitionPhaseSystemScript = DemolitionPhaseSystemScript.new()
var _demo_stage_sig: int = -1
var _demo_core_damaged: bool = false
var _auto_refine_timer: float = 0.0


func ingest_weapon_events(
	sim: Variant,
	weapon_evs: Array[Dictionary],
	out_events: Array[Dictionary]
) -> void:
	for wev: Dictionary in weapon_evs:
		var wtype: String = str(wev.get("type", ""))
		if wtype == "bat_hit":
			sim.stage_max_ball_speed = maxf(sim.stage_max_ball_speed, float(wev.get("speed", 0.0)))
			var grade: int = int(wev.get("grade", 0))
			if grade == VoxelTypes.HitGrade.SWEET_SPOT:
				sim.sweet_spot_streak += 1
				sim.player.reset_dash_cooldown()
				sim.economy.bump_rally_fever(0.50)
				sim.economy.trigger_team_hype(sim.sweet_spot_streak)
				sim.workers.shave_orbital_cooldown(1.2)
				out_events.append({
					"type": "team_hype",
					"tier": sim.economy.team_hype_tier,
					"pos": sim.player.state.pos,
				})
				if sim.sweet_spot_streak >= METEOR_STREAK_REQUIRED:
					sim.meteor_active = true
				if sim.economy != null and sim.economy.has_legendary_effect("perfect_chain_lightning"):
					equipment_fx.trigger_thunderclap(sim, out_events)
			elif grade == VoxelTypes.HitGrade.GOOD:
				sim.economy.bump_rally_fever(0.25)
			else:
				sim.economy.bump_rally_fever(0.12)
				sim.sweet_spot_streak = 0
				sim.meteor_active = false
			sim.hitstop_timer = maxf(sim.hitstop_timer, float(wev.get("hitstop", 0.0)))
			if sim.active_modifier_id == "overcharged":
				var hit_b: VoxelTypes.BallState = sim._get_ball_by_id(int(wev.get("ball_id", 0)))
				if hit_b != null and hit_b.active:
					hit_b.overcharged = true
				wev["overcharged"] = true
			sim._intercept.reset_tti_cue()
			out_events.append(wev)
		elif wtype == "golden_pinata_smashed":
			sim._pinata_sys.resolve_reward(sim, wev, out_events)
		elif wtype == "hazard_parried":
			sim.score += PARRY_HAZARD_BONUS
			sim.high_score = maxi(sim.high_score, sim.score)
			var parry_scrap: float = sim._award_voxel_scrap(15.0, 1.5, "manual")
			sim.hitstop_timer = maxf(sim.hitstop_timer, float(wev.get("hitstop", 0.045)))
			wev["score_add"] = PARRY_HAZARD_BONUS
			wev["scrap_add"] = parry_scrap
			out_events.append(wev)
		else:
			out_events.append(wev)


func ingest_worker_events(
	sim: Variant,
	worker_evs: Array[Dictionary],
	out_events: Array[Dictionary]
) -> void:
	for we: Dictionary in worker_evs:
		var wet: String = str(we.get("type", ""))
		if wet == "brick_break":
			var awarded: int = sim._register_brick_break_score(int(we.get("score", 100)), false)
			var scrap_g: float = sim._award_voxel_scrap(base_voxel_scrap_for_event(we), 1.0, "crew")
			sim.record_impact_scrap(scrap_g, _crew_label(sim, we))
			sim.stage_voxels_destroyed += 1
			equipment_fx.record_voxels(sim, 1)
			equipment_fx.record_material(sim, int(we.get("mat_id", 0)))
			we["combo"] = sim.combo
			we["score_add"] = awarded
			we["scrap_add"] = scrap_g
			award_special_break_currencies(sim, we, out_events)
			out_events.append(we)
		elif wet == "turret_frozen":
			award_turret_freeze_essence(sim, we, out_events)
			out_events.append(we)
		elif wet == "orbital_strike":
			var orb_cnt: int = maxi(40, int(we.get("destroyed_count", 80)))
			sim.stage_voxels_destroyed += orb_cnt
			equipment_fx.record_voxels(sim, orb_cnt)
			var orb_s: float = sim._award_voxel_scrap(float(orb_cnt) * 0.75, 2.0, "crew")
			we["scrap_add"] = orb_s
			sim.record_impact_scrap(orb_s, "Orbital Strike")
			out_events.append(we)
		elif wet == "explosion":
			var exp_cnt: int = maxi(6, int(we.get("destroyed_count", 16)))
			sim.stage_voxels_destroyed += exp_cnt
			equipment_fx.record_voxels(sim, exp_cnt)
			var exp_s: float = sim._award_voxel_scrap(float(exp_cnt) * 0.45, 1.25, "crew")
			we["scrap_add"] = exp_s
			sim.record_impact_scrap(exp_s, _crew_label(sim, we))
			out_events.append(we)
		else:
			if (wet == "worker_hit" or wet == "cannon_fire") and we.has("ball_id"):
				var wb: VoxelTypes.BallState = sim._get_ball_by_id(int(we["ball_id"]))
				if wb != null and sim.economy != null:
					wb.evolution_id = sim.economy.get_active_evolution_id(wb.element)
			out_events.append(we)


func ingest_physics_events(
	sim: Variant,
	phys_events: Array[Dictionary],
	out_events: Array[Dictionary]
) -> void:
	var called_target: Dictionary = sim.grid.get_called_shot_target()
	var has_called_target: bool = bool(called_target.get("active", false))
	var called_cell: Vector3i = Vector3i(called_target.get("cell", Vector3i(-1, -1, -1))) if has_called_target else Vector3i(-1, -1, -1)

	var core_hit: bool = false
	for ev: Dictionary in phys_events:
		var ev_type: String = str(ev["type"])
		match ev_type:
			"brick_break":
				if int(ev.get("kind", 0)) == VoxelTypes.BrickKind.CORE:
					core_hit = true
				_ingest_phys_brick_break(sim, ev, has_called_target, called_cell, out_events)
			"brick_hit":
				if int(ev.get("kind", 0)) == VoxelTypes.BrickKind.CORE:
					core_hit = true
				_ingest_phys_brick_hit(sim, ev, has_called_target, called_cell, out_events)
			"shield_deflect", "bumper_hit", "wall_bounce", "forecourt_hop", "vault_unlock", "shield_drop", "split_gate", "lightning_flyby", "crit_demolition", "rebar_exposed", "overpenetration_bore":
				out_events.append(ev)
			"ball_missed":
				var missed_b: VoxelTypes.BallState = sim._get_ball_by_id(int(ev.get("ball_id", 0)))
				if missed_b != null:
					if not missed_b.missed_by_player:
						missed_b.missed_by_player = true
						sim._break_player_combo(out_events)
					if not missed_b.is_split_echo:
						missed_b.recycle_timer = sim.get_ball_recycle_delay()
				sim.economy.rally_fever = maxf(1.0, sim.economy.rally_fever * 0.80)
				sim.active_ball_count = sim._count_active_balls()
				ev["remaining_balls"] = sim.active_ball_count
				ev["lives_left"] = sim.lives
				out_events.append(ev)
				if sim.active_ball_count <= 0 and sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) <= 0:
					sim._break_player_combo(out_events)
					sim._reset_ball_for_serve()
					sim.phase = VoxelTypes.GamePhase.SERVE
	_sync_demo_phase(sim, out_events, core_hit)


func _sync_demo_phase(sim: Variant, out_events: Array[Dictionary], core_hit: bool = false) -> void:
	var g: VoxelGrid = sim.grid
	var sig: int = (int(sim.stage_index) * 10007) ^ (g.building_voxels_initial * 31) ^ (g.total_cores * 7) if g != null else -1
	if sig != _demo_stage_sig or (sim.stage_voxels_destroyed == 0 and demo_phases.current_phase != DemolitionPhaseSystemScript.DemoPhase.BREACH):
		_demo_stage_sig = sig
		_demo_core_damaged = false
		demo_phases.reset()
		if sim.workers != null: sim.workers.salvage.reset_stage()
	if core_hit:
		_demo_core_damaged = true
	var fin_armed: bool = sim.finisher != null and bool(sim.finisher.armed)
	var fin_trig: bool = sim.finisher != null and bool(sim.finisher.triggered)
	demo_phases.evaluate(g, sim.phase, fin_armed, fin_trig, int(sim.stage_max_collapse), _demo_core_damaged, out_events, sim.economy, int(sim.stage_number), sim.is_temporary_mode_active())


func _ingest_phys_brick_break(
	sim: Variant,
	ev: Dictionary,
	has_called_target: bool,
	called_cell: Vector3i,
	out_events: Array[Dictionary]
) -> void:
	var hit_src: String = str(ev.get("hit_source", "crew" if bool(ev.get("worker_shot", false)) else "player"))
	var is_player_hit: bool = (hit_src == "player")
	var is_flyby: bool = bool(ev.get("flyby", false))
	var scrap_bucket: String = "elemental" if is_flyby else ("crew" if hit_src == "crew" else "manual")
	var awarded: int = sim._register_brick_break_score(int(ev.get("score", 100)), is_player_hit)
	var base_v_scrap: float = base_voxel_scrap_for_event(ev)
	var d_mult: float = clampf(float(ev.get("dmg_mult", 1.0)), 1.0, 20.0)
	var scrap_gained: float = sim._award_voxel_scrap(base_v_scrap * (1.0 + 0.08 * log(d_mult)), 1.0, scrap_bucket)
	sim.record_impact_scrap(scrap_gained, "Player" if is_player_hit else _crew_label(sim, ev))
	var extra_v: int = 0
	var crater_cells: Variant = ev.get("crater_cells", [])
	if crater_cells is Array and not (crater_cells as Array).is_empty():
		extra_v = (crater_cells as Array).size()
	else:
		extra_v = maxi(0, int(ev.get("extra_broken", 0)))
	sim.stage_voxels_destroyed += 1 + extra_v
	equipment_fx.record_voxels(sim, 1 + extra_v)
	equipment_fx.record_material(sim, int(ev.get("mat_id", 0)))
	ev["combo"] = sim.combo
	ev["score_add"] = awarded
	ev["scrap_add"] = scrap_gained
	if not ev.has("remaining_cores"):
		ev["remaining_cores"] = sim.grid.remaining_cores
	if int(ev.get("kind", 0)) == VoxelTypes.BrickKind.CORE and not ev.has("core_cluster_destroyed"):
		ev["core_cluster_destroyed"] = false
	award_special_break_currencies(sim, ev, out_events)
	if sim.workers != null: sim.workers.salvage.ingest_destruction_event(ev)
	out_events.append(ev)
	if is_player_hit and bool(ev.get("direct", false)) and has_called_target and ev.has("cell") and Vector3i(ev["cell"]) == called_cell:
		out_events.append({
			"type": "called_shot_hit",
			"cell": called_cell,
			"pos": ev.get("pos", Vector3.ZERO),
			"source": "player",
			"direct": true,
		})
	if not is_flyby:
		evo_resolver.handle_special_brick_impact(sim, ev, true, out_events, self)
		if is_player_hit:
			equipment_fx.tick_demo_order(sim, ev.get("pos", Vector3.ZERO), out_events)
			sim.combo_momentum.evaluate_combo(sim, sim.combo, ev.get("pos", Vector3.ZERO), out_events)
		sim.opportunities.try_claim_at(sim, ev.get("pos", Vector3.ZERO), out_events)
		_try_execute_finisher_on_struct_event(sim, ev, out_events)


func _ingest_phys_brick_hit(
	sim: Variant,
	ev: Dictionary,
	has_called_target: bool,
	called_cell: Vector3i,
	out_events: Array[Dictionary]
) -> void:
	var hit_src_h: String = str(ev.get("hit_source", "player"))
	var hit_bucket: String = "elemental" if bool(ev.get("flyby", false)) else ("crew" if hit_src_h == "crew" else "manual")
	var hit_scrap: float = sim._award_voxel_scrap(0.10, 1.0, hit_bucket)
	var extra_h: int = maxi(0, int(ev.get("extra_broken", 0)))
	sim.stage_voxels_destroyed += extra_h
	equipment_fx.record_voxels(sim, extra_h)
	ev["scrap_add"] = hit_scrap
	out_events.append(ev)
	if hit_src_h == "player" and bool(ev.get("direct", false)) and has_called_target and ev.has("cell") and Vector3i(ev["cell"]) == called_cell:
		out_events.append({
			"type": "called_shot_hit",
			"cell": called_cell,
			"pos": ev.get("pos", Vector3.ZERO),
			"source": "player",
			"direct": true,
		})
	if not bool(ev.get("flyby", false)):
		evo_resolver.handle_special_brick_impact(sim, ev, false, out_events, self)
		if hit_src_h == "player":
			equipment_fx.tick_demo_order(sim, ev.get("pos", Vector3.ZERO), out_events)
		sim.opportunities.try_claim_at(sim, ev.get("pos", Vector3.ZERO), out_events)
		_try_execute_finisher_on_struct_event(sim, ev, out_events)


func _try_execute_finisher_on_struct_event(sim: Variant, ev: Dictionary, out_events: Array[Dictionary]) -> bool:
	if sim.finisher == null or not sim.finisher.armed:
		return false
	if int(ev.get("kind", VoxelTypes.BrickKind.STANDARD)) == VoxelTypes.BrickKind.INDESTRUCTIBLE:
		return false
	if ev.has("cell"):
		var c: Vector3i = Vector3i(ev["cell"])
		if sim.grid.in_bounds(c.x, c.y, c.z) and (sim.grid.flags[sim.grid.idx(c.x, c.y, c.z)] & VoxelGrid.FLAG_TERRAIN) != 0:
			return false
	return sim.finisher.try_execute_on_hit(sim, ev.get("pos", sim.finisher.target_pos), out_events)


func step_collapse(
	sim: Variant,
	dt: float,
	out_events: Array[Dictionary],
	award_score: bool
) -> void:
	var col_evs: Array[Dictionary] = sim.grid.step_structural_collapse(dt)
	for cev: Dictionary in col_evs:
		if str(cev.get("type", "")) == "collapse":
			cev["is_farm_repeat"] = sim.is_farm_repeat
			if award_score:
				var cnt: int = int(cev.get("count", cev.get("voxel_count", 0)))
				if cnt > 0:
					sim.stage_voxels_destroyed += cnt
					sim.stage_max_collapse = maxi(sim.stage_max_collapse, cnt)
					equipment_fx.record_voxels(sim, cnt)
					equipment_fx.record_collapse(sim, cnt)
					var bonus: int = cnt * COLLAPSE_VOXEL_BONUS
					sim.score += bonus
					sim.high_score = maxi(sim.high_score, sim.score)
					cev["score_add"] = bonus
					var eff_v: float = BalanceConfigScript.effective_collapse_scrap_voxels(cnt)
					var col_scrap: float = sim._award_voxel_scrap(eff_v * 0.5, sim.economy.get_avalanche_bonus_mult(), "manual")
					cev["scrap_add"] = col_scrap
					sim.record_impact_scrap(col_scrap, "Player")
					sim.workers.shave_orbital_cooldown(2.0)
					if sim.replay != null and sim.replay.is_recording() and cnt >= BalanceConfigScript.FALLING_BODY_VOXEL_THRESHOLD:
						sim.replay.record_collapse_bookmark(sim.sim_tick, cnt, cev.get("center", sim.grid.last_blast_world))
			if sim.workers != null: sim.workers.salvage.ingest_destruction_event(cev)
		out_events.append(cev)


func step_relic_auto_refinery(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if sim.economy == null or sim.economy.cached_relic_auto_refine_lv <= 0:
		return
	_auto_refine_timer += dt
	if _auto_refine_timer < 1.0:
		return
	_auto_refine_timer -= 1.0
	var lv: int = sim.economy.cached_relic_auto_refine_lv
	var surplus: float = sim.economy.scrap * 0.02 * float(lv)
	if surplus < 250.0:
		return
	var shard_gain: int = maxi(1, int(floor(log(surplus / 100.0))) * lv)
	sim.economy.add_core_shards(shard_gain, "refinery")
	if sim.economy.ledger.is_unlocked("essence"):
		var ess_gain: float = sim.economy.ledger.grant_raw("essence", float(2 * lv), "refinery")
		if ess_gain > 0.0:
			out_events.append({
				"type": "currency_gain",
				"currency": "essence",
				"amount": ess_gain,
				"pos": sim.player.state.pos + Vector3(0.0, 2.5, -3.0),
				"source": "refinery",
			})


func ingest_secondary_events(
	sim: Variant,
	src_events: Array[Dictionary],
	out_events: Array[Dictionary],
	award_score: bool
) -> void:
	for ev: Dictionary in src_events:
		var et: String = str(ev.get("type", ""))
		if et == "brick_break":
			var awarded: int = 0
			var scrap_g: float = 0.0
			if award_score:
				var pts: int = int(ev.get("score_add", ev.get("score", 100)))
				var is_p_src: bool = str(ev.get("hit_source", "")) == "player"
				awarded = sim._register_brick_break_score(pts, is_p_src)
				sim.stage_voxels_destroyed += 1
				equipment_fx.record_voxels(sim, 1)
				equipment_fx.record_material(sim, int(ev.get("mat_id", 0)))
				scrap_g = sim._award_voxel_scrap(base_voxel_scrap_for_event(ev), 1.0, "manual" if is_p_src else "elemental")
				award_special_break_currencies(sim, ev, out_events)
			ev["combo"] = sim.combo
			ev["score_add"] = awarded
			ev["scrap_add"] = scrap_g
			if not ev.has("remaining_cores"):
				ev["remaining_cores"] = sim.grid.remaining_cores
		elif et == "poison_corrode_break" or et == "void_crush_break":
			var p_awarded: int = 0
			var p_scrap: float = 0.0
			if award_score:
				var p_pts: int = int(ev.get("score_add", 100))
				p_awarded = sim._register_brick_break_score(p_pts, false)
				sim.stage_voxels_destroyed += 1
				equipment_fx.record_voxels(sim, 1)
				equipment_fx.record_material(sim, int(ev.get("mat_id", 0)))
				p_scrap = sim._award_voxel_scrap(base_voxel_scrap_for_event(ev), 1.0, "elemental")
				award_special_break_currencies(sim, ev, out_events)
			ev["combo"] = sim.combo
			ev["score_add"] = p_awarded
			ev["scrap_add"] = p_scrap
			var p_unlocks: Variant = ev.get("group_unlocks", [])
			if p_unlocks is Array:
				for gu: Variant in p_unlocks:
					if gu is Dictionary:
						out_events.append(gu as Dictionary)
		elif et == "turret_frozen" and award_score:
			award_turret_freeze_essence(sim, ev, out_events)
		elif et == "reaction" and award_score:
			var r_pts: int = int(ev.get("score_add", 400))
			sim.score += r_pts
			sim.high_score = maxi(sim.high_score, sim.score)
			var r_name: String = str(ev.get("reaction", "")).to_upper()
			equipment_fx.record_reaction(sim, r_name)
			var sc_mult: float = sim._get_superconduct_grid_mult() if (r_name == "OVERLOAD" or r_name == "SUPERCONDUCT" or r_name == "ACID_ARC") else 1.0
			ev["scrap_add"] = sim._award_voxel_scrap(12.0, sim.economy.cached_reaction_scrap_mult * sc_mult, "elemental")
			var base_ess: float = 6.0 if r_name == "SUPERCONDUCT" else (5.0 if (r_name == "OVERLOAD" or r_name == "TOXIC_IGNITION" or r_name == "ACID_ARC" or r_name == "CRYO_BLIGHT" or r_name == "SUPERNOVA" or r_name == "SHATTER_POINT" or r_name == "EVENT_HORIZON" or r_name == "ACID_VORTEX") else 4.0)
			var ess_r: float = sim.economy.add_essence(base_ess, "reactions", 1.0)
			if ess_r > 0.0:
				ev["essence_add"] = ess_r
				out_events.append({
					"type": "currency_gain",
					"currency": "essence",
					"amount": ess_r,
					"pos": ev.get("pos", Vector3.ZERO),
					"source": "reactions",
				})
		elif (et == "explosion" or et == "void_implode") and award_score:
			var e_pts: int = int(ev.get("score_add", 0))
			var e_cnt: int = int(ev.get("destroyed_count", 0))
			if e_pts > 0 or e_cnt > 0:
				sim.stage_voxels_destroyed += maxi(0, e_cnt)
				equipment_fx.record_voxels(sim, maxi(0, e_cnt))
				sim.score += e_pts
				sim.high_score = maxi(sim.high_score, sim.score)
				ev["scrap_add"] = sim._award_voxel_scrap(float(maxi(4, e_cnt)) * 0.45, 1.0, "elemental")
		out_events.append(ev)


func check_stage_clear(sim: Variant, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	var cleared_by_cores: bool = (grid.total_cores > 0 and grid.remaining_cores <= 0)
	var cleared_all: bool = (grid.remaining_destructible <= 0)
	if not (cleared_by_cores or cleared_all):
		return

	if not sim._final_core_shatter_emitted and cleared_by_cores:
		sim._final_core_shatter_emitted = true
		out_events.append({
			"type": "final_core_shatter",
			"pos": grid.last_blast_world,
			"is_farm_repeat": sim.is_farm_repeat,
		})

	var crumbled: Array[Dictionary] = grid.crumble_all_remaining()
	sim.stage_voxels_destroyed += crumbled.size()
	equipment_fx.record_voxels(sim, crumbled.size())
	sim.score += STAGE_CLEAR_BONUS + crumbled.size() * CRUMBLE_VOXEL_BONUS
	sim.high_score = maxi(sim.high_score, sim.score)
	var before_u: Dictionary = capture_unlock_snapshot(sim)
	var has_turbo_adv: bool = sim.economy.has_turbo_advance()
	var clear_base_scrap: float = (40.0 * float(sim.stage_number) + float(crumbled.size()) * 0.12) * (1.15 if has_turbo_adv else 1.0)
	var clear_scrap: float = sim._award_voxel_scrap(clear_base_scrap, 1.5, "manual")
	var contract_settle: Dictionary = sim.contracts.settle_on_stage_clear(clear_scrap)
	var contract_bonus_scrap: float = 0.0
	if bool(contract_settle.get("settled", false)):
		contract_bonus_scrap = float(contract_settle.get("bonus_scrap", 0.0))
		if contract_bonus_scrap > 0.0:
			sim.economy.add_contract_bonus_scrap(contract_bonus_scrap)
	var clear_res: Dictionary = sim.economy.record_stage_clear(sim.stage_number, sim.plot_tier)
	var rec_res: Dictionary = sim.economy.record_stage_personal_best(sim.stage_index, sim.stage_elapsed_sec)
	if sim.boss != null and sim.boss.is_active():
		_settle_boss_defeat(sim, out_events)
	equipment_fx.grant_rare_milestone_gear(sim, out_events)
	equipment_fx.evaluate_cosmetic_trail_unlocks(sim, out_events)

	for b: VoxelTypes.BallState in sim.balls:
		b.active = false
		b.prev_pos = b.pos
	sim._clear_orbs_and_hazards()
	sim.golden_pinata.active = false
	sim.active_ball_count = 0
	sim._intercept.clear_projection(sim)

	_emit_stage_clear_events(sim, before_u, clear_scrap, contract_settle, contract_bonus_scrap, clear_res, rec_res, crumbled, out_events)

	if sim.daily != null and sim.daily.active:
		sim.daily.on_stage_clear(sim, out_events)
		sim.phase = VoxelTypes.GamePhase.STAGE_CLEAR
	elif sim.economy.auto_advance_enabled:
		sim.phase = VoxelTypes.GamePhase.EXPANDING
		sim._clear_avalanche_timer = CLEAR_AVALANCHE_DURATION * (0.40 if has_turbo_adv else 1.0)
	else:
		sim.phase = VoxelTypes.GamePhase.STAGE_CLEAR
	_sync_demo_phase(sim, out_events, true)


func _emit_stage_clear_events(
	sim: Variant,
	before_u: Dictionary,
	clear_scrap: float,
	contract_settle: Dictionary,
	contract_bonus_scrap: float,
	clear_res: Dictionary,
	rec_res: Dictionary,
	crumbled: Array[Dictionary],
	out_events: Array[Dictionary]
) -> void:
	var shards_awarded: int = int(clear_res.get("shards_gained", 0))
	var relics_awarded: int = int(clear_res.get("relics_gained", 0))
	var is_first_clear: bool = bool(clear_res.get("is_first_clear", false))
	var is_new_record: bool = bool(rec_res.get("is_new_record", false))
	var best_sec: float = float(rec_res.get("best_sec", sim.stage_elapsed_sec))

	out_events.append({
		"type": "stage_clear",
		"stage_index": sim.stage_index,
		"stage_number": sim.stage_number,
		"plot_tier": sim.plot_tier,
		"score": sim.score,
		"scrap_add": clear_scrap,
		"shards_add": shards_awarded,
		"relics_add": relics_awarded,
		"is_first_clear": is_first_clear,
		"clear_sec": sim.stage_elapsed_sec,
		"voxels_destroyed": sim.stage_voxels_destroyed,
		"max_collapse": sim.stage_max_collapse,
		"best_combo": sim.stage_best_combo,
		"is_new_record": is_new_record,
		"best_sec": best_sec,
		"is_farm_repeat": sim.is_farm_repeat,
		"contract_bonus": contract_bonus_scrap,
		"crumbled": crumbled,
		"max_ball_speed": sim.stage_max_ball_speed,
		"best_impact_scrap": sim.stage_best_impact_scrap,
		"mvp_worker": sim.get_stage_mvp_worker(),
		"has_replay_highlight": sim.stage_max_collapse >= 100,
	})
	if is_new_record:
		out_events.append({
			"type": "stage_new_record",
			"stage_index": sim.stage_index,
			"stage_number": sim.stage_number,
			"best_sec": best_sec,
			"prev_best_sec": float(rec_res.get("prev_best_sec", 0.0)),
		})

	var pop_base: Vector3 = sim.player.state.pos + Vector3(0.0, 2.5, -3.5)
	if shards_awarded > 0:
		out_events.append({
			"type": "currency_gain",
			"currency": "shards",
			"amount": float(shards_awarded),
			"pos": pop_base,
			"source": "first_clear" if is_first_clear else "stage_clear",
			"first_clear": is_first_clear,
		})
	if relics_awarded > 0:
		out_events.append({
			"type": "currency_gain",
			"currency": "relics",
			"amount": float(relics_awarded),
			"pos": pop_base + Vector3(0.0, 0.8, 0.0),
			"source": "first_clear" if bool(clear_res.get("is_first_post_asc_clear", false)) else "stage_clear",
			"first_clear": bool(clear_res.get("is_first_post_asc_clear", false)),
		})
	if bool(contract_settle.get("settled", false)):
		var settled_cid: String = str(contract_settle.get("contract_id", ""))
		var cdef: Dictionary = ContractStateScript.CONTRACT_DEFS.get(settled_cid, {})
		out_events.append({
			"type": "contract_settled",
			"contract_id": settled_cid,
			"title": str(cdef.get("title", "Contract")),
			"bonus_scrap": contract_bonus_scrap,
			"attempt_id": str(contract_settle.get("attempt_id", "")),
		})
		if contract_bonus_scrap > 0.0:
			out_events.append({
				"type": "currency_gain",
				"currency": "scrap",
				"amount": contract_bonus_scrap,
				"pos": pop_base + Vector3(0.0, 1.35, 0.0),
				"source": "contracts",
			})
	append_unlock_events(sim, before_u, clear_res.get("unlocked_events", []), out_events)


func award_special_break_currencies(sim: Variant, ev: Dictionary, out_events: Array[Dictionary]) -> void:
	if sim.economy == null:
		return
	var kind: int = int(ev.get("kind", VoxelTypes.BrickKind.STANDARD))
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	if kind == VoxelTypes.BrickKind.CORE:
		if not bool(ev.get("core_cluster_destroyed", true)):
			return
		var before_u: Dictionary = capture_unlock_snapshot(sim)
		sim.economy.add_core_shards(1, "cores")
		out_events.append({
			"type": "currency_gain",
			"currency": "shards",
			"amount": 1.0,
			"pos": pos,
			"source": "cores",
		})
		append_unlock_events(sim, before_u, sim.economy.evaluate_currency_unlocks(), out_events)
		if not sim._final_core_shatter_emitted and sim.grid.total_cores > 0 and sim.grid.remaining_cores <= 0:
			sim._final_core_shatter_emitted = true
			out_events.append({
				"type": "final_core_shatter",
				"pos": pos,
				"is_farm_repeat": sim.is_farm_repeat,
			})
	elif kind == VoxelTypes.BrickKind.TURRET:
		var hit_elem: int = int(ev.get("element", VoxelTypes.Element.NONE))
		if hit_elem == VoxelTypes.Element.FROST or bool(ev.get("frozen", false)):
			var ess_t: float = sim.economy.add_essence(3.0, "reactions", sim.economy.cached_elem_magma_mult)
			if ess_t > 0.0:
				ev["essence_add"] = ess_t
				out_events.append({
					"type": "currency_gain",
					"currency": "essence",
					"amount": ess_t,
					"pos": pos,
					"source": "reactions",
				})
	elif kind == VoxelTypes.BrickKind.MAGMA_SLAG:
		var hit_elem: int = int(ev.get("element", VoxelTypes.Element.NONE))
		if hit_elem == VoxelTypes.Element.FROST or bool(ev.get("quenched", false)):
			var magma_m: float = sim.economy.cached_elem_magma_mult
			if magma_m > 1.0:
				sim._award_voxel_scrap(8.0 * (magma_m - 1.0), 1.0, "reactions")
			var ess_m: float = sim.economy.add_essence(2.0, "reactions", magma_m)
			if ess_m > 0.0:
				ev["essence_add"] = ess_m
				out_events.append({
					"type": "currency_gain",
					"currency": "essence",
					"amount": ess_m,
					"pos": pos,
					"source": "reactions",
				})


func award_turret_freeze_essence(sim: Variant, ev: Dictionary, out_events: Array[Dictionary]) -> void:
	if sim.economy == null:
		return
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	var magma_m: float = sim.economy.cached_elem_magma_mult
	if magma_m > 1.0:
		sim._award_voxel_scrap(6.0 * (magma_m - 1.0), 1.0, "reactions")
	var ess_f: float = sim.economy.add_essence(1.5, "reactions", magma_m)
	if ess_f > 0.0:
		ev["essence_add"] = ess_f
		out_events.append({
			"type": "currency_gain",
			"currency": "essence",
			"amount": ess_f,
			"pos": pos,
			"source": "reactions",
		})


func capture_unlock_snapshot(sim: Variant) -> Dictionary:
	var snap: Dictionary = {}
	if sim.economy == null or sim.economy.ledger == null:
		return snap
	for cur_id: String in _LEDGER_IDS:
		snap[cur_id] = sim.economy.ledger.is_unlocked(cur_id)
	return snap


func append_unlock_events(
	sim: Variant,
	before: Dictionary,
	reported: Variant,
	out_events: Array[Dictionary]
) -> void:
	var emitted: Dictionary = {}
	if reported is Array:
		for ue: Variant in reported:
			if ue is Dictionary:
				var udict: Dictionary = ue as Dictionary
				var cid: String = str(udict.get("currency", ""))
				if not cid.is_empty():
					emitted[cid] = true
				out_events.append(udict)
	if before.is_empty() or sim.economy == null or sim.economy.ledger == null:
		return
	for cur_id: String in _LEDGER_IDS:
		var was_u: bool = bool(before.get(cur_id, false))
		if not was_u and sim.economy.ledger.is_unlocked(cur_id) and not emitted.has(cur_id):
			var acct: Variant = sim.economy.ledger.get_account(cur_id)
			out_events.append({
				"type": "currency_unlocked",
				"currency": str(acct.id),
				"display_name": str(acct.display_name),
				"icon_id": str(acct.icon_id),
				"color": acct.accent_color,
				"desc": str(acct.unlock_condition_desc),
			})
			emitted[cur_id] = true


func setup_stage_boss_and_modifier(sim: Variant, s_idx: int, p_tier: int, m_tier: int) -> void:
	sim._earthquake_timer = 0.0
	if StageBuilderScript.is_boss_stage(s_idx) and not sim.is_daily_challenge_active():
		var bid: String = StageBuilderScript.get_boss_id_for_stage(s_idx)
		var boss_data: Dictionary = StageBuilderScript.build_boss_stage(sim.grid, bid, p_tier, s_idx, m_tier)
		sim.stage_meta = boss_data["meta"] as VoxelTypes.StageMetadata
		sim.boss.setup_boss(boss_data)
		sim.active_modifier_id = ""
		var snap: Dictionary = sim.boss.get_ui_snapshot()
		var b_center: Vector3 = sim.grid.origin + Vector3(float(sim.grid.width) * 0.5, float(sim.grid.height) * 0.45, float(sim.grid.depth) * 0.45) * sim.grid.voxel_size
		sim._pending_events.append({
			"type": "boss_intro",
			"boss_id": str(snap.get("boss_id", bid)),
			"boss_name": str(snap.get("boss_name", sim.stage_meta.name)),
			"subtitle": str(snap.get("subtitle", "")),
			"mechanic": str(snap.get("mechanic", "")),
			"max_phases": int(snap.get("max_phases", 1)),
			"components_total": int(snap.get("components_total", 0)),
			"stage_number": sim.stage_number,
			"pos": b_center,
		})
		return

	sim.stage_meta = StageBuilderScript.build_incremental_stage(s_idx, p_tier, m_tier, sim.grid)
	sim.boss.clear()
	var stage_seed: int = sim.stage_meta.seed if sim.stage_meta != null else (1001 + s_idx * 7919)
	sim.active_modifier_id = StageModifiersScript.pick_for_stage(s_idx, stage_seed, not sim.is_daily_challenge_active())
	if not sim.active_modifier_id.is_empty():
		var apply_res: Dictionary = StageModifiersScript.apply_to_grid(sim.grid, sim.active_modifier_id, stage_seed)
		var mspec: Dictionary = StageModifiersScript.get_modifier(sim.active_modifier_id)
		sim._pending_events.append({
			"type": "stage_modifier_active",
			"modifier_id": sim.active_modifier_id,
			"name": str(mspec.get("name", sim.active_modifier_id)),
			"desc": str(mspec.get("desc", "")),
			"badge_color": mspec.get("badge_color", Color.WHITE),
			"scrap_mult": float(mspec.get("scrap_mult", 1.0)),
			"modified_cells": int(apply_res.get("modified_cells", 0)),
		})


func step_boss_and_modifiers(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if sim.boss != null and sim.boss.is_active():
		var b_evs: Array[Dictionary] = sim.boss.step(sim.grid, dt)
		if not b_evs.is_empty():
			var b_center: Vector3 = sim.grid.origin + Vector3(float(sim.grid.width) * 0.5, float(sim.grid.height) * 0.45, float(sim.grid.depth) * 0.45) * sim.grid.voxel_size
			for bev: Dictionary in b_evs:
				var bt: String = str(bev.get("type", ""))
				if bt == "boss_component_broken" and not bev.has("pos"):
					bev["pos"] = bev.get("world_pos", b_center)
				elif bt == "boss_phase_shift" and not bev.has("pos"):
					bev["pos"] = b_center
				out_events.append(bev)
	if sim.active_modifier_id == "earthquake":
		sim._earthquake_timer += dt
		if sim._earthquake_timer >= EARTHQUAKE_INTERVAL:
			sim._earthquake_timer -= EARTHQUAKE_INTERVAL
			_trigger_earthquake_tremor(sim, out_events)


func _trigger_earthquake_tremor(sim: Variant, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	var w: int = grid.width
	var max_y: int = mini(grid.height - 1, 6)
	var d: int = grid.depth
	var damaged: int = 0
	var broken: int = 0
	var attempts: int = 0
	while damaged < 10 and attempts < 140:
		attempts += 1
		var cx: int = sim._rng.randi_range(1, maxi(1, w - 2))
		var cy: int = sim._rng.randi_range(1, maxi(1, max_y))
		var cz: int = sim._rng.randi_range(1, maxi(1, d - 2))
		var i: int = grid.idx(cx, cy, cz)
		var mat_id: int = grid.materials[i]
		if mat_id == 0 or (grid.flags[i] & (VoxelGrid.FLAG_TERRAIN | VoxelGrid.FLAG_ANCHOR | VoxelGrid.FLAG_SHIELDED)) != 0:
			continue
		var kind: int = VoxelPalettes.get_kind(mat_id)
		if kind == VoxelTypes.BrickKind.INDESTRUCTIBLE or kind == VoxelTypes.BrickKind.CORE or kind == VoxelTypes.BrickKind.VAULT_GATE:
			continue
		var dres: Dictionary = grid.damage_cell(Vector3i(cx, cy, cz), 2, false)
		damaged += 1
		if bool(dres.get("broken", false)):
			broken += 1
			sim.stage_voxels_destroyed += 1
			sim._award_voxel_scrap(base_voxel_scrap_for_event(dres), 1.0, "manual")
	step_collapse(sim, 0.25, out_events, true)
	var q_center: Vector3 = grid.origin + Vector3(float(w) * 0.5, 2.0, float(d) * 0.45) * grid.voxel_size
	out_events.append({
		"type": "earthquake_tremor",
		"intensity": 1.0,
		"damaged_cells": damaged,
		"broken_cells": broken,
		"pos": q_center,
	})


func _settle_boss_defeat(sim: Variant, out_events: Array[Dictionary]) -> void:
	var bsnap: Dictionary = sim.boss.get_ui_snapshot()
	var bid: String = str(bsnap.get("boss_id", ""))
	if bid.is_empty():
		return
	var b_rec: Dictionary = sim.economy.record_boss_defeat(bid, sim.stage_elapsed_sec)
	var b_info: Dictionary = BossStageBuilderScript.get_boss_info(bid)
	out_events.append({
		"type": "boss_defeated",
		"boss_id": bid,
		"boss_name": str(bsnap.get("boss_name", b_info.get("name", bid))),
		"clear_sec": sim.stage_elapsed_sec,
		"is_new_record": bool(b_rec.get("new_record", false)),
		"first_defeat": bool(b_rec.get("first_defeat", false)),
		"best_sec": float(b_rec.get("best_sec", sim.stage_elapsed_sec)),
		"defeats": int(b_rec.get("defeats", 1)),
		"unlock_desc": str(b_info.get("unlock_desc", "")),
		"pos": sim.grid.last_blast_world,
	})
	equipment_fx.grant_boss_drop(sim, bid, out_events)
	sim.boss.clear()


func emit_refinery_events(sim: Variant, id: String, res: Dictionary, before_u: Dictionary = {}) -> void:
	var grants: Dictionary = res.get("grants", {})
	sim._pending_events.append({
		"type": "refinery_transmute",
		"id": id,
		"costs": res.get("costs", {}),
		"grants": grants,
		"total_transmutes": int(res.get("total_transmutes", sim.economy.total_refinery_transmutes)),
	})
	var pop_pos: Vector3 = sim.player.state.pos + Vector3(0.0, 2.2, -2.5)
	for k: Variant in grants.keys():
		var amt: float = float(grants[k])
		if amt > 0.0:
			sim._pending_events.append({
				"type": "currency_gain",
				"currency": str(k),
				"amount": amt,
				"pos": pop_pos,
				"source": "refinery",
			})
	append_unlock_events(sim, before_u, res.get("unlocked_events", []), sim._pending_events)


func begin_stage_contracts(sim: Variant, target_events: Variant = null) -> void:
	if sim.contracts == null or sim.economy == null:
		return
	sim.contracts.configure_flags(sim.economy.contracts_enabled, sim.economy.hide_contract_offers)
	var s_seed: int = sim.stage_meta.seed if sim.stage_meta != null else (1001 + sim.stage_number)
	var ctx: Dictionary = {
		"has_live_turret": sim.grid.get_turret_cells().size() > 0,
		"turret_fired_seen": sim._turret_sys.turret_fired_seen,
		"has_parry": true,
		"fire_unlocked": true,
		"frost_unlocked": true,
		"called_shot_target": sim.grid.get_called_shot_target(),
	}
	sim.contracts.begin_stage_attempt(sim.stage_number - 1, s_seed, ctx)
	if sim.contracts.status == ContractStateScript.STATUS_OFFERED:
		var ev: Dictionary = {
			"type": "contract_offered",
			"offers": sim.contracts.offers.duplicate(true),
		}
		if target_events is Array:
			(target_events as Array).append(ev)
		else:
			sim._pending_events.append(ev)


func observe_tick_contracts(sim: Variant, events: Array[Dictionary]) -> void:
	if sim.contracts == null or sim.contracts.status != ContractStateScript.STATUS_ACCEPTED:
		return
	var n_ev: int = events.size()
	for i: int in range(n_ev):
		var res: Dictionary = sim.contracts.observe_event(events[i])
		if bool(res.get("changed", false)):
			var done_now: bool = bool(res.get("completed", false))
			events.append({
				"type": "contract_completed" if done_now else "contract_progress",
				"contract_id": str(res.get("contract_id", "")),
				"progress": int(res.get("progress", 0)),
				"goal": int(res.get("goal", 1)),
				"completed": done_now,
			})
			if done_now:
				break


func load_custom_vox_stage_bytes(sim: Variant, bytes: PackedByteArray, stage_name: String = "Custom Stage") -> Dictionary:
	var res: Dictionary = CustomStageLoaderScript.load_custom_stage_from_bytes(sim.grid, bytes, stage_name)
	if not bool(res.get("ok", false)):
		return res
	return _finalize_custom_vox_stage(sim, res)


func load_custom_vox_stage_path(sim: Variant, path: String) -> Dictionary:
	var res: Dictionary = CustomStageLoaderScript.load_custom_stage_from_path(sim.grid, path)
	if not bool(res.get("ok", false)):
		return res
	return _finalize_custom_vox_stage(sim, res)


func _finalize_custom_vox_stage(sim: Variant, res: Dictionary) -> Dictionary:
	sim.elemental.clear()
	sim.void_wells.clear()
	sim._turret_sys.clear_stage_state()
	sim._clear_orbs_and_hazards()
	sim._echo_clones_sys.clear()
	sim._pinata_sys.reset_active(sim.golden_pinata)
	sim.boss.clear()
	sim.active_modifier_id = ""
	sim._earthquake_timer = 0.0
	sim._clear_avalanche_timer = 0.0

	sim.plot_tier = clampi(sim.grid.plot_tier, 0, 3)
	sim.material_tier = 1
	sim.stage_meta = res["meta"] as VoxelTypes.StageMetadata
	sim.stage_name = sim.stage_meta.name
	sim._reset_stage_counters()
	sim.is_farm_repeat = false

	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(sim.plot_tier)
	sim.player.set_infield_bounds(pspec.player_min_x, pspec.player_max_x, pspec.player_min_z, pspec.player_max_z)
	var spawn_p := Vector3(0.0, VoxelTypes.APRON_GROUND_Y, clampf(minf(3.0, pspec.player_max_z - 1.0), pspec.player_min_z + 1.0, pspec.player_max_z))
	sim.player.reset(spawn_p)
	sim._apply_tempo_to_subsystems()
	sim.weapon_solver.reset()
	sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
	sim.workers.reset_timers()
	sim._sync_weapon_fields()
	sim._reset_ball_for_serve()
	equipment_fx.apply_prestige_starting_infusion(sim)
	sim.phase = VoxelTypes.GamePhase.SERVE
	if sim.replay != null and not sim.replay.is_playing():
		sim.replay.start_recording_for_sim(sim)
	sim._pending_events.append({
		"type": "custom_stage_loaded",
		"stage_name": sim.stage_name,
		"plot_tier": sim.plot_tier,
	})
	return res


# Thin delegating shims preserving 100% compatibility for GameSim & test callers
func handle_special_brick_impact(sim: Variant, ev: Dictionary, broken: bool, out_events: Array[Dictionary]) -> void:
	evo_resolver.handle_special_brick_impact(sim, ev, broken, out_events, self)

func step_orbs(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	evo_resolver.step_orbs(sim, dt, out_events)

func spawn_frenzy_bonus_balls(sim: Variant, serve_pos: Vector3, launch_vel: Vector3) -> void:
	evo_resolver.spawn_frenzy_bonus_balls(sim, serve_pos, launch_vel)

func step_ball_recycling(sim: Variant, dt: float, core_positions: Array[Vector3], out_events: Array[Dictionary]) -> void:
	evo_resolver.step_ball_recycling(sim, dt, core_positions, out_events)

func launch_initial_cannon_volley(sim: Variant) -> void:
	evo_resolver.launch_initial_cannon_volley(sim)

func ingest_player_events(sim: Variant, player_evs: Array[Dictionary], out_events: Array[Dictionary]) -> void:
	equipment_fx.ingest_player_events(sim, player_evs, out_events)

func step_legendary_equipment(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	equipment_fx.step_legendary_equipment(sim, dt, out_events)

func evaluate_cosmetic_trail_unlocks(sim: Variant, out_events: Array[Dictionary]) -> void:
	equipment_fx.evaluate_cosmetic_trail_unlocks(sim, out_events)

func apply_prestige_starting_infusion(sim: Variant) -> void:
	equipment_fx.apply_prestige_starting_infusion(sim)

func try_buy_prestige_node(sim: Variant, node_id: String) -> bool:
	return equipment_fx.try_buy_prestige_node(sim, node_id)

func respec_prestige_tree(sim: Variant) -> int:
	return equipment_fx.respec_prestige_tree(sim)

func step_auto_foreman(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	equipment_fx.step_auto_foreman(sim, dt, out_events)

func record_collection_collapse(sim: Variant, count: int) -> void:
	equipment_fx.record_collapse(sim, count)

func record_collection_combo(sim: Variant, combo_val: int) -> void:
	equipment_fx.record_combo(sim, combo_val)

static func _crew_label(sim: Variant, ev: Dictionary) -> String:
	var explicit: String = str(ev.get("worker_name", ""))
	if not explicit.is_empty():
		return explicit
	if sim != null and sim.economy != null:
		if sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PRO_SLUGGER) > 0: return "Pro Slugger"
		if sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) > 0: return "Pitching Cannon"
		if sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) > 0: return "Rookie Batter"
	return "Demolition Crew"


static func base_voxel_scrap_for_event(ev: Dictionary) -> float:
	return EquipmentEffectSystemScript.base_voxel_scrap_for_event(ev)

static func build_offline_earnings_breakdown(sim: Variant, elapsed_sec: float, capped_sec: float, total_scrap: float) -> Dictionary:
	return EquipmentEffectSystemScript.build_offline_earnings_breakdown(sim, elapsed_sec, capped_sec, total_scrap)

static func apply_offline_progress_with_report(sim: Variant, elapsed_sec: float) -> Dictionary:
	return EquipmentEffectSystemScript.apply_offline_progress_with_report(sim, elapsed_sec)
