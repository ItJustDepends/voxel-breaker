class_name SimEventIngestor
extends RefCounted

## Simulation event ingestion, special brick impact handling (Infuser, Prism, Regen,
## VoidWell, Poison, Elemental), currency/unlock attribution, orb vacuuming,
## collapse scoring, relic auto-refinery, and stage-clear settlement.
##
## Intentionally stores NO strong back-reference to GameSim (zero Node deps).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const StageBuilderScript := preload("res://scripts/levels/stage_builder.gd")
const BossStageBuilderScript := preload("res://scripts/levels/boss_stage_builder.gd")
const StageModifiersScript := preload("res://scripts/sim/stage_modifiers.gd")
const EquipmentSystemScript := preload("res://scripts/incremental/equipment_system.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")

const STAGE_CLEAR_BONUS: int = 2500
const CRUMBLE_VOXEL_BONUS: int = 15
const COLLAPSE_VOXEL_BONUS: int = 15
const PARRY_HAZARD_BONUS: int = 350
const METEOR_STREAK_REQUIRED: int = 3
const ORB_CATCH_RADIUS_SQ: float = 1.65 * 1.65
const CLEAR_AVALANCHE_DURATION: float = 1.80
const EARTHQUAKE_INTERVAL: float = 9.0
const POCKET_REACTOR_INTERVAL: float = 8.0
const AFTERSHOCK_RADIUS: float = 6.5
const RARE_MILESTONE_DROPS: Dictionary = {
	1: "eq_bat_rebar_club",
	2: "eq_gloves_chalk_grip",
	3: "eq_helmet_hard_hat",
	4: "eq_boots_steel_toe",
	5: "eq_pack_capacitor_satchel",
}
const _LEDGER_IDS: Array[String] = ["scrap", "shards", "essence", "permits", "relics"]

var _auto_refine_timer: float = 0.0
var _demo_order_hit_counter: int = 0
var _pocket_reactor_timer: float = 0.0


func ingest_weapon_events(
	sim: Variant,
	weapon_evs: Array[Dictionary],
	out_events: Array[Dictionary]
) -> void:
	for wev: Dictionary in weapon_evs:
		var wtype: String = str(wev.get("type", ""))
		if wtype == "bat_hit":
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
					_trigger_legendary_thunderclap(sim, out_events)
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
			sim.stage_voxels_destroyed += 1
			record_collection_voxels(sim, 1)
			record_collection_material(sim, int(we.get("mat_id", 0)))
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
			record_collection_voxels(sim, orb_cnt)
			we["scrap_add"] = sim._award_voxel_scrap(float(orb_cnt) * 0.75, 2.0, "crew")
			out_events.append(we)
		elif wet == "explosion":
			var exp_cnt: int = maxi(6, int(we.get("destroyed_count", 16)))
			sim.stage_voxels_destroyed += exp_cnt
			record_collection_voxels(sim, exp_cnt)
			we["scrap_add"] = sim._award_voxel_scrap(float(exp_cnt) * 0.45, 1.25, "crew")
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

	for ev: Dictionary in phys_events:
		var ev_type: String = str(ev["type"])
		match ev_type:
			"brick_break":
				_ingest_phys_brick_break(sim, ev, has_called_target, called_cell, out_events)
			"brick_hit":
				_ingest_phys_brick_hit(sim, ev, has_called_target, called_cell, out_events)
			"shield_deflect", "bumper_hit", "wall_bounce", "forecourt_hop", "vault_unlock", "shield_drop", "split_gate", "lightning_flyby", "crit_demolition":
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
	var extra_v: int = 0
	var crater_cells: Variant = ev.get("crater_cells", [])
	if crater_cells is Array and not (crater_cells as Array).is_empty():
		extra_v = (crater_cells as Array).size()
	else:
		extra_v = maxi(0, int(ev.get("extra_broken", 0)))
	sim.stage_voxels_destroyed += 1 + extra_v
	record_collection_voxels(sim, 1 + extra_v)
	record_collection_material(sim, int(ev.get("mat_id", 0)))
	ev["combo"] = sim.combo
	ev["score_add"] = awarded
	ev["scrap_add"] = scrap_gained
	award_special_break_currencies(sim, ev, out_events)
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
		handle_special_brick_impact(sim, ev, true, out_events)
		if is_player_hit:
			_tick_legendary_demo_order(sim, ev.get("pos", Vector3.ZERO), out_events)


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
	record_collection_voxels(sim, extra_h)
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
		handle_special_brick_impact(sim, ev, false, out_events)
		if hit_src_h == "player":
			_tick_legendary_demo_order(sim, ev.get("pos", Vector3.ZERO), out_events)


func handle_special_brick_impact(
	sim: Variant,
	ev: Dictionary,
	broken: bool,
	out_events: Array[Dictionary]
) -> void:
	var cell: Vector3i = ev.get("cell", Vector3i.ZERO)
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	var kind: int = int(ev.get("kind", VoxelTypes.BrickKind.STANDARD))
	var mat_id: int = int(ev.get("mat_id", 0))
	var ball_id: int = int(ev.get("ball_id", 0))
	var striking_ball: VoxelTypes.BallState = sim._get_ball_by_id(ball_id)

	if kind == VoxelTypes.BrickKind.INFUSER and mat_id != 0:
		var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
		var inf_elem: int = mat.element
		if inf_elem != VoxelTypes.Element.NONE:
			if striking_ball != null and striking_ball.active:
				striking_ball.element = inf_elem
				striking_ball.elem_charges = mini(8, 6 if broken else 5)
				striking_ball.evolution_id = sim.economy.get_active_evolution_id(inf_elem)
			out_events.append({
				"type": "element_imbue",
				"element": inf_elem,
				"pos": pos,
				"ball_id": ball_id,
			})
			if broken:
				spawn_elem_orb(sim, pos, inf_elem)
				var splash_evs: Array[Dictionary] = sim.elemental.apply_element_hit(sim.grid, cell, pos, inf_elem, false)
				ingest_secondary_events(sim, splash_evs, out_events, true)

	if broken and kind == VoxelTypes.BrickKind.PRISM:
		spawn_prism_ball(sim, pos, striking_ball, out_events)

	if not broken and kind == VoxelTypes.BrickKind.REGEN:
		sim.elemental.register_regen_damaged(sim.grid, cell)

	var evo_id: String = str(ev.get("evolution_id", ""))
	if evo_id.is_empty() and striking_ball != null:
		evo_id = striking_ball.evolution_id
	if not evo_id.is_empty():
		_apply_evolution_impact_special(sim, evo_id, cell, pos, out_events)

	var hit_elem: int = int(ev.get("element", VoxelTypes.Element.NONE))
	if hit_elem != VoxelTypes.Element.NONE:
		var overcharged: bool = bool(ev.get("overcharged", false))
		if hit_elem == BalanceConfigScript.ELEM_VOID:
			var void_evs: Array[Dictionary] = sim.void_wells.spawn(
				sim.grid, pos, cell, sim.economy.get_void_gravity_rank(), overcharged, sim.economy.get_poison_dps_mult()
			)
			ingest_secondary_events(sim, void_evs, out_events, true)
		elif hit_elem == BalanceConfigScript.ELEM_POISON:
			var p_rad: float = BalanceConfigScript.POISON_SPLASH_RADIUS * (1.25 if overcharged else 1.0)
			var p_elem_m: float = float(sim.economy.get_prestige_bonuses().get("elem_dmg_mult", 1.0)) if sim.economy != null else 1.0
			var p_dps: float = BalanceConfigScript.POISON_BASE_DPS * sim.economy.get_poison_dps_mult() * p_elem_m
			var p_cnt: int = sim.grid.apply_poison_splash(
				cell.x, cell.y, cell.z, p_rad, p_dps, BalanceConfigScript.POISON_BASE_DURATION
			)
			if p_cnt > 0:
				out_events.append({
					"type": "poison_splash",
					"pos": pos,
					"cell": cell,
					"radius": p_rad * sim.grid.voxel_size,
					"count": p_cnt,
					"intensity": 1.35 if overcharged else 1.0,
				})
		else:
			var elem_evs: Array[Dictionary] = sim.elemental.apply_element_hit(sim.grid, cell, pos, hit_elem, overcharged)
			ingest_secondary_events(sim, elem_evs, out_events, true)
		if striking_ball != null:
			striking_ball.overcharged = false
			if striking_ball.elem_charges > 0:
				striking_ball.elem_charges -= 1
				if striking_ball.elem_charges <= 0:
					striking_ball.element = VoxelTypes.Element.NONE
					striking_ball.evolution_id = sim.economy.get_active_evolution_id(VoxelTypes.Element.NONE)


func _apply_evolution_impact_special(
	sim: Variant,
	evo_id: String,
	cell: Vector3i,
	pos: Vector3,
	out_events: Array[Dictionary]
) -> void:
	var spec: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	if spec.is_empty():
		return
	var tier: int = clampi(int(spec.get("tier", 1)), 1, 3)
	var elem: int = int(spec.get("element", 0))
	var special: String = str(spec.get("special", ""))
	var c_mult: float = maxf(1.0, float(spec.get("crater_mult", 1.0))) * sim._get_effective_crater_mult()
	var p_elem_mult: float = float(sim.economy.get_prestige_bonuses().get("elem_dmg_mult", 1.0)) if (elem != VoxelTypes.Element.NONE and sim.economy != null) else 1.0
	var d_mult: float = maxf(1.0, float(spec.get("dmg_mult", 1.0))) * p_elem_mult
	var grid: VoxelGrid = sim.grid
	var vs: float = grid.voxel_size

	out_events.append({
		"type": "evolution_impact",
		"evo_id": evo_id,
		"pos": pos,
		"tier": tier,
		"element": elem,
		"special": special,
	})

	match special:
		"napalm_pool", "wildfire_spread", "solar_inferno_flare":
			var spread_r: int = 2 if tier == 1 else (3 if tier == 2 else 4)
			for dz: int in range(-spread_r, spread_r + 1):
				for dy: int in range(-1, 2):
					for dx: int in range(-spread_r, spread_r + 1):
						var nx: int = cell.x + dx
						var ny: int = cell.y + dy
						var nz: int = cell.z + dz
						if grid.in_bounds(nx, ny, nz) and grid.is_solid(nx, ny, nz) and not grid.is_terrain_cell(nx, ny, nz):
							grid.set_elem_status(nx, ny, nz, VoxelTypes.ElemStatus.BURNING, 4.5 + float(tier))
			if special == "solar_inferno_flare":
				_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs * 1.5), minf(6.5, 4.0 * c_mult), 36.0 * d_mult, VoxelTypes.Element.FIRE, out_events)
		"blast_concussion":
			_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs), minf(5.0, 2.6 * c_mult), 24.0 * d_mult, VoxelTypes.Element.FIRE, out_events)
		"cluster_bomblets", "supernova_shockwave":
			var sub_r: float = minf(6.0, (2.6 if tier == 2 else 3.8) * c_mult)
			var sub_pow: float = (26.0 if tier == 2 else 42.0) * d_mult
			var offset_d: float = (2.2 if tier == 2 else 3.0) * vs
			for k: int in range(3):
				var ang: float = float(k) * (TAU / 3.0)
				var sub_pos: Vector3 = pos + Vector3(cos(ang) * offset_d, sin(ang) * offset_d * 0.65, -vs * 1.2)
				_carve_evo_crater(sim, sub_pos, sub_r, sub_pow, VoxelTypes.Element.FIRE, out_events)
		"icicle_pierce", "glacial_lance", "absolute_zero_shatter":
			_apply_frost_evo_special(sim, special, cell, pos, d_mult, out_events)
		"chain_arc", "tesla_storm_pulse", "thunder_god_smite":
			_apply_volt_evo_special(sim, special, cell, pos, c_mult, d_mult, out_events)
		"acid_armor_melt", "plague_contagion", "biohazard_cloud":
			var p_rad: float = 2.6 if tier == 1 else (3.6 if tier == 2 else 4.8)
			var p_dps: float = BalanceConfigScript.POISON_BASE_DPS * sim.economy.get_poison_dps_mult() * (1.5 if tier == 1 else (2.2 if tier == 2 else 3.2))
			grid.apply_poison_splash(cell.x, cell.y, cell.z, p_rad, p_dps, BalanceConfigScript.POISON_BASE_DURATION + float(tier) * 1.5)
			if special == "biohazard_cloud":
				_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs), minf(6.0, 3.6 * c_mult), 32.0 * d_mult, BalanceConfigScript.ELEM_POISON, out_events)
		"heavy_momentum", "wrecking_cleave", "planet_crusher_quake":
			_apply_standard_evo_special(sim, special, cell, pos, c_mult, d_mult, out_events)


func _apply_frost_evo_special(
	sim: Variant,
	special: String,
	cell: Vector3i,
	pos: Vector3,
	d_mult: float,
	out_events: Array[Dictionary]
) -> void:
	var grid: VoxelGrid = sim.grid
	if special == "icicle_pierce" or special == "glacial_lance":
		var depth_n: int = 2 if special == "icicle_pierce" else 5
		var pierce_dmg: int = maxi(2, int(roundf(4.0 * d_mult)))
		for step_z: int in range(1, depth_n + 1):
			var nz: int = cell.z - step_z
			if grid.in_bounds(cell.x, cell.y, nz) and grid.is_solid(cell.x, cell.y, nz):
				grid.set_elem_status(cell.x, cell.y, nz, VoxelTypes.ElemStatus.FROZEN, 5.0)
				var dres: Dictionary = grid.damage_cell(Vector3i(cell.x, cell.y, nz), pierce_dmg, false)
				if bool(dres.get("broken", false)):
					sim.stage_voxels_destroyed += 1
					sim._award_voxel_scrap(base_voxel_scrap_for_event(dres), 1.0, "elemental")
		return
	# absolute_zero_shatter: freeze 4-cell dome and shatter every frozen non-terrain voxel inside it
	var r: int = 4
	var shattered: int = 0
	for dz: int in range(-r, r + 1):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if dx * dx + dy * dy + dz * dz > r * r:
					continue
				var nx: int = cell.x + dx
				var ny: int = cell.y + dy
				var nz: int = cell.z + dz
				if not grid.in_bounds(nx, ny, nz) or not grid.is_solid(nx, ny, nz) or grid.is_terrain_cell(nx, ny, nz):
					continue
				var fi: int = grid.idx(nx, ny, nz)
				if grid.elem_status[fi] == VoxelTypes.ElemStatus.FROZEN:
					var sres: Dictionary = grid.damage_cell(Vector3i(nx, ny, nz), 999, false)
					if bool(sres.get("broken", false)):
						shattered += 1
				else:
					grid.set_elem_status(nx, ny, nz, VoxelTypes.ElemStatus.FROZEN, 6.0)
	if shattered > 0:
		sim.stage_voxels_destroyed += shattered
		sim._award_voxel_scrap(float(shattered) * 0.65, 1.25, "elemental")
		out_events.append({
			"type": "explosion",
			"pos": pos,
			"radius": float(r) * grid.voxel_size,
			"chain_depth": 0,
			"destroyed_count": shattered,
			"score_add": shattered * 25,
		})


func _apply_volt_evo_special(
	sim: Variant,
	special: String,
	cell: Vector3i,
	pos: Vector3,
	c_mult: float,
	d_mult: float,
	out_events: Array[Dictionary]
) -> void:
	var arc_evs: Array[Dictionary] = sim.elemental.apply_element_hit(sim.grid, cell, pos, VoxelTypes.Element.LIGHTNING, true)
	ingest_secondary_events(sim, arc_evs, out_events, true)
	if special == "tesla_storm_pulse":
		var grid: VoxelGrid = sim.grid
		var zapped: int = 0
		for dz: int in range(-3, 4):
			for dx: int in range(-3, 4):
				if zapped >= 4:
					return
				var nx: int = cell.x + dx
				var nz: int = cell.z + dz
				if (dx != 0 or dz != 0) and grid.in_bounds(nx, cell.y, nz) and grid.is_solid(nx, cell.y, nz) and not grid.is_terrain_cell(nx, cell.y, nz):
					var zres: Dictionary = grid.damage_cell(Vector3i(nx, cell.y, nz), maxi(3, int(roundf(5.0 * d_mult))), false)
					if bool(zres.get("broken", false)):
						sim.stage_voxels_destroyed += 1
					zapped += 1
	elif special == "thunder_god_smite":
		_carve_evo_crater(sim, pos + Vector3(0.0, 1.2, 0.0), minf(7.5, 4.6 * c_mult), 48.0 * d_mult, VoxelTypes.Element.LIGHTNING, out_events)


func _apply_standard_evo_special(
	sim: Variant,
	special: String,
	cell: Vector3i,
	pos: Vector3,
	c_mult: float,
	d_mult: float,
	out_events: Array[Dictionary]
) -> void:
	var grid: VoxelGrid = sim.grid
	var vs: float = grid.voxel_size
	if special == "heavy_momentum":
		var nz: int = cell.z - 1
		if grid.in_bounds(cell.x, cell.y, nz) and grid.is_solid(cell.x, cell.y, nz):
			var hres: Dictionary = grid.damage_cell(Vector3i(cell.x, cell.y, nz), maxi(4, int(roundf(6.0 * d_mult))), false)
			if bool(hres.get("broken", false)):
				sim.stage_voxels_destroyed += 1
	elif special == "wrecking_cleave":
		_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs * 1.5), minf(6.5, 3.4 * c_mult), 36.0 * d_mult, VoxelTypes.Element.NONE, out_events)
	elif special == "planet_crusher_quake":
		_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs * 2.5), minf(9.5, 5.8 * c_mult), 64.0 * d_mult, VoxelTypes.Element.NONE, out_events)
		step_collapse(sim, 0.10, out_events, true)


func _carve_evo_crater(
	sim: Variant,
	center_world: Vector3,
	radius_voxels: float,
	power: float,
	elem: int,
	out_events: Array[Dictionary]
) -> void:
	var grid: VoxelGrid = sim.grid
	var eff_r: float = clampf(radius_voxels, 1.0, BalanceConfigScript.CRATER_MAX_RADIUS)
	var seed_i32: int = int(sim._rng.randi() & 0x7FFFFFFF)
	var cres: Dictionary = grid.carve_crater(center_world, eff_r, power, elem, seed_i32 if seed_i32 != 0 else 1)
	var cnt: int = int(cres.get("destroyed_count", 0))
	var sc: int = int(cres.get("score_add", 0))
	if cnt > 0 or sc > 0:
		sim.stage_voxels_destroyed += maxi(0, cnt)
		sim.score += sc
		sim.high_score = maxi(sim.high_score, sim.score)
		var scrap_g: float = sim._award_voxel_scrap(float(maxi(2, cnt)) * 0.45, 1.0, "manual" if elem == VoxelTypes.Element.NONE else "elemental")
		out_events.append({
			"type": "explosion",
			"pos": center_world,
			"radius": eff_r * grid.voxel_size,
			"chain_depth": 1,
			"destroyed_count": cnt,
			"score_add": sc,
			"scrap_add": scrap_g,
			"rubble_positions": cres.get("rubble_positions", PackedVector3Array()),
			"rubble_colors": cres.get("rubble_colors", PackedColorArray()),
		})
	var core_breaks: Variant = cres.get("core_breaks", [])
	if core_breaks is Array:
		for cb: Variant in core_breaks:
			if cb is Dictionary:
				var cbd: Dictionary = cb as Dictionary
				var cb_ev: Dictionary = {
					"type": "brick_break",
					"pos": cbd.get("pos", center_world),
					"mat_id": int(cbd.get("mat_id", 0)),
					"color": cbd.get("color", Color.MAGENTA),
					"kind": VoxelTypes.BrickKind.CORE,
					"combo": sim.combo,
					"score_add": sim._register_brick_break_score(1000, true),
					"scrap_add": sim._award_voxel_scrap(25.0, 1.0, "manual"),
				}
				award_special_break_currencies(sim, cb_ev, out_events)
				out_events.append(cb_ev)
	var unlocks: Variant = cres.get("group_unlocks", [])
	if unlocks is Array:
		for ul: Variant in unlocks:
			if ul is Dictionary:
				out_events.append(ul as Dictionary)


func spawn_prism_ball(
	sim: Variant,
	pos: Vector3,
	source_ball: VoxelTypes.BallState,
	out_events: Array[Dictionary]
) -> void:
	for b: VoxelTypes.BallState in sim.balls:
		if not b.active:
			var base_vel: Vector3 = source_ball.vel if source_ball != null else Vector3(0.0, 2.0, -24.0)
			var base_spd: float = source_ball.speed if source_ball != null else sim.weapon.base_speed
			var split_dir: Vector3 = base_vel.normalized().rotated(Vector3.UP, deg_to_rad(22.0))
			b.active = true
			b.is_split_echo = true
			b.echo_life = 10.0
			b.pos = pos + split_dir * 0.45
			b.prev_pos = b.pos
			b.speed = base_spd
			b.vel = SweptPhysics.enforce_speed_and_min_vz(split_dir * base_spd, base_spd)
			b.radius = VoxelTypes.BALL_RADIUS
			b.return_gravity = sim.tempo.return_gravity
			b.pierce_charges = 0
			b.meteor = false
			b.forecourt_bounces = 0
			b.overcharged = false
			b.dmg_mult = source_ball.dmg_mult if source_ball != null else sim.economy.cached_ball_dmg
			b.last_hit_source = source_ball.last_hit_source if source_ball != null else "player"
			b.missed_by_player = false
			b.flyby_cooldown = 0.0
			b.impact_tier = mini(2, source_ball.impact_tier) if source_ball != null else 0
			if source_ball != null:
				b.element = source_ball.element
				b.elem_charges = source_ball.elem_charges
				b.evolution_id = source_ball.evolution_id
			else:
				b.element = VoxelTypes.Element.NONE
				b.elem_charges = 0
				b.evolution_id = sim.economy.get_active_evolution_id(VoxelTypes.Element.NONE)
			sim.active_ball_count = sim._count_active_balls()
			out_events.append({
				"type": "prism_split",
				"pos": pos,
				"active_balls": sim.active_ball_count,
			})
			return


func spawn_elem_orb(sim: Variant, pos: Vector3, element: int) -> void:
	for o: VoxelTypes.ElemOrbState in sim.orbs:
		if not o.active:
			o.active = true
			o.pos = pos
			o.element = element
			o.life = 6.5
			var to_player_x: float = clampf((sim.player.state.pos.x - pos.x) * 0.14, -2.8, 2.8)
			var to_player_y: float = clampf(((sim.player.state.pos.y + 1.2) - pos.y) * 0.18, -1.8, 1.8)
			o.vel = Vector3(to_player_x, to_player_y, sim.tempo.orb_speed)
			return


func step_orbs(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var p_center: Vector3 = sim.player.state.pos + Vector3(0.0, 1.05, 0.0)
	var cmax: Vector3 = sim._court_max()
	for o: VoxelTypes.ElemOrbState in sim.orbs:
		if not o.active:
			continue
		o.life -= dt
		if o.life <= 0.0 or o.pos.z > cmax.z:
			o.active = false
			continue
		o.vel.y = lerpf(o.vel.y, clampf((p_center.y - o.pos.y) * 1.4, -2.5, 2.5), clampf(dt * 2.5, 0.0, 1.0))
		o.pos += o.vel * dt
		if o.pos.distance_squared_to(p_center) <= ORB_CATCH_RADIUS_SQ:
			o.active = false
			sim.player.state.bat_element = o.element
			sim.player.state.bat_elem_swings = 2 + sim.economy.cached_elem_bat_charge_bonus
			out_events.append({
				"type": "orb_caught",
				"element": o.element,
				"pos": o.pos,
			})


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
					record_collection_voxels(sim, cnt)
					record_collection_collapse(sim, cnt)
					var bonus: int = cnt * COLLAPSE_VOXEL_BONUS
					sim.score += bonus
					sim.high_score = maxi(sim.high_score, sim.score)
					cev["score_add"] = bonus
					cev["scrap_add"] = sim._award_voxel_scrap(float(cnt) * 0.5, sim.economy.get_avalanche_bonus_mult(), "manual")
					sim.workers.shave_orbital_cooldown(2.0)
					if sim.replay != null and sim.replay.is_recording() and cnt >= BalanceConfigScript.FALLING_BODY_VOXEL_THRESHOLD:
						sim.replay.record_collapse_bookmark(sim.sim_tick, cnt, cev.get("center", sim.grid.last_blast_world))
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
				record_collection_voxels(sim, 1)
				record_collection_material(sim, int(ev.get("mat_id", 0)))
				scrap_g = sim._award_voxel_scrap(base_voxel_scrap_for_event(ev), 1.0, "manual" if is_p_src else "elemental")
				award_special_break_currencies(sim, ev, out_events)
			ev["combo"] = sim.combo
			ev["score_add"] = awarded
			ev["scrap_add"] = scrap_g
		elif et == "poison_corrode_break" or et == "void_crush_break":
			var p_awarded: int = 0
			var p_scrap: float = 0.0
			if award_score:
				var p_pts: int = int(ev.get("score_add", 100))
				p_awarded = sim._register_brick_break_score(p_pts, false)
				sim.stage_voxels_destroyed += 1
				record_collection_voxels(sim, 1)
				record_collection_material(sim, int(ev.get("mat_id", 0)))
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
			record_collection_reaction(sim, r_name)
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
				record_collection_voxels(sim, maxi(0, e_cnt))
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
	record_collection_voxels(sim, crumbled.size())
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
	_grant_rare_milestone_gear(sim, out_events)
	evaluate_cosmetic_trail_unlocks(sim, out_events)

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


func evaluate_cosmetic_trail_unlocks(sim: Variant, out_events: Array[Dictionary]) -> void:
	if sim.economy == null:
		return
	var newly_unlocked: Array[String] = []
	if sim.economy.highest_stage_cleared >= 1 and sim.economy.unlock_cosmetic_trail("neon_plasma"):
		newly_unlocked.append("neon_plasma")
	if sim.economy.total_ascensions >= 1 and sim.economy.unlock_cosmetic_trail("gold_bullion"):
		newly_unlocked.append("gold_bullion")
	if sim.contracts != null and sim.contracts.lifetime_completed >= 5 and sim.economy.unlock_cosmetic_trail("prismatic"):
		newly_unlocked.append("prismatic")
	if (sim.economy.relics >= 1 or (sim.economy.total_ascensions >= 1 and sim.economy.highest_post_asc_stage >= 4)) and sim.economy.unlock_cosmetic_trail("void_starlight"):
		newly_unlocked.append("void_starlight")
	for tid: String in newly_unlocked:
		out_events.append({
			"type": "cosmetic_trail_unlocked",
			"trail_id": tid,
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


static func base_voxel_scrap_for_event(ev: Dictionary) -> float:
	var kind: int = int(ev.get("kind", VoxelTypes.BrickKind.STANDARD))
	match kind:
		VoxelTypes.BrickKind.CORE:
			return 25.0
		VoxelTypes.BrickKind.EXPLOSIVE, VoxelTypes.BrickKind.TURRET, VoxelTypes.BrickKind.MAGMA_SLAG:
			return 8.0
		VoxelTypes.BrickKind.REINFORCED, VoxelTypes.BrickKind.REGEN, VoxelTypes.BrickKind.SHIELD_GEN, VoxelTypes.BrickKind.LOCK_NODE, VoxelTypes.BrickKind.PRISM:
			return 4.0
		VoxelTypes.BrickKind.ARMORED:
			return 1.5
		_:
			var mat_id: int = int(ev.get("mat_id", 0))
			if mat_id > 0:
				var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
				if mat != null:
					if mat_id == VoxelPalettes.MAT_CONCRETE or mat.audio_mat == VoxelTypes.AudioMaterial.METAL:
						return 1.5
					if mat.audio_mat == VoxelTypes.AudioMaterial.WOOD or mat.audio_mat == VoxelTypes.AudioMaterial.DIRT or mat.audio_mat == VoxelTypes.AudioMaterial.GLASS or mat.hardness <= 1:
						return 0.25
			return 0.5


static func build_offline_earnings_breakdown(
	sim: Variant,
	elapsed_sec: float,
	capped_sec: float,
	total_scrap: float
) -> Dictionary:
	var economy: Variant = sim.economy
	var foreman_lv: int = economy.get_level("exp_offline_foreman") if economy != null else 0
	var cap_hours: float = BalanceConfigScript.offline_cap_hours(foreman_lv)
	var clean_total: float = maxf(0.0, total_scrap)
	var idle_crew_sps: float = economy.get_idle_crew_scrap_per_sec(sim.material_tier) if economy != null else 0.0
	var w_crew: float = 0.0
	var w_cannon: float = 0.0
	var w_drone: float = 0.0
	if economy != null:
		var twin_mult: float = maxf(1.0, economy.get_twin_cannons_mult())
		var n_units: int = mini(economy.unit_counts.size(), BalanceConfigScript.CREW_BASE_SPS.size())
		for uid: int in range(n_units):
			var cnt: int = economy.unit_counts[uid]
			if cnt <= 0:
				continue
			var unit_sps: float = float(cnt) * BalanceConfigScript.CREW_BASE_SPS[uid] * float(EconomyStateScript.milestone_info(cnt)["mult"])
			if uid == VoxelTypes.CrewUnitId.PITCHING_CANNON:
				w_cannon += unit_sps * twin_mult
			elif uid == VoxelTypes.CrewUnitId.MAGNET_DRONE:
				w_drone += unit_sps
			else:
				w_crew += unit_sps
	var w_sum: float = w_crew + w_cannon + w_drone
	var crew_scrap: float = 0.0
	var cannon_scrap: float = 0.0
	var drone_scrap: float = 0.0
	if w_sum > 0.0 and clean_total > 0.0:
		crew_scrap = floor(clean_total * (w_crew / w_sum))
		cannon_scrap = floor(clean_total * (w_cannon / w_sum))
		drone_scrap = maxf(0.0, clean_total - crew_scrap - cannon_scrap)
	elif clean_total > 0.0:
		crew_scrap = clean_total
	var est_away: Dictionary = estimate_offline_demolition(sim, capped_sec, clean_total)
	return {
		"elapsed_sec": maxf(0.0, elapsed_sec),
		"capped_sec": maxf(0.0, capped_sec),
		"cap_hours": cap_hours,
		"idle_crew_sps": idle_crew_sps,
		"stages_cleared": int(est_away["stages_cleared"]),
		"voxels_flattened": int(est_away["voxels_flattened"]),
		"crew_scrap": crew_scrap,
		"cannon_scrap": cannon_scrap,
		"drone_scrap": drone_scrap,
		"total_scrap": clean_total,
		"summary_line": str(est_away["summary_line"]),
	}


static func estimate_offline_demolition(
	sim: Variant,
	capped_sec: float,
	total_scrap: float
) -> Dictionary:
	var clean_scrap: float = maxf(0.0, total_scrap)
	var clean_sec: float = maxf(0.0, capped_sec)
	if clean_scrap <= 0.0 or clean_sec < BalanceConfigScript.OFFLINE_MIN_PAYOUT_SEC:
		return {"stages_cleared": 0, "voxels_flattened": 0, "summary_line": "No offline progress"}
	var p_tier: int = clampi(int(sim.plot_tier), 0, 3)
	var m_tier: int = maxi(1, int(sim.material_tier))
	var scrap_mult: float = maxf(1.0, float(sim.economy.cached_scrap_mult)) if sim.economy != null else 1.0
	var avg_stage_voxels: float = 14000.0 * (1.0 + 0.55 * float(p_tier))
	var stage_scrap_val: float = maxf(
		600.0,
		avg_stage_voxels * 0.45 * pow(1.38, float(maxi(0, m_tier - 1))) * scrap_mult
	)
	var max_by_time: int = maxi(0, int(floor(clean_sec / 12.0)))
	var stages_cleared: int = mini(max_by_time, int(floor(clean_scrap / stage_scrap_val)))
	var rem_frac: float = clampf(fposmod(clean_scrap, stage_scrap_val) / stage_scrap_val, 0.0, 0.95)
	var voxels_flattened: int = int(roundf((float(stages_cleared) + rem_frac) * avg_stage_voxels))
	var summary_line: String
	if stages_cleared > 0:
		var noun: String = "stage" if stages_cleared == 1 else "stages"
		summary_line = "%d %s cleared · %s Scrap" % [stages_cleared, noun, BigNumScript.fmt(clean_scrap)]
	else:
		summary_line = "%s voxels flattened · %s Scrap" % [BigNumScript.fmt(float(voxels_flattened)), BigNumScript.fmt(clean_scrap)]
	return {
		"stages_cleared": stages_cleared,
		"voxels_flattened": voxels_flattened,
		"summary_line": summary_line,
	}


static func apply_offline_progress_with_report(sim: Variant, elapsed_sec: float) -> Dictionary:
	var clean_elapsed: float = maxf(0.0, elapsed_sec)
	var econ: Variant = sim.economy
	var foreman_lv: int = econ.get_level("exp_offline_foreman") if econ != null else 0
	var cap_hours: float = BalanceConfigScript.offline_cap_hours(foreman_lv)
	var capped_sec: float = clampf(clean_elapsed, 0.0, cap_hours * 3600.0)
	var idle_sps: float = econ.get_idle_crew_scrap_per_sec(sim.material_tier) if econ != null else 0.0
	var eff: float = clampf(float(econ.cached_offline_eff), 0.0, 1.0) if econ != null else 0.60
	var total_scrap: float = 0.0
	if capped_sec >= BalanceConfigScript.OFFLINE_MIN_PAYOUT_SEC and idle_sps > 0.0:
		total_scrap = floor(capped_sec * idle_sps * eff)
	if total_scrap > 0.0 and econ != null:
		econ.add_offline_scrap(total_scrap)
	var report: Dictionary = build_offline_earnings_breakdown(sim, clean_elapsed, capped_sec, total_scrap)
	var cleared: int = int(report.get("stages_cleared", 0))
	if cleared > 0 and econ != null and econ.auto_advance_enabled and not econ.farm_current_tier:
		econ.highest_stage_cleared = maxi(econ.highest_stage_cleared, sim.stage_number + cleared - 1)
	sim.last_away_report = report.duplicate(true)
	return report


func setup_stage_boss_and_modifier(
	sim: Variant,
	s_idx: int,
	p_tier: int,
	m_tier: int
) -> void:
	sim._earthquake_timer = 0.0
	if StageBuilderScript.is_boss_stage(s_idx) and not sim.is_daily_challenge_active():
		var bid: String = StageBuilderScript.get_boss_id_for_stage(s_idx)
		var boss_data: Dictionary = StageBuilderScript.build_boss_stage(sim.grid, bid, p_tier, s_idx, m_tier)
		sim.stage_meta = boss_data["meta"] as VoxelTypes.StageMetadata
		sim.boss.setup_boss({
			"boss_id": str(boss_data.get("boss_id", bid)),
			"meta": {"title": sim.stage_meta.name},
			"components": boss_data.get("components", []),
		})
		sim.active_modifier_id = ""
		var snap: Dictionary = sim.boss.get_ui_snapshot()
		var b_center: Vector3 = sim.grid.origin + Vector3(
			float(sim.grid.width) * 0.5,
			float(sim.grid.height) * 0.45,
			float(sim.grid.depth) * 0.45
		) * sim.grid.voxel_size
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
			var b_center: Vector3 = sim.grid.origin + Vector3(
				float(sim.grid.width) * 0.5,
				float(sim.grid.height) * 0.45,
				float(sim.grid.depth) * 0.45
			) * sim.grid.voxel_size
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
		if mat_id == 0:
			continue
		if (grid.flags[i] & (VoxelGrid.FLAG_TERRAIN | VoxelGrid.FLAG_ANCHOR | VoxelGrid.FLAG_SHIELDED)) != 0:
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
	var drop_id: String = EquipmentSystemScript.get_boss_drop_id(bid)
	if not drop_id.is_empty() and sim.economy.grant_equipment(drop_id):
		var item: Dictionary = EquipmentSystemScript.get_item(drop_id)
		out_events.append({
			"type": "equipment_dropped",
			"item_id": drop_id,
			"name": str(item.get("name", drop_id)),
			"slot": str(item.get("slot", "bat")),
			"rarity": str(item.get("rarity", "legendary")),
			"source_boss": bid,
			"pos": sim.grid.last_blast_world,
		})
	sim.boss.clear()


func spawn_frenzy_bonus_balls(sim: Variant, serve_pos: Vector3, launch_vel: Vector3) -> void:
	var bonus: int = sim.get_active_modifier_bonus_balls()
	if bonus <= 0:
		return
	var base_dir: Vector3 = launch_vel.normalized()
	var spd: float = sim.weapon.base_speed
	var spawned: int = 0
	for i: int in range(1, sim.balls.size()):
		if spawned >= bonus:
			break
		var b: VoxelTypes.BallState = sim.balls[i]
		if b.active:
			continue
		spawned += 1
		var sign_s: float = -1.0 if (spawned % 2) == 1 else 1.0
		var ang_deg: float = (9.0 + float((spawned - 1) / 2) * 6.0) * sign_s
		var fdir: Vector3 = base_dir.rotated(Vector3.UP, deg_to_rad(ang_deg)).normalized()
		if fdir.z > -0.35:
			fdir = Vector3(fdir.x, fdir.y, -0.55).normalized()
		b.active = true
		b.is_split_echo = false
		b.recycle_timer = 0.0
		b.last_hit_source = "player"
		b.missed_by_player = false
		b.pos = serve_pos + Vector3(sign_s * 0.45, 0.05, -0.15)
		b.prev_pos = b.pos
		b.speed = spd
		b.vel = SweptPhysics.enforce_speed_and_min_vz(fdir * spd, spd)
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = sim.tempo.return_gravity
		b.overcharged = (sim.active_modifier_id == "overcharged")
		b.evolution_id = sim.economy.get_active_evolution_id(b.element)
	sim.active_ball_count = sim._count_active_balls()


func step_ball_recycling(
	sim: Variant,
	dt: float,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	var max_owned: int = mini(VoxelTypes.MAX_SIM_BALLS, sim.economy.get_effective_max_balls() + sim.get_active_modifier_bonus_balls())
	var active_owned: int = 0
	for b: VoxelTypes.BallState in sim.balls:
		if b.active and not b.is_split_echo:
			active_owned += 1
		elif not b.active and b.recycle_timer > 0.0:
			b.recycle_timer = maxf(0.0, b.recycle_timer - dt)

	if sim._extra_ball_launch_cd > 0.0:
		sim._extra_ball_launch_cd = maxf(0.0, sim._extra_ball_launch_cd - dt)
	if (
		sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) <= 0
		and active_owned > 0
		and active_owned < max_owned
		and sim._extra_ball_launch_cd <= 0.0
	):
		for b: VoxelTypes.BallState in sim.balls:
			if not b.active and b.recycle_timer <= 0.0:
				var sp: Vector3 = sim.player.get_serve_ball_pos() + Vector3(sim._rng.randf_range(-0.6, 0.6), 0.15, -0.3)
				var tgt: Vector3 = core_positions[sim._rng.randi() % core_positions.size()] if not core_positions.is_empty() else Vector3(0.0, 4.0, sim._court_min().z + 8.0)
				var dir: Vector3 = (tgt - sp).normalized()
				if dir.z > -0.35:
					dir = Vector3(dir.x, dir.y, -0.55).normalized()
				b.active = true
				b.is_split_echo = false
				b.worker_shot = false
				b.last_hit_source = "player"
				b.missed_by_player = false
				b.flyby_cooldown = 0.0
				b.impact_tier = 0
				b.overcharged = (sim.active_modifier_id == "overcharged")
				b.evolution_id = sim.economy.get_active_evolution_id(b.element)
				b.pos = sp
				b.prev_pos = sp
				b.speed = sim.weapon.base_speed
				b.vel = SweptPhysics.enforce_speed_and_min_vz(dir * b.speed, b.speed)
				b.radius = VoxelTypes.BALL_RADIUS
				b.return_gravity = sim.tempo.return_gravity
				b.dmg_mult = maxf(1.0, sim.economy.cached_ball_dmg)
				b.forecourt_bounces = 0
				b.split_gen = 0
				sim._extra_ball_launch_cd = maxf(0.04, 0.28 / maxf(1.0, sim.economy.get_recycle_speed_mult()))
				out_events.append({
					"type": "cannon_fire",
					"slot": 0,
					"pos": sp,
					"dir": dir,
					"ball_id": b.id,
				})
				break


func launch_initial_cannon_volley(sim: Variant) -> void:
	var cap: int = mini(VoxelTypes.MAX_SIM_BALLS, mini(sim.economy.get_effective_max_balls(), 4) + sim.get_active_modifier_bonus_balls())
	var cores: Array[Vector3] = sim.grid.get_core_world_positions()
	var cmin: Vector3 = sim._court_min()
	var team_batters: int = (
		sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER)
		+ sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PRO_SLUGGER)
	)
	var team_dmg_mult: float = 1.0 + 0.12 * float(team_batters)
	var twin_mult: float = maxf(1.0, sim.economy.get_twin_cannons_mult())
	for i: int in range(cap):
		var b: VoxelTypes.BallState = sim.balls[i]
		var sx: float = lerpf(-4.5, 4.5, 0.5 if cap == 1 else float(i) / float(cap - 1))
		var lp := Vector3(sx, VoxelTypes.APRON_GROUND_Y + 1.5, 1.5)
		var tgt: Vector3 = cores[i % cores.size()] if not cores.is_empty() else Vector3(sx * 0.5, 4.2, cmin.z + 8.0)
		var dir: Vector3 = (tgt - lp).normalized()
		if dir.z > -0.35:
			dir = Vector3(dir.x, dir.y, -0.55).normalized()
		b.active = true
		b.is_split_echo = false
		b.recycle_timer = 0.0
		b.worker_shot = true
		b.last_hit_source = "crew"
		b.missed_by_player = false
		b.flyby_cooldown = 0.0
		b.impact_tier = 0
		b.evolution_id = sim.economy.get_active_evolution_id(b.element)
		b.pos = lp
		b.prev_pos = lp
		b.speed = sim.tempo.outbound_base_speed
		b.vel = SweptPhysics.enforce_speed_and_min_vz(dir * b.speed, b.speed)
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = sim.tempo.return_gravity
		b.dmg_mult = maxf(2.0, sim.economy.cached_ball_dmg * 2.0 * team_dmg_mult * twin_mult)
		b.forecourt_bounces = 0
		b.split_gen = 0
	sim.active_ball_count = sim._count_active_balls()


func apply_prestige_starting_infusion(sim: Variant) -> void:
	if sim.economy == null or sim.player == null or sim.is_daily_challenge_active():
		return
	var start_rk: int = int(sim.economy.get_prestige_bonuses().get("starting_elem_charge", 0))
	if start_rk <= 0:
		return
	if sim.player.state.bat_element == VoxelTypes.Element.NONE or sim.player.state.bat_elem_swings <= 0:
		sim.player.state.bat_element = VoxelTypes.Element.FIRE
		sim.player.state.bat_elem_swings = maxi(
			sim.player.state.bat_elem_swings,
			start_rk * 2 + sim.economy.cached_elem_bat_charge_bonus
		)


func try_buy_prestige_node(sim: Variant, node_id: String) -> bool:
	if sim.economy == null or not sim.economy.try_buy_prestige_node(node_id):
		return false
	sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
	if node_id == "pt_elem_infusion":
		apply_prestige_starting_infusion(sim)
	sim._pending_events.append({
		"type": "prestige_node_bought",
		"node_id": node_id,
		"rank": sim.economy.get_prestige_rank(node_id),
	})
	return true


func respec_prestige_tree(sim: Variant) -> int:
	if sim.economy == null:
		return 0
	var refunded: int = sim.economy.respec_prestige_tree()
	sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
	if refunded > 0:
		sim._pending_events.append({
			"type": "prestige_respec",
			"permits_refunded": refunded,
		})
	return refunded


func step_auto_foreman(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if sim.auto_foreman == null or sim.economy == null or sim.is_daily_challenge_active():
		return
	var fevs: Array[Dictionary] = sim.auto_foreman.step(sim.economy, dt)
	if fevs.is_empty():
		return
	var bought_any: bool = false
	for fev: Dictionary in fevs:
		if str(fev.get("type", "")) == "foreman_auto_buy":
			bought_any = true
		out_events.append(fev)
	if bought_any:
		sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
		if sim.phase == VoxelTypes.GamePhase.SERVE and sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) > 0:
			sim.phase = VoxelTypes.GamePhase.PLAYING
			launch_initial_cannon_volley(sim)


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


func ingest_player_events(sim: Variant, player_evs: Array[Dictionary], out_events: Array[Dictionary]) -> void:
	for pev: Dictionary in player_evs:
		out_events.append(pev)
		if str(pev.get("type", "")) == "player_land" and sim.economy != null and sim.economy.has_legendary_effect("landing_shockwave"):
			_trigger_legendary_aftershock(sim, pev.get("pos", sim.player.state.pos), out_events)


func step_legendary_equipment(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if sim.economy == null or sim.player == null:
		return
	sim.player.set_move_speed_mult(sim.economy.cached_move_speed_mult)
	if sim.is_daily_challenge_active():
		return
	if sim.economy.has_legendary_effect("regen_elem_charges"):
		_pocket_reactor_timer += dt
		if _pocket_reactor_timer >= POCKET_REACTOR_INTERVAL:
			_pocket_reactor_timer -= POCKET_REACTOR_INTERVAL
			var max_chg: int = 4 + sim.economy.cached_elem_bat_charge_bonus
			if sim.player.state.bat_element == VoxelTypes.Element.NONE:
				sim.player.state.bat_element = VoxelTypes.Element.FIRE
			if sim.player.state.bat_elem_swings < max_chg:
				sim.player.state.bat_elem_swings += 1
				out_events.append({
					"type": "pocket_reactor_charge",
					"element": sim.player.state.bat_element,
					"charges": sim.player.state.bat_elem_swings,
					"pos": sim.player.state.pos + Vector3(0.0, 1.35, 0.0),
				})


func _tick_legendary_demo_order(sim: Variant, pos: Vector3, out_events: Array[Dictionary]) -> void:
	if sim.economy == null or not sim.economy.has_legendary_effect("explode_every_5th"):
		return
	_demo_order_hit_counter += 1
	if _demo_order_hit_counter < 5:
		return
	_demo_order_hit_counter = 0
	var grid: VoxelGrid = sim.grid
	var seed_i32: int = int(sim._rng.randi() & 0x7FFFFFFF)
	var cres: Dictionary = grid.carve_crater(pos, 3.8, 26.0, VoxelTypes.Element.FIRE, seed_i32 if seed_i32 != 0 else 1)
	var cnt: int = int(cres.get("destroyed_count", 0))
	if cnt > 0:
		sim.stage_voxels_destroyed += cnt
		record_collection_voxels(sim, cnt)
		sim._award_voxel_scrap(float(cnt) * 0.50, 1.25, "manual")
	out_events.append({
		"type": "legendary_demo_order",
		"pos": pos,
		"destroyed_count": cnt,
	})


func _trigger_legendary_thunderclap(sim: Variant, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	var ppos: Vector3 = sim.player.state.pos + Vector3(0.0, 1.35, 0.0)
	var candidates: Array[Dictionary] = []
	for z: int in range(grid.depth - 1, 0, -1):
		if candidates.size() >= 12:
			break
		for y: int in range(1, mini(grid.height - 1, 20)):
			for x: int in range(1, grid.width - 1):
				var i: int = grid.idx(x, y, z)
				var mid: int = grid.materials[i]
				if mid == 0 or (grid.flags[i] & (VoxelGrid.FLAG_TERRAIN | VoxelGrid.FLAG_SHIELDED)) != 0:
					continue
				var kind: int = VoxelPalettes.get_kind(mid)
				if kind == VoxelTypes.BrickKind.INDESTRUCTIBLE or kind == VoxelTypes.BrickKind.VAULT_GATE:
					continue
				var wpos: Vector3 = grid.cell_to_world_center(Vector3i(x, y, z))
				candidates.append({"cell": Vector3i(x, y, z), "pos": wpos, "d2": ppos.distance_squared_to(wpos)})
				if candidates.size() >= 12:
					break
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
	var targets := PackedVector3Array()
	var dmg: int = maxi(3, int(roundf(6.0 * maxf(1.0, sim.economy.cached_ball_dmg))))
	for k: int in range(mini(4, candidates.size())):
		var c: Vector3i = candidates[k]["cell"] as Vector3i
		var wp: Vector3 = candidates[k]["pos"] as Vector3
		targets.append(wp)
		grid.set_elem_status(c.x, c.y, c.z, VoxelTypes.ElemStatus.SHOCKED, 3.0)
		var dres: Dictionary = grid.damage_cell(c, dmg, false)
		if bool(dres.get("broken", false)):
			sim.stage_voxels_destroyed += 1
			record_collection_voxels(sim, 1)
			record_collection_material(sim, int(dres.get("mat_id", 0)))
			sim._award_voxel_scrap(base_voxel_scrap_for_event(dres), 1.0, "elemental")
	out_events.append({
		"type": "legendary_thunderclap",
		"pos": ppos,
		"from": ppos,
		"targets": targets,
	})


func _trigger_legendary_aftershock(sim: Variant, land_pos: Vector3, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	var vs: float = grid.voxel_size
	var inv_vs: float = 1.0 / vs
	var orig: Vector3 = grid.origin
	var min_x: int = maxi(1, int(floor((land_pos.x - AFTERSHOCK_RADIUS - orig.x) * inv_vs)))
	var max_x: int = mini(grid.width - 2, int(floor((land_pos.x + AFTERSHOCK_RADIUS - orig.x) * inv_vs)))
	var min_y: int = 1
	var max_y: int = mini(grid.height - 2, int(floor((land_pos.y + AFTERSHOCK_RADIUS - orig.y) * inv_vs)))
	var min_z: int = maxi(1, int(floor((land_pos.z - AFTERSHOCK_RADIUS - orig.z) * inv_vs)))
	var max_z: int = mini(grid.depth - 2, int(floor((land_pos.z + AFTERSHOCK_RADIUS - orig.z) * inv_vs)))
	var r2: float = AFTERSHOCK_RADIUS * AFTERSHOCK_RADIUS
	var damaged: int = 0
	for z: int in range(max_z, min_z - 1, -1):
		if damaged >= 24:
			break
		for y: int in range(min_y, max_y + 1):
			if damaged >= 24:
				break
			for x: int in range(min_x, max_x + 1):
				var i: int = grid.idx(x, y, z)
				var mid: int = grid.materials[i]
				if mid == 0 or (grid.flags[i] & (VoxelGrid.FLAG_TERRAIN | VoxelGrid.FLAG_ANCHOR | VoxelGrid.FLAG_SHIELDED)) != 0:
					continue
				var kind: int = VoxelPalettes.get_kind(mid)
				if kind == VoxelTypes.BrickKind.INDESTRUCTIBLE or kind == VoxelTypes.BrickKind.VAULT_GATE:
					continue
				var wp: Vector3 = grid.cell_to_world_center(Vector3i(x, y, z))
				if wp.distance_squared_to(land_pos) <= r2:
					var dres: Dictionary = grid.damage_cell(Vector3i(x, y, z), 4, false)
					damaged += 1
					if bool(dres.get("broken", false)):
						sim.stage_voxels_destroyed += 1
						record_collection_voxels(sim, 1)
						record_collection_material(sim, mid)
						sim._award_voxel_scrap(base_voxel_scrap_for_event(dres), 1.0, "manual")
					if damaged >= 24:
						break
	if damaged == 0:
		for z: int in range(grid.depth - 2, 0, -1):
			if damaged >= 8:
				break
			for y: int in range(1, mini(grid.height - 2, 9)):
				if damaged >= 8:
					break
				for x: int in range(min_x, max_x + 1):
					var j: int = grid.idx(x, y, z)
					var mid2: int = grid.materials[j]
					if mid2 == 0 or (grid.flags[j] & (VoxelGrid.FLAG_TERRAIN | VoxelGrid.FLAG_ANCHOR | VoxelGrid.FLAG_SHIELDED)) != 0:
						continue
					var kind2: int = VoxelPalettes.get_kind(mid2)
					if kind2 == VoxelTypes.BrickKind.INDESTRUCTIBLE or kind2 == VoxelTypes.BrickKind.VAULT_GATE:
						continue
					var dres2: Dictionary = grid.damage_cell(Vector3i(x, y, z), 4, false)
					damaged += 1
					if bool(dres2.get("broken", false)):
						sim.stage_voxels_destroyed += 1
						record_collection_voxels(sim, 1)
						record_collection_material(sim, mid2)
						sim._award_voxel_scrap(base_voxel_scrap_for_event(dres2), 1.0, "manual")
					if damaged >= 8:
						break
	out_events.append({
		"type": "legendary_aftershock",
		"pos": land_pos,
		"damaged_count": damaged,
	})


func _grant_rare_milestone_gear(sim: Variant, out_events: Array[Dictionary]) -> void:
	if sim.economy == null or sim.is_daily_challenge_active():
		return
	var rare_id: String = str(RARE_MILESTONE_DROPS.get(sim.stage_number, ""))
	if rare_id.is_empty():
		return
	if sim.economy.grant_equipment(rare_id):
		var r_item: Dictionary = EquipmentSystemScript.get_item(rare_id)
		out_events.append({
			"type": "equipment_dropped",
			"item_id": rare_id,
			"name": str(r_item.get("name", rare_id)),
			"slot": str(r_item.get("slot", "bat")),
			"rarity": str(r_item.get("rarity", "rare")),
			"source_stage": sim.stage_number,
			"pos": sim.player.state.pos + Vector3(0.0, 2.2, -3.0),
		})


func record_collection_voxels(sim: Variant, count: int) -> void:
	if count > 0 and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_voxels(count)


func record_collection_material(sim: Variant, mat_id: int) -> void:
	if mat_id > 0 and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_material(mat_id)


func record_collection_reaction(sim: Variant, r_name: String) -> void:
	if not r_name.is_empty() and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_reaction(r_name)


func record_collection_collapse(sim: Variant, count: int) -> void:
	if count > 0 and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_collapse(count)


func record_collection_combo(sim: Variant, combo_val: int) -> void:
	if combo_val > 0 and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_combo(combo_val)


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
	var spawn_p := Vector3(
		0.0,
		VoxelTypes.APRON_GROUND_Y,
		clampf(minf(3.0, pspec.player_max_z - 1.0), pspec.player_min_z + 1.0, pspec.player_max_z)
	)
	sim.player.reset(spawn_p)
	sim._apply_tempo_to_subsystems()
	sim.weapon_solver.reset()
	sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
	sim.workers.reset_timers()
	sim._sync_weapon_fields()
	sim._reset_ball_for_serve()
	apply_prestige_starting_infusion(sim)
	sim.phase = VoxelTypes.GamePhase.SERVE
	sim._pending_events.append({
		"type": "custom_stage_loaded",
		"stage_name": sim.stage_name,
		"plot_tier": sim.plot_tier,
	})
	return res
