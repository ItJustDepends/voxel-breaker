class_name EquipmentEffectSystem
extends RefCounted

## Milestone 8 Boss Legendary active effects, Boss/Rare gear drops, CollectionTracker
## recording, Prestige Tree / AutoForeman sim hooks, and Offline Away-Report calculations.
## Pure RefCounted simulation sub-system (zero Node deps, zero back-references to GameSim).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const EquipmentSystemScript := preload("res://scripts/incremental/equipment_system.gd")
const MaterialResistanceSystemScript := preload("res://scripts/sim/material_resistance_system.gd")

const POCKET_REACTOR_INTERVAL: float = 8.0
const AFTERSHOCK_RADIUS: float = 6.5
const BELL_RINGER_RADIUS: float = 4.5
const SPLINTER_MAX_CELLS: int = 12
const RARE_MILESTONE_DROPS: Dictionary = {
	1: "eq_bat_rebar_club",
	2: "eq_gloves_chalk_grip",
	3: "eq_helmet_hard_hat",
	4: "eq_boots_steel_toe",
	5: "eq_pack_capacitor_satchel",
}

var _demo_order_hit_counter: int = 0
var _pocket_reactor_timer: float = 0.0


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


func ingest_player_events(sim: Variant, player_evs: Array[Dictionary], out_events: Array[Dictionary]) -> void:
	for pev: Dictionary in player_evs:
		out_events.append(pev)
		if str(pev.get("type", "")) == "player_land" and sim.economy != null and sim.economy.has_legendary_effect("landing_shockwave"):
			trigger_aftershock(sim, pev.get("pos", sim.player.state.pos), out_events)


func step_legendary_equipment(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if sim.economy == null or sim.player == null:
		return
	sim.player.set_move_speed_mult(sim.economy.cached_move_speed_mult)
	if sim.weapon_solver != null:
		sim.weapon_solver.set_legendary_context(sim.economy, sim.combo, sim.active_ball_count)
		if sim.economy.meta != null and sim.economy.meta.training_mastery != null:
			var tm: Variant = sim.economy.meta.training_mastery
			sim.weapon_solver.set_training_mastery_bonus(tm.get_swing_power_mult(), tm.get_sweet_spot_bonus_sec())
	if sim.economy.meta != null and sim.economy.meta.crew_roster != null:
		for uid: int in range(mini(6, sim.economy.unit_counts.size())):
			var cnt: int = sim.economy.unit_counts[uid]
			if cnt > 0:
				sim.economy.meta.crew_roster.ensure_recruited(uid, cnt)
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


func tick_demo_order(sim: Variant, pos: Vector3, out_events: Array[Dictionary]) -> void:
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
		record_voxels(sim, cnt)
		sim._award_voxel_scrap(float(cnt) * 0.50, 1.25, "manual")
	out_events.append({
		"type": "legendary_demo_order",
		"pos": pos,
		"destroyed_count": cnt,
	})


func trigger_thunderclap(sim: Variant, out_events: Array[Dictionary]) -> void:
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
			record_voxels(sim, 1)
			record_material(sim, int(dres.get("mat_id", 0)))
			sim._award_voxel_scrap(base_voxel_scrap_for_event(dres), 1.0, "elemental")
	out_events.append({
		"type": "legendary_thunderclap",
		"pos": ppos,
		"from": ppos,
		"targets": targets,
	})


func trigger_aftershock(sim: Variant, land_pos: Vector3, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	var inv_vs: float = 1.0 / grid.voxel_size
	var orig: Vector3 = grid.origin
	var min_x: int = maxi(1, int(floor((land_pos.x - AFTERSHOCK_RADIUS - orig.x) * inv_vs)))
	var max_x: int = mini(grid.width - 2, int(floor((land_pos.x + AFTERSHOCK_RADIUS - orig.x) * inv_vs)))
	var max_y: int = mini(grid.height - 2, int(floor((land_pos.y + AFTERSHOCK_RADIUS - orig.y) * inv_vs)))
	var min_z: int = maxi(1, int(floor((land_pos.z - AFTERSHOCK_RADIUS - orig.z) * inv_vs)))
	var max_z: int = mini(grid.depth - 2, int(floor((land_pos.z + AFTERSHOCK_RADIUS - orig.z) * inv_vs)))
	var damaged: int = _damage_aftershock_band(sim, land_pos, min_x, max_x, 1, max_y, min_z, max_z, AFTERSHOCK_RADIUS * AFTERSHOCK_RADIUS, 24)
	if damaged == 0:
		damaged = _damage_aftershock_band(sim, land_pos, min_x, max_x, 1, mini(grid.height - 2, 9), 1, grid.depth - 2, INF, 8)
	out_events.append({
		"type": "legendary_aftershock",
		"pos": land_pos,
		"damaged_count": damaged,
	})


func _damage_aftershock_band(
	sim: Variant,
	land_pos: Vector3,
	min_x: int,
	max_x: int,
	min_y: int,
	max_y: int,
	min_z: int,
	max_z: int,
	r2: float,
	cap: int
) -> int:
	var grid: VoxelGrid = sim.grid
	var damaged: int = 0
	for z: int in range(max_z, min_z - 1, -1):
		if damaged >= cap:
			break
		for y: int in range(min_y, max_y + 1):
			if damaged >= cap:
				break
			for x: int in range(min_x, max_x + 1):
				var i: int = grid.idx(x, y, z)
				var mid: int = grid.materials[i]
				if mid == 0 or (grid.flags[i] & (VoxelGrid.FLAG_TERRAIN | VoxelGrid.FLAG_ANCHOR | VoxelGrid.FLAG_SHIELDED)) != 0:
					continue
				var kind: int = VoxelPalettes.get_kind(mid)
				if kind == VoxelTypes.BrickKind.INDESTRUCTIBLE or kind == VoxelTypes.BrickKind.VAULT_GATE:
					continue
				if r2 < INF and grid.cell_to_world_center(Vector3i(x, y, z)).distance_squared_to(land_pos) > r2:
					continue
				var dres: Dictionary = grid.damage_cell(Vector3i(x, y, z), 4, false)
				damaged += 1
				if bool(dres.get("broken", false)):
					sim.stage_voxels_destroyed += 1
					record_voxels(sim, 1)
					record_material(sim, mid)
					sim._award_voxel_scrap(base_voxel_scrap_for_event(dres), 1.0, "manual")
				if damaged >= cap:
					break
	return damaged


func grant_boss_drop(sim: Variant, boss_id: String, out_events: Array[Dictionary]) -> void:
	var drop_id: String = EquipmentSystemScript.get_boss_drop_id(boss_id)
	if not drop_id.is_empty() and sim.economy.grant_equipment(drop_id):
		var item: Dictionary = EquipmentSystemScript.get_item(drop_id)
		out_events.append({
			"type": "equipment_dropped",
			"item_id": drop_id,
			"name": str(item.get("name", drop_id)),
			"slot": str(item.get("slot", "bat")),
			"rarity": str(item.get("rarity", "legendary")),
			"source_boss": boss_id,
			"pos": sim.grid.last_blast_world,
		})


func grant_rare_milestone_gear(sim: Variant, out_events: Array[Dictionary]) -> void:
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
			"slot": str(r_item.get("slot", "rare")),
			"rarity": str(r_item.get("rarity", "rare")),
			"source_stage": sim.stage_number,
			"pos": sim.player.state.pos + Vector3(0.0, 2.2, -3.0),
		})
	if not sim.is_temporary_mode_active():
		check_milestone_legendary_unlocks(sim.economy, out_events)


static func compute_accountant_dmg_mult(econ: Variant) -> float:
	if econ == null or not econ.has_legendary_effect("unspent_scrap_dmg"):
		return 1.0
	var s: float = maxf(1.0, float(econ.scrap))
	var orders: float = log(s) / log(10.0)
	return 1.0 + clampf(0.12 * orders, 0.0, 1.20)


static func compute_showman_dmg_mult(econ: Variant, combo: int = 0) -> float:
	if econ == null or not econ.has_legendary_effect("crowd_power_scale"):
		return 1.0
	var fever: float = maxf(0.0, float(econ.rally_fever) - 1.0)
	var frenzies: int = econ.active_frenzies.size() if econ.active_frenzies is Array else 0
	var bonus: float = float(maxi(0, combo)) * 0.008 + fever * 0.04 + float(frenzies) * 0.12
	return 1.0 + clampf(bonus, 0.0, 0.45)


static func compute_underdog_bonuses(econ: Variant, active_ball_count: int) -> Dictionary:
	if econ != null and econ.has_legendary_effect("lone_ball_bonus") and active_ball_count == 1:
		return {"dmg_mult": 1.65, "scrap_mult": 1.40}
	return {"dmg_mult": 1.0, "scrap_mult": 1.0}


static func trigger_splinter_cascade(
	grid: VoxelGrid,
	start_cell: Vector3i,
	hit_pos: Vector3,
	out_events: Array[Dictionary]
) -> int:
	if grid == null:
		return 0
	var queue: Array[Vector3i] = [start_cell]
	var visited: Dictionary = {start_cell: true}
	var destroyed: int = 0
	var offsets: Array[Vector3i] = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	var head: int = 0
	while head < queue.size() and destroyed < SPLINTER_MAX_CELLS:
		var cur: Vector3i = queue[head]
		head += 1
		for off: Vector3i in offsets:
			if destroyed >= SPLINTER_MAX_CELLS:
				break
			var nb: Vector3i = cur + off
			if visited.has(nb) or not grid.in_bounds(nb.x, nb.y, nb.z):
				continue
			visited[nb] = true
			var nm: int = grid.get_mat(nb.x, nb.y, nb.z)
			if nm == 0 or MaterialResistanceSystemScript.classify_material(nm) != MaterialResistanceSystemScript.Grade.WOOD:
				continue
			if (grid.get_flags(nb.x, nb.y, nb.z) & VoxelGrid.FLAG_SHIELDED) != 0:
				continue
			grid.damage_cell(nb, 99, true)
			destroyed += 1
			queue.append(nb)
	if destroyed > 0:
		out_events.append({
			"type": "legendary_splinter",
			"pos": hit_pos,
			"cell": start_cell,
			"destroyed_count": destroyed,
		})
	return destroyed


func trigger_bell_ringer(sim: Variant, pos: Vector3, out_events: Array[Dictionary]) -> int:
	if sim == null or sim.grid == null:
		return 0
	var seed_v: int = int((int(abs(pos.x * 100.0)) * 73856093) ^ (int(abs(pos.z * 100.0)) * 83492791)) & 0x7FFFFFFF
	if seed_v == 0:
		seed_v = 1
	var cres: Dictionary = sim.grid.carve_crater(pos, BELL_RINGER_RADIUS, 32.0, VoxelTypes.Element.NONE, seed_v)
	var cnt: int = maxi(0, int(cres.get("destroyed_count", 0)))
	if cnt > 0:
		sim.stage_voxels_destroyed += cnt
		record_voxels(sim, cnt)
		sim._award_voxel_scrap(float(cnt) * 0.55, 1.25, "manual")
	out_events.append({
		"type": "legendary_bell_ringer",
		"pos": pos,
		"radius": BELL_RINGER_RADIUS,
		"destroyed_count": cnt,
	})
	return cnt


static func check_milestone_legendary_unlocks(econ: Variant, out_events: Array[Dictionary] = []) -> Array[String]:
	var unlocked: Array[String] = []
	if econ == null:
		return unlocked
	var col: Variant = econ.collection
	var best_combo: int = int(col.highest_combo) if col != null else 0
	var max_coll: int = int(col.largest_collapse_voxels) if col != null else 0
	var syn_cnt: int = col.synergies_discovered.size() if (col != null and col.synergies_discovered is Array) else 0
	var tot_vox: int = int(col.lifetime_voxels_destroyed) if col != null else 0
	var checks: Array[Array] = [
		["eq_bat_splinter", int(econ.highest_stage_cleared) >= 3],
		["eq_bat_bell_ringer", best_combo >= 25 or int(econ.highest_stage_cleared) >= 5],
		["eq_gloves_demo_derby", max_coll >= 120 or int(econ.highest_stage_cleared) >= 7],
		["eq_helmet_accountant", float(econ.lifetime_scrap) >= 1000000.0],
		["eq_boots_wrecking_ball", int(econ.total_ascensions) >= 1],
		["eq_pack_showman", syn_cnt >= 2 or int(econ.highest_stage_cleared) >= 9],
		["eq_pack_underdog", (int(econ.total_ascensions) >= 1 and int(econ.highest_post_asc_stage) >= 3) or tot_vox >= 25000],
	]
	for pair: Array in checks:
		var iid: String = str(pair[0])
		if bool(pair[1]) and econ.grant_equipment(iid):
			unlocked.append(iid)
			var item: Dictionary = EquipmentSystemScript.get_item(iid)
			out_events.append({
				"type": "equipment_dropped",
				"item_id": iid,
				"name": str(item.get("name", iid)),
				"slot": str(item.get("slot", "bat")),
				"rarity": "legendary",
				"pos": Vector3.ZERO,
			})
	return unlocked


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


func record_voxels(sim: Variant, count: int) -> void:
	if count > 0 and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_voxels(count)


func record_material(sim: Variant, mat_id: int) -> void:
	if mat_id > 0 and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_material(mat_id)


func record_reaction(sim: Variant, r_name: String) -> void:
	if not r_name.is_empty() and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_reaction(r_name)


func record_collapse(sim: Variant, count: int) -> void:
	if count > 0 and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_collapse(count)


func record_combo(sim: Variant, combo_val: int) -> void:
	if combo_val > 0 and sim.economy != null and sim.economy.collection != null and not sim.is_daily_challenge_active():
		sim.economy.collection.record_combo(combo_val)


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
			sim._launch_initial_cannon_volley()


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
